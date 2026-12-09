---
ID: 1067
種別: Feature
優先度: Medium
ステータス: Closed
---

# [FEAT/ENH] R7RS-small 標準 (read + eval) による define-macro 前処理ローダ実装 ＆ ULisp インタプリタ群ブートストラップ対応 (ID: 1067)

## 1. 概要 / Summary

現在 [compiler.scm](../../../ulisp/compiler.scm) 内部では、計 **19 個の `define-macro` 定義**（呼び出し合計 **208 箇所**）が使用されている：
1. [helpers.scm](../../../ulisp/compiler/helpers.scm)（`compiler.scm:394`）: `define-record-type`（10 箇所）
2. [nanopass.scm](../../../ulisp/compiler/nanopass.scm)（`compiler.scm:11040`〜`11104` の 17 個、計 197 箇所）: `define-picopass` (92), `define-pass` (23), `define-language` (21), `fuse-rules` (19), `define-attopass` (18), `fuse-window-rules` (14), `define-attopass-suite` (5), `define-femtopass` (3), `fuse-tree-rules` (2) ※ `trace-define-pass`, `define-parser`, `define-unparser`, `define-pipeline`, `in-context`, `nanopass-template`, `picopass-seq*`, `picopass-choice*` の 8 個は 0 箇所
3. [value_repr.scm](../../../ulisp/compiler/value_repr.scm)（`compiler.scm:30607`）: `define-value-repr`（1 箇所）

`define-macro` は R7RS-small 仕様外の非衛生・手続き的マクロ拡張であるため、R7RS-small 準拠の ULisp インタプリタ群（`bin/ulisp-vm`, `bin/ulisp-jit`, `bin/ulisp-cng`）へそのまま [compiler.scm](../../../ulisp/compiler.scm) を渡すと `unbound variable: define-macro` で失敗する。また、ファイル一括読み込み・コンパイル型の処理系や AOT セルフホスティング（`ulisp-boot`）との分離・汚染防止のため、前処理ローダを `compiler.scm` 内部に埋め込むのではなく、外部の純粋 R7RS-small ツールとして分離する設計とする。

R7RS-small 標準ライブラリである `(scheme read)` と `(scheme eval)`（`eval`, `interaction-environment`）のみを組み合わせれば、処理系本体へ非標準構文を一切追加せずにポータブルな `define-macro` 前処理ローダ（展開器）を実装できる。

