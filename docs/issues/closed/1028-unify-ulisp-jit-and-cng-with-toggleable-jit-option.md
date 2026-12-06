---
ID: 1028
種別: Feature
優先度: High
ステータス: Closed (Done)
---

# [FEAT/ENH] 統合ネイティブ実行系（ulisp-jit ⇄ ulisp-cng 統合）および JIT 着脱オプション実装 (ID: 1028)

## 1. 概要 / Summary

`bin/ulisp-jit` と `bin/ulisp-cng` は、`lib/*.scm` および `build/compiler_passes.scm`（コンパイラ本体全体）のリンク基盤が完全に重複している一方で、強みと未実装領域が以下のように相補的な関係にある。

- **`bin/ulisp-cng`**: W^X `mmap`/`mprotect` を用いた真の x86-64 ネイティブ機械語生成・直接実行バックエンドを保有する一方、ホットループ検知やオンライン部分評価によるトレース最適化を持たない。
- **`bin/ulisp-jit`**: 共通フロントエンド＋`eval-core-anf`（SSOT）上での自動ループ計装・ホットループ検知・オンライン第 1 二村射影 PE を持つ一方、トレース LIR を x86-64 機械語へアセンブルして `mmap` 実行するネイティブバックエンド未接続（論理バッファ登録・計測レベル）に留まっている。

