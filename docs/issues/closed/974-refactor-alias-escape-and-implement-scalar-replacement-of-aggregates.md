---
ID: 974
種別: Feature
優先度: High
ステータス: Closed
---

# [FEAT/ENH] エスケープ解析の関数間要約・TBAA 責務分離および構造体・非エスケープオブジェクトのスカラー置換（SRA）実装 (ID: 974)

## 1. 概要 / Summary

`120_alias_escape.scm` に混載している TBAA（冗長ロード削除）とエスケープ解析（スタック昇格）を「解析（Analysis Property）」と「変換」に分離し、呼び出し先関数が引数を逃がさないことを判定する関数間エスケープ要約を追加する。
さらに非エスケープの `cons`・クロージャ環境・C99 ローカル構造体の各フィールドを独立した仮想レジスタへ分解するスカラー置換（SRA/SROA）を実装し、不要なメモリ読み書きを 0 回にする。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [Issue #966](966-separate-mir-ssa-and-machine-lir-for-unified-middle-end.md)
  - [Issue #840](840-automate-analysis-cache-invalidation-and-recomputation-in-nanopass.md)
  - [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md)
  - [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [120_alias_escape.scm](../../../ulisp/frontend/120_alias_escape.scm)
- [x] [132_lir_braun_ssa.scm](../../../ulisp/lir/132_lir_braun_ssa.scm)
- [x] [133d_lir_c99_opt.scm](../../../ulisp/lir/133d_lir_c99_opt.scm)
- [x] [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm)
- [x] [test_alias_escape.scm](../../../ulisp/tests/passes/test_alias_escape.scm) (拡張テスト実装・38件 PASS)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/974-escape-sra-and-tbaa-refactor`

1. **TBAA・エスケープ解析の Analysis Property 化 (`pass_manager.scm`, `120_alias_escape.scm`)**:
   - `120_alias_escape.scm` の `tbaa-type-class` / `tbaa-disjoint?` / `tbaa-invalidate-loads` と `collect-escaped-vars-in` を変換パス（`alias-escape-transform-expr-in`, `alias-escape-all`）から切り離し、`pass_manager.scm` に `'tbaa-alias` および `'escape-summary` として `register-analysis-property!` 登録する。
   - `pass-120-alias-escape` の記述子に `:requires '(escape-summary tbaa-alias)`・`:invalidates '(variable-liveness alias-sets)` を宣言し、解析キャッシュの自動無効化と連携させる。
2. **関数間エスケープ要約（Interprocedural Escape Summary）の実装 (`120_alias_escape.scm`)**:
   - モジュール内関数のコールグラフ上でワークリスト固定点反復を行い、各関数仮引数に対する要約（`no-escape` / `arg-ret-escape` / `global-escape`）を算出する。
   - 直接呼出先が `no-escape` と証明された引数については、呼び出し元側の `collect-escaped-vars-in` でエスケープ扱いから除外し、スタック昇格／SRA の対象を拡大する。
3. **非エスケープ複合オブジェクトの SRA/SROA 実装 (`120_alias_escape.scm`, `132_lir_braun_ssa.scm`, `133d_lir_c99_opt.scm`)**:
   - **Scheme (`L_lifted`)**: 非エスケープかつ変異されない（または既知パスでのみアクセスされる）`cons` セルおよび `%make-closure` / `%make-closure-env` について、`car`/`cdr`・`%closure-ref` を独立したスカラー束縛（仮想レジスタ候補）へ展開し、`%stack-cons` やヒープ確保を完全に消去する。
   - **C99 (`L_lir_core` / `L_mir_ssa`)**: アドレス取得（`&s` の外部エスケープ）がなく定数オフセットのみでアクセスされるローカル `struct` / 小規模固定配列の各フィールドを独立スタックスロット／スカラー仮想レジスタへ分解（SROA）し、`pass-132-c99-mem2reg`（`132_lir_braun_ssa.scm`）の SSA 昇格へ直結させる。
4. **安全性・健全性不変条件（Soundness & Security Invariants）**:
   - `set-car!` / `set-cdr!`、未知の間接呼出（`%call-closure` / `%call-indirect`）、`%raw-call/cc`（継続捕捉によるスタック退避）、C99 のアドレスエスケープ／`volatile`／`union` 型パン（type-punning）を検出した場合は安全側（`global-escape`）へ倒し SRA を適用しない。
   - C99 専用最適化は `(not (lir-body-scheme-lir? insts))` 等で厳密にゲートし、Scheme モードへの副作用を防止する。
5. **単体・回帰テスト整備 (`ulisp/tests/test_alias_escape.scm`)**:
   - 関数間 `no-escape` 要約、非エスケープ `cons`/クロージャ環境の SRA、C99 ローカル構造体 SROA、および `set-car!`/`call/cc`/アドレスエスケープ時のフォールバック検証ケースを追加する。

---

## 5. 完了条件 / Success Criteria (DoD)

- [x] `120_alias_escape.scm` の TBAA・エスケープ解析が `pass_manager.scm` の Analysis Property として分離・キャッシュ管理されること
- [x] 関数間エスケープ要約により安全な callee 渡しオブジェクトのスタック昇格/SRA が有効化されること
- [x] 非エスケープ複合オブジェクト（`cons` / クロージャ環境 / C99 ローカル構造体）のフィールドアクセスが仮想レジスタ化され、不要なアロケーション・ロード/ストアが除去されること
- [x] 以下の検証がすべて PASS すること：
  - `make -C ulisp test_alias_escape` (38/38 PASS)
  - `make -C ulisp check_scheme_no_diff` (0 diff lines)
  - `make -C ulisp test_pass_vm_tv` (12/12 PASS)
  - `make -C ulisp -j4 test_fast` (PASS)
  - `make -C ulisp test_lint_sexpr && make check_format && make static_analysis` (PASS)
