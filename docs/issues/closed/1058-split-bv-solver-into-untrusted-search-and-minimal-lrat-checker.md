---
ID: 1058
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-07
---

# [FEAT/ENH] Phase V4-1: bv_solver.scm の非信頼探索器 (bv_search) と極小 TCB LRAT チェッカー (lrat_checker) への分離 (ID: 1058)

## 1. 概要 / Summary

現行の [bv_solver.scm](../../../ulisp/axiom/equiv/bv_solver.scm) はビットブラスト（Tseitin CSE）・CDCL SAT 探索・帰納ビット分解（`%bv-solve-eq-inductive`）を単一モジュール内に混在させ、その戻り値 `'unsat` を無条件に信頼して TCB 内含意ソルバから定理証明完了扱いとしていた。このため、CDCL 探索器の実装バグや 2WL 不変条件破綻による「偽の UNSAT 判定」が不正な最適化パッチ受理へ直結するリスクがあった。

本 Issue（Phase V4-1）では Lean 4.12 の `bv_decide` パターン（非信頼ソルバ＋証明済み LRAT チェッカー）および `native_decide` 公理排除の教訓に基づき、以下 3 層へ明確に責務分離した:

1. **非信頼探索層 ([bv_search.scm](../../../ulisp/axiom/equiv/bv_search.scm))**: CDCL SAT 探索と 1-UIP 節学習を行い、UNSAT 判定時に **LRAT 形式の充足不能証明書（`add` ステップおよび単位伝播ヒント ID 列）** を出力する（TCB 外・バグがあっても健全性を損なわない）。
2. **極小 TCB 証明書検査層 ([lrat_checker.scm](../../../ulisp/axiom/equiv/lrat_checker.scm))**: 外部プロセス／外部ライブラリ非依存の純粋 Scheme 検査カーネルとして、元の CNF 節集合に対し明示的ヒント ID のみを用いた RUP/RAT 単位伝播リプレイにより空節 `()` の導出を独立検証する。
3. **TCB ビットブラスト・検証ブリッジ ([bv_solver.scm](../../../ulisp/axiom/equiv/bv_solver.scm))**: ビットブラスト（Tseitin エンコード）と `bv-search-solve` 呼び出しの橋渡しを担い、すべての UNSAT 結論を `lrat-verify-unsat-detailed` 通過後のみ `'valid` として受理する（拒否時は `'unknown` へフェイルクローズ）。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 (§1.1 / §3.5 / §5.1 / §6 Phase V4-1)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1038 (内蔵 Axiom 検証カーネルの TCB 極小分離)](1038-split-proof-verifier-tcb-kernel-and-add-define-obs-spec.md)
  - [Issue #1040 (純粋 Scheme ビットベクトル CDCL ソルバ実装)](1040-implement-pure-scheme-bv-cdcl-solver-and-counterexample-gen.md)

---

## 3. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **CDCL/2WL バグによる偽 UNSAT 判定と不正パッチ受理** | CWE-345 / CWE-693 | `bv-search-solve` の `'unsat` 判定を一切そのまま信用せず、全ケース（`%bv-solve-eq-inductive` の各ビットステップ含む）で極小 TCB `lrat-verify-unsat-detailed` を通過した場合のみ `'valid` を返す。検証失敗時は `(list 'unknown (list 'lrat-verification-failed ...))` へフェイルクローズ。 |
| **改ざん・不正構造 LRAT 証明書の入力（配列外参照・単調性違反）** | CWE-20 | [lrat_checker.scm](../../../ulisp/axiom/equiv/lrat_checker.scm) で節 ID（1-based 正整数・厳密単調増加・上書き禁止）・リテラル値域（`1 <= var <= num-vars`）・ヒント ID の存在・未削除性を事前検査し、範囲外入力は `#f` / 構造化エラーで安全拒否。 |
| **巨大／無限ループ LRAT 証明書による DoS** | CWE-400 / CWE-835 | 最大証明ステップ数 `*lrat-max-steps*` を設定し、ヒント ID 指定のみの非探索型線形単位伝播でバックトラックゼロのまま予算超過時は即停止。 |
| **8-bit 縮小幅 UNSAT の誤信によるオーバーフロー見逃し** | CWE-681 | 既存の二段階反証（8-bit は 64-bit 具体評価 `%bv-model-refutes-at-64?` で裏付け取れた反例 `'sat` のみ採用し、8-bit `'unsat` は絶対信頼しない）を維持したまま 64-bit 完全 LRAT 検査を適用。 |

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [lrat_checker.scm](../../../ulisp/axiom/equiv/lrat_checker.scm) — 極小 TCB 純粋 Scheme LRAT（RUP/RAT）証明書検査カーネル実装
- [x] [bv_search.scm](../../../ulisp/axiom/equiv/bv_search.scm) — TCB 外 CDCL SAT 探索器＋LRAT 証明トレース生成器実装
- [x] [bv_solver.scm](../../../ulisp/axiom/equiv/bv_solver.scm) — CDCL 直結コードを削除し、`bv-search-solve` + `lrat-verify-unsat-detailed` 検証ブリッジへ刷新
- [x] [kernel.scm](../../../ulisp/axiom/equiv/kernel.scm) — `axiom-bv-check-formula` 経由の事前条件・等価性検証が LRAT 検証済み UNSAT のみに依存することを確認
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm) — `lrat-max-steps`, `lrat-set-max-steps!`, `lrat-verify-unsat`, `lrat-verify-unsat-detailed`, `bv-search-solve`, `axiom-bv-max-conflicts`, `axiom-bv-set-max-conflicts!`, `axiom-bv-set-search-proc!`, `axiom-bv-reset-search-proc!`, `axiom-bv-check-formula`, `axiom-bv-prove-implication` をエクスポート
- [x] [Makefile](../../../ulisp/Makefile) — `PASSES`（`bv_solver.scm` 直前）および `LINT_SEXPR_CHECK` への `axiom/equiv/lrat_checker.scm`, `axiom/equiv/bv_search.scm` 追加
- [x] [test_axiom_bv_solver.scm](../../../ulisp/tests/test_axiom_bv_solver.scm) — Group 5（LRAT RUP/RAT 正例、9 種の改ざん証明 100% 拒否、模擬バグソルバ偽 UNSAT フェイルクローズ）を追加し全 41 テスト PASS

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1058-split-bv-solver-and-lrat-checker`

1. **極小 TCB LRAT チェッカー ([lrat_checker.scm](../../../ulisp/axiom/equiv/lrat_checker.scm)) 実装**
   - `lrat-verify-unsat` / `lrat-verify-unsat-detailed`・`*lrat-max-steps*`・1-based 節テーブル・`add`/`del` ステップ・RUP 単位伝播リプレイおよび負のヒント ID による RAT 検査を実装。
2. **非信頼 CDCL 探索＋LRAT 証明生成器 ([bv_search.scm](../../../ulisp/axiom/equiv/bv_search.scm)) 実装**
   - 現行 CDCL エンジンを移設し、1-based LRAT 節 ID 追跡・`%cdcl-collect-level0-hints`（レベル 0 前向き順収集）・`%cdcl-analyze!` 1-UIP 解決ヒント収集を備えた `bv-search-solve` を実装。
3. **TCB 検証ブリッジ ([bv_solver.scm](../../../ulisp/axiom/equiv/bv_solver.scm)) へのリファクタリング**
   - CDCL 本体を除去し、`%bv-emit!` 空節顕在化および `%bv-verify-search-result` / `%bv-run-verified-search` を導入して全 UNSAT を LRAT 検証ゲート経由へ統一。
4. **ビルドシステム・モジュールヘッダ統合 ([Makefile](../../../ulisp/Makefile), [module_header.scm](../../../ulisp/compiler/module_header.scm))**
   - `PASSES` および `LINT_SEXPR_CHECK`、公開エクスポートを整備。
5. **正例・改ざん証明書拒否・模擬バグソルバ検証テスト ([test_axiom_bv_solver.scm](../../../ulisp/tests/test_axiom_bv_solver.scm))**
   - Group 5 を新設し、RUP/RAT 正例、9 種の不正証明書拒否、および `*axiom-bv-search-proc*` 差し替えによる偽 UNSAT フェイルクローズを検証。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `ulisp/axiom/equiv/bv_search.scm` が CDCL SAT 探索と LRAT 証明生成を担う非信頼モジュールとして分離され、`bv_solver.scm` 本体から探索ロジックが切り離されていること
- [x] `ulisp/axiom/equiv/lrat_checker.scm` が純粋 Scheme 極小 TCB として RUP/RAT 単位伝播リプレイ検証を実装し、改ざん・不正 LRAT 証明書を 100% 拒否すること
- [x] すべての `'unsat` 結論（64-bit 帰納ビット検証各ステップおよび Tseitin 矛盾含む）が `lrat-verify-unsat-detailed` 通過後のみ `'valid` と判定され、検証失敗時は `'unknown` へフェイルクローズすること
- [x] `make -C ulisp verify_zero_gauche test_axiom_bv_solver test_axiom_simulation test_axiom_kernel test_axiom_equiv_of_meets test_axiom_security_check lint_sexpr check_scheme_no_diff` 等がすべて終了コード 0 で PASS すること

