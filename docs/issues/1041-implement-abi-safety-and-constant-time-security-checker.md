---
ID: 1041
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] `L_lir_core` ABI 構造安全 ＆ 定数時間性セキュリティ検査器 (`security_check.scm`) 実装 (ID: 1041)

## 1. 概要 / Summary

AI エージェントや超最適化器が生成する低水準 `L_lir_core` 命令列が機能的に等価であっても、スタックポインタより下位領域への不正書込み・未許可の間接ジャンプ・GC 割り込みを起こす Managed 命令の混入、あるいは暗号・定数時間文字列比較関数において秘密データ（`:secret` タグ入力）に依存する分岐・メモリアドレスアクセスを新たに導入してしまうリスクがある。

本 Issue（Phase F4）では、`ulisp/axiom/equiv/security_check.scm` を実装し、書き換え後の `L_lir_core` に対する構造・ABI 安全規則検査および記号実行状態上の分岐・アドレス式に対する秘密非依存（定数時間性）検査をカーネルに組み込む。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §3.5 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [DSN-33-45 (コンパイラ内蔵 SAST / DAST ＆ ハードニング C99)](../designs/DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)
  - [Issue #1038 (Phase F1: TCB 分離)](1038-split-proof-verifier-tcb-kernel-and-add-define-obs-spec.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] `ulisp/axiom/equiv/security_check.scm`（新規） — スタック境界・間接ジャンプ・Managed 命令禁止検査および `:secret` 入力レジスタ由来の分岐条件・メモリアドレス計算テイント検査
- [ ] [lir_verifier.scm](../../ulisp/lir/lir_verifier.scm) — `L_lir_core` 構造安全ルールとの整合連携

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1041-abi-safety-and-constant-time-security-checker`

1. <!-- TODO: refine implementation plan in polish-issue -->

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] <!-- TODO: refine concrete DoD items in polish-issue -->
