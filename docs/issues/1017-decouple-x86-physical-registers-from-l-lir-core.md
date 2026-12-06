---
ID: 1017
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] L_lir_core からの x86-64 物理レジスタ名分離とターゲット中立 IR の確立 (ID: 1017)

## 1. 概要 / Summary

[lir_lang.scm](../../ulisp/lir/lir_lang.scm) において、`L_lir_core` の `Register` 非終端記号に `%rax`〜`%r15`, `%al`, `%xmm0`〜`%xmm15` といった x86-64 物理レジスタ名が直接含まれており、完全なターゲット非依存 IR ではなく x86-64 寄りの表現になっている（現在、[150_backend_aarch64.scm](../../ulisp/backend/150_backend_aarch64.scm) 側が x86 レジスタ名を変換して吸収している）。

本 Issue では、`L_lir_core` / `L_mir_ssa` からの x86-64 物理レジスタ直書き依存を段階的に分離し、抽象レジスタ・仮想レジスタ中心のターゲット中立な表現へ整理する。

---

## 2. トレーサビリティ / Traceability

- 関連設計書: [DSN-33-13](../../docs/designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
- 関連仕様書: [spec_lir.md](../../ulisp/docs/spec_lir.md), [spec_backend.md](../../ulisp/docs/spec_backend.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [lir_lang.scm](../../ulisp/lir/lir_lang.scm)
- [ ] [lir_verifier.scm](../../ulisp/lir/lir_verifier.scm)
- [ ] [130_lir.scm](../../ulisp/lir/130_lir.scm)
- [ ] [131_lower_managed_dialect.scm](../../ulisp/lir/131_lower_managed_dialect.scm)
- [ ] [132_lir_braun_ssa.scm](../../ulisp/lir/132_lir_braun_ssa.scm)
- [ ] [140a_x86_isel.scm](../../ulisp/backend/140a_x86_isel.scm)
- [ ] [150_backend_aarch64.scm](../../ulisp/backend/150_backend_aarch64.scm)
- [ ] [160_backend_c.scm](../../ulisp/backend/160_backend_c.scm)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1017-decouple-x86-physical-registers-from-l-lir-core`

*(polish-issue フェーズにて詳細設計・段階的移行手順を策定)*

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] `polish-issue` にて策定した移行計画および品質ゲートをすべて満たすこと。
