---
ID: 991
種別: Feature
優先度: High
ステータス: Closed
完了日: 2026-12-02
---

# [FEAT/ENH] Lua 5.4.7 33 TU 純粋 .text コードサイズでの GCC -O2 撃破（disp8 フレーム圧縮・命令選択小型化） (ID: 991)

## 1. 概要 / Summary

[Issue #990](990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md) 完了後の再計測（[BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) §13）において、Lua 5.4.7 33 TU（`ulisp/build/lua_obj/*.o`）の `size -B` `.text` 合算値は **`201,597 B`**（同条件 GCC 13 `-O2 -c` の `235,900 B` 比 **-14.5% / -34,303 B**）まで圧縮され、`readelf -SW` による**純粋 `.text` セクション合算も `213,342 B` → `190,210 B`（-10.8% / -23,132 B）** まで縮小した一方、GCC `-O2`（`183,482 B` / 直接計測 `183,322 B`）に対してはなお **`+6,728 B`（+3.7%）** 上回っていた（静的 ELF 全体 `lua_ulisp` は **`347,152 B`** vs `lua_gcc` `313,904 B` [`1.11x`]、総機械語命令数は **`55,439`**）。

`#990` 完了後（`total decoded .text bytes: 189,192 B`）の `objdump -d` 命令別バイト内訳および上位 TU プロファイルは以下の通りであり、GCC `-O2` を下回るための残存ギャップ **`6,728 B`** は明確に局在していた：

- **命令別バイト上位 (`objdump -d`)**:
  - `mov`: **`71,548 B`**（`19,428` 命令、うち `mov reg, reg` が **`10,509` 命令**）
  - `call`: **`21,256 B`**（`4,258` 命令）
  - `movslq` (`movsxd`): **`12,395 B`**（**`3,751` 命令** — 平均 3.30 B/命令、不要な 32→64 bit 符号拡張を含む）
  - `lea`: **`10,873 B`**（`1,850` 命令）
  - `cmp`: **`7,188 B`**（`1,820` 命令、うち `cmp reg, $0` `74` 命令等）、`test`: **`3,608 B`**（`1,203` 命令）
  - `jmp`: **`6,840 B`**（`2,420` 命令）、`je`: **`4,388 B`**（`1,634` 命令）、`jne`: **`991` 命令**
  - `push` / `pop`: 各 **`4,739 B`**（`3,176` 命令）
  - `add` / `sub`: `add` **`6,510 B`**（`1,790` 命令）、`sub` **`3,452 B`**、`xor` **`3,272 B`**（`1,526` 命令）
- **最大サイズ TU (`objdump -d` デコードバイト数)**: `lvm.o` (`26,300 B`, `luaV_execute` フレーム `600 B`), `lstrlib.o` (`16,800 B`), `lparser.o` (`15,366 B`), `lcode.o` (`13,896 B`), `lgc.o` (`10,712 B`), `lapi.o` (`10,618 B`), `lauxlib.o` (`8,920 B`), `llex.o` (`7,931 B`), `ldebug.o` (`7,162 B`), `ldo.o` (`7,104 B`)

本 Issue では、`disp8`（`-128..+127`）領域への高頻度スロット優先配置、冗長 `mov reg, reg`・`movslq` 除去、`cmp 0` の `test` 化・分岐反転、メモリオペランド ALU 融合、および Pass 144a の `rel8`/`disp8` 緩和により、純粋 `.text` セクション合算で GCC 13 `-O2`（**`183,482 B`**）未満を達成する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md](990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md)
  - [982-fuse-x86-64-addressing-modes-and-eliminate-redundant-mov-chains.md](982-fuse-x86-64-addressing-modes-and-eliminate-redundant-mov-chains.md)
  - [984-eliminate-redundant-movsxd-sign-extensions-and-compact-x86-codegen.md](984-eliminate-redundant-movsxd-sign-extensions-and-compact-x86-codegen.md)
  - [983-extend-c99-ssa-mem2reg-and-register-allocation-for-complex-cfgs.md](983-extend-c99-ssa-mem2reg-and-register-allocation-for-complex-cfgs.md)
  - [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md)
  - [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)

