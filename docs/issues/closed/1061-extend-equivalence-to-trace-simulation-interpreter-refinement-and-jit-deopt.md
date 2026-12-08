---
ID: 1061
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-08
---

# [FEAT/ENH] Phase V4-4: 非停止トレース模倣・インタプリタ仕様リファインメント ＆ JIT Deopt 検証統合 (ID: 1061)

## 1. 概要 / Summary

現行の `TotalEquiv` は停止性（`decreases k`）を必須前提としているため、イベントループ・REPL・並行アクター（`runtime/concurrency/`）等の非停止プログラムや JIT 投機デ最適化（Deopt）を直接扱えない。また高水準仕様（`scheme_interp.scm` / Lua・C99 サブセット）とコンパイル済み ELF バイナリ間のリファインメント突合も未統合であった。
CompCert4Lean（無限イベントトレース模倣）、Basis Research（C 製インタプリタの RISC-V ELF リファインメント検証による仕様乖離特定）、SafeJIT（投機的 JIT と Deopt 正当性証明）の 3 知見を統合し、ULisp の検証射程を非停止システム・インタプリタ・トレーシング JIT へ拡張した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 (§3.1 / §3.4 / §4.1 / §6 Phase V4-4)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [DSN-33-42 (LIR 実行可能形式意味論・参照 VM)](../../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [Issue #1038 (固定 ABI 観測スペック `define-obs-spec`)](1038-split-proof-verifier-tcb-kernel-and-add-define-obs-spec.md)
  - [Issue #1039 (マルチ Matching Points ＆ ガード付き投機フォールバック検証)](1039-implement-multi-matching-points-and-guarded-fallback-simulation.md)
  - [Issue #1046 (`safe skeleton` / `verify-text` 機械語突合)](1046-implement-safe-skeleton-and-verify-text-binary-matching-tool.md)

---

## 3. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **イベント無音化・内部無限ループ化（非停止リアクティブループの不健全最適化）** | CWE-835 | `TracePrefixSimulation`（`axiom-sym-exec-trace-bounded` + `axiom-verify-trace-prefix-simulation`）において、各外部イベント遷移間の内部ステップ進捗上界（`max-silent-steps`）とプレフィクス順一致を検査し、観測イベント欠落または無応答無限ループ化を `AXIOM-TRACE-001` で即拒否した。 |
| **JIT Deopt スナップショット不整合・仮想オブジェクト再実体化時の範囲外／再帰枯渇** | CWE-787 / CWE-125 / CWE-400 | `deopt-snapshot->equiv-relation` と `axiom-verify-jit-deopt-equivalence` により `%frame-vars`・`%virtual-objects` 復元状態のレジスタ／スタック等価性を静的検証し、`*max-rematerialize-depth*`（32）超過や環状仮想オブジェクト・スロット不整合を `AXIOM-DEOPT-001` で拒否した。 |
| **参照インタプリタ仕様とコンパイル済み ELF 間の整数ラップ・切り詰め・異常終了乖離** | CWE-682 / CWE-190 | `axiom-verify-interpreter-refinement` で `scheme-interp-eval-with-trace` の観測列と LIR VM／ネイティブ ELF 実行トレースを自動照合し、signed ビット幅超過ラップ・戻り値差異・エラートラップ乖離を `AXIOM-REFINE-001` で検出した。 |
| **外部 ELF 実行・検証ハーネス起動時のコマンドインジェクション／一時ファイル競合** | CWE-78 / CWE-377 | シェル展開・`eval` を一切使わず、純粋 S 式構造検証と閉鎖テストハーネスのみで完結させた。 |

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [obs_spec.scm](../../../ulisp/axiom/equiv/obs_spec.scm) — リアクティブ／アクター向け観測仕様 `reactive-actor-obs`（`%syscall %c-call %channel-send %channel-recv %yield`）＆ イベントプレフィクス照合 `obs-spec-check-trace-prefix` を実装
- [x] [symexec.scm](../../../ulisp/axiom/equiv/symexec.scm) — `%channel-send` / `%channel-recv` / `%yield` イベント捕捉拡張および無イベント内部スピン上界検査付き記号実行 `axiom-sym-exec-trace-bounded` を実装
- [x] [simulation.scm](../../../ulisp/axiom/equiv/simulation.scm) — `parse-equiv-proof-v2` の `(mode trace-prefix)`・`(max-silent-steps N)` 対応、`axiom-verify-trace-prefix-simulation`（`:trace-sim-verified`）＆ `axiom-verify-jit-deopt-equivalence`（`:deopt-verified`）を実装
- [x] [kernel.scm](../../../ulisp/axiom/equiv/kernel.scm) — `axiom-equiv-verify-total` への `(mode trace-prefix)` ディスパッチ統合・`:trace-sim-verified` 封緘追加
- [x] [deopt.scm](../../../ulisp/jit/runtime/deopt.scm) — スナップショット (`%deopt-snapshot`) から記号関係述語への射影関数 `deopt-snapshot->equiv-relation`（再帰深度検査付き）を追加
- [x] [scheme_interp.scm](../../../ulisp/workbench/scheme_interp.scm) — 参照評価結果・エラー・観測イベント列を決定論記録する `scheme-interp-eval-with-trace` を追加
- [x] [lir_semantics.scm](../../../ulisp/lir/lir_semantics.scm) — インタプリタ仕様↔LIR VM／ELF 実行トレース間のリファインメント突合関数 `axiom-verify-interpreter-refinement`（`AXIOM-REFINE-001`）を追加
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm) — 新規公開 API シンボル 5 種をエクスポート追加
- [x] [test_axiom_trace_refinement.scm](../../../ulisp/tests/test_axiom_trace_refinement.scm)（新規作成） — 非停止トレース模倣・JIT Deopt 復帰・インタプリタ↔LIR/ELF リファインメント検証テスト（33/33 PASS）
- [x] [Makefile](../../../ulisp/Makefile) — `test_axiom_trace_refinement` ターゲット追加、`lint_sexpr`・`TEST_PARALLEL_TARGETS` 連携

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1061-extend-trace-simulation-refinement-jit-deopt`

1. **非停止トレース観測スペック拡充 ([obs_spec.scm](../../../ulisp/axiom/equiv/obs_spec.scm), [symexec.scm](../../../ulisp/axiom/equiv/symexec.scm))**
   - `reactive-actor-obs`・`obs-spec-check-trace-prefix` および `axiom-sym-exec-trace-bounded` を実装。
2. **`TracePrefixSimulation` 前向き模倣検証 ([simulation.scm](../../../ulisp/axiom/equiv/simulation.scm), [kernel.scm](../../../ulisp/axiom/equiv/kernel.scm))**
   - `parse-equiv-proof-v2` の `(mode trace-prefix)` / `(max-silent-steps N)` 対応、`axiom-verify-trace-prefix-simulation`（違反時 `AXIOM-TRACE-001`）および `axiom-equiv-verify-total` 統合を実施。
3. **JIT Deopt 復帰検証統合 ([deopt.scm](../../../ulisp/jit/runtime/deopt.scm), [simulation.scm](../../../ulisp/axiom/equiv/simulation.scm))**
   - `deopt-snapshot->equiv-relation` および `axiom-verify-jit-deopt-equivalence`（不整合・循環仮想オブジェクト時 `AXIOM-DEOPT-001`）を実装。
4. **インタプリタ参照仕様 ↔ コンパイル済み LIR/ELF リファインメント検証 ([scheme_interp.scm](../../../ulisp/workbench/scheme_interp.scm), [lir_semantics.scm](../../../ulisp/lir/lir_semantics.scm))**
   - `scheme-interp-eval-with-trace` および `axiom-verify-interpreter-refinement`（wraparound 切り詰め・異常終了・イベント列乖離時 `AXIOM-REFINE-001`）を実装。
5. **統合テストスイート ＆ Makefile 配線 ([test_axiom_trace_refinement.scm](../../../ulisp/tests/test_axiom_trace_refinement.scm), [module_header.scm](../../../ulisp/compiler/module_header.scm), [Makefile](../../../ulisp/Makefile))**
   - 3 グループ 33 テストを作成し、`Makefile` に組み込み全 PASS を確認。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] 非停止リアクティブ／アクター関数向けに `TracePrefixSimulation`（`reactive-actor-obs` + `axiom-verify-trace-prefix-simulation`）が定義・検査でき、イベント欠落・無音無限ループが `AXIOM-TRACE-001` で 100% 拒否されること
- [x] JIT ガード失敗時の `deopt` 状態復元検証（`axiom-verify-jit-deopt-equivalence`）およびインタプリタ参照仕様↔LIR/ELF 実行トレース間のリファインメント検証（`axiom-verify-interpreter-refinement`）が正常系を受理し仕様乖離ケースを 100% 検出すること
- [x] `make -C ulisp verify_zero_gauche test_axiom_trace_refinement test_axiom_simulation test_axiom_kernel test_lir_semantics test_scheme_subset_interp lint_sexpr check_scheme_no_diff` がすべてエラー 0 件（Scheme 出力差分 0 行）で PASS すること

---

## 7. 検証結果 / Verification Results

コマンド `make -C ulisp verify_zero_gauche test_axiom_trace_refinement test_axiom_simulation test_axiom_kernel test_lir_semantics test_scheme_subset_interp lint_sexpr check_scheme_no_diff` を実行し、終了コード 0（所要 37s）で全通過した:

- `verify_zero_gauche`: `[PASS] Zero Gauche dependency check passed.`
- `test_axiom_trace_refinement`: `33 passed (Total: 33)`
- `test_axiom_simulation`: `52 passed (Total: 52)`
- `test_axiom_kernel`: `42 passed (Total: 42)`
- `test_lir_semantics`: `141 passed (Total: 141)`
- `test_scheme_subset_interp`: `50 passed (Total: 50)`
- `lint_sexpr`: `386 file(s)` / `99 file(s)` 括弧バランス PASS
- `check_scheme_no_diff`: `[PASS] check_scheme_no_diff: 0 diff lines across 2 Scheme suites (baseline=d1dbe10d9).`
