---
ID: 1007
種別: Feature
優先度: High
ステータス: Closed (2026-12-06)
---

# [FEAT/ENH] DSN-33-43 Phase I4-2: ケースA コンパイラ∘VM 合成評価器（case-a-compositional-eval）および R7RS eval・.sbi v2 連携統合 (ID: 1007)

## 1. 概要 / Summary

[DSN-33-43](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) §3（ケースA：コンパイラ関手合成 $\mathrm{Interp}_{\text{Scheme}} = \mathrm{Interp}_{\text{LIR}} \circ \mathrm{Comp}_{\text{ULisp}}$）および §8.1（**Phase I4-2**）に基づき、ULisp コンパイラが内蔵する 3 階層の評価器・仮想マシンと R7RS 第一級環境・`.sbi` v2 キャッシュを一気通貫で統合した。

1. **多層合成評価器 `case-a-compositional-eval` の統合実装**（[eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) / [lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm)）:
   - **Tier-1（HIR `Now` 辞書評価器）**: `eval-in-stage` + `make-now-dict`（`*ctfe-default-step-limit*` = 10,000、`*ctfe-default-depth-limit*` = 256）による単一ソース意味論オラクル評価。
   - **Tier-2（MIR 残余 ANF 評価器）**: `stage-poly-lower` が出力する `L-Residual-ANF` を燃料・深度バウンド付き `eval-residual-anf-expr-bounded` / `eval-residual-anf-expr` で解釈実行。
   - **Tier-3（Canonical LIR 参照 VM `<lir-vm>` ＆ ワークベンチ高速スロット VM `lir-eval`）**:
     - `<lir-vm>` 経路：`lower-residual-anf-to-lir`（[130_lir.scm](../../../ulisp/lir/130_lir.scm)）で `%lir-program` を生成し、`<lir-vm>`（`eval-lir-program-scheme-checked` + `lir-vm-decode-scheme-val`）で実行・Scheme 値へ復号。
     - `lir-eval` 経路：`cogen-lower-ast` + `make-scheme-cogen-interp-spec`（[cogen.scm](../../../ulisp/workbench/cogen.scm) / [scheme_interp.scm](../../../ulisp/workbench/scheme_interp.scm)）で生成した `LIR-*` 木をフラットフレーム上で $O(1)$ 評価。
   - `DSN-33-43` §6.1 の四重差分オラクル（[#1010](../1010-implement-quadruple-futamura-oracle-and-metamorphic-tests.md)）がそのまま呼び出せる `(case-a-compositional-eval expr env)`（およびティア選択版 3/4 引数フォーム・エイリアス `case-a-compositional-scheme-eval`）を整備した。
2. **R7RS `(scheme eval)` 第一級環境 `<environment>` とコンパイラパイプラインの統合**（[eval.scm](../../../ulisp/lib/eval.scm) / [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm)）:
   - `#(ulisp-env-tag <bindings-box> <macros-box> <parent> <mutable?> <name>)` 構造を `case-a-compositional-eval` 側でも第一級環境として認識し、評価・コンパイル開始前に不変環境（`%r7rs-env-mutable? = #f`）への `define` / `define-values` / `define-syntax` / 自由変数 `set!` を静的に遮断する。
   - `<macros-box>` に登録された `syntax-rules` マクロ変換器（および手続きマクロ）をフロントエンド Pass 020（[020_macro_expander.scm](../../../ulisp/frontend/020_macro_expander.scm) の `macro-expand-all`）へ直結し、`lib/eval.scm` 本体にも `define-syntax` 処理・事前不変性検証・プラガブル Case-A 評価フックを追加した。
3. **`.sbi` v2 DAG キャッシュを用いた 0ms ウォームスタート解釈実行**（[sbi.scm](../../../ulisp/compiler/sbi.scm) / [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm)）:
   - ソース式またはソースファイルの FIPS 180-4 SHA-256 ダイジェスト（`sbi-sha256-hex` / `sbi-sha256-file`）およびティア・マクロ世代ソルトをキーとして、変換済み `HIR` / `MIR` (`L-Residual-ANF`) / `LIR` (`%lir-program`) DAG を `.sbi` v2 バイナリ形式でインメモリおよびディスクへキャッシュする。
   - 2 回目以降のウォームスタート時はフロントエンド変換（マクロ展開・脱糖・Lowering）を完全スキップし、SHA-256 完全性検証済みの `.sbi` v2 DAG から直接 Tier-2 / Tier-3 VM を起動する。

---

## 2. トレーサビリティ / Traceability

| 種別 | 参照ドキュメント / Issue | 関連内容 |
|---|---|---|
| 親統合仕様 | [DSN-33-43 (3方式統合・二村射影アーキテクチャ)](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) | §3.1（関手合成）、§3.2（Tier-1/2/3 多層階層）、§3.3（R7RS `<environment>` 統合）、§3.4（`.sbi` v2 ウォームスタート）、§6.1（`case-a-compositional-eval` 契約）、§7（脅威モデル）、§8.1〜§8.2（Phase I4-2 / 品質ゲート） |
| Stage-Poly 基盤 | [DSN-33-21 (ステージ多相メタコンパイラ設計)](../../designs/DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md) | `eval-in-stage`、`make-now-dict`、`stage-poly-lower`、`stage-csp-valid?`、CTFE 燃料・深度バウンド |
| LIR 参照 VM 基盤 | [DSN-33-42 (LIR 実行可能形式意味論 ＆ `<lir-vm>` 設計)](../../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md) | `<lir-vm>` 線形メモリ保護（NULL ページ + 16MB 境界）、燃料制限、`eval-lir-program-checked` |
| 全体親仕様 | [DSN-33 (ULisp 包括設計仕様書)](../../designs/DSN-33-ulisp_underlying_x86_native_aot_compiler_architecture_specification.md) | Tagged Pointer 即値符号化（[value_repr.scm](../../../ulisp/compiler/value_repr.scm)）、`.sbi` v2 DAG 仕様 |
| 先行 Phase I4-1 | [#1006 (Stage-Poly Scheme サブセット評価器 ＆ S式 PEG 文法)](1006-implement-scheme-subset-interpreter-and-peg-grammar.md) | `make-scheme-cogen-interp-spec`（[scheme_interp.scm](../../../ulisp/workbench/scheme_interp.scm)）による Tier-3 `lir-eval` 連携先 |
| 後続 Phase I4 Issue | [#1008](../1008-integrate-case-b-meta-tracing-jit-scheme-interpreter.md), [#1009](../1009-integrate-case-c-offline-pe-and-direct-cogen-cycle.md), [#1010](../1010-implement-quadruple-futamura-oracle-and-metamorphic-tests.md), [#1011](../1011-verify-futamura-triad-security-defenses-and-sync-docs.md) | `#1010` 四重差分オラクルが `case-a-compositional-eval` を直接呼び出し、`#1011` が CWE-94/95/400/119 多層防御を E2E 検証 |
| 既存テスト基盤 | [test_eval_load_repl.scm](../../../ulisp/tests/test_eval_load_repl.scm), [test_ir_serialization.scm](../../../ulisp/tests/test_ir_serialization.scm), [test_lir_interpreter.scm](../../../ulisp/tests/test_lir_interpreter.scm), [test_residual_anf_to_lir.scm](../../../ulisp/tests/test_residual_anf_to_lir.scm) | R7RS `eval`、`.sbi` v2、`<lir-vm>`、`lower-residual-anf-to-lir` の回帰基準 |

---

## 3. 全 16 大スペシャリストエージェント統合レビュー / Governance Review

[AGENTS.md](../../../.agents/AGENTS.md) §1 に基づき、PM 主導のもと全 16 名の専門エージェントによる設計レビューを実施し、Phase I4-2 のアーキテクチャおよび実装制約を確定した。

| # | エージェント | 設計観点・指摘事項および採用方針 |
|---:|---|---|
| 1 | **Project Manager (PM)** | `#1010`（四重差分オラクル）および `#1011`（多層セキュリティ E2E）の直接ブロッキング依存として、ロード順境界と回帰ゼロを厳格管理。5 フェーズ実装計画と定量的 DoD を承認。 |
| 2 | **Information Security Specialist** | (1) 不変 `<environment>`（`%r7rs-env-mutable? = #f`）への `define`/`define-values`/`define-syntax`/`set!` を評価前に静的拒絶（CWE-94/95）、(2) Tier-2 `eval-residual-anf-expr` への燃料・深度制限新設（CWE-400）、(3) `.sbi` v2 改ざん・パストラバーサル（`sbi-safe-dep-path?`）拒絶（CWE-22/345）、(4) Tier-3 `<lir-vm>` の NULL ページ／16MB 境界・サンドボックス外部呼び出し遮断（CWE-119/400）を必須要件化。 |
| 3 | **Systems Architect** | `PASSES_LIB`（`eval_in_language.scm`, `sbi.scm`, `cogen.scm`, `130_lir.scm`）、`vm/lir_interpreter.scm`（単独テスト `test_lir_interpreter` あり）、および `ULISP_STD_LIBS`（`lib/eval.scm`、AOT ユーザバイナリ専用）の **3 系統独立ロード境界** を壊さない疎結合登録フック設計（`*case-a-lir-vm-runner-cell*` / `*r7rs-eval-case-a-hook-box*`）を採用。 |
| 4 | **Software Quality Assurance Specialist** | Tier-1 / Tier-2 / Tier-3 (`<lir-vm>` & `lir-eval`) 全系統の値一致、R7RS 可変/不変環境・マクロ展開、`.sbi` v2 コールド/ウォーム一致＆改ざん拒否を [test_case_a_compositional_eval.scm](../../../ulisp/tests/test_case_a_compositional_eval.scm) で網羅検証。 |
| 5 | **Database / Data Infrastructure Specialist** | `.sbi` v2 ウォームキャッシュキーに「正規化ソース式 / ファイル SHA-256 ＋ ティア種別 ＋ 環境マクロフィンガープリント」を含め、異ティア衝突およびマクロ変更後の陳腐化キャッシュ誤ヒットを構造的に防止。 |
| 6 | **Network Specialist** | キャッシュ・評価・VM 実行すべてがローカルメモリ／ローカルファイル閉域内で完結し、外部通信・外部シェル起動を一切含まない（Zero Shell Invocation）設計を維持。 |
| 7 | **IT Specialist (NLP & Info Retrieval)** | R7RS `<macros-box>` から Pass 020 `macro-expand-all` 形式への変換と、手続きマクロ変換器 `(lambda (form) ...)` の双方を曖昧性なく処理する正規化アダプタを設計。 |
| 8 | **IT Strategist** | `.sbi` v2 ウォームキャッシュヒット時にフロントエンド（マクロ展開・脱糖・Lowering）の呼び出し回数が 0 回になるテレメトリ（`hits` / `misses` / `frontend-runs`）を計測可能とし、0ms ウォームスタート効果を定量実証。 |
| 9 | **IT Service Manager** | Tier 実行失敗・CSP 違反・不変環境違反・VM トラップ・`.sbi` 破損のすべてで構造化エラー（`%case-a-error` / `<vm-trap>` / `sbi-error`）を返し、障害原因と発生ティアを即座に特定可能とする。 |
| 10 | **Embedded Systems Specialist** | `<lir-vm>` 復号（`lir-vm-decode-scheme-val`）および `eval-residual-anf-expr-bounded` で不要なヒープ割当・外部ライブラリ依存を避け、純粋 Scheme 固定長表現のみで完結。 |
| 11 | **Systems Auditor** | `.sbi` v2 キャッシュファイルには必ず FIPS 180-4 SHA-256 ペイロード検証と依存ファイル鮮度検証（`sbi-deps-all-fresh?`）を適用し、未検証バイト列の VM ロードを禁止。 |
| 12 | **UI/UX & Documentation Designer** | 3 階層データフローと 3 系統ロード境界を Mermaid 図と責務マトリクスで明示し、後続 Issue `#1010`/`#1011` の開発者が API を迷わず利用できる仕様を整備。 |
| 13 | **Education Specialist** | Tier-1 (`Now` 辞書)・Tier-2 (`L-Residual-ANF`)・Tier-3 (`<lir-vm>` 機械語 VM vs `lir-eval` ワークベンチスロット VM) の対象表現と変換境界を明確に整理。 |
| 14 | **Software Development (SWD)** | ULisp セルフホスト制約（ローカル `set!` 禁止・状態セル `(cons v '())` 使用・2 引数 `+`/`-`/`*`/`append` 限定・`map car` 等の第 1 級プリミティブ参照禁止）を全編集ファイルで 100% 遵守。 |
| 15 | **Application Specialist (APS)** | `case-a-compositional-eval`（2 引数デフォルト＋3/4 引数ティア・オプション指定）、`case-a-compositional-eval-cached`、`case-a-verify-all-tiers` の明確なトップレベル API を提供。 |
| 16 | **IT Specialist (Programming Languages & Compilers / PLC)** | `stage-poly-lower` 出力の `(call-anf ...)` / `(letrec ((f (lambda ...)) ...) body)` を `(%direct-call ...)` / `(%program ((%function ...)) main)` へ正規化し、[value_repr.scm](../../../ulisp/compiler/value_repr.scm) 準拠のタグ付き即値復号と厳密一致を担保。 |

---

## 4. 脅威モデリングと安全性要件 / Threat Model & Safety Requirements

| Threat ID | 脅威 / リスク内容 | 影響 | 対策・不変条件 (Invariant / Mitigation) |
|---|---|---|---|
| **THREAT-1007-1** | **不変 R7RS `<environment>` への不正改変・特権昇格 (CWE-94 / CWE-95)** | 標準環境汚染・サンドボックス逸脱 | `case-a-r7rs-env-validate-mutability!` および `lib/eval.scm` の `%r7rs-env-validate-mutability!` で、評価開始前に `%r7rs-env-mutable? = #f` に対する `define`/`define-values`/`define-syntax`/自由 `set!` を即時拒絶（レキシカル `set!` のみ許容）。 |
| **THREAT-1007-2** | **Tier-1 / Tier-2 / Tier-3 評価時の無限ループ・再帰スタック枯渇 DoS (CWE-400)** | プロセスハング・OOM | Tier-1 (`*ctfe-default-step-limit*`/`*ctfe-default-depth-limit*`)、Tier-2 (`eval-residual-anf-expr-bounded`)、Tier-3 (`*lir-vm-default-fuel*` / `vm-fuel` による `<vm-trap>` `'out-of-fuel`) で決定論的停止。 |
| **THREAT-1007-3** | **CSP 越境汚染・生クロージャ／I/O ポートの `Later` 漏洩 (CWE-94 / CWE-95)** | 不正コード生成・ホスト資源漏洩 | `later-dict-lift-val` による `stage-csp-error` 送出を `case-a-error` へ構造化伝播。 |
| **THREAT-1007-4** | **`.sbi` v2 キャッシュ改ざん・陳腐化・パストラバーサル (CWE-22 / CWE-345)** | 任意 LIR 実行・ファイル破壊 | `sbi-safe-dep-path?`、FIPS 180-4 SHA-256 ペイロード検証（`sbi-deserialize-full`）、および `sbi-deps-all-fresh?` を強制。改ざん・破損時は `invalidations` 加算の上で安全拒否。 |
| **THREAT-1007-5** | **Tier-3 `<lir-vm>` メモリ安全性違反・未許可外部呼び出し (CWE-119)** | VM メモリ破損・任意ホスト実行 | `eval-lir-program-scheme-checked` で `(vm-set-sandbox-extern! vm #t)` をデフォルト有効化し、NULL ページ・境界違反を `'trap` として捕捉。 |
| **THREAT-1007-6** | **3 系統モジュールロード境界の循環依存・セルフホスト破損** | ビルド・テスト崩壊 | `*case-a-lir-vm-runner-cell*` / `*r7rs-eval-case-a-hook-box*` による疎結合化、ローカル `set!` 禁止・2 引数算術徹底、`check_scheme_no_diff` 0 行確認。 |

---

## 5. 影響範囲と関連ファイル / Scope and Affected Files

| カテゴリ | ファイルパス | 変更内容・役割 |
|---|---|---|
| Stage-Poly ＆ Case-A 合成中核 | [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) | `eval-residual-anf-expr-bounded`（燃料・深度バウンド＋`call-anf`/`let`/`begin`/単項 `-`/各種述語補完）、R7RS `<environment>` アダプタ＆Pass 020 マクロ展開接続、`*case-a-lir-vm-runner-cell*`、`case-a-lower-residual-to-lir-program`、`case-a-compositional-eval` / `case-a-compositional-scheme-eval` / `case-a-compositional-eval-cached` / `case-a-verify-all-tiers` |
| Canonical LIR 参照 VM | [lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm) | `lir-vm-decode-scheme-val`、`eval-lir-program-scheme-checked`、`case-a-install-lir-vm-runner!` |
| R7RS `(scheme eval)` 第一級環境 | [eval.scm](../../../ulisp/lib/eval.scm) | `%r7rs-env-validate-mutability!`、`%eval-core` への `define-syntax` / `syntax-rules` サポート、`*r7rs-eval-case-a-hook-box*` / `%r7rs-set-eval-backend!` |
| `.sbi` v2 DAG キャッシュ | [sbi.scm](../../../ulisp/compiler/sbi.scm) | `sbi-canonical-expr->string`、`sbi-compute-expr-digest`、`sbi-make-warm-cache`、`sbi-warm-cache-stats`、`sbi-warm-cache-lookup`、`sbi-warm-cache-store!`、`sbi-warm-load-or-compile`、`sbi-warm-file-load-or-compile` |
| 統合テストスイート | [test_case_a_compositional_eval.scm](../../../ulisp/tests/test_case_a_compositional_eval.scm)（新規） | Group 1〜4 全 50 件の統合テスト |
| R7RS 既存テスト拡張 | [test_eval_load_repl.scm](../../../ulisp/tests/test_eval_load_repl.scm) | 不変環境 `set!` / `define-syntax` 拒否・レキシカル `set!` 許容・可変環境 `define-syntax` 展開の回帰テスト追加 |
| ビルド設定 | [Makefile](../../../ulisp/Makefile) | `test_case_a_compositional_eval` ターゲット追加および `.PHONY` / `lint_sexpr` 対象登録 |

---

## 6. 実装方針 / Implementation Plan

Target Branch: `feat/1007-integrate-case-a-compositional-scheme-interpreter`

```mermaid
flowchart TD
    In["Scheme 式 expr + 環境 env<br/>(alist または R7RS &lt;environment&gt;)"]
    Mut["Phase 2: 不変環境事前検証<br/>case-a-r7rs-env-validate-mutability!<br/>(immutable 時の define/set!/define-syntax 即時遮断)"]
    Mac["Phase 2: R7RS &lt;macros-box&gt; 展開<br/>Pass 020 macro-expand-all + 手続マクロ"]
    Cache{"Phase 3: .sbi v2 SHA-256<br/>ウォームキャッシュ照合<br/>(sbi-warm-cache-lookup)"}
    Hit["Warm Hit (0ms)<br/>フロントエンド・Lowering 完全スキップ<br/>SHA-256 検証済み DAG 復元"]
    Miss["Cold Miss:<br/>Compiler Lowering 関手<br/>stage-poly-lower / lower-residual-anf-to-lir"]
    Store["sbi-serialize -&gt; .sbi v2 保存"]

    T1["Tier-1: HIR Now 辞書<br/>eval-in-stage (make-now-dict)"]
    T2["Tier-2: MIR Residual ANF<br/>eval-residual-anf-expr-bounded"]
    T3VM["Tier-3a: Canonical LIR VM<br/>&lt;lir-vm&gt; eval-lir-program-scheme-checked<br/>+ lir-vm-decode-scheme-val"]
    T3Slot["Tier-3b: Workbench Slot VM<br/>derive-cogen-compiler -&gt; lir-eval"]

    In --> Mut --> Mac --> Cache
    Cache -->|"HIT"| Hit
    Cache -->|"MISS"| Miss --> Store
    Store --> T2
    Store --> T3VM
    Hit -->|"ir-kind='mir"| T2
    Hit -->|"ir-kind='lir"| T3VM
    Mac -->|"tier='tier1"| T1
    Mac -->|"tier='tier3-slot"| T3Slot
```

---

## 7. 完了条件 / Success Criteria (DoD)

- [x] **Tier-1 / Tier-2 / Tier-3 統一合成評価器の完備**: [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) に `case-a-compositional-eval`、`case-a-compositional-scheme-eval`、`eval-residual-anf-expr-bounded`、`case-a-verify-all-tiers` が実装され、[lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm) に `lir-vm-decode-scheme-val` および `eval-lir-program-scheme-checked` が実装されていること。
- [x] **R7RS `(scheme eval)` 第一級 `<environment>` 統合**: [eval.scm](../../../ulisp/lib/eval.scm) および [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) において、不変環境への `define`/`define-values`/`define-syntax`/`set!` が評価前に静的遮断され、`<macros-box>` のマクロ変換器が Pass 020 経由で Tier-1〜Tier-3 へシームレスに展開されること。
- [x] **`.sbi` v2 0ms ウォームスタート連携**: [sbi.scm](../../../ulisp/compiler/sbi.scm) のウォームキャッシュ API（`sbi-make-warm-cache`, `sbi-warm-load-or-compile`, `sbi-warm-file-load-or-compile`）と `case-a-compositional-eval-cached` が統合され、ウォームヒット時にフロントエンド実行 0 回でコールド時と完全一致し、改ざん・陳腐化・パストラバーサルを確実に拒絶すること。
- [x] **新規統合テスト ＆ 既存関連テスト全 PASS**: 以下がすべて exit code 0 で PASS すること：
  - `make -C ulisp test_lint_sexpr verify_zero_gauche`
  - `make -C ulisp test_case_a_compositional_eval`
  - `make -C ulisp test_eval_in_language test_eval_in_stage test_futamura_projection test_residual_anf_to_lir test_lir_interpreter test_ir_serialization test_scheme_subset_interp test_workbench_cogen test_eval_load_repl`
- [x] **回帰ゼロ・4 大品質ゲート通過**:
  - `make -C ulisp check_scheme_no_diff`（Scheme コード生成差分 0 行）
  - `make -C ulisp -j4 test_fast`
  - `make py_compile && make check_format && make static_analysis`
  - 全 `.md` ファイル内の内部リンクが相対パスのみ（絶対パス 0 件）であること。

---

## 8. 実装・検証サマリー

### 主な実装成果
- [lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm): `lir-vm-decode-scheme-val`、`eval-lir-program-scheme-checked`、`case-a-install-lir-vm-runner!` を追加。
- [eval.scm](../../../ulisp/lib/eval.scm): `%r7rs-env-validate-mutability!`、`%eval-compile-syntax-rules` による `define-syntax` サポート、`*r7rs-eval-case-a-hook-box*` / `%r7rs-set-eval-backend!` を追加。
- [sbi.scm](../../../ulisp/compiler/sbi.scm): `sbi-canonical-expr->string`、`sbi-compute-expr-digest`、`sbi-make-warm-cache`、`sbi-warm-cache-stats`、`sbi-warm-cache-lookup`、`sbi-warm-cache-store!`、`sbi-warm-load-or-compile`、`sbi-warm-file-load-or-compile` を追加。
- [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm): `eval-residual-anf-expr-bounded`、R7RS `<environment>` アダプタ ＆ Pass 020 マクロ展開ブリッジ、Tier-3 `<lir-vm>` / `lir-eval` ブリッジ、`case-a-compositional-eval`（`case-a-compositional-scheme-eval` エイリアス）、`case-a-compositional-eval-cached`、`case-a-verify-all-tiers` を実装。
- [test_case_a_compositional_eval.scm](../../../ulisp/tests/test_case_a_compositional_eval.scm) ＆ [test_eval_load_repl.scm](../../../ulisp/tests/test_eval_load_repl.scm) ＆ [Makefile](../../../ulisp/Makefile): 50 件の新規統合テストおよび AOT R7RS 回帰テスト 4 件を追加・配線。

### 検証結果
- `make -C ulisp test_case_a_compositional_eval`: **50 / 50 PASS (Failed: 0)**
- `make -C ulisp test_lint_sexpr verify_zero_gauche test_eval_in_language test_eval_in_stage test_futamura_projection test_residual_anf_to_lir test_lir_interpreter test_ir_serialization test_scheme_subset_interp test_workbench_cogen test_eval_load_repl`: **exit code 0 PASS**
  - `test_eval_in_language`: **53 / 53 PASS**
  - `test_lir_interpreter`: **65 / 65 PASS**
  - `test_eval_load_repl`（`./bin/ulisp-boot` AOT ビルド＆実行）: **101 / 101 PASS (Failed: 0)**
- `make -C ulisp check_scheme_no_diff`: **0 diff lines across 2 Scheme suites (baseline=aad5872c3)**
- `make -C ulisp -j4 test_fast && make py_compile && make check_format && make static_analysis`: **exit code 0 PASS**（`xenon` A、`mypy --strict src`: 618 source files エラー 0 件）
