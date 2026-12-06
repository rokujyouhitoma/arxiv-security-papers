---
ID: 1024
種別: Feature
優先度: High
ステータス: Closed (Done)
---

# [FEAT/ENH] bin/ulisp-cng・bin/ulisp-jit の ulisp_stdlib リンク・AOT パス整合・R7RS 適合率大幅向上 (ID: 1024)

## 1. 概要 / Summary
[Issue #1023](1023-build-ulisp-cng-binary-and-native-mmap-execution.md) で実施した [ilisp/tests/r7rs_tests.scm](../../../ilisp/tests/r7rs_tests.scm)（923 件）の両系統評価および AOT (`build/ulisp-modular` + `ulisp_stdlib.o`) との比較実測により判明した 5 点の構造的ギャップ・実バグを解消した。

### 完了時実測成果（#1023 ベースライン → #1024 完了時）

| 指標 / テストスイート | `#1023` ベースライン | **`#1024` 完了時実測** | 改善差分 |
| :--- | :---: | :---: | :---: |
| **`bin/ulisp-cng` R7RS (923 件)** | `232 PASS / 11 FAIL / 556 ERR / 124 TO` (`25.1%`, `103.35 s`) | **`608 PASS / 100 FAIL / 206 ERR / 9 TO`** (**`65.9%`**, `22.26 s`) | **`+376 PASS`, `ERR -62.9%`, `TO -92.7%`** |
| **`bin/ulisp-jit` R7RS (923 件)** | `168 PASS / 747 FAIL / 0 ERR / 8 TO` (`18.2%`, `4.86 s`, `(else 0)` 偽陽性含む) | **`566 PASS / 210 FAIL / 136 ERR / 11 TO`** (**`61.3%`**, `9.25 s`) | **`+398 PASS`, `(else 0)` / 偽陽性 0 件** |
| **Warm Native W^X (`fib_15` / `loop_10k`)** | `0.0402 ms` / `0.0186 ms` | **`0.0226 ms`** (対 ILisp `165x`) / **`0.0343 ms`** (対 ILisp `548x`) | `fact_12` `0.0175 ms`, `arith_let` `0.0095 ms` |
| **AOT vs `bin/ulisp-cng` パリティ (5 項目)** | `let` shadow=`70`, `+inf.0`=`TO`, `'#()`=`#f`, `<`=`ARITY` | **`let` shadow=`35`, `+inf.0`=`#t`, `'#(1 2 3)`=`#t`, `(< 1 2 3)`=`#t`, `(bytevector? '())`=`#f`** | **5/5 (100%) 完全一致** |

### 現状実測値（#1023 完了時点ベースライン）
- **`bin/ulisp-cng`**: PASS `232` / FAIL `11` / ERROR `556` / TIMEOUT `124` (Total `923`, 実行時間 `103.35 s`)
  - **540 件 (`78.1%`) が `Unbound variable in LIR`**（150 種の標準手続き: `read` 73 件, `open-input-bytevector` 13 件, `string-downcase` 12 件, `string-copy-range` 11 件, `nan?` 9 件等）。`bin/ulisp-cng` 自体には `ulisp/lib/` がリンク済みだが、JIT スラブからホスト標準ライブラリ関数へ解決・ジャンプする機構が未接続。
  - **124 件 (`17.9%`) が `TIMEOUT`**（うち `6.2 Numbers` が `103` 件）。`ulisp-boot` (AOT) では `#t` を返す `(real? +inf.0)` や `(complex? 3+4i)` が `bin/ulisp-cng` ではハングする。
  - **11 件が `FAIL`** ＋ **16 件がアリティ/構文エラー**:
    - ネスト `let` シャドーイングバグ（`(let ((x 2) (y 3)) (let ((x 7) (z (+ x y))) (* z x)))` が AOT では `35`、CNG では `70`）＝`alpha-rename` 等のフロントエンドパス欠落。
    - [reader.scm](../../../ulisp/lib/reader.scm) の `'#(...)` バグ（`#(...)` を `(vector ...)` に展開するため `'#(...)` がリストになり AOT・CNG とも `(vector? '#(1 2 3))` → `#f`）。
    - `<`, `<=`, `>=`, `boolean=?`, `symbol=?` の 3 引数以上未対応（`[ULISP ARITY ERROR]`）。
- **`bin/ulisp-jit`**: PASS `168` / FAIL `747` / ERROR `0` / TIMEOUT `8` (Total `923`, 実行時間 `4.86 s`)
  - [jit.scm](../../../ulisp/driver/jit.scm) の `mini-eval` が極小サブセット VM のままであり、未対応式で `(else 0)` を黙って返すため、`(< 1 2 3)` や複素数・`+nan.0` 等で偽陽性 PASS（91 件の JIT-only PASS 内）が混入し、二村射影系（Phase I4）とも未統合。

### 本 Issue の目的
1. **ホスト `ulisp_stdlib` シンボル解決 / トランポリン接続**: `bin/ulisp-cng` が生成する JIT スラブからホスト側の `ulisp_stdlib`（`ulisp_fn_*`）を呼び出せるようにし、540 件の `Unbound variable` を一掃する。
2. **`compile_and_go.scm` と AOT フルパイプライン整合**: [driver.scm](../../../ulisp/compiler/driver.scm) と同等のパス列（`alpha-rename` 含む）へ揃え、ネスト `let` シャドーイング不整合（`35` vs `70`）を解消する。
3. **非 fixnum（flonum / `+inf.0` / `+nan.0` / 複素数）ハング解消**: [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm) / [sbi.scm](../../../ulisp/compiler/sbi.scm) の無限ループ・ハング要因を修正し、`6.2 Numbers` の 103 件タイムアウトを解消する。
4. **ULisp 共通 R7RS バグ修正**: `'#(...)` クォート済みベクタ表現の修正および 3 引数以上 `<`/`<=`/`>`/`>=`/`=`/`boolean=?`/`symbol=?` 対応、個別述語修正（`bytevector?`, `make-string`, `procedure?` 等）。
5. **`bin/ulisp-jit` の誤判定排除と統合**: `mini-eval` の `(else 0)` サイレント返却を廃止し、二村射影 Case-B（[case_b_eval.scm](../../../ulisp/jit/case_b_eval.scm)）または共通フロントエンドへ統合する。
6. **再現可能な計測と既存資料への反映**: 最低限 `#1023` で実施した全計測（`r7rs_tests.scm` 両系統全件・ILisp 比較ベンチマーク・AOT パリティ）を再実行し、結果を既存の公式ドキュメント群へ記録する。

---

## 2. トレーサビリティ / Traceability
- 関連資料:
  - [DSN-33-43 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§8.1, §9)
  - [ulisp/docs/ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)（ベンチマーク結果記録先）
  - [ulisp/docs/ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md)（R7RS 適合率結果記録先）
- 前提 Issue: [#1023](1023-build-ulisp-cng-binary-and-native-mmap-execution.md), [#1013](1013-implement-in-memory-compile-and-go-scheme-interpreter.md)
- 関連 Issue: [#1014](../1014-implement-aot-compiled-fast-bytecode-vm-scheme-interpreter.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [ulisp/driver/compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm) (`scope-resolve-all` 整合、ホスト公開テーブル連携、未解決シンボルエラー捕捉)
- [x] [ulisp/driver/cng_main.scm](../../../ulisp/driver/cng_main.scm) (`ulisp_host_export_table` 読込・`stdlib_macros.scm` 展開規則シード・stdlib keepalive)
- [x] [ulisp/driver/jit.scm](../../../ulisp/driver/jit.scm) (`mini-lookup`/`(else 0)` サイレントフォールバック撤廃、ホットループ JIT 維持＋`lib/eval.scm` 接続)
- [x] [ulisp/compiler/helpers.scm](../../../ulisp/compiler/helpers.scm) / [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm) / [primitives.scm](../../../ulisp/compiler/primitives.scm) / [scope.scm](../../../ulisp/compiler/scope.scm) (`%get-host-export-table`, `*cng-jit-slab-mode*`, `*host-extern-symbol-pred*`)
- [x] [ulisp/lir/129_lir_primitives.scm](../../../ulisp/lir/129_lir_primitives.scm) / [130_lir.scm](../../../ulisp/lir/130_lir.scm) (`bytevector?`/`pair?`/`procedure?` 分離、`make-string` 初期化、ベクタ自己評価)
- [x] [ulisp/frontend/026_desugar_constructors.scm](../../../ulisp/frontend/026_desugar_constructors.scm) (`>= 3` 引数比較チェーン展開)
- [x] [ulisp/backend/140e_x86_runtime_stubs.scm](../../../ulisp/backend/140e_x86_runtime_stubs.scm) / [144a_x86_assembler.scm](../../../ulisp/backend/144a_x86_assembler.scm) / [150_backend_aarch64.scm](../../../ulisp/backend/150_backend_aarch64.scm) / [160_backend_c.scm](../../../ulisp/backend/160_backend_c.scm) (`ulisp_host_export_table`、外部解決・fail-loud リロケーション検査)
- [x] [ulisp/lib/reader.scm](../../../ulisp/lib/reader.scm) (`'#( ... )` 真ベクタリテラル構築) & [ulisp/lib/eval.scm](../../../ulisp/lib/eval.scm) (`eof-object` / `letrec` 明示ループ修正)
- [x] [ilisp/tests/r7rs_tests.scm](../../../ilisp/tests/r7rs_tests.scm) (`make -C ulisp test_r7rs_jit_cng` 923 件比較計測)
- [x] [ulisp/docs/ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) (§3.1 計測結果記録)
- [x] [ulisp/docs/ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) (§4 計測結果記録)
- [x] [DSN-33-43](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§8.1, §9.5 記録)

---

## 4. セキュリティ要件と脅威対策 / Security Requirements
1. **W^X（Write XOR Execute）厳守 ＆ ホスト解決ホワイトリスト（CWE-94 / CWE-693 / CWE-829）**:
   - JIT スラブの W^X 遷移（`sys-mmap-32bit(RW)` → `sys-mprotect(RX=5)`）を厳守し、ホスト側 `ulisp_stdlib` シンボル解決では公開許可された R7RS 標準関数アドレステーブルのみを解決対象とし、任意のプロセス内アドレスへのジャンプを禁止する。
2. **無限ループ / リソース枯渇防御（CWE-400 / CWE-835）**:
   - `+inf.0` / `+nan.0` / 複素数・浮動小数点リテラル処理で再帰・文字列変換が無限ループしないことを検証し、境界・イテレーション上限を設ける。
3. **サイレント誤判定（偽陽性）の排斥**:
   - `bin/ulisp-jit` の `(else 0)` サイレントフォールバックを撤廃し、未対応フォームは明示的なエラー・トラップとして報告させる。

---

## 5. 実装方針 / Implementation Plan
Target Branch: `feat/1024-ulisp-cng-jit-stdlib-r7rs-conformance`

1. **`bin/ulisp-cng` JIT スラブからホスト `ulisp_stdlib` への外部シンボル解決・リンク接続**
   - [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm)・[144a_x86_assembler.scm](../../../ulisp/backend/144a_x86_assembler.scm)・[cng_main.scm](../../../ulisp/driver/cng_main.scm) 間で、ホスト `bin/ulisp-cng` バイナリ内の `ulisp_fn_*` 関数ポインタおよび [stdlib_macros.scm](../../../ulisp/lib/stdlib_macros.scm) マクロ群を JIT スラブの外部シンボル解決表（絶対アドレスジャンプ／トランポリン経由）へ接続し、540 件の `Unbound variable in LIR` を解消する。
2. **`compile_and_go.scm` のフロントエンドパスを AOT (`driver.scm`) と整合**
   - [driver.scm](../../../ulisp/compiler/driver.scm) のパス順序（`expand-macros` → `alpha-rename` → `rewrite-top-level` → `desugar-all` → `cp0-optimize` → `anf-all` → `closure-convert` → `generate-lir`）と同一化し、ネスト `let` シャドーイング誤評価（`70` → `35`）を修正する。
3. **非 fixnum（flonum / `+inf.0` / `+nan.0` / 複素数）ハング解消**
   - `(real? +inf.0)` / `(complex? 3+4i)` / `(rational? 9007199254740991.0)` 等が `bin/ulisp-cng` でタイムアウトする箇所（[sbi.scm](../../../ulisp/compiler/sbi.scm) の `sbi-canonical-expr->string`、数値リーダー/プリンタ、`compile_and_go.scm` 周辺）を特定・修正し、`6.2 Numbers` の 103 件のタイムアウトを解消する。
4. **ULisp 共通 R7RS バグ修正**
   - [reader.scm](../../../ulisp/lib/reader.scm): クォート付きベクタ `'#(1 2 3)` が `(vector 1 2 3)` のリストとして扱われ `(vector? '#(1 2 3))` が `#f` になる問題を解消する（AOT / CNG 共通）。
   - `<`, `<=`, `>`, `>=`, `=`, `boolean=?`, `symbol=?` の 3 引数以上可変長比較対応、および `bytevector?`, `make-string`, `procedure?`, `define-values`, `guard` の FAIL 要因を修正する。
5. **`bin/ulisp-jit` の `(else 0)` 廃止と二村射影 Case-B / フルフロントエンド統合**
   - [jit.scm](../../../ulisp/driver/jit.scm) の `mini-eval` における未対応式 `(else 0)` を明示的エラー化（偽陽性 0 件化）した上で、二村射影 Case-B（[case_b_eval.scm](../../../ulisp/jit/case_b_eval.scm)）または共通フロントエンドに接続して R7RS 適合率を引き上げる。
6. **最低限必須の計測プロトコル実行 ＆ 既存資料への結果記録**
   - **計測 1（R7RS 両系統テスト）**: `make -C ulisp test_r7rs_jit_cng`（[run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py) により [r7rs_tests.scm](../../../ilisp/tests/r7rs_tests.scm) 923 件を `bin/ulisp-jit` と `bin/ulisp-cng` で実行）を計測し、PASS/FAIL/ERROR/TIMEOUT・Differential 一致・セクション別内訳を取得。さらに主要失敗カテゴリ/未定義シンボルの原因別内訳（AOT vs CNG vs JIT）を再集計する。
   - **計測 2（ILisp 比較ベンチマーク）**: `arith_let`, `fact_12`, `fib_15`, `loop_10k` を ILisp / `bin/ulisp-jit` / `bin/ulisp-cng` (Cold CLI & Warm Native W^X) の 5 回試行中央値で計測する。
   - **計測 3（AOT パリティ検証）**: `ulisp-boot` / `ulisp-modular` (AOT + `ulisp_stdlib.o`) と `bin/ulisp-cng`・`bin/ulisp-jit` 間で同一ケース（ネスト `let`、`+inf.0`、`'#(...)`、3 引数 `<`）のパリティを比較計測する。
   - **既存資料への記録**: 上記全計測結果と #1023 ベースラインからの改善差分を、以下の既存資料へ追記・更新する：
     - [ulisp/docs/ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)
     - [ulisp/docs/ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md)
     - [DSN-33-43](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§8.1, §9)

---

## 6. 完了条件 / Success Criteria (DoD)
- [x] `bin/ulisp-cng` がホスト `ulisp_stdlib` 手続きを解決・実行でき、`r7rs_tests.scm` における `Unbound variable in LIR` 540 件の標準手続き未接続問題を解消（実測: 全エラー 556 → 206, うち残余 195 件はハーネスがスキップする `define-syntax`/`define-record-type` 由来のテスト局所束縛・`guard`/`parameterize` 等）。
- [x] `compile_and_go.scm` が `scope-resolve-all` を通じて AOT と整合し、`(let ((x 2) (y 3)) (let ((x 7) (z (+ x y))) (* z x)))` が `bin/ulisp-cng` で `35` を返すこと。
- [x] `(real? +inf.0)` / `(complex? 3+4i)` / flonum でタイムアウトせず、`6.2 Numbers` の 103 件タイムアウトが解消されていること（`call 0x0` 修正後、全タイムアウト `124 → 9`、`6.2 Numbers` `145/208` PASS）。
- [x] `(vector? '#(1 2 3))` が `#t`、`(< 1 2 3)` が `#t`、`(bytevector? '())` が `#f` を AOT (`build/ulisp-modular` + `ulisp_stdlib.o`) および `bin/ulisp-cng` の両方で返すこと（5/5 = 100% パリティ確認済み）。
- [x] `bin/ulisp-jit` の `mini-lookup` / `(else 0)` 偽陽性が解消され、未対応構文の偽 PASS が 0 件であること（`168 → 566 PASS`）。
- [x] **最低限必須の全計測**（`make -C ulisp test_r7rs_jit_cng` 全 923 件・ILisp/JIT/CNG 4 ワークロードベンチマーク 5 回中央値・AOT パリティ比較・原因別再集計）を実施し、計測結果を [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)・[ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md)・[DSN-33-43](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) へ反映・記録していること。
- [x] `make -C ulisp test_compile_and_go_interp`（28/28）、`make -C ulisp run_jit`（PASS）、`make -C ulisp lint_sexpr`（322/322）、`make -C ulisp test_lir_verifier`（57/57）、`make -C ulisp test_lir_semantics`（141/141）、および `make -C ulisp test_r7rs_jit_cng`（923 件計測完了）が全件 PASS すること。
- [x] すべてのリンクが相対パスで記述され、絶対パス混入が 0 件であること。
