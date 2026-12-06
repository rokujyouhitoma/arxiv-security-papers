# Issue #1006: DSN-33-43 Phase I4-1: ステージ多相・FrameDescriptor 対応 Scheme サブセット評価器および S式 PEG 文法の整備

- **ID**: 1006
- **Status**: Closed (2026-12-06)
- **Type**: Feature
- **Priority**: High
- **Target Branch**: `feat/1006-implement-scheme-subset-interpreter-and-peg-grammar`
- **Created**: 2026-12-06
- **Updated**: 2026-12-06

---

## 1. 概要 / Summary

[`DSN-33-43`](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)（3方式統合・二村射影 Scheme インタプリタ自動生成アーキテクチャ）の実証フェーズ **Phase I4-1** として、ケースA（コンパイラ関手合成）・ケースB（メタトレーシング JIT）・ケースC（4値 BTA + Stage-Poly オフライン部分評価 & Direct Cogen `--cogen`）・および四重差分オラクル（[`#1007`](../1007-integrate-case-a-compositional-scheme-interpreter.md)〜[`#1011`](../1011-verify-futamura-triad-security-defenses-and-sync-docs.md)）の共通土台となる次の 2 つのコア成果物を新規整備する。

1. **ステージ多相・`FrameDescriptor` 対応 Scheme サブセット評価器**（[`scheme_interp.scm`](../../../ulisp/workbench/scheme_interp.scm)）:
   - `ulisp/workbench/frame.scm` の `<guest-frame-descriptor>`（`gfd-lookup-slot` / `gfd-emit-slot-ref` / `gfd-emit-slot-set!` 等）および `ulisp/compiler/eval_in_language.scm` のステージ多相ディスパッチ（`eval-in-stage`）に完全対応する。
   - 従来の連想リスト環境 `assq`（$O(N)$ 線形探索）を廃止し、静的束縛名から 0 始まりスロット番号へコンパイル時 (`Now`) に解決して $O(1)$ フレーム配列参照（`vector-ref` / `%slot-ref`）へ平坦化する。
   - コア構文（定数, `quote`, `if`, `begin`, `let`, `let*`, `letrec`, `set!`, `lambda`, `cond`, `and`, `or`, `define`, プリミティブ演算, 手続適用）を統一ルールとして記述し、`derive-cogen-compiler`（[`cogen.scm`](../../../ulisp/workbench/cogen.scm)）および `stage-poly-lower`（ケースC 第1〜第3二村射影）双方への入力正本とする。
2. **`--cogen` 用 S式 PEG 文法仕様**（[`scheme_s_expr.peg`](../../../tools/grammars/scheme_s_expr.peg)）:
   - ULisp PEG エンジンおよび `--cogen --interpreter=workbench/scheme_interp.scm --grammar=tools/grammars/scheme_s_expr.peg` で静的パーサー／スタンドアロン Scheme コンパイラ CLI を自動生成可能な S 式文法を定義する。
   - 整数・実数（任意符号付き）、真偽値（`#t` / `#f`）、エスケープ付き文字列リテラル、R7RS 識別子、クォート略記（`'x`, `` `x ``, `,x`, `,@x`）、ドットペア `(a . b)`、ベクタ `#(...)`、ネストリスト、行コメント `;...` および空白処理を含め、左再帰・指数的バックトラックを排除した線形 PEG 文法として構築する。

---

## 2. トレーサビリティ / Traceability

