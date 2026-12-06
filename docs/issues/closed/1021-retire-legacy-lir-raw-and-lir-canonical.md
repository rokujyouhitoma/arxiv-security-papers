---
ID: 1021
種別: Feature
優先度: Low
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] 旧スキーマ IR（L_lir_raw / L_lir_canonical）の段階的廃止と L_lir_core / L_lir_mach への統一 (ID: 1021)

## 1. 概要 / Summary

[lir_lang.scm](../../../ulisp/lir/lir_lang.scm) にレガシー互換スキーマとして残存していた `L_lir_raw` および `L_lir_canonical`、[128_lir_branch_fusion.scm](../../../ulisp/lir/128_lir_branch_fusion.scm)（`%lir-fuse-branches-window`）や [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm)（`lir-peephole-window-pass-1..4`）の内部 `define-pass`、ならびに [lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm)（`validate-lir` のレベル 3 スキーマ検証）・[pass_manager.scm](../../../ulisp/compiler/pass_manager.scm)・11 本のテストスイートをすべて現役 4 層方言（`L_lir_managed` / `L_lir_core` / `L_mir_ssa` / `L_lir_mach`）へ移行・統一し、`L_lir_raw` / `L_lir_canonical` 定義とシンボル参照を完全に撤去した。

---

## 2. トレーサビリティ / Traceability

