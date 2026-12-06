---
ID: 1046
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] `safe skeleton` / `verify-text` バイナリ機械語突合ツール（`.o` / ELF 関数スケルトン抽出 ＆ 契約後付け検証） (ID: 1046)

## 1. 概要 / Summary

IR やアセンブリソースレベルで検証が通っても、最終リンク後の `.o` や ELF バイナリの `.text` セクションへ未検証コード・意図しないバイナリ差分が混入しないことまで保証するには、NoCompiler の `safe skeleton` / `verify-text` に相当するバイナリ機械語突合機構が必要である。

本 Issue（Phase N3）では、`ulisp/tools/verify_text.scm` を新設し、[144a_x86_assembler.scm](../../ulisp/backend/144a_x86_assembler.scm) / [144_backend_x86_elf.scm](../../ulisp/backend/144_backend_x86_elf.scm) で出力された `.o` / ELF（Lua 5.4.7 や musl C ホット関数等）から対象関数の検証用スケルトンを抽出・契約後付け検証したうえで、最終バイナリの `.text` 機械語バイト列と 1:1 突合するワークフローを実現する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §4.1, §5.1, §6 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1005 (Lua 5.4.7 全 7 ワークロード GCC -O2 全面撃破)](1005-beat-gcc-o2-across-all-lua-547-workloads.md)
  - [Issue #1043 (Phase F6: プロファイラ連動検証済み LIR パッチ適用)](1043-build-profiler-driven-verified-lir-patch-superopt-pipeline.md)
  - [Issue #1044 (Phase N1: Typed LIR ケイパビリティ契約)](1044-implement-typed-lir-capability-contracts-and-meets-verifier.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] `ulisp/tools/verify_text.scm`（新規） — `.o`/ELF 関数スケルトン（`safe skeleton`）抽出 ＆ `.text` セクション機械語バイト列 1:1 突合チェッカー（`verify-text`）
- [ ] [144a_x86_assembler.scm](../../ulisp/backend/144a_x86_assembler.scm) — 検証対象関数境界シンボル／セクション長メタデータ参照連携
- [ ] [144_backend_x86_elf.scm](../../ulisp/backend/144_backend_x86_elf.scm) — 出力 ELF `.text` バイト抽出 ＆ 突合 CLI 統合

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1046-safe-skeleton-and-verify-text-binary-tool`

1. <!-- TODO: refine implementation plan in polish-issue -->

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] <!-- TODO: refine concrete DoD items in polish-issue -->
