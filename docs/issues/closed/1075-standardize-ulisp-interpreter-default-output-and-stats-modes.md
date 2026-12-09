---
ID: 1075
種別: Feature
優先度: Low
ステータス: Closed (Done)
完了日: 2026-12-09
---

# [FEAT/ENH] ULisp インタプリタ群の標準出力モード整理（サイレント既定・-p/--print-result・--stats stderr 化・-q 移行） (ID: 1075)

## 1. 概要 / Summary

従来、ULisp インタプリタ群（`bin/ulisp-vm`, `bin/ulisp-jit`, `bin/ulisp-cng`）の標準出力仕様は一般的な Scheme / スクリプト処理系（Gauche / Chibi-Scheme / Guile / Python）と逆転していた：

- **従前の状態**: デフォルト実行でバナー・統計・`=> Result: <val>` が stdout へ印字され、`-q` を付けると最終式の戻り値 `(write res)` のみが出力され、完全サイレント実行には `--script` が必要だった。また Gauche における `-q`（初期化ファイル抑止）と意味が衝突していた。
- **達成目標（Phase 3）**:
  1. **ファイル／スクリプト実行のデフォルトをサイレント化**: stdout はプログラム自身の出力専用とし、バナーや最終式の戻り値を勝手に印字しない。
  2. **`-p` / `--print-result` の導入**: 最終式の評価値を `(write res)` ＋改行で stdout へ出力する明示オプション（ワンライナー `-e` やテストランナー向け）を追加。
  3. **`--stats` / `-v` の stderr 出力化**: バナーや JIT/CNG/VM 統計情報を stdout ではなく stderr (`(current-error-port)`) へ出力し、パイプライン汚染を構造的に防止。
  4. **`-q` の移行完了**: [Makefile](../../../ulisp/Makefile) 内の **61 箇所** および [run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py) 内の **5 箇所**（L243, L253, L405, L418, L424）の旧 `-q` 依存を `-p` / サイレント既定へ全面移行し、`-q` を Gauche 互換 no-init-file no-op へ統一した。

---

## 2. セキュリティ要件・エッジケース対策 / Security & Edge-Case Requirements

- **THREAT-1075-1 (CWE-116: stdout 汚染の構造的防止)**:
  - 実行時バナー、JIT/CNG/VM コンパイル・実行統計、ホスト CLI エラーはすべて `(current-error-port)` (stderr) 専用とし、標準ファイル／式実行のデフォルトではランタイム由来の出力を stdout へ 1 バイトも出さないようにした。
- **THREAT-1075-2 (既存テストスイート 66 箇所の後方互換・回帰防止)**:
  - [Makefile](../../../ulisp/Makefile)（61 箇所）および [run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py)（5 箇所）の旧 `-q` 呼び出しを漏れなく `-p` / サイレント既定へ移行し、`-q` を Gauche 互換の no-init-file no-op とした。
