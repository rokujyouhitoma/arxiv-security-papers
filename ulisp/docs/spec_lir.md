[ULisp トップ](../README.md) > [ドキュメント一覧](README.md) > **低レベル IR (LIR) 正典仕様書**

---

# ULisp Canonical 低レベル IR (LIR) 正典仕様書

本ドキュメントは、ULisp コンパイラにおけるメタコンパイラ（フロントエンド／ミドルエンド）と低水準コードジェネレータ（バックエンド: x86-64 / AArch64 / C99 / Wasm）の接合境界である**正典低レベル中間表現（Canonical LIR: Low-level Intermediate Representation）**の完全な構文、BNF文法、オペコード辞書、不変条件規則、および境界バリデータ仕様を定義する。

- **アーキテクチャ親仕様書**: [DSN-33 (ULisp 包括設計仕様書)](../../docs/designs/DSN-33-ulisp_underlying_x86_native_aot_compiler_architecture_specification.md)
- **関連仕様書**:
  - [パイプライン・Nanopass 詳細仕様書](spec_pipeline.md)
  - [Nanopass Framework 言語仕様書 (自動生成)](spec_nanopass.md)
  - [バックエンド & コード生成仕様書](spec_backend.md)
  - [GC & メモリモデル仕様書](spec_gc_and_memory.md)
  - [テスト実行ガイド](guide_testing.md)
- **関連 Issue**: #589 (Canonical LIR 仕様厳格化と境界バリデータ), #583 (LIR Nanopass 分割), #576 (IR Verifier), #826/#835 (Typed Core Machine LIR & Dialect 分離), #966 (MIR SSA / Machine LIR 分離), #997 (実行可能 LIR 意味論 & 翻訳検証), #1017 (`L_lir_core` からの x86-64 物理レジスタ分離と抽象ロールレジスタ)

---

## 1. Canonical LIR の設計思想と境界契約 (Boundary Contract)

LIR は、高水準 Scheme の意味論（ラムダ式、レキシカルスコープ、マクロ、CPS/継続、多値、脱糖）が Pass 010〜120 で完全に平坦化された後に生成される**「機械抽象レベルの中間表現」**である。

1. **ホモアイコニック S 式表現**:
   - 独自のバイナリ AST ではなく、純粋な Scheme の S 式（リスト・シンボル・整数）として表現され、メタプログラミング、直列化（`write` / `read`）、パイプライン差分検証が極めて容易である。
2. **ターゲット非依存性とバックエンド中立性**:
   - 抽象レジスタセット、スタックスロット、ラベル、3番地命令列で構成され、特定 CPU アーキテクチャのマイクロアーキテクチャ依存を排除する。
3. **厳格な境界契約 (Contract) と多層検証 (Two-Tier Verification)**:
   - メタコンパイラ層（Scheme フロントエンドの `Pass 130` → `Pass 131 (lower-managed-dialect)` 経由、および C99 フロントエンドの `lower_to_lir` 経由）は、`L_lir_managed` / `L_lir_core` / `L_mir_ssa` / `L_lir_mach`（`ulisp/lir/lir_lang.scm`）および本仕様で定義された BNF 文法・不変条件を満たす `%lir-program` を出力する契約となっている（現役 Pass Manager の遷移契約は `L_lir_managed` → `L_lir_core` → `L_mir_ssa` → `L_lir_mach`）。
   - バックエンド層（`140_backend_x86_64.scm`, `150_backend_aarch64.scm`, `160_backend_c.scm`）は、本仕様を満たす LIR 入力に対してのみ正当なマシン語／ソースコードを生成する責務を負う。
   - 両層の物理的分離点において、独立バリデータ `validate-lir` / `validate-core-lir` / `verify-lir`（`ulisp/lir/lir_verifier.scm`）が常時境界検証を行い、Tier 1 構文スキーマ検査（`L_lir_core?` / `L_lir_mach?` / `L_lir_managed?`）と Tier 2 意味論的 CFG/アライメント検査の多層防護を提供する。

---

## 2. Canonical LIR の形式 BNF 文法 (Formal BNF Grammar)

現役パイプラインは [lir_lang.scm](../lir/lir_lang.scm) にて 4 つの階層方言（`L_lir_managed` → `L_lir_core` → `L_mir_ssa` → `L_lir_mach`）のみを定義している（旧 `L_lir_raw` / `L_lir_canonical` は Issue #1021 にて廃止）。

