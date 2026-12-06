---
ID: 1026
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] Core ANF ステージ多相評価器（意味論 SSOT）の確立と第 1・第 2・第 3 二村射影の統合（SSOT Phase 2） (ID: 1026)

## 1. 概要 / Summary
Issue `#1025`（完了・[1025-...md](1025-unify-r7rs-frontend-with-explicit-env-for-aot-cng-ssot.md)、コミット `2ca03b04b`）で確立された共通 R7RS フロントエンド（[072_r7rs_frontend_ssot.scm](../../../ulisp/frontend/072_r7rs_frontend_ssot.scm) の `make-frontend-env` / `r7rs-frontend-compile-to-core-anf` / `compile-forms-to-core-anf`）が出力する最小限の Core ANF（`L_anf` / `L-Residual-ANF`: `let-anf` / `if-anf` / `call-anf` / `atom-value`、および定数・変数・`lambda`・`let`/`letrec`・`set!`・`begin`・プリミティブ呼出・関数適用・多値/`values` 等の最小コア構文）を対象とする単一のステージ多相評価器 `eval-core-anf`（意味論の唯一の情報源 / SSOT）を確立する。さらに [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) の部分評価・ステージ多相展開（`stage-poly-lower` / `stage-poly-lower-form` / `stage-poly-lower-all`）・ステージ辞書（`stage-dict-now?` / `stage-dict-later?`）、第 1〜3 二村射影（`case-a-compositional-eval-cached`、`register-case-a-cogen-spec!`、Direct Cogen [cogen.scm](../../../ulisp/workbench/cogen.scm) の `run-cogen-cli` を含む）、および LIR 降格（[130_lir.scm](../../../ulisp/lir/130_lir.scm) の `lower-residual-anf-to-lir` / `lower-residual-anf-to-lir-insts`）をこの単一 Core ANF 意味論 SSOT に直結させ、静的評価（Stage 0）・残余特殊化（Stage 1/2）・AOT 降格がすべて同一の操作的意味論を共有する構成を完成させる。

- 前提 Issue: [1025-unify-r7rs-frontend-with-explicit-env-for-aot-cng-ssot.md](1025-unify-r7rs-frontend-with-explicit-env-for-aot-cng-ssot.md)（完了済: `2ca03b04b`）

---

