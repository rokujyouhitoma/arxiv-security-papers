---
ID: 1068
種別: Feature
優先度: Medium
ステータス: Closed
---

# [FEAT/ENH] ULisp インタプリタ群のブートストラップ向けリソース上限（VM fuel/stack・CNG スラブ・GC プロファイル）拡張 (ID: 1068)

## 1. 概要 / Summary

`make -C ulisp bootstrap` の Stage 1 において [compiler.scm](../../../ulisp/compiler.scm)（10 万行超のセルフホスティングコンパイラ＋標準入力の AST 全体）を ULisp インタプリタ群（`bin/ulisp-vm`, `bin/ulisp-jit`, `bin/ulisp-cng`）上で実行すると、通常の R7RS テスト（923 件スイート）より桁違いに大きな命令ステップ数・再帰深度・コードキャッシュ容量・ヒープメモリが必要となる。

実コード診断により確認された現行のハードコード上限は以下の通り：
1. **`bin/ulisp-vm` / Tier-0 VM**（[bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm)）:
   - デフォルト命令実行上限 `*vm-default-fuel* = 50000000`
   - オペランドスタック上限 `*vm-max-stack-size* = 16384`（固定定数であり CLI／環境変数から拡張できない）
   - `--fuel` CLI オプション（[vm_main.scm](../../../ulisp/driver/vm_main.scm) / [jit.scm](../../../ulisp/driver/jit.scm)）は正整数のみ受け付け、`unlimited` 指定や `ULISP_VM_FUEL` / `ULISP_VM_MAX_STACK` 環境変数による一括制御が未整備。
2. **`bin/ulisp-cng` / Tier-1 JIT**（[compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm)）:
   - `*cng-max-cache-entries* = 1024`
   - `*cng-max-native-cache-entries* = 256`
   - `*cng-max-code-bytes* = 1048576`（1 MiB）
   - `*cng-max-slab-bytes* = 33554432`（32 MiB）
3. **GC ヒーププロファイル**:
   - `ULISP_GC_PROFILE=compiler` は [140e_x86_runtime_stubs.scm](../../../ulisp/backend/140e_x86_runtime_stubs.scm) および [bootstrap.sh](../../../ulisp/bootstrap.sh) で既に対応済み。本 Issue では `ULISP_GC_PROFILE=compiler` 併用時の十分なヒープヘッドルーム検証と、VM／CNG 側の上限拡張機構の整合を行う。

本 Issue では、セキュリティ上の DoS 防御（デフォルト上限）を維持しつつ、ブートストラップ等の大規模バッチ実行向けに CLI／環境変数による安全な上限拡張・プロファイル切替機構を整備する。

---

## 2. セキュリティ要件・エッジケース対策 / Security Requirements & Guards

- **THREAT-1068-1 (CWE-400 デフォルト DoS 防御の無力化防止)**:
  - **脅威**: 大規模ブートストラップ向けにデフォルト上限を不用意に引き上げ・撤廃すると、通常の信頼できないコード実行時（例: 無限ループ検知）に DoS 防御が失われるリスク。
  - **緩和策**: デフォルト定数（`*vm-default-fuel* = 50000000`, `*vm-max-stack-size* = 16384`, CNG デフォルト上限）は変更せず、明示的な CLI フラグまたは環境変数指定時のみ拡張を許可する。
- **THREAT-1068-2 (CWE-20 / CWE-770 不正・過大パラメータによる OOM／整数異常防止)**:
  - **脅威**: 負数・非整数・`0`・極端な巨大値（例: `ULISP_CNG_MAX_SLAB_BYTES=999999999999`）が渡された際に、異常なメモリ割り当てや未定義動作を起こすリスク。
  - **緩和策**: CLI 引数（`--fuel`, `--max-stack`）および環境変数（`ULISP_VM_FUEL`, `ULISP_VM_MAX_STACK`, `ULISP_CNG_PROFILE`, `ULISP_CNG_MAX_*`）を厳格に検証し、不正値はフェイルクローズ（エラー終了）とし、各上限値にハードキャップ（例: max-stack `<= 1048576`, CNG max-code-bytes `<= 33554432`, CNG max-slab-bytes `<= 268435456`, CNG max-native-cache-entries `<= 8192`）を課す。
- **THREAT-1068-3 (Tier-1 / CNG W^X スラブの解放漏れ・メモリリーク防止)**:
  - **脅威**: スラブ上限拡張後に例外送出やセッション終了が起きた場合、`sys-mmap-32bit` で確保した W^X メモリ領域が解放されずリークするリスク。
  - **緩和策**: 既存の `cng-close-session!` / `sys-munmap` 解放経路が通常終了・例外捕捉の双方で確実に実行されることを回帰テストで確認する。

