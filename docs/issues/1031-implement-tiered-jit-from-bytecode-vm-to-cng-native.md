---
ID: 1031
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] 真の階層型 JIT（Tier-0 バイトコード VM → Tier-1 CNG W^X ネイティブ昇格）実装 (ID: 1031)

## 1. 概要 / Summary

現行の ULisp 実行系では、短時間タスク向けの軽量実行（`ulisp-vm`: `~2.4 ms` 起動）と重負荷向けのネイティブ実行（`ulisp-jit --mode=cng`: `fib_30` `39.34 ms`）が分離しており、`--mode=trace` のトレース最適化もネイティブ `mmap` 実行にまだ接続されていない。

本 Issue では Tier-0（高速バイトコード VM または Core ANF）で即座に実行を開始し、ホット関数・ホットループを検知した単位だけ Tier-1（CNG の W^X `mmap` x86-64 ネイティブコード生成）へ動的昇格する真の階層型 JIT パイプラインを実装し、単一デフォルトモードで「`~3 ms` 起動」と「Chez / Gauche 超えの計算速度」を両立する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-43: ULisp 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [DSN-33-23: ULisp 内因的メタトレーシング JIT アーキテクチャ包括設計書](../designs/DSN-33-23-ulisp_endogenous_meta_tracing_jit_architecture.md)
  - [Issue #1028: 統合ネイティブ実行系（ulisp-jit ⇄ ulisp-cng 統合）および JIT 着脱オプション実装](closed/1028-unify-ulisp-jit-and-cng-with-toggleable-jit-option.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [jit.scm](../../ulisp/driver/jit.scm)
- [ ] [compile_and_go.scm](../../ulisp/driver/compile_and_go.scm)
- [ ] [bytecode_vm.scm](../../ulisp/vm/bytecode_vm.scm)
- [ ] [Makefile](../../ulisp/Makefile)
- [ ] [ref_benchmarks.md](../../ulisp/docs/ref_benchmarks.md)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1031-implement-tiered-jit-vm-to-cng`

<!-- polish-issue フェーズで詳細化 -->

---

## 5. 完了条件 / Success Criteria (DoD)

<!-- polish-issue フェーズで詳細化 -->
- [ ] ホットループ／ホット関数の Tier-0 → Tier-1 (`W^X mmap`) 昇格が実機ネイティブコード実行として動作し、`--no-jit` と同一結果を返すこと
- [ ] 短時間ワークロードと重負荷ワークロードの双方で起動速度とネイティブ性能を両立すること
