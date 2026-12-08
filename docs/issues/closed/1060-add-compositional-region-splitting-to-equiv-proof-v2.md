---
ID: 1060
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-08
---

# [FEAT/ENH] Phase V4-3: equiv-proof v2 への検証済みプログラム分割（Compositional Region Splitting）導入 (ID: 1060)

## 1. 概要 / Summary

Lua VM ディスパッチループや大型パーサのような大規模関数を単一単位で記号実行・Matching Points 検証しようとすると、分岐経路爆発および Hash-consed Term DAG の肥大化により検証がタイムアウト・スケール限界に達しやすい。
LARK（Lean-Assisted Reasoning for LLM-Generated GPU Kernels）の手法を応用し、`equiv-proof` v2 に **検証済みプログラム分割（Compositional Region Splitting）** を導入して、関数を境界整合な複数リージョン $(B_{\mathrm{entry},i} \to B_{\mathrm{exit},i})$ に分割した上で、各リージョンの局所等価性＋リージョン境界フレーム保存（非変更レジスタ・非重複メモリ）を個別証明・合成できるようにした。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 (§3.4 / §6 Phase V4-3)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1039 (マルチ Matching Points ＆ ガード付き投機フォールバック検証)](1039-implement-multi-matching-points-and-guarded-fallback-simulation.md)
  - [Issue #1045 (ケイパビリティ由来非重複 Unary Facts の DAG 連携 ＆ `equiv_of_meets` 厳密合成)](1045-connect-capability-unary-facts-to-dag-symexec-and-strict-equiv-of-meets.md)
  - [Issue #1059 (証明検証器の 4 段階監査プロトコル)](1059-implement-4-stage-proof-audit-and-vacuous-precondition-checks.md)

---

## 3. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **不完全なリージョン分割（抜け道・未宣言分岐・未封止ループ・偽造重複エントリ）による検証回避** | CWE-345 / CWE-835 | `axiom-verify-region-coverage`（`AXIOM-REGION-001`）で開始点到達可能性・重複エントリ禁止・Matching Points 完全対応・全リージョン出口網羅を検査し、`axiom-sym-exec-region` による閉鎖境界記号実行で未封止内部サイクル（`uncut-cycle`）および未宣言出口（`undeclared-region-exit`）を 100% 拒否した。 |
| **リージョン境界を跨ぐ非宣言レジスタ／エイリアスメモリ破壊** | CWE-787 / CWE-125 | `axiom-verify-region-frame`（`AXIOM-REGION-002`）が `preserved-regs`（Callee-saved レジスタ自動合算含む）の入口・出口同値性と、`preserved-mem` に対する全書込アドレス（`axiom-region-written-addrs`）の `disjoint-base` / `non-overlapping?` 非重複性を `axiom-check-implication` で厳密検証した。 |
| **偽造シール・過大予算による検証バイパス／DoS** | CWE-807 / CWE-400 | リージョン分割でも `*proof-seal-cap*` 検証とリージョン単位 `*proof-equiv-max-steps*` 燃料上限を維持し、`parse-equiv-proof-v2` の厳格スキーマ検証（CWE-20）で不正 `(regions ...)` 節を即拒否した。 |

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [symexec.scm](../../../ulisp/axiom/equiv/symexec.scm) — 単一リージョン境界閉鎖記号実行（`axiom-sym-exec-region`）およびリージョン書換レジスタ／メモリ書込集合抽出（`axiom-region-modified-regs`, `axiom-region-written-addrs`）を実装
- [x] [simulation.scm](../../../ulisp/axiom/equiv/simulation.scm) — `parse-equiv-proof-v2` の `(regions ...)` 構文・フレーム宣言パース、CFG 被覆検証（`axiom-verify-region-coverage` / `AXIOM-REGION-001`）、フレーム保存検証（`axiom-verify-region-frame` / `AXIOM-REGION-002`）、リージョン分割合成検証（`axiom-verify-compositional-regions`）を実装
- [x] [kernel.scm](../../../ulisp/axiom/equiv/kernel.scm) — `axiom-equiv-verify-total` で `:compositional-regions` シール属性を伝播し `equiv_of_meets` と統合
- [x] [audit.scm](../../../ulisp/axiom/equiv/audit.scm) — `axiom-dump-expanded-theorem` への `(regions ...)` ダンプ出力および `axiom-model-boundary-report` への `compositional-region-splitting` 登録を追加
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm) — リージョン分割・効果抽出公開シンボルをエクスポート追加
- [x] [test_axiom_simulation.scm](../../../ulisp/tests/test_axiom_simulation.scm) — Group 4（擬似 Lua/C 3 リージョン合成 `4.1`–`4.3` および非整合分割・フレーム違反・空虚前提・CWE-20 拒否 `4.4`–`4.9`）を追加し全 52 テスト PASS

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1060-add-compositional-region-splitting`

1. **リージョン閉鎖記号実行と効果要約 ([symexec.scm](../../../ulisp/axiom/equiv/symexec.scm))**
   - `axiom-sym-exec-region`・`axiom-region-modified-regs`・`axiom-region-written-addrs` を実装（0 命令フォールスルーおよび自己ループ端の境界検出を含む）。
2. **`(regions ...)` 構文パース・被覆検証・フレーム保存検証 ([simulation.scm](../../../ulisp/axiom/equiv/simulation.scm))**
   - `parse-equiv-proof-v2`（戻り値第 7 要素として `regions` 保持）、`axiom-verify-region-coverage`、`axiom-verify-region-frame`、および `axiom-verify-compositional-regions`（`CompositionalRegionEquiv`＋`:simulation-equiv :compositional-regions :equiv-verified` 封緘）を実装。
3. **カーネル／監査連携 ([kernel.scm](../../../ulisp/axiom/equiv/kernel.scm), [audit.scm](../../../ulisp/axiom/equiv/audit.scm), [module_header.scm](../../../ulisp/compiler/module_header.scm))**
   - `axiom-equiv-verify-total` の `:compositional-regions` 伝播と `audit.scm` の `pp.all` ダンプ・Model Boundary 更新を実施。
4. **統合テスト ([test_axiom_simulation.scm](../../../ulisp/tests/test_axiom_simulation.scm))**
   - Group 4（3 リージョン擬似 Lua VM ディスパッチループ、`equiv_of_meets` 合成、および非整合分割・フレーム違反 6 パターン拒否）を追加。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] 複数リージョン分割宣言の被覆網羅性・境界フレーム整合性（分割そのものの正当性）が検証カーネルで自動検査されること
- [x] 大規模疑似 Lua/C ループに対するリージョン分割証明の合成により関数全体の `TotalEquiv` が成立し、非整合分割が 100% 拒否されること
- [x] `make -C ulisp verify_zero_gauche test_axiom_simulation test_axiom_kernel test_axiom_audit test_axiom_equiv_of_meets test_axiom_superopt_pipeline lint_sexpr check_scheme_no_diff` がすべてエラー 0 件で PASS すること

---

## 7. 検証結果 / Verification Results

コマンド `make -C ulisp verify_zero_gauche test_axiom_simulation test_axiom_kernel test_axiom_audit test_axiom_equiv_of_meets test_axiom_superopt_pipeline lint_sexpr check_scheme_no_diff` を実行し、終了コード 0（所要 30s）で全通過した:

- `verify_zero_gauche`: `[PASS] Zero Gauche dependency check passed.`
- `test_axiom_simulation`: `52 passed (Total: 52)`（Group 4 リージョン分割合成 ＆ 拒否テスト全通過）
- `test_axiom_kernel`: `42 passed (Total: 42)`
- `test_axiom_audit`: `29 passed (Total: 29)`
- `test_axiom_equiv_of_meets`: `16 passed (Total: 16)`
- `test_axiom_superopt_pipeline`: `34 passed (Total: 34)`
- `lint_sexpr`: `385 file(s)` 括弧バランス PASS
- `check_scheme_no_diff`: `[PASS] check_scheme_no_diff: 0 diff lines across 2 Scheme suites (baseline=6f406651c).`
