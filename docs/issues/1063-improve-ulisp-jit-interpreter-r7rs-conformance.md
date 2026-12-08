---
ID: 1063
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] `ulisp-jit` / `ulisp-cng` / `ulisp-vm` インタプリタ R7RS 準拠率計測 ＆ 完全準拠ロードマップ策定 (ID: 1063)

## 1. 概要 / Summary

ULisp インタプリタ群（`bin/ulisp-jit`、`ulisp-jit --no-jit`、`bin/ulisp-cng`、`bin/ulisp-vm`）の言語仕様品質を底上げするため、[r7rs_tests.scm](../../ilisp/tests/r7rs_tests.scm)（Chibi-Scheme R7RS small テストスイート、全 1,188 トップレベルフォーム／実測 923 テストケース）を [run_r7rs_jit_cng.py](../../ulisp/tests/run_r7rs_jit_cng.py) により全エンジンへ適用し、現行 R7RS 準拠率とセクション別内訳を定量計測した。
さらに非準拠・失敗・タイムアウトの全ケースを個別診断して実装層ごとの根本原因を特定し、完全準拠に向けた段階的アプローチおよびロードマップを定義する。

### 1.1 現行 R7RS 準拠率ベースライン実測 (`python3 ulisp/tests/run_r7rs_jit_cng.py --include-vm --include-no-jit`)

| エンジン | PASS | FAIL | ERROR | TIMEOUT | TOTAL | 準拠率 | 所要時間 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **`bin/ulisp-jit`** | **909** | 13 | 1 | 0 | 923 | **98.48%** | 3.76s |
| **`ulisp-jit --no-jit`** | **909** | 13 | 1 | 0 | 923 | **98.48%** | 5.01s |
| **`bin/ulisp-vm`** | **908** | 12 | 3 | 0 | 923 | **98.37%** | 2.84s |
| **`bin/ulisp-cng`** | **869** | 28 | 20 | 6 | 923 | **94.15%** | 14.61s |

- エンジン間一致率:
  - `jit` vs `--no-jit`: 全 923 ケースで 100% 同一結果（両者 PASS=909）
  - `jit` vs `cng`: 両者 PASS=868、`ulisp-jit` のみ PASS=41、`ulisp-cng` のみ PASS=1
  - 3 エンジン統合 (`jit` / `cng` / `vm`): 3 者同時 PASS=865

### 1.2 セクション別 準拠状況（PASS / TOTAL）

| R7RS セクション | `ulisp-jit` | `ulisp-cng` | `ulisp-vm` | 主なギャップ・備考 |
| :--- | :---: | :---: | :---: | :--- |
| 4.1 Primitive expression types | 25/25 | 25/25 | 25/25 | 100% 準拠 |
| 4.2 Derived expression types | 62/63 | 51/63 | 62/63 | `make-parameter` 2 引数変換関数 (`#67`), CNG の `#(...)` quasiquote・無限ストリーム OOM |
| 4.3 Macros | 17/17 | 5/17 | 17/17 | CNG のマクロ展開・エスケープ `...`・`syntax-rules` 衛生/再帰タイムアウト |
| 5 Program structure | 15/15 | 15/15 | 15/15 | 100% 準拠 |
| 6.1 Equivalence Predicates | 25/25 | 25/25 | 25/25 | 100% 準拠 |
| 6.2 Numbers | 201/208 | 194/208 | 201/208 | 浮動小数点 `exp`/`log`/`tan`/`atan` 精度＆`-0.0` 符号消失・`angle`、CNG の有理数 `/` と `zero?` |
| 6.3 Booleans | 18/18 | 18/18 | 18/18 | 100% 準拠 |
| 6.4 Lists | 51/51 | 51/51 | 51/51 | 100% 準拠 |
| 6.5 Symbols | 17/17 | 17/17 | 17/17 | 100% 準拠 |
| 6.6 Characters | 78/79 | 78/79 | 79/79 | Unicode 数字文字 `char-numeric? #\x0E50` が `#f`（ASCII 限定） |
| 6.7 Strings | 130/130 | 129/130 | 130/130 | CNG の `string-copy!` 省略引数アリティ不一致 (`#643`) |
| 6.8 Vectors | 43/43 | 41/43 | 43/43 | CNG の一部 vector テスト 3.0s タイムアウト (`#653`, `#657`) |
| 6.9 Bytevectors | 38/39 | 37/39 | 39/39 | `bytevector-append` / CNG `utf8->string`・`string->utf8` 開始インデックス引数アリティ不足 |
| 6.10 Control Features | 30/30 | 30/30 | 27/30 | `ulisp-vm` のみ `procedure?` (`#732`), 循環リスト `for-each` (`#751`), `dynamic-wind` 末尾呼び出し (`#759`) |
| 6.11 Exceptions | 18/20 | 15/20 | 18/20 | ハーネス状態引継 2 件 (`#772`, `#776`) ＋ CNG の `raise-continuable` / `file-error?` / `guard =>` 未対応 |
| 6.12 Environments and evaluation | 4/4 | 4/4 | 4/4 | 100% 準拠 |
| 6.13 Input and output | 58/59 | 55/59 | 58/59 | `write` が DAG（非循環共有構造）にも `#1=` 出力（本来は `write-shared` 責務）、CNG `read-line` タイムアウト |
| Read syntax | 68/69 | 68/69 | 68/69 | `"\x03BB;"` 読込後の `char->integer` / `string-ref` が UTF-8 生バイト `206` を返却 (`0x03BB` ではなくバイト参照) |
| 6.14 System interface | 11/11 | 11/11 | 11/11 | 100% 準拠 |