- 関連設計書: [DSN-33-13](../../designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
- 関連仕様書: [spec_lir.md](../../../ulisp/docs/spec_lir.md), [spec_nanopass.md](../../../ulisp/docs/spec_nanopass.md), [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [lir_lang.scm](../../../ulisp/lir/lir_lang.scm) / [lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm) / [lir_semantics.scm](../../../ulisp/lir/lir_semantics.scm)
- [x] [128_lir_branch_fusion.scm](../../../ulisp/lir/128_lir_branch_fusion.scm) / [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm) / [140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm)（`lower-lir-reg` / `lower-lir-reg8` の抽象ロールレジスタ対応補強）
- [x] [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm) / [module_header.scm](../../../ulisp/compiler/module_header.scm) / [helpers.scm](../../../ulisp/compiler/helpers.scm) / [sbi.scm](../../../ulisp/compiler/sbi.scm)
- [x] テスト 11 ファイル（[test_lir_verifier.scm](../../../ulisp/tests/test_lir_verifier.scm), [test_nanopass_framework.scm](../../../ulisp/tests/test_nanopass_framework.scm), [test_pass_manager.scm](../../../ulisp/tests/test_pass_manager.scm), [test_inline_asm.scm](../../../ulisp/tests/test_inline_asm.scm), [test_ir_serialization.scm](../../../ulisp/tests/test_ir_serialization.scm), [test_c99_int_lowering.scm](../../../ulisp/tests/test_c99_int_lowering.scm), [test_c99_setjmp_longjmp.scm](../../../ulisp/tests/test_c99_setjmp_longjmp.scm), [test_hot_cold_block_splitting.scm](../../../ulisp/tests/test_hot_cold_block_splitting.scm), [test_lir_overflow_and_unsigned.scm](../../../ulisp/tests/test_lir_overflow_and_unsigned.scm), [test_128_lir_branch_fusion.scm](../../../ulisp/tests/passes/test_128_lir_branch_fusion.scm), [test_133_lir_peephole.scm](../../../ulisp/tests/passes/test_133_lir_peephole.scm)）
- [x] [spec_lir.md](../../../ulisp/docs/spec_lir.md) / [spec_nanopass.md](../../../ulisp/docs/spec_nanopass.md) / [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `refactor/1021-retire-legacy-lir-raw-and-lir-canonical`

### 4.1 安全性・正当性リスクと緩和策
- **x86 物理レジスタ混入 LIR テストとの衝突・`%nop` 検証**: `L_lir_core` は x86 物理レジスタを拒否し、`L_lir_mach` は `(%reg x)` を拒否する。
- **緩和策**: Phase 1 で内部 `define-pass` を `L_lir_core` へ移行し、`validate-lir` のレベル 3 スキーマ検証を `(or (nanopass-ast-valid? 'L_lir_core prog) (nanopass-ast-valid? 'L_lir_mach prog) (nanopass-ast-valid? 'L_lir_managed prog))` へ整理した上で全テスト・`bootstrap.sh` を通過させ、`L_lir_raw` / `L_lir_canonical` 定義を撤去した。また `test_lir_overflow_and_unsigned` 検証で発覚した #1017 由来の `140a_x86_isel.scm`（`lower-lir-reg` / `lower-lir-reg8` の抽象ロールレジスタ未定義フォールバック）および C バックエンド期待値文字列（`reg_tmp2`/`reg_arg3`）・1-operand `%udiv` defs（`(%ret %arg2 %rax %rdx)`）の不整合も併せて解消した。

### 4.2 3 段階廃止ステップ
1. **Phase 1: 内部 `define-pass`・`lir_verifier`・`pass_manager` の移行**
   - [128_lir_branch_fusion.scm](../../../ulisp/lir/128_lir_branch_fusion.scm)（`%lir-fuse-branches-window`）および [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm)（`lir-peephole-window-pass-1..4`）を `: L_lir_core (ir) -> L_lir_core ()` へ移行。
   - [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm) `lir-tv-eligible-lang?` から `L_lir_canonical` を削除。
   - [lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm) `validate-lir` のレベル 3 スキーマ検査を `L_lir_core` / `L_lir_mach` / `L_lir_managed` に移行。
2. **Phase 2: 11 テストスイートと `140a_x86_isel.scm` の整合化**
   - 11 本のテストスイートを `L_lir_core?` / `L_lir_mach?` / `L_lir_managed?` およびテストローカル `L_test_lir_with_nop` へ移行（`test_pass_manager.scm` の 14.12 も `disable-verifier!` を用いて `verify-pass-output` 検証を完結するよう整理）。
3. **Phase 3: `L_lir_raw` / `L_lir_canonical` 定義削除と仕様同期**
   - [lir_lang.scm](../../../ulisp/lir/lir_lang.scm) から `define-language L_lir_raw` / `L_lir_canonical` を削除し（397 行）、[module_header.scm](../../../ulisp/compiler/module_header.scm)・[helpers.scm](../../../ulisp/compiler/helpers.scm)・[sbi.scm](../../../ulisp/compiler/sbi.scm)・[lir_semantics.scm](../../../ulisp/lir/lir_semantics.scm) を整理。
   - `make -C ulisp docs_nanopass` で [spec_nanopass.md](../../../ulisp/docs/spec_nanopass.md) を再生成し、[spec_lir.md](../../../ulisp/docs/spec_lir.md)・[spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md) を 4 層アクティブ方言のみへ更新。

---

## 5. 完了条件 / Success Criteria (DoD) & 検証結果

- [x] `ulisp/lir/`・`ulisp/compiler/`・`ulisp/tests/`・`ulisp/backend/`・`ulisp/frontend_c/`・`ulisp/driver/` から `L_lir_raw` および `L_lir_canonical` へのコード参照が 0 件。
- [x] `make -C ulisp test_lir_verifier`（62/62 PASS）、`make -C ulisp test_lir_dialect_separation`（ALL TESTS PASSED）、`make -C ulisp test_nanopass`（48/48 PASS）、`make -C ulisp test_pass_manager`（197/197 PASS）、`make -C ulisp test_inline_asm`（38/38 PASS）、`make -C ulisp test_ir_serialization`（70/70 PASS）、`make -C ulisp test_c99_int_lowering`（72/72 PASS）、`make -C ulisp test_c99_setjmp_longjmp`（23/23 PASS）、`make -C ulisp test_hot_cold_block_splitting`（25/25 PASS）、`make -C ulisp test_lir_overflow_and_unsigned`（ALL PASSED）、`make -C ulisp check_scheme_no_diff`（0 diff lines across 2 suites, baseline=`c75c56f37`）、`make -C ulisp test_fast`（Pass 128: 16/16, Pass 133: 79/79 含む Tier 1〜3 全PASS）、`make -C ulisp lint_sexpr`（330 files balanced）・`verify_zero_gauche` が 100% PASS。
- [x] `./ulisp/bootstrap.sh`（Stage 0a Self-SAST: 0 violation(s)、Stage 0b Proof: 5/5 proved, 4 theorem erased、Stage 0c Self-DAST: 48/48 PASS、`stage2-modular == stage3-modular` ELF SHA-256: `3f6a6f368bf070942290b2d4ab7bf0b0aefbcde319004b1b94806cb01977717a`）が PASS。
- [x] [spec_lir.md](../../../ulisp/docs/spec_lir.md)・[spec_nanopass.md](../../../ulisp/docs/spec_nanopass.md)・[spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md) が 4 層アクティブ方言（`L_lir_managed` / `L_lir_core` / `L_mir_ssa` / `L_lir_mach`）のみへ統一済み（絶対パス・リンク切れ 0 件）。
