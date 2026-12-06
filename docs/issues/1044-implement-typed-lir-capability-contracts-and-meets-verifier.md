---
ID: 1044
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] `L_lir_core` 型付きアセンブリ契約（メモリケイパビリティ `borrow` ＆ ランク関数 `decreases`）と `Meets` 検査器 (ID: 1044)

## 1. 概要 / Summary

ULisp の既存 `define/total`・境界チェック除去は主に Scheme AST 層を対象としており、C99 フロントエンドから降格された低水準ポインタ操作や Restricted Actor 内アリーナ操作が行われる `L_lir_core` レベルでは、NoCompiler の型付きアセンブリ（`#:` 注釈によるレジスタ型・算術制約・`borrow ρ ↦ bytes[8n] ro/rw` メモリケイパビリティ・停止性ランク関数 `decreases k`）に相当する構造契約が未整備である。

本 Issue（Phase N1）では、`ulisp/axiom/typed_lir.scm` を新設し、`L_lir_core` 関数の入口・ループ先頭・出口に対する型・所有権・メモリケイパビリティ・`decreases k` 契約を検証して $\mathrm{Meets}(c, \sigma)$ を発行するとともに、安全が証明された配列・アリーナ境界チェック命令の安全除去と FBIP 一意性解析統合を実現する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §3.1, §3.6, §5.1 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1038 (Phase F1: TCB 分離 ＆ define-obs-spec)](1038-split-proof-verifier-tcb-kernel-and-add-define-obs-spec.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] `ulisp/axiom/typed_lir.scm`（新規） — `L_lir_core` 型付きアセンブリ契約（レジスタ型・`borrow` メモリケイパビリティ・`decreases k`）および `Meets` 検査器
- [ ] [lir_verifier.scm](../../ulisp/lir/lir_verifier.scm) — `L_lir_core` 検証ゲートとの契約照合接続
- [ ] [120_alias_escape.scm](../../ulisp/frontend/120_alias_escape.scm) — FBIP 一意性解析・独立アリーナ非重複情報の契約連携

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1044-typed-lir-capability-contracts-and-meets`

1. <!-- TODO: refine implementation plan in polish-issue -->

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] <!-- TODO: refine concrete DoD items in polish-issue -->
