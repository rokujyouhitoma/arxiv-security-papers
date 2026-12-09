---
ID: 1071
種別: Feature
優先度: Medium
ステータス: Closed
---

# [FEAT/ENH] ULisp インタプリタ群の stdout アセンブリ混入防止 ＆ (exit 0) プロセス終了保証 (ID: 1071)

## 1. 概要 / Summary

`make -C ulisp bootstrap` の Stage 1 では、実行コマンドの **標準出力 (stdout) 全体がそのままアセンブリ出力（`build/stage1_compiler.s`）として GNU `as` へ渡される**。

全 4 モード（`bin/ulisp-vm`, `bin/ulisp-jit`, `ulisp-jit --no-jit`, `bin/ulisp-cng`）での実測およびソース監査により、以下の具体的な不具合・ギャップが確認された：

1. **R7RS §6.14 `(exit ...)` / `(emergency-exit ...)` の引数・終了コード不適合**（[posix.scm](../../../ulisp/lib/posix.scm#L60-L64)）:
   - `(exit 0)` / `(exit 1)` は `sys-exit` 内で `(flush-output-port)` を行い `eval` 内を含めて終了コード `0` / `1` を返す。
   - 一方、従来の `(define (exit code) (sys-exit code))` は 1 引数固定のため R7RS 標準の 0 引数 `(exit)` でアリティエラーになり、また `(exit #f)` で `rc=11`・`(exit #t)` で `rc=27`（生のタグ付き値）を返していた（期待値は `#f` → `1`、`#t` → `0`）。
2. **`-q` モードの最終式印字 ＆ ホストエラー出力の stdout 混入**（[vm_main.scm](../../../ulisp/driver/vm_main.scm), [jit.scm](../../../ulisp/driver/jit.scm)）:
   - `-q` は式評価テスト（`PASS`, `42` 等）のため最終評価値 `(write res) (newline)` を出力する（例: `(display ".text\n")` の後に `#t` が出力される）。スクリプト末尾が `(exit 0)` へ到達しないケースや戻り値印字を完全抑止したい用途向けに `--script` / `--no-print-result` フラグが必要。
   - ホスト側のエラーメッセージ（`mode='error`, `failed to open file`, `fuel exhausted`）が stdout へ出力されており、`> stage1.s` のパイプ先に混入する恐れがあった（`(current-error-port)` へ分離すべき）。
3. **前処理ローダの静音終了保証**（[r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm)）:
   - `ULISP_LOADER_SILENT=1` 指定時にターゲット完了後のポートフラッシュ＆`(exit 0)` を保証し、`-q` 下でも戻り値印字ゼロにする。

本 Issue では、R7RS §6.14 準拠の `exit` / `emergency-exit` 終了コード正規化、ホストエラーの stderr 分離、`--script` / `--no-print-result` および `ULISP_LOADER_SILENT=1` により、stdout アセンブリ汚染ゼロと確実な終了コード返却を保証する。

---

## 2. セキュリティ要件・エッジケース対策 / Security Requirements & Guards

- **THREAT-1071-1 (CWE-20 / CWE-703 不正終了コード・異常終了の隠蔽防止)**:
  - **脅威**: `(exit #f)` や非整数ステータスが生のタグ値や `0` として OS に返されると、呼び出し元の `bootstrap.sh` / CI が失敗を正常終了と誤認するリスク。
  - **緩和策**: `%normalize-exit-code` で R7RS §6.14 仕様通り `()` / `#t` → `0`、`#f` → `1`、正確整数 → その値（その他非整数 → `1`）へ厳格変換し、失敗終了コードが絶対に `0` に丸められないようにする。
- **THREAT-1071-2 (CWE-116 stdout アセンブリ汚染防止)**:
  - **脅威**: ホストのエラー診断・最終評価値 `#t` / `<unspecified>` が stdout に出力され、`as` に渡るアセンブリファイルを破壊するリスク。
  - **緩和策**: `vm_main.scm` / `jit.scm` のホスト側エラー出力をすべて `(current-error-port)` へ振り向け、`--script` / `--no-print-result` および `ULISP_LOADER_SILENT=1` では最終式の `write` を抑止して `(flush-output-port)` 後に終了する。
- **THREAT-1071-3 (既存 `-q` 回帰テストへのゼロ影響)**:
  - **脅威**: `-q` の通常動作（最終式の `(write res)` 出力）を変更すると既存の R7RS テスト群が壊れるリスク。
  - **緩和策**: `-q` の既存動作は変更せず、`--script` / `--no-print-result` および `ULISP_LOADER_SILENT=1` をオプトインとして追加する。

---

## 3. トレーサビリティ / Traceability

- 関連資料:
  - [1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap.md](1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap.md)
  - [1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md](1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md)
  - [1069-add-sys-primitive-compat-shim-for-r7rs-bootstrap.md](1069-add-sys-primitive-compat-shim-for-r7rs-bootstrap.md)
  - [1070-align-command-line-args-for-loader-based-bootstrap.md](1070-align-command-line-args-for-loader-based-bootstrap.md)
  - [1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md](../1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md)
  - [1063-improve-ulisp-jit-interpreter-r7rs-conformance.md](1063-improve-ulisp-jit-interpreter-r7rs-conformance.md)

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [posix.scm](../../../ulisp/lib/posix.scm)（`%normalize-exit-code` 追加、`exit` / `emergency-exit` の R7RS §6.14 可変長・`#t`/`#f` 正規化対応）
- [x] [vm_main.scm](../../../ulisp/driver/vm_main.scm)（`--script` / `--no-print-result` 追加、ホストエラー出力の `(current-error-port)` 分離）
- [x] [jit.scm](../../../ulisp/driver/jit.scm)（`--script` / `--no-print-result` 追加、ホストエラー・fuel 枯渇診断の `(current-error-port)` 分離、`print-unified-help` 追記）
- [x] [r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm)（`ULISP_LOADER_SILENT=1` / `%dm-silent-mode?` によるフラッシュ＋`(exit 0)` 追加）
- [x] [Makefile](../../../ulisp/Makefile)（`test_interpreter_stdout_exit` ターゲット追加および `.PHONY` 登録）
- [x] [driver.scm](../../../ulisp/compiler/driver.scm)（`-o -` / stdout 出力完了時の `(exit 0)` 終了経路の監査参照）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1071-ensure-clean-stdout-and-exit-in-ulisp-interpreters`

1. **[posix.scm](../../../ulisp/lib/posix.scm) の R7RS §6.14 `exit` / `emergency-exit` 正規化**:
   - `%normalize-exit-code` により `()` / `#t` → `0`、`#f` → `1`、正確整数 → `v` へ変換し、`exit` / `emergency-exit` を可変長 `. args` 対応化。
2. **[vm_main.scm](../../../ulisp/driver/vm_main.scm) と [jit.scm](../../../ulisp/driver/jit.scm) の `--script` / stderr 分離**:
   - `--script` / `--no-print-result` でバナー・統計・最終式の `(write res)` 印字を抑止し、ホスト側エラー・fuel 枯渇メッセージを `(current-error-port)` へ分離。
3. **[r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm) の `ULISP_LOADER_SILENT=1` 対応**:
   - `%dm-silent-mode?` により `r7rs-dm-load-file` 完了後に `(flush-output-port)` ＋ `(exit 0)` を実行。
4. **回帰テスト追加・ビルド・全ゲート検証**:
   - [Makefile](../../../ulisp/Makefile) `test_interpreter_stdout_exit` で全 4 モードの終了コード、`--script`、`ULISP_LOADER_SILENT=1`、および stderr 分離を検証。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] 全 4 モード（`bin/ulisp-vm`, `bin/ulisp-jit`, `ulisp-jit --no-jit`, `bin/ulisp-cng`）で R7RS §6.14 の `(exit)`, `(exit #t)`, `(exit #f)`, `(exit 0)`, `(exit 1)`（`eval` 内含む）が期待通りの終了コードと stdout フラッシュを行うこと