---

## 3. 全 16 大スペシャリストエージェント統合レビュー / Governance Review

| エージェント | 担当観点 | 指摘事項・設計合意 |
| :--- | :--- | :--- |
| **Project Manager (PM)** | 全体統括・DoD | 純粋 `.text < 183,482 B`（GCC `-O2` 撃破）を Phase 1〜5 へ分解し、各 Phase で `test_lua_selfhost_e2e.sh` 171 チェックポイント一致を必須ゲートとする。 |
| **Information Security Specialist** | 符号拡張・型境界安全 | 32-bit `movsxd` (`movslq`) 除去および 32-bit ゼロ拡張命令置換時に、64-bit ポインタ演算・符号付配列添字・サニタイザ境界検査の意味論を破壊しないこと。 |
| **Systems Architect** | パス間責務分離 | スロット頻度順 `disp8` 配置と冗長 `movsxd` 除去は `133`、32-bit/メモリオペランド命令選択は `140a`、`test`/分岐反転は `143`、`rel8`/`disp8` 反復緩和は `144a` が担う。 |
| **QA Specialist** | 回帰・形式検証 | `test_133_lir_peephole.scm`, `test_143_backend_x86_peephole.scm`, `test_pass_vm_tv`, `test_c99_bounds_sanitizer`, `test_lua_selfhost_e2e.sh` 全件 PASS を要求。 |
| **Database / Data Infra Specialist** | 決定論的緩和・計算量 | `lir-compact-stack-slots` / `lir-color-stack-slots` の頻度計算および `144a` 反復分岐緩和の停止性（単調縮小収束）と決定的出力を保証する。 |
| **Network Specialist** | SysV AMD64 ABI | 短縮命令選択時（`push imm8` や 32-bit レジスタゼロ拡張等）に可変引数 `%al` 規約や 16-byte スタック整列、Red-zone 制約を維持する。 |
| **IT Specialist (NLP & IR)** | LIR/ASM 表現整合 | `140a` が生成するメモリオペランド ALU や `cmp` / `test` 縮約が `L_asm_x86?` 検証・`144a_x86_assembler.scm` のエンコーダ仕様と 100% 整合すること。 |
| **IT Strategist** | サイズ・I-Cache 効果 | `10,509` 件の `mov reg, reg`・`3,751` 件の `movslq`・`disp32`/`jmp rel32` 膨張の圧縮により、コードサイズと命令キャッシュ効率を同時に改善する。 |
| **IT Service Manager** | Self-Hosting 監視 | `144a` 反復ラベル緩和や `133`/`143` 最適化追加後も `ulisp-cc` Lua 33 TU ビルド時間・3-Stage ブートストラップ時間が退行しないこと。 |
| **Embedded Systems Specialist** | 即値・オフセット境界 | `disp8` (`-128..+127`)・`imm8` (`-128..+127`)・`rel8` (`-128..+127`) の境界判定オフバイワン（特に 2-Pass 分岐緩和での順方向ジャンプ伸長誤判定）を厳禁とする。 |
| **Systems Auditor** | 翻訳検証 (TV) 保証 | LIR パス側の変更は `test_pass_vm_tv`（実行可能 LIR 意味論 VM 翻訳検証）および Self-SAST ゼロ違反を通過すること。 |
| **UI/UX & Docs Designer** | ベンチマーク可視化 | `BASELINE.md` と `ref_benchmarks.md` に Pure `.text`（ULisp vs GCC）、命令数・サイズ削減内訳を記録する。 |
| **Education Specialist** | 設計仕様明文化 | 各サイズ削減パターン（符号・ゼロ拡張省略条件・`rel8` 収束根拠）をコメントへ明記する。 |
| **Software Development (SWD)** | セルフホスト規約 | ローカル `set!` 禁止、2 引数 `+`/`*` 限定、`(gauche ...)` 分岐ゼロなど ULisp セルフホスト規約を厳守する。 |
| **Application Specialist (APS)** | 実ワークロード検証 | `luaV_execute`・`lstrlib.o`・`lparser.o`・`lcode.o` での縮小寄与と `test_c99_stdarg`/`test_c99_setjmp_longjmp` 健全性を確認する。 |
| **IT Specialist (PLC)** | 3-Stage Bootstrap | `compiler/`・`lir/`・`backend/` 変更後の 3-Stage モジュラーブートストラップ（`Stage 2 == Stage 3` ビット一致）を保証する。 |

