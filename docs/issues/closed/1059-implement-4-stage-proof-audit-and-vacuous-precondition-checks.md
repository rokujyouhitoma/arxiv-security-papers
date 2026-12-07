---
ID: 1059
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-07
---

# [FEAT/ENH] Phase V4-2: 証明検証器の 4 段階監査プロトコル（--audit-axioms / --fresh 再検証 / Vacuous Truth 検査 / Model Boundary） (ID: 1059)

## 1. 概要 / Summary

Lean 4.36.0 のスタンドアロンモジュールチェッカー不具合や独立チェッカー（Nanoda）のバグ、ならびに「形式モデルと実システム・開発者意図の乖離」（seL4 / Raft / Basis Research 事例）から得られた実務教訓を踏まえ、ULisp 内蔵証明検証器にもチェッカー自体の欠陥・未証明補題の混入・空虚な前提（Vacuous Truth）を多層防御する **4 段階証明監査プロトコル** を実装した。

1. **公理・補題依存の推移監査（`--audit-axioms`）**: 証明が依存した `define-rewrite-lemma`・`:assume`・`sorry`/`admit`・外部呼び出し仮定を推移列挙し、未証明補題や無検証仮定が残存する場合はゲート拒否する。
2. **クリーン環境独立再検証（`--fresh`）＆ `--export-lean4` 二重検査連携**: プロセス内キャッシュやグローバル登録状態を隔離したクリーン環境で証明を再実行し、さらに `--export-lean4` が 64-bit ビットベクトル演算を網羅した `sorry` フリーな Lean 4 定理文を出力できるよう強化した。
3. **空虚な前提 (Vacuous Truth) SAT 検査 ＆ 完全展開済み定理ダンプ（`pp.all` 相当）**: `equiv-proof` v2 の `precondition`（および `equiv_of_meets` の `pre-L`）が矛盾（`False => anything`）していないか `bv_solver` + LRAT（[lrat_checker.scm](../../../ulisp/axiom/equiv/lrat_checker.scm)）で充足可能性検査し、マクロ／エイリアス／`obs-spec`・レジスタ名を展開した正規化 S 式定理文 `(theorem-pp-all ...)` をダンプ出力する。
4. **保証範囲外（Model Boundary）の診断レポート明記**: 保証対象内と外部信頼境界（ホスト OS・物理 CPU・外部アセンブラ/リンカ・パーサ前段等）を構造化 S 式レポート `axiom-model-boundary-report` として明文化し、差分オラクル継続監視へ接続した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 (§5.2 / §6 Phase V4-2)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [DSN-33-45 (4重差分オラクル)](../../designs/DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)
  - [Issue #1038 (内蔵 Axiom 検証カーネルの TCB 極小分離)](1038-split-proof-verifier-tcb-kernel-and-add-define-obs-spec.md)
  - [Issue #1058 (bv_solver の非信頼探索器 bv_search と極小 TCB lrat_checker 分離)](1058-split-bv-solver-into-untrusted-search-and-minimal-lrat-checker.md)

---

## 3. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **未証明 `define-rewrite-lemma`・`:assume`・`sorry` の混入による不正証明受理** | CWE-345 | Stage 1（`axiom-audit-dependencies` / `--audit-axioms`）で全推移依存補題・外部仮定を抽出し、`bv_solver`+LRAT または `*proof-seal-cap*` 検証済みの根拠を持たない仮定を 1 件でも検出すれば `AXIOM-AUDIT-UNPROVED` で即拒否する。 |
| **状態持ち越し・キャッシュ汚染・未検査 `sorry` 出力による交差検査の形骸化** | CWE-693 / CWE-362 | Stage 2（`axiom-with-fresh-audit-state` / `axiom-verify-fresh` / `--fresh`）で探索プロック・予算・状態をクリーン初期化してから再検証し、`proof-lean4-contains-sorry?` で `--export-lean4` の `sorry` 混入を検査拒否する。 |
| **矛盾した `precondition` (`False => anything`) による空虚証明 (Vacuous Truth)** | CWE-345 / CWE-682 | Stage 3（`axiom-check-precondition-sat`）が `precondition` および `contract-L` 事前条件の否定を `bv_solver`+LRAT に掛け、UNSAT（＝充足不能）なら `AXIOM-VACUOUS-PRECOND` として即拒否する。 |
| **記法偽装 (Pollack Spoofing) ＆ TCB 信頼境界の曖昧化** | CWE-20 / CWE-807 | Stage 3 の `axiom-dump-expanded-theorem`（`pp.all` 相当完全展開ダンプ）と Stage 4 の `axiom-model-boundary-report` により、検証された定理文と外部境界を明確に出力する。 |

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [audit.scm](../../../ulisp/axiom/equiv/audit.scm) — 4 段階証明監査プロトコル（公理推移監査・`--fresh` 分離再検証・Vacuous Truth SAT 検査・完全展開ダンプ・Model Boundary 生成）実装
- [x] [kernel.scm](../../../ulisp/axiom/equiv/kernel.scm) — `axiom-equiv-of-meets-verify` への空虚前提チェック組み込み
- [x] [simulation.scm](../../../ulisp/axiom/equiv/simulation.scm) — `axiom-verify-simulation` での `precondition` Vacuous Truth 検査組み込み
- [x] [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm) — `proof-export-lean4-obligation` の全 64-bit BV 演算対応・動的変数収集・`proof-lean4-contains-sorry?`・`proof-verify-equiv-file-audited` 実装
- [x] [driver.scm](../../../ulisp/compiler/driver.scm) — `--audit-axioms`, `--fresh`, `--dump-theorem`, `--model-boundary` CLI オプション追加
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm) — 監査公開 API 9 シンボルエクスポート追加
- [x] [Makefile](../../../ulisp/Makefile) — `PASSES` への `axiom/equiv/audit.scm` 追加、`.PHONY` / `lint_sexpr` / `test_axiom_audit` ターゲット登録
- [x] [test_axiom_audit.scm](../../../ulisp/tests/test_axiom_audit.scm) — 4 段階監査プロトコル総合テストスイート（29 テスト全 PASS）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1059-implement-4-stage-proof-audit-protocol`

1. **Stage 1: 公理・補題依存推移監査 ([audit.scm](../../../ulisp/axiom/equiv/audit.scm))**
   - `axiom-audit-dependencies` / `axiom-audit-passed?` を実装し、補題・`sorry`/`admit`/`:assume`・`%c-call`/`%syscall` を推移検査。
2. **Stage 2: クリーン環境独立再検証 ＆ `--export-lean4` 二重検査強化 ([audit.scm](../../../ulisp/axiom/equiv/audit.scm), [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm))**
   - `axiom-with-fresh-audit-state` / `axiom-verify-fresh`、および `sym-shr`/`sym-sar`/`sym-not`/`sym-neg` 対応・`proof-lean4-contains-sorry?` を実装。
3. **Stage 3: Vacuous Truth SAT 検査 ＆ `pp.all` 完全展開定理ダンプ ([audit.scm](../../../ulisp/axiom/equiv/audit.scm), [simulation.scm](../../../ulisp/axiom/equiv/simulation.scm), [kernel.scm](../../../ulisp/axiom/equiv/kernel.scm))**
   - `axiom-check-precondition-sat` を `simulation.scm`・`kernel.scm` に常時統合し、矛盾事前条件を `vacuous-precondition` として拒否。`axiom-dump-expanded-theorem` を実装。
4. **Stage 4: Model Boundary・CLI・ビルド接続 ([driver.scm](../../../ulisp/compiler/driver.scm), [Makefile](../../../ulisp/Makefile), [module_header.scm](../../../ulisp/compiler/module_header.scm))**
   - `--audit-axioms`, `--fresh`, `--dump-theorem`, `--model-boundary` を実装し、`proof-verify-equiv-file-audited` と接続。
5. **4 段階監査総合テストスイート ([test_axiom_audit.scm](../../../ulisp/tests/test_axiom_audit.scm))**
   - 4 グループ 29 テストを作成し全 PASS を確認。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `--audit-axioms`（`axiom-audit-dependencies`）が証明の依存する補題・`:assume`・`sorry`・外部仮定を推移列挙し、未証明補題があればゲート拒否すること
- [x] `--fresh` 再検証（`axiom-verify-fresh`）および空虚前提（`precondition` 充足不能）検出（`axiom-check-precondition-sat`）が 100% 機能すること
- [x] `--export-lean4` 出力（64-bit BV 演算網羅・`sorry` 検査）および完全展開済み定理 S 式ダンプ（`axiom-dump-expanded-theorem`）・Model Boundary レポート（`axiom-model-boundary-report`）の整合性が確認できること
- [x] `make -C ulisp verify_zero_gauche test_axiom_audit test_axiom_bv_solver test_axiom_simulation test_axiom_kernel test_axiom_equiv_of_meets test_proof_equiv_v2 lint_sexpr check_scheme_no_diff` がすべて PASS すること

---

## 7. 検証結果 / Verification Results

コマンド `make -C ulisp verify_zero_gauche test_axiom_audit test_axiom_bv_solver test_axiom_simulation test_axiom_kernel test_axiom_equiv_of_meets test_proof_equiv_v2 lint_sexpr check_scheme_no_diff` を実行し、終了コード 0 で全通過した:

- `verify_zero_gauche`: `[PASS] Zero Gauche dependency check passed.`
- `test_axiom_audit`: `29 passed (Total: 29)`
- `test_axiom_bv_solver`: `41 passed (Total: 41)`
- `test_axiom_simulation`: `19 passed (Total: 19)`
- `test_axiom_kernel`: `42 passed (Total: 42)`
- `test_axiom_equiv_of_meets`: `16 passed (Total: 16)`
- `test_proof_equiv_v2`: `20 passed (Total: 20)`
- `lint_sexpr`: `385 file(s)` / `99 file(s)` 括弧バランス PASS
- `check_scheme_no_diff`: `[PASS] check_scheme_no_diff: 0 diff lines across 2 Scheme suites (baseline=739df6035).`