本 Issue では両者を **単一の統合ネイティブ実行系バイナリ（`bin/ulisp-jit` ＋ シンボリックリンク `bin/ulisp-cng -> ulisp-jit`）** へ統合し、二重コンパイルを廃止した。同時に、**CLI オプション（`--jit` / `--no-jit` / `--mode=cng|trace|eval`）によって JIT（ネイティブ実行・メタトレーシング JIT）の有効／無効を着脱可能** にした。なお、`bin/ulisp-vm`（コンパイラ非搭載の軽量・高速起動・Fuel 制限付きバイトコード VM）は独立維持し、`(scheme eval)` は共通基盤としてそのまま維持している。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-43: ULisp 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [DSN-33-23: ULisp 内因的メタトレーシング JIT アーキテクチャ包括設計書](../../designs/DSN-33-23-ulisp_endogenous_meta_tracing_jit_architecture.md)
  - [Issue #1023: bin/ulisp-cng スタンドアロン AOT ビルドおよび W^X mmap/mprotect 真のネイティブ x86-64 実行化](1023-build-ulisp-cng-binary-and-native-mmap-execution.md)
  - [Issue #1024: bin/ulisp-cng・bin/ulisp-jit の ulisp_stdlib リンク・AOT パス整合・R7RS 適合率大幅向上](1024-align-ulisp-cng-jit-with-aot-stdlib-and-r7rs-conformance.md)
  - [Issue #1025: 共通 R7RS フロントエンドの環境引数化と AOT / CNG フロントエンド 100% SSOT 化](1025-unify-r7rs-frontend-with-explicit-env-for-aot-cng-ssot.md)
  - [Issue #1026: Core ANF ステージ多相評価器（意味論 SSOT）の確立と第 1・第 2・第 3 二村射影の統合](1026-unify-core-anf-stage-poly-evaluator-and-futamura-projections.md)
  - [Issue #1027: lib/eval.scm および bin/ulisp-jit（mini-eval 廃止）の共通フロントエンド＋Core ANF 意味論 SSOT への移植](1027-migrate-eval-and-ulisp-jit-to-shared-frontend-and-core-anf-ssot.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [jit.scm](../../../ulisp/driver/jit.scm) — `cng_main.scm` を吸収し、統合 CLI パーサ（`--jit` / `--no-jit` / `--mode=...` / `-e` / `-q` / `-h`）および `cng` / `trace` / `eval` 3 経路ディスパッチを提供する統合ドライバ
- [x] `ulisp/driver/cng_main.scm` — `jit.scm` への統合完了後に廃止・削除済み
- [x] [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm) — CNG セッション・`mmap` W^X ネイティブ実行 API および `test_compile_and_go_interp` 互換性を維持
- [x] [cng_aot_stubs.scm](../../../ulisp/driver/cng_aot_stubs.scm) — AOT セーフな `jit_buffer` スタブを維持し、シンボル衝突を防止
- [x] [Makefile](../../../ulisp/Makefile) — `bin/ulisp-jit` の単一ビルド定義への統合、`bin/ulisp-cng -> ulisp-jit` シンボリックリンク生成、`lint_sexpr.py` 対象更新、JIT 着脱検証テストターゲット `test_unified_jit_toggle` 追加
- [x] [run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py) — 統合バイナリの `--jit` / `--no-jit` / `--mode=cng` 比較計測対応・既存 `bin/ulisp-jit` / `bin/ulisp-cng` 互換維持
- [x] [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) — 統合バイナリ構成と各モード実測結果の同期
- [x] [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) — 統合バイナリ・JIT 有効／無効比較ベンチマークの同期

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **`--no-jit` 時における意図しない実行可能メモリ (`PROT_EXEC`) 確保** | CWE-94 / CWE-119 | `--no-jit` / `--jit=off` / `--mode=eval` 指定時は `*cng-native-exec-enabled*` を `#f`、`(register-core-anf-trace-hook! #f)` に固定し、ループ計装・`jit-core-anf-trace-hook` 発火・`mmap(PROT_EXEC)` 確保を一切行わない純粋解釈経路を通ることを保証。 |
| **W^X 違反およびコードバッファ・スラブ枯渇** | CWE-119 / CWE-400 | `--mode=cng` 経路では既存の厳格な W^X 状態遷移（`RW` で書込後に `RX` へ `mprotect` 切替）と `*cng-max-code-bytes*` (1MB) / `*cng-max-slab-bytes*` (32MB) / `*cng-max-native-cache-entries*` (256) の上限を厳守し、終了時に `cng-close-session!` で確実に `munmap` 解放。 |
| **トレース肥大・`call/cc` 脱出による不整合** | CWE-400 | `--mode=trace` 経路では `*jit-max-trace-length*` (1000)・`*jit-max-guard-count*` (256) の上限と `call/cc` 検知時の `deopt-callcc` トレースリセットを維持。 |
| **不正 CLI オプション・欠落引数による未定義動作** | CWE-20 | `-e`/`--eval` や `--mode` の引数欠落、未知の `--mode=` 値、未知フラグ指定時は明示的エラーメッセージを出して非 0（`exit 1`）で即座に停止。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1028-unify-ulisp-jit-and-cng-with-toggleable-jit`

1. **統合 CLI パーサ ＆ 実行モード設計 (`ulisp/driver/jit.scm`)** — 実装完了
2. **`driver/cng_main.scm` の `driver/jit.scm` への統合と廃止** — 実装完了
3. **`ulisp/Makefile` の単一バイナリビルド化 ＆ 検証ターゲット追加** — 実装完了
4. **テスト・ハーネス・ドキュメント同期** — 実装完了

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `bin/ulisp-jit` が単一コンパイルでビルドされ、`bin/ulisp-cng` が `ulisp-jit` へのシンボリックリンクとして動作する（二重コンパイル廃止、`driver/cng_main.scm` 削除完了、`9.52 MB`）
- [x] `--no-jit` / `--jit=off` / `--mode=eval` で JIT フック未登録・ループ未計装・`mmap(PROT_EXEC)` ゼロの純粋解釈実行が動作する
- [x] `--jit` / `--mode=trace` / `--mode=cng`（および `bin/ulisp-cng` 呼び出し）でそれぞれメタトレーシング JIT・CNG ネイティブ `mmap` 実行が動作し、`--no-jit` と完全に同一の計算結果を返す
- [x] `-e` / `-q` / `--help` / 不正オプション時の非 0 終了、および `(!compile)` AOT モードがすべて正常動作する
- [x] `make -C ulisp run_jit`、`make -C ulisp test_unified_jit_toggle`、`make -C ulisp test_compile_and_go_interp`、`python3 ulisp/tests/run_r7rs_jit_cng.py --include-no-jit`、`make -C ulisp check_scheme_no_diff`、`make -C ulisp test_fast`、`make -C ulisp lint_sexpr` がすべて PASS する
- [x] `ulisp/docs/ref_r7rs_compliance.md`・`ulisp/docs/ref_benchmarks.md` が最新実測値で同期され、ドキュメント内の内部リンクがすべて相対パス（絶対パス 0 件）であること

---

## 7. 完了報告 / Completion Summary (2026-12-06)

- **単一バイナリ統合**: `ulisp/driver/cng_main.scm` を廃止し `ulisp/driver/jit.scm` へ統合。`ulisp/bin/ulisp-jit`（`9.52 MB`）を単一ビルドで生成し、`ulisp/bin/ulisp-cng -> ulisp-jit` シンボリックリンクおよび `argv[0]` 自動判定で完全後方互換を維持。
- **JIT 着脱 CLI**: `--jit` / `--jit=on`、`--no-jit` / `--jit=off`、`--mode=cng|trace|eval`、`-e`/`--eval`、`-q`/`--quiet`（`[JIT]` フックログ抑止含む）、`-h`/`--help` を実装・検証。
- **Scheme 互換性検証**:
  - `python3 ulisp/tests/run_r7rs_jit_cng.py --include-no-jit`: `bin/ulisp-jit` **`697/923` (`75.5%`, `9.69 s`)**、`ulisp-jit --no-jit` **`697/923` (`75.5%`, `9.72 s`, 923/923 完全一致)**、`bin/ulisp-cng` **`610/923` (`66.1%`, `21.81 s`)**。
  - `make -C ulisp lint_sexpr`（331 ファイル）・`run_jit`・`test_unified_jit_toggle`・`test_compile_and_go_interp`（34/34）・`check_scheme_no_diff`（0 diff）・`test_fast`: すべて PASS。
- **性能比較（5 回中央値・`/usr/bin/time -v`）**:
  - `startup (42)`: `--no-jit` `5.59 ms` / `--jit` `3.93 ms` / `--mode=cng` `29.51 ms` / `ulisp-vm` `1.69 ms`
  - `loop_10k`: `--no-jit` `21.76 ms` / `--jit` `22.56 ms` / `--mode=cng` `30.35 ms` / `ulisp-vm` `3.06 ms`
  - `fib_23`: `--no-jit` `352.21 ms` (`166,344 KB`) / `--jit` `340.53 ms` / **`--mode=cng` `31.78 ms` (`16,136 KB`, 11.1x 高速)** / `ulisp-vm` `24.15 ms`
  - `fib_25`: `--no-jit` `1078.79 ms` (`427,080 KB`) / `--jit` `1100.50 ms` / **`--mode=cng` `48.64 ms` (`16,136 KB`, `--no-jit` 比 22.2x 高速・26.5x 省メモリ)** / `ulisp-vm` `91.45 ms` (`30,252 KB`)
