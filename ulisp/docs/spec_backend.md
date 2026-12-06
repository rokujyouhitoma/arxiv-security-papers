[ULisp トップ](../README.md) > [ドキュメント一覧](README.md) > **バックエンド & コード生成仕様書**

---

# ULisp バックエンド & コード生成仕様書
## (Backend Architecture & Code Generation Specification)

本ドキュメントは、**ULisp (Underlying LISP)** ネイティブ AOT コンパイラにおけるコード生成バックエンド（x86-64 GNU Assembly、AArch64 GNU Assembly、Portable ANSI C99）のアーキテクチャ、呼出規約（Calling Convention）、レジスタ割り当て規則、末尾呼出最適化（TCO）、およびベアメタルシステムコール規約を定義する。

- **正典アーキテクチャ仕様書**: [DSN-33 (ULisp 包括設計仕様書)](../../docs/designs/DSN-33-ulisp_underlying_x86_native_aot_compiler_architecture_specification.md)
- **関連仕様書**:
  - [パイプライン・Nanopass 詳細仕様書](spec_pipeline.md)
  - [低レベル IR (LIR) 正典仕様書](spec_lir.md)
  - [GC & メモリモデル仕様書](spec_gc_and_memory.md)
  - [クロスプラットフォーム・コンパイル手順書](guide_portable_build.md)
