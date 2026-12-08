---
ID: 1050
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-08
---

# [FEAT/ENH] SysV AMD64 ABI 相互運用ランダム生成クロスリンクテスト (GCC/Clang ↔ `ulisp-cc`) (ID: 1050)

## 1. 概要 / Summary

SysV AMD64 ABI 準拠は外部 C ライブラリ（Lua 5.4.7、musl libc 等）とのリンクにおいて必須要件だが、現行の ABI テスト（[test_sysv_abi_calls.scm](../../../ulisp/tests/test_sysv_abi_calls.scm)）は固定シグネチャの手書きテストにとどまり、複雑なネスト構造体・共用体・ビットフィールド・`INTEGER`/`SSE`/`MEMORY` 混合 eightbyte 分類の取りこぼしを網羅できていなかった。

本 Issue（Phase T3）では、GCC の `struct-layout-1` に相当する決定論的ランダム C99 構造体・関数シグネチャ生成器（[gen_sysv_abi_tests.py](../../../ulisp/scripts/gen_sysv_abi_tests.py)）を構築し、「呼出し側 GCC/Clang → 呼ばれ側 `ulisp-cc`」および「呼出し側 `ulisp-cc` → 呼ばれ側 GCC/Clang」の双方向クロスリンク実行で [type_layout.scm](../../../ulisp/frontend_c/type_layout.scm)・[c99_lower_abi.scm](../../../ulisp/frontend_c/c99_lower_abi.scm)・[124_lir_call_abi.scm](../../../ulisp/lir/124_lir_call_abi.scm) および LIR 最適化パスの ABI 互換性を包括検証した。また発見された LIR 生存解析・スタック引数最適化バグを修正し、`make -C ulisp test` 全スイート（Stage 0–3 セルフホスティング固定点含む）をエラー 0 件で通過させた。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-42 §6, §8 (ULisp LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [Issue #988 (C99 呼び出し引数レジスタ生存解析恒久化)](988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md)

---

## 3. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **テスト生成器／コンパイル呼び出し経由のシェルインジェクション** | CWE-78 | コンパイラ・リンク呼び出しでは文字列結合による `eval` やシェル展開を使わず、配列引数形式で固定バイナリ／ドライバ（`gcc`, `clang`, `run_ucc`）を呼び出した。 |
| **並列実行時の一時ビルドディレクトリ競合** | CWE-377 / CWE-362 | テストハーネスの一時作業ディレクトリを PID スコープ `build/test_sysv_abi_fuzz_$$` へ隔離し、`trap cleanup EXIT` で確実に回収した。 |
| **ABI 構造体レイアウト／スタック渡し不整合によるメモリ破壊** | CWE-125 / CWE-787 | 48 ケースすべての `sizeof` / `_Alignof` / `__builtin_offsetof` 一致検査と構造体値渡し・返却の 64-bit ハッシュ双方向一致を課し、境界超過や誤レジスタ割当・最適化によるスタック引数消失を 100% 検出・修正した。 |

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [gen_sysv_abi_tests.py](../../../ulisp/scripts/gen_sysv_abi_tests.py)（新規作成） — 決定論シード (`--seed`, `--count`) で 48 ケースのランダム SysV AMD64 構造体・共用体・ビットフィールド（`:0` 含む）・`INTEGER`/`SSE`/`MEMORY` 分類・スタックスピル・all-or-nothing 分割・`sret`・`varargs` テストおよび `sizeof`/`_Alignof`/`offsetof` オラクルを生成
- [x] [test_sysv_abi_fuzz.sh](../../../ulisp/tests/test_sysv_abi_fuzz.sh)（新規作成） — GCC / Clang（PIE ＆ `-no-pie`）× `ulisp-cc`（`-O2` / `-O0`）の全 6 マトリクス双方向クロスリンク検証ハーネス
- [x] [Makefile](../../../ulisp/Makefile) — `test_sysv_abi_fuzz`・`test_sh_sysv_abi_fuzz` ターゲット追加および `test_c99_e2e_shells` 統合
- [x] [133c_lir_regalloc.scm](../../../ulisp/lir/133c_lir_regalloc.scm), [133b_lir_liveness_forward.scm](../../../ulisp/lir/133b_lir_liveness_forward.scm), [132b_c99_mem2reg.scm](../../../ulisp/lir/132b_c99_mem2reg.scm) — C99 `(%return)` 時の 2 レジスタ構造体戻り値（`%arg2`/`%rdx`, `%f0`/`%xmm0`, `%f1`/`%xmm1`）生存マスク伝播漏れを修正
- [x] [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm), [133d_lir_c99_opt.scm](../../../ulisp/lir/133d_lir_c99_opt.scm) — `uses-ret-rdx?` の `%mov`/ALU/`%zext` 対応、`%lir-strip-unused-callee-saves` によるスタック引数経由コピー誤削除の防止、`lir-compact-stack-slots` / `lir-color-stack-slots` の `arg-ivs = 'all` 時安全バイパス、および `lir-dedup-immutable-slot-copies` の `arg-ivs` 非削除保護を修正
- [x] [test_parallel_move_resolver.scm](../../../ulisp/tests/test_parallel_move_resolver.scm), [to_lir.scm](../../../ulisp/jit/bridge/to_lir.scm) — `#1017` 抽象 LIR レジスタ表記移行に伴うテスト `2.1b`/`2.4b` の `lir-pmov-canon-exact-reg` 正規化および `lir-opnd->intel-asm` の抽象レジスタ解決を整合修正（`test_parallel_move_resolver` 40/40 PASS、`test_jit_buffer` 27/27 PASS）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1050-sysv-abi-random-cross-link-test-generator`

1. **決定論的ランダム ABI テスト生成器構築 ([gen_sysv_abi_tests.py](../../../ulisp/scripts/gen_sysv_abi_tests.py))**
   - 48 ケースの多様な SysV aggregate・GPR/SSE スピル・`all_or_nothing`・`memory_gt16`/`sret`・`varargs_mix`・`bitfield` (`:0` 含む) を生成し、`abi_shared.h` / `abi_ulisp.c` / `abi_host.c` を出力。
2. **双方向クロスリンク検証ハーネス実装 ([test_sysv_abi_fuzz.sh](../../../ulisp/tests/test_sysv_abi_fuzz.sh))**
   - Host GCC / Clang（PIE ＆ `-no-pie`）× `ulisp-cc`（`-O2` / `-O0`）の 6 組合せをビルド・リンク・実行。
3. **検出された ABI / LIR 最適化不整合の修正**
   - 2 レジスタ戻り値 `%rdx`/`%xmm0`/`%xmm1` の `(%return)` 生存解析・DCE 保護を修正。
   - スタック渡し構造体引数（Case 35 `memory_gt16` 等）で `%lir-strip-unused-callee-saves`・`lir-dedup-immutable-slot-copies`・`lir-compact-stack-slots` / `lir-color-stack-slots` が呼出スタック引数スロットを誤除去しないよう修正。
   - 全体テスト回帰修正として `test_parallel_move_resolver.scm` および `jit/bridge/to_lir.scm` の `#1017` 整合修正を実施。
4. **Makefile 統合 ＆ 全体テスト (`make -C ulisp test`)**
   - `make -C ulisp test` で Phase 1〜Phase 7・セルフホスティング Stage 0–3 固定点検証を含めエラー 0 件を確認。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `gen_sysv_abi_tests.py` がネスト構造体・共用体・ビットフィールド・`INTEGER`/`SSE`/`MEMORY` 混合・7+ 引数・`sret`・可変長引数を決定論的に生成すること
- [x] `test_sysv_abi_fuzz.sh` が `gcc` および `clang` の双方と `ulisp-cc` の双方向クロスリンク（計 48 ケース×6 マトリクス・両方向）をエラー 0 件で PASS すること
- [x] `make -C ulisp test` および `verify_zero_gauche` / `test_sysv_abi_fuzz` / `test_sysv_abi_calls` / `lint_sexpr` / `check_scheme_no_diff` がすべてエラー 0 件で PASS すること

---

## 7. 検証結果 / Verification Results

1. **全体テスト (`make -C ulisp test`)**: 終了コード 0（所要 26m55s、`=== All Phase 1 through Phase 7 tests & Self-Hosting Bootstrap passed successfully! ===`）
   - `test_sh_sysv_abi_fuzz`: `SysV AMD64 ABI Random Cross-Link Matrix (#1050): 6 / 6 PASS`（GCC PIE/-no-pie ＆ Clang PIE/-no-pie × `ulisp-cc` `-O2`/`-O0` 各 `SYSV_ABI_FUZZ_PASS:48`）
   - `test_parallel_move_resolver`: `40 passed (Total: 40)`
   - `test_jit_buffer`: `27 passed (Total: 27)`
   - `test_ir_serialization`: `70/70 passed`
   - Self-Hosting Bootstrap Stage 0a/0b/0c ＆ Stage 1–3 Modular Fixed Point（全 `.s`/`.o`/`ulisp_stdlib.o`/ELF SHA-256 ビット完全一致 PASS）
2. **ターゲット回帰ゲート (`make -C ulisp verify_zero_gauche test_sysv_abi_calls test_c99_struct_union_layout test_c99_stdarg test_sse2_xmm_abi lint_sexpr check_scheme_no_diff`)**: 終了コード 0
   - `verify_zero_gauche`: `[PASS] Zero Gauche dependency check passed.`
   - `test_sysv_abi_calls`: `70 passed (Total: 70)`
   - `test_sse2_xmm_abi`: `48 / 48` + `9 / 9 PASS`
   - `lint_sexpr`: `385 file(s)` 括弧バランス PASS
   - `check_scheme_no_diff`: `0 diff lines across 2 Scheme suites`