---

## 4. 脅威モデリングと安全性要件 / Threat Model & Safety Requirements

- **THREAT-991-1 (符号・ゼロ拡張 `movslq` 省略に伴う上位ビット汚染 / 誤符号拡張, CWE-190/681)**:
  - `i32` 値を 64-bit アドレス計算（SIB インデックス `[base + idx*8]` や負値減算、ポインタ比較）に使う経路で誤って `movslq` を除去すると、符号ビットが失われ不正メモリアクセスを招く。
  - **緩和策**: `movslq` 除去は（a）消費側が 32-bit 幅のみを読む（例：`%trunc i32`、`%store-typed i32/u32`、32-bit 結果比較後の次段再定義）、または（b）生産側が既に 64-bit 符号拡張済みである場合のみ許可する。
- **THREAT-991-2 (アセンブラ `rel8`/`disp8` 反復緩和のレンジ超過 / 無限振動, CWE-190)**:
  - Pass 144a で `jmp`/`jcc` を `rel8`（`-128..+127`）へ短縮した後にブロック拡張や境界ズレが起きるとジャンプ先オフセット超過や収束不能を招く。
  - **緩和策**: 単調縮小または厳密固定点反復（最大反復回数ガード + 保守的仮定から順次短縮する確定アルゴリズム、`encode-modrm-sib-disp` / `asm-jcc-cc-code`）を採用し、`rel8` 範囲外への誤エンコードを検証で即時エラー化する。
- **THREAT-991-3 (メモリオペランド ALU 融合・`test` 置換時のエイリアス・フラグ不整合)**:
  - `load + add` をメモリオペランド `add dst, [mem]` へ融合する際や、`cmp reg, 0` を `test reg, reg` へ置換する際、`carry`/`overflow` フラグ（`CF`/`OF`）やレジスタ生存範囲・メモリ順序が壊れる危険がある。
  - **緩和策**: `x86-asm-reads-flags?` に基づく厳格なフラグ解析を行い、`cmp -> test` は `ZF`/`SF`/`PF`/`OF`/`CF` 互換命令（`je/jne/jl/jge/jle/jg` 等、`CF` 依存分岐 `jb/jae` 等は除外）に限定する。メモリオペランド融合は単一ブロック内の直近ロードかつ中間ストア・バリア非介在時に限定する。
- **THREAT-991-4 (Scheme LIR / `call/cc` / 3-Stage Bootstrap 汚染)**:
  - C99 向けの小型化最適化が Scheme 側のタグ演算・多値・セーフポイント・リロケーション長を破壊するリスク。
  - **緩和策**: C99 固有の仮定を使う LIR 変換には `(not (lir-body-scheme-lir? insts))` ガードを必須とし、全変更を 3-Stage ブートストラップ一致と `make -C ulisp test` で検証する。

---

