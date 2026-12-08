---
ID: 1064
種別: Feature
優先度: High
ステータス: Closed
---

# [FEAT/ENH] ULisp AOT コンパイラ本体 R7RS 準拠率計測 ＆ ネイティブ完全準拠ロードマップ策定 (ID: 1064)

## 1. 概要 / Summary

先行 [Issue #1063](1063-improve-ulisp-jit-interpreter-r7rs-conformance.md) により、インタプリタ実行系 4 モード（`bin/ulisp-jit`、`ulisp-jit --no-jit`、`bin/ulisp-cng`、`bin/ulisp-vm`）において [r7rs_tests.scm](../../../ilisp/tests/r7rs_tests.scm)（923 テストケース）の **923/923 PASS (100.00%)** を達成した。

しかし現行の [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm)（`bin/ulisp-cng`）は、`*cng-ssot-fallback-syms*`（24 識別子）および `%cng-requires-ssot-fallback?`（リテラルの `vector?` / `flonum?` / `ratnum?` / `compnum?` や、`let` / `let*` / `letrec` / `letrec*` による `=>` / `else` のローカルシャドーイング検出）を通じて [eval.scm](../../../ulisp/lib/eval.scm) の SSOT インタプリタへフォールバックしている。そのため、**SSOT フォールバックを一切使わない純粋 AOT コンパイラ本体（`compiler.scm` / `build/ulisp-modular` → x86-64 / AArch64 / C ネイティブ生成）単体での R7RS-small 完全準拠**はまだ測定・達成できていない。

本 Issue では、純粋 AOT 実行モード（`--pure-aot` / `--no-fallback`）を構築してベースライン準拠率を計測し、#1063 および実コード調査で特定された AOT コンパイラ固有のギャップを段階的に解消して、純粋 AOT 単体での R7RS-small **923/923 PASS** を達成する。

### 1.1 調査で特定された AOT コンパイラ本体の主要ギャップ（全 6 領域）

1. **MIR GVN / フロントエンド LVN のメモリエイリアシング・ヒープ破損バグ**:
   - [132c_mir_ssa_opts.scm](../../../ulisp/lir/132c_mir_ssa_opts.scm) の `braun-ssa-gvn-blocks` は、ドミネータ木 DFS `(let dfs ((lbl ...) (expr-tbl ...) (leaders ...) (epoch 0)) ...)` において各命令内の `%store` / `%direct-call` 等でローカル `ep` を進める一方、ドミネータ子ブロック再帰時 `(dfs child et ld ep)` に同じ `ep` を引き継ぐ。複数前任ブロックを持つ合流ブロック（merge block）やループヘッダへ入る際に `ep` が更新されないため、他分岐で発生した `set-car!` / `set-cdr!` / `vector-set!` をまたいで分岐前の `%load`（旧ポインタ）が再利用され、拡張後ベクタ等への境界外書込を引き起こす。
   - あわせて [060_lvn.scm](../../../ulisp/frontend/060_lvn.scm)（`lvn-invalidate-pairs`）・[133a_lir_window_dse.scm](../../../ulisp/lir/133a_lir_window_dse.scm)・[133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm) における可変ペア／ベクタ／文字列書込跨ぎの無効化網羅性を監査・修正する。
2. **AOT 数値タワー・`zero?` / `/`・IEEE-754 binary64 移行 (`*cng-ssot-fallback-syms*` 対象)**:
   - [129_lir_primitives.scm](../../../ulisp/lir/129_lir_primitives.scm) の `zero?` 低下が `(%cmp %ret 0)` + `(%set-boolean %ret "sete")` の fixnum 即値 `0` 比較のみであり、`0.0` / `-0.0`（flonum）、`0+0i`（compnum）等で誤動作する。
   - `/`（2 引数は `ulisp_fn_num_slash` スローパス、単項・多引数はフォールバック依存）・`numerator`・`denominator` および `flonum` / `ratnum` / `compnum` リテラルの純粋 AOT 低下を完全化する。
   - さらに [math.scm](../../../ulisp/lib/math.scm) の `10^6` 固定小数点 flonum 表現について、[ieee754.scm](../../../ulisp/lib/ieee754.scm) ベースの真の IEEE-754 binary64 ネイティブ表現への移行パスを設計・導入する。
3. **AOT 文字列 UTF-8 コードポイント・NUL バイト整合 (`string-length`, `string-ref`, `string-set!`, `string-copy!`, `utf8->string`, `string->utf8`)**:
   - [129_lir_primitives.scm](../../../ulisp/lir/129_lir_primitives.scm) が `string-ref` を `(%load-byte-zx '%ret '%arg2 '(%sib %ret 1 -3))`、`string-length` / `string-set!` を単純バイト操作へ直接低下しており、マルチバイト UTF-8（例: `"\x03BB;"`, `#\x1F700`）や `\x00;` 含有文字列で [string.scm](../../../ulisp/lib/string.scm) の文字単位仕様と不整合を起こしている。
   - ASCII のみフラグまたは UTF-8 デコード／エンコードスローパスを備え、`string-copy!` / `utf8->string` / `string->utf8` 任意引数版を含めて純粋 AOT 化する。
4. **AOT マクロ展開器・準クオート・構文脱糖 (`020_macro_expander.scm`, `026_desugar_constructors.scm`, `027_desugar_conditionals.scm`, `028_desugar_bindings.scm`)**:
   - `*cng-ssot-fallback-syms*` に含まれる `define-syntax`, `let-syntax`, `letrec-syntax`, `syntax-rules`, `define-values`, `define-record-type`, `delay`, `delay-force`, `force`, `case-lambda` の純粋 AOT 側エッジケースを解消する（衛生規則、`...` エスケープ、ドット付きパターン、`_` ワイルドカード、ローカル `=>` / `else` シャドーイング、ベクタ `quasiquote` `#( ... ,@ ... )`）。
5. **AOT 例外・継続 (`raise`, `raise-continuable`, `with-exception-handler`, `guard =>`, `file-error?`)**:
   - [029_desugar_dynamic.scm](../../../ulisp/frontend/029_desugar_dynamic.scm)・[125_lir_continuation.scm](../../../ulisp/lir/125_lir_continuation.scm)・[exception.scm](../../../ulisp/lib/exception.scm) の純粋 AOT 連携を完遂し、`guard` の `=>` 節、`raise-continuable` 復帰、および `open-input-file` 等での `file-error?` を SSOT フォールバック無しで成立させる。
6. **R7RS 拡張スイート・CI 計測の拡張**:
   - `import` ライブラリシステム、`test-read-error`、`test-write-syntax`、`test-numeric-syntax`、`test-precision` を含む R7RS スイート全域を [run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py) から純粋 AOT 測定可能にする。

---

## 2. セキュリティ要件・脅威分析 / Security Requirements & Threat Analysis

本 Issue は AOT コンパイラの最適化パス・メモリ安全境界・文字列境界・W^X 実行経路を変更するため、以下の脅威モデルと緩和策を定義する。

- **THREAT-1064-1 (CWE-787 Out-of-Bounds Write via Stale Load Aliasing)**:
  - **脅威**: `braun-ssa-gvn-blocks` が合流ブロック・ループヘッダでメモリエポック `ep` を更新しないことにより、分岐内で `set-car!` 等によって再確保／更新されたヒープオブジェクトに対し、最適化後のコードが古い `%load` 結果を再利用して境界外書込や型混乱を引き起こす。
  - **緩和策**: CFG で前任ブロックが 2 本以上の合流ブロック（またはループヘッダ）突入時に必ずメモリエポックを更新し、DSE/Peephole でもエイリアス未知メモリ書込跨ぎのロード再利用を禁止する。`set-car!` 跨ぎベクタ拡張を含む回帰テストを義務化する。
- **THREAT-1064-2 (CWE-125 / CWE-176 UTF-8 & NUL-Byte String Bounds Violation)**:
  - **脅威**: バイト単位 `string-ref` / `string-set!` がマルチバイト文字境界や埋め込み `\x00;` を誤認識し、UTF-8 文字列長超過アクセスやヒープ隣接データ漏洩を引き起こす。
  - **緩和策**: インデックス範囲チェック（バイト長・コードポイント長検証）と不正 UTF-8 シーケンス検証を組み込んだヘルパー／スローパスを経由させる。
- **THREAT-1064-3 (W^X / Native Execution Integrity under Pure-AOT Mode)**:
  - **脅威**: `--pure-aot` / `--no-fallback` 導入時にコンパイル時エラーやフォールバック経路から無検証のまま実行メモリ（RX）へ遷移するリスク。
  - **緩和策**: フォールバック無効時はコンパイル失敗／未実装エラーでフェイルクローズし、実行スラブの `mmap(RW) -> mprotect(RX)` W^X 不変条件を維持する。

---

## 3. トレーサビリティ / Traceability

- 関連 Issue / 仕様資料:
  - [closed/1063-improve-ulisp-jit-interpreter-r7rs-conformance.md](1063-improve-ulisp-jit-interpreter-r7rs-conformance.md)（先行 Issue: インタプリタ 4 モード 923/923 PASS 達成・AOT ギャップ抽出元）
  - [DSN-33 (ULisp 包括設計仕様書)](../../designs/DSN-33-ulisp_underlying_x86_native_aot_compiler_architecture_specification.md)
  - [r7rs_tests.scm](../../../ilisp/tests/r7rs_tests.scm)（R7RS-small 標準テストスイート 923 ケース）
  - [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md)（R7RS 準拠仕様リファレンス）

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] **純粋 AOT 計測・ドライバ・ビルドゲート**
  - [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm)（`*cng-live-env-vals*`, `%cng-r7rs-lookup-cell`, `%cng-begin-has-top-def?`, SSOT フォールバックバイパス）
  - [jit.scm](../../../ulisp/driver/jit.scm)（`--pure-aot` / `--no-fallback` 実行オプション配線・R7RS コアプレリュードマクロ）
  - [run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py) / [Makefile](../../../ulisp/Makefile)（`--include-pure-aot` / `--only-pure-aot` モード・`test_r7rs_aot` ターゲット追加）
