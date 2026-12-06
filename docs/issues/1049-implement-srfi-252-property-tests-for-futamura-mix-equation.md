---
ID: 1049
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] 部分評価器 `mix` 等式 ($\llbracket\text{mix}\rrbracket(p, s)(d) = \llbracket p \rrbracket(s, d)$) SRFI 252 プロパティテスト (ID: 1049)

## 1. 概要 / Summary

ULisp の二村射影（Stage-polymorphic partial evaluator `mix`）は現在、固定ケースの投影テスト（[test_futamura_projection.scm](../../ulisp/tests/test_futamura_projection.scm)）で検証されているが、任意のプログラム $p$（ループ、名前付き `let`、`case`、`letrec` 含む）・静的入力 $s$・動的入力 $d$ に対して普遍的な `mix` 等式 $\llbracket\text{mix}\rrbracket(p, s)(d) = \llbracket p \rrbracket(s, d)$ を自動生成テストする仕組みが未実装である。

本 Issue（Phase T2）では、[property.scm](../../ulisp/lib/property.scm)（SRFI 252）を用いて決定論シードからランダム $(p, s, d)$ を 100 試行以上生成し、`mix` による残余化＋実行結果と元プログラムの通常評価結果が 100% 一致することを検証するプロパティテストスイートを構築する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-42 §6, §8 (ULisp LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [DSN-33-21 (ステージ多相メタコンパイラ ＆ 二村射影)](../designs/DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)
  - [Issue #1026 (Core ANF ステージ多相評価器統合)](closed/1026-unify-core-anf-stage-poly-evaluator-and-futamura-projections.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm) — `mix` / ステージ多相評価器の `p`/`s`/`d` 分離入力ハーネス接続
- [ ] [property.scm](../../ulisp/lib/property.scm) — SRFI 252 ジェネレータ／シュリンカー連携
- [ ] `ulisp/tests/test_mix_equation_property.scm`（新規） — $\llbracket\text{mix}\rrbracket(p, s)(d) = \llbracket p \rrbracket(s, d)$ 100+ 試行プロパティテスト

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1049-srfi-252-futamura-mix-equation-property-tests`

1. <!-- TODO: refine implementation plan in polish-issue -->

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] <!-- TODO: refine concrete DoD items in polish-issue -->
