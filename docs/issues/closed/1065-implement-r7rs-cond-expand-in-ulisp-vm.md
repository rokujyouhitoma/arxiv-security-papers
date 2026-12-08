---
ID: 1065
種別: Feature
優先度: Medium
ステータス: Closed
---

# [FEAT/ENH] bin/ulisp-vm における R7RS §4.2.1 cond-expand 構文サポート ＆ 全インタプリタ共通回帰テスト追加 (ID: 1065)

## 1. 概要 / Summary

先行 [Issue #1063](1063-improve-ulisp-jit-interpreter-r7rs-conformance.md) および [Issue #1064](1064-improve-ulisp-aot-compiler-r7rs-conformance.md) により、Chibi-Scheme 由来の [r7rs_tests.scm](../../../ilisp/tests/r7rs_tests.scm)（923 テストケース）において全インタプリタ 4 モードおよび純粋 AOT 実行で **923/923 PASS (100.00%)** を達成した。

しかし、R7RS-small §4.2.1 の標準構文である `cond-expand` については [r7rs_tests.scm](../../../ilisp/tests/r7rs_tests.scm) にテストケースが 0 件しか含まれていなかったため、実コード診断の結果、以下のギャップが確認された：

1. **ビルド構造と現状動作**:
   - AOT コンパイラ側（[010_library.scm](../../../ulisp/frontend/010_library.scm) / [020_macro_expander.scm](../../../ulisp/frontend/020_macro_expander.scm) / [027_desugar_conditionals.scm](../../../ulisp/frontend/027_desugar_conditionals.scm)）および CNG/JIT トップレベル経路（[eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) → `macro-expand-all`）では `cond-expand` が展開される。
   - 一方、バイトコード VM バイナリ `bin/ulisp-vm` は [Makefile](../../../ulisp/Makefile) にて [eval.scm](../../../ulisp/lib/eval.scm) + [bytecode_compiler.scm](../../../ulisp/vm/bytecode_compiler.scm) を結合してビルドされており（`compiler_passes.scm` を含まない）、[eval.scm](../../../ulisp/lib/eval.scm) 側は `(cons 'cond-expand 'core-syntax)` と `(features)`（実装は [posix.scm](../../../ulisp/lib/posix.scm)）のみを登録しているものの、`%eval-core` に `cond-expand` 節が存在しない。同様に [bytecode_compiler.scm](../../../ulisp/vm/bytecode_compiler.scm) の `%vm-compile-expr` にも `cond-expand` 節が存在しない。
2. **観測された失敗**:
   - `bin/ulisp-vm -q -e "(cond-expand (ulisp 'yes) (else 'no))"` → `*** ERROR: ulisp-vm: unbound variable (Irritants: ulisp)`
   - `bin/ulisp-vm -q -e "(eval '(cond-expand (nonexistent 'bad) (else 'ok)) (interaction-environment))"` → `*** ERROR: eval: unbound variable`

本 Issue では、[eval.scm](../../../ulisp/lib/eval.scm) と [bytecode_compiler.scm](../../../ulisp/vm/bytecode_compiler.scm) に R7RS §4.2.1 準拠の `cond-expand` 展開器（共有ヘルパー）を実装し、`bin/ulisp-vm` および `eval` 上でも `bin/ulisp-jit` / `bin/ulisp-cng` / AOT コンパイラと完全に一致する動作を実現する。

---

## 2. セキュリティ要件・エッジケース対策 / Security Requirements & Guards

- **THREAT-1065-1 (CWE-400 再帰深度上限超過 / DoS)**:
  - **脅威**: 深くネストした機能要求式 `(and (or (not ...)))` によりコンパイル時／`eval` 時にスタックオーバーフローを起こすリスク。
  - **緩和策**: 機能要求判定ヘルパー `%eval-cond-expand-req?` に最大再帰深度ガード（例: `depth > 64` で即座に明示エラー送出）を設ける。
- **THREAT-1065-2 (不正構文のフェイルクローズ / Fail-Closed Clause Validation)**:
  - **脅威**: `(library)` の引数不足、`and`/`or`/`not` の不正構造（例: `(not a b)`, 非ペア要素）、未一致 `cond-expand` 節の通過による誤動作や無言の不正値返却。
  - **緩和策**: 各節が `pair?` であること、`(not <req>)` が厳密に 1 引数であること、`(library <name>)` が有効なライブラリ名ペアであることを検査し、どの節も一致しない場合は `(error "cond-expand: no matching clause" ...)` でフェイルクローズさせる。

---

## 3. トレーサビリティ / Traceability

- 関連資料:
  - [1063-improve-ulisp-jit-interpreter-r7rs-conformance.md](1063-improve-ulisp-jit-interpreter-r7rs-conformance.md)
  - [1064-improve-ulisp-aot-compiler-r7rs-conformance.md](1064-improve-ulisp-aot-compiler-r7rs-conformance.md)
  - [658-expand-r7rs-cond-expand-feature-identifiers.md](658-expand-r7rs-cond-expand-feature-identifiers.md)
  - [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md)

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [eval.scm](../../../ulisp/lib/eval.scm)（`%eval-cond-expand-req?`, `%eval-expand-cond-expand` 実装、`%eval-core` / `%eval-body` / `*eval-hyg-keyword-map*` 配線）
- [x] [bytecode_compiler.scm](../../../ulisp/vm/bytecode_compiler.scm)（`%vm-compile-expr` / `%vm-normalize-body` への `cond-expand` 展開＆スプライシング追加）
- [x] [posix.scm](../../../ulisp/lib/posix.scm)（`(features)` 機能識別子一覧の整合参照）
- [x] [010_library.scm](../../../ulisp/frontend/010_library.scm)（AOT 側 `expand-cond-expand` / `(library ...)` 仕様との挙動一致確認）
- [x] [test_bytecode_vm.scm](../../../ulisp/tests/test_bytecode_vm.scm)（VM 単体テストへの `cond-expand` 検証追加）
- [x] [test_r7rs_conformance_regressions.scm](../../../ulisp/tests/test_r7rs_conformance_regressions.scm)（全 4 モード共通 `cond-expand` 回帰テスト追加）
- [x] [test_r7rs_aot_regressions.scm](../../../ulisp/tests/test_r7rs_aot_regressions.scm)（純粋 AOT 回帰テストへの `cond-expand` 検証追加）
- [x] [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md)（`cond-expand` 実装参照・Issue #1065 リンク追記）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1065-implement-r7rs-cond-expand-in-ulisp-vm`

1. **[eval.scm](../../../ulisp/lib/eval.scm) への共通 `cond-expand` 展開器実装**:
   - `%eval-cond-expand-req? req depth`:
     - `depth > 64` で CWE-400 深度超過エラーを送出。
     - `'else`: `#t`（最上位節の最後に許容；部分式内部では不正扱いまたは仕様準拠）。
     - symbol `sym`: `(memq sym (features))` が真なら `#t`。
     - `(and req ...)`: すべてが `#t` なら `#t`（`(and)` は `#t`）。
     - `(or req ...)`: いずれかが `#t` なら `#t`（`(or)` は `#f`）。
     - `(not req)`: 引数 1 つを検証し `(not (%eval-cond-expand-req? req (+ depth 1)))`。
     - `(library <lib-name>)`: 引数 1 つを検証し、`guard` 付きで `%lookup-library-exports` を呼び出して登録済みライブラリなら `#t`、存在しなければ `#f`。
   - `%eval-expand-cond-expand clauses`:
     - 先頭から一致する節を探し、一致した節の `<body-expr> ...` リストを返す（一致なし・不正節はエラー）。
   - `%eval-core` および `%eval-body`:
     - `%eval-core` に `((eq? head 'cond-expand) ...)` を追加（0 式なら未規定値、1 式ならその式を評価、複数式なら `%eval-body` で評価）。
     - `%eval-body` 内で `(cond-expand ...)` が出現した場合は展開結果リスト（内部 `define` / `define-syntax` 含む）をフラットにスプライシングしてから処理し、ローカル `cond-expand` 内の `(define ...)` を有効化する。
   - `*eval-hyg-keyword-map*` に `(cond-expand . %hyg-cond-expand)`（および `%eval-core` の衛生シンボル解決）が整合していることを確認。
2. **[bytecode_compiler.scm](../../../ulisp/vm/bytecode_compiler.scm) への VM コンパイラ統合**:
   - `%vm-compile-expr` に `((eq? head 'cond-expand) ...)` を追加：
     - `forms = (%eval-expand-cond-expand (cdr expr))` を取得。
     - `forms` が空なら `(%vm-emit-const! cs (if #f #f))`、1 要素なら `%vm-compile-expr`、複数要素なら `%vm-compile-seq`（または `(begin ,@forms)` 経由）でコンパイルする。
   - `%vm-compile-seq`（またはローカル本体の内部定義スプライシング経路）で `(cond-expand ...)` を展開結果リストへフラット展開し、`(cond-expand (ulisp (define x 10) x))` のように複数式・トップレベル/内部 `define` を含むケースにも対応する。
3. **回帰テストの追加**:
   - [test_bytecode_vm.scm](../../../ulisp/tests/test_bytecode_vm.scm)、[test_r7rs_conformance_regressions.scm](../../../ulisp/tests/test_r7rs_conformance_regressions.scm)、および [test_r7rs_aot_regressions.scm](../../../ulisp/tests/test_r7rs_aot_regressions.scm) に以下を追加：
     - 基本識別子（`r7rs`, `ulisp`, `exact-closed`, `little-endian`）と `else` フォールバック
     - 複合論理式 `(and r7rs (not no-such-feature) (or nope ulisp))`
     - `(library (scheme base))` / `(library (no such lib))`
     - ネストした `cond-expand` および複数式（`(define ...)` を含む）ボディ
     - `(eval '(cond-expand ...) (interaction-environment))` 経由の実行一致
     - 純粋 AOT（`test_r7rs_aot_regressions.scm` または `--pure-aot`）との差分ゼロ確認
4. **ビルド・全ゲート検証**:
   - `make -C ulisp bin/ulisp-vm bin/ulisp-jit bin/ulisp-cng`
   - `make -C ulisp verify_zero_gauche lint_sexpr test_all_passes test_vm test_r7rs_jit_cng test_r7rs_aot`

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `bin/ulisp-vm`（直接実行および `eval` 経由の双方）で R7RS §4.2.1 `cond-expand`（機能識別子・`and` / `or` / `not` / `library` / `else`・ネスト・複数式／`define` スプライシング）が動作し、`bin/ulisp-jit` / `ulisp-jit --no-jit` / `bin/ulisp-cng` / `bin/ulisp-cng --pure-aot` と結果が完全一致すること
- [x] CWE-400 深度制限（> 64）および不正節のフェイルクローズ（エラー送出）がユニットテストで検証されていること
- [x] `make -C ulisp verify_zero_gauche lint_sexpr test_all_passes test_bytecode_vm test_r7rs_jit_cng test_r7rs_aot` がエラー 0 件で PASS すること
- [x] ドキュメント内の絶対パスリンクが 0 件・相対リンク切れが 0 件であること

---

## 7. 完了・検証記録 / Completion & Verification Record (2026-12-09)

- **トップレベル `eval` 複数 `define` スコープ修正**:
  - `%eval-core`（[eval.scm](../../../ulisp/lib/eval.scm)）の `cond-expand` 節を `%eval-body` 経由から `%eval-sequence` 経由へ統一し、`eval` によるトップレベル複数 `(define ...)` が一時的な `body-env` へ閉じ込められず `dyn-env` に束縛されるように修正（ローカル本体内の内部定義スプライシングは引き続き `%eval-body` で処理）。
- **追加検証・回帰テスト**:
  - [test_bytecode_vm.scm](../../../ulisp/tests/test_bytecode_vm.scm): 基本識別子・`else`・`and`/`or`/`not`/`library`・ネスト内部 `define`・トップレベル複数 `define`（直接および `eval` 経由）・CWE-400 再帰深度制限 (`> 64`)・不正節 (`else` 途中配置 / `(not ...)` 引数数不正 / `(library)` 不正 / 未一致) のフェイルクローズを全 PASS。
  - [test_r7rs_conformance_regressions.scm](../../../ulisp/tests/test_r7rs_conformance_regressions.scm) および [test_r7rs_aot_regressions.scm](../../../ulisp/tests/test_r7rs_aot_regressions.scm): 全 4 インタプリタモード（`bin/ulisp-jit`, `ulisp-jit --no-jit`, `bin/ulisp-cng`, `bin/ulisp-vm`）および `bin/ulisp-cng --pure-aot` で一致 PASS。
- **ゲート検証結果 (2026-12-09)**:
  - `make -C ulisp verify_zero_gauche lint_sexpr`: PASS (386 files balanced)
  - `make -C ulisp test_all_passes`: 1035/1035 PASS (0 Failed)
  - `make -C ulisp test_bytecode_vm`: Verifier 10/10 PASS / `bin/ulisp-vm` PASS / Fuel limit PASS
  - `make -C ulisp test_r7rs_jit_cng`: 923/923 PASS across all 4 engines (`bin/ulisp-jit`, `bin/ulisp-cng`, `ulisp-jit --no-jit`, `bin/ulisp-vm`) + Issue #1063/#1065 regression suite PASS
  - `make -C ulisp test_r7rs_aot`: 923/923 PASS (`cng --pure-aot`) + Issue #1064/#1065 pure-AOT regression suite PASS
  - `make py_compile`: PASS