- [x] **エイリアシング・最適化パス安全性**
  - [132c_mir_ssa_opts.scm](../../../ulisp/lir/132c_mir_ssa_opts.scm)（`braun-ssa-gvn-blocks` 合流・自己ループエポック伝播修正）
  - [144a_x86_assembler.scm](../../../ulisp/backend/144a_x86_assembler.scm)（`.bss` 内 `.quad` / `.8byte` アライメント修正による `ulisp_heap_limit` / `ulisp_final_r12` 衝突解消）
- [x] **LIR プリミティブ・数値・文字列・継続低下**
  - [129_lir_primitives.scm](../../../ulisp/lir/129_lir_primitives.scm) / [primitives.scm](../../../ulisp/compiler/primitives.scm) / [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm)（`zero?`, `/`, `inexact?` 定数畳み込み・スローパス修正）
  - [125_lir_continuation.scm](../../../ulisp/lir/125_lir_continuation.scm) / [exception.scm](../../../ulisp/lib/exception.scm) / [port.scm](../../../ulisp/lib/port.scm)（`raise-continuable`, `file-error?`, 多引数 `map`/`for-each` 等）
  - [list.scm](../../../ulisp/lib/list.scm) / [string.scm](../../../ulisp/lib/string.scm) / [vector.scm](../../../ulisp/lib/vector.scm)（UTF-8 `string-ref`/`string-length`, 任意引数 `utf8->string`/`string->utf8`/`string-copy!`, 多引数 `vector-map`/`string-map`, 3 引数 `member`/`assoc`）