- **エッジケース**:
  - `-p` 指定時でもスクリプト内で `(exit 0)` 等が呼ばれた場合は即プロセス終了し、後ろに余分な出力を行わない。
  - `-e '<expr>'` 単体実行もデフォルトはサイレント（Gauche `gosh -e` 準拠）とし、戻り値印字には `-p` を使用する。
  - [Issue #1071](1071-ensure-clean-stdout-and-exit-in-ulisp-interpreters.md) で追加した `--script` / `--no-print-result` は互換サイレントエイリアスとして維持。

---

## 3. トレーサビリティ / Traceability

- 関連資料:
  - [1073-unify-ulisp-interpreter-cli-parser-and-core-options.md](1073-unify-ulisp-interpreter-cli-parser-and-core-options.md)
  - [1074-add-gauche-compat-cli-options-and-auto-command-line-shift.md](1074-add-gauche-compat-cli-options-and-auto-command-line-shift.md)
  - [1071-ensure-clean-stdout-and-exit-in-ulisp-interpreters.md](1071-ensure-clean-stdout-and-exit-in-ulisp-interpreters.md)
  - [1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md](../1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md)

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [cli_common.scm](../../../ulisp/driver/cli_common.scm)（16 要素オプションベクタへの `print-result?` / `show-stats?` 追加、`-p`/`--print-result`/`--stats`/`-v`/`--script`/`-q` 定義、ヘルプ更新）
- [x] [vm_main.scm](../../../ulisp/driver/vm_main.scm)（サイレント既定・`-p` stdout 印字・`--stats` stderr 統計出力）
- [x] [jit.scm](../../../ulisp/driver/jit.scm)（全実行ランナー `run-cng-execute*` / `run-trace-jit-execute` / `run-eval-no-jit-execute` / `run-tiered-jit-execute` および `jit-merge-point-hook` のサイレント既定化＆統計 stderr 分離）
- [x] [run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py)（全エンジン `-p` 統一＆旧 `-q` 移行）
- [x] [Makefile](../../../ulisp/Makefile)（旧 `-q` 全箇所の `-p` / サイレント移行、`test_unified_jit_toggle` stderr 統計検証化、および回帰ターゲット `test_interpreter_output_modes` 追加）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1075-standardize-ulisp-interpreter-default-output-and-stats-modes`（検証済みワークスペース上での統合実装・`main` へコミット）

1. **[cli_common.scm](../../../ulisp/driver/cli_common.scm)**: `print-result?`（index 14、既定 `#f`、`-p`/`--print-result` で `#t`）および `show-stats?`（index 15、既定 `#f`、`--stats`/`-v` で `#t`）を追加し、`--script`/`--no-print-result` および `-q`/`--quiet`（no-op）を整理。
2. **[vm_main.scm](../../../ulisp/driver/vm_main.scm)**: デフォルト stdout 印字を削除し、`print-result?` 時のみ `(write res)`、`show-stats?` 時のみ stderr へ `[VM Stats]` を出力。
3. **[jit.scm](../../../ulisp/driver/jit.scm)**: `*jit-quiet-mode*` 既定 `#t` 化、`jit-merge-point-hook` 含む全統計・バナーの `(current-error-port)` 専用化、および全ランナーの `print-result?`/`show-stats?` 化。
4. **[run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py) ＆ [Makefile](../../../ulisp/Makefile)**: 全 66 箇所の `-q` 依存を `-p`/サイレントへ移行し、`test_interpreter_output_modes` を新設して全 4 モードで検証。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `bin/ulisp-vm`, `bin/ulisp-jit`, `bin/ulisp-cng` の全 4 モードでデフォルトのファイル／`-e` 実行時にバナー・戻り値印字が stdout に一切出力されず、`-p`/`--print-result` で戻り値出力、`--stats`/`-v` で stderr 統計出力が行われること
- [x] `make -C ulisp test_interpreter_output_modes` が全 4 モードで PASS すること
- [x] `ulisp/Makefile`（61 箇所）および `ulisp/tests/run_r7rs_jit_cng.py`（5 箇所）の旧 `-q` 前提箇所がすべて移行済みであること
- [x] すべての既存テストスイート（`test_bytecode_vm`, `test_r7rs_jit_cng`, `test_r7rs_aot`, `test_r7rs_define_macro_loader`, `test_interpreter_stdout_exit`, `test_interpreter_resource_limits`, `test_unified_jit_toggle`, `test_interpreter_cli_common`, `test_interpreter_gauche_compat_cli` および `make py_compile`）が更新後も全 PASS すること

---

## 7. 完了証跡 / Completion Evidence

- **ビルド**: `make -C ulisp bin/ulisp-vm bin/ulisp-jit bin/ulisp-cng` — 0 エラー完了。
- **標準出力モード回帰 (`test_interpreter_output_modes`)**: 全 4 モード（`bin/ulisp-vm`, `bin/ulisp-jit`, `bin/ulisp-jit --no-jit`, `bin/ulisp-cng`）でデフォルト無出力（stdout/stderr 空）、`-p`/`--print-result` 戻り値出力、`--stats`/`-v` stderr 分離、`-q`/`--script` サイレント互換、`-p` + `(exit 0)` 余計な出力無しが PASS。
- **統合回帰ゲート**:
  - `verify_zero_gauche`, `lint_sexpr`（388 ファイル）: PASS
  - `test_interpreter_gauche_compat_cli`, `test_interpreter_cli_common`, `test_unified_jit_toggle`, `test_interpreter_stdout_exit`, `test_interpreter_resource_limits`, `test_bytecode_vm`, `test_r7rs_define_macro_loader`: 全 PASS
  - `test_r7rs_jit_cng`: 4 モード全 **923/923 PASS** ＋ Issue #1063 回帰 PASS
  - `test_r7rs_aot`: Pure-AOT **923/923 PASS** ＋ Issue #1064 回帰 PASS
  - `make py_compile`: PASS
