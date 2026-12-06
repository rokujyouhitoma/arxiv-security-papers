---
ID: 1008
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] DSN-33-43 Phase I4-3: ケースB 内因的メタトレーシング JIT 付き Scheme インタプリタ統合および bin/ulisp-jit E2E 実証 (ID: 1008)

## 1. 概要 / Summary
`DSN-33-43` §4 に基づき、`auto_instrument.scm` による自動 `jit-merge-point!` 注入から `pe.scm` によるオンライン第1二村射影・Deopt 復帰までを駆動する `case-b-meta-tracing-jit-eval` を実装し、ULisp AOT ビルドによるスタンドアロン JIT インタプリタ（`bin/ulisp-jit`）の E2E 動作を実証する。

---

## 2. トレーサビリティ / Traceability
- 関連資料: [DSN-33-43 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§4.1, §4.2, §4.3, §4.4, §8.1)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [ ] [annotations.scm](../../ulisp/jit/core/annotations.scm)
- [ ] [auto_instrument.scm](../../ulisp/jit/tracer/auto_instrument.scm)
- [ ] [pe.scm](../../ulisp/jit/optimizer/pe.scm)
- [ ] [jit.scm](../../ulisp/driver/jit.scm)

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/1008-integrate-case-b-meta-tracing-jit-scheme-interpreter`

1. （`polish-issue` で詳細化）

---

## 5. 完了条件 / Success Criteria (DoD)
- [ ] （`polish-issue` で詳細化）
