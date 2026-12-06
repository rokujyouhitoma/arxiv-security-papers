---
ID: 1014
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] DSN-33-43 Phase I5-2: AOT 化された高速バイトコード VM 型 Scheme インタプリタの実装および二系統比較評価 (ID: 1014)

## 1. 概要 / Summary
ULisp コンパイラと同じフロントエンド（リーダー・マクロ展開・脱糖）からコンパクトなバイトコードを生成するコンパイラと、ULisp AOT によりネイティブ ELF バイナリ化された高速バイトコード VM 型 Scheme インタプリタ／REPL を実装する。あわせて、Issue #1013（インメモリ Compile-and-Go 型）との間で起動レイテンシ・スループット・メモリ使用量・Differential Testing 一致率の比較評価を行う。

---

## 2. トレーサビリティ / Traceability
- 関連資料: [DSN-33-43 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§8.1, §9)
- 関連 Issue: [#1013](1013-implement-in-memory-compile-and-go-scheme-interpreter.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [ ] [ulisp/vm/](../../ulisp/vm/)
- [ ] [ulisp/driver/](../../ulisp/driver/)
- [ ] [ulisp/benchmarks/](../../ulisp/benchmarks/)
- [ ] [ulisp/tests/](../../ulisp/tests/)
- [ ] [Makefile](../../ulisp/Makefile)

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/1014-aot-fast-bytecode-vm-scheme-interpreter`

1. （`polish-issue` で詳細化）

---

## 5. 完了条件 / Success Criteria (DoD)
- [ ] （`polish-issue` で詳細化）
