# [DSN-33] ULISP 包括設計仕様書: S式メタコンパイラ基盤 ＆ 多重バックエンド（C99 / LLVM IR / ネイティブマシン語）アーキテクチャ全体地図
## 〜 「S式で書かれた小さなインタプリタ」を Lisp トランスレータが解析・部分評価し、C99 / x86-64 / AArch64 ネイティブへと導く Pure Scheme 完結型メタコンパイラ基盤 〜

- **文書番号**: `DSN-33`
- **4層アーキテクチャ構成（個別正本仕様書一覧）**:
  - **【10番台: コアコンパイラ（Frontend → Middle-End → Target Backend）】**
    - [[DSN-33-11] ULisp 多言語フロントエンド（C99/Scheme）共通基盤 ＆ 構文・意味解析・CTFE アーキテクチャ設計書](DSN-33-11-ulisp_multilingual_frontend_and_ctfe_architecture.md) *(旧 DSN-33-02)*
    - [[DSN-33-12] ULisp 階層型パス融合（Pipeline / Pass / Nanopass / Picopass）＆ DAG 最適化基盤設計書](DSN-33-12-ulisp_pipeline_pass_nanopass_picopass_dag_architecture.md) *(旧 DSN-33-01)*
    - [[DSN-33-13] ULisp 型付き機械語 LIR・2層 Dialect 分離・ゼロコスト ABI ＆ 多重ターゲットバックエンド（x86-64 / Portable C / ELF リンカ）アーキテクチャ設計書](DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md) *(旧 DSN-33-08)*
  - **【20番台: 特殊化・JIT・言語ワークベンチ（Meta-Compilation & Specialization）】**
    - [[DSN-33-21] ULisp ステージ多相メタコンパイラ ＆ 二村射影フラクタル実行基盤設計書](DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md) *(旧 DSN-33-03)*
    - [[DSN-33-22] ULisp 言語ワークベンチ（Language Workbench）: ゲスト言語オブジェクトモデル・PEG構文解析フロントエンド・Direct Cogen コンパイラ自動生成 ＆ デバッグ透過性アーキテクチャ設計書](DSN-33-22-ulisp_language_workbench_interpreter_generator_and_guest_runtime_architecture.md) *(旧 DSN-33-04)*
    - [[DSN-33-23] ULisp 内因的メタトレーシング JIT アーキテクチャ包括設計書](DSN-33-23-ulisp_endogenous_meta_tracing_jit_architecture.md) *(旧 DSN-33-05 / 旧 DSN-34)*
  - **【30番台: ランタイム・OS境界（Runtime Substrate）】**
    - [[DSN-33-31] ULisp Zero-libc / Freestanding Pure Scheme ベアメタルランタイム包括設計書](DSN-33-31-ulisp_zero_libc_pure_scheme_bare_metal_runtime.md) *(旧 DSN-33-07 / 旧 DSN-36)*
  - **【40番台: 検証・実証・ベンチマーク（Verification, Reference VM & Case Studies）】**
    - [[DSN-33-41] ILisp・ULisp AOT・ULisp JIT 3種実行系 継続的性能評価・ベンチマーク基盤設計書](DSN-33-41-ulisp_ilisp_aot_jit_continuous_benchmarking_framework.md) *(旧 DSN-33-06 / 旧 DSN-35)*
    - [[DSN-33-42] ULisp LIR 実行可能形式意味論・参照 VM（`<lir-vm>`）＆ 翻訳検証・性質検証アーキテクチャ設計書](DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
    - [[DSN-33-43] ULisp 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) *(旧 DSN-33-24)*
    - [[DSN-33-44] ULisp Lua (C言語実装) コンパイル ＆ musl libc セルフホスト実証アーキテクチャ設計書](DSN-33-44-ulisp_lua_c_codebase_compilation_and_self_hosting_architecture.md) *(旧 DSN-33-32 / 旧 DSN-33-09)*
    - [[DSN-33-45] ULisp コンパイラ内蔵 SAST / DAST・多層差分オラクル ＆ ハードニング C99 パイプラインアーキテクチャ設計書](DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)
    - [[DSN-33-46] ULisp コンパイラ内蔵証明検証器（Lean 型契約・機能等価性検証 ＆ Verified AI Superoptimization）アーキテクチャ設計書](DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
- **文書ステータス**: `APPROVED / MASTER-ARCHITECTURE-MAP`
- **関連設計書**:
  - [DSN-01 (High-Level Architecture)](DSN-01-high_level_design.md)
  - [DSN-29 (Python-LISP Integrated Architecture Specification - pylisp)](DSN-29-python_lisp_integrated_architecture_specification.md)
  - [DSN-31 (ILISP R7RS Core Architecture Specification)](DSN-31-ilisp_r7rs_intelligence_lisp_architecture_specification.md)
  - [DSN-32 (AILisp Agent Lisp Architecture Specification)](DSN-32-ailisp_agent_lisp_architecture_specification.md)
  - [DSN-37 (Synapse Dual-Plane Concurrent Runtime Architecture)](DSN-37-synapse_dual_plane_concurrent_runtime_architecture.md)
- **【主査・報告】 IT Specialist (Programming Languages & Compilers / PLC) / Systems Architect (SA)**
- **【共同主査】 Project Manager (PM) / Software Development (SWD) / Software Quality Assurance Specialist (QA)**
- **【参画・協調】 16 大専門エージェント全員 (PM, SEC, SA, QA, DBA, NET, NLP, STR, SM, EMB, AUD, DES, EDU, SWD, APS, PLC)**

---

## 目次

- [1. 概要と「A, I, U」3言語統合アーキテクチャ](#1-概要とa-i-u3言語統合アーキテクチャ)
- [2. 4層設計体系と責務境界マップ](#2-4層設計体系と責務境界マップ)
  - [2.1 全体データフローと 4 層構成](#21-全体データフローと-4-層構成)
  - [2.2 親文書が統括する横断不変条件（メモリ・GC・セルフホスト・ILisp 連携）](#22-親文書が統括する横断不変条件メモリgcセルフホストilisp-連携)
- [3. ディレクトリ構成と品質ゲート](#3-ディレクトリ構成と品質ゲート)

---

## 1. 概要と「A, I, U」3言語統合アーキテクチャ

本仕様書は、プラットフォームにおける最下層の実行・変換基盤 **ULISP (Underlying LISP / Universal Meta-Compiler Substrate)** の全体地図である。各サブシステムの詳細仕様は 10〜40 番台の個別正本設計書へ分離・委譲しており、本書では全体構造・層間境界・横断不変条件のみを規定する。

### 1.1 レイヤー役割分担 (Agent ── Infrastructure ── Underlying)

```text
+===============================================================================+
|                   ALisp (Agent & Assurance Layer / DSN-32)                    |
|   - AI エージェント安全統制 (with-fuel, with-caps, define/c)                  |
+===============================================================================+
                                       │  [マクロ脱糖 / AST 委譲]
                                       ▼
+===============================================================================+
|                 ILisp (Infrastructure & Intelligence Layer / DSN-31)          |
|   - R7RS-small/large 準拠、衛生的マクロ展開、Python 相互運用、記号推論        |
+===============================================================================+
                                       │  [AOT Backend B / メタコンパイル委譲]
                                       ▼
+===============================================================================+
|               ULisp (Underlying & Meta-Compiler Substrate / DSN-33)           |
|   - C99 / Scheme 多言語フロントエンド ＆ Nanopass / Picopass DAG 最適化        |
|   - ステージ多相部分評価・Direct Cogen・内因的メタトレーシング JIT            |
|   - 型付き LIR ＆ x86-64 / AArch64 / C99 / ELF64 直接コード生成               |
|   - 外部依存ゼロのセルフホスティング (Stage 2 == Stage 3 ビット完全一致)       |
+===============================================================================+
```

### 1.2 ULisp 設計の 3 つの柱
1. **Underlying（基底・低水準制御）**: CPU レジスタ、SysV AMD64 ABI、ELF64 セクション再配置、Linux 生システムコールを直接制御する。
2. **Ultimate（自己完結性・独立性）**: JVM・LLVM・外部リンカ（本番ビルド経路）や C 標準ライブラリへの依存を排し、純粋 Scheme 実装の自分自身を 3 段階でセルフホスティングできる。
3. **Meta-Compiler Substrate（メタコンパイラ基盤）**: S式で記述された評価器や DSL を入力とし、抽象解釈・部分評価（二村射影）・トレーシング JIT によって最適化された目的コードおよびスタンドアロンコンパイラを生成する。

---

## 2. 4層設計体系と責務境界マップ

### 2.1 全体データフローと 4 層構成

ULisp の設計文書群は「仕組み（10/20/30番台）」と「検証・実証（40番台）」を明確に分離した 4 層構造を採る。

```mermaid
flowchart TB
    subgraph L10 ["10番台: コアコンパイラ層"]
        D11["DSN-33-11<br/>多言語フロントエンド (Scheme/C99) ＆ CTFE"]
        D12["DSN-33-12<br/>4階層パス (Pipeline/Pass/Nanopass/Picopass) ＆ DAG"]
        D13["DSN-33-13<br/>型付き機械語 LIR・x86-64 / C / ELF リンカ"]
        D11 --> D12 --> D13
    end

    subgraph L20 ["20番台: 特殊化・JIT・DSL 層"]
        D21["DSN-33-21<br/>ステージ多相部分評価 ＆ 4値 BTA"]
        D22["DSN-33-22<br/>言語ワークベンチ (PEG / Frame / Direct Cogen)"]
        D23["DSN-33-23<br/>内因的メタトレーシング JIT (shift/reset / W^X)"]
    end

    subgraph L30 ["30番台: ランタイム層"]
        D31["DSN-33-31<br/>Zero-libc / Bare-Metal Pure Scheme ランタイム"]
    end

    subgraph L40 ["40番台: 検証・参照 VM・実証層"]
        D42["DSN-33-42<br/>LIR 形式意味論・参照 VM (&lt;lir-vm&gt;) ＆ 翻訳検証"]
        D41["DSN-33-41<br/>ILisp / AOT / JIT 継続的ベンチマーク基盤"]
        D43["DSN-33-43 (旧24)<br/>実証: Scheme インタプリタ 3方式統合 ＆ 四重オラクル"]
        D44["DSN-33-44 (旧32)<br/>実証: Lua 5.x / musl libc セルフホストビルド"]
        D45["DSN-33-45<br/>内蔵 SAST/DAST・多層オラクル ＆ ハードニング C99"]
        D46["DSN-33-46<br/>内蔵証明検証器 (Lean 型契約・機能等価性・AI Superopt)"]
    end

    L20 -->|"Lowering / .rodata"| D13
    D13 -->|"実行基盤"| D31
    D13 <-->|"意味論オラクル / TV"| D42
    L10 --> D44
    L20 --> D43
    D42 --> D43
    L10 -->|"CST/IR/C99監査"| D45
    D42 <-->|"Shadow VM / 4重検証"| D45
    D42 -->|"SSOT意味論"| D46
    D45 <-->|"Proof封緘 / 契約連携"| D46
```

| 層 | 文書番号 | 単一責務（正本） |
| :---: | :---: | :--- |
| **10** | **[DSN-33-11](DSN-33-11-ulisp_multilingual_frontend_and_ctfe_architecture.md)** | Scheme / C99 フロントエンド、Source Span、Binding ID、CTFE、数値塔、`.sbi` キャッシュ |
| **10** | **[DSN-33-12](DSN-33-12-ulisp_pipeline_pass_nanopass_picopass_dag_architecture.md)** | 4階層パス、変換 (`pico`)・解析 (`femto`)・検査 (`atto`) の責務分離、融合・2次元 DAG |
| **10** | **[DSN-33-13](DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)** | Core/Managed LIR 分離、`define-value-repr`、SysV ABI、Braun SSA、x86-64/C/ELF バックエンド |
| **20** | **[DSN-33-21](DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)** | `<stage-dict>` (`Now`/`Later`)、4値 BTA 束、PSDS、`stage-poly-lower`、`.rodata` 凍結 |
| **20** | **[DSN-33-22](DSN-33-22-ulisp_language_workbench_interpreter_generator_and_guest_runtime_architecture.md)** | ゲストオブジェクトモデル、PEG 構文解析、`FrameDescriptor`、Direct Cogen CLI 合成、DWARF 透過性 |
| **20** | **[DSN-33-23](DSN-33-23-ulisp_endogenous_meta_tracing_jit_architecture.md)** | 限定継続トレース記録、ガード除去・仮想化、W^X メモリ保護、Deopt トランポリン |
| **30** | **[DSN-33-31](DSN-33-31-ulisp_zero_libc_pure_scheme_bare_metal_runtime.md)** | `libc` 完全排除、Linux 生システムコール、スタンドアロン実行バイナリランタイム |
| **40** | **[DSN-33-41](DSN-33-41-ulisp_ilisp_aot_jit_continuous_benchmarking_framework.md)** | ILisp / ULisp AOT / ULisp JIT の継続的性能評価・回帰検知基盤 |
| **40** | **[DSN-33-42](DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)** | `define-lir-op` 形式意味論、2層 UB モデル、参照 VM (`<lir-vm>`)、パス単位翻訳検証 |
| **40** | **[DSN-33-43](DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)** | Scheme インタプリタ自動生成 3 方式統合（Case-A/B/C）と四重差分オラクル実証 *(旧 DSN-33-24)* |
| **40** | **[DSN-33-44](DSN-33-44-ulisp_lua_c_codebase_compilation_and_self_hosting_architecture.md)** | C99 フロントエンド＋バックエンドによる Lua 5.x・musl libc セルフホストビルド実証 *(旧 DSN-33-32)* |
| **40** | **[DSN-33-45](DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)** | コンパイラ内蔵 SAST（MIR テイント・CST/LIR 監査）・DAST（PEG 反転・4 重オラクル）・Pass 160 ハードニング C99 |
| **40** | **[DSN-33-46](DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)** | コンパイラ内蔵証明検証器（Lean 型契約・記号実行/Cut Point 機能等価性・Verified AI Superoptimization） |

### 2.2 親文書が統括する横断不変条件（メモリ・GC・セルフホスト・ILisp 連携）

個別設計書を横断して常に維持されるコア不変条件を以下に定める：

1. **64ビット値表現と値表現プラグイン**:
   - 下位タグ付きポインタ（Tagged Pointer）および NaN-boxing は `define-value-repr`（`DSN-33-13`）とワークベンチ表現（`DSN-33-22`）を通じて統一管理される。
2. **Cheney's 2-Space コピー GC とシャドウスタック整合**:
   - 実行時ヒープ回収は Scheme 主導のゼロアロケーション Cheney 2-space GC を基本とし、AOT 生成コードおよびメタトレーシング JIT（`DSN-33-23`）はセーフポイントおよびループ境界で GC ルートの生存整合性を保証する。
3. **3段階セルフホスティング不動点（Determinism Fixpoint）**:
   - Stage 1（シードバイナリ生成）→ Stage 2（Stage 1 による自己コンパイル）→ Stage 3（Stage 2 による自己コンパイル）において、`Stage 2` と `Stage 3` の出力（アセンブリ / ELF64）がビット単位で完全一致する（`diff == 0`）。
4. **ILisp AOT バックエンド統合（`DSN-31` Backend B）**:
   - `ilisp/backend/ulisp_codegen/` を経由し、ILisp の S式 AST を ULisp の AOT コンパイルパイプラインへ委譲して単一ネイティブ ELF バイナリを生成する。

---

## 3. ディレクトリ構成と品質ゲート

### 3.1 `ulisp/` サブディレクトリ構成

```text
ulisp/
├── Makefile / bootstrap.sh  # ビルド・並列テスト・3段階セルフホスティング検証
├── compiler.scm             # コアコンパイラ統合エントリポイント
├── frontend/                # Scheme フロントエンド（マクロ展開・脱糖・解析）
├── frontend_c/              # C99 フロントエンド（CPP・字句/構文/意味解析・LIR降格）
├── compiler/                # PassManager・ステージ多相・CTFE・.sbi シリアライザ
├── lir/                     # Typed Machine LIR・Braun SSA・最適化・形式意味論・Verifier
├── backend/                 # x86-64 / AArch64 / Portable C コード生成・Assembler・ELF リンカ
├── vm/                      # 純粋 Scheme 製 LIR 参照仮想マシン (<lir-vm>)
├── jit/                     # 内因的メタトレーシング JIT（delimcc, tracer, pe, virtuals, W^X）
├── workbench/               # 言語ワークベンチ（FrameDescriptor, Direct Cogen, タグ表現）
├── peg/                     # PEG 文法コンパイラ・パーサー生成基盤
├── runtime/                 # Zero-libc / Freestanding Pure Scheme ランタイム
├── lib/                     # Scheme 標準ライブラリ（eval, property, arithmetic 等）
├── driver/                  # CLI / JIT / C99 統合ドライバ
├── tests/                   # ユニット・結合・差分ファジング・翻訳検証テストスイート
├── benchmarks/              # AOT / JIT / C99（Lua 等）性能評価スイート
├── scripts/                 # プロファイル・補助検査スクリプト
├── tools/                   # 開発補助ツール
└── docs/                    # 開発者向け正典仕様（spec_lir.md, guide_testing.md 等）
```

### 3.2 4大品質ゲートとテスト基準

すべての変更は、以下の品質ゲートを通過することを完了条件とする（詳細は [DSN-33-41](DSN-33-41-ulisp_ilisp_aot_jit_continuous_benchmarking_framework.md)、[DSN-33-42](DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)、[DSN-33-45](DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)、[DSN-33-46](DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)、および [guide_testing.md](../../ulisp/docs/guide_testing.md) を参照）：

1. **構文・静的解析ゲート**: `make py_compile && make static_analysis` および `make -C ulisp lint_sexpr verify_zero_gauche` がエラー 0 件。
2. **高速回帰 ＆ 全テストゲート**: `make -C ulisp test_fast` / `make -C ulisp check_scheme_no_diff` / 対象ドメインテストスイートが 100% PASS。
3. **セルフホスティング不動点ゲート**: 3段階ブートストラップ（`Stage 2 == Stage 3`）のビット単位完全一致。
4. **ドキュメント・台帳整合ゲート**: `docs/` 配下の相対パスリンク切れ 0 件、絶対パス参照 0 件、[MNG-01-document_ledger.md](../processes/MNG-01-document_ledger.md) との完全同期。