- **関連実装ファイル**:
  - `ulisp/backend/backend_lang.scm`: `L_asm_x86` / `L_asm_aarch64` 言語仕様
  - `ulisp/backend/140_backend_x86_64.scm` (`140a_x86_isel.scm`, `140c_x86_layout.scm`, `140d_x86_emit.scm`, `140e_x86_runtime_stubs.scm`): Pass 140 x86-64 命令選択・レイアウト・アセンブリ出力
  - `ulisp/backend/141_backend_x86_gc.scm`: Pass 141 x86-64 GC ルーチン生成
  - `ulisp/backend/142_backend_x86_freestanding.scm`: Pass 142 ベアメタル ELF ランタイム
  - `ulisp/backend/143_backend_x86_peephole.scm` (`143a_x86_peephole_rules.scm`, `143b_x86_peephole_cf.scm`, `143c_x86_peephole_reg_mem.scm`): Pass 143 x86-64 機械語覗き穴最適化（Issue #1018 4分割構成）
  - `ulisp/backend/144_backend_x86_elf.scm`, `144a_x86_assembler.scm`, `elf64_builder.scm`: 内蔵アセンブラ & インメモリ ELF64 静的リンカ (Issue #999)
  - `ulisp/backend/150_backend_aarch64.scm`: Pass 150 AArch64 アセンブリ出力
  - `ulisp/backend/160_backend_c.scm`: Pass 160 Portable ANSI C99 ソース出力

---

## 1. マルチターゲット・バックエンド構成

ULisp は、単一の正典中間表現（Canonical LIR: `spec_lir.md`）から複数のターゲットへ分岐するプラガブルなバックエンド構造を採用している。

```text
               ┌───────────────────────────────────┐
               │ Canonical LIR (L_lir_mach / core) │
               └─────────────────┬─────────────────┘
                                 │
         ┌───────────────────────┼───────────────────────┐
         ▼                       ▼                       ▼
┌─────────────────┐     ┌─────────────────┐     ┌─────────────────┐
│  x86-64 Linux   │     │  AArch64 Linux  │     │  Portable C99   │
│(Pass 140-144/a) │     │   (Pass 150)    │     │   (Pass 160)    │
└────────┬────────┘     └────────┬────────┘     └────────┬────────┘
         │                       │                       │
  L_asm_x86 / Direct ELF  L_asm_aarch64 (GAS)     ANSI C99 Source
         │                       │                       │
         ▼                       ▼                       ▼
   Standalone ELF          Standalone ELF        Clang / GCC Native
```

- **インメモリ ELF64 直接生成パイプライン (Issue #999)**:
  - `--target-elf` / `--target-obj` 時は GNU `as`/`ld` や中間ファイルを介さず、`144a_x86_assembler.scm`・`144_backend_x86_elf.scm`・`elf64_builder.scm` により `L_asm_x86` から直接 ELF64 バイナリ・再配置可能オブジェクトをインメモリ構築する。

---

## 2. x86-64 バックエンド ABI 規約 (System V AMD64 ABI 準拠)

x86-64 バックエンドは、Linux Standard Base / System V AMD64 ABI をベースとしつつ、関数型言語特有の高速アロケーションと TCO に最適化された規約を採用する。

### 2.1 レジスタ割り当て表 (Abstract Role -> x86-64 Register Map, Issue #1017)

`L_lir_core` / `L_mir_ssa` ではターゲット中立の抽象ロールレジスタを使用し、Pass 140（`140_backend_x86_64.scm` 入口の `lir-lower-abstract-regs-to-x86`）にて `L_lir_mach` の x86-64 物理レジスタへ写像する。

| 抽象ロールレジスタ | x86-64 物理レジスタ | 役割 / 規約 | 保存責任 | 備考 |
| :---: | :---: | :--- | :---: | :--- |
| `%ret` (`%ret8`) | `%rax` (`%al`) | **戻り値 (Return Value)** / 汎用一時レジスタ | Caller | 評価結果の Tagged Pointer / 多値カウント / varargs XMM 数 |
| `%arg0` | `%rdi` | **第 1 引数 (Argument 1)** | Caller | 手続き呼び出し |
| `%arg1` | `%rsi` | **第 2 引数 (Argument 2)** | Caller | 手続き呼び出し |
| `%arg2` | `%rdx` | **第 3 引数 (Argument 3)** | Caller | 手続き呼び出し |
| `%arg3` | `%rcx` | **第 4 引数 (Argument 4)** | Caller | 手続き呼び出し / 可変長シフトカウント |
| `%arg4` | `%r8`  | **第 5 引数 (Argument 5)** | Caller | 手続き呼び出し |
| `%arg5` | `%r9`  | **第 6 引数 (Argument 6)** | Caller | 手続き呼び出し |
| `%tmp0` | `%r10` | 汎用スクラッチ (Scratch) / クロージャポインタ | Caller | 静的スコープ・環境アドレス |
| `%tmp1` | `%r11` | 汎用スクラッチ (Scratch) | Caller | 一時演算レジスタ |
| `%tmp2` | `%rbx` | Callee-saved レジスタ | Callee | 継続退避・コンパイラ内部用途 |
| `%tmp3` | `%r15` | Callee-saved 汎用レジスタ | Callee | 長寿命ローカル・レジスタ割り付け |
| `%hp`   | `%r12` | **ヒープバンプポインタ (Heap Allocation Ptr)** | **Reserved** | 常時 From-Space の先端アドレスを保持 |
| `%env`  | `%r13` | 多値カウンタ / 環境 (Callee-saved) | Callee | R7RS values 返却値数の保持 |
| `%hlim` | `%r14` | ヒープ上限ポインタ / Callee-saved | Callee | NURSERY/From-Space 上限 |
| `%sp`   | `%rsp` | スタックポインタ (Stack Pointer) | - | 16 バイトアライメント維持 |
| `%fp`   | `%rbp` | ベースフレームポインタ (Frame Pointer) | Callee | スタックフレームチェーン |
| `%f0`..`%f15` | `%xmm0`..`%xmm15` | IEEE-754 浮動小数点・SIMD レジスタ | SysV ABI | `%f0`〜`%f7` 引数/戻り値、`%f8`〜`%f15` 一時 |

### 2.2 末尾呼出最適化 (Tail-Call Optimization: TCO)
末尾位置にある手続き呼び出しは、スタックフレームを消費する `call` ではなく、引数レジスタを再配置した後の `jmp` 命令へ直接コンパイルされる。
これにより、再帰深度に依存しない $O(1)$ のスタック消費が数学的に保証される。

```asm
;; 末尾再帰の例: (loop (- n 1) (+ acc n))
movq  -8(%rbp), %rax    ; n
subq  $8,       %rax    ; (- n 1)
movq  %rax,     %rdi    ; Arg 1 再設定
movq  -16(%rbp), %rax   ; acc
addq  -8(%rbp), %rax    ; (+ acc n)
movq  %rax,     %rsi    ; Arg 2 再設定
addq  $32,      %rsp    ; 現在フレームの解放
popq  %rbp              ; フレームポインタ復元
jmp   .Lloop_entry      ; 直接ジャンプ (スタック消費なし)
```

---

## 3. AArch64 (ARM64) バックエンド ABI 規約 (AAPCS64 準拠)

`backend/150_backend_aarch64.scm` は、ARM 64-bit Architecture Procedure Call Standard (AAPCS64) をベースに LIR をネイティブアセンブリへマッピングする。

### 3.1 レジスタ割り当て表 (Abstract Role -> AArch64 Register Map, Issue #1017)

`150_backend_aarch64.scm` は x86-64 物理レジスタへの変換を介さず、`L_lir_core` の抽象ロールレジスタを直接 AArch64 レジスタへ写像する。

| AArch64 レジスタ | LIR 抽象ロールレジスタ | 役割 / 規約 | 保存責任 | 備考 |
| :---: | :---: | :--- | :---: | :--- |
| `x0` (`w0`) | `%ret` / `%arg0` (`%ret8`) | **戻り値 (Return Value)** / 第 1 引数 | Caller | 評価結果 / 引数 1 |
| `x1` (`w1`) | `%arg1` | 第 2 引数 (Argument 2) | Caller | 引数 2 |
| `x2` (`w2`) | `%arg2` | 第 3 引数 (Argument 3) / 剰余 | Caller | 引数 3 |
| `x3` (`w3`) | `%arg3` | 第 4 引数 (Argument 4) / シフト量 | Caller | 引数 4 |
| `x4`, `x5` | `%arg4`, `%arg5` | 第 5・第 6 引数 | Caller | 引数 5, 6 |
| `x10`, `x11` | `%tmp0`, `%tmp1` | 汎用スクラッチ / クロージャポインタ | Caller | 静的環境アドレス |
| `x19` | `%hp` / `%tmp2` | **ヒープバンプポインタ** / Callee-saved | **Callee-saved** | 常時 From-Space 先端を保持 |
| `x20`, `x21`, `x22` | `%env`, `%hlim`, `%tmp3` | 環境 / ヒープ上限 / Callee-saved 一時 | Callee-saved | フレーム跨ぎ保持 |
| `x29` | `%fp` | **フレームポインタ (Frame Pointer: FP)** | Callee-saved | スタックフレームチェーン |
| `x30` | - | **リンクレジスタ (Link Register: LR)** | Caller | 呼出元リターンアドレス |
| `sp`  | `%sp` | スタックポインタ (Stack Pointer) | - | 16 バイトアライメント維持 |
| `d0`..`d15` | `%f0`..`%f15` | NEON/VFP 倍精度浮動小数点レジスタ | AAPCS64 | FPU 演算 |

### 3.2 AArch64 における末尾呼び出し最適化 (TCO)
AArch64 における末尾呼び出しは、`bl`（Branch with Link）ではなく `br`（Branch to Register）または直接分岐 `b` を用いて、スタックフレームを解放した後にジャンプする。

---

## 4. ベアメタル・システムコール (`%syscall`)

ベアメタルモード（libc 非依存）において、入出力およびメモリ確保はカーネルシステムコール命令（x86-64: `syscall`, AArch64: `svc #0`）を直接インライン展開して発行する。

| 操作 | 機能 | x86-64 Syscall 番号 | AArch64 Syscall 番号 | 引数レジスタ規約 (x86 / ARM64) |
| :--- | :--- | :---: | :---: | :--- |
| `sys_read` | 標準入力 / fd 読出 | `0` | `63` | `rdi`/`x0` (fd), `rsi`/`x1` (buf), `rdx`/`x2` (count) |
| `sys_write`| 標準出力 / fd 書込 | `1` | `64` | `rdi`/`x0` (fd), `rsi`/`x1` (buf), `rdx`/`x2` (count) |
| `sys_mmap` | ページ単位メモリ確保 | `9` | `222`| addr, len, prot, flags, fd, offset |
| `sys_exit` | プロセス正常・異常終了 | `60` | `93` | `rdi`/`x0` (exit status code) |

---

## 5. Portable C99 バックエンド (Pass 160)

`backend/160_backend_c.scm` は、Canonical LIR の抽象ロールレジスタを直接ターゲット非依存 C99 レジスタ変数（`reg_ret`, `reg_arg0`..`reg_arg5`, `reg_tmp0`..`reg_tmp3`, `reg_hp`, `reg_env`, `reg_hlim`, `reg_fp`, `reg_sp`, `reg_f0`..`reg_f15`）へ写像し、完全な ANSI C99 規格準拠のコードへ変換する：

1. **Tagged Pointer の C 表現**:
   - `intptr_t` 型（64-bit 整数）を基本型 `ulisp_val` として定義。
2. **スタックマップ & GC 連携**:
   - C レベルでのスタックポインタ退避バッファと、`sigsetjmp` / `siglongjmp` またはトランポリン関数を用いた継続ディスパッチ。
3. **プラットフォーム独立性**:
   - macOS (Apple Silicon ARM64 / Intel x86-64)、FreeBSD、Linux、Windows など、Clang または GCC が動作するあらゆる環境で単一バイナリを生成可能。

