# ULisp ベンチマーク・性能実測リファレンス (`ref_benchmarks.md`)

- **最終計測・更新日**: `2026-11-29`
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

> **補足（#928 / #987 以降の測定形式と GCC 比較）**: #927 以前はホスト `ld` による動的リンク ELF だったため `lua_ulisp` に Lua 33 TU 分のみのセクションが含まれていました。#928 以降の `lua_ulisp` は Pass 144 自前静的 ELF リンカで ULisp 自前ビルド `musl libc`（220 メンバ）と完全静的リンクし、ELF セクションヘッダを省略した 2 本の `PT_LOAD` セグメント直出力形式（2026-11-29 Step 2 完了時点: `R E`: `368,640 B`, `RW`: ファイル `23,568 B` / メモリ `28,424 B`、**計 `392,208 B`**）となっています。一方 `lua_gcc`（`313,904 B`）は `glibc` 動的リンク版です。Lua 33 TU 単体のオブジェクト `size -B` `.text` 合算値は **`233,383 B`**（`readelf -SW` 純粋 `.text` は **`221,996 B`**、`.rodata = 11,387 B`）であり、同一条件の GCC 13.3 `-O2 -c` 33 TU `size -B` 合算値（**`245,201 B`**）および従来基準 `lua_gcc` `.text`（`267,873 B`）の**双方を下回りました（-4.8% 〜 -12.9%）**。