## 2. トレーサビリティ / Traceability
- 関連資料:
  - [1025-unify-r7rs-frontend-with-explicit-env-for-aot-cng-ssot.md](1025-unify-r7rs-frontend-with-explicit-env-for-aot-cng-ssot.md)（完了済 / SSOT Phase 1）
  - [DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [1009-integrate-case-c-offline-pe-and-direct-cogen-cycle.md](1009-integrate-case-c-offline-pe-and-direct-cogen-cycle.md)
  - [1024-align-ulisp-cng-jit-with-aot-stdlib-and-r7rs-conformance.md](1024-align-ulisp-cng-jit-with-aot-stdlib-and-r7rs-conformance.md)
  - 後続 Issue: [1027-migrate-eval-and-ulisp-jit-to-shared-frontend-and-core-anf-ssot.md](../1027-migrate-eval-and-ulisp-jit-to-shared-frontend-and-core-anf-ssot.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [072_r7rs_frontend_ssot.scm](../../../ulisp/frontend/072_r7rs_frontend_ssot.scm)（`make-frontend-env` / `r7rs-frontend-compile-to-core-anf` / `compile-forms-to-core-anf`：Phase 1 フロントエンド SSOT 出力との接続契約）
- [x] [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm)（ステージ多相 Core ANF 評価器 SSOT `eval-core-anf` / `eval-core-anf-value` / `eval-r7rs-via-core-anf`、`futamura-first-projection` / `futamura-second-projection` / `futamura-third-projection` / `verify-core-anf-five-way-equivalence`、重複していた `eval-residual-anf-expr-bounded`・`case-a-eval-tier1`・`stage-poly-lower` を `eval-core-anf` へ統合）
- [x] [frontend_lang.scm](../../../ulisp/frontend/frontend_lang.scm)（Core ANF `L_anf` / `L-StagePoly` / `L-Residual-ANF` (`let-anf`, `if-anf`, `call-anf`, `atom-value`) 文法境界との整合確認）
- [x] [cogen.scm](../../../ulisp/workbench/cogen.scm)（`cogen-lower-ast` に Core ANF / `L-Residual-ANF` 既定降格パスを追加し、第 2・第 3 二村射影 Direct Cogen を接続）
- [x] [130_lir.scm](../../../ulisp/lir/130_lir.scm)（`lower-residual-anf-to-lir` / `lower-residual-anf-to-lir-insts` との意味論一貫性保証）
- [x] [verifier.scm](../../../ulisp/compiler/verifier.scm)（`verify-residual-anf-conformance` によるメタ構文残留検証との統合）
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm) / [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm)（`eval-core-anf`・`eval-core-anf-value`・`eval-r7rs-via-core-anf`・`make-now-dict`・`futamura-first-projection`・`futamura-second-projection`・`futamura-third-projection`・`verify-core-anf-five-way-equivalence` をエクスポート同期）
- [x] [test_case_a_compositional_eval.scm](../../../ulisp/tests/test_case_a_compositional_eval.scm) / [test_case_c_offline_futamura_cogen.scm](../../../ulisp/tests/test_case_c_offline_futamura_cogen.scm) / [test_quadruple_futamura_oracle.scm](../../../ulisp/tests/test_quadruple_futamura_oracle.scm) / [test_futamura_triad_security.scm](../../../ulisp/tests/test_futamura_triad_security.scm)

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/1026-unify-core-anf-semantics-ssot`

### 4.1 脅威分析・安全性リスクと緩和策
- **部分評価／CTFE の非停止・スタック枯渇（CWE-835 / CWE-674）**: 再帰的 Core ANF 評価が無限ループや過深再帰を引き起こすリスクがある。
  - **緩和策**: `*ctfe-default-step-limit*` / `*ctfe-default-depth-limit*` を `eval-core-anf` の燃料・深度ガードとして強制し、燃料枯渇時は残余式への安全退避または診断エラーを返す。
- **残余コードへのメタ構文残留・CSP 型混同（CWE-94 / CWE-843）**: 第 1〜3 二村射影が生成する残余プログラムに `stage-now`/`stage-later`/`stage-lift` が残ると実行時コード注入・誤コンパイルの原因になる。
  - **緩和策**: [verifier.scm](../../../ulisp/compiler/verifier.scm) の `verify-residual-anf-conformance` および `cogen-validate-path` / `cogen-validate-output-path` / CSP 境界バリデータを `eval-core-anf` 出力にも必須適用し、メタ構文残存ゼロを検証する。
- **Self-SAST・AOT セルフコンパイル制約**: `eval_in_language.scm` はセルフホストコンパイラの構成要素であるため、新規コードではローカル変数への `set!` を禁止し（ボックス化ペアまたは明示的状態渡しを使用）、セルフコンパイラ未対応のドット対可変長引数（dotted variadic lambdas）を避け、`make -C ulisp check_scheme_no_diff` 0 diff を厳守する。

### 4.2 実装ステップ
1. **Core ANF 最小コア構文セット・フロントエンド SSOT 接続契約・ステージ辞書契約の確定**
   - [072_r7rs_frontend_ssot.scm](../../../ulisp/frontend/072_r7rs_frontend_ssot.scm)（`make-frontend-env` / `r7rs-frontend-compile-to-core-anf` / `compile-forms-to-core-anf`）の出力および [frontend_lang.scm](../../../ulisp/frontend/frontend_lang.scm) の `L_anf` / `L-StagePoly` / `L-Residual-ANF`（`let-anf` / `if-anf` / `call-anf` / `atom-value`）契約に沿い、`eval-core-anf` が扱うコアフォーム（定数、変数、`lambda`、`let`/`letrec`、`if`、`set!`、`begin`、プリミティブ呼出、関数適用、`call/cc` / 動的ハンドラフック）を確定する。
   - ステージ辞書 API（`stage-dict-now?` / `stage-dict-later?`）と結合時間注解の境界契約を確定する。
2. **単一ステージ多相評価器 `eval-core-anf` の実装（`eval_in_language.scm`）**
   - [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) 内に `eval-core-anf expr env stage-dict fuel depth` を実装し、`stage-now`（`stage-dict-now?` 経路：具体的値への直接評価＆`ctfe-apply-primitive` / `ctfe-eval` / `eval-in-language-opt`）と `stage-later`（`stage-dict-later?` 経路：`stage-poly-lower-gensym` / `stage-normalize-to-residual-anf` による残余 Core ANF 構築・BTA 連動残余化）を単一の環境・継続フレーム意味論で駆動する。
   - `eval-residual-anf-expr-bounded` および Case-A 合成的評価器（`case-a-compositional-eval-cached` / `register-case-a-cogen-spec!`、[test_case_a_compositional_eval.scm](../../../ulisp/tests/test_case_a_compositional_eval.scm)）の重複インタプリタロジックを `eval-core-anf` に統合する（`*ctfe-default-step-limit*` / `*ctfe-default-depth-limit*` 強制、ローカル `set!`・dotted variadic 不使用）。
3. **第 1・第 2・第 3 二村射影 ＆ `130_lir.scm` の接続**
   - `stage-poly-lower` / `stage-poly-lower-body` / `stage-poly-lower-form` / `stage-poly-lower-all`、Direct Cogen（[cogen.scm](../../../ulisp/workbench/cogen.scm) の `run-cogen-cli` / `cogen-validate-path` / `cogen-validate-output-path` / `cogen-attach-dual-span`）、および生成コンパイラの残余出力と [130_lir.scm](../../../ulisp/lir/130_lir.scm) の `lower-residual-anf-to-lir` / `lower-residual-anf-to-lir-insts` を結合し、同一 Core ANF 入力に対して Direct Eval / 1st Projection / 2nd Projection / 3rd Projection / AOT の 5 者が意味論等価になることを保証する。
4. **エクスポート同期・二村四重オラクル ＆ セキュリティ検証**
   - [module_header.scm](../../../ulisp/compiler/module_header.scm) および [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm) に `eval-core-anf` 等 SSOT API を追加し、`make -C ulisp check_scheme_no_diff`（0 diff）を確認する。
   - `test_eval_in_language`, `test_eval_in_stage`, `test_stage_poly_lower`, `test_futamura_projection`, `test_case_a_compositional_eval`, `test_case_c_offline_futamura_cogen`, `test_quadruple_futamura_oracle`, `test_futamura_triad_security`, `test_residual_anf_to_lir` 等に SSOT 経由の評価・投影等価性ケースを追加し、全スイートをパスさせる。

---

## 5. 完了条件 / Success Criteria (DoD)
- [x] `eval-core-anf` が [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) に意味論 SSOT として確立され、[072_r7rs_frontend_ssot.scm](../../../ulisp/frontend/072_r7rs_frontend_ssot.scm) の出力および Case-A 直接評価（`case-a-compositional-eval-cached`）、`stage-poly-lower*`、Direct Cogen（[cogen.scm](../../../ulisp/workbench/cogen.scm) `run-cogen-cli`）、第 1〜3 二村射影、[130_lir.scm](../../../ulisp/lir/130_lir.scm) `lower-residual-anf-to-lir` がすべて単一 `eval-core-anf` を共有すること。
- [x] `make -C ulisp test_eval_in_language test_eval_in_stage test_stage_poly_lower test_futamura_projection test_case_a_compositional_eval test_case_c_offline_futamura_cogen test_quadruple_futamura_oracle test_futamura_triad_security test_residual_anf_to_lir` が 100% PASS すること（`test_case_a_compositional_eval`: 59/59 PASS、`test_quadruple_futamura_oracle`: 154/154 PASS 等）。
- [x] `make -C ulisp check_scheme_no_diff`（0 diff）、`make -C ulisp test_fast`、`make -C ulisp lint_sexpr verify_zero_gauche` が 100% PASS すること。
- [x] `./ulisp/bootstrap.sh`（Stage 0a Self-SAST 0 件 + Stage 0b/0c + `stage2-modular == stage3-modular` ELF ビット一致 SHA-256: `a88aee93660368b72d319c0869e0df8aed2b0030a2a9861524b7dc4bb2170484`）が PASS すること。