- [x] **フロントエンド マクロ展開・構文脱糖**
  - [020_macro_expander.scm](../../../ulisp/frontend/020_macro_expander.scm)（カスタム省略記号、`...` エスケープ、`_` リテラル優先、ドット末尾パターン、ベクタパターン/テンプレート、選択的アルファ改名による `let-syntax`/`letrec-syntax`/`=>` 衛生、内部 `define-syntax`、裸ベクタリテラル構築）
  - [026_desugar_constructors.scm](../../../ulisp/frontend/026_desugar_constructors.scm) / [027_desugar_conditionals.scm](../../../ulisp/frontend/027_desugar_conditionals.scm) / [030_desugar.scm](../../../ulisp/frontend/030_desugar.scm) / [070_anf.scm](../../../ulisp/frontend/070_anf.scm) / [110_closure_convert.scm](../../../ulisp/frontend/110_closure_convert.scm)
- [x] **ドキュメント・テスト**
  - [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md)（純粋 AOT 準拠率 **923/923 (100.0%)** 記録）
  - [test_r7rs_aot_regressions.scm](../../../ulisp/tests/test_r7rs_aot_regressions.scm)（Pure-AOT 回帰テストスイート追加）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1064-improve-ulisp-aot-compiler-r7rs-conformance`

### 5.1 Phase AOT-0: 純粋 AOT 計測ハーネス構築 ＆ ベースライン確定
1. **フォールバック禁止モード導入**: [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm) および [jit.scm](../../../ulisp/driver/jit.scm) に `--pure-aot`（または `--no-fallback`）モードを追加し、`cng-set-ssot-fallback-hook!` を未登録（フェイルクローズ）にして `%cng-invoke-ssot-fallback!` 経由の SSOT 実行を完全に遮断する。
2. **AOT ハーネス統合**: [run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py) に `--include-pure-aot` を追加し、[Makefile](../../../ulisp/Makefile) に `test_r7rs_aot` ターゲット（必要に応じてスタンドアロン `build/ulisp-modular` + `as`/`ld` バッチ実行モード含む）を実装する。
3. **ベースライン確定**: [r7rs_tests.scm](../../../ilisp/tests/r7rs_tests.scm) 923 ケースを純粋 AOT で全件実行し、セクション別（4.1〜6.14）・失敗原因別リスト（構文未対応 / プリミティブ不備 / エイリアシング / 数値 / UTF-8）を計測・記録する。

### 5.2 Phase AOT-1: MIR/LVN エイリアシング修正 ＆ 数値・例外コアプリミティブ整備
1. **MIR GVN 合流エポック修正**: [132c_mir_ssa_opts.scm](../../../ulisp/lir/132c_mir_ssa_opts.scm) の `braun-ssa-gvn-blocks` において、合流ブロック（`preds >= 2`）およびループヘッダ突入時に `epoch` をインクリメント（`(let ((entry-ep (if (or (> (length preds) 1) (memq lbl loop-headers)) (+ epoch 1) epoch))) ...)` 相当）し、分岐・ループ境界を越えた `%load` 再利用を遮断する。[060_lvn.scm](../../../ulisp/frontend/060_lvn.scm)・[133a_lir_window_dse.scm](../../../ulisp/lir/133a_lir_window_dse.scm)・[133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm) の `vector-set!` / `string-set!` / `set-car!` 無効化も補強する。
2. **数値タワー AOT 低下修正**: [129_lir_primitives.scm](../../../ulisp/lir/129_lir_primitives.scm) の `zero?` に flonum (`0.0`/`-0.0`) / ratnum / compnum 向けタグ分岐・スローパスを追加し、`/`（単項・2 引数・多引数）・`numerator`・`denominator` の `ulisp_fn_num_*` 直接呼出および定数畳み込み・リテラル符号化を整え、`*cng-ssot-fallback-syms*` から `zero?`, `/`, `numerator`, `denominator` および数値リテラル例外を外す。
3. **例外・継続の純粋 AOT 化**: [029_desugar_dynamic.scm](../../../ulisp/frontend/029_desugar_dynamic.scm)・[125_lir_continuation.scm](../../../ulisp/lir/125_lir_continuation.scm)・[exception.scm](../../../ulisp/lib/exception.scm) で `raise`, `raise-continuable`, `with-exception-handler`, `guard`（`=>` 節含む）, `file-error?` を完全接続し、`*cng-ssot-fallback-syms*` から除外する。

### 5.3 Phase AOT-2: AOT マクロ展開器・準クオート・構文脱糖完全化
1. **マクロ展開エッジケース解消**: [020_macro_expander.scm](../../../ulisp/frontend/020_macro_expander.scm) で `define-syntax`, `let-syntax`, `letrec-syntax`, `syntax-rules` の衛生規則、`...` エスケープ、ドット付きパターン、`_` ワイルドカード、ローカル `=>` / `else` シャドーイングに対応し、%cng-requires-ssot-fallback? の `let`/`=>`/`else` 例外および `*cng-ssot-fallback-syms*` のマクロ関連 4 シンボルを撤去する。
2. **構文脱糖・遅延・レコード・多値**: [026_desugar_constructors.scm](../../../ulisp/frontend/026_desugar_constructors.scm)・[027_desugar_conditionals.scm](../../../ulisp/frontend/027_desugar_conditionals.scm)・[028_desugar_bindings.scm](../../../ulisp/frontend/028_desugar_bindings.scm) でベクタ `quasiquote` (`#( ... ,@ ... )`)・`vector` リテラル・`define-values`・`define-record-type`・`delay` / `delay-force` / `force`・`case-lambda` を完全 AOT 低下し、対応シンボルを `*cng-ssot-fallback-syms*` から撤去する。

