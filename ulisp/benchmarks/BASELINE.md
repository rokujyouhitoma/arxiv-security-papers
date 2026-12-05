# ULisp Canonical Performance Baseline Report (BASELINE.md)

- **Measurement Timestamp**: `2026-10-30T00:38:57.583650+00:00`
- **Execution Architecture**: `x86-64 Native (Freestanding / libc-free)` vs `ULisp C Backend (-O2)` vs `Pure C Baseline (-O2)`
- **System Platform**: `Linux x86_64 (6.18.54.1-microsoft-standard-WSL2)`
- **CPU Architecture**: `11th Gen Intel(R) Core(TM) i7-1165G7 @ 2.80GHz` (4 Cores)
- **Total Physical Memory**: `12251728 kB`
- **C Toolchain**: `GCC 13` (`-O2 -Wall -Wextra`)
- **Statistical Parameters**: `30 反復試行 (Warmup: 5 回)` による平均値 (Mean) ± 標準偏差 (StdDev) および中央値 (Median)
- **Conforms to**: **DSN-33 (ULisp 統合仕様書)**, **Issue #620**, **Issue #622**, **Issue #623**

---

## 1. 概要と正典ベースラインの位置付け / Executive Summary

本ドキュメントは、ULisp の次世代最適化施策（Issue #618 関数間アンボックス特化、Issue #578 スタック配置最適化、Pass 132/133 SSA/ピープホール）に着手する前に確定された**「公式正典ベースライン数値（Canonical Baseline Metrics）」**である。

ULisp ネイティブコンパイラ（`ulisp/bin/ulisp-boot`）によって生成された Freestanding x86-64 ELF バイナリは、外部 C ライブラリ（glibc/musl）を一切リンクせず、Linux システムコール（`sys_write`, `sys_mmap`, `sys_clock_gettime`, `sys_exit`）を直接発行する完全自己完結型バイナリである。

---

## 2. 実行時間ベンチマーク結果（Execution Latency — Phase 4 完了時点）

| ワークロード | x86-64 Native (ms) | ULisp C -O2 (ms) | Pure C -O2 (ms) | Chez Scheme (ms) | Gauche (ms) | 対 Pure C 比率 (x86/Pure) | 対 Chez 比率 (x86/Chez) |
|---|---|---|---|---|---|:---:|:---:|
| **Fibonacci (fib 30)** | 4.17 ± 0.23 (med: 4.10) | 7.91 ± 0.37 | 1.81 ± 0.20 | 50.82 ± 1.92 | 80.61 ± 3.51 | **2.30x** | **0.08x** |
| **Tail-Recursive Loop (10M)** | 1.75 ± 0.16 (med: 1.68) | 0.50 ± 0.07 | 0.48 ± 0.09 | 61.36 ± 2.31 | 200.96 ± 7.70 | **3.67x** | **0.03x** |
| **Ackermann (ack 3 7)** | 2.92 ± 0.29 (med: 2.81) | 3.70 ± 0.26 | 0.98 ± 0.07 | 49.17 ± 4.82 | 59.64 ± 2.08 | **2.98x** | **0.06x** |
| **Higher-Order Closure (1M)** | 2.99 ± 0.21 (med: 2.99) | 4.89 ± 0.35 | 0.47 ± 0.05 | 52.64 ± 6.09 | 59.41 ± 2.10 | **6.39x** | **0.06x** |
| **List Alloc & Traverse (100k)** | 2.17 ± 0.61 (med: 1.97) | 1.60 ± 0.20 | 1.14 ± 0.15 | 48.02 ± 1.40 | 45.37 ± 1.52 | **1.90x** | **0.05x** |
| **Vector Indexing & Traverse (100k)** | 0.99 ± 0.11 (med: 0.96) | 1.47 ± 0.22 | 0.80 ± 0.10 | 52.45 ± 3.10 | 47.90 ± 5.45 | **1.25x** | **0.02x** |

### 各最適化フェーズ（Phase 1〜4）における性能推移

| ワークロード | Initial (ms) | Phase 1: Direct Call (ms) | Phase 2: SysV Reg ABI (ms) | Phase 3: Interproc Unbox (ms) | Phase 4: Loop Opt & JMP (ms) | 対 Initial 改善率 |
|---|---|---|---|---|---|:---:|
| **Fibonacci (fib 30)** | 17.12 ± 4.63 | 7.39 ± 0.35 | 5.59 ± 0.26 | 4.12 ± 0.15 | **4.17 ± 0.23 (med: 4.10)** | **-75.6% (< 4.3ms DoD 達成)** |
| **Tail-Recursive Loop (10M)** | 3.54 ± 0.24 | 3.41 ± 0.18 | 3.32 ± 0.14 | 3.33 ± 0.20 | **1.75 ± 0.16 (med: 1.68)** | **-50.6% (< 2.0ms DoD 達成)** |
| **Ackermann (ack 3 7)** | 5.89 ± 0.78 | 4.03 ± 0.31 | 4.17 ± 0.64 | 2.95 ± 0.25 | **2.92 ± 0.29 (med: 2.81)** | **-50.4% (< 5.1ms DoD 達成)** |
| **Higher-Order Closure (1M)** | 5.22 ± 2.25 | 4.88 ± 0.42 | 4.33 ± 0.67 | 3.01 ± 0.50 | **2.99 ± 0.21 (med: 2.99)** | **-42.7%** |
| **List Alloc & Traverse (100k)** | 2.74 ± 1.12 | 2.12 ± 0.25 | 1.75 ± 0.21 | 1.45 ± 0.21 | **2.17 ± 0.61 (med: 1.97)** | **-20.8%** |
| **Vector Indexing & Traverse (100k)** | 1.95 ± 0.57 | 1.52 ± 0.19 | 1.17 ± 0.06 | 0.99 ± 0.03 | **0.99 ± 0.11 (med: 0.96)** | **-49.2%** |

---

## 3. バイナリフットプリントと自己完結性（Binary Footprint & Self-Containment）

| ワークロード | x86-64 Native (Bytes) | ULisp C -O2 (Bytes) | Pure C -O2 (Bytes) | libc 依存 | リンカ構成 |
|---|---|---|---|:---:|---|
| **Fibonacci (fib 30)** | 20,160 B | 17,192 B | 16,048 B | **なし (Freestanding)** | `ld -m elf_x86_64 -static` |
| **Tail-Recursive Loop (10M)** | 19,968 B | 17,120 B | 16,016 B | **なし (Freestanding)** | `ld -m elf_x86_64 -static` |
| **Ackermann (ack 3 7)** | 20,096 B | 17,232 B | 16,048 B | **なし (Freestanding)** | `ld -m elf_x86_64 -static` |
| **Higher-Order Closure (1M)** | 20,032 B | 21,920 B | 16,024 B | **なし (Freestanding)** | `ld -m elf_x86_64 -static` |
| **List Alloc & Traverse (100k)** | 20,096 B | 21,880 B | 16,104 B | **なし (Freestanding)** | `ld -m elf_x86_64 -static` |
| **Vector Indexing & Traverse (100k)** | 20,176 B | 22,016 B | 16,104 B | **なし (Freestanding)** | `ld -m elf_x86_64 -static` |

---