本 Issue では、R7RS-small 標準準拠の前処理ローダ（[r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm)）と単体／クロスエンジン回帰テスト（[test_r7rs_define_macro_loader.scm](../../../ulisp/tests/test_r7rs_define_macro_loader.scm)）を実装し、4 モードすべてで `define-macro` を用いたプログラム・コンパイラ構文展開を実行可能にする。なお、ローダ側の `ULISP_LOADER_COMPAT=1`（`sys-*` 互換シム注入）は [Issue #1069](../1069-add-sys-primitive-compat-shim-for-r7rs-bootstrap.md)、`(command-line)` 引数シフト整合は [Issue #1070](../1070-align-command-line-args-for-loader-based-bootstrap.md)、その他リソース上限・stdout/exit・`bootstrap.sh` 配線は [Issue #1068](../1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md)・[Issue #1071](../1071-ensure-clean-stdout-and-exit-in-ulisp-interpreters.md)・[Issue #1072](../1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md) と連携して進める。

---

## 2. セキュリティ要件・エッジケース対策 / Security Requirements & Guards

- **THREAT-1067-1 (CWE-674 / CWE-400 無限マクロ再帰による DoS)**:
  - **脅威**: 自己再帰・相互再帰する `(define-macro ...)` により展開器が無限ループ／スタックオーバーフローするリスク。
  - **緩和策**: 最大展開深度ガード `*dm-max-expansion-depth* = 256` を設け、超過時は明示エラーで即座に中断する（フェイルクローズ）。
- **THREAT-1067-2 (CWE-20 不正入力／ファイル読み込み失敗時のフェイルクローズ)**:
  - **脅威**: 対象ファイル未指定・存在しないファイルパス・不正形式 `(define-macro)` に対して無言継続や不完全展開を起こすリスク。
  - **緩和策**: 入力ファイル解決・`open-input-file`・`(define-macro ...)` 構文検証に失敗した場合は明確な診断メッセージ付きでエラー終了する。
- **THREAT-1067-3 (コードウォーカーの意味論逸脱・意図しない誤展開)**:
  - **脅威**: `'foo` (`quote`)、`case` のデータム部、`cond-expand` の機能要求部 (`<feature-req>`)、`define-values` の束縛変数リスト部 (`<formals>`)、`syntax-rules` / `define-syntax` / `define-macro` 定義部、非深さ 0 の `quasiquote`、または局所変数でシャドーイングされたシンボルをマクロ呼び出しとして誤展開するリスク。
  - **緩和策**:
    - `quote` / `syntax-rules` / `define-syntax` / `define-macro` / `case` データムリスト / `cond-expand` 各節の `<feature-req>` 先頭部 / `define-values` の `<formals>` 部 / 非深さ 0 の `quasiquote` を展開対象から保護する。
    - `lambda`・`case-lambda`・`let`・named-`let`・`let*`・`letrec`・`letrec*`・`let-values`・`let*-values`・`do`・`define`・`guard`・`let-syntax`・`letrec-syntax` の束縛変数／局所構文名を `lex-bound` に追加してシャドーイングを厳密に追跡する。
- **THREAT-1067-4 (ダンプモード出力のスタンドアロン完全性)**:
  - **脅威**: `ULISP_LOADER_DUMP=1` で出力した展開済み S 式に未展開のトップレベル `define-macro` や構文破壊が混入し、ローダ無し実行時に失敗するリスク。
  - **緩和策**: トップレベル `define-macro` をダンプ出力から除外し、`bin/ulisp-vm` へダンプ結果（`build/dm_loader_dump.scm`）を直接渡してローダ無しでラウンドトリップ実行（`PASS`）することを自動検証する。

---

## 3. トレーサビリティ / Traceability

- 関連資料:
  - [1065-implement-r7rs-cond-expand-in-ulisp-vm.md](1065-implement-r7rs-cond-expand-in-ulisp-vm.md)（前提・完了済み Issue: `bin/ulisp-vm` 側の `cond-expand` サポート）
  - [1066-implement-r6rs-syntax-case-and-native-define-macro.md](../1066-implement-r6rs-syntax-case-and-native-define-macro.md)（将来構想: R6RS 準拠後のネイティブ化）
  - [1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md](../1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md) 〜 [1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md](../1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md)（`bootstrap` 統合タスク群）
  - [1063-improve-ulisp-jit-interpreter-r7rs-conformance.md](1063-improve-ulisp-jit-interpreter-r7rs-conformance.md)
  - [1064-improve-ulisp-aot-compiler-r7rs-conformance.md](1064-improve-ulisp-aot-compiler-r7rs-conformance.md)

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm)（R7RS-small 標準 `read` + `eval` ベースの `define-macro` 展開ローダ本体：`*dm-max-expansion-depth*`, `*dm-macro-table*`, `%dm-expand`, `%dm-expand-qq`, `%dm-install-macro-def!`, `%dm-process-forms`, `r7rs-dm-load-file`, `%dm-resolve-target`, `%dm-dump-mode?`）
- [x] [test_r7rs_define_macro_loader.scm](../../../ulisp/tests/test_r7rs_define_macro_loader.scm)（ローダ単体＆クロスエンジン検証スイート）
- [x] [Makefile](../../../ulisp/Makefile)（`test_r7rs_define_macro_loader` ターゲット整備および `.PHONY` 登録）
- [x] [compiler.scm](../../../ulisp/compiler.scm) / [helpers.scm](../../../ulisp/compiler/helpers.scm) / [nanopass.scm](../../../ulisp/compiler/nanopass.scm) / [value_repr.scm](../../../ulisp/compiler/value_repr.scm)（展開対象マクロ定義 19 個・208 箇所の監査参照）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1067-implement-r7rs-define-macro-loader-for-ulisp-bootstrap`

1. **[r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm) の実装およびエッジケース強化（純粋 R7RS-small 準拠）**:
   - **対象ファイル解決 (`%dm-resolve-target`, `r7rs-dm-load-file`)**:
     - 環境変数 `ULISP_LOADER_TARGET` が設定されていればそれを優先し、未設定時は `(command-line)` から `r7rs_define_macro_loader.scm` の次引数を取得する。未指定・空文字・ファイル不在時は明確なエラーを送出する。
   - **マクロ環境・登録 (`*dm-macro-table*`, `%dm-register-macro!`, `%dm-lookup-macro`, `%dm-install-macro-def!`)**:
     - `(define-macro (<name> . <formals>) <body> ...)` および `(define-macro <name> <expr>)` の両形式に対応し、`(eval (cons 'lambda (cons formals body)) env)`（または `(eval expr env)`）で作成した変換器手続きを登録する。
     - 補助手続き（マクロ展開器内で参照する `define` / `define-record-type` / ヘルパー関数）もトップレベル順に `eval` されるため、後続マクロ内から即座に呼び出し可能となる。
   - **コードウォーカー (`%dm-expand`, `%dm-expand-qq`, `%dm-expand-list`, `%dm-expand-bindings`)**:
     - `depth > *dm-max-expansion-depth*` (256) で CWE-400 エラー送出。
     - `quote` / `syntax-rules` / `define-syntax` / `define-macro`: テンプレート／パターン部を無変換で保護する。
     - `quasiquote`: `qq-depth = 0` の `unquote` / `unquote-splicing` 内部のみ展開し、ネスト深さ (> 0) は保護する。
     - `case`: キー式と各節ボディのみ展開し、データムリスト部は保護する。
     - `cond-expand`（追加強化）: 各節 `(<feature-req> <body> ...)` の `<feature-req>` 先頭部は機能要求構文として保護し、`<body> ...` のみを展開する。
     - `define-values`（追加強化）: `(define-values <formals> <expr>)` の `<formals>` 部は無変換で保護し、`<expr>` のみを展開する。
     - 局所束縛・シャドーイング追跡: 既存の `lambda` / `case-lambda` / `let` / named-`let` / `let*` / `letrec` / `letrec*` / `do` / `define` に加え、`let-values`・`let*-values`（束縛変数リストを `lex-bound` へ追加）、`guard`（例外変数 `var` を節判定側の `lex-bound` へ追加）、`let-syntax` / `letrec-syntax`（局所マクロ名を `lex-bound` へ追加して本体を展開）を追加強化する。
     - マクロ呼び出し: `(and (symbol? head) (not (memq head lex-bound)) (%dm-lookup-macro head))` が一致すれば `(apply (cdr entry) (cdr expr))` を評価し、結果を `(+ depth 1)` で再帰展開する。
   - **トップレベル逐次読み込み＆評価 (`%dm-process-forms`, `%dm-dump-mode?`)**:
     - `(read port)` で EOF まで 1 フォームずつ読み込み、`%dm-expand` 適用後に：
       - `(define-macro ...)` → 変換器を登録。
       - `(begin f1 f2 ...)` → 先頭へスプライシングして順次処理。
       - 通常フォーム → 実行モードでは `(eval exp env)` を評価。`ULISP_LOADER_DUMP=1` 時は `(write exp) (newline)` で展開済み S 式を出力（後続マクロ展開で参照される定義フォームは同時に `env` へも `eval` し、最後に `(exit 0)` で終了）。
   - ※ `ULISP_LOADER_COMPAT=1`（`%dm-install-compat-shims!`）の `sys-*` 互換シム機能は [Issue #1069](../1069-add-sys-primitive-compat-shim-for-r7rs-bootstrap.md) 側のスコープとして管理する。
2. **[test_r7rs_define_macro_loader.scm](../../../ulisp/tests/test_r7rs_define_macro_loader.scm) および [Makefile](../../../ulisp/Makefile) テスト強化**:
   - 検証項目（既存 + 追加エッジケース）:
     - 基本マクロ（`dm-when`, `dm-unless`）およびドット rest 引数・非短縮形式 `(define-macro name expr)`
     - 識別子合成（`string->symbol` + `string-append`）と複数定義生成 `(begin (define ...) ...)`
     - 展開器内部からの先行定義ヘルパー関数呼び出し、およびマクロ生成マクロ（`(define-macro ...)` を展開するトップレベル `begin`）
     - `quote` / `quasiquote` / `case` データム保護および `let` / `let*` / `lambda` 局所変数シャドーイング
     - **追加**: `cond-expand` 機能要求先頭部にマクロ名と同名シンボルが出現しても誤展開されない保護、ならびに `let-values` / `let*-values` / `guard` / `let-syntax` によるマクロ名シャドーイング保護
     - CWE-400 循環マクロ深度制限（`> 256`）および入力ファイル不在フェイルクローズ
   - [Makefile](../../../ulisp/Makefile) `test_r7rs_define_macro_loader` の `[2/5]` を強化し、`ULISP_LOADER_DUMP=1` で生成した `build/dm_loader_dump.scm` が空でなく `^(define-macro ` を含まないことに加え、`./bin/ulisp-vm -q build/dm_loader_dump.scm` のローダ無し直接実行で `PASS` を返す（ラウンドトリップ完全性）ことを検証する。
     - （※ 既存の `[5/5]` `test_r7rs_sys_compat_shim.scm` 検証は [Issue #1069](../1069-add-sys-primitive-compat-shim-for-r7rs-bootstrap.md) 連携枠として維持する。）
3. **ビルド・全ゲート検証**:
   - `make -C ulisp verify_zero_gauche lint_sexpr test_r7rs_define_macro_loader test_bytecode_vm test_r7rs_jit_cng test_r7rs_aot`
   - `make py_compile`

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] [r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm) が R7RS-small 標準（`open-input-file` / `read` / `eval` / `interaction-environment` / `get-environment-variable` / `command-line`）のみで実装されており、`bin/ulisp-vm`, `bin/ulisp-jit`, `ulisp-jit --no-jit`, `bin/ulisp-cng` の全 4 モードで同一に動作すること
- [x] `define-macro` による識別子合成、`begin` スプライシング、`(define-macro ...)` 動的定義、`quote`/`quasiquote`/`case`/`cond-expand` 機能要求保護、局所シャドーイング保護（`let-values`/`let*-values`/`guard`/`let-syntax`/`letrec-syntax` 含む）、および CWE-400 深度上限ガードが [test_r7rs_define_macro_loader.scm](../../../ulisp/tests/test_r7rs_define_macro_loader.scm) で検証されていること
- [x] `ULISP_LOADER_DUMP=1` で出力した展開済みコード（`build/dm_loader_dump.scm`）にトップレベル `define-macro` が残存せず、ローダ無しで `./bin/ulisp-vm -q build/dm_loader_dump.scm` が `PASS` すること
- [x] `make -C ulisp verify_zero_gauche lint_sexpr test_r7rs_define_macro_loader test_bytecode_vm test_r7rs_jit_cng test_r7rs_aot` および `make py_compile` がエラー 0 件で PASS すること
- [x] ドキュメント内の絶対パスリンクが 0 件・相対リンク切れが 0 件であること

---

## 7. 完了・検証記録 / Completion & Verification Record (2026-12-09)

- **コードウォーカー保護・シャドーイング強化** ([r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm)):
  - `%dm-expand` に `cond-expand`（各節 `<feature-req>` 保護）、`define-values`（`<formals>` 保護）、`let-values` / `let*-values`（束縛変数の `lex-bound` 追跡）、`guard`（例外変数の条件節内 `lex-bound` 追跡）、`let-syntax` / `letrec-syntax`（局所構文名によるシャドーイング追跡）を実装。
- **回帰テスト・ダンプ完全性ゲート** ([test_r7rs_define_macro_loader.scm](../../../ulisp/tests/test_r7rs_define_macro_loader.scm) / [Makefile](../../../ulisp/Makefile)):
  - 全 4 インタプリタモード（`bin/ulisp-vm`, `bin/ulisp-jit`, `ulisp-jit --no-jit`, `bin/ulisp-cng`）でのローダ経由実行 PASS。
  - `ULISP_LOADER_DUMP=1` 出力 `build/dm_loader_dump.scm` からトップレベル `define-macro` が除去され、ローダ無しで `./bin/ulisp-vm -q build/dm_loader_dump.scm` が `PASS` することを自動検証。
  - CWE-400 循環マクロ深度ガード (`> 256`) および入力ファイル不在時のフェイルクローズを PASS。
- **全ゲート検証結果 (2026-12-09)**:
  - `make -C ulisp verify_zero_gauche lint_sexpr`: PASS（386 ファイル括弧均衡）
  - `make -C ulisp test_r7rs_define_macro_loader`: `[1/5]`〜`[5/5]` 全 PASS
  - `make -C ulisp test_bytecode_vm`: Bytecode Verifier 10/10 PASS / `bin/ulisp-vm` PASS / Fuel limit PASS
  - `make -C ulisp test_r7rs_jit_cng`: 全 4 エンジン **923/923 PASS** ＋ Issue #1063/#1065 回帰スイート全 PASS
  - `make -C ulisp test_r7rs_aot`: `cng --pure-aot` **923/923 PASS** ＋ Issue #1064/#1065 純粋 AOT 回帰スイート PASS
  - `make py_compile`: PASS
