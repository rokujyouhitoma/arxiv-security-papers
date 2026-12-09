---
ID: 1073
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-09
---

# [FEAT/ENH] ULisp インタプリタ群の共通 CLI パーサ統合 ＆ 基本オプション仕様統一 (ID: 1073)

## 1. 概要 / Summary

現在、ULisp インタプリタ群の CLI パーサは [vm_main.scm](../../../ulisp/driver/vm_main.scm)（`%vm-parse-cli-args`）と [jit.scm](../../../ulisp/driver/jit.scm)（`unified-parse-cli-args`）に別々実装されており、以下の仕様乖離と重複が存在していた：

1. `-h` / `--help` が `bin/ulisp-vm` に未実装（ファイル名として扱われてしまっていた）。
2. `-V` / `--version` が全バイナリ（`bin/ulisp-vm`, `bin/ulisp-jit`, `bin/ulisp-cng`）で未実装（参考: [driver.scm](../../../ulisp/compiler/driver.scm#L547-L549) は `2.0` 表記）。
3. 未知の `-*` / `--*` オプションが `ulisp-vm` ではエラーにならず入力ファイル名として解釈され、タイポ時に `failed to open file` となっていた。
4. `--fuel 0` が `ulisp-jit` では無制限（`#f`）となる一方、`ulisp-vm` ではエラーとなり仕様が食い違っていた。
5. `--max-stack`, `--fuel`, `--script` / `--no-print-result`, `--`, 最初の位置引数 `<file>` での解析打ち切り、環境変数フォールバック（`ULISP_VM_FUEL` / `ULISP_VM_MAX_STACK`）等のロジックが 2 箇所に重複していた。

本 Issue（Phase 1）では、既存の後方互換性を維持しつつ共通 CLI パーサ [cli_common.scm](../../../ulisp/driver/cli_common.scm) を新設し、全バイナリで基本オプション・バリデーション・エラーハンドリングを統一した。

---

## 2. セキュリティ要件・エッジケース対策 / Security Requirements & Guards

- **THREAT-1073-1 (CWE-20 / CWE-88 未知オプションのファイル誤認防止 ＆ 引数境界保護)**:
  - **脅威**: `bin/ulisp-vm` へ誤ったフラグ（例: `--unknown-flag`）を渡した際に入力ファイル名として扱われ誤動作したり、逆にスクリプト後ろ側のフラグをホストが誤拒否するリスク。
  - **緩和策**: [cli_common.scm](../../../ulisp/driver/cli_common.scm) の共通パーサで 1 文字超かつ `-` 始まりの未知オプションを全バイナリ共通で stderr 出力＋`exit 1`（フェイルクローズ）としつつ、`--` および最初の位置引数 `<file>` 出現時点で即座にホストオプション解析を打ち切る。
- **THREAT-1073-2 (CWE-400 共通リソース上限バリデーションの単一情報源化)**:
  - **脅威**: VM と JIT で `--fuel` / `--max-stack` や `ULISP_VM_*` の検証ロジックが別々だと、負数・非整数・上限超過のチェック漏れが生じるリスク。
  - **緩和策**: `cli-parse-fuel-str`（`0` / `unlimited` → `#f`、正整数 → `n`、負数・非整数は拒否）と `cli-parse-max-stack-str`（`512..*vm-hard-max-stack-size*`）を [cli_common.scm](../../../ulisp/driver/cli_common.scm) へ集約した。
- **THREAT-1073-3 (既存 CLI・全 923 R7RS テストへのゼロ回帰)**:
  - **脅威**: パーサ統合により既存のフラグ（`--verify-only`, `--mode=`, `--no-jit`, `--pure-aot`, `--tier1-threshold`, `-q`, `--script`, `-e`, `-`）が壊れるリスク。
  - **緩和策**: 既存の全ターゲット（`test_bytecode_vm`, `test_interpreter_resource_limits`, `test_interpreter_stdout_exit`, `test_r7rs_define_macro_loader`, `test_r7rs_jit_cng`, `test_r7rs_aot`）を無劣化でパスさせた。

---

## 3. トレーサビリティ / Traceability

- 関連資料:
  - [1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md](1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md)
  - [1070-align-command-line-args-for-loader-based-bootstrap.md](1070-align-command-line-args-for-loader-based-bootstrap.md)
  - [1071-ensure-clean-stdout-and-exit-in-ulisp-interpreters.md](1071-ensure-clean-stdout-and-exit-in-ulisp-interpreters.md)
  - [1074-add-gauche-compat-cli-options-and-auto-command-line-shift.md](../1074-add-gauche-compat-cli-options-and-auto-command-line-shift.md)
  - [1075-standardize-ulisp-interpreter-default-output-and-stats-modes.md](../1075-standardize-ulisp-interpreter-default-output-and-stats-modes.md)

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [cli_common.scm](../../../ulisp/driver/cli_common.scm)（新規: 共通 CLI パーサ、ヘルプ・バージョン表示、環境変数／数値上限バリデータ）
- [x] [vm_main.scm](../../../ulisp/driver/vm_main.scm)（`cli-parse-interpreter-args` への移行、`-h`/`--help`・`-V`/`--version`・未知 `-*` オプション拒否・`--fuel 0` 統一）
- [x] [jit.scm](../../../ulisp/driver/jit.scm)（`cli-parse-interpreter-args` への移行、`-V`/`--version` 追加、重複パーサ削除）
- [x] [Makefile](../../../ulisp/Makefile)（`build/ulisp_vm_combined.scm` および `build/ulisp_jit_combined.scm` への `driver/cli_common.scm` 組み込み、`test_interpreter_cli_common` ターゲット追加）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1073-unify-ulisp-interpreter-cli-parser-and-core-options`（検証済みワークスペース上での統合実装・`main` へコミット）

1. **`ulisp/driver/cli_common.scm` の新規作成**:
   - 共有文字列・エラー出力ヘルパ（`cli-str-starts-with?`, `cli-str-ends-with?`, `cli-stderr-line`, `cli-default-unified-mode`）
   - 共通バリデータ（`cli-parse-pos-int-str`, `cli-parse-fuel-str`, `cli-parse-max-stack-str`, `cli-parse-mode-str`）
   - 統合パーサ `cli-parse-interpreter-args`（9 要素オプションベクタ `cli-make-opts` / `cli-opts-*` アクセサ）
   - 共通ヘルプ／バージョン表示（`cli-print-vm-help`, `cli-print-unified-help`, `cli-print-version`）
2. **[vm_main.scm](../../../ulisp/driver/vm_main.scm) のリファクタリング**:
   - 重複パーサ／バリデータを削除し、`cli-parse-interpreter-args`（`kind='vm`）へ委譲。
3. **[jit.scm](../../../ulisp/driver/jit.scm) のリファクタリング**:
   - 重複パーサ／ヘルプ／バリデータを削除し、`cli-parse-interpreter-args`（`kind='unified`）へ委譲。
4. **[Makefile](../../../ulisp/Makefile) 統合・ビルド・全ゲート検証**:
   - `build/ulisp_vm_combined.scm` / `build/ulisp_jit_combined.scm` / `lint_sexpr` へ `driver/cli_common.scm` を追加し、`test_interpreter_cli_common` を実装。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] 共通 CLI パーサ [cli_common.scm](../../../ulisp/driver/cli_common.scm) により [vm_main.scm](../../../ulisp/driver/vm_main.scm) と [jit.scm](../../../ulisp/driver/jit.scm) の重複パース処理が統合されていること
