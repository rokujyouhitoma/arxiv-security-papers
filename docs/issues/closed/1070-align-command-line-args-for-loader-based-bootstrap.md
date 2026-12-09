---
ID: 1070
種別: Feature
優先度: Medium
ステータス: Closed
---

# [FEAT/ENH] 前処理ローダ経由起動時の (command-line) 引数シフト整合 ＆ driver.scm CLI 互換性確保 (ID: 1070)

## 1. 概要 / Summary

R7RS-small 標準 `define-macro` 前処理ローダ（[Issue #1067](1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap.md)）を用いて `ulisp-vm loader.scm compiler.scm <args...>` や `ULISP_LOADER_TARGET=compiler.scm ulisp-vm -q loader.scm -- <args...>` の形式で [compiler.scm](../../../ulisp/compiler.scm) を起動すると、処理系が返す `(command-line)` の構造に以下の不整合がある。

実コードおよび 4 モード実測（`bin/ulisp-vm`, `bin/ulisp-jit`, `ulisp-jit --no-jit`, `bin/ulisp-cng` いずれも生の OS `argv` リスト、例 `("./ulisp/bin/ulisp-vm" "-q" "-e" "(command-line)")` を返却）により、次の 2 点の原因が特定された：

1. **ホスト側 CLI パーサによるターゲット引数横取り**:
   - [vm_main.scm](../../../ulisp/driver/vm_main.scm)（`%vm-parse-cli-args`）および [jit.scm](../../../ulisp/driver/jit.scm)（`unified-parse-cli-args`）が `--` セパレータおよび「最初のスクリプト `<file>` 引数出現後のホストオプション解析停止」を実装していないため、後続にターゲット側引数（例: `loader.scm compiler.scm -o out.s input.scm`）を続けると、`ulisp-vm` では `target` が上書きされ、`ulisp-jit` では `unknown option: -o` で失敗する。
2. **ローダ側の `(command-line)` シフト未実装**:
   - [r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm) がターゲットスクリプト評価前に `env` 上の `command-line` をシフト再定義していないため、[driver.scm](../../../ulisp/compiler/driver.scm)（1278 行: `(cdr (command-line))`）が `("-q" "tools/r7rs_define_macro_loader.scm" ...)` をコンパイラ引数として誤解釈し、`ULISP_STDLIB` 基準パス解決（`driver.scm:1018,1038`）や `-o` / 入力ファイル判定が破綻する。

本 Issue では、ホスト側 CLI パーサ（`vm_main.scm` / `jit.scm`）の `--`・位置引数以降スルー対応と、ローダ側（`r7rs_define_macro_loader.scm`）での `(command-line)` 引数シフト整備により、全 4 インタプリタモード経由でも `driver.scm` が直接起動時と同一の引数リストを受け取れるようにする。

---

## 2. セキュリティ要件・エッジケース対策 / Security Requirements & Guards

- **THREAT-1070-1 (CWE-88 ホスト／ターゲット間の引数混入・インジェクション防止)**:
  - **脅威**: ホスト用フラグ（`-q`, `--fuel`, `--max-stack`, `--mode` 等）がターゲットの `(command-line)` に漏れ出して入力ファイル名として解釈されたり、逆にターゲット側フラグ（`-o`, `--target-elf`, `-e` 等）をホスト側が誤解釈するリスク。
  - **緩和策**: ホストパーサは最初のスクリプト `<file>` または `--` の時点でホストオプション解析を打ち切り、以降の引数をそのまま `(command-line)` に保持する。ローダはホストフラグおよびローダ自身（`r7rs_define_macro_loader.scm`）と `--` を除去したターゲット専用の `argv` を生成して `env` へ束縛する。
- **THREAT-1070-2 (CWE-20 空・欠落ターゲット引数のフェイルクローズ)**:
  - **脅威**: `r7rs_define_macro_loader.scm` の直後や `--` の後にターゲットファイル名が欠落している、あるいは `--` が孤立している場合に曖昧な挙動になるリスク。
  - **緩和策**: ターゲット解決（`%dm-resolve-target-and-args`）で有効なターゲットファイルパスが得られない場合は明確な診断メッセージで即座にエラー終了（フェイルクローズ）する。
- **THREAT-1070-3 (直接起動・既存 CLI へのゼロ回帰)**:
  - **脅威**: ホストパーサの停止条件変更により既存の `ulisp-vm -q -e ...` や `ulisp-jit --no-jit -q file.scm`、`bin/ulisp-boot < input.scm` が壊れるリスク。
  - **緩和策**: `test_bytecode_vm`, `test_interpreter_resource_limits`, `test_r7rs_define_macro_loader`, `test_r7rs_jit_cng`, `test_r7rs_aot` の全ゲートで回帰ゼロを確認する。

---

## 3. トレーサビリティ / Traceability

- 関連資料:
  - [1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap.md](1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap.md)
  - [1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md](1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md)
  - [1069-add-sys-primitive-compat-shim-for-r7rs-bootstrap.md](1069-add-sys-primitive-compat-shim-for-r7rs-bootstrap.md)
  - [1071-ensure-clean-stdout-and-exit-in-ulisp-interpreters.md](../1071-ensure-clean-stdout-and-exit-in-ulisp-interpreters.md)
  - [1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md](../1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md)

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [vm_main.scm](../../../ulisp/driver/vm_main.scm)（`%vm-parse-cli-args` の `--` 対応および `<file>` 位置引数以降のホストオプション解析停止）
- [x] [jit.scm](../../../ulisp/driver/jit.scm)（`unified-parse-cli-args` の `--` 対応および `<file>` 位置引数以降のホストオプション解析停止、`print-unified-help` 追記）
- [x] [r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm)（`%dm-find-after-loader` / `%dm-resolve-target-and-args` 実装、および実行モード時の `env` 内 `(define (command-line) '<target-argv>)` シフト束縛）
- [x] [Makefile](../../../ulisp/Makefile)（`test_r7rs_define_macro_loader [6/6]` による Modes A/B/C `(command-line)` シフト＆引数パススルーの全 4 モード検証追加）
- [x] [driver.scm](../../../ulisp/compiler/driver.scm)（`command-line` 参照箇所 1018, 1038, 1278 の整合参照）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1070-align-command-line-args-for-loader-based-bootstrap`

1. **[vm_main.scm](../../../ulisp/driver/vm_main.scm) と [jit.scm](../../../ulisp/driver/jit.scm) のホスト引数境界対応**:
   - `--` を検出した時点、または最初の位置スクリプトファイル `<file>` を取得した時点でホスト側オプション解析を終了し、残りの引数を `(command-line)` にそのまま保持。
2. **[r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm) への `(command-line)` シフト実装**:
   - `%dm-resolve-target-and-args` で Mode A（`ULISP_LOADER_TARGET` + `--`）・Mode B（位置引数渡し）・Mode C（`ULISP_LOADER_TARGET` 単独＋stdin）を解決し、実行モード（`dump? = #f`）時に `env` へ `(define (command-line) '<shifted-argv>)` を束縛。
3. **回帰テスト追加・ビルド・全ゲート検証**:
   - [Makefile](../../../ulisp/Makefile) `test_r7rs_define_macro_loader [6/6]` で全 4 モード検証＋孤立 `--` フェイルクローズ確認。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `bin/ulisp-vm`, `bin/ulisp-jit`, `ulisp-jit --no-jit`, `bin/ulisp-cng` 全 4 モードにおいて、ローダ経由起動（Modes A/B/C）時に `(command-line)` が `(<target-file> <target-args...>)` に正規化され、ホストフラグの漏洩ゼロかつターゲット側 `-o` / `--target-elf` / `-e` 引数がそのまま伝達されること
- [x] `ULISP_LOADER_TARGET` 単独 + stdin パイプ（Mode C）で `(cdr (command-line))` が `'()` となり、[driver.scm](../../../ulisp/compiler/driver.scm) の標準入力コンパイル規約と一致すること
- [x] 既存の直接 CLI 起動（`ulisp-vm -q -e ...`, `ulisp-jit --no-jit -q ...`, `bin/ulisp-boot < input.scm`）に退行がないこと
- [x] `make -C ulisp verify_zero_gauche lint_sexpr test_bytecode_vm test_interpreter_resource_limits test_r7rs_define_macro_loader test_r7rs_jit_cng test_r7rs_aot` および `make py_compile` がすべてエラー 0 件で PASS すること
- [x] ドキュメント内の絶対パスリンクが 0 件・相対リンク切れが 0 件であること

---

## 7. 完了・検証記録 / Completion & Verification Record (2026-12-09)

- **ホスト引数境界対応** ([vm_main.scm](../../../ulisp/driver/vm_main.scm), [jit.scm](../../../ulisp/driver/jit.scm)):
  - `--` セパレータおよび最初の `<file>` 位置引数でのホストオプション解析打ち切りを実装。
- **ローダ側 `(command-line)` シフト** ([r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm)):
  - `%dm-find-after-loader` / `%dm-resolve-target-and-args` により Modes A/B/C すべてでターゲット用 `argv` を生成し、実行モード時に `env` へ `(define (command-line) '<shifted-argv>)` を束縛。ターゲット欠落時はフェイルクローズ。
- **全ゲート検証結果 (2026-12-09)**:
  - `make -C ulisp bin/ulisp-vm bin/ulisp-jit bin/ulisp-cng`: ビルド成功
  - `make -C ulisp verify_zero_gauche lint_sexpr`: PASS（386 ファイル括弧均衡）
  - `make -C ulisp test_bytecode_vm`: `[1/4]`〜`[4/4]` 全 PASS
  - `make -C ulisp test_interpreter_resource_limits`: PASS
  - `make -C ulisp test_r7rs_define_macro_loader`: `[1/6]`〜`[6/6]` 全 PASS（Modes A/B/C `(command-line)` シフト全 4 モード一致 ＋ 孤立 `--` フェイルクローズ PASS）
  - `make -C ulisp test_r7rs_jit_cng`: 全 4 モード **923/923 PASS** ＋ Issue #1063/#1065 回帰スイート PASS
  - `make -C ulisp test_r7rs_aot`: `cng --pure-aot` **923/923 PASS** ＋ Issue #1064/#1065 純粋 AOT 回帰スイート PASS
  - `make py_compile`: PASS