---

## 3. トレーサビリティ / Traceability

- 関連資料:
  - [1065-implement-r7rs-cond-expand-in-ulisp-vm.md](1065-implement-r7rs-cond-expand-in-ulisp-vm.md)
  - [1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap.md](1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap.md)
  - [1069-add-sys-primitive-compat-shim-for-r7rs-bootstrap.md](../1069-add-sys-primitive-compat-shim-for-r7rs-bootstrap.md) 〜 [1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md](../1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md)（`bootstrap` 統合タスク群）
  - [1063-improve-ulisp-jit-interpreter-r7rs-conformance.md](1063-improve-ulisp-jit-interpreter-r7rs-conformance.md)
  - [1064-improve-ulisp-aot-compiler-r7rs-conformance.md](1064-improve-ulisp-aot-compiler-r7rs-conformance.md)

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm)（`*vm-max-stack-size-box*`・`vm-get-max-stack-size` / `vm-set-max-stack-size!` 導入、`fuel = #f` 無制限実行対応、ハードキャップ検証）
- [x] [vm_main.scm](../../../ulisp/driver/vm_main.scm)（`--max-stack` / `--fuel unlimited` CLI 対応、環境変数 `ULISP_VM_FUEL` / `ULISP_VM_MAX_STACK` フォールバック）
- [x] [jit.scm](../../../ulisp/driver/jit.scm)（`unified-parse-cli-args` への `--max-stack` / `--fuel unlimited` 追加および `ULISP_VM_FUEL` / `ULISP_VM_MAX_STACK` 連携）
- [x] [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm)（`ULISP_CNG_PROFILE=bootstrap` および `ULISP_CNG_MAX_*` 上限オーバーライド・ハードキャップ適用）
- [x] [Makefile](../../../ulisp/Makefile)（`test_bytecode_vm [4/4]` および `test_interpreter_resource_limits` ターゲット追加）
- ※ [bootstrap.sh](../../../ulisp/bootstrap.sh) への最終的なフラグ配線は [Issue #1072](../1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md) と連携する。

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1068-tune-ulisp-interpreter-resource-limits-for-bootstrap`

1. **[bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm) の VM fuel / stack 設定拡張**:
   - `*vm-hard-max-stack-size* = 1048576` と `*vm-max-stack-size-box*`（初期値 `*vm-max-stack-size* = 16384`）を導入し、`vm-get-max-stack-size` / `vm-set-max-stack-size!` を提供する（`512 <= n <= *vm-hard-max-stack-size*` を検証し、範囲外はエラー送出）。
   - `%vm-ensure-stack!` が `*vm-max-stack-size*` の代わりに `(vm-get-max-stack-size)` を参照するよう更新する。
   - `fuel-box` の値が `#f` の場合は無制限モード（fuel デクリメント／`%vm-fuel-exhausted!` をスキップ）として動作するよう `vm-execute-proto-with-env` を拡張する。デフォルト（`*vm-default-fuel* = 50000000`）は変更しない。
2. **[vm_main.scm](../../../ulisp/driver/vm_main.scm) および [jit.scm](../../../ulisp/driver/jit.scm) の CLI / 環境変数パース統合**:
   - `--fuel <N|unlimited>` および `--max-stack <N>`（`--max-stack=<N>` 含む）をサポートし、未指定時は環境変数 `ULISP_VM_FUEL` / `ULISP_VM_MAX_STACK` を参照する（CLI 指定が環境変数より優先）。
   - 非整数・0 以下・ハード上限超過時はエラーメッセージを表示して `exit 1`（フェイルクローズ）とする。
3. **[compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm) の CNG キャッシュ・スラブ上限プロファイル化**:
   - 現在の定数 `*cng-max-cache-entries*` / `*cng-max-native-cache-entries*` / `*cng-max-code-bytes*` / `*cng-max-slab-bytes*` を、プロファイル参照ヘルパー経由（`*cng-max-cache-entries-box*` 等）へ変換する。
   - `ULISP_CNG_PROFILE=bootstrap` 指定時は大容量バッチ用プロファイル（cache `4096`, native cache `4096`, code bytes `16777216` [16 MiB], slab bytes `134217728` [128 MiB]）を適用し、さらに個別環境変数 `ULISP_CNG_MAX_CACHE_ENTRIES` / `ULISP_CNG_MAX_NATIVE_CACHE_ENTRIES` / `ULISP_CNG_MAX_CODE_BYTES` / `ULISP_CNG_MAX_SLAB_BYTES` による上書きを許可する（すべてハードキャップ範囲内で検証・制限）。
4. **回帰テスト追加・ビルド・全ゲート検証**:
   - `ulisp/Makefile`（`test_bytecode_vm [4/4]` および `test_interpreter_resource_limits`）で検証。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] デフォルトの CWE-400 防御（`*vm-default-fuel* = 50000000`, `*vm-max-stack-size* = 16384`, `--fuel 200` 無限ループ停止、CNG デフォルト上限）が維持されていること
