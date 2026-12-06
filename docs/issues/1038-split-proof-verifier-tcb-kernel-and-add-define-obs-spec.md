---
ID: 1038
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] 内蔵 Axiom 検証カーネルの TCB 極小分離 ＆ 固定 ABI 観測等価性スペック (`define-obs-spec`) 導入 (ID: 1038)

## 1. 概要 / Summary

現在 [proof_verifier.scm](../../ulisp/compiler/proof_verifier.scm)（1,586 行）には、`define/total`・`define-theorem` DSL、統計収集、CLI 駆動コード、および `PartialEquiv` / `TotalEquiv` 関係検証ロジックが単一ファイルに混在している。

Tacit Research 及び NoCompiler の設計原則である「最適化探索器（AI エージェントや e-graph / 等式飽和探索等）は一切信頼せず、最小かつ独立した証明検証カーネルと固定の観測等価性定理（Observational Equivalence Specification）だけを信頼する（TCB 極小化）」を ULisp に徹底するため、本 Issue（Phase F1）では検証カーネルを `ulisp/axiom/equiv/`（`kernel.scm`, `obs_spec.scm`）へ分離し、SysV AMD64 / AArch64 向けの固定 ABI 観測等価性スペック `define-obs-spec`（戻り値・Callee-saved 復元・スクラッチ外メモリ・外部呼び出し列の一致）を導入する。また Phase N1/N2 の `Meets` 合成境界も同 TCB 境界を通じて接続する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §1.1, §3.4, §5.1 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1016 (内蔵証明検証器 v2)](closed/1016-implement-embedded-proof-verifier-relational-equivalence-and-ai-superopt.md)
  - [Issue #1044 (Phase N1: Typed LIR ケイパビリティ契約 ＆ Meets)](1044-implement-typed-lir-capability-contracts-and-meets-verifier.md)
  - [Issue #1045 (Phase N2: Unary Facts 連携 ＆ equiv_of_meets 厳密合成)](1045-connect-capability-unary-facts-to-dag-symexec-and-strict-equiv-of-meets.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [proof_verifier.scm](../../ulisp/compiler/proof_verifier.scm) — TCB 外の DSL/統計/CLI と極小検証カーネル境界の整理
- [ ] `ulisp/axiom/equiv/kernel.scm`（新規） — 極小 TCB 証明チェッカー上位エントリ・`*proof-seal-cap*` 発行
- [ ] `ulisp/axiom/equiv/obs_spec.scm`（新規） — `define-obs-spec`（`sysv-amd64-obs`, `aapcs64-obs`：`mem-eq-outside-scratch?`・Callee-saved・`%c-call`/`%syscall` トレース仕様）

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1038-split-proof-verifier-tcb-and-define-obs-spec`

1. <!-- TODO: refine implementation plan in polish-issue -->

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] <!-- TODO: refine concrete DoD items in polish-issue -->