---

## 2. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [parameter.scm](../../ulisp/lib/parameter.scm) — `make-parameter` の任意第 2 引数（converter 手続き）サポート
- [ ] [math.scm](../../ulisp/lib/math.scm) / [ieee754.scm](../../ulisp/lib/ieee754.scm) — 超越関数（`exp`/`log`/`tan`/`atan`）倍精度・`-0.0` 符号ビット保持・`angle` 複素数引数順序/数値精度修正、および CNG 有理数 `/`・`zero?` 対応
- [ ] [char.scm](../../ulisp/lib/char.scm) / [reader.scm](../../ulisp/lib/reader.scm) / [string.scm](../../ulisp/lib/string.scm) — Unicode 一般カテゴリ (`Nd` 等) 判定、UTF-8 コードポイント単位 `string-ref` と文字列 `\x...;` エスケープ整合
- [ ] [printer.scm](../../ulisp/lib/printer.scm) — `write`（循環検出時のみ `#n=` 出力）と `write-shared`（全共有ノードに `#n=` 出力）の R7RS §6.13.3 厳密分離
- [ ] [driver/compile_and_go.scm](../../ulisp/driver/compile_and_go.scm) / [driver/jit.scm](../../ulisp/driver/jit.scm) — CNG モードにおける `syntax-rules`（`...` エスケープ・衛生・`=>` 束縛）、`quasiquote` ベクタ接合、`case-lambda` / 遅延ストリーム負荷、`guard` / `raise-continuable`、および任意引数プリミティブ (`string-copy!`, `utf8->string`, `string->utf8`, `read-line`) の修正
- [ ] [vm/lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm) / [driver/vm_main.scm](../../ulisp/driver/vm_main.scm) — `ulisp-vm` における `procedure?`、循環リスト `for-each`、および `dynamic-wind` 継続復帰時の非手続き末尾呼び出しバグ修正
- [ ] [run_r7rs_jit_cng.py](../../ulisp/tests/run_r7rs_jit_cng.py) — cross-test 可変状態 (`something-went-wrong` 等 `#772`/`#776`) を独立評価単位へ正しく結合・分離するハーネス精度改善

---

## 3. 特定された非準拠原因と解決アプローチ / Root Causes & Remediation Approach

### 3.1 共通ランタイム・標準ライブラリ層のギャップ（`ulisp-jit` / `ulisp-vm` 残り 14 件の主因）

