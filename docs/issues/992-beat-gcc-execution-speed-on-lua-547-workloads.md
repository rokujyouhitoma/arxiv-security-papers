---
ID: 992
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] C99 / Lua 5.4.7 実行速度での GCC -O2 撃破（ホット関数インライン化・複雑 CFG 最適化・VM ワークロード高速化） (ID: 992)

## 1. 概要 / Summary
Issues `#988`/`#989` 完了後の再計測（[BASELINE.md](../../ulisp/benchmarks/BASELINE.md) §12）において、Lua 5.4.7 実行時間は以下の通り依然として全項目で `lua_gcc`（GCC 13 `-O2`）を下回っている：
- 公式 `all.lua`: **0.910 s** vs `0.590 s`（**1.54x** GCC；5回中央値 `1.051 s` vs `0.546 s`）
- 重量 `big.lua`: **0.319 s** vs `0.133 s`（**2.40x** GCC；5回中央値 `0.3678 s` vs `0.1141 s`）
- 5 VM マイクロベンチ: `vm_arith_loop` (**1.50x**), `fib_recursion` (**1.66x**), `table_hash_array` (**1.84x**), `string_pattern_pack` (**1.88x**), `coroutine_gc_churn` (**2.50x**)（個別モジュールでは `math.lua` **2.62x**、`nextvar.lua` **2.15x** 等）

残存するスタックスピル削減に加え、C99 同一 TU 内の小型 `static` 関数インライン展開、複雑 CFG に対する SSA-GVN/LICM 適用範囲拡大、スイッチディスパッチ・ホットパス配置および `math`/`string`/`coroutine` のボトルネック解消により、C99 / Lua 実行速度で GCC `-O2` 未満（`< 1.0x`）を達成する。

---

## 2. トレーサビリティ / Traceability
- 関連資料:
  - [983-extend-c99-ssa-mem2reg-and-register-allocation-for-complex-cfgs.md](closed/983-extend-c99-ssa-mem2reg-and-register-allocation-for-complex-cfgs.md)
  - [973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md](closed/973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md)
  - [976-implement-ssa-loop-analysis-and-licm-pass.md](closed/976-implement-ssa-loop-analysis-and-licm-pass.md)
  - [BASELINE.md](../../ulisp/benchmarks/BASELINE.md)
  - [ref_benchmarks.md](../../ulisp/docs/ref_benchmarks.md)
  - [lua_547_build_phase_profile.md](../benchmarks/lua_547_build_phase_profile.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [ ] [c99_lower_mir.scm](../../ulisp/frontend_c/c99_lower_mir.scm)
- [ ] [132_lir_braun_ssa.scm](../../ulisp/lir/132_lir_braun_ssa.scm)
- [ ] [133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm)
- [ ] [140a_x86_isel.scm](../../ulisp/backend/140a_x86_isel.scm)
- [ ] [143_backend_x86_peephole.scm](../../ulisp/backend/143_backend_x86_peephole.scm)
- [ ] [pass_manager.scm](../../ulisp/compiler/pass_manager.scm)

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/992-beat-gcc-execution-speed-on-lua-547-workloads`

1. （`polish-issue` 時に詳細設計を記入）

---

## 5. 完了条件 / Success Criteria (DoD)
- [ ] `lua_ulisp` が公式 `all.lua`、`big.lua`、および 5 つの VM マイクロベンチマークで `lua_gcc`（GCC `-O2`）の実行時間を下回ること（`< 1.0x`）。
- [ ] 全テストスイート（`make -C ulisp test`、`test_compile_lua.sh`、`test_lua_selfhost_e2e.sh`）でパリティ一致・PASS すること。
- [ ] 実測値を [BASELINE.md](../../ulisp/benchmarks/BASELINE.md)、[ref_benchmarks.md](../../ulisp/docs/ref_benchmarks.md)、[lua_547_build_phase_profile.md](../benchmarks/lua_547_build_phase_profile.md) に更新すること。
