---
ID: 1018
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] 143_backend_x86_peephole.scm（6,445 行）の責務別モジュール分割と大型 x86 最適化の分離 (ID: 1018)

## 1. 概要 / Summary

[143_backend_x86_peephole.scm](../../ulisp/backend/143_backend_x86_peephole.scm)（6,445 行）の後半には、宣言的な `define-picopass` / `fuse-window-rules` に基づく窓覗き穴最適化だけでなく、大型の x86 固有最適化（Direct-Threaded Switch Dispatch、Jump Threading、Post-Inc / LEA Fusion 等）が手書きで集積し、単一ファイルへのロジック集中・肥大化を招いている。

本 Issue では、[133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm) の 5 分割（Issue #1000）と同様に、`143_backend_x86_peephole.scm` を責務別モジュールへ分割し、並列ビルド性・保守性・最適化パスの直交性を向上させる。

---

## 2. トレーサビリティ / Traceability

- 関連設計書: [DSN-33-12](../../docs/designs/DSN-33-12-ulisp_pipeline_pass_nanopass_picopass_dag_architecture.md), [DSN-33-13](../../docs/designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
- 関連 Issue: [1000-split-133-lir-peephole-for-parallel-bootstrap-speedup.md](closed/1000-split-133-lir-peephole-for-parallel-bootstrap-speedup.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [143_backend_x86_peephole.scm](../../ulisp/backend/143_backend_x86_peephole.scm)
- [ ] [140_backend_x86_64.scm](../../ulisp/backend/140_backend_x86_64.scm)
- [ ] [Makefile](../../ulisp/Makefile)
- [ ] [spec_pipeline.md](../../ulisp/docs/spec_pipeline.md)
- [ ] [spec_backend.md](../../ulisp/docs/spec_backend.md)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `refactor/1018-modularize-143-backend-x86-peephole`

*(polish-issue フェーズにて分割単位・`Makefile` 依存関係を策定)*

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] `polish-issue` にて策定した分割設計および品質ゲートをすべて満たすこと。
