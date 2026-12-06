---
ID: 1006
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] DSN-33-43 Phase I4-1: ステージ多相・FrameDescriptor 対応 Scheme サブセット評価器および S式 PEG 文法の整備 (ID: 1006)

## 1. 概要 / Summary
`DSN-33-43` ケースC および3方式統合統合実証の共通基盤として、4値 BTA・`<guest-frame-descriptor>`（$O(1)$ スロット解決）に対応した Scheme サブセット評価器（`ulisp/workbench/scheme_interp.scm`）および `--cogen` 用 S式 PEG 文法（`tools/grammars/scheme_s_expr.peg`）を新規整備する。

---

## 2. トレーサビリティ / Traceability
- 関連資料: [DSN-33-43 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§5.1, §5.2, §5.4, §8.1)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [ ] [scheme_interp.scm](../../ulisp/workbench/scheme_interp.scm)（新規）
- [ ] [scheme_s_expr.peg](../../tools/grammars/scheme_s_expr.peg)（新規）
- [ ] [frame.scm](../../ulisp/workbench/frame.scm)
- [ ] [cogen.scm](../../ulisp/workbench/cogen.scm)

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/1006-implement-scheme-subset-interpreter-and-peg-grammar`

1. （`polish-issue` で詳細化）

---

## 5. 完了条件 / Success Criteria (DoD)
- [ ] （`polish-issue` で詳細化）
