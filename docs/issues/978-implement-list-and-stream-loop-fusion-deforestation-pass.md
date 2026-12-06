---
ID: 978
種別: Feature
優先度: Medium
ステータス: Open (In Progress)
---

# [FEAT/ENH] 高水準リスト・ストリーム融合（Loop Fusion / Deforestation）パスの導入 (ID: 978)

## 1. 概要 / Summary

`(map f (map g xs))` や `(fold k z (filter p (map f xs)))` のような連続するリスト・ストリーム走査を単一ループへ融合する Deforestation パスをフロントエンド最適化として導入する。
中間ペア生成と GC 負荷を削減し、`List Alloc & Traverse` 系ワークロードを高速化する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [Issue #971](closed/971-implement-general-inliner-and-frontend-fixpoint-optimization.md)
  - [BASELINE.md](../../ulisp/benchmarks/BASELINE.md)
  - [spec_pipeline.md](../../ulisp/docs/spec_pipeline.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [050_cp0.scm](../../ulisp/frontend/050_cp0.scm)
- [ ] [frontend_lang.scm](../../ulisp/frontend/frontend_lang.scm)
- [ ] [pass_manager.scm](../../ulisp/compiler/pass_manager.scm)
- [ ] [test_passes.scm](../../ulisp/tests/test_passes.scm) / [test_srfi1.scm](../../ulisp/tests/test_srfi1.scm)
- [ ] [test_loop_fusion.scm](../../ulisp/tests/test_loop_fusion.scm) (新規テスト)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/978-list-and-stream-loop-fusion`

1. **Deforestation / ループ融合規則の設計 (`050_cp0.scm` または `pass-049-loop-fusion`)**:
   - `L_core` 上で以下の高水準リスト・ストリーム合成パターンを融合し、中間リストのヒープ割り当てを消去する：
     - `(map f (map g xs))` → `(map (lambda (x) (f (g x))) xs)`
     - `(filter p (map f xs))` / `(map g (filter p xs))` → 単一走査ループ（条件付き累積＋反転、または末尾再帰ビルダー）
     - `(fold k z (map f xs))` / `(fold k z (filter p xs))` / `(fold-left ...)` → 中間ペア生成ゼロの単一アキュムレータループ
     - `(for-each f (map g xs))` → `(for-each (lambda (x) (f (g x))) xs)`
   - ストリーム操作（SRFI-41 `stream-map` / `stream-filter` / `stream-fold`）についても同等の融合規則または融合可能マーカーを導入する。
2. **Pass Manager への統合と `L_core` 不動点ループ協調 (`pass_manager.scm`, `050_cp0.scm`)**:
   - `pass-048-inline` のインライン展開によって `map`/`filter`/`fold` の合成が露出した後に融合を発火させ、融合後の匿名 `lambda` を `pass-050-cp0` / `pass-060-lvn` が簡約できるよう、`run-frontend-fixpoint` クラスタ内に配置する（`:requires '() :preserves '(free-vars)` 等、`--disable-pass` 対応）。
3. **純粋性・評価順序・エイリアス保存ガード（Soundness Invariants）**:
   - 変換対象の式が `cp0-has-unsafe-inline-op?` 等の副作用検査に引っかかる場合（例：`f`/`g`/`p` が `set!`, I/O, `raise`, `%raw-call/cc` を含み、評価順序の変更により観測動作が変わり得る場合、または対象リストの背骨に対する `set-cdr!` 破壊の可能性がある場合）は融合を適用しない。
   - 左から右への要素評価順序が保たれる融合（`map`/`map`, `for-each`/`map`, `fold`/`map`）を優先し、非終了（無限ループ）や例外発生タイミングの逸脱を防止する。
4. **テスト整備 (`test_loop_fusion.scm`)**:
   - `map`/`filter`/`fold`/`for-each` 連鎖の融合確認（中間 `cons` 消去）、副作用ありラムダや `call/cc` を含む非融合ガード確認、および SRFI-1/SRFI-41 との結果一致をテストする。

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] 連続した `map` / `filter` / `fold` / `for-each` 連鎖から中間リストのヒープ割当が消去されること
- [ ] 副作用・`set-cdr!`・`call/cc` を含むラムダ引数時に評価順序や意味論が破壊されないことがテストで検証されること
- [ ] 以下の検証がすべて PASS すること：
  - `make -C ulisp test_passes test_srfi1 test_srfi_41_streams`
  - `make -C ulisp -j4 test_fast`
  - `make -C ulisp test_lint_sexpr && make format && make static_analysis`
