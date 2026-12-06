---
ID: 1042
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] Reference VM (`lir_interpreter.scm`) 高速差分事前フィルタ ＆ 反例クロスチェック統合 (ID: 1042)

## 1. 概要 / Summary

記号実行やビットベクトル SAT ソルバは厳密な反例・証明を与えられる一方、明らかに壊れた最適化候補（境界値 `0`/`-1`/`INT_MAX` 等で結果が食い違うパッチ）を毎回記号ソルバへ渡すと探索スループットが低下する。また、ソルバや正規化器のバグによって偽の反例が出るリスクを防ぐため、Ground Truth である Reference VM 上で反例を実測確認する機構が必要である。

本 Issue（Phase F5）では、[lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm) 上で境界値＋決定論的 PRNG 入力をミリ秒で差分評価する事前フィルタ（`prefilter.scm`）と、Phase F3 ソルバが生成した反例を Reference VM で自動再現確認するクロスチェック機構を統合し、あわせて極小 TCB カーネル自体の意味論的健全性も `lir_interpreter.scm` に対して継続検証する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §4, §5.1 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [DSN-33-42 (LIR 実行可能形式意味論・参照 VM・翻訳検証)](../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [Issue #1040 (Phase F3: BV/CDCL ソルバ)](1040-implement-pure-scheme-bv-cdcl-solver-and-counterexample-gen.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] `ulisp/axiom/equiv/prefilter.scm`（新規） — 事前条件準拠の境界値・ランダム入力生成による $c_L$ vs $c_R$ 高速差分実行フィルタ、および反例モデル VM 再現検証器
- [ ] [lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm) — `define-obs-spec` 対応のスナップショット比較・外部呼び出しトレース記録フック確認

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1042-lir-vm-differential-prefilter-and-crosscheck`

1. <!-- TODO: refine implementation plan in polish-issue -->

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] <!-- TODO: refine concrete DoD items in polish-issue -->
