---
ID: 1069
種別: Feature
優先度: Medium
ステータス: Closed
---

# [FEAT/ENH] compiler/driver.scm の sys-* 低レベルプリミティブに対する R7RS 標準互換シム整備 (ID: 1069)

## 1. 概要 / Summary

[compiler.scm](../../../ulisp/compiler.scm)（特に [driver.scm](../../../ulisp/compiler/driver.scm) および [helpers.scm](../../../ulisp/compiler/helpers.scm)）のコード監査により、R7RS-small 準拠の ULisp インタプリタ群（`bin/ulisp-jit`, `bin/ulisp-cng`, `bin/ulisp-vm`）で実行する際に問題となる `sys-*` 低レベル OS プリミティブが以下の通り特定された：

1. **`sys-getenv`**（`driver.scm:78,1003,1023`, `helpers.scm:2296`）:
   - [helpers.scm](../../../ulisp/compiler/helpers.scm)（2296 行）にホスト用スタブ `(define (sys-getenv name) #f)` が定義されているが、常に `#f` を返すため `ULISP_STDLIB` / `ULISP_STDLIB_MACROS` / `ULISP_BENCH_PASSES` の各環境変数が認識されない（R7RS 標準の `get-environment-variable` へ委譲する必要がある。なお [posix.scm](../../../ulisp/lib/posix.scm)（424 行）の `get-environment-variable` は `sys-environ-ptr` を直接走査するため、`sys-getenv` との循環再帰リスクはゼロ）。
2. **`sys-open` / `sys-close` / `sys-dup2`**（`driver.scm:964-980` `open-and-redirect-output-file!` および `985-1003` `file-readable?`）:
   - R7RS 評価環境（[eval.scm](../../../ulisp/lib/eval.scm)）には未定義のため、未束縛変数エラーとなる。
3. **`sys-chmod` / `sys-unlink`**（`driver.scm:1563`, `helpers.scm:861-867` `compiler-abort-and-cleanup!`）:
   - 実装箇所では `(procedure? sys-chmod)` / `(procedure? sys-unlink)` でガードされているが、R7RS-small 環境では未束縛シンボルを `(procedure? sym)` へ渡した時点で `unbound variable` エラーとなる。またクリーンアップ時の `sys-unlink` は R7RS 標準 `delete-file` で代替可能。
4. **`sys-clock-gettime-monotonic`**（`helpers.scm:2286`）:
   - ポータブルな `(cons 0 0)` スタブが既に存在する。

本 Issue では、[helpers.scm](../../../ulisp/compiler/helpers.scm) / [driver.scm](../../../ulisp/compiler/driver.scm) に R7RS 標準手続きへのフォールバックを追加しつつ（ネイティブ AOT `bin/ulisp-boot` の `sys-*` 挙動および Gauche 0.9.15 互換性を完全に維持）、[r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm) 側のコンパイラホスト互換シム（`ULISP_LOADER_COMPAT=1` 等）を整備する。

---

## 2. セキュリティ要件・エッジケース対策 / Security Requirements & Guards

- **THREAT-1069-1 (CWE-22 / エラー時クリーンアップ整合性)**:
  - **脅威**: `sys-unlink` 未束縛による異常終了、または失敗出力ファイル削除時の二次例外により、コンパイラの一次エラー診断が隠蔽されるリスク。
  - **緩和策**: `compiler-abort-and-cleanup!` で `delete-file` フォールバックを `guard`（または `file-exists?` 確認＋例外保護）で囲み、一次エラーの報告を確実に維持する。
- **THREAT-1069-2 (Fail-Closed on Unsupported `-o <file>` Redirection)**:
  - **脅威**: POSIX `sys-dup2` を持たない純 R7RS ホストで `-o <file>` 出力が指定された際、誤って標準出力へアセンブリを垂れ流し不完全な成果物や空出力ファイルを生むリスク。
  - **緩和策**: `open-and-redirect-output-file!` 実行時に `sys-open` / `sys-dup2` / `sys-close` が利用できない場合は、`open-output-file` 等（利用可能な場合）または明確な診断メッセージを出して `compiler-abort-and-cleanup! 1` でフェイルクローズする。
