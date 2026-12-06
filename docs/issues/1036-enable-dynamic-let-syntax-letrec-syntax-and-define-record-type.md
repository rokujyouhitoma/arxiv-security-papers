---
ID: 1036
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] R7RS Phase R3: 局所マクロ（let-syntax / letrec-syntax）および動的 define-record-type の展開接続 (ID: 1036)

## 1. 概要 / Summary

R7RS-small 923 件テストにおいて、`4.3 Macros`（17 件全滅：`0/17`）および `5 Program structure`（5 件の `define-record-type` 起因エラー）が動的評価経路で未展開のまま残っている。

本 Issue では、`let-syntax` / `letrec-syntax` / 局所 `syntax-rules` の衛生マクロ展開、および動的評価時の `define-record-type` 展開を共通フロントエンド Pass 020・[072_r7rs_frontend_ssot.scm](../../ulisp/frontend/072_r7rs_frontend_ssot.scm)・[eval.scm](../../ulisp/lib/eval.scm) の間で完全に直結し、[run_r7rs_jit_cng.py](../../ulisp/tests/run_r7rs_jit_cng.py) における該当セクションの実測検証を有効化する（目標：+20〜22 PASS → `~93%`）。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-43: ULisp 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [Issue #1025: 共通 R7RS フロントエンドの環境引数化と AOT / CNG フロントエンド 100% SSOT 化](closed/1025-unify-r7rs-frontend-with-explicit-env-for-aot-cng-ssot.md)
  - [Issue #1034: R7RS Phase R1: 既存 stdlib 手続きの eval / eval-core-anf 環境バインディング一括補完＆省略可能引数対応](1034-export-r7rs-stdlib-bindings-and-optional-args-to-eval-core-anf.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [020_macro_expander.scm](../../ulisp/frontend/020_macro_expander.scm)
- [ ] [072_r7rs_frontend_ssot.scm](../../ulisp/frontend/072_r7rs_frontend_ssot.scm)
- [ ] [eval.scm](../../ulisp/lib/eval.scm)
- [ ] [run_r7rs_jit_cng.py](../../ulisp/tests/run_r7rs_jit_cng.py)
- [ ] [ref_r7rs_compliance.md](../../ulisp/docs/ref_r7rs_compliance.md)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1036-r7rs-phase-r3-local-macros-and-records`

<!-- polish-issue フェーズで詳細化 -->

---

## 5. 完了条件 / Success Criteria (DoD)

<!-- polish-issue フェーズで詳細化 -->
- [ ] `4.3 Macros`（`let-syntax` / `letrec-syntax` / 衛生捕捉回避）および `5 Program structure`（`define-record-type`）の R7RS テストが PASS すること
- [ ] `make -C ulisp check_scheme_no_diff` および `test_fast` が PASS すること
