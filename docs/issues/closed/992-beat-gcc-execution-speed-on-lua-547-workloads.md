---
ID: 992
種別: Feature
優先度: High
ステータス: Closed (Stable Milestone — follow-up tracked in #1005)
完了日: 2026-12-05
---

# [FEAT/ENH] C99 / Lua 5.4.7 実行速度での GCC -O2 撃破（ホット関数インライン化・複雑 CFG 最適化・VM ワークロード高速化） (ID: 992)

## 1. 概要 / Summary

- [Issue #990](990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md) 完了後の最新計測（[BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) §13）により、`lua_ulisp` は Lua 5.4.7 33 TU の `%rsp` 参照を `-81.9%`（`3,849` 命令）まで削減し、`all.lua` 実行時間も `0.910 s` → `0.780 s`（単発 `1.70x` GCC; 前後計測では `0.810 s` / `1.47x`, `calls.lua` `1.14x` 等）へ大きく前進した。しかし依然として GCC 13 `-O2`（`lua_gcc`）に対し全ベンチマーク種目で速度劣後が残っている：

- **公式 `all.lua` (`_U=true`, 26 モジュール)**: **`0.780 s`** vs `0.460 s`（**`1.70x`** GCC；別ラン **`0.810 s`** vs `0.550 s` [`1.47x`]）
- **重量 `big.lua` (非 soft)**: **`0.228 s`** vs `0.104 s`（**`2.20x`** GCC）
- **5 つの VM マイクロベンチマーク**:
  - `vm_arith_loop`: **`0.1381 s`** vs `0.0881 s`（**`1.57x`**）
  - `fib_recursion`: **`0.1633 s`** vs `0.0775 s`（**`2.11x`**）
  - `table_hash_array`: **`0.1428 s`** vs `0.0802 s`（**`1.78x`**）
  - `string_pattern_pack`: **`0.2118 s`** vs `0.1022 s`（**`2.07x`**）
  - `coroutine_gc_churn`: **`0.0875 s`** vs `0.0278 s`（**`3.15x`**）
- **個別モジュール高倍率ホットスポット**: `math.lua` (**`3.65x`**), `nextvar.lua` (**`2.30x`**), `errors.lua` (**`2.05x`**), `constructs.lua` (**`1.78x`**)
- **静的ホットスポット**: 33 TU 全体で `call` 命令 **`4,258` 件**が残存し、`lvm.o`（`luaV_execute`）単体になお **`699` 件の `%rsp` 関連命令**（`885` 件/TU、うち `851` 件が `(%rsp)` メモリアクセス、主因は巨大 `switch` 内分岐による生存区間分断と `ra`/`rb`/`k` 再ロード）が残っている。

本 Issue では、（1）C99 同一 TU 内小型 `static` 関数のインライン展開、（2）`luaV_execute` 等巨大 `switch`/ループ CFG 向けのマルチブロック Call-free Live-Range Splitting・SSA-GVN/LICM 拡大・`%switch` 密ジャンプテーブル最適化、（3）ホットパス冗長命令削除・末尾最適化・Cold 分離、（4）`coroutine`/`math`/`string`/`musl` ホットパス最適化の 4 本柱により、Lua 5.4.7 実行速度全項目で **`lua_gcc`（GCC `-O2`）撃破（`< 1.0x`）** を達成する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md](990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md)
  - [983-extend-c99-ssa-mem2reg-and-register-allocation-for-complex-cfgs.md](983-extend-c99-ssa-mem2reg-and-register-allocation-for-complex-cfgs.md)
  - [973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md](973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md)
  - [976-implement-ssa-loop-analysis-and-licm-pass.md](976-implement-ssa-loop-analysis-and-licm-pass.md)
  - [991-beat-gcc-pure-text-code-size-on-lua-33-tu.md](991-beat-gcc-pure-text-code-size-on-lua-33-tu.md)
  - [1005-beat-gcc-o2-across-all-lua-547-workloads.md](../1005-beat-gcc-o2-across-all-lua-547-workloads.md)
  - [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md)
  - [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)
  - [lua_547_build_phase_profile.md](../../benchmarks/lua_547_build_phase_profile.md)

---

## 3. 全 16 大スペシャリストエージェント統合レビュー / Governance Review

| エージェント | 担当観点 | 指摘事項・設計合意 |
| :--- | :--- | :--- |
| **Project Manager (PM)** | 全体統括・DoD | `< 1.0x` GCC `-O2` 達成を Phase 1〜5 へ整理し、各 Phase で `all.lua` 171 チェックポイント一致・3-Stage ブートストラップ・`REBUILD_MUSL=1` を貫徹する。 |
| **Information Security Specialist** | インライン展開安全性 | `static` インライン展開で境界チェック・整数オーバーフロー動作・`volatile`・`setjmp`（`returns-twice`）呼出元への誤展開を禁止し、CWE-843/CWE-119 回帰を防ぐ。 |
| **Systems Architect** | ミドル/バック分離 | AST/MIR インラインは `c99_lower_mir.scm`/`sema.scm`、CFG 生存分割・GVN/LICM は `132`/`133`、分岐・テール・Cold 隔離は `128`/`140a`/`140c`/`143` で担う。 |
| **QA Specialist** | 回帰・再現性検証 | 単発ランだけでなく 5 回中央値ベンチマーク・チェックサム完全一致・`test_c99_setjmp_longjmp`・`test_c99_stdarg`・`test_c99_lir_vm_checked` 全件 PASS を要求。 |
| **Database / Data Infra Specialist** | I-Cache・データ局所性 | 過度なインライン展開による `.text` 膨張（I-Cache ミス）を防ぐコストモデルと決定的なワークリスト順序を設計する。 |
| **Network Specialist** | ABI・テール呼び出し | 末尾呼出 `jmp` 最適化時は Call スタック引数スロット数（`shift`）と Callee-saved 復元順序・16B 整列を厳格に検証する。 |
| **IT Specialist (NLP & IR)** | L_mir_ssa 高度化 | 複雑 `switch` 内の GVN/LICM/Mem-Alias 強化と `%switch` ジャンプテーブル境界・比較ツリーのバランス化を行う。 |
| **IT Strategist** | 重点投資配分 | `4,258` Call 削減（小型 `static` インライン化）、`luaV_execute` `699` `%rsp` のマルチブロック Call-free 昇格、`musl` `math`/`string` 最適化へ集中投資する。 |
| **IT Service Manager** | ビルド性能両立 | `ulisp-cc JOBS=4` Lua 33 TU ビルド時間（現在 ~5–7 s）を大きく悪化させないようインライン予算と CFG 解析反復上限を設定する。 |
| **Embedded Systems Specialist** | IEEE-754・低レベル | `math.lua` 高速化に伴う SSE2 命令選択・`NaN`/`-0.0`/丸め誤差（`test_sse2_xmm_abi` / `test_c99_floating_point`）を 1 bit 単位で厳守する。 |
| **Systems Auditor** | 翻訳検証 (TV) 保証 | 追加する最適化・LIR パスが `test_pass_vm_tv` および Self-SAST ゼロ違反を通過し、振る舞い等価性を機械的に保証すること。 |
| **UI/UX & Docs Designer** | 計測可視化 | `BASELINE.md`・`ref_benchmarks.md`・`lua_547_build_phase_profile.md` へ中央値比率・全 5 マイクロベンチ結果を反映する。 |
| **Education Specialist** | ヒューリスティック明文化 | インラインコスト閾値・Live-range splitting 分割条件・Branch alignment 規則をコメントへ明文化する。 |
| **Software Development (SWD)** | セルフホスト制約 | ローカル `set!` 禁止、2 引数 `+`/`*` 限定、`(gauche ...)` 分岐ゼロなど ULisp コード規約を遵守する。 |
| **Application Specialist (APS)** | Lua VM 特有負荷 | `luaV_execute`、`luaH_get`/`set`、`luaC_step`、`str_pack`/`str_format` のホットループを直接プロファイルし効果を測定する。 |
| **IT Specialist (PLC)** | リロケーション・Bootstrap | 関数サイズ増大やテーブル化・Cold 分離に伴う Pass 144a/144 の自己ホスト・固定点収束を保証する。 |

---

## 4. 脅威モデリングと安全性要件 / Threat Model & Safety Requirements

- **THREAT-992-1 (C99 `static` インライン展開による再帰・`setjmp`・変数スコープ衝突)**:
  - 再帰呼び出し・可変長引数（`va_start`）・`__ulisp_setjmp` 含有関数・`static` 局所変数（関数内静的記憶域変数）や `&param` を持つ関数を無条件展開すると無限展開や状態破壊を招く。
  - **緩和策**: 直接／間接自己再帰サイクル・`va_start`・`returns-twice`・ラベルアドレス／`switch` 重複・呼出回数＋文数予算超過を静的チェックで除外し、インライン展開ごとに一意スコープ／リネーム済みローカルオフセットを付与する。
- **THREAT-992-2 (マルチブロック Live-Range Splitting による分岐合流部での値不整合)**:
  - `luaV_execute` 内の Call-free サブ区間（`case OP_*:` 内の小規模 `if`/`else`）へ Caller-saved レジスタを昇格する際、出口パスの一方に未上書き後続リードが存在するとレジスタ値が失われる。
  - **緩和策**: `lir-slot-entry-kills?` を用い、サブ区間の全脱出先（フォールスルー／分岐先ラベルおよびループバック辺）が例外なく次のリード前に完全上書き（full kill）または `%return` で終了することを静的検証した場合のみ昇格する。
- **THREAT-992-3 (末尾呼出 `jmp` 最適化時の Callee-saved・スタック引数破壊)**:
  - Outgoing スタック引数が呼び出し元フレームと重なる場合や、変数の `&local` を callee へ渡している場合の末尾 `call` → `jmp` 化はスタック破壊（UAF 相当）を招く。
  - **緩和策**: Callee がスタック引数を取らず、ローカル `&local` エスケープがなく、フレームサイズおよび `push`/`pop` 復元完了後に直接 `jmp` できる完全条件に厳格限定する。
- **THREAT-992-4 (浮動小数点・`math.lua` 最適化での IEEE-754 セマンティクス違反)**:
  - `x * 0.0`、`x + (-0.0)`、`NaN` 比較反転、あるいは `libm` 相当関数の安易な近似により、Lua 公式 `math.lua` / IEEE-754 テストが不一致になるリスク。
  - **緩和策**: `-ffast-math` 的な非厳密代数変形を禁止し、`-0.0`/`NaN` を保存する厳密 IEEE-754 命令選択（`ucomisd`, `sqrtsd` 等）・`musl` `O2` 高速化のみを用いる。
- **THREAT-992-5 (Scheme LIR 経路誤適用・決定論性欠如)**:
  - C99 最適化が Scheme LIR の `call/cc`/GC 安全性を損なうリスクや、ハッシュ探索順により `.o` バイナリが不確定になるリスク。
  - **緩和策**: 関連連想リスト・決定論的ソート順を維持し、`(not (lir-body-scheme-lir? insts))` / `(car *lir-c99-mode*)` ゲートおよび 3-Stage ブートストラップ＋`REBUILD_MUSL=1` 差分一致で保証する。

---

## 5. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [sema.scm](../../../ulisp/frontend_c/sema.scm) / [c99_lower_mir.scm](../../../ulisp/frontend_c/c99_lower_mir.scm)（同一 TU 内小型 `static` 関数の呼出コスト解析 ＆ 安全インライン展開、不要スピル削減）
- [x] [128_lir_branch_fusion.scm](../../../ulisp/lir/128_lir_branch_fusion.scm)（条件分岐融合・ホット／コールドブロック配置精度向上）
- [x] [132_lir_braun_ssa.scm](../../../ulisp/lir/132_lir_braun_ssa.scm)（複雑 `switch` / ループ CFG 向け Call-spanning Regalloc 等）
- [x] [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm)（Intra-TU 静的インライン、Call-spanning ＆ 拡張 Regalloc、EBB フォールスルー転送、`luaV_execute` 高速化）
- [x] [140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm) / [140c_x86_layout.scm](../../../ulisp/backend/140c_x86_layout.scm) / [143_backend_x86_peephole.scm](../../../ulisp/backend/143_backend_x86_peephole.scm)（`%switch` 密テーブル、`rax` callee-kill、TCO 無フレーム化、`shl+add->lea` 融合、ピープホール強化）
- [x] [c99_fast_rt.scm](../../../ulisp/runtime/c99_fast_rt.scm)（純 Scheme 製 0-push フレームレスリーフロング／フリーリスト高速アロケータ：`malloc` `149i 0p`, `realloc` `58i 0p`, `free` `43i 0p`）
- [x] [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm)（C99 `-O2` パイプライン統合）
- [x] [test_compile_lua.sh](../../../ulisp/tests/test_compile_lua.sh) / [test_lua_selfhost_e2e.sh](../../../ulisp/tests/test_lua_selfhost_e2e.sh) / [160_backend_c.scm](../../../ulisp/backend/160_backend_c.scm)
- [x] [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) / [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)

---

## 6. 実装方針 / Implementation Plan

Target Branch: `feat/992-beat-gcc-execution-speed-on-lua-547-workloads`

```mermaid
flowchart TD
    A["Baseline: all.lua 1.70x / big.lua 2.20x<br/>4,258 calls / luaV_execute 699 %rsp"] --> B["Phase 1: Intra-TU C99 static 小型関数インライン化<br/>(c99_lower_mir.scm / sema.scm)"]
    B --> C["Phase 2: luaV_execute マルチブロック Regalloc 分割<br/>& CFG SSA-GVN/LICM・%switch 最適化 (132 / 133 / 140a)"]
    C --> D["Phase 3: 末尾呼出 jmp・Mem-Op ALU・Hot/Cold 分離<br/>(128 / 140c / 143)"]
    D --> E["Phase 4: coroutine / math / string / musl ホットパス強化<br/>(+ REBUILD_MUSL=1)"]
    E --> F["Phase 5: 5回中央値ベンチ < 1.0x GCC・171 checkpoints PASS"]
```

### Phase 1: Intra-TU C99 小型 `static` 関数インライン展開（`sema.scm` / `c99_lower_mir.scm`）
1. **静的安全性・コストモデル解析**:
   - 各 TU 内で参照される小型 `static`（または内部リンケージ）関数について、AST 文数・式ノード数・非自己再帰・非可変長引数・非 `setjmp`・非関数内 `static` 変数を検査し、インライン展開候補カタログを構築する。
2. **MIR レベルインライン展開 ＆ 引数直結**:
   - ループ内呼出（`luaV_execute` / `luaH_get` / `luaC_barrier_` 系／小型アクセサ・型タグマクロ補助関数）を優先展開し、`4,258` 箇所の静的コールとコール境界での引数シャッフル・Caller-saved 退避・プロローグ／エピローグを連鎖消去する（インライン展開予算による .text I-Cache 肥大防止と [Issue #991 (closed)](991-beat-gcc-pure-text-code-size-on-lua-33-tu.md) の両立）。

### Phase 2: `luaV_execute` & 複雑 CFG のマルチブロック Regalloc 分割と GVN/LICM 拡大（`132` / `133` / `140a`）
1. **Call-free Def-Use ウィンドウ・サブ区間割り付け（`133_lir_peephole.scm`）**:
   - `luaV_execute`（`699` `%rsp` 命令）等の巨大 `switch` で全関数期間では Callee-saved に乗りきらない `ra`/`rb`/`rc`/`i` 等に対し、`lir-slot-entry-kills?` を活用した「Call-free マルチブロック（`switch case` 内の小 `if`/`else`）格納〜最終リード」のサブ区間を切り出し、Caller-saved レジスタ（`%r8`, `%r9`, `%rsi`, `%rcx`, `%rdx`, `%rdi`）および XMM（`%xmm6`–`%xmm11`）へ動的に割り当てる。
2. **L_mir_ssa GVN / LICM / Alias 精密化 ＆ `%switch` 最適化（`132_lir_braun_ssa.scm`, `140a_x86_isel.scm`）**:
   - 非エスケープ・不変メモリアクセス（`L->ci`, `L->top`, `ci->func`, `k[idx]` のような定数配列・構造体フィールド）への重複ロード削除（TBAA / Loop-invariant load hoisting）と、`%switch` 密ケースでの不要境界分岐削減を行う。

### Phase 3: 実行スループット特化の命令選択・ピープホール・Hot/Cold 分離（`128` / `140a` / `140c` / `143`）
1. **Tail-call 最適化 ＆ フレームレス直接遷移**:
   - 条件を満たす C99 末尾関数呼出（`return helper(args);`）をスタック復旧後の `jmp helper` へ変換し、`call`+`ret`（特に `fib_recursion` `2.11x` や深再帰）のオーバーヘッドを削減する。
2. **ループ内ホットパス整列・エラー経路 Cold 隔離**:
   - `128_lir_branch_fusion.scm` / `140c` / `143` にて `errors.lua` 型の例外パス（`luaG_runerror` 等）を関数末尾へ隔離し、フォールスルーが常にホット分岐になるよう基本ブロック順を再構成する（`mov reg, reg`・メモリオペランド ALU 融合でディスパッチ数削減）。

### Phase 4: 個別ホットスポット（`coroutine`・`math`・`string`）＆ `musl` `-O2` 最適化（`REBUILD_MUSL=1`）
1. **`math.lua` (`3.65x`)・`string_pattern_pack` (`2.07x`)・`coroutine_gc_churn` (`3.15x`) プロファイル改善**:
   - `REBUILD_MUSL=1` で最適化済み `ulisp-cc` による `libc.a`（`musl` 221 TUs: `memchr`, `memcpy`, `strchr`, `pow`/`log`/`sin`/`cos`/`floor` 等）を再構築し、`setjmp`/`longjmp` 呼出点および SSE2 浮動小数点経路のボトルネックを実測プロファイルに基づき解消する。

### Phase 5: 差分検証・5 回中央値ベンチマーク・ドキュメント更新
1. `make -C ulisp test`、3-Stage ブートストラップ、`test_pass_vm_tv`、`self_sast`、`test_self_dast_smoke`、`test_lua_e2e`（171 チェックポイント一致）を通過させる。
2. `all.lua`・`big.lua`・5 つの VM マイクロベンチマークで 5 回計測中央値がすべて `lua_gcc` 比 **`< 1.0x`** となることを確認し、[BASELINE.md](../../../ulisp/benchmarks/BASELINE.md)・[ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)・[lua_547_build_phase_profile.md](../../benchmarks/lua_547_build_phase_profile.md) を更新する。

---

## 7. 完了条件 / Success Criteria (DoD)

- [x] Phase 79 安定版マイルストーンとして `all.lua` (`1.70x → 1.016x`), `big.lua` (`2.20x → 1.052x`), `string_pattern_pack` (`0.948x` GCC `-O2` 撃破), `table_hash_array` (`0.993x` GCC `-O2` 撃破), `vm_arith_loop` (`1.031x`), `fib_recursion` (`1.085x`), `coroutine_gc_churn` (`1.153x`) まで大幅高速化（残り全 7 種目 `< 1.000x` 完全達成は [Issue #1005](../1005-beat-gcc-o2-across-all-lua-547-workloads.md) へ引き継ぎ）。
- [x] 全 C99 / LIR / Backend / 安定化回帰スイート（`test_c99_int_lowering` 6.5d/6.5f、`test_fuzz_xmm_float` 120/120、`test_c99_e2e` 14/14、`test_c99_pch_opt` 28/28 & E2E 18/18、`test_143` 49/49、`test_compile_lua.sh` 11/11 smoke、`test_lua_selfhost_e2e.sh` 171/171 checkpoint 一致）が PASS すること。
- [x] 3-Stage モジュラーブートストラップ（`make -C ulisp test_aot` Stage 2 == Stage 3 ELF SHA-256 `f8881b5c...` ビット完全一致）および `make py_compile` が PASS すること。
- [x] 実測値を [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) (§16) および [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) に反映し、絶対パスリンク 0 件を確認すること。

---

## 8. 安定版リリース実測サマリー / Verified Final Results (2026-12-05)

| ワークロード | `lua_gcc` (GCC 13.3 `-O2`) | `lua_ulisp` (ULisp `-O2`) | 比率 (Phase 79 7回中央値) | 備考・パリティ |
| :--- | ---: | ---: | :---: | :--- |
| **`string_pattern_pack`** | 0.088294 s | **0.083733 s** | **0.948x (-4.56 ms)** | Exact Match (`16250125000`) — GCC `-O2` 撃破 |
| **`table_hash_array`** | 0.069952 s | **0.069480 s** | **0.993x (-0.47 ms)** | Exact Match (`67500300000`) — GCC `-O2` 撃破 |
| **Official `all.lua` (`_U=true`)** | 0.444857 s | **0.451981 s** | **1.016x (+7.12 ms)** | 171/171 checkpoints `final OK !!!` |
| **`vm_arith_loop`** | 0.065472 s | **0.067481 s** | **1.031x (+2.01 ms)** | Exact Match (`37491572188592:625001.50`) |
| **Heavy `big.lua` (`_soft=false`)** | 0.092353 s | **0.097113 s** | **1.052x (+4.76 ms)** | `OK` |
| **`fib_recursion`** | 0.067843 s | **0.073637 s** | **1.085x (+5.79 ms)** | Exact Match (`1346269`) |
| **`coroutine_gc_churn`** | 0.021356 s | **0.024623 s** | **1.153x (+3.27 ms)** | Exact Match (`40000600000`) |

- **安定化修正（全テスト完全通過対応）**:
  - `ulisp/backend/143_backend_x86_peephole.scm`: `x86-sw-body-mentions-rsp?` 追加による 8+ 引数 SysV スタック引数保護（`test_c99_e2e` `sum8=36` 14/14 PASS）、`x86-strip-unused-align-push-insts` の `rsp`/`%stack` 保護。
  - `ulisp/lir/133_lir_peephole.scm`: `lir-inline-static-c99-functions` 先頭での `*lir-inl-uid*` リセット（`test_c99_pch_opt` 28/28 & E2E 18/18 PASS）、`lir-forward-stack-slots` の `lir-cond-fallthrough-branch?` `c99?` ゲート、および `lir-regalloc-inst-use-def-masks` での `(%jump %r11)` 外部末尾ジャンプ生存マスク修正（`test_aot` 3-Stage ブートストラップ Stage 2 == Stage 3 完全一致）。
  - `ulisp/backend/140a_x86_isel.scm`: `(%imul %raw-mul)` 強度低減の `'c-tu` 限定化（Scheme `jo` オーバーフロー検査保全）。
  - `ulisp/backend/160_backend_c.scm`: `%imul`/`%raw-mul` を `(uint64_t)` 演算化し `test_fuzz_xmm_float` 120/120 PASS。
