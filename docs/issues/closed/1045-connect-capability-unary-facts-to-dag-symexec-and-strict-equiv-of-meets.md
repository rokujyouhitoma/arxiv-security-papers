---
ID: 1045
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] ケイパビリティ由来非重複 Unary Facts の Term DAG / Read-over-Write 簡約連携 ＆ `equiv_of_meets` 厳密合成 (ID: 1045)

## 1. 概要 / Summary

NoCompiler では、型検査器側で証明されたメモリ領域の非重複性（$[p, p+8) \cap [q, q+8) = \emptyset$）を記号実行時の Read-over-Write 簡約（`load(store(M, q, x), p) = load(M, p)`）へ直接供給し、さらに $\mathrm{Meets}(c_L, \sigma_L) \land \mathrm{Meets}(c_R, \sigma_R) \land \mathrm{PartialEquiv}(c_L, c_R, P, O) \land (P_L \implies P_R) \implies \mathrm{TotalEquiv}$ 定理（`equiv_of_meets`）で安全性と機能等価性を厳密結合している。

本 Issue（Phase N2）では、Phase N1 ([Issue #1044](./1044-implement-typed-lir-capability-contracts-and-meets-verifier.md)) のケイパビリティ型検査器および [dataflow.scm](../../../ulisp/compiler/dataflow.scm) が導出した非重複制約・Unary Facts を既存 2 次元 Term DAG・[normalize.scm](../../../ulisp/axiom/equiv/normalize.scm) 記号実行へ自動連携し、かつ事前条件非強化（$P_L \implies P_R$）を含む `equiv_of_meets` 厳密合成検査を完成させた。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §3.1, §3.2, §3.3, §3.6 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1038 (Phase F1: TCB 分離)](./1038-split-proof-verifier-tcb-kernel-and-add-define-obs-spec.md)
  - [Issue #1039 (Phase F2: マルチ Matching Points ＆ DAG 正規化)](./1039-implement-multi-matching-points-and-guarded-fallback-simulation.md)
  - [Issue #1040 (Phase F3: 純粋 Scheme BV/CDCL ソルバ)](./1040-implement-pure-scheme-bv-cdcl-solver-and-counterexample-gen.md)
  - [Issue #1044 (Phase N1: Typed LIR ケイパビリティ契約 ＆ Meets)](./1044-implement-typed-lir-capability-contracts-and-meets-verifier.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [normalize.scm](../../../ulisp/axiom/equiv/normalize.scm) — `typed_lir.scm` および Unary Facts 由来の非重複領域 `(disjoint-range ...)` / `(disjoint-base ...)` による Read-over-Write 簡約接続 (`%equiv-base-matches?` ＆ `%equiv-mem-non-alias?`)
- [x] [kernel.scm](../../../ulisp/axiom/equiv/kernel.scm) — `equiv_of_meets` 厳密合成エントリ `axiom-equiv-of-meets-verify`（`Meets(c_L) ∧ Meets(c_R) ∧ PartialEquiv ∧ (P_L => P_R)` の 4 条件検証と `*proof-seal-cap*` 封緘）
- [x] [typed_lir.scm](../../../ulisp/axiom/typed_lir.scm) — 検証済み `borrow` 契約から非重複 Unary Facts を生成する `axiom-contract->unary-facts`
- [x] [dataflow.scm](../../../ulisp/compiler/dataflow.scm) — `dataflow-export-unary-facts-with-contract` によるケイパビリティ由来非重複領域情報の統合エクスポート
- [x] [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm) — `AXIOM-EQUIV-OF-MEETS-FAIL` (CWE-345) 診断登録
- [x] [Makefile](../../../ulisp/Makefile) ＆ [test_axiom_equiv_of_meets.scm](../../../ulisp/tests/test_axiom_equiv_of_meets.scm)（新規） — `test_axiom_equiv_of_meets` ターゲットおよび包括回帰テスト

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **書き換え側契約による事前条件の密かな強化 ($P_L \not\implies P_R$) を許す不健全最適化** | CWE-345 | `axiom-equiv-of-meets-verify` は `bv_solver.scm` (`axiom-bv-check-formula`) を用いて $P_L \implies P_R$ を厳密検証し、成立しない場合は反例とともに即拒否（`precondition-strengthened`）。 |
| **未証明の非重複仮定を RoW 簡約へ注入することによるエイリアシング誤等価化** | CWE-787 / CWE-843 | `axiom-contract->unary-facts` は契約有効性と借用排他性検査通過時のみ `disjoint-range` を出力し、`normalize.scm` 側でも区間内チェックを実施。 |
| **`Meets(c_L)` または `Meets(c_R)` を省略して `:total-equiv` を発行する検証抜け** | CWE-693 | `Meets(c_L)`・`Meets(c_R)`・`PartialEquiv`・`(P_L => P_R)` の 4 条件全成立時のみ `(:total-equiv :equiv-of-meets :equiv-verified)` を封印発行。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1045-capability-unary-facts-dag-and-equiv-of-meets`

1. **ケイパビリティ由来 Unary Facts の導出 (`typed_lir.scm`, `dataflow.scm`)**
   - `axiom-contract->unary-facts` および `dataflow-export-unary-facts-with-contract` を実装。
2. **Term DAG Read-over-Write 簡約連携 (`normalize.scm`)**
   - `%equiv-mem-non-alias?` に `disjoint-range` ＆ `%equiv-base-matches?`（`sym-in` 対応）を追加。
3. **`equiv_of_meets` 厳密合成検査器 (`kernel.scm`, `proof_verifier.scm`)**
   - `axiom-equiv-of-meets-verify` と `%axiom-check-pre-implication` を実装し、`AXIOM-EQUIV-OF-MEETS-FAIL` を登録。
4. **`Makefile` ＆ テスト (`ulisp/tests/test_axiom_equiv_of_meets.scm`)**
   - 全 16 件の RoW 簡約・`P_L => P_R`・`Meets(c_L)/Meets(c_R)` 合成テストを実施。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `typed_lir.scm` / `dataflow.scm` 由来の非重複 Unary Facts（`disjoint-base` / `disjoint-range`）が `normalize.scm` の Read-over-Write 簡約へ連携され、安全なストア並び替え・冗長ロード除去が自動成立すること
- [x] `kernel.scm` の `axiom-equiv-of-meets-verify` が $\mathrm{Meets}(c_L) \land \mathrm{Meets}(c_R) \land \mathrm{PartialEquiv} \land (P_L \implies P_R)$ を厳密検査し、$P_L \not\implies P_R$（事前条件強化）や `Meets(c_R)` 不合格を 100% 拒否すること
- [x] 4 条件すべて合格時のみ `*proof-seal-cap*`（`:equiv-of-meets` ＆ `:equiv-verified`）が発行されること
- [x] `make -C ulisp lint_sexpr test_axiom_equiv_of_meets test_axiom_typed_lir test_axiom_kernel test_axiom_simulation test_axiom_bv_solver check_scheme_no_diff` がすべて PASS すること

---

## 7. 検証結果 / Verification Results

| 検証項目 | 結果 | 備考 |
| :--- | :--- | :--- |
| `make -C ulisp lint_sexpr` | PASS | 全 340 ファイル S 式括弧バランス検証 |
| `make -C ulisp test_axiom_equiv_of_meets` | **16/16 PASS** | `disjoint-range` RoW 簡約・`P_L => P_R` 非強化・`Meets(c_L)/Meets(c_R)` 合成封緘 |
| `make -C ulisp test_axiom_typed_lir` | **33/33 PASS** | Phase N1 Typed LIR 回帰なし |
| `make -C ulisp test_axiom_kernel` | **42/42 PASS** | Phase F1 TCB カーネル回帰なし |
| `make -C ulisp test_axiom_simulation` | **19/19 PASS** | Phase F2 投機フォールバック回帰なし |
| `make -C ulisp test_axiom_bv_solver` | **21/21 PASS** | Phase F3 BV CDCL 反例回帰なし |
| `make -C ulisp check_scheme_no_diff` | PASS | `0 diff lines` (baseline `b2bdef9ad`) |
| TCB 分離監査 (`axiom/equiv/*.scm`) | PASS | 禁止コード参照 0 件 |
