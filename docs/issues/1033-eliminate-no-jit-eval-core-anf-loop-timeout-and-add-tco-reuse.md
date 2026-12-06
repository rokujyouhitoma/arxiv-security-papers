---
ID: 1033
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] ulisp-jit --no-jit（eval-core-anf）長時間ループ耐性強化と TCO 環境フレーム再利用 (ID: 1033)

## 1. 概要 / Summary

`ulisp-jit --no-jit`（W^X `mmap(PROT_EXEC)` ゼロの安全な純粋 Core ANF 解釈モード）は `loop_10k` を `21.76 ms` で完走する一方、`loop_100k` で 15 秒タイムアウトする現象が確認された。コンパイル時評価（CTFE）用の `*ctfe-default-step-limit*`（10,000 ステップ）超過によるフォールバック経路および自己末尾再帰ごとの環境フレーム再確保が原因となっている。

本 Issue では、CLI 動的解釈時のステップ上限分離（`--fuel` オプションによる安全な制限・解除を含む）および `eval-core-anf` での自己末尾再帰（TCO）環境フレーム再利用・直接ループ化を実装し、`--no-jit` / `--mode=trace` でも `loop_100k` 以上を安定・省メモリ実行可能にする。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-21: ULisp ステージ多相メタコンパイラ ＆ 二村射影フラクタル実行基盤設計書](../designs/DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)
  - [Issue #1026: Core ANF ステージ多相評価器（意味論 SSOT）の確立と第 1・第 2・第 3 二村射影の統合](closed/1026-unify-core-anf-stage-poly-evaluator-and-futamura-projections.md)
  - [Issue #1028: 統合ネイティブ実行系（ulisp-jit ⇄ ulisp-cng 統合）および JIT 着脱オプション実装](closed/1028-unify-ulisp-jit-and-cng-with-toggleable-jit-option.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm)
- [ ] [jit.scm](../../ulisp/driver/jit.scm)
- [ ] [ref_benchmarks.md](../../ulisp/docs/ref_benchmarks.md)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1033-no-jit-eval-core-anf-loop-tco-reuse`

<!-- polish-issue フェーズで詳細化 -->

---

## 5. 完了条件 / Success Criteria (DoD)

<!-- polish-issue フェーズで詳細化 -->
- [ ] `ulisp-jit --no-jit` および `--mode=trace` で `loop_100k` がタイムアウトせず完走し、`--mode=cng` と同一結果を返すこと
- [ ] CTFE の CWE-400 無限ループ停止保証（`*ctfe-default-step-limit*`）を維持しつつ、CLI の `--fuel` 制御が機能すること
