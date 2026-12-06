# [DSN-33-42] ULisp LIR 実行可能形式意味論・参照 VM（`<lir-vm>`）＆ 翻訳検証・性質検証アーキテクチャ設計書

- **文書番号**: `DSN-33-42`
- **上位文書**: [[DSN-33] ULISP 包括設計仕様書: S式メタコンパイラ基盤 ＆ 多重バックエンドトランスレーションアーキテクチャ](DSN-33-ulisp_underlying_x86_native_aot_compiler_architecture_specification.md)
- **関連個別仕様書**:
  - [[DSN-33-11] ULisp 多言語フロントエンド（C99/Scheme）共通基盤 ＆ 構文・意味解析・CTFE 設計書](DSN-33-11-ulisp_multilingual_frontend_and_ctfe_architecture.md)
  - [[DSN-33-12] ULisp 階層型パス融合（Pipeline / Pass / Nanopass / Picopass）＆ DAG 最適化基盤設計書](DSN-33-12-ulisp_pipeline_pass_nanopass_picopass_dag_architecture.md)
  - [[DSN-33-13] ULisp 型付き機械語 LIR・2層 Dialect 分離・ゼロコスト ABI ＆ 多重ターゲットバックエンド設計書](DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
  - [[DSN-33-21] ULisp ステージ多相メタコンパイラ ＆ 二村射影フラクタル実行基盤設計書](DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)
  - [[DSN-33-43] ULisp 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [[DSN-33-44] ULisp Lua (C言語実装) コンパイル ＆ musl libc セルフホスト実証アーキテクチャ設計書](DSN-33-44-ulisp_lua_c_codebase_compilation_and_self_hosting_architecture.md)
  - [[DSN-33-45] ULisp コンパイラ内蔵 SAST / DAST・多層差分オラクル ＆ ハードニング C99 パイプラインアーキテクチャ設計書](DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)
  - [[DSN-33-46] ULisp コンパイラ内蔵証明検証器（Lean 型契約・機能等価性検証 ＆ Verified AI Superoptimization）アーキテクチャ設計書](DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [[DSN-33-41] ILisp・ULisp AOT・ULisp JIT 3種実行系 継続的性能評価基盤 設計仕様書](DSN-33-41-ulisp_ilisp_aot_jit_continuous_benchmarking_framework.md)
- **対象サブシステム**: `ulisp/vm/lir_interpreter.scm`, `ulisp/lir/lir_semantics.scm`, `ulisp/lir/lir_verifier.scm`
- **関連正典仕様**: [ULisp Canonical 低レベル IR (LIR) 正典仕様書](../../ulisp/docs/spec_lir.md) / [テスト実行ガイド](../../ulisp/docs/guide_testing.md)
- **文書ステータス**: `APPROVED`

---

## 1. 概要と背景課題 (Overview & Motivation)

ULisp は [fuzz_lir_differential.scm](../../ulisp/tests/fuzz_lir_differential.scm)、[test_stage_oracle.scm](../../ulisp/tests/test_stage_oracle.scm)、[test_single_source_oracle.scm](../../ulisp/tests/test_single_source_oracle.scm)、[lib/property.scm](../../ulisp/lib/property.scm)（SRFI 252）、[test_pure_bootstrap.sh](../../ulisp/tests/test_pure_bootstrap.sh)、および [lir_verifier.scm](../../ulisp/lir/lir_verifier.scm) によって重厚なテスト網と構文不変条件検査を備えている。一方で、**「LIR の意味論を単一の正本として保持し、各最適化・変換パスがそれを保存していることを機械的に検証する層」** が構造的に欠落していた。

| 欠落していた要素 | 現行コードベースでの顕在事例と影響 |
| :--- | :--- |
| **実行可能な LIR 意味論の正本不在** | LIR 各命令の厳密な挙動が [spec_lir.md](../../ulisp/docs/spec_lir.md) の散文表・[lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm)・[133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm)・[nanopass_meta.scm](../../ulisp/compiler/nanopass_meta.scm)・[140a_x86_isel.scm](../../ulisp/backend/140a_x86_isel.scm) に分散実装されていた。結果として [Issue #989](../issues/closed/989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md) では、`%store` ライトバリアの `%rdx`/`%rax` 破壊契約が `nanopass_meta.scm` から漏れ、`test_call_cc` Test 5 の実行時 `type-error` を招いた。 |
| **パス単位の翻訳検証不在** | 誤コンパイル発生時に、Pass `132a` (SCCP)〜`133g` (Reg Coalesce) のどのサブパスが意味を変えたか自動特定できなかった（[Issue #988](../issues/closed/988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md) の `%rdi` 上書きも Lua 実行時 SIGSEGV で顕在化）。 |
| **書換え規則の網羅検証不在** | Pass `133` や [143_backend_x86_peephole.scm](../../ulisp/backend/143_backend_x86_peephole.scm) の局所書換えが全入力・全フラグ（`ZF`/`SF`/`OF`/`CF`）について等価であるかの網羅的裏付けがない。 |
| **未定義動作 (UB) モデルの未定義** | C99 の符号付きオーバーフローやシフト範囲外、Scheme の 2 の補数ラップアラウンドに対する `%poison` / 即時 `%ub` の境界が未明文化で、LICM（[#976](../issues/closed/976-implement-ssa-loop-analysis-and-licm-pass.md)）や GVN（[#973](../issues/closed/973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md)）の健全性基準が曖昧。 |

本設計書では、外部ツールチェイン非依存（Zero-Dependency セルフホスト原則）を維持しつつ段階的に形式検証へ近づける 4 段構成のアーキテクチャを定義する。なお、本仕様が担う「LIR 実行可能形式意味論・参照 VM・パス単位翻訳検証」を土台とし、フロントエンド表層 CST 監査・共通 MIR テイント追跡・PEG ファジング・Pass 160 ハードニング C99 出力を統合したコンパイラ内蔵 SAST/DAST 全体仕様は **[DSN-33-45](DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)** に、また Lean 言語の概念をベースとした契約検証・記号実行による静的機能等価性検証および Verified AI Superoptimization の全体仕様は **[DSN-33-46](DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)** にそれぞれ分離・正本化する。

---

## 2. 実行可能な LIR 形式意味論の正本化 (`define-lir-op` & 5 系統単一射影)

### 2.1 単一正本マクロ `define-lir-op` (`ulisp/lir/lir_semantics.scm`)

[#964](../issues/closed/964-unify-vm-and-sanitizer-checks-via-define-mem-check.md) の `define-mem-check` および [#944](../issues/closed/944-unify-host-and-guest-value-representation-via-define-value-repr.md) の `define-value-repr` で実証された**「実行可能 S 式 DSL 単一正本方式」**を、LIR 全命令へ拡張する。新規モジュール `ulisp/lir/lir_semantics.scm`（コンパイラ準拠のためローカル `set!` 禁止・固定長引数手続き）に全命令を記述する。

```scheme
;; Pure arithmetic: wraps mod 2^64 unless :nsw is attached; shift count >= width yields %poison
(define-lir-op %udiv
  :operands    ((dst reg-or-vreg i64) (a operand i64) (b operand i64))
  :flags-effect none
  :reads       (a b)
  :writes      (dst)
  :clobbers    ()
  :mem-effect  none
  :semantics   (if (= b 0)
                   (ub 'div-by-zero)
                   (u64-quotient a b)))

;; Managed GC write-barrier store: explicitly tracks conditional clobbers matching 140a_x86_isel
(define-lir-op %store
  :operands    ((base reg i64) (off offset i64) (src imm-or-reg i64))
  :flags-effect (if (wb-trigger? base off src) clobber-all none)
  :reads       (base off src)
  :writes      ()
  :clobbers    (cond
                 ((wb-sib-or-rcx? base off src) '(%rdx %rax %r10 %r11))
                 ((wb-pair-or-box? base off src) '(%rdx %r10 %r11))
                 (else '()))
  :mem-effect  (if (wb-trigger? base off src) barrier write)
  :semantics   (mem-write64! (+ base off) src))
```

### 2.2 5 系統への単一射影アーキテクチャ

`define-lir-op` レジストリを唯一の真理（Single Source of Truth）とし、以下の 5 コンポーネントへ機械的に射影または自動整合検査を行う。

```mermaid
flowchart TD
    SRC["ulisp/lir/lir_semantics.scm\n(define-lir-op 正本レジストリ)\noperands / flags / clobbers / mem-effect / semantics"]
    VM["1. LIR Reference VM\n(ulisp/vm/lir_interpreter.scm)\nL_mir_ssa + L_lir_core + Shadow Mem"]
    FOLD["2. CTFE & 定数畳み込み\n(Pass 132a SCCP / 133a Const-Fold)\n純粋意味論式の静的評価"]
    META["3. 解析・副作用メタデータ\n(ulisp/compiler/nanopass_meta.scm)\nlir-inst-defines-reg? / memory-barrier?"]
    VER["4. LIR Verifier\n(ulisp/lir/lir_verifier.scm)\nオペランド数・型・フラグ整合検査"]
    DOC["5. 正典仕様書自動生成\n(ulisp/docs/spec_lir.md)\nオペコード辞書表の自動出力"]

    SRC -->|"直接ディスパッチ生成"| VM
    SRC -->|"副作用なし部分評価"| FOLD
    SRC -->|"reads/writes/clobbers 抽出"| META
    SRC -->|"operands 制約抽出"| VER
    SRC -->|"spec_lir 生成スクリプト"| DOC
```

### 2.3 純粋 Scheme 製 LIR 参照仮想マシン (`<lir-vm>`, Issue #834) *(DSN-33-13 より統合)*

`DSN-33-13`（AOT バックエンド）との責務分離に基づき、LIR 命令セットを機械語や C へ落とさずに直接解釈実行する参照仮想マシン（[lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm)）の仕様を本設計書に統合する。

- **機械状態モデル (`<lir-vm>`)**: 64ビット汎用レジスタ群、SSE2 XMM 浮動小数点レジスタ群、仮想レジスタテーブル（`vregs`）、フラグレジスタ（`ZF`/`SF`/`CF`/`OF`）、16MB 線形メモリ空間（`0..4095` NULL ページ保護、`64KB..8MB` ヒープ、`8MB..16MB` スタック）、および `10,000,000` 命令の決定論的 Fuel カウンタ（`*lir-vm-default-fuel*`）を備えた 100% Pure Scheme 製参照 VM。
- **フロントエンド／バックエンド分離検証**: x86-64 コード生成の不具合とフロントエンドの Lowering 不具合を完全に切り分け、C99 フロントエンド出力 LIR や `L_mir_ssa` / `L_lir_core` のビット幅・符号拡張・オーバーフロー挙動の参照オラクルとして機能する。

---

## 3. 2 層未定義動作モデル（`%poison` vs 即時 `%ub`）と精錬関係 (`src ⊑ tgt`)

ULisp は **Scheme**（タグ付き固定幅演算およびラップアラウンド前提）と **C99** が共通の `L_mir_ssa` / `L_lir_core` を通過し、既に `pass-132a4-mir-licm`（[#976](../issues/closed/976-implement-ssa-loop-analysis-and-licm-pass.md)）や `pass-132a2-mir-gvn`（[#973](../issues/closed/973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md)）が稼働している。純粋演算を即座に UB にすると、LICM がループ条件より前に純粋算術を投機的巻き上げした際にすべて不健全扱いになるため、Alive2（PLDI 2021）に倣った **2 層 UB モデル** を採用する。

| 区分 | トリガ条件 | 挙動と伝播規則 | 許容される最適化 |
| :--- | :--- | :--- | :--- |
| **確定値（Wrap）** | 無印の `%add`, `%sub`, `%imul`, `%band`, `%bor`, `%bxor` | $2^{64}$ を法とする決定論的ラップアラウンド（Scheme 互換） | 任意の位置への投機移動・CSE・定数畳み込み |
| **値レベル `%poison`** | 範囲外シフト（`cnt < 0` または `cnt >= 64`）、`:nsw` / `:nuw` 属性付き加算・減算・乗算のオーバーフロー | `(%poison reason)` 値を返し、純粋 ALU/比較命令を通過すると `%poison` を伝播。`%jump-if*` 分岐条件・メモリアドレス・除数に到達した時点で **即時 `%ub`** へ昇格 | 分岐前の投機移動（`select` や DCE で消費されなければ健全） |
| **効果レベル即時 `%ub`** | ゼロ除算・剰余（`%udiv`/`%sdiv`/`%urem`/`%srem`）、`INT64_MIN / -1`、境界外/NULL/UAF/二重解放メモリアクセス（`#962`/`#964`）、未初期化物理レジスタ参照 | 実行を即座に中断し `(%ub tag loc)` を返す。推測的巻き上げ不可 | 制御依存が確定している場合のみ安全（CSE は同支配節内限定） |

### パス正当性（精錬関係 Refinement `src ⊑ tgt`）

入力状態 $\sigma$ に対するプログラム $P$ の意味論的結果を $\llbracket P \rrbracket(\sigma) \in \{\text{Val}(v), \text{Poison}(r), \text{UB}(t)\} \times \text{MemTrace}$ と定義する。変換後プログラム $P'$ が $P$ を精錬する（$P \sqsubseteq P'$）とは、すべての初期状態 $\sigma$ に対して次が成り立つことである：
1. $\llbracket P \rrbracket(\sigma)$ が `UB` でないならば、$\llbracket P' \rrbracket(\sigma)$ も `UB` ではない（**新奇 UB 導入禁止**）。
2. 観測可能メモリ更新列・外部システムコールトレースが $\llbracket P \rrbracket(\sigma)$ と完全に一致する。
3. 戻り値について、元が $\text{Poison}$ のときのみ変換後は任意の具象値 $\text{Val}(v)$ へ確定（refinement）してよい。元が $\text{Val}(v)$ なら厳密に $v = v'$ でなければならない。

---

## 4. パス単位の翻訳検証 (Per-Pass Translation Validation)

### 4.1 第 1 段（軽量版）：`pass_manager.scm` パス前後 VM 差分検証モード

[pass_manager.scm](../../ulisp/compiler/pass_manager.scm#L1752-L1840) のミドルエンドはすでに `pass-132` → `pass-132a (SCCP)` → `132a2 (GVN)` → `132a4 (LICM)` → `132a3 (ADCE)` → `132b`、さらに Pass `133` も `133a`〜`133g` の 7 サブパスへ細分化されている。この構造を直接活用するため、以下を実装する：

1. **`L_mir_ssa` 仮想レジスタ実行アダプタ (`lir_interpreter.scm`)**:
   [lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm) は現在物理レジスタ層の `L_lir_core` / `L_lir_mach` のみ実行可能である。ここに `(vreg N)` 仮想レジスタバンクと SSA ブロック引数渡し（`%jump lbl (a1 ...)` → `(%block lbl (p1 ...) ...)`）の実行ステップを追加し、`L_mir_ssa` と `L_lir_core` の双方を同一の `define-lir-op` 正本で実行可能にする。
2. **`pass_manager.scm` フック `--verify-each-pass-vm[=N]`**:
   `pass-131` 以降の任意パス $T_i$ 実行直前・直後の IR ペア $(IR_{i-1}, IR_i)$ に対し、代表テスト入力および決定論的 PRNG 入力（既定 $N = 8$ パターン、シャドウメモリ・Fuel 上限付き）で双方を実行し、$IR_{i-1} \sqsubseteq IR_i$ を自動照合する。乖離時は **最初に壊したパス ID・関数名・入力ベクトル** を即座に報告して停止する。

### 4.2 第 2 段（強化版 / 任意）：CI 上の有界記号実行・SMT オラクル

セルフホスト方針（バイナリ・ランタイムでの外部依存ゼロ）を損なわないよう、ホストツール `cc -E` と同じ位置付けの **CI 専用開発オラクル**（`scripts/verify_tv_smt.py`）として、小関数（ループ回数有限展開・単体 CFG）の `L_mir_ssa` / `L_lir_core` ペアを SMT-LIB2（64-bit ビットベクトル理論 `QF_ABV`）へ変換し、Z3 で全入力に対する $IR_{i-1} \sqsubseteq IR_i$ を検証できる拡張口を設ける。

---

## 5. ピープホール規則・命令選択の小ビット幅網羅検証

Pass `133`（`133b` ウィンドウ / `133c` 拡張畳み込み）および Pass `143`（[143_backend_x86_peephole.scm](../../ulisp/backend/143_backend_x86_peephole.scm)、Issue `#968` により構造化タプル表現へ移行済み）の書換え規則を、`(define-rewrite-rule name lhs rhs :guard pred :bw-safe #t)` 形式で宣言的に記述する。

1. **純粋 Scheme 4-bit / 8-bit 網羅チェッカー（外部依存ゼロ、`make test` 常時組込）**:
   ビット幅パラメータ $W \in \{4, 8\}$ の下で `define-lir-op` の意味論を評価し、条件ガードを満たす **すべての入力組合せ**（$W=4$ なら 2 オペランド $2^8 = 256$ 通り、3 オペランドまたはフラグ組合せでも数万通り・数ミリ秒）で `lhs` と `rhs` の出力値・`ZF/SF/OF/CF` フラグ・`%poison/%ub` を全数照合する。たとえば `movsxd` 除去（`#984`）や `cmp r, 0 → test r, r`（`OF`/`CF` 変化のガード漏れ等）の境界バグを外部 SMT なしで網羅検出できる。
2. **CI 64-bit 完全検証（任意）**:
   ビット幅依存の規則（定数境界・即時シフトマスク等）については、`define-rewrite-rule` 定義から SMT-LIB2 を出力して CI 上で $W=64$ 検証を行う。

---

## 6. ランダムプログラム生成（EMI / Csmith）・SysV ABI 相互運用・`mix` 等式検証

| 検証手法 | 対象層 | 具体的な ULisp 統合方式 |
| :--- | :--- | :--- |
| **EMI (Equivalence Modulo Inputs)** | C99 / LIR / Backend | LIR VM に基本ブロック実行カウント記録を付け、ある入力 $I$ で **1 回も実行されなかったブロック** の命令削除・条件反転・ダミー計算注入を行い、同入力 $I$ でのネイティブ ELF 出力が元プログラムと一致することを検査（**他コンパイラ不要で ULisp 単体完結**）。 |
| **Csmith / YARPGen 差分テスト** | [parser.scm](../../ulisp/frontend_c/parser.scm) 〜 `bin/ulisp-cc` | UB-free なランダム C99 プログラムを生成し、`gcc -O2` と `ulisp-cc -O2`（および `-O0`）の出力チェックサムを比較。 |
| **SysV AMD64 ABI 相互運用ジェネレータ** | [type_layout.scm](../../ulisp/frontend_c/type_layout.scm), [c99_lower_abi.scm](../../ulisp/frontend_c/c99_lower_abi.scm), [124_lir_call_abi.scm](../../ulisp/lir/124_lir_call_abi.scm) | ネスト構造体・共用体・ビットフィールド・浮動小数点混在・7 引数以上スタック渡し・`sret`・可変長引数をランダム生成し、**呼び出し側 `gcc`/`clang` ↔ 呼ばれ側 `ulisp-cc`** およびその逆方向のクロスリンクを実行テストする（GCC `struct-layout-1` 相当）。 |
| **二村射影 `mix` 等式テスト** | [eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm), [lib/property.scm](../../ulisp/lib/property.scm) | SRFI 252 プロパティテストにより、静的入力 $s$・動的入力 $d$・小規模インタプリタ/ターゲット式 $p$（`letrec`, `case`, 名前付き `let` 後方ジャンプループ `#965` 含む）をランダム生成し、$\llbracket\text{mix}\rrbracket(p, s)(d) = \llbracket p \rrbracket(s, d)$ を 100+ 試行×決定論シードで自動検証する。 |

---

## 7. 複雑アルゴリズムの事後チェッカー（Result Checkers）と非目標

132（Braun SSA）・133f（複雑 CFG レジスタ割付）・131（GC スタックマップ）のような高度な最適化アルゴリズムは、変換器本体を形式証明する代わりに、アルゴリズムより桁違いに簡潔な **O(V+E) 事後チェッカー（Result Checker）** で出力正当性を毎回保証する（[#990](../issues/closed/990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md) 実装時の安全網となる）：

1. **記号的レジスタ割付チェッカー (`verify-regalloc-equivalence`, Rideau & Leroy CC 2010 方式)**:
   Pass `133f` / `133g` の前後 CFG について、制御フロー合流点ごとに仮想変数/スタックスロット $v$ から物理格納先（物理レジスタまたは `[rsp + off]`）への写像環境を前方データフローで計算し、各使用地点で読み出される物理格納先が元の仮想変数/スロットの最新定義と一致すること、および呼び出し境界（`abi_info`）・GC ライトバリア（`%store`）による破壊と干渉しないことを検査する。
2. **Braun SSA 整合チェッカー (`verify-ssa-dominance-and-phis`)**:
   [132_lir_braun_ssa.scm](../../ulisp/lir/132_lir_braun_ssa.scm) 出力および SCCP/GVN/LICM 後 CFG に対し、全 SSA 仮想レジスタの単一定義性・支配木における定義支配（Strict Dominance）およびブロック引数の型/本数一致を検査する。
3. **GC スタックマップ生存ポインタチェッカー (`verify-safepoint-stackmaps`)**:
   全 `%safepoint` 命令で生存解析上ライブな管理ポインタ集合と生成された `stackmaps` ビットマップとの包含一致を検証する。

> **非目標 (Non-Goals)**: CompCert のような Coq / Lean によるコンパイラ本体の完全機械化証明（定理証明器上への全コンパイラ再実装）は、保守コストおよびセルフホスト制約・外部依存ゼロ原則と相容れないため採用しない。外部証明支援系を用いるとしても、LIR コア意味論（§2）の小サブセットを照合する補助仕様に留める（なお、純粋 Scheme で完結する内蔵 Lean 型契約・静的機能等価性証明検証器の詳細は [DSN-33-46](DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md) を参照）。

---

## 8. 段階的導入ロードマップ ＆ Issue 連携マトリクス

| 段階 | 実装対象 | 状態 | 対応 Issue / 関連ファイル | 主な検証効果 |
| :---: | :--- | :---: | :--- | :--- |
| **第 1 段** | **LIR 実行可能意味論の正本化 (`define-lir-op` + `poison`/`ub`) ＆ パス単位 VM 翻訳検証 (`--verify-each-pass-vm`)** | **完了** | **[Issue #997](../issues/closed/997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md)** (`ulisp/lir/lir_semantics.scm`, [lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm), [pass_manager.scm](../../ulisp/compiler/pass_manager.scm)) | 意味論・畳み込み・メタデータの乖離を構造的に根絶し、既存全テストで「どの最適化パスが壊したか」を即特定。 |
| **第 2 段 (T1)** | **ピープホール（Pass 133 / 143）＆ 命令選択規則の 4/8-bit 網羅等価性検証チェッカー** | **New** | **[Issue #1048](../issues/1048-implement-small-bitwidth-exhaustive-peephole-rule-verifier.md)** ([133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm), [143_backend_x86_peephole.scm](../../ulisp/backend/143_backend_x86_peephole.scm)) | 書き換え規則のフラグ・`%poison`/`%ub` 境界バグを外部依存ゼロで網羅検出。 |
| **第 2 段 (T2)** | **部分評価器 `mix` 等式 ($\llbracket\text{mix}\rrbracket(p, s)(d) = \llbracket p \rrbracket(s, d)$) SRFI 252 プロパティテスト** | **New** | **[Issue #1049](../issues/1049-implement-srfi-252-property-tests-for-futamura-mix-equation.md)** ([eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm), [property.scm](../../ulisp/lib/property.scm)) | 二村射影の部分評価ループ・`case`・`letrec` 等価性を 100+ 試行で自動検査。 |
| **第 3 段 (T3)** | **SysV AMD64 ABI 相互運用ランダム生成クロスリンクテスト（GCC/Clang ↔ `ulisp-cc`）** | **New** | **[Issue #1050](../issues/1050-implement-sysv-amd64-abi-random-cross-link-test-generator.md)** ([type_layout.scm](../../ulisp/frontend_c/type_layout.scm), [c99_lower_abi.scm](../../ulisp/frontend_c/c99_lower_abi.scm), [124_lir_call_abi.scm](../../ulisp/lir/124_lir_call_abi.scm)) | ランダム構造体・共用体・ビットフィールド・可変長引数の C ABI 互換性を保証。 |
| **第 3 段 (T4)** | **LIR VM 駆動 EMI ＆ Csmith / YARPGen 差分テストハーネス** | **New** | **[Issue #1051](../issues/1051-implement-lir-vm-driven-emi-and-csmith-differential-harness.md)** ([lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm), [parser.scm](../../ulisp/frontend_c/parser.scm))・[Issue #996](../issues/closed/996-implement-self-dast-peg-fuzzing-triple-oracle-and-shrinking.md) | C99 FE 〜バックエンドの潜在バグを未到達コード変異＋ランダム生成 C で掘り出す。 |
| **第 4 段 (T5)** | **複雑アルゴリズム O(V+E) 事後チェッカー 3 点セット（Regalloc / Braun SSA / Stackmap）** | **New** | **[Issue #1052](../issues/1052-implement-post-pass-result-checkers-for-regalloc-ssa-stackmaps.md)** ([132_lir_braun_ssa.scm](../../ulisp/lir/132_lir_braun_ssa.scm), [131_lir_safepoint.scm](../../ulisp/lir/131_lir_safepoint.scm), [lir_verifier.scm](../../ulisp/lir/lir_verifier.scm))・[Issue #990](../issues/closed/990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md) | 複雑 CFG レジスタ割付や高度 SSA 最適化・GC マップの実装リスクを O(V+E) チェッカーで封じ込め。 |

> **個別関数等価性証明・バイナリ突合との連携**: 個別ホット関数の `equiv-proof` v2・純粋 Scheme BV/CDCL ソルバ・`L_lir_core` ケイパビリティ契約・`verify-text` / `analyze diff` については [DSN-33-46](DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)（`Issue #1038`–`#1047`）と相互補完する。

---

## 9. 参考文献 (Verified Citations)

- Amir Pnueli, Michael Siegel, Eli Singerman, *"Translation Validation"*, **TACAS 1998** (LNCS 1384).
- George C. Necula, *"Translation Validation for an Optimizing Compiler"*, **PLDI 2000**.
- Silvain Rideau, Xavier Leroy, *"Validating Register Allocation and Spilling"*, **CC 2010** (LNCS 6011).
- Xuejun Yang, Yang Chen, Eric Eide, John Regehr, *"Finding and Understanding Bugs in C Compilers"* (Csmith), **PLDI 2011**.
- Vu Le, Mehrdad Afshari, Zhendong Su, *"Compiler Validation via Equivalence Modulo Inputs"* (EMI), **PLDI 2014**.
- Nuno P. Lopes, David Menendez, Santosh Nagarakatte, John Regehr, *"Provably Correct Peephole Optimizations with Alive"*, **PLDI 2015**.
- Vsevolod Livinskii, Dmitry Babokin, John Regehr, *"Random Testing for C and C++ Compilers with YARPGen"*, **OOPSLA 2020** (*PACMPL*).
- Nuno P. Lopes, Juneyoung Lee, Chung-Kil Hur, Zhengyang Liu, John Regehr, *"Alive2: Bounded Translation Validation for LLVM"*, **PLDI 2021**.
- Alexa VanHattum, Monica Pardeshi, Chris Fallin, Adrian Sampson, Fraser Brown, *"Lightweight, Modular Verification for WebAssembly-to-Native Instruction Selection"* (Crocus / Cranelift ISLE), **ASPLOS 2024**.
