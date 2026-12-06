---
ID: 1040
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] 純粋 Scheme ビットベクトル決定手続き (`bv_solver.scm` / CDCL SAT) ＆ 具体反例生成 (ID: 1040)

## 1. 概要 / Summary

現行の `equiv-norm-expr` は mod $2^{64}$ の線形展開・登録済み書き換え補題による構文同型判定のみで、補題でカバーされないビット演算トリックや複雑な条件分岐（例：`(+ x y) = (+ (bit-xor x y) (shl (bit-and x y) 1))`、符号拡張／オーバーフロー条件）を自動決定できず、また不成立時に AI エージェントへ具体的な入力値の反例を提示できない。

本 Issue（Phase F3）では、外部 Lean 4 / Z3 に一切依存しない純粋 Scheme 製ビットブラスト＋軽量 CDCL SAT ソルバ（`bv_solver.scm`）を実装し、含意命題 $\text{Pre} \land \Phi_L \land \Phi_R \implies \text{Rel}'$ の自動判定および失敗時の具体的ビット列反例付き `(diagnostic ...)` S 式生成を実現する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §3.5, §4 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1039 (Phase F2: マルチ Matching Points 検証)](1039-implement-multi-matching-points-and-guarded-fallback-simulation.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] `ulisp/axiom/equiv/bv_solver.scm`（新規） — 段階ビット幅ビットブラスト・純粋 Scheme CDCL SAT ソルバ（学習節・2-Watched Literals / VSIDS）・具体反例モデルデコーダ
- [ ] [diagnostic.scm](../../ulisp/compiler/diagnostic.scm) — 反例レジスタ／メモリ割り当ておよび失敗 Matching Point を含む `(diagnostic ...)` S 式構造化出力連携

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1040-pure-scheme-bv-cdcl-solver-and-counterexample`

1. <!-- TODO: refine implementation plan in polish-issue -->

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] <!-- TODO: refine concrete DoD items in polish-issue -->
