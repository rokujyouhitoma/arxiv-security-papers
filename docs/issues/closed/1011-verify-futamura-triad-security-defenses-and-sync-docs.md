---
ID: 1011
種別: Feature
優先度: Medium
ステータス: Closed (Done)
---

# [FEAT/ENH] DSN-33-43 Phase I4-6: 3方式統合 Scheme インタプリタ多層セキュリティ防御（CWE-94/95/400/119/617）E2E 検証および台帳同期 (ID: 1011)

## 1. 概要 / Summary
[DSN-33-43](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) §7・§8 に基づき、3 方式統合 Scheme インタプリタ（Case-A / Case-B / Case-C）全体に対する多層セキュリティ防御（不変 `<environment>` 保護、`stage-csp-valid?` 越境遮断、Zero Shell Invocation ＆ パス検証による CWE-94/95/78/22 防御、4 層燃料・深度バウンドによる CWE-400 防御、LIR VM NULL ページ保護・JIT W^X 保護・無損失 Deopt による CWE-119/787/617 防御）の統合 E2E 検証スイートを構築し、4 大品質ゲート通過および `DSN-33-43` §8.1 台帳同期を完了する。

---

## 2. トレーサビリティ / Traceability
- **設計書**: [DSN-33-43 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§7, §8.1, §8.2)
- **先行完了 Issue**:
  - [1006](closed/1006-implement-scheme-subset-interpreter-and-peg-grammar.md)（`scheme_interp.scm`）
  - [1007](closed/1007-integrate-case-a-compositional-scheme-interpreter.md)（ケース A `case-a-compositional-eval`）
  - [1008](closed/1008-integrate-case-b-meta-tracing-jit-scheme-interpreter.md)（ケース B `case-b-meta-tracing-jit-eval`）
  - [1009](closed/1009-integrate-case-c-offline-pe-and-direct-cogen-cycle.md)（ケース C `case-c-offline-futamura-cogen-eval`）
  - [1010](closed/1010-implement-quadruple-futamura-oracle-and-metamorphic-tests.md)（四重差分オラクル `run-quadruple-futamura-oracle`）

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm)（不変 `<environment>`, `csp-valid-lift-target?`, `*ctfe-default-step-limit*` / `*ctfe-default-depth-limit*`）
- [x] [annotations.scm](../../ulisp/jit/core/annotations.scm) ＆ [deopt.scm](../../ulisp/jit/runtime/deopt.scm) ＆ [jit_buffer.scm](../../ulisp/jit/runtime/jit_buffer.scm)（`*jit-max-trace-length*`, `*jit-max-guard-count*`, W^X 保護, 無損失 Deopt）
- [x] [cogen.scm](../../ulisp/workbench/cogen.scm)（`cogen-validate-path`, `cogen-validate-output-path`, `*cogen-max-recursion-depth*`）
- [x] [lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm)（`*lir-vm-default-fuel*`, NULL ページ保護 `0..4095`）
- [x] [test_futamura_triad_security.scm](../../ulisp/tests/test_futamura_triad_security.scm)（新規作成: 3 方式横断セキュリティ E2E 検証スイート）
- [x] [Makefile](../../ulisp/Makefile)（`test_futamura_triad_security` ターゲット追加、`lint_sexpr` 対象登録）
- [x] [DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)（§8.1 Phase I4 ステータスを `完了` へ同期）

---

## 4. セキュリティ脅威分析 ＆ 防御検証マトリクス / Security Threat Analysis & Mitigations
`DSN-33-43` §7 に規定された全 5 層の防御機構を単一 E2E ハーネスで横断検証する：

