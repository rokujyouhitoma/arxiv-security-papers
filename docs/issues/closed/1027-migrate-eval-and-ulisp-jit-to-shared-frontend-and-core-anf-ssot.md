---
ID: 1027
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] lib/eval.scm および bin/ulisp-jit（mini-eval 廃止）の共通フロントエンド＋Core ANF 意味論 SSOT への移植（SSOT Phase 3） (ID: 1027)

## 1. 概要 / Summary
[eval.scm](../../../ulisp/lib/eval.scm)（`%r7rs-set-eval-backend!` 経由での SSOT 委譲、`ulisp_stdlib.o` 互換維持）および [jit.scm](../../../ulisp/driver/jit.scm) 内の分離実装 `mini-eval`（`jit-mini-eval-supported?` / `jit-mini-eval-seq-supported?` 等）を廃止し、Issue `#1025`（完了済: `2ca03b04b`）の共通 R7RS フロントエンド SSOT（[072_r7rs_frontend_ssot.scm](../../../ulisp/frontend/072_r7rs_frontend_ssot.scm) の `r7rs-frontend-compile-to-core-anf` / `make-frontend-env` / `compile-forms-to-core-anf`）＋ Issue `#1026`（完了済: `e7f1266df`）の Core ANF ステージ多相評価器 SSOT（[eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) の `eval-core-anf` / `make-r7rs-core-anf-eval-backend` / `register-core-anf-trace-hook!`）へ移植を完了した。`bin/ulisp-jit` は単一の `eval-core-anf` をメタトレーシング対象（[case_b_eval.scm](../../../ulisp/jit/case_b_eval.scm)）としつつ `call/cc` 発生時の Fail-Closed デ最適化（deopt）ガードと共通フロントエンドリンク（`build/ulisp_jit_combined.scm`）を備え、R7RS 923 件適合率を **`566/923 (61.3%)` → `697/923 (75.5%)`**（+131 PASS）へ向上させた。

- 前提 Issue:
  - [1025-unify-r7rs-frontend-with-explicit-env-for-aot-cng-ssot.md](1025-unify-r7rs-frontend-with-explicit-env-for-aot-cng-ssot.md)（完了済: `2ca03b04b`）
  - [1026-unify-core-anf-stage-poly-evaluator-and-futamura-projections.md](1026-unify-core-anf-stage-poly-evaluator-and-futamura-projections.md)（完了済: `e7f1266df`）

---

