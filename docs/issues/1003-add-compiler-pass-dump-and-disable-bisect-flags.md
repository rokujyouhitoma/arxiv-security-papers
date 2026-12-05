---
ID: 1003
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] コンパイラ標準診断・バイセクトオプション（--dump-after / --fn / --disable-pass）の実装 (ID: 1003)

## 1. 概要 / Summary

これまでパス間の不具合（例：C99 Peephole や LIR Pass による誤変換、数万行 `.s` ファイルのどこが壊れたかの特定）を調査する際、標準 CLI にパス別ダンプや個別パス無効化オプションが存在しなかったため、毎回アドホックなデバッグ用 Scheme スクリプトを手書きしたり巨大 `.s` ファイルを探索したりする必要があり、大きな時間とトークンを浪費していた。

本 Issue では、`ulisp-boot` および `ulisp-cc`（および `pass_manager.scm`）に `--dump-after=<pass-name>`、`--fn=<func-name>`、`--disable-pass=<pass-name>` を標準 CLI フラグとして実装し、1 コマンドで特定関数・特定パス前後の IR 確認と犯人パス切り分けを行える可観測性基盤を整備する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [pass_manager.scm](../../ulisp/compiler/pass_manager.scm)
  - [driver.scm](../../ulisp/compiler/driver.scm)
  - [c_driver.scm](../../ulisp/driver/c_driver.scm)
  - [143_backend_x86_peephole.scm](../../ulisp/backend/143_backend_x86_peephole.scm)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [pass_manager.scm](../../ulisp/compiler/pass_manager.scm)（`--dump-after` フック・既存 `pipeline-disabled-passes` との統合）
- [ ] [driver.scm](../../ulisp/compiler/driver.scm) / [c_driver.scm](../../ulisp/driver/c_driver.scm)（CLI オプションパーサー・入力バリデーション）
- [ ] [140_backend_x86_64.scm](../../ulisp/backend/140_backend_x86_64.scm) / [143_backend_x86_peephole.scm](../../ulisp/backend/143_backend_x86_peephole.scm)（`x86-post-peephole` サブパス単位のダンプ／無効化対応）
- [ ] [test_c99_e2e_hello.scm](../../ulisp/tests/test_c99_e2e_hello.scm)（新規 CLI オプションの単体テスト追加）

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1003-add-compiler-pass-dump-and-disable-bisect-flags`

1. **`--disable-pass=<name>`（カンマ区切りまたは複数指定）の標準化**:
   - `c_driver.scm` および `driver.scm` で受け取り、既存の `pipeline-disabled-passes`（および主要 x86 Peephole サブパス名）へ反映する。不正パス名や危険文字は `C99-DRV-002` 等で安全に検証する。
2. **`--dump-after=<pass-name>` ＆ `--fn=<func-name>` の実装**:
   - 指定パス（または `all` / `lir-final` / `x86-peephole`）実行直後の IR / 命令列を標準エラー出力または標準出力へ S 式として整然ダンプする。`--fn=<name>` 指定時はその関数定義のみを抽出出力し、ノイズとトークン消費を最小化する。
3. **単体回帰テストの追加**:
   - `sum8` 等を題材に `--dump-after=... --fn=sum8` および `--disable-pass=...` が正常動作することを `test_c99_e2e_hello.scm` 等で自動検証する。

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] `ulisp-cc` と `ulisp-boot` の双方で `--dump-after=<pass>`, `--fn=<name>`, `--disable-pass=<pass>` が正しく認識・実行されること。
- [ ] `--fn` フィルタにより巨大 TU（`lvm.c` 等）コンパイル時でも対象関数の IR のみが簡潔に出力されること。
- [ ] 既存セキュリティ診断（`C99-DRV-002` 等）を維持しつつ `make -C ulisp test_c99_e2e`・`make py_compile` が 100% PASS すること。
