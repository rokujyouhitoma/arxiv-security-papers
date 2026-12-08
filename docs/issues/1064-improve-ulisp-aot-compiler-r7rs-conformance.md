---
ID: 1064
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] ULisp AOT コンパイラ本体 R7RS 準拠率計測 ＆ ネイティブ完全準拠ロードマップ策定 (ID: 1064)

## 1. 概要 / Summary

先行 [Issue #1063](closed/1063-improve-ulisp-jit-interpreter-r7rs-conformance.md) により、インタプリタ実行系 4 モード（`bin/ulisp-jit`、`ulisp-jit --no-jit`、`bin/ulisp-cng`、`bin/ulisp-vm`）において [r7rs_tests.scm](../../ilisp/tests/r7rs_tests.scm)（923 テストケース）の **923/923 PASS (100.00%)** を達成した。しかし `ulisp-cng` 等の一部 R7RS 機能は SSOT インタプリタ（[eval.scm](../../ulisp/lib/eval.scm)）へのフォールバック経由で成立しており、**ULisp AOT コンパイラ本体（`compiler.scm` / `build/ulisp-modular` → x86-64 / AArch64 / C ネイティブ生成）単体での完全 R7RS 準拠**は未達成である。

本 Issue では、SSOT フォールバックを一切使用しない「純粋 AOT コンパイル＆ネイティブ実行」で R7RS small 準拠率をベースライン計測し、#1063 の過程で特定された以下の AOT コンパイラ固有ギャップを段階的に解消して、AOT コンパイラ本体の R7RS 完全準拠を達成する。

### 1.1 #1063 で確認された AOT コンパイラ本体の主なギャップ
1. **AOT 最適化パスのミュータブルペア／ベクタエイリアシングバグ**: `%vm-cstate-emit!` 調査で確認された通り、`(set-car! vec-box new-vec)` をまたぐ `(car vec-box)` 参照が AOT 最適化（[060_lvn.scm](../../ulisp/frontend/060_lvn.scm) / [132c_mir_ssa_opts.scm](../../ulisp/lir/132c_mir_ssa_opts.scm) / [133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm)）下で旧ポインタへ再利用され、拡張後ベクタの境界外書込を引き起こす不具合の根本修正。
2. **AOT 数値タワー・IEEE-754 精度 (`#201`〜`#276`, `#298`〜`#344`)**: [129_lir_primitives.scm](../../ulisp/lir/129_lir_primitives.scm) が `/` を整数 `quotient` へ、`zero?` を fixnum 比較のみへ低下させており、AOT 単体では有理数・複素数・`1/3` 等が正しく動かない。また [math.scm](../../ulisp/lib/math.scm) の `flonum`（`10^6` マイクロ秒固定小数点表現）の [ieee754.scm](../../ulisp/lib/ieee754.scm) ベース真の IEEE-754 binary64 ネイティブ化検討。
3. **AOT 文字列の UTF-8 コードポイント整合 (`#911`)**: AOT 生成コード上の `string-ref` / `string-length` / `string-set!` が NUL 終端バイト配列前提であり、`"\x03BB;"` 等のマルチバイト UTF-8 や `\x00;` を含む文字列（`string-set! s 1 #\x1F700`）でバイト単位動作となる問題の解消。
4. **AOT マクロ展開器・準クオート (`#71`, `#89`〜`#104`)**: [020_macro_expander.scm](../../ulisp/frontend/020_macro_expander.scm) および [026_desugar_constructors.scm](../../ulisp/frontend/026_desugar_constructors.scm) における `let-syntax` 衛生規則、`...` エスケープ、ドット付きパターン、`_` ワイルドカード、ローカル `=>` シャドーイング、ベクタ `quasiquote` (`#( ... ,@ ... )`) の完全対応。
5. **AOT 例外・継続・任意引数プリミティブ (`#58`〜`#59`, `#77`〜`#87`, `#643`, `#723`, `#727`, `#760`, `#765`, `#778`)**: `raise-continuable`、`guard =>`、`open-input-file` の `file-error?`、`case-lambda` / `delay-force` 大規模展開、および `string-copy!` / `utf8->string` / `string->utf8` 任意引数版の AOT 直接低下。
6. **検証対象のカバレッジ拡張**: `import` ライブラリシステム、`test-read-error`、`test-write-syntax`、`test-numeric-syntax`、`test-precision` を含む R7RS スイート全域の AOT 測定化。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [closed/1063-improve-ulisp-jit-interpreter-r7rs-conformance.md](closed/1063-improve-ulisp-jit-interpreter-r7rs-conformance.md)（先行 Issue: インタプリタ 4 モード 923/923 PASS 達成・AOT ギャップ抽出元）
  - [r7rs_tests.scm](../../ilisp/tests/r7rs_tests.scm)（R7RS small 標準テストスイート）
  - [ref_r7rs_compliance.md](../../ulisp/docs/ref_r7rs_compliance.md)（R7RS 準拠仕様リファレンス）

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [run_r7rs_jit_cng.py](../../ulisp/tests/run_r7rs_jit_cng.py) / [Makefile](../../ulisp/Makefile) — SSOT フォールバック無しの純粋 AOT コンパイル＆ネイティブ実行ベンチマーク・CI ターゲット追加
- [ ] [060_lvn.scm](../../ulisp/frontend/060_lvn.scm) / [132c_mir_ssa_opts.scm](../../ulisp/lir/132c_mir_ssa_opts.scm) / [133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm) — `set-car!` / `set-cdr!` / `vector-set!` 等のメモリ書込をまたぐ CSE/LVN/Load-Elimination エイリアシング解析修正
- [ ] [129_lir_primitives.scm](../../ulisp/lir/129_lir_primitives.scm) / [026_desugar_constructors.scm](../../ulisp/frontend/026_desugar_constructors.scm) / [029_desugar_dynamic.scm](../../ulisp/frontend/029_desugar_dynamic.scm) — 有理数 `/`・`zero?`・任意引数プリミティブ・`guard =>`・`raise-continuable`・`file-error?`・ベクタ `quasiquote` の AOT 低下実装
- [ ] [020_macro_expander.scm](../../ulisp/frontend/020_macro_expander.scm) — AOT コンパイル時の `syntax-rules` 衛生・エスケープ `...`・ドット付きパターン・ローカル `=>` 束縛対応
- [ ] [math.scm](../../ulisp/lib/math.scm) / [ieee754.scm](../../ulisp/lib/ieee754.scm) / [string.scm](../../ulisp/lib/string.scm) — ネイティブ IEEE-754 binary64 flonum および UTF-8 コードポイント対応文字列レイアウトの設計・移行

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1064-improve-ulisp-aot-compiler-r7rs-conformance`

1. **Phase AOT-0 (ベースライン計測)**: 純粋 AOT コンパイラ（`compiler.scm` / `build/ulisp-modular` + `as`/`ld` または `cng` フォールバック無効モード）で [r7rs_tests.scm](../../ilisp/tests/r7rs_tests.scm) を評価し、現行 AOT 準拠率と失敗全件リストを確定する。
2. **Phase AOT-1 (エイリアシング安全性 ＆ AOT プリミティブ/制御修正)**: `(set-car! ...)` 跨ぎ CSE/LVN エイリアシングバグを修正し、AOT `/`・`zero?`・任意引数プリミティブ・例外継続 (`raise-continuable`, `guard =>`, `file-error?`) を整備する。
3. **Phase AOT-2 (AOT マクロ展開・ベクタ Quasiquote・拡張スイート統合)**: [020_macro_expander.scm](../../ulisp/frontend/020_macro_expander.scm) とベクタ `quasiquote` を完全化し、`test-read-error` / `test-precision` / `import` を含む拡張計測を導入する。
4. **Phase AOT-3 (IEEE-754 binary64 ＆ UTF-8 文字列ネイティブ表現移行)**: 真の倍精度浮動小数点とコードポイント基準 UTF-8 文字列表現への移行可否・段階移行パスを実装・検証する（※詳細は `/polish-issue` フェーズで確定）。

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] 純粋 AOT 実行モード（SSOT インタプリタフォールバック無し）における [r7rs_tests.scm](../../ilisp/tests/r7rs_tests.scm) の準拠率ベースラインおよび目標段階マイルストーン（923/923 PASS 達成）が計測・CI ゲート化されていること
- [ ] `(set-car! ...)` 跨ぎの AOT エイリアシング回帰テストが追加され、`make -C ulisp check` / `verify_zero_gauche` / `lint_sexpr` / `check_scheme_no_diff` がエラー 0 件で PASS すること
- [ ] ドキュメント内の絶対パスリンクが 0 件、相対リンク切れが 0 件であること
