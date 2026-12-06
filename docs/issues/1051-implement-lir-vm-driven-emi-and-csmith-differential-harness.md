---
ID: 1051
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] LIR VM 駆動 EMI (Equivalence Modulo Inputs) ＆ Csmith / YARPGen 差分テストハーネス (ID: 1051)

## 1. 概要 / Summary

Lua や musl のような実在 C99 コードベースは網羅性に限界があり、極端な制御フローや最適化コーナーケースでの C99 フロントエンド〜バックエンドの誤コンパイルを掘り起こすには、ランダムプログラム生成による別角度の攻撃的テストが有効である。

本 Issue（Phase T4）では、[lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm) に基本ブロック実行カウント記録を追加し、ある入力 $I$ で未実行のブロックにのみ変異・削除・ダミー計算注入を行って元出力と一致比較する **他コンパイラ不要の単体完結 EMI テスト**、および UB-free C99 ランダムプログラムを用いた `gcc -O2` vs `ulisp-cc -O2` 差分テストハーネスを整備する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-42 §6, §8 (ULisp LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [DSN-33-45 (内蔵 SAST/DAST ＆ ハードニング C99)](../designs/DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)
  - [Issue #996 (Self-DAST ファジング ＆ 3重差分オラクル)](closed/996-implement-self-dast-peg-fuzzing-triple-oracle-and-shrinking.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm) — 基本ブロック別実行回数プロファイル記録（EMI 変異対象ブロック特定用）
- [ ] [parser.scm](../../ulisp/frontend_c/parser.scm) / `ulisp/tests/` — Csmith / YARPGen / EMI 用差分検証ハーネスおよびチェックサム比較スクリプト

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1051-lir-vm-emi-and-csmith-differential-harness`

1. <!-- TODO: refine implementation plan in polish-issue -->

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] <!-- TODO: refine concrete DoD items in polish-issue -->
