---
ID: 1072
種別: Feature
優先度: Medium
ステータス: Open (Blocked on #1076)
---

# [FEAT/ENH] bootstrap.sh / Makefile への ULisp インタプリタ群ブートストラップ経路 (--with-ulisp-vm / --with-ulisp-jit / --with-ulisp-cng) 追加 (ID: 1072)

## 1. 概要 / Summary

現在 [bootstrap.sh](../../ulisp/bootstrap.sh) および [Makefile](../../ulisp/Makefile) における Stage 1 の外部実行ホスト切り替えオプションは、既存の `--with-gosh`（Gauche）と `--from-ilisp`（Python ILisp）のみであり、ULisp 自身のインタプリタ群（`bin/ulisp-vm`, `bin/ulisp-jit`, `ulisp-jit --no-jit`, `bin/ulisp-cng`）を用いたセルフブートストラップ（Stage 1 を ULisp インタプリタ＋[Issue #1067](closed/1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap.md) の R7RS ローダで実行し、生成した `stage1` ネイティブバイナリで Stage 2 / Stage 3 の不動点検証を行う経路）が未配線である。

すべての前提課題（[Issue #1065](closed/1065-implement-r7rs-cond-expand-in-ulisp-vm.md), [Issue #1067](closed/1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap.md), [Issue #1068](closed/1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md), [Issue #1069](closed/1069-add-sys-primitive-compat-shim-for-r7rs-bootstrap.md), [Issue #1070](closed/1070-align-command-line-args-for-loader-based-bootstrap.md), [Issue #1071](closed/1071-ensure-clean-stdout-and-exit-in-ulisp-interpreters.md)）に加え、CLI 整理 3 部作（[Issue #1073](closed/1073-unify-ulisp-interpreter-cli-parser-and-core-options.md), [Issue #1074](closed/1074-add-gauche-compat-cli-options-and-auto-command-line-shift.md), [Issue #1075](closed/1075-standardize-ulisp-interpreter-default-output-and-stats-modes.md)）が完了したため、本 Issue ではこれらを統合し、[bootstrap.sh](../../ulisp/bootstrap.sh) と [Makefile](../../ulisp/Makefile) へ `--with-ulisp-vm` / `--with-ulisp-jit` / `--with-ulisp-no-jit` / `--with-ulisp-cng` オプション、Makefile ターゲット、および回帰診断テストを追加する。

---

## 2. セキュリティ要件・エッジケース対策 / Security & Edge-Case Requirements

- **THREAT-1072-1 (CWE-20: Stage 1 ホスト切替オプションの相互排他バリデーション)**:
  - `--with-gosh`, `--from-ilisp`, `--with-ulisp-vm`, `--with-ulisp-jit`, `--with-ulisp-no-jit`, `--with-ulisp-cng` のうち 2 つ以上が同時指定された場合（環境変数経由含む）、曖昧な優先順位で続行せず stderr へ明示エラーを出して終了コード `1` でフェイルクローズする。
- **THREAT-1072-2 (CWE-400: Stage 1 ブートストラップ固有リソース上限とタイムアウト制御)**:
  - 通常のインタプリタ標準上限を緩めず、Stage 1 ブートストラップ呼び出しスコープに限定して `ULISP_GC_PROFILE=compiler`、`ULISP_VM_MAX_STACK=131072`、`ULISP_VM_FUEL=unlimited`（CNG 時は `ULISP_CNG_PROFILE=bootstrap` 追加）を適用する。
  - インタプリタ実行 Stage 1 のタイムアウトは既存の `BOOTSTRAP_STAGE_TIMEOUT`（既定 `600s`、インタプリタ経路では `1800s` まで上書き可能）に従い、完了前にハングしないよう制御する。
- **THREAT-1072-3 (CWE-116 / フェイルクローズ出力検証)**:
  - [Issue #1075](closed/1075-standardize-ulisp-interpreter-default-output-and-stats-modes.md) のサイレント既定 stdout、[Issue #1071](closed/1071-ensure-clean-stdout-and-exit-in-ulisp-interpreters.md) の `ULISP_LOADER_SILENT=1`、[Issue #1069](closed/1069-add-sys-primitive-compat-shim-for-r7rs-bootstrap.md) の `ULISP_LOADER_COMPAT=1`、および [Issue #1070](closed/1070-align-command-line-args-for-loader-based-bootstrap.md) / [#1074](closed/1074-add-gauche-compat-cli-options-and-auto-command-line-shift.md) の `(command-line)` シフトにより、Stage 1 が純粋な x86-64 アセンブリのみを `$STAGE1_ASM` へ出力することを保証する。
  - 指定バイナリが存在しない・ビルド不能な場合や `$STAGE1_ASM` が空／`*** ERROR:` を含む場合は即フェイルクローズし、`diagnose_stage_failure` を経由させる。
- **エッジケース**:
  - `BOOTSTRAP_MODULAR="auto"`（[bootstrap.sh#L144-L155](../../ulisp/bootstrap.sh#L144-L155)）は、`BOOTSTRAP_WITH_ULISP_*=1` のいずれかが有効な場合も自動でシリアルモード（`BOOTSTRAP_MODULAR=0`）へ解決し、既存の `--quick`、`--full`、`--split-link`、`--monolithic`、`--host-tools` と衝突なく組み合わせ可能にする。
  - [test_bootstrap_diagnostics.sh](../../ulisp/tests/test_bootstrap_diagnostics.sh#L50) は `sed -n '/^BOOTSTRAP_DIAGNOSE=/,/^check_asm_output()/p'` で `bootstrap.sh` から関数を切り出しているため、その抽出境界を壊さない位置に新ヘルパ関数を配置する。

---

## 3. トレーサビリティ / Traceability

- 関連資料:
  - [closed/1065-implement-r7rs-cond-expand-in-ulisp-vm.md](closed/1065-implement-r7rs-cond-expand-in-ulisp-vm.md)
  - [closed/1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap.md](closed/1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap.md)
  - [closed/1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md](closed/1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md)
  - [closed/1069-add-sys-primitive-compat-shim-for-r7rs-bootstrap.md](closed/1069-add-sys-primitive-compat-shim-for-r7rs-bootstrap.md)
  - [closed/1070-align-command-line-args-for-loader-based-bootstrap.md](closed/1070-align-command-line-args-for-loader-based-bootstrap.md)
  - [closed/1071-ensure-clean-stdout-and-exit-in-ulisp-interpreters.md](closed/1071-ensure-clean-stdout-and-exit-in-ulisp-interpreters.md)
  - [closed/1073-unify-ulisp-interpreter-cli-parser-and-core-options.md](closed/1073-unify-ulisp-interpreter-cli-parser-and-core-options.md)
  - [closed/1074-add-gauche-compat-cli-options-and-auto-command-line-shift.md](closed/1074-add-gauche-compat-cli-options-and-auto-command-line-shift.md)
  - [closed/1075-standardize-ulisp-interpreter-default-output-and-stats-modes.md](closed/1075-standardize-ulisp-interpreter-default-output-and-stats-modes.md)

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [bootstrap.sh](../../ulisp/bootstrap.sh)（`--with-ulisp-vm` / `--with-ulisp-jit` / `--with-ulisp-no-jit` / `--with-ulisp-cng` オプション追加、6 種ホスト相互排他検証、`BOOTSTRAP_MODULAR=auto`＋安全メモリジョブ既定 (`BOOTSTRAP_MEM_PER_JOB_MB=8000`)、`ensure_ulisp_interp_bin`、`prepare_ulisp_expanded_compiler`、`STAGE1_COMPILE_CMD` 連携、ヘルプ更新）
- [x] [Makefile](../../ulisp/Makefile)（`.PHONY` ＆ `bootstrap_with_ulisp_vm` / `bootstrap_with_ulisp_jit` / `bootstrap_with_ulisp_no_jit` / `bootstrap_with_ulisp_cng` ターゲット追加、`COMPILE_SCM_TO_S` の `STAGE1_COMPILE_CMD` 対応）
- [x] [test_bootstrap_diagnostics.sh](../../ulisp/tests/test_bootstrap_diagnostics.sh)（Group 6: `--with-ulisp-*` ヘルプ表示、Group 7: 相互排他 4 パターン拒否、Group 8: `bin/ulisp-vm`＋`r7rs_define_macro_loader.scm`＋`compiler.scm` スモークコンパイル `42` 回帰追加 — 16/16 PASS）
- [x] [r7rs_define_macro_loader.scm](../../ulisp/tools/r7rs_define_macro_loader.scm)・[eval.scm](../../ulisp/lib/eval.scm)・[list.scm](../../ulisp/lib/list.scm)・[bytecode_compiler.scm](../../ulisp/vm/bytecode_compiler.scm)・[bytecode_vm.scm](../../ulisp/vm/bytecode_vm.scm)（`gensym` / `fixnum?` / `bitwise-*` 互換シム、`ULISP_LOADER_DUMP=1` 自己完結ダンプ、`%r7rs-env` 1024 バケットハッシュ化、`%eval-wrap-callable` 多引数 ABI 回避、末尾名前付き `let` 直接ループコンパイル、VM バッファプーリング＋`PRIM` 直接ディスパッチ）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1072-add-ulisp-interpreter-bootstrap-modes-in-makefile`

1. **[bootstrap.sh](../../ulisp/bootstrap.sh) の拡張**:
   - 環境変数・フラグ `BOOTSTRAP_WITH_ULISP_VM="${BOOTSTRAP_WITH_ULISP_VM:-0}"`, `BOOTSTRAP_WITH_ULISP_JIT="${BOOTSTRAP_WITH_ULISP_JIT:-0}"`, `BOOTSTRAP_WITH_ULISP_NO_JIT="${BOOTSTRAP_WITH_ULISP_NO_JIT:-0}"`, `BOOTSTRAP_WITH_ULISP_CNG="${BOOTSTRAP_WITH_ULISP_CNG:-0}"` を追加し、`--with-ulisp-vm`, `--with-ulisp-jit`, `--with-ulisp-no-jit`, `--with-ulisp-cng` および `--help` 記述を追加する。
   - 引数解析後に全 6 種の Stage 1 ホスト切替フラグ（`BOOTSTRAP_WITH_GOSH`, `BOOTSTRAP_FROM_ILISP`, `BOOTSTRAP_WITH_ULISP_*`）の指定数を数え、`> 1` なら stderr 出力＋`exit 1` とする（THREAT-1072-1）。
   - `BOOTSTRAP_MODULAR="auto"` の判定条件（L144-L155）へ `BOOTSTRAP_WITH_ULISP_* = 1` を追加し、外部／インタプリタホスト時は `BOOTSTRAP_MODULAR=0`（シリアル経路）へ解決する。
   - `diagnose_stage_failure` / `check_asm_output` より後ろのユーティリティ領域へ `ensure_ulisp_interp_bin` を追加し、要求バイナリ（`bin/ulisp-vm`, `bin/ulisp-jit`, `bin/ulisp-cng`）が無ければ `make -C "$ULISP_DIR"` で自動ビルドし、実行不可ならフェイルクローズする。
   - Stage 1 コンパイルディスパッチ（L652-L675）で、`BOOTSTRAP_WITH_ULISP_*=1` が指定された場合はネイティブシード既定分岐に入らず、各インタプリタ専用分岐で `ULISP_GC_PROFILE=compiler` `ULISP_VM_MAX_STACK=131072` `ULISP_VM_FUEL=unlimited` `ULISP_LOADER_COMPAT=1` `ULISP_LOADER_SILENT=1` `ULISP_LOADER_TARGET="$ULISP_DIR/compiler.scm"`（CNG 時は `ULISP_CNG_PROFILE=bootstrap` 併用）を設定して `$ULISP_DIR/tools/r7rs_define_macro_loader.scm` 経由で `run_stage` ＆ `compile_asm` を実行する。
2. **[Makefile](../../ulisp/Makefile) のターゲット追加**:
   - `.PHONY` へ `bootstrap_with_ulisp_vm bootstrap_with_ulisp_jit bootstrap_with_ulisp_no_jit bootstrap_with_ulisp_cng` を登録し、`bootstrap_pure` 付近に各ターゲット（`./bootstrap.sh --with-ulisp-*`）を定義する。
3. **[test_bootstrap_diagnostics.sh](../../ulisp/tests/test_bootstrap_diagnostics.sh) への回帰テスト追加**:
   - `bootstrap.sh --help` に `--with-ulisp-vm`, `--with-ulisp-jit`, `--with-ulisp-no-jit`, `--with-ulisp-cng` が含まれること。
   - 複数ホストオプション同時指定（例: `--with-ulisp-vm --with-gosh`）が非ゼロ終了＋stderr エラーで拒否されること。
   - `bin/ulisp-vm`（サイレント既定 + `tools/r7rs_define_macro_loader.scm` + `compiler.scm`）で最小プログラム `42` の x86-64 アセンブリ生成がエラー出力混入なしに完走し、`stage1` 実コンパイル経路の結合が成立していることを検証する。
4. **実機ブートストラップ ＆ 全体ゲート検証**:
   - `make -C ulisp test_bootstrap_diagnostics` を PASS させる。
   - `./ulisp/bootstrap.sh --with-ulisp-vm --quick` およびフル 3 段階（Stage 1 → Stage 2 → Stage 3 不動点）動作を計測・検証する（Stage 1 インタプリタ実行に現実的時間がかかる場合はタイムアウト設定と計測値を記録して完全検証する）。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] [bootstrap.sh](../../ulisp/bootstrap.sh) に `--with-ulisp-vm` / `--with-ulisp-jit` / `--with-ulisp-no-jit` / `--with-ulisp-cng` と相互排他・モジュラー/シリアル連携が実装され、[Makefile](../../ulisp/Makefile) に `bootstrap_with_ulisp_*` ターゲットが登録されていること
- [x] `make -C ulisp test_bootstrap_diagnostics` が新規グループ（Group 6〜8: ヘルプ・相互排他・ローダ経由 `compiler.scm` スモークコンパイル `42`）を含めて全 PASS（16 / 16 PASS）すること
- [ ] `ulisp/bootstrap.sh --with-ulisp-vm` 経路により Stage 1 → Stage 2 → Stage 3 の 3 段階不動点検証（`stage2 == stage3` およびスモークテスト `42`）が完走・確認されていること
  - **現状 / Blocked on [Issue #1076](1076-enable-gc-reclamation-for-ulisp-vm-full-stage1-bootstrap.md)**: `ULISP_LOADER_DUMP=1` での `compiler.scm` 展開（4.9 MB / 18.6s）、`bin/ulisp-vm` による `42`（0.89s, 400 MB RSS）・`lib/list.scm`（4.09s, 494 MB RSS）・モジュラー単位 `compiler_driver_in.scm`（85 KB → 632 KB `.s`, 63.76s, 1.31 GB RSS, `RC=0`）までは実機検証完了。一方、`build/ulisp_vm.s` にインライン GC チェック（`ulisp_alloc_slow_trampoline`）が存在せず `gc-minor-collect!` に `remset` ライトバリアが無いため、`stdlib_input.scm`（5m17s で 6.61 GB RSS）および `compiler_base_in.scm`（1.5 MB）が 11 GB RAM / 16 GB バンプ上限内で完走できない既知ブロッカーを切り出し済み（[Issue #1076](1076-enable-gc-reclamation-for-ulisp-vm-full-stage1-bootstrap.md)）。
- [x] 既存の回帰ゲート（`verify_zero_gauche`, `lint_sexpr`, `test_bootstrap_diagnostics`, `test_interpreter_output_modes`, `test_interpreter_gauche_compat_cli`, `test_interpreter_cli_common`, `test_unified_jit_toggle`, `test_interpreter_stdout_exit`, `test_interpreter_resource_limits`, `test_bytecode_vm`, `test_r7rs_define_macro_loader`, `test_r7rs_jit_cng`, `test_r7rs_aot`, `make py_compile`）に退行がないこと
