---
ID: 1039
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] マルチ Matching Points シミュレーション検証 ＆ ガード付き投機フォールバック (`equiv-proof` v2) 実装 (ID: 1039)

## 1. 概要 / Summary

既存の [proof_verifier.scm](../../ulisp/compiler/proof_verifier.scm) v2 は単一 Cut Point の関係不変条件検査にとどまり、複数ループ・呼出し前後・投機最適化でガード条件が不成立となった際に元コードのブロックへ戻す **ガード付きフォールバック合流点**（例：ICU 型の「ループ内冗長スタックリロードをレジスタ保持へ昇格し、変更時のみ `L_reload_point <-> R_fallback` へ合流させる」パターン）を一般的な形で証明できない。

本 Issue（Phase F2）では、`symexec.scm`・`normalize.scm`・`simulation.scm` を整備し、複数 Matching Points 対応の `equiv-proof` v2 スキーマと、ガード付き投機フォールバックを含む区間シミュレーション検証を実装する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §3.2, §3.3, §3.4 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1038 (Phase F1: TCB 分離 ＆ define-obs-spec)](1038-split-proof-verifier-tcb-kernel-and-add-define-obs-spec.md)
  - [Issue #1045 (Phase N2: ケイパビリティ由来非重複 Unary Facts の DAG/Read-over-Write 簡約連携)](1045-connect-capability-unary-facts-to-dag-symexec-and-strict-equiv-of-meets.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] `ulisp/axiom/equiv/symexec.scm`（新規） — `lir_semantics.scm` 射影に基づく Matching Points 間の記号実行と経路条件 $\Phi_L, \Phi_R$ 抽出
- [ ] `ulisp/axiom/equiv/normalize.scm`（新規） — Hash-consing DAG、mod $2^{64}$ 線形式正規化、Read-over-Write メモリ簡約
- [ ] `ulisp/axiom/equiv/simulation.scm`（新規） — マルチ Matching Points（Entry / Loop Head / Fallback / Return）帰納検証および `equiv-proof` v2 パーサ

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1039-multi-matching-points-and-guarded-fallback-simulation`

1. <!-- TODO: refine implementation plan in polish-issue -->

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] <!-- TODO: refine concrete DoD items in polish-issue -->
