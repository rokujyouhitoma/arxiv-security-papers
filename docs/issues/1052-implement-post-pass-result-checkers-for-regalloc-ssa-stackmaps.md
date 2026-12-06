---
ID: 1052
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] 複雑アルゴリズム O(V+E) 事後チェッカー 3 点セット (Regalloc / Braun SSA / GC Stackmap) (ID: 1052)

## 1. 概要 / Summary

[132_lir_braun_ssa.scm](../../ulisp/lir/132_lir_braun_ssa.scm)（Braun SSA 構築）、レジスタ割り付け／コアレシング、および [131_lir_safepoint.scm](../../ulisp/lir/131_lir_safepoint.scm)（GC スタックマップ生成）はアルゴリズム自体を形式証明するコストが高いため、Rideau & Leroy (CC 2010) 方式にならい、変換後の IR/CFG 出力が満たすべき不変条件だけを $O(V+E)$ で検査する **軽量事後チェッカー（Result Checkers）** を組み込むことが最も費用対効果が高い。

本 Issue（Phase T5）では、`verify-regalloc-equivalence`（各使用地点での物理レジスタ／スタックスロット値一致＋ABI/ライトバリア非破壊検査）、`verify-ssa-dominance-and-phis`（狭義支配・$\phi$/ブロック引数整合検査）、および `verify-safepoint-stackmaps`（全セーフポイント生存管理ポインタ包含検査）の 3 点セットを実装し、[lir_verifier.scm](../../ulisp/lir/lir_verifier.scm) へ統合する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-42 §7, §8 (ULisp LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [Issue #990 (大域 SSA レジスタ割付 ＆ XMM 昇格)](closed/990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md)
  - [Issue #992 (Lua 5.4.7 GCC -O2 最適化基盤)](closed/992-beat-gcc-execution-speed-on-lua-547-workloads.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [lir_verifier.scm](../../ulisp/lir/lir_verifier.scm) — `verify-regalloc-equivalence`, `verify-ssa-dominance-and-phis`, `verify-safepoint-stackmaps` 統合ゲート
- [ ] [132_lir_braun_ssa.scm](../../ulisp/lir/132_lir_braun_ssa.scm) — Braun SSA 支配木・ブロック引数整合出力確認
- [ ] [131_lir_safepoint.scm](../../ulisp/lir/131_lir_safepoint.scm) — セーフポイント生存ポインタ集合とスタックマップ照合連携

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1052-post-pass-result-checkers-regalloc-ssa-stackmaps`

1. <!-- TODO: refine implementation plan in polish-issue -->

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] <!-- TODO: refine concrete DoD items in polish-issue -->
