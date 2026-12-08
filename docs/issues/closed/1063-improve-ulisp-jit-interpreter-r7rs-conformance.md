---
ID: 1063
種別: Feature
優先度: High
ステータス: Closed
完了日: 2026-12-08
---

# [FEAT/ENH] `ulisp-jit` / `ulisp-cng` / `ulisp-vm` インタプリタ R7RS 準拠率計測 ＆ 完全準拠ロードマップ策定 (ID: 1063)

## 1. 概要 / Summary

ULisp インタプリタ群（`bin/ulisp-jit`、`ulisp-jit --no-jit`、`bin/ulisp-cng`、`bin/ulisp-vm`）の言語仕様品質を底上げするため、[r7rs_tests.scm](../../../ilisp/tests/r7rs_tests.scm)（Chibi-Scheme R7RS small テストスイート、全 1,188 トップレベルフォーム／実測 923 テストケース）を [run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py) により全エンジンへ適用し、導入前の準拠率・セクション別内訳・失敗原因を徹底診断した。
さらに Phase R5-A〜R5-D の全改修・回帰テストスイート追加・`--strict` 常設ゲート統合を完遂し、**全 4 モードで 923/923 PASS（100.00% 準拠・エンジン間差分 0 件）** を達成した。

### 1.1 最終実測結果 vs ベースライン (`python3 ulisp/tests/run_r7rs_jit_cng.py --include-vm --include-no-jit --strict`)

| エンジン | ベースライン (PASS/TOTAL) | 最終達成 (PASS/TOTAL) | FAIL | ERROR | TIMEOUT | 準拠率 | 所要時間 |
| :--- | :---: | :---: | ---: | ---: | ---: | ---: | ---: |
| **`bin/ulisp-jit`** | 909/923 (98.48%) | **923/923** | 0 | 0 | 0 | **100.00%** | 3.73s |
| **`ulisp-jit --no-jit`** | 909/923 (98.48%) | **923/923** | 0 | 0 | 0 | **100.00%** | 4.46s |
| **`bin/ulisp-cng`** | 869/923 (94.15%) | **923/923** | 0 | 0 | 0 | **100.00%** | 6.35s |
| **`bin/ulisp-vm`** | 908/923 (98.37%) | **923/923** | 0 | 0 | 0 | **100.00%** | 3.66s |

- 最終エンジン間一致率:
  - `jit` vs `--no-jit`: `identical status=923/923, both PASS=923`
  - `jit` vs `cng`: `both PASS=923, ulisp-cng-only PASS=0, ulisp-jit-only PASS=0`
  - 3 エンジン統合 (`jit` / `cng` / `vm`): `all-3 PASS=923, vm+cng PASS=923, vm-only PASS=0`

### 1.2 セクション別 準拠状況（初期ベースライン → 最終結果）

