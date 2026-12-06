---
ID: 1032
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] ULisp CNG モードの R7RS 適合率向上（610/923 → 730+/923） (ID: 1032)

## 1. 概要 / Summary

R7RS-small 923 件互換性テストにおいて、`bin/ulisp-jit`（`eval-core-anf`）は `697/923 (75.5%)` を達成している一方、速度最強の `bin/ulisp-cng`（`--mode=cng`）は `610/923 (66.1%)` に留まっている（両者の和集合は `732/923 = 79.3%`）。主な失敗原因は `define-syntax` / `define-record-type` / `guard` / `parameterize` / `define-values` 等に伴う `Unbound Variable` 等である。

本 Issue では、`stdlib_macros` の CNG セッション統合および未対応構文・コンパイル時エラー発生時の `eval-core-anf` への安全な透過フォールバック（または共通展開）を導入し、CNG の高速性を維持したまま R7RS 適合率を 3 系統最高水準（`730+/923`）へ引き上げる。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-43: ULisp 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [Issue #1024: bin/ulisp-cng・bin/ulisp-jit の ulisp_stdlib リンク・AOT パス整合・R7RS 適合率大幅向上](closed/1024-align-ulisp-cng-jit-with-aot-stdlib-and-r7rs-conformance.md)
  - [Issue #1028: 統合ネイティブ実行系（ulisp-jit ⇄ ulisp-cng 統合）および JIT 着脱オプション実装](closed/1028-unify-ulisp-jit-and-cng-with-toggleable-jit-option.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [jit.scm](../../ulisp/driver/jit.scm)
- [ ] [compile_and_go.scm](../../ulisp/driver/compile_and_go.scm)
- [ ] [072_r7rs_frontend_ssot.scm](../../ulisp/frontend/072_r7rs_frontend_ssot.scm)
- [ ] [run_r7rs_jit_cng.py](../../ulisp/tests/run_r7rs_jit_cng.py)
- [ ] [ref_r7rs_compliance.md](../../ulisp/docs/ref_r7rs_compliance.md)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1032-raise-ulisp-cng-r7rs-conformance`

<!-- polish-issue フェーズで詳細化 -->

---

## 5. 完了条件 / Success Criteria (DoD)

<!-- polish-issue フェーズで詳細化 -->
- [ ] `bin/ulisp-cng`（`ulisp-jit --mode=cng`）の R7RS 923 件適合率が `730/923` 以上へ向上し、計算ベンチマーク性能に退行がないこと
- [ ] `test_compile_and_go_interp` および `test_fast` がすべて PASS すること