```ebnf
(* ================= LIR プログラム構造 ================= *)
<lir-program>     ::= "(%lir-program" <strings-decl> [<data-decl>] <stackmaps-decl> <functions-decl> <main-decl> <meta-clause>* ")"

<strings-decl>    ::= "(strings (" <string-entry>* "))"
<string-entry>    ::= "(" <label-symbol> <string-literal> ")"
                    | "(" <label-symbol> "(bytes" <integer>* "))"
                    | "(" <string-literal> <string-literal> ")"

<data-decl>       ::= "(data (" <data-entry>* "))"
<data-entry>      ::= "(bss" <label-symbol> <align-int> <size-int> ")"
                    | "(bytes" <label-symbol> <align-int> <data-chunk>* ")"
<data-chunk>      ::= <integer> | "(zero" <integer> ")" | "(reloc" <label-symbol> <offset-int> ")"

<stackmaps-decl>  ::= "(stackmaps (" <safepoint-entry>* "))"
<safepoint-entry> ::= "(" (<label-symbol> | <string-literal>) <frame-size-int> <bitmap-int> ")"

<functions-decl>  ::= "(%lir-functions" <lir-function>* ")"
<lir-function>    ::= "(%lir-function" <label-symbol> <params-clause> <frame-clause> <body-clause> ")"

<main-decl>       ::= "(%lir-main" <frame-clause> <body-clause> ")"

<meta-clause>     ::= "(weak-fns (" <label-symbol>* "))"
                    | "(weak-data (" <label-symbol>* "))"
                    | "(aliases (" <alias-entry>* "))"
                    | "(top-asm (" <string-literal>* "))"
<alias-entry>     ::= "(" <label-symbol> <label-symbol> <boolean> ")"

<params-clause>   ::= "(params (" <param-symbol>* "))"
<frame-clause>    ::= "(frame-size" <frame-size-int> ")"
<body-clause>     ::= "(body" <instruction>* ")"

(* ================= オペランド定義 ================= *)
<operand>         ::= <lvalue> | <integer> | <label-symbol>
<lvalue>          ::= <register> | <stack-slot> | <mem-ref>
(* L_lir_core / L_mir_ssa: ターゲット中立の抽象ロールレジスタ + 仮想レジスタ *)
<core-register>   ::= "%ret" | "%arg0" | "%arg1" | "%arg2" | "%arg3" | "%arg4" | "%arg5"
                    | "%tmp0" | "%tmp1" | "%tmp2" | "%tmp3"
                    | "%hp" | "%hlim" | "%env" | "%fp" | "%sp" | "%ret8"
                    | "%f0" .. "%f15"
                    | "(%reg" [<mty>] <symbol> ")"
                    | "(%freg" <symbol> ")"
(* L_lir_mach: x86-64 バックエンド直前の物理レジスタ拡張 *)
<mach-x86-reg>    ::= "%rax" | "%rbx" | "%rcx" | "%rdx" | "%rsi" | "%rdi"
                    | "%rbp" | "%rsp" | "%r8"  | "%r9"  | "%r10" | "%r11"
                    | "%r12" | "%r13" | "%r14" | "%r15" | "%al"
                    | "%xmm0" .. "%xmm15"
<register>        ::= <core-register> | <mach-x86-reg> (* mach 方言以降のみ *)
<mty>             ::= "bool" | "i8" | "u8" | "i16" | "u16" | "i32" | "u32" | "i64" | "u64" | "f32" | "f64" | "ptr"
<stack-slot>      ::= "(%stack" <integer> ")"
<mem-ref>         ::= "(%mem" <register> <offset> ")"
<offset>          ::= <integer> | <register>
<frame-size-int>  ::= <non-negative-integer-multiple-of-8>
<bitmap-int>      ::= <non-negative-integer>

(* ================= 命令定義 ================= *)
<instruction>     ::= <control-flow-inst>
                    | <call-abi-inst>
                    | <memory-transfer-inst>
                    | <arithmetic-logic-inst>
                    | <floating-point-sse2-inst>
                    | <runtime-gc-inst>
                    | <exception-values-inst>
```

---

## 3. 全 Canonical オペコード辞書 (Opcode Dictionary)

<!-- BEGIN LIR_SEMANTICS_TABLE -->
### 3.1 制御フロー命令 (Control Flow)

| オペコード | 構文形式 | アリティ | メモリ効果 | 意味論 |
| :--- | :--- | :--- | :--- | :--- |
| `%label` | `(%label <lbl>)` | 1引数 | なし | 基本ブロックのラベル定義 |
| `%block` | `(%block <lbl> (<p1> ...) <inst> ...)` | 2+引数 | なし | 仮引数付き SSA 基本ブロック |
| `%jump` | `(%jump <lbl> [(<a1> ...)])` | 1..2引数 | なし | 無条件ジャンプ（任意で SSA ブロック引数を並列代入） |
| `%jump-if-false` | `(%jump-if-false <reg> <lbl> [(<a1> ...)])` | 2..3引数 | なし | `<reg>` が `#f` (0x2F) のときジャンプ（`%poison` なら即時 `%ub`） |
| `%jump-if` | `(%jump-if <reg> <t_lbl> (<ta> ...) <e_lbl> (<ea> ...))` | 5引数 | なし | 真偽値条件分岐（then/else ブロック引数渡し、`%poison` なら即時 `%ub`） |
| `%jump-cond` | `(%jump-cond <cond-op> <lbl>)` | 2引数 | なし | CPU 条件フラグ（`je`/`jne`/`jl`/`jle`/`jg`/`jge`/`jb`/`jbe`/`ja`/`jae` 等）による分岐 |
| `%jump-if-zero` | `(%jump-if-zero <lbl>)` | 1引数 | なし | ゼロフラグ `ZF=1` のときジャンプ |
| `%direct-jump` | `(%direct-jump <lbl>)` | 1引数 | なし | 直接ラベルまたは末尾呼び出し先へのジャンプ |
| `%switch` | `(%switch <val> <def-lbl> [(<def-args> ...)] ((<case-val> <case-lbl> [(<args> ...)]) ...))` | 3..4引数 | なし | 整数値による多方向分岐（`%poison` なら即時 `%ub`） |
| `%return` | `(%return [<val>])` | 0..1引数 | なし | 関数からの復帰（任意で `<val>` を `%rax` に設定） |
| `%ret` | `(%ret [<val>])` | 0..1引数 | なし | `%return` の別名形式 |

