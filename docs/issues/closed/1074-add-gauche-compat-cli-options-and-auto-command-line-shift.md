---
ID: 1074
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-09
---

# [FEAT/ENH] Gauche/Chibi 互換 CLI オプション (-l / 複数 -e / -I / -A / -F) ＆ 本体側 (command-line) 自動シフト実装 (ID: 1074)

## 1. 概要 / Summary

Phase 1（[Issue #1073](1073-unify-ulisp-interpreter-cli-parser-and-core-options.md) で導入した [cli_common.scm](../../../ulisp/driver/cli_common.scm) による基本 CLI パーサ統合）に続き、Gauche (`gosh`) や Chibi-Scheme 等の標準 Scheme インタプリタで広く使われる実用オプションおよび自然な `(command-line)` 規約を ULisp インタプリタ群（`bin/ulisp-vm`, `bin/ulisp-jit`, `bin/ulisp-cng`）へ導入した：

1. **`-l <file>`（事前ロード・複数指定可）**: スクリプトや `-e` の実行前に指定ファイルを順次ロードする（環境変数 `ULISP_LOADER_*` に頼らない自然なプリロードを可能にする）。
2. **`-e <expr>` の複数指定 ＆ `-l` との出現順実行**: `ulisp-vm -l lib.scm -e '(setup)' -e '(run)'` のように、`-l` と `-e` を混在させても CLI 出現順に評価でき、位置引数 `<file>` なしでも stdin 待ちでブロックしない。
3. **`-I <path>` / `-A <path>`**: R7RS `load` / `include` / `include-ci` / `import` の相対パス解決用検索パス先頭 (`-I`)／末尾 (`-A`) 追加。
4. **`-F <feature>` / `-F -<feature>`**: `(features)` および `cond-expand` 用の機能識別子の動的追加・削除。
5. **本体側での `(command-line)` 自動シフト（R7RS §6.14 / SRFI-193 / Gauche 準拠）**: `ulisp-vm -I lib script.scm -o out.s` 実行時、インタプリタ自身が [posix.scm](../../../ulisp/lib/posix.scm#L330-L355) の既存パラメータ `(command-line new-cmd-line)` を通じてホストバイナリ名とホストオプションを落とした `("script.scm" "-o" "out.s")` を設定し、SRFI-193 (`command-name`, `command-args`, `script-file`, `script-directory`) とともに正しく返すようにした。

---

## 2. セキュリティ要件・エッジケース対策 / Security & Edge-Case Requirements

- **THREAT-1074-1 (CWE-22 / CWE-400: `-l` / `-I` / `-A` パス検証とリソース上限)**:
  - `-l <file>`, `-I <path>`, `-A <path>` で空文字列 `""` または NUL バイトを含む入力を拒否し、stderr へエラーを出力して非ゼロ終了する。
  - 検索パス配列 (`-I` + `-A`) の総エントリ数を上限 `64` 件、アクション列 (`-l` + `-e`) の総数を上限 `256` 件でガードし、非境界的なメモリ消費・起動増幅を防止する。
  - `-l <file>` で指定されたファイルを開けない・読み込めない場合は暗黙スキップせず **フェイルクローズ**（非ゼロ終了＋stderr 診断出力＋stdout 無出力）とする。
  - 絶対パス（`/` 始まり）の `load` / `include` に対しては `-I`/`-A` ディレクトリ接頭辞を付与せず直接解決する。
- **THREAT-1074-2 (CWE-20: `-F <feature>` / `-F -<feature>` 識別子バリデーション)**:
  - 空識別子 (`-F ""`, `-F "-"`) や空白・制御文字を含む不正な機能名を拒否し、stderr 診断＋非ゼロ終了（stdout 無出力）で失敗させる。
  - 動的 `-F` 操作回数の上限 `64` 件を設ける。
- **THREAT-1074-3 (CWE-88: `(command-line)` 自動シフト整合性 ＆ ローダ非二重シフト)**:
  - ホストバイナリ名およびホストオプション（`--` 境界まで、または最初の非オプション位置引数 `<file>` まで）を剥離し、以下の正規化リストを [posix.scm](../../../ulisp/lib/posix.scm#L348-L355) の既存 `(command-line new-cmd-line)` へ設定する：
    - ファイルモード (`ulisp-vm -I lib script.scm -o out.s`): `("script.scm" "-o" "out.s")`
    - `-e` / `-l` のみ（スクリプト指定・明示 `-` なし）: `("-e")`（`'actions` モードとし stdin を待たない）
    - stdin（`-` または引数なし既定）: `("-")`
  - [r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm#L390-L420) の `%dm-find-after-loader` と組み合わせて [Issue #1070](1070-align-command-line-args-for-loader-based-bootstrap.md) の Modes A/B/C で二重シフト競合が発生しないことを回帰確認済み。

---

## 3. トレーサビリティ / Traceability

- 関連資料:
  - [1073-unify-ulisp-interpreter-cli-parser-and-core-options.md](1073-unify-ulisp-interpreter-cli-parser-and-core-options.md)
  - [1065-implement-r7rs-cond-expand-in-ulisp-vm.md](1065-implement-r7rs-cond-expand-in-ulisp-vm.md)
  - [1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap.md](1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap.md)
  - [1070-align-command-line-args-for-loader-based-bootstrap.md](1070-align-command-line-args-for-loader-based-bootstrap.md)
  - [1075-standardize-ulisp-interpreter-default-output-and-stats-modes.md](../1075-standardize-ulisp-interpreter-default-output-and-stats-modes.md)

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [cli_common.scm](../../../ulisp/driver/cli_common.scm)（`-l` / 複数 `-e` / `-I` / `-A` / `-F` パース、`actions` キュー、`effective-argv` 構築、`cli-apply-runtime-env!` / `cli-collect-action-forms`、およびヘルプ更新）
- [x] [posix.scm](../../../ulisp/lib/posix.scm)（既存の `*command-line-override*` / `(command-line new-cmd-line)` 活用、動的 `*ulisp-features-box*` ＋ `-F` 変更ヘルパ、および `*ulisp-load-paths-prepend*` / `*ulisp-load-paths-append*` / `ulisp-resolve-load-path`）
- [x] [eval.scm](../../../ulisp/lib/eval.scm)（`load` L2806-L2829 での `ulisp-resolve-load-path` 適用）
- [x] [helpers.scm](../../../ulisp/compiler/helpers.scm) / [010_library.scm](../../../ulisp/frontend/010_library.scm)（`*helpers-feature-hook*` / `*helpers-include-path-hook*` 追加による `-F` / `-I` / `-A` 反映）
- [x] [vm_main.scm](../../../ulisp/driver/vm_main.scm)（検索パス・features・`(command-line)` 設定と `actions`＋本体フォームの出現順評価）
- [x] [jit.scm](../../../ulisp/driver/jit.scm)（全エンジンモードでの検索パス・features・`(command-line)` 設定、`actions`＋本体フォーム統合評価、CNG `include` 展開＋`ast-strip-span-all` 連携）
- [x] [r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm) / [Makefile](../../../ulisp/Makefile)（ローダ連携整合確認・クロスエンジン回帰テスト `test_interpreter_gauche_compat_cli` 追加）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1074-add-gauche-compat-cli-options-and-auto-command-line-shift`（検証済みワークスペース上での統合実装・`main` へコミット）

1. **[posix.scm](../../../ulisp/lib/posix.scm)**: `*ulisp-features-box*` / `ulisp-add-feature!` / `ulisp-remove-feature!` と `*ulisp-load-paths-prepend*` / `*ulisp-load-paths-append*` / `ulisp-resolve-load-path` を実装し、既存 `(command-line new-cmd-line)` を再利用。
2. **[eval.scm](../../../ulisp/lib/eval.scm) / [helpers.scm](../../../ulisp/compiler/helpers.scm) / [010_library.scm](../../../ulisp/frontend/010_library.scm)**: `load` と `ulisp-supported-feature?` / `find-included-file` を動的フックへ連動。
3. **[cli_common.scm](../../../ulisp/driver/cli_common.scm)**: 14 要素オプションベクタ拡張、`-l`/複数 `-e`/`-I`/`-A`/`-F` パース、CWE-20/22/400 バリデーション、`'actions` モード、および `cli-apply-runtime-env!` / `cli-collect-action-forms` 実装。
4. **[vm_main.scm](../../../ulisp/driver/vm_main.scm) / [jit.scm](../../../ulisp/driver/jit.scm)**: 実行前環境反映と `actions` + 本体フォームの統合評価、CNG 側の `%cng-has-include-form?` 展開対応。
5. **[Makefile](../../../ulisp/Makefile)**: `test_interpreter_gauche_compat_cli` 追加・全ゲート検証。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `bin/ulisp-vm`, `bin/ulisp-jit`, `bin/ulisp-cng` が正常に再ビルドされ、`make -C ulisp test_interpreter_gauche_compat_cli` が全 4 モードで PASS すること
- [x] `-l` / 複数 `-e` の出現順評価、`-I` / `-A` 検索パス、`-F <feat>` / `-F -<feat>` 機能識別子切替、および `(command-line)` 自動シフト（SRFI-193 含む）が全 4 モードで仕様通りに動作し、CWE-20/CWE-22/CWE-400/CWE-88 防御ケースが PASS すること
- [x] `r7rs_define_macro_loader.scm` 経由のブートストラップ起動において `(command-line)` の二重シフト競合が発生しないこと
- [x] `make -C ulisp verify_zero_gauche lint_sexpr test_interpreter_cli_common test_unified_jit_toggle test_interpreter_stdout_exit test_interpreter_resource_limits test_bytecode_vm test_r7rs_define_macro_loader test_r7rs_jit_cng test_r7rs_aot` および `make py_compile` がすべてエラー 0 件で PASS すること

---

## 7. 完了証跡 / Completion Evidence

- **ビルド**: `make -C ulisp bin/ulisp-vm bin/ulisp-jit bin/ulisp-cng`（`compiler.scm` ＆ `build/compiler_passes.scm` 再生成含む）0 エラー完了。
- **Gauche 互換 CLI 回帰 (`test_interpreter_gauche_compat_cli`)**: 全 4 モード（`bin/ulisp-vm`, `bin/ulisp-jit`, `bin/ulisp-jit --no-jit`, `bin/ulisp-cng`）で `-l` + 複数 `-e` 出現順評価、`-I`/`-A` `load` ＆ `include` 優先順、`-F` / `-F -r7rs`、`command-line` 自動シフト、ローダ連携、負系ガード全 PASS。
- **統合回帰ゲート**:
  - `verify_zero_gauche`: PASS、`lint_sexpr`: 388 ファイル PASS
  - `test_interpreter_cli_common`, `test_unified_jit_toggle`, `test_interpreter_stdout_exit`, `test_interpreter_resource_limits`, `test_bytecode_vm`, `test_r7rs_define_macro_loader`: 全 PASS
  - `test_r7rs_jit_cng`: 4 モード全 **923/923 PASS**（＋ Issue #1063 回帰 PASS）
  - `test_r7rs_aot`: Pure-AOT **923/923 PASS**（＋ Issue #1064 回帰 PASS）
  - `make py_compile`: PASS