## 5. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm)（`lir-compact-stack-slots` / `lir-color-stack-slots` の高頻度スロット `disp8` 配置順最適化、callee-saved 符号拡張保持 ＆ 32-bit 専用需要伝播、`%rbp` 優先彩色）
- [x] [c99_lower_mir.scm](../../../ulisp/frontend_c/c99_lower_mir.scm) / [c99_lower_abi.scm](../../../ulisp/frontend_c/c99_lower_abi.scm)（同型 `< 64`-bit 整数キャスト省略）
- [x] [140c_x86_layout.scm](../../../ulisp/backend/140c_x86_layout.scm) / [140d_x86_emit.scm](../../../ulisp/backend/140d_x86_emit.scm) / [backend_lang.scm](../../../ulisp/backend/backend_lang.scm)（重なり幅考慮 callee-saved 抽出・リーフ `push`/`pop`・`(dec opnd)` 形式）
- [x] [143_backend_x86_peephole.scm](../../../ulisp/backend/143_backend_x86_peephole.scm)（`jcc` 反転、`mov -1 -> or -1`、`add/sub +-1 -> inc/dec`、`movsxd`/`movzx`/`setcc` 融合、内部ラベル整理、フレームレス TCO 等）
- [x] [144a_x86_assembler.scm](../../../ulisp/backend/144a_x86_assembler.scm)（アキュムレータ `rax`/`eax` の imm32 短縮 1-byte ALU オペコード `05/0D/25/2D/35/3D` エンコード）
- [x] [test_133_lir_peephole.scm](../../../ulisp/tests/passes/test_133_lir_peephole.scm) / [test_143_backend_x86_peephole.scm](../../../ulisp/tests/passes/test_143_backend_x86_peephole.scm) / [test_lua_selfhost_e2e.sh](../../../ulisp/tests/test_lua_selfhost_e2e.sh)
- [x] [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) / [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)

---

## 6. 実装方針 / Implementation Plan

Target Branch: `feat/991-beat-gcc-pure-text-code-size-on-lua-33-tu`

```mermaid
flowchart TD
    A["Baseline: Pure .text = 190,210 B<br/>(Gap vs GCC 183,482 B = +6,728 B)"] --> B["Phase 1: 133 高頻度 disp8 スロット優先配置 ＆ 冗長 %sext/%mov 除去"]
    B --> C["Phase 2: 140a 32-bit/imm8 命令選択小型化 ＆ Mem-Op ALU 融合"]
    C --> D["Phase 3: 143 Peephole 拡充<br/>(test 置換 / jcc 反転 / movsxd・mov reg,reg 除去)"]
    D --> E["Phase 4: 144a 短縮エンコード ＆ 反復 rel8 分岐緩和"]
    E --> F["Phase 5: 純 .text < 183,482 B 計測・全ゲート検証・台帳更新"]
```

### Phase 1: 高頻度 `disp8` スロット配置と LIR レベル冗長 `%sext` / `%mov` 削減（`133_lir_peephole.scm`）
1. **アクセス頻度順 `disp8` 配置（`lir-compact-stack-slots` / `lir-color-stack-slots`）**:
   - スタックスロット再配置時にアクセス頻度降順でフレーム内側（`140c` ホイスト後の `rsp + 0 .. rsp + 127` すなわち最深ネガティブオフセット側、あるいはフレームサイズ小側の `disp8` 範囲）へ優先割り当てし、`ModRM + disp32`（+3B/命令）を `ModRM + disp8` へ縮小する（特に `luaV_execute` 600 B フレーム等）。
2. **冗長 `%sext i32` ＆ コピー連鎖除去**:
   - `10,509` 件の `mov reg, reg` と `3,751` 件の `movslq` (`12,395 B`) について、既に 32-bit 符号・ゼロ拡張を保証する定義元（`%load-typed i32`/`i16`/`i8`, 先行 `%sext i32`）や 32-bit 幅のみを消費する後続命令に対する二重 `%sext` を除去し、即値・コピー先のデスティネーション直接生成（coalescing）を強化する。

### Phase 2: x86-64 命令選択の小型化とメモリオペランド ALU 融合（`140a_x86_isel.scm`）
1. **32-bit ゼロ拡張演算 ＆ `imm8` エンコーディング活用**:
   - C99 符号無し 32-bit 演算・比較・定数ロード（例：`xor r32, r32`、`mov r32, imm`、32-bit `cmp`/`add`/`sub`/`and`/`or`）で不必要な `REX.W` プレフィックス（1B/命令）を抑止する。
2. **レジスタ pressure 低減のための Mem-Op 融合**:
   - 単一ブロック内で一時ロード直後に消費されて死ぬ値について `(%load tmp %rsp off) + (cmp/add reg tmp)` をメモリオペランド参照へ融合し、`mov` 命令数を直接削減する（THREAT-991-3 のエイリアス・フラグ条件を遵守）。

