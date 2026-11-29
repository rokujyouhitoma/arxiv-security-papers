# ULisp Canonical Benchmark Report: x86-64 vs ULisp C vs Pure C

- **Timestamp**: `2026-11-29T08:18:16.550745+00:00`
- **Environment**: `Linux x86_64 (6.18.58.1-microsoft-standard-WSL2)`, `GCC 13`
- **CPU**: `11th Gen Intel(R) Core(TM) i7-1165G7 @ 2.80GHz` (4 cores)
- **Memory**: `12251696 kB`
- **Compiler Engine**: `ulisp/bin/ulisp-boot`
- **Conforms to**: DSN-33, Issue #620, Issue #622, Issue #623

## 1. 実行時間比較（Execution Latency）

| ワークロード | x86-64 Native (ms) | ULisp C -O2 (ms) | Pure C -O2 (ms) | 対 Pure C 比率 (x86 / Pure) | 対 ULisp C 比率 (x86 / ULisp C) |
|---|---|---|---|---|---|
| **Fibonacci (fib 30)** | 1.77 ± 0.12 (min: 1.57) | 2.12 ± 0.09 (min: 1.95) | 1.99 ± 0.25 (min: 1.73) | **0.89x** | **0.84x** |
| **Tail-Recursive Loop (10M)** | 0.33 ± 0.04 (min: 0.28) | 0.55 ± 0.05 (min: 0.50) | 0.49 ± 0.03 (min: 0.46) | **0.68x** | **0.60x** |
| **Ackermann (ack 3 7)** | 0.33 ± 0.05 (min: 0.27) | 0.57 ± 0.09 (min: 0.49) | 0.98 ± 0.05 (min: 0.90) | **0.34x** | **0.58x** |
| **Higher-Order Closure (1M)** | 0.58 ± 1.27 (min: 0.30) | 0.60 ± 0.19 (min: 0.48) | 0.50 ± 0.05 (min: 0.46) | **1.16x** | **0.97x** |
| **List Alloc & Traverse (100k)** | 1.46 ± 0.18 (min: 1.20) | 1.69 ± 0.14 (min: 1.49) | 1.24 ± 0.19 (min: 1.00) | **1.18x** | **0.87x** |
| **Vector Indexing & Traverse (100k)** | 1.04 ± 0.20 (min: 0.86) | 2.63 ± 1.60 (min: 1.45) | 0.82 ± 0.09 (min: 0.69) | **1.27x** | **0.39x** |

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
