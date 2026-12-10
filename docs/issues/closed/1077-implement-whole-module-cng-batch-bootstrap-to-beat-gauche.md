---
ID: 1077
種別: Feature
優先度: High
ステータス: Closed
---

# [FEAT/ENH] bin/ulisp-cng によるインメモリ一括 CNG コンパイル ＆ 常駐バッチ実行での Stage 1 高速化（Gauche 撃破） (ID: 1077)

## 1. 概要 / Summary

[Issue #1076](1076-enable-gc-reclamation-for-ulisp-vm-full-stage1-bootstrap.md)・[Issue #1079](1079-optimize-ulisp-bytecode-vm-dispatch-superinstructions-and-cache.md)・[Issue #1078](1078-expand-tiered-jit-promotion-coverage-for-bootstrap-compiler.md) により、ULisp インタプリタ群のブートストラップ性能は大幅に改善し、フル 3 段階不動点検証（`stage2-modular == stage3-modular` ELF SHA-256 完全一致）を達成済みである。現状の実測ベースラインは以下の通り。

| 実行系 / 構成 | `lib/list.scm` | `compiler_driver_in.scm` | フル 3 段階 `--with-*` | 備考 |
| :--- | :---: | :---: | :---: | :--- |
| Gauche (`gosh`) | `5.34s`–`5.83s` | `8.83s` | — | Stage 1 モジュラー `-j4` 実測: **`7:49.28` (`469.28s`, Peak RSS `2.59 GB`)** |
| `bin/ulisp-vm` (#1079 後) | `8.69s`–`11.46s` | `17.43s`–`20.03s` | `17:15.62` | MaxRSS `2.59 GB`（#1076 時 `1:01:46` から 3.58x 高速化） |
| `bin/ulisp-jit --mode=tiered --tier1-threshold=8192` (#1078 後) | **`5.65s`–`5.72s`** | `10.34s`–`14.29s` | `13:03.43`–`13:42.54` | Peak RSS `~2.6 GB`, `Swaps: 0`, Tier-1 昇格 `116` 関数 |
| Native AOT (`bin/ulisp-boot`) | `0.64s` | `0.51s` | — | ULisp 生成 x86-64 ネイティブコードの潜在性能 |

一方で、`bin/ulisp-cng`（インメモリ W^X ネイティブ実行）の現状を `build/compiler_r7rs_expanded.scm` 上で診断すると、`*** ERROR: eval: attempted to call non-procedure object (Irritants: #f)` で失敗していた。主な要因は次の通り。

1. `cng-eval-program!` ([compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm)) がトップレベル式を 1 式ずつ `cng-eval-with-stats` へ流し、`define` 関数を AST リストとして保持するため、プログラム全体を 1 本のネイティブモジュールとして直接実行できない。
2. 複雑な定義・マクロ・未対応構文で `fallback-fn` ([jit.scm](../../../ulisp/driver/jit.scm)) を経由した SSOT インタプリタ実行に落ち、`gc-mode = 'none` スラブでは `compiler_base_in.scm` 等が 2 GB 超の一時ヒープを消費して `ulisp_oom_panic` に至る。

本 Issue では `bin/ulisp-cng` に **Whole-Module インメモリ CNG コンパイル**（`--cng-whole-module`）、**ホスト世代別 GC 協調スラブ**（`gc-mode = 'all` + `ulisp_cng_globals_start/stop` スキャン連携）、および **`sys-fork` CoW 並列バッチ実行**（`--cng-batch` / `--cng-jobs`）を実装し、**Stage 1 所要時間 `2:37.15`（Gauche `7:49.28` の約 3 倍高速）・フル 3 段階 `4:57.88`（`stage2 == stage3` ELF SHA-256 完全一致・Peak RSS `2.59 GB`・`Swaps: 0`）** を達成した。

---

## 2. トレーサビリティ / Traceability

- 関連 Issue:
  - [1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md](1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md)（`ULISP_CNG_PROFILE=bootstrap` ＆ リソース上限設計）
  - [1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md](1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md)（`bootstrap.sh` `--with-ulisp-cng` / `bootstrap_with_ulisp_cng` 経路導入）
  - [1076-enable-gc-reclamation-for-ulisp-vm-full-stage1-bootstrap.md](1076-enable-gc-reclamation-for-ulisp-vm-full-stage1-bootstrap.md)（`bin/ulisp-vm` 3 段階不動点検証・コンパイラ GC アリーナ基盤）
  - [1078-expand-tiered-jit-promotion-coverage-for-bootstrap-compiler.md](1078-expand-tiered-jit-promotion-coverage-for-bootstrap-compiler.md)（ホストエクスポート結合・`never-prune-stdlib`・`*cng-host-heap-hooks*`）
  - [1079-optimize-ulisp-bytecode-vm-dispatch-superinstructions-and-cache.md](1079-optimize-ulisp-bytecode-vm-dispatch-superinstructions-and-cache.md)（`bin/ulisp-vm` 高速化ベースライン）

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm): 共有ヘルパ `%cng-compile-forms-to-asm-lines-with-fenv` / `%cng-build-native-slab-from-forms` 抽出、`cng-compile-whole-module-slab` (`gc-mode = 'all` + `x86-peephole` 無効化)・`cng-exec-whole-module-slab!`（`ulisp_cng_globals_start/stop` 連携）実装
- [x] [jit.scm](../../../ulisp/driver/jit.scm): `*cng-aot-stdlib-macros*` 抽出 ＆ `never-prune-stdlib` 拡充、%cng-realtime-us、run-cng-whole-module-execute、run-cng-batch-execute（`sys-fork` CoW ワーカープール・`sys-wait4 -1` 回収・stdin/stdout fd リダイレクト）実装
- [x] [cli_common.scm](../../../ulisp/driver/cli_common.scm): `--cng-whole-module`・`--cng-batch <manifest>`・`--cng-jobs <1..16>` パース ＆ フェイルクローズ検証、ヘルプ更新
- [x] [140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm): `x86-gc-inline-check-active?` で `gc-mode != 'none` の CNG スラブでもインライン GC チェックを有効化
- [x] [140e_x86_runtime_stubs.scm](../../../ulisp/backend/140e_x86_runtime_stubs.scm): `gc-mode = 'all` CNG スラブ用ホスト GC シンボル連携、`ulisp_cng_slab_globals_start/stop` テーブル出力、ホスト `ulisp_cng_globals_start/stop` エクスポート
- [x] [141_backend_x86_gc.scm](../../../ulisp/backend/141_backend_x86_gc.scm): Dual-Space / Minor / Major GC へ `[ulisp_cng_globals_start, ulisp_cng_globals_stop)` ルートスキャン追加
- [x] [144a_x86_assembler.scm](../../../ulisp/backend/144a_x86_assembler.scm): Live-base 返却タプルへの `ulisp_cng_slab_globals_start/stop` オフセット追加
- [x] [bootstrap.sh](../../../ulisp/bootstrap.sh): `BOOTSTRAP_WITH_ULISP_CNG=1` のモジュラー CoW バッチ経路（最大負荷順 9 モジュール）およびモノリシック `--cng-whole-module` 経路配線
- [x] [Makefile](../../../ulisp/Makefile): `bootstrap_with_ulisp_cng` ターゲット連携確認（変更不要）
- [x] [test_bootstrap_diagnostics.sh](../../../ulisp/tests/test_bootstrap_diagnostics.sh): Group 12（Whole-Module 4 MB Nursery GC、2 ジョブ CoW バッチ、`--cng-jobs`/アリーナ上限/欠落マニフェスト/ワーカーエラー伝播）追加

---

## 4. 脅威モデル ＆ セキュリティ要件 / Threat Model & Security Requirements

| 脅威カテゴリ | 想定リスク | 必須対策 / 不変条件 |
| :--- | :--- | :--- |
| **W^X 違反 / メモリ破損** | JIT スラブが `RWX` のまま実行される、またはコンパイル失敗時に匿名 `mmap` 領域がリークする | `sys-mmap-32bit` (`RW`) → バイト列書込完了後に `sys-mprotect(..., 5)` (`RX`) へ厳格遷移（`W+X` 禁止）。再配置失敗・`eval` 例外時は `guard` 内で必ず `sys-munmap` を実行する。 |
| **CWE-416 / ヒープ枯渇** | Whole-Module 実行時に 4 MB 固定 `*cng-scratch-heap-bytes*` が溢れ、GC 無効実行により境界外参照や OOM を起こす | ホスト GC フック (`*cng-host-heap-hooks*`) または `ULISP_COMPILER_ARENA_MB` 管理下アリーナ＋GC セーフポイントへ統合し、未初期化・境界超過時はフェイルクローズする。 |
| **CWE-400 リソース枯渇** | 大規模プログラムの一括 JIT により過大なコード・データ領域が割り当てられ、ホストメモリ（4 GB 上限 / `Swaps: 0`）を圧迫する | `ULISP_CNG_PROFILE=bootstrap` および `ULISP_CNG_MAX_*` のハードキャップ検証を維持し、無効値・上限超過は起動時に即時拒否（fail-closed）する。 |
| **バッチ / `sys-fork` 異常終了** | バッチ入力ファイル指定の不正パスや子プロセス孤立（ゾンビ／FD リーク） | シェル `eval` 不使用、引数・入力ファイル検証と明確な終了コード伝播、`guard` による一時資源・子プロセス回収、出力ポートフラッシュの厳密化。 |
| **セルフホスト言語制約** | ULisp コンパイラで非対応の構文を持ち込むとセルフホストビルドが破綻する | 可変長引数ドット記法 `(define (f . rest) ...)`・ローカル `set!`・3 引数以上の `+`/`*` を使用せず、Gauche 非依存を維持する。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1077-implement-whole-module-cng-batch-bootstrap-to-beat-gauche`

### Phase 1: Whole-Module インメモリ CNG コンパイルの確立
1. `compiler_r7rs_expanded.scm` のトップレベル式列を 1 式ずつ `r7rs-env` へ逃がさず、プログラム全体（定義群＋エントリ式）を 1 つのブロックとして Pass 010〜144a（`%cng-compile-to-asm-lines-with-fenv`）へ通し、単一の W^X ネイティブスラブを生成・実行する Whole-Module 経路を [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm) / [jit.scm](../../../ulisp/driver/jit.scm) に実装する。
2. 未解決シンボルを洗出し、`cng-load-host-export-map!` と `run-cng-execute-opts` 内の `never-prune-stdlib` を拡充して `fallback-fn` へのフォールバック（SSOT 0 件）なしに `compiler_r7rs_expanded.scm` を完結実行できるようにする。
3. 既存の `cng-eval-program!` 単式評価パスとの共存（単発式・スクリプト互換、923/923 R7RS テストおよび `--pure-aot` の 100% 維持）を保証する。

### Phase 2: ホスト GC ＆ 大規模スラブ向けメモリ連携
1. `%cng-exec-native-slab!` が 4 MB 無回収スクラッチヒープに閉じないよう、`*cng-host-heap-hooks*` およびコンパイラ GC アリーナ（`ULISP_GC_PROFILE=compiler` / `ULISP_COMPILER_ARENA_MB`）との接続、またはバッチ 1 モジュール単位での決定的なアリーナ回収・スラブ解放を設計・実装する。
2. `stdlib_input.scm` や `lir_c99_opt_passes_in.scm`・`backend_passes_in.scm` コンパイル時の `ULISP_CNG_PROFILE=bootstrap` 上限（code / slab bytes）が不足しないか実測し、必要ならハードキャップ内の専用パラメータで調整する（`test_interpreter_resource_limits` の fail-closed 要件を維持）。

### Phase 3: 常駐バッチ / `sys-fork` CoW ワーカー実行基盤
1. [cli_common.scm](../../../ulisp/driver/cli_common.scm) と [jit.scm](../../../ulisp/driver/jit.scm) に、コンパイラを 1 回だけインメモリ JIT コンパイルした後で複数 `(input.scm output.s)` ジョブを連続処理するバッチインタフェース（`--cng-batch` / `--cng-jobs` ＆ `sys-fork` CoW 並列ワーカー）を追加する。
2. 各モジュール実行ごとに標準入出力・`(command-line)`・作業状態を独立して切り替え、1 モジュールでもエラーが出た場合は非ゼロ終了で即座に検知できるようにする。

### Phase 4: `bootstrap.sh` ＆ `Makefile` 統合
1. [bootstrap.sh](../../../ulisp/bootstrap.sh) の `BOOTSTRAP_WITH_ULISP_CNG=1` 分岐および [Makefile](../../../ulisp/Makefile) の `bootstrap_with_ulisp_cng` / `build/stage1-modular` を新バッチ／ワーカー経路へ接続する。
2. `bootstrap.sh` 上部の `^BOOTSTRAP_DIAGNOSE=`..`^check_asm_output()` 診断コードは一切変更しない。

### Phase 5: 回帰テスト整備・ベンチマーク・3 段階不動点検証
1. [test_bootstrap_diagnostics.sh](../../../ulisp/tests/test_bootstrap_diagnostics.sh) に Group 12 を追加し、Whole-Module CNG コンパイル結果（`.s`）と `build/ulisp-modular` 出力の `cmp -s` 完全一致、バッチ実行、リソース上限フェイルクローズ、`sys-fork` エラー伝播を自動検証する。
2. `build/compiler_driver_in.scm`・`build/compiler_base_in.scm`・Stage 1 全 9 モジュール（`stdlib_input.scm` + 8 `MODULAR_MODULES`）で `--with-gosh` / `--with-ulisp-vm` / `--with-ulisp-jit` と比較ベンチマークを実施し、全回帰ゲートを通過させる。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `bin/ulisp-cng` が `build/compiler_r7rs_expanded.scm` 上で `build/stdlib_input.scm`＋全 8 `MODULAR_MODULES`（計 9 モジュール）を **SSOT フォールバック 0 件** でコンパイルでき、生成 `.s` が `build/ulisp-modular` 出力と `cmp -s` でビット一致すること
- [x] `./ulisp/bootstrap.sh --with-ulisp-cng`（`-j4` 含む）が 3 段階ビット一致不動点検証（`stage2-modular == stage3-modular` ELF SHA-256 `c09eb1c1392f73ea946918c1220108b43b306b58e1d2d501dd41df9f8c031363` 一致、スモークテスト `42` PASS、Peak RSS `2.59 GB < 4 GB`、`Swaps: 0`）を完走すること
- [x] Stage 1 所要時間および全体ブートストラップ時間で `--with-gosh`（Stage 1 `7:49.28`）ならびに `--with-ulisp-jit`（3 段階 `13:03.43`）を実測で上回り、前後ベンチマーク表を Issue に記録すること
- [x] `ulisp/tests/test_bootstrap_diagnostics.sh` に Group 12（全 34/34 PASS）を追加し、全既存回帰ゲートが PASS すること：
  - `make -C ulisp test_r7rs_jit_cng`（923/923 × 4 エンジン + Issue #1063）＆ `make -C ulisp test_r7rs_aot`（923/923 Pure-AOT + Issue #1064）
  - `make -C ulisp test_bootstrap_diagnostics test_interpreter_resource_limits test_interpreter_cli_common test_unified_jit_toggle lint_sexpr verify_zero_gauche`
  - ルート `make py_compile check_format static_analysis`（`mypy --strict` 618 ファイル 0 issues）
- [x] 本 Issue ドキュメントおよび変更した `.md` ファイル内に絶対ファイル URI や先頭スラッシュ `/` 始まりの絶対パスが含まれないこと（相対パスのみ使用）

---

## 7. 実装結果 ＆ 検証サマリー / Implementation Results & Verification

### 7.1 ベンチマーク比較表（Gauche・VM・Tiered JIT・Whole-Module CNG Batch）

| 比較項目 | Gauche (`gosh -j4`) | `bin/ulisp-vm` (#1079) | `bin/ulisp-jit --mode=tiered` (#1078) | `bin/ulisp-cng --with-ulisp-cng` (#1077) |
| :--- | :---: | :---: | :---: | :---: |
| **Stage 1 全 9 モジュール (`stage1-modular` 生成)** | `7:49.28` (`469.28s`) | — | — | **`2:37.15` (`157.15s` = 1x Compile `54.62s` + 2-Worker CoW Batch `102.52s`)** 【**Gauche 比 2.99x 高速**】 |
| **フル 3 段階不動点検証 (`bootstrap.sh`)** | — | `17:15.62` | `13:03.43`–`13:42.54` | **`4:57.88` (`297.88s`, Stage 0a/0b/0c＋Stage 1〜3 全て含む)** 【**JIT 比 2.63x・VM 比 3.48x 高速**】 |
| **Peak RSS / Swaps** | `2.59 GB` / `0` | `2.59 GB` / `0` | `~2.6 GB` / `0` | **`2.59 GB` (`2,721,028 KB`) / `0`** |

- Stage 1 Whole-Module CNG スラブ実測（`--stats`）: `code-bytes = 13,442,158 B`, `slab-bytes = 15,556,608 B`, `compile-ms = 54,623 ms`, `exec-ms = 102,523 ms` (`jobs=9`, `workers=2`)
- `cmp -s` 検証: `build/compiler_driver_in.scm` ＆ `build/compiler_base_in.scm` の CNG 生成 `.s` と `build/ulisp-modular` 生成 `.s` が完全一致
- 3 段階不動点 ELF SHA-256（`stage2-modular == stage3-modular`）: `c09eb1c1392f73ea946918c1220108b43b306b58e1d2d501dd41df9f8c031363`

### 7.2 テスト ＆ 品質ゲート検証結果

- `./ulisp/bootstrap.sh --with-ulisp-cng`: Stage 0a (`Self-SAST 0 violations`), Stage 0b (`5/5 proved`), Stage 0c (`test_sast_dast_advanced 49/49`), Stage 1/2/3 ELF ビット一致 ＆ スモークテスト `42` PASS (`4:57.88`, Peak RSS `2,721,028 KB`, `Swaps: 0`)
- `make -C ulisp test_bootstrap_diagnostics`: **34/34 PASS**（Group 12 の 4 MB Nursery 協調 GC・2 ワーカー CoW バッチ・各種フェイルクローズ試験含む）
- `make -C ulisp test_r7rs_jit_cng`: **923/923 × 4 エンジン PASS** ＋ Issue #1063 回帰 4/4 PASS
- `make -C ulisp test_r7rs_aot`: **923/923 Pure-AOT PASS** ＋ Issue #1064 回帰 PASS
- `make -C ulisp test_interpreter_resource_limits test_interpreter_cli_common test_unified_jit_toggle lint_sexpr verify_zero_gauche`: 全 PASS（`lint_sexpr` 388/388 balanced）
- ルート `make py_compile check_format static_analysis`: 全 PASS（`mypy --strict` 618 files 0 issues）