- [x] `bin/ulisp-vm`, `bin/ulisp-jit`, `bin/ulisp-cng` すべてで `-h`/`--help`・`-V`/`--version`・未知 `-*` オプション拒否（stderr + 非 0 終了 + stdout 空）・`--fuel 0|unlimited|<N>`・`--max-stack <N>`・`--script`・`--` が同一仕様で動作すること
- [x] `make -C ulisp verify_zero_gauche lint_sexpr test_interpreter_cli_common test_unified_jit_toggle test_interpreter_stdout_exit test_interpreter_resource_limits test_bytecode_vm test_r7rs_define_macro_loader test_r7rs_jit_cng test_r7rs_aot` および `make py_compile` がすべてエラー 0 件で PASS すること
- [x] ドキュメント内の絶対パスリンクが 0 件・相対リンク切れが 0 件であること

---

## 7. 完了証跡 / Completion Evidence

- **ビルド**: `make -C ulisp bin/ulisp-vm bin/ulisp-jit bin/ulisp-cng` — 0 エラー完了。
- **統一 CLI 回帰 (`test_interpreter_cli_common`)**: 全 4 モード（`bin/ulisp-vm`, `bin/ulisp-jit`, `bin/ulisp-jit --no-jit`, `bin/ulisp-cng`）で `-h`/`--help`, `-V`/`--version`, `--unknown-opt-1073` 拒否, `--fuel 0`/`--fuel unlimited`/`--fuel -1`, `--max-stack 100`, スクリプト位置境界 `--unknown-script-flag` が PASS。
- **統合回帰ゲート**:
  - `verify_zero_gauche`: PASS
  - `lint_sexpr`: 388 ファイル全 PASS
  - `test_unified_jit_toggle`, `test_interpreter_stdout_exit`, `test_interpreter_resource_limits`, `test_bytecode_vm`, `test_r7rs_define_macro_loader`: 全 PASS
  - `test_r7rs_jit_cng`: 4 モード全 **923/923 PASS**（0 FAIL / 0 ERROR / 0 TIMEOUT）＋ Issue #1063 回帰 PASS
  - `test_r7rs_aot`: Pure-AOT **923/923 PASS** ＋ Issue #1064 回帰 PASS
  - `make py_compile`: PASS
