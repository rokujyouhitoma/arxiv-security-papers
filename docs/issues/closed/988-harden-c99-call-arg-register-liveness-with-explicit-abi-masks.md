---
ID: 988
種別: Bug
優先度: High
ステータス: Closed
---

# [BUG/SEC] C99 呼び出し引数レジスタ生存解析の欠落（luaL_loadbufferx %rdi 上書き）に対する回帰テスト追加と明示的 ABI 引数マスクの恒久化 (ID: 988)

## 1. 概要 / Summary
Step 3（Issues `#983`/`#973`/`#976`）の C99 レジスタ割り付け強化過程において、`ulisp/lir/133_lir_peephole.scm` の `lir-regalloc-compute-global-reg-masks` および `lir-regalloc-local-segments` が追跡していた `def-since-reset` に関数入口パラメータおよび SysV AMD64 C ABI 引数プレフィックス閉包とフォールスルーラベル越え伝播が欠落していたため、`lua_ulisp` 実行時 SIGSEGV（exit 139）および `--sanitize-bounds` 版 Lua 実行時トラップ（exit 134）が発生した。

応急対処はコミット `add0f188d` で投入済みであるが、命令列走査ヒューリスティック（`def-since-reset` / `*lir-c99-fn-entry-arg-mask*` / `lir-regalloc-c99-arg-prefix-mask`）に依存し続けており、また 1〜2 引数呼び出し前に一時計算で `%r8`/`%r9` へ書き込んだだけでも全 5〜6 本の引数レジスタが生存扱いになる過剰保守性（および将来の CFG 再編・インライン展開での再発リスク）が残っている。本 Issue では `c99_lower_abi.scm` 等の C99 ローワリング側から各 LIR call 命令へ**厳密な ABI 引数メタデータ（第 5 オペランド `abi_info`）**を明示付与し、LIR 言語定義・検証器・Pass 133 全体で単一情報源化する恒久対策と専用回帰テストを実施する。

### 再現手順 / Steps to Reproduce
1. `add0f188d` 以前の状態で `bash ulisp/tests/test_compile_lua.sh` を実行すると、`lua_ulisp -e "print(1+2)"` が `luaD_protectedparser` 内（`0x40acb1: mov 0xb0(%rdi),%eax`、`rdi=0`）で SIGSEGV（exit 139）する。
2. 同様に `bash ulisp/tests/test_c99_bounds_sanitizer.sh` の Group 3（`--sanitize-bounds` 付き Lua 5.4.7 + `all.lua`）を実行すると、`.L_san_ok` フォールスルーラベルで `def-since-reset` が `0` にリセットされ、exit 134 で異常終了する。

### 再現環境 / Environment
- OS / Env: Linux x86-64（ネイティブ `ulisp-cc` および Gauche ランナー双方で再現）
- File: `ulisp/lir/133_lir_peephole.scm`, `ulisp/frontend_c/c99_lower_abi.scm`, `ulisp/lir/lir_lang.scm`, `ulisp/lir/lir_verifier.scm`

---

