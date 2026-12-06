---
ID: 1021
種別: Feature
優先度: Low
ステータス: Open (New)
---

# [FEAT/ENH] 旧スキーマ IR（L_lir_raw / L_lir_canonical）の段階的廃止と L_lir_core / L_lir_mach への統一 (ID: 1021)

## 1. 概要 / Summary

[lir_lang.scm](../../ulisp/lir/lir_lang.scm) にレガシー互換スキーマとして `L_lir_raw` および `L_lir_canonical` が残存しており、[128_lir_branch_fusion.scm](../../ulisp/lir/128_lir_branch_fusion.scm) や [133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm) の内部 `define-pass` は現在も `L_lir_canonical` を参照している（一方、Pass Manager の現役パイプライン契約は `L_lir_managed` → `L_lir_core` → `L_mir_ssa` → `L_lir_mach` を採用している）。

本 Issue では、旧スキーマを参照する内部パスおよびテストを `L_lir_core` / `L_lir_mach` へ段階的に移行し、`L_lir_raw` / `L_lir_canonical` の二重管理を解消・廃止する。

---

## 2. トレーサビリティ / Traceability

- 関連設計書: [DSN-33-13](../../docs/designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
- 関連仕様書: [spec_lir.md](../../ulisp/docs/spec_lir.md), [spec_nanopass.md](../../ulisp/docs/spec_nanopass.md), [spec_pipeline.md](../../ulisp/docs/spec_pipeline.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [lir_lang.scm](../../ulisp/lir/lir_lang.scm)
- [ ] [lir_verifier.scm](../../ulisp/lir/lir_verifier.scm)
- [ ] [128_lir_branch_fusion.scm](../../ulisp/lir/128_lir_branch_fusion.scm)
- [ ] [133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm)
- [ ] [spec_lir.md](../../ulisp/docs/spec_lir.md)
- [ ] [spec_nanopass.md](../../ulisp/docs/spec_nanopass.md)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `refactor/1021-retire-legacy-lir-raw-and-lir-canonical`

*(polish-issue フェーズにて参照箇所の棚卸しと段階的廃止手順を策定)*

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] `polish-issue` にて策定した廃止計画および品質ゲートをすべて満たすこと。
