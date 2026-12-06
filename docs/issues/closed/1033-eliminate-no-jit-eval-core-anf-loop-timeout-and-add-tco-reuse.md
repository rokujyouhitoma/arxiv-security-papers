# Issue #1033: `ulisp-jit --no-jit`（`eval-core-anf`）長時間ループ耐性強化と TCO 環境フレーム再利用

**ステータス**: Closed (Done)
**完了日**: 2026-12-06
**優先度**: High
**コンポーネント**: Core ANF Evaluator (`eval_in_language.scm`) / Dynamic Evaluator (`eval.scm`) / Driver (`jit.scm`)
**設計ドキュメント**: [DSN-33-21: Stage-Polymorphic Metacompiler Architecture](../../designs/DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)
**関連 Issue**: [Issue #1026](1026-unify-core-anf-stage-poly-evaluator-and-futamura-projections.md), [Issue #1028](1028-unify-ulisp-jit-and-cng-with-toggleable-jit-option.md)
**Target Branch**: `feat/1033-no-jit-eval-core-anf-loop-tco-reuse`

---

## 1. 背景と目的

現在 `ulisp-jit --no-jit`（および `--mode=trace` による非 JIT 評価経路）で `loop_100k` などの長時間末尾再帰ループを実行すると、以下の2段階のボトルネックにより 15 秒のタイムアウトが発生していた（[ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)）。

1. **CTFE 固定上限による早期フォールバック**: [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) の `*ctfe-default-step-limit*`（`10000`）および `*ctfe-default-depth-limit*`（`256`）が複数箇所で固定利用されており、CLI 動的評価（`eval-core-anf` / 実行フェーズ）でも 10,000 ステップで燃料（fuel）枯渇となっていた。
2. **フォールバック先 `%eval-core` のフレーム毎アロケーションとスタック成長**: CTFE 停止後の動的フォールバック先である [eval.scm](../../../ulisp/lib/eval.scm) の `%eval-core` 系末尾呼び出しが反復のたびに新規連想リスト（alist）・クロージャを生成していたほか、Core ANF 評価器側でも末尾呼び出しのスタックフレーム再利用・単一トランポリン化が未実装だった。

本 Issue では、コンパイル時定数畳み込み（CTFE）用の安全上限と動的評価（`--no-jit` / `--mode=trace` CLI 実行）の実行モデルを `*core-anf-dynamic-eval-mode*` で明確に分離し、5 引数単一 `let step` 自己末尾再帰トランポリン化および保守的エスケープ解析（`stage-expr-captures-closure?`）付きの **TCO 環境フレーム再利用（`stage-update-frame!`）** を実装して、`loop_100k` を `150.80 ms`（`--no-jit`）・`221.82 ms`（`--mode=trace`）へ高速化した。あわせて `--fuel <N>` CLI オプション（[jit.scm](../../../ulisp/driver/jit.scm)）により実行時ループ上限の明示的制御も導入した。

---

## 2. トレーサビリティ

- 設計仕様: [DSN-33-21: Stage-Polymorphic Metacompiler Architecture](../../designs/DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)
- 前提 Issue: [Issue #1026: Stage-Polymorphic Core ANF Evaluator](1026-unify-core-anf-stage-poly-evaluator-and-futamura-projections.md), [Issue #1028: Unify ulisp-jit and cng with --no-jit](1028-unify-ulisp-jit-and-cng-with-toggleable-jit-option.md)
- 対象ファイル:
  - [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm)
  - [eval.scm](../../../ulisp/lib/eval.scm)
  - [jit.scm](../../../ulisp/driver/jit.scm)
  - [test_case_a_compositional_eval.scm](../../../ulisp/tests/test_case_a_compositional_eval.scm)
  - [Makefile](../../../ulisp/Makefile)
  - [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)

---

## 3. スコープと対象ファイル

### 3.1 実施内容
- **[eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm)**:
  - `*core-anf-dynamic-eval-mode*` / `*core-anf-dynamic-depth-limit*`（`4096`） / `with-core-anf-dynamic-eval` / `ctfe-fuel-exhausted?` / `ctfe-dec-fuel` を導入し、静的 CTFE モードの上限（`10000` / `256`）を維持したまま動的評価での `fuel = #f`（無制限）または `--fuel <N>` 制御を実現。
  - `eval-in-stage` 内部を 5 引数単一 `let step` 自己末尾再帰トランポリンループへ統合し、`ulisp-modular` の x86-64 レジスタ渡し上限（6 引数以内）に収めて真の `jmp` ループ化を達成。
  - `stage-expr-captures-closure?`（`lambda` / `case-lambda` / `call/cc` / `letrec` / 関数 `define` 検出）による保守的エスケープ判定に基づき、クロージャ非捕捉クロージャ自己末尾再帰時に `stage-build-frame-cells` / `stage-update-frame!` による in-place フレーム再利用を実施。
  - `*now-dict-singleton*`、`*stage-val-true*` / `*stage-val-false*` / `*stage-val-unspecified*`、および `eval-in-stage-apply-known-prim-2` 2 引数プリミティブ高速パスを導入。
- **[eval.scm](../../../ulisp/lib/eval.scm)**:
  - `%eval-core` の名前付き `let` で `loop-cell` 割り当てを `do-loop` 外へ巻き上げ、フォールバック時の反復毎クロージャ生成を削減。
- **[jit.scm](../../../ulisp/driver/jit.scm)**:
  - `--fuel <N>` / `--fuel=<N>` CLI オプションを追加（`<= 0` で無制限、`N > 0` で明示上限）。
  - `%eval-forms-ssot` が `with-core-anf-dynamic-eval` 経由で `eval-core-anf` を呼び出し、燃料枯渇時は `*ssot-fuel-exhausted-token*` によりフォールバックせず診断エラー・終了コード `1` で安全停止。
- **[test_case_a_compositional_eval.scm](../../../ulisp/tests/test_case_a_compositional_eval.scm)** / **[Makefile](../../../ulisp/Makefile)**:
  - Group 5.5（15k 動的ループ、クロージャ捕捉安全性、非末尾 CWE-674 深度上限）および `test_unified_jit_toggle`（`loop_100k` `--no-jit` / `--mode=trace`、クロージャ捕捉、`--fuel 200`）を追加。
- **[ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)**:
  - `#1033` の `loop_10k` / `loop_100k` 5 回中央値と RSS を追記。

---

## 4. セキュリティ・脅威分析

| CWE / 脅威 | リスク内容 | 緩和策 (Mitigation) |
| :--- | :--- | :--- |
| **CWE-400** (Uncontrolled Resource Consumption) | 動的評価の無限燃料化により、悪意ある無限ループ入力でプロセスが永久停止（DoS）するリスク | `--fuel <N>` オプションにより実行時上限を明示制御可能にし、CTFE パス（コンパイル時定数畳み込み）では引き続き `*ctfe-default-step-limit*`（`10000`）と `*ctfe-default-depth-limit*`（`256`）を厳格維持 |
| **CWE-674** (Uncontrolled Recursion) | 深い非末尾再帰が評価器の C スタックを消費しセグフォを引き起こすリスク | 動的モードでも非末尾部分式評価（`d1`）は呼び出しごとに `depth` を減算し、`*core-anf-dynamic-depth-limit*` で `'ctfe-depth-overflow` として停止することを Group 5.5c で検証 |
| **CWE-401 / 論理汚染** (Frame Aliasing / Closure Capture Corruption) | 環境フレームの in-place 再利用により、末尾呼び出し前に捕捉されたクロージャの束縛が後続反復で上書き破壊されるリスク | `stage-expr-captures-closure?` により `lambda` / `case-lambda` / `call/cc` / `letrec` / 関数 `define` を含む関数本体はフレーム再利用対象外（`next-tail = #f`）とし、`(4 3 2 1 0)` 不変テストで検証 |

---

## 5. 完了定義 (Definition of Done / DoD)

- [x] `bin/ulisp-jit --no-jit` で `loop_100k` ベンチマークが 500 ms 未満で正常完走する（実測 5 回中央値 **`150.80 ms`**, RSS `58,008 KB`, 結果 `4999950000`）。
- [x] `bin/ulisp-jit --mode=trace` で `loop_100k` がタイムアウトせず 500 ms 未満で正常完走する（実測 5 回中央値 **`221.82 ms`**, RSS `110,360 KB`, 結果 `4999950000`）。
- [x] `bin/ulisp-jit --no-jit --fuel 200` で無限ループを与えた場合に燃料枯渇エラーで安全停止し、ハングしない（`ulisp-jit: evaluation halted: fuel exhausted (limit=200)`, 終了コード `1`）。
- [x] クロージャ捕捉を含む末尾再帰ループで束縛値が上書き破壊されない回帰テストが PASS する（`--no-jit` / `--mode=trace` 双方で `(4 3 2 1 0)`、Case-A Group 5.5b で `(4 3 2)` PASS）。
- [x] R7RS 準拠テスト（`python3 ulisp/tests/run_r7rs_jit_cng.py --include-no-jit`）において既存ベースライン（`848/923` 以上）の完全一致・退行ゼロを確認（`bin/ulisp-jit` `848/923`・`--no-jit` `848/923`・両者一致 `923/923`）。
- [x] 全品質ゲートが PASS する（`make lint_sexpr`: 331 files PASS, `make test_case_a_compositional_eval`: 62/62 PASS, `make test_unified_jit_toggle`: PASS, `make check_scheme_no_diff`: 0 diff lines, `make test_fast`: PASS）。
- [x] [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) に `--no-jit` / `--mode=trace` の最新計測結果を記録する。
