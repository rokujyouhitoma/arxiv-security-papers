---
ID: 1020
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] run-c99-o2-fixpoint-pipeline の未登録最適化関数を Pass Manager 宣言的スケジューリングへ統合 (ID: 1020)

## 1. 概要 / Summary

[pass_manager.scm](../../ulisp/compiler/pass_manager.scm) の C99 向け `-O2` ドライバ `run-c99-o2-fixpoint-pipeline` において、`lir-fold-local-stack-addr-derefs`, `lir-inline-static-c99-functions`, `lir-ebb-heap-cse`, `lir-elim-diamond-slot-joins`, `lir-color-stack-slots-in-ir` 等が Pass Manager 未登録のまま固定順で直接ネスト呼び出しされており、`:requires` / `:preserves` / `:invalidates` 契約、プロファイリング（`--time-passes`）、IR ダンプ（`--dump-after`）、パス無効化（`--disable-pass`）、VM 翻訳検証（`--verify-each-pass-vm`）といった宣言的スケジューリング基盤から外れている。

本 Issue では、これらの C99 `-O2` 最適化を `pass-descriptor` として Pass Manager に正式登録し、統一的な宣言的パイプライン制御へ統合する。

---

## 2. トレーサビリティ / Traceability

- 関連設計書: [DSN-33-12](../../docs/designs/DSN-33-12-ulisp_pipeline_pass_nanopass_picopass_dag_architecture.md), [DSN-33-13](../../docs/designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
- 関連仕様書: [spec_pipeline.md](../../ulisp/docs/spec_pipeline.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [pass_manager.scm](../../ulisp/compiler/pass_manager.scm)
- [ ] [133d_lir_c99_opt.scm](../../ulisp/lir/133d_lir_c99_opt.scm)
- [ ] [133c_lir_regalloc.scm](../../ulisp/lir/133c_lir_regalloc.scm)
- [ ] [c_driver.scm](../../ulisp/driver/c_driver.scm)
- [ ] [spec_pipeline.md](../../ulisp/docs/spec_pipeline.md)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `refactor/1020-register-c99-o2-passes-in-pass-manager`

*(polish-issue フェーズにて登録パス ID・解析契約・互換ラッパを策定)*

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] `polish-issue` にて策定した統合設計および品質ゲートをすべて満たすこと。