- [x] `--fuel <N|unlimited>`, `--max-stack <N>`, `ULISP_VM_FUEL`, `ULISP_VM_MAX_STACK`, `ULISP_CNG_PROFILE=bootstrap`, `ULISP_CNG_MAX_*` が動作し、不正値・ハード上限超過がフェイルクローズ（非ゼロ終了／エラー送出）されること
- [x] 深再帰（> 16384 スタック / > 4096 呼び出し深度）および大容量ステップのワークロードが、拡張フラグ／プロファイル指定により `bin/ulisp-vm`・`bin/ulisp-jit`・`bin/ulisp-cng` でエラー無しで完走できること
- [x] `make -C ulisp verify_zero_gauche lint_sexpr test_bytecode_vm test_interpreter_resource_limits test_r7rs_define_macro_loader test_r7rs_jit_cng test_r7rs_aot` および `make py_compile` がすべてエラー 0 件で PASS すること
- [x] ドキュメント内の絶対パスリンクが 0 件・相対リンク切れが 0 件であること

---

## 7. 完了・検証記録 / Completion & Verification Record (2026-12-09)

- **VM 上限拡張・無制限 fuel** ([bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm)):
  - `*vm-hard-max-stack-size* = 1048576` / `*vm-hard-max-call-depth* = 262144` を導入し、`vm-set-max-stack-size!` でスタック＆コール深度上限を安全に拡張可能化。`fuel = #f` による無制限モードを `vm-execute-proto-with-env` 全分岐でサポートしつつデフォルト `*vm-default-fuel* = 50000000` / `*vm-max-stack-size* = 16384` を維持。
- **CLI / 環境変数統合** ([vm_main.scm](../../../ulisp/driver/vm_main.scm), [jit.scm](../../../ulisp/driver/jit.scm)):
  - `--max-stack <N>`, `--fuel <N|unlimited>`, `ULISP_VM_FUEL`, `ULISP_VM_MAX_STACK` を実装し、範囲外・非整数指定に対するフェイルクローズ (`exit 1`) を保証。
- **CNG プロファイル & ハードキャップ** ([compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm)):
  - `cng-apply-env-limits!` にて `ULISP_CNG_PROFILE=bootstrap` および `ULISP_CNG_MAX_*` による bounded 上書きを実装。
- **全ゲート検証結果 (2026-12-09)**:
  - `make -C ulisp bin/ulisp-vm bin/ulisp-jit bin/ulisp-cng`: ビルド成功
  - `make -C ulisp verify_zero_gauche lint_sexpr`: PASS（386 ファイル括弧均衡）
  - `make -C ulisp test_bytecode_vm`: `[1/4]`〜`[4/4]` 全 PASS（`--fuel -1` / `--max-stack 0` / `--max-stack 99999999` / `ULISP_VM_MAX_STACK=bad` のフェイルクローズ、デフォルト深再帰停止、`--max-stack 65536 --fuel unlimited` / `ULISP_VM_*` 深さ 5000 完走 `5000`）
  - `make -C ulisp test_interpreter_resource_limits`: PASS（`ULISP_GC_PROFILE=compiler` + `ULISP_CNG_PROFILE=bootstrap`, 不正プロファイル/スラブ超過フェイルクローズ, `ulisp-jit --mode=tiered --tier1-threshold 999999` 深さ 5000 完走 `5000`）
  - `make -C ulisp test_r7rs_define_macro_loader`: `[1/5]`〜`[5/5]` 全 PASS
  - `make -C ulisp test_r7rs_jit_cng`: 全 4 モード **923/923 PASS** ＋ Issue #1063/#1065 回帰スイート PASS
  - `make -C ulisp test_r7rs_aot`: `cng --pure-aot` **923/923 PASS** ＋ Issue #1064/#1065 純粋 AOT 回帰スイート PASS
  - `make py_compile`: PASS
