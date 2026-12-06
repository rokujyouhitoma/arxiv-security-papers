---
ID: 1016
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] 内蔵証明検証器 v2：Lean 概念ベースの機械語・LIR 機能等価性検証、S 式証明書 ＆ Verified AI Superoptimization 基盤 (ID: 1016)

## 1. 概要 / Summary

[Issue #994](closed/994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md)（`proof_verifier.scm`：`*proof-seal-cap*`, `define/total`, `define-theorem`）および [Issue #997](closed/997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md)（`lir_semantics.scm`：`define-lir-op` 単一正本）を土台とし、[DSN-33-46](../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md) に基づく **Lean 概念ベースのコンパイラ内蔵証明検証器（機能等価性検証 ＆ Verified AI Superoptimization）** を実装する。

1. **「探索（AI / 最適化）」と「検証（極小証明カーネル）」の分離（TCB 極小化）**:
   - AI エージェントや超最適化器が提案する最適化候補 $c_R$ および証明書を一切信頼せず、`lir_semantics.scm` 単一正本に基づく内蔵証明カーネルが `TotalEquiv`（停止性＋メモリ安全性＋観測等価性 `ObsEq`）を機械検証し、合格時のみ `*proof-seal-cap*` 封緘を付与して採用する。
2. **直線・分岐 LIR 記号実行 ＆ 正規化エンジン（Phase 1）**:
   - `define-lir-op` から射影された記号実行器 `sym-step`、mod $2^{64}$ 線形正規化＋Hash-consed DAG、Path Condition 検査による `PartialEquiv` 検証を実装し、Pass 133 / Pass 143 ピープホール規則へ適用する。
3. **ループ S 式証明書（`define-equiv-certificate`）＆ 条件付き補題・`TotalEquiv` 合成（Phase 2）**:
   - Cut Point と関係不変条件によるループ等価性検査、キャリー正規化、`define-rewrite-lemma`、`dataflow.scm` 非エイリアス Unary Fact 再利用、および `equiv-of-meets`（`define/total` + `lir_verifier.scm` + `PartialEquiv`）を実装する。
4. **Verified AI Superoptimization CLI (`--verify-equiv`) ＆ 製品切り出し向け疎結合 I/F（Phase 3）**:
   - ホット関数（Lua 5.4.7 等 / [Issue #1005](1005-beat-gcc-o2-across-all-lua-547-workloads.md)）に対する AI 最適化→検証採用ループおよび任意の Lean 4 エクスポートを構築する。
   - 将来の個別製品切り出し（スタンドアロン SAST/DAST・独立検証器化）を見据え、コンパイラ本体との境界を S 式 IR・`define-equiv-certificate`・`*proof-seal-cap*`・`(diagnostic ...)` のみに限定する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 (内蔵証明検証器：Lean 型契約・機能等価性 ＆ AI Superopt 設計書)](../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [DSN-33-42 (LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [DSN-33-45 (内蔵 SAST/DAST ＆ ハードニング C99 設計書)](../designs/DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)
  - [Issue #994 (Lean 型契約検証ゲート)](closed/994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md)
  - [Issue #997 (LIR 実行可能形式意味論 SSOT)](closed/997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md)
  - [Issue #1005 (Lua 5.4.7 GCC -O2 全面撃破)](1005-beat-gcc-o2-across-all-lua-547-workloads.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [proof_verifier.scm](../../ulisp/compiler/proof_verifier.scm)（`sym-step`・正規化 DAG・`define-equiv-certificate`・`define-rewrite-lemma`・`TotalEquiv` 検証カーネル拡張）
- [ ] [lir_semantics.scm](../../ulisp/lir/lir_semantics.scm)（記号実行射影メタデータ・ビットベクトル制約記述の整備）
- [ ] [dataflow.scm](../../ulisp/compiler/dataflow.scm)（非重複メモリ・範囲不変条件等の Unary Fact エクスポート）
- [ ] [diagnostic.scm](../../ulisp/compiler/diagnostic.scm)（等価性検証失敗時の反例・未証明 Cut Point 向け構造化 `(diagnostic ...)` 出力）
- [ ] [driver.scm](../../ulisp/compiler/driver.scm) / [pass_manager.scm](../../ulisp/compiler/pass_manager.scm)（`--verify-equiv`・任意 Lean 4 エクスポート CLI 統合）
- [ ] [ulisp/tests/](../../ulisp/tests/)（直線/分岐/ループ等価性・誤最適化拒否・ピープホール自己検証・`TotalEquiv` 回帰テスト）

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1016-implement-embedded-proof-verifier-relational-equivalence-and-ai-superopt`

> ※ 詳細なステップ分割・ソルバ実装仕様・セルフホスト制約検証は `polish-issue` フェーズで確定する。

1. **Phase 1**: `lir_semantics.scm` からの `sym-step` 射影、mod $2^{64}$ 線形正規化＋Hash-consed DAG、Path Condition `PartialEquiv` 検査の実装。
2. **Phase 2**: `define-equiv-certificate` Cut Point 検査、キャリー正規化、`define-rewrite-lemma`、`dataflow.scm` Unary Fact 連携、`TotalEquiv` (`equiv-of-meets`) 合成の実装。
3. **Phase 3**: `--verify-equiv` AI Superoptimization ループ、任意 Lean 4 エクスポート、および将来の独立製品化に向けた疎結合 I/F 境界テストの整備。

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] `polish-issue` にて詳細な実装計画・脅威モデル・各 Phase の受け入れ基準を策定済みである。
- [ ] 実装完了後、`make -C ulisp test_fast` および新規証明検証テスト（誤最適化候補の確実な拒否を含む）が 100% PASS すること。
- [ ] 3 段階セルフホスティング（`Stage 2 == Stage 3`）および Stage 0b 証明契約ゲートを通過すること。