- [x] `--script` / `--no-print-result` および `ULISP_LOADER_SILENT=1` 指定時に stdout へ最終式戻り値・バナー・統計が一切混入せず、ホスト側エラー出力がすべて stderr (`(current-error-port)`) へ送られること
- [x] `make -C ulisp verify_zero_gauche lint_sexpr test_interpreter_stdout_exit test_bytecode_vm test_interpreter_resource_limits test_r7rs_define_macro_loader test_r7rs_jit_cng test_r7rs_aot` および `make py_compile` がすべてエラー 0 件で PASS すること
- [x] ドキュメント内の絶対パスリンクが 0 件・相対リンク切れが 0 件であること

---

## 7. 完了・検証記録 / Completion & Verification Record (2026-12-09)

- **R7RS §6.14 `exit` / `emergency-exit` 正規化** ([posix.scm](../../../ulisp/lib/posix.scm)):
  - `%normalize-exit-code` と可変長 `(exit . args)` / `(emergency-exit . args)` を実装し、`()`/`#t`→`0`、`#f`→`1`、正確整数→値へ正規化。
- **`--script` / `ULISP_LOADER_SILENT=1` ＆ stderr 分離** ([vm_main.scm](../../../ulisp/driver/vm_main.scm), [jit.scm](../../../ulisp/driver/jit.scm), [r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm)):
  - `--script` / `--no-print-result` と `ULISP_LOADER_SILENT=1` で結果値印字ゼロを保証し、ホスト側エラー・fuel 枯渇診断を `(current-error-port)` へ分離。
- **全ゲート検証結果 (2026-12-09)**:
  - `make -C ulisp bin/ulisp-vm bin/ulisp-jit bin/ulisp-cng`: ビルド成功
  - `make -C ulisp verify_zero_gauche lint_sexpr`: PASS（386 ファイル括弧均衡）
  - `make -C ulisp test_interpreter_stdout_exit`: 全 4 モードで `(exit)`/`(exit #t)`/`(exit #f)`/`(exit 0)`/`(exit 1)`（直接・`eval`）、`--script`、`ULISP_LOADER_SILENT=1`、および stderr 分離（stdout 空・stderr 非空・非 0 終了）が全 PASS
  - `make -C ulisp test_bytecode_vm`: `[1/4]`〜`[4/4]` 全 PASS
  - `make -C ulisp test_interpreter_resource_limits`: PASS
  - `make -C ulisp test_r7rs_define_macro_loader`: `[1/6]`〜`[6/6]` 全 PASS
  - `make -C ulisp test_r7rs_jit_cng`: 全 4 モード **923/923 PASS** ＋ Issue #1063/#1065 回帰スイート PASS
  - `make -C ulisp test_r7rs_aot`: `cng --pure-aot` **923/923 PASS** ＋ Issue #1064/#1065 純粋 AOT 回帰スイート PASS
  - `make py_compile`: PASS
