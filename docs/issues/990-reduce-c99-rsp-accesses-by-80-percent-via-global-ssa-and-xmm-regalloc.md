---
ID: 990
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] C99 複雑 CFG の %rsp アクセス 80% 削減（大域 SSA レジスタ割り付け・XMM f64 昇格・型付き Forwarding 拡張） (ID: 990)

## 1. 概要 / Summary
Step 3（Issues `#983`/`#973`/`#976`）およびハードニング（Issues `#988`/`#989`）完了後の Lua 5.4.7 33 TU における `%rsp` 参照命令数は **`11,406` 命令**（`(%rsp` メモリ参照 `9,471` 件 / `mov` ストア `4,286` 件；`#988` 前は `11,559` 命令）であり、基線（`21,222` 命令）からの削減率は **`-46.3%`** にとどまっている。目標である **80% 削減（`<= 4,244` 命令）** とのギャップを埋めるため、大域 SSA レジスタ割り付け・XMM `f64`/`f32` レジスタ昇格・型付き Load-Store Forwarding のさらなる高度化を行う。

現状の上位残存 TU（`objdump -d` `%rsp` 総参照数 / `(%rsp` メモリ参照数）は `lvm.o` (`1,196` / `1,136`)、`lparser.o` (`1,058` / `888`)、`lcode.o` (`1,053` / `874`)、`lstrlib.o` (`1,043` / `907`)、`lapi.o` (`714` / `571`)、`lauxlib.o` (`651` / `518`) である。

---

## 2. トレーサビリティ / Traceability
- 関連資料:
  - [983-extend-c99-ssa-mem2reg-and-register-allocation-for-complex-cfgs.md](closed/983-extend-c99-ssa-mem2reg-and-register-allocation-for-complex-cfgs.md)
  - [BASELINE.md](../../ulisp/benchmarks/BASELINE.md)
  - [ref_benchmarks.md](../../ulisp/docs/ref_benchmarks.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [ ] [132_lir_braun_ssa.scm](../../ulisp/lir/132_lir_braun_ssa.scm)
- [ ] [133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm)
- [ ] [c99_lower_mir.scm](../../ulisp/frontend_c/c99_lower_mir.scm)
- [ ] [c99_lower_abi.scm](../../ulisp/frontend_c/c99_lower_abi.scm)
- [ ] [pass_manager.scm](../../ulisp/compiler/pass_manager.scm)

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc`

1. （`polish-issue` 時に詳細設計を記入）

---

## 5. 完了条件 / Success Criteria (DoD)
- [ ] Lua 5.4.7 33 TU `.o` の総 `%rsp` 相対命令数を `21,222` から **80% 削減（`<= 4,244` 命令）** 達成すること。
- [ ] 3-Stage ブートストラップ一致、`make -C ulisp test`、`test_lua_selfhost_e2e.sh` が全件 PASS すること。
- [ ] 計測結果を [BASELINE.md](../../ulisp/benchmarks/BASELINE.md) および [ref_benchmarks.md](../../ulisp/docs/ref_benchmarks.md) に反映すること。