| 種別 | 参照ドキュメント / Issue | 関連内容 |
|---|---|---|
| 親統合仕様 | [DSN-33-43 (3方式統合・二村射影アーキテクチャ)](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) | §5.1（4値 BTA + Stage-Poly）、§5.2（`FrameDescriptor` $O(1)$ 平坦化）、§5.4（`--cogen` 閉路）、§7（脅威モデル）、§8.1〜§8.2（Phase I4-1 / 品質ゲート） |
| 全体親仕様 | [DSN-33 (ULisp 包括設計仕様書)](../../designs/DSN-33-ulisp_underlying_x86_native_aot_compiler_architecture_specification.md) | Tagged Pointer / NaN-Boxing 表現・LIR 実行環境 |
| Stage-Poly 基盤 | [DSN-33-21 (ステージ多相メタコンパイラ設計)](../../designs/DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md) | 4値 BTA 束・CSP 越境検証（`stage-csp-error`）・CTFE 燃料バウンド（`*ctfe-default-step-limit*`） |
| Workbench 基盤 | [DSN-33-22 (言語ワークベンチ & ゲストランタイム)](../../designs/DSN-33-22-ulisp_language_workbench_interpreter_generator_and_guest_runtime_architecture.md) | `<guest-frame-descriptor>`、`derive-cogen-compiler`、`synthesize-compiler-cli-source` |
| 既存基盤実装 | [`frame.scm`](../../../ulisp/workbench/frame.scm), [`cogen.scm`](../../../ulisp/workbench/cogen.scm), [`eval_in_language.scm`](../../../ulisp/compiler/eval_in_language.scm) | `make-guest-frame-descriptor`, `lower-guest-env-to-frame`, `eval-in-stage` 契約 |
| PEG 参考文法 | [`calc.peg`](../../../tools/grammars/calc.peg), [`peg_meta.peg`](../../../tools/grammars/peg_meta.peg) | ULisp PEG 構文・決定論的アクション規約 |
| 後続 Phase I4 Issue | [#1007](../1007-integrate-case-a-compositional-scheme-interpreter.md), [#1008](../1008-integrate-case-b-meta-tracing-jit-scheme-interpreter.md), [#1009](../1009-integrate-case-c-offline-pe-and-direct-cogen-cycle.md), [#1010](../1010-implement-quadruple-futamura-oracle-and-metamorphic-tests.md), [#1011](../1011-verify-futamura-triad-security-defenses-and-sync-docs.md) | Case A/B/C 接続、四重オラクル、セキュリティ証明、台帳同期の直接依存元 |

---

## 3. 全 16 大スペシャリストエージェント統合レビュー / Governance Review

[`.agents/AGENTS.md`](../../../.agents/AGENTS.md) §1 に基づき、PM 主導のもと全 16 名の専門エージェントによる設計レビューを実施し、Phase I4-1 の設計制約を確定した。

| # | エージェント | 設計観点・指摘事項および採用方針 |
|---:|---|---|
| 1 | **Project Manager (PM)** | `#1007`〜`#1011` 全後続フェーズの共通入力となるブロッキング依存タスクとして最優先管理。4 フェーズ計画・明示的 DoD と依存境界を承認。 |
| 2 | **Information Security Specialist** | `eval`・任意プリミティブ呼び出しの許可リスト固定（ホワイトリスト外操作の拒否）、`--cogen` パス検証（`cogen-validate-path` / `cogen-validate-output-path`）、燃料・深度制限（CWE-400）および CSP 越境チェック（CWE-94/95）を必須設計。 |
| 3 | **Systems Architect** | `scheme_interp.scm` が `Now` 実行・`stage-poly-lower`・`derive-cogen-compiler` の単一正本 (SSOT) となるよう、純粋データ駆動のルール記述と `frame.scm` スロット API 分離を設計。 |
| 4 | **Software Quality Assurance Specialist** | 構文境界テスト（ドットペア、ベクタ、コメント、未閉じ括弧・文字列エラー）、スロット解決・シャドウイング・ミュータブル `set!`、Direct Cogen 出力と `scheme-interp-eval` の完全一致テストを [`test_scheme_subset_interp.scm`](../../../ulisp/tests/test_scheme_subset_interp.scm) に義務化。 |
| 5 | **Database / Data Infrastructure Specialist** | `<guest-frame-descriptor>` のスロット表（変数名 → `slot-idx`、エスケープビットマスク）と `scheme-interp-stage-specialize` メタデータの欠落ゼロを要求。 |
| 6 | **Network Specialist** | `scheme_s_expr.peg` および評価器は外部ネットワーク接続・外部プロセス起動を一切行わず（Zero Shell Invocation）、完全自己完結で動作することを保証。 |
| 7 | **IT Specialist (NLP & Info Retrieval)** | S 式 PEG 文法のトークン化（空白・コメントスキップ `ws`、数値・文字列・識別子・記号境界の明確化）において、先読み否定・順序選択により曖昧性ゼロかつ線形パースを達成。 |
| 8 | **IT Strategist** | 連想リスト探索排除によりインタプリタのベースライン実行コストを削減し、後続の Case C 第1・第2二村射影実証への明確な比較基準を確立。 |
| 9 | **IT Service Manager** | 未定義変数参照・アリティ不一致・未サポート構文に対して構造化エラー（`make-scheme-interp-error`）を送出し可観測性を担保。 |
| 10 | **Embedded Systems Specialist** | フリースタンディング／小メモリ環境でも動くよう、フレーム割当は固定長ベクタ＋整数インデックス参照のみで完結し、不必要なアロケーションを抑制。 |
| 11 | **Systems Auditor** | すべての `.scm` ファイルが `make lint_sexpr`・ULisp セルフホスト制限・R7RS トレース性を満たすことを監査ゲート化。 |
| 12 | **UI/UX & Documentation Designer** | PEG 生成エラー時の識別子境界および本 Issue 内のデータフロー図の視認性を明確化。 |
| 13 | **Education Specialist** | 4値 BTA における `Now`（構文分類・スロット番号解決）と `Later`（フレーム値読み書き・プリミティブ演算）の境界をコードとテストケースで明確化。 |
| 14 | **Software Development (SWD)** | ULisp セルフホスト制限（ローカル `set!` 禁止・2 引数 `+`/`-`/`*`/`append` 限定）を 100% 遵守し、既存 `frame.scm` / `cogen.scm` ヘルパーを再利用。 |
| 15 | **Application Specialist (APS)** | Phase I4-2/I4-3/I4-4 (`#1007`〜`#1009`) がそのまま読み込んで計装・部分評価・Cogen できるシンプルなトップレベルエントリポイント設計（`scheme-interp-eval`, `scheme-interp-compile-with-gfd`, `make-scheme-cogen-interp-spec`）を提供。 |
| 16 | **IT Specialist (Programming Languages & Compilers / PLC)** | レキシカルスコープの静的スロット割り当て時、エスケープクロージャ（外側の変数をキャプチャする `lambda` や `letrec`）および可変束縛（`set!`）の健全性を `gfd-mark-escape!` + エスケープボックスセルおよび呼出毎フレームコピーで保証。 |

---

## 4. 脅威モデリングと安全性要件 / Threat Model & Safety Requirements

| Threat ID | 脅威 / リスク内容 | 影響 | 対策・不変条件 (Invariant / Mitigation) |
|---|---|---|---|
| **THREAT-1006-1** | **特権演算・任意ホストコード実行 (CWE-94 / 95)**: ゲスト評価器内のプリミティブディスパッチがホスト `eval` や危険プリミティブ（I/O、ポート、ファイル削除）を実行するリスク。 | ホスト環境侵害 | `*scheme-interp-allowed-prims*` ホワイトリストに限定し、未許可シンボルや危険呼び出しを `'disallowed-primitive` 構造化エラーで遮断する。 |
| **THREAT-1006-2** | **無限ループ／無限再帰・CTFE/Cogen DoS (CWE-400)**: 再帰プログラムによる評価器ハング・スタック枯渇。 | 評価器ハング・OOM | すべての `scheme-interp-eval-resolved` 再帰経路で `fuel` / `depth` を減算し、`<= 0` 到達時に `'fuel-exhausted` / `'depth-limit-exceeded` で停止する。 |
| **THREAT-1006-3** | **PEG パース時の DoS・未終端リテラル／パストラバーサル (CWE-400 / CWE-22)**: 左再帰や未閉じ文字列・括弧、`--grammar` 経由の不正パス入力。 | パーサ停止不能・任意ファイル参照 | `scheme_s_expr.peg` に左再帰を一切含めず、未閉じ入力を確実に拒否する。CLI 入力・出力パスは `cogen-validate-path` / `cogen-validate-output-path` を経由させる。 |
| **THREAT-1006-4** | **`FrameDescriptor` スロット境界外参照・エスケープ変数破損 (CWE-119 / Soundness)**: シャドウイング・クロージャ捕捉・`set!`・再帰呼び出し時のスロット破壊。 | 誤計算・スコープ破壊 | シャドウ変数へ独立スロットを割り当て、捕捉・`set!`・`letrec` 変数は `gfd-mark-escape!` でボックスセル化し、クロージャ呼出時は `scheme-interp-copy-frame` でフレーム独立性を保つ。スロットアクセスは全件境界チェックする。 |
| **THREAT-1006-5** | **セルフホスト制約違反によるブートストラップ破損**: ローカル `set!` や 3 引数算術による自前コンパイル不能。 | 自前ビルド破壊 | ローカル `set!` 禁止・2 引数 `+`/`-`/`*`/`append` 厳守で記述し、`make -C ulisp test_lint_sexpr` および `make -C ulisp -j4 test_fast` で継続検証する。 |

---

## 5. 影響範囲と関連ファイル / Scope and Affected Files

| カテゴリ | ファイルパス | 変更内容・役割 |
|---|---|---|
| Scheme サブセット評価器 | [`scheme_interp.scm`](../../../ulisp/workbench/scheme_interp.scm)（新規） | `FrameDescriptor` 対応・燃料バウンド付き Scheme サブセット評価器、ステージ多相 `Now`/`Later` エントリポイント、および Direct Cogen 規則定義 |
| S式 PEG 文法 | [`scheme_s_expr.peg`](../../../tools/grammars/scheme_s_expr.peg)（新規） | `--cogen` 対応の S 式 PEG 文法（識別子、数値、文字列、真偽値、クォート略記、リスト、ドットペア、ベクタ、コメント・空白） |
| ゲストフレーム記述子 | [`frame.scm`](../../../ulisp/workbench/frame.scm) | Gauche `-uscheme.bitwise` と ULisp 双方で動作するよう `arithmetic-shift` へ統一 |
| Direct Cogen エンジン | [`cogen.scm`](../../../ulisp/workbench/cogen.scm) & [`ulisp-cogen`](../../../ulisp/bin/ulisp-cogen) | `cogen-rodata-metadata-bytes` の純粋 Scheme 化（`string->utf8` 非依存）、および `ulisp-cogen` への `compiler/value_repr.scm` 等ロード整合 |
| 単体・統合テスト | [`test_scheme_subset_interp.scm`](../../../ulisp/tests/test_scheme_subset_interp.scm)（新規）, [`test_workbench_frame.scm`](../../../ulisp/tests/test_workbench_frame.scm) | PEG パース、スロット平坦化、`set!`・クロージャ・`letrec`・Cogen LIR・THREAT 検証、`test_workbench_frame` R7RS 評価順/トップレベル構文修復 |
| ビルド設定 | [`Makefile`](../../../ulisp/Makefile) | `test_scheme_subset_interp` ターゲット追加および `lint_sexpr` 対象登録 |

---

## 6. 実装方針 / Implementation Plan

```mermaid
flowchart TD
    Src["Scheme Source Text"] --> PEG["Phase 1: S-Expr PEG Parser\n(tools/grammars/scheme_s_expr.peg)"]
    PEG --> AST["Normalized S-Expr AST"]
    AST --> Resolve["Phase 2: Lexical Slot & Escape Resolution\n(gfd-lookup-slot / gfd-mark-escape! in frame.scm)"]
    Resolve --> Interp["Phase 2-3: Stage-Poly Subset Evaluator\n(ulisp/workbench/scheme_interp.scm)"]
    Interp -->|"Stage Now + Runtime Frame Vector"| Exec["Fast O(1) Slot Interpretation"]
    Interp -->|"Rules -> derive-cogen-compiler"| Cogen["Direct Cogen Compiler & CLI Synthesis\n(ulisp/workbench/cogen.scm)"]
    Exec --> Oracle["Phase 4: Differential & CWE Tests\n(test_scheme_subset_interp.scm)"]
    Cogen --> Oracle
```

---

## 7. 完了条件 / Success Criteria (DoD)

- [x] **コア成果物の完備**: [`scheme_interp.scm`](../../../ulisp/workbench/scheme_interp.scm)（`<guest-frame-descriptor>` $O(1)$ スロット解決・`scheme-interp-eval`）および [`scheme_s_expr.peg`](../../../tools/grammars/scheme_s_expr.peg)（ULisp PEG パース・Scheme コード生成対応）が実装・動作すること。
- [x] **Workbench / Cogen 接続実績**: [`cogen.scm`](../../../ulisp/workbench/cogen.scm) の `derive-cogen-compiler` と連携し、`make-scheme-cogen-interp-spec` 経由で `LIR-*` 命令木へコンパイル・`lir-eval` 一致検証できること。
- [x] **安全性・セルフホスト準拠 (`THREAT-1006-1..5`)**: 無限再帰の燃料/深度停止、未許可プリミティブ拒否、未閉じ括弧・文字列拒否、シャドウ/エスケープ保全、ローカル `set!` なし/2引数算術遵守が自動テストで検証されていること。
- [x] **品質ゲート・回帰ゼロ保証**: `make -C ulisp test_lint_sexpr test_scheme_subset_interp test_workbench_frame test_workbench_cogen test_futamura_projection test_eval_in_stage` 全件 PASS、`make -C ulisp -j4 test_fast && make check_format && make static_analysis` が exit code 0 で PASS、ドキュメント絶対パス 0 件を確認すること。

---

## 8. 実装・検証サマリー

### 主な変更点
- [`scheme_s_expr.peg`](../../../tools/grammars/scheme_s_expr.peg): `grammar SchemeSExpr` を新規作成（左再帰なし、`program`, `datum`, `abbrev`, `list`, `vector`, `boolean`, `number`, `string`, `escape_char`, `symbol`, `ws`）。
- [`scheme_interp.scm`](../../../ulisp/workbench/scheme_interp.scm): `<guest-frame-descriptor>` 静的スロット解決（`%slot-ref`, `%slot-set!`, `%let-slots`, `%letrec-slots`, `%closure`, `%prim-call`）、燃料/深度ガード、許可プリミティブホワイトリスト、および `make-scheme-cogen-interp-spec` / `scheme-interp-stage-specialize` を実装。
- [`frame.scm`](../../../ulisp/workbench/frame.scm) / [`cogen.scm`](../../../ulisp/workbench/cogen.scm) / [`ulisp-cogen`](../../../ulisp/bin/ulisp-cogen) / [`test_workbench_frame.scm`](../../../ulisp/tests/test_workbench_frame.scm): Gauche `-uscheme.bitwise`・UTF-8 ポータビリティおよび `let*` / トップレベル `define` 順序を是正し、ワークベンチ既存スイートの E2E 動作を回復。
- [`test_scheme_subset_interp.scm`](../../../ulisp/tests/test_scheme_subset_interp.scm) & [`Makefile`](../../../ulisp/Makefile): 50 件の単体・意味論・Cogen・THREAT 検証テストと `test_scheme_subset_interp` ターゲットを追加。

### 検証結果
- `make -C ulisp test_lint_sexpr test_scheme_subset_interp test_workbench_frame test_workbench_cogen test_futamura_projection test_eval_in_stage` (`task-808`): **exit code 0 PASS**
  - `test_scheme_subset_interp`: **50 passed (Total: 50)**
  - `test_workbench_frame`: **PASS**
  - `test_workbench_cogen`（`ulisp-cogen` & `compiler.scm --cogen` E2E CLI 生成含む）: **PASS**
  - `test_futamura_projection` & `test_eval_in_stage` & `test_lint_sexpr`: **PASS**
- `make -C ulisp -j4 test_fast && make check_format && make static_analysis` (`task-813`): **exit code 0 PASS**
  - 39 1:1 Nanopass Unit Tests: **1034 / 1034 PASS**
  - `check_scheme_no_diff`: **0 diff lines across 2 Scheme suites**
  - `mypy --strict src`: **618 source files エラー 0 件** / `xenon`: **PASS**
