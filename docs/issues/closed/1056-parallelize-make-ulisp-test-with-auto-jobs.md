---
ID: 1056
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-07
---

# [FEAT/ENH] `make -C ulisp test` の自動並列実行 (`-j$(TEST_JOBS)`) ＆ 並列安全一時ファイル分離 (ID: 1056)

## 1. 概要 / Summary

`make -C ulisp bootstrap` の `BOOTSTRAP_JOBS` / `BOOTSTRAP_JFLAG` と同様に、`make -C ulisp test` でも明示的な `-j` 指定なしで CPU コア数と空きメモリに応じた自動並列実行を行うため、`TEST_JOBS` / `TEST_JFLAG` による 2 段階ディスパッチ（Phase 1: 共有成果物ビルド・静的チェック → Phase 2: `$(TEST_JFLAG)` による全テスト並列実行）を [Makefile](../../../ulisp/Makefile) に実装した。

あわせて並列テスト実行時の一時ファイル・ログ競合を排除するため、[test.sh](../../../ulisp/test.sh)、[test_c.sh](../../../ulisp/test_c.sh)、[test_self_dast.scm](../../../ulisp/tests/test_self_dast.scm)、[common.scm](../../../ulisp/tests/passes/common.scm) の PID スコープ分離と子プロセス終了ステータス判定を強化した。

---

## 2. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [Makefile](../../../ulisp/Makefile) — `TEST_MEM_PER_JOB_MB ?= 512`、`TEST_JOBS`（`nproc`＋`MemAvailable` 上限付き）、`TEST_JFLAG`（外側 `-j` / jobserver 継承）、`TEST_PREBUILD_TARGETS` / `TEST_PARALLEL_TARGETS` の分離と 2 段階 `test:` ルールを実装
- [x] [test.sh](../../../ulisp/test.sh) — `TMP_COMPILE_ERR` / `TMP_ASM_ERR` / `TMP_RUN_ERR` を `$$`（PID）固有化し `cleanup()` と `ULISP_TEST_SKIP_UNIT=1` 時の `build/ulisp_core.scm` コピーガードを追加
- [x] [test_c.sh](../../../ulisp/test_c.sh) — `TMP_C` / `TMP_BIN` / `TMP_C_IN` / `TMP_FILE_C*` / 各エラーログを `$$` 固有化し `cleanup_c()`＋`trap ... EXIT` を導入
- [x] [test_self_dast.scm](../../../ulisp/tests/test_self_dast.scm) — Gauche ホスト実行時の `*dast-tmp-dir*` を `build/dast_tmp_<pid>` に分離し並列シャード・サブプロセス間の衝突を防止
- [x] [common.scm](../../../ulisp/tests/passes/common.scm) — `process-exec` の Gauche ホスト実装で `(sys-wait-exited? st)` を検査し、シグナル終了時に誤って終了コード 0 を返さないよう修正（`(+ 128 (sys-wait-termsig st))`）

---

## 3. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **並列ビルド・テスト実行時の一時ファイル上書き競合（TOCTOU / レース条件）** | CWE-362 / CWE-377 | `test.sh`・`test_c.sh` の出力・入力・ログファイルを全数 `$$` スコープへ移行し、`test_self_dast.scm` の `*dast-tmp-dir*` も `(sys-getpid)` 固有ディレクトリへ分離。また `build/compiler_passes.scm`, `build/ulisp_stdlib.o`, `build/c_driver_runner.scm`, `build/ulisp_core.scm` 等の共有成果物は Phase 1 で確定してから Phase 2 を起動。 |
| **無制限 `-j` 起動によるメモリ枯渇 (OOM) DoS** | CWE-400 | `MemAvailable`（`TEST_MEM_PER_JOB_MB=512` 基準）と `nproc` から安全上限 `TEST_JOBS` を算出し、外側 `MAKEFLAGS` に `-j` / `--jobserver` がある場合は空 `TEST_JFLAG` とし二重起動を防止。 |

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1056-parallelize-make-ulisp-test`

1. **`TEST_JOBS` ＆ `TEST_JFLAG` 導入 ([Makefile](../../../ulisp/Makefile))**
   - `TEST_JOBS`（`MemAvailable` と `nproc` の最小値）と `TEST_JFLAG = $(if $(filter -j% --jobserver%,$(MAKEFLAGS)),,-j$(TEST_JOBS))` を定義し、`TEST_PREBUILD_TARGETS` と `TEST_PARALLEL_TARGETS` に分割した。
2. **並列一時ファイル・ログ分離**
   - [test.sh](../../../ulisp/test.sh)、[test_c.sh](../../../ulisp/test_c.sh)、[test_self_dast.scm](../../../ulisp/tests/test_self_dast.scm)、[common.scm](../../../ulisp/tests/passes/common.scm) を PID 固有パス・シグナル安全性対応へ更新。
3. **動作・フォールバック・時間計測検証**
   - `bash -n` 構文検査、`-n` ドライランフラグ検査、フル並列負荷テスト（全 5 シャード＋12 C99 E2E シェル＋`test_aot`＋`test_c`＋`test_gc_stats`＋`test_in_memory_pipeline`）、`TEST_JOBS=1` 対自動 `-j4` 実測比較、`lint_sexpr` / `check_scheme_no_diff` をすべて実施。

---

## 5. 完了条件 / Success Criteria (DoD)

- [x] `make -C ulisp test` が明示的 `-j` 指定なしで自動的に `$(TEST_JOBS)` 並列ワーカーを起動して全並列テストを実行し、`TEST_JOBS=1` / 明示 `-jN` も尊重すること
- [x] Phase 1 事前ビルドと Phase 2 並列実行間で共有成果物・一時ファイルのレース条件競合がゼロであること
- [x] `make -C ulisp lint_sexpr check_scheme_no_diff` および並列・直列切替スモークテストが PASS すること

---

## 6. 検証結果サマリー / Verification Summary

| 検証項目 | コマンド / 条件 | 結果・実測値 |
| :--- | :--- | :--- |
| **シェルスクリプト構文検査** | `bash -n ulisp/test.sh ulisp/test_c.sh` | PASS (exit 0) |
| **Make フラグ分岐ドライラン** | `make -C ulisp -n test` / `TEST_JOBS=1` / `-j2` | PASS (`TEST_JOBS=4, flag='-j4'` / `TEST_JOBS=1, flag='-j1'` / `-j2` 時 `flag=''`) |
| **並列競合ストレス検証 (5 シャード＋12 E2E シェル＋AOT＋C)** | `time -p make -C ulisp test TEST_PARALLEL_TARGETS="test_scheme_shards test_c99_e2e_shells test_aot test_c test_gc_stats test_in_memory_pipeline"` (`-j4`) | **ALL PASS (exit 0)**、`real 613.24s` (`user 1801.22s`, `sys 91.52s`, **CPU 並列度 3.09x**)、競合 0 件 |
| **自動並列 (`-j4`) vs 直列 (`TEST_JOBS=1`) 比較** | 上記 12 ターゲットサブセットを `make -C ulisp test` 経由で連続実測 | `TEST_JOBS=1`: `real 345.23s` → 自動 `-j4`: **`real 253.58s`** (**-91.65s 短縮**、両方 PASS) |
| **S 式構文チェック ＆ スキーム差分検査** | `make -C ulisp lint_sexpr check_scheme_no_diff` | PASS (`343 file(s)` 括弧バランス正常 / `0 diff lines across 2 Scheme suites (baseline=8afe73569)`) |
