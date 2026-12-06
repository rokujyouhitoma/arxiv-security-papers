---
ID: 1037
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] R7RS Phase R4: 数値塔述語・例外ハンドラ／型述語・delay/force・循環 list? のエッジケース修正 (ID: 1037)

## 1. 概要 / Summary

R7RS-small 923 件テストにおいて、個別仕様の細部（エッジケース）による非 PASS が以下 5 領域に残存している：

- **`6.2 Numbers`（20 件）**: 虚部ゼロ複素数の `(real? -2.5+0i)` → `#t`、大浮動小数点の `(rational? 9007199254740991.0)` → `#t` 等
- **`6.11 Exceptions`（8 件）**: `with-exception-handler` の非大域脱出／復帰規則および `file-error?` / `read-error?` エラー型述語
- **`4.2 Derived`（8 件うち 4 件 TIMEOUT）**: `delay` / `force` / `delay-force` のプロミス遅延評価タイムアウト解消、および `let*-values` 多値束縛
- **`6.4 Lists`（1 件 TIMEOUT）**: 循環リスト `(set-cdr! x x)` に対する `list?` の循環検出（Floyd の兎と亀アルゴリズム）
- **`6.14 System`（2 件 FAIL）**: `current-second` の inexact 返却および `file-error?` 連動

本 Issue では上記エッジケースを一括修正し、R7RS-small 923 件の適合率を **`~96%`**（`~890/923`）水準へ引き上げる。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-43: ULisp 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [Issue #1028: 統合ネイティブ実行系（ulisp-jit ⇄ ulisp-cng 統合）および JIT 着脱オプション実装](closed/1028-unify-ulisp-jit-and-cng-with-toggleable-jit-option.md)
  - [Issue #1034: R7RS Phase R1: 既存 stdlib 手続きの eval / eval-core-anf 環境バインディング一括補完＆省略可能引数対応](1034-export-r7rs-stdlib-bindings-and-optional-args-to-eval-core-anf.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [math.scm](../../ulisp/lib/math.scm)
- [ ] [exception.scm](../../ulisp/lib/exception.scm)
- [ ] [promise.scm](../../ulisp/lib/promise.scm)
- [ ] [list.scm](../../ulisp/lib/list.scm)
- [ ] [posix.scm](../../ulisp/lib/posix.scm)
- [ ] [eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm)
- [ ] [ref_r7rs_compliance.md](../../ulisp/docs/ref_r7rs_compliance.md)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1037-r7rs-phase-r4-numbers-exceptions-promises`

<!-- polish-issue フェーズで詳細化 -->

---

## 5. 完了条件 / Success Criteria (DoD)

<!-- polish-issue フェーズで詳細化 -->
- [ ] `6.2 Numbers`・`6.11 Exceptions`・`4.2 Derived` (`delay`/`force`/`let*-values`)・循環 `list?`・`current-second` の該当 R7RS テストが PASS すること
- [ ] `make -C ulisp check_scheme_no_diff` および `test_fast` が PASS すること
