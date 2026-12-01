---
ID: 994
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] Lean 型契約検証ゲート：ulisp/proof 宣言的証明 DSL（define/total・define-theorem・差分論理ソルバ）の実装と証明封緘属性による BCE・Fuel 省略 (ID: 994)

## 1. 概要 / Summary
言語コアへ巨大な汎用依存型カーネルを持ち込まずに、コンパイラの急所（インタプリタ・最適化パス・境界ループ）に対する停止性・配列境界安全性・局所パス健全性をコンパイル時に数学的保証する **Lean 風宣言的証明 DSL ライブラリ `ulisp/lib/ulisp/proof/`**（`set!` ゼロのセルフホスト準拠衛生的マクロ＋コンパイル時ソルバ）を構築する。

`define/total` は構造的減少または非負整数測度 `:measure` の狭義単調減少を整数差分論理（Difference Logic: $x - y \le c$ 負閉路判定）＋アフィン正規化ソルバでマクロ展開時に自動証明し、`define-theorem` は純粋関数タクティク（`unfold`, `simp-arithmetic`, `split-if`, `rewrite`, `induct-list`）で局所性質を検証した上で実行時コード 0 バイトへ消去する。さらに偽造不能な `%proof-seal` 付き信任属性（`:terminating`, `:bounds-checked`）を AST に付与し、[090_rtyper.scm](../../ulisp/frontend/090_rtyper.scm)・[c99_lower_mir.scm](../../ulisp/frontend_c/c99_lower_mir.scm)・[eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm) で証明済み箇所の境界チェック（BCE）および Fuel 減算を安全に省略する。

---

## 2. トレーサビリティ / Traceability
- 関連資料:
  - [DSN-33-11 (多言語フロントエンド & CTFE アーキテクチャ)](../designs/DSN-33-11-ulisp_multilingual_frontend_and_ctfe_architecture.md)
  - [DSN-33-21 (ステージ多相メタコンパイラ & 二村射影設計)](../designs/DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)
  - [977-implement-speculative-loop-unswitching-and-bounds-tag-check-elimination.md](977-implement-speculative-loop-unswitching-and-bounds-tag-check-elimination.md)
  - [992-beat-gcc-execution-speed-on-lua-547-workloads.md](992-beat-gcc-execution-speed-on-lua-547-workloads.md)
  - [993-implement-self-sast-fused-attopass-and-sarif-gate.md](993-implement-self-sast-fused-attopass-and-sarif-gate.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [ ] `ulisp/lib/ulisp/proof/`（新規証明 DSL・差分論理ソルバ・タクティク群）
- [ ] [015_dsl_expander.scm](../../ulisp/frontend/015_dsl_expander.scm)
- [ ] [020_macro_expander.scm](../../ulisp/frontend/020_macro_expander.scm)
- [ ] [090_rtyper.scm](../../ulisp/frontend/090_rtyper.scm)
- [ ] [c99_lower_mir.scm](../../ulisp/frontend_c/c99_lower_mir.scm)
- [ ] [eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm)

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/994-implement-ulisp-proof-dsl-totality-theorems-and-bce`

1. （`polish-issue` 時に詳細設計を記入）

---

## 5. 完了条件 / Success Criteria (DoD)
- [ ] `define/total` および `define-theorem` がコンパイル時に証明を完結（違反時はコンパイルエラーで拒否、成功時は定理コード 0 バイト化）できること。
- [ ] `%proof-seal` 付き証明済み AST に対してのみ BCE（境界チェック除去）および Fuel 省略が発動し、手書き属性偽造（CWE-807）が拒否されること。
- [ ] 負例（非停止再帰・範囲外添字）拒否テスト、正例 BCE 高速化テスト、および `make -C ulisp bootstrap && make -C ulisp test` が全件 PASS すること。