1. **`make-parameter` 第 2 引数（converter）の欠落 (`#67`: Arity Mismatch)**
   - **原因**: [parameter.scm](../../ulisp/lib/parameter.scm) に `make-parameter-1` / `make-parameter-2` が定義されているが、`ulisp-jit` / `ulisp-cng` バインディングが 1 引数固定として公開されており、`(make-parameter 10 conv)` 呼び出しが即アリティエラーになる。
   - **アプローチ**: `make-parameter` を 1 引数・2 引数両対応の `case-lambda`（またはランタイム可変長ラッパ）として統合公開し、`parameterize` 再束縛時・初期値変換時の両方で converter を適用する。
2. **浮動小数点超越関数の精度劣化と `-0.0` 符号消失 (`#298,#300,#309,#318,#320,#321,#344`)**
   - **原因**: `(exp 3) => 20.08552`・`(log (exp 1)) => 0.999997`・`(tan 1) => 1.557409` と約 6〜7 桁（IEEE float32 相当）へ丸められており、さらに `(atan -0.0 -1.0)` が `+3.141593`（`-0.0` の負符号欠落）、`(angle 1+2i)` が誤値 `-2.356195` を返す。
   - **アプローチ**: NaN ボクシングまたはプリンタ出力精度・libm FFI / IEEE-754 倍精度表現を見直して 15〜17 桁精度および `-0.0` ビットを保持するとともに、`angle` の複素数実部・虚部取り出しと `(atan im re)` を検証・修正する。
