---
ID: 996
種別: Feature
優先度: High
ステータス: Closed
完了日: 2026-12-01
---

# [FEAT/ENH] Self-DAST 品質ゲート：PEG 文法反転ファジング・真の 3 重差分オラクル（Now 評価 × LIR Shadow VM × Native ELF）接続・構造認識型 AST Shrinking の実装 (ID: 996)

## 1. 概要 / Summary

### 事前調査で判明した現状とギャップ

1. **`run-triple-differential-oracle` の実質 2 経路限定（LIR Shadow VM・Native ELF 未接続）**:
   - 現行の [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm)（3395行付近）内の `run-triple-differential-oracle` は、「① Now 評価器 (`eval-with-now-oracle-opt`)」と「残余 ANF 評価 (`eval-residual-anf-expr` on `stage-poly-lower`)」の 2 経路比較に留まっている。
   - **② LIR Reference VM**（[lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm) 上の Issue [#962](962-implement-lir-vm-shadow-memory-for-heap-oob-uaf-and-double-free.md) シャドウメモリ＋ [#964](964-unify-vm-and-sanitizer-checks-via-define-mem-check.md) `define-mem-check`＋ [#997](997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md) 2 層 `%poison`/`%ub` 厳格検査・Fuel 上限）や、**③ ネイティブ x86-64 ELF 実行**（`Pass 140` + `Pass 144` `assemble-and-build-elf` / `-O0`・`-O2`）と接続されておらず、下位 LIR・コード生成層でのサイレントバグや境界チェック脱落を自動捕捉できない。
2. **全 15 本の `.peg` 文法に対する文法反転ファザー未整備**:
   - リポジトリには 15 本の PEG 文法（[c99.peg](../../../tools/grammars/c99.peg)、[peg_meta.peg](../../../tools/grammars/peg_meta.peg)、[calc.peg](../../../tools/grammars/calc.peg)、`sql_*.peg` 5 本、[graph_query.peg](../../../tools/grammars/graph_query.peg)、[search_query.peg](../../../tools/grammars/search_query.peg)、[yaml_frontmatter.peg](../../../tools/grammars/yaml_frontmatter.peg)、[bibtex.peg](../../../tools/grammars/bibtex.peg)、[turtle.peg](../../../tools/grammars/turtle.peg)、[pdf_cmap.peg](../../../tools/grammars/pdf_cmap.peg)、[cti_ql.peg](../../../ulisp/workbench/examples/cti_ql.peg)）が存在し、`parse-peg-grammar` で `<peg-grammar-def>` AST（[ast.scm](../../../ulisp/peg/compiler/ast.scm)）へ解析できるが、この AST を反転走査して境界入力・深層ネスト・不正入力・意味保存メタモルフィック変異を生成する `ulisp/peg/fuzzer.scm` が未実装である。
   - 左再帰・相互再帰・否定先読み (`!e`) を含む文法では、非終端記号ごとの最小終端導出高さ（`min-height`）事前計算なしに単純ランダム展開すると CWE-400 無限再帰や失敗連発が起きる。
3. **構造認識型 Shrinker の欠如**:
   - [test_stage_oracle.scm](../../../ulisp/tests/test_stage_oracle.scm) や [fuzz_lir_differential.scm](../../../ulisp/tests/fuzz_lir_differential.scm) で異常入力が検出されても、巨大な入力や不要宣言を削ぎ落として最小再現ケース（Minimal Reproducer）へ縮約する `ulisp/tests/shrinker.scm` が存在しない。

本 Issue では、**シード付き PEG 文法反転ファザー**・**① Now/参照意味論 × ② 厳格検査 LIR Shadow VM × ③ Native ELF の真の 3 重差分オラクル**・**構造認識型 Shrinker** を統合し、高速スモークゲート（`make test` 内）＋深層 `/goal` ファズの両面からサイレントバグを自動検出・最小化できるようにする。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-21 (ステージ多相メタコンパイラ & 二村射影設計)](../../designs/DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)
  - [DSN-33-24 (二村射影 Scheme インタプリタ合成設計)](../../designs/DSN-33-24-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [DSN-33-42 (LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [943-verify-and-extend-lir-vm-as-checked-c99-interpreter.md](943-verify-and-extend-lir-vm-as-checked-c99-interpreter.md)
  - [962-implement-lir-vm-shadow-memory-for-heap-oob-uaf-and-double-free.md](962-implement-lir-vm-shadow-memory-for-heap-oob-uaf-and-double-free.md)
  - [964-unify-vm-and-sanitizer-checks-via-define-mem-check.md](964-unify-vm-and-sanitizer-checks-via-define-mem-check.md)
  - [997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md](997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md)
  - [995-unify-modular-pure-bootstrap-and-elf-fixpoint-gate.md](../995-unify-modular-pure-bootstrap-and-elf-fixpoint-gate.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] `ulisp/peg/fuzzer.scm`（新規作成：最小導出高さ解析付き PEG 文法反転ジェネレータ、`valid`/`boundary`/`chaos`/`metamorphic` 4 戦略、決定論的シード PRNG）
- [x] `ulisp/tests/shrinker.scm`（新規作成：部分木置換・`ddmin` リスト二分割・スカラー二分探索による構造認識型 Shrinker）
- [x] [ast.scm](../../../ulisp/peg/compiler/ast.scm) / [parser.scm](../../../ulisp/peg/compiler/parser.scm) / [peg.scm](../../../ulisp/peg.scm)（全 14 種 `<peg-*-expr>` AST 走査補助と文法ローダ連携）
- [x] [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm)（`run-true-triple-differential-oracle` の追加・既存 `run-triple-differential-oracle` 互換維持）
- [x] [lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm)（DAST オラクル ② 向け統合ラッパ `eval-lir-dast-oracle`：Shadow Memory + `define-mem-check` + `vm-strict-ub?` + Fuel 上限の統合判定）
- [x] [144_backend_x86_elf.scm](../../../ulisp/backend/144_backend_x86_elf.scm) / [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm)（オラクル ③ の Native ELF 生成・実行連携）
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm) / [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm)（必要な公開 `(!extern ...)` 宣言追加）
- [x] [test_stage_oracle.scm](../../../ulisp/tests/test_stage_oracle.scm) / [fuzz_lir_differential.scm](../../../ulisp/tests/fuzz_lir_differential.scm) / `ulisp/tests/test_self_dast.scm`（新規統合テスト：15 文法ファズ・真の 3 重オラクル・バグ注入検出力・Shrinker 最小化検証）
- [x] [peg_meta.peg](../../../tools/grammars/peg_meta.peg) / [c99.peg](../../../tools/grammars/c99.peg) / [cti_ql.peg](../../../ulisp/workbench/examples/cti_ql.peg)（および `tools/grammars/*.peg` 全 15 文法対象）
- [x] [Makefile](../../../ulisp/Makefile) / [lint_sexpr.py](../../../ulisp/scripts/lint_sexpr.py)（高速ゲート `test_self_dast_smoke` の `test` 組込、深層キャンペーン用 `fuzz_self_dast_deep` 追加、リント対象登録）

---

## 4. 脅威モデルとセキュリティ要件 / Threat Model & Security Requirements

| 脅威 ID | 脅威カテゴリ・攻撃経路 | 緩和策・設計要件 |
| :--- | :--- | :--- |
| **THREAT-996-1** | **再帰 PEG 規則・Shrinker ループによる無限生成 / コンパイルハング**（CWE-400：相互再帰非終端記号の無制限展開や Shrinking 非収束） | 非終端記号ごとの最小終端導出高さ（`min-height`）を不動点計算で事前算出し、深さ予算残量が少ない時は最小高さの選択肢のみを選択する。生成・VM 実行・Shrinker（例: 最大 500 ステップ）のすべてに厳格な Fuel 上限を強制する。 |
| **THREAT-996-2** | **オラクル ③ Native ELF 実行時のホスト汚染・任意システムコール・一時パス侵入**（CWE-22 / CWE-78） | DAST 生成コードは純粋計算・サンドボックス内ヒープ/配列演算（外部 I/O・任意 `%syscall` 禁止）へ制約し、一時 ELF 出力先は `ulisp/build/dast_tmp/` 固定＋厳格ファイル名検証＋実行終了後の自動削除を徹底する。 |
| **THREAT-996-3** | **未定義動作 (UB) 領域での誤検知・境界チェック脱落の見逃し**（#997 精錬関係違反） | `#997` `lir-vm-refines?` の原則に従い、①/② が具象正常終了した場合は **① == ② == ③（終了コード・戻り値）完全一致** を要求する。②（Shadow VM + `define-mem-check`）が範囲外アクセス・UAF・ゼロ除算 UB を検出した場合は `-fsanitize=bounds` 有効時の ③ でもトラップ一致することを検証する（チェックが剥がれていればバグとして報告）。 |
| **THREAT-996-4** | **乱数ファズの非再現性**（発見されたバグが再実行で再現しない問題） | すべての生成・変異を決定的 LCG PRNG シードで駆動し、不一致発生時はシード値・戦略名・元入力・Shrink 後最小再現ケース・3 経路出力をレポートする。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/996-implement-self-dast-peg-fuzzing-triple-oracle-and-shrinking`

> **セルフホスト・ポータブル実行制約**: 新規 `.scm` はすべてローカル `set!` 禁止（状態は `(cons init '())` ボックス）、可変長ドット引数および 7 引数以上の `case-lambda` 禁止、2 引数以外の `+`/`*` 禁止、`lint_sexpr.py` ゼロエラーを遵守する。

1. **Step 1: 最小導出高さ付き PEG 文法反転ファザー (`ulisp/peg/fuzzer.scm`) の実装**
   - 決定論的ボックス化 PRNG（`make-peg-rng`, `peg-rng-next!`, `peg-rng-range!`）と `min-height` 不動点解析器 `peg-compute-grammar-min-heights` を実装する（<peg-grammar-def> 内の `<peg-rule-def>` を走査し、`lit`/`regex`/`char-class`/`any-char`/`empty` は高さ 0、合成ノードは子高さの和/最小値として収束させる）。
   - 全 14 種の AST ノード（`lit`, `regex`, `char-class`, `char-class-inv`, `any-char`, `cut`, `line-start`, `seq`, `choice`, `repeat`, `opt`, `pred` `&`/`!`, `gather+`/`gather*`, `rule-ref`, `named`, `action`）に対する反転生成器 `peg-fuzz-generate` を実装する（否定先読み `!e` 遭遇時は生成片をパーサで仮検査し一致しない代替を選び直す）。
   - 4 つの生成・変異モードを実装する：
     - `valid`: 開始規則から設定深さ・Fuel 内で構文正当なテキストを生成（C99 算術・分岐・配列関数や CTI-QL クエリ等）。
     - `boundary`: 極端な長さ（0・1・上限境界）、整数極値、`int/unsigned` 境界、深層ネスト（深さ 32〜64）を集中生成。
     - `chaos`: 既存 `.peg` 生成入力に対するランダム削除・置換・バイト反転・NUL/UTF-8 境界挿入（全 15 文法パーサの耐性・非クラッシュ検査）。
     - `metamorphic`: AST レベルの等価変換（デッドブランチ `if (0)` 挿入、恒等演算 `(+ x 0)`・`(* x 1)`、Stage-Poly `stage-now`/`stage-later`/`stage-lift` 分割変更、`for` ループ展開等）によるメタモルフィックペア生成。

2. **Step 2: 真の 3 重差分オラクル（① Now/参照意味論 × ② LIR Shadow VM × ③ Native ELF）の接続**
   - [lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm) に `eval-lir-dast-oracle` を追加し、`vm-set-strict-ub! #t`（#997）、Shadow Memory 初期化（#962）、`define-mem-check` トラップ収集（#964）、決定論的 Fuel 上限を有効化した単一呼び出しから正規化結果 `(list status value trap-tag steps)` を返す。
   - [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) の既存 2 引数 `(run-triple-differential-oracle expr env)` は [test_stage_oracle.scm](../../../ulisp/tests/test_stage_oracle.scm) との後方互換を維持しつつ、新たに **`run-true-triple-differential-oracle`**（Scheme/Stage-Poly AST 向けおよび C99 プログラム文字列向けの 2 エントリ）を実装する：
     - **Leg ① (Reference / Now Evaluator)**: `eval-with-now-oracle-opt`（C99 向けには `-O0` 未最適化リファレンス実行または意味論参照値）で参照結果を取得。
     - **Leg ② (Checked LIR Shadow VM)**: 共通 LIR へコンパイルしたプログラムを `eval-lir-dast-oracle`（Shadow Memory + `define-mem-check` + Strict UB）で実行。
     - **Leg ③ (Native x86-64 ELF)**: `Pass 140` + `Pass 144`（または `bin/ulisp-boot` / `bin/ulisp-cc` `-O2`）で `ulisp/build/dast_tmp/` に静的 ELF を生成・実行し終了コード/出力とシグナル/トラップを取得。
     - 3 経路の正規化結果が完全一致（または `src` が UB トラップかつ `-fsanitize=bounds` 下で ③ も一致）しない場合、詳細な不一致レコード（シード・各経路の結果・LIR/IR ダンプ）を返す。

3. **Step 3: 構造認識型 AST / トークンデルタ Shrinker (`ulisp/tests/shrinker.scm`) の実装**
   - `shrink-failing-case`（引数: `(failing-input fail-predicate? valid-predicate? max-steps)`）を以下の 3 段階で単調最小化する：
     1. **Subtree Reduction (`shrink-sexpr`)**: 複合 S 式ノードを定数 (`0`, `1`, `#f`, `""`)・空 `begin`・または直接の子要素（`if` の片側分岐、`let` の本体など）へ置換し、なお `valid-predicate?` と `fail-predicate?` を満たす最小木へ縮約。
     2. **List Bisection (`shrink-ddmin-list`)**: 宣言列・文リスト・LIR 命令列に対して 2 分割デルタデバッグ（`ddmin`）を適用し、問題に無関係な関数や文を `O(k log N)` 試行で除去。
     3. **Scalar Magnitude Shrinking**: 残存整数リテラルを 0 方向へ二分探索・1 ずつ縮小し、最小境界値（例: `65536 -> 32`, `-2147483648 -> -1`）を特定。
   - 全ステップは `max-steps` 上限（既定 500）で停止保証し、縮小前後で必ず「サイズ単調減少」かつ「失敗再現性 100% 維持」を確認する。

4. **Step 4: バグ注入自己検証テスト・全 15 文法スモークゲート・Makefile 統合**
   - `ulisp/tests/test_self_dast.scm` を新設し、以下をテストする：
     - **15 文法反転・カオス耐性テスト**: `tools/grammars/*.peg`（14 本）および `ulisp/workbench/examples/cti_ql.peg` の全 15 文法をパースし、各文法について `valid` / `boundary` / `chaos` 入力を決定論的シードで生成・再パースさせ、パーサがクラッシュ・ハングせず終了し、`valid` 生成物は対応パーサに受理されること。
     - **真の 3 重オラクル（①×②×③）一致テスト**: Stage-Poly 式および C99 数値/配列ループプログラム（metamorphic 変異含む）が ① == ② == ③ で全件一致すること。
     - **バグ注入＋自動 Shrinking 実証テスト（2 系統）**:
       1. 擬似最適化パスで `x * 2` を `x * 3` に誤変換するサイレントバグを注入 → 3 重オラクル（① == ② != ③）が 100% 検出し、`shrink-failing-case` が大きな入力から最小再現式へ自動縮約することを検証。
       2. 擬似的に配列境界チェックを剥がした C99 LIR/サニタイザ欠落を注入 → Leg ②（Shadow VM `#962`/`#964`）が OOB トラップを検出しつつチェック欠落 Leg ③ との不整合を 100% 検知することを検証。
   - [Makefile](../../../ulisp/Makefile) に高速スモークターゲット `test_self_dast_smoke`（`make -C ulisp test` へ組込、数秒以内）と深層ファズキャンペーンターゲット `fuzz_self_dast_deep` を追加し、`fuzzer.scm` / `shrinker.scm` / `test_self_dast.scm` を `lint_sexpr` へ登録する。

5. **Step 5: Lint・3-Stage ブートストラップ・回帰検証**
   - `python3 ulisp/scripts/lint_sexpr.py`（全対象 `.scm` エラー 0 件）、`make -C ulisp test_self_dast_smoke test_stage_oracle`、`make -C ulisp bootstrap`（`Stage 2 == Stage 3`）、`make -C ulisp test`、およびルート品質ゲートをすべて PASS させる。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `ulisp/peg/fuzzer.scm` が全 15 本の `.peg` 文法（`c99.peg`・`peg_meta.peg`・`cti_ql.peg` 等）から `min-height`・Fuel 制御・決定論的シード付きで `valid`/`boundary`/`chaos`/`metamorphic` 入力を生成でき、全パーサがクラッシュ・ハング 0 件で耐えること。
- [x] `run-true-triple-differential-oracle`（① Now 参照評価 × ② 厳格検査 LIR Shadow VM [`#962`/`#964`/`#997`] × ③ Native x86-64 ELF）が接続され、正常・メタモルフィックプログラムで 100% 一致し、意図的サイレントバグ注入・境界チェック脱落を 100% 検出すること。
- [x] `ulisp/tests/shrinker.scm` が不一致を検出した非最小ケースを入力より厳密に小さい最小再現ケースへ自動縮約できること。
- [x] `make -C ulisp test_self_dast_smoke`（`make -C ulisp test` に統合済み）および深層スモーク実行が 0 クラッシュ・0 不一致で PASS すること。
- [x] `lint_sexpr.py` 0 エラー、`make -C ulisp bootstrap`（`Stage 2 == Stage 3` ビット一致）、`make -C ulisp test`、ルート品質ゲート（`make check_format`, `make static_analysis`, `make py_compile`, 絶対パスリンク 0 件）がすべて PASS すること。