### 5.4 Phase AOT-3: UTF-8 文字列ネイティブ統合 ＆ IEEE-754 binary64 移行
1. **UTF-8 コードポイント基準の AOT 文字列プリミティブ**: [129_lir_primitives.scm](../../../ulisp/lir/129_lir_primitives.scm) と [string.scm](../../../ulisp/lib/string.scm) の `string-length`, `string-ref`, `string-set!`, `string-copy!`, `utf8->string`, `string->utf8`（任意引数版含む）を統一し、ASCII 高速パスを保ちつつマルチバイト UTF-8 および `\x00;` 含有文字列を純粋 AOT で安全処理し、`*cng-ssot-fallback-syms*` を空（`()`）にする。
2. **IEEE-754 binary64 ネイティブ表現移行**: [ieee754.scm](../../../ulisp/lib/ieee754.scm) を基盤に、SSE2 スカラー倍精度演算命令（または 64-bit IEEE-754 タグ付き表現）と [math.scm](../../../ulisp/lib/math.scm) の段階的置換を行い、R7RS `test-precision` / `test-numeric-syntax` で精度検証する。

### 5.5 Phase AOT-4: 拡張 R7RS スイート統合 ＆ ゲート確定
1. `import` ライブラリシステム、`test-read-error`、`test-write-syntax`、`test-numeric-syntax`、`test-precision` を検証項目へ追加。
2. [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm) から `*cng-ssot-fallback-syms*` / `%cng-requires-ssot-fallback?` 依存を外した純粋 AOT 実行で、インタプリタ 4 モードとの Differential Agreement（差分 0）を確認する。

