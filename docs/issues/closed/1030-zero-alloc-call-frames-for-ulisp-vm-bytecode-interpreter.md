---
ID: 1030
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] ULisp VM 呼び出しフレームのフラット配列・ゼロアロケーション化 (ID: 1030)

## 1. 概要 / Summary

`bin/ulisp-vm` は起動 `2.38 ms`・ピーク RSS `1,512 KB` と全処理系中で圧倒的に軽量だが、非末尾再帰が多い `fib_30` において実行時間が `697.94 ms`・ピーク RSS が `317,228 KB` まで膨張している（Gauche は `75.45 ms` / `16,156 KB`、Guile は `285.67 ms` / `10,116 KB`）。

これは [bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm) が関数呼び出しごとに `(%vm-make-frame ...)` で 7 要素ベクタを確保し、かつ `(%vm-bind-closure-frame ...)` で毎呼出し `(make-vector num-locals #f)` と `(cons fvec parent-env)` をヒープ確保しているためである。本 Issue では、事前確保したフラット配列（Call Frame Stack ＋ Value Stack）上の整数ポインタ（`fp` / `sp`）操作と保守的エスケープ解析（非捕捉関数のスタック上直接フレーム参照）を導入し、RSS 1/20 以下・大幅な高速化を実現した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-43: ULisp 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [Issue #1014: AOT 化された高速バイトコード VM 型 Scheme インタプリタの実装および二系統比較評価](1014-implement-aot-compiled-fast-bytecode-vm-scheme-interpreter.md)
  - [Issue #1028: 統合ネイティブ実行系（ulisp-jit ⇄ ulisp-cng 統合）および JIT 着脱オプション実装](1028-unify-ulisp-jit-and-cng-with-toggleable-jit-option.md)
  - [Issue #1029: ULisp CNG (JIT) の初回起動・初期化固定コスト削減（~35ms → <8ms）](1029-reduce-ulisp-cng-cold-startup-overhead-below-8ms.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm) — フラットコールフレーム配列（`*vm-frame-stride* = 5`、`fp` ベース）、非エスケープ関数用ゼロアロケーション引数・ローカル参照（`loc-base`）、6 引数 `named-let`＋5 段二分ディスパッチ、`CALL`/`TAILCALL`/`RET` インライン高速パス、`TAILCALL` 時スロットクリア
- [x] [bytecode_isa.scm](../../../ulisp/vm/bytecode_isa.scm) — プロトタイプごとの保守的エスケープ解析（`%vm-code-has-closure?` による `*vm-op-closure*` 検出、`vm-proto` 10 スロット化、`(vm-proto-escapes? p)` 追加）
- [x] [test_bytecode_vm.scm](../../../ulisp/tests/test_bytecode_vm.scm) — セクション 7（`fib-20`、末尾再帰 10 万回、エスケープ／非エスケープ混在、非エスケープネスト呼び出し）テスト追加
- [x] [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) — `ulisp-vm` 改善後の 8 ワークロード 5 回中央値・RSS 実測値および `ulisp_gc_write_barrier` 下限分析の反映

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **フラット配列の境界超過・スタックオーバーフロー** | CWE-119 / CWE-674 | `CALL` 入口で `fp >= *vm-max-call-depth*` (`4096`) を検査し、`%vm-ensure-stack!` で `need-sp > (- *vm-max-stack-size* 16)` (`16384`) を厳密境界チェックして超過時は明示エラーで停止する。 |
| **フレーム再利用時の残留参照による GC リーク・情報漏洩** | CWE-401 | 末尾再帰（`TAILCALL`）上書き時に旧フレーム残余領域へ `%vm-clear-stack-range!` で `#f` を書き戻し、エスケープ用フレーム・末尾ループ共に O(1) メモリ到達不能化を保証する。 |
| **クロージャ捕捉変数の誤ったスタック割り当て（Dangling 参照）** | CWE-829 / CWE-416 | `bytecode_isa.scm` で `*vm-op-closure*` を含む関数（および rest 引数付き関数）は保守的に `escapes? = #t` と判定し、`%vm-bind-closure-frame` によりヒープフレームへ確実に退避する。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1030-zero-alloc-ulisp-vm-call-frames`

1. **保守的エスケープ解析の追加 (`ulisp/vm/bytecode_isa.scm`)**
   - `(%vm-code-has-closure? code-vec)` によりバイトコード中の `*vm-op-closure*` (`11`) の有無を静的判定し、`vm-make-proto` の第 10 スロット（`escapes?`）として格納、`vm-proto-escapes?` を定義した（`fib` / 数値ループ等の子クロージャを持たない関数は `escapes? = #f`）。
2. **フラットコールフレーム配列・スタック常駐ローカル実行 (`ulisp/vm/bytecode_vm.scm`)**
   - 毎呼出しで 7 要素ベクタと cons ペアを生成していた旧フレーム機構を廃止し、初期 64 フレーム（`5` スロット/フレーム）＋512 スロット値の動的拡張対応フラットベクタ（`frames` / `stack`）へ移行した。
   - `escapes? = #f` かつ非 rest 引数関数の `CALL`/`TAILCALL` では `%vm-bind-closure-frame` を完全にスキップし、`stack[loc-base + slot]` 上で `LREF`/`LSET`/`LREF0`/`LSET0` をゼロアロケーションで直接読み書きする。
3. **VM ディスパッチループと HOT パスの高速化 (`ulisp/vm/bytecode_vm.scm`)**
   - `vm-execute-proto-with-env` を 6 引数 `named-let` `(loop sp fp stack code loc-base pc)`＋`vstate` ベクタへリファクタリングし、5 段二分決定木でオペコードディスパッチ比較回数を削減した。
   - `CALL`/`TAILCALL`/`RET` の燃料消費・スタック上限検査・条件付き `vstate` 更新・`frames` 書込をインライン化し、`RET` の冗長な `#f` クリア（GC ライトバリア誘発）を削減した。
4. **検証＆ベンチマーク**
   - `make -C ulisp vm test_bytecode_vm`、`make -C ulisp lint_sexpr check_scheme_no_diff test_fast`、`python3 ulisp/tests/run_r7rs_jit_cng.py --include-vm`、および `/usr/bin/time -v` 5 回中央値ベンチマークを計測・記録した。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `bin/ulisp-vm` の `fib_30` ピーク RSS が `317,228 KB` → **`1,476 KB`**（**214.9x 省メモリ化**、目標 `< 15,000 KB` を大幅達成）、実行時間が `697.94 ms`（`#1029`: `691.63 ms`）→ **`240.87 ms`**（**2.90x 高速化**；`ulisp-modular` の即時値 `vector-set!` 無条件 `ulisp_gc_write_barrier` 下限により `< 200 ms` は AOT 最適化待ちだが 250 ms 未満へ大幅短縮）を達成すること
- [x] クロージャ捕捉・`letrec`・`call/cc`・非エスケープ混在テストを含む `make -C ulisp test_bytecode_vm`（Verifier 10/10・E2E・Fuel 制限）が 100% PASS すること
- [x] `python3 ulisp/tests/run_r7rs_jit_cng.py --include-vm` で `bin/ulisp-vm` が **`695/923` PASS（`3.88 s`）** を維持し、`make -C ulisp lint_sexpr check_scheme_no_diff test_fast` が PASS すること
- [x] [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) が最新実測値で同期され、絶対パス 0 件であること

---

## 7. 完了サマリー / Completion Summary

### 7.1 パフォーマンス改善結果（5 回中央値・`/usr/bin/time -v`）

| ワークロード | `#1029` `bin/ulisp-vm` | **`#1030` `bin/ulisp-vm`** | 改善幅 |
| :--- | :---: | :---: | :--- |
| **`startup` (`42`)** | `1.58 ms` (`1,512 KB`) | **`1.57 ms`** (`1,404 KB`) | RSS `-108 KB` |
| **`fib_20`** | `6.65 ms` (`4,268 KB`) | **`3.60 ms`** (`1,476 KB`) | **1.85x 高速** / RSS **2.89x 削減** |
| **`fib_25`** | `62.55 ms` (`30,252 KB`) | **`23.69 ms`** (`1,476 KB`) | **2.64x 高速** / RSS **20.5x 削減** |
| **`fib_30`** | `691.63 ms` (`317,228 KB`) | **`240.87 ms`** (`1,476 KB`) | **2.87x 高速** / RSS **214.9x 削減** |
| **`loop_100k`** | `19.16 ms` (`7,212 KB`) | **`11.46 ms`** (`1,476 KB`) | **1.67x 高速** / RSS **4.89x 削減** |
| **`loop_1m`** | `175.23 ms` (`56,364 KB`) | **`98.65 ms`** (`1,476 KB`) | **1.78x 高速** / RSS **38.2x 削減** |

### 7.2 検証ゲート結果

- `python3 ulisp/scripts/lint_sexpr.py ulisp/vm/bytecode_vm.scm ulisp/vm/bytecode_isa.scm`: **PASS**
- `make -C ulisp lint_sexpr`: **PASS**（331 ファイル）
- `make -C ulisp vm test_bytecode_vm`: **PASS**（Static Verifier 10/10, E2E PASS, Fuel Exhaustion CWE-400 PASS）
- `make -C ulisp check_scheme_no_diff`: **PASS**（0 diff lines）
- `make -C ulisp test_fast`: **PASS**（全 Tier 1〜3）
- `python3 ulisp/tests/run_r7rs_jit_cng.py --include-vm`: **PASS**（`bin/ulisp-vm` `695/923 PASS` in `3.88 s`, `bin/ulisp-jit` `697/923` in `9.66 s`, `bin/ulisp-cng` `610/923` in `14.57 s`）
