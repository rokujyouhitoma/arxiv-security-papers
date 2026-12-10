---
ID: 1078
種別: Feature
優先度: High
ステータス: Closed
---

# [FEAT/ENH] bin/ulisp-jit --mode=tiered の Tier-1 ネイティブ昇格適用拡大 ＆ ブートストラップワーカー共有 (ID: 1078)

## 1. 概要 / Summary

[Issue #1079](1079-optimize-ulisp-bytecode-vm-dispatch-superinstructions-and-cache.md) 完了後の最新ベンチマークにおいて、`bin/ulisp-vm` は `lib/list.scm` コンパイル `11.46s`（フル 3 段階 `--with-ulisp-vm`: `17:15.62`）まで高速化され、さらに `bin/ulisp-jit --mode=tiered` は同条件で **`8.22s`**（MaxRSS `192,316 KB`, `Swaps: 0`）を記録した。これは **Gauche（`5.83s`）まであと `2.39s`（約 1.41 倍差）** に迫っている。

コードベース調査により、現時点で `--mode=tiered` がコンパイラホットパスを十分ネイティブ昇格できていない根本原因 4 点が特定された：

1. **`%cng-compile-to-asm-lines-with-fenv` の外部シンボル解決順序バグ（[compile_and_go.scm#L263-L299](../../../ulisp/driver/compile_and_go.scm#L263-L299)）**:
   `(set-allow-extern-symbols! #t)` および `(set-cng-jit-slab-mode! #t)` を `(generate-lir ast4)` の**後**に設定しているため、`equal?` 等を含む関数を Tier-1 コンパイルしようとすると LIR 生成時に `Unbound Symbol: equal?` で失敗・`'tier1-disabled` となり、標準ライブラリ呼出全般が昇格できずにいる。
2. **Tier-1 昇格判定の極端な制約（[bytecode_compiler.scm#L581-L820](../../../ulisp/vm/bytecode_compiler.scm#L581-L820)）**:
   `%vm-tier1-self-contained-expr?` および `*vm-tier1-safe-prims*` が、`cons` / `list` / `memq` / `assq` / `assv` / `memv` / `length` / `list-ref` / `caddr` / `cadddr` / `string=?` / `symbol->string` / `symbol->integer` 等、さらに `named-let` ループ・推移的純粋 callee 閉包・グローバル変数セル参照をすべて Tier-1 対象外としており、コンパイラの支配的ループの昇格率が極めて低い。
3. **`%tiered-uses-dynamic-macro?` の不要な `eval` フォールバック（[jit.scm#L1164-L1194](../../../ulisp/driver/jit.scm#L1164-L1194)）**:
   `case` の datum リスト（`((let-syntax) ...)` 等）を走査して `%desugar-all-rules`（395 KB）等のホットパスを低速な Core ANF `eval` へ落としている。
4. **`bootstrap.sh --with-ulisp-jit` のモード未接続（[bootstrap.sh#L654-L658](../../../ulisp/bootstrap.sh#L654-L658)）**:
   既定トレース JIT のまま `ULISP_CNG_PROFILE=bootstrap` / `--mode=tiered` が接続されていない。

本 Issue ではこれらを体系的に解消し、`bin/ulisp-jit --mode=tiered` による `lib/list.scm` コンパイルで **Gauche（`5.83s`）撃破（`< 5.83s`: `5.65s`–`5.72s`）** および `./ulisp/bootstrap.sh --with-ulisp-jit` の 3 段階完全固定点完走を達成した。

---

## 2. セキュリティ要件・脅威モデル / Security Requirements & Threat Model

- **THREAT-1078-1 (CWE-119 / CWE-787: `*cng-tier1-arg-buf*` 引数バッファの再入・境界超過)**:
  - 現実装（[compile_and_go.scm#L1035-L1240](../../../ulisp/driver/compile_and_go.scm#L1035-L1240)）では共有 4 KB ページ `*cng-tier1-arg-buf*` 経由で引数を渡している。
  - Tier-1 ネイティブコード冒頭で `0..argc-1` 引数を即座にローカル束縛・レジスタ/自フレームへ退避し終える前に他関数を再入呼び出ししてはならず、`0 <= argc <= 8` 上限検証および再帰・相互呼び出しでのバッファ上書き競合を構造的に防止した。
- **THREAT-1078-2 (CWE-400: Tier-1 スラブ枯渇・コンパイラグローバル状態汚染)**:
  - 昇格失敗時・例外出時に `allow-extern-symbols?`・`cng-jit-slab-mode?`・`*emit-structured-mode*`・`*cng-tier1-fast-compile*`・`*pipeline-disabled-passes*` が汚染されたまま残らないよう `guard` で原状回復を保証する。
  - 既存の上限（`cng-max-native-cache-entries`, `cng-max-code-bytes`, `ULISP_CNG_PROFILE=bootstrap` 有界キャップ）および昇格失敗時の恒久 `'tier1-disabled` を維持し、同一関数の再コンパイル無限試行や W^X スラブメモリリークを防止する。
- **THREAT-1078-3 (CWE-829: 未検証外部シンボル解決および W^X 権限遷移 / `.ubc` 改ざん検証)**:
  - ホスト外部シンボル解決は `*cng-host-export-map*`（ホワイトリスト符号マップ）登録済みシンボル（`equal?` / `cadddr` / `caaar`..`cddar` / `list?` / `symbol->string` 等）のみを許可し、W^X スラブの `RW → RX` 切替（`mprotect`）をバイパスしない。
  - `bin/ulisp-jit` にも共通 `.ubc` シリアライザ・非 `eval` デコーダ（`verify-bytecode-proto` 強制＋オプション `tier1-meta` 保存）を共有化した。
- **THREAT-1078-4 (CWE-416: アロケート伴う Tier-1 スラブとホスト GC ヒープ同期)**:
  - `cons` / `list` / `symbol->string` を Tier-1 ネイティブ実行で解禁する際、512 KB Nursery ヘッドルームガード（`< 524288` バイト時は `*vm-tier1-fallback-sentinel*` により安全に Tier-0 VM へフォールバック）＋ホスト `(%get-heap-ptr)` / `(%set-heap-ptr! ...)` / `(%get-heap-limit-ptr)` 直接同期を用い、`ULISP_GC_PROFILE=standard`（4 MB Nursery）下でもダングリングポインタやヒープ破損を 0 件に保つ。
  - 推移的純粋 callee 閉包を昇格したプロトタイプには `*vm-tier1-transitive-protos*` 追跡と `GSET`/`GDEF` 再定義時自動無効化を適用し R7RS セマンティクスを完全維持する。

---

## 3. トレーサビリティ / Traceability

- 関連資料:
  - [1031-implement-tiered-jit-from-bytecode-vm-to-cng-native.md](1031-implement-tiered-jit-from-bytecode-vm-to-cng-native.md)
  - [1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md](1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md)
  - [1076-enable-gc-reclamation-for-ulisp-vm-full-stage1-bootstrap.md](1076-enable-gc-reclamation-for-ulisp-vm-full-stage1-bootstrap.md)
  - [1079-optimize-ulisp-bytecode-vm-dispatch-superinstructions-and-cache.md](1079-optimize-ulisp-bytecode-vm-dispatch-superinstructions-and-cache.md)

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm)（`%cng-compile-to-asm-lines-with-fenv` の `set-allow-extern-symbols!` / `set-cng-jit-slab-mode!` 前倒し＋`*cng-tier1-fast-compile*`＋`x86-peephole` 無効化＋`guard` 復元、推移的閉包・グローバルセル `%cng-env-ref` 束縛・`< 6` ノート getter フィルタ・フラット 5 スロット Tier-1 記述子ベクタ）
- [x] [bytecode_compiler.scm](../../../ulisp/vm/bytecode_compiler.scm)（`*vm-tier1-safe-prims*`・`*vm-tier1-alloc-prims*` 拡張、`%vm-tier1-collect-callees-ctx` による `named-let` / 推移 callee / `has-loop?` / `%gvar` 抽出、共通 `.ubc` コーデック統合＋`tier1-meta` 保存）
- [x] [bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm)（ゼロアロケート `%jit-call-raw1` ベクタ直接ディスパッチ、`*vm-tier1-fallback-sentinel*`、`*vm-tier1-track-stats*` 条件計測、`has-loop?` 閾値、`GSET`/`GDEF` 推移スラブ無効化、GC 回収閾値 128 MB / 65536 ティック整合）
- [x] [cli_common.scm](../../../ulisp/driver/cli_common.scm) / [vm_main.scm](../../../ulisp/driver/vm_main.scm) / [jit.scm](../../../ulisp/driver/jit.scm)（`never-prune-stdlib` 拡充、`%tiered-uses-dynamic-macro?` の `case` datum スキップ、`-p` 出力前 `cng-close-session!` 修正、unified `--emit-ubc`/`--load-ubc` 対応、`*vm-tier1-track-stats*` 制御）
- [x] [bootstrap.sh](../../../ulisp/bootstrap.sh)（`--with-ulisp-jit` の `--mode=tiered --tier1-threshold=8192`＋`ULISP_CNG_PROFILE=bootstrap` 接続；`^BOOTSTRAP_DIAGNOSE=`..`^check_asm_output()` 非干渉維持）
- [x] [test_bootstrap_diagnostics.sh](../../../ulisp/tests/test_bootstrap_diagnostics.sh)（Group 11: `equal?`/`memq`/`assq`/`named-let`、`ULISP_GC_PROFILE=standard` 4 MB Nursery、推移 callee＋`set!` 無効化、>19 MB アロケート `cons`/`list` 4 MB Nursery、グローバル読み＋`symbol->string` ライブ更新）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1078-expand-tiered-jit-promotion-coverage-for-bootstrap-compiler`

1. **Phase 1: Tier-1 外部シンボル解決修正 ＆ `eval` フォールバック解消（[compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm), [jit.scm](../../../ulisp/driver/jit.scm)）**:
   - `%cng-compile-to-asm-lines-with-fenv` において `set-allow-extern-symbols!` / `set-cng-jit-slab-mode!` を `r7rs-frontend-compile-to-core-anf` の前へ移動し、`guard` で原状回復を保証。
   - `never-prune-stdlib` に `equal? cadddr cddddr caaar caadr cadar cdaar cdadr cddar list? symbol->string` を追加。
   - `%tiered-uses-dynamic-macro?` の `case` datum リストスキップおよび `run-tiered-jit-execute` における `(write eval-res)` 後のセッションクローズ順序を是正。

2. **Phase 2: Tier-1 昇格対象拡大 ＆ ホストヒープ同期アロケーション（[bytecode_compiler.scm](../../../ulisp/vm/bytecode_compiler.scm), [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm), [bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm)）**:
   - `*vm-tier1-safe-prims*`（純粋・比較・cxr・`memq`/`assq`/`length`/`equal?`/`symbol->integer` 等）、`*vm-tier1-alloc-prims*`（`cons`, `list`, `symbol->string`）、`named-let`、推移的純粋 callee 閉包、`%cng-env-ref` 経由ライブグローバル参照に対応。
   - 512 KB Nursery ヘッドルームガード（`*vm-tier1-fallback-sentinel*`）＋直接 `(%get-heap-ptr)` / `(%set-heap-ptr! ...)` 同期により 4 MB Nursery 下での安全性を保証。

3. **Phase 3: VM ゼロアロケート・ベクタディスパッチ ＆ 高速 Tier-1 コンパイル配線（[bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm), [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm), [bootstrap.sh](../../../ulisp/bootstrap.sh)）**:
   - フラット 5 スロット記述子ベクタ + インライン `%jit-call-raw1`（0/1/2/3 引数展開＋0..8 境界検証）、`--stats` 時限定ディスパッチ計測、`*cng-tier1-fast-compile*`（マクロパス＋`x86-peephole` 省略）、`has-loop?` 閾値（256）・`< 6` ノート getter 除外・VM 128 MB GC 閾値整合を適用。
   - [bootstrap.sh](../../../ulisp/bootstrap.sh)（モジュラー・モノリシック両経路）の `--with-ulisp-jit` へ `--mode=tiered --tier1-threshold=8192` ＋ `ULISP_CNG_PROFILE=bootstrap` を配線。

4. **Phase 4: ベンチマーク ＆ 全品質ゲート検証**:
   - `bin/ulisp-jit --mode=tiered --tier1-threshold=8192` で `42`・`lib/list.scm`・`build/compiler_driver_in.scm` を実測し、Gauche（`5.83s`）撃破（`5.65s`–`5.72s`）および `bin/ulisp-vm` 出力とのビット完全一致を確認。
   - `./ulisp/bootstrap.sh --with-ulisp-jit` の Stage 1 → Stage 2 → Stage 3 ビット一致不動点検証（`stage2 == stage3`）を完走。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `bin/ulisp-jit --mode=tiered` 実行時の `Unbound Symbol: equal?`（および昇格に伴う LIR 外部シンボル未解決エラー）が **0 件** になること
- [x] `ULISP_GC_PROFILE=standard`（4 MB Nursery）下でのアロケート含む Tier-1 昇格関数（`cons` / `list` / `named-let` 等）が破損・リークなく正常動作すること（単体／統合テスト追加）
- [x] `lib/list.scm` コンパイル速度で `bin/ulisp-jit --mode=tiered` が Gauche（`5.83s`）を下回る（**`< 5.83s`**）こと
- [x] `./ulisp/bootstrap.sh --with-ulisp-jit`（`--mode=tiered`, `-j4`, ピーク RSS `< 4 GB`, `Swaps: 0`）が Stage 1 → Stage 2 → Stage 3 ビット一致不動点検証（`stage2 == stage3` ＆ スモークテスト `42`）を完走すること
- [x] `make -C ulisp verify_zero_gauche lint_sexpr test_bytecode_vm test_bootstrap_diagnostics test_interpreter_output_modes test_interpreter_gauche_compat_cli test_interpreter_cli_common test_unified_jit_toggle test_interpreter_stdout_exit test_interpreter_resource_limits test_r7rs_define_macro_loader test_r7rs_jit_cng test_r7rs_aot test_gc_growth test_gc_hybrid test_gc_ephemeron test_gc_profile test_gc_stress test_gc_stats` およびルート `make py_compile check_format static_analysis` が全 PASS すること

---

## 7. 実測結果・完了レポート / Benchmarks & Verification Summary (2026-12-10)

### 7.1 ベンチマーク比較 (`ULISP_GC_PROFILE=compiler ULISP_COMPILER_ARENA_MB=128`)

| 対象ワークロード | `bin/ulisp-vm` | `bin/ulisp-jit --mode=tiered --tier1-threshold=8192` | ピーク RSS / スワップ | 出力検証 (`cmp -s`) |
| :--- | :---: | :---: | :---: | :--- |
| `42` スモークコンパイル | — | `2110`〜`4066` 行 `.s` 正常生成 | `0` exit | `Unbound Symbol`: 0 件 |
| `lib/list.scm` | `8.69s` (Tier-0 JIT `9.16s`–`9.39s`) | **`5.65s`–`5.72s`**（Gauche `5.83s` 撃破・`promotions=116`, `dispatches=7,931,157`, `code-bytes=375,175`） | `191,036`–`191,164 KB` / `Swaps: 0` | `bin/ulisp-vm` と `.s` 完全一致 (`MATCH`), `Unbound Symbol`: 0 件 |
| `build/compiler_driver_in.scm` | `17.43s`–`20.03s` | **`10.34s`–`14.29s`** | `193,340`–`195,708 KB` / `Swaps: 0` | `bin/ulisp-vm` と `.s` 完全一致 (`MATCH`) |
| 3 段階 `./ulisp/bootstrap.sh --with-ulisp-jit` (`-j4`) | `17:15.62` (`--with-ulisp-vm`) | **`13:03.43`–`13:42.54`**（Stage 1→2→3 完走・スモーク `42` PASS） | `2,681,532`–`2,721,028 KB` (`~2.6 GB`) / `Swaps: 0` | 全 8 モジュール＋stdlib `.s`/`.o`＋ELF 完全一致（`SHA-256: e737040eed1c41d204621278b009776275054e07a6e2533fb0a06a36facaa893`） |

### 7.2 検証済み品質ゲート

- `make -C ulisp verify_zero_gauche lint_sexpr`: PASS（Gauche 依存 0、388 ファイル全バランス）
- `make -C ulisp test_bytecode_vm`: ALL 4 ステージ PASS
- `make -C ulisp test_bootstrap_diagnostics`: **27 / 27 PASS**（Group 11 の 6 件：外部シンボル・4 MB Nursery・推移 callee＋`set!` 無効化・>19 MB `cons`/`list` アロケート GC 耐性・グローバル参照＋`symbol->string` ライブ更新を含む）
- `make -C ulisp test_r7rs_jit_cng`: **923 / 923 × 全 4 エンジン一致 PASS** + Issue #1063 回帰 4 / 4 PASS
- `make -C ulisp test_interpreter_output_modes test_interpreter_gauche_compat_cli test_interpreter_cli_common test_unified_jit_toggle test_interpreter_stdout_exit test_interpreter_resource_limits test_r7rs_define_macro_loader test_r7rs_aot test_gc_growth test_gc_hybrid test_gc_ephemeron test_gc_profile test_gc_stress test_gc_stats`: **全 PASS**（AOT 1388 テスト含む）
- ルート `make py_compile check_format static_analysis`: **全 PASS**（272 ファイル書式 OK、618 ファイル `mypy --strict` OK）
