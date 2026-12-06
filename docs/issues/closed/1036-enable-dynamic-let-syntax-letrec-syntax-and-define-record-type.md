# Issue #1036: R7RS Phase R3: 局所マクロ（`let-syntax` / `letrec-syntax`）および動的 `define-record-type` の展開接続

**ステータス**: Closed (Done)
**完了日**: 2026-12-06
**優先度**: High
**コンポーネント**: Dynamic Evaluator (`eval.scm`) / Eval Backend (`eval_in_language.scm`, `jit.scm`) / Bytecode VM (`bytecode_compiler.scm`, `vm_main.scm`)
**設計ドキュメント**: [DSN-33-43: Futamura Projection Scheme Interpreter Architecture](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
**関連 Issue**: [Issue #1025](./1025-unify-r7rs-frontend-with-explicit-env-for-aot-cng-ssot.md), [Issue #1034](./1034-export-r7rs-stdlib-bindings-and-optional-args-to-eval-core-anf.md), [Issue #1035](./1035-enhance-r7rs-reader-datum-labels-and-unicode-char-string-folding.md)
**Target Branch**: `feat/1036-r7rs-phase-r3-local-macros-and-records`

---

## 1. 背景と目的

[Issue #1034](./1034-export-r7rs-stdlib-bindings-and-optional-args-to-eval-core-anf.md) および [Issue #1035](./1035-enhance-r7rs-reader-datum-labels-and-unicode-char-string-folding.md) の完了により、R7RS 準拠率は `bin/ulisp-jit` および `ulisp-jit --no-jit` で `848/923 (91.9%)`、`bin/ulisp-vm` で `847/923 (91.8%)` まで到達していたが、動的評価・JIT 経路における **局所マクロ（`let-syntax` / `letrec-syntax`）** および **動的 `define-record-type`** が未接続であり、`4.3 Macros` は `0/17` に留まっていた。

本 Issue では、R7RS Phase R3 として `eval.scm` に衛生的 `let-syntax` / `letrec-syntax`、完全 R7RS `syntax-rules`、ローカル内部定義フレーム `%eval-body`、および CWE-843 非重複 RTD 動的 `define-record-type` を実装し、JIT / `--no-jit` / VM / テストハーネスまで一貫接続することで、**`4.3 Macros` `17/17 (100%)`・`5 Program structure` `15/15 (100%)`**、および **`bin/ulisp-jit` / `--no-jit` `870/923 (94.3%)`・`bin/ulisp-vm` `880/923 (95.3%)`・`bin/ulisp-cng` `842/923 (91.2%)`** を達成した。

---

## 2. トレーサビリティ

- 設計仕様: [DSN-33-43: Futamura Projection Scheme Interpreter Architecture](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
- 前提 Issue: [Issue #1025](./1025-unify-r7rs-frontend-with-explicit-env-for-aot-cng-ssot.md), [Issue #1034](./1034-export-r7rs-stdlib-bindings-and-optional-args-to-eval-core-anf.md), [Issue #1035](./1035-enhance-r7rs-reader-datum-labels-and-unicode-char-string-folding.md)
- 対象ファイル:
  - [eval.scm](../../../ulisp/lib/eval.scm)
  - [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm)
  - [jit.scm](../../../ulisp/driver/jit.scm)
  - [bytecode_compiler.scm](../../../ulisp/vm/bytecode_compiler.scm)
  - [vm_main.scm](../../../ulisp/driver/vm_main.scm)
  - [run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py)
  - [test_r7rs_phase_r3_macros_records.scm](../../../ulisp/tests/test_r7rs_phase_r3_macros_records.scm)
  - [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md)

---

## 3. スコープと対象ファイル

### 3.1 コア変更対象
- [x] **[eval.scm](../../../ulisp/lib/eval.scm)**:
  - `%eval-with-macro-depth`（最大展開深度 `256`、`guard` 復元付き）による CWE-674 / CWE-400 マクロボム防御。
  - 完全 R7RS §4.3.2 `%eval-compile-syntax-rules`（カスタム省略記号、`literals` 内 `_` 優先、省略記号後方パターン＋ドット対バックトラック照合、エスケープ省略記号 `(... ...)` / `(... tmpl)`、テンプレート導入束縛子の α リネーム、自由変数の `%eval-hyg-cell` / `%eval-hyg-macro-ref` 捕捉、自由コアキーワードの `%hyg-*` 保護、`cond`/`case` の局所 `else`/`=>` シャドウイング対応）。
  - `let-syntax`（不変 `lex-env` 拡張）・`letrec-syntax`（局所セル相互再帰拡張）・`%eval-body`（`(eq? p lex-env)` 境界付きローカル内部 `define`/`define-values`/`define-syntax`/`define-record-type` フレーム）による CWE-284 / CWE-706 衛生的スコープ隔離。
  - 動的 `define-record-type`（`%eval-make-record-bindings`：一意 RTD トークン `(cons '%ulisp-record-rtd type-name)` と述語・アクセサ・ミューテータでの厳密型照合、CWE-843 対策）。
- [x] **[eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm)** / **[jit.scm](../../../ulisp/driver/jit.scm)**:
  - `%case-a-expr-has-dynamic-macro?` / `%ssot-uses-dynamic-macro-or-record?` により、`let-syntax`/`letrec-syntax`/`syntax-rules`/`define-record-type` および `=>`/`else` シャドウイング式を `%eval-core` へ透過ルーティングし、`bin/ulisp-jit` / `--no-jit` / `--mode=tiered` で完全な衛生マクロ意味論を保証。
- [x] **[bytecode_compiler.scm](../../../ulisp/vm/bytecode_compiler.scm)** / **[vm_main.scm](../../../ulisp/driver/vm_main.scm)**:
  - `%vm-desugar-record-type` を実行時一意 RTD トークン＋アクセサ/ミューテータ型照合（CWE-843）へ強化し、`%eval-with-macro-depth` でVM側マクロ展開も深度制限。`%vm-eval-forms-incremental` で動的マクロ・フォールバック式を共有 `glob-env` の `eval` へ委譲。
- [x] **[run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py)** & **[test_r7rs_phase_r3_macros_records.scm](../../../ulisp/tests/test_r7rs_phase_r3_macros_records.scm)**:
  - `prepare_jobs` の `define-syntax` / `define-record-type` / `syntax-rules` スキップを解除し、マクロボム・衛生隔離・非重複 RTD 型安全テストスイートを追加。
- [x] **[ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md)**:
  - R7RS Phase R3 完了後の `4.3 Macros`、`5 Program structure` および 4 系統最新実測スコアを更新。

### 3.2 スコープ外
- 末尾呼び出し最適化や `--no-jit` 長時間ループ対策（[Issue #1033](./1033-eliminate-no-jit-eval-core-anf-loop-timeout-and-add-tco-reuse.md) で完了済み）。
- `syntax-case` や低水準非衛生マクロシステムの新規追加（R7RS-small 範囲外の SRFI）。

---

## 4. セキュリティ・脅威分析

| CWE / 脅威 | リスク内容 | 緩和策 (Mitigation) |
| :--- | :--- | :--- |
| **CWE-674 / CWE-400** (Macro Bomb / Infinite Expansion) | 再帰的な `let-syntax` / `letrec-syntax` / `define-syntax` が無限展開に陥りメモリ・CPU を枯渇させるリスク | `%eval-with-macro-depth` でマクロ展開と再帰評価全体を最大深度 `256` で囲み、上限超過時は `macro-expansion-limit` エラーで安全停止する（`guard` 捕捉可能）。 |
| **CWE-284 / CWE-706** (Hygienic Scope Pollution / Environment Mutation) | `let-syntax` の一時マクロ登録・内部 `define` が外側のグローバルマクロ表や親スコープを破壊的変更するリスク | マクロ環境の拡張を不変フレーム積上げで実装し、`%eval-body` 内の `insert-local!` も `(eq? p lex-env)` で現在ボディ境界に厳密限定した。 |
| **CWE-843** (Type Confusion in Record Operations) | `define-record-type` が通常のベクタや偽造タグ付きベクタをレコードと誤認するリスク | 実行時一意 RTD トークン `(cons '%ulisp-record-rtd type-name)`（`eval.scm` ＆ `bytecode_compiler.scm` 双方）を付与し、述語・アクセサ・ミューテータ全操作で `eq?` 一致検証＋エラー送出を行う。 |

---

## 5. 完了定義 (Definition of Done / DoD)

- [x] R7RS 準拠テストの `4.3 Macros` セクションで `15/17` 以上を達成する（`bin/ulisp-jit`: **`17/17`**、`ulisp-jit --no-jit`: **`17/17`**、`bin/ulisp-vm`: **`17/17`**）。
- [x] R7RS 準拠テストの `5 Program structure` セクションで `15/15` を達成する（`bin/ulisp-jit`: **`15/15`**、`ulisp-jit --no-jit`: **`15/15`**、`bin/ulisp-vm`: **`15/15`**、`bin/ulisp-cng`: **`15/15`**）。
- [x] `python3 ulisp/tests/run_r7rs_jit_cng.py --include-no-jit --include-vm` で `bin/ulisp-jit` および `ulisp-jit --no-jit` が **`870/923`**（`>= 868/923`、`923/923` 完全一致）、`bin/ulisp-vm` が **`880/923`**（`>= 865/923`）、`bin/ulisp-cng` が **`842/923`** を達成する。
- [x] マクロ展開の無限再帰（macro bomb）が展開深度リミットで安全停止する単体テスト（[test_r7rs_phase_r3_macros_records.scm](../../../ulisp/tests/test_r7rs_phase_r3_macros_records.scm)）が 3 系統すべてで `PHASE-R3-SECURITY-PASS` となる。
- [x] レコード述語・アクセサが他型（偽造 `vector` や同名再定義 RTD インスタンス）を拒否する型安全テストが 3 系統すべてで PASS する。
- [x] 全品質ゲートが PASS する（`make -C ulisp lint_sexpr test_bytecode_vm check_scheme_no_diff test_fast`）。
- [x] [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) を最新スコアで更新し、絶対パス 0 件であることを確認する。
