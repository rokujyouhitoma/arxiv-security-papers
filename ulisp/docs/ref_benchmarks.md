# ULisp ベンチマーク・性能実測リファレンス (`ref_benchmarks.md`)

- **最終計測・更新日**: `2026-12-05`
- **関連設計仕様書**:
  - [DSN-33 (ULisp 包括設計仕様書)](../../docs/designs/DSN-33-ulisp_underlying_x86_native_aot_compiler_architecture_specification.md)
  - [DSN-33-13 (Typed Machine LIR & マルチターゲットバックエンド設計)](../../docs/designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
  - [DSN-33-32 (Lua 5.x C コードベース一括コンパイル＆セルフホスト設計)](../../docs/designs/DSN-33-32-ulisp_lua_c_codebase_compilation_and_self_hosting_architecture.md)
- **関連 Issue**:
  - [#925 (Lua 5.4.7 全 33 C 翻訳単位一括ビルドパイプライン)](../../docs/issues/closed/925-build-lua-5x-c-codebase-compilation-pipeline-with-ulisp.md)
  - [#926 (Lua 5.4.7 公式テストスイート E2E ＆ GCC vs ULisp 性能比較ハーネス)](../../docs/issues/closed/926-verify-lua-5x-official-test-suite-e2e-selfhost-ci.md)
  - [#933 (関数内ローカルラベルの過剰 `.p2align 4` 廃止と Pass 144a 短距離ジャンプ最適化)](../../docs/issues/closed/933-eliminate-intraprocedural-label-p2align-nop-bloat-and-enable-short-jumps.md)
  - [#934 (C99 式評価の一時スタックスピル DSE ＆ レジスタ直接受け渡し)](../../docs/issues/closed/934-implement-temporary-stack-spill-dead-store-elimination-and-expr-register-forwarding.md)
  - [#935 (C99 変数ビットシフト `%cl` 単一命令化 ＆ 重複拡張畳み込み)](../../docs/issues/closed/935-optimize-variable-bit-shift-cl-codegen-and-redundant-sign-zero-extension-folding.md)
  - [#936 (`c-tu` プロローグ一括フレーム確保 ＆ `xor r10`・非可変長 `%al` 廃止)](../../docs/issues/closed/936-hoist-c-tu-function-stack-frame-allocation-and-omit-managed-gc-call-setup.md)
  - [#927 (C ヘッダ `.sbi` プリコンパイル済みヘッダ PCH ＆ `-O2` 反復最適化)](../../docs/issues/closed/927-implement-c-header-sbi-pch-and-iterative-mem2reg-optimization.md)
  - [#928 (`musl libc` の ULisp 自前ビルド ＆ Pass 144 自前 ELF リンカ完全静的リンク)](../../docs/issues/closed/928-compile-musl-libc-with-ulisp-and-migrate-to-pass-144-elf-linker.md)
  - [#932 (C99 コンパイラドライバ `bin/ulisp-cc` ネイティブ AOT 化)](../../docs/issues/closed/932-build-native-aot-ulisp-cc-compiler-driver-binary.md)
  - [#949 (`c99.peg` 静的 Scheme パーサー生成移行 `generated_c99_parser.scm`)](../../docs/issues/closed/949-migrate-c99-parser-to-aot-generated-static-scheme-parser.md)
  - [#961 (Scheme 経路 LIR Linear Scan レジスタ割り付け導入)](../../docs/issues/closed/961-introduce-linear-scan-register-allocation-for-scheme-lir.md)
  - [#966 (L_mir_ssa と L_lir_mach 2層分離と共通ミドルエンド統合)](../../docs/issues/closed/966-separate-mir-ssa-and-machine-lir-for-unified-middle-end.md)
  - [#967 (C99 フロントエンドの責務別 Nanopass 3 分割)](../../docs/issues/closed/967-split-c99-lower-to-lir-into-modular-nanopasses.md)
  - [#968 (x86-64 バックエンド 5 分割 ＆ `%raw-asm` 文字列依存解消)](../../docs/issues/closed/968-split-x86-64-backend-and-eliminate-raw-asm-peephole-matching.md)
  - [#969 (汎用 Parallel Move Resolver の実装)](../../docs/issues/closed/969-implement-general-parallel-move-resolver-for-ssa-destruction-and-loops.md)
  - [#970 (Hot/Cold 基本ブロック分離パス導入)](../../docs/issues/closed/970-implement-hot-cold-basic-block-splitting-pass.md)
  - [#971 (汎用インライン展開 ＆ フロントエンド Fixpoint 反復化)](../../docs/issues/closed/971-implement-general-inliner-and-frontend-fixpoint-optimization.md)
  - [#972 (全プログラム 0-CFA 脱仮想化 ＆ 高階関数単相化)](../../docs/issues/closed/972-implement-0-cfa-devirtualization-and-higher-order-monomorphization.md)
  - [#981 (`L_lir_core` 不動点最適化共通化 ＆ Verifier / StagePoly 厳格化)](../../docs/issues/closed/981-unify-lir-core-fixpoint-optimization-for-scheme-and-c99.md)
  - [#982 (x86-64 アドレッシングモード融合・連続 `mov` 伝播・ブロック後フレーム回収・定数畳み込み)](../../docs/issues/closed/982-fuse-x86-64-addressing-modes-and-eliminate-redundant-mov-chains.md)
  - [#984 (冗長 `movsxd`/`zext` 除去・`test reg, reg` 化・小型 x86 命令選択・アグリゲート事前配置)](../../docs/issues/closed/984-eliminate-redundant-movsxd-sign-extensions-and-compact-x86-codegen.md)
  - [#985 (`090_rtyper` セーフポイント透過アンボックス化 ＆ TRMC `+` / 帰納基底展開 / Unboxed Fast-Call ABI)](../../docs/issues/closed/985-enable-safepoint-transparent-rtyper-unboxing-and-unboxed-fast-call-abi.md)
  - [#986 (Scheme カウントループ物理レジスタ固定・SCEV 閉形式展開 ＆ インライン境界最適化)](../../docs/issues/closed/986-pin-scheme-counted-loop-registers-and-hoist-cold-safepoints.md)
  - [#987 (Freestanding セクション分割・`--gc-sections` 導入 ＆ Pass 144 Dead Section GC)](../../docs/issues/closed/987-implement-per-symbol-section-splitting-and-pass-144-dead-section-gc.md)
  - [#973 (`L_mir_ssa` SCCP・GVN・ADCE 実装 ＆ Pass 133 単一責務パス分解)](../../docs/issues/closed/973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md)
  - [#976 (`'loop-info` 自然ループ解析 ＆ SSA LICM パス導入)](../../docs/issues/closed/976-implement-ssa-loop-analysis-and-licm-pass.md)
  - [#983 (C99 SSA `mem2reg` 拡張・複雑 CFG レジスタ割付・部分エスケープ DSE・スロット圧縮)](../../docs/issues/closed/983-extend-c99-ssa-mem2reg-and-register-allocation-for-complex-cfgs.md)
  - [#988 (C99 呼び出し引数明示 `abi_info` 化・`def-since-reset` 撤廃・回帰テスト)](../../docs/issues/closed/988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md)
  - [#989 (Scheme LIR `%store`/`%atomic-cas!`/`%managed-write-barrier` WB 契約恒久修正)](../../docs/issues/closed/989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md)
  - [#992 (C99 / Lua 5.4.7 実行速度最適化：GCC -O2 近接 ＆ 2/7 ワークロード撃破安定版)](../../docs/issues/closed/992-beat-gcc-execution-speed-on-lua-547-workloads.md)
  - [#1005 (Lua 5.4.7 全 7 ワークロードにおける GCC -O2 全面撃破 `< 1.000x`)](../../docs/issues/1005-beat-gcc-o2-across-all-lua-547-workloads.md)

---

## 1. 概要 / Overview

本ドキュメントは、ULisp コンパイラ基盤における以下の **2 大ベンチマーク体系**の最新実測結果と最適化推移を `ulisp/docs/` 配下に一元管理する正典リファレンスである：

1. **C99 フロントエンド & ネイティブ x86-64 バックエンドによる Lua 5.4.7 実アプリケーション・ベンチマーク (`lua_gcc` vs `lua_ulisp`)**:
   - 無改変の公式 Lua 5.4.7 全 33 C 翻訳単位（約 30,000 行）をネイティブ AOT ドライバ `bin/ulisp-cc` (`-O2`, Issue #932) でコンパイルし、ULisp 自前ビルド版 `musl libc` と Pass 144 自前 ELF64 静的リンカ（Issue #928）で完全静的リンクした `lua_ulisp` と、ホスト GCC 13.3 (`-O2`) でビルドしたリファレンス `lua_gcc` のバイナリサイズ、機械語命令内訳、公式テストスイート（全 26 モジュール `all.lua` + `big.lua`）実行時間、および決定論的 VM マイクロベンチマーク比較。
   - `make -C ulisp test_ulisp_cc_native`（内部で [tests/test_lua_selfhost_e2e.sh](../tests/test_lua_selfhost_e2e.sh) を起動）により自動計測・検証される。
2. **Scheme ネイティブ AOT & Portable C バックエンド比較計測 ([benchmarks/benchmark_c_vs_x86.py](../benchmarks/benchmark_c_vs_x86.py))**:
   - Freestanding x86-64 ネイティブバイナリ（libc 非依存）、Portable C バックエンド (`-O2`)、Pure C (`-O2`)、Chez Scheme、Gauche 間の実行レイテンシ・バイナリサイズ比較（30 回測定・5 回ウォームアップ）。

---

## 2. Lua 5.4.7 実アプリケーション・ベンチマーク (`lua_gcc` vs `lua_ulisp`)

### 2.1 バイナリサイズ・ELF セクション・機械語命令数の比較と最適化推移

> **補足（#928 / #987 / #983 以降の測定形式と GCC 比較）**: #927 以前はホスト `ld` による動的リンク ELF だったため `lua_ulisp` に Lua 33 TU 分のみのセクションが含まれていました。#928 以降の `lua_ulisp` は Pass 144 自前静的 ELF リンカで ULisp 自前ビルド `musl libc`（220 メンバ）と完全静的リンクし、ELF セクションヘッダを省略した 2 本の `PT_LOAD` セグメント直出力形式（2026-11-30 Step 3 完了時点: `R E`: `364,544 B`, `RW`: ファイル `23,568 B` / メモリ `28,424 B`、**計 `388,112 B`**）となっています。一方 `lua_gcc`（`313,904 B`）は `glibc` 動的リンク版です。Lua 33 TU 単体のオブジェクト `size -B` `.text` 合算値は **`227,934 B`**（純粋 `.text` = **`216,547 B`**、`.rodata = 11,387 B`）であり、同一条件の GCC 13.3 `-O2 -c` 33 TU `size -B` 合算値（**`245,201 B`**）および従来基準 `lua_gcc` `.text`（`267,873 B`）の**双方を下回りました（-7.0% 〜 -14.9%）**。

| 指標 (Metric) | `lua_gcc` (GCC 13.3 `-O2`) | `lua_ulisp` (Initial #925) | `lua_ulisp` (After #927) | `#928–#981` (2026-11-28) | Step 2 (`#982/#984/#987`) | **最新 2026-11-30 Step 3 (#983/#973/#976)** | Step 2 → 最新 変化 (`#981`比) | 現在の対 GCC 比率 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Total ELF File Size** | 313,904 B *(動的)* | 1,048,592 B | 520,208 B | 667,592 B *(静的 musl 込)* | 392,208 B | **388,112 B** *(静的 `musl libc` 込)* | -4,096 B **(-41.9%)** | **1.24x** *(静的 libc 込)* |
| **`.text` (33 Lua TUs `.o`, `size -B`)** | 267,873 B *(33 `.o` GCC `-O2`: 245,201 B)* | 975,001 B | 445,141 B | 398,477 B | 233,383 B | **227,934 B** *(純 `.text` `216,547 B`)* | -5,449 B **(-42.8%)** | **0.85x** *(対 33 `.o`: **0.93x 勝利**)* |
| **`.data` (33 Lua TUs `.o`)** | 6,064 B | 6,264 B | 6,264 B | 4,952 B | 4,952 B | **4,952 B** | ±0 B | **0.82x** |
| **`.bss` (33 Lua TUs `.o`)** | 56 B | 64 B | 64 B | 16 B | 16 B | **16 B** | ±0 B | **0.29x** |
| **総機械語命令数 (`objdump -d`)** | 50,180 命令 | 322,305 命令 | 102,456 命令 | 98,665 命令 | 57,975 命令 | **56,408 命令** *(Lua 33 `.o`)* | -1,567 **(-42.8%)** | **1.12x** |
| **`sub/add rsp` 命令数** | 889 命令 | — | — | 1,956 命令 | 1,950 命令 | **1,922 命令** *(Lua 33 `.o`)* | -28 命令 | **2.16x** |
| **`%rsp` 相対命令数 (`[rsp...]`)** | 2,319 命令 | — | 22,020 命令 | 21,222 命令 | 13,510 命令 | **12,283 命令 (`21.8%`)** | -1,227 **(-42.1%)** | — |
| ├ `%rsp` ストア命令数 (`rsp_store`) | 916 命令 | — | 6,802 命令 | 6,489 命令 | 5,448 命令 | **4,470 命令** | -978 **(-31.1%)** | — |
| **`movsxd` 命令数 (`objdump -M intel`)** | — | — | — | — | 3,744 命令 | **3,729 命令** *(Lua 33 `.o`)* | -15 命令 | — |
| **`nop` パディング命令数** | 2,116 命令 | 130,175 命令 | 7,584 命令 | 8,071 命令 | 0 命令 | **0 命令 (`0.00%`)** | **-100%** | **0.00x** |

- **主要重量 TU 別 `%rsp` 命令数内訳（Step 3 完了時、全 33 TU 合計 `12,283` 命令）**:
  - `lvm.o`: `1,873` / `lcode.o`: `1,086` / `lparser.o`: `1,064` / `lstrlib.o`: `1,040` / `lapi.o`: `748` / `lauxlib.o`: `660` / `lgc.o`: `612` / `ldebug.o`: `505` / `ldo.o`: `456` / `liolib.o`: `398` / `ltable.o`: `378`

```mermaid
xychart-beta
    title "Lua 5.4.7 .text Code Size Progression (KB)"
    x-axis ["lua_gcc", "#925 Init", "After #933", "After #934", "After #935", "After #936", "After #927", "2026-11-28", "Step 2", "Step 3"]
    y-axis "Code Size (.text KB)" 0 --> 1000
    bar [261.6, 952.1, 832.2, 607.5, 542.1, 507.5, 434.7, 389.1, 227.9, 222.6]
```

---

### 2.2 公式テストスイート (`all.lua` 全 26 モジュール & `big.lua`) 実行時間比較

`make -C ulisp test_ulisp_cc_native` および [test_lua_selfhost_e2e.sh](../tests/test_lua_selfhost_e2e.sh) で実行された公式 Lua 5.4.7 テストスイート（171 チェックポイント行・GC メモリ収束が `lua_gcc` と差分ゼロで完全一致、2026-11-29 実測）の結果：

> ※ `lua_ulisp` はホスト `glibc` ではなく **ULisp コンパイル版 `musl libc` (`#928`)** を静的リンクしているため、文字列操作・`malloc`・`libm` 計算も含めて全ユーザ空間コードが ULisp 生成コードとして計測されています。

| スイート / モジュール | `lua_gcc` (GCC `-O2`) | `lua_ulisp` (2026-11-28) | Step 2 (`2026-11-29`) | **最新 `lua_ulisp` (2026-11-30 Step 3)** | 対 GCC 比率 (最新) | 検証ステータス |
| :--- | ---: | ---: | ---: | ---: | ---: | :---: |
| **Official `all.lua` (`_U=true`, 全 26 モジュール合計)** | 0.460 s | 1.280 s | 0.950 s | **0.900 s** | **1.96x** | PASS (`final OK !!!`) |
| **Heavy `big.lua` (非 soft 大規模テーブル＆コルーチン)** | 0.104 s | 0.363 s | 0.235 s | **0.247 s** | **2.37x** | PASS |
| `all.lua` module: `calls.lua` | 0.0646 s | 0.2770 s | 0.1576 s | **0.1148 s** | **1.78x** | PASS |
| `all.lua` module: `locals.lua` | 0.1004 s | 0.2277 s | 0.2017 s | **0.1954 s** | **1.95x** | PASS |
| `all.lua` module: `cstack.lua` | 0.0751 s | 0.1304 s | 0.1210 s | **0.1212 s** | **1.61x** | PASS |
| `all.lua` module: `constructs.lua` | 0.0291 s | 0.0885 s | 0.0807 s | **0.0561 s** | **1.93x** | PASS |
| `all.lua` module: `db.lua` | 0.0227 s | 0.0623 s | 0.0403 s | **0.0368 s** | **1.62x** | PASS |
| `all.lua` module: `math.lua` | 0.0124 s | 0.0739 s | 0.0489 s | **0.0454 s** | **3.65x** | PASS |
| `all.lua` module: `sort.lua` | 0.0160 s | 0.0372 s | 0.0256 s | **0.0228 s** | **1.43x** | PASS |
| `all.lua` module: `nextvar.lua` | 0.0132 s | 0.0371 s | 0.0355 s | **0.0330 s** | **2.49x** | PASS |
| `all.lua` module: `errors.lua` | 0.0047 s | 0.0171 s | 0.0128 s | **0.0113 s** | **2.39x** | PASS |

---

### 2.3 決定論的 Lua VM マイクロベンチマーク比較 (`os.clock()`, 2026-11-30 実測)

#### (A) 公式 E2E ハーネス (`test_lua_selfhost_e2e.sh`) 5 種ワークロード

| ワークロード | 内容・反復回数 | `lua_gcc` (s) | `lua_ulisp` (2026-11-28) | Step 2 (`2026-11-29`) | **最新 `lua_ulisp` (2026-11-30 Step 3)** | 対 GCC 比率 (最新) | チェックサム完全一致検証 |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | :---: |
| **`vm_arith_loop`** | 整数ビット演算 + IEEE754 浮動小数点ループ 500万回 | 0.0927 s | 0.4102 s | 0.1868 s | **0.1699 s** | **1.83x** | Exact Match (`37491572188592:625001.50`) |
| **`fib_recursion`** | 再帰関数呼び出し `fib(31)` (2,692,537 回呼び出し) | 0.0845 s | 0.3124 s | 0.1614 s | **0.1407 s** | **1.67x** | Exact Match (`1346269`) |
| **`table_hash_array`** | 配列 25万件 + ハッシュ表 10万件 挿入＆探索 | 0.0830 s | 0.2304 s | 0.1556 s | **0.1560 s** | **1.88x** | Exact Match (`67500300000`) |
| **`string_pattern_pack`** | `string.format` + `match` + `pack`/`unpack` 10万回 | 0.1053 s | 0.3448 s | 0.2725 s | **0.2266 s** | **2.15x** | Exact Match (`16250125000`) |
| **`coroutine_gc_churn`** | コルーチン `resume`/`yield` + 短命テーブル 20万個 GC | 0.0270 s | 0.1269 s | 0.0974 s | **0.0892 s** | **3.31x** | Exact Match (`40000600000`) |

#### (B) 計算・メモリ集約 5 種ベンチマーク（3回中央値, `os.clock()`）

| ワークロード | `lua_gcc` (s) | **最新 `lua_ulisp` (s)** | 対 GCC 比率 | チェックサム一致 |
| :--- | ---: | ---: | ---: | :---: |
| **`fib(35)`** | 0.4738 s | **0.8074 s** | **1.70x** | Exact Match (`9227465`) |
| **`mandelbrot(1000)`** | 0.5322 s | **0.9606 s** | **1.81x** | Exact Match (`397380`) |
| **`sum_loop(50M)`** | 0.2651 s | **0.5405 s** | **2.04x** | Exact Match (`175000000`) |
| **`table_hash(200k)`** | 0.2301 s | **0.3418 s** | **1.49x** | Exact Match (`60000300000`) |
| **`closures(5M)`** | 0.4378 s | **1.7497 s** | **4.00x** | Exact Match (`12500040000000`) |

---

### 2.4 C99 `.sbi` PCH ＆ ネイティブ AOT ドライバ (`bin/ulisp-cc`) ビルド性能実測 (#927, #932, #945)

| ビルド対象 / 測定モード | 比較ベースライン (`no-PCH` / `gosh`) | 高速化後 (`with-PCH` / `bin/ulisp-cc`) | 高速化率 | バイナリ / `.o` 一致性 |
| :--- | ---: | ---: | :---: | :--- |
| **4-TU ヘッダ共有 C99 スイート (`test_c99_pch_and_opt.sh`, 2026-11-28 実測)** | 3,763 ms (`no-PCH`) | **2,796 ms (`with-PCH`)** | **1.35x (-25.7%)** | 全 4 TU `.o` `cmp -s` 100% ビット一致 |
| **FUZZ_COUNT=500 (`-O2 -c`, `test_ulisp_cc_native`, 2026-11-30 実測)** | 85.809 s (`gosh`) | **3.246 s (`bin/ulisp-cc`)** | **26.43x 高速化** | C99 ファズ全 500 件 PASS |
| **Lua 5.4.7 全 33 TU ビルド + リンク (`test_ulisp_cc_native`, 2026-11-30 実測)** | 51.628 s (`gosh`) | **5.321 s (`bin/ulisp-cc`)** | **9.70x 高速化** | 全 33 TU `.o` SHA-256 ビット一致・Pass 144 静的バイナリ同等 |
| **Lua 5.4.7 `PROFILE_PHASES=1` (`JOBS=1` / `JOBS=4`, 2026-11-30 実測)** | 45,361.77 ms (`gosh JOBS=4`) | **6,940.19 ms (`JOBS=1`) / 5,131.38 ms (`JOBS=4`)** | **8.84x (`JOBS=4`)** | 全 33 TU `.o` + 静的バイナリ 34/34 SHA-256 一致・誤差 `< 0.08%` |

---

### 2.5 主要コンパイラ最適化マイルストーン (#927〜#992)

| Issue | 最適化項目 | 主な対象パス・ファイル | ステータス | 実測効果 |
| :---: | :--- | :--- | :---: | :--- |
| **[#933](../../docs/issues/closed/933-eliminate-intraprocedural-label-p2align-nop-bloat-and-enable-short-jumps.md)** | ローカルラベル `.p2align 4` 廃止 ＆ Pass 144a 短距離ジャンプ | [140_backend_x86_64.scm](../backend/140_backend_x86_64.scm), [144a_x86_assembler.scm](../backend/144a_x86_assembler.scm) | **完了** | `nop` **130,175 → 7,548 (-94.2%)**、バイナリ **-122.9 KB** |
| **[#934](../../docs/issues/closed/934-implement-temporary-stack-spill-dead-store-elimination-and-expr-register-forwarding.md)** | 一時スタックスピル DSE ＆ レジスタ直接受渡し | [lower_to_lir.scm](../frontend_c/lower_to_lir.scm), [133_lir_peephole.scm](../lir/133_lir_peephole.scm) | **完了** | `%rsp` 命令 **-61.8%**、`.text` **-230.1 KB (-27.0%)** |
| **[#935](../../docs/issues/closed/935-optimize-variable-bit-shift-cl-codegen-and-redundant-sign-zero-extension-folding.md)** | 変数シフト `cl` 化 ＆ 重複ゼロ/符号拡張畳み込み | [133_lir_peephole.scm](../lir/133_lir_peephole.scm), [140_backend_x86_64.scm](../backend/140_backend_x86_64.scm) | **完了** | バレルシフタ **473 → 0**、`.text` **-67.0 KB (-10.8%)** |
| **[#936](../../docs/issues/closed/936-hoist-c-tu-function-stack-frame-allocation-and-omit-managed-gc-call-setup.md)** | `c-tu` フレーム一括確保 ＆ `xor r10`・`%al` 省略 | [143_backend_x86_peephole.scm](../backend/143_backend_x86_peephole.scm) | **完了** | `xor r10` **0 件**、`sub/add rsp` **-77.0%** |
| **[#927](../../docs/issues/closed/927-implement-c-header-sbi-pch-and-iterative-mem2reg-optimization.md)** | `.sbi` v2 PCH ＆ `-O2` 反復 `mem2reg`/分岐融合/Peephole | [sbi.scm](../compiler/sbi.scm), [132_lir_braun_ssa.scm](../lir/132_lir_braun_ssa.scm) | **完了** | `.text` **445,141 B (-14.4%)**、`all.lua` **0.870 s** |
| **[#928](../../docs/issues/closed/928-compile-musl-libc-with-ulisp-and-migrate-to-pass-144-elf-linker.md)** | `musl libc` 自前ビルド ＆ Pass 144 静的 ELF リンク | [elf64_builder.scm](../backend/elf64_builder.scm), [144_backend_x86_elf.scm](../backend/144_backend_x86_elf.scm) | **完了** | ホスト `ld`/`glibc` 非依存の完全自己完結静的バイナリ生成 |
| **[#932](../../docs/issues/closed/932-build-native-aot-ulisp-cc-compiler-driver-binary.md)** | ネイティブ AOT C99 ドライバ `bin/ulisp-cc` | [c_driver.scm](../driver/c_driver.scm) | **完了** | Lua 33 TU ビルド **51.8 s → 4.62 s (10.79x)**、Fuzz **26.12x** |
| **[#949](../../docs/issues/closed/949-migrate-c99-parser-to-aot-generated-static-scheme-parser.md)** | Direct-Style 静的 C99 PEG パーサー | [generated_c99_parser.scm](../frontend_c/generated_c99_parser.scm) | **完了** | CPS 依存全廃・静的 Scheme パーサー直接生成 |
| **[#961](../../docs/issues/closed/961-introduce-linear-scan-register-allocation-for-scheme-lir.md)** | Scheme LIR Linear Scan レジスタ割り付け | [133_lir_peephole.scm](../lir/133_lir_peephole.scm) | **完了** | Scheme 経路レジスタ活用・3-Stage ブートストラップ適用 |
| **[#966](../../docs/issues/closed/966-separate-mir-ssa-and-machine-lir-for-unified-middle-end.md)〜[#970](../../docs/issues/closed/970-implement-hot-cold-basic-block-splitting-pass.md)** | `L_mir_ssa`/`L_lir_mach` 分離、C99 3分割、x86 5分割、Parallel Move、Hot/Cold 分離 | [pass_manager.scm](../compiler/pass_manager.scm), [lir_parallel_move.scm](../lir/lir_parallel_move.scm), [128_lir_branch_fusion.scm](../lir/128_lir_branch_fusion.scm) | **完了** | 中〜バックエンド基盤モジュール化 ＆ Lua `.text` **398,477 B (-10.5% vs #927)** |
| **[#971](../../docs/issues/closed/971-implement-general-inliner-and-frontend-fixpoint-optimization.md)・[#972](../../docs/issues/closed/972-implement-0-cfa-devirtualization-and-higher-order-monomorphization.md)** | 汎用インライナ + FE 不動点、0-CFA ＆ 高階関数単相化 | [050_cp0.scm](../frontend/050_cp0.scm), [080_annotator.scm](../frontend/080_annotator.scm), [090_rtyper.scm](../frontend/090_rtyper.scm), [110_closure_convert.scm](../frontend/110_closure_convert.scm) | **完了** | `Higher-Order Closure (1M)` **2.99 → 1.42 ms (-52.5%)**、`List (100k)` **1.35 ms** |
| **[#981](../../docs/issues/closed/981-unify-lir-core-fixpoint-optimization-for-scheme-and-c99.md)** | `L_lir_core` 不動点共通化 ＆ `'core-lir` Verifier / StagePoly 契約厳格化 | [pass_manager.scm](../compiler/pass_manager.scm), [128_lir_branch_fusion.scm](../lir/128_lir_branch_fusion.scm), [133_lir_peephole.scm](../lir/133_lir_peephole.scm), [090_rtyper.scm](../frontend/090_rtyper.scm) | **完了** | 3-Stage モジュラーブートストラップ完全一致・`ulisp-boot` **5.45 MB → 5.33 MB** |
| **[#985](../../docs/issues/closed/985-enable-safepoint-transparent-rtyper-unboxing-and-unboxed-fast-call-abi.md)・[#986](../../docs/issues/closed/986-pin-scheme-counted-loop-registers-and-hoist-cold-safepoints.md)** | Step 1: Safepoint 透過アンボックス + TRMC `+` / Unboxed ABI / カウントループ SCEV ＆ Freestanding 分割リンク | [090_rtyper.scm](../frontend/090_rtyper.scm), [124_lir_call_abi.scm](../lir/124_lir_call_abi.scm), [125_lir_continuation.scm](../lir/125_lir_continuation.scm), [133_lir_peephole.scm](../lir/133_lir_peephole.scm), [140e_x86_runtime_stubs.scm](../backend/140e_x86_runtime_stubs.scm), [142_backend_x86_freestanding.scm](../backend/142_backend_x86_freestanding.scm) | **完了** | **`fib_30` 1.77ms (0.89x Pure C)**, **`loop_10m` 0.33ms (0.68x)**, **`ack_3_7` 0.33ms (0.34x)**, **全6バイナリ 11,400–12,512 B (0.71–0.78x Pure C)** |
| **[#982](../../docs/issues/closed/982-fuse-x86-64-addressing-modes-and-eliminate-redundant-mov-chains.md)・[#984](../../docs/issues/closed/984-eliminate-redundant-movsxd-sign-extensions-and-compact-x86-codegen.md)・[#987](../../docs/issues/closed/987-implement-per-symbol-section-splitting-and-pass-144-dead-section-gc.md)** | Step 2: `[base+disp]` 融合・3命令 LEA 融合・ブロックスロット回収・整数定数畳み込み・%rax 呼出前 DCE・アグリゲート事前配置・Pass 144 Section GC | [c99_lower_mir.scm](../frontend_c/c99_lower_mir.scm), [c99_lower_abi.scm](../frontend_c/c99_lower_abi.scm), [lower_to_lir.scm](../frontend_c/lower_to_lir.scm), [132_lir_braun_ssa.scm](../lir/132_lir_braun_ssa.scm), [133_lir_peephole.scm](../lir/133_lir_peephole.scm), [143_backend_x86_peephole.scm](../backend/143_backend_x86_peephole.scm), [elf64_builder.scm](../backend/elf64_builder.scm) | **完了** | **Lua 33 TU `.text` `398,477 → 233,383 B` (GCC `-O2` に勝利)**、`lua_ulisp` `667,592 → 392,208 B`、`all.lua` `1.280 → 0.950 s` |
| **[#983](../../docs/issues/closed/983-extend-c99-ssa-mem2reg-and-register-allocation-for-complex-cfgs.md)・[#973](../../docs/issues/closed/973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md)・[#976](../../docs/issues/closed/976-implement-ssa-loop-analysis-and-licm-pass.md)** | Step 3: `L_mir_ssa` SCCP/GVN/LICM/ADCE・`'loop-info` 解析・Pass 133 `133a..133g` 分解・C99 `%r12` 昇格・部分エスケープ CFG-DSE・スロット圧縮 | [132_lir_braun_ssa.scm](../lir/132_lir_braun_ssa.scm), [133_lir_peephole.scm](../lir/133_lir_peephole.scm), [pass_manager.scm](../compiler/pass_manager.scm), [c99_lower_mir.scm](../frontend_c/c99_lower_mir.scm), [c99_lower_abi.scm](../frontend_c/c99_lower_abi.scm), [160_backend_c.scm](../backend/160_backend_c.scm) | **完了** | **Lua `%rsp` `21,222 → 12,283 (-42.1%)`・ストア `-31.1%`**, `.text` `227,934 B`, `lua_ulisp` `388,112 B`, `all.lua` `0.900 s`, `calls.lua` `0.115 s (-27%)`, `fib` `0.141 s` |
| **[#988](../../docs/issues/closed/988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md)・[#989](../../docs/issues/closed/989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md)** | Hardening: C99 5オペランド明示 `abi_info`・Scheme `%store`/`%atomic-cas!` WB `nanopass_meta` 契約・Pass 133 厳密生存解析 | [nanopass_meta.scm](../compiler/nanopass_meta.scm), [lir_lang.scm](../lir/lir_lang.scm), [lir_verifier.scm](../lir/lir_verifier.scm), [c99_lower_abi.scm](../frontend_c/c99_lower_abi.scm), [133_lir_peephole.scm](../lir/133_lir_peephole.scm) | **完了** | **Lua 33 TU `size -B` `.text` `227,623 → 224,729 B`**（純 `.text` `213,342 B`）、`lua_ulisp` **`384,016 B (1.22x)`**、`%rsp` **`11,406 (-46.3%)`**、Sanitizer Lua E2E 20/20・`test_call_cc` 22/22・`make test` 全 PASS |
| **[#990](../../docs/issues/closed/990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md)** | `%rsp` 80% 削減: 大域安全区間彩色・XMM 昇格・型付き/縮小スタック転送・`push`/`pop` プロローグ | [132_lir_braun_ssa.scm](../lir/132_lir_braun_ssa.scm), [133_lir_peephole.scm](../lir/133_lir_peephole.scm), [140a_x86_isel.scm](../backend/140a_x86_isel.scm), [140c_x86_layout.scm](../backend/140c_x86_layout.scm), [c_driver_module_header.scm](../compiler/c_driver_module_header.scm) | **完了** | **Lua 33 TU `%rsp` `21,222 → 3,849 (-81.9%)`**, `(%rsp)` `9,471 → 3,162`, 純 `.text` **`190,210 B`** (`size -B` **`201,597 B`**, GCC `-14.5%`), `lua_ulisp` **`347,152 B (1.11x)`**, `all.lua` **`0.780 s (1.70x)`**・171/171 checkpoint PASS |
| **[#991](../../docs/issues/closed/991-beat-gcc-pure-text-code-size-on-lua-33-tu.md)** | Lua 33 TU 純 `.text` GCC `-O2` 撃破: `disp8` ホットスロット順・符号拡張/キャスト削減・アキュムレータ短符号化・Peephole/TCO | [133_lir_peephole.scm](../lir/133_lir_peephole.scm), [140c_x86_layout.scm](../backend/140c_x86_layout.scm), [140d_x86_emit.scm](../backend/140d_x86_emit.scm), [143_backend_x86_peephole.scm](../backend/143_backend_x86_peephole.scm), [144a_x86_assembler.scm](../backend/144a_x86_assembler.scm), [c99_lower_mir.scm](../frontend_c/c99_lower_mir.scm), [c99_lower_abi.scm](../frontend_c/c99_lower_abi.scm) | **完了** | **Lua 33 TU 純 `.text` `190,210 → 183,288 B` (GCC 13 `-O2` `183,482 B` / 直接 `183,322 B` を撃破)**、`size -B` **`194,675 B` (-17.5%)**、`lua_ulisp` **`338,960 B (1.08x)`**、`%rsp` **`3,474 (-83.6%)`**、`movsxd` **`3,751 → 2,881`**・171/171 checkpoint & 3-Stage Bootstrap PASS |
| **[#992](../../docs/issues/closed/992-beat-gcc-execution-speed-on-lua-547-workloads.md)** | C99 実行速度最適化（Intra-TU 静的インライン、Call-spanning GPR/XMM Regalloc、純 Scheme 0-push `c99_fast_rt.scm`、`rax` callee-kill、`shl+add->lea`） | [132_lir_braun_ssa.scm](../lir/132_lir_braun_ssa.scm), [133_lir_peephole.scm](../lir/133_lir_peephole.scm), [140a_x86_isel.scm](../backend/140a_x86_isel.scm), [143_backend_x86_peephole.scm](../backend/143_backend_x86_peephole.scm) | **完了 (安定版)** | **7回中央値**: **`string_pattern_pack` `0.948x` (GCC 勝利)**, **`table_hash_array` `0.993x` (GCC 勝利)**, `all.lua` **`1.016x`** (171/171 PASS), `vm_arith_loop` **`1.031x`**, `big.lua` **`1.052x`**, `fib_recursion` **`1.085x`**, `coroutine_gc_churn` **`1.153x`** (`#1005` へ継続) |

---

## 3. Scheme ネイティブ AOT コンパイラ比較計測 (`2026-11-30` Step 3 完了時再計測)

Scheme コア言語（R7RS）の 6 種標準ワークロードについて、`python3 ulisp/benchmarks/benchmark_c_vs_x86.py --iterations 30 --warmup 5 --include-schemes`（30 反復 + 5 ウォームアップ、`bin/ulisp-boot` + GCC 13 `-O2`）で再計測した最新結果は以下の通りです（過去の正典ベースライン初期記録は [benchmarks/BASELINE.md](../benchmarks/BASELINE.md) を参照）。

| ワークロード | ULisp x86-64 Native (ms) | ULisp C `-O2` (ms) | Pure C `-O2` (ms) | Chez Scheme (ms) | Gauche (ms) | 対 Pure C 比率 | x86 / Pure C バイナリサイズ |
| :--- | ---: | ---: | ---: | ---: | ---: | :---: | :---: |
| **Fibonacci (`fib 30`)** | **1.84 ± 0.22** *(med: 1.79)* | 2.14 ± 0.16 | 1.89 ± 0.26 | 49.16 ± 1.94 | 77.16 ± 4.29 | **0.97x (Pure C 勝利)** | **11,400 B** / 16,048 B (**0.71x**) |
| **Tail-Recursive Loop (10M)** | **0.35 ± 0.05** *(med: 0.34)* | 0.56 ± 0.09 | 0.53 ± 0.06 | 65.35 ± 5.92 | 194.52 ± 22.09 | **0.65x (Pure C 勝利)** | **11,400 B** / 16,016 B (**0.71x**) |
| **Ackermann (`ack 3 7`)** | **0.35 ± 0.05** *(med: 0.33)* | 0.91 ± 1.02 | 1.00 ± 0.09 | 48.34 ± 2.78 | 75.21 ± 14.95 | **0.34x (Pure C 勝利)** | **11,400 B** / 16,048 B (**0.71x**) |
| **Higher-Order Closure (1M)** | **0.38 ± 0.06** *(med: 0.37)* | 0.54 ± 0.07 | 0.56 ± 0.07 | 50.50 ± 4.37 | 59.18 ± 3.23 | **0.67x (Pure C 勝利)** | **11,408 B** / 16,024 B (**0.71x**) |
| **List Alloc & Traverse (100k)** | **1.35 ± 0.17** *(med: 1.31)* | 1.88 ± 0.31 | 1.33 ± 0.15 | 45.77 ± 1.36 | 44.98 ± 1.96 | **1.02x** *(対 Chez 33.9倍)* | **12,456 B** / 16,104 B (**0.77x**) |
| **Vector Indexing & Traverse (100k)** | **0.93 ± 0.10** *(med: 0.91)* | 1.36 ± 0.17 | 0.83 ± 0.06 | 45.95 ± 0.79 | 42.34 ± 0.85 | **1.12x** *(対 Chez 49.4倍)* | **12,512 B** / 16,104 B (**0.78x**) |

> **2026-12-05 `#992` 完了後最新実測**: [Issue #992 (Closed 安定版)](../../docs/issues/closed/992-beat-gcc-execution-speed-on-lua-547-workloads.md)（Intra-TU 静的関数インライン展開、Call-spanning 安全 Regalloc、純 Scheme 高速アロケータ [c99_fast_rt.scm](../runtime/c99_fast_rt.scm) の 0-push リーフ化、`call` 前 `rax` 死滅解析、TCO 無フレーム化、`shl+add -> lea` 融合等）反映後、1-warmup + 7-run 逐次中央値計測にて **`string_pattern_pack` `0.948x` (`0.083733 s` vs GCC `0.088294 s`)**・**`table_hash_array` `0.993x` (`0.069480 s` vs GCC `0.069952 s`)** で GCC 13.3 `-O2` を撃破し、**`all.lua` `1.016x` (`0.451981 s` vs `0.444857 s`, 171/171 checkpoint PASS)**・`vm_arith_loop` `1.031x`・`big.lua` `1.052x`・`fib_recursion` `1.085x`・`coroutine_gc_churn` `1.153x` まで迫りました（`lua_ulisp` `393,768 B`, `libc.a` `603,016 B`；全安定化ゲート `test_c99_e2e` 14/14・`test_c99_pch_opt` 28/28・`test_aot` Stage 2==Stage 3・`test_lua_selfhost_e2e.sh` 完了時 `locals.lua`/`math.lua`/`sort.lua`/`table_hash_array`/`string_pattern_pack` GCC 超え PASS）。残り 5 種目を含めた全面撃破 `< 1.000x` は [Issue #1005 (Open)](../../docs/issues/1005-beat-gcc-o2-across-all-lua-547-workloads.md) に引き継いでいます（詳細表は [BASELINE.md](../benchmarks/BASELINE.md) §16 参照）。
>
> **2026-12-02 `#991` 完了後最新実測**: [Issue #991](../../docs/issues/closed/991-beat-gcc-pure-text-code-size-on-lua-33-tu.md)（`disp8` ホットスロット配置、callee-saved 拡張保持・同型 `< 64`-bit キャスト省略、`%rbp` 優先彩色、アキュムレータ imm32 短符号化、`140c` 重なり幅対応 ＆ リーフ `push`/`pop`、`143` `jcc` 反転・`movsxd`/`movzx`/`setcc` 融合・フレームレス TCO 等）反映後、Lua 5.4.7 33 TU の `readelf -SW` 純粋 `.text` セクション合算は **`183,288 B`**（GCC 13 `-O2` 直接実測 `183,322 B` 比 **`-34 B`**、§13 基準 `183,482 B` 比 **`-194 B`**、`#990` 比 **`-6,922 B / -3.64%`**）となり純粋 `.text` で GCC `-O2` を撃破しました。`size -B` `.text` 合算は **`194,675 B`**（GCC `-O2` 比 `-17.5%`）、静的 ELF `lua_ulisp` は **`338,960 B` (`1.08x` vs 動的 `lua_gcc`)**、`%rsp` 参照 **`3,474`**（`-83.6%`）、`movsxd` **`2,881`**、`all.lua` 171 チェックポイント・3-Stage ブートストラップ・全ゲート PASS です（詳細表は [BASELINE.md](../benchmarks/BASELINE.md) §14 参照；実行速度は [#992](../../docs/issues/closed/992-beat-gcc-execution-speed-on-lua-547-workloads.md)、メモリ削減は [#998](../../docs/issues/closed/998-reduce-ulisp-compiler-bootstrap-memory-footprint.md) 参照）。
>
> **2026-12-02 `#990` 完了後実測**: [Issue #990](../../docs/issues/closed/990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md)（大域安全区間 callee-saved 彩色、XMM 浮動小数点昇格、型付き/縮小転送と呼出跨ぎキャッシュ、callee-saved `push`/`pop` & 必要量ベースフレーム）反映後、Lua 33 TU の `%rsp` 参照命令数は **`3,849`**（初期基線 `21,222` 比 **-81.9%**, `(%rsp)` メモリ参照 `3,162`）となり 80% 削減目標を達成しました。純粋 `.text` は **`190,210 B`**（`size -B` `201,597 B` / GCC `-14.5%`）、静的 ELF `lua_ulisp` は **`347,152 B` (1.11x GCC)**、`all.lua` は **0.780 s (1.70x GCC)**・`big.lua` **0.228 s (2.20x)**・`vm_arith_loop` **1.57x** です（詳細表は [BASELINE.md](../benchmarks/BASELINE.md) §13 参照）。
>
> **2026-12-01 `#988`/`#989` 完了後実測**: [Issue #988](../../docs/issues/closed/988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md)（C99 5 オペランド明示 `abi_info`）および [Issue #989](../../docs/issues/closed/989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md)（Scheme WB 契約恒久化）反映後の実測では、Lua 33 TU の `size -B` `.text` 合算は **`224,729 B`**（GCC 13 `-O2 -c` `235,900 B` 比 **-4.7%**）、純粋 `.text` は **`213,342 B`**（GCC `183,482 B` 比 +16.3%）、`%rsp` 参照命令は **`11,406`**（基線比 **-46.3%**、`lvm.o` `1,196`、`luaV_execute` フレーム `600 B`）、`lua_ulisp` 静的 ELF は **`384,016 B`**（対 `lua_gcc` **1.22x**）、`all.lua` **0.910 s**（1.54x GCC）、`ulisp-cc JOBS=4` ビルド **4.93 s**（対 `gosh` **12.50x**）です。関連 Issue: [#991](../../docs/issues/closed/991-beat-gcc-pure-text-code-size-on-lua-33-tu.md) (Closed) / [#992](../../docs/issues/closed/992-beat-gcc-execution-speed-on-lua-547-workloads.md) (Closed) / [#1005](../../docs/issues/1005-beat-gcc-o2-across-all-lua-547-workloads.md) (Open)（詳細表は [BASELINE.md](../benchmarks/BASELINE.md) §12 参照）。
>
> **2026-12-01 最終再計測（訂正・`#988/#989` 前）**: 追加修正（スタック圧縮、C99 呼び出し引数マスクの ABI 修正、Scheme LIR 側ゲート）後の実測では、Lua 33 TU の `%rsp` 命令は **`11,559`**（基線 `21,222` 比 **-45.5%**）、ストアは **`3,932`**（**-39.4%**）、`lua_ulisp` は **`388,112 B`**、`all.lua` は **0.790 s**（GCC 比 **1.80x**）、`big.lua` は **0.231 s**（**2.18x**）です。`size -B` `.text` 合算は **`227,623 B`**（同条件 GCC `-O2 -c` は `235,900 B`）ですが、純粋 `.text` は **`216,236 B`**（GCC は `183,482 B`）で GCC を下回れていません。`%rsp` 80% 削減と実行速度での GCC 超えは**未達**です。詳細は [BASELINE.md](../benchmarks/BASELINE.md) の §11 を参照してください。以下の 2026-11-30 の数値は修正前の履歴です。
>
> **2026-11-30 Step 3 完了時の成果（Issues #983・#973・#976）**:
> - **Lua 5.4.7 33 TU `.text` & 静的 ELF のさらなる圧縮**: `size -B .text` を **`233,383 → 227,934 B`**（純粋 `.text = 216,547 B`、GCC 33 `.o` 比 `-7.0%`）、`lua_ulisp` を **`392,208 → 388,112 B`**、総命令数を **`57,975 → 56,408`**（対 GCC `1.12x`）へ縮小。
> - **`%rsp` アクセス ＆ ストアの劇的削減**: 33 TU `%rsp` 命令を **`21,222 → 12,283 (-42.1%)`**、`%rsp` ストアを **`6,489 → 4,470 (-31.1%)`** へ削減。
> - **Lua ＆ Scheme 双方の実行速度向上**: `all.lua` を **0.900 s**（`calls.lua` `0.1576 → 0.1148 s`, `constructs.lua` `0.0807 → 0.0561 s`）、`fib_recursion` を `0.1407 s`、`string_pattern_pack` を `0.2266 s`（`-16.8%`）へ高速化。Scheme 側も **`fib 30` (`0.97x`)・`loop 10M` (`0.65x`)・`ack 3 7` (`0.34x`)・`closure 1M` (`0.67x`)** の 4 種目で Pure C `-O2` を撃破。

---

## 4. ベンチマーク再現コマンド一覧 / Reproduction Commands

```bash
# 1. Lua 5.4.7 全 33 TU ビルド (bin/ulisp-cc) + 公式テストスイート (all.lua / big.lua) + GCC vs ULisp 性能・サイズ比較計測
make -C ulisp test_ulisp_cc_native
# -> 最新計測テーブルが ulisp/build/lua_perf_comparison.md 及び .json に出力される

# 2. Scheme ネイティブ AOT vs Portable C vs Pure C vs Chez / Gauche ベンチマーク実行 (30反復)
python3 ulisp/benchmarks/benchmark_c_vs_x86.py --iterations 30 --warmup 5 --include-schemes

# 3. Synapse 並行処理ベンチマーク (10万マイクロタスク / STW-GC ゼロ遅延 / スケーリング / 回帰ゲート)
make -C ulisp bench_concurrency bench_scaling bench_concurrency_gate
```
