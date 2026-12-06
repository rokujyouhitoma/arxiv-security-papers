---
ID: 1035
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] R7RS Phase R2: R7RS Reader（#true/#false 境界・datum ラベル）＆ Unicode 文字・文字列ケース折りたたみ強化 (ID: 1035)

## 1. 概要 / Summary

R7RS-small 923 件テストにおいて、`Read syntax`（20 件非 PASS）、`6.7 Strings`（19 件 FAIL）、`6.6 Characters`（8 件 FAIL）がリーダー境界処理と非 ASCII Unicode テーブル不足により失敗していた。

本 Issue では、[reader.scm](../../../ulisp/lib/reader.scm) における `#true`/`#false` 直後の引用符等を含む R7RS デリミタ境界（例：`#false"8"`, `#true 6`）、datum ラベル `#0=(1 . #0#)` / `(#0=(1 2 3) #0#)` による循環構造読込、`#u8(...)` の実バイトベクタ構築、`#!fold-case` / `#!no-fold-case`、文字・文字列・`|...|` の Unicode / `\x<hex>;` / 行継続エスケープを実装し、[char.scm](../../../ulisp/lib/char.scm)・[string.scm](../../../ulisp/lib/string.scm) へ非 ASCII 文字カテゴリと UTF-8 特殊ケース折りたたみ（`ß`, `İ`, `ǰ`, `ſ`, 語末 `ς`）を追加した結果、`bin/ulisp-jit` / `--no-jit` が **`848/923 (91.9%)`**、`bin/ulisp-vm` が **`847/923 (91.8%)`** を達成した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-11: ULisp 多言語フロントエンド（C99/Scheme）共通基盤 ＆ 構文・意味解析・CTFE アーキテクチャ設計書](../../designs/DSN-33-11-ulisp_multilingual_frontend_and_ctfe_architecture.md)
  - [Issue #1028: 統合ネイティブ実行系（ulisp-jit ⇄ ulisp-cng 統合）および JIT 着脱オプション実装](1028-unify-ulisp-jit-and-cng-with-toggleable-jit-option.md)
  - [Issue #1034: R7RS Phase R1: 既存 stdlib 手続きの eval / eval-core-anf 環境バインディング一括補完＆省略可能引数対応](1034-export-r7rs-stdlib-bindings-and-optional-args-to-eval-core-anf.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [reader.scm](../../../ulisp/lib/reader.scm) — `#true`/`#false` デリミタ境界・datum ラベル（`#<n>=` / `#<n>#`）循環読込・`#u8(...)` 実バイトベクタ化・`#!fold-case`/`#!no-fold-case`・`#\λ` / `#\x<hex>`・`\a`/`\b`/`\x<hex>;`・文字列行継続強化
- [x] [char.scm](../../../ulisp/lib/char.scm) — Unicode カテゴリテーブル（Latin-1 / Latin Ext / Greek / Cyrillic / 多地域十進数字 / Unicode 空白）および `char-foldcase` / `char-upcase` / `char-downcase`
- [x] [string.scm](../../../ulisp/lib/string.scm) — UTF-8 デコード・エンコード統合、`string-foldcase` / `string-upcase` / `string-downcase`（SpecialCasing `ß` / `İ` / `ǰ` / `ſ` / 語末 `ς` 対応）および Unicode `string-ci=?` / `string-ci<?` 等
- [x] [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) — Phase R2 実施後の 4 系統実測結果更新

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **循環 datum ラベル読込後の無限再帰・未定義ラベル参照** | CWE-674 / CWE-400 | ラベル番号上限（`<= 1,000,000`）・1 回の `read` 当たりラベル数上限（`<= 256`）を設け、未定義ラベル `#99#` や直接自己参照 `#0=#0#` は明示 `read` エラーを送出する。パッチ走査（`%ulisp-patch-datum!`）は訪問済みリスト（`visited`）で循環ループを防止した。 |
| **不正 Unicode コードポイント・サロゲート領域** | CWE-20 | `%ulisp-valid-scalar?` により `\x<hex>;` 及び `#\x<hex>` でサロゲート領域（`#xD800`..`#xDFFF`）および `#x10FFFF` 超・空指定をすべて拒否する。 |
| **#u8(...) バイト要素の境界外値** | CWE-20 | `read` の `#u8(...)` 構築時に全要素が正確整数 `0..255` であることを明示検査する。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1035-r7rs-phase-r2-reader-and-unicode`

1. **R7RS Reader 強化 (`ulisp/lib/reader.scm`)**
   - `#true` / `#false` / `#t` / `#f` 読込時、大文字小文字非区別でトークン末の R7RS 全デリミタ（`ulisp-is-delimiter?`）を検査し、`#false"8"` 等を正常分離した。
   - 再入可能なトップレベル `port-read` スコープ（`*ulisp-reader-labels-box*`）と `port-read-top-datum` を分離し、`#<n>=<datum>` / `#<n>#` および訪問済み追跡付き循環パッチを実装した。
   - `#u8(...)` を `(%make-bytevector n)` による実バイトベクタ返却へ変更し、`#!fold-case`/`#!no-fold-case`、UTF-8 1 文字リテラル `#\λ`、`#\x<hex>`、`"\a"`, `"\b"`, `"\x<hex>;"`, `|H\x65;llo|`、および `\<intraline-ws>*<newline><intraline-ws>*` 行継続を実装した。
2. **Unicode 文字カテゴリ ＆ UTF-8 ケース折りたたみ (`ulisp/lib/char.scm`, `ulisp/lib/string.scm`)**
   - `char-alphabetic?`, `char-numeric?`, `digit-value`, `char-whitespace?`, `char-upper-case?`, `char-lower-case?`, `char-upcase`, `char-downcase`, `char-foldcase` に Latin-1 / Latin Ext / Greek / Cyrillic / アラビア・インド・タイ・グジャラート十進数字・Unicode 空白を追加した。
   - `string.scm` に UTF-8 コードポイントデコード／エンコード（`%utf8-decode-at`, `%utf8-push-cp`, `%utf8-bytes-rev->string`）を導入し、Unicode SpecialCasing と語末ギリシャ文字 `ς` 規則を実装、`string-ci=?` / `%string-ci-compare` を `string-foldcase` ベースへ統合した。
3. **検証＆ドキュメント更新**
   - `python3 ulisp/tests/run_r7rs_jit_cng.py --include-no-jit --include-vm` および `make -C ulisp lint_sexpr run_jit test_unified_jit_toggle test_bytecode_vm check_scheme_no_diff test_fast` を全件実行し、[ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) を更新した。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `Read syntax`（`+19` → `68/69`）、`6.6 Characters`（`+7` → `78/79`, VM `79/79`）、`6.7 Strings`（`+19` → **`130/130`**）で合計 **+45 PASS**（目標 `+30 PASS` 以上）を達成すること
- [x] `bin/ulisp-jit` の R7RS 923 件適合率が **`848/923 (91.9%)`**（目標 `~91%`）に到達し、`ulisp-jit --no-jit` と **923/923 完全一致**（`bin/ulisp-vm` も `847/923`, `bin/ulisp-cng` も `666/923`）すること
- [x] `make -C ulisp lint_sexpr run_jit check_scheme_no_diff test_fast`（および `test_unified_jit_toggle`, `test_bytecode_vm`）がすべて PASS すること
- [x] [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) が最新実測値で同期され、絶対パス 0 件であること

---

## 7. 完了サマリー / Completion Summary

### 7.1 R7RS-small 923 件適合率改善結果 (`run_r7rs_jit_cng.py --include-no-jit --include-vm`)

| エンジン | `#1034` PASS | **#1035 PASS / TOTAL** | FAIL / ERROR / TIMEOUT | 準拠率 | 実行時間 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **`bin/ulisp-jit`** | `804` | **`848 / 923`** (**+44**) | `36 / 26 / 13` | **`91.9%`** | `9.70 s` |
| **`ulisp-jit --no-jit`** | `804` | **`848 / 923`** (**+44**) | `36 / 26 / 13` | **`91.9%`** | `9.74 s` |
| **`bin/ulisp-vm`** | `797` | **`847 / 923`** (**+50**) | `33 / 39 / 4` | **`91.8%`** | **`3.97 s`** |
| **`bin/ulisp-cng`** | `634` | **`666 / 923`** (**+32**) | `36 / 212 / 9` | **`72.2%`** | `15.01 s` |

対象セクション内訳（`bin/ulisp-jit` / `bin/ulisp-vm`）: `6.6 Characters`: `78/79` / **`79/79`**、`6.7 Strings`: **`130/130`** / **`130/130`**、`Read syntax`: **`68/69`** / **`68/69`**。

### 7.2 検証ゲート結果

- `python3 ulisp/scripts/lint_sexpr.py ulisp/lib/char.scm ulisp/lib/string.scm ulisp/lib/reader.scm` & `make -C ulisp lint_sexpr`: **PASS**（331 ファイル）
- `make -C ulisp jit vm`: **PASS**
- `make -C ulisp run_jit test_unified_jit_toggle`: **PASS**
- `make -C ulisp test_bytecode_vm`: **PASS**（Verifier 10/10, E2E PASS, Fuel CWE-400 PASS）
- `make -C ulisp check_scheme_no_diff`: **PASS**（0 diff lines）
- `make -C ulisp test_fast`: **PASS**（Tier 1〜3 全合格）
