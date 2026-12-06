---
ID: 1013
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] DSN-33-43 Phase I5-1: インメモリ AOT/JIT コンパイル＋即実行（Compile-and-Go）型高速 Scheme インタプリタの実装 (ID: 1013)

## 1. 概要 / Summary
ULisp コンパイラのフロントエンド（リーダー・マクロ展開・脱糖）から x86-64 インメモリコード生成（`144a_x86_assembler.scm` 等）および W^X 実行バッファ（`jit_buffer.scm`）を直結し、外部プロセス起動や一時ファイル I/O なしで入力式・スクリプトをメモリ上でネイティブコード化して即座に実行できる Compile-and-Go 型高速 Scheme インタプリタ／REPL を実装する。

---

## 2. トレーサビリティ / Traceability
- 関連資料: [DSN-33-43 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§8.1, §9)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [ ] [ulisp/driver/](../../ulisp/driver/)
- [ ] [jit_buffer.scm](../../ulisp/jit/runtime/jit_buffer.scm)
- [ ] [144a_x86_assembler.scm](../../ulisp/backend/144a_x86_assembler.scm)
- [ ] [ulisp/tests/](../../ulisp/tests/)
- [ ] [Makefile](../../ulisp/Makefile)

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/1013-in-memory-compile-and-go-scheme-interpreter`

1. （`polish-issue` で詳細化）

---

## 5. 完了条件 / Success Criteria (DoD)
- [ ] （`polish-issue` で詳細化）