### Phase 3: x86 ピープホール圧縮強化（`143_backend_x86_peephole.scm`）
1. **`optimize-x86-peephole-insts` のサイズ最適化パターン追加**:
   - `cmp reg, 0` / `cmp r32, 0`（74 件 + ALU 後冗長 `cmp`）→ `test reg, reg` 置換または先行 ALU フラグ再利用（`sub`/`and`/`xor` 後の冗長 `cmp reg, 0` 削除）。
   - `jcc .L1; jmp .L2; .L1:`（`jmp` `2,420` 件の一部）→ 逆条件 `j!cc .L2; .L1:` へ反転し無条件 `jmp` を消去。
   - `movsxd dst, src` 直前が 32-bit 書き出し済み・または直後に `src` を上書きし `dst` が単一用途の場合のデスティネーション合体と、冗長 `mov rA, rB; mov rB, rA` / Dead `mov reg, reg` 連鎖のさらなる除去。

### Phase 4: Pass 144a アセンブラ短縮エンコーディング ＆ `rel8` 分岐緩和（`144a_x86_assembler.scm`）
1. **分岐・変位エンコードの反復緩和**:
   - `encode-modrm-sib-disp` および `asm-jcc-cc-code` まわりのラベル解決パスにて、関数内近接ジャンプ（`jmp` / `jcc`）の `rel8`（2 B）vs `rel32`（5〜6 B）を単調固定点反復で精密判定し、`jmp`（`6,840 B`）・`je`/`jne` の命令バイト数を圧縮する。
   - ベースレジスタ無変位・`disp8`（`-128..+127`）の ModRM/SIB 符号化漏れを監査・補完する。

### Phase 5: 回帰テスト追加・Lua 33 TU 計測・全品質ゲート検証
1. [test_133_lir_peephole.scm](../../../ulisp/tests/passes/test_133_lir_peephole.scm) および [test_143_backend_x86_peephole.scm](../../../ulisp/tests/passes/test_143_backend_x86_peephole.scm) へ `disp8` 配置、`movsxd`/`mov reg, reg` 合体、`test` 置換、分岐反転、`rel8` 緩和境界テストを追加する。
2. `ULISP_CC_BIN=ulisp/bin/ulisp-cc make -C ulisp compile_lua test_lua_e2e` を実行し、`readelf -SW` による Lua 33 TU 純粋 `.text` `< 183,482 B` 達成を確認の上、[BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) と [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) を更新する。

---

## 7. 完了条件 / Success Criteria (DoD)

- [x] `readelf -SW` による Lua 5.4.7 33 TU の純粋 `.text` セクション合算で GCC 13 `-O2 -c`（`183,482 B` / 直接実測 `183,322 B`）未満（**`183,288 B`**）を達成すること。
- [x] `luaV_execute` 等のフレームサイズ（`600 B`）・`.rodata`（`11,387 B`）・静的 ELF `lua_ulisp` サイズ（`338,960 B`, `1.08x`）・総命令数（`54,161`）を再計測し、全単体テスト（`test_passes` `1,034+159`、`test_133_lir_peephole` `79/79`、`test_143_backend_x86_peephole` `49/49`）および `test_c99_setjmp_longjmp`、`test_c99_stdarg`、`test_c99_bounds_sanitizer` が PASS すること。
- [x] `make -C ulisp test_pass_vm_tv`、`make -C ulisp self_sast`、`make -C ulisp test_self_dast_smoke`、3-Stage ブートストラップ（`Stage 2 == Stage 3` ビット完全一致）、`REBUILD_MUSL=1`、`make -C ulisp test`、および `test_lua_selfhost_e2e.sh`（Lua 公式テスト全 171 チェックポイント一致）がすべて PASS すること。
- [x] ルート品質ゲート（`make check_format && make static_analysis && make py_compile` および `lint_sexpr.py` 0 エラー）が PASS すること。
- [x] 計測結果を [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) および [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) に反映し、絶対パスリンク 0 件を確認すること。