## 4. ハードウェア性能カウンタ（Hardware Performance Counters via Linux perf）

| ワークロード | x86-64 IPC | x86-64 Branch Miss % | x86-64 Cache Miss % | ULisp C IPC | Pure C IPC |
|---|---|---|---|---|---|
| **Fibonacci (fib 30)** | 2.68 | 0.03% | 58.55% | 1.90 | 4.06 |
| **Tail-Recursive Loop (10M)** | 3.31 | 0.12% | 30.34% | 0.67 | 0.56 |
| **Ackermann (ack 3 7)** | 1.05 | 14.21% | 58.03% | 1.13 | 1.82 |
| **Higher-Order Closure (1M)** | 3.12 | 0.03% | 64.91% | 2.16 | 0.75 |
| **List Alloc & Traverse (100k)** | 1.46 | 0.11% | 75.14% | 1.22 | 0.94 |
| **Vector Indexing & Traverse (100k)** | 2.95 | 0.12% | 78.57% | 1.78 | 0.98 |

---

## 5. 実行時メモリ割当＆GC統計（Runtime Memory Allocation & GC Profile）

| ワークロード | 累積ヒープ割当量 | 生存コピー量 | GC 停止時間 (ms) | GC 回収回数 | 備考 |
|---|---|---|---|:---:|---|
| **Fibonacci (fib 30)** | 0 bytes | 0 bytes | 0 ms (0% of total) | 0) | バンプポインタ直結割当 |
| **Tail-Recursive Loop (10M)** | 0 bytes | 0 bytes | 0 ms (0% of total) | 0) | バンプポインタ直結割当 |
| **Ackermann (ack 3 7)** | 0 bytes | 0 bytes | 0 ms (0% of total) | 0) | バンプポインタ直結割当 |
| **Higher-Order Closure (1M)** | 24 bytes | 0 bytes | 0 ms (0% of total) | 0) | バンプポインタ直結割当 |
| **List Alloc & Traverse (100k)** | 2400000 bytes | 0 bytes | 0 ms (0% of total) | 0) | バンプポインタ直結割当 |
| **Vector Indexing & Traverse (100k)** | 800064 bytes | 0 bytes | 0 ms (0% of total) | 0) | バンプポインタ直結割当 |

---

## 7. Mermaid 可視化図表（Mermaid Visualizations）

### (1) 対 Pure C 相対実行速度比率（倍率: 1.0x が Pure C と同等）
```mermaid
graph LR
    subgraph "Execution Time Ratio (Lower is Faster, Pure C = 1.0x)"
        fib_30["Fibonacci (fib 30): 2.30x"]
        loop_10m["Tail-Recursive Loop (10M): 3.67x"]
        ack_3_7["Ackermann (ack 3 7): 2.98x"]
        closure_1m["Higher-Order Closure (1M): 6.39x"]
        list_100k["List Alloc & Traverse (100k): 1.90x"]
        vector_100k["Vector Indexing & Traverse (100k): 1.25x"]
    end
```

### (2) x86-64 ネイティブの IPC (Instructions Per Cycle) 特性
```mermaid
graph TD
    subgraph "CPU Pipeline Efficiency (IPC)"
        fib_30_ipc["Fibonacci (fib 30): 2.68 IPC"]
        loop_10m_ipc["Tail-Recursive Loop (10M): 3.31 IPC"]
        ack_3_7_ipc["Ackermann (ack 3 7): 1.05 IPC"]
        closure_1m_ipc["Higher-Order Closure (1M): 3.12 IPC"]
        list_100k_ipc["List Alloc & Traverse (100k): 1.46 IPC"]
        vector_100k_ipc["Vector Indexing & Traverse (100k): 2.95 IPC"]
    end
```

---

## 8. 次期最適化施策における改善目標（Optimization Roadmap）

| Issue ID | 最適化対象 | ボトルネック分析 | 目標性能向上 |
|:---:|---|---|:---:|
| **#618** | S-RTyper（Pass 090）アンボックス特化 | `fib 30`, `loop 10m` におけるタグ付け (`salq $3`, `orq $1`) および型タグ判定の完全撲滅 | **2.0x〜3.0x 高速化** (Pure C と完全同等の 1.0x 到達) |
| **#578** | スタック配置最適化 | `closure 1M` における非エスケープクロージャ・フレームのスタック化 | **1.5x 高速化** / ヒープ割当 0 B |
| **#547** | バックエンド末尾ループ回転・アンローリング | ループジャンプ先のアライメントおよびレジスタシャッフル最小化 | **1.3x 高速化** |

---

## 9. 最新計測更新（2026-11-29 Step 1 & Step 2 完了時点 / `#982`・`#984`・`#985`・`#986`・`#987`）

- **Measurement Timestamp**: `2026-11-29T08:18:16.550745+00:00`
- **Compiler Engine**: `ulisp/bin/ulisp-boot` / `ulisp/bin/ulisp-cc` (`Linux 6.18.58.1-microsoft-standard-WSL2 x86_64`, `i7-1165G7`, `GCC 13.3`)

### (1) Scheme 6 標準ベンチマーク（`30 反復 + 5 Warmup`）

| ワークロード | x86-64 Native (ms) | ULisp C `-O2` (ms) | Pure C `-O2` (ms) | Chez Scheme (ms) | Gauche (ms) | 対 Pure C 比率 | x86 / Pure C バイナリサイズ |
| :--- | ---: | ---: | ---: | ---: | ---: | :---: | :---: |
| **Fibonacci (`fib 30`)** | **1.77 ± 0.12** (med: 1.74) | 2.12 ± 0.09 | 1.99 ± 0.25 | 49.96 ± 1.18 | 83.83 ± 7.97 | **0.89x** | **11,400 B** / 16,048 B (**0.71x**) |
| **Tail-Recursive Loop (10M)** | **0.33 ± 0.04** (med: 0.33) | 0.55 ± 0.05 | 0.49 ± 0.03 | 65.37 ± 2.93 | 204.64 ± 12.32 | **0.68x** | **11,400 B** / 16,016 B (**0.71x**) |
| **Ackermann (`ack 3 7`)** | **0.33 ± 0.05** (med: 0.32) | 0.57 ± 0.09 | 0.98 ± 0.05 | 50.21 ± 0.96 | 61.16 ± 0.83 | **0.34x** | **11,400 B** / 16,048 B (**0.71x**) |
| **Higher-Order Closure (1M)** | 0.58 ± 1.27 (med: 0.34) | 0.60 ± 0.19 | 0.50 ± 0.05 | 50.61 ± 1.49 | 60.47 ± 0.76 | **1.16x** *(med: 0.71x)* | **11,408 B** / 16,024 B (**0.71x**) |
| **List Alloc & Traverse (100k)** | 1.46 ± 0.18 (med: 1.44) | 1.69 ± 0.14 | 1.24 ± 0.19 | 50.21 ± 2.60 | 45.35 ± 0.73 | **1.18x** | **12,456 B** / 16,104 B (**0.77x**) |
| **Vector Indexing & Traverse (100k)** | 1.04 ± 0.20 (med: 0.98) | 2.63 ± 1.60 | 0.82 ± 0.09 | 49.83 ± 2.37 | 45.03 ± 0.82 | **1.27x** | **12,512 B** / 16,104 B (**0.78x**) |

