---
ID: 1050
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] SysV AMD64 ABI 相互運用ランダム生成クロスリンクテスト (GCC/Clang ↔ `ulisp-cc`) (ID: 1050)

## 1. 概要 / Summary

SysV AMD64 ABI 準拠は外部 C ライブラリ（Lua 5.4.7、musl libc 等）とのリンクにおいて必須要件だが、現行の ABI テスト（[test_sysv_abi_calls.scm](../../ulisp/tests/test_sysv_abi_calls.scm)）は固定シグネチャの手書きテストにとどまり、複雑な構造体・共用体・ビットフィールド・`INTEGER`/`SSE`/`MEMORY` 混合分類の取りこぼしを網羅できていない。

本 Issue（Phase T3）では、GCC の `struct-layout-1` に相当するランダム構造体・関数シグネチャ生成器を構築し、「呼出し側 GCC/Clang → 呼ばれ側 `ulisp-cc`」および「呼出し側 `ulisp-cc` → 呼ばれ側 GCC/Clang」の双方向クロスリンク実行で [type_layout.scm](../../ulisp/frontend_c/type_layout.scm)・[c99_lower_abi.scm](../../ulisp/frontend_c/c99_lower_abi.scm)・[124_lir_call_abi.scm](../../ulisp/lir/124_lir_call_abi.scm) の ABI 互換性を検証する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-42 §6, §8 (ULisp LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [Issue #988 (C99 呼び出し引数レジスタ生存解析恒久化)](closed/988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [type_layout.scm](../../ulisp/frontend_c/type_layout.scm) — ネスト構造体・共用体・ビットフィールドのアラインメント・サイズ整合
- [ ] [c99_lower_abi.scm](../../ulisp/frontend_c/c99_lower_abi.scm) / [124_lir_call_abi.scm](../../ulisp/lir/124_lir_call_abi.scm) — `INTEGER`/`SSE`/`MEMORY` 分類・7 引数以上スタック渡し・`sret`・可変長引数降格
- [ ] `ulisp/tests/test_sysv_abi_fuzz.sh`（新規） — ランダム C99 構造体＋関数生成＆ GCC/Clang ↔ `ulisp-cc` クロスリンク検証ハーネス

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1050-sysv-abi-random-cross-link-test-generator`

1. <!-- TODO: refine implementation plan in polish-issue -->

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] <!-- TODO: refine concrete DoD items in polish-issue -->
