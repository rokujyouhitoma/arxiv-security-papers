# ULisp ベンチマーク・性能実測リファレンス (`ref_benchmarks.md`)

- **最終計測・更新日**: `2026-12-06`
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
  - [#981 (`L_lir_core` 不動点最適化共通化 ＆ Verifier / StagePoly 契約厳格化)](../../docs/issues/closed/981-unify-lir-core-fixpoint-optimization-for-scheme-and-c99.md)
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
  - [#990 (`%rsp` 80% 削減・大域安全区間彩色・XMM 昇格・`push`/`pop` フレーム)](../../docs/issues/closed/990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md)
  - [#991 (Lua 33 TU 純 `.text` GCC `-O2` 撃破・命令圧縮)](../../docs/issues/closed/991-beat-gcc-pure-text-code-size-on-lua-33-tu.md)
  - [#992 (C99 / Lua 5.4.7 実行速度最適化：GCC -O2 近接 ＆ 2/7 ワークロード撃破安定版)](../../docs/issues/closed/992-beat-gcc-execution-speed-on-lua-547-workloads.md)
  - [#998 (セルフホストコンパイラ省メモリ化 ＆ GC 物理回収)](../../docs/issues/closed/998-reduce-ulisp-compiler-bootstrap-memory-footprint.md)
  - [#999 (インメモリ直結コンパイルパイプライン・`--emit-obj`・`--batch`・`BOOTSTRAP_IN_MEMORY=1`)](../../docs/issues/closed/999-implement-in-memory-compiler-pipeline-and-batch-test-runner.md)
  - [#1000 (`133_lir_peephole.scm` 分割 ＆ `fuse-window-rules` 律速解消による `-j4` ブートストラップ 23.5× 高速化)](../../docs/issues/closed/1000-split-133-lir-peephole-for-parallel-bootstrap-speedup.md)
  - [#1005 (Lua 5.4.7 全 7 ワークロードにおける GCC -O2 全面撃破 `< 1.000x`)](../../docs/issues/1005-beat-gcc-o2-across-all-lua-547-workloads.md)
  - [#1031 (真の階層型 JIT：Tier-0 バイトコード VM → Tier-1 CNG W^X ネイティブスラブ昇格)](../../docs/issues/closed/1031-implement-tiered-jit-from-bytecode-vm-to-cng-native.md)

---

## 1. 概要 / Overview

本ドキュメントは、ULisp コンパイラ基盤における以下の **2 大ベンチマーク体系**の最新実測結果と最適化推移を `ulisp/docs/` 配下に一元管理する**表を正本**としたリファレンスである（各フェーズの詳細ログ・環境情報は [benchmarks/BASELINE.md](../benchmarks/BASELINE.md) を参照）：

1. **C99 フロントエンド & ネイティブ x86-64 バックエンドによる Lua 5.4.7 実アプリケーション・ベンチマーク (`lua_gcc` vs `lua_ulisp`)**:
   - 無改変の公式 Lua 5.4.7 全 33 C 翻訳単位（約 30,000 行）をネイティブ AOT ドライバ `bin/ulisp-cc` (`-O2`, Issue #932) でコンパイルし、ULisp 自前ビルド版 `musl libc` と Pass 144 自前 ELF64 静的リンカ（Issue #928）で完全静的リンクした `lua_ulisp` と、ホスト GCC 13.3 (`-O2`) でビルドしたリファレンス `lua_gcc` の比較。
   - `make -C ulisp test_ulisp_cc_native`（内部で [tests/test_lua_selfhost_e2e.sh](../tests/test_lua_selfhost_e2e.sh) を起動）により自動計測・検証される。
2. **Scheme ネイティブ AOT & Portable C バックエンド比較計測 ([benchmarks/benchmark_c_vs_x86.py](../benchmarks/benchmark_c_vs_x86.py))**:
   - Freestanding x86-64 ネイティブバイナリ（libc 非依存）、Portable C バックエンド (`-O2`)、Pure C (`-O2`)、Chez Scheme、Gauche 間の実行レイテンシ・バイナリサイズ比較（30 回測定・5 回ウォームアップ）。

---

## 2. Lua 5.4.7 実アプリケーション・ベンチマーク (`lua_gcc` vs `lua_ulisp`)

### 2.1 バイナリサイズ・ELF セクション・機械語命令数の比較と最適化推移

| 指標 (Metric) | `lua_gcc` (GCC 13 `-O2`) | `#925` Init | `#927` After | `#928–#981` | Step 2 (`#982/#984/#987`) | Step 3 (`#983/#973/#976`) | `#988/#989` (12-01) | `#990` (12-02) | `#991` (12-02) | **`#992` 安定版 (12-05/06)** | 最新対 GCC 比率 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| **Total ELF File Size** | 313,904 B *(動的)* | 1,048,592 B | 520,208 B | 667,592 B *(静的)* | 392,208 B *(静的)* | 388,112 B *(静的)* | 384,016 B *(静的)* | 347,152 B *(静的)* | 338,960 B *(静的)* | **393,768 B** *(静的)* | **1.25x** *(静的 musl+rt)* |
| **`size -B` `.text` (33 `.o`)** | 267,873 B *(33 `.o`: 235,900 B / 245,201 B)* | 975,001 B | 445,141 B | 398,477 B | 233,383 B | 227,934 B | 224,729 B | 201,597 B | **194,675 B** | 253,638 B *(O2展開+整列)* | **0.95x** *(vs 267.9 KB)* |
| **純粋 `.text` (`readelf -SW`, 33 `.o`)** | 183,482 B *(直接 183,322 B)* | — | — | — | 221,996 B | 216,547 B | 213,342 B | 190,210 B | **183,288 B** | 243,030 B *(inline拡大)* | **1.32x** *(#991: 0.999x)* |
| **`.rodata` (33 `.o`)** | 6,239 B | — | — | — | 11,387 B | 11,387 B | 11,387 B | 11,387 B | 11,387 B | **10,608 B** | **1.70x** |
| **`.data` (33 `.o`)** | 6,064 B | 6,264 B | 6,264 B | 4,952 B | 4,952 B | 4,952 B | 4,952 B | 4,952 B | 4,952 B | 29,560 B *(JT+静的)* | **4.87x** |
| **`.bss` (33 `.o`)** | 56 B | 64 B | 64 B | 16 B | 16 B | 16 B | 16 B | 16 B | **16 B** | **16 B** | **0.29x** |
| **総機械語命令数 (`objdump -d`)** | 50,180 | 322,305 | 102,456 | 98,665 | 57,975 | 56,408 | 55,501 | 55,439 | **54,161** | 78,090 *(inline+nop込)* | **1.56x** *(#991: 1.08x)* |
| **`sub/add rsp` 命令数** | 889 | — | — | 1,956 | 1,950 | 1,922 | 1,922 | 576 | — | **558** | **0.63x** *(GCC 撃破)* |
| **`%rsp` 相対命令数 (`%rsp` 全出現)** | 2,319 | — | 22,020 | 21,222 | 13,510 | 12,283 | 11,406 | 3,849 | **3,474** | **3,487** | **-83.6%** *(vs `#928`)* |
| ├ `(%rsp` メモリアクセス / ストア | — / 916 | — | — / 6,802 | — / 6,489 | — / 5,448 | — / 4,470 | 9,471 / 4,286 | 3,162 / 1,048 | **2,786** / — | **2,828** / **1,068** | **-84.3%** *(store vs `#927`)* |
| **`movsxd` 命令数 (`objdump -M intel`)** | — | — | — | — | 3,744 | 3,729 | 3,725 | 3,751 | **2,881** | 3,616 | **-3.0%** *(vs Step 2)* |
| **`nop` パディング命令数** | 2,116 | 130,175 | 7,584 | 8,071 | 0 | 0 | 0 | 0 | 0 | 9,992 *(O2ループ整列)* | — |
| **`luaV_execute` 命令数 / フレーム** | — | — | — | — | — | — / 600 B | 758 `%rsp` / 600 B | 699 `%rsp` / 600 B | — / 600 B | **6,518i** *(初期12-05: 4,573i)* | — |
| **自前 `musl libc.a` / `c99_fast_rt.o`** | `glibc` *(動的)* | — | — | — | — | — | — | — | — | **`603,016 B` / 0-push** | `malloc 149i, realloc 58i, free 43i` |

#### 重量翻訳単位別 `%rsp` 出現数推移 (`objdump -d`)

| TU オブジェクト | Step 3 (`#983/#973/#976`) | `#988/#989` (`(%rsp`) | `#990` (`(%rsp`) | **`#992` (`(%rsp`)** | Step 3 → `#992` 削減率 |
| :--- | ---: | ---: | ---: | ---: | :---: |
| `lvm.o` | 1,873 | 1,196 *(1,136)* | 885 *(851)* | **659** *(622)* | **-64.8%** |
| `lcode.o` | 1,086 | 1,053 *(874)* | 429 *(341)* | **300** *(225)* | **-72.4%** |
| `lparser.o` | 1,064 | 1,058 *(888)* | 295 *(207)* | **361** *(267)* | **-66.1%** |
| `lstrlib.o` | 1,040 | 1,043 *(907)* | 477 *(420)* | **501** *(445)* | **-51.8%** |
| `lapi.o` | 748 | 714 *(571)* | 177 *(139)* | **163** *(130)* | **-78.2%** |
| `lauxlib.o` | 660 | 651 *(518)* | 173 *(127)* | **170** *(125)* | **-74.2%** |

```mermaid
xychart-beta
    title "Lua 5.4.7 size -B .text Code Size Progression (KB)"
    x-axis ["lua_gcc", "#925", "#933", "#934", "#935", "#936", "#927", "#981", "Step 2", "Step 3", "#988/#989", "#990", "#991", "#992"]
    y-axis "Code Size (.text KB)" 0 --> 1000
    bar [261.6, 952.1, 832.2, 607.5, 542.1, 507.5, 434.7, 389.1, 227.9, 222.6, 219.5, 196.9, 190.1, 247.7]
```

---

### 2.2 公式テストスイート (`all.lua` 全 26 モジュール & `big.lua`) 実行時間比較

| スイート / モジュール | `lua_gcc` (Step 3 基準) | `#981` (11-28) | Step 2 (11-29) | Step 3 (11-30) | `#988/#989` (12-01) | `#990` (12-02) | `#991` (12-02) | **`#992` E2E (12-06 `lua_gcc` / `lua_ulisp` / 比)** | **`#992` Phase 79 7回中央値 (`lua_gcc` / `lua_ulisp` / 比)** | ステータス |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| **Official `all.lua` (`_U=true`, 26 モジュール)** | 0.460 s | 1.280 s | 0.950 s | 0.900 s | 0.910 s (`1.54x`) | 0.780 s (`1.70x`) | 1.250 s (`1.44x`) | 0.470 s / **0.490 s** (**1.04x**) | 0.444857 s / **0.451981 s** (**1.016x**) | PASS (`171/171`) |
| **Heavy `big.lua` (非 soft)** | 0.104 s | 0.363 s | 0.235 s | 0.247 s | 0.319 s (`2.40x`) | 0.228 s (`2.20x`) | 0.495 s (`2.48x`) | 0.112 s / **0.108 s** (**0.96x** 勝利) | 0.092353 s / **0.097113 s** (**1.052x**) | PASS (`OK`) |
| `all.lua`: `calls.lua` | 0.0646 s | 0.2770 s | 0.1576 s | 0.1148 s | — | — | — | 0.0615 s / **0.0725 s** (**1.18x**) | — | PASS |
| `all.lua`: `locals.lua` | 0.1004 s | 0.2277 s | 0.2017 s | 0.1954 s | — | (`1.63x`) | — | 0.0987 s / **0.0905 s** (**0.92x** 勝利) | — | PASS |
| `all.lua`: `cstack.lua` | 0.0751 s | 0.1304 s | 0.1210 s | 0.1212 s | — | (`1.41x`) | (`1.39x`) | 0.0703 s / **0.0949 s** (**1.35x**) | — | PASS |
| `all.lua`: `constructs.lua` | 0.0291 s | 0.0885 s | 0.0807 s | 0.0561 s | — | — | — | 0.0281 s / **0.0271 s** (**0.96x** 勝利) | — | PASS |
| `all.lua`: `db.lua` | 0.0227 s | 0.0623 s | 0.0403 s | 0.0368 s | — | — | (`1.42x`) | 0.0215 s / **0.0263 s** (**1.22x**) | — | PASS |
| `all.lua`: `math.lua` | 0.0124 s | 0.0739 s | 0.0489 s | 0.0454 s | — | — | — | 0.0138 s / **0.0180 s** (**1.31x** / 12-05: **0.90x**) | — | PASS |
| `all.lua`: `sort.lua` | 0.0160 s | 0.0372 s | 0.0256 s | 0.0228 s | — | (`1.49x`) | (`0.87x`) | 0.0206 s / **0.0134 s** (**0.65x** 勝利) | — | PASS |
| `all.lua`: `nextvar.lua` | 0.0132 s | 0.0371 s | 0.0355 s | 0.0330 s | — | — | — | 0.0133 s / **0.0242 s** (**1.81x**) | — | PASS |
| `all.lua`: `errors.lua` | 0.0047 s | 0.0171 s | 0.0128 s | 0.0113 s | — | — | (`0.84x`) | 0.0050 s / **0.0064 s** (**1.29x**) | — | PASS |

---

### 2.3 決定論的 Lua VM マイクロベンチマーク比較 (`os.clock()`)

#### (A) 公式 E2E ハーネス (`test_lua_selfhost_e2e.sh`) 5 種ワークロード

| ワークロード | 内容・反復回数 | `#981` (11-28) | Step 2 (11-29) | Step 3 (11-30) | `#988/#989` (12-01) | `#990` (12-02) | `#991` (12-02) | **`#992` E2E (12-06 `lua_gcc` / `lua_ulisp` / 比)** | **`#992` Phase 79 7回中央値 (`lua_gcc` / `lua_ulisp` / 比)** | チェックサム完全一致 |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| **`vm_arith_loop`** | 整数ビット演算 + IEEE754 ループ 500万回 | 0.4102 s | 0.1868 s | 0.1699 s (`1.83x`) | 0.1640 s (`1.50x`) | 0.1381 s (`1.57x`) | 0.2606 s (`2.12x`) | 0.0956 s / **0.0862 s** (**0.90x** 勝利) | 0.065472 s / **0.067481 s** (**1.031x**) | `37491572188592:625001.50` |
| **`fib_recursion`** | 再帰呼出 `fib(31)` (2,692,537 回) | 0.3124 s | 0.1614 s | 0.1407 s (`1.67x`) | 0.1510 s (`1.66x`) | 0.1633 s (`2.11x`) | 0.2530 s (`1.92x`) | 0.0894 s / **0.0918 s** (**1.03x**) | 0.067843 s / **0.073637 s** (**1.085x**) | `1346269` |
| **`table_hash_array`** | 配列 25万 + ハッシュ 10万 挿入・探索 | 0.2304 s | 0.1556 s | 0.1560 s (`1.88x`) | 0.1687 s (`1.84x`) | 0.1428 s (`1.78x`) | 0.3083 s (`2.64x`) | 0.0865 s / **0.0828 s** (**0.96x** 勝利) | 0.069952 s / **0.069480 s** (**0.993x** 勝利) | `67500300000` |
| **`string_pattern_pack`** | `format` + `match` + `pack`/`unpack` 10万回 | 0.3448 s | 0.2725 s | 0.2266 s (`2.15x`) | 0.2561 s (`1.88x`) | 0.2118 s (`2.07x`) | 0.2673 s (`1.75x`) | 0.1023 s / **0.1065 s** (**1.04x** / 12-05: **0.96x**) | 0.088294 s / **0.083733 s** (**0.948x** 勝利) | `16250125000` |
| **`coroutine_gc_churn`** | `resume`/`yield` + 短命テーブル 20万個 GC | 0.1269 s | 0.0974 s | 0.0892 s (`3.31x`) | 0.1000 s (`2.50x`) | 0.0875 s (`3.15x`) | 0.1371 s (`3.09x`) | 0.0287 s / **0.0342 s** (**1.19x**) | 0.021356 s / **0.024623 s** (**1.153x**) | `40000600000` |

#### (B) 計算・メモリ集約 5 種ベンチマーク（3回中央値, `os.clock()`）

| ワークロード | `lua_gcc` (2026-11-30) | Step 3 `lua_ulisp` (2026-11-30) | Step 3 対 GCC 比率 | **`#992` `lua_gcc` (2026-12-06)** | **`#992` `lua_ulisp` (2026-12-06)** | **`#992` 対 GCC 比率** | チェックサム一致 |
| :--- | ---: | ---: | :---: | ---: | ---: | :---: | :---: |
| **`fib(35)`** | 0.4738 s | 0.8074 s | 1.70x | 0.5258 s | **0.5513 s** | **1.05x** | `9227465` |
| **`mandelbrot(1000)`** | 0.5322 s | 0.9606 s | 1.81x | 0.5496 s | **0.5707 s** | **1.04x** | `397380` |
| **`sum_loop(50M)`** | 0.2651 s | 0.5405 s | 2.04x | 0.2814 s | **0.2830 s** | **1.01x** | `1333106752` *(32-bit mask)* |
| **`table_hash(200k)`** | 0.2301 s | 0.3418 s | 1.49x | 0.1907 s | **0.2078 s** | **1.09x** | `60000300000` |
| **`closures(5M)`** | 0.4378 s | 1.7497 s | 4.00x | 0.4635 s | **0.4062 s** | **0.88x (GCC 勝利)** | `12500020000000` |

---

### 2.4 C99 `.sbi` PCH ＆ ネイティブ AOT ビルド／ブートストラップ性能実測 (#927, #932, #945, #988, #998, #999, #1000)

| ビルド対象 / 測定モード | Issue | 比較ベースライン (`no-PCH` / `gosh` / Legacy) | 高速化後 (`with-PCH` / `bin/ulisp-cc` / 新機構) | 高速化 / 削減率 | バイナリ / `.o` 一致性 |
| :--- | :---: | ---: | ---: | :---: | :--- |
| **4-TU ヘッダ共有 C99 (`test_c99_pch_and_opt.sh`, 11-28)** | #927 | 3,763 ms (`no-PCH`) | **2,796 ms (`with-PCH`)** | **1.35x (-25.7%)** | 全 4 TU `.o` `cmp -s` 100% ビット一致 |
| **FUZZ_COUNT=500 (`-O2 -c`, `test_ulisp_cc_native`, 11-30)** | #932 | 85.809 s (`gosh`) | **3.246 s (`bin/ulisp-cc`)** | **26.43x 高速化** | C99 ファズ全 500 件 PASS |
| **Lua 5.4.7 33 TU + リンク (`test_ulisp_cc_native`, 11-30)** | #932 | 51.628 s (`gosh`) | **5.321 s (`bin/ulisp-cc`)** | **9.70x 高速化** | 全 33 TU `.o` SHA-256 ビット一致・Pass 144 静的バイナリ同等 |
| **Lua 5.4.7 `PROFILE_PHASES=1` (`JOBS=1` / `JOBS=4`, 11-30)** | #945 | 45,361.77 ms (`gosh JOBS=4`) | **6,940.19 ms (`JOBS=1`) / 5,131.38 ms (`JOBS=4`)** | **8.84x (`JOBS=4`)** | 34/34 SHA-256 一致・誤差 `< 0.08%` |
| **Lua 5.4.7 33 TU (`#988/#989` 後 `profile_lua_build.py`, 12-01)** | #988 | 61,590.85 ms (`gosh JOBS=4`) | **9,322.81 ms (`JOBS=1`) / 4,925.69 ms (`JOBS=4`)** | **12.50x (`JOBS=4`)** | `PROFILE_PHASES=0/1` 34/34 SHA-256 一致 |
| **クリーン `-j4` 3-Stage ブートストラップ (`#998`, 12-02)** | #998 | `MEM_PER_JOB=7000 MB` (-j4 不可) | **Wall = 67.34 s** / 単体 MaxRSS **1,007.3 MB** (`-j4`) | **約 7× 省メモリ + 4並列完走** | Stage 2 == Stage 3 全 5 モジュール完全一致 |
| **`bin/ulisp-cc` Lua 33 TU ビルド (`#998`, 12-02)** | #998 | 1,757 MB (`MEM_PER_JOB=3000 MB`) | **839.4 MB** (`Wall = 10.68 s`, `MEM_PER_JOB=1200 MB`) | **-52.3%** (`< 1.0 GB` 達成) | 33/33 `.o` & ELF 100% SHA-256 一致 |
| **`test_ulisp_cc_native` (`#998`, 12-02)** | #998 | `gosh` | **4.619 s** (`FUZZ=500`, 24.04x) / **4.549 s** (`Lua 33 TU`, 13.22x) | **13.22×–24.04× 高速化** | 全 C99 Native AOT チェック PASS |
| **`--emit-obj --nostdlib` 単体 (`compiler_driver_in.scm`, 12-06)** | #999 | 0.490 s (`.s` + `--as --64`, 2プロセス) | **0.416 s** (1プロセス, 中間 `.s` 0 件) | **1.18x (-15.1%)** | Legacy `.s` + `--as` と 100% バイト一致 |
| **`--batch` 常駐 20 ジョブ `compile-link` (12-06)** | #999 | 2.908 s (40プロセス起動 + 20 `.o` I/O) | **2.757 s** (1プロセス起動, 中間 `.s`/`.o` **0 件**) | **1.05x (起動回数 40→1)** | 全生成 ELF 実行結果・`.o` 100% 一致・CWE-22/78 拒否 |
| **`BOOTSTRAP_IN_MEMORY=1 bootstrap_verify_modular` (12-06)** | #999 | Legacy `.s` + `--as` (`.s` 12 ファイル経由) | **`.o` 直出力** (中間 `.s` **0 件**) | **Stage 2 == Stage 3 完全一致** | 全 6 `.o` & 最終 ELF `d18455f2...` ビット一致 |
| **`lir_c99_opt_passes` 単体 ＆ `-j4 BOOTSTRAP_IN_MEMORY=1` (12-06)** | #1000 | ~1,080 s (`lir_c99_opt_passes`) / **1,912 s (31m52s, 3-Stage)** | **2.81 s (`lir_c99_opt_passes`) / 81.39 s (1m21s, 8モジュール 3-Stage)** | **384× (単体) / 23.5× (全体)** | 全 9 `.o` (Stage 2==Stage 3) ＆ ELF `2bb79287...` 完全一致 |
| **`make -C ulisp BOOTSTRAP_JFLAG=-j4 test_aot` 全工程 (12-06)** | #1000 | 34m07s (`2,047 s`) | **5m33s (`333.22 s`, Step 0〜35 + clean 3-Stage `.s`/`.o`/ELF)** | **6.14× 高速化** | Phase 1〜7 + 8 モジュール `.s`/`.o`/ELF 完全一致 PASS |

---

### 2.5 主要コンパイラ最適化マイルストーン (#927〜#1000)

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
| **[#998](../../docs/issues/closed/998-reduce-ulisp-compiler-bootstrap-memory-footprint.md)** | セルフホストコンパイラ省メモリ化・ビットセット生存解析・センチネル Fixpoint・`MADV_DONTNEED` 物理回収 | [133_lir_peephole.scm](../lir/133_lir_peephole.scm), [pass_manager.scm](../compiler/pass_manager.scm), [140e_x86_runtime_stubs.scm](../backend/140e_x86_runtime_stubs.scm) | **完了** | 単体 MaxRSS **6.88 GB → 827 MB (-87.7%)**, `-j4` ブートストラップ **67.34 s** 並列完走, `ulisp-cc` **839.4 MB (-52.3%)** |
| **[#999](../../docs/issues/closed/999-implement-in-memory-compiler-pipeline-and-batch-test-runner.md)** | インメモリ直結パイプライン (`%ir-*` 構造化 IR、`build-x86-64-elf-obj`、`link-elf64-relocatable-bytevectors`、`--emit-obj`、`--batch`、`BOOTSTRAP_IN_MEMORY=1`) | [140d_x86_emit.scm](../backend/140d_x86_emit.scm), [144a_x86_assembler.scm](../backend/144a_x86_assembler.scm), [144_backend_x86_elf.scm](../backend/144_backend_x86_elf.scm), [elf64_builder.scm](../backend/elf64_builder.scm), [driver.scm](../compiler/driver.scm), [Makefile](../Makefile) | **完了** | `compiler_driver` **`-15.1%` (`0.490 → 0.416 s`)**、`--batch` 中間 `.s`/`.o` **0 件**・CWE-22/78/400 保護、`BOOTSTRAP_IN_MEMORY=1` Stage 2 == Stage 3 全 `.o` & ELF 完全一致 |
| **[#1000](../../docs/issues/closed/1000-split-133-lir-peephole-for-parallel-bootstrap-speedup.md)** | `133_lir_peephole.scm` 5分割（`133a..133d`+ファサード）・LIR 4 並列モジュール化・`rule-lir-f64-store-load-forward` 指数律速解消 | [133_lir_peephole.scm](../lir/133_lir_peephole.scm), [133a..d](../lir/133a_lir_window_dse.scm), [module_header.scm](../compiler/module_header.scm), [Makefile](../Makefile) | **完了** | `BOOTSTRAP_IN_MEMORY=1` 3-Stage **`31m52s → 81.39 s (23.5×)`**、`test_aot` **`34m07s → 5m33s (6.14×)`**、`lir_c99_opt_passes` **`~18m → 2.81 s`**、全 9 `.o` & ELF `2bb79287...` 一致 |

---

## 3. Scheme ネイティブ AOT コンパイラ比較計測 (`2026-11-30` Step 3 完了時再計測)

| ワークロード | ULisp x86-64 Native (ms) | ULisp C `-O2` (ms) | Pure C `-O2` (ms) | Chez Scheme (ms) | Gauche (ms) | 対 Pure C 比率 | x86 / Pure C バイナリサイズ |
| :--- | ---: | ---: | ---: | ---: | ---: | :---: | :---: |
| **Fibonacci (`fib 30`)** | **1.84 ± 0.22** *(med: 1.79)* | 2.14 ± 0.16 | 1.89 ± 0.26 | 49.16 ± 1.94 | 77.16 ± 4.29 | **0.97x (Pure C 勝利)** | **11,400 B** / 16,048 B (**0.71x**) |
| **Tail-Recursive Loop (10M)** | **0.35 ± 0.05** *(med: 0.34)* | 0.56 ± 0.09 | 0.53 ± 0.06 | 65.35 ± 5.92 | 194.52 ± 22.09 | **0.65x (Pure C 勝利)** | **11,400 B** / 16,016 B (**0.71x**) |
| **Ackermann (`ack 3 7`)** | **0.35 ± 0.05** *(med: 0.33)* | 0.91 ± 1.02 | 1.00 ± 0.09 | 48.34 ± 2.78 | 75.21 ± 14.95 | **0.34x (Pure C 勝利)** | **11,400 B** / 16,048 B (**0.71x**) |
| **Higher-Order Closure (1M)** | **0.38 ± 0.06** *(med: 0.37)* | 0.54 ± 0.07 | 0.56 ± 0.07 | 50.50 ± 4.37 | 59.18 ± 3.23 | **0.67x (Pure C 勝利)** | **11,408 B** / 16,024 B (**0.71x**) |
| **List Alloc & Traverse (100k)** | **1.35 ± 0.17** *(med: 1.31)* | 1.88 ± 0.31 | 1.33 ± 0.15 | 45.77 ± 1.36 | 44.98 ± 1.96 | **1.02x** *(対 Chez 33.9倍)* | **12,456 B** / 16,104 B (**0.77x**) |
| **Vector Indexing & Traverse (100k)** | **0.93 ± 0.10** *(med: 0.91)* | 1.36 ± 0.17 | 0.83 ± 0.06 | 45.95 ± 0.79 | 42.34 ± 0.85 | **1.12x** *(対 Chez 49.4倍)* | **12,512 B** / 16,104 B (**0.78x**) |

---

### 3.1 高速インタプリタ3系統 (`bin/ulisp-vm` / `bin/ulisp-cng` / `bin/ulisp-jit`) / ILisp 比較計測 (Issue #1023 → #1024 → #1014)

同一の Scheme マイクロベンチマーク 4 種について、5 回計測中央値による性能比較、Cold CLI 起動レイテンシ、ピーク RSS、およびバイナリサイズ比較を以下に示す。

#### Cold CLI 起動・実行レイテンシ / バイナリサイズ / ピーク RSS（5回中央値）

| ワークロード | 期待値 | ILisp (Python eval) | `bin/ulisp-jit` (Cold CLI, `8.0 MB`) | `bin/ulisp-cng` (Cold CLI, `8.7 MB`) | **`bin/ulisp-vm` (Cold CLI, `1.3 MB`)** | `bin/ulisp-cng` (Warm W^X) | `bin/ulisp-vm` (Warm Dispatch) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **起動レイテンシ (`42`)** | `42` | `—` | `4.024 ms` (`13,732 KB`) | `29.735 ms` (`15,068 KB`) | **`1.030 ms`** (`13,732 KB`) | `—` | `—` |
| **`arith_let`** | `60` | `0.006 ms` | `4.075 ms` (`60`) | `29.608 ms` (`60`) | **`1.113 ms`** (`60`) | `0.0095 ms` (`60`) | **`0.0001 ms`** (`60`) |
| **`fact_12`** | `479001600` | `0.099 ms` | `4.093 ms` (`479001600`) | `29.981 ms` (`479001600`) | **`1.176 ms`** (`479001600`) | `0.0175 ms` (`479001600`) | **`0.0035 ms`** (`479001600`) |
| **`fib_15`** | `610` | `3.728 ms` | `6.147 ms` (`610`) | `30.623 ms` (`610`) | **`1.528 ms`** (`610`) | **`0.0226 ms`** (`610`, 対 ILisp **165x**) | `0.4675 ms` (`610`, 対 ILisp **8.0x**) |
| **`loop_10k`** | `49995000` | `18.808 ms` | `15.251 ms` (`49995000`) | `32.322 ms` (`49995000`) | **`2.608 ms`** (`49995000`) | **`0.0343 ms`** (`49995000`, 対 ILisp **548x**) | `1.5391 ms` (`49995000`, 対 ILisp **12.2x**) |

> [!NOTE]
> - `bin/ulisp-vm`（[Issue #1014](../../docs/issues/closed/1014-implement-aot-compiled-fast-bytecode-vm-scheme-interpreter.md)）は `compiler_passes.scm` をリンクしないためバイナリサイズ **`1.3 MB`**（`bin/ulisp-cng` 比 **6.7x 小型**）、Cold 起動 **`1.030 ms`**（同 **28.9x 高速**）、ピーク RSS `13,732 KB` と軽量であり、小〜中規模スクリプト／単体テストで最速の Cold スループットを示す。
> - `bin/ulisp-cng`（[Issue #1024](../../docs/issues/closed/1024-align-ulisp-cng-jit-with-aot-stdlib-and-r7rs-conformance.md) / `#1025`）は初回コンパイル＋`ulisp_host_export_table` 解決に約 `29 ms` を要するが、Warm Native W^X では `fib_15`（`0.0226 ms` / ILisp 比 **165x**・`ulisp-vm` 比 **20.7x**）および `loop_10k`（`0.0343 ms` / ILisp 比 **548x**・`ulisp-vm` 比 **44.9x**）で圧倒的なネイティブ計算スループットを発揮する（`N=500` 差分計測）。`bin/ulisp-vm` の Warm Dispatch 値もループ N 回実行（`arith_let` N=1000 / `fact_12` N=500 / `fib_15` N=20 / `loop_10k` N=50）のベースライン差分 5 回中央値。
> - `bin/ulisp-jit`（[Issue #1027](../../docs/issues/closed/1027-migrate-eval-and-ulisp-jit-to-shared-frontend-and-core-anf-ssot.md)）は `mini-eval` を完全廃止して共通 R7RS フロントエンド（`#1025`）＋ Core ANF ステージ多相評価器 SSOT（`#1026`）＋自動ループ計装メタトレーシング JIT へ統合した結果、バイナリサイズ `8.3 MB`、Cold CLI 5 回中央値は `arith_let` (`(+ (* a b) (- b a))` = `210`) **`9.30 ms`** / `fact_12` (`479001600`) **`8.51 ms`** / `fib_15` (`610`) **`24.16 ms`** / `loop_10k` (`49995000`) **`40.02 ms`**（全 4 ワークロード完全一致、20 回ホットループで `Dispatched Native JIT Loops: 18` 発火確認）、R7RS 923 件適合率は **`697/923`（`75.5%`、+131 PASS）** に到達した。

#### 統合ネイティブ実行系 (`bin/ulisp-jit` ⇄ `bin/ulisp-cng -> ulisp-jit`) JIT 着脱ベンチマーク (Issue #1028)

`bin/ulisp-jit` と `bin/ulisp-cng` を単一バイナリ（`9.52 MB`、`bin/ulisp-cng` は `ulisp-jit` へのシンボリックリンク、独立維持の `bin/ulisp-vm` は `1.26 MB`）へ統合し、`--no-jit` / `--jit` / `--mode=cng` 切替時の Cold CLI 5 回中央値およびピーク RSS（`/usr/bin/time -v`）を実測した結果：

| ワークロード | 期待値 | `ulisp-jit --no-jit` (`eval`) | `ulisp-jit --jit` (`trace`) | `ulisp-jit --mode=cng` (`W^X mmap`) | `ulisp-cng` (symlink) | `ulisp-vm` (独立維持) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`startup` (`42`)** | `42` | `5.59 ms` (`5,064 KB`) | `3.93 ms` (`5,064 KB`) | `29.51 ms` (`15,752 KB`) | `29.13 ms` (`15,752 KB`) | **`1.69 ms`** (`1,512 KB`) |
| **`arith_let`** | `210` | `4.13 ms` (`5,064 KB`) | `4.01 ms` (`5,064 KB`) | `29.65 ms` (`16,072 KB`) | `29.29 ms` (`16,072 KB`) | **`1.84 ms`** (`1,580 KB`) |
| **`fact_12`** | `479001600` | `4.30 ms` (`5,192 KB`) | `4.69 ms` (`5,192 KB`) | `30.37 ms` (`16,136 KB`) | `29.47 ms` (`16,136 KB`) | **`1.93 ms`** (`1,708 KB`) |
| **`fib_15`** | `610` | `11.05 ms` (`8,520 KB`) | `11.04 ms` (`8,520 KB`) | `29.41 ms` (`16,136 KB`) | `29.62 ms` (`16,136 KB`) | **`2.63 ms`** (`1,964 KB`) |
| **`loop_10k`** | `49995000` | `21.76 ms` (`22,088 KB`) | `22.56 ms` (`22,088 KB`) | `30.35 ms` (`16,136 KB`) | `30.14 ms` (`16,136 KB`) | **`3.06 ms`** (`2,092 KB`) |
| **`fib_20`** | `6765` | `81.30 ms` (`43,208 KB`) | `83.40 ms` (`43,208 KB`) | `29.58 ms` (`16,136 KB`) | `30.35 ms` (`16,136 KB`) | **`7.96 ms`** (`4,268 KB`) |
| **`fib_23`** | `28657` | `352.21 ms` (`166,344 KB`) | `340.53 ms` (`166,344 KB`) | `31.78 ms` (`16,136 KB`) | `30.63 ms` (`16,136 KB`) | **`24.15 ms`** (`12,588 KB`) |
| **`fib_25`** | `75025` | `1078.79 ms` (`427,080 KB`) | `1100.50 ms` (`427,080 KB`) | **`48.64 ms`** (`16,136 KB`) | `—` | `91.45 ms` (`30,252 KB`) |

- **ポイント**: `fib_25` において `--mode=cng`（JIT ON）は `--no-jit` 比 **22.2x 高速**・ピーク RSS **26.5x 省メモリ** を達成し、Cold 起動オーバーヘッドを含めても `ulisp-vm`（`91.45 ms`）を **1.88x 上回る** 性能を示した。小規模起動・インタラクティブ用途では `--no-jit` / `--jit` (`trace`) が `~4 ms` で起動し、20 回ホットループで `Dispatched Native JIT Loops: 18`（`--no-jit` では `mmap=0` / フック未登録）を確認済み。

#### CNG 初回起動固定コスト削減 ＆ 7 系統 Scheme 処理系比較 (Issue #1029)

`cng-jit-slab-mode?` 時の不要スタブ・未使用 GC (`gc-mode='none`) 除外（`140e`/`142`: `42` のスラブ `code-bytes` を `10,704 B → 2,255 B` へ 4.7x 縮小）、`ulisp_host_export_table` のゼロコピー遅延検索化、`%cng-compile-native-slab-with-fenv` の単一パスアセンブリ統合（`144a`）、および I/O 不要時の `flush-output-port` ラップ省略により、`ULisp CNG (JIT)` の Cold CLI 起動コストを `44.32 ms → 8.04 ms`（`/usr/bin/time -v` 計測 `8.98 ms`、ピーク RSS `7,692 KB`）へ削減し、**`fib_20`〜`loop_1m` を含む全計算ワークロードで Gauche 0.9.15・Chez 9.5.8・Guile 3.0.9・Chibi 0.9.1 を全面上回り、ピーク RSS も外部 4 処理系すべてを下回った**（5 回中央値、`/usr/bin/time -v`）。

| ワークロード | **ULisp CNG (JIT)** | **ULisp VM** (`1.26 MB`) | ULisp `--no-jit` | **Gauche 0.9.15** | **Chez Scheme 9.5.8** | **GNU Guile 3.0.9** | **Chibi-Scheme 0.9.1** |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`startup` (`42`)** | **`8.98 ms`** *(直計測 `8.04 ms`)* (`7,692 KB`) | **`1.58 ms`** (`1,512 KB`) | `4.29 ms` (`5,068 KB`) | `14.45 ms` (`16,136 KB`) | `48.60 ms` (`49,500 KB`) | `9.00 ms` (`9,204 KB`) | `155.01 ms` (`8,548 KB`) |
| **`arith_let`** | `9.18 ms` (`8,140 KB`) | **`1.66 ms`** (`1,580 KB`) | `4.03 ms` (`5,068 KB`) | `13.98 ms` (`16,156 KB`) | `47.39 ms` (`49,548 KB`) | `8.30 ms` (`9,176 KB`) | `154.83 ms` (`8,612 KB`) |
| **`fact_12`** | `9.43 ms` (`8,332 KB`) | **`1.79 ms`** (`1,708 KB`) | `4.20 ms` (`5,196 KB`) | `14.17 ms` (`16,192 KB`) | `49.99 ms` (`49,560 KB`) | `8.15 ms` (`9,268 KB`) | `154.22 ms` (`8,580 KB`) |
| **`fib_20`** | `9.83 ms` (`8,332 KB`) | **`6.65 ms`** (`4,268 KB`) | `90.44 ms` (`43,212 KB`) | `13.97 ms` (`16,188 KB`) | `48.97 ms` (`49,540 KB`) | `10.53 ms` (`10,008 KB`) | `158.92 ms` (`8,580 KB`) |
| **`fib_25`** | **`10.70 ms`** (`8,332 KB`, 対 Gauche **1.82x**) | `62.55 ms` (`30,252 KB`) | `976.06 ms` (`427,084 KB`) | `19.45 ms` (`16,156 KB`) | `52.28 ms` (`49,524 KB`) | `32.78 ms` (`10,160 KB`) | `169.37 ms` (`8,580 KB`) |
| **`fib_30`** | **`16.71 ms`** (`8,332 KB`, 対 Chez **3.55x** / Gauche **9.39x**) | `691.63 ms` (`317,228 KB`) | `TIMEOUT` | `156.89 ms` (`16,152 KB`) | `59.40 ms` (`49,536 KB`) | `290.19 ms` (`10,176 KB`) | `257.62 ms` (`8,584 KB`) |
| **`loop_100k`** | **`11.41 ms`** (`8,460 KB`, 対 Gauche **1.44x**) | `19.16 ms` (`7,212 KB`) | `TIMEOUT` | `16.46 ms` (`16,156 KB`) | `55.23 ms` (`49,532 KB`) | `24.42 ms` (`10,420 KB`) | `169.55 ms` (`8,584 KB`) |
| **`loop_1m`** | **`15.39 ms`** (`8,460 KB`, 対 Gauche **1.93x** / Chez **3.37x**) | `175.23 ms` (`56,364 KB`) | `TIMEOUT` | `29.68 ms` (`16,156 KB`) | `51.79 ms` (`49,492 KB`) | `169.33 ms` (`10,440 KB`) | `199.12 ms` (`8,584 KB`) |

- また、R7RS-small 923 件スイートの `bin/ulisp-cng` 完走時間も `#1027` (`30.60 s`) → `#1028` (`21.81 s`) → **`#1029` (`14.70 s`)** へ短縮し、`bin/ulisp-jit` (`697/923`, `9.64 s`)・`ulisp-jit --no-jit` (`697/923`, `9.71 s`)・`bin/ulisp-cng` (`610/923`) ともに退行ゼロを確認した。

#### ULisp VM ゼロアロケーション化・フラットコールフレーム化 (Issue #1030)

`vm/bytecode_isa.scm` への保守的エスケープ解析（`*vm-op-closure*` 検出による `escapes?` フラグ、`vm-proto` 10 スロット化）と `vm/bytecode_vm.scm` のフラットコールフレーム配列（`*vm-frame-stride* = 5`: `rpc / cur-proto / cur-env / ret-base / loc-base`）・非エスケープ関数用スタック直接参照（`loc-base`）・6 引数 `named-let`＋5 段二分ディスパッチ・`CALL`/`TAILCALL`/`RET` インライン高速パスを実装した結果、`bin/ulisp-vm` の `fib_30` **ピーク RSS を `317,228 KB → 1,476 KB`（214.9x 省メモリ化）** へ劇的に削減し、実行速度も **`691.63 ms → 240.87 ms`（2.87x 高速化）**、`loop_1m` を **`175.23 ms / 56,364 KB → 98.65 ms / 1,476 KB`（1.78x 高速化・38.2x 省メモリ化）** へ大幅に改善した（5 回中央値、`/usr/bin/time -v`）。R7RS-small 923 件スイートの完走時間も `4.95 s → 3.88 s` へ短縮し、`695/923 PASS` を維持した。なお、純粋 Scheme AOT 実装上の残余下限（約 `240 ms` 付近）は `ulisp-modular` がすべての `vector-set!` に対して即時値（fixnum / `#f`）書き込み時にも無条件で `call ulisp_gc_write_barrier` を生成するコード生成仕様に起因する。

| ワークロード | 結果 | `#1029` `ULisp VM` | **`#1030` `ULisp VM`** | 改善倍率 / 変化 |
| :--- | :---: | :---: | :---: | :---: |
| **`startup` (`42`)** | `42` | `1.58 ms` (`1,512 KB`) | **`1.57 ms`** (`1,404 KB`) | RSS **-108 KB** (微速維持) |
| **`arith_let`** | `210` | `1.66 ms` (`1,580 KB`) | `2.24 ms` (`1,476 KB`) | RSS **-104 KB** |
| **`fact_12`** | `479001600` | `1.79 ms` (`1,708 KB`) | **`1.64 ms`** (`1,476 KB`) | **1.09x 高速** / RSS **-232 KB** |
| **`fib_20`** | `6765` | `6.65 ms` (`4,268 KB`) | **`3.60 ms`** (`1,476 KB`) | **1.85x 高速** / RSS **2.89x 省メモリ** |
| **`fib_25`** | `75025` | `62.55 ms` (`30,252 KB`) | **`23.69 ms`** (`1,476 KB`) | **2.64x 高速** / RSS **20.5x 省メモリ** |
| **`fib_30`** | `832040` | `691.63 ms` (`317,228 KB`) | **`240.87 ms`** (`1,476 KB`) | **2.87x 高速** / RSS **214.9x 省メモリ** |
| **`loop_100k`** | `4999950000` | `19.16 ms` (`7,212 KB`) | **`11.46 ms`** (`1,476 KB`) | **1.67x 高速** / RSS **4.89x 省メモリ** |
| **`loop_1m`** | `499999500000` | `175.23 ms` (`56,364 KB`) | **`98.65 ms`** (`1,476 KB`) | **1.78x 高速** / RSS **38.2x 省メモリ** |

#### `ulisp-jit --no-jit` / `--mode=trace`（`eval-core-anf`）TCO トランポリン ＆ フレーム再利用 (Issue #1033)

`compiler/eval_in_language.scm` における `*core-anf-dynamic-eval-mode*` による動的評価分離、`eval-in-stage` 内部の 5 引数単一 `let step` 自己末尾再帰トランポリン化、`stage-expr-captures-closure?` 保守的エスケープ解析付きの安全な in-place 環境フレーム再利用（`stage-update-frame!`）、`*now-dict-singleton*` / boolean `<stage-val>` シングルトン化、および `--fuel <N>` CLI ガード（`driver/jit.scm`）を実装した結果、従来 `TIMEOUT` していた `loop_100k` が **`150.80 ms`（`--no-jit`）**・**`221.82 ms`（`--mode=trace`）** で完走し、R7RS 準拠スイートも `bin/ulisp-jit` / `ulisp-jit --no-jit` ともに **`848/923 PASS`**（差分一致 `923/923`）で退行ゼロを達成した（Cold CLI 5 回中央値、`/usr/bin/time -v`）。

| ワークロード | 結果 | 改善前 `--no-jit` | **`#1033` `--no-jit`** | **`#1033` `--mode=trace`** |
| :--- | :---: | :---: | :---: | :---: |
| **`loop_10k`** | `49995000` | `21.76 ms` (`22,088 KB`) | `29.01 ms` (`10,264 KB`, **RSS 2.15x 省メモリ**) | **`23.14 ms`** (`15,512 KB`) |
| **`loop_100k`** | `4999950000` | `TIMEOUT` | **`150.80 ms`** (`58,008 KB`) | **`221.82 ms`** (`110,360 KB`) |

#### True Tiered JIT: Tier-0 バイトコード VM → Tier-1 CNG W^X ネイティブスラブ昇格 (Issue #1031)

`vm/bytecode_isa.scm`（`vm-proto` 13 スロット拡張）、`vm/bytecode_compiler.scm`（`%vm-tier1-self-contained-expr?` 保守的昇格適格判定）、`vm/bytecode_vm.scm`（`CALL`/`TAILCALL` ホットスポット検出 ＆ `%vm-try-tier1-call`）、`driver/compile_and_go.scm`（`%cng-promote-vm-proto!` オンデマンド W^X `mprotect` ネイティブスラブ昇格＋CWE-400 上限・`'tier1-disabled` ベイルアウト）、`driver/jit.scm`（`--mode=tiered` / `--tier1-threshold`）、ならびに初期化最適化（`lir/lir_semantics.scm` 遅延登録 ＆ `compiler/nanopass_meta.scm` 初回 O(1) 登録）により、**Cold 起動 `2.87 ms`（`promotions=0` / `code-bytes=0`）と重負荷ワークロードでの CNG 超えネイティブ性能（`fib_30`: `13.25 ms`、`/usr/bin/time -v`: `14.84 ms`、`loop_1m`: `10.25 ms`、`/usr/bin/time -v`: `10.52 ms`）を両立**した（5 回中央値）。さらに R7RS-small 923 件スイートでも `--mode=tiered` は **`854/923 PASS` (`5.95 s`)** を達成し、`bin/ulisp-jit` / `ulisp-jit --no-jit`（`848/923`）を上回った。

| ワークロード | 結果 | Tiered `--mode=tiered` 直計測 | Tiered `/usr/bin/time -v` (Peak RSS) | `[Tiered JIT Stats]` (promotions / dispatches / code-bytes) |
| :--- | :---: | :---: | :---: | :---: |
| **`startup` (`42`)** | `42` | **`2.87 ms`** | `3.80 ms` (`3,556 KB`) | `promotions=0 / dispatches=0 / code-bytes=0` |
| **`arith_let`** *(10, 20 式)* | `250` | `3.43 ms` | `3.75 ms` (`3,556 KB`) | `promotions=0 / dispatches=0 / code-bytes=0` |
| **`fact_12`** | `479001600` | **`2.74 ms`** | `3.73 ms` (`3,556 KB`) | `promotions=0 / dispatches=0 / code-bytes=0` |
| **`fib_20`** | `6765` | **`8.21 ms`** | `9.47 ms` (`8,036 KB`) | `promotions=1 / dispatches=16 / code-bytes=2667` |
| **`fib_25`** | `75025` | **`8.61 ms`** | `9.81 ms` (`8,036 KB`) | `promotions=1 / dispatches=22 / code-bytes=2667` |
| **`fib_30`** | `832040` | **`13.25 ms`** | **`14.84 ms`** (`8,036 KB`) | `promotions=1 / dispatches=28 / code-bytes=2667` |
| **`loop_100k`** | `4999950000` | **`10.10 ms`** | `11.47 ms` (`8,036 KB`) | `promotions=1 / dispatches=1 / code-bytes=2660` |
| **`loop_1m`** | `499999500000` | **`10.25 ms`** | **`10.52 ms`** (`8,036 KB`) | `promotions=1 / dispatches=1 / code-bytes=2660` |

#### AOT (`ulisp-modular` + `ulisp_stdlib.o`) vs `bin/ulisp-cng` セマンティクス・パリティ (Issue #1024)

| テスト式 | 期待値 | `#1023` CNG | `#1024` AOT (`stdlib_macros` 込) | `#1024` `bin/ulisp-cng` | パリティ |
| :--- | :---: | :---: | :---: | :---: | :---: |
| `(let ((x 2) (y 3)) (let ((x 7) (z (+ x y))) (* z x)))` | `35` | `70` (バグ) | `35` | **`35`** | **一致 (PASS)** |
| `(real? +inf.0)` | `#t` | `TIMEOUT` | `#t` | **`#t`** | **一致 (PASS)** |
| `(vector? '#(1 2 3))` | `#t` | `#f` (バグ) | `#t` | **`#t`** | **一致 (PASS)** |
| `(< 1 2 3)` | `#t` | `ARITY ERROR` | `#t` | **`#t`** | **一致 (PASS)** |
| `(bytevector? '())` | `#f` | `#t` (バグ) | `#f` | **`#f`** | **一致 (PASS)** |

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

# 4. bin/ulisp-jit / bin/ulisp-cng / bin/ulisp-vm 3系統 R7RS-small 923件コンプライアンス＆バイトコードVM単体計測
make -C ulisp test_bytecode_vm
make -C ulisp test_r7rs_vm_cng
```