### (2) C99 / Lua 5.4.7 コードサイズ ＆ 実行性能実測（Step 2 完了時点）

- **Lua 5.4.7 33 TU `.o` 合算 (`size -B` `.text`)**: **`233,383 B`**（`readelf -SW` 純粋 `.text = 221,996 B`, `.rodata = 11,387 B`）
  - Phase baseline `398,477 B` 比 **-41.4% (`-165,094 B`)**、GCC `-O2` 33 TU（`245,201 B`）比 **-4.8% (`-11,818 B`)**、従来 `lua_gcc` 基準（`267,873 B`）比 **-12.9%** となり GCC `-O2` を撃破。
- **完全静的リンク ELF (`lua_ulisp`, musl 220 メンバ + Pass 144 Section GC)**: **`392,208 B`**（`667,592 B` 比 **-41.2% / -275,384 B**; 動的リンク版 `lua_gcc = 313,904 B` 比 `1.25x`）。
- **Lua 実行性能 / ビルド速度**: `all.lua` **0.950 s**（1.86x GCC）、`big.lua` **0.235 s**（2.25x GCC）、`ulisp-cc JOBS=4` ビルド **4.79 s**（詳細推移は [ref_benchmarks.md](../docs/ref_benchmarks.md) 及び [lua_547_build_phase_profile.md](../../docs/benchmarks/lua_547_build_phase_profile.md) 参照）。

---

## 10. Step 3 完了時再計測（2026-11-30 / Issues #983・#973・#976）

- **Measurement Timestamp**: `2026-11-30` (`benchmark_c_vs_x86.py --iterations 30 --warmup 5 --include-schemes`, `test_lua_selfhost_e2e.sh`, `profile_lua_build.py`)
- **Compiler Engine**: `ulisp/bin/ulisp-boot` / `ulisp/bin/ulisp-cc` (`Linux 6.18.58.1-microsoft-standard-WSL2 x86_64`, `i7-1165G7`, `GCC 13`)

### (1) Scheme 6 標準ベンチマーク（`30 反復 + 5 Warmup`）

| ワークロード | x86-64 Native (ms) | ULisp C `-O2` (ms) | Pure C `-O2` (ms) | Chez Scheme (ms) | Gauche (ms) | 対 Pure C 比率 | x86 / Pure C バイナリサイズ |
| :--- | ---: | ---: | ---: | ---: | ---: | :---: | :---: |
| **Fibonacci (`fib 30`)** | **1.84 ± 0.22** (med: 1.79) | 2.14 ± 0.16 | 1.89 ± 0.26 | 49.16 ± 1.94 | 77.16 ± 4.29 | **0.97x** | **11,400 B** / 16,048 B (**0.71x**) |
| **Tail-Recursive Loop (10M)** | **0.35 ± 0.05** (med: 0.34) | 0.56 ± 0.09 | 0.53 ± 0.06 | 65.35 ± 5.92 | 194.52 ± 22.09 | **0.65x** | **11,400 B** / 16,016 B (**0.71x**) |
| **Ackermann (`ack 3 7`)** | **0.35 ± 0.05** (med: 0.33) | 0.91 ± 1.02 | 1.00 ± 0.09 | 48.34 ± 2.78 | 75.21 ± 14.95 | **0.34x** | **11,400 B** / 16,048 B (**0.71x**) |
| **Higher-Order Closure (1M)** | **0.38 ± 0.06** (med: 0.37) | 0.54 ± 0.07 | 0.56 ± 0.07 | 50.50 ± 4.37 | 59.18 ± 3.23 | **0.67x** | **11,408 B** / 16,024 B (**0.71x**) |
| **List Alloc & Traverse (100k)** | **1.35 ± 0.17** (med: 1.31) | 1.88 ± 0.31 | 1.33 ± 0.15 | 45.77 ± 1.36 | 44.98 ± 1.96 | **1.02x** | **12,456 B** / 16,104 B (**0.77x**) |
| **Vector Indexing & Traverse (100k)** | **0.93 ± 0.10** (med: 0.91) | 1.36 ± 0.17 | 0.83 ± 0.06 | 45.95 ± 0.79 | 42.34 ± 0.85 | **1.12x** | **12,512 B** / 16,104 B (**0.78x**) |

### (2) C99 / Lua 5.4.7 コードサイズ ＆ 実行性能実測（Step 3 完了時点）

- **Lua 5.4.7 33 TU `.o` 合算 (`size -B` `.text`)**: **`227,934 B`**（純粋 `.text = 216,547 B`, `.rodata = 11,387 B`）
  - Step 2（`233,383 B`）比 **-5,449 B (-2.3%)**、`#928–#981` 基準（`398,477 B`）比 **-42.8% (`-170,543 B`)**、GCC `-O2` 33 `.o`（`245,201 B`）比 **-7.0%**、従来 `lua_gcc`（`267,873 B`）比 **-14.9%**。
- **`%rsp` 命令数 / ストア数（33 TU `.o`）**: **`12,283` 命令 / `4,470` ストア**（`#928–#981`: `21,222` / `6,489` → **`-42.1%` / `-31.1%`**、Step 2: `13,510` / `5,448` → **`-9.1%` / `-18.0%`**）。
- **完全静的リンク ELF (`lua_ulisp`, musl 220 メンバ込)**: **`388,112 B`**（Step 2 `392,208 B` 比 **-4,096 B**、`667,592 B` 比 **-41.9%**）。
- **Lua 実行性能 / ビルド速度**: `all.lua` **0.900 s**（1.96x GCC）、`big.lua` **0.247 s**（2.37x GCC）、`fib_recursion` **0.1407 s**（1.67x）、`vm_arith_loop` **0.1699 s**（1.83x）、`string_pattern_pack` **0.2266 s**（2.15x）、`ulisp-cc JOBS=1` **6.94 s** / `JOBS=4` **5.13 s**（詳細推移は [ref_benchmarks.md](../docs/ref_benchmarks.md) 及び [lua_547_build_phase_profile.md](../../docs/benchmarks/lua_547_build_phase_profile.md) 参照）。


---

## 11. Step 3 最終再計測（2026-12-01 / Issues #983・#973・#976、スタック圧縮・ABI 引数マスク修正後）

- **Measurement Timestamp**: `2026-12-01`（`test_lua_selfhost_e2e.sh`、`profile_lua_build.py --runs 3 --gosh-runs 1`、`benchmark_c_vs_x86.py --iterations 30 --warmup 5 --include-schemes`）
- 本節は §10 以降の追加修正（`lir-color-stack-slots`、C99 呼び出し引数マスクの ABI 修正、Scheme LIR 側の C99 専用最適化の無効化）を反映した実測値です。§10 の値は修正前の履歴として残します。

### (1) C99 / Lua 5.4.7 静的指標（33 TU）

