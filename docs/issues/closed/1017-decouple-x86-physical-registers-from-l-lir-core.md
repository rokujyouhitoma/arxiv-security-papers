---
ID: 1017
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] L_lir_core からの x86-64 物理レジスタ名分離とターゲット中立 IR の確立 (ID: 1017)

## 1. 概要 / Summary

[lir_lang.scm](../../../ulisp/lir/lir_lang.scm) において、`L_lir_core` の `Register` 非終端記号に `%rax`〜`%r15`, `%al`, `%xmm0`〜`%xmm15` といった x86-64 物理レジスタ名が直接含まれており、完全なターゲット非依存 IR ではなく x86-64 寄りの表現になっていた（従来、[150_backend_aarch64.scm](../../../ulisp/backend/150_backend_aarch64.scm) 側が `%rax` 等を `x0` 等へ変換して吸収していた）。さらに、`ulisp/lir/` 配下・C99 フロントエンド・コンパイラ共通層全体で数千箇所に及ぶ x86 物理レジスタ直接参照が存在していた。

本 Issue では、`L_lir_core` / `L_mir_ssa` からの x86-64 物理レジスタ直書き依存を 4 段階で安全に分離し、ターゲット中立の抽象ロールレジスタ（`%ret`, `%arg0`..`%arg5`, `%tmp0`..`%tmp3`, `%hp`, `%hlim`, `%env`, `%fp`, `%sp`, `%ret8`, `%f0`..`%f15`, `(%reg x)`, `(%freg x)`）のみを許容する表現（`L_lir_core` / `L_mir_ssa`）と、Pass 140 入口（`lir-lower-abstract-regs-to-x86`）以降の x86-64 物理レジスタ表現（`L_lir_mach`）の境界を確立した。

---

## 2. トレーサビリティ / Traceability

