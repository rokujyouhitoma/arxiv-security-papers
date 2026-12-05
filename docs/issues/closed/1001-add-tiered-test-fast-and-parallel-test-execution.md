---
ID: 1001
種別: Feature
優先度: High
ステータス: Closed
完了日: 2026-12-06
---

# [FEAT/ENH] make -C ulisp test の階層化（test_fast 1〜2分 Fail-Fast スイート新設 ＆ -j4 並列実行化） (ID: 1001)

## 1. 概要 / Summary

現在 `make -C ulisp test` は、多数の独立した Scheme/C99/PEG テストスイートと重い 3-Stage ブートストラップ（`test_aot`）が単一経路で逐次実行される構造となっており、全体完了まで約 50〜60 分を要する。また、後段の重要スイート（`test_c99_e2e` / `test_c99_pch_opt` / `test_aot`）の失敗に気づくまでに長時間の待ち時間が発生し、開発・AI デバッグ時のターンアラウンドが著しく悪い。

本 Issue では、（1）1〜2 分で主要リグレッションを検知する Fail-Fast 階層ターゲット `make -C ulisp test_fast` の新設、（2）ビルドディレクトリ・一時ファイルの衝突排除による `make -C ulisp -j4 test` の安全な並列実行対応を実施した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [Makefile](../../../ulisp/Makefile)
  - [test.sh](../../../ulisp/test.sh)
  - [Issue #999 (インメモリ・パイプライン＆常駐バッチ実行基盤)](999-implement-in-memory-compiler-pipeline-and-batch-test-runner.md)
  - [Issue #1002 (`check_scheme_no_diff` 10秒ゲート)](../1002-add-scheme-mode-zero-diff-fast-gate.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [Makefile](../../../ulisp/Makefile)（`.PHONY` への `test_fast` 追加、`test_fast` ターゲット定義、`build/runner_temp.scm` を使用する 9 ターゲットの `build/runner_$@.scm` 隔離、`test_aot` の前提依存化と `ULISP_TEST_SKIP_UNIT=1` 連携）
- [x] [test.sh](../../../ulisp/test.sh)（`ULISP_TEST_SKIP_UNIT=1` 時に `make compiler` / Step 0 ユニットテストの二重再帰実行を抑止）

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1001-add-tiered-test-fast-and-parallel-test-execution`

1. **`test_fast` ターゲットの新設（目安 1〜2 分、Fail-Fast 階層実行）**:
   - [Makefile](../../../ulisp/Makefile) の `.PHONY` に `test_fast` を追加した。
   - 短い順に Fail-Fast 実行する 3 段階構成として `test_fast` を定義した：
     - **Tier 1（静的・構文・ゼロ差分ゲート）**: `verify_zero_gauche`、`test_lint_sexpr`、`test_r7rs_traceability`（[Issue #1002](../1002-add-scheme-mode-zero-diff-fast-gate.md) 実装後に `check_scheme_no_diff` を組み込み予定）
     - **Tier 2（コンパイラパス・C99 コア回帰）**: `test_passes`、`test_c99_int_lowering`、`test_c99_e2e`、`test_c99_pch_opt`
     - **Tier 3（ランタイム・インメモリパイプラインスモーク）**: `test_runtime`、`test_in_memory_pipeline`
2. **並列実行（`-j4`）を阻害する共有ファイル競合の排除**:
   - [Makefile](../../../ulisp/Makefile) 内で `build/runner_temp.scm` を共有していた 9 ターゲット（`test_extern_symbols`, `test_power_assert`, `test_traceback`, `test_140`, `test_143`, `test_144a`, `test_elf64`, `test_144`, `test_in_memory_pipeline`）の出力先を `build/runner_$@.scm` へ隔離した。
   - `test_aot` に `core compiler test_passes test_annotator test_rtyper test_lir` を前提条件として追加し、`ULISP_TEST_SKIP_UNIT=1 ./test.sh` で起動することで、`-j4` 実行時に [test.sh](../../../ulisp/test.sh) 内の再帰 `make` が他ターゲットと競合しないよう整理した。
3. **トップレベル `test` の `-j4` 並列実行対応**:
   - `make -C ulisp -j4 test` で全テストスイートが競合なく並列走行し、100% PASS することを確認した。

---

## 5. 完了条件 / Success Criteria (DoD)

- [x] `time make -C ulisp test_fast` が 2 分以内で完了し、終了コード 0 で PASS すること（実測: `-j4` で **0m51.966s**、直列で **1m19.521s**）。
- [x] `time make -C ulisp -j4 test` が一時ファイル競合・レースコンディションなく 100% PASS し、直列実行比での明確な高速化が確認できること（実測: **19m44.278s** / CPU user `62m3.981s`、約 3.14 倍並列化、Exit 0）。
- [x] ルート `make py_compile` および [Makefile](../../../ulisp/Makefile) の `verify_zero_gauche` / `test_lint_sexpr` が PASS すること（`Ran 23 tests in 0.002s OK`）。
- [x] 全 Markdown リンクが相対パスであること（絶対パス 0 件）。
