---
ID: 1007
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] DSN-33-43 Phase I4-2: ケースA コンパイラ∘VM 合成評価器（case-a-compositional-eval）および R7RS eval・.sbi v2 連携統合 (ID: 1007)

## 1. 概要 / Summary
`DSN-33-43` §3 に基づき、Tier-1 (`eval-in-stage` + `Now` 辞書)・Tier-2 (`eval-residual-anf-expr`)・Tier-3 (`<lir-vm>` / `lir-eval`) を統一呼び出しする `case-a-compositional-eval` を実装し、R7RS `(scheme eval)` 第一級環境（`ulisp/lib/eval.scm`）および `.sbi` v2 DAG キャッシュ（`ulisp/compiler/sbi.scm`）とのウォームスタート連携を統合する。

---

## 2. トレーサビリティ / Traceability
- 関連資料: [DSN-33-43 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§3.1, §3.2, §3.3, §3.4, §8.1)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [ ] [eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm)
- [ ] [lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm)
- [ ] [eval.scm](../../ulisp/lib/eval.scm)
- [ ] [sbi.scm](../../ulisp/compiler/sbi.scm)

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/1007-integrate-case-a-compositional-scheme-interpreter`

1. （`polish-issue` で詳細化）

---

## 5. 完了条件 / Success Criteria (DoD)
- [ ] （`polish-issue` で詳細化）
