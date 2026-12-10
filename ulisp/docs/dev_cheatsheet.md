# ULisp AI・開発者クイックリファレンス (`dev_cheatsheet.md`)

本ドキュメントは、ULisp の修正・ビルド・テスト・デバッグ・ベンチマーク計測を最短手数で行うための 1 枚完結リファレンスである。正典ルールは [AGENTS.md](../../.agents/AGENTS.md)、ターゲット定義の正は [Makefile](../Makefile) を参照すること。

---

## 1. ホスト Scheme 実行コマンド (`RUN_SCHEME`)

[Makefile](../Makefile) で定義されるホスト Scheme 実行コマンドは次の通り。

```bash
# Gauche が利用可能な場合 (USE_GOSH=1, デフォルト)
gosh -usrfi.9 -ugauche.uvector -ugauche.process -uscheme.file -uscheme.bitwise -uscheme.process-context -I ulisp -I . <script.scm>

# ILisp フォールバックを使う場合 (ulisp/ ディレクトリで実行)
make -C ulisp USE_GOSH=0 <target>
# 直接実行:
PYTHONPATH=. python3 -m ilisp <script.scm>
```

> [!NOTE]
> `compiler.scm` を `gosh` で直接起動する場合は、ネイティブ専用 `sys-open` 回避のため `--nostdlib` を付け、入出力は標準入力・標準出力（`>` / `<`）を使うこと（`-o <file>` や自動 stdlib 探索はネイティブバイナリ `./bin/ulisp-boot` 向け）。

---

## 2. モジュール別ビルド依存と所要時間マップ

Issue #1080 による巨大モジュール分割後の `MODULAR_MODULES`（14 モジュール、[Makefile](../Makefile)）と主要成果物の対応表を示す。

| モジュール / 成果物 | 主な対応ソース (`ulisp/`) | ビルド／検証コマンド | 所要時間目安 |
| --- | --- | --- | --- |
| `compiler.scm` | `$(PASSES)` 全連結 | `make -C ulisp compiler` | 〜1 秒 |
| `build/c_driver_runner.scm` | `compiler_passes` + `lir_interpreter` + `C99_FRONTEND_SOURCES` + `driver/c_driver.scm` | `make -C ulisp build/c_driver_runner.scm` | 〜1 秒 |
| `compiler_base_core` | `compiler/helpers.scm`, `nanopass*.scm`, `sast.scm`, `lir_semantics.scm` 等 | `make -C ulisp -j4 bin/ulisp-cc` | — |
| `compiler_base_proof` | `lib/ulisp/proof/*.scm`, `axiom/**/*.scm`, `proof_verifier.scm`, `pass_manager.scm` | `make -C ulisp -j4 bin/ulisp-cc` | — |
| `compiler_base_runtime` | `dataflow.scm`, `eval_in_language.scm`, `workbench/*.scm`, `sbi.scm` 等 | `make -C ulisp -j4 bin/ulisp-cc` | — |
| `frontend_desugar_passes` | `frontend/frontend_lang.scm` 〜 `040_analysis.scm`, `pass_inject_safepoints.scm` | `make -C ulisp -j4 bin/ulisp-cc` | — |
| `frontend_opt_passes` | `frontend/050_cp0.scm` 〜 `frontend/120_alias_escape.scm` | `make -C ulisp -j4 bin/ulisp-cc` | — |
| `lir_passes` | `lir/lir_lang.scm` 〜 `lir/131_lir_safepoint.scm` | `make -C ulisp -j4 bin/ulisp-cc` | — |
| `lir_ssa_passes` | `lir/132a..c_*.scm`, `lir/132_lir_braun_ssa.scm`, `lir/133a_lir_window_dse.scm` | `make -C ulisp -j4 bin/ulisp-cc` | — |
| `lir_peep_passes` | `lir/133b_lir_liveness_forward.scm`, `lir/133c_lir_regalloc.scm` | `make -C ulisp -j4 bin/ulisp-cc` | — |
| `lir_c99_opt_passes` | `lir/133d_lir_c99_opt.scm`, `lir/133_lir_peephole.scm` | `make -C ulisp -j4 bin/ulisp-cc` | — |
| `backend_x86_codegen` | `backend/backend_lang.scm`, `backend/140a`〜`142_backend_x86_freestanding.scm` | `make -C ulisp -j4 bin/ulisp-cc` | — |
| `backend_x86_peephole` | `backend/143a`〜`143_backend_x86_peephole.scm` | `make -C ulisp -j4 bin/ulisp-cc` | — |
| `backend_x86_elf` | `backend/elf64_builder.scm`, `144a_x86_assembler.scm`, `144_backend_x86_elf.scm` | `make -C ulisp -j4 bin/ulisp-cc` | — |
| `backend_multi_tools` | `backend/150_backend_aarch64.scm`, `160_backend_c.scm`, `tools/*.scm` | `make -C ulisp -j4 bin/ulisp-cc` | — |
| `compiler_driver` | `compiler/driver.scm` | `make -C ulisp -j4 bootstrap_verify_modular` | — |
| `bin/ulisp-cc` | `$(C_DRIVER_OBJS)`（上記 + `c99_vm` / `c99_frontend` / `c99_driver`） | `make -C ulisp -j4 ulisp-cc` | 数分〜（変更モジュールのみ再コンパイル） |
| `bin/ulisp-boot` | 3-Stage モジュラー不動点検証済みネイティブバイナリ | `make -C ulisp -j4 bootstrap_verify_modular` | 全再ビルド時 〜20〜30 分（`stage2 == stage3` 検証含む） |

