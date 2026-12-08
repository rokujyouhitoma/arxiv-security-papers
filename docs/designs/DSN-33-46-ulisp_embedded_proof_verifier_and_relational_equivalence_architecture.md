# [DSN-33-46] ULisp コンパイラ内蔵証明検証器（Lean 型契約・機能等価性検証 ＆ Verified AI Superoptimization）アーキテクチャ設計書

- **文書番号**: `DSN-33-46`
- **親文書**: [DSN-33 (ULISP 包括設計仕様書)](DSN-33-ulisp_underlying_x86_native_aot_compiler_architecture_specification.md)
- **階層**: 第 4 層（検証・実証・ベンチマーク）
- **ステータス**: `ACTIVE / V4-SPECIFICATION (Tacit/NoCompiler/LARK/LRAT-TCB & 4-Stage Audit Extended)`
- **関連設計書**:
  - [DSN-33-11 (多言語フロントエンド ＆ CTFE)](DSN-33-11-ulisp_multilingual_frontend_and_ctfe_architecture.md)
  - [DSN-33-12 (階層型パス融合・Nanopass/Attopass)](DSN-33-12-ulisp_pipeline_pass_nanopass_picopass_dag_architecture.md)
  - [DSN-33-13 (型付き機械語 LIR・多重ターゲットバックエンド)](DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
  - [DSN-33-21 (ステージ多相メタコンパイラ ＆ 二村射影)](DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)
  - [DSN-33-42 (LIR 実行可能形式意味論・参照 VM・翻訳検証)](DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [DSN-33-44 (Lua C コードベース ＆ セルフホスト実証)](DSN-33-44-ulisp_lua_c_codebase_compilation_and_self_hosting_architecture.md)
  - [DSN-33-45 (コンパイラ内蔵 SAST / DAST ＆ ハードニング C99)](DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)
- **関連 Issue**:
  - [Issue #994 (Lean 型契約検証ゲート：define/total・define-theorem・BCE/Fuel 省略)](../issues/closed/994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md) *(実装済み基盤)*
  - [Issue #997 (LIR 実行可能形式意味論・パス単位 VM 翻訳検証)](../issues/closed/997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md) *(実装済み基盤)*
  - [Issue #1005 (Lua 5.4.7 全 7 ワークロード GCC -O2 全面撃破)](../issues/1005-beat-gcc-o2-across-all-lua-547-workloads.md) *(適用ターゲット)*
  - [Issue #1016 (内蔵証明検証器 v2：機能等価性検証・S 式証明書 ＆ Verified AI Superoptimization)](../issues/closed/1016-implement-embedded-proof-verifier-relational-equivalence-and-ai-superopt.md) *(実装済み v2 基盤)*
  - [Issue #1038 (Phase F1: TCB 検証カーネル分離 ＆ `define-obs-spec` 導入)](../issues/closed/1038-split-proof-verifier-tcb-kernel-and-add-define-obs-spec.md) *(実装済み)*
  - [Issue #1039 (Phase F2: マルチ Matching Points ＆ ガード付き投機フォールバック検証)](../issues/closed/1039-implement-multi-matching-points-and-guarded-fallback-simulation.md) *(実装済み)*
  - [Issue #1040 (Phase F3: 純粋 Scheme BV/CDCL ソルバ ＆ 具体反例生成)](../issues/closed/1040-implement-pure-scheme-bv-cdcl-solver-and-counterexample-gen.md) *(実装済み)*
  - [Issue #1041 (Phase F4: ABI 構造安全 ＆ 定数時間性セキュリティ検査器)](../issues/closed/1041-implement-abi-safety-and-constant-time-security-checker.md) *(実装済み)*
  - [Issue #1042 (Phase F5: Reference VM 事前フィルタ ＆ 反例クロスチェック統合)](../issues/closed/1042-integrate-lir-vm-differential-prefilter-and-counterexample-crosscheck.md) *(実装済み)*
  - [Issue #1043 (Phase F6: プロファイラ連動検証済み LIR パッチ自動適用パイプライン)](../issues/closed/1043-build-profiler-driven-verified-lir-patch-superopt-pipeline.md) *(実装済み)*
  - [Issue #1044 (Phase N1: `L_lir_core` 型付きアセンブリ契約・`borrow` ケイパビリティ ＆ `Meets` 検査器)](../issues/closed/1044-implement-typed-lir-capability-contracts-and-meets-verifier.md) *(実装済み)*
  - [Issue #1045 (Phase N2: ケイパビリティ由来非重複 Unary Facts の Term DAG 連携 ＆ `equiv_of_meets` 厳密合成)](../issues/closed/1045-connect-capability-unary-facts-to-dag-symexec-and-strict-equiv-of-meets.md) *(実装済み)*
  - [Issue #1046 (Phase N3: `safe skeleton` / `verify-text` バイナリ機械語突合ツール)](../issues/closed/1046-implement-safe-skeleton-and-verify-text-binary-matching-tool.md) *(実装済み)*
  - [Issue #1047 (Phase N4: 自前 ELF 逆アセンブル・CFG 復元 ＆ 意味論的差分解析 `analyze diff`)](../issues/closed/1047-implement-elf-disasm-cfg-and-semantic-analyze-diff-toolkit.md) *(実装済み)*
  - [Issue #1058 (Phase V4-1: `bv_solver.scm` の非信頼探索器 `bv_search` と極小 TCB `lrat_checker` への分離)](../issues/1058-split-bv-solver-into-untrusted-search-and-minimal-lrat-checker.md) *(次期 V4 拡張)*
  - [Issue #1059 (Phase V4-2: 4 段階証明監査プロトコル・空虚前提 SAT 検査 ＆ モデル境界明文化)](../issues/1059-implement-4-stage-proof-audit-and-vacuous-precondition-checks.md) *(次期 V4 拡張)*
  - [Issue #1060 (Phase V4-3: `equiv-proof` v2 検証済みプログラム分割 Compositional Region Splitting)](../issues/1060-add-compositional-region-splitting-to-equiv-proof-v2.md) *(次期 V4 拡張)*
  - [Issue #1061 (Phase V4-4: 非停止トレース模倣・インタプリタ仕様リファインメント ＆ JIT Deopt 統合)](../issues/1061-extend-equivalence-to-trace-simulation-interpreter-refinement-and-jit-deopt.md) *(次期 V4 拡張)*
  - [Issue #1062 (Phase V4-5: 分離論理フレーム規則 `modifies`/`preserves` ＆ Stage 5b 実機ベンチマーク有意性ゲート)](../issues/1062-add-separation-logic-frame-rule-and-hardware-benchmark-significance-gate.md) *(次期 V4 拡張)*

---

## 目次

- [1. 概要と基本設計思想](#1-概要と基本設計思想)
  - [1.1 「生成・探索」と「検証（極小 TCB カーネル）」の完全分離](#11-生成探索と検証極小-tcb-カーネルの完全分離)
  - [1.2 DSN-33-42 / DSN-33-45 との責務境界](#12-dsn-33-42--dsn-33-45-との責務境界)
- [2. 現行実装済み基盤（`proof_verifier.scm` / Issue #994・#1016）](#2-現行実装済み基盤proof_verifierscm--issue-9941016)
- [3. 機械語・LIR レベルの機能等価性検証アーキテクチャ](#3-機械語lir-レベルの機能等価性検証アーキテクチャ)
  - [3.1 単一正本（SSOT）上の 3 層等価性定義（`ObsEq` / `PartialEquiv` / `TotalEquiv`）](#31-単一正本ssot上の-3-層等価性定義obseq--partialequiv--totalequiv)
  - [3.2 LIR 記号実行・算術/キャリー正規化・条件付き書き換え補題](#32-lir-記号実行算術キャリー正規化条件付き書き換え補題)
  - [3.3 ループ等価性のための S 式証明書（Cut Point ＆ 関係不変条件）と単項事実再利用](#33-ループ等価性のための-s-式証明書cut-point--関係不変条件と単項事実再利用)
  - [3.4 固定 ABI 観測スペック（`define-obs-spec`）・マルチ Matching Points・ガード付き投機フォールバック（`equiv-proof` v2）](#34-固定-abi-観測スペックdefine-obs-specマルチ-matching-pointsガード付き投機フォールバックequiv-proof-v2)
  - [3.5 純粋 Scheme ビットベクトル決定手続き（`bv_solver.scm`）＆ 構造・定数時間性検査（`security_check.scm`）](#35-純粋-scheme-ビットベクトル決定手続きbv_solver_scm-構造定数時間性検査security_checkscm)
  - [3.6 `L_lir_core` 型付きアセンブリ契約（メモリケイパビリティ `borrow` ＆ ランク関数 `decreases`）と `equiv_of_meets` 厳密合成](#36-l_lir_core-型付きアセンブリ契約メモリケイパビリティ-borrow--ランク関数-decreasesと-equiv_of_meets-厳密合成)
- [4. Tacit 型 5 段階 Verified AI Superoptimization パイプライン ＆ 任意 Lean 4 エクスポート](#4-tacit-型-5-段階-verified-ai-superoptimization-パイプライン--任意-lean-4-エクスポート)
  - [4.1 バイナリ検証・ELF 差分ツールキット（`safe skeleton` / `verify-text` / `analyze diff`）](#41-バイナリ検証elf-差分ツールキットsafe-skeleton--verify-text--analyze-diff)
- [5. 将来の個別製品切り出しを見据えた疎結合モジュール設計](#5-将来の個別製品切り出しを見据えた疎結合モジュール設計)
  - [5.1 TCB 極小化ディレクトリ構成（`ulisp/axiom/equiv/`）](#51-tcb-極小化ディレクトリ構成ulispaxiomequiv)
  - [5.2 証明監査・信頼境界・モデル乖離監視プロトコル（4 段階監査）](#52-証明監査信頼境界モデル乖離監視プロトコル4-段階監査)
- [6. 段階的導入ロードマップ](#6-段階的導入ロードマップ)

---

## 1. 概要と基本設計思想

汎用コンパイラの `-O2` / `-O3` 最適化は、コンパイル時間制限や汎用性、あるいは呼び出し元アプリ固有の入力範囲制約（例：$0 \le x < 2^{16}$）やターゲット CPU 固有命令を活かしきれないことがある。本設計書は、NoCompiler（Lean 4 による型付きアセンブリ検証および機能等価性検証）の設計思想を取り入れ、ULisp が既に保有する **[proof_verifier.scm](../../ulisp/compiler/proof_verifier.scm)**（`define/total`, `define-theorem`, `*proof-seal-cap*`）と **[lir_semantics.scm](../../ulisp/lir/lir_semantics.scm)**（`define-lir-op` 単一正本）を拡張した **コンパイラ内蔵証明検証器（Embedded Proof Verifier v2）** のアーキテクチャを定義する。

### 1.1 「生成・探索」と「検証（極小 TCB カーネル）」の完全分離

本アーキテクチャの中核原則は、**「最適化候補や証明書を生成する AI エージェント／外部探索器を一切信頼せず、独立した小さな証明検証カーネルだけが採用可否を決定する」** 点にある（TCB: Trusted Computing Base の極小化）。

```mermaid
flowchart LR
    Prof["1. ホット関数抽出<br/>(Profiler / Benchmark)"] --> Orig["通常コンパイル済み<br/>L_lir_core ホット関数 (cL)"]
    Orig --> Agent["2. AI エージェント書き換え探索<br/>(未信頼: 任意の最適化を探索)"]
    Agent -->|"最適化候補 (cR) ＋<br/>equiv-proof v2 (Matching Points /補題)"| Prefilter["3. Reference VM 差分フィルタ<br/>(lir_interpreter.scm ms 級弾き)"]
    Prefilter -->|"明らかなバグ"| Agent
    Prefilter -->|"事前検査通過"| Kernel["4. 内蔵 Axiom 極小 TCB カーネル<br/>(symexec + normalize + bv_solver + security_check)"]
    Kernel -->|"失敗: (diagnostic ...)<br/>反例・失敗 Matching Point"| Agent
    Kernel -->|":equiv-verified #t<br/>(*proof-seal-cap* 封緘)"| Backend["5. LIR パッチ適用 (Pass 133+)<br/>ELF / C99 / AArch64 出力"]
```

- **AI エージェント側**: 分岐除去（`cmov` / ビット演算化）、命令スケジューリング、ループ内の冗長リロードのレジスタ保持＋比較フォールバック（ICU 型投機最適化）、入力範囲制約を活かした数式簡約などを自由に探索し、候補プログラム `cR` と `equiv-proof` v2 S 式証明書を出力する。重い CDCL/SMT 探索（`bv_search`）も非信頼探索層としてここに位置づけ、探索アルゴリズムの不具合が TCB を侵さない構造とする。
- **証明検証カーネル側（`(ulisp axiom equiv)`）**: 候補の探索手法や探索器の正しさには一切依存せず（高速計算結果を無検証公理として受理しない原則：`native_decide` 型リスク排除）、単一正本 `lir_semantics.scm` に基づいて **Matching Points シミュレーション＋ガード付きフォールバック＋LRAT 証明書検査 (`lrat_checker`)＋ABI/定数時間性検査** を機械的に検査し、合格した場合のみ偽造不能トークン `*proof-seal-cap*` と `:equiv-verified #t` を付与してバックエンドへ引き渡す。

### 1.2 DSN-33-42 / DSN-33-45 との責務境界

| 文書番号 | 単一責務（正本） | 主な対象・手法 |
| :---: | :--- | :--- |
| **[DSN-33-42](DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)** | LIR 実行可能形式意味論（`define-lir-op`）・`<lir-vm>` 参照 VM・パス単位の動的翻訳検証 | 最適化パス単体の VM 差分翻訳検証、事後 O(V+E) チェッカー |
| **[DSN-33-45](DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)** | コンパイラ内蔵 SAST・DAST・Pass 160 ハードニング C99 出力 | CST/MIR テイント解析、PEG 反転ファジング、4 重差分オラクル、libFuzzer 連携 |
| **`DSN-33-46` (本書)** | **Lean 型契約・静的機能等価性証明検証器 ＆ Verified AI Superoptimization** | `define/total`, `define-theorem`, 記号実行、Cut Point 証明書、`TotalEquiv` |

---

## 2. 現行実装済み基盤（`proof_verifier.scm` / Issue #994・#1016）

[proof_verifier.scm](../../ulisp/compiler/proof_verifier.scm)（1,586 行）には [Issue #994](../issues/closed/994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md) および [Issue #1016](../issues/closed/1016-implement-embedded-proof-verifier-relational-equivalence-and-ai-superopt.md) により以下の契約・証明基盤が既に実装され、Stage 0b ゲート・`test_proof_equiv_v2` (20/20 PASS)・`test_proof_dsl` (28/28 PASS) で常時検証されている。

1. **偽造不能能力トークン (`*proof-seal-cap*`)**: `(make-vector 1 '%proof-seal-cap)` を `eq?` ポインタ同一性で照合し、ユーザー記述の偽装属性（`PROOF-CWE-807`）を拒否する信頼境界を確立済み。
2. **`define/total` ＆ `define-theorem`**: 構造的減少・`:measure` 停止性証明、純粋関数タクティク、および `:bounds-checked` / `:terminating` 属性封緘を実装済み。
3. **v2 関係等価性基盤 (`proof-sym-step`, `equiv-norm-expr`, `define-equiv-certificate`)**: `lir_semantics.scm` の `lir-sem-op-sym-kind` から射影した記号実行、Hash-consed DAG 正規化、`--verify-equiv` / `--export-lean4` CLI、および単一 Cut Point 証明書検査を実装済み。

一方で、Tacit Research が実証した水準の「プロファイラ連動の自由な低水準最適化と完全自動証明」へ引き上げるには、以下の v3 拡張（Phase F1〜F6）が必要となる。

1. **TCB 極小分離と固定 ABI スペック**: `proof_verifier.scm` 内の統計・DSL・CLI 層から検証カーネルを切り離し、関数ごとに人間が `ObsEq` を書かずに済む固定スペック `define-obs-spec` を導入する。
2. **マルチ Matching Points ＆ ガード付き投機フォールバック**: 単一 Cut Point を拡張し、ループ不変条件＋投機ガード失敗時の元コード合流点（`L_reload_point <-> R_fallback`）を正式に検証する。
3. **純粋 Scheme BV/CDCL ソルバと具体反例**: 正規化で閉じないビット演算・分岐条件を決定し、具体的な反例レジスタ/メモリ値を含む `(diagnostic ...)` を生成する。
4. **ABI 構造安全・定数時間性検査 ＆ Reference VM 連携**: `:secret` 入力依存の分岐/アドレス禁止、事前差分ファジング・反例再現検証、および Pass 133+ への verified パッチ自動反映を行う。

---

## 3. 機械語・LIR レベルの機能等価性検証アーキテクチャ

既存および次期拡張（[Issue #1016](../issues/closed/1016-implement-embedded-proof-verifier-relational-equivalence-and-ai-superopt.md) 実装済み、`#1038`–`#1043` 拡張対象）では、単一プログラムの性質検証（`Meets(c, σ)`）に加え、**2 つのプログラム $c_L, c_R$ が機能的に等価であること** を検証する関係検証器（Relational Verifier）を統合する。

### 3.1 単一正本（SSOT）上の 3 層等価性定義（`ObsEq` / `PartialEquiv` / `TotalEquiv`）

意味論の二重管理を防ぐため、関係検証器も [lir_semantics.scm](../../ulisp/lir/lir_semantics.scm) の `define-lir-op` 定義から単一射影する。

1. **観測等価性 (`ObsEq`)**:
   比較対象レジスタ集合 $R_{\mathrm{outs}}$（戻り値 `%rax` / `%xmm0`、Callee-saved レジスタ）と、関数自身のスタックフレーム領域 $Z(s_0)$ を除くメモリ、制御遷移先 `pc`、終了状態 `exit`、外部システムコールイベント列 `trace` の一致のみを要求する。一時レジスタの使われ方や命令数・命令順序の違いは許容する。
   $$\mathrm{ObsEq}(s_0, s_L, s_R) \iff \mathrm{pc}_L = \mathrm{pc}_R \land \mathrm{exit}_L = \mathrm{exit}_R \land \mathrm{trace}_L = \mathrm{trace}_R \land (\forall r \in R_{\mathrm{outs}}, R_L(r) = R_R(r)) \land (\forall a \notin Z(s_0), M_L(a) = M_R(a))$$
2. **Partial Equivalence (`PartialEquiv`)**:
   事前条件 $P(s_0)$（入力値範囲・メモリ非重複性など）の下で、$c_L$ と $c_R$ の**両方が終了する場合に** $\mathrm{ObsEq}(s_0, s_L, s_R)$ が成立すること。
3. **Total Equivalence (`TotalEquiv` / `equiv-of-meets`)**:
   `PartialEquiv` だけでは「無限ループへのすり替え（非停止）」や「範囲外メモリの読み捨て」を防げない。そこで、既存の停止性・安全性証明 $\mathrm{Meets}(c, \sigma)$（`define/total` ＋ [sast.scm](../../ulisp/compiler/sast.scm) / [lir_verifier.scm](../../ulisp/lir/lir_verifier.scm)）と合成する。
   $$\mathrm{Meets}(c_L, \sigma_L) \land \mathrm{Meets}(c_R, \sigma_R) \land \mathrm{PartialEquiv}(c_L, c_R, P, O) \land (P_L \implies P_R) \implies \mathrm{TotalEquiv}(c_L, c_R, P, O)$$
   （※ 置換後の関数 $c_R$ が元の関数 $c_L$ より強い事前条件を要求しないことも `P_L => P_R` として同時検査する。）
4. **非停止プログラム向け観測イベント列前向き模倣 (`TracePrefixSimulation` / Phase V4-4)**:
   REPL・イベントループ・並行アクター（`runtime/concurrency/`）等の非停止プログラムには `decreases k` ベースの `TotalEquiv` をそのまま適用できない。CompCert4Lean の全関数トレース表現（`Nat -> Event` 相当）を取り入れ、「同一入力および無限・有限の外部イベントプレフィクス $\tau_k$ に対して $c_R$ が $c_L$ の安全性・イベント順序を保存する前向き模倣関係が存在する」ことを検証する第 2 モード（[Issue #1061](../issues/1061-extend-equivalence-to-trace-simulation-interpreter-refinement-and-jit-deopt.md)）を併設する。

### 3.2 LIR 記号実行・算術/キャリー正規化・条件付き書き換え補題

ループを含まない直線コードおよび条件分岐を含むコードに対しては、記号実行と正規化により等価性を自動検証する。

- **LIR 記号実行器 (`sym-step`)**:
  各レジスタ・メモリ値を mod $2^{64}$ のビットベクトル記号式として追跡し、分岐命令では両分岐の経路条件（Path Condition: $\Phi_{L,i}, \Phi_{R,j}$）を記録して、整合する全経路ペアについて $P \land \Phi_{L,i} \land \Phi_{R,j} \implies \mathrm{ObsEq}(s_0, s_{L,i}, s_{R,j})$ を検査する。
- **算術・キャリー正規化と Hash-consed DAG**:
  - 加算・定数倍を含む式を線形正規形 $c + \sum_{i=1}^{n} k_i t_i \pmod{2^{64}}$ へ変換し、共通部分式を DAG 上で共有（Hash-consing）することで構文同型比較を高速化する。
  - 多倍長演算や固定小数点演算におけるキャリー計算順序の差異を吸収するため、$\mathrm{carry}(x, y) = \lfloor (x + y) / 2^{64} \rfloor$ を記号項として正規化する。
- **条件付き書き換え補題 (`define-rewrite-lemma`)**:
  ビット演算恒等式（例：$x + y = (x \oplus y) + 2(x \& y) \pmod{2^{64}}$）や入力範囲付き最適化（例：$\forall x, y.\; x < 2^{64-k} \implies \mathrm{mulhu}(x \ll k, y) = \lfloor xy / 2^{64-k} \rfloor$）など、線形正規化のみで閉じない変換は、検証カーネル本体を改変せず補題として追加登録できるようにする。

### 3.3 ループ等価性のための S 式証明書（Cut Point ＆ 関係不変条件）と単項事実再利用

ループを含む関数（配列走査、暗号・数値ループ、Lua VM ループ等）では、全展開せずに **Cut Point と関係不変条件 $I(s_L, s_R)$ を記述した S 式証明書** を用いて帰納的に検証する。

```scheme
(define-equiv-certificate sum_loop_sched
  :pre  ((valid-slice %rdi %rsi) (disjoint-mem %rdi %rdx))
  :obs  ((outs %rax) (exclude-frame-bytes 64))
  :cuts ((entry  .Lentry_L .Lentry_R (= %rdi_L %rdi_R) (= %rsi_L %rsi_R) (= %rax_L %rax_R) (= mem_L mem_R))
         (loop   .Lloop_L  .Lloop_R  (= %rdi_L %rdi_R) (= %rsi_L %rsi_R) (= %rax_L %rax_R) (= mem_L mem_R))
         (exit   .Ldone_L  .Ldone_R  (= %rax_L %rax_R) (= mem_L mem_R))))
```

- **Cut Point 間記号実行**: 検証器は「`Pre => I_entry`」「`I_i => I_j`（Cut Point 間の記号実行による保存）」「`I_exit => ObsEq`」の 3 点のみを検査する。
- **既存解析の単項事実（Unary Facts）再利用**: [dataflow.scm](../../ulisp/compiler/dataflow.scm) やエイリアス・エスケープ解析が確定した非重複ポインタ制約（$[p, p+8) \cap [q, q+8) = \emptyset$）や型・範囲不変条件を証明書検証へ供給し、ロード／ストア順序変更の正当性証明を自動補助する。

### 3.4 固定 ABI 観測スペック（`define-obs-spec`）・マルチ Matching Points・ガード付き投機フォールバック（`equiv-proof` v2）

関数ごとに人間や AI が個別の `ObsEq` を定義する手間とバグを防ぐため、ABI レベルの観測等価性をあらかじめ固定テンプレート **`define-obs-spec`**（`sysv-amd64-obs`, `aapcs64-obs`）として定義する。

- **固定 ABI 観測等価性 (`define-obs-spec`)**:
  - **一致必須要素**: 戻り値レジスタ（`%rax` / `%xmm0` または `x0` / `v0`）、Callee-saved レジスタの呼出し前後復元、自関数スクラッチスタック領域以外の全メモリ（`mem-eq-outside-scratch?`）、および `%c-call` / `%syscall` 外部呼び出し列・引数の一致。
  - **差異許容要素**: 命令数・一時スクラッチレジスタ（`%r10`, `%r11` 等）の最終値・自スタックフレーム内作業領域の書換え。
- **マルチ Matching Points ＆ ガード付き投機フォールバック (`equiv-proof` v2)**:
  SSA の `%block` ラベル（Entry / Loop Head / Call 前後 / Return / Fallback 合流点）間の関係不変条件を記述する。特に ICU エンコーダ最適化（ループ内の冗長なスタックリロードをレジスタ保持＋比較ガード付きフォールバックへ置換）では、ガード不成立時に元コード側の基本ブロック `L_reload_point` へ合流する点を `((L_reload_point R_fallback) (relation (equal-machine-state? L R)))` として宣言することで、フォールバック後の等価性を自明に放電する。

```scheme
;; AI エージェントがパッチと共に提出する equiv-proof v2 S 式証明書の例
(equiv-proof
  (target-fn "utf16le_encode_loop")
  (precondition (and (non-overlapping? %rdi %rsi %rdx)
                     (aligned? %rsp 16)))
  (matching-points
    ((L_entry R_entry)
     (relation (equal-machine-state? L R)))
    ((L_loop_head R_loop_head)
     (relation (and (= L.%rdi R.%rdi)
                    (= R.%r8 (load64 L.mem (+ L.%rsp 8)))
                    (mem-eq-outside-scratch? L.mem R.mem))))
    ;; ガード失敗時のフォールバック合流点（以降は元コードと同一経路で等価）
    ((L_reload_point R_fallback)
     (relation (equal-machine-state? L R))))
  (lemmas
    ((bit-trick-1 (forall (x y) (= (+ x y) (+ (bit-xor x y) (shl (bit-and x y) 1)))))))
  (obs-spec sysv-amd64-obs))
```

- **検証済みプログラム分割（Compositional Region Splitting / LARK パターン・Phase V4-3）**:
  Lua VM ディスパッチループや大型パーサなどでは単一関数全体の一括記号実行が経路爆発を起こしやすい。LARK の手法を取り入れ、`equiv-proof` v2 に `(regions ((B_entry_i B_exit_i) ...) ...)` 分割宣言を導入する（[Issue #1060](../issues/1060-add-compositional-region-splitting-to-equiv-proof-v2.md)）。カーネルは「分割グラフの CFG 被覆網羅性」「各リージョン単体の局所等価性」「リージョン境界での非変更レジスタ・非重複メモリフレーム保存」を個別に検査・合成し、DAG 爆発を抑えつつ関数全体の `TotalEquiv` を確立する。
- **JIT Deopt 復帰検証との共通基盤化（SafeJIT パターン・Phase V4-4）**:
  上記のガード付き投機フォールバック（`(L_reload_point R_fallback)`）機構を、トレーシング JIT ランタイム（[deopt.scm](../../ulisp/jit/runtime/deopt.scm)）のガード失敗→インタプリタ状態復元検証にも共通適用し、投機コンパイル済みネイティブトレースと参照インタプリタ間の観測等価性を保証する（[Issue #1061](../issues/1061-extend-equivalence-to-trace-simulation-interpreter-refinement-and-jit-deopt.md)）。

### 3.5 純粋 Scheme ビットベクトル決定手続き（`bv_solver` → `bv_search` / `lrat_checker` 分離）＆ 構造・定数時間性検査（`security_check.scm`）

1. **探索器 (`bv_search.scm`) と極小 TCB LRAT チェッカー (`lrat_checker.scm`) の二層分離（`bv_decide` パターン・Phase V4-1）**:
   - `normalize.scm` の Hash-consed DAG（mod $2^{64}$ 線形簡約および非エイリアス Read-over-Write 簡約）のみで閉じない含意命題 $\text{Pre} \land \Phi_L \land \Phi_R \implies \text{Relation}'$ に対し、任意の補題適用（`lemmas`）後にビットブラスト（段階的ビット幅拡大：8/16/32/64-bit）と純粋 Scheme 製 CDCL SAT ソルバを起動する。
   - CDCL ソルバのバグが偽の UNSAT（誤最適化受理）を引き起こすのを防ぐため、[bv_solver.scm](../../ulisp/axiom/equiv/bv_solver.scm) を **非信頼探索器 `bv_search.scm`**（LRAT 充足不能証明書を生成・TCB 外）と **極小 TCB `lrat_checker.scm`**（RUP/RAT 単位伝播のみを行う数百行の単純検査器・TCB 内）へ二分割する方針とする（[Issue #1058](../issues/1058-split-bv-solver-into-untrusted-search-and-minimal-lrat-checker.md)）。計算結果を無検証の公理として信頼しない（`native_decide` 問題の回避）。
   - **反例付き構造化診断**: 充足不能でない（反例が存在する）場合、具体的ビット割り当てモデル（例：`((%rdi . 0) (%rsi . #xffffffffffffffff))`）と失敗 Cut Point を S 式 `(diagnostic ...)` で返却し、AI エージェントの次ターン自己修復へ直接供給する。
2. **ABI 構造安全・定数時間性検査器 (`security_check.scm`)**:
   - **構造安全規則**: `L_lir_core` 書き換え結果に対し、スタックポインタ（`%rsp`）より下位への不正書込禁止、未許可間接ジャンプ・Managed/GC 命令混入の構文走査拒否を実施する。
   - **定数時間性保証**: `:secret` タグ付きの入力レジスタ／引数を持つ関数（暗号・定数時間文字列比較等）では、記号実行後の全 **分岐条件式** および **メモリアドレス計算式** に秘密記号変数が一切含まれないことを検査し、タイミングサイドチャネルを静的に排除する。

### 3.6 `L_lir_core` 型付きアセンブリ契約（メモリケイパビリティ `borrow` ＆ ランク関数 `decreases`）と `equiv_of_meets` 厳密合成

NoCompiler の Typed Assembly 手法を統合し、低水準 C99 ポインタ・FBIP 一意性解析（破壊的再利用）・プロセス独立アリーナの安全性を機械検証する。

1. **`L_lir_core` 型付き契約 (`typed_lir.scm`)**:
   - 関数入口・ループ先頭・出口に対し、レジスタ型・算術範囲制約・メモリケイパビリティ（`borrow ρ ↦ bytes[8n] ro/rw` 等）および停止性ランク関数（`decreases k`）を S 式注釈として付与する。
   - [120_alias_escape.scm](../../ulisp/frontend/120_alias_escape.scm) 及び [lir_verifier.scm](../../ulisp/lir/lir_verifier.scm) と連携し、境界範囲内のアクセス証明が成立した配列・ポインタ境界チェック命令を安全に消去するとともに $\mathrm{Meets}(c, \sigma)$ を発行する。
2. **ケイパビリティ由来 Unary Facts の DAG 連携 ＆ `equiv_of_meets` 厳密合成**:
   - 型検査器・ケイパビリティ解析が証明した非重複ポインタ制約（`[p, p+8) ∩ [q, q+8) = ∅`）を、共通 Hash-consed Term DAG 及び `normalize.scm` の Read-over-Write 簡約（`load(store(M, q, x), p) = load(M, p)`）へ自動供給する。
   - `equiv_of_meets` 合成時には、`Meets(c_L, σ_L)` と `Meets(c_R, σ_R)` に加えて事前条件の非強化条件 $P_L \implies P_R$ を厳密検証し、より狭い前提を勝手に要求する不正な最適化を拒否する。
3. **分離論理フレーム規則の明文化（`modifies` / `preserves` 契約・Phase V4-5）**:
   - Lean eBPF や Basis Research（`dlmalloc` 検証）で核心となった分離論理フレーム規則を `typed_lir.scm` に統合し、契約に `(modifies <disjoint-footprint>)` / `(preserves <heap-region>)` を明示することで、関数呼び出しやヒープ書換えを跨ぐ区間でも非変更ヒープの不変性を局所推論・継承できるようにする（[Issue #1062](../issues/1062-add-separation-logic-frame-rule-and-hardware-benchmark-significance-gate.md)）。

---

## 4. Tacit 型 5 段階 Verified AI Superoptimization パイプライン ＆ 任意 Lean 4 エクスポート

[Issue #1005](../issues/1005-beat-gcc-o2-across-all-lua-547-workloads.md)（Lua 5.4.7 VM ループや文字列/UTF 変換等）の極限最適化に向け、以下の **5 段階自動パイプライン** で構成する。

1. **Stage 1 — ホット関数抽出 ([c_driver.scm](../../ulisp/driver/c_driver.scm) `--profile-phases` / Benchmark)**: 実行時間の大半を占める `L_lir_core` ホット関数を特定し、元関数 $c_L$・事前条件・利用可能ターゲット命令セットを抽出する。
2. **Stage 2 — AI エージェント書き換え探索**: 未信頼の AI エージェントが投機的最適化・レジスタ保持＋フォールバック・SIMD 化などを施した候補 $c_R$ と `equiv-proof` v2（Matching Points ＆ 補助補題）を生成する。
3. **Stage 3 — Reference VM 差分事前フィルタ (`prefilter.scm` / [lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm))**: 形式検証を起動する前に、境界値（`0`, `-1`, `INT_MAX` 等）および決定論的 PRNG ランダム入力を Reference VM 上で高速実行し、明らかな誤最適化をミリ秒で弾く。
4. **Stage 4 — 内蔵 Axiom 極小 TCB カーネル検証 (`ulisp/axiom/equiv/`)**: `symexec.scm` + `normalize.scm` + `bv_solver.scm` + `security_check.scm` によりシミュレーション・フォールバック健全性・`define-obs-spec`・構造/定数時間性を検査し、失敗時は反例モデル入り `(diagnostic ...)`（[diagnostic.scm](../../ulisp/compiler/diagnostic.scm)）を Stage 2 へ返却する。また、`bv_solver.scm` が生成した反例は Reference VM 上でも再現クロスチェックし、検証器自身のバグ（False Positive 反例）を検出する。
5. **Stage 5 — verified パッチ適用 (`--verify-equiv` / `--apply-verified-patch`)**: 証明通過候補にのみ偽造不能 `*proof-seal-cap*` ＋ `:equiv-verified #t` を付与し、Pass 133 以降の `L_lir_canonical` へ置換適用して **x86-64 ELF / AArch64 ELF / ポータブル C99** すべてへ展開する。
6. **Stage 5b — 実機マイクロベンチマーク有意性ゲート（Phase V4-5）**: NoCompiler（シミュレータ推定値のみ）や Tacit Research（一部候補が誤差範囲内に留まった実例）の教訓を踏まえ、Stage 4 で証明を通過したパッチであっても実機マイクロベンチマーク計測で統計的に有意な高速化が確認できない場合は最終採用を自動見送りする（[Issue #1062](../issues/1062-add-separation-logic-frame-rule-and-hardware-benchmark-significance-gate.md)）。

- **Zero-Dependency 原則と任意 Lean 4 エクスポート**:
  通常ビルド・セルフホスティング・証明検査では外部の Lean 4 処理系を一切要求せず、純粋 Scheme 製 `(ulisp axiom equiv)` が完結して検証を行う（[DSN-33-42 §7](DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md#7-複雑アルゴリズムの事後チェッカーresult-checkersと非目標) の方針を遵守）。研究用途向け `--export-lean4` は引き続き保持する。

### 4.1 バイナリ検証・ELF 差分・インタプリタ仕様リファインメント（`safe skeleton` / `verify-text` / `analyze diff`）

コンパイル済みオブジェクト（`.o`）およびネイティブ ELF レベルまで検証の環を閉じるため、以下のツールおよびリファインメント層を自前ツールチェインへ統合する。

1. **`safe skeleton` / `verify-text` 機械語突合 (`ulisp/tools/verify_text.scm`)**:
   - [144a_x86_assembler.scm](../../ulisp/backend/144a_x86_assembler.scm) / [144_backend_x86_elf.scm](../../ulisp/backend/144_backend_x86_elf.scm) で生成された `.o` / ELF（Lua 5.4.7・musl ホット関数等）から検証用関数スケルトンを抽出し、契約・等価性証明書を検証したうえで最終バイナリの `.text` バイト列と 1:1 突合する（改ざん・未検証バイト混入を拒否）。
2. **自前 ELF 逆アセンブル・CFG 復元 ＆ 意味論的差分解析 (`ulisp/tools/analyze_diff.scm`)**:
   - [bootstrap.sh](../../ulisp/bootstrap.sh) の Stage 2 vs Stage 3 固定点検証において単なる `cmp` 一致だけでなく、2 つの ELF / `.o` 間で関数単位の逆アセンブル・CFG 復元・命令／レジスタ差分を構造化出力し、最適化変更時の回帰箇所を即座に特定する。
3. **仕様↔コンパイル済み ELF リファインメント検証（Basis Research パターン・Phase V4-4）**:
   - 同階層の $c_L \leftrightarrow c_R$ 比較に加え、[scheme_interp.scm](../../ulisp/workbench/scheme_interp.scm) や C99/Lua サブセットについて高水準参照意味論（BigStep 仕様 / [lir_semantics.scm](../../ulisp/lir/lir_semantics.scm)）とコンパイル済み ELF バイナリの実行トレースとのリファインメント突合を行い、64bit 境界ラップ・バッファ切り詰め・異常終了伝播などの仕様乖離を機械的に検出する（[Issue #1061](../issues/1061-extend-equivalence-to-trace-simulation-interpreter-refinement-and-jit-deopt.md)）。

---

## 5. 将来の個別製品切り出しを見据えた疎結合モジュール設計

**戦略的方針**: [DSN-33-45](DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)（SAST/DAST・ハードニング C99）および本書 `DSN-33-46`（証明検証器）は、初期段階では ULisp コンパイラ内蔵機能として高速に自己適用・成熟させるが、**将来的にそれぞれ独立した単体製品（スタンドアロン SAST/DAST ツール、独立バイナリ／IR 等価性検証器）として切り出す可能性が高い**。

そのため、実装初期からコンパイラ本体（`frontend/`, `lir/`, `backend/`）と検証器群の結合を以下の **4 つの S 式／契約インターフェースのみ** に限定し、内部状態への直接依存を禁止する。

| 境界インターフェース | 受け渡しデータ（S 式 / 標準形式） | 切り出し時の効果 |
| :--- | :--- | :--- |
| **1. 意味論インターフェース** | `define-lir-op`（[lir_semantics.scm](../../ulisp/lir/lir_semantics.scm)）単一テーブル | 対象アーキテクチャ（x86-64 / AArch64 / RISC-V / Wasm 等）定義を差し替えるだけで独立検証器化可能 |
| **2. 入力 IR / 証明書 I/F** | `L_mir_ssa` / `L_lir_core` S 式 + `define-equiv-certificate` + Unary Facts | コンパイラ内部を通さず外部から IR ペアと証明書を投入する独立 CLI へそのまま移行可能 |
| **3. 信頼封緘 I/F** | `*proof-seal-cap*` トークン（`eq?` 検証契約） | 検証エンジンを別プロセス／独立ライブラリ化しても、署名・封緘検証境界を崩さず統合維持可能 |
| **4. 診断出力 I/F** | 構造化 `(diagnostic ...)` S 式 ＆ OASIS SARIF 2.1.0 | CI / IDE / AI エージェント連携を外部製品化後もそのまま流用可能 |

### 5.1 TCB 極小化ディレクトリ構成（`ulisp/axiom/equiv/`）

探索器・統計収集・CLI パーサを TCB から除外し、以下の独立ライブラリ構成（`(ulisp axiom equiv)`）へ責務分離する。

| モジュール | TCB 要否 | 単一責務 |
| :--- | :---: | :--- |
| `ulisp/axiom/equiv/kernel.scm` | **YES (極小 TCB)** | Proof Checker 最上位エントリ、`*proof-seal-cap*` 発行、`TotalEquiv` 合成 |
| `ulisp/axiom/equiv/obs_spec.scm` | **YES (TCB)** | 固定 ABI 観測等価性スペック `define-obs-spec` (`sysv-amd64-obs`, `aapcs64-obs`) |
| `ulisp/axiom/equiv/symexec.scm` | **YES (TCB)** | `lir_semantics.scm` 射影に基づくブロック／Cut-point 間記号実行・経路条件生成 |
| `ulisp/axiom/equiv/normalize.scm` | **YES (TCB)** | Hash-consing DAG、mod $2^{64}$ 線形式展開、非エイリアス Read-over-Write 簡約 |
| `ulisp/axiom/equiv/simulation.scm` | **YES (TCB)** | マルチ Matching Points 帰納検証・ガード付き投機フォールバック・リージョン分割合成 |
| `ulisp/axiom/equiv/lrat_checker.scm` | **YES (極小 TCB)** | RUP/RAT 単位伝播による LRAT 充足不能証明書の独立検証（Phase V4-1 分離目標） |
| `ulisp/axiom/equiv/bv_search.scm` | **NO (非信頼探索器)** | ビットブラスト・CDCL 探索・LRAT 証明書および具体反例モデル生成（現 `bv_solver.scm` から分離） |
| `ulisp/axiom/equiv/security_check.scm` | **YES (TCB)** | スタック境界・Managed 命令禁止検査、`:secret` 分岐/アドレス定数時間性検証 |
| `ulisp/axiom/typed_lir.scm` | **YES (TCB)** | `L_lir_core` 型付きアセンブリ契約（`borrow`, `decreases k`, 分離論理フレーム `modifies`/`preserves`）、`Meets` 検証 |
| `ulisp/tools/verify_text.scm` | **YES (バイナリ突合)** | `.o`/ELF `safe skeleton` 抽出 ＆ `.text` 機械語バイト 1:1 突合 |
| `ulisp/axiom/equiv/prefilter.scm` | NO (高速フィルタ) | `lir_interpreter.scm` 境界値＋PRNG 差分ファジング、反例 VM 再現クロスチェック |
| `ulisp/tools/analyze_diff.scm` | NO (診断ツール) | ELF 逆アセンブル・CFG 復元・Stage 2/3 固定点および最適化回帰の構造化差分解析 |

### 5.2 証明監査・信頼境界・モデル乖離監視プロトコル（4 段階監査）

証明チェッカー自体の不具合（Lean 4.36.0 スタンドアロンモジュールチェッカーや Nanoda のバグ事例）および形式モデルと実システムの乖離（seL4 / Raft / Basis Research 事例）を多層防御するため、[Issue #1059](../issues/1059-implement-4-stage-proof-audit-and-vacuous-precondition-checks.md) として以下 4 段階の監査プロトコルを義務付ける。

1. **公理・補題依存監査 (`--audit-axioms`)**:
   証明が依存した `define-rewrite-lemma`・`:assume`・外部関数仮定を推移的に列挙し、未証明補題（`sorry` 相当）や無検証公理が 1 件でも残存する場合はゲート拒否する。
2. **フレッシュ環境独立再検証 (`--fresh` ＆ `--export-lean4`)**:
   プロセス内キャッシュやモジュール状態の持ち越し欠陥を遮断するため、クリーン環境からの独立再検証（`--fresh`）をサポートし、暗号ルーチン・Lua ホットパス等の最重要パッチについては `--export-lean4` 出力を介した外部 Lean 4 / 独立カーネル交差検証を可能にする。
3. **空虚な前提 (Vacuous Truth) ＆ 記法偽装 (Pollack Spoofing) 検査**:
   - `equiv-proof` v2 の `precondition` が矛盾（`False => anything`）して証明が空虚に成立していないか、`bv_search` / `lir_interpreter.scm` による **precondition 充足可能性 (SAT) 検査** を必須とする。
   - マクロ展開後・エイリアス展開後の最終定理文を完全表記（Lean の `pp.all` 相当）でダンプ出力し、構文糖衣・変数捕捉・名前衝突による意図外定理の混入をレビュー可能にする。
4. **保証範囲外（Model Boundary）の明文化 ＆ 差分オラクル継続監視**:
   | 保証対象内 (Verified Scope) | 保証対象外 (Trusted / Monitored External Boundary) |
   | :--- | :--- |
   | `L_lir_core` 間の `TotalEquiv` / `TracePrefixSimulation`・型/ケイパビリティ安全・`:secret` 定数時間性・`.text` `verify-text` 突合 | ホスト OS カーネル / システムコール実装、物理 CPU マイクロアーキテクチャ状態（投機実行物理側を除く定数時間契約外）、外部アセンブラ (`as`)・リンカ (`ld`) 自体の実装（`144a_x86_assembler.scm` 直接 ELF 出力時は TCB 縮小）、パーサ前段及び明示的未定義動作入力 |
   対象外境界での乖離は [DSN-33-45](DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md) の 4 重差分オラクルおよび QEMU/実機実行テストによって継続監視する。

---

## 6. 段階的導入ロードマップ

| フェーズ | 実装対象と主要コンポーネント | 状態 / 対応 Issue | 完了・品質ゲート基準 |
| :---: | :--- | :---: | :--- |
| **Phase 0** | **Lean 型契約基礎ゲート確立**：`*proof-seal-cap*`, `define/total`, `define-theorem`（0-byte 消去）, `:bounds-checked` / `:terminating` 封緘 | **完了** ([Issue #994](../issues/closed/994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md)) | Stage 0b ゲート通過、既存テスト全 PASS |
| **Phase 1–3 (v2)** | **LIR 記号実行・DAG 正規化・単一 Cut Point 証明書・`--verify-equiv` / `--export-lean4` CLI** | **完了** ([Issue #1016](../issues/closed/1016-implement-embedded-proof-verifier-relational-equivalence-and-ai-superopt.md)) | `test_proof_equiv_v2` 20/20 PASS、Stage 2 == Stage 3 不動点維持 |
| **Phase F1** | **TCB 極小化分離 ＆ 固定 ABI 観測等価性スペック (`define-obs-spec`)** (`kernel.scm`, `obs_spec.scm`) | **完了** ([Issue #1038](../issues/closed/1038-split-proof-verifier-tcb-kernel-and-add-define-obs-spec.md)) | カーネルと非信頼層の分離、SysV/AArch64 `ObsEq` 検査 PASS (`test_axiom_kernel` 42/42 PASS) |
| **Phase F2** | **マルチ Matching Points ＆ ガード付き投機フォールバック検証 (`equiv-proof` v2)** (`symexec.scm`, `normalize.scm`, `simulation.scm`) | **完了** ([Issue #1039](../issues/closed/1039-implement-multi-matching-points-and-guarded-fallback-simulation.md)) | ICU 型レジスタ昇格＋比較フォールバック証明受理、誤最適化拒否 (`test_axiom_simulation` 19/19 PASS) |
| **Phase F3** | **純粋 Scheme ビットベクトル決定手続き（`bv_solver.scm`）＆ 具体反例生成** | **完了** ([Issue #1040](../issues/closed/1040-implement-pure-scheme-bv-cdcl-solver-and-counterexample-gen.md)) | $\text{Pre}\land\Phi_L\land\Phi_R \implies \text{Rel}'$ 決定および具体反例 `(diagnostic ...)` 出力 PASS (`test_axiom_bv_solver` 21/21 PASS) |
| **Phase F4** | **ABI 構造安全 ＆ 定数時間性セキュリティ検査器 (`security_check.scm`)** | **完了** ([Issue #1041](../issues/closed/1041-implement-abi-safety-and-constant-time-security-checker.md)) | スタック下位書込・`:secret` 依存分岐/アドレス 100% 静的拒否 (`test_axiom_security_check` 48/48 PASS) |
| **Phase F5** | **Reference VM（`lir_interpreter.scm`）高速事前フィルタ ＆ 反例クロスチェック統合** (`prefilter.scm`) | **完了** ([Issue #1042](../issues/closed/1042-integrate-lir-vm-differential-prefilter-and-counterexample-crosscheck.md)) | ミリ秒級バグ棄却 ＆ F3 反例の実 VM 再現検証 PASS (`test_axiom_prefilter` 23/23 PASS) |
| **Phase F6** | **プロファイラ連動ホット関数抽出 → 検証済み LIR パッチ自動適用パイプライン** (`c_driver.scm` / Pass 133+) | **完了** ([Issue #1043](../issues/closed/1043-build-profiler-driven-verified-lir-patch-superopt-pipeline.md)) | `--apply-verified-patch` で `:equiv-verified #t` パッチのみ ELF/C99 反映 (`test_axiom_superopt_pipeline` 34/34 PASS) |
| **Phase N1** | **`L_lir_core` 型付きアセンブリ契約（`borrow` ケイパビリティ ＆ `decreases k`）と `Meets` 検査器** (`typed_lir.scm`) | **完了** ([Issue #1044](../issues/closed/1044-implement-typed-lir-capability-contracts-and-meets-verifier.md)) | C99 ポインタ／FBIP／独立アリーナの安全性・停止性証明 (`test_axiom_typed_lir` 33/33 PASS) |
| **Phase N2** | **ケイパビリティ由来非重複 Unary Facts の Term DAG / Read-over-Write 連携 ＆ `equiv_of_meets` 厳密合成** | **完了** ([Issue #1045](../issues/closed/1045-connect-capability-unary-facts-to-dag-symexec-and-strict-equiv-of-meets.md)) | 非重複配列アクセス簡約自動化、`P_L => P_R` 検査 PASS (`test_axiom_equiv_of_meets` 16/16 PASS) |
| **Phase N3** | **`safe skeleton` / `verify-text` バイナリ機械語突合ツール** (`ulisp/tools/verify_text.scm`) | **完了** ([Issue #1046](../issues/closed/1046-implement-safe-skeleton-and-verify-text-binary-matching-tool.md)) | Lua/musl `.o`/ELF スケルトン抽出 ＆ `.text` バイト 1:1 突合 PASS (`test_verify_text` 23/23 PASS) |
| **Phase N4** | **自前 ELF 逆アセンブル・CFG 復元 ＆ 意味論的差分解析 (`analyze diff`)** (`ulisp/tools/analyze_diff.scm`) | **完了** ([Issue #1047](../issues/closed/1047-implement-elf-disasm-cfg-and-semantic-analyze-diff-toolkit.md)) | Stage 2/3 固定点および最適化変更の関数単位 CFG/命令差分診断 PASS (`test_analyze_diff` 24/24 PASS) |
| **Phase V4-1** | **`bv_solver.scm` の非信頼探索器 (`bv_search.scm`) と極小 TCB LRAT チェッカー (`lrat_checker.scm`) 分離** | **New** ([Issue #1058](../issues/1058-split-bv-solver-into-untrusted-search-and-minimal-lrat-checker.md)) | CDCL/ビットブラストの TCB 除外 ＆ RUP/RAT LRAT 証明独立検査 PASS |
| **Phase V4-2** | **4 段階証明監査プロトコル（`--audit-axioms` / `--fresh` 再検証 / Vacuous Truth SAT / Model Boundary 明文化）** | **New** ([Issue #1059](../issues/1059-implement-4-stage-proof-audit-and-vacuous-precondition-checks.md)) | 未証明補題・空虚前提 0 件保証、クリーン再検証 ＆ `--export-lean4` 交差検査 PASS |
| **Phase V4-3** | **`equiv-proof` v2 検証済みプログラム分割（Compositional Region Splitting / LARK パターン）** | **New** ([Issue #1060](../issues/1060-add-compositional-region-splitting-to-equiv-proof-v2.md)) | 大型関数リージョン分割網羅性 ＆ 境界フレーム保存合成 PASS |
| **Phase V4-4** | **非停止トレース模倣 (`TracePrefixSimulation`)・インタプリタ仕様リファインメント ＆ JIT Deopt 統合** | **New** ([Issue #1061](../issues/1061-extend-equivalence-to-trace-simulation-interpreter-refinement-and-jit-deopt.md)) | アクター/REPL トレース模倣、`deopt` 復元 ＆ インタプリタ ELF リファインメント検証 PASS |
| **Phase V4-5** | **分離論理フレーム規則 (`modifies`/`preserves`) ＆ Stage 5b 実機マイクロベンチマーク有意性ゲート** | **New** ([Issue #1062](../issues/1062-add-separation-logic-frame-rule-and-hardware-benchmark-significance-gate.md)) | 非宣言領域書込拒否 ＆ ノイズ水準 `_alt` パッチ自動見送り PASS |
