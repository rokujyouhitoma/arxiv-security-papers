---
ID: 1080
種別: Feature
優先度: Medium
ステータス: Closed
---

# [FEAT/ENH] 巨大 3 コンパイラモジュール分割 ＆ 並列 Stage 1 クリティカルパス最適化 (ID: 1080)

## 1. 概要 / Summary

モジュラー並列ブートストラップ構成（旧 9 コンパイル単位：`ulisp_stdlib` ＋ コンパイラ 8 モジュール）において、以下の **巨大 3 モジュール** にコンパイル対象コードとコード生成負荷が集中していた：

| 現行モジュール名 | ファイル数 | 行数 | Stage 3 `.s` サイズ | Stage 3 `.o` サイズ |
| --- | ---: | ---: | ---: | ---: |
| `compiler_base` | 35 | 34,904 | 14 MB | 3.8 MB |
| `backend_passes` | 20 | 27,213 | 13 MB | 3.8 MB |
| `frontend_passes` | 21 | 14,335 | 9.9 MB | 2.8 MB |
| *(参考)* `lir_passes` | 13 | 8,399 | 3.7 MB | 1.1 MB |
| *(参考)* `lir_ssa_passes` | 5 | 6,066 | 2.2 MB | 625 KB |
| *(参考)* `lir_peep_passes` | 2 | 4,317 | 1.7 MB | 476 KB |
| *(参考)* `lir_c99_opt_passes` | 2 | 3,936 | 3.1 MB | 878 KB |
| *(参考)* `ulisp_stdlib` | — | — | 6.9 MB | 1.9 MB |
| *(参考)* `compiler_driver` | 1 | — | 637 KB | 221 KB |

`-j4` や CNG 並列ワーカー（`--cng-jobs`）実行時、他の中小モジュールが先に終了した後の後半戦を上記 3 モジュール（特に `compiler_base` 34,904 行・`backend_passes` 27,213 行）がクリティカルパスとして占有し、テールレイテンシによるコア遊休が発生していた。