## 2. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [c99_lower_abi.scm](../../../ulisp/frontend_c/c99_lower_abi.scm) — `all-scalar-reg-args?`（L358–L369）および汎用経路（L456–L466）の `%direct-call` / `%c-call` / `%call-indirect` へ第 5 オペランド `abi_info` を付与
- [x] [c99_lower_mir.scm](../../../ulisp/frontend_c/c99_lower_mir.scm) — `%c99-san-emit-trap-block!`（L1075: `(%direct-call __ulisp_san_trap 0 #f 2)`）への明示 `abi_info` 付与
- [x] [lower_to_lir.scm](../../../ulisp/frontend_c/lower_to_lir.scm) — C99 `main` 呼出サイト（L657: `(%direct-call main 8 #f 2)`）への明示 `abi_info` 付与
- [x] [lir_lang.scm](../../../ulisp/lir/lir_lang.scm) — `L_lir_core` および `L_lir_mach` の `%c-call` / `%call-foreign` / `%call-indirect` / `%direct-call` に対する第 5 オペランド `abi_info` 構文追加
- [x] [lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm) — 5 オペランド call 命令の妥当性検証（`0 <= abi_info <= 22` かつ `(modulo abi_info 16) <= 6`）追加
- [x] [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm) — `lir-regalloc-call-arg-use-mask`・`%lir-opt-inst-step-backward` での明示 `abi_info` 参照化、`def-since-reset` / `*lir-c99-fn-entry-arg-mask*` / `lir-regalloc-c99-arg-prefix-mask` の撤去
- [x] [test_133_lir_peephole.scm](../../../ulisp/tests/passes/test_133_lir_peephole.scm) — 回帰テスト（グループ `#27`）追加（入口 `%rdi` 素通し、1 引数呼び出し、サニタイズ分岐、内部可変長引数 `%rax` 保存）
- [x] [test_c99_int_lowering.scm](../../../ulisp/tests/test_c99_int_lowering.scm) — Test `6.5c`〜`6.5f`（#936 `%al` 省略検査）を 5 オペランド `%c-call`（`al_val = #f` / `xmm_cnt` + `abi_info`）仕様へ整合更新
- [x] [test_c99_bounds_sanitizer.sh](../../../ulisp/tests/test_c99_bounds_sanitizer.sh) — `ULISP_CC_BIN` 並列シャードのサブシェル末尾 `&&` 偽戻り値（`SHARD_CLI` 空時 exit 1）を `if ...; then ...; fi` へ修正し Group 3 `--sanitize-bounds` 版 Lua 5.4.7 + `all.lua` E2E 検証を実施

---

## 3. 根本原因分析 (RCA) & セキュリティ要件 / Root Cause Analysis & Security Considerations
1. **入口パラメータ素通し欠落（CWE-476 NULL Pointer Dereference / CWE-682 Incorrect Calculation）**:
   `luaL_loadbufferx` のように関数入口で受け取った第 1 引数 `L`（`%rdi`）がそのまま後続の `%c-call`（`lua_load`）へ引き渡され、`133d` + `133e` によって `-32(%rsp)` への退避・再ロードが除去された場合、呼び出し直前ブロック内に `%rdi` への明示的な定義命令が存在しない。結果として Pass 133f が `%rdi` を死んでいる一時レジスタと誤認し `(%mov %rdi %r8)`（`mode = NULL`）で上書きした。
2. **制御フローラベル越えのリセット欠落**:
   `--sanitize-bounds` の `%c99-san-check-call!` が引数ロードと call の間に境界チェック分岐・`.L_san_ok_...` ラベルを挿入すると、ヒューリスティック走査はラベルや前段ブロック終端で引数定義状態を失う危険がある。
3. **過剰保守によるレジスタ圧迫**:
   現在のプレフィックス閉包は、1〜2 引数呼び出しの前に `%r8`/`%r9` をスクラッチ使用しただけでも全 5〜6 引数レジスタ（`63`）を生きた扱いとし、無用なスタックスピルを誘発する。さらに `%lir-opt-inst-step-backward` はハードコードされた `486`（`rcx/rdx/rsi/rdi/r8/r9`）で全引数レジスタを強制生存させており、不要レジスタの DCE や精密解析を阻害している。
4. **脅威分析と対策（Threat Mitigation）**:
   - **脅威**: C99 インライン展開・コード移動・ループ不変コード移動（#990/#992）によって call 引数設定と call 本体間にブロック分割や命令再配置が起きた場合、ヒューリスティック解析が再び引数レジスタや内部 varargs の `%rax` (`AL`) を死滅扱いし、NULL デリファレンスや任意ポインタ破壊を招く恐れがある。
   - **緩和策**: 各 call 命令自体に整数 `abi_info = (+ gpr_argc (if al_live? 16 0))`（`gpr_argc` は `0..6`、bit `16` は内部 varargs `%direct-call` での `%rax` (`AL`) 生存フラグ）を第 5 オペランドとして直接埋め込み、5 オペランド未満の旧形式・Scheme LIR 形式では従来通り安全側の全引数マスク（`63` / `486`）へフォールバックする。なお、後段のバックエンド（[140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm)・[150_backend_aarch64.scm](../../../ulisp/backend/150_backend_aarch64.scm)・[160_backend_c.scm](../../../ulisp/backend/160_backend_c.scm)・[lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm)・`lir-apply-slot-remap-and-shrink-calls`）はいずれも第 3・第 4 要素までしか参照しないため、第 5 要素の追加は後方互換である。

