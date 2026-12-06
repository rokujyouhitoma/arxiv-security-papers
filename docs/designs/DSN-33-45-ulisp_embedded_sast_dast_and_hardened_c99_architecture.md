# [DSN-33-45] ULisp コンパイラ内蔵 SAST / DAST・多層差分オラクル ＆ ハードニング C99 パイプラインアーキテクチャ設計書

- **文書番号**: `DSN-33-45`
- **親文書**: [DSN-33 (ULISP 包括設計仕様書)](DSN-33-ulisp_underlying_x86_native_aot_compiler_architecture_specification.md)
- **階層**: 第 4 層（検証・実証・ベンチマーク）
- **ステータス**: `DRAFT / DESIGN-SPECIFICATION`
- **関連設計書**:
  - [DSN-33-11 (多言語フロントエンド ＆ CTFE)](DSN-33-11-ulisp_multilingual_frontend_and_ctfe_architecture.md)
  - [DSN-33-12 (階層型パス融合・Nanopass/Attopass)](DSN-33-12-ulisp_pipeline_pass_nanopass_picopass_dag_architecture.md)
  - [DSN-33-13 (型付き機械語 LIR・多重ターゲットバックエンド)](DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
  - [DSN-33-21 (ステージ多相メタコンパイラ ＆ 二村射影)](DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)
  - [DSN-33-22 (言語ワークベンチ・PEG・Direct Cogen)](DSN-33-22-ulisp_language_workbench_interpreter_generator_and_guest_runtime_architecture.md)
  - [DSN-33-42 (LIR 実行可能形式意味論・参照 VM・翻訳検証)](DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [DSN-33-43 (3 方式統合 Scheme インタプリタ・四重オラクル)](DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [DSN-33-44 (Lua C コードベース ＆ セルフホスト実証)](DSN-33-44-ulisp_lua_c_codebase_compilation_and_self_hosting_architecture.md)
  - [DSN-33-46 (内蔵証明検証器：Lean 型契約・機能等価性 ＆ AI Superopt)](DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
- **関連 Issue**:
  - [Issue #993 (Self-SAST 品質ゲート：Fused attopass ＆ SARIF)](../issues/closed/993-implement-self-sast-fused-attopass-and-sarif-gate.md) *(実装済み基盤)*
  - [Issue #996 (Self-DAST 品質ゲート：PEG ファザー・3 重差分オラクル・Shrinker)](../issues/closed/996-implement-self-dast-peg-fuzzing-triple-oracle-and-shrinking.md) *(実装済み基盤)*
  - [Issue #994 (ulisp/proof 宣言的証明 DSL ＆ BCE・Fuel 省略)](../issues/closed/994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md) *(実装済み基盤)*
  - [Issue #1015 (内蔵 SAST/DAST 高度化：MIR テイント・Proof 連動計装・Pass 160 ハードニング C99 ＆ 四重オラクル)](../issues/1015-advance-embedded-sast-dast-taint-and-hardened-c99-pipeline.md) *(次期拡張)*

---

## 目次

- [1. 概要とアーキテクチャ上の位置づけ](#1-概要とアーキテクチャ上の位置づけ)
  - [1.1 既存コンパイラとの決定的な違い](#11-既存コンパイラとの決定的な違い)
  - [1.2 共通 IR への自己適用が全フロントエンド言語に効く理由と限界](#12-共通-ir-への自己適用が全フロントエンド言語に効く理由と限界)
- [2. コンパイラ内蔵 SAST（静的アプリケーションセキュリティテスト）](#2-コンパイラ内蔵-sast静的アプリケーションセキュリティテスト)
  - [2.1 現行実装済み基盤（Issue #993 / #994）](#21-現行実装済み基盤issue-993--994)
  - [2.2 拡張アーキテクチャ：表層 CST × 共通 MIR テイント × Proof-Guided 計装](#22-拡張アーキテクチャ表層-cst--共通-mir-テイント--proof-guided-計装)
  - [2.3 構造化診断 S 式と AI エージェント向け最小修復プロトコル](#23-構造化診断-s-式と-ai-エージェント向け最小修復プロトコル)
- [3. コンパイラ内蔵 DAST（動的アプリケーションセキュリティテスト）＆ 多層差分オラクル](#3-コンパイラ内蔵-dast動的アプリケーションセキュリティテスト-多層差分オラクル)
  - [3.1 現行実装済み基盤（Issue #996）](#31-現行実装済み基盤issue-996)
  - [3.2 2 層計装実行ハーネスと PEG 文法駆動ファジング＋自動 Shrinking](#32-2-層計装実行ハーネスと-peg-文法駆動ファジング自動-shrinking)
  - [3.3 メタモルフィック変異 × 四重差分オラクル](#33-メタモルフィック変異--四重差分オラクル)
- [4. C99 フロントエンド × Pass 160（C99 バックエンド）× SAST/DAST 統合パイプライン](#4-c99-フロントエンド--pass-160c99-バックエンド--sastdast-統合パイプライン)
  - [4.1 C99 → 共通 IR → C99 変換の 5 つの構造的意義](#41-c99--共通-ir--c99-変換の-5-つの構造的意義)
  - [4.2 セキュリティ特化出力モード（`--emit-hardened-c99` / `--emit-libfuzzer-harness`）](#42-セキュリティ特化出力モード--emit-hardened-c99--emit-libfuzzer-harness)
- [5. ブートストラップ閉ループ統合と段階的導入ロードマップ](#5-ブートストラップ閉ループ統合と段階的導入ロードマップ)

---

## 1. 概要とアーキテクチャ上の位置づけ

ULisp は外部の巨大なセキュリティ製品や外部ツールチェインに依存せず、自身が既に保有する **Nanopass / Picopass / Attopass パイプライン**（[DSN-33-12](DSN-33-12-ulisp_pipeline_pass_nanopass_picopass_dag_architecture.md)）、**多層 IR（CST / HIR / MIR / LIR）**（[DSN-33-11](DSN-33-11-ulisp_multilingual_frontend_and_ctfe_architecture.md), [DSN-33-13](DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)）、**ステージ多相評価器（Now/Later）**（[DSN-33-21](DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)）、**LIR Reference VM（`<lir-vm>`）**（[DSN-33-42](DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)）、**PEG 基盤**（[DSN-33-22](DSN-33-22-ulisp_language_workbench_interpreter_generator_and_guest_runtime_architecture.md)）、および **構造化診断 S 式** をそのまま転用・自己適用することで、**純粋 Scheme 完結型の SAST / DAST 閉ループ** を実現する。

なお、[DSN-33-42](DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md) が「LIR 命令の実行可能形式意味論・`<lir-vm>` 参照意味論・最適化パス単体の翻訳検証（Translation Validation）」を正本として担うのに対し、本設計書 `DSN-33-45` は **フロントエンド表層 CST から共通 IR・LIR・C99/ELF バックエンドまでを貫通する脆弱性検査（SAST）、ファジング・差分オラクル（DAST）、および Pass 160 を用いた C99 ハードニング／外部ファザー連携の統合仕様** を規定する。

```mermaid
flowchart TB
    subgraph FE ["フロントエンド層 (CST / 言語固有検証)"]
        direction LR
        SCM["R7RS Scheme / ALisp"]
        C99["C99 フロントエンド<br/>(frontend_c/)"]
        DSL["PEG ベース DSL /<br/>Python サブセット"]
        FuzzPEG["PEG 文法反転ファザー<br/>(peg/fuzzer.scm)"] -.->|"valid/boundary/chaos/<br/>metamorphic"| FE
    end

    subgraph SAST_LAYER ["SAST 3層検査 & 選択的計装"]
        CST_Audit["1. 表層 CST 監査<br/>(frontend-attopass)"]
        IR_Audit["2. 共通 HIR/MIR 監査<br/>(sast.scm / dataflow.scm)<br/>CWE-119/843/400 + テイント + Proof"]
        LIR_Audit["3. 低レベル LIR 検証<br/>(lir_verifier.scm)<br/>Core/Managed 境界 & タグ残留0"]
        CST_Audit --> IR_Audit --> LIR_Audit
    end

    subgraph DAST_ORACLE ["DAST 多重差分オラクル & 出力生成"]
        direction LR
        Now["Now 辞書直接評価"]
        LirVM["LIR Shadow VM<br/>(lir_interpreter.scm)<br/>Bounds/UB/Fuel トラップ"]
        ELF["x86-64 Native ELF<br/>(Pass 140/144)"]
        C99Out["Pass 160 C99 バックエンド<br/>(--emit-hardened-c99 /<br/>--emit-libfuzzer-harness)"]
    end

    FE --> CST_Audit
    LIR_Audit --> DAST_ORACLE
    DAST_ORACLE -->|"不一致 / トラップ検知"| Shrink["Shrinker (shrinker.scm)<br/>& 構造化診断 (diagnostic.scm)"]
    Shrink -->|"最小修復 (patch ...)"| FE
```

### 1.1 既存コンパイラとの決定的な違い

既存産業用コンパイラでも個別の構成要素は存在するが、ULisp はこれらを単一の純粋 Scheme メタコンパイラ基盤へ統合する点で独自の立ち位置をとる。

| 比較観点 | 既存コンパイラ（GCC `-fanalyzer` / Clang + ASan / rustc + Miri / Alive2） | ULisp メタコンパイラ基盤（`DSN-33-45`） |
| :--- | :--- | :--- |
| **SAST と DAST の関係** | 静的解析（GIMPLE/MIR）、サニタイザ（ASan）、参照 VM（Miri）、ファザー（Csmith/AFL++）、翻訳検証（Alive2）が別ツール・別実装として分断 | 同一の Nanopass/Attopass・ステージ多相評価器（Now/Later）・`<lir-vm>` から SAST と DAST の両方を単一ソースで導出 |
| **多言語対応のコスト** | 言語ごとにフロントエンドと専用の静的解析器・ファザーを個別構築する必要あり | PEG 文法＋薄い評価器で共通 HIR/MIR/LIR に合流するため、新言語・DSL にも IR レベルの SAST/DAST が自動継承 |
| **自己適用の閉包性** | C++ / Rust で実装され外部ビルド環境や外部ファザーに依存 | 純粋 Scheme で完結し、`Self-SAST → Self-Compile → Self-DAST` をブートストラップの閉ループ内に統合可能 |

### 1.2 共通 IR への自己適用が全フロントエンド言語に効く理由と限界

ULisp の全フロントエンド（R7RS Scheme、ALisp、C99、Python サブセット、PEG ベース独自 DSL）は最終的に共通の中間表現（HIR → MIR SSA → Core LIR）へ正規化されるため、IR レベルの SAST・DAST は以下の **4 つの直接的効果** をもたらす。

1. **言語横断セキュリティ検査の自動適用**: 共通 IR 上に実装したテイント追跡、Capability（OCaps）境界遮断、Fuel 制御、境界チェック検証が、Scheme のみならず C99 や新規追加 DSL にも追加実装ゼロで適用される。「Python サブセット／DSL 側で受け取った外部入力が FFI 境界を跨いで C99 側の生バッファへ流入する」クロス言語脆弱性も一括検知できる。
2. **フロントエンド変換バグの即座な炙り出し**: 構文解析を通過した後の脱糖・型推論・Lowering の破綻（例：C99 構造体レイアウトや暗黙変換ミス）を、`attopass` / [lir_verifier.scm](../../ulisp/lir/lir_verifier.scm) と多層差分オラクルが即座に捕捉する。
3. **新言語・DSL 追加時の検証基盤自動継承**: 短い PEG 文法とステージ多相評価器を追加した瞬間から、共通 IR の SAST・DAST・`<lir-vm>` 検証が自動で効く。
4. **Source Span / `ast-path` による元言語位置への逆引き修復**: HIR/MIR/LIR で検出した違反であっても、構文来歴を辿って利用者が記述した元の C99 / Scheme / DSL のファイル・行・列を指す構造化 `(diagnostic ...)` を出力できる。

一方で、**IR 自己適用だけではカバーできない領域（フロントエンド固有の穴）** が 3 点存在するため、本設計では二段構えの防御を採用する。

- **表層構文・API 固有の危険パターン**: Python の `__subclasses__` / `eval` や C99 プリプロセッサの危険なマクロ展開、フォーマット文字列（CWE-134）は共通 IR への抽象化前に意味が失われるため、各フロントエンド入口の **表層 CST 監査（`frontend-attopass`）** で遮断する。
- **パーサ・字句解析器自身の耐性**: 深層ネスト括弧や不正 UTF-8 列、インデント境界でのクラッシュ・無限ループは IR 到達前に発生するため、**PEG 文法反転ファザー（[fuzzer.scm](../../ulisp/peg/fuzzer.scm)）** で入口を直接叩く。
- **コードカバレッジの偏り（Subset Blindness）**: コンパイラ自身のソースコードは安全なセルフホストサブセットで書かれているため、Self-SAST/Self-DAST だけでは C99 の複雑なポインタ演算やユーザー言語特有の構文を踏み抜けない。ゆえに C99 / ユーザー DSL 向けファズコーパスと組み合わせる。

---

## 2. コンパイラ内蔵 SAST（静的アプリケーションセキュリティテスト）

### 2.1 現行実装済み基盤（Issue #993 / #994）

[sast.scm](../../ulisp/compiler/sast.scm) および [diagnostic.scm](../../ulisp/compiler/diagnostic.scm) により、以下の SAST コア機能はすでに実装・テスト済み（[test_self_sast.scm](../../ulisp/tests/test_self_sast.scm)）である。

- **`define-attopass-suite` 融合単一走査エンジン**: 複数ルールを先頭タグ（`head-tags`）別 256 バケット＋ワイルドカード表へ事前コンパイルし、ノードあたり `O(1)` ディスパッチの単一 `O(N)` 非破壊走査を実行する（通常コンパイル負荷への影響を最小化）。
- **登録済み共通 IR・セルフホスト監査ルール**:
  - `SAST-CWE-119`: 静的スタック/ヒープ境界外アクセスおよび NULL ポインタ参照検査。
  - `SAST-CWE-843`: GPR/XMM レジスタドメイン、LIR 命令アリティ（`lir_semantics.scm` 照合）、Call ABI ビットマスク、ライトバリア破壊契約検査。
  - `SAST-CWE-400`: 過大スタックフレーム（`*sast-max-frame-bytes*`）および無セーフポイントループ検査。
  - `SAST-SELFHOST-001`〜`006`: セルフホスト許容サブセット検査（可変長ドット引数、6 引数超 `case-lambda`、組み込み演算アリティ、第一級プリミティブ参照、ローカル `set!`、共有タグ `0x1` 環境における `pair?` より前の `procedure?` 検査）。
  - `SAST-CSP-001`: ステージ多相評価（Cross-Stage Persistence）におけるクロージャ／ボックス／継続の越境リフト禁止。
- **二重マシン可読出力**: `--self-sast` 起動時、`--diag-format=human|sexpr|sarif` および `--sarif-out <path>` により、構造化 S 式および OASIS SARIF 2.1.0 JSON を生成する（パス走査防止と JSON エスケープ適用済み）。
- **低レベル LIR 検証（[lir_verifier.scm](../../ulisp/lir/lir_verifier.scm)）**: Managed Dialect 命令（`%alloc`, `%managed-write-barrier`, `%capture-cc` 等）の Core LIR への残留ゼロ検証および生メモリ演算・レジスタ契約検証を実施。
- **契約・証明検証器連携（[proof_verifier.scm](../../ulisp/compiler/proof_verifier.scm) / [DSN-33-46](DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)）**: 偽造不能トークン `*proof-seal-cap*`（`eq?` 検証、`PROOF-CWE-807`）を契約境界として `define/total` 停止性証明、`define-theorem` 検証、配列境界チェック省略封緘（`:bounds-checked`）、および CTFE `:terminating` 証明を疎結合連携済み。

### 2.2 拡張アーキテクチャ：表層 CST × 共通 MIR テイント × Proof-Guided 計装

次期拡張（[Issue #1015](../issues/1015-advance-embedded-sast-dast-taint-and-hardened-c99-pipeline.md)）では、現行の構造検査を以下の 3 層へ引き上げる。

#### Layer 1: 表層 CST 監査（`frontend-attopass`）
共通 IR へ降格する前の各フロントエンド構文木で、言語固有の危険構文を遮断する。
- **R7RS Scheme / ALisp**: 未認可のグローバル副作用プリミティブ（`eval`, `system`, 無制限ファイルポート生成）の Capability なし呼び出し禁止。
- **C99 フロントエンド（[ulisp/frontend_c/](../../ulisp/frontend_c/)）**:
  - フォーマット文字列脆弱性（非定数フォーマット引数の `printf` 系：`CWE-134`）。
  - 暗黙の符号付き／符号なし整数変換や幅縮小による符号拡張・境界バイパス（`CWE-190` / `CWE-195`）。
  - プリプロセッサ段階（[preprocessor.scm](../../ulisp/frontend_c/preprocessor.scm)）での危険な再帰マクロ展開や未定義トークン連結の検知。
- **Python サブセット / 独自 DSL**: `__subclasses__`, `__globals__` 等の危険なリフレクション属性参照の静的遮断。

#### Layer 2: 共通 MIR SSA 上のクロス言語テイント追跡（[dataflow.scm](../../ulisp/compiler/dataflow.scm) 拡張）
既存の単調格子（Monotone Framework）データフロー基盤（[dataflow.scm](../../ulisp/compiler/dataflow.scm)）を拡張し、`L_mir_ssa` 上で疎なテイント格子 `⊥ (Untainted) < Tainted(source-kind) < ⊤ (Unknown/Mixed)` を計算する。
- **Source**: 外部入力ポート、`argv` / 環境変数、FFI 境界からの入力、`LLVMFuzzerTestOneInput` バッファ。
- **Sanitizer / Declassifier**: 境界検証を通過したパス（`proof_verifier.scm` による範囲証明または明示的 `sanitize` 境界）。
- **Sink**: `unsafe` 外の生ポインタ演算（`%peek-u8` / `%poke-u8`）、C99 配列添字・`memcpy` サイズ引数、ファイルシステム／OS Capability 呼び出し。
- **クロス言語追跡**: Scheme/DSL 側で汚染された変数が C99 関数（または逆方向）へ FFI 経由で渡された場合も、同一の `L_mir_ssa` 値フローグラフ上で到達可能性を 1 度だけ解析して検知する。

#### Layer 3: SAST 駆動の選択的計装（Proof-Guided Instrumentation）
SAST と証明検証器（[proof_verifier.scm](../../ulisp/compiler/proof_verifier.scm)、詳細は [DSN-33-46](DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)）を `*proof-seal-cap*` 契約経由で疎結合に連携させ、セキュリティと実行性能を両立する。
- **証明済み安全箇所**: `define/total`・`define/verified`・区間解析により境界内／非オーバーフロー／停止性が静的に証明された箇所には `:bounds-checked` / `:terminating` 封緘を付与し、**実行時チェックをゼロオーバーヘッドで省略**する。
- **未証明・テイント到達箇所**: 証明に失敗した箇所、または外部テイントが到達しうる Sink にのみ、選択的に境界検査・整数オーバーフロー検知・Fuel 減算命令を自動注入する。

### 2.3 構造化診断 S 式と AI エージェント向け最小修復プロトコル

[diagnostic.scm](../../ulisp/compiler/diagnostic.scm) が生成する構造化診断 S 式に、機械適用可能な修復ヒントフィールド（`ast-path` および `fix-hint`）を標準化する。

```scheme
(diagnostic
  (id SAST-TAINT-001)
  (cwe "CWE-120")
  (severity error)
  (location (file "parser.c") (line 142) (col 18) (ast-path (fn parse_hdr body 3 arg 1)))
  (message "Untrusted input from 'recv_buf' reaches unchecked memory write")
  (trace ((source "ffi:recv_packet" "net.scm" 28 5)
          (sink   "%poke-u8"        "parser.c" 142 18)))
  (fix-hint (patch (target-ast-path (fn parse_hdr body 3))
                   (action wrap-bounds-check)
                   (limit-expr "buf_len"))))
```

これにより、AI コーディングエージェントはソースファイル全体を再生成することなく、`ast-path` と `fix-hint` を手掛かりに最小限の `(patch ...)` で脆弱性を修正し、`ulisp --self-sast` で即時再検証する最短自己修復ループを回せる。

---

## 3. コンパイラ内蔵 DAST（動的アプリケーションセキュリティテスト）＆ 多層差分オラクル

### 3.1 現行実装済み基盤（Issue #996）

[fuzzer.scm](../../ulisp/peg/fuzzer.scm)、[lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm)、[eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm)、および `ulisp/tests/shrinker.scm` / [test_self_dast.scm](../../ulisp/tests/test_self_dast.scm) により、以下の中核機構が実装済みである。

- **最小導出高さ（`min-height`）付き PEG 文法反転ファザー（[fuzzer.scm](../../ulisp/peg/fuzzer.scm)）**: 決定論的シード PRNG（31-bit Xorshift）を用い、全 15 本の `.peg` 文法 AST から `valid` / `boundary` / `chaos` / `metamorphic` の 4 戦略で入力を自動合成する。
- **LIR Shadow VM DAST オラクル（`eval-lir-dast-oracle`）**: [lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm) 上でシャドウメモリ（ヒープ境界外・UAF・二重解放検知）、`define-mem-check`、2 層 `%poison`/`%ub` 厳格検査、ゼロ除算トラップ、および計算ステップ予算（Fuel 上限）を有効化して安全に実行する。
- **真の 3 重差分オラクル（`run-true-triple-differential-oracle`）**: ① Now 評価器 × ② LIR Shadow VM × ③ Native x86-64 ELF 実行の結果を照合し、不一致やクラッシュ時に構造認識型 Shrinker（部分木置換・`ddmin`・スカラー二分探索）で最小再現ケースを自動抽出する。

### 3.2 2 層計装実行ハーネスと PEG 文法駆動ファジング＋自動 Shrinking

本仕様では DAST 実行ハーネスを明確に 2 層として運用する。

1. **Layer 1（LIR Reference VM による高精度 DAST）**: ネイティブコード生成の前段で `<lir-vm>` を実行し、NULL ページ保護、リニアメモリ境界トラップ、UB 毒化伝播、および Fuel 枯渇トラップ（無限ループ DoS 検知）を OS プロセスクラッシュなしに捕捉する。
2. **Layer 2（ネイティブ ELF / ハードニング C99 バイナリによるブラックボックス DAST）**: 生成されたスタンドアロン ELF バイナリまたは Pass 160 出力バイナリを隔離一時ディレクトリ上で実行し、実プロセスレベルの境界入力・ABI 境界・コマンドライン引数を検証する。

### 3.3 メタモルフィック変異 × 四重差分オラクル

現行の 3 重差分オラクルを拡張し、**Pass 160（C99 バックエンド）→ GCC/Clang** および **メタトレーシング JIT（[DSN-33-23](DSN-33-23-ulisp_endogenous_meta_tracing_jit_architecture.md), [DSN-33-43](DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)）** と統合した多層差分オラクルを構成する。

- **メタモルフィック変異（意味保存摂動）**:
  - **束縛時間摂動（Binding-Time Perturbation）**: `Now`（静的）と `Later`（動的）のステージ境界を意図的に反転させ、部分評価前後で結果が変化しないか検証する。
  - **死分岐・等価コード挿入（EMI / Dead Code）**: 実行時に到達しない分岐（および最適化パス ON/OFF、例：SROA / BCE / LICM の切り替え）を注入し、最適化による境界チェックの誤消去（サイレントバグ）を炙り出す。
- **四重差分オラクル比較経路**:
  1. **Now 辞書評価**（コンパイル時参照意味論）
  2. **LIR Shadow VM**（[lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm) + 厳格 UB/Fuel トラップ）
  3. **x86-64 ネイティブ ELF**（Pass 140 / 144 自前ツールチェーン）
  4. **Pass 160 ポータブル C99 → ホスト GCC/Clang**（独立外部コンパイラによるクロスチェック）

差分不一致が発生した際は、[pass_manager.scm](../../ulisp/compiler/pass_manager.scm) の `--disable-pass` / `--dump-after` と組み合わせて「どの最適化パス・どのターゲットで意味が壊れたか」を自動バイセクト特定し、Shrinker で最小再現ケースを `ulisp/tests/` に出力する。

---

## 4. C99 フロントエンド × Pass 160（C99 バックエンド）× SAST/DAST 統合パイプライン

### 4.1 C99 → 共通 IR → C99 変換の 5 つの構造的意義

「C99 フロントエンド（[ulisp/frontend_c/](../../ulisp/frontend_c/)）→ 共通 IR（MIR/LIR）→ Pass 160 C99 バックエンド（[160_backend_c.scm](../../ulisp/backend/160_backend_c.scm)）」は単なるソース往復ではなく、コンパイラ工学およびセキュリティ実運用上、以下の 5 つの価値を持つ。

1. **フロントエンドとネイティブバックエンドの完全切り分け（差分オラクル）**: C99 プログラムの動作異常時、Pass 160 出力を GCC/Clang でビルドして突合することで、「C99 フロントエンド／MIR 変換のバグ」と「x86-64 コード生成／ABI のバグ」を分離できる。
2. **未対応 CPU アーキテクチャへの即時移植**: 自前ネイティブバックエンドを持たないターゲット（RISC-V、Cortex-M 等）に対しても、マクロ展開・型解決・構造体レイアウト計算済みのフラットで純粋なポータブル C99 を供給できる。
3. **コンパイル時安全計装の注入（Source-to-Source Hardening）**: プリプロセス後の型付き IR・MIR 上で SAST / テイント / 境界チェックを織り込み、安全化済み C99 として再出力できる。
4. **多言語混在コードの単一 C99 ソース統合**: R7RS Scheme、Python サブセット、独自 DSL と C99 コードを共通 IR 上で結合し、外部ビルドシステム不要の自己完結型単一 C99 ソース（または共有ライブラリ用 C ソース）へパッケージングできる。
5. **外部バックエンド最適化の借用**: ULisp 上で高水準解析・SAST 最適化を終えたコードを GCC/Clang `-O3` へ渡し、SIMD ベクトル化等の恩恵を併用できる。

### 4.2 セキュリティ特化出力モード（`--emit-hardened-c99` / `--emit-libfuzzer-harness`）

Pass 160（[160_backend_c.scm](../../ulisp/backend/160_backend_c.scm)）および [c_driver.scm](../../ulisp/driver/c_driver.scm) に以下の 2 つのセキュリティ出力モードを新設する（[Issue #1015](../issues/1015-advance-embedded-sast-dast-taint-and-hardened-c99-pipeline.md)）。

```mermaid
flowchart LR
    Src["入力ソース<br/>(レガシー C99 / Scheme + C99 混在)"] --> FE["C99/Scheme フロントエンド<br/>(マクロ展開・Sema・CST 監査)"]
    FE --> MIR["共通 MIR SSA<br/>(テイント追跡・Proof 検証)"]
    MIR -->|"Proof-Guided 選択的計装<br/>(境界チェック / オーバーフロー / Fuel)"| P160["Pass 160 (160_backend_c.scm)"]
    P160 -->|"--emit-hardened-c99"| HardC["ハードニング済み単一 C99<br/>(任意の組込み/GCC/Clang でビルド可能)"]
    P160 -->|"--emit-libfuzzer-harness"| FuzzC["LLVMFuzzerTestOneInput 付き C99<br/>(clang -fsanitize=fuzzer,address,undefined)"]
```

1. **`--emit-hardened-c99`（レガシー C99 自動堅牢化モード）**:
   - 複雑な `#ifdef` やネストマクロを正規化・展開しつつ、MIR テイント解析と `proof_verifier.scm` の結果に基づき、**安全証明が取れなかった配列アクセス・整数演算・ループにのみ境界チェック／オーバーフロー罠／Fuel 減算を埋め込んだ単一ポータブル C99 ソース**を出力する。
   - 多言語混在プロジェクト（例：DSL で書いた入力パーサ＋既存 C99 エンジン）も言語境界を跨いだテイント監査済みの 1 ファイル C99 として出荷できる。
2. **`--emit-libfuzzer-harness`（外部カバレッジ誘導ファザー直結モード）**:
   - 対象エントリ関数に対し `int LLVMFuzzerTestOneInput(const uint8_t *Data, size_t Size)` 互換ハーネスとテイント／境界監視フックを自動生成して C99 出力に付与する。
   - ホストの `clang -fsanitize=fuzzer,address,undefined`（または AFL++）でビルドするだけで、ULisp 独自の `<lir-vm>` 検証に加え、業界標準のカバレッジ誘導型ファジングと ASan/UBSan をシームレスに連動できる。

---

## 5. ブートストラップ閉ループ統合と段階的導入ロードマップ

ULisp の 3 段階セルフホスティング（[bootstrap.sh](../../ulisp/bootstrap.sh)：Stage 1 → Stage 2 → Stage 3）に SAST・DAST を段階的に組み込み、コンパイラ開発者とフロントエンド利用者の双方に対して継続的な安全性保証を提供する。

| フェーズ | 対象機能と主要コンポーネント | 状態 / 対応 Issue | 完了・品質ゲート基準 |
| :---: | :--- | :---: | :--- |
| **Phase 1** | **基礎 Self-SAST ＆ Self-DAST 確立**：`define-attopass-suite`（CWE-119/843/400, Self-Host 001〜006, CSP-001）、SARIF 2.1.0 出力、PEG 反転ファザー（15 文法）、3 重差分オラクル＋Shrinker | **完了** ([Issue #993](../issues/closed/993-implement-self-sast-fused-attopass-and-sarif-gate.md), [Issue #996](../issues/closed/996-implement-self-dast-peg-fuzzing-triple-oracle-and-shrinking.md)) | `test_self_sast` / `test_self_dast` 全 PASS、違反 0 件 |
| **Phase 2** | **C99 `frontend-attopass` ＆ MIR クロス言語テイント ＆ Pass 160 ハードニング出力**：表層 C99 監査（CWE-134/190/195）、`dataflow.scm` テイント格子、Proof-Guided 選択的計装、`--emit-hardened-c99` / `--emit-libfuzzer-harness` | **起票・計画中** ([Issue #1015](../issues/1015-advance-embedded-sast-dast-taint-and-hardened-c99-pipeline.md)) | クロス言語テイント検出テスト PASS、libFuzzer ハーネス正常ビルド・動作 |
| **Phase 3** | **ブートストラップ完全閉ループ化 ＆ 四重差分・自動修復**：`bootstrap.sh` への Self-SAST + 時間制限 Self-DAST 必須組込、Pass 160 経由 4 経路差分オラクル＋メタモルフィック摂動、`diagnostic.scm` `(patch ...)` 自動修復ループ | **起票・計画中** ([Issue #1015](../issues/1015-advance-embedded-sast-dast-taint-and-hardened-c99-pipeline.md)) | `Stage 2 == Stage 3` 一致＋Self-SAST/Self-DAST ゲート通過、CI 常時回帰ゼロ |

### 5.1 将来の個別製品切り出しを見据えた疎結合設計方針

SAST・DAST（本書 `DSN-33-45`）および証明検証器（[DSN-33-46](DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)）は、まずは ULisp コンパイラ内蔵機能として高速に開発・自己適用を進めるが、将来的にそれぞれ **独立した単体製品（スタンドアロン SAST/DAST ツール、独立検証器）として切り出す可能性が大きい**。そのため、コンパイラ本体とのインターフェースは **共通 IR（`L_mir_ssa` / `L_lir_core`）S 式、`(diagnostic ...)` / SARIF 2.1.0 出力、および `*proof-seal-cap*` 封緘トークン契約** のみに限定し、コンパイラ内部の可変状態へ直接依存しない疎結合構成を維持する（詳細は [DSN-33-46 §5](DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md#5-将来の個別製品切り出しを見据えた疎結合モジュール設計) を参照）。