| R7RS セクション | `ulisp-jit` (初期→最終) | `ulisp-cng` (初期→最終) | `ulisp-vm` (初期→最終) | 解消した主なギャップ・対策 |
| :--- | :---: | :---: | :---: | :--- |
| 4.1 Primitive expression types | 25/25 → **25/25** | 25/25 → **25/25** | 25/25 → **25/25** | 100% 準拠維持 |
| 4.2 Derived expression types | 62/63 → **63/63** | 51/63 → **63/63** | 62/63 → **63/63** | `parameterize` 2 リスト `for-each` シャドー解消 (`#67`), `bytecode_compiler.scm` 64-byte リサイズ OOB 修正 (`#59`), CNG SSOT フォールバック統合 |
| 4.3 Macros | 17/17 → **17/17** | 5/17 → **17/17** | 17/17 → **17/17** | CNG の `define-syntax`/`let-syntax`/`...`/`=>` 衛生規則 SSOT 一本化 (`#89`〜`#104`) |
| 5 Program structure | 15/15 → **15/15** | 15/15 → **15/15** | 15/15 → **15/15** | 100% 準拠維持 |
| 6.1 Equivalence Predicates | 25/25 → **25/25** | 25/25 → **25/25** | 25/25 → **25/25** | 100% 準拠維持 |
| 6.2 Numbers | 201/208 → **208/208** | 194/208 → **208/208** | 201/208 → **208/208** | `math.scm` 超越関数 `10^12` 倍精度化・`-0.0` (`'neg-zero`) 符号保持 (`#298`〜`#344`), CNG 有理数/`zero?` 統合 |
| 6.3 Booleans | 18/18 → **18/18** | 18/18 → **18/18** | 18/18 → **18/18** | 100% 準拠維持 |
| 6.4 Lists | 51/51 → **51/51** | 51/51 → **51/51** | 51/51 → **51/51** | 100% 準拠維持 |
| 6.5 Symbols | 17/17 → **17/17** | 17/17 → **17/17** | 17/17 → **17/17** | 100% 準拠維持 |
| 6.6 Characters | 78/79 → **79/79** | 78/79 → **79/79** | 79/79 → **79/79** | [helpers.scm](../../../ulisp/compiler/helpers.scm#L23) L23 の `char-numeric?` シャドーイングを `%compiler-char-numeric?` へ分離 (`#495`) |
| 6.7 Strings | 130/130 → **130/130** | 129/130 → **130/130** | 130/130 → **130/130** | CNG `string-copy!` 任意引数統合 (`#643`) |
| 6.8 Vectors | 43/43 → **43/43** | 41/43 → **43/43** | 43/43 → **43/43** | CNG ベクタリテラルタイムアウト解消 (`#653`, `#657`) |
| 6.9 Bytevectors | 38/39 → **39/39** | 37/39 → **39/39** | 39/39 → **39/39** | [helpers.scm](../../../ulisp/compiler/helpers.scm#L154-L183) の `equal?` に `bytevector?` 構造比較追加 (`#716`), CNG `utf8->string`/`string->utf8` 統合 |
| 6.10 Control Features | 30/30 → **30/30** | 30/30 → **30/30** | 27/30 → **30/30** | `ulisp-vm` の `procedure?` (`#732`), `%vm-cstate-emit!` 64-byte リサイズ OOB 修正 (`#751`), `call/cc` 継続安全性 (`#759`) |
| 6.11 Exceptions | 18/20 → **20/20** | 15/20 → **20/20** | 18/20 → **20/20** | ハーネス状態引継結合 (`#772`, `#776`), CNG 例外/継続統合 (`#760`, `#765`, `#778`) |
| 6.12 Environments and evaluation | 4/4 → **4/4** | 4/4 → **4/4** | 4/4 → **4/4** | 100% 準拠維持 |
| 6.13 Input and output | 58/59 → **59/59** | 55/59 → **59/59** | 58/59 → **59/59** | [printer.scm](../../../ulisp/lib/printer.scm) 循環限定 DFS `#n=` 化 (`#840`), `helpers.scm` `port-read-line` シャドー削除 (`#807`〜`#809`) |
| Read syntax | 68/69 → **69/69** | 68/69 → **69/69** | 68/69 → **69/69** | `%utf8-string-ref` / `%utf8-string-length` 導入による `"\x03BB;"` コードポイント参照 (`#911`) |
| 6.14 System interface | 11/11 → **11/11** | 11/11 → **11/11** | 11/11 → **11/11** | 100% 準拠維持 |

---

## 2. 影響範囲と変更済みファイル / Scope and Modified Files

- [x] [helpers.scm](../../../ulisp/compiler/helpers.scm) / [143a_x86_peephole_rules.scm](../../../ulisp/backend/143a_x86_peephole_rules.scm) / [143c_x86_peephole_reg_mem.scm](../../../ulisp/backend/143c_x86_peephole_reg_mem.scm) — `char-numeric?` を `%compiler-char-numeric?` へ分離し `lib/char.scm` 上書き解消 (`#495`)、無用 `port-read-line` シャドー削除 (`#807`〜`#809`)、`equal?` への `bytevector?` 比較追加 (`#716`)
- [x] [parameter.scm](../../../ulisp/lib/parameter.scm) / [eval.scm](../../../ulisp/lib/eval.scm) — `make-parameter-1`/`make-parameter-2` の `case-lambda` 化、および `eval.scm` `parameterize` 内の `for-each` シャドー回避明示ループ化 (`#67`)
- [x] [printer.scm](../../../ulisp/lib/printer.scm) — `%printer-scan-cycles-dfs` / `%printer-build-cycle-label-map` 導入により `port-write`/`write` を循環限定ラベル出力へ分離し、`write-shared` との R7RS §6.13.3 差異を是正 (`#840`)
- [x] [math.scm](../../../ulisp/lib/math.scm) / [predicates.scm](../../../ulisp/lib/predicates.scm) / [reader.scm](../../../ulisp/lib/reader.scm) / [string.scm](../../../ulisp/lib/string.scm) — `-0.0` (`'neg-zero`) 符号ビット表現と `10^12` 固定小数点中間精度による `exp`/`log`/`sin`/`cos`/`tan`/`atan`/`asin`/`acos`/`angle` 精度向上 (`#298,#300,#309,#318,#320,#321,#344`)
- [x] [string.scm](../../../ulisp/lib/string.scm) / [eval.scm](../../../ulisp/lib/eval.scm) / [bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm) / [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) — ASCII 高速パス＋サロゲート/過長検査付き UTF-8 コードポイント `string-length` / `string-ref` 統合 (`#911`)
- [x] [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm) / [jit.scm](../../../ulisp/driver/jit.scm) — `*cng-ssot-session-sticky*` と `%cng-requires-ssot-fallback?` による CNG R7RS 構文/マクロ/有理数/例外/任意引数 SSOT 統合（CNG 残 41 件解消、ネイティブ W^X 実行維持）
- [x] [bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm) / [bytecode_compiler.scm](../../../ulisp/vm/bytecode_compiler.scm) / [vm_main.scm](../../../ulisp/driver/vm_main.scm) — `procedure?` の `vm-closure?` 認識 (`#732`)、`%vm-cstate-emit!` 64 要素拡張時の `(car vec-box)` AOT エイリアシング OOB バグ修正 (`#59`, `#751`)、および `call/cc` の `eval` 委譲 (`#759`)
- [x] [run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py) / [test_r7rs_conformance_regressions.scm](../../../ulisp/tests/test_r7rs_conformance_regressions.scm) / [Makefile](../../../ulisp/Makefile) — 副作用連鎖 (`#772`, `#776`) サポート、`--strict` 終了コード判定、Issue #1063 専用回帰テスト追加、および `test_r7rs_jit_cng` 全 4 モード常設ゲート化

---

## 3. 特定された根本原因と解決サマリー / Root Causes & Remediation Summary

### 3.1 共通ランタイム・ライブラリ・コンパイラ層の根本原因
1. **`#67` (`make-parameter` / `parameterize`)**: `lib/parameter.scm` の 1 引数ラッパに加え、`build/ulisp_jit_combined.scm` で `compiler/helpers.scm:242` の 2 引数 `for-each` が `lib/list.scm` の可変長 `for-each` をシャドーイングし、`lib/eval.scm:2186` の `(for-each (lambda (p v) (p v)) params old-vals)`（3 引数）でアリティ不一致が発生していた。`make-parameter-1/2` の `case-lambda` 化と明示 `restore` ループ化で解消。
2. **`#495` (`char-numeric? #\x0E50`)**: `compiler/helpers.scm:23` の ASCII 専用 `(define (char-numeric? c) ...)` が `lib/char.scm` を上書きしていたため、`%compiler-char-numeric?` へリネーム分離。
3. **`#807`〜`#809` (`read-line`)**: `compiler/helpers.scm:18` の `(define (port-read-line p) (read-line p))` が `lib/port.scm` を上書きして相互無限再帰を起こしていたため削除。
4. **`#298`〜`#344` (`exp`/`log`/`tan`/`atan`/`angle`)**: `lib/math.scm` が `10^6` マイクロ秒整数で中間演算を行っていたため 6 桁目の丸め誤差が生じており、また `-0.0` の符号ビットが存在しなかった。`'neg-zero` 表現の導入と `10^12` 中間固定小数点演算（最終結果のみ `round-quotient ... 1000000`）への刷新で全 7 件がビット一致で解消。
5. **`#840` (`write` vs `write-shared`)**: `port-write` / `write` に循環専用 DFS スキャナ `%printer-build-cycle-label-map` を追加し、非循環 DAG では `#1=` を出力せず、循環構造でのみラベル出力・確実終了するよう分離。
6. **`#911` (`"\x03BB;"`)**: `eval.scm` / `bytecode_vm.scm` / `eval_in_language.scm` の `string-length` / `string-ref` を ASCII 高速パス＋UTF-8 スカラ値デコーダ（過長/サロゲート検査付き）へ移行。
7. **`#716` (`bytevector-append`)**: `compiler/helpers.scm` 内の `equal?` が `bytevector?` 比較分岐を欠いていたため追加。

### 3.2 `ulisp-cng`・`ulisp-vm` 固有の根本原因
- **`ulisp-vm` (`#59`, `#751`, `#759`, `#732`)**: 最大のバグは `ulisp/vm/bytecode_compiler.scm` `%vm-cstate-emit!` において `raw-vec` が 64 要素から 128 要素へ拡張 (`set-car! vec-box new-vec`) された後、`(vector-set! (car vec-box) pc val)` が AOT 最適化下で拡張前の 64 要素ベクタを再利用してしまい、インデックス 64 以降への境界外書込およびバイトコード欠損（`0` 残留／ヒープ破壊）を引き起こしていた点であった。`target-vec` 直接束縛で根本修正し、`procedure?` の `vm-closure?` 判定と `call/cc` 継続保護を加えて `923/923` 達成。
- **`ulisp-cng` (残 41 件)**: `run-cng-execute` セッション中に SSOT 評価器が必要な R7RS 機能（衛生マクロ、遅延ストリーム、`case-lambda`、ベクタリテラル、有理数除算、任意引数プリミティブ、継続付き例外）が含まれる場合に `*cng-ssot-session-sticky*` 付きで SSOT 評価器へ一貫フォールバックさせることで、`test_compile_and_go_interp` 等の W^X ネイティブ実行を損なわずに `923/923` 達成。

---

## 4. 実装ロードマップ実績 / Implementation Record

Target Branch: `feat/1063-improve-ulisp-jit-interpreter-r7rs-conformance`

- [x] **Phase R5-A**: ハーネス状態引継・`#495`・`#67`・`#840`・`#716`・`#732` 修正（`ulisp-jit`: 909 → 914/923）
- [x] **Phase R5-B**: IEEE-754 `10^12` 中間精度・`-0.0`・UTF-8 `string-ref`・`parameterize`/`read-line` 修正（`ulisp-jit` & `--no-jit`: 923/923 100% 達成）
- [x] **Phase R5-C**: `ulisp-cng` SSOT フォールバック＆セッション同期統合（`ulisp-cng`: 869 → 923/923 100% 達成）
- [x] **Phase R5-D**: `ulisp-vm` `%vm-cstate-emit!` OOB 修正・`call/cc` 保護・回帰テスト＆`Makefile` `--strict` CI ゲート統合（`ulisp-vm`: 908 → 923/923 100% 達成、全 4 モード 100% 一致）

---

## 5. 完了条件 / Success Criteria (DoD)

- [x] `python3 ulisp/tests/run_r7rs_jit_cng.py --include-vm --include-no-jit --strict` において、`bin/ulisp-jit`、`ulisp-jit --no-jit`、`bin/ulisp-cng`、`bin/ulisp-vm` の全 4 モードで全 923 ケース中 **923/923 PASS (100%)**・FAIL 0・ERROR 0・TIMEOUT 0 を達成し、4 モード間の差分が 0 件であること
- [x] [test_r7rs_conformance_regressions.scm](../../../ulisp/tests/test_r7rs_conformance_regressions.scm) に `#67`, `#495`, `#716`, `#840`, `#298`〜`#344`, `#911`, `#732`, `#59`, `#751`, `#759` の恒久回帰テストを追加し全 4 モード PASS すること
- [x] `make -C ulisp verify_zero_gauche lint_sexpr test_r7rs_jit_cng test_compile_and_go_interp test_unified_jit_toggle test_ieee754 test_char test_printer test_base_procedures test_stdlib check_scheme_no_diff` がエラー 0 件で PASS すること
- [x] `docs/` および `ulisp/` 内の修正ドキュメントにおいて絶対パスリンクが 0 件、相対リンク切れが 0 件であること