---

## 4. 暫定対処と恒久対策 / Workaround & Permanent Fix
* **暫定対処 (Workaround)**: コミット `add0f188d` にて `*lir-c99-fn-entry-arg-mask*`、`lir-regalloc-c99-arg-prefix-mask`、および無条件終端・呼び出し以外でのフォールスルー `def-since-reset` 引継ぎを導入し、`test_compile_lua.sh`（11/11）および `test_c99_bounds_sanitizer.sh`（20/20）を復旧済み。
* **恒久対策 (Permanent Fix)**: C99 ローワリングから全 `%direct-call` / `%c-call` / `%call-indirect` 命令に第 5 オペランド `abi_info` を出力し、LIR 検証器・`lir-regalloc-call-arg-use-mask`・`%lir-opt-inst-step-backward` が明示的 ABI マスクのみを参照するように統合した上で、命令列順の `def-since-reset` 近似を廃止する。

---

## 5. 実装方針 / Implementation Plan
Target Branch: `fix/988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks`

1. **LIR 文法・検証器の 5 オペランド call 対応**:
   - `ulisp/lir/lir_lang.scm` の `L_lir_core`（L90–L101）および `L_lir_mach`（L342–L353）に以下の 5 オペランド構文を追加する:
     - `(%c-call fn_name shift al_val abi_info)`
     - `(%call-foreign fn_name shift al_val abi_info)`
     - `(%call-indirect reg shift al_val abi_info)`
     - `(%direct-call lbl shift sp_lbl abi_info)`
   - `ulisp/lir/lir_verifier.scm`（L441–L475）で第 5 オペランドが存在する場合は非負整数 `n` かつ `(and (>= n 0) (<= n 22) (<= (modulo n 16) 6))` であることを検証する（第 4 オペランドは `#f` / 整数 / シンボル / 文字列の既存仕様を維持）。
2. **C99 フロントエンドの明示 `abi_info` 生成**:
   - `ulisp/frontend_c/c99_lower_abi.scm`:
     - 高速パス（L358–L369）では既計算の `gpr-arg-cnt`（上限 `6`）を用い、内部 `%direct-call` で `needs-al?` が `#t` の場合のみ `(+ (min 6 gpr-arg-cnt) 16)`、それ以外は `(min 6 gpr-arg-cnt)` を第 5 オペランドとして出力する（第 4 オペランドが無い `%direct-call` / 非 varargs `%c-call` には `#f` を第 4 要素に挿入）。
     - 汎用パス（L456–L466）では `param-plans` 内の全 `regs` `'gpr` チャンク数と `sret` の暗黙 `%rdi`（`+1`）を合算した `total-gpr-argc = (min 6 ...)` を計算し、同様に第 5 オペランドを付与する。
   - `ulisp/frontend_c/lower_to_lir.scm`（L657）を `(%direct-call main 8 #f 2)` へ更新する。
   - `ulisp/frontend_c/c99_lower_mir.scm`（L1075）を `(%direct-call __ulisp_san_trap 0 #f 2)` へ更新する。
3. **Pass 133 生存解析・DCE からのヒューリスティック撤廃**:
   - `ulisp/lir/133_lir_peephole.scm`:
     - `lir-regalloc-call-arg-use-mask`（L2679–L2723）の先頭で `(and (>= (length inst) 5) (integer? (list-ref inst 4)))` を判定し、ヒット時は `(bitwise-ior (lir-regalloc-argc->mask (bitwise-and (list-ref inst 4) 15)) aarch64-rax)`（および `%call-indirect` 自身の `(cadr inst)` ビット・内部 varargs の `%rax`）を返す。
     - `%lir-opt-inst-step-backward`（L3925–L3931）の `%c-call %call-foreign %direct-call %call-indirect` 分岐で、第 5 オペランドがあれば `abi_info` から `%lir-opt-gpr-bit` 対応の厳密な `live-mask`（`argc` 分の `%rdi..%r9` と bit `16` 設定時の `%rax = 1`）を算出し、5 オペランド未満のみ従来の `486` へフォールバックする。
     - `%lir-transform-fn-body` の `*lir-c99-fn-entry-arg-mask*` 更新、および `lir-regalloc-compute-global-reg-masks` / `lir-regalloc-local-segments` の `def-since-reset` と `lir-regalloc-c99-arg-prefix-mask` を撤去し、グローバル・ローカル双方が単純かつ健全に `(car ud)` のみを参照するよう簡素化する。