| 指標 (Metric) | `lua_gcc` (GCC 13.3 `-O2`) | `lua_ulisp` (Initial #925) | `lua_ulisp` (After #934) | `lua_ulisp` (After #927) | `#928–#981` (2026-11-28) | **最新 2026-11-29 Step 2 (#982/#984/#987)** | `#928–#981` → 最新 変化 | 現在の対 GCC 比率 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Total ELF File Size** | 313,904 B *(動的)* | 1,048,592 B | 696,336 B | 520,208 B | 667,592 B *(静的 musl 込)* | **392,208 B** *(静的 `musl libc` 込)* | **-275,384 B (-41.2%)** | **1.25x** *(静的 libc 込)* |
| **`.text` (33 Lua TUs `.o`, `size -B`)** | 267,873 B *(33 `.o` GCC `-O2`: 245,201 B)* | 975,001 B | 622,032 B | 445,141 B | 398,477 B | **233,383 B** *(純 `.text` `221,996 B`)* | **-165,094 B (-41.4%)** | **0.87x** *(対 33 `.o`: **0.95x 勝利**)* |
| **`.data` (33 Lua TUs `.o`)** | 6,064 B | 6,264 B | 6,264 B | 6,264 B | 4,952 B | **4,952 B** | ±0 B | **0.82x** |
| **`.bss` (33 Lua TUs `.o`)** | 56 B | 64 B | 64 B | 64 B | 16 B | **16 B** | ±0 B | **0.29x** |
| **総機械語命令数 (`objdump -d`)** | 50,180 命令 | 322,305 命令 | 148,632 命令 | 102,456 命令 | 98,665 命令 | **57,975 命令** *(Lua 33 `.o`)* | **-40,690 命令 (-41.2%)** | **1.16x** |
| **`sub/add rsp` 命令数** | 889 命令 | — | — | — | 1,956 命令 | **1,950 命令** *(Lua 33 `.o`)* | -6 命令 | **2.19x** |
| **`xor r10, r10` / `%al` setup** | 2 / 0 命令 | — | — | 0 / — | 0 / 0 命令 | **0 / 0 命令** | ±0 | **0.00x / 1.00x** |
| **`%rsp` 相対命令数 (`[rsp...]`)** | 2,319 命令 | — | 23,730 命令 | 22,020 命令 | 21,222 命令 | **13,510 命令 (`23.3%`)** | **-7,712 命令 (-36.3%)** | — |
| ├ `%rsp` ストア命令数 (`rsp_store`) | 916 命令 | — | 6,955 命令 | 6,802 命令 | 6,489 命令 | **5,448 命令** | **-1,041 命令 (-16.0%)** | — |
| **`movsxd` 命令数 (`objdump -M intel`)** | — | — | — | — | — | **3,744 命令** *(Lua 33 `.o`)* | — | — |
| **`nop` パディング命令数** | 2,116 命令 | 130,175 命令 | 8,084 命令 | 7,584 命令 | 8,071 命令 | **0 命令 (`0.00%`)** | **-8,071 命令 (-100%)** | **0.00x** |

```mermaid
xychart-beta
    title "Lua 5.4.7 .text Code Size Progression (KB)"
    x-axis ["lua_gcc", "#925 Init", "After #933", "After #934", "After #935", "After #936", "After #927", "2026-11-28", "2026-11-29 Step 2"]
    y-axis "Code Size (.text KB)" 0 --> 1000
    bar [261.6, 952.1, 832.2, 607.5, 542.1, 507.5, 434.7, 389.1, 227.9]
```

---

### 2.2 公式テストスイート (`all.lua` 全 26 モジュール & `big.lua`) 実行時間比較

`make -C ulisp test_ulisp_cc_native` および [test_lua_selfhost_e2e.sh](../tests/test_lua_selfhost_e2e.sh) で実行された公式 Lua 5.4.7 テストスイート（171 チェックポイント行・GC メモリ収束が `lua_gcc` と差分ゼロで完全一致、2026-11-29 実測）の結果：

> ※ `lua_ulisp` はホスト `glibc` ではなく **ULisp コンパイル版 `musl libc` (`#928`)** を静的リンクしているため、文字列操作・`malloc`・`libm` 計算も含めて全ユーザ空間コードが ULisp 生成コードとして計測されています。

| スイート / モジュール | `lua_gcc` (GCC `-O2`) | `lua_ulisp` (After #927) | `lua_ulisp` (2026-11-28) | **最新 `lua_ulisp` (2026-11-29 Step 2)** | 対 GCC 比率 (最新) | 検証ステータス |
| :--- | ---: | ---: | ---: | ---: | ---: | :---: |
| **Official `all.lua` (`_U=true`, 全 26 モジュール合計)** | 0.510 s | 0.870 s | 1.280 s | **0.950 s** | **1.86x** | PASS (`final OK !!!`) |
| **Heavy `big.lua` (非 soft 大規模テーブル＆コルーチン)** | 0.104 s | 0.198 s | 0.363 s | **0.235 s** | **2.25x** | PASS |
| `all.lua` module: `calls.lua` | 0.0669 s | 0.2011 s | 0.2770 s | **0.1576 s** | **2.36x** | PASS |
| `all.lua` module: `locals.lua` | 0.1052 s | 0.1266 s | 0.2277 s | **0.2017 s** | **1.92x** | PASS |
| `all.lua` module: `cstack.lua` | 0.0732 s | 0.0942 s | 0.1304 s | **0.1210 s** | **1.65x** | PASS |
| `all.lua` module: `constructs.lua` | 0.0301 s | 0.0618 s | 0.0885 s | **0.0807 s** | **2.68x** | PASS |
| `all.lua` module: `db.lua` | 0.0254 s | 0.0507 s | 0.0623 s | **0.0403 s** | **1.59x** | PASS |
| `all.lua` module: `math.lua` | 0.0130 s | 0.0410 s | 0.0739 s | **0.0489 s** | **3.76x** | PASS |
| `all.lua` module: `sort.lua` | 0.0166 s | 0.0388 s | 0.0372 s | **0.0256 s** | **1.54x** | PASS |
| `all.lua` module: `nextvar.lua` | 0.0143 s | 0.0221 s | 0.0371 s | **0.0355 s** | **2.48x** | PASS |
| `all.lua` module: `errors.lua` | 0.0047 s | 0.0096 s | 0.0171 s | **0.0128 s** | **2.73x** | PASS |

---

### 2.3 決定論的 Lua VM マイクロベンチマーク比較 (`os.clock()`, 2026-11-29 実測)

5 種類の代表的な VM ワークロードにおける `lua_gcc` vs `lua_ulisp`（ULisp 自前ビルド `musl libc` 静的リンク版）の実行時間および出力チェックサム完全一致検証：

| ワークロード | 内容・反復回数 | `lua_gcc` (s) | `lua_ulisp` (After #927) | `lua_ulisp` (2026-11-28) | **最新 `lua_ulisp` (2026-11-29 Step 2)** | 対 GCC 比率 (最新) | チェックサム完全一致検証 |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | :---: |
| **`table_hash_array`** | 配列 25万件 + ハッシュ表 10万件 挿入＆探索 | 0.0872 s | 0.1229 s | 0.2304 s | **0.1556 s** | **1.78x** | Exact Match (`67500300000`) |
| **`string_pattern_pack`** | `string.format` + `match` + `pack`/`unpack` 10万回 | 0.0996 s | 0.1924 s | 0.3448 s | **0.2725 s** | **2.74x** | Exact Match (`16250125000`) |
| **`fib_recursion`** | 再帰関数呼び出し `fib(31)` (2,692,537 回呼び出し) | 0.0910 s | 0.2809 s | 0.3124 s | **0.1614 s** | **1.77x** | Exact Match (`1346269`) |
| **`coroutine_gc_churn`** | コルーチン `resume`/`yield` + 短命テーブル 20万個 GC | 0.0290 s | 0.0774 s | 0.1269 s | **0.0974 s** | **3.36x** | Exact Match (`40000600000`) |
| **`vm_arith_loop`** | 整数ビット演算 + IEEE754 浮動小数点ループ 500万回 | 0.0961 s | 0.3417 s | 0.4102 s | **0.1868 s** | **1.94x** | Exact Match (`37491572188592:625001.50`) |

---

### 2.4 C99 `.sbi` PCH ＆ ネイティブ AOT ドライバ (`bin/ulisp-cc`) ビルド性能実測 (#927, #932, #945)

| ビルド対象 / 測定モード | 比較ベースライン (`no-PCH` / `gosh`) | 高速化後 (`with-PCH` / `bin/ulisp-cc`) | 高速化率 | バイナリ / `.o` 一致性 |
| :--- | ---: | ---: | :---: | :--- |
| **4-TU ヘッダ共有 C99 スイート (`test_c99_pch_and_opt.sh`, 2026-11-28 実測)** | 3,763 ms (`no-PCH`) | **2,796 ms (`with-PCH`)** | **1.35x (-25.7%)** | 全 4 TU `.o` `cmp -s` 100% ビット一致 |
| **FUZZ_COUNT=500 (`-O2 -c`, `test_ulisp_cc_native`, 2026-11-29 実測)** | 82.218 s (`gosh`) | **3.048 s (`bin/ulisp-cc`)** | **26.97x 高速化** | C99 ファズ全 500 件 PASS |
| **Lua 5.4.7 全 33 TU ビルド + リンク (`test_ulisp_cc_native`, 2026-11-29 実測)** | 56.093 s (`gosh`) | **4.201 s (`bin/ulisp-cc`)** | **13.35x 高速化** | 全 33 TU `.o` SHA-256 ビット一致・Pass 144 静的バイナリ同等 |
| **Lua 5.4.7 `PROFILE_PHASES=1` (`JOBS=1` / `JOBS=4`, 2026-11-29 実測)** | 50,104.12 ms (`gosh JOBS=4`) | **7,625.57 ms (`JOBS=1`) / 4,788.59 ms (`JOBS=4`)** | **10.46x (`JOBS=4`)** | 全 33 TU `.o` + 静的バイナリ 34/34 SHA-256 一致・誤差 `< 0.08%` |

---

### 2.5 主要コンパイラ最適化マイルストーン (#927〜#987)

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
| **[#982](../../docs/issues/closed/982-fuse-x86-64-addressing-modes-and-eliminate-redundant-mov-chains.md)・[#984](../../docs/issues/closed/984-eliminate-redundant-movsxd-sign-extensions-and-compact-x86-codegen.md)・[#987](../../docs/issues/closed/987-implement-per-symbol-section-splitting-and-pass-144-dead-section-gc.md)** | Step 2: `[base+disp]` 融合・3命令 LEA 融合・ブロックスロット回収・整数定数畳み込み・%rax 呼出前 DCE・アグリゲート事前配置・Pass 144 Section GC | [c99_lower_mir.scm](../frontend_c/c99_lower_mir.scm), [c99_lower_abi.scm](../frontend_c/c99_lower_abi.scm), [lower_to_lir.scm](../frontend_c/lower_to_lir.scm), [132_lir_braun_ssa.scm](../lir/132_lir_braun_ssa.scm), [133_lir_peephole.scm](../lir/133_lir_peephole.scm), [143_backend_x86_peephole.scm](../backend/143_backend_x86_peephole.scm), [elf64_builder.scm](../backend/elf64_builder.scm) | **完了** | **Lua 33 TU `.text` `398,477 → 233,383 B` (GCC `-O2` `245,201 B` / `267,873 B` に勝利!)**, **`lua_ulisp` `667,592 → 392,208 B` (-41.2%, 静的 musl 込)**, **`all.lua` `1.280 → 0.950 s`**, **`vm_arith_loop` `0.410 → 0.187 s` (2.2x 高速化)** |

---

## 3. Scheme ネイティブ AOT コンパイラ比較計測 (`2026-11-29` Step 2 完了時再計測)

Scheme コア言語（R7RS）の 6 種標準ワークロードについて、`python3 ulisp/benchmarks/benchmark_c_vs_x86.py --iterations 30 --warmup 5 --include-schemes`（30 反復 + 5 ウォームアップ、`bin/ulisp-boot` + GCC 13 `-O2`）で再計測した最新結果は以下の通りです（過去の正典ベースライン初期記録は [benchmarks/BASELINE.md](../benchmarks/BASELINE.md) を参照）。

| ワークロード | ULisp x86-64 Native (ms) | ULisp C `-O2` (ms) | Pure C `-O2` (ms) | Chez Scheme (ms) | Gauche (ms) | 対 Pure C 比率 | x86 / Pure C バイナリサイズ |
| :--- | ---: | ---: | ---: | ---: | ---: | :---: | :---: |
| **Fibonacci (`fib 30`)** | **1.77 ± 0.12** *(med: 1.74)* | 2.12 ± 0.09 | 1.99 ± 0.25 | 49.96 ± 1.18 | 83.83 ± 7.97 | **0.89x (Pure C 勝利)** | **11,400 B** / 16,048 B (**0.71x**) |
| **Tail-Recursive Loop (10M)** | **0.33 ± 0.04** *(med: 0.33)* | 0.55 ± 0.05 | 0.49 ± 0.03 | 65.37 ± 2.93 | 204.64 ± 12.32 | **0.68x (Pure C 勝利)** | **11,400 B** / 16,016 B (**0.71x**) |
| **Ackermann (`ack 3 7`)** | **0.33 ± 0.05** *(med: 0.32)* | 0.57 ± 0.09 | 0.98 ± 0.05 | 50.21 ± 0.96 | 61.16 ± 0.83 | **0.34x (Pure C 勝利)** | **11,400 B** / 16,048 B (**0.71x**) |
| **Higher-Order Closure (1M)** | 0.58 ± 1.27 *(med: 0.34)* | 0.60 ± 0.19 | 0.50 ± 0.05 | 50.61 ± 1.49 | 60.47 ± 0.76 | **1.16x** *(med: 0.71x)* | **11,408 B** / 16,024 B (**0.71x**) |
| **List Alloc & Traverse (100k)** | 1.46 ± 0.18 *(med: 1.44)* | 1.69 ± 0.14 | 1.24 ± 0.19 | 50.21 ± 2.60 | 45.35 ± 0.73 | **1.18x** *(対 Chez 34.4倍)* | **12,456 B** / 16,104 B (**0.77x**) |
| **Vector Indexing & Traverse (100k)** | 1.04 ± 0.20 *(med: 0.98)* | 2.63 ± 1.60 | 0.82 ± 0.09 | 49.83 ± 2.37 | 45.03 ± 0.82 | **1.27x** *(対 Chez 47.9倍)* | **12,512 B** / 16,104 B (**0.78x**) |

> **2026-11-29 Step 2 完了時の成果（Issues #982・#984・#987）**:
> - **Lua 5.4.7 33 TU `.text` で GCC `-O2` 撃破**: `398,477 B`（2026-11-28）から **`233,383 B`**（`size -B`, 純粋 `.text = 221,996 B`）へ **-41.4%** 削減し、GCC 13.3 `-O2` 33 TU（`245,201 B`）および `lua_gcc`（`267,873 B`）の双方を上回るコンパクトさを実現。
> - **Pass 144 Section GC + musl `-O2` 圧縮**: 完全静的リンク `lua_ulisp` 全体（220 メンバの `musl libc.a` 含む）を **`667,592 B → 392,208 B`**（**-275,384 B / -41.2%**）へ削減。動的リンク版 `lua_gcc`（`313,904 B`）に対し `1.25x`（libc 静的同梱状態で約 +78 KB 差）まで肉薄。
> - **Scheme & C99 双方の実行速度向上**: Scheme 側は `fib_30` **1.77 ms**（0.89x Pure C）、`loop_10m` **0.33 ms**（0.68x）、`ack_3_7` **0.33 ms**（0.34x）と主要計算ベンチで Pure C に連勝、Lua `all.lua` も **1.280 s → 0.950 s**（1.86x GCC）・`vm_arith_loop` **0.410 s → 0.187 s**（2.2x 高速化）へ改善。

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
