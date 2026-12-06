---
ID: 1048
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] ピープホール（Pass 133 / 143）＆ 命令選択規則の 4-bit / 8-bit 網羅等価性検証チェッカー (ID: 1048)

## 1. 概要 / Summary

Pass `133` ([133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm)) および Pass `143` ([143_backend_x86_peephole.scm](../../ulisp/backend/143_backend_x86_peephole.scm)) の書き換え規則や命令選択パターンは数が限られる一方、1 件のフラグ破壊（`ZF`/`SF`/`OF`/`CF`）や符号拡張誤りがコンパイル結果全体へ波及するリスクが高い。

本 Issue（Phase T1）では、[lir_semantics.scm](../../ulisp/lir/lir_semantics.scm) の `define-lir-op` 単一正本を $W \in \{4, 8\}$ ビット幅に縮退評価する純粋 Scheme 網羅検証チェッカーを実装し、各書換え規則の全入力組合せについて出力値・フラグ効果・`%poison`/`%ub` 精錬関係をミリ秒で全数検証する（必要に応じて 64-bit CI 検証用 SMT-LIB2 出力も接続可能とする）。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-42 §5, §8 (ULisp LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [Issue #997 (LIR 実行可能形式意味論 SSOT)](closed/997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [lir_semantics.scm](../../ulisp/lir/lir_semantics.scm) — `W`-bit パラメータ化意味論評価ヘルパーおよび `define-rewrite-rule` 登録仕様
- [ ] [133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm) — ミドルエンドピープホール書換え規則への宣言的検証対象登録
- [ ] [143_backend_x86_peephole.scm](../../ulisp/backend/143_backend_x86_peephole.scm) — x86-64 ピープホール規則（`cmp`/`test`/`movsxd` 等）の網羅検証接続

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1048-small-bitwidth-exhaustive-peephole-verifier`

1. <!-- TODO: refine implementation plan in polish-issue -->

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] <!-- TODO: refine concrete DoD items in polish-issue -->
