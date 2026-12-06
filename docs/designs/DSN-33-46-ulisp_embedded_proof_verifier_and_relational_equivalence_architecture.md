# [DSN-33-46] ULisp コンパイラ内蔵証明検証器（Lean 型契約・機能等価性検証 ＆ Verified AI Superoptimization）アーキテクチャ設計書

- **文書番号**: `DSN-33-46`
- **親文書**: [DSN-33 (ULISP 包括設計仕様書)](DSN-33-ulisp_underlying_x86_native_aot_compiler_architecture_specification.md)
- **階層**: 第 4 層（検証・実証・ベンチマーク）
- **ステータス**: `DRAFT / DESIGN-SPECIFICATION`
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
  - [Issue #1016 (内蔵証明検証器 v2：機能等価性検証・S 式証明書 ＆ Verified AI Superoptimization)](../issues/1016-implement-embedded-proof-verifier-relational-equivalence-and-ai-superopt.md) *(次期拡張)*

---

## 目次

- [1. 概要と基本設計思想](#1-概要と基本設計思想)
  - [1.1 「生成・探索」と「検証（極小 TCB カーネル）」の完全分離](#11-生成探索と検証極小-tcb-カーネルの完全分離)
  - [1.2 DSN-33-42 / DSN-33-45 との責務境界](#12-dsn-33-42--dsn-33-45-との責務境界)
- [2. 現行実装済み基盤（`proof_verifier.scm` / Issue #994）](#2-現行実装済み基盤proof_verifierscm--issue-994)
- [3. 機械語・LIR レベルの機能等価性検証アーキテクチャ](#3-機械語lir-レベルの機能等価性検証アーキテクチャ)
  - [3.1 単一正本（SSOT）上の 3 層等価性定義（`ObsEq` / `PartialEquiv` / `TotalEquiv`）](#31-単一正本ssot上の-3-層等価性定義obseq--partialequiv--totalequiv)
  - [3.2 LIR 記号実行・算術/キャリー正規化・条件付き書き換え補題](#32-lir-記号実行算術キャリー正規化条件付き書き換え補題)
  - [3.3 ループ等価性のための S 式証明書（Cut Point ＆ 関係不変条件）と単項事実再利用](#33-ループ等価性のための-s-式証明書cut-point--関係不変条件と単項事実再利用)
- [4. Verified AI Superoptimization パイプライン ＆ 任意 Lean 4 エクスポート](#4-verified-ai-superoptimization-パイプライン--任意-lean-4-エクスポート)
- [5. 将来の個別製品切り出しを見据えた疎結合モジュール設計](#5-将来の個別製品切り出しを見据えた疎結合モジュール設計)
- [6. 段階的導入ロードマップ](#6-段階的導入ロードマップ)

---

## 1. 概要と基本設計思想

汎用コンパイラの `-O2` / `-O3` 最適化は、コンパイル時間制限や汎用性、あるいは呼び出し元アプリ固有の入力範囲制約（例：$0 \le x < 2^{16}$）やターゲット CPU 固有命令を活かしきれないことがある。本設計書は、NoCompiler（Lean 4 による型付きアセンブリ検証および機能等価性検証）の設計思想を取り入れ、ULisp が既に保有する **[proof_verifier.scm](../../ulisp/compiler/proof_verifier.scm)**（`define/total`, `define-theorem`, `*proof-seal-cap*`）と **[lir_semantics.scm](../../ulisp/lir/lir_semantics.scm)**（`define-lir-op` 単一正本）を拡張した **コンパイラ内蔵証明検証器（Embedded Proof Verifier v2）** のアーキテクチャを定義する。

### 1.1 「生成・探索」と「検証（極小 TCB カーネル）」の完全分離

本アーキテクチャの中核原則は、**「最適化候補や証明書を生成する AI エージェント／外部探索器を一切信頼せず、独立した小さな証明検証カーネルだけが採用可否を決定する」** 点にある（TCB: Trusted Computing Base の極小化）。

```mermaid
flowchart LR
    Orig["通常コンパイル済み<br/>LIR / x86-64 ホット関数 (cL)"] --> Agent["AI エージェント / 探索器<br/>(未信頼: 任意の最適化を探索)"]
    Agent -->|"最適化候補 (cR) ＋<br/>S式証明書 (Certificate) ＋<br/>書き換え補題 (Lemma)"| Kernel["ULisp 内蔵証明カーネル<br/>(proof_verifier.scm v2)<br/>※lir_semantics.scm 単一正本参照"]
    Kernel -->|"検証失敗: 反例 / 不一致箇所<br/>(diagnostic ...)"| Agent
    Kernel -->|"TotalEquiv 証明完了<br/>(*proof-seal-cap* 封緘)"| Backend["Pass 140/144 ネイティブ ELF /<br/>Pass 160 ハードニング C99"]
```

- **AI エージェント側**: 分岐除去（`cmov` / ビット演算化）、命令スケジューリング、多倍長キャリー順序変更、入力範囲制約を活かした数式簡約などを自由に探索し、候補プログラム `cR` と検証用 S 式証明書を出力する。
- **証明検証カーネル側**: 候補の探索手法には依存せず、単一正本 `lir_semantics.scm` に基づいて **Total Equivalence（停止性＋メモリ安全性＋観測等価性）** を機械的に検査し、合格した場合のみ偽造不能トークン `*proof-seal-cap*` を付与してバックエンドへ引き渡す。

### 1.2 DSN-33-42 / DSN-33-45 との責務境界

| 文書番号 | 単一責務（正本） | 主な対象・手法 |
| :---: | :--- | :--- |
| **[DSN-33-42](DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)** | LIR 実行可能形式意味論（`define-lir-op`）・`<lir-vm>` 参照 VM・パス単位の動的翻訳検証 | 最適化パス単体の VM 差分翻訳検証、事後 O(V+E) チェッカー |
| **[DSN-33-45](DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)** | コンパイラ内蔵 SAST・DAST・Pass 160 ハードニング C99 出力 | CST/MIR テイント解析、PEG 反転ファジング、4 重差分オラクル、libFuzzer 連携 |
| **`DSN-33-46` (本書)** | **Lean 型契約・静的機能等価性証明検証器 ＆ Verified AI Superoptimization** | `define/total`, `define-theorem`, 記号実行、Cut Point 証明書、`TotalEquiv` |

---

## 2. 現行実装済み基盤（`proof_verifier.scm` / Issue #994）

[proof_verifier.scm](../../ulisp/compiler/proof_verifier.scm) には以下の契約・証明基盤が既に実装され、Stage 0b ブートストラップゲートで常時検証されている。

1. **偽造不能能力トークン (`*proof-seal-cap*`)**: `(make-vector 1 '%proof-seal-cap)` を `eq?` ポインタ同一性で照合し、ユーザー記述の偽装属性（`PROOF-CWE-807`）を拒否する信頼境界を確立済み。
2. **`define/total` 停止性検証**: 構造的減少および非負整数測度 `:measure` の狭義単調減少を、整数差分論理（Difference Logic）とアフィン正規化ソルバでマクロ展開時に自動証明する。
3. **`define-theorem` と 0 バイト消去**: 純粋関数タクティク（`unfold`, `simp-arithmetic`, `split-if`, `rewrite`, `induct-list`）で局所性質を検証し、実行時コードサイズ 0 バイトへ消去する。
4. **証明封緘属性による最適化連携**: `:bounds-checked`（Scheme / C99 配列境界チェック除去）および `:terminating`（CTFE Fuel 省略）を安全に駆動する。

---

## 3. 機械語・LIR レベルの機能等価性検証アーキテクチャ

次期拡張（[Issue #1016](../issues/1016-implement-embedded-proof-verifier-relational-equivalence-and-ai-superopt.md)）では、単一プログラムの性質検証（`Meets(c, σ)`）に加え、**2 つのプログラム $c_L, c_R$ が機能的に等価であること** を検証する関係検証器（Relational Verifier）を統合する。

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

---

## 4. Verified AI Superoptimization パイプライン ＆ 任意 Lean 4 エクスポート

- **Verified AI Superoptimization CLI (`--verify-equiv`)**:
  [Issue #1005](../issues/1005-beat-gcc-o2-across-all-lua-547-workloads.md) のような極限最適化ワークロードに対し、AI エージェントが生成した LIR/アセンブリ候補と `define-equiv-certificate` を検証し、`TotalEquiv` を通過した候補のみ `*proof-seal-cap*` 付きで最終リンクへ組み込む。失敗時は反例・未証明 Cut Point を [diagnostic.scm](../../ulisp/compiler/diagnostic.scm) の構造化 `(diagnostic ...)` で AI エージェントへ返却する。
- **Zero-Dependency 原則と任意 Lean 4 エクスポート**:
  通常ビルドおよびセルフホスティングでは外部の Lean 4 処理系を一切要求せず、純粋 Scheme の内蔵証明カーネルが完結して検証を行う（[DSN-33-42 §7](DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md#7-複雑アルゴリズムの事後チェッカーresult-checkersと非目標) の方針を遵守）。一方で、補題の健全性クロスチェックや研究検証目的で `define-lir-op` のコアサブセットと `equiv-certificate` を Lean 4 ソース（`bv_decide` / `omega` 向け）へ書き出す任意エクスポート機能を備える。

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

---

## 6. 段階的導入ロードマップ

| フェーズ | 実装対象と主要コンポーネント | 状態 / 対応 Issue | 完了・品質ゲート基準 |
| :---: | :--- | :---: | :--- |
| **Phase 0** | **Lean 型契約基礎ゲート確立**：`*proof-seal-cap*`, `define/total`, `define-theorem`（0-byte 消去）, `:bounds-checked` / `:terminating` 封緘 | **完了** ([Issue #994](../issues/closed/994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md)) | Stage 0b ゲート通過、既存テスト全 PASS |
| **Phase 1** | **直線・分岐 LIR 記号実行 ＆ 線形正規化 DAG**：`lir_semantics.scm` 射影 `sym-step`、mod $2^{64}$ 正規化＋Hash-consing、Path Condition による `PartialEquiv` 検証（Pass 133/143 規則の静的自己検査） | **起票・計画中** ([Issue #1016](../issues/1016-implement-embedded-proof-verifier-relational-equivalence-and-ai-superopt.md)) | ピープホール規則・直線/分岐等価性テスト PASS、反例生成正常動作 |
| **Phase 2** | **`define-equiv-certificate` ループ検証 ＆ `TotalEquiv` 合成**：Cut Point 関係不変条件検査、キャリー正規化、`define-rewrite-lemma`、`dataflow.scm` Unary Fact 連携、`equiv-of-meets` 合成 | **起票・計画中** ([Issue #1016](../issues/1016-implement-embedded-proof-verifier-relational-equivalence-and-ai-superopt.md)) | ループスケジューリング・非重複ロード/ストア入れ替え証明 PASS |
| **Phase 3** | **Verified AI Superoptimization CLI (`--verify-equiv`) ＆ 製品切り出し I/F 確立**：ホット関数最適化採用ループ、任意 Lean 4 エクスポート、コンパイラ本体との疎結合 I/F 監査 | **起票・計画中** ([Issue #1016](../issues/1016-implement-embedded-proof-verifier-relational-equivalence-and-ai-superopt.md)) | `--verify-equiv` E2E PASS、Stage 2 == Stage 3 不動点維持 |