---

## 3. `musl` / Lua 5.4.7 ビルド・ベンチマーク手順

[test_compile_musl.sh](../tests/test_compile_musl.sh) / [test_compile_lua.sh](../tests/test_compile_lua.sh) / [test_lua_selfhost_e2e.sh](../tests/test_lua_selfhost_e2e.sh) の制御変数と `make` ターゲットは次の通り。

```bash
# 1. musl-1.2.5 単体ビルド＆テスト（キャッシュ有効時は差分なしなら高速）
make -C ulisp compile_musl
# ネイティブ ulisp-cc を指定し、全 .o を強制再ビルドする場合:
ULISP_CC_BIN=bin/ulisp-cc REBUILD_MUSL=1 make -C ulisp compile_musl

# 2. Lua 5.4.7 (33 TU) ビルド（依存: compile_musl）
ULISP_CC_BIN=bin/ulisp-cc make -C ulisp compile_lua

# 3. Lua 5.4.7 セルフホスト E2E テスト（GCC -O2 比較含む）
ULISP_CC_BIN=bin/ulisp-cc REBUILD_LUA=1 make -C ulisp test_lua_e2e

# 4. Lua ビルドフェーズ別プロファイリング
make -C ulisp profile_lua
```

| 環境変数 | 既定値 | 役割 |
| --- | --- | --- |
| `ULISP_CC_BIN` | 未設定（`build/c_driver_runner.scm` 経由で実行） | 実行ファイル（例：`bin/ulisp-cc`）を指定するとネイティブ C99 ドライバで高速コンパイル |
| `REBUILD_MUSL` | `0` | `1` で `build/musl_build/` キャッシュを無視して `musl-1.2.5` 全 TU と `c99_fast_rt` を再ビルド |
| `REBUILD_LUA` | `0` | `1` で `test_lua_e2e` 実行時に `lua_ulisp` / `lua_gcc` を強制再ビルド |

---

## 4. C99 最適化とセルフホスト制約チェックリスト

