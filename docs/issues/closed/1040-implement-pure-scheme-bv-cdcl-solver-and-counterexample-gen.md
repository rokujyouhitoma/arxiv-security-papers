---
ID: 1040
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] 純粋 Scheme ビットベクトル決定手続き (`bv_solver.scm` / CDCL SAT) ＆ 具体反例生成 (ID: 1040)

## 1. 概要 / Summary

従来の `equiv-norm-expr` は mod $2^{64}$ の線形展開・登録済み書き換え補題による構文同型判定のみで、補題でカバーされないビット演算トリックや条件分岐（例：`(+ x y) = (+ (bit-xor x y) (shl (bit-and x y) 1))`、`(- x y) = (+ x (+ (bit-not y) 1))`、符号拡張／オーバーフロー条件）を自動決定できず、また不成立時に AI エージェントへ具体的な入力値の反例を提示できなかった。

本 Issue（Phase F3）では、外部 Lean 4 / Z3 に一切依存しない **純粋 Scheme 製ビットブラスト＋軽量 CDCL SAT ソルバ（[bv_solver.scm](../../../ulisp/axiom/equiv/bv_solver.scm)）** を実装し、含意命題 $\text{Pre} \land \Phi_L \land \Phi_R \implies \text{Rel}'$ の自動決定および不成立時の具体的 64-bit 反例付き `(diagnostic ...)` S 式生成を実現した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §3.5, §4, §5.1 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1039 (Phase F2: マルチ Matching Points 検証)](1039-implement-multi-matching-points-and-guarded-fallback-simulation.md)
  - [Issue #1042 (Phase F5: Reference VM 事前フィルタ ＆ 反例クロスチェック統合)](../1042-integrate-lir-vm-differential-prefilter-and-counterexample-crosscheck.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [bv_solver.scm](../../../ulisp/axiom/equiv/bv_solver.scm)（新規） — 純粋 Scheme CDCL SAT エンジン（2-Watched Literals / 1-UIP 学習節 / 非クロノロジカルバックジャンプ / VSIDS / 衝突予算上限フェイルクローズ）、定数伝播・Tseitin CSE 付きビットブラスト器（幅 8 段階反例探索＋厳密 64-bit ビットスライス帰納証明 `%bv-solve-eq-inductive`）、64-bit 具体評価・反例デコーダ
- [x] [obs_spec.scm](../../../ulisp/axiom/equiv/obs_spec.scm) ＆ [simulation.scm](../../../ulisp/axiom/equiv/simulation.scm) — `obs-spec-check-states-with-eq` 経由で `end-R == '%return` および `equal-machine-state?` へ `axiom-check-implication` を透過接続し、補題なしでも BV 証明・反例伝播を実現
- [x] [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm) — `AXIOM-EQUIV-CEX` SAST ルール登録および構造化反例診断 `proof-format-bv-counterexample-diagnostic!` 追加
- [x] [Makefile](../../../ulisp/Makefile) ＆ [test_axiom_bv_solver.scm](../../../ulisp/tests/test_axiom_bv_solver.scm)（新規） — `COMPILER_BASE` 登録、`test_axiom_bv_solver` ターゲット（**21/21 PASS**）

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **難解または悪意ある探索式による SAT 組合せ爆発 (DoS)** | CWE-400 / CWE-835 | `*axiom-bv-max-conflicts*`（規定 `4096`）到達時はタイムアウトせず `'unknown`（`conflict-budget-exceeded`）を返してフェイルクローズ。 |
| **段階ビット幅縮小（8-bit）による偽 UNSAT（健全性破壊）** | CWE-681 | 8-bit ステージは反例候補発見専用とし `%bv-model-refutes-at-64?` で 64-bit 実値検証を通過した場合のみ `'invalid` を確定。`'valid` 判定は必ず厳密 64-bit（`UNSAT`）のみで確定（`(x & #xff) = x` で誤承認しないことをテスト実証済み）。 |
| **外部ツール／未検証入力混入** | CWE-20 | 外部 Z3/Lean4/プロセス呼び出し・ファイル I/O 参照 0 件の純粋 Scheme 実装。 |

---

## 5. 実装サマリー / Implementation Summary

Target Branch: `feat/1040-pure-scheme-bv-cdcl-solver-and-counterexample`

1. **`bv_solver.scm` 実装**: 2WL + 1-UIP + VSIDS の CDCL コア、`+`/`-`/`*`/ビット演算/シフト/符号・ゼロ拡張/`ite`/各種比較を扱う Tseitin CSE ビットブラスト器、および 64-bit キャリー鎖を高速・完全証明する `%bv-solve-eq-inductive` を実装。
2. **反例生成 ＆ シミュレーション統合**: 補題なしの `(+ x y) = xor + (and << 1)` について `axiom-verify-simulation` 経由で直接 `*proof-seal-cap*` 証明を完遂し、不成立時には具体的 64-bit 反例と `AXIOM-EQUIV-CEX` `(diagnostic ...)` S 式を出力。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] 外部 Z3 / Lean 4 に依存しない純粋 Scheme 製ビットブラスト＋CDCL SAT ソルバが `ulisp/axiom/equiv/bv_solver.scm` に実装されること
- [x] 書き換え補題なしでも代表的なビット演算恒等式（`(+ x y) = (+ (xor x y) (shl (and x y) 1))`, `x - y = x + (~y + 1)`, `(<s x 0) <=> (!= (shr x 63) 0)` 等）および条件付き含意命題を厳密 64-bit で `'valid` と自動証明できること
- [x] 不成立命題に対して具体的な 64-bit 反例割り当てをデコードし、`proof_verifier.scm` / `diagnostic.scm` 経由で失敗 Matching Point 付き `(diagnostic ...)` S 式を返却できること
- [x] SAT 衝突上限超過時に必ず `'unknown`（フェイルクローズ）を返し、小幅 8-bit 判定だけで `'valid` を誤承認しないこと（`(x & 255) = x` 反例 64-bit 検証含む）
- [x] `make -C ulisp lint_sexpr test_axiom_bv_solver test_axiom_kernel test_axiom_simulation test_proof_equiv_v2 test_proof_dsl proof_check check_scheme_no_diff` がすべて PASS すること（`test_axiom_bv_solver`: **21/21**, `test_axiom_kernel`: **42/42**, `test_axiom_simulation`: **19/19**, `test_proof_equiv_v2`: **20/20**, `test_proof_dsl`: **28/28**, `proof_check`: `PROOF_CONTRACTS_OK`, `check_scheme_no_diff`: `0 diff lines`）
