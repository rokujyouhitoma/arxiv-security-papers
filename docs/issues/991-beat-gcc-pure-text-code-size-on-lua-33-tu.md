---
ID: 991
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] Lua 5.4.7 33 TU 純粋 .text コードサイズでの GCC -O2 撃破（disp8 フレーム圧縮・命令選択小型化） (ID: 991)

## 1. 概要 / Summary
Issues `#988`/`#989` 完了後の再計測において、Lua 5.4.7 33 TU の `size -B` `.text` 合算値は **`224,729 B`**（同条件 GCC 13 `-O2 -c` の `235,900 B` 比 `-4.7%`）である一方、`readelf -SW` による**純粋 `.text` セクション合算は `213,342 B`** となり GCC（`183,482 B`）を **+16.3% 上回っている**（`.rodata` は `11,387 B` vs `6,239 B`、静的 ELF 全体 `lua_ulisp` は `384,016 B` vs `lua_gcc` `313,904 B` [`1.22x`]）。

なお、`luaV_execute` のスタックフレームは `#988/#989` 後も **`600 B`**（`sub $0x258,%rsp`、`(%rsp` 参照 `758` 命令）であることを再計測で確認済み。本 Issue では `disp8`（`-128..+127`）範囲への高頻度スロット配置、x86-64 短縮命令選択・過剰 `mov`/ジャンプテーブル削減により、純粋 `.text` 合算で GCC `-O2` 未満を達成する。

---

## 2. トレーサビリティ / Traceability
- 関連資料:
  - [982-fuse-x86-64-addressing-modes-and-eliminate-redundant-mov-chains.md](closed/982-fuse-x86-64-addressing-modes-and-eliminate-redundant-mov-chains.md)
  - [984-eliminate-redundant-movsxd-sign-extensions-and-compact-x86-codegen.md](closed/984-eliminate-redundant-movsxd-sign-extensions-and-compact-x86-codegen.md)
  - [983-extend-c99-ssa-mem2reg-and-register-allocation-for-complex-cfgs.md](closed/983-extend-c99-ssa-mem2reg-and-register-allocation-for-complex-cfgs.md)
  - [BASELINE.md](../../ulisp/benchmarks/BASELINE.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [ ] [133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm)
- [ ] [140a_x86_isel.scm](../../ulisp/backend/140a_x86_isel.scm)
- [ ] [143_backend_x86_peephole.scm](../../ulisp/backend/143_backend_x86_peephole.scm)
- [ ] [144a_x86_assembler.scm](../../ulisp/backend/144a_x86_assembler.scm)
- [ ] [test_lua_selfhost_e2e.sh](../../ulisp/tests/test_lua_selfhost_e2e.sh)

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/991-beat-gcc-pure-text-code-size-on-lua-33-tu`

1. （`polish-issue` 時に詳細設計を記入）

---

## 5. 完了条件 / Success Criteria (DoD)
- [ ] `readelf -SW` による Lua 5.4.7 33 TU の純粋 `.text` セクション合算で GCC 13 `-O2 -c`（`183,482 B`）未満を達成すること。
- [ ] 修正後 `luaV_execute` 等のフレームサイズ・`.rodata`・静的 `lua_ulisp` サイズを再計測し、全テストスイートが PASS すること。
- [ ] 計測結果を [BASELINE.md](../../ulisp/benchmarks/BASELINE.md) および [ref_benchmarks.md](../../ulisp/docs/ref_benchmarks.md) に反映すること。
