---
ID: 1019
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] 132_lir_braun_ssa.scm（4,163 行）の SSA 構築・C99 mem2reg・MIR 最適化・降格への責務別分割 (ID: 1019)

## 1. 概要 / Summary

[132_lir_braun_ssa.scm](../../../ulisp/lir/132_lir_braun_ssa.scm)（旧 4,163 行）に、Representation Type Lattice、Braun et al. (2013) SSA 構築、Dominator Tree 構築、C99 `mem2reg` スカラ昇格、自然ループ解析、MIR SSA 最適化群（LICM / SCCP / GVN / ADCE / 投機的ループ不変移動）、および `L_mir_ssa` → `L_lir_mach` 降格がすべて 1 ファイルに同居していた。

本 Issue では、各最適化・解析が相互に絡み合うのを防ぎ、並列コンパイル・単体テスト・保守を容易にするため、機能責務ごとに 4 ファイルへ分割・整理した。

---

## 2. トレーサビリティ / Traceability

- 関連設計書: [DSN-33-13](../../designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
- 関連仕様書: [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md)
- 関連 Issue: [1000-split-133-lir-peephole-for-parallel-bootstrap-speedup.md](1000-split-133-lir-peephole-for-parallel-bootstrap-speedup.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [132_lir_braun_ssa.scm](../../../ulisp/lir/132_lir_braun_ssa.scm)（574 行：`L_mir_ssa <-> L_lir_mach` 変換・線形スキャン割付・降格本体）
- [x] [132a_braun_ssa_core.scm](../../../ulisp/lir/132a_braun_ssa_core.scm)（686 行・新規：型格子・Braun SSA CFG 構築・Dominator Tree/Frontier・CFG 検証）
- [x] [132b_c99_mem2reg.scm](../../../ulisp/lir/132b_c99_mem2reg.scm)（1,006 行・新規：C99 `mem2reg` スカラ昇格 & `returns-twice` 安全性検査）
- [x] [132c_mir_ssa_opts.scm](../../../ulisp/lir/132c_mir_ssa_opts.scm)（1,910 行・新規：MIR SSA 最適化群 LICM / SCCP / GVN / ADCE / Loop Unswitching・BCE）
- [x] [Makefile](../../../ulisp/Makefile) / [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md) / [README.md](../../../ulisp/docs/README.md) / [dev_cheatsheet.md](../../../ulisp/docs/dev_cheatsheet.md)
- ※ [lir_parallel_move.scm](../../../ulisp/lir/lir_parallel_move.scm) / [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm) / [module_header.scm](../../../ulisp/compiler/module_header.scm) / [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm) は 4 ファイルすべてが単一 `lir_ssa_passes` ユニット内で結合され公開シンボルも不変のため変更不要であることを確認。

---

## 4. 実装方針 / Implementation Plan

Target Branch: `refactor/1019-modularize-132-lir-braun-ssa`

### 4.1 安全性・正当性リスクと緩和策
- **`setjmp`/`returns-twice` 安全判定や SSA Dominance 不変条件の破綻（CWE-758）**: 分割時の定義順序ミスは C99 `mem2reg` 誤昇格や未解決シンボルを招く。
- **緩和策**: 分割順を `132a -> 132b -> 132c -> 132` に固定（前方参照 0 件を静的検証）し、同一 `lir_ssa_passes` ユニット内に維持することで定義・最適化挙動を 100% 不変に保った。

### 4.2 4 分割モジュール設計と手順
1. **`ulisp/lir/132a_braun_ssa_core.scm` の抽出（686 行）**
   - Representation Type Lattice（`braun-rep-*`, `braun-infer-block-params-rep!`）、Braun CFG/SSA 構築（`make-braun-cfg`, `braun-new-block!`, `braun-write-variable!`, `braun-read-variable`, `braun-try-remove-trivial!`, `braun-cfg-path-split!`, `braun-cfg->lir`）、Cooper et al. Dominator Tree / Dominance Frontiers（`braun-compute-dominators`, `braun-compute-dominance-frontiers`）、および `braun-verify-cfg` を配置。
2. **`ulisp/lir/132b_c99_mem2reg.scm` の抽出（1,006 行）**
   - `braun-inst-returns-twice?`, `braun-cfg-has-returns-twice?`, `braun-promote-alloca-to-ssa`, および `%c99-m2r-*` / `c99-lir-mem2reg-function-body` / `c99-lir-mem2reg-optimize` 関連関数群を配置。
3. **`ulisp/lir/132c_mir_ssa_opts.scm` の抽出（1,910 行）**
   - `%mir-block-list?` / `%mir-transform-fn-blocks`、Def/Use 解析・書換ヘルパ、自然ループ・Preheader 生成・LICM（`mir-ssa-licm-optimize`）、SCCP（`mir-ssa-sccp-optimize`）、GVN（`mir-ssa-gvn-optimize`）、ADCE（`mir-ssa-adce-optimize`）、および Loop Unswitching / BCE（`mir-ssa-loop-unswitch-bce-optimize`）を配置。
4. **`ulisp/lir/132_lir_braun_ssa.scm` の整理（574 行）**
   - `%mir-body-has-managed-opcodes?`, `lir-to-mir-ssa`, `braun-ssa-transform-program`, `lower-mir-ssa-to-mach-lir` 等の `L_mir_ssa <-> L_lir_mach` 境界変換のみを残置。
5. **`Makefile` / ドキュメント統合**
   - [Makefile](../../../ulisp/Makefile) の `LIR_SSA_PASSES` 配列および 4 箇所の `lint_sexpr.py` 引数リスト（`test_c99_funcptr_and_switch_cfg`, `test_c99_setjmp_longjmp`, `test_c99_pch_opt`, `test_parallel_move_resolver`）へ `132a`/`132b`/`132c` を追加。
   - [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md)・[README.md](../../../ulisp/docs/README.md)・[dev_cheatsheet.md](../../../ulisp/docs/dev_cheatsheet.md) のパス構成を更新。

---

## 5. 完了条件 / Success Criteria (DoD) & 検証結果

- [x] [132_lir_braun_ssa.scm](../../../ulisp/lir/132_lir_braun_ssa.scm) が `132a`（686 行） / `132b`（1,006 行） / `132c`（1,910 行） / `132`（574 行）の 4 ファイルへ責務別に分離され、`lint_sexpr`（330 files all balanced）および `verify_zero_gauche` が 100% PASS。
- [x] `make -C ulisp check_scheme_no_diff`（0 diff lines across 2 Scheme suites, baseline=`129113784`）、`make -C ulisp test_lir_dialect_separation`（ALL TESTS PASSED）、`make -C ulisp test_c99_pch_opt`（28/28 ＆ 18/18 E2E PASS）、`make -C ulisp test_fast`（Tier 1〜3 および `Pass 132 (Braun SSA Engine): 15 passed` 含む全スイート PASS）が 100% PASS。
- [x] `./ulisp/bootstrap.sh`（Stage 0a Self-SAST: 0 violation(s)、Stage 0b Proof: 5/5 proved, 4 theorem erased、Stage 0c Self-DAST: 48/48 PASS、`stage2-modular == stage3-modular` ELF ビット一致 SHA-256: `98cebab3ad60b73f20de57ce1ee4184aed9cafca952924670d59828f7d5d5065`）が 100% PASS。
- [x] [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md) 等が最新の 4 ファイル構成と一致（絶対パス・リンク切れ 0 件）。
