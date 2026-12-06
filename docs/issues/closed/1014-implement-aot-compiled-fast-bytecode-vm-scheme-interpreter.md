---
ID: 1014
種別: Feature
優先度: High
ステータス: Closed (Done)
---

# [FEAT/ENH] DSN-33-43 Phase I5-2: AOT 化された高速バイトコード VM 型 Scheme インタプリタの実装および二系統比較評価 (ID: 1014)

## 1. 概要 / Summary
ULisp コンパイラと同じフロントエンド（リーダー・マクロ展開・脱糖・スコープ解決）からコンパクトなバイトコード列を生成するコンパイラと、ULisp AOT コンパイラ自身によりネイティブ ELF バイナリ化された高速バイトコード VM 型 Scheme インタプリタ／REPL（`bin/ulisp-vm`）を実装した。あわせて、[Issue #1013](1013-implement-in-memory-compile-and-go-scheme-interpreter.md) / [Issue #1023](1023-build-ulisp-cng-binary-and-native-mmap-execution.md) / [Issue #1024](1024-align-ulisp-cng-jit-with-aot-stdlib-and-r7rs-conformance.md) の Compile-and-Go 型（`bin/ulisp-cng`）およびメタトレーシング JIT 型（`bin/ulisp-jit`）との間で、起動レイテンシ・スループット・メモリ使用量（RSS）・R7RS 適合率・Differential Testing 一致率の定量比較評価を完了した。

---

## 2. トレーサビリティ / Traceability
- 関連資料:
  - [DSN-33-43 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§8.1, §9, §10)
  - [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)
  - [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md)
- 関連 Issue:
  - [#1013](1013-implement-in-memory-compile-and-go-scheme-interpreter.md) (Compile-and-Go 設計基盤)
  - [#1023](1023-build-ulisp-cng-binary-and-native-mmap-execution.md) (`bin/ulisp-cng` W^X ネイティブ実行)
  - [#1024](1024-align-ulisp-cng-jit-with-aot-stdlib-and-r7rs-conformance.md) (`ulisp_stdlib` リンク・R7RS 整合基盤)
  - [#1025](../1025-unify-r7rs-frontend-with-explicit-env-for-aot-cng-ssot.md) (共通 R7RS フロントエンド SSOT Phase 1)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [bytecode_isa.scm](../../../ulisp/vm/bytecode_isa.scm)（コンパクトバイトコード命令セット 0..31・定数プール仕様・静的検証器 `verify-bytecode-proto`・ホワイトリストテーブル）
- [x] [bytecode_compiler.scm](../../../ulisp/vm/bytecode_compiler.scm)（R7RS Scheme → 検証済みバイトコードチャンクコンパイラ）
- [x] [bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm)（SSA named-`let` ディスパッチ・O(1) 末尾呼び出し・`gcache`・Fuel/スタック制限・ホスト `ulisp_stdlib` ブリッジ）
- [x] [vm_main.scm](../../../ulisp/driver/vm_main.scm)（`bin/ulisp-vm` スタンドアロン CLI / REPL ドライバ）
- [x] [test_bytecode_vm.scm](../../../ulisp/tests/test_bytecode_vm.scm) / [test_bytecode_vm_verifier.scm](../../../ulisp/tests/test_bytecode_vm_verifier.scm)（E2E 機能・末尾再帰・静的検証器セキュリティテスト）
- [x] [Makefile](../../../ulisp/Makefile)（`bin/ulisp-vm` ビルド、`test_bytecode_vm`、`test_r7rs_vm_cng` ターゲット追加）
- [x] [run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py)（`--include-vm` / 3系統 Differential Testing 対応）
- [x] [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)（起動レイテンシ・ベンチマーク比較・RSS・バイナリサイズ記録）
- [x] [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md)（3系統 R7RS 適合率比較記録）
- [x] [DSN-33-43](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)（§8.1 Phase I5 完了反映・§9.6 実測追記）

---

## 4. 脅威モデルと実装方針 / Threat Model & Implementation Plan
Target Branch: `feat/1014-aot-fast-bytecode-vm-scheme-interpreter`

### 4.1 セキュリティ要件・脅威ベクトルと緩和策
1. **無限ループ／スタック枯渇 DoS（CWE-400）**: `*vm-default-fuel*`（CLI `--fuel` 指定可）、`*vm-max-call-depth*`（`4096`）、`*vm-max-stack-size*`（`16384`）を設け、超過時は決定論的に停止・エラー報告。
2. **不正バイトコードによる領域外参照（CWE-125 / CWE-787）**: `verify-bytecode-proto` により実行前に命令境界・PC ジャンプ先・定数インデックス・ローカルスロット・ネスト `proto` を全検証。
3. **非公開ホストシンボル／プリミティブ不正呼出（CWE-829）**: `*vm-prim-names*` ホワイトリスト＋インデックス範囲検査により不正プリミティブ呼出を遮断。

---

## 5. 完了条件 / Success Criteria (DoD)
- [x] `make -C ulisp bin/ulisp-vm` が Gauche 非依存の ULisp AOT ビルドで成功する（バイナリサイズ `1.3 MB`）。
- [x] `make -C ulisp test_bytecode_vm`（静的検証器 10/10＋E2E 機能テスト＋`--fuel 200` DoS 停止）および `make -C ulisp lint_sexpr verify_zero_gauche` が 100% PASS。
- [x] [r7rs_tests.scm](../../../ilisp/tests/r7rs_tests.scm)（923 件・`make -C ulisp test_r7rs_vm_cng`）にて `bin/ulisp-vm` **`695/923` (75.3%) PASS (`3.96 s`)** を達成し、`bin/ulisp-cng` (`608/923`)・`bin/ulisp-jit` (`566/923`) との 3 系統差分評価を完了。
- [x] 4 種ベンチマーク（Cold CLI `1.113` / `1.176` / `1.528` / `2.608 ms`）・Cold 起動レイテンシ (`1.030 ms`)・RSS (`13,732 KB`) を計測し、[ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)・[ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md)・[DSN-33-43](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) に記録。