### 3.2 手続き呼出・ABI 命令 (Procedure Calls & ABI)

| オペコード | 構文形式 | アリティ | メモリ効果 | 意味論 |
| :--- | :--- | :--- | :--- | :--- |
| `%c-call` | `(%c-call <fn-name> <shift> [<al-val> [<abi-info>]])` | 2..4引数 | バリア | C ランタイム / 外部関数 ABI 呼出（caller-saved 破壊＋メモリバリア） |
| `%call-foreign` | `(%call-foreign <fn-name> <shift> [<al-val> [<abi-info>]])` | 2..4引数 | バリア | 外部 FFI 関数 ABI 呼出（`abi_info` 明示マスク対応） |
| `%call-indirect` | `(%call-indirect <reg> <shift> [<al-val> [<abi-info>]])` | 2..4引数 | バリア | 関数ポインタ経由の間接呼出（`0`/`%poison` アドレスは `%ub`） |
| `%call-closure` | `(%call-closure <shift> [<safepoint>])` | 1..2引数 | バリア | Scheme クロージャ間接呼出（`%r10` 経由） |
| `%direct-call` | `(%direct-call <lbl> <shift> [<safepoint> [<abi-info>]])` | 2..4引数 | バリア | 既知関数ラベルへの直接呼出 |
| `%dispatch-consumer` | `(%dispatch-consumer <c-si> <a-si> <shift>)` | 3引数 | バリア | 多値コンシューマ呼び出しディスパッチ |
| `%tail-call-closure` | `(%tail-call-closure <shift>)` | 0..2引数 | バリア | 末尾クロージャ呼び出し |

### 3.3 データ転送・メモリ・定数命令 (Data Transfer & Memory)

| オペコード | 構文形式 | アリティ | メモリ効果 | 意味論 |
| :--- | :--- | :--- | :--- | :--- |
| `%mov` | `(%mov <dst> <src>)` | 2引数 | なし | レジスタ・即値・スタックスロット間の 64-bit 転送 |
| `%load` | `(%load <dst> <base> <offset>)` | 3引数 | 読出 | メモリ 8 バイト読出 `*(uint64_t*)(base + offset)`（境界外/NULL/`%poison` アドレスは `%ub`） |
| `%store` | `(%store <base> <offset> <src>)` | 3引数 | 書込 | メモリ 8 バイト書込（Scheme WB 経路では `%rdx`/`%rax` 条件付き破壊、`#989` 契約） |
| `%load-byte-zx` | `(%load-byte-zx <dst> <base> <offset>)` | 3引数 | 読出 | メモリ 1 バイトゼロ拡張読出 |
| `%store-byte` | `(%store-byte <base> <offset> <src>)` | 3引数 | 書込 | メモリ 1 バイト書込 |
| `%load-typed` | `(%load-typed <mty> <dst> <base> <offset>)` | 4引数 | 読出 | 機械型 `<mty>`（`i8..i64`/`u8..u64`/`f32`/`f64`/`ptr`）に応じた型付きメモリ読出 |
| `%store-typed` | `(%store-typed <mty> <base> <offset> <src>)` | 4引数 | 書込 | 機械型 `<mty>` に応じた型付きメモリ書込 |
| `%push` | `(%push <src>)` | 1引数 | バリア | スタックへ 8 バイト push（`%rsp -= 8`） |
| `%pop` | `(%pop <dst>)` | 1引数 | バリア | スタックから 8 バイト pop（`%rsp += 8`） |
| `%code-ref` | `(%code-ref <dst> <lbl>)` | 2引数 | なし | コードシンボルのアドレス取得 |
| `%str-ref` | `(%str-ref <dst> <lbl>)` | 2引数 | なし | 文字列リテラルのタグ付きポインタ取得 |
| `%global-ref` | `(%global-ref <dst> <var>)` | 2引数 | 読出 | グローバル変数領域からのロード |
| `%global-addr` | `(%global-addr <dst> <var>)` | 2引数 | なし | グローバル変数／静的データのアドレス取得 |
| `%global-set!` | `(%global-set! <var> <src>)` | 2引数 | 書込 | グローバル変数領域へのストア |