1. **C99 専用最適化の厳格なゲーティング（Scheme モード汚染防止）**:
   - `ulisp/lir/`（[133d_lir_c99_opt.scm](../lir/133d_lir_c99_opt.scm), [133_lir_peephole.scm](../lir/133_lir_peephole.scm) 等）では、必ず `(not (lir-body-scheme-lir? insts))` または `(car *lir-c99-mode*)` でガードすること。
   - `ulisp/backend/`（`140*`, `143*`）では、C99 TU 専用変換を `(eq? (car *backend-gc-mode*) 'c-tu)` で明示ガードすること。
   - C99 最適化変更後は即座に `make -C ulisp check_scheme_no_diff` で Scheme 出力差分 0 行を確認すること。
2. **ULisp セルフホスト Scheme サブセット制約**:
   - ローカル変数への `set!` を避け、状態セル（`(cons val '())` + `set-car!`）または末尾再帰・多値・束縛返却を用いる。
   - `+`, `-`, `*`, `append` 等の可変長風プリミティブは **2 引数呼び出し**（例：`(+ a (+ b c))`、`append` 入れ子）で記述する。
   - 特定関数名（例：`sum8` 等）に依存したハードコード分岐をコンパイラ本体へ書かない。
   - 全 `.scm` 変更時は `make -C ulisp test_lint_sexpr` で括弧バランスを検証し、`.md` 内の内部リンクは **相対パスのみ**（絶対パス 0 件）を使用する。

---

## 5. 診断・バイセクト・品質ゲートコマンド一覧

| 目的 | コマンド | 所要時間・備考 |
| --- | --- | --- |
| **10 秒 Scheme ゼロ差分ゲート** | `make -C ulisp check_scheme_no_diff` | ウォーム 〜8.5 秒 / コールド 〜14 秒。意図的 Scheme 変更時のみ `ALLOW_SCHEME_CODEGEN_DIFF=1` |
| **1 分 Fail-Fast 回帰スイート** | `make -C ulisp -j4 test_fast` | 約 52〜59 秒（直列約 1 分 20 秒）。Tier 1〜3 を最短で検証 |
| **フル並列テストスイート** | `make -C ulisp -j4 test` | 約 19 分 44 秒（直列比 約 3.1 倍高速）。`test_aot` 含む全スイート |
| **C99 単体・E2E コア** | `make -C ulisp test_c99_e2e` / `test_c99_pch_opt` | 各数秒〜十数秒。C99 ドライバ・PCH・`-O2` の高速検証 |
| **Nanopass 1:1 単体テスト** | `make -C ulisp test_passes` | 39 パス一括バッチ検証 |
| **Gauche 非依存・S 式・Python ゲート** | `make -C ulisp verify_zero_gauche test_lint_sexpr && make py_compile` | コミット前の必須静的ゲート |

### コンパイラ標準バイセクトオプション（`ulisp-boot` / `ulisp-cc` 共通）

```bash
# 特定パス直後の IR を stderr に出力し、対象関数のみ抽出する
bin/ulisp-cc --dump-after=lir-final --fn=sum8 -O2 -S input.c -o /tmp/out.s

# x86 Peephole 直後をダンプし、特定パスを無効化して原因切り分け（カンマ区切り可）
bin/ulisp-cc --dump-after=x86-peephole --fn=sum8 --disable-pass=x86-post-peephole,lir-peephole -O2 -S input.c -o /tmp/out.s

# Scheme モード (gosh 経由):
gosh -usrfi.9 -ugauche.uvector -ugauche.process -uscheme.file -uscheme.bitwise -uscheme.process-context -I ulisp -I . ulisp/compiler.scm --nostdlib --dump-after=lir-final --fn=sum8 < input.scm > /dev/null
```

- `--dump-after=<pass>`: パス ID、`all`、`lir-final`、`x86-peephole`、`x86-post-peephole` を指定可能（stderr 出力）。
- `--fn=<name>`: `%lir-program` / `%asm-program` / Scheme 定義列から `<name>`（`ulisp_fn_<name>` / `.L_c99_static_fn_<name>` 含む）のみ抽出。
- `--disable-pass=<pass[,...]>`: カンマ区切りで複数パス無効化（不正文字・空値は `C99-DRV-002` で拒否）。
