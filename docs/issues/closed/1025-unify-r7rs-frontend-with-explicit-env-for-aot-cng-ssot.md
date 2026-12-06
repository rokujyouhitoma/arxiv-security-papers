---
ID: 1025
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] 共通 R7RS フロントエンドの環境引数化と AOT / CNG フロントエンド 100% SSOT 化（SSOT Phase 1） (ID: 1025)

## 1. 概要 / Summary
R7RS フロントエンドパイプライン（`desugar-libraries-and-imports` → `expand-dsl-forms` → `expand-macros-in-forms-with-env` → `rewrite-top-level` → `desugar-all` → `scope-resolve-all` → `cp0-optimize` → `anf-all`）を単一の SSOT エントリポイント `r7rs-frontend-compile-to-core-anf`（[072_r7rs_frontend_ssot.scm](../../../ulisp/frontend/072_r7rs_frontend_ssot.scm)）として抽出し、明示的な環境・マクロテーブルハンドル `make-frontend-env`（`'aot-static` / `'dynamic-incremental`）を受け取れるよう統一した。これにより、AOT（`compile-forms-to-core-anf`）と `bin/ulisp-cng`（[compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm)・[cng_main.scm](../../../ulisp/driver/cng_main.scm)）間のフロントエンド乖離を解消した。

---

## 2. トレーサビリティ / Traceability
- 関連設計書:
  - [DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
- 関連参照資料・Issue:
  - [1024-align-ulisp-cng-jit-with-aot-stdlib-and-r7rs-conformance.md](1024-align-ulisp-cng-jit-with-aot-stdlib-and-r7rs-conformance.md)
  - [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md)
  - 後続 Issue: [1026-unify-core-anf-stage-poly-evaluator-and-futamura-projections.md](../1026-unify-core-anf-stage-poly-evaluator-and-futamura-projections.md), [1027-migrate-eval-and-ulisp-jit-to-shared-frontend-and-core-anf-ssot.md](../1027-migrate-eval-and-ulisp-jit-to-shared-frontend-and-core-anf-ssot.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [072_r7rs_frontend_ssot.scm](../../../ulisp/frontend/072_r7rs_frontend_ssot.scm)（新規：`make-frontend-env`, `frontend-env-*`, `frontend-validate-forms-imports!`, `r7rs-frontend-compile-to-core-anf`, `compile-forms-to-core-anf`）
- [x] [020_macro_expander.scm](../../../ulisp/frontend/020_macro_expander.scm)（`expand-macros-in-forms-with-env` 追加）
- [x] [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm)（`%cng-session-fenv` 追加、`%cng-compile-to-asm-lines-with-fenv` を `r7rs-frontend-compile-to-core-anf` へ統合、トップレベル `(import ...)` 検証/登録、Tier-3 VM 経路の `desugar-all` + `scope-resolve-all` 統一）
- [x] [cng_main.scm](../../../ulisp/driver/cng_main.scm)（`cng-seed-r7rs-core!` にて `frontend-env-seed-macros!` 実行）
- [x] [Makefile](../../../ulisp/Makefile) / [module_header.scm](../../../ulisp/compiler/module_header.scm) / [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm)
- [x] [test_compile_and_go_interp.scm](../../../ulisp/tests/test_compile_and_go_interp.scm)（Group 5 テスト `5.1`〜`5.6` 追加）
- ※ [driver.scm](../../../ulisp/compiler/driver.scm) / [025_top_level.scm](../../../ulisp/frontend/025_top_level.scm) / [026_desugar_constructors.scm](../../../ulisp/frontend/026_desugar_constructors.scm) / [scope.scm](../../../ulisp/compiler/scope.scm) / [stdlib_macros.scm](../../../ulisp/lib/stdlib_macros.scm) は既存契約・エントリ不変のまま `072_r7rs_frontend_ssot.scm` 経由で SSOT 化完了（`compile-forms-to-core-anf` を `072` に配置し、`build/compiler_passes.scm` 単体・`compiler.scm` 双方で利用可能化）。

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/1025-unify-r7rs-frontend-ssot`

### 4.1 脅威分析・安全性リスクと緩和策
- **セッション間マクロ・束縛環境リーク（CWE-668 / 状態汚染）**: 明示的 `frontend-env` レコード（ボックスセルでセッション固有マクロ表・import 集合・`r7rs-env` 参照を保持）を導入し、`cng-make-session` ごとに独立インスタンスを生成してセッション間汚染を遮断。
- **再帰的マクロ展開 DoS ＆ `import` パストラバーサル（CWE-400 / CWE-22）**: `frontend-env-fuel-limit`（2,000）および `frontend-validate-import-spec!` / `frontend-validate-forms-imports!` を導入し、`import` 指定内の `".."`, `"/"`, `"\\"` を検出して拒否（テスト 5.6 で確認）。

### 4.2 実装ステップ
1. [020_macro_expander.scm](../../../ulisp/frontend/020_macro_expander.scm) に `(expand-macros-in-forms-with-env forms init-macro-table)` を導入。
2. [072_r7rs_frontend_ssot.scm](../../../ulisp/frontend/072_r7rs_frontend_ssot.scm) を新設し、[Makefile](../../../ulisp/Makefile)（`FRONTEND_PASSES`）・[module_header.scm](../../../ulisp/compiler/module_header.scm)・[c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm) に登録。
3. [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm)・[cng_main.scm](../../../ulisp/driver/cng_main.scm) を `r7rs-frontend-compile-to-core-anf` に一本化し、ネスト `let` シャドーイング（`(let ((x 2) (y 3)) (let ((x 7) (z (+ x y))) (* z x)))` → `35`）をネイティブ `bin/ulisp-cng` および Tier-3 VM 両経路で一致確認。
4. [test_compile_and_go_interp.scm](../../../ulisp/tests/test_compile_and_go_interp.scm) に Group 5（5.1〜5.6）を追加。

---

## 5. 完了条件 / Success Criteria (DoD) & 検証結果
- [x] `r7rs-frontend-compile-to-core-anf`（明示的 `frontend-env` 引数化）が実装され、AOT（`compile-forms-to-core-anf`）と CNG（`compile_and_go.scm` / `cng_main.scm`）が同一フロントエンド SSOT を共有。
- [x] `make -C ulisp test_compile_and_go_interp`（34/34 PASS, Group 1〜5 全 PASS）、`make -C ulisp test_scope_and_binding`（65/65 PASS）、`make -C ulisp check_scheme_no_diff`（0 diff across 2 suites, baseline=`81565911a`）、`make -C ulisp test_fast`（Tier 1〜3 全スイート PASS）、`make -C ulisp lint_sexpr`（331 files all balanced）・`verify_zero_gauche` が 100% PASS。
- [x] `make -C ulisp bin/ulisp-cng && make -C ulisp test_r7rs_jit_cng` にて `bin/ulisp-cng` **610 / 923 PASS**（4.1 Primitive expression types `23/25` 含む）およびネスト `let` 評価 `35` を確認。
- [x] `./ulisp/bootstrap.sh`（Stage 0a Self-SAST: 0 violation(s)、Stage 0b Proof: 5/5 proved, 4 theorem erased、Stage 0c Self-DAST: 48/48 PASS、`stage2-modular == stage3-modular` ELF SHA-256: `9d0b82d25338fb3754e1455fc9c20d1f70753536a9a485cf622f31418a49c333`）が PASS。