- **THREAT-1069-3 (ネイティブ AOT `bin/ulisp-boot` へのゼロ回帰)**:
  - **脅威**: [helpers.scm](../../../ulisp/compiler/helpers.scm) 側のスタブ変更がセルフホスティング `bin/ulisp-boot`（[posix.scm](../../../ulisp/lib/posix.scm) のネイティブ syscall 群）を上書き・阻害したり、Gauche 0.9.15 のビルド・テストを壊すリスク。
  - **緩和策**: `(cond-expand (ulisp ...))` およびコンパイル・結合順序の整合を保ち、`verify_zero_gauche`・`test_all_passes`・`bootstrap` 系ターゲットの無劣化を確認する。

---

## 3. トレーサビリティ / Traceability

- 関連資料:
  - [1065-implement-r7rs-cond-expand-in-ulisp-vm.md](1065-implement-r7rs-cond-expand-in-ulisp-vm.md)
  - [1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap.md](1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap.md)
  - [1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md](1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md)
  - [1070-align-command-line-args-for-loader-based-bootstrap.md](../1070-align-command-line-args-for-loader-based-bootstrap.md) 〜 [1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md](../1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md)（`bootstrap` 統合タスク群）
  - [1064-improve-ulisp-aot-compiler-r7rs-conformance.md](1064-improve-ulisp-aot-compiler-r7rs-conformance.md)

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [helpers.scm](../../../ulisp/compiler/helpers.scm)（`sys-getenv` の R7RS 委譲、`compiler-abort-and-cleanup!` の `delete-file` フォールバック＋二次例外保護、`compiler.scm` 再生成含む）
- [x] [driver.scm](../../../ulisp/compiler/driver.scm)（`file-readable?` の `open-input-file` フォールバック、`open-and-redirect-output-file!` の POSIX/`sys-dup2` 有無ガード）
- [x] [r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm)（R7RS ホスト互換プレリュード `ULISP_LOADER_COMPAT=1` / `%dm-install-compat-shims!`: Issue #1067 で配線済み）
- [x] [eval.scm](../../../ulisp/lib/eval.scm)（必要手続きのエクスポート整合確認）
- [x] [test_r7rs_sys_compat_shim.scm](../../../ulisp/tests/test_r7rs_sys_compat_shim.scm)（`sys-*` シム・クリーンアップ二次例外保護・`-o` フェイルクローズの回帰テスト拡充）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1069-add-sys-primitive-compat-shim-for-r7rs-bootstrap`

1. **[helpers.scm](../../../ulisp/compiler/helpers.scm) のスタブ強化（Gauche 0.9.15 互換維持）**:
   - `sys-getenv`: `(if (procedure? get-environment-variable) (get-environment-variable name) #f)`（または `cond-expand` による安全委譲）へ更新。
   - `compiler-abort-and-cleanup!`: `sys-unlink` が手続きでなければ `(if (file-exists? out) (delete-file out))`（`guard` 保護付き）にフォールバック。
2. **[driver.scm](../../../ulisp/compiler/driver.scm) の I/O 互換化**:
   - `file-readable?`: `(procedure? sys-open)` かつ `(procedure? sys-close)` が真なら従来の `sys-open` 経路を使い、そうでなければ `(guard (ex (else #f)) (let ((p (open-input-file path))) (if p (begin (close-input-port p) #t) #f)))` で可読性判定を行う。
   - `open-and-redirect-output-file!`: `(and (procedure? sys-open) (procedure? sys-dup2) (procedure? sys-close))` が偽のホスト環境で `cli-out-file` が指定された場合、`display-stderr` で明示エラーを報告して `compiler-abort-and-cleanup! 1` でフェイルクローズさせる（または `-` / stdout 出力のみを許可）。
3. **[r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm) へのホスト互換シム追加**:
   - `ULISP_LOADER_COMPAT=1`（または自動プリロードオプション）指定時、`env` に `sys-open`=`#f`, `sys-close`=`#f`, `sys-dup2`=`#f`, `sys-chmod`=`#f`, `sys-unlink`=`delete-file`, `sys-getenv`=`get-environment-variable`, `%make-vector`=`(lambda (n) (make-vector n #f))` を設定し、`compiler.scm` 互換モードで未束縛エラーを防ぐ（通常モード `ULISP_LOADER_COMPAT` 未設定時は R7RS 環境を汚染しない）。
4. **コンパイラ再結合 ＆ テスト検証**:
   - `make -C ulisp compiler.scm` で [compiler.scm](../../../ulisp/compiler.scm) を再生成する。
   - [test_r7rs_sys_compat_shim.scm](../../../ulisp/tests/test_r7rs_sys_compat_shim.scm) に以下を追加検証する：
     - (a) 非 POSIX ホストにおける `-o <file>` リダイレクト時（`open-and-redirect-output-file!`）のフェイルクローズ挙動（stdout への無言漏れ出し防止）。
     - (b) `sys-unlink` / `delete-file` が二次例外を送出した場合でも `compiler-abort-and-cleanup!` 相当のクリーンアップ経路が例外安全に処理を終えること。
   - `make -C ulisp verify_zero_gauche lint_sexpr test_all_passes test_r7rs_define_macro_loader test_bytecode_vm test_r7rs_jit_cng test_r7rs_aot` および `make py_compile` を実行・全 PASS を確認する。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] [driver.scm](../../../ulisp/compiler/driver.scm) および [helpers.scm](../../../ulisp/compiler/helpers.scm) が使用する `sys-getenv` / `sys-open` / `sys-close` / `sys-dup2` / `sys-chmod` / `sys-unlink` が、ULisp インタプリタ群（ローダ互換シム経由含む）で `unbound variable` 無しに安全解決・フォールバックまたはフェイルクローズ動作すること