### 3.4 算術・論理・ビット演算命令 (Arithmetic & Logic)

| オペコード | 構文形式 | アリティ | メモリ効果 | 意味論 |
| :--- | :--- | :--- | :--- | :--- |
| `%add` | `(%add <dst> <src>)` | 2引数 | なし | 64-bit 加算（mod $2^{64}$ ラップアラウンド、`:nsw` 指定時は超過で `%poison`） |
| `%raw-add` | `(%raw-add <dst> <src>)` | 2引数 | なし | アンボックス生 64-bit 加算 |
| `%sub` | `(%sub <dst> <src>)` | 2引数 | なし | 64-bit 減算（mod $2^{64}$ ラップアラウンド） |
| `%raw-sub` | `(%raw-sub <dst> <src>)` | 2引数 | なし | アンボックス生 64-bit 減算 |
| `%imul` | `(%imul <dst> <src>)` | 2引数 | なし | 符号付き 64-bit 乗算（mod $2^{64}$ ラップアラウンド） |
| `%raw-mul` | `(%raw-mul <dst> <src>)` | 2引数 | なし | アンボックス生 64-bit 乗算 |
| `%neg` | `(%neg <dst>)` | 1引数 | なし | 64-bit 符号反転 `dst = -dst` |
| `%not` | `(%not <dst>)` | 1引数 | なし | 64-bit ビット反転 `dst = ~dst`（1 オペランド） |
| `%inc` | `(%inc <dst>)` | 1引数 | なし | 64-bit インクリメント `dst = dst + 1` |
| `%cqo` | `(%cqo)` | 0引数 | なし | 除算用符号拡張 `rdx:rax = sign_extend(rax)` |
| `%idiv` | `(%idiv <src>)` | 1引数 | なし | 符号付き 64-bit 除算（`src == 0` または `INT64_MIN / -1` は即時 `%ub`） |
| `%udiv` | `(%udiv <src>) \| (%udiv <dst> <src1> <src2>)` | 1..3引数 | なし | 符号なし 64-bit 除算（ゼロ除算は即時 `%ub`） |
| `%urem` | `(%urem <src>) \| (%urem <dst> <src1> <src2>)` | 1..3引数 | なし | 符号なし 64-bit 剰余（ゼロ除算は即時 `%ub`） |
| `%shl` | `(%shl <dst> <count>)` | 2引数 | なし | 左ビットシフト（strict 時 `count < 0 \|\| count >= 64` で `%poison`） |
| `%shr` | `(%shr <dst> <count>) \| (%shr <dst> <src> <count>)` | 2..3引数 | なし | 論理右ビットシフト（strict 時 `count < 0 \|\| count >= 64` で `%poison`） |
| `%sar` | `(%sar <dst> <count>)` | 2引数 | なし | 算術右ビットシフト（strict 時 `count < 0 \|\| count >= 64` で `%poison`） |
| `%bit-and` | `(%bit-and <dst> <src>)` | 2引数 | なし | 64-bit ビット論理積 |
| `%bit-or` | `(%bit-or <dst> <src>)` | 2引数 | なし | 64-bit ビット論理和 |
| `%bit-xor` | `(%bit-xor <dst> <src>)` | 2引数 | なし | 64-bit ビット排他的論理和 |
| `%cmp` | `(%cmp <s1> <s2>)` | 2引数 | なし | 64-bit 比較（`ZF`/`SF`/`OF`/`CF` 更新、`%poison` 入力時はフラグも汚染） |
| `%raw-cmp` | `(%raw-cmp <s1> <s2>)` | 2引数 | なし | アンボックス生 64-bit 比較 |
| `%set-boolean` | `(%set-boolean <dst> <cond>)` | 2引数 | なし | 条件フラグに基づき Scheme 真偽値（`1` / `47`）を生成 |
| `%add-overflow` | `(%add-overflow <dst-val> <dst-flag> <src1> <src2>)` | 4引数 | なし | オーバーフロー検査付き 64-bit 加算 |
| `%sub-overflow` | `(%sub-overflow <dst-val> <dst-flag> <src1> <src2>)` | 4引数 | なし | オーバーフロー検査付き 64-bit 減算 |
| `%mul-overflow` | `(%mul-overflow <dst-val> <dst-flag> <src1> <src2>)` | 4引数 | なし | オーバーフロー検査付き 64-bit 乗算 |
| `%setb` | `(%setb <dst> [<s1> <s2>])` | 1..3引数 | なし | 符号なし `<`（CF=1）なら 1、そうでなければ 0 |
| `%setbe` | `(%setbe <dst> [<s1> <s2>])` | 1..3引数 | なし | 符号なし `<=`（CF=1 or ZF=1）なら 1、そうでなければ 0 |
| `%seta` | `(%seta <dst> [<s1> <s2>])` | 1..3引数 | なし | 符号なし `>`（CF=0 and ZF=0）なら 1、そうでなければ 0 |
| `%setae` | `(%setae <dst> [<s1> <s2>])` | 1..3引数 | なし | 符号なし `>=`（CF=0）なら 1、そうでなければ 0 |
| `%trunc` | `(%trunc <mty> <dst> <src>)` | 3引数 | なし | 整数ビット幅切り詰め |
| `%zext` | `(%zext <mty> <dst> <src>)` | 3引数 | なし | 整数ゼロ拡張 |
| `%sext` | `(%sext <mty> <dst> <src>)` | 3引数 | なし | 整数符号拡張 |

