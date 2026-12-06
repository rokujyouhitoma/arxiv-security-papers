---
ID: 1043
種別: Feature
優先度: Medium
ステータス: Open (New)
---

# [FEAT/ENH] プロファイラ連動ホット関数抽出 → 検証済み LIR パッチ自動適用パイプライン (Verified Superopt E2E) (ID: 1043)

## 1. 概要 / Summary

これまで単体コマンド `--verify-equiv` で証明書検査自体は可能になっているが、プロファイラが特定したホット関数（[Issue #1005](1005-beat-gcc-o2-across-all-lua-547-workloads.md) の Lua 5.4.7 VM ループや文字列／UTF エンコード等）を切り出し、書き換え候補＋`equiv-proof` v2 の検証に合格したパッチのみを `:equiv-verified #t` 封緘付きで Pass 133 以降の `L_lir_canonical` へ自動置換適用して ELF / C99 バックエンドへ渡すパイプラインが未接続である。

本 Issue（Phase F6）では、プロファイラからホット関数 `L_lir_core` S 式を抽出し、`--apply-verified-patch` 経由で検証済みパッチのみをコンパイルパイプラインへ安全注入する E2E 統合を実装する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §4, §6 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1005 (Lua 5.4.7 全 7 ワークロード GCC -O2 全面撃破)](1005-beat-gcc-o2-across-all-lua-547-workloads.md)
  - [Issue #1039 (Phase F2)](1039-implement-multi-matching-points-and-guarded-fallback-simulation.md)
  - [Issue #1041 (Phase F4)](1041-implement-abi-safety-and-constant-time-security-checker.md)
  - [Issue #1042 (Phase F5)](1042-integrate-lir-vm-differential-prefilter-and-counterexample-crosscheck.md)
  - [Issue #1045 (Phase N2: equiv_of_meets 厳密合成ゲート)](1045-connect-capability-unary-facts-to-dag-symexec-and-strict-equiv-of-meets.md)
  - [Issue #1046 (Phase N3: Lua/musl ホット関数の `.text` 機械語バイト突合)](1046-implement-safe-skeleton-and-verify-text-binary-matching-tool.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [c_driver.scm](../../ulisp/driver/c_driver.scm) / [profile_lua_build.py](../../ulisp/scripts/profile_lua_build.py) — `--profile-phases` 連携ホット関数 `L_lir_core` S 式抽出・エクスポート機能
- [ ] [driver.scm](../../ulisp/compiler/driver.scm) / `ulisp/middleend/`（Pass 133 以降接続点） — `--apply-verified-patch` による検証起動と `:equiv-verified #t` 封緘済み関数の安全置換

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1043-profiler-driven-verified-lir-patch-pipeline`

1. <!-- TODO: refine implementation plan in polish-issue -->

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] <!-- TODO: refine concrete DoD items in polish-issue -->
