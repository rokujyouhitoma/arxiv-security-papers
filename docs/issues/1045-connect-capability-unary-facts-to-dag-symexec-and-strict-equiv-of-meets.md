---
ID: 1045
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] ケイパビリティ由来非重複 Unary Facts の Term DAG / Read-over-Write 簡約連携 ＆ `equiv_of_meets` 厳密合成 (ID: 1045)

## 1. 概要 / Summary

NoCompiler では、型検査器側で証明されたメモリ領域の非重複性（$[p, p+8) \cap [q, q+8) = \emptyset$）を記号実行時の Read-over-Write 簡約（`load(store(M, q, x), p) = load(M, p)`）へ直接供給し、さらに $\mathrm{Meets}(c_L, \sigma_L) \land \mathrm{Meets}(c_R, \sigma_R) \land \mathrm{PartialEquiv}(c_L, c_R, P, O) \land (P_L \implies P_R) \implies \mathrm{TotalEquiv}$ 定理（`equiv_of_meets`）で安全性と機能等価性を厳密結合している。

本 Issue（Phase N2）では、Phase N1 ([Issue #1044](1044-implement-typed-lir-capability-contracts-and-meets-verifier.md)) のケイパビリティ型検査器および [dataflow.scm](../../ulisp/compiler/dataflow.scm) が導出した非重複制約・Unary Facts を既存 2 次元 Term DAG・`normalize.scm` 記号実行へ自動連携し、かつ事前条件非強化（$P_L \implies P_R$）を含む `equiv_of_meets` 厳密合成検査を完成させる。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §3.1, §3.2, §3.3, §3.6 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1038 (Phase F1: TCB 分離)](1038-split-proof-verifier-tcb-kernel-and-add-define-obs-spec.md)
  - [Issue #1039 (Phase F2: マルチ Matching Points ＆ DAG 正規化)](1039-implement-multi-matching-points-and-guarded-fallback-simulation.md)
  - [Issue #1044 (Phase N1: Typed LIR ケイパビリティ契約 ＆ Meets)](1044-implement-typed-lir-capability-contracts-and-meets-verifier.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] `ulisp/axiom/equiv/normalize.scm` — `typed_lir.scm` および Unary Facts 由来の非重複アドレス空間簡約（Read-over-Write）接続
- [ ] `ulisp/axiom/equiv/kernel.scm` — `equiv_of_meets` 厳密合成（`Meets(c_L) ∧ Meets(c_R) ∧ PartialEquiv ∧ (P_L => P_R)` 検査）
- [ ] [dataflow.scm](../../ulisp/compiler/dataflow.scm) — `dataflow-export-unary-facts` へのケイパビリティ由来領域情報の統合

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1045-capability-unary-facts-dag-and-equiv-of-meets`

1. <!-- TODO: refine implementation plan in polish-issue -->

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] <!-- TODO: refine concrete DoD items in polish-issue -->