| 対象レイヤー / CWE | 検証する防御機構 | 検証する不変条件・上限パラメータ |
| :--- | :--- | :--- |
| **特権分離・越境遮断**<br/>*(CWE-94 / 95 / 78 / 22)* | 不変 `<environment>`（`%r7rs-env-mutable? = #f`）、`stage-csp-valid?`、`cogen-validate-path` / `cogen-validate-output-path` | `(scheme-report-environment 5)` 等での `define`/`set!` 拒絶、生クロージャの `Later` 越境で `stage-csp-error`、`;` / `|` / `$` / `..` パスの拒絶。 |
| **Stage-Poly / CTFE 層**<br/>*(CWE-400: ケース A / C)* | `eval-in-stage` / `eval-residual-anf-expr-bounded` | `*ctfe-default-step-limit*` ($10,000$) / `*ctfe-default-depth-limit*` ($256$) 到達時の決定論的停止（`ctfe-fuel-exhausted` / `ctfe-depth-overflow`）。 |
| **Direct Cogen 層**<br/>*(CWE-400: ケース C)* | `cogen-lower-ast` | `*cogen-max-recursion-depth*` ($500$) 超過時の `'depth-limit-exceeded` 安全停止。 |
| **Meta-Tracing JIT 層**<br/>*(CWE-400 / 119 / 787 / 617: ケース B)* | `annotations.scm`, `jit_buffer.scm`, `deopt.scm` | `*jit-max-trace-length*` ($1,000$) / `*jit-max-guard-count*` ($256$) 超過時の `tracer-reset!`、W^X 状態遷移（`WRITABLE` $\to$ `EXECUTABLE` $\to$ `INVALIDATED`）、`%jit-guard-type-runtime` 失敗時の無損失 Deopt 復帰 ＆ ブラックリスト化。 |
| **Canonical LIR VM 層**<br/>*(CWE-400 / 119: ケース A Tier-3)* | `vm/lir_interpreter.scm` | `*lir-vm-default-fuel*` ($10,000,000$) / 境界外＆NULL ページ（`0..4095`）アクセスに対する `<vm-trap>` 生成。 |

---

## 5. 実装方針 / Implementation Plan
Target Branch: `feat/1011-verify-futamura-triad-security-defenses-and-sync-docs`

1. **3 方式横断セキュリティ E2E スイートの作成 (`ulisp/tests/test_futamura_triad_security.scm`)**:
   - **Group 1 (CWE-94 / 95 / 78 / 22)**: 不変 R7RS `<environment>` への `define`/`set!` 遮断、Case-A / Case-C 双方での `stage-lift` 生クロージャ越境拒絶、`cogen-validate-path` / `cogen-validate-output-path` および `.sbi` ウォームキャッシュディレクトリ検証での `..` / シェルメタ文字拒絶。
   - **Group 2 (CWE-400)**: Case-A（Tier-1/2/3）、Case-B（トレース長 $>1,000$ ＆ ガード数 $>256$、燃料枯渇）、Case-C（`cogen-lower-ast` 深度 $>500$ ＆ Stage-Poly 燃料制限）の 4 層バウンド停止。
   - **Group 3 (CWE-119 / 787 / 617)**: `<lir-vm>` NULL ページ保護トラップ、`jit_buffer.scm` W^X 保護＆サイズ上限、`case-b-meta-tracing-jit-eval` の型変化 Deopt 無損失復帰 ＆ スラッシングブラックリスト化。
2. **`ulisp/Makefile` 統合**:
   - `.PHONY` およびターゲット `test_futamura_triad_security` を追加し、`lint_sexpr` チェック対象へ `tests/test_futamura_triad_security.scm` を登録する。
3. **`DSN-33-43` 台帳・仕様書同期**:
   - [DSN-33-43](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) §8.1 の Phase I4 ステータスを `実装計画策定済み` $\to$ `完了`（#1006 〜 #1011）へ更新し、全 `.md` ファイル内の絶対パスリンク 0 件を確認する。
4. **4 大品質ゲート一括検証**:
   - `make -C ulisp test_futamura_triad_security test_quadruple_futamura_oracle test_case_a_compositional_eval test_case_b_meta_tracing_jit_eval test_case_c_offline_futamura_cogen`
   - `make -C ulisp lint_sexpr verify_zero_gauche`
   - `make py_compile && make static_analysis`

---

## 6. 完了条件 / Success Criteria (DoD)
- [x] `make -C ulisp test_futamura_triad_security` が CWE-94/95/78/22/400/119/787/617 の全防御項目で PASS すること（26/26 PASS）。
- [x] `DSN-33-43` §8.1 の Phase I4 ステータスおよび Issue 台帳（#1006〜#1011）が完全に同期されていること。
- [x] Phase I4 全テストスイート（`test_scheme_subset_interp` 50/50, `test_case_a_compositional_eval` 50/50, `test_case_b_meta_tracing_jit_eval` 32/32, `test_case_c_offline_futamura_cogen` 37/37, `test_quadruple_futamura_oracle` 117/117, `test_futamura_triad_security` 26/26）が 100% PASS すること。
- [x] `make -C ulisp lint_sexpr verify_zero_gauche` および `make py_compile && make static_analysis` がエラー 0 件で PASS すること。
- [x] 新設・変更した `.md` ファイルに絶対パス参照が 0 件であること。