- [x] `ULISP_LOADER_COMPAT=1` 等を用いた互換テスト（[test_r7rs_sys_compat_shim.scm](../../../ulisp/tests/test_r7rs_sys_compat_shim.scm)、`-o` フェイルクローズおよびクリーンアップ二次例外保護含む）が `bin/ulisp-vm`, `bin/ulisp-jit`, `ulisp-jit --no-jit`, `bin/ulisp-cng` 全 4 モードで PASS すること
- [x] `make -C ulisp compiler.scm` が最新で、`make -C ulisp verify_zero_gauche lint_sexpr test_all_passes test_r7rs_define_macro_loader test_bytecode_vm test_r7rs_jit_cng test_r7rs_aot` および `make py_compile` に退行ゼロ（全 PASS）であること
- [x] ドキュメント内の絶対パスリンクが 0 件・相対リンク切れが 0 件であること

---

## 7. 完了・検証記録 / Completion & Verification Record (2026-12-09)

- **R7RS 標準フォールバック＆ガード実装** ([helpers.scm](../../../ulisp/compiler/helpers.scm), [driver.scm](../../../ulisp/compiler/driver.scm), [compiler.scm](../../../ulisp/compiler.scm)):
  - `sys-getenv` を `get-environment-variable` へ委譲し、`compiler-abort-and-cleanup!` の `sys-unlink` / `delete-file` 削除処理を `guard (ex (else #f))` で保護。
  - `file-readable?` へ `open-input-file` フォールバックを追加し、`open-and-redirect-output-file!` で非 POSIX ホストの `-o <file>` リダイレクトを `compiler-abort-and-cleanup! 1` でフェイルクローズ化。
- **回帰テスト拡充** ([test_r7rs_sys_compat_shim.scm](../../../ulisp/tests/test_r7rs_sys_compat_shim.scm)):
  - セクション 1〜7（`sys-getenv`, `file-readable?`, `sys-unlink` 冪等性, `sys-chmod` / 非 POSIX 検出, `%make-vector`, `-o` リダイレクトフェイルクローズ, クリーンアップ二次例外保護）を全 4 モードで PASS。
- **全ゲート検証結果 (2026-12-09)**:
  - `make -C ulisp compiler.scm`: 最新整合確認
  - `make -C ulisp verify_zero_gauche lint_sexpr`: PASS（386 ファイル括弧均衡）
  - `make -C ulisp test_all_passes`: **1035/1035 PASS** (0 Failed)
  - `make -C ulisp test_r7rs_define_macro_loader`: `[1/5]`〜`[5/5]`（`sys-*` 互換シム全 4 モード含む）全 PASS
  - `make -C ulisp test_bytecode_vm`: `[1/4]`〜`[4/4]` 全 PASS
  - `make -C ulisp test_r7rs_jit_cng`: 全 4 モード **923/923 PASS** ＋ Issue #1063/#1065 回帰スイート PASS
  - `make -C ulisp test_r7rs_aot`: `cng --pure-aot` **923/923 PASS** ＋ Issue #1064/#1065 純粋 AOT 回帰スイート PASS
  - `make py_compile`: PASS
