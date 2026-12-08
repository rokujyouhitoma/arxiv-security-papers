---
ID: 1062
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-08
---

# [FEAT/ENH] Phase V4-5: typed_lir.scm 分離論理フレーム規則（modifies/preserves）＆ Stage 5b 実機ベンチマーク有意性ゲート (ID: 1062)

## 1. 概要 / Summary

1. **分離論理フレーム規則の明文化 ([typed_lir.scm](../../../ulisp/axiom/typed_lir.scm))**: Lean eBPF や Basis Research で有効性が実証された分離論理フレーム規則に倣い、`define-lir-contract` の `borrow` ケイパビリティへ `:modifies` / `:preserves` 分離領域契約を追加し、関数呼び出しやヒープ更新を跨ぐ局所等価性証明を簡潔化した。
2. **Stage 5b 実機ベンチマーク有意性ゲート ([patch_apply.scm](../../../ulisp/axiom/equiv/patch_apply.scm) / [c_driver.scm](../../../ulisp/driver/c_driver.scm))**: NoCompiler が推定サイクル止まりであった課題および Tacit Research で一部 AI 生成パッチ（`_alt`）が実測ではノイズ範囲内に留まった教訓を踏まえ、形式検証（Stage 4）通過後に実機マイクロベンチマークで統計的に有意な性能向上が確認されたパッチのみを自動採択し、改善乏しい最適化によるバイナリ肥大や可読性低下を防止した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 (§3.6 / §4 / §5.1 / §6 Phase V4-5)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1005 (Lua 5.4.7 全 7 ワークロード GCC -O2 全面撃破)](../1005-beat-gcc-o2-across-all-lua-547-workloads.md)
  - [Issue #1043 (プロファイラ連動検証済み LIR パッチ自動適用パイプライン)](1043-build-profiler-driven-verified-lir-patch-superopt-pipeline.md)
  - [Issue #1044 (`L_lir_core` 型付き契約・`borrow` ケイパビリティ ＆ `Meets` 検査器)](1044-implement-typed-lir-capability-contracts-and-meets-verifier.md)
  - [Issue #1045 (ケイパビリティ由来非重複 Unary Facts の DAG 連携 ＆ `equiv_of_meets` 厳密合成)](1045-connect-capability-unary-facts-to-dag-symexec-and-strict-equiv-of-meets.md)

---

## 3. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **重複・矛盾する `:modifies` / `:preserves` 領域宣言や非宣言領域書込によるメモリ破壊** | CWE-787 / CWE-345 | `%tl-check-frame-disjointness` で `:modifies` と `:preserves` の区間重複を検出（違反時 `AXIOM-FRAME-001`）し、`%tl-check-frame-writes` で全書込先を検査して `:preserves`・未宣言領域への書込を `AXIOM-FRAME-002` で 100% 拒否した。 |
| **性能退行・統計誤差範囲内の過剰最適化パッチ採用によるコード肥大・運用劣化** | CWE-400 / CWE-754 | Stage 5b `axiom-evaluate-benchmark-gate` がサンプル数下限（`min-samples >= 5`）・最低高速化率・Welch t 統計量二乗検定（`diff^2 >= t_min^2 * se^2`）を課し、`:equiv-verified` 通過後であっても優位差なし／性能退行パッチを採択拒否した。 |
| **外部 `--benchmark-gate` 設定／計測データ読込を介したパストラバーサル・コード注入** | CWE-22 / CWE-78 / CWE-20 | `%pa-safe-bench-path?` で `sbi-safe-dep-path?`・`diagnostic-safe-output-path?`・シェルメタ文字禁止検査を実施し、S 式リーダ（`read`）＋スキーマ検証のみで純数値サンプルを取り込み、`eval` やシェル実行を一切行わない構造とした。 |

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [typed_lir.scm](../../../ulisp/axiom/typed_lir.scm) — `define-lir-contract` への `:modifies` / `:preserves` 分離論理フレーム契約追加、`%tl-check-frame-disjointness`・`%tl-check-frame-writes`・`(frame-preserved base lo hi)` Unary Facts 生成拡張
- [x] [normalize.scm](../../../ulisp/axiom/equiv/normalize.scm) — `(frame-preserved base lo hi)` を用いた Read-over-Write 簡約強化
- [x] [patch_apply.scm](../../../ulisp/axiom/equiv/patch_apply.scm) — Stage 5b 統計的有意性ベンチマークゲート（`axiom-evaluate-benchmark-gate`, `axiom-register-benchmark-gate!`, `axiom-load-benchmark-gate-file!`）および `axiom-verify-and-seal-patch-bundle` 統合
- [x] [c_driver.scm](../../../ulisp/driver/c_driver.scm) / [driver.scm](../../../ulisp/compiler/driver.scm) — `--benchmark-gate <file>` / `--benchmark-gate=<file>` CLI オプション追加と安全ファイル読込連携
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm) / [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm) — 分離フレーム・Stage 5b ゲート API エクスポート追加
- [x] [test_axiom_typed_lir.scm](../../../ulisp/tests/test_axiom_typed_lir.scm) — Group 5 分離論理フレーム規則（非重複違反 `AXIOM-FRAME-001`・非宣言書込拒否 `AXIOM-FRAME-002`・DAG RoW 簡約連携）追加（46/46 PASS）
- [x] [test_axiom_superopt_pipeline.scm](../../../ulisp/tests/test_axiom_superopt_pipeline.scm) — Group 5 Stage 5b 実機マイクロベンチマーク有意性ゲート（有意高速化採択・ノイズ範囲見送り・退行見送り・サンプル不足拒否・単調時計スモーク・CWE-22 拒否）追加（48/48 PASS）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1062-add-frame-rule-and-hw-benchmark-gate`

1. **分離論理フレーム規則の構文・検査実装 ([typed_lir.scm](../../../ulisp/axiom/typed_lir.scm))**
   - `:modifies` / `:preserves` 節・アクセサ・`%tl-check-frame-disjointness`（`AXIOM-FRAME-001`）・`%tl-check-frame-writes`（`AXIOM-FRAME-002`）を実装。
2. **Unary Facts ＆ Hash-consed DAG 連携 ([typed_lir.scm](../../../ulisp/axiom/typed_lir.scm), [normalize.scm](../../../ulisp/axiom/equiv/normalize.scm))**
   - `axiom-contract->unary-facts` で `(frame-preserved base lo hi)`＋`(disjoint-range ...)` を発行し、`%equiv-mem-non-alias?` の Read-over-Write 簡約へ連携。
3. **Stage 5b 実機マイクロベンチマーク有意性ゲート ([patch_apply.scm](../../../ulisp/axiom/equiv/patch_apply.scm))**
   - `axiom-evaluate-benchmark-gate`（Welch 統計量二乗判定＋最低サンプル数＋最低高速化率）・`axiom-register-benchmark-gate!`・`axiom-load-benchmark-gate-file!` を実装し Stage 4 直後に接続。
4. **ドライバ CLI 連携 ([c_driver.scm](../../../ulisp/driver/c_driver.scm), [driver.scm](../../../ulisp/compiler/driver.scm), [module_header.scm](../../../ulisp/compiler/module_header.scm), [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm))**
   - `--benchmark-gate <file>` を安全パス検証付きで実装。
5. **単体・統合・実測テスト追加 ([test_axiom_typed_lir.scm](../../../ulisp/tests/test_axiom_typed_lir.scm), [test_axiom_superopt_pipeline.scm](../../../ulisp/tests/test_axiom_superopt_pipeline.scm))**
   - 全テスト PASS および `check_scheme_no_diff` 0 差分を確認。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `typed_lir.scm` の `:modifies` / `:preserves` 分離論理フレーム規則が `axiom-check-lir-meets` および `normalize.scm` の DAG 簡約と連動し、重複宣言（`AXIOM-FRAME-001`）と非宣言・保存領域書込（`AXIOM-FRAME-002`）が 100% 拒否されること
- [x] Stage 5b 実機マイクロベンチマーク有意性ゲート（`axiom-evaluate-benchmark-gate`）により、`:equiv-verified #t` を満たしたパッチであっても計測誤差範囲内・性能退行・サンプル不足パッチが採択段階で見送られ、統計的に有意な改善パッチのみ適用されること
- [x] `make -C ulisp verify_zero_gauche test_axiom_typed_lir test_axiom_equiv_of_meets test_axiom_superopt_pipeline test_axiom_kernel lint_sexpr check_scheme_no_diff` がすべてエラー 0 件（Scheme 出力差分 0 行）で PASS すること

---

## 7. 検証結果 / Verification Results

コマンド `make -C ulisp verify_zero_gauche test_axiom_typed_lir test_axiom_equiv_of_meets test_axiom_superopt_pipeline test_axiom_kernel lint_sexpr check_scheme_no_diff` を実行し、終了コード 0（所要 31s）で全通過した:

- `verify_zero_gauche`: `[PASS] Zero Gauche dependency check passed.`
- `test_axiom_typed_lir`: `46 passed (Total: 46)`
- `test_axiom_equiv_of_meets`: `16 passed (Total: 16)`
- `test_axiom_superopt_pipeline`: `48 passed (Total: 48)`
- `test_axiom_kernel`: `42 passed (Total: 42)`
- `lint_sexpr`: `386 file(s)` / `99 file(s)` 括弧バランス PASS
- `check_scheme_no_diff`: `[PASS] check_scheme_no_diff: 0 diff lines across 2 Scheme suites (baseline=3ed40845e).`
