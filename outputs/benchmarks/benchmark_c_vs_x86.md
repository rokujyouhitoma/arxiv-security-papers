# ULisp Canonical Benchmark Report: x86-64 vs ULisp C vs Pure C

- **Timestamp**: `2026-11-30T22:51:13.111332+00:00`
- **Environment**: `Linux x86_64 (6.18.58.1-microsoft-standard-WSL2)`, `GCC 13`
- **CPU**: `11th Gen Intel(R) Core(TM) i7-1165G7 @ 2.80GHz` (4 cores)
- **Memory**: `12251696 kB`
- **Compiler Engine**: `ulisp/bin/ulisp-boot`
- **Conforms to**: DSN-33, Issue #620, Issue #622, Issue #623

## 1. 実行時間比較（Execution Latency）

| ワークロード | x86-64 Native (ms) | ULisp C -O2 (ms) | Pure C -O2 (ms) | 対 Pure C 比率 (x86 / Pure) | 対 ULisp C 比率 (x86 / ULisp C) |
|---|---|---|---|---|---|
| **Fibonacci (fib 30)** | 1.81 ± 0.11 (min: 1.66) | 2.31 ± 0.34 (min: 1.96) | 2.05 ± 0.26 (min: 1.77) | **0.88x** | **0.79x** |
| **Tail-Recursive Loop (10M)** | 0.31 ± 0.05 (min: 0.26) | 0.67 ± 0.11 (min: 0.51) | 0.51 ± 0.05 (min: 0.47) | **0.62x** | **0.47x** |
| **Ackermann (ack 3 7)** | 0.35 ± 0.07 (min: 0.28) | 0.60 ± 0.08 (min: 0.52) | 1.06 ± 0.08 (min: 0.93) | **0.33x** | **0.57x** |
| **Higher-Order Closure (1M)** | 0.37 ± 0.03 (min: 0.33) | 0.54 ± 0.03 (min: 0.50) | 0.55 ± 0.06 (min: 0.49) | **0.68x** | **0.68x** |
| **List Alloc & Traverse (100k)** | 1.48 ± 0.16 (min: 1.30) | 1.84 ± 0.21 (min: 1.60) | 1.25 ± 0.14 (min: 1.00) | **1.19x** | **0.80x** |
| **Vector Indexing & Traverse (100k)** | 0.95 ± 0.07 (min: 0.85) | 1.43 ± 0.20 (min: 1.19) | 0.86 ± 0.09 (min: 0.75) | **1.09x** | **0.66x** |

## 2. バイナリフットプリント（Binary Size）

| ワークロード | x86-64 Native (Bytes) | ULisp C -O2 (Bytes) | Pure C -O2 (Bytes) |
|---|---|---|---|
| **Fibonacci (fib 30)** | 11,400 B | 17,008 B | 16,048 B |
| **Tail-Recursive Loop (10M)** | 11,400 B | 16,832 B | 16,016 B |
| **Ackermann (ack 3 7)** | 11,400 B | 17,040 B | 16,048 B |
| **Higher-Order Closure (1M)** | 11,408 B | 16,832 B | 16,024 B |
| **List Alloc & Traverse (100k)** | 12,456 B | 17,208 B | 16,104 B |
| **Vector Indexing & Traverse (100k)** | 12,512 B | 17,304 B | 16,104 B |

> **注記**:
> - x86-64 Native は `as` / `ld -m elf_x86_64 -static` で直接アセンブル・リンクされた libc 依存ゼロの Freestanding バイナリです。
> - ULisp C は Pass 160 で出力された自己完結型 C99 ソースを `gcc -O2` でビルドしたバイナリです。
> - Pure C は同一アルゴリズムの手書き最適化 C99 コードを `gcc -O2` でビルドした理論上限ベースラインです。
> - IPC（Instructions Per Cycle）、Branch Miss %、Cache Miss % は Linux `perf stat` ハードウェアカウンタによる測定値です。