### 3.5 浮動小数点・SSE2 命令 (Floating-Point & SSE2)

| オペコード | 構文形式 | アリティ | メモリ効果 | 意味論 |
| :--- | :--- | :--- | :--- | :--- |
| `%fmov` | `(%fmov <dst-freg> <src>)` | 2引数 | なし | XMM 浮動小数点レジスタ転送 |
| `%fadd` | `(%fadd <dst-freg> <src>)` | 2引数 | なし | IEEE 754 倍精度浮動小数点加算 |
| `%fsub` | `(%fsub <dst-freg> <src>)` | 2引数 | なし | IEEE 754 倍精度浮動小数点減算 |
| `%fmul` | `(%fmul <dst-freg> <src>)` | 2引数 | なし | IEEE 754 倍精度浮動小数点乗算 |
| `%fdiv` | `(%fdiv <dst-freg> <src>)` | 2引数 | なし | IEEE 754 倍精度浮動小数点除算 |
| `%fcmp` | `(%fcmp <s1> <s2>)` | 2引数 | なし | IEEE 754 順序付き浮動小数点比較（`ucomisd` フラグ更新） |
| `%fneg` | `(%fneg <f32\|f64> <dst-freg> <src>)` | 3引数 | なし | IEEE 754 符号ビット反転 |
| `%fpext` | `(%fpext f64 <dst-freg> <src>)` | 3引数 | なし | f32 -> f64 精度拡張 |
| `%fptrunc` | `(%fptrunc f32 <dst-freg> <src>)` | 3引数 | なし | f64 -> f32 精度縮小 |
| `%sitofp` | `(%sitofp <dst-freg> <src-gpr>)` | 2引数 | なし | 符号付き整数 -> f64 変換 |
| `%uitofp` | `(%uitofp <dst-freg> <src-gpr>)` | 2引数 | なし | 符号なし 64-bit 整数 -> f64 変換 |
| `%fptosi` | `(%fptosi <dst-gpr> <src-freg>)` | 2引数 | なし | f64 -> 符号付き 64-bit 整数変換 |
| `%fptoui` | `(%fptoui <dst-gpr> <src-freg>)` | 2引数 | なし | f64 -> 符号なし 64-bit 整数変換 |
| `%fcmp-oeq` | `(%fcmp-oeq <dst-gpr> <lhs-freg> <rhs-fopnd>)` | 3引数 | なし | 順序付き浮動小数点 `==` 比較（1/0 を `<dst-gpr>` へ格納） |
| `%fcmp-une` | `(%fcmp-une <dst-gpr> <lhs-freg> <rhs-fopnd>)` | 3引数 | なし | 非順序付き浮動小数点 `!=` 比較 |
| `%fcmp-olt` | `(%fcmp-olt <dst-gpr> <lhs-freg> <rhs-fopnd>)` | 3引数 | なし | 順序付き浮動小数点 `<` 比較 |
| `%fcmp-ole` | `(%fcmp-ole <dst-gpr> <lhs-freg> <rhs-fopnd>)` | 3引数 | なし | 順序付き浮動小数点 `<=` 比較 |
| `%fcmp-ogt` | `(%fcmp-ogt <dst-gpr> <lhs-freg> <rhs-fopnd>)` | 3引数 | なし | 順序付き浮動小数点 `>` 比較 |
| `%fcmp-oge` | `(%fcmp-oge <dst-gpr> <lhs-freg> <rhs-fopnd>)` | 3引数 | なし | 順序付き浮動小数点 `>=` 比較 |
| `%bitcast-f64-to-i64` | `(%bitcast-f64-to-i64 <dst-gpr> <src-freg>)` | 2引数 | なし | f64 ビット列をそのまま 64-bit GPR へ転送 |
| `%bitcast-i64-to-f64` | `(%bitcast-i64-to-f64 <dst-freg> <src-gpr>)` | 2引数 | なし | 64-bit GPR ビット列をそのまま XMM レジスタへ転送 |

### 3.6 アロケーション・ランタイム・GC・継続・多値・例外制御 (Runtime, GC, CC & Values)

