---
ID: 1047
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] 自前 ELF 構造・意味論的差分解析ツールキット (`analyze diff`：逆アセンブル・CFG 復元・固定点/回帰診断) (ID: 1047)

## 1. 概要 / Summary

現在 [bootstrap.sh](../../ulisp/bootstrap.sh) の Stage 2 vs Stage 3 セルフホスト固定点検証やバイナリ同一性確認は `cmp` による完全一致判定のみを行っており、最適化変更時や固定点不一致発生時に「どの関数の・どの CFG ブロックの・どの命令/レジスタ割り当てで差異が生じたか」を構造的に特定できない。

本 Issue（Phase N4）では、NoCompiler の `analyze diff` に相当する自前 ELF/オブジェクト構造解析ツールキット（`ulisp/tools/analyze_diff.scm`）を純粋 Scheme で実装し、関数単位の逆アセンブル・CFG 復元・意味論的命令差分表示を実現してセルフホスト固定点診断および最適化回帰解析を高速化する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §4.1, §5.1, §6 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1046 (Phase N3: safe skeleton / verify-text)](1046-implement-safe-skeleton-and-verify-text-binary-matching-tool.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] `ulisp/tools/analyze_diff.scm`（新規） — ELF/オブジェクト `.text`/シンボル解析、x86-64/AArch64 逆アセンブル、CFG 復元、および関数・ブロック単位の構造的差分レポート出力
- [ ] [144_backend_x86_elf.scm](../../ulisp/backend/144_backend_x86_elf.scm) — ELF セクション/シンボルテーブルパーサ共通化
- [ ] [bootstrap.sh](../../ulisp/bootstrap.sh) — Stage 2 vs Stage 3 固定点不一致時の自動 `analyze diff` 診断フック接続

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1047-elf-disasm-cfg-and-analyze-diff-toolkit`

1. <!-- TODO: refine implementation plan in polish-issue -->

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] <!-- TODO: refine concrete DoD items in polish-issue -->
