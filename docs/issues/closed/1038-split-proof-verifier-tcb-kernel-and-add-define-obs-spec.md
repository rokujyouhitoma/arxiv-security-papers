---
ID: 1038
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] 内蔵 Axiom 検証カーネルの TCB 極小分離 ＆ 固定 ABI 観測等価性スペック (`define-obs-spec`) 導入 (ID: 1038)

## 1. 概要 / Summary

従来 [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm)（1,586 行）には、`define/total`・`define-theorem` DSL、統計収集（`*proof-stats*`）、Lean 4 エクスポータ、CLI 駆動コード（`proof-verify-equiv-file`）、および `PartialEquiv` / `TotalEquiv` 関係検証ロジックが単一ファイルに混在していた。

本 Issue（Phase F1）では、能力封印トークン `*proof-seal-cap*` 所有境界および関係等価性検証エントリを TCB 外の DSL/統計/CLI 層から分離して `ulisp/axiom/equiv/`（[obs_spec.scm](../../../ulisp/axiom/equiv/obs_spec.scm), [kernel.scm](../../../ulisp/axiom/equiv/kernel.scm)）へ独立実装し、SysV AMD64 (`sysv-amd64-obs`) および ARM AAPCS64 (`aapcs64-obs`) 向けの固定 ABI 観測等価性スペック `define-obs-spec`（戻り値・Callee-saved 復元・スクラッチフレーム外メモリ一致・`%c-call`/`%syscall` 外部呼び出しトレース一致）、および Phase N1/N2 の `Meets` 合成フック境界を構築した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §1.1, §3.4, §5.1 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1016 (内蔵証明検証器 v2)](1016-implement-embedded-proof-verifier-relational-equivalence-and-ai-superopt.md)
  - [Issue #1039 (Phase F2: マルチ Matching Points ＆ ガード付き投機フォールバック検証)](../1039-implement-multi-matching-points-and-guarded-fallback-simulation.md)
  - [Issue #1041 (Phase F4: ABI 構造安全 ＆ 定数時間性セキュリティ検査器)](../1041-implement-abi-safety-and-constant-time-security-checker.md)
  - [Issue #1044 (Phase N1: Typed LIR ケイパビリティ契約 ＆ Meets)](../1044-implement-typed-lir-capability-contracts-and-meets-verifier.md)
  - [Issue #1045 (Phase N2: Unary Facts 連携 ＆ equiv_of_meets 厳密合成)](../1045-connect-capability-unary-facts-to-dag-symexec-and-strict-equiv-of-meets.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [obs_spec.scm](../../../ulisp/axiom/equiv/obs_spec.scm)（新規） — `define-obs-spec` 登録・CWE-20 検証、`sysv-amd64-obs`・`aapcs64-obs` テンプレート、`mem-eq-outside-scratch?`（`[-frame, 0)` フィルタ）、`obs-spec-check-states`
- [x] [kernel.scm](../../../ulisp/axiom/equiv/kernel.scm)（新規） — `*proof-seal-cap*` 一元所有（CWE-807 偽造拒否）、`axiom-equiv-verify`、`axiom-equiv-verify-total`、`axiom-equiv-seal!`、`axiom-meets-hook-register!`（CLI/統計/DSL 参照 0 件）
- [x] [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm) — 重複能力シンボル除去、5 要素記号状態（`trace` 蓄積、`%c-call`/`%syscall` 記録）拡張、`proof-verify-partial-equiv` / `proof-verify-total-equiv` の TCB カーネル委譲
- [x] [Makefile](../../../ulisp/Makefile) — `COMPILER_BASE` への `axiom/equiv/obs_spec.scm`・`axiom/equiv/kernel.scm` 登録および `test_axiom_kernel` ターゲット追加
- [x] [test_axiom_kernel.scm](../../../ulisp/tests/test_axiom_kernel.scm)（新規） — 42 項目の TCB 境界・ABI ObsSpec・CWE-807/CWE-20・Meets フック検証テスト

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **未信頼探索器・ユーザーコードによる `:equiv-verified` / 能力トークン偽造** | CWE-807 / CWE-345 | `*proof-seal-cap*`（`eq?` 同一性比較）の発行・検証プリミティブを `ulisp/axiom/equiv/kernel.scm` に一元化し、`axiom-forged-ast?` と `proof-scan-for-forged-seal!` で偽造入力を全面拒否。 |
| **TCB 肥大化および設定・CLI 状態フラグによる検証迂回** | CWE-693 | CLI オプション・`*proof-stats*`・`define/total` DSL 層から `kernel.scm` と `obs_spec.scm` を完全分離（逆参照 0 件）し、検証失敗時はフェイルクローズ。 |
| **不正 `obs-spec` による Callee-saved / メモリ / 外部呼び出し検査の欠落** | CWE-20 | `expand-define-obs-spec` / `axiom-valid-obs-spec?` で必須フィールドおよび型を厳格検査し、未定義・不正スペックを拒否。 |

---

## 5. 実装サマリー / Implementation Summary

Target Branch: `feat/1038-split-proof-verifier-tcb-and-define-obs-spec`

1. **`ulisp/axiom/equiv/obs_spec.scm` 新設**: `sysv-amd64-obs` (`%rax`, `%rdx`, `%xmm0`, Callee-saved `%rbx`–`%r15`, `%rsp`, `frame=64`, `(%c-call %syscall)`) と `aapcs64-obs` (`x0`, `x1`, `v0`, `x19`–`x30`, `sp`, `frame=64`, `(%c-call %syscall)`）、カスタム `define-obs-spec` パーサ、`%obs-strip-scratch-stores` (`mem-eq-outside-scratch?`)、`obs-spec-check-states` を実装。
2. **`ulisp/axiom/equiv/kernel.scm` 新設**: `*proof-seal-cap*` 定義と検証ヘルパ群、CWE-807 境界スキャナ、`axiom-meets-hook-register!`、`axiom-equiv-seal!`、`axiom-equiv-verify`、`axiom-equiv-verify-total` を実装。
3. **`ulisp/compiler/proof_verifier.scm` 統合**: 記号実行状態へ第 5 要素（`%c-call`/`%syscall` トレース）を追加し、`proof-verify-partial-equiv` と `proof-verify-total-equiv` を TCB カーネル委譲へ統合（`test_proof_equiv_v2` 20/20・`test_proof_dsl` 28/28 完全互換）。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `ulisp/axiom/equiv/kernel.scm` と `ulisp/axiom/equiv/obs_spec.scm` が新設され、CLI・統計・`define/total` DSL コードへの逆依存が 0 件であること（`grep` 検査 0 件 PASS）
- [x] `define-obs-spec` による `sysv-amd64-obs` および `aapcs64-obs` が実装され、スクラッチ差異許容・Callee-saved 復元検証・`mem-eq-outside-scratch?`・`%c-call`/`%syscall` トレース一致が正例・反例双方で動作すること
- [x] `*proof-seal-cap*` が `kernel.scm` に一元化され、偽造シール入力が `PROOF-CWE-807` で 100% 拒否されること
- [x] `make -C ulisp lint_sexpr test_axiom_kernel test_proof_equiv_v2 test_proof_dsl proof_check check_scheme_no_diff` がすべて PASS すること（`test_axiom_kernel`: **42/42**, `test_proof_equiv_v2`: **20/20**, `test_proof_dsl`: **28/28**, `proof_check`: `PROOF_CONTRACTS_OK`, `check_scheme_no_diff`: `0 diff lines`）