| オペコード | 構文形式 | アリティ | メモリ効果 | 意味論 |
| :--- | :--- | :--- | :--- | :--- |
| `%syscall` | `(%syscall [<si>])` | 0..1引数 | バリア | OS システムコール（TV 時には実カーネル発行せず抽象トレースへ記録） |
| `%memory-fence` | `(%memory-fence)` | 0引数 | バリア | フルメモリフェンス（`mfence`） |
| `%safepoint-poll` | `(%safepoint-poll)` | 0引数 | バリア | GC セーフポイントポーリング |
| `%atomic-cas!` | `(%atomic-cas! <dst> <box-reg> <new-reg>)` | 3引数 | バリア | アトミック Compare-And-Swap（`%rax`/`%rdx`/`%r10` 破壊＋バリア） |
| `%inline-asm` | `(%inline-asm <template> <clause> ...)` | 1+引数 | なし | レジスタ制約付きインラインアセンブリ（`:outputs`/`:clobbers` は AST 動的解析） |
| `%alloc` | `(%alloc <dst> <bytes> <tag> [<si>])` | 3..4引数 | 書込 | ヒープ領域確保（Managed 方言） |
| `%alloc-stack` | `(%alloc-stack <dst> <offset> <tag>)` | 3引数 | なし | 非エスケープオブジェクトのスタック領域割当 |
| `%managed-alloc` | `(%managed-alloc <dst> <bytes> <tag> [<si>])` | 3..4引数 | 書込 | 管理ヒープ領域確保（Pass 131 で Core LIR へ降格） |
| `%managed-alloc-stack` | `(%managed-alloc-stack <dst> <offset> <tag>)` | 3引数 | なし | 管理スタック領域割当（Pass 131 で Core LIR へ降格） |
| `%managed-safepoint-poll` | `(%managed-safepoint-poll)` | 0引数 | バリア | 管理ランタイム用セーフポイントポーリング |
| `%managed-write-barrier` | `(%managed-write-barrier <obj> <offset> <val>)` | 3引数 | バリア | 管理ヒープ用ライトバリア |
| `%managed-box` | `(%managed-box <mty> <dst> <src>)` | 3引数 | なし | 管理方言の汎用ボクシング |
| `%managed-unbox` | `(%managed-unbox <mty> <dst> <src>)` | 3引数 | なし | 管理方言の汎用アンボクシング |
| `%box-fixnum` | `(%box-fixnum <dst> <src>)` | 2引数 | なし | Fixnum タグ付与 `dst = src << 2` |
| `%unbox-fixnum` | `(%unbox-fixnum <dst> <src>)` | 2引数 | なし | Fixnum タグ除去 `dst = src >> 2` |
| `%box-flonum` | `(%box-flonum <dst> <src-freg>)` | 2引数 | 書込 | Flonum ボックス化 |
| `%unbox-flonum` | `(%unbox-flonum <dst-freg> <src>)` | 2引数 | 読出 | Flonum アンボックス化 |
| `%capture-cc` | `(%capture-cc <ret-lbl> <k-si>)` | 2引数 | バリア | 現在スタックをヒープへ退避し一級継続を生成 |
| `%push-handler` | `(%push-handler <catch-lbl> <f-si> <h-si>)` | 3引数 | バリア | 例外ハンドラチェーンへの登録 |
| `%pop-handler` | `(%pop-handler <f-si>)` | 1引数 | バリア | 例外ハンドラチェーンからの解除 |
| `%raise` | `(%raise)` | 0引数 | バリア | 最も内側の例外ハンドラへ大域脱出 |
| `%set-values-count` | `(%set-values-count <cnt>)` | 1引数 | なし | 多値返却カウントのセット |
| `%store-values-buf` | `(%store-values-buf <base-si> <cnt>)` | 2引数 | バリア | 多値返却バッファへのストア |

### 3.7 拡張・属性・その他命令 (Misc & Extensions)

| オペコード | 構文形式 | アリティ | メモリ効果 | 意味論 |
| :--- | :--- | :--- | :--- | :--- |
| `%nop` | `(%nop)` | 0引数 | なし | 何もしない疑似命令（テスト用レガシー拡張） |
| `%loc` | `(%loc <file-id> <line> <col>)` | 3引数 | なし | DWARF 用ソース位置メタデータ |

<!-- END LIR_SEMANTICS_TABLE -->

### 3.8 2層未定義動作モデル（`%poison` / `%ub`）と単一正本（`define-lir-op`）

LIR 命令の実行可能形式意味論は [lir_semantics.scm](../lir/lir_semantics.scm) の `define-lir-op` レジストリを単一正本 (SSOT) として定義され、詳細設計は [DSN-33-42](../../docs/designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md) に規定されている。