| 指標 | ULisp `-O2` | GCC 13 `-O2 -c`（同 33 TU） | 備考 |
| :--- | ---: | ---: | :--- |
| `size -B` `.text` 合算 | 227,623 B | 235,900 B | ULisp が -3.5% |
| 純粋 `.text` セクション合算 | 216,236 B | 183,482 B | ULisp が +17.9%（GCC の方が小さい） |
| `.rodata` 合算 | 11,387 B | 6,239 B | — |
| `%rsp` 相対命令数 | 11,559 | — | 基線 21,222 から **-45.5%** |
| `%rsp` ストア数 | 3,932 | — | 基線 6,489 から **-39.4%** |
| `lua_ulisp` ELF サイズ | 388,112 B | `lua_gcc` 313,904 B | 1.24x |

- `%rsp` 最多 TU: `lvm.o` 1,336、`lparser.o` 1,059、`lcode.o` 1,053、`lstrlib.o` 1,047、`lapi.o` 715。
- `luaV_execute` のフレームは 1,736 B から 600 B へ縮小（`lvm.c` 単体のドライラン計測。ABI 引数マスク修正後の再計測値は未取得）。
- **目標未達**: `%rsp` 命令の 80% 削減（実測 -45.5%）、および純粋 `.text` での GCC 超えは達成していません。

### (2) Lua 実行性能（`lua_gcc` 対 `lua_ulisp`）

| ワークロード | `lua_gcc` (s) | `lua_ulisp` (s) | 比率 |
| :--- | ---: | ---: | ---: |
| `all.lua` | 0.440 | 0.790 | 1.80x |
| `big.lua` | 0.106 | 0.231 | 2.18x |
| `vm_arith_loop` | 0.1047 | 0.1372 | 1.31x |
| `fib_recursion` | 0.0846 | 0.1268 | 1.50x |
| `table_hash_array` | 0.1364 | 0.1527 | 1.12x |
| `string_pattern_pack` | 0.1062 | 0.2301 | 2.17x |
| `coroutine_gc_churn` | 0.0253 | 0.0863 | 3.41x |

- **実行速度で GCC を上回る目標は未達**（全ワークロードで GCC が速い）。
- 出典は `ulisp/build/lua_perf_comparison.md`（`test_lua_selfhost_e2e.sh` の出力）です。

### (3) Scheme 6 標準ベンチマーク（`benchmark_c_vs_x86.py`、x86-64 Native 対 Pure C `-O2`）

| ワークロード | x86-64 Native (ms) | ULisp C `-O2` (ms) | Pure C `-O2` (ms) | x86 / Pure C |
| :--- | ---: | ---: | ---: | :---: |
| Fibonacci (`fib 30`) | 1.81 | 2.31 | 2.05 | 0.88x |
| Tail-Recursive Loop (10M) | 0.31 | 0.67 | 0.51 | 0.62x |
| Ackermann (`ack 3 7`) | 0.35 | 0.60 | 1.06 | 0.33x |
| Higher-Order Closure (1M) | 0.37 | 0.54 | 0.55 | 0.68x |
| List Alloc & Traverse (100k) | 1.48 | 1.84 | 1.25 | 1.19x |
| Vector Indexing & Traverse (100k) | 0.95 | 1.43 | 0.86 | 1.09x |

- ビルド時間の詳細は [lua_547_build_phase_profile.md](../../docs/benchmarks/lua_547_build_phase_profile.md)（`profile_lua_build.py` が自動生成）を参照してください。

---

## 12. Issues #988・#989 完了後再計測（2026-12-01 / 明示的 ABI 引数マスク ＆ Scheme WB 契約恒久化）

- **Measurement Timestamp**: `2026-12-01T12:13:35Z`（`ULISP_CC_BIN=ulisp/bin/ulisp-cc bash ulisp/tests/test_compile_lua.sh`、`test_lua_selfhost_e2e.sh`、`test_c99_bounds_sanitizer.sh`、`test_ulisp_cc_native`、`profile_lua_build.py --runs 3 --gosh-runs 1`）
- 本節は Issue `#988`（5 オペランド `abi_info` 明示化と `def-since-reset` 撤廃）および Issue `#989`（`nanopass_meta.scm` での `%store`/`%atomic-cas!`/`%managed-write-barrier` clobber 契約恒久化）実装後の実測値です。§11 の値は `#988/#989` 導入前（`add0f188d`）の履歴として残します。

### (1) C99 / Lua 5.4.7 静的指標（33 TU `.o` & 静的 ELF）

