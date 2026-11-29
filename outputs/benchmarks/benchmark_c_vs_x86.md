# ULisp Canonical Benchmark Report: x86-64 vs ULisp C vs Pure C

- **Timestamp**: `2026-11-29T22:06:57.493824+00:00`
- **Environment**: `Linux x86_64 (6.18.58.1-microsoft-standard-WSL2)`, `GCC 13`
- **CPU**: `11th Gen Intel(R) Core(TM) i7-1165G7 @ 2.80GHz` (4 cores)
- **Memory**: `12251696 kB`
- **Compiler Engine**: `ulisp/bin/ulisp-boot`
- **Conforms to**: DSN-33, Issue #620, Issue #622, Issue #623

## 1. 実行時間比較（Execution Latency）

| ワークロード | x86-64 Native (ms) | ULisp C -O2 (ms) | Pure C -O2 (ms) | 対 Pure C 比率 (x86 / Pure) | 対 ULisp C 比率 (x86 / ULisp C) |
|---|---|---|---|---|---|
| **Fibonacci (fib 30)** | 1.84 ± 0.22 (min: 1.55) | 2.14 ± 0.16 (min: 1.90) | 1.89 ± 0.26 (min: 1.65) | **0.97x** | **0.86x** |
| **Tail-Recursive Loop (10M)** | 0.35 ± 0.05 (min: 0.28) | 0.56 ± 0.09 (min: 0.47) | 0.53 ± 0.06 (min: 0.47) | **0.65x** | **0.62x** |
| **Ackermann (ack 3 7)** | 0.35 ± 0.05 (min: 0.28) | 0.91 ± 1.02 (min: 0.52) | 1.00 ± 0.09 (min: 0.91) | **0.34x** | **0.38x** |
| **Higher-Order Closure (1M)** | 0.38 ± 0.06 (min: 0.26) | 0.54 ± 0.07 (min: 0.47) | 0.56 ± 0.07 (min: 0.46) | **0.67x** | **0.70x** |
| **List Alloc & Traverse (100k)** | 1.35 ± 0.17 (min: 1.15) | 1.88 ± 0.31 (min: 1.50) | 1.33 ± 0.15 (min: 1.10) | **1.02x** | **0.72x** |
| **Vector Indexing & Traverse (100k)** | 0.93 ± 0.10 (min: 0.83) | 1.36 ± 0.17 (min: 1.21) | 0.83 ± 0.06 (min: 0.74) | **1.12x** | **0.69x** |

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