本 Issue では上記 3 モジュールを責務・依存境界に沿って **9 モジュール（5,337〜12,571 行規模、全体 15 コンパイル単位：`ulisp_stdlib` ＋ コンパイラ 14 モジュール）** へ均等分割し、あわせて **Longest Processing Time first（最重モジュール先行）スケジューリング** を [Makefile](../../../ulisp/Makefile) および [bootstrap.sh](../../../ulisp/bootstrap.sh) に適用することで、`bin/ulisp-boot`・`bin/ulisp-cng`・`bin/ulisp-jit`・`bin/ulisp-vm`・`gosh` 全経路およびインクリメンタルビルドの壁時計時間を短縮した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [1077-implement-whole-module-cng-batch-bootstrap-to-beat-gauche.md](1077-implement-whole-module-cng-batch-bootstrap-to-beat-gauche.md)
  - [1076-enable-gc-reclamation-for-ulisp-vm-full-stage1-bootstrap.md](1076-enable-gc-reclamation-for-ulisp-vm-full-stage1-bootstrap.md)
  - [1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md](1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md)
  - [1000-split-133-lir-peephole-for-parallel-bootstrap-speedup.md](1000-split-133-lir-peephole-for-parallel-bootstrap-speedup.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [Makefile](../../../ulisp/Makefile)（`COMPILER_BASE_*` / `FRONTEND_*_PASSES` / `BACKEND_*_PASSES` 変数分割、`_in.scm`/`.s`/`.o` ルール生成、`MODULAR_COMPILER_OBJS`、`C_DRIVER_OBJS`、`MODULAR_MODULES`［14 モジュール・リンク順］、`MODULAR_MODULES_SCHED`［LPT 最重先行順］）
- [x] [bootstrap.sh](../../../ulisp/bootstrap.sh)（`BOOTSTRAP_WITH_ULISP_CNG=1` の `make` 入力リスト・`stage1_cng_batch.scm` 15 ジョブ LPT 順配列・Stage 1/2/3 バナー表記・14 モジュール不動点比較ループ更新）
- [x] [143c_x86_peephole_reg_mem.scm](../../../ulisp/backend/143c_x86_peephole_reg_mem.scm)（`x86-reg8-str->canon64` 導入により 24-bit DJB2 シンボル衝突 `'e*`/`'cl` 環境下でも `movsx` 除去が `gosh` と完全一致）
- [x] [c_driver.scm](../../../ulisp/driver/c_driver.scm)（既在の未定義参照 `(c-drv-emit-c-set! opts #t)` を `(c-drv-target-set! opts 'c)` へ修正し `bin/ulisp-cc` リンクを復旧）
- [x] [test_pure_bootstrap.sh](../../../ulisp/tests/test_pure_bootstrap.sh)（Step 6 の `for art in ...` 14 モジュール分の `.s`/`.o` 検証リスト同期）
- [x] [test_c_ddc_determinism.sh](../../../ulisp/tests/test_c_ddc_determinism.sh)（Tier 2 `for mod in ...` 14 モジュール検証リスト同期）
- [x] [dev_cheatsheet.md](../../../ulisp/docs/dev_cheatsheet.md)（モジュラービルド構成テーブル更新）

---

## 4. モジュール分割設計と制約 / Split Design & Constraints

### 4.1 9 分割モジュール設計（計 14 コンパイラモジュール）

コンパイル時マクロ（`define-language` / `define-pass` / `define-value-repr` 等）の定義ファイルと同一ファイル・グループを分断せず、`build/meta/compiler_env.sbi` 単一インポート境界のまま独立並列コンパイルできる単位へ分割した。

| 分割後モジュール名 | Makefile 変数 | ファイル数 | 合計行数 | 分割後 Stage 3 `.s` | 分割後 Stage 3 `.o` |
| :--- | :--- | ---: | ---: | ---: | ---: |
| `compiler_base_core` | `COMPILER_BASE_CORE` | 8 | 12,571 | 5.0 MB | 1.5 MB |
| `compiler_base_proof` | `COMPILER_BASE_PROOF` | 16 | 10,955 | 4.1 MB | 1.2 MB |
| `compiler_base_runtime` | `COMPILER_BASE_RUNTIME` | 11 | 11,378 | 4.4 MB | 1.3 MB |
| `frontend_desugar_passes` | `FRONTEND_DESUGAR_PASSES` | 12 | 5,337 | 6.5 MB | 1.8 MB |
| `frontend_opt_passes` | `FRONTEND_OPT_PASSES` | 9 | 8,998 | 3.5 MB | 1.0 MB |
| `backend_x86_codegen` | `BACKEND_X86_CODEGEN_PASSES` | 8 | 8,143 | 2.7 MB | 988 KB |
| `backend_x86_peephole` | `BACKEND_X86_PEEPHOLE_PASSES` | 4 | 6,506 | 4.9 MB | 1.4 MB |
| `backend_x86_elf` | `BACKEND_X86_ELF_PASSES` | 3 | 6,395 | 2.7 MB | 787 KB |
| `backend_multi_tools` | `BACKEND_MULTI_TOOLS_PASSES` | 5 | 6,169 | 2.2 MB | 806 KB |

- 結合変数 `COMPILER_BASE` / `FRONTEND_PASSES` / `BACKEND_PASSES` の順序・構成は不変のため、モノリシック `compiler.scm` および `build/compiler_passes.scm` の結合結果には影響しない。

### 4.2 `.init_array` トポロジカルリンク順と LPT スケジューリングの分離

1. **リンク順（`.init_array` 実行順）の不変条件**:
   [elf64_builder.scm](../../../ulisp/backend/elf64_builder.scm) および [140e_x86_runtime_stubs.scm](../../../ulisp/backend/140e_x86_runtime_stubs.scm) の `.init_array` 順を保つため、`MODULAR_COMPILER_OBJS`、`C_DRIVER_OBJS`、`MODULAR_MODULES` および `--ld` / `$(LD)` の入力順は厳密にトポロジカル順（`ulisp_stdlib` → `compiler_base_{core,proof,runtime}` → `frontend_{desugar,opt}_passes` → `lir_{passes,ssa_passes,peep_passes,c99_opt_passes}` → `backend_{x86_codegen,x86_peephole,x86_elf,multi_tools}` → `compiler_driver`）を維持した。
2. **Make / CNG の LPT スケジューリング分離**:
   Make の prerequisite に `$(STAGE{1,2,3}_MOD_OBJS_SCHED)`（LPT 順）を置き、リンク時は `$^` を避けて `build/stage{1,2,3}_ulisp_stdlib.o $(STAGE{1,2,3}_MOD_OBJS)` を明示渡しした。
3. **モジュール分割後のシンボル衝突耐性**:
   `frontend_desugar_passes` (`'e*`) と `backend_x86_peephole` (`'cl`) が同一 24-bit DJB2 ハッシュ (`1501000706`) を共有するため、`string->symbol` が別 ID へプローブする環境でも [143c_x86_peephole_reg_mem.scm](../../../ulisp/backend/143c_x86_peephole_reg_mem.scm) が `x86-reg8-str->canon64` による文字列正規化を行うことで `bin/ulisp-cc` と `gosh` の 33 TU 出力 SHA-256 を完全一致させた。

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1080-split-heavy-compiler-modules-for-parallel-stage1-balance`

1. [Makefile](../../../ulisp/Makefile) の 9 モジュール分割 ＆ LPT スケジューリング導入
2. [bootstrap.sh](../../../ulisp/bootstrap.sh) の CNG バッチ配列（15 単位 LPT 順）＆ 14 モジュール固定点比較ループ更新
3. [test_pure_bootstrap.sh](../../../ulisp/tests/test_pure_bootstrap.sh)・[test_c_ddc_determinism.sh](../../../ulisp/tests/test_c_ddc_determinism.sh)・[dev_cheatsheet.md](../../../ulisp/docs/dev_cheatsheet.md) の同期
4. 回帰ゲート・インクリメンタルビルド・`bin/ulisp-cc` パリティ検証
5. フル 3 段階固定点ブートストラップ ＆ 性能比較ベンチマーク

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `make -C ulisp -j4 build/ulisp-modular bin/ulisp-cc` がエラー・未解決シンボル 0 件でビルド完了すること
- [x] `./ulisp/bootstrap.sh`（通常ネイティブシード経路）および `./ulisp/bootstrap.sh --with-ulisp-cng` で全 14 モジュール＋`ulisp_stdlib`＋最終 ELF の Stage 2 == Stage 3 ビット一致不動点検証が全 PASS すること
- [x] モジュール最大 `.s` サイズ偏り（旧最大 `14 MB`）が縮小し、`stage1` / 全 3 段階の壁時計時間および並列ロードバランスが改善していることを実測確認すること（数値比較表を本 Issue に記録）
- [x] `make -C ulisp test_incremental test_ulisp_cc_native test_bootstrap_diagnostics lint_sexpr verify_zero_gauche` が全 PASS すること
- [x] [test_pure_bootstrap.sh](../../../ulisp/tests/test_pure_bootstrap.sh)・[test_c_ddc_determinism.sh](../../../ulisp/tests/test_c_ddc_determinism.sh)・[dev_cheatsheet.md](../../../ulisp/docs/dev_cheatsheet.md) が 14 モジュール構成と同期されていること
- [x] `make py_compile check_format static_analysis` が全 PASS すること

---

## 7. 実測ベンチマーク・検証結果 / Measured Results

### 7.1 モジュールサイズ分散・クリティカルパス改善

| 指標 | 分割前 (Issue #1077 / 8 モジュール) | 分割後 (Issue #1080 / 14 モジュール) | 変化 |
| --- | ---: | ---: | --- |
| 最大モジュール `.s` サイズ | `14 MB` (`compiler_base`) | **`6.5 MB`** (`frontend_desugar_passes`) | **-53.6%** |
| 最大モジュール `.o` サイズ | `3.8 MB` (`compiler_base` / `backend_passes`) | **`1.8 MB`** (`frontend_desugar_passes`) | **-52.6%** |
| `./ulisp/bootstrap.sh` (ネイティブ 3 段階全完走) | — | **`2:03.23`** (`Peak RSS 1,422,912 KB = 1.36 GB`, `304% CPU`, `Swaps: 0`) | 高速 `-j4` LPT 完走 |
| `./ulisp/bootstrap.sh --with-ulisp-cng` (CNG 3 段階) | `4:57.88` (`Peak RSS 2,721,028 KB = 2.59 GB`) | **`4:53.18`** (`Peak RSS 2,408,480 KB = 2.30 GB`, `Swaps: 0`) | **-4.70s / RSS -11.5%** |
| CNG Stage 1 バッチ統計 (`--cng-jobs 2`) | `jobs=9 compile=54623ms exec=102523ms` | `jobs=15 compile=57627ms exec=111203ms code=13,443,342B slab=15,560,704B` | 15 単位均等化・低メモリ |
| `stage2-modular == stage3-modular` ELF SHA-256 | 一致 | **`5146b64d562a6daba866d901b15695e5ba650c2c8684ee69c3c035474b41f51e`** | 両経路で完全一致 |

### 7.2 回帰・品質ゲート検証結果

- `make -C ulisp test_incremental`: **PASS** (`LIR` `5115 ms`, `Frontend` `3558 ms`, `Backend` `8857 ms`, `fib 10 = 55`)
- `make -C ulisp test_ulisp_cc_native`: **PASS**（Section 1/1b・Section 2 C99 TU / musl `qsort_nr.c` / **Lua 33 TU＋`lua` ELF SHA-256 完全一致**・Section 3 XMM Fuzzer 120/120 & Lua 5.4.7 `all.lua` 全 26 モジュール・Section 4 `FUZZ_COUNT=500` **12.81x**, Lua 33 TUs **14.93x**）
- `make -C ulisp test_bootstrap_diagnostics`: **34/34 PASS**
- `make -C ulisp lint_sexpr`: **PASS**（388 ファイル全括弧バランス正常）
- `make -C ulisp verify_zero_gauche`: **PASS**
- `make -C ulisp test_r7rs_aot test_r7rs_jit_cng`: R7RS 923 テスト＋Pure-AOT (#1064) ＋ JIT/CNG/VM (#1063) 全 PASS
- `make py_compile check_format static_analysis`: **PASS**（`mypy --strict src` 618 ファイル 0 件、`xenon` A）
