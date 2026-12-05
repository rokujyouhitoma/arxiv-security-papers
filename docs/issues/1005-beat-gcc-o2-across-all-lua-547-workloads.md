---
ID: 1005
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] Lua 5.4.7 全 7 ワークロードにおける GCC 13.3 `-O2` 全面撃破 (`< 1.000x`) (ID: 1005)

## 1. 概要 / Summary

[Issue #992 (Closed 安定版)](closed/992-beat-gcc-execution-speed-on-lua-547-workloads.md) により、Lua 5.4.7 の実行速度は `all.lua` が `1.70x → 1.016x`、7 種ワークロード中 2 種（`string_pattern_pack` `0.948x`, `table_hash_array` `0.993x`）で既に GCC 13.3 `-O2` を撃破し、全テスト・3-Stage ブートストラップを完全通過する安定マイルストーンに到達した。

本 Issue では、#992 の Phase 79 安定版ベースライン（[BASELINE.md](../../ulisp/benchmarks/BASELINE.md) §16）からさらに一歩踏み込み、残る 5 ワークロードを含む **全 7 種 Lua 5.4.7 ワークロードすべてで GCC 13.3 `-O2` 撃破（比率 `< 1.000x`）** を達成する。

### Phase 79 ベースライン（1-Warmup + 7-Run 逐次中央値）と目標ギャップ

| ワークロード | `lua_gcc` (s) | `lua_ulisp` (#992, s) | 現在比率 | 差分 (対 GCC) | #1005 目標 |
| :--- | ---: | ---: | :---: | ---: | :---: |
| **`string_pattern_pack`** | 0.088294 | 0.083733 | **0.948x** | -4.56 ms | 維持 (`< 1.000x`) |
| **`table_hash_array`** | 0.069952 | 0.069480 | **0.993x** | -0.47 ms | 維持 (`< 1.000x`) |
| **Official `all.lua` (`_U=true`)** | 0.444857 | 0.451981 | **1.016x** | +7.12 ms | **`< 1.000x`** (-7.2 ms+) |
| **`vm_arith_loop`** | 0.065472 | 0.067481 | **1.031x** | +2.01 ms | **`< 1.000x`** (-2.1 ms+) |
| **Heavy `big.lua` (`_soft=false`)** | 0.092353 | 0.097113 | **1.052x** | +4.76 ms | **`< 1.000x`** (-4.8 ms+) |
| **`fib_recursion`** | 0.067843 | 0.073637 | **1.085x** | +5.79 ms | **`< 1.000x`** (-5.8 ms+) |
| **`coroutine_gc_churn`** | 0.021356 | 0.024623 | **1.153x** | +3.27 ms | **`< 1.000x`** (-3.3 ms+) |

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [Issue #992 (Closed 安定版マイルストーン)](closed/992-beat-gcc-execution-speed-on-lua-547-workloads.md)
  - [BASELINE.md](../../ulisp/benchmarks/BASELINE.md) §16
  - [ref_benchmarks.md](../../ulisp/docs/ref_benchmarks.md)
  - [Issue #999](closed/999-implement-in-memory-compiler-pipeline-and-batch-test-runner.md) / [Issue #1002](1002-add-scheme-mode-zero-diff-fast-gate.md)（高速検証基盤）

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [c99_lower_mir.scm](../../ulisp/frontend_c/c99_lower_mir.scm) / [sema.scm](../../ulisp/frontend_c/sema.scm)
- [ ] [132_lir_braun_ssa.scm](../../ulisp/lir/132_lir_braun_ssa.scm) / [133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm)
- [ ] [140a_x86_isel.scm](../../ulisp/backend/140a_x86_isel.scm) / [140c_x86_layout.scm](../../ulisp/backend/140c_x86_layout.scm) / [143_backend_x86_peephole.scm](../../ulisp/backend/143_backend_x86_peephole.scm)
- [ ] [c99_fast_rt.scm](../../ulisp/runtime/c99_fast_rt.scm)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1005-beat-gcc-o2-across-all-lua-547-workloads`

1. **`vm_arith_loop` (`1.031x` -> `< 1.000x`) & `all.lua` (`1.016x` -> `< 1.000x`)**:
   - `luaV_execute` 内のレジスタ不足による残り `%rsp` スピル削減、Switch ジャンプテーブル境界・分岐整列、ループ内不変ロード昇格（LICM）強化。
2. **`fib_recursion` (`1.085x` -> `< 1.000x`)**:
   - 再帰／高頻度呼び出し境界（`luaD_precall` / `luaD_poscall` / `luaV_execute`）のプロローグ／エピローグ・フレーム退避最小化、条件分岐フォールスルー整列、テール遷移最適化。
3. **`coroutine_gc_churn` (`1.153x` -> `< 1.000x`) & `big.lua` (`1.052x` -> `< 1.000x`)**:
   - 純 Scheme 高速アロケータ [c99_fast_rt.scm](../../ulisp/runtime/c99_fast_rt.scm) のサイズクラス別ホットパスさらなる命令削減（`malloc` / `realloc` / `free` の 0-push 維持＋分岐圧縮）および `lgc.c` / `ldo.c` 系 `static` 補助関数の安全なインライン展開・ループ最適化。
4. **不変原則（厳守）**:
   - 関数名ハードコードゼロ（`lir/`・`backend/`・`frontend_c/` で一切禁止）
   - `ulisp/runtime/` 内 `.c` ファイル 0 件（純 Scheme 実装維持）
   - 全 C99/LIR/Backend 最適化を `'c-tu` / `c99?` へ厳密ゲーティングし Scheme モード無影響を保証

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] 1-Warmup + 7-Run 逐次中央値計測において、`string_pattern_pack`, `table_hash_array`, `all.lua`, `vm_arith_loop`, `big.lua`, `fib_recursion`, `coroutine_gc_churn` の **全 7 種目すべてで `< 1.000x`（GCC 13.3 `-O2` 撃破）** および 100% パリティ／チェックサム一致を達成すること。
- [ ] `make -C ulisp test`（`test_c99_e2e` / `test_c99_pch_opt` / `test_aot` 3-Stage ブートストラップを含む）、`make py_compile`、`REBUILD_MUSL=1 test_compile_musl.sh`、`REBUILD_LUA=1 test_compile_lua.sh`、`test_lua_selfhost_e2e.sh`（171/171 checkpoints）が 100% PASS すること。
- [ ] `ulisp/docs/ref_benchmarks.md` ＆ `ulisp/benchmarks/BASELINE.md` を最新計測値で更新し、絶対パスリンク 0 件を確認すること。