1. **遅延未定義値 (`%poison`)**: 範囲外シフト（64ビット値に対する `count < 0` または `count >= 64`）や未初期化・不正な演算から生成され、純粋算術・論理命令や `%mov`、スタック読み書きを経由して伝播する。参照されない限り即時トラップを起こさず、死コード削除 (DCE) や投機的コード移動を許容する。
2. **即時未定義動作 (`%ub`)**: 分岐条件（`%jump-if-false`, `%jump-cond`, `%switch` 等）、メモリアドレス（`%load`, `%store` 等）、間接呼出（`%call-indirect` 等）に `%poison` が到達した場合、またはゼロ除算・符号付き除算オーバーフロー（`INT64_MIN / -1`）が発生した場合に即時トラップする。
3. **リファインメント判定 (`src ⊑ tgt`)**: `--verify-each-pass-vm` 翻訳検証モードにおいて、変換後 IR (`tgt`) は変換前 IR (`src`) が具体的な値で停止・完了する場合に同一の外部観測（戻り値・非ローカルヒープメモリ・外部システムコールトレース）を保つ必要があり、`src` が `%ub` を引き起こすケースに限り `tgt` での任意振る舞いが許される。

---

## 4. Canonical LIR の不変条件規則 (LIR Invariant Rules)

独立バリデータ `validate-lir` は、以下の不変条件を機械的に検査する：

1. **ルート構造不変条件 (Program Structure)**:
   - ルートは `(%lir-program ...)` であり、必須節 `strings`, `stackmaps`, `%lir-functions`, `%lir-main` を含むこと。
2. **スタックフレーム・アライメント不変条件 (Stack Frame Alignment)**:
   - 各関数の `frame-size` は 0 以上の整数であり、かつ 8 の倍数（偶数アライメント）であること。
3. **オペコード正当性不変条件 (Opcode Validity)**:
   - すべての命令ノードの先頭オペコードは、セクション 3 で定義された Canonical オペコード集合に厳密に含まれること。
