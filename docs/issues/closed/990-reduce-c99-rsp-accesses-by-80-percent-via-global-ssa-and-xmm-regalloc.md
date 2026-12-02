---
ID: 990
種別: Feature
優先度: High
ステータス: Closed
完了日: 2026-12-02
---

# [FEAT/ENH] C99 複雑 CFG の %rsp アクセス 80% 削減（大域 SSA レジスタ割り付け・XMM f64 昇格・型付き Forwarding 拡張） (ID: 990)

## 1. 概要 / Summary

Step 3（Issues [#983](983-extend-c99-ssa-mem2reg-and-register-allocation-for-complex-cfgs.md) / [#973](973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md) / [#976](976-implement-ssa-loop-analysis-and-licm-pass.md)）およびハードニング（Issues [#988](988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md) / [#989](989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md)）完了後の Lua 5.4.7 33 TU（`ulisp/build/lua_obj/*.o`）における `objdump -d` 実測の `%rsp` 関連命令内訳は以下の通りであり、基線（`21,222` 命令）からの削減率は **`-46.3%`**（**`11,406` 命令**）にとどまっていた（本 Issue 完了後に **`3,849` 命令 / `-81.9%`** を達成）：

- **総 `%rsp` 関連命令数**: **`11,406` 命令**（うち `(%rsp)` メモリ参照 **`9,471` 件**）
  - GPR ロード (`(%rsp) -> reg`): **`4,445` 件**（`mov`, `movslq`, `movl`, `movzbl`, `movb` 等）
  - GPR ストア (`reg/imm -> (%rsp)`): **`4,113` 件**
  - プロローグ・エピローグフレーム操作 (`sub/add $imm, %rsp`): **`1,935` 件**（`sub` `961` 件 + `add` `961` 件 + その他 `mov`）
  - アドレス取得 (`lea off(%rsp), reg`): **`573` 件**
  - XMM 浮動小数点メモリ参照 (`movsd/movss (%rsp)` 等): **`340` 件**（`movsd` `338` 件等）
- **主要残存 TU（総 `%rsp` 命令 / `(%rsp)` メモリ参照）**:
  - `lvm.o` (`1,196` / `1,136` — 内 `luaV_execute` 単体で **`745` 命令**), `lparser.o` (`1,058` / `888`), `lcode.o` (`1,053` / `874`), `lstrlib.o` (`1,043` / `907`), `lapi.o` (`714` / `571`), `lauxlib.o` (`651` / `518`)

プロファイルから判明した残存ボトルネックの根本原因は以下の 6 点である：

1. **Callee-saved 全区間 `[0 .. n-1]` 占有 (`133_lir_peephole.scm`)**: `lir-regalloc-global-callfree`（3415行付近）が Callee-saved レジスタ（`%rbx`, `%r12`–`%r15`, `%rbp`）を実際の生存区間 `[fst .. lst]` ではなく `[0 .. n-1]` 全体に予約しているため、非重複な長寿命変数間で Callee-saved レジスタが共有されず、最大 6 変数で枯渇している。また `eligible-slots` がアクセス頻度順にソートされておらず、低頻度スロットが貴重なレジスタを先取りしている。
2. **プロローグ・エピローグの `%r10`/`%r11`・Callee-saved 退避コスト**: `%c99-m2r-free-scratch-pool`（[132_lir_braun_ssa.scm](../../../ulisp/lir/132_lir_braun_ssa.scm) 928行付近）が `%switch` 存在時に関数全体で `%r10`/`%r11` を一律禁止しているほか、Callee-saved 退避に `push`/`pop` ではなく `mov reg, disp32(%rsp)` を使用しているため 1 本あたり `%rsp` メモリアクセスが 2 命令残存している。さらに昇格完了によりローカルフレームが 0 になった葉関数でも不要な `sub/add %rsp` ペア（計 `1,922` 命令の一部）が残っている。
3. **XMM `f64`/`f32` スロット昇格の全面抑止**: [132_lir_braun_ssa.scm](../../../ulisp/lir/132_lir_braun_ssa.scm) 993行・1006行の `%c99-m2r-find-leaf-slot-map` が `(memq kind '(f32 f64))` を `-1` で明示拒否し、`133_lir_peephole.scm` の `lir-regalloc-local-segments` / `lir-regalloc-global-callfree` も XMM レジスタプール（`%xmm4`–`%xmm15`）への昇格を持たないため、`luaV_execute` 等の数値演算で `movsd (%rsp)`（`338` 件）がそのまま残存している。
4. **型付き Load-Store Forwarding の未統合と Call 越え無効化**: `lir-forward-stack-slots`（[133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm) 2196行）が主に 64-bit 無型 `%store`/`%load` のみをキャッシュし、`%store-typed` / `%load-typed`（`i8`/`u8`/`i16`/`u16`/`i32`/`u32`/`f32`/`f64`）のブロック内転送と、非エスケープ Callee-saved レジスタ／イミディエイト定数の Call 境界保持を行っていない。
5. **目標**: 上記 4 本柱とフレーム圧縮・葉関数ゼロフレーム化の連携により、Lua 5.4.7 33 TU の `%rsp` 関連総命令数を基線 `21,222` から **80% 削減（`<= 4,244` 命令）** する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [983-extend-c99-ssa-mem2reg-and-register-allocation-for-complex-cfgs.md](983-extend-c99-ssa-mem2reg-and-register-allocation-for-complex-cfgs.md)
  - [973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md](973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md)
  - [976-implement-ssa-loop-analysis-and-licm-pass.md](976-implement-ssa-loop-analysis-and-licm-pass.md)
  - [988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md](988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md)
  - [989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md](989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md)
  - [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md)
  - [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)

---

## 3. 全 16 大スペシャリストエージェント統合レビュー / Governance Review

| エージェント | 担当観点 | 指摘事項・設計合意 |
| :--- | :--- | :--- |
| **Project Manager (PM)** | 全体統括・DoD | Lua 33 TU `%rsp` `<= 4,244` 命令（基線比 -80%）達成を Phase 1〜5 に分割し、各段階で Lua E2E 全 171 チェックポイント一致を必須ゲートとする。 |
| **Information Security Specialist** | `setjmp`・エスケープ安全 | `braun-cfg-has-returns-twice?`（`setjmp`）および `%c99-m2r-rsp-escape-inst?` / `lir-collect-escaped-stack-ivs` による `&x` 領域の完全除外を維持する。 |
| **Systems Architect** | パス間責務分離 | CFG 全体・葉スロット SSA 昇格は `132`、区間彩色・XMM 昇格・型付き Forwarding・DSE は `133`、`push/pop` とフレーム圧縮は `133`/`140c`/`140d` が担う。 |
| **QA Specialist** | 回帰・形式検証 | `test_133_lir_peephole.scm`, `test_sse2_xmm_abi.scm`, `test_c99_setjmp_longjmp.scm`, `test_pass_vm_tv`, `test_lua_selfhost_e2e.sh` の全件 PASS を要求。 |
| **Database / Data Infra Specialist** | 計算量・決定論性 | 区間彩色・頻度ソート・型付き転送マップの計算量を $O(N \log N)$ 以下に抑え、探索順・タイブレークの完全決定論性を保証する。 |
| **Network Specialist** | SysV AMD64 ABI | Callee-saved 退避時の 16B `%rsp` アライメント維持と、Caller-saved XMM（`%xmm0`–`%xmm15`）の Call 越え破壊回避・`%al` 引数規約との整合を守る。 |
| **IT Specialist (NLP & IR)** | LIR 型・表現統合 | `%load-typed`/`%store-typed`（`f64`/`f32`/`i32`/`u32`/`i16`/`u16`/`i8`/`u8`）の LIR Verifier 規則と幅・符号拡張の一貫性を保証する。 |
| **IT Strategist** | サイズ・速度効果 | Callee-saved `push`/`pop` 化（-2B〜-6B/本）と XMM 昇格・ゼロフレーム葉関数化により `.text` サイズ削減と `luaV_execute` 実行速度向上を両立する。 |
| **IT Service Manager** | Self-Hosting 監視 | `lvm.o`（`luaV_execute`）や `lparser.o` 等の巨大関数でのコンパイル時間を監視し、既存タイムアウト枠内に収める。 |
| **Embedded Systems Specialist** | `volatile`/バリア厳守 | `%inline-asm`・`volatile`・Outgoing スタック引数領域 `[ -min_call_sh .. 0 )` に対する不安全昇格・Forwarding 越境を厳禁とする。 |
| **Systems Auditor** | 翻訳検証 (TV) 保証 | 追加する全最適化変換が `test_pass_vm_tv`（実行可能 LIR 意味論 VM 翻訳検証）および Self-SAST ゼロ違反を通過すること。 |
| **UI/UX & Docs Designer** | ベンチマーク可視化 | `BASELINE.md` と `ref_benchmarks.md` に Before/After（`21,222` -> `11,406` -> `<= 4,244`）およびカテゴリ別内訳を記録する。 |
| **Education Specialist** | 設計仕様明文化 | 各安全ガード（部分幅一致・`returns-twice`・Outgoing stack args）の根拠をコードコメントへ明記する。 |
| **Software Development (SWD)** | AOT 安全実装 | ローカル `set!` 禁止、`+`/`*` は 2 引数限定、手続き型とペアドット判定の順序遵守など ULisp セルフホスト規約を厳守する。 |
| **Application Specialist (APS)** | C99 ABI Lowering 連携 | `c99_lower_mir.scm` / `c99_lower_abi.scm` が生成するローカル一時スロット配置を `132`/`133` が最大限回収できるよう整形する。 |
| **IT Specialist (PLC)** | S 実験証・Bootstrap | `compiler/`・`lir/`・`backend/` 変更に伴う 3-Stage セルフホスティング固定点（`Stage 2 == Stage 3` ビット完全一致）を保証する。 |

---

## 4. 脅威モデリングと安全性要件 / Threat Model & Safety Requirements

- **THREAT-990-1 (`setjmp` / `longjmp` 非局所ジャンプ後の生存変数破壊, Issue #922)**:
  - Callee-saved レジスタや Call 越えキャッシュへ昇格した変数が `longjmp` 復帰時に呼び出し直前値ではなく直近値へ巻き戻る不正動作リスク。
  - **緩和策**: `braun-cfg-has-returns-twice?`（`132`）および `lir-peephole-inst-returns-twice?`（`133`）検出時は区間昇格および Call 越えレジスタ保持を全面無効化する。
- **THREAT-990-2 (Address-Taken / ポインタ別名参照破壊, CWE-843)**:
  - `&x` により `lea reg, [rsp + off]` でエスケープしたスロット（`573` 件）およびそれと重なるバイト範囲をレジスタ昇格・型付き転送すると、ポインタ経由の読み書きと不整合が起きる。
  - **緩和策**: `%c99-m2r-rsp-escape-inst?`、`lir-collect-escaped-stack-ivs`、`lir-regalloc-collect-unsafe-ivs-with-mode` のバイト区間重複判定を型付きロード・ストアおよび Call 越えキャッシュにも適用する。
- **THREAT-990-3 (部分幅アクセス・符号拡張不一致によるデータ破壊)**:
  - `i64` ストア直後の `i32`/`u8` ロード、あるいは `i32` ストア直後の `i64`/`u32`/`f32` ロードに対し型確認なしで転送すると上位ビットや符号拡張（`movslq` 等）が破損する。
  - **緩和策**: `lir-forward-stack-slots` の型付きエントリは `(off type val)` を保持し、`type` とバイト範囲の完全一致、または明示的なゼロ／符号変換適用時のみ転送する。幅不整合ストア時は重複スロット範囲をすべて無効化する。
- **THREAT-990-4 (SysV AMD64 ABI 違反・16-byte スタックアライメント崩壊・XMM 破壊)**:
  - Callee-saved `push`/`pop` 化や葉関数ゼロフレーム化により Call 命令時点で `(%rsp % 16) != 0` となるリスク、および Caller-saved である `%xmm0`–`%xmm15` が `%direct-call`/`%c-call`/`%call-indirect` を跨いで破壊されるリスク。
  - **緩和策**: 葉関数のフレーム省略は内部コール（`any-call?`）と Outgoing 引数アクセスが存在しない場合に限定し、`push` 本数の偶奇に応じて `140c`/`140d` で 16-byte アライメントを自動補正する。XMM スロット昇格は Call-free 区間（または Call を跨がない局所区間）に限定し、`-min_call_sh` 以下の Outgoing スタック引数スロット昇格も厳禁とする。
- **THREAT-990-5 (Scheme LIR / `call/cc` / GC Safepoint 汚染, Issue #989)**:
  - Scheme 側の `%capture-cc`・多値・GC スタックマップ参照を C99 向け最適化が破壊するリスク。
  - **緩和策**: Issue #989 で確立した `(not (lir-body-scheme-lir? insts))` および `(car *lir-c99-mode*)` ゲートを C99 専用拡張のすべてに必須化する。

---

## 5. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [132_lir_braun_ssa.scm](../../../ulisp/lir/132_lir_braun_ssa.scm)（`%c99-m2r-forward-blocks` の `f32`/`f64` XMM 型付き Forwarding キャッシュ統合）
- [x] [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm)（`lir-regalloc-global-callfree` の安全区間彩色＋頻度優先ソート＋重複 Callee-saved 抑止、`lir-c99-safe-typed-int-slots` の同幅符号・無符号グループ化（`w32`/`w16`/`w8`）、`lir-regalloc-collect-unsafe-ivs-with-mode` での XMM `f32`/`f64` 安全スロット除外と `%xmm6`–`%xmm11` 昇格、`lir-forward-stack-slots` の型付き・縮小 Forwarding（`i64 -> i8..u32`）および実 Call 引数区間除外での Call 越え Callee-saved/定数保持）
- [x] [140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm) / [140c_x86_layout.scm](../../../ulisp/backend/140c_x86_layout.scm) / [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm)（Callee-saved `push`/`pop` 化・`&local` 負オフセット時の `push`/`pop` 解禁・0-local 偶奇アライメント用 `push`/`pop`・odd-push `deltas` 16B 整列ガード・必要量ベースフレーム確保）
- [x] [test_133_lir_peephole.scm](../../../ulisp/tests/passes/test_133_lir_peephole.scm)（Group 29a〜29g 回帰テスト追加）
- [x] [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) / [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)（§13 及び `#990` 実測反映）

---

## 6. 実装方針 / Implementation Plan

Target Branch: `feat/990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc`

```mermaid
flowchart TD
    A["c99_lower_mir.scm / c99_lower_abi.scm<br/>C99 MIR/ABI スロット生成"] --> B["Phase 1: 132 & 133 大域区間彩色 + 頻度優先 Regalloc<br/>(Callee-saved [fst..lst] 共有 + %r10/%r11 解禁)"]
    B --> C["Phase 2: 132 & 133 XMM f64/f32 スロット昇格<br/>(%xmm4..%xmm15 非エスケープ・Call-free 区間促進)"]
    C --> D["Phase 3: 133 型付き Load-Store Forwarding + Call 越え保持<br/>(i8..i64/f32/f64 転送 + Callee-saved/定数キャッシュ -> DSE 解禁)"]
    D --> E["Phase 4: 133 / 140c / 140d フレーム排出最適化<br/>(Callee-saved push/pop 化 + 葉関数 sub/add %rsp 削減)"]
    E --> F["Phase 5: 回帰テスト + TV + Lua 33 TU %rsp <= 4,244 計測"]
```

### Phase 1: 大域 Callee-saved 区間彩色と頻度優先 Regalloc（`133_lir_peephole.scm` / `132_lir_braun_ssa.scm`）
1. **区間ベース Callee-saved 彩色 (`lir-regalloc-global-callfree`, `133_lir_peephole.scm` 3380〜3455行)**:
   - 現在 `[0 .. n-1]` 全体で 1 スロット 1 本に占有している `(set-car! assigned-box (cons (list cs-cand 0 (- n 1)) ...))` を、**実際の生存区間 `(list cs-cand fst lst)`**（既に `lir-extend-slot-backward-jumps!` でループ・後方ジャンプ拡張済みの `[fst .. lst]`）に変更する。
   - 物理 Callee-saved レジスタの prologue save / epilogue restore は、同一物理レジスタを共有する全スロットの代表（物理レジスタ単位のユニーク集合、重複 save 禁止）として関数入口・出口へ 1 回ずつ挿入する（この際、互いに非重複な区間が共有するスロットオフセットへの退避ではなく、独立した退避スロットを 1 つ割り当てるか `push`/`pop` に統合し値の衝突を防ぐ）。
2. **アクセス頻度＋ループ深度優先ソート**:
   - `eligible-slots` をオフセット発見順から **総アクセス回数（ループ内アクセスを重み付け）降順** にソートし、レジスタ枯渇時に `luaV_execute` 等の高頻度変数へ優先割り付けする。また `has-span-call?` 時のしきい値 `>= cnt 4` を `>= cnt 3`（単一でも高効果な場合は `push/pop` コストとの損益分岐点で判定）に見直す。
3. **`%r10`/`%r11` 精密利用 (`%c99-m2r-free-scratch-pool`, `132_lir_braun_ssa.scm` 928行)**:
   - `%switch` 存在時でも `%switch` 命令を含まない基本ブロック／区間（`lir-regalloc-local-segments` 側では既に対応可能な区間）およびジャンプテーブル未使用分岐での `%r10`/`%r11` 活用を拡大する。

### Phase 2: XMM `f64`/`f32` レジスタ昇格（`132_lir_braun_ssa.scm` / `133_lir_peephole.scm`）
1. **`%c99-m2r-find-leaf-slot-map` での float 制限解除 (`132_lir_braun_ssa.scm` 982〜1160行)**:
   - `(memq kind '(f32 f64))` を一律 `-1` 拒否している分岐を分離し、XMM 専用候補リストとして収集する（幅・型一貫性 `all f64` または `all f32` かつ非エスケープ・他アクセスと非重複の場合のみ昇格許可）。
   - Call-free 関数および Call を跨がない局所区間に対し、使用済み XMM（`%xmm0`–`%xmm15`、特に SysV 引数・戻り値 `%xmm0`–`%xmm7` と衝突しない `%xmm8`–`%xmm15` 優先）へ割り当てる。
2. **`133_lir_peephole.scm` の XMM Regalloc 対応**:
   - `lir-regalloc-slot-match-mode`（2338行）、`lir-regalloc-rewrite-inst`（2421行）、レジスタ生存マスク `lir-regalloc-inst-use-def-masks`（2714行）へ XMM レジスタビット表現（16〜31ビット目）および `%load-typed`/`%store-typed` (`f64`/`f32`) マッチを追加し、`luaV_execute`・`lmathlib.o`・`lstrlib.o` の `movsd (%rsp)`（`338` 件）を大幅削減する。

### Phase 3: 型付き Load-Store Forwarding と Call 越えキャッシング（`133_lir_peephole.scm`）
1. **`lir-forward-stack-slots` 型付き拡張 (`133_lir_peephole.scm` 2196〜2295行)**:
   - 現在 64-bit `%store` / `%load` に限定されている環境 `senv` を `(off type val)` 形式へ拡張し、`%store-typed` / `%load-typed`（`i8`/`u8`/`i16`/`u16`/`i32`/`u32`/`f32`/`f64`）および C99 即値ゼロストア・符号付き 32-bit 拡張（`movslq` パターン `475` 件の一部）の Load-after-Store / Load-after-Load をブロック内レジスタ間転送（`%mov` / `%movsd` 等）へ変換する。
   - **安全ガード (THREAT-990-3)**: 幅・型完全一致（または安全が静的証明可能な拡張関係）以外は転送せず、重なり範囲 `[off .. off + width)` への別サイズストア時は必ず関連キャッシュを無効化する。
2. **Call 境界での非エスケープ・不変値保持**:
   - C99 関数（`c99?` かつ非 `returns-twice`）において、関数コール（`%direct-call`, `%c-call`, `%call-indirect`）を通過しても内容が破壊されない **非エスケープスロット上の「イミディエイト定数」および「Callee-saved レジスタ保持値」** を `senv` に維持する（Outgoing スタック引数領域・Caller-saved レジスタ保持値・エスケープスロットはコール時に即時無効化）。後続の DSE (`lir-cfg-eliminate-dead-stack-stores-with-ctx`) との相乗効果で不要ストア・再ロード連鎖を連鎖消去する。

### Phase 4: Callee-saved `push`/`pop` 化と葉関数ゼロフレーム最適化（`133_lir_peephole.scm` / `140c_x86_layout.scm` / `140d_x86_emit.scm`）
1. **Callee-saved 退避のフレームレス化・圧縮**:
   - `lir-regalloc-global-callfree` や ABI 退避が生成する `%store %rsp off cs-reg` / `%load cs-reg %rsp off` について、関数内で他にフレームを要しない場合や `push`/`pop` 専用退避表現へ降格できる場合は `push`/`pop` を選択し、`(%rsp)` 変位ロード/ストア命令と余分なフレームサイズを削減する（SysV ABI の 16-byte アライメントとスタックオフセット再計算の整合を `140c`/`140d` で厳密保証する）。
2. **ゼロフレーム葉関数の `sub/add %rsp` 削減**:
   - Regalloc・DSE・フレーム圧縮後の実効フレーム使用量が 0 かつ Call-free かつ Red-zone 不要／ローカル参照 0 になった葉関数ではプロローグ／エピローグの `sub $imm, %rsp` / `add $imm, %rsp`（現在計 `1,922` 命令）を完全省略し、実行性能・コードサイズ・`%rsp` 命令数を同時に削減する。

### Phase 5: テスト追加・Lua 33 TU 計測・ベンチマーク台帳更新
1. [test_133_lir_peephole.scm](../../../ulisp/tests/passes/test_133_lir_peephole.scm)・[test_braun_ssa_arbitrary_cfg.scm](../../../ulisp/tests/test_braun_ssa_arbitrary_cfg.scm)・[test_sse2_xmm_abi.scm](../../../ulisp/tests/test_sse2_xmm_abi.scm) に、非重複 Callee-saved 区間彩色・XMM `f64`/`f32` 昇格・型付き Forwarding・ゼロフレーム葉関数・`setjmp`/`&x`/部分幅ネガティブテストを追加する。
2. `make -C ulisp ulisp-cc compile_lua` により Lua 5.4.7 33 TU（`ulisp/build/lua_obj/*.o`）を再生成し、`objdump -d` による総 `%rsp` 命令数・カテゴリ別内訳を実測して [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) と [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) を更新する。

---

## 7. 完了条件 / Success Criteria (DoD)

- [x] Lua 5.4.7 33 TU（`ulisp/build/lua_obj/*.o`）の `objdump -d` 総 `%rsp` 関連命令数が基線 `21,222` 命令から **80% 削減（`<= 4,244` 命令）** を達成すること（実測 **`3,849` 命令 / `-81.9%`**、`(%rsp)` 参照 `3,162` 件）。
- [x] 非重複 Callee-saved 区間彩色、XMM `f64`/`f32` スロット昇格、型付き Load-Store Forwarding、`setjmp`/`&x`/部分幅安全ガードの単体・境界テスト（`test_133_lir_peephole` 75/75, `test_braun_ssa_arbitrary_cfg`, `test_sse2_xmm_abi`, `test_c99_setjmp_longjmp`, `test_c99_stdarg`）が 100% PASS すること。
- [x] `make -C ulisp test_pass_vm_tv`（12/12）、`make -C ulisp self_sast`（0 violations）、`make -C ulisp test_self_dast_smoke`（55/55）、3-Stage ブートストラップ（`Stage 2 == Stage 3` ビット完全一致）、`make -C ulisp test`、および `test_lua_selfhost_e2e.sh`（Lua 公式テスト全 171 チェックポイント完全一致、`all.lua` 0.780 s / 1.70x GCC）がすべて PASS すること。
- [x] ルート品質ゲート（`make check_format && make static_analysis && make py_compile` および `lint_sexpr.py` 0 エラー）が PASS すること。
- [x] 計測結果を [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) および [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) に反映し、絶対パスリンク 0 件を確認すること。
