---
ID: 1034
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] R7RS Phase R1: 既存 stdlib 手続きの eval / eval-core-anf 環境バインディング一括補完＆省略可能引数対応 (ID: 1034)

## 1. 概要 / Summary

`bin/ulisp-jit` の R7RS-small 923 件テスト（`697/923 = 75.5%`）における非 PASS 226 件の原因分析により、最大要因は `eval: unbound variable`（108 件）および省略可能引数・可変長引数ラッパー欠落による実行時エラー（23 件）であることが判明した。

これらの手続きの大半は既に `lib/vector.scm`・`lib/bytevector.scm`・`lib/string.scm`・`lib/port.scm`・`lib/list.scm` に `*-range` / `port-*` プリミティブとして実装されていたため、本 Issue では動的評価器（[eval.scm](../../../ulisp/lib/eval.scm)）の初期環境テーブルへ境界チェック付き `case-lambda` ラッパーを一括接続し、さらに `compiler/helpers.scm` による `equal?` シャドウイングを回避する `%eval-equal?`（バイトベクタ比較対応）を導入して **`804/923 (87.1%)`** を達成した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-43: ULisp 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [Issue #1027: lib/eval.scm および bin/ulisp-jit（mini-eval 廃止）の共通フロントエンド＋Core ANF 意味論 SSOT への移植](1027-migrate-eval-and-ulisp-jit-to-shared-frontend-and-core-anf-ssot.md)
  - [Issue #1028: 統合ネイティブ実行系（ulisp-jit ⇄ ulisp-cng 統合）および JIT 着脱オプション実装](1028-unify-ulisp-jit-and-cng-with-toggleable-jit-option.md)
  - [Issue #1032: ULisp CNG モードの R7RS 適合率向上（610/923 → 730+/923）](../1032-raise-ulisp-cng-r7rs-conformance-via-stdlib-macros-and-ssot-fallback.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [eval.scm](../../../ulisp/lib/eval.scm) — `scheme-report-environment` / `interaction-environment` 初期バインディングテーブルへの不足 stdlib 手続き・境界検証付き `case-lambda` ラッパー（`make-list`, `member`, `assoc`, `make-string`, `string->list`, `list->string`, `string-copy`, `string-copy!`, `string-fill!`, `vector->list`, `list->vector`, `vector->string`, `string->vector`, `vector-copy`, `vector-copy!`, `vector-append`, `vector-fill!`, `bytevector-copy`, `bytevector-copy!`, `bytevector-append`, `utf8->string`, `string->utf8`, `map`, `for-each`, `string-map`, `string-for-each`, `vector-map`, `vector-for-each`, `read-string`, `write-string`, `read-bytevector`, `read-bytevector!`, `write-bytevector`）および `%eval-equal?` の追加
- [x] [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) — 既存 Core ANF 評価器と `jit.scm` `%eval-forms-ssot` フォールバック経由の動的環境連携を検証（変更不要で `check_scheme_no_diff = 0 diff` 維持）
- [x] [vector.scm](../../../ulisp/lib/vector.scm) / [bytevector.scm](../../../ulisp/lib/bytevector.scm) / [string.scm](../../../ulisp/lib/string.scm) / [port.scm](../../../ulisp/lib/port.scm) / [list.scm](../../../ulisp/lib/list.scm) — 既存の非マクロ `*-range` / `port-*` / `make-list-fill` プリミティブを `eval.scm` ラッパーから直接利用し、マクロ・内部 `map` シャドウイングを回避
- [x] [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) — Phase R1 実施後のセクション別・4 系統実測値を反映

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **`start`/`end`/`at` オプション引数での範囲外読み書き** | CWE-125 / CWE-787 | `%eval-check-range` および `%eval-check-copy!` により `0 <= start <= end <= len` と `0 <= at && (+ at (- end start)) <= dst-len` をラッパー入口で必ず検証する。 |
| **`make-string` / `make-list` / `make-vector` / `make-bytevector` / `read-string` / `read-bytevector` の負数指定・過大割り当て** | CWE-400 | 長さ引数 `< 0` を明示エラーで拒否し、不正長によるメモリ破壊・過大割り当てを防止する。 |
| **不変標準環境（`scheme-report-environment`）の破壊** | CWE-284 | バインディング追加は環境初期化ビルダー構築時のみとし、`%r7rs-env-mutable?` による実行時変更禁止を維持する。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1034-r7rs-phase-r1-stdlib-eval-bindings`

1. **`ulisp/lib/eval.scm` への境界チェック付き `case-lambda` ラッパー追加**
   - `compiler.scm` 側の 2 引数内部 `map`/`for-each` や `define-syntax` (`vector-copy!`, `bytevector-copy!`, `write-string`, `read-bytevector!` 等) によるシャドウイングを回避するため、`eval.scm` 内に `%eval-*` ラッパーを明示定義して `*-range` / `port-*` / `make-list-fill` プリミティブへ直接接続した。
2. **`compiler/helpers.scm` の `equal?` シャドウイング解消 (`%eval-equal?`)**
   - `ulisp_jit_combined.scm` 結合順において `compiler/helpers.scm:154` の `equal?` が `lib/equality.scm:44`（バイトベクタ比較対応）を上書きしていたため、動的評価環境に `bytevector=?` 対応の `%eval-equal?` を定義し `equal?`・`%eval-member`・`%eval-assoc` に適用した（AOT 側の挙動を変えず `check_scheme_no_diff = 0` を維持）。
3. **検証＆ドキュメント更新**
   - `make -C ulisp jit vm`、`python3 ulisp/tests/run_r7rs_jit_cng.py --include-no-jit --include-vm`、`make -C ulisp lint_sexpr run_jit test_unified_jit_toggle test_bytecode_vm check_scheme_no_diff test_fast` を全件検証し、[ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) を更新した。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `bin/ulisp-jit` および `ulisp-jit --no-jit` の R7RS-small 923 件適合率が `697/923 (75.5%)` → **`804/923 (87.1%)`**（目標 `800/923` 超過）に到達すること（両者 923/923 完全一致、`bin/ulisp-vm` も `695 → 797/923`、`bin/ulisp-cng` も `610 → 634/923` へ向上）
- [x] `6.8 Vectors`（**`43/43`**）・`6.9 Bytevectors`（**`39/39`**）における `unbound variable` エラーが **0 件** になること
- [x] `make -C ulisp lint_sexpr run_jit test_unified_jit_toggle test_bytecode_vm check_scheme_no_diff test_fast` がすべて PASS すること
- [x] [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) が最新実測値で同期され、絶対パス 0 件であること

---

## 7. 完了サマリー / Completion Summary

### 7.1 R7RS-small 923 件適合率改善結果 (`run_r7rs_jit_cng.py --include-no-jit --include-vm`)

| エンジン | 改善前 (PASS) | **#1034 (PASS / TOTAL)** | FAIL / ERROR / TIMEOUT | 準拠率 | 実行時間 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **`bin/ulisp-jit`** | `697` | **`804 / 923`** (**+107**) | `79 / 27 / 13` | **`87.1%`** | `9.68 s` |
| **`ulisp-jit --no-jit`** | `697` | **`804 / 923`** (**+107**) | `79 / 27 / 13` | **`87.1%`** | `9.79 s` |
| **`bin/ulisp-vm`** | `695` | **`797 / 923`** (**+102**) | `77 / 45 / 4` | **`86.3%`** | **`3.92 s`** |
| **`bin/ulisp-cng`** | `610` | **`634 / 923`** (**+24**) | `105 / 175 / 9` | **`68.7%`** | `14.94 s` |

主なセクション別伸び（`bin/ulisp-jit`）: `6.4 Lists`: `47/51 → 50/51`、`6.7 Strings`: `86/130 → 111/130`、`6.8 Vectors`: `10/43 → 43/43`、`6.9 Bytevectors`: `13/39 → 39/39`、`6.10 Control Features`: `25/30 → 30/30`、`6.13 Input and output`: `34/59 → 53/59`。

### 7.2 検証ゲート結果

- `python3 ulisp/scripts/lint_sexpr.py ulisp/lib/eval.scm` & `make -C ulisp lint_sexpr`: **PASS**（331 ファイル）
- `make -C ulisp jit vm`: **PASS**
- `make -C ulisp run_jit`: **PASS**（JIT ループ=`45`, AOT `fact 5`=`120`）
- `make -C ulisp test_unified_jit_toggle`: **PASS**
- `make -C ulisp test_bytecode_vm`: **PASS**（Verifier 10/10, E2E PASS, Fuel Limit CWE-400 PASS）
- `make -C ulisp check_scheme_no_diff`: **PASS**（0 diff lines）
- `make -C ulisp test_fast`: **PASS**（Tier 1〜3 全合格）