4. **レジスタ集合不変条件 (Register Set & Target Neutrality — Issue #1017)**:
   - **`L_lir_core` / `L_mir_ssa`（ターゲット中立層）**: 抽象ロールレジスタ（`%ret`, `%arg0`..`%arg5`, `%tmp0`..`%tmp3`, `%hp`, `%hlim`, `%env`, `%fp`, `%sp`, `%ret8`, `%f0`..`%f15`）および仮想レジスタ `(%reg ...)` / `(%freg ...)` のみが許容される。x86-64 物理レジスタ（`%rax`〜`%r15`, `%al`, `%xmm0`〜`%xmm15`）の混入は `L_lir_core?` / `L_mir_ssa?` および `validate-core-lir` / `validate-mir-ssa` によってコンパイル時に拒否される。
   - **`L_lir_mach`（マシン層・Pass 140 境界）**: `(%reg ...)` / `(%freg ...)` を排除した実体レジスタ命令列であり、Pass 140 入口の `lir-lower-abstract-regs-to-x86` により必要に応じて x86-64 物理レジスタへ写像される。AArch64（`150_backend_aarch64.scm`）および C99（`160_backend_c.scm`）は x86-64 物理レジスタを経由せず抽象ロールレジスタを直接ターゲット表現へ写像する。
5. **CFG ラベル一意性不変条件 (Label Uniqueness)**:
   - 同一関数／メインブロック内において、`%label` および `%block` で定義されるラベル名は重複してはならない。
6. **CFG ジャンプ先閉包不変条件 (CFG Closure & Reachability)**:
   - すべての `%jump`, `%jump-if-false`, `%jump-if`, `%jump-cond`, `%jump-if-zero` の遷移先ラベルは、その関数内部で定義されたラベルに解決されなければならない。
7. **SSA 基本ブロック引数不変条件 (Block Arguments Arity Matching)**:
   - `%block <lbl> (<p1> ...)` に対するすべての `%jump <lbl> (<a1> ...)` は、定義された仮引数リストの長さと実引数リストの長さが完全に一致しなければならない。
8. **セーフポイント・スタックマップ不変条件 (Safepoints & Stackmaps)**:
   - 各セーフポイントエントリは `(<label> <frame-size> <bitmap>)` の 3 要素タプルであり、`frame-size` は 8 の倍数、`bitmap` は非負整数であること。

---

## 5. 境界バリデータ (`validate-lir` / `verify-lir`) 仕様
 
バリデータは `ulisp/lir/lir_verifier.scm` に実装され、`ulisp/lir/lir_lang.scm`（`L_lir_core` / `L_lir_managed` / `L_mir_ssa` / `L_lir_mach`）と宣言的に統合された以下の多層防護（Two-Tier Verification）API を提供する：

- `(validate-core-lir prog)` / `(validate-lir prog ['core])` / `(verify-lir prog)`:
  - **Tier 1 (構文スキーマ検証)**: `(L_lir_core? prog)`（Core LIR 純粋性検査）、`(L_lir_mach? prog)`、および `(L_lir_managed? prog)` による形式文法適合性・未定義オペコード排除・オペランド型整合性検証。
  - **Tier 2 (コンテキスト意味論検証)**: CFG ラベル重複排除・未定義ラベルジャンプ検査・SSA ブロック引数 arity 整合・スタックフレーム 8 バイトアライメント・セーフポイントスタックマップ正当性検査。
  - 不変条件違反を検出した場合、詳細な診断メッセージ（関数名、命令、違反理由）を出力し、非 strict モードでは `#f` を返却、strict モードでは例外を raise する。
- 統合コンパイラドライバ（`compiler/driver.scm`）において、Pass 130 完了直後かつバックエンド呼出直前に自動実行される。

---

## 6. インライン・アセンブリ (`%inline-asm`) 仕様

レジスタ制約付きインライン・アセンブリ命令 `%inline-asm` は、`L_lir_core` / `L_lir_managed` / `L_mir_ssa` / `L_lir_mach` のファーストクラス命令として定義される（Issue #838 / DSN-33-02 §4.4 準拠）。

### 6.1 S 式構文

```scheme
(%inline-asm <template-string>
  (:outputs (<out-spec> ...))      ; 任意 (省略可)
  (:inputs (<in-spec> ...))        ; 任意 (省略可)
  (:clobbers (<clobber> ...))      ; 任意 (省略可)
  (:volatile? <boolean>))          ; 任意 (デフォルト #t)
```

各 `<out-spec>` / `<in-spec>` は無名 2 要素形式または名前付き 3 要素形式をとる：

- **無名形式**: `(<operand> "<constraint>")` — 例: `((%reg %rax) "=a")`, `((%stack -8) "=r")`, `(42 "r")`
- **名前付き形式**: `(<name> "<constraint>" <operand>)` — 例: `(res "=r" (%reg %rax))`, `(x "r" (%stack -16))`

### 6.2 制約文字列 (Register & Memory Constraints)

- **出力制約 (`:outputs`)**:
  - `"=r"`, `"+r"`, `"=q"`, `"+q"`, `"=&r"`: 任意汎用レジスタ（`+` は読み書き両用）
  - `"=a"`, `"=b"`, `"=c"`, `"=d"`, `"=S"`, `"=D"`, `"+a"` 等: 固定 GPR (`%rax`, `%rbx`, `%rcx`, `%rdx`, `%rsi`, `%rdi`)
  - `"={rax}"` .. `"={r15}"` / `"+{reg}"`: 任意明示レジスタ名
  - `"=m"`, `"+m"`: メモリオペランド
- **入力制約 (`:inputs`)**:
  - `"r"`, `"q"`, `"ri"`, `"ir"`: 汎用レジスタ
  - `"a"`, `"b"`, `"c"`, `"d"`, `"S"`, `"D"`, `"{reg}"`: 固定 GPR
  - `"i"`, `"n"`, `"I"`, `"J"`, `"K"`: 整数即値
  - `"m"`: メモリオペランド
  - `"0"`, `"1"`, ...: 出力インデックスに結び付けられる (tied) 入力
- **破壊指定 (`:clobbers`)**:
  - レジスタシンボル/文字列（`"%rcx"`, `"%r11"` 等、ただし `"%rsp"` は静的拒否）
  - `"cc"` / `"flags"`（ステータスフラグ破壊）
  - `"memory"`（メモリバリア・エイリアス最適化抑止）

### 6.3 テンプレート展開規則とプレースホルダ

- `%0`, `%1`, ...: 対応する出力・入力オペランド（出力先頭から 0 始まり通番）
- `%bN`, `%wN`, `%kN`, `%qN`, `%hN`: 8/16/32/64-bit サブレジスタ修飾子（例: `%b0` → `al`, `%k0` → `eax`, `%q0` → `rax`）
- `%[name]`, `%b[name]` 等: 名前付き 3 要素エントリ参照
- `%%reg` / `%%`: 明示レジスタ参照（例: `%%rax` → `rax`）およびリテラル `%` エスケープ

### 6.4 安全性・最適化・バックエンド保証 (`THREAT-838-1..4`)

1. **静的検証 (`lir_verifier.scm`)**: `%rsp` 破壊、重複固定出力レジスタ、不正な制約文字列、範囲外 `%N` および未定義 `%[name]`、書込不能出力（即値への `=r`/`=m` 等）をコンパイル時に拒否する。
2. **レジスタ保存と並列入力ステージング**: Pass 140（`140_backend_x86_64.scm`）は非出力キャリアおよび `:clobbers` レジスタをフレーム下部のスクラッチ領域に退避・復元し（`%rsp` を変化させずに `"m"` スタックオフセットを保持）、複数入力のサイクル（スワップ等）を 2 段階スナップショットによりサイクルフリーかつ `mov mem, mem` なしでステージングする。
3. **最適化バリア (`133_lir_peephole.scm` / `133a_lir_window_dse.scm`)**: `:volatile? #t` の `%inline-asm` は DCE で除去されず、`"memory"` 指定時は Store-Load Forwarding や DAG キャッシュを完全に遮断する。
4. **マルチバックエンド等価性**: x86-64 直接アセンブリ（`140_backend_x86_64.scm` + `144a_x86_assembler.scm`）、ANSI C バックエンド（`160_backend_c.scm` による `__asm__ volatile`）、および参照 VM（`vm/lir_interpreter.scm` + `register-inline-asm-handler!`）間で意味論的等価性を維持する。
