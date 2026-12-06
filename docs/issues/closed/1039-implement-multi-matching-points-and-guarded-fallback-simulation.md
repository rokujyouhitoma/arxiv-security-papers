---
ID: 1039
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] マルチ Matching Points シミュレーション検証 ＆ ガード付き投機フォールバック (`equiv-proof` v2) 実装 (ID: 1039)

## 1. 概要 / Summary

既存の [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm) v2 は単一 Cut Point の関係不変条件検査にとどまり、複数ループ・外部呼出し前後・投機最適化でガード条件が不成立となった際に元コードのブロックへ戻す **ガード付きフォールバック合流点**（例：ICU 型の「ループ内冗長スタックリロードをレジスタ保持へ昇格し、変更時のみ `L_reload_point <-> R_fallback` へ合流させる」パターン）を一般的な形で証明できなかった。

本 Issue（Phase F2）では、`ulisp/axiom/equiv/` 配下に [normalize.scm](../../../ulisp/axiom/equiv/normalize.scm)・[symexec.scm](../../../ulisp/axiom/equiv/symexec.scm)・[simulation.scm](../../../ulisp/axiom/equiv/simulation.scm) を構築し、複数 Matching Points 対応の `equiv-proof` v2 スキーマと、経路条件分割・ガード付き投機フォールバック合流を含む区間シミュレーション帰納検証を実装した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §3.2, §3.3, §3.4 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1016 (内蔵証明検証器 v2)](1016-implement-embedded-proof-verifier-relational-equivalence-and-ai-superopt.md)
  - [Issue #1038 (Phase F1: TCB 分離 ＆ define-obs-spec)](1038-split-proof-verifier-tcb-kernel-and-add-define-obs-spec.md)
  - [Issue #1040 (Phase F3: 純粋 Scheme BV/CDCL ソルバ ＆ 具体反例生成)](../1040-implement-pure-scheme-bv-cdcl-solver-and-counterexample-gen.md)
  - [Issue #1045 (Phase N2: ケイパビリティ由来非重複 Unary Facts の DAG/Read-over-Write 簡約連携)](../1045-connect-capability-unary-facts-to-dag-symexec-and-strict-equiv-of-meets.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [normalize.scm](../../../ulisp/axiom/equiv/normalize.scm)（新規） — Hash-consing Term DAG（`%equiv-intern`）、mod $2^{64}$ 線形式正規化、Read-over-Write＋`disjoint-base` 簡約、制限付き補題展開、仮定等式閉包、`axiom-register-implication-solver!` フック
- [x] [symexec.scm](../../../ulisp/axiom/equiv/symexec.scm)（新規） — 5 要素記号状態実行、`%load`/`%store` 2/3 引数両対応、Matching Point 区間マルチパス記号実行 `axiom-sym-exec-until-matches`（CWE-835 `uncut-cycle` 検出含む）
- [x] [simulation.scm](../../../ulisp/axiom/equiv/simulation.scm)（新規） — `equiv-proof` v2 パーサ（`parse-equiv-proof-v2`・全称限量子付きインライン補題正規化・`non-overlapping?` 抽出）、マルチ Matching Points 帰納検証 ＆ ガード付き投機フォールバック放電 ＆ 到達全左経路カバレッジ検証
- [x] [kernel.scm](../../../ulisp/axiom/equiv/kernel.scm) ＆ [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm) — `equiv-proof` v2 への `TotalEquiv` 接続および重複定義（473 行）の完全除去
- [x] [Makefile](../../../ulisp/Makefile) ＆ [test_axiom_simulation.scm](../../../ulisp/tests/test_axiom_simulation.scm)（新規） — `COMPILER_BASE` 登録、`test_axiom_simulation` ターゲット（19/19 PASS）

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **記号実行の経路爆発・無限ループ展開による DoS** | CWE-835 / CWE-400 | `axiom-sym-exec-until-matches` が未切断バックエッジを `'uncut-cycle` で即時拒否し、区間燃料 `*proof-equiv-max-steps*` と深さ上限 `64` でフェイルクローズ。 |
| **ガード不成立分岐・フォールバック合流点の見落としによる偽陽性検証** | CWE-754 | 分岐両枝の経路条件照合に加え、全右経路とペア先 Matching Point / Return の検証、さらに到達左経路の未カバー検知 (`uncovered-left-path`) で分岐ドロップを全面拒否。 |
| **不正 `equiv-proof` v2 S 式／循環補題／偽造シール混入** | CWE-20 / CWE-807 | `parse-equiv-proof-v2` の厳密検証、`%equiv-norm-core-d` 補題深度制限（8 段）、`axiom-forged-ast?` による偽造封印拒否。 |

---

## 5. 実装サマリー / Implementation Summary

Target Branch: `feat/1039-multi-matching-points-and-guarded-fallback-simulation`

1. **`normalize.scm` 分離 ＆ 高度化**: `proof_verifier.scm` から DAG 正規化エンジンを抽出し、`non-overlapping?` 由来 `disjoint-base` Read-over-Write 簡約と経路条件（`je` true / `jne` false）等式置換＋Phase F3 含意ソルバフックを追加。
2. **`symexec.scm` 分離 ＆ 区間実行**: `proof-sym-step` / `proof-sym-exec-cfg` を抽出し、任意ラベル間マルチパス探索 `axiom-sym-exec-until-matches`（未切断サイクル・予算超過・欠落ラベル検出付き）を実装。
3. **`simulation.scm` 実装 ＆ カーネル接続**: `equiv-proof` v2 パーサ・`(equal-machine-state? L R)`／`mem-eq-outside-scratch?`／一般等式群検査・ICU 型レジスタ昇格＋比較ガード付きフォールバック放電を実装し、`axiom-equiv-verify-total` へ統合。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `ulisp/axiom/equiv/normalize.scm`, `symexec.scm`, `simulation.scm` が実装され、`equiv-proof` v2 スキーマがパース・検証できること
- [x] ICU 型の「レジスタ昇格＋ガード付き投機フォールバック (`L_reload_point <-> R_fallback`)」および複数 Matching Points（Entry / Loop Head / Fallback / Exit）の正例が検証 PASS すること
- [x] 状態復元漏れ・`%rbx` 破壊・未到達フォールバック枝・バックエッジ未切断 (`uncut-cycle`)・不正スキーマ (`CWE-20`)・偽造シール (`CWE-807`) が確実に REJECT されること
- [x] 既存の `make -C ulisp test_proof_equiv_v2`（**20/20 PASS**）を維持し、`make -C ulisp lint_sexpr test_axiom_kernel test_axiom_simulation test_proof_dsl proof_check check_scheme_no_diff` がすべて PASS すること（`test_axiom_kernel`: **42/42**, `test_axiom_simulation`: **19/19**, `test_proof_dsl`: **28/28**, `proof_check`: `PROOF_CONTRACTS_OK`, `check_scheme_no_diff`: `0 diff lines`）