- 関連設計書: [DSN-33-13](../../designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
- 関連仕様書: [spec_lir.md](../../../ulisp/docs/spec_lir.md), [spec_backend.md](../../../ulisp/docs/spec_backend.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [lir_lang.scm](../../../ulisp/lir/lir_lang.scm) / [lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm) / [lir_semantics.scm](../../../ulisp/lir/lir_semantics.scm) / [lir_parallel_move.scm](../../../ulisp/lir/lir_parallel_move.scm)
- [x] [123_lir_closures.scm](../../../ulisp/lir/123_lir_closures.scm) / [124_lir_call_abi.scm](../../../ulisp/lir/124_lir_call_abi.scm) / [125_lir_continuation.scm](../../../ulisp/lir/125_lir_continuation.scm) / [126_lir_control.scm](../../../ulisp/lir/126_lir_control.scm) / [127_lir_runtime.scm](../../../ulisp/lir/127_lir_runtime.scm) / [128_lir_branch_fusion.scm](../../../ulisp/lir/128_lir_branch_fusion.scm)
- [x] [129_lir_primitives.scm](../../../ulisp/lir/129_lir_primitives.scm) / [130_lir.scm](../../../ulisp/lir/130_lir.scm)
- [x] [131_lower_managed_dialect.scm](../../../ulisp/lir/131_lower_managed_dialect.scm) / [132_lir_braun_ssa.scm](../../../ulisp/lir/132_lir_braun_ssa.scm) / [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm) / [133a_lir_window_dse.scm](../../../ulisp/lir/133a_lir_window_dse.scm) / [133b_lir_liveness_forward.scm](../../../ulisp/lir/133b_lir_liveness_forward.scm) / [133c_lir_regalloc.scm](../../../ulisp/lir/133c_lir_regalloc.scm) / [133d_lir_c99_opt.scm](../../../ulisp/lir/133d_lir_c99_opt.scm)
- [x] [140_backend_x86_64.scm](../../../ulisp/backend/140_backend_x86_64.scm) / [140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm) / [150_backend_aarch64.scm](../../../ulisp/backend/150_backend_aarch64.scm) / [160_backend_c.scm](../../../ulisp/backend/160_backend_c.scm)
- [x] [lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm) / [spec_lir.md](../../../ulisp/docs/spec_lir.md) / [spec_backend.md](../../../ulisp/docs/spec_backend.md)
- [x] C99 フロントエンド・ドライバ・JIT・コンパイラ共通層（`ulisp/frontend_c/*`, `ulisp/driver/c_driver.scm`, `ulisp/lib/c_runtime_builtins.scm`, `ulisp/jit/bridge/to_lir.scm`, `ulisp/compiler/{calling_convention,dataflow,driver,nanopass_meta,proof_verifier,sast,value_repr}.scm`）および各種テストスイート

---

## 4. 安全性リスクと段階的移行方針 / Safety Risks & Implementation Plan

Target Branch: `feat/1017-decouple-x86-physical-registers-from-l-lir-core`

### 4.1 安全性・正当性リスクと緩和策
- **ABI 破壊・GC ルート（`%hp`/`%r12`・`%env`/`%r13` 等）誤マッピング（CWE-787）**: 1対1の全単射対応（`%ret<->%rax`, `%arg0..%arg5<->%rdi,%rsi,%rdx,%rcx,%r8,%r9`, `%tmp0..%tmp3<->%r10,%r11,%rbx,%r15`, `%hp<->%r12`, `%env<->%r13`, `%hlim<->%r14`, `%fp<->%rbp`, `%sp<->%rsp`, `%ret8<->%al`, `%f0..%f15<->%xmm0..%xmm15`）を維持。
- **緩和策**: Phase 1〜3 では互換ウィンドウのもと段階的に移行して `check_scheme_no_diff` / 3 段階セルフホストを検証し、Phase 4 にて `L_lir_core` / `L_mir_ssa` から x86-64 物理レジスタ定義を削除・`lir-verify-no-x86-physical-regs` による静的拒否を有効化した。

### 4.2 実装成果 / Implementation Summary
1. **Phase 1**: [lir_lang.scm](../../../ulisp/lir/lir_lang.scm) に `*abstract-lir-registers*`, `*abstract-lir-float-registers*`, `lir-abstract-register?`, `lir-x86-physical-register?`, `lir-abstract-reg->x86`, `lir-lower-abstract-regs-to-x86` を定義し、[module_header.scm](../../../ulisp/compiler/module_header.scm) / [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm) にエクスポート。`lir_verifier.scm` / `lir_semantics.scm` / `lir_interpreter.scm` / `nanopass_meta.scm` を抽象・物理両表現へ対応させた。
2. **Phase 2**: [140_backend_x86_64.scm](../../../ulisp/backend/140_backend_x86_64.scm) 入口に `lir-lower-abstract-regs-to-x86` を組み込み、[140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm) のレジスタ写像を統合。[150_backend_aarch64.scm](../../../ulisp/backend/150_backend_aarch64.scm) と [160_backend_c.scm](../../../ulisp/backend/160_backend_c.scm) から x86-64 物理レジスタ変換テーブル／変数名（`reg_rax` 等）を完全撤廃し、抽象ロールレジスタからの直接写像へ一本化した。
3. **Phase 3**: `ulisp/lir/`（2,075+ 置換 + `lir_parallel_move.scm` 拡張）、`ulisp/frontend_c/`、`ulisp/driver/c_driver.scm`、`ulisp/lib/c_runtime_builtins.scm`、`ulisp/jit/bridge/to_lir.scm`、`ulisp/compiler/` の抽象ロールレジスタ移行を完了。
4. **Phase 4**: [lir_lang.scm](../../../ulisp/lir/lir_lang.scm) の `L_lir_core`（および継承先 `L_mir_ssa`）から `%rax`〜`%r15`, `%al`, `%xmm0`〜`%xmm15` および `(%shl/%shr/%sar ... %rcx)` を削除して `L_lir_mach` に隔離し、[lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm) の `validate-core-lir` / `validate-mir-ssa` へ `lir-verify-no-x86-physical-regs` 強制拒否を組み込んだ。また、[spec_lir.md](../../../ulisp/docs/spec_lir.md) / [spec_backend.md](../../../ulisp/docs/spec_backend.md) および単体テスト（`test_lir_dialect_separation.scm` Group 7 / `test_lir_verifier.scm` Group 9 等）を更新した。

---

## 5. 完了条件 / Success Criteria (DoD)
- [x] [lir_lang.scm](../../../ulisp/lir/lir_lang.scm) の `L_lir_core` 定義から x86-64 物理レジスタ名（`%rax`〜`%r15`, `%al`, `%xmm0`〜`%xmm15`）が完全に除去され、[lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm) が `L_lir_core` 内の物理レジスタ混入を拒否すること（0件残存確認＋Group 7 / Group 9 負例テスト PASS）。
- [x] [150_backend_aarch64.scm](../../../ulisp/backend/150_backend_aarch64.scm) および [160_backend_c.scm](../../../ulisp/backend/160_backend_c.scm) に x86-64 レジスタ名変換テーブル／分岐が残存しないこと（0件検出確認）。
- [x] `make -C ulisp test_lir_verifier`、`make -C ulisp test_lir_semantics`、`make -C ulisp test_lir_dialect_separation`、`make -C ulisp check_scheme_no_diff`、`make -C ulisp test_fast`（1034/1034 Nanopass テスト＋C99 E2E 14/14＋PCH/O2＋Runtime 27/27）、`make -C ulisp lint_sexpr verify_zero_gauche` が 100% PASS。
- [x] 3 段階セルフホスティング `./ulisp/bootstrap.sh`（Stage 0a Self-SAST 0件 + Stage 0b Proof + Stage 0c Self-DAST 48/48 + `Stage 2 == Stage 3` SHA-256 `9b69f356...` 完全一致）を通過し、[spec_lir.md](../../../ulisp/docs/spec_lir.md) / [spec_backend.md](../../../ulisp/docs/spec_backend.md) を最新仕様へ同期済み。
