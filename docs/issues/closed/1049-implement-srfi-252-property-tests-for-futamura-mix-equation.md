---
ID: 1049
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-07
---

# [FEAT/ENH] 部分評価器 `mix` 等式 ($\llbracket\text{mix}\rrbracket(p, s)(d) = \llbracket p \rrbracket(s, d)$) SRFI 252 プロパティテスト (ID: 1049)

## 1. 概要 / Summary

ULisp の二村射影（Stage-polymorphic partial evaluator `mix`）は従来、固定ケースの投影テスト（[test_futamura_projection.scm](../../../ulisp/tests/test_futamura_projection.scm)）で検証されていたが、任意のプログラム $p$（ループ、名前付き `let`、`case`、`letrec` 含む）・静的入力 $s$・動的入力 $d$ に対して普遍的な `mix` 等式 $\llbracket\text{mix}\rrbracket(p, s)(d) = \llbracket p \rrbracket(s, d)$ を自動生成テストする仕組みが未実装であった。

本 Issue（Phase T2）では、[property.scm](../../../ulisp/lib/property.scm)（SRFI 252）を用いて決定論シード `20261049` からランダム $(p, s, d)$ を 130 試行生成し、`mix` による残余化（`stage-poly-lower`）＋実行結果（`eval-residual-anf-expr`）と元プログラムの通常評価結果（`eval-in-stage`）が 100% 一致することを検証するプロパティテストスイートを構築した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-42 §6, §8 (ULisp LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [DSN-33-21 (ステージ多相メタコンパイラ ＆ 二村射影)](../../designs/DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)
  - [Issue #1026 (Core ANF ステージ多相評価器統合)](./1026-unify-core-anf-stage-poly-evaluator-and-futamura-projections.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) ＆ [module_header.scm](../../../ulisp/compiler/module_header.scm) — `stage-poly-lower` と Core ANF 評価器を接続する `mix-eval-direct` / `mix-specialize-and-eval` ハーネス（CTFE フューエル/深度制限・残余 ANF 構文適合検証付き）実装およびエクスポート追加
- [x] [property.scm](../../../ulisp/lib/property.scm) — SRFI 252 決定論 PRNG（`property-random-seed-set!`, `exact-integer-generator`, `%property-random-range`, `test-property`, `test-property-expect-fail`）とのテスト統合
- [x] [Makefile](../../../ulisp/Makefile) ＆ [test_mix_equation_property.scm](../../../ulisp/tests/test_mix_equation_property.scm)（新規） — $\llbracket\text{mix}\rrbracket(p, s)(d) = \llbracket p \rrbracket(s, d)$ 130 試行＋負例ミューテーション検証および `test_mix_equation_property` ターゲット追加

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **ランダム生成された名前付き `let` / `letrec` ループの非停止による部分評価器・直接評価器ハング** | CWE-400 / CWE-835 | `%mix-small-nonneg-gen`（`[0, 6]` 一様生成）と `(<= n 0)` 停止ガードにより厳密減少構造再帰を保証し、`eval-in-stage` / `eval-residual-anf-expr` に CTFE ステップ・深度上限を適用した。 |
| **乱数テストの非決定性による CI フレイキー化** | CWE-330 | `(property-random-seed-set! 20261049)` で初期シードを決定論固定し、不一致時はシード・`prog`・`static-env`・`dyn-env`・`residual` を出力する診断ヘルパを組み込んだ。 |
| **ランダム算術式中のゼロ除算例外** | CWE-369 | 演算集合を全域演算 (`+`, `-`, `*`) および比較演算 (`<`, `=`, `>`) に限定し、無意味なゼロ除算例外を排除した。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1049-srfi-252-futamura-mix-equation-property-tests`

1. **`mix` 残余化 ＆ 直接評価ハーネス接続 ([eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm))**
   - `mix-eval-direct` と `mix-specialize-and-eval` を実装し、[module_header.scm](../../../ulisp/compiler/module_header.scm) へ公開登録。
2. **5 系統の構造的ランダム AST ジェネレータ ([test_mix_equation_property.scm](../../../ulisp/tests/test_mix_equation_property.scm))**
   - 算術/`if`（30 試行）、ネスト `let`/`let*` ＆ シャドウイング（25 試行）、静的/動的 `case` 多重分岐（25 試行）、有界名前付き `let`（25 試行）、有界相互再帰 `letrec`（25 試行）を SRFI 252 で自動生成。
   - 残余式に `stage-later` / `stage-lift` / `stage-now` が残存しないことも同時検証。
3. **負例ミューテーション検証 ＆ Makefile 統合**
   - 特殊化結果へ `+1` 改竄を加える負例に対して `test-property-expect-fail`（10 試行）で検出力を実証し、[Makefile](../../../ulisp/Makefile) に `test_mix_equation_property` ターゲットを追加した。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] [test_mix_equation_property.scm](../../../ulisp/tests/test_mix_equation_property.scm) が算術/`if`、`let`/`let*`、`case`、名前付き `let`、`letrec` の 5 系統で合計 130 試行（$\ge 100$ 試行）の決定論 SRFI 252 プロパティテストを実行し、$\llbracket\text{mix}\rrbracket(p, s)(d) = \llbracket p \rrbracket(s, d)$ が 100% PASS すること
- [x] 壊れた特殊化ミューテーションに対する負例テスト (`test-property-expect-fail`) が決定論シードで検出力を実証すること
- [x] 生成される全ループ・再帰プログラムが CTFE フューエル上限内で確実に停止すること（タイムアウト 0 件）
- [x] `make -C ulisp lint_sexpr test_mix_equation_property test_futamura_projection check_scheme_no_diff` がすべて PASS すること

---

## 7. 検証結果 / Verification Results

| 検証項目 | コマンド | 結果 | 備考 |
| :--- | :--- | :--- | :--- |
| **S 式括弧バランス検査** | `make -C ulisp lint_sexpr` | **PASS** (343 files balanced) | 新設・変更含む全 343 ファイル正常 |
| **SRFI 252 `mix` 等式テスト** | `make -C ulisp test_mix_equation_property` | **6/6 PASS (130+10 trials)** | 算術/`if`(30)・`let`(25)・`case`(25)・名前付き`let`(25)・相互`letrec`(25) + 負例ミューテーション(10)、シード `20261049` |
| **二村射影総合テスト** | `make -C ulisp test_futamura_projection` | **PASS** | Group 1–8 全件（Tower Collapse + PEG Staging）通過 |
| **Scheme 非退行差分検証** | `make -C ulisp check_scheme_no_diff` | **PASS** (0 diff lines) | `baseline=da57496aa` に対し 2 スイート差分 0 |
