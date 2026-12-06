---
ID: 1016
種別: Feature
優先度: High
ステータス: Closed (Done)
---

# [FEAT/ENH] 内蔵証明検証器 v2：Lean 概念ベースの機械語・LIR 機能等価性検証、S 式証明書 ＆ Verified AI Superoptimization 基盤 (ID: 1016)

## 1. 概要 / Summary

[Issue #994](994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md)（`proof_verifier.scm`：`*proof-seal-cap*`, `define/total`, `define-theorem`）および [Issue #997](997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md)（`lir_semantics.scm`：`define-lir-op` 単一正本）を土台とし、[DSN-33-46](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md) に基づく **Lean 概念ベースのコンパイラ内蔵証明検証器（機能等価性検証 ＆ Verified AI Superoptimization）** を実装した。

1. **「探索（AI / 最適化）」と「検証（極小証明カーネル）」の分離（TCB 極小化）**:
   - AI エージェントや超最適化器が提案する最適化候補 $c_R$ および証明書を未検証のまま信頼せず、`lir_semantics.scm` 単一正本に基づく内蔵証明カーネルが `TotalEquiv`（停止性＋メモリ/アリティ安全性＋観測等価性 `ObsEq`）を機械検証し、合格時のみ `*proof-seal-cap*` 封緘を付与して採用する。
2. **直線・分岐 LIR 記号実行 ＆ 正規化エンジン（Phase 1）**:
   - `lir-sem-op-sym-kind` から射影された記号実行器 `proof-sym-step`、`equiv-norm-expr`（mod $2^{64}$ `lir-sem-u64` 線形・ビット演算・ストア転送/非エイリアス正規化＋Hash-consed DAG）、および全 CFG リーフの Path Condition 検査による `proof-verify-partial-equiv` を実装した。
3. **ループ S 式証明書（`define-equiv-certificate`）＆ 条件付き補題・`TotalEquiv` 合成（Phase 2）**:
   - Cut Point 分割と関係不変条件（レジスタリネーミング対応）による `proof-verify-equiv-certificate`、書換え補題 `proof-register-rewrite-lemma!`、`dataflow-export-unary-facts` 非エイリアス Unary Fact 再利用、および `proof-verify-total-equiv`（`equiv-of-meets`）を実装した。
4. **Verified AI Superoptimization CLI (`--verify-equiv` / `--export-lean4`) ＆ 疎結合 I/F（Phase 3）**:
   - `proof-verify-superopt-candidate`、`--verify-equiv` / `--export-lean4`（[Issue #1005](../1005-beat-gcc-o2-across-all-lua-547-workloads.md) 等の超最適化検証・任意 Lean 4 エクスポート）、および S 式 IR・`define-equiv-certificate`・`*proof-seal-cap*`・`(diagnostic ...)` のみに依存する疎結合境界を確立した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 (内蔵証明検証器：Lean 型契約・機能等価性 ＆ AI Superopt 設計書)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [DSN-33-42 (LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [DSN-33-45 (内蔵 SAST/DAST ＆ ハードニング C99 設計書)](../../designs/DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)
  - [Issue #994 (Lean 型契約検証ゲート)](994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md)
  - [Issue #997 (LIR 実行可能形式意味論 SSOT)](997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md)
  - [Issue #1005 (Lua 5.4.7 GCC -O2 全面撃破)](../1005-beat-gcc-o2-across-all-lua-547-workloads.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm)（`proof-sym-step`・`equiv-norm-expr` 正規化 DAG・`define-equiv-certificate`・`proof-register-rewrite-lemma!`・`proof-verify-total-equiv` / `proof-verify-superopt-candidate` / `proof-export-lean4-obligation`）
- [x] [lir_semantics.scm](../../../ulisp/lir/lir_semantics.scm)（`lir-sem-op-sym-kind` 記号代数射影メタデータ・`lir-sem-u64`）
- [x] [dataflow.scm](../../../ulisp/compiler/dataflow.scm)（`dataflow-export-unary-facts` 非重複メモリ・値域ファクト出力）
- [x] [driver.scm](../../../ulisp/compiler/driver.scm) / [module_header.scm](../../../ulisp/compiler/module_header.scm) / [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm)（`--verify-equiv` / `--export-lean4` CLI 統合およびシンボルエクスポート）
- [x] [test_proof_equiv_v2.scm](../../../ulisp/tests/test_proof_equiv_v2.scm) / [Makefile](../../../ulisp/Makefile)（直線/分岐/ループ等価性・誤最適化拒否・偽造シール拒否・Superopt ゲート・Lean 4 出力回帰テスト `test_proof_equiv_v2` 追加）

---

## 4. 実装結果・検証実績 / Verification Summary

Target Branch: `feat/1016-implement-embedded-proof-verifier-relational-equivalence-and-ai-superopt`

- **単体・統合テスト**: `make -C ulisp test_proof_equiv_v2` **20/20 PASS**、`make -C ulisp test_proof_dsl` **28/28 PASS**、`make -C ulisp test_lir_semantics` **PASS**、`make -C ulisp test_lir_verifier` **57/57 PASS**。
- **CLI E2E 実証**: `build/ulisp-modular --verify-equiv` にて正当候補の受理（exit 0: `VERIFIED TotalEquiv: candidate sealed`）・誤最適化の反例付き拒否（exit 1: `REJECTED TotalEquiv`）・`--export-lean4` 定理生成（`BitVec 64`）を確認。
- **3 段階セルフホスティングブートストラップ**: `./ulisp/bootstrap.sh` にて Stage 0a/0b/0c 全通過＋Stage 2 == Stage 3 モジュラー ELF ビット同一（`SHA-256: 54b4b863b6...`）を確認。
- **回帰ゲート**: `make -C ulisp test_fast lint_sexpr verify_zero_gauche` 100% PASS。

---

## 5. 完了条件 / Success Criteria (DoD)

- [x] `make -C ulisp test_proof_dsl`、`make -C ulisp test_proof_equiv_v2`、`make -C ulisp test_lir_semantics`、`make -C ulisp test_lir_verifier`、`make -C ulisp test_fast`、`make -C ulisp lint_sexpr verify_zero_gauche` が 100% PASS。
- [x] 新規テスト（20/20 PASS）にて直線・分岐・ループ `PartialEquiv`/`TotalEquiv` 証明書受理と意図的な誤最適化・偽造 `*proof-seal-cap*` 100% 拒否（反例診断出力含む）を検証済み。
- [x] `--verify-equiv` および `--export-lean4` CLI が E2E で動作し、疎結合 I/F 境界を維持。
- [x] 3 段階セルフホスティング（`Stage 2 == Stage 3`）および Stage 0a/0b/0c ゲートを通過。
