---
ID: 1010
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] DSN-33-43 Phase I4-5: 四重差分オラクル（Now/Case-A/B/C）・Tower Collapse 構文消去・メタモルフィック検証ハーネス構築 (ID: 1010)

## 1. 概要 / Summary
`DSN-33-43` §6 に基づき、`Now` / `Case-A` / `Case-B` / `Case-C` の4系統が同一評価結果を返すことを検証する `run-quadruple-futamura-oracle`、Tower Collapse 構文完全消去アサーション（`ast-contains-symbol?` 0件確認）、およびメタモルフィック等価変形テストを構築する。

---

## 2. トレーサビリティ / Traceability
- 関連資料: [DSN-33-43 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§6.1, §6.2, §8.1)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [ ] [ulisp/tests/](../../ulisp/tests/)
- [ ] [eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm)
- [ ] [cogen.scm](../../ulisp/workbench/cogen.scm)

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/1010-implement-quadruple-futamura-oracle-and-metamorphic-tests`

1. （`polish-issue` で詳細化）

---

## 5. 完了条件 / Success Criteria (DoD)
- [ ] （`polish-issue` で詳細化）