4. **回帰単体テストの追加**:
   - `ulisp/tests/passes/test_133_lir_peephole.scm` に以下 4 ケースの単体テストを追加する:
     1. `luaL_loadbufferx` 型回帰テスト: `%rdi` 素通し ＋ `%r8` 計算後に `(%c-call "lua_load" 40 #f 5)` があるケースで `%rdi` が保護されること。
     2. 1 引数精密マスクテスト: `%r8`/`%r9` 書込み後に `(%c-call "one_arg" 16 #f 1)` があるケースで `%rsi`/`%rdx`/`%rcx`/`%r8`/`%r9` がスピル昇格に利用可能であること。
     3. サニタイズ分岐越えテスト: `%rdi`/`%rsi`/`%rdx` 準備と `(%c-call "checked" 16 #f 3)` の間に `%jump-cond` ＋ `.L_san_ok` ラベルがあっても全 3 引数レジスタが保存されること。
     4. 内部 varargs `%rax` 保存テスト: `(%mov %rax 2)` に続く `(%direct-call varfn 16 #f 18)` で `%lir-opt-inst-step-backward` / `133g` が `%mov %rax 2` を DCE 除去しないこと。

---

## 6. 完了条件 / Success Criteria (DoD)
- [x] `ulisp/lir/lir_lang.scm`・`lir_verifier.scm`・`frontend_c/c99_lower_*.scm`・`lir/133_lir_peephole.scm` が第 5 オペランド `abi_info` で統一され、`def-since-reset` ヒューリスティックが完全に撤廃されていること。
- [x] `make -C ulisp lint_sexpr test_passes test_pass_manager test_lir_verifier`（`test_133_lir_peephole.scm` 新規テストグループ `#27` 含む）が PASS すること。
- [x] `make -C ulisp bootstrap && make -C ulisp -B bin/ulisp-cc` が Stage 2 == Stage 3 ビット完全一致で成功すること。
- [x] `make -C ulisp test`、`make -C ulisp test_ulisp_cc_native`、`bash ulisp/tests/test_compile_lua.sh`、`bash ulisp/tests/test_c99_bounds_sanitizer.sh`、`bash ulisp/tests/test_lua_selfhost_e2e.sh` がすべて PASS すること。
- [x] 修正後の Lua 5.4.7 33 TU `.o` の `%rsp` 命令数が既存の `11,559` 命令以下を維持・改善すること（実測 **`11,406`** 命令・**`-46.3%`**、`lua_ulisp` **`384,016 B`**）。

---

## 7. 検証結果・実測サマリー / Verification Summary
- **単体・検証器スイート**: `lint_sexpr`, `test_passes`, `test_pass_manager` (194/194), `test_braun_ssa_arbitrary_cfg` (74/74), `test_pass_manager_cache_invalidation` (85/85), `test_lir_verifier` (57/57), `test_c99_int_lowering` (72/72) が全件 PASS。
- **セルフホスティング・ネイティブ検証**: `make -C ulisp bootstrap` で Stage 2 / Stage 3 全 5 モジュールがビット完全一致、`make -C ulisp test_ulisp_cc_native` で `gosh` と `bin/ulisp-cc` の全 33 Lua `.o` + Pass 144 静的 ELF が SHA-256 完全一致。
- **E2E 検証**: `test_compile_lua.sh` (11/11 PASS)、`test_c99_bounds_sanitizer.sh` (20/20 PASS incl. Group 3 `--sanitize-bounds` Lua `all.lua`)、`test_lua_selfhost_e2e.sh` (ALL PASS)、`make -C ulisp test` (Phase 1–7 全 PASS)。
- **Lua 5.4.7 33 TU 実測効果**: `size -B` `.text` **`227,623 → 224,729 B`**（純 `.text` **`213,342 B`**）、`%rsp` 総参照 **`11,559 → 11,406`**（`lvm.o` `1,336 → 1,196`）、静的 ELF `lua_ulisp` **`388,112 → 384,016 B`**（詳細: [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) §12 / [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md)）。
