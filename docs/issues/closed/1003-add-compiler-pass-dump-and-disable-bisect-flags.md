---
ID: 1003
種別: Feature
優先度: Medium
ステータス: Closed
完了日: 2026-12-06
---

# [FEAT/ENH] コンパイラ標準診断・バイセクトオプション（--dump-after / --fn / --disable-pass）の実装 (ID: 1003)

## 1. 概要 / Summary

これまでパス間の不具合（例：C99 Peephole や LIR Pass による誤変換、数万行 `.s` ファイルのどこが壊れたかの特定）を調査する際、標準 CLI にパス別ダンプや個別パス無効化オプションが存在しなかったため、毎回アドホックなデバッグ用 Scheme スクリプトを手書きしたり巨大 `.s` ファイルを探索したりする必要があり、大きな時間とトークンを浪費していた。

本 Issue では、`driver.scm`（`ulisp-boot`）、`c_driver.scm`（`ulisp-cc`）、`pass_manager.scm`、および x86-64 バックエンドに `--dump-after=<pass-name>`、`--fn=<func-name>`、`--disable-pass=<pass-name>` を標準 CLI フラグとして実装し、1 コマンドで特定関数・特定パス前後の IR 確認と犯人パス切り分けを行える可観測性基盤を整備した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm)
  - [driver.scm](../../../ulisp/compiler/driver.scm)
  - [c_driver.scm](../../../ulisp/driver/c_driver.scm)
  - [140_backend_x86_64.scm](../../../ulisp/backend/140_backend_x86_64.scm)
  - [143_backend_x86_peephole.scm](../../../ulisp/backend/143_backend_x86_peephole.scm)
  - [test_c99_e2e_hello.scm](../../../ulisp/tests/test_c99_e2e_hello.scm)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm)（`*pipeline-dump-fn*` 状態管理、`reset-pipeline-options!` 初期化、`pipeline-valid-ident-str?` / `pipeline-disable-passes-csv!` / `pipeline-filter-ir-by-fn` ヘルパー追加、および stderr 出力対応 `dump-pass-ir`）
- [x] [driver.scm](../../../ulisp/compiler/driver.scm)（CLI 引数パーサーおよび `--help` への `--dump-after=<pass>`・`--fn=<name>`・`--disable-pass=<list>` 追加、`lir-final` ダンプフック）
- [x] [c_driver.scm](../../../ulisp/driver/c_driver.scm)（C99 ドライバ CLI パーサーへの `--dump-after`・`--fn`・`--disable-pass` 追加、`C99-DRV-002` バリデーション、`%c-drv-optimize-lir` 連携、`lir-final` ダンプ）
- [x] [140_backend_x86_64.scm](../../../ulisp/backend/140_backend_x86_64.scm) / [143_backend_x86_peephole.scm](../../../ulisp/backend/143_backend_x86_peephole.scm)（`x86-peephole` / `x86-post-peephole` 単位のダンプおよび `disable-pass!` 連携）
- [x] [test_c99_e2e_hello.scm](../../../ulisp/tests/test_c99_e2e_hello.scm)（Group 6：CLI パース・`C99-DRV-002` 拒否・`pipeline-filter-ir-by-fn`・E2E `-S` バイセクトダンプテスト追加）

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1003-add-compiler-pass-dump-and-disable-bisect-flags`

1. **[pass_manager.scm](../../../ulisp/compiler/pass_manager.scm) の状態管理・関数フィルタ実装**:
   - `*pipeline-dump-fn*`（`pipeline-dump-fn` / `set-pipeline-dump-fn!`）を追加し、`reset-pipeline-options!` で初期化した。
   - `pipeline-filter-ir-by-fn` により、`%lir-program` / `%asm-program` / Scheme 定義列から対象関数（`foo`、`ulisp_fn_foo`、`.L_c99_static_fn_foo`）のみを抽出して `(get-compiler-error-port)` へ S 式出力する。
2. **`--disable-pass=<name>`（カンマ区切り・複数指定）の標準化**:
   - [driver.scm](../../../ulisp/compiler/driver.scm) と [c_driver.scm](../../../ulisp/driver/c_driver.scm) で `--disable-pass=<name[,name...]>` を受理し、`pipeline-disable-passes-csv!` 経由で `*pipeline-disabled-passes*` へ登録する（`x86-peephole`、`x86-post-peephole`、`lir-peephole` 等を含む）。
   - **セキュリティ要件**: `pipeline-valid-ident-str?` で `[A-Za-z0-9_.-]` のみを許可し、危険文字（`;`, `$`, `` ` ``, `/` 等）や空値は `C99-DRV-002`（または `driver.scm` 非 0 終了）で拒否する。
3. **`--dump-after=<pass-name>` ＆ `--fn=<func-name>` の実装**:
   - 個別パス名、`all`、`lir-final`、`x86-peephole`、`x86-post-peephole` 実行直後の IR / 命令列を stderr へ出力する。
4. **単体回帰テストの追加**:
   - [test_c99_e2e_hello.scm](../../../ulisp/tests/test_c99_e2e_hello.scm) の Group 6 に CLI パース、`C99-DRV-002` 不正値拒否、`pipeline-filter-ir-by-fn`、および `-S` バイセクト実行テストを追加した。

---

## 5. 完了条件 / Success Criteria (DoD)

- [x] `ulisp-cc`（[c_driver.scm](../../../ulisp/driver/c_driver.scm)）と `ulisp-boot`（[driver.scm](../../../ulisp/compiler/driver.scm)）の双方で `--dump-after=<pass>`, `--fn=<name>`, `--disable-pass=<pass>` が正しく認識・実行されること（`compiler.scm` スモーク＋Group 6 テスト PASS）。
- [x] `--fn=<name>` 指定時に対象関数の IR のみが簡潔に出力され、他関数がフィルタ除外されること（`ulisp_fn_sum8` 抽出・`ulisp_fn_other` 除外を確認）。
- [x] 不正文字・空引数に対する `C99-DRV-002` 診断を維持しつつ、`make -C ulisp test_c99_e2e`（60/60 ユニット + 14/14 E2E）、`make -C ulisp -j4 test_fast`（0m53.237s、`check_scheme_no_diff` 0 diff lines）、`make py_compile` が 100% PASS すること。
- [x] 全 Markdown リンクが相対パスであること（絶対パス 0 件）。