---

## 7. 検証結果 / Verification Results

1. `make -C ulisp verify_zero_gauche test_axiom_bv_solver test_axiom_simulation test_axiom_kernel test_axiom_equiv_of_meets test_axiom_security_check lint_sexpr check_scheme_no_diff`（終了コード 0）:
   - `verify_zero_gauche`: `[PASS] Zero Gauche dependency check passed.`
   - `test_axiom_bv_solver`: `41 passed (Total: 41)`
   - `test_axiom_simulation`: `19 passed (Total: 19)`
   - `test_axiom_kernel`: `42 passed (Total: 42)`
   - `test_axiom_equiv_of_meets`: `16 passed (Total: 16)`
   - `test_axiom_security_check`: `48 passed (Total: 48)`
   - `lint_sexpr`: `383 file(s)` / `98 file(s)` 括弧バランス PASS
   - `check_scheme_no_diff`: `[PASS] check_scheme_no_diff: 0 diff lines across 2 Scheme suites (baseline=98bc69074).`
2. 追加横断確認 `make -C ulisp test_axiom_prefilter test_axiom_superopt_pipeline test_axiom_typed_lir test_proof_equiv_v2`（終了コード 0）:
   - `test_axiom_prefilter`: `23 passed (Total: 23)`
   - `test_axiom_superopt_pipeline`: `34 passed (Total: 34)`
   - `test_axiom_typed_lir`: `33 passed (Total: 33)`
   - `test_proof_equiv_v2`: `20 passed (Total: 20)`
