---
ID: 1019
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] 132_lir_braun_ssa.scm（3,774 行）の SSA 構築・C99 mem2reg・MIR 最適化・降格への責務別分割 (ID: 1019)

## 1. 概要 / Summary

[132_lir_braun_ssa.scm](../../ulisp/lir/132_lir_braun_ssa.scm)（3,774 行）に、Braun et al. (2013) SSA 構築、Dominator Tree 構築、C99 `mem2reg` スカラ昇格、自然ループ解析、MIR SSA 最適化群（SCCP / GVN / LICM / ADCE）、および `L_mir_ssa` → `L_lir_mach` 降格がすべて 1 ファイルに同居している。

本 Issue では、各最適化・解析が相互に絡み合うのを防ぎ、並列コンパイル・単体テスト・保守を容易にするため、機能責務ごとにファイルを分割・整理する。

---

## 2. トレーサビリティ / Traceability

- 関連設計書: [DSN-33-13](../../docs/designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
- 関連仕様書: [spec_pipeline.md](../../ulisp/docs/spec_pipeline.md)
- 関連 Issue: [1000-split-133-lir-peephole-for-parallel-bootstrap-speedup.md](closed/1000-split-133-lir-peephole-for-parallel-bootstrap-speedup.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [132_lir_braun_ssa.scm](../../ulisp/lir/132_lir_braun_ssa.scm)
- [ ] [lir_parallel_move.scm](../../ulisp/lir/lir_parallel_move.scm)
- [ ] [pass_manager.scm](../../ulisp/compiler/pass_manager.scm)
- [ ] [Makefile](../../ulisp/Makefile)
- [ ] [spec_pipeline.md](../../ulisp/docs/spec_pipeline.md)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `refactor/1019-modularize-132-lir-braun-ssa`

*(polish-issue フェーズにて分割単位・モジュール依存順序を策定)*

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] `polish-issue` にて策定した分割設計および品質ゲートをすべて満たすこと。