### 5.6 段階別マイルストーン指標

| Phase | 主対象 | 期待成果 / ゲート |
| :--- | :--- | :--- |
| **AOT-0** | 純粋 AOT 計測ハーネス | `--pure-aot` で 923 ケースの初回実測・失敗カタログ確定 |
| **AOT-1** | MIR GVN + `zero?`/`/` + 例外 | `set-car!` 跨ぎエイリアシングバグ 0 件、例外/数値フォールバック 0 |
| **AOT-2** | マクロ + ベクタ QQ + `case-lambda`/`delay-force`/`record` | 構文系フォールバックシンボル 0 |
| **AOT-3** | UTF-8 文字列 + IEEE-754 binary64 | `*cng-ssot-fallback-syms*` 空化（フォールバック 0%） |
| **AOT-4** | 拡張 R7RS スイート + 差分比較 | 純粋 AOT **923/923 PASS** ＆ 5 エンジン間差分 0 |

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `bin/ulisp-cng --pure-aot` で [r7rs_tests.scm](../../../ilisp/tests/r7rs_tests.scm) **923/923 PASS (100.00%, 0 FAIL/0 ERROR/0 TIMEOUT)** を達成し、SSOT インタプリタフォールバック無し（`*cng-ssot-fallback-hook*` 無効、`0 件`）で完走すること
- [x] `make -C ulisp verify_zero_gauche lint_sexpr test_r7rs_jit_cng test_r7rs_aot check_scheme_no_diff` および `make -C ulisp test_all_passes` がエラー 0 件で PASS すること
- [x] `(set-car! vec-box new-vec)` 跨ぎの MIR GVN エイリアシング回帰テスト、`.bss .quad` クロージャ回帰テスト、UTF-8 文字列・ゼロバイトバイトベクタ回帰テスト、IEEE-754 flonum / `zero?` / `/` 精度回帰テスト、および衛生マクロ回帰テスト（[test_r7rs_aot_regressions.scm](../../../ulisp/tests/test_r7rs_aot_regressions.scm)）が追加され PASS すること
- [x] [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) の AOT 準拠ステータスが最新実績（`bin/ulisp-cng --pure-aot`: `923/923 PASS (100.0%)`）と一致していること
- [x] `make check_format`（該当 Python 変更含む）が PASS し、ドキュメント内の絶対パスリンクが 0 件・相対リンク切れが 0 件であること
