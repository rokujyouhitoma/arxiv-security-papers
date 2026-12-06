---
ID: 1009
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] DSN-33-43 Phase I4-4: ケースC オフライン部分評価（Tower Collapse）＆ Direct Cogen（--cogen）自己再生閉路の統合実証 (ID: 1009)

## 1. 概要 / Summary
`DSN-33-43` §5 に基づき、第0射影・第1射影（`stage-poly-lower` による Tower Collapse）・第2射影（`derive-cogen-compiler` → `lir-eval`）を統合駆動する `case-c-offline-futamura-cogen-eval` を実装し、`--cogen` CLI によるスタンドアロン Scheme コンパイラ（`bin/ulisp-scheme-cogen`）の自己再生閉路を実証する。

---

## 2. トレーサビリティ / Traceability
- 関連資料: [DSN-33-43 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§5.1, §5.2, §5.3, §5.4, §8.1)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [ ] [cogen.scm](../../ulisp/workbench/cogen.scm)
- [ ] [scheme_interp.scm](../../ulisp/workbench/scheme_interp.scm)
- [ ] [eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm)
- [ ] [scheme_s_expr.peg](../../tools/grammars/scheme_s_expr.peg)

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/1009-integrate-case-c-offline-pe-and-direct-cogen-cycle`

1. （`polish-issue` で詳細化）

---

## 5. 完了条件 / Success Criteria (DoD)
- [ ] （`polish-issue` で詳細化）
