---
ID: 1044
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] `L_lir_core` 型付きアセンブリ契約（メモリケイパビリティ `borrow` ＆ ランク関数 `decreases`）と `Meets` 検査器 (ID: 1044)

## 1. 概要 / Summary

ULisp の既存 `define/total`・境界チェック除去は主に Scheme AST 層を対象としており、C99 フロントエンドから降格された低水準ポインタ操作や Restricted Actor 内アリーナ操作が行われる `L_lir_core` レベルでは、NoCompiler の型付きアセンブリ（`#:` 注釈によるレジスタ型・算術制約・`borrow ρ ↦ bytes[8n] ro/rw` メモリケイパビリティ・停止性ランク関数 `decreases k`）に相当する構造契約が未整備であった。

本 Issue（Phase N1）では、[typed_lir.scm](../../../ulisp/axiom/typed_lir.scm) を新設し、`L_lir_core` 関数の入口・ループ先頭・出口に対する型・所有権・メモリケイパビリティ・`decreases k` 契約を検証して $\mathrm{Meets}(c, \sigma)$ を発行するとともに、安全が証明された配列・アリーナ境界チェック命令の安全除去と FBIP 一意性解析統合を実現した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §3.1, §3.6, §5.1 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1038 (Phase F1: TCB 分離 ＆ define-obs-spec)](./1038-split-proof-verifier-tcb-kernel-and-add-define-obs-spec.md)
  - [Issue #1041 (Phase F4: L_lir_core ABI 構造安全 ＆ 定数時間性検査)](./1041-implement-abi-safety-and-constant-time-security-checker.md)
  - [Issue #1045 (Phase N2: Unary Facts 連携 ＆ equiv_of_meets 厳密合成)](../1045-connect-capability-unary-facts-to-dag-symexec-and-strict-equiv-of-meets.md)
  - [Issue #1046 (Phase N3: safe skeleton / verify-text バイナリ突合)](../1046-implement-safe-skeleton-and-verify-text-binary-matching-tool.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [typed_lir.scm](../../../ulisp/axiom/typed_lir.scm)（新規） — `L_lir_core` 型付きアセンブリ契約パーサ (`define-lir-contract`)、レジスタ型・`borrow` メモリケイパビリティ (`ro`/`rw`)・`decreases k` 停止性ランク検査器 (`axiom-check-lir-meets`)、境界チェック除去 (`axiom-eliminate-proven-bounds-checks`)
- [x] [kernel.scm](../../../ulisp/axiom/equiv/kernel.scm) — `axiom-meets-hook-register!` による Phase N1 `Meets` 検査フック接続および `*proof-seal-cap*` 連携
- [x] [lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm) — `lir-verify-function-contract` による `L_lir_core` 検証ゲート契約照合接続
- [x] [120_alias_escape.scm](../../../ulisp/frontend/120_alias_escape.scm) — FBIP 一意性解析・非エスケープ領域からの `alias-export-borrow-hints` 連携
- [x] [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm) — `AXIOM-MEETS-001`〜`003` SAST ルール登録
- [x] [Makefile](../../../ulisp/Makefile) ＆ [test_axiom_typed_lir.scm](../../../ulisp/tests/test_axiom_typed_lir.scm)（新規） — `COMPILER_BASE` 登録および `test_axiom_typed_lir` ターゲット追加

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **配列・アリーナ境界外アクセスおよび `ro` borrow 領域への不正書込** | CWE-125 / CWE-787 | `axiom-check-lir-meets` で全 `load`/`store` オフセットが宣言済み `(borrow base len mode)` 範囲 `[0, len)` に収まること、`ro` 領域への `store` が 0 件であること、かつ重複する可変借用（`rw` vs `rw`/`ro` エイリアス）が無いことを静的に強制（`AXIOM-MEETS-001`）。 |
| **ループ後退辺でランク関数が非減少となる無限ループ注入** | CWE-835 | `(decreases <rank>)` 契約が指定されたループ後退辺について、反復後デルタ `< 0` かつ終了ガード存在を厳密検証し、非減少や欠落を拒否（`AXIOM-MEETS-002`）。 |
| **未証明の `:meets-verified` / `:bounds-checked` シール偽造による検査回避** | CWE-807 | ケイパビリティ証明済み境界チェック除去および `Meets` 合格印は TCB ケイパビリティ `*proof-seal-cap*` 経由でのみ付与し、生属性を拒否（`AXIOM-MEETS-003`）。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1044-typed-lir-capability-contracts-and-meets`

1. **`ulisp/axiom/typed_lir.scm` 型付き LIR 契約 ＆ `Meets` 検査器の構築**
   - `axiom-valid-lir-contract?`, `axiom-check-lir-meets`, `axiom-eliminate-proven-bounds-checks`, `axiom-install-typed-lir-meets-hook!` を実装。
2. **既存パイプライン連携 (`kernel.scm`, `lir_verifier.scm`, `120_alias_escape.scm`)**
   - `alias-export-borrow-hints` と `lir-verify-function-contract` を接続し、`axiom-meets-hook-register!` 経由で `TotalEquiv` ゲートへ統合。
3. **診断登録 ＆ テスト (`proof_verifier.scm`, `Makefile`, `ulisp/tests/test_axiom_typed_lir.scm`)**
   - `AXIOM-MEETS-001`〜`003` 登録および全 33 件の単体・統合テストを実施。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `ulisp/axiom/typed_lir.scm` が実装され、`borrow`（`ro`/`rw`）・レジスタ型・`decreases k` 契約を検証する `axiom-check-lir-meets` が機能すること
- [x] `ro` 領域書込・`borrow` 境界外アクセス・可変借用エイリアス（`AXIOM-MEETS-001`）および非減少ランク（`AXIOM-MEETS-002`）が 100% 拒否されること
- [x] `axiom-eliminate-proven-bounds-checks` により証明済み境界チェックが安全除去され、`axiom-meets-hook-register!` 経由で `kernel.scm` の `TotalEquiv` ゲートと連動すること
- [x] `make -C ulisp lint_sexpr test_axiom_typed_lir test_axiom_kernel test_proof_equiv_v2 check_scheme_no_diff` がすべて PASS すること

---

## 7. 検証結果 / Verification Results

| 検証項目 | 結果 | 備考 |
| :--- | :--- | :--- |
| `make -C ulisp lint_sexpr` | PASS | 全 340 ファイル S 式括弧バランス検証 |
| `make -C ulisp test_axiom_typed_lir` | **33/33 PASS** | borrow `ro`/`rw`・範囲・`decreases k`・BCE・`kernel.scm` フック・`lir_verifier`・`120_alias_escape` |
| `make -C ulisp test_axiom_kernel` | **42/42 PASS** | Phase F1 TCB カーネル回帰なし |
| `make -C ulisp test_axiom_superopt_pipeline` | **34/34 PASS** | Phase F6 E2E パイプライン回帰なし |
| `make -C ulisp test_proof_equiv_v2` | **20/20 PASS** | Proof Verifier v2 回帰なし |
| `make -C ulisp check_scheme_no_diff` | PASS | `0 diff lines` (baseline `86714a587`) |