| 指標 | `#988/#989` 後 ULisp `-O2` | `#988/#989` 前（§11） | GCC 13 `-O2 -c`（同 33 TU） | 備考 |
| :--- | ---: | ---: | ---: | :--- |
| `size -B` `.text` 合算 | **224,729 B** | 227,623 B | 235,900 B | ULisp が **-4.7% (-11,171 B)**、前比 `-2,894 B` |
| 純粋 `.text` セクション合算 (`readelf -SW`) | **213,342 B** (`208.3 KB`) | 216,236 B | 183,482 B | ULisp が +16.3%（[Issue #991](../../docs/issues/closed/991-beat-gcc-pure-text-code-size-on-lua-33-tu.md) で達成） |
| `.rodata` 合算 (`readelf -SW`) | **11,387 B** | 11,387 B | 6,239 B | `.data = 4,952 B`, `.bss = 16 B` |
| 総機械語命令数 (`objdump -d`) | **55,501** | 56,408 *(§10)* | 50,180 | `sub/add rsp = 1,922`, `movsxd = 3,725`, `nop = 0` |
| `%rsp` 参照命令数（`objdump -d` `%rsp` 全出現） | **11,406** | 11,559 | — | 基線 `21,222` から **-46.3%**、`lvm.o` `1,336 → 1,196` |
| ├ `(%rsp` メモリ参照命令 / `mov` ストア | **9,471** / **4,286** | — / 3,932 | — | Issue [#990](../../docs/issues/closed/990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md) で 80% 削減達成 |
| `luaV_execute` スタックフレーム / `(%rsp` 参照 | **600 B** / **758** | 600 B *(未再計測)* | — | 修正後も `sub $0x258,%rsp` を維持検証 |
| `lua_ulisp` 静的 ELF サイズ（`musl` 込） | **384,016 B** | 388,112 B | `lua_gcc` 313,904 B *(動的)* | 前比 **-4,096 B**、対 `lua_gcc` **1.22x** |

- **`%rsp` 参照上位 TU (`objdump -d` `%rsp` 出現数)**: `lvm.o` `1,196`（`(%rsp` `1,136`）、`lparser.o` `1,058`（`888`）、`lcode.o` `1,053`（`874`）、`lstrlib.o` `1,043`（`907`）、`lapi.o` `714`（`571`）、`lauxlib.o` `651`（`518`）。

### (2) Lua 実行性能 ＆ ビルド性能（`ulisp/build/lua_perf_comparison.md` / `lua_547_build_phase_profile.md`）

| ワークロード | `lua_gcc` (s) | `lua_ulisp` (s) | 比率 (`ULisp / GCC`) | チェックサム / 補足 |
| :--- | ---: | ---: | :---: | :--- |
| **Official `all.lua` (`_U=true`, 26 モジュール)** | 0.590 s | 0.910 s | **1.54x** | PASS (`final OK !!!`)；5回中央値: `0.546 s` vs `1.051 s` |
| **Heavy `big.lua` (非 soft)** | 0.133 s | 0.319 s | **2.40x** | PASS；5回中央値: `0.1141 s` vs `0.3678 s` |
| **`vm_arith_loop`** | 0.1094 s | 0.1640 s | **1.50x** | Exact Match (`37491572188592:625001.50`) |
| **`fib_recursion`** | 0.0907 s | 0.1510 s | **1.66x** | Exact Match (`1346269`) |
| **`table_hash_array`** | 0.0918 s | 0.1687 s | **1.84x** | Exact Match (`67500300000`) |
| **`string_pattern_pack`** | 0.1362 s | 0.2561 s | **1.88x** | Exact Match (`16250125000`) |
| **`coroutine_gc_churn`** | 0.0400 s | 0.1000 s | **2.50x** | Exact Match (`40000600000`) |

- **Lua 5.4.7 33 TU ビルド時間（`profile_lua_build.py --runs 3 --gosh-runs 1`）**: `ulisp-cc JOBS=1` 中央値 **`9,322.81 ms`**、`ulisp-cc JOBS=4` **`4,925.69 ms`** vs `gosh JOBS=4` **`61,590.85 ms`**（**12.50x 高速化**、`PROFILE_PHASES=0/1` 34/34 SHA-256 一致）。
- ビルド内訳の詳細は [lua_547_build_phase_profile.md](../../docs/benchmarks/lua_547_build_phase_profile.md)、完了・残課題は Closed Issue [#990](../../docs/issues/closed/990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md) / [#991](../../docs/issues/closed/991-beat-gcc-pure-text-code-size-on-lua-33-tu.md) / [#992](../../docs/issues/closed/992-beat-gcc-execution-speed-on-lua-547-workloads.md) / [#998](../../docs/issues/closed/998-reduce-ulisp-compiler-bootstrap-memory-footprint.md) および Open Issue [#1005](../../docs/issues/1005-beat-gcc-o2-across-all-lua-547-workloads.md) を参照。

---

## 13. Issue #990 完了後再計測（2026-12-02 / Global SSA Interval Coloring・XMM 昇格・Typed/Narrowing Forwarding・push/pop）

- **Measurement Timestamp**: `2026-12-02T00:05Z` (`REBUILD_MUSL=1 ULISP_CC_BIN=ulisp/bin/ulisp-cc make -C ulisp compile_musl compile_lua test_lua_e2e`)
- 本節は [Issue #990](../../docs/issues/closed/990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md) 完了後の実測値です（§12 の `#988/#989` 完了時比較基準と併せて保存）。

### (1) C99 / Lua 5.4.7 静的指標（33 TU `.o` & 静的 ELF）

| 指標 | `#990` 後 ULisp `-O2` | `#990` 前（§12） | GCC 13 `-O2 -c`（同 33 TU） | 備考 |
| :--- | ---: | ---: | ---: | :--- |
| `size -B` `.text` 合算 | **201,597 B** | 224,729 B | 235,900 B | GCC 比 **-14.5% (`-34,303 B`)**、前比 `-23,132 B` |
| 純粋 `.text` セクション合算 (`readelf -SW`) | **190,210 B** (`185.8 KB`) | 213,342 B | 183,482 B | GCC 比 +3.7%（前比 **-23,132 B / -10.8%**） |
| `.rodata` 合算 (`readelf -SW`) | **11,387 B** | 11,387 B | 6,239 B | `.data = 4,952 B`, `.bss = 16 B` |
| 総機械語命令数 (`objdump -d`) | **55,439** | 55,501 | 50,180 | `sub/add rsp = 576`（前比 `-1,346`） |
| **`%rsp` 参照命令数（`objdump -d` `%rsp` 全出現）** | **3,849** | 11,406 | — | 基線 `21,222` から **-81.9% (`-17,373`, 目標 `<= 4,244` 達成)** |
| ├ 内訳（`mem / arith`） | **3,162 / 687** | 9,471 / 1,935 | — | `load=1,382`, `store=1,048`, `lea=475`, `xmm=257` |
| `luaV_execute` スタックフレーム / `%rsp` 参照 | **600 B** / **699** | 600 B / 758 | — | `sub $0x258,%rsp`、関数内 6 callee-saved 活用 |
| `lua_ulisp` 静的 ELF サイズ（`musl` 込） | **347,152 B** | 384,016 B | `lua_gcc` 313,904 B *(動的)* | 前比 **-36,864 B**、対 `lua_gcc` **1.11x** |

- **`%rsp` 参照上位 TU (`objdump -d` `%rsp` 出現数)**: `lvm.o` `885`（`(%rsp` `851`）、`lstrlib.o` `477`（`420`）、`lcode.o` `429`（`341`）、`lparser.o` `295`（`207`）、`lapi.o` `177`（`139`）、`lauxlib.o` `173`（`127`）。

### (2) Lua 実行性能（`ulisp/build/lua_perf_comparison.md`）

| ワークロード | `lua_gcc` (s) | `lua_ulisp` (s) | 比率 (`ULisp / GCC`) | チェックサム / 補足 |
| :--- | ---: | ---: | :---: | :--- |
| **Official `all.lua` (`_U=true`, 26 モジュール)** | 0.460 s | 0.780 s | **1.70x** | PASS (`final OK !!!` / 171 checkpoints)；`cstack.lua` **1.41x**, `sort.lua` **1.49x**, `locals.lua` **1.63x** |
| **Heavy `big.lua` (非 soft)** | 0.104 s | 0.228 s | **2.20x** | PASS |
| **`vm_arith_loop`** | 0.0881 s | 0.1381 s | **1.57x** | Exact Match (`37491572188592:625001.50`) |
| **`fib_recursion`** | 0.0775 s | 0.1633 s | **2.11x** | Exact Match (`1346269`) |
| **`table_hash_array`** | 0.0802 s | 0.1428 s | **1.78x** | Exact Match (`67500300000`) |
| **`string_pattern_pack`** | 0.1022 s | 0.2118 s | **2.07x** | Exact Match (`16250125000`) |
| **`coroutine_gc_churn`** | 0.0278 s | 0.0875 s | **3.15x** | Exact Match (`40000600000`) |

---

## 14. Issue #991 完了後再計測（2026-12-02 / Lua 33 TU 純粋 `.text` GCC `-O2` 撃破・命令圧縮）

- **Measurement Timestamp**: `2026-12-02T04:11:54Z` (`make -C ulisp bootstrap ulisp-cc && REBUILD_MUSL=1 ULISP_CC_BIN=ulisp/bin/ulisp-cc make -C ulisp compile_musl compile_lua test_lua_e2e`)
- 本節は [Issue #991](../../docs/issues/closed/991-beat-gcc-pure-text-code-size-on-lua-33-tu.md)（`disp8` ホットスロット優先配置、callee-saved 符号拡張保持、同型 `< 64`-bit キャスト省略、`%rbp` 優先彩色、アキュムレータ imm32 短縮符号化、`140c` 重なり幅対応＆リーフ `push`/`pop`、`jcc` 反転、`mov -1 -> or -1`、`add/sub +-1 -> inc/dec`、`movsxd`/`movzx`/`setcc` 融合、内部ラベル整理 ＆ フレームレス TCO）完了後の最終実測値です。

### (1) C99 / Lua 5.4.7 静的指標（33 TU `.o` & 静的 ELF）

| 指標 | `#991` 後 ULisp `-O2` | `#990` 完了時（§13） | GCC 13 `-O2 -c`（同 33 TU） | 備考 |
| :--- | ---: | ---: | ---: | :--- |
| **`readelf -SW` 純粋 `.text` 合算** | **183,288 B** (`179.0 KB`) | 190,210 B | 183,482 B *(直接比較 183,322 B)* | **GCC 比 `-194 B` / `-34 B`（目標 `< 183,482 B` 撃破）**、前比 **`-6,922 B (-3.64%)`** |
| `size -B` `.text` 合算 | **194,675 B** | 201,597 B | 235,900 B | GCC 比 **-17.5% (`-41,225 B`)**、前比 `-6,922 B` |
| `.rodata` / `.data` / `.bss` (`readelf -SW`) | **11,387 B** / **4,952 B** / **16 B** | 11,387 B / 4,952 B / 16 B | 6,239 B (`.rodata`) | セクションデータ肥大化ゼロ |
| 総機械語命令数 (`objdump -d`) | **54,161** | 55,439 | 50,180 | 前比 **`-1,278` 命令**、`movsxd` **`3,751 → 2,881 (-870)`** |
| `%rsp` 参照命令数（`objdump -d` `%rsp` 全出現） | **3,474** | 3,849 | — | 基線 `21,222` から **-83.6%**、`[rsp` メモリ参照 **`2,786`** |
| `luaV_execute` スタックフレーム | **600 B** | 600 B | — | `sub $0x258,%rsp` + 6 callee-saved `push` (`rbx/r12/rbp/r13/r14/r15`) |
| `lua_ulisp` 静的 ELF サイズ（`musl` 込） | **338,960 B** | 347,152 B | `lua_gcc` 313,904 B *(動的)* | 前比 **`-8,192 B`**、対 `lua_gcc` **`1.08x`** |

### (2) Lua 実行性能（`ulisp/build/lua_perf_comparison.md`）

| ワークロード | `lua_gcc` (s) | `lua_ulisp` (s) | 比率 (`ULisp / GCC`) | チェックサム / 補足 |
| :--- | ---: | ---: | :---: | :--- |
| **Official `all.lua` (`_U=true`, 26 モジュール)** | 0.870 s | 1.250 s | **1.44x** | PASS (`final OK !!!` / 171 checkpoints)；`sort.lua` **0.87x**, `errors.lua` **0.84x**, `cstack.lua` **1.39x**, `db.lua` **1.42x** |
| **Heavy `big.lua` (非 soft)** | 0.200 s | 0.495 s | **2.48x** | PASS |
| **`vm_arith_loop`** | 0.1227 s | 0.2606 s | **2.12x** | Exact Match (`37491572188592:625001.50`) |
| **`fib_recursion`** | 0.1317 s | 0.2530 s | **1.92x** | Exact Match (`1346269`) |
| **`table_hash_array`** | 0.1169 s | 0.3083 s | **2.64x** | Exact Match (`67500300000`) |
| **`string_pattern_pack`** | 0.1531 s | 0.2673 s | **1.75x** | Exact Match (`16250125000`) |
| **`coroutine_gc_churn`** | 0.0444 s | 0.1371 s | **3.09x** | Exact Match (`40000600000`) |

- 実行速度での GCC `-O2` 撃破マイルストーン（安定版）は [Issue #992 (Closed)](../../docs/issues/closed/992-beat-gcc-execution-speed-on-lua-547-workloads.md)、全 7 ワークロード GCC `-O2` 全面撃破は Open Issue [#1005](../../docs/issues/1005-beat-gcc-o2-across-all-lua-547-workloads.md)、コンパイラ本体メモリ削減は [Issue #998 (Closed)](../../docs/issues/closed/998-reduce-ulisp-compiler-bootstrap-memory-footprint.md) を参照。

---

## 15. Issue #998 完了後再計測（2026-12-02 / セルフホストコンパイラ省メモリ化 ＆ GC 物理回収）

- **Measurement Timestamp**: `2026-12-02T07:50:38Z`（`stage2-modular --time-passes`、`ULISP_CC_BIN=ulisp/bin/ulisp-cc bash tests/test_compile_lua.sh`、クリーン `-j4` `make -C ulisp bootstrap_modular`、`test_ulisp_cc_native`、`make -C ulisp test`）
- 本節は [Issue #998](../../docs/issues/closed/998-reduce-ulisp-compiler-bootstrap-memory-footprint.md)（`133e/f` ビットセット生存解析・`pm-run-lir-core/frontend-dirty-fixpoint` シンボルセンチネル有効化・`050_cp0`/`060_lvn`/`080_annotator`/`100_contify` Copy-on-Change ＆ハッシュ化・x86-64 GC ランタイム 14 GPR 退避＋Remset 4096 超過フォールバック＋Major GC＋`sys_madvise(MADV_DONTNEED)`・`gc-reclaim-if-over! 128` 段階回収）完了後の最終実測値です。

### (1) セルフホストコンパイラ 単体モジュール別 MaxRSS / Heap / Wall 比較

| モジュール (`ulisp/build/*_in.scm`) | 変更前 MaxRSS (`ulisp-boot`) | 変更後 MaxRSS (`stage2-modular`) | 削減率 | 変更前 Heap | 変更後 Heap | 変更前 Wall | 変更後 Wall |
| :--- | ---: | ---: | :---: | ---: | ---: | ---: | ---: |
| `backend_passes` | 6,883 MB | **827.0 MB** (`846,864 KB`) | **-87.7%** | 6,848 MB | **3,186 MB** (`3,185,630 KB`) | 25.20 s | **11.42 s** (-54.7%) |
| `frontend_passes` | 6,074 MB | **805.7 MB** (`825,008 KB`) | **-86.4%** | 6,053 MB | **2,980 MB** (`2,980,332 KB`) | 30.81 s | **11.53 s** (-62.6%) |
| `lir_passes` | 4,867 MB | **801.8 MB** (`821,040 KB`) | **-83.1%** | 4,838 MB | **2,516 MB** (`2,515,566 KB`) | 17.35 s | **7.51 s** (-56.7%) |
| `compiler_base` | 4,715 MB | **1,005.9 MB** (`1,030,096 KB`) | **-78.2%** | 4,678 MB | **3,314 MB** (`3,313,585 KB`) | 17.16 s | **10.14 s** (-40.9%) |

### (2) `bin/ulisp-cc`（Lua 5.4.7 33 TU）＆ 並列 3-Stage ブートストラップ実測

| ワークロード | 変更前 | 変更後 | 削減・改善 | 検証結果 |
| :--- | ---: | ---: | :---: | :--- |
| **クリーン `-j4` 3-Stage モジュラーブートストラップ** (`bootstrap_modular`) | 4 並列不可 (`MEM_PER_JOB=7000 MB`, 12 GB 環境 `-j1`) | **Wall = 67.34 s** / 単体ピーク **1,007.3 MB** (`1,031,520 KB`, **`-j4` 並列**) | **約 7× 省メモリ + 4 並列安全完走** | Stage 2 == Stage 3 全 5 モジュール完全一致 |
| **`bin/ulisp-cc` Lua 5.4.7 33 TU コンパイル** (`test_compile_lua.sh`) | 1,757 MB (`ULISP_CC_MEM_PER_JOB=3000 MB`) | **839.4 MB** (`859,512 KB`, `Wall = 10.68 s`, `MEM_PER_JOB=1200 MB`) | **-52.3%** (`< 1.0 GB` 達成) | 33/33 `.o` & ELF `100% SHA-256` 一致・11/11 smoke・`test_lua_e2e` 171/171 PASS |
| **`test_ulisp_cc_native` ベンチマーク** (`FUZZ=500` / Lua 33 TU) | — | **4.619 s** (対 `gosh` 24.04×) / **4.549 s** (対 `gosh` 13.22×) | **13.22×–24.04× 高速** | `ALL Issue #932 Native AOT Driver Checks PASSED` |

---

## 16. Issue #992 完了後再計測（2026-12-05 / 安定版リリース・Phase 79 7回逐次中央値 ＆ E2E 検証）

- **Measurement Timestamp**: `2026-12-05`
- 本節は Closed Issue [#992](../../docs/issues/closed/992-beat-gcc-execution-speed-on-lua-547-workloads.md)（Intra-TU 静的インライン展開拡大・Call-spanning 安全区間彩色・純 Scheme [c99_fast_rt.scm](../runtime/c99_fast_rt.scm) 0-push リーフアロケータ化、`call` 前 `rax` 死滅解析・TCO 無フレーム化・`shl+add -> lea` 融合・LIR/x86 Peephole ＆ 安定化修正）完了後の正典実測値です。

### (1) Phase 79 Lua 5.4.7 実行速度ベンチマーク（1-Warmup + 7-Run 逐次中央値, `os.clock()` / Wall）

| ワークロード | `lua_gcc` (GCC 13.3 `-O2`) | `lua_ulisp` (ULisp `-O2`) | 比率 (`ULisp / GCC`) | 差分 (`ULisp - GCC`) | パリティ・判定 |
| :--- | ---: | ---: | :---: | ---: | :--- |
| **`string_pattern_pack`** | 0.088294 s | **0.083733 s** | **0.948x** | -4.56 ms | Exact Match (`16250125000`) — **BEATS GCC `-O2`** |
| **`table_hash_array`** | 0.069952 s | **0.069480 s** | **0.993x** | -0.47 ms | Exact Match (`67500300000`) — **BEATS GCC `-O2`** |
| **Official `all.lua` (`_U=true`, 26 モジュール)** | 0.444857 s | **0.451981 s** | **1.016x** | +7.12 ms | PASS (`final OK !!!` / 171/171 checkpoint 一致) |
| **`vm_arith_loop`** | 0.065472 s | **0.067481 s** | **1.031x** | +2.01 ms | Exact Match (`37491572188592:625001.50`) |
| **Heavy `big.lua` (`_soft=false`)** | 0.092353 s | **0.097113 s** | **1.052x** | +4.76 ms | PASS (`OK`) |
| **`fib_recursion`** | 0.067843 s | **0.073637 s** | **1.085x** | +5.79 ms | Exact Match (`1346269`) |
| **`coroutine_gc_churn`** | 0.021356 s | **0.024623 s** | **1.153x** | +3.27 ms | Exact Match (`40000600000`) |

### (2) `test_lua_selfhost_e2e.sh` 全スイート・モジュール内訳実測（`2026-12-05`）

| スイート / ワークロード | `lua_gcc` (GCC 13.3 `-O2`) | `lua_ulisp` (ULisp `-O2`) | 比率 (`ULisp / GCC`) | パリティ・判定 |
| :--- | ---: | ---: | :---: | :--- |
| **`table_hash_array`** | 0.0905 s | **0.0736 s** | **0.81x** | Exact Match (`67500300000`) — **BEATS GCC `-O2`** |
| **`string_pattern_pack`** | 0.0995 s | **0.0954 s** | **0.96x** | Exact Match (`16250125000`) — **BEATS GCC `-O2`** |
| **`vm_arith_loop`** | 0.0938 s | **0.0939 s** | **1.00x** | Exact Match (`37491572188592:625001.50`) |
| **`fib_recursion`** | 0.0867 s | **0.0888 s** | **1.02x** | Exact Match (`1346269`) |
| **`coroutine_gc_churn`** | 0.0263 s | **0.0288 s** | **1.10x** | Exact Match (`40000600000`) |
| **Heavy `big.lua` (`_soft=false`)** | 0.104 s | **0.106 s** | **1.02x** | PASS (`OK`) |
| **Official `all.lua` (`_U=true`, 26 モジュール)** | 0.460 s | **0.500 s** | **1.09x** | PASS (`final OK !!!` / 171/171 checkpoint 一致) |
| `all.lua`: `sort.lua` | 0.0159 s | **0.0139 s** | **0.87x** | PASS — **BEATS GCC `-O2`** |
| `all.lua`: `math.lua` | 0.0231 s | **0.0209 s** | **0.90x** | PASS — **BEATS GCC `-O2`** |
| `all.lua`: `locals.lua` | 0.0977 s | **0.0911 s** | **0.93x** | PASS — **BEATS GCC `-O2`** |
| `all.lua`: `constructs.lua` | 0.0284 s | **0.0285 s** | **1.00x** | PASS |
| `all.lua`: `errors.lua` | 0.0046 s | **0.0055 s** | **1.20x** | PASS |
| `all.lua`: `calls.lua` | 0.0698 s | **0.0851 s** | **1.22x** | PASS |
| `all.lua`: `db.lua` | 0.0229 s | **0.0287 s** | **1.26x** | PASS |
| `all.lua`: `nextvar.lua` | 0.0142 s | **0.0179 s** | **1.27x** | PASS |
| `all.lua`: `cstack.lua` | 0.0656 s | **0.0910 s** | **1.39x** | PASS |

### (3) バイナリ・33 TU `.o` 静的指標・計算 5 種ベンチ（`2026-12-06` 再計測含む）

| 検証項目 / 指標 | 測定値 / 結果 | 備考 |
| :--- | :--- | :--- |
| **`lua_ulisp` 静的 ELF サイズ** | **`393,768 B`** (`1.25x` vs `lua_gcc` `313,904 B`) | `musl-1.2.5` + `c99_fast_rt.o` 完全静的リンク |
| **Lua 33 TU `.o` (`size -B` `.text` / 純 `.text` / `.rodata`)** | **`253,638 B`** / **`243,030 B`** / **`10,608 B`** | `.data = 29,560 B` (Jump Table/定数含), `.bss = 16 B` |
| **33 TU 総機械語命令数 / `sub+add rsp` / `movsxd`** | **`78,090`** / **`558` (0.63x GCC)** / **`3,616`** | `%rsp` 出現 `3,487` (`(%rsp` `2,828`, store `1,068`), `nop` `9,992` (O2整列) |
| **上位 TU `%rsp` (`lvm` / `lcode` / `lparser` / `lapi`)** | **`659`** (`622`) / **`300`** / **`361`** / **`163`** | `lvm.o` `luaV_execute` **`6,518i`** (`12-05` 初期時点 `4,573i`) |
| **自前ビルド `musl libc.a` / `c99_fast_rt.scm`** | **`603,016 B`** / **全 3 エントリ 0-push** | `malloc 149i 0p`, `realloc 58i 0p`, `free 43i 0p` (`.c` 0 件) |
| **計算 5 種ベンチ 3回中央値 (`fib 35` / `mandel` / `sum 50M` / `hash 200k` / `closures 5M`)** | **`1.05x` (`0.5513 s`) / `1.04x` (`0.5707 s`) / `1.01x` (`0.2830 s`) / `1.09x` (`0.2078 s`) / `0.88x` (`0.4062 s`, GCC 勝利)** | 全 5 種目チェックサム GCC 13.3 `-O2` と完全一致 |
| **`test_c99_e2e` / `test_c99_pch_opt`** | **14/14 PASS** / **28/28 + E2E 18/18 PASS** | 安定版ゲート全 PASS |
| **`test_aot` / `make py_compile`** | **Stage 2 == Stage 3 ELF 一致 (`d18455f2...`)** / **0 エラー** | 3-Stage ブートストラップ・Python 構文全 PASS |
| **`test_compile_lua.sh` / 残課題** | **11/11 smoke PASS** | 全面 `< 1.000x` 残 5 種目は [#1005](../../docs/issues/1005-beat-gcc-o2-across-all-lua-547-workloads.md) へ引継 |

---

## 17. Issue #999 完了後再計測（2026-12-06 / インメモリ直結パイプライン・`--emit-obj`・`--batch`）

- **Measurement Timestamp**: `2026-12-06`
- 本節は [Issue #999](../../docs/issues/closed/999-implement-in-memory-compiler-pipeline-and-batch-test-runner.md)（`%ir-lbl`/`%ir-align`/`%ir-sec`/`%ir-inst` 構造化 x86 IR 経路 `compile-x86-64-ir`・`assemble-x86-relocatable-ir`、`build-x86-64-elf-obj`、`link-elf64-relocatable-bytevectors`、ドライバ `--emit-obj` / `--batch` 常駐ワーカー ＆ CWE-22/78/400 防御、`BOOTSTRAP_IN_MEMORY=1`）完了後の実測値です。

### (1) ビルド・パイプライン ＆ 検証結果一覧

| 測定対象 / ゲート | 従来経路 (`.s` / 都度起動) | インメモリ / `--batch` 新経路 | 効果・保証 |
| :--- | ---: | ---: | :--- |
| **`test_in_memory_pipeline.scm` (6/6 ユニット)** | テキスト `.s` 経由 + ディスク `.o` 読込 | **`build-x86-64-elf-obj` / `link-elf64-relocatable-bytevectors`** | レガシー `.s` → `--as`・ディスクリンクと **100% ビット一致 (6/6 PASS)** |
| **`test_in_memory_pipeline.sh` CLI & セキュリティ** | `.s` + `--as` / 個別実行 | **`--emit-obj` バイト一致・`--batch` 3+2ジョブ分離・CWE-22/78 4種拒否** | クロスジョブ状態リーク 0 件・安全パス検証全 PASS |
| **単体モジュール `--emit-obj --nostdlib` (`compiler_driver_in.scm`)** | `0.490 s` (`.s` + `--as --64`, 2プロセス) | **`0.416 s`** (1プロセス, 中間 `.s` 0 件) | **`1.18x` 高速化 (`-15.1%`)** ＆ `.o` `cmp -s` 100% 一致 |
| **20 ジョブ `compile-link` 常駐比較** | `2.908 s` (40プロセス起動 + 20 `.o` 書出) | **`2.757 s`** (1プロセス起動, 中間 `.s`/`.o` **0 件**) | **起動回数 40→1**・出力 `(40, 59)` 完全一致 |
| **`BOOTSTRAP_IN_MEMORY=1 bootstrap_verify_modular`** | `.s` 12 ファイル経由 (`--as` 実行) | **`--emit-obj --nostdlib` ELF `.o` 直出力** (`.s` **0 件**) | **Stage 2 == Stage 3 全 6 `.o` ＆ 最終 ELF (`d18455f2...`) 100% ビット一致 PASS** |

---

## 18. Issue #1000 完了後再計測（2026-12-06 / `133_lir_peephole.scm` 5分割・4 並列 LIR モジュール化・`fuse-window-rules` 律速解消）

- **Measurement Timestamp**: `2026-12-06`
- 本節は [Issue #1000](../../docs/issues/closed/1000-split-133-lir-peephole-for-parallel-bootstrap-speedup.md)（`133_lir_peephole.scm` を `133a_lir_window_dse.scm`・`133b_lir_liveness_forward.scm`・`133c_lir_regalloc.scm`・`133d_lir_c99_opt.scm`・`133_lir_peephole.scm` へ責務別 5 分割、`lir_passes` を `lir_passes`/`lir_ssa_passes`/`lir_peep_passes`/`lir_c99_opt_passes` へ 4 並列モジュール化、および `rule-lir-f64-store-load-forward` 12 節の指数展開を 3×4 節ルール + `lir-peephole-window-pass-1..4/2b/2c/2d` へ分解）完了後の実測値です。

### (1) 並列ブートストラップ ＆ フル回帰テスト所要時間比較

| 計測対象 | 分割前 (`#999` 時点) | 分割＋展開律速解消後 (`#1000`) | 高速化率 | 検証結果・ビット一致 |
| :--- | ---: | ---: | :---: | :--- |
| **`lir_c99_opt_passes` 単体コンパイル** | ~1,080 s (`~18m`, 12節一括展開) | **2.81 s** (`3.0 MB` `.s` 出力) | **約 384×** | `lint_sexpr`・単体パス完全バランス |
| **`BOOTSTRAP_IN_MEMORY=1 bootstrap_verify_modular` (`-j4`)** | 31m52s (`1,912 s`) / 34m21s (`2,061 s`) | **81.39 s** (`1m21s`, user `181.74 s`) | **23.5×** | Stage 2 == Stage 3 全 9 `.o` (`ulisp_stdlib.o` + 8 モジュール) ＆ ELF `2bb79287...` 一致 |
| **`make -C ulisp BOOTSTRAP_JFLAG=-j4 test_aot` (全テスト + clean `.s`/`.o` Bootstrap)** | 34m07s (`2,047 s`) | **5m33s** (`333.22 s`) | **6.14×** | Phase 1〜7 + 8 モジュール `.s`/`.o`/ELF (`2bb79287...`) 完全一致 PASS |
| **`make -C ulisp test_c99_e2e test_c99_pch_opt`** | 6m51s (PCH `30.86s` / `31.70s`) | **45 s** (PCH `4.34s` / `3.43s`) | **9.1×** | `test_c99_e2e` 47/47、`test_c99_pch_opt` 28/28 + E2E 18/18 PASS |
| **`bin/ulisp-cc` Lua 33 TU + E2E (`test_compile_lua.sh` / `test_lua_selfhost_e2e.sh`)** | `lua_ulisp` `393,768 B` | **`393,768 B` (完全一致)** / `all.lua 0.490s (0.89x)` | **劣化ゼロ** | 11/11 smoke・171 checkpoints 一致・`vm_arith 0.87x` / `string 0.85x` / `table 0.95x` |
