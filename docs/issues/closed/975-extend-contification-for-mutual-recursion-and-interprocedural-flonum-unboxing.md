---
ID: 975
種別: Feature
優先度: Medium
ステータス: Closed
---

# [FEAT/ENH] 継続化（Contification）の相互再帰・複数束縛 letrec 拡張および Flonum 関数間アンボックス化強化 (ID: 975)

## 1. 概要 / Summary

単一束縛 `letrec`（`(= (length x*) 1)`）に限定されている `100_contify.scm` を Dominator ベースの一般継続化へ拡張し、相互再帰や複数ローカル関数のクロージャ確保・スタックフレーム生成を削減する。
あわせて `080_annotator.scm` / `090_rtyper.scm` の型格子を拡張し、Fixnum だけでなく Flonum（`f64`）の関数間アンボックス化と XMM レジスタ直結演算を強化する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md)
  - [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md)
  - [spec_continuations_and_unwind.md](../../../ulisp/docs/spec_continuations_and_unwind.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [080_annotator.scm](../../../ulisp/frontend/080_annotator.scm)
- [x] [090_rtyper.scm](../../../ulisp/frontend/090_rtyper.scm)
- [x] [100_contify.scm](../../../ulisp/frontend/100_contify.scm)
- [x] [130_lir.scm](../../../ulisp/lir/130_lir.scm)
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm)
- [x] [test_contify.scm](../../../ulisp/tests/passes/test_contify.scm) (25/25 PASS)
- [x] [test_rtyper.scm](../../../ulisp/tests/passes/test_rtyper.scm) (34/34 PASS)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/975-general-contification-and-flonum-unboxing`

1. **Dominator ベースの一般継続化（相互再帰・複数束縛 `letrec` 対応 / `100_contify.scm`）**:
   - 現行 `contify-letrec-reducible?`（単一束縛 `(= (length x*) 1)` 制限）を拡張し、`letrec` 内の関数群から非エスケープかつ強連結成分（SCC）単位で共通の戻り先継続（Call-graph Dominator）を一意に特定できる場合にグループ全体を一括継続化する。
   - `contify-opt-walk` / `contify-all` にて、継続化されたローカル相互再帰関数群を `%cont-fun` / `%cont-call`（またはローカル制御ジャンプ）へ変換し、クロージャ環境・フレーム生成を除去する。
   - `%raw-call/cc` や外部エスケープを伴う束縛が含まれる場合は安全側にフォールバックする。
2. **Flonum 型格子拡張と関数間 `f64` アンボックス化 (`080_annotator.scm`, `090_rtyper.scm`)**:
   - `080_annotator.scm` の抽象解釈型格子に `flonum`（および `non-nan-flonum` 等）を追加し、`fl+` / `fl-` / `fl*` / `fl/` / `real->flonum` やループ帰納変数からの伝播精度を向上させる。
   - `090_rtyper.scm`（`*unboxed-functions*`, `*unboxed-ret-functions*`, `rtyper-raw-value-expr?`）を `fixnum` に加えて `flonum`（`f64`）へ拡張し、関数引数・戻り値の双方で不要な `%box-flonum` / `%unbox-flonum` を除去する。
3. **XMM アンボックス呼出規約と継続連携 (`calling_convention.scm`, `124_lir_call_abi.scm`, `125_lir_continuation.scm`)**:
   - アンボックス化された `f64` 引数・戻り値を持つ既知関数（`%direct-call`）に対し、`%xmm0`〜`%xmm7` 経由の直接受け渡しを生成する。
   - Exact GC スタックマップ（`131_lir_safepoint.scm`）において、アンボックス `f64` スロット／XMM レジスタがヒープポインタとして誤走査されないよう型ビットマップ整合を保証する。
4. **安全性・意味論保存不変条件（Soundness Invariants）**:
   - IEEE 754 の `NaN`・`-0.0`・丸め動作を厳密に保持し、`eq?` / `eqv?` による同一性比較対象となりうる経路では必要に応じて再ボックス化を行う。
5. **テスト整備 (`test_contify.scm`, `test_rtyper.scm`)**:
   - 偶数/奇数判定（`even?`/`odd?`）や状態遷移ループ等の相互再帰 `letrec` 継続化テスト、および関数間 `f64` 数値演算ループのアンボックス化・XMM 出力テストを追加する。

---

## 5. 完了条件 / Success Criteria (DoD)

- [x] 相互再帰を含む複数束縛 `letrec` が `%cont-fun` へ変換され、クロージャ確保が削減されること
- [x] 純粋 Flonum 演算・関数間呼び出しループで `%box-flonum` が排除され XMM レジスタ演算が生成されること
- [x] GC スタックマップおよび IEEE 754（`NaN`, `-0.0`）の意味論が破壊されないこと
- [x] 以下の検証がすべて PASS すること：
  - `make -C ulisp test_contify test_rtyper test_annotator test_sse2_xmm_abi` (25/25, 34/34, 26/26, 48+9 PASS)
  - `ALLOW_SCHEME_CODEGEN_DIFF=1 make -C ulisp -j4 test_fast` (PASS)
  - `make -C ulisp test_lint_sexpr && make check_format && make static_analysis` (PASS)