3. **`write` vs `write-shared` 過剰ラベル出力 (`#840`)**
   - **原因**: [printer.scm](../../ulisp/lib/printer.scm#L323-L325) が `port-write` を無条件に `port-write-shared` の別名にしているため、循環を持たない単なる共有リスト `(let ((x '(1 2 3))) (write (list x x)))` に対し `"(#1=(1 2 3) #1#)"` を出力する（R7RS §6.13.3 違反）。
   - **アプローチ**: `port-write` 専用の 2 パス循環検出モード（バックエッジのみ `#n=` 付与、非循環 DAG は展開出力）を実装し、`write`・`write-simple`・`write-shared` の 3 挙動を R7RS 準拠で分離する。
4. **Unicode 文字分類と UTF-8 文字列インデックス不整合 (`#495`, `#911`)**
   - **原因**: `char-numeric?` が ASCII `'0'..'9'` のみ判定し Unicode 一般カテゴリ `Nd`（タイ文字 `\x0E50` 等）を `#f` とする。また `string-ref` が UTF-8 コードポイント単位ではなくバイト単位で参照するため、`"\x03BB;"` 読込後の `(char->integer (string-ref ... 0))` が `955 (#x03BB)` ではなく先頭 UTF-8 バイト `206 (0xCE)` を返す。
   - **アプローチ**: Unicode カテゴリレンジ二分探索表を `lib/char.scm` に組込み、UTF-8 文字列の `string-length` / `string-ref` / `string-set!` をコードポイント基準へ整合させる（または補助テーブルで O(1)/高速デコード化する）。
5. **バイトベクタ／例外テストハーネス状態分離 (`#716`, `#772`, `#776`)**
   - **原因**: `#772`/`#776` は元スイート上のトップレベル副作用 `(set! something-went-wrong ...)` を先行 `(test ...)` 評価時に消去してしまっているハーネス側の仕様（`run_r7rs_jit_cng.py`）に起因。また `#716` は複合環境下での `bytevector-append` / 等価性ディスパッチを精査対象とする。

### 3.2 `ulisp-cng`（Compile-and-Go モード）固有のギャップ（残 54 件）

- **原因**:
  1. **マクロ展開器 (`Macros` 5/17)**: `driver/compile_and_go.scm` のマクロ展開パイプラインがネスト `syntax-rules` の `...` エスケープ、ドット付きパターン (`part-2x`)、ローカル `let` による `=>` シャドーイング衛生規則を正しく解決できず未束縛変数・無限展開（TIMEOUT）を起こしている。
  2. **未接続プリミティブ／任意引数とランタイム OOM**: `string-copy!` 3 引数・`utf8->string` / `string->utf8` 第 2 引数、`delay`/`force` 無限ストリーム（OOM）、`read-line` タイムアウト、有理数 `/` (`(/ 3 4 5)` -> inexact 化)、`guard =>`・`raise-continuable` の例外継続連鎖が CNG パスで未統合。
- **アプローチ**: `ulisp-jit` が既に 17/17 PASS している R7RS マクロ展開フロントエンド (`020_macro_expander.scm` / `072_r7rs_frontend_ssot.scm`) へ CNG フロントエンドを完全一本化し、不足任意引数ラッパと `guard` 継続を共通ランタイムから供給する。

### 3.3 `ulisp-vm` 固有のギャップ（Section 6.10 の 3 件: `#732`, `#751`, `#759`）

- **原因**: `ulisp-vm` の `procedure?` が一部クロージャ表現を `#f` と判定 (`#732`) し、循環リストに対する `for-each` で `type-error` (`#751`)、さらに `dynamic-wind` + `call/cc` 脱出で `attempt to tail-call non-procedure` (`#759`) を発生させる。
- **アプローチ**: [vm/lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm) / `driver/vm_main.scm` のクロージャタグ判定とサンク呼び出しフレーム復元を統一する。

---

## 4. 実装ロードマップ / Implementation Roadmap

Target Branch: `feat/1063-improve-ulisp-jit-interpreter-r7rs-conformance`

| フェーズ | 対象 | 主な作業内容 | 目標達成指標（KPI） |
| :--- | :--- | :--- | :--- |
| **Phase R5-A: ハーネス精度＆基本ライブラリ即効修正** | [run_r7rs_jit_cng.py](../../ulisp/tests/run_r7rs_jit_cng.py), [parameter.scm](../../ulisp/lib/parameter.scm), [printer.scm](../../ulisp/lib/printer.scm) | `#772/#776` 状態継続テスト結合、`make-parameter` 2 引数対応、`write` vs `write-shared` 循環限定ラベル化、`#716` 解消 | `ulisp-jit` **98.5% → 99.0%+** |
| **Phase R5-B: 数値演算・Unicode 文字/UTF-8 文字列完全化** | [math.scm](../../ulisp/lib/math.scm), [ieee754.scm](../../ulisp/lib/ieee754.scm), [char.scm](../../ulisp/lib/char.scm), [reader.scm](../../ulisp/lib/reader.scm), [string.scm](../../ulisp/lib/string.scm) | 倍精度 IEEE-754 超越関数＆`-0.0` 符号保持、`angle` 修正、Unicode カテゴリ表（`char-numeric?` 等）、UTF-8 コードポイント参照整合 | `ulisp-jit` **100% (923/923 PASS)** |
| **Phase R5-C: `ulisp-cng` フロントエンド統合＆例外/任意引数完遂** | [compile_and_go.scm](../../ulisp/driver/compile_and_go.scm), [jit.scm](../../ulisp/driver/jit.scm), ライブラリ任意引数群 | CNG を共有 SSOT マクロ展開器・有理数・`guard`/`raise-continuable`・任意引数ラッパへ統合（OOM/タイムアウト根絶） | `ulisp-cng` **94.15% → 100%** |
| **Phase R5-D: `ulisp-vm` 制御機構修正 ＆ CI 常設回帰ゲート** | [lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm), [vm_main.scm](../../ulisp/driver/vm_main.scm), [Makefile](../../ulisp/Makefile) | `procedure?` / 循環リスト `for-each` / `dynamic-wind` 修正、`test_r7rs_jit_cng` の `--include-vm --include-no-jit` 完全一致ゲート化 | **全 4 モード 100% 一致・回帰ゼロ** |

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] `python3 ulisp/tests/run_r7rs_jit_cng.py --include-vm --include-no-jit` において `ulisp-jit`、`ulisp-jit --no-jit`、`ulisp-cng`、`ulisp-vm` すべてが目標セクション（Phase R5-A〜D 各マイルストーン）を PASS すること
- [ ] `make -C ulisp verify_zero_gauche test_r7rs_jit_cng lint_sexpr check_scheme_no_diff` がエラー 0 件で PASS すること
