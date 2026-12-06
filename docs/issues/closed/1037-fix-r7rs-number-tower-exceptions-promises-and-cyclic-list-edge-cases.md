---
ID: 1037
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] R7RS Phase R4: 数値塔述語・例外ハンドラ／型述語・delay/force・循環 list? のエッジケース修正 (ID: 1037)

## 1. 概要 / Summary

R7RS Phase R3（[Issue #1036](1036-enable-dynamic-let-syntax-letrec-syntax-and-define-record-type.md)）完了後の R7RS-small 923 件テストにおいて、`bin/ulisp-jit` / `ulisp-jit --no-jit` は **`870/923 (94.3%)`**、`bin/ulisp-vm` は **`880/923 (95.3%)`**、`bin/ulisp-cng` は **`842/923 (91.2%)`** へ到達した。残存する非 PASS ケースの大部分は以下 5 領域の仕様エッジケースに集中していた：

1. **`6.2 Numbers`（24 件）**: 虚部ゼロ複素数 `(real? -2.5+0i)` → `#t` / `(real? -2.5+0.0i)` → `#f`、有限浮動小数点 `(rational? 9007199254740991.0)` / `(rational? 1.7976931348623157e308)` → `#t`、先頭ドット数値 `.3` の読取り、exact/inexact 混合比較 `(= 9007199254740992.0 9007199254740993)` → `#f`、`max` / `min` / `remainder` / `gcd` / `lcm` / `expt` の不正確性伝播、巨大整数向け `exact-integer-sqrt`、複素数 `sqrt`、2 引数 `log` 等。
2. **`6.11 Exceptions`（7〜8 件） ＆ `6.14 System`（2 件）**: `with-exception-handler`＋`raise-continuable` におけるハンドラ戻り値への継続復帰と非継続 `raise` の二次例外送出、`guard` のネスト時未一致再送出、`open-input-file` / `open-output-file` / `delete-file` 失敗時・閉ポート読書き時の `file-error?` 対応、リーダー構文エラーの `read-error?` 対応、および `(inexact? (current-second))` → `#t`。
3. **`4.2 Derived expression types`（`ulisp-jit` 8 件 / `ulisp-vm` 2 件）**: `%eval-core` / Core ANF 経路における `delay` / `delay-force` / `force` / `promise?`（`%%make-promise` 含む）評価接続および `let*-values` + `exact-integer-sqrt` 多値連携。
4. **`6.4 Lists`（1 件 TIMEOUT）**: 循環リスト `(set-cdr! x x)` に対する `list?` の Floyd 兎と亀循環検出導入による無限ループ解消。
5. **`6.12 Environments`（`ulisp-jit` 1 件）/ `6.13 Input and output`（3〜6 件）**: `null-environment` 内 `(lambda ...)` の正当な手続き返却、および `%r7rs-port-read-line` 経由の `read-line` 迂回解決と閉ポート検査。

本 Issue では上記エッジケースを一括修正し、`bin/ulisp-jit` / `ulisp-jit --no-jit` **`909/923 (98.5%)`**、`bin/ulisp-vm` **`908/923 (98.4%)`**、`bin/ulisp-cng` **`869/923 (94.1%)`**（いずれも `TIMEOUT 0` on JIT/VM）を達成した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-43: ULisp 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [Issue #1028: 統合ネイティブ実行系（ulisp-jit ⇄ ulisp-cng 統合）および JIT 着脱オプション実装](1028-unify-ulisp-jit-and-cng-with-toggleable-jit-option.md)
  - [Issue #1034: R7RS Phase R1: 既存 stdlib 手続きの eval / eval-core-anf 環境バインディング一括補完＆省略可能引数対応](1034-export-r7rs-stdlib-bindings-and-optional-args-to-eval-core-anf.md)
  - [Issue #1035: R7RS Phase R2: R7RS Reader（#true/#false 境界・datum ラベル）＆ Unicode 文字・文字列ケース折りたたみ強化](1035-enhance-r7rs-reader-datum-labels-and-unicode-char-string-folding.md)
  - [Issue #1036: R7RS Phase R3: 局所マクロ（let-syntax / letrec-syntax）および動的 define-record-type の展開接続](1036-enable-dynamic-let-syntax-letrec-syntax-and-define-record-type.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [predicates.scm](../../../ulisp/lib/predicates.scm) — Floyd 循環検出 (`list?`)、`%real?` / `%rational?` / `%integer?`（複素数厳密 0 虚部＆巨大有限 flonum 対応）
- [x] [math.scm](../../../ulisp/lib/math.scm) — `remainder`/`gcd-2`/`lcm-2` flonum 対応、`numerator`/`denominator`/`inexact`/`exact`/`flo=`/`flo<` bignum 保持、`expt`/`max-2`/`min-2` inexact 伝播、`exact-integer-sqrt` 上限拡張、複素数 `sqrt`、2 引数 `log`
- [x] [exception.scm](../../../ulisp/lib/exception.scm) — `*r7rs-handler-stack*`、`with-exception-handler`、`raise-continuable`、`%r7rs-raise` 二次例外送出
- [x] [posix.scm](../../../ulisp/lib/posix.scm) — `delete-file` の `'file-error` 送出、`current-second` の `inexact` 返却
- [x] [port.scm](../../../ulisp/lib/port.scm) — `open-output-file` / `open-binary-output-file` / 閉ポート読書き時の `'file-error` 送出、`%r7rs-port-read-line` 分離
- [x] [reader.scm](../../../ulisp/lib/reader.scm) — `%ulisp-read-error` (`'read-error`)、指数表記 `exp-val <= 308` の有限 `inexact-real` 保持、`read-token` ＆ `ulisp-read-dot-symbol` での `.3` 先頭ドット数値読取り、複素数厳密 0 虚部保持
- [x] [eval.scm](../../../ulisp/lib/eval.scm) — `delay` / `delay-force` / `%%make-promise`、`'raise` → `%r7rs-raise`、`guard` フォールバック `raise-continuable`、`'file-error` ラッパ、`%r7rs-port-read-line` 接続
- [x] [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) ＆ [jit.scm](../../../ulisp/driver/jit.scm) — `delay`/`delay-force`/例外/`rationalize` および非ミュータブル環境・トップレベル `lambda` の動的評価ルーティング
- [x] [test_r7rs_phase_r4_edge_cases.scm](../../../ulisp/tests/test_r7rs_phase_r4_edge_cases.scm) — Phase R4 / CWE-835・CWE-755・CWE-681 回帰テストスイート新設
- [x] [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) — Phase R4 完了後スコア同期

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **循環リスト入力による `list?` の無限ループ (DoS)** | CWE-835 | `list?` に Floyd の兎と亀（fast/slow 2 ポインタ）アルゴリズムを O(N) 時間・O(1) 空間で実装し、循環構造を確実に検出して `#f` を即返却する。 |
| **例外ハンドラ誤動作（`raise` 復帰誤嚥 / 閉ポート・I/O 型混同）** | CWE-755 | `raise-continuable` のみハンドラ戻り値を継続へ返し、`raise` (`%r7rs-raise`) はハンドラが戻った場合に二次例外を送出してエラー握りつぶしを防止する。`open-*-file`/`delete-file`/閉ポート失敗および `read` 構文エラーには専用タグ（`file-error?` / `read-error?`）を付与する。 |
| **exact/inexact 数値変換時の精度喪失・比較誤判定** | CWE-681 | `=` / `<` 等で巨大 exact 整数（`9007199254740992.0` vs `9007199254740993` 等）や `1.7976931348623157e308` を `+inf.0` 化・丸め比較せず bignum micro-val で真値比較し、`max`/`min`/`expt`/`remainder`/`lcm` に R7RS 準拠の inexact 伝播を適用する。 |

---

## 5. 実装サマリー / Implementation Summary

Target Branch: `feat/1037-r7rs-phase-r4-numbers-exceptions-promises`

1. **循環リスト安全化 ＆ 時刻 API 是正**: `ulisp/lib/predicates.scm` の `list?` を Floyd 循環検出へ置換し、`ulisp/lib/posix.scm` の `current-second` を `(inexact (car (sys-clock-gettime-realtime)))` へ修正。
2. **数値塔述語・比較・伝播・リーダー是正**: `%real?` / `%rational?` / `%integer?` の複素数厳密 0 虚部判定・巨大有限浮動小数点対応、`math.scm` の inexact 伝播・bignum micro-val 比較・`exact-integer-sqrt` 上限拡張・複素数 `sqrt`・2 引数 `log`、および `reader.scm` の `.3` / `1.7976931348623157e308` / `-2.5+0i` 読取り修正。
3. **例外モデル ＆ 型付き `file-error` / `read-error` 整備**: `exception.scm` の `*r7rs-handler-stack*`＋`%r7rs-raise`、`eval.scm` の `'raise` / `guard` 再送出 / `open-*-input-file` ラッパ、`posix.scm` (`delete-file`)、`port.scm` (出力ファイル・閉ポート)、`reader.scm` (`%ulisp-read-error`) を整備。
4. **`delay` / `delay-force` / `eval` 環境接続**: `eval.scm`、`eval_in_language.scm`、`jit.scm` の構文マーカ・バインディング・SSOT ルーティングを更新し、`delay` / `delay-force` / `force` / `promise?` / `%%make-promise` および `null-environment` 内 `lambda` を統合。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `6.4 Lists`（循環 `list?` 含む）が `51/51`、`6.14 System`（`current-second` ＆ `file-error?` 含む）が `11/11` を達成すること（`ulisp-jit` / `ulisp-cng` / `ulisp-vm` すべて **51/51** ＆ **11/11**）
- [x] `4.2 Derived` (`delay`/`force`/`delay-force` 含む) が `61/63` 以上（**62/63**）、`6.11 Exceptions` が `18/20` 以上（**18/20**）、`6.2 Numbers` が `200/208` 以上（**201/208**）を達成すること
- [x] `python3 ulisp/tests/run_r7rs_jit_cng.py --include-no-jit --include-vm` で `bin/ulisp-jit` および `ulisp-jit --no-jit` が **`900/923` 以上**（**909/923**・**923/923 完全一致**）、`bin/ulisp-vm` が **`905/923` 以上**（**908/923**）を達成し、`bin/ulisp-cng` に退行がないこと（`842` → **869/923**）
- [x] CWE-835（循環 `list?`）・CWE-755（`raise` vs `raise-continuable` / `file-error?` / `read-error?`）・CWE-681（exact/inexact 比較・伝播）の検証テスト（`ulisp/tests/test_r7rs_phase_r4_edge_cases.scm`）が全 3 エンジン（`ulisp-jit`, `ulisp-jit --no-jit`, `ulisp-vm`）で `PHASE-R4-EDGE-CASES-PASS`
- [x] `make -C ulisp lint_sexpr test_bytecode_vm check_scheme_no_diff test_fast` がすべて PASS すること
- [x] [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) が最新実測値で同期され、絶対パス 0 件であること
