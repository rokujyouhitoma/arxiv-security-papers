---
ID: 993
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] Self-SAST 品質ゲート：共通 IR 単一走査 Fused attopass 監査（CWE-119/843/400・セルフホスト制約違反 0 件）と S 式・SARIF 2.1.0 二重診断出力 (ID: 993)

## 1. 概要 / Summary
コンパイラ自身のソースコード（Scheme 層・C99 ランタイム層）および各種フロントエンド言語（C99・CTI-QL・Python 風 DSL 等）が合流する共通 IR（`L_mir_ssa` / `L_lir_core`）上で動作する、非破壊・単一走査型の **Self-SAST（自己静的アプリケーションセキュリティ検査）品質ゲート** を構築する。

現状の [verifier.scm](../../ulisp/compiler/verifier.scm) には `define-attopass` 基盤が存在するものの脱糖/ANF/SSA 構造検査に留まっており、CWE セキュリティ命題および SARIF 2.1.0 出力が未接続である。本 Issue では、複数ルールを 1 回の `O(N)` 木/IR 走査へ融合した `define-attopass-suite`（CWE-119 静的バッファ・スタック境界、CWE-843 タグ型・`abi_info`・WB 契約混同、CWE-400 無制限再帰・Fuel/フレーム枯渇、およびセルフホスト制約 `atto-selfhost-subset` / Stage-Poly CSP 検査）を実装し、AI 自己修復ループ向け S 式 `(diagnostic ...)` と CI 連携向け OASIS SARIF 2.1.0 の二重出力を整備して違反 0 件をゲート条件化する。

---

## 2. トレーサビリティ / Traceability
- 関連資料:
  - [DSN-33-12 (パイプライン・Nanopass/Attopass アーキテクチャ)](../designs/DSN-33-12-ulisp_pipeline_pass_nanopass_picopass_dag_architecture.md)
  - [DSN-33-13 (Typed Machine LIR & マルチターゲット設計)](../designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
  - [964-unify-vm-and-sanitizer-checks-via-define-mem-check.md](closed/964-unify-vm-and-sanitizer-checks-via-define-mem-check.md)
  - [988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md](closed/988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md)
  - [989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md](closed/989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [ ] [verifier.scm](../../ulisp/compiler/verifier.scm)
- [ ] [diagnostic.scm](../../ulisp/compiler/diagnostic.scm)
- [ ] [nanopass.scm](../../ulisp/compiler/nanopass.scm)
- [ ] [nanopass_meta.scm](../../ulisp/compiler/nanopass_meta.scm)
- [ ] [value_repr.scm](../../ulisp/compiler/value_repr.scm)
- [ ] [lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm)
- [ ] [c_driver.scm](../../ulisp/driver/c_driver.scm)
- [ ] [driver.scm](../../ulisp/compiler/driver.scm)

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/993-implement-self-sast-fused-attopass-and-sarif-gate`

1. （`polish-issue` 時に詳細設計を記入）

---

## 5. 完了条件 / Success Criteria (DoD)
- [ ] `L_mir_ssa` / `L_lir_core` 上の単一走査 Fused `attopass` ゲートで CWE-119 / CWE-843 / CWE-400 およびセルフホスト許容サブセット違反を検出・遮断でき、コンパイラ本体で違反 0 件を達成すること。
- [ ] AI 向け S 式 `(diagnostic ...)` 出力および OASIS SARIF 2.1.0 出力（`--diag-format=human|sexpr|sarif`, `--sarif-out`）がスキーマ準拠で生成されること。
- [ ] Self-SAST ゲート導入によるコンパイル時間オーバーヘッドが 1% 未満であり、`make -C ulisp bootstrap` および `make -C ulisp test` が全件 PASS すること。