## 2. トレーサビリティ / Traceability
- 関連設計書:
  - [DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
- 前提 Issue・関連資料:
  - [1025-unify-r7rs-frontend-with-explicit-env-for-aot-cng-ssot.md](1025-unify-r7rs-frontend-with-explicit-env-for-aot-cng-ssot.md)（完了済 / SSOT Phase 1）
  - [1026-unify-core-anf-stage-poly-evaluator-and-futamura-projections.md](1026-unify-core-anf-stage-poly-evaluator-and-futamura-projections.md)（完了済 / SSOT Phase 2）
  - [1024-align-ulisp-cng-jit-with-aot-stdlib-and-r7rs-conformance.md](1024-align-ulisp-cng-jit-with-aot-stdlib-and-r7rs-conformance.md)
  - [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md)
  - [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [072_r7rs_frontend_ssot.scm](../../../ulisp/frontend/072_r7rs_frontend_ssot.scm)（#1025 完了済：`make-frontend-env` / `r7rs-frontend-compile-to-core-anf` / `compile-forms-to-core-anf`）
- [x] [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm)（`register-core-anf-trace-hook!` / `*core-anf-trace-hook-cell*` / `jit-merge-point` / `jit-guard-type` / `call/cc` デ最適化フック、`make-r7rs-core-anf-eval-backend` 追加）
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm)（`register-core-anf-trace-hook!`, `make-r7rs-core-anf-eval-backend` エクスポート）
- [x] [eval.scm](../../../ulisp/lib/eval.scm)（`ulisp_stdlib.o` 単体互換を保持しつつ `%r7rs-set-eval-backend!` 経由で CNG/JIT の `eval` を SSOT バックエンドへ委譲）
- [x] [jit.scm](../../../ulisp/driver/jit.scm)（`mini-eval` / `jit-mini-eval-supported?` / `jit-mini-eval-seq-supported?` および旧 `equal?`/`list?` 上書きを完全撤廃し、`jit-core-anf-trace-hook` + `jit-instrument-core-anf` + `r7rs-frontend-compile-to-core-anf` + `eval-core-anf` へ統一）
- [x] [cng_main.scm](../../../ulisp/driver/cng_main.scm)（`bin/ulisp-cng` にも `%r7rs-set-eval-backend!` 経由で `make-r7rs-core-anf-eval-backend` を接続）
- [x] [case_b_eval.scm](../../../ulisp/jit/case_b_eval.scm)（Core ANF / `L-Residual-ANF` 形式・`%values`/`%call-with-values`・`call/cc` 時 Fail-Closed デ最適化・`case-b-eval-core-anf` / `case-b-eval-r7rs-via-core-anf` 追加）
- [x] [pe.scm](../../../ulisp/jit/optimizer/pe.scm) / [to_lir.scm](../../../ulisp/jit/bridge/to_lir.scm) / [deopt.scm](../../../ulisp/jit/runtime/deopt.scm)（`bin/ulisp-jit` / `case_b_eval.scm` の最適化・LIR 変換・Fail-Closed デ最適化連携確認）
- [x] [Makefile](../../../ulisp/Makefile)（`build/ulisp_jit_combined.scm` および `bin/ulisp-jit` ビルドターゲットのリンク整合確認）
- [x] [test_eval_load_repl.scm](../../../ulisp/tests/test_eval_load_repl.scm) / [test_case_b_meta_tracing_jit_eval.scm](../../../ulisp/tests/test_case_b_meta_tracing_jit_eval.scm)（Group 6 追加）/ [run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py)
- [x] [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) / [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)（R7RS 923 件適合率 `697/923 (75.5%)` および 4 ワークロード計測値を記録）

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/1027-migrate-eval-jit-to-core-anf-ssot`

### 4.1 脅威分析・安全性リスクと緩和策
- **トレース肥大化・ガード暴走（CWE-400）**: 長大トレースや過剰ガード生成によるメモリ・JIT バッファ枯渇を防ぐ。
  - **緩和策**: [jit.scm](../../../ulisp/driver/jit.scm) の `*jit-max-trace-length*`（1,000）および `*jit-max-guard-count*`（256）上限を厳守し、超過時は安全にトレース録音を中止してインタープリタパスへ戻す。
- **`call/cc`・例外・多態呼出による誤投機・状態破損（CWE-704 / CWE-755）**: トレース内の継続捕捉や例外発生時にレジスタ・環境・スタックの不整合が起きる危険がある。
  - **緩和策**: [deopt.scm](../../../ulisp/jit/runtime/deopt.scm) 経由で Fail-Closed デ最適化ポイントを生成し、ガード失敗・例外・`call/cc` 境界では `eval-core-anf` の厳密な環境・継続状態へ即座にフォールバックする。また W^X `mmap`/`mprotect` を維持し、旧 `mini-eval` 由来のサイレント `(else 0)` 誤返却を 0 件に根絶する。
- **ビルドリンク境界・Self-SAST・セルフコンパイル制約**: スタンドアロン AOT 標準ライブラリ（`ulisp_stdlib.o` / `test_eval_load_repl`）は `build/compiler_passes.scm` を無条件にはリンクしない一方、`bin/ulisp-cng`（`build/ulisp_cng_combined.scm`）および `bin/ulisp-jit`（`build/ulisp_jit_combined.scm`）は `lib/eval.scm` と `build/compiler_passes.scm` の双方をリンクする。そのため `lib/eval.scm` では `ulisp_stdlib.o` 単体ビルド時に未定義外部シンボル（`ulisp_gvar_*`）を発生させない設計とし、新規コードではローカル `set!` 禁止・dotted variadic 不使用・`make -C ulisp check_scheme_no_diff` 0 diff を厳守する。

### 4.2 実装ステップ
1. **`lib/eval.scm` / `cng_main.scm` の共通フロントエンド＋`eval-core-anf` 委譲統合**
   - [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) に `make-r7rs-core-anf-eval-backend` を実装し、[jit.scm](../../../ulisp/driver/jit.scm) および [cng_main.scm](../../../ulisp/driver/cng_main.scm) から `%r7rs-set-eval-backend!` 経由で [eval.scm](../../../ulisp/lib/eval.scm) の `eval` へ接続した（`ulisp_stdlib.o` 単体ビルド `test_eval_load_repl` 101/101 PASS 互換を維持）。
2. **`driver/jit.scm` の `mini-eval` 完全廃止と `bin/ulisp-jit` SSOT 接続**
   - [jit.scm](../../../ulisp/driver/jit.scm) から `mini-eval`・`jit-mini-eval-supported?`・`jit-mini-eval-seq-supported?` および旧 `equal?`/`list?` 上書きを削除し、`run-aot-compile` は `compile-forms-to-core-anf`、`run-jit-execute` は `r7rs-frontend-compile-to-core-anf` → `jit-instrument-core-anf` → `eval-core-anf`（`register-core-anf-trace-hook!` 接続）＋ `r7rs-env` Fail-Closed フォールバックへ統一した。
3. **メタトレーシング JIT（`case_b_eval.scm`）統合**
   - [case_b_eval.scm](../../../ulisp/jit/case_b_eval.scm) に Core ANF / `L-Residual-ANF` 形式、`call/cc` 時 Fail-Closed デ最適化、`case-b-eval-core-anf` / `case-b-eval-r7rs-via-core-anf` を追加した。
4. **R7RS 923 件＆ベンチマーク計測・ドキュメント同期**
   - `make -C ulisp test_r7rs_jit_cng`・ホットループ JIT 発火（`Dispatched Native JIT Loops: 18`）・4 ワークロード中央値計測を行い、[ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) と [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) に記録した。

---

## 5. 完了条件 / Success Criteria (DoD)
- [x] [eval.scm](../../../ulisp/lib/eval.scm) の `eval` バックエンドフック（CNG/JIT 実行時は `make-r7rs-core-anf-eval-backend` 経由）および [jit.scm](../../../ulisp/driver/jit.scm) の `mini-eval` 完全廃止が完了し、両者が共通フロントエンド（`#1025`）＋ `eval-core-anf` SSOT（`#1026`）上で動作すること。
- [x] `make -C ulisp test_eval_load_repl`（101/101）、`test_case_b_meta_tracing_jit_eval`（36/36）、`test_quadruple_futamura_oracle`（154/154）、`test_futamura_triad_security`（26/26）、`test_compile_and_go_interp`（34/34）、`test_r7rs_jit_cng`（`bin/ulisp-jit` **`697/923 = 75.5%`**、+131 PASS、偽陽性 `(else 0)` 0 件、`bin/ulisp-cng` **`610/923 = 66.1%`**）が PASS すること（注：`test_jit` 配下の既存 `test_jit_buffer` 5.2 は本 Issue 非変更ファイル上の既知不整合）。
- [x] `make -C ulisp check_scheme_no_diff`（0 diff）、`make -C ulisp test_fast`（Tier 1〜3 全 PASS）、`make -C ulisp lint_sexpr verify_zero_gauche` が 100% PASS すること。
- [x] `./ulisp/bootstrap.sh`（Stage 0a Self-SAST 0 件 + Stage 0b/0c + `stage2-modular == stage3-modular` ELF ビット一致 SHA-256: `deb70f48677bd5c8a8dc124e3d212a95d3c3be96c64b75bee8ad4c043f5a1027`）が PASS し、[ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) / [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) が最新実測値と同期されていること（絶対パス・リンク切れ 0 件）。
