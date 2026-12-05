---
ID: 1000
種別: Feature
優先度: High
ステータス: Closed
完了日: 2026-12-06
---

# [FEAT/ENH] 133_lir_peephole.scm（約10,000行）の責務別分割による並列ブートストラップ律速解消 (ID: 1000)

## 1. 概要 / Summary

現在 [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm) は **9,956 行**（単一モジュール `lir_passes` として生成される `.s` は **1,145,674 行 / 23 MB**）に達している。`make -C ulisp -j4 bootstrap_verify_modular`（および Issue #999 で導入した `BOOTSTRAP_IN_MEMORY=1` 実行）において、他の 5 モジュール（`ulisp_stdlib`, `compiler_base`, `frontend_passes`, `backend_passes`, `compiler_driver`）が各ステージ **約 18〜46 秒**で一斉完了する一方、`lir_passes` 単体が **1 CPU コアで 約 15〜18 分**（Stage 2 + Stage 3 合計約 31〜34 分）を専有しており、並列ビルド時の支配的クリティカルパスとなっている。

本 Issue では：
1. `133_lir_peephole.scm` を責務別のサブファイル群（`133a`〜`133d` + 薄いファサード `133_lir_peephole.scm`）へ分割し、可読性・保守性・AI 編集時コンテキスト効率を改善する。
2. [Makefile](../../../ulisp/Makefile) の `MODULAR_MODULES` / `MODULAR_COMPILER_OBJS` / `C_DRIVER_OBJS` における `lir_passes` 単一ユニットを、複数の独立モジュラーコンパイル単位（例: `lir_core_passes`, `lir_peep_window`, `lir_regalloc_c99`）へ分割し、[module_header.scm](../../../ulisp/compiler/module_header.scm)（`build/meta/compiler_env.sbi`）でクロスモジュール参照を統合することで、`-j4` 実行時に 4 コアをフル活用して各ステージのクリティカルパスを大幅短縮する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [Issue #999 (インメモリ直結コンパイルパイプライン・`--emit-obj`・`--batch`・`BOOTSTRAP_IN_MEMORY=1`)](999-implement-in-memory-compiler-pipeline-and-batch-test-runner.md)
  - [Issue #998 (セルフホストコンパイラ省メモリ化・ビットセット生存解析・`MADV_DONTNEED`)](998-reduce-ulisp-compiler-bootstrap-memory-footprint.md)
  - [Issue #973 (`133_lir_peephole.scm` のパス分解・SSA 最適化)](973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md)
  - [Issue #968 (x86-64 バックエンド 5 分割)](968-split-x86-64-backend-and-eliminate-raw-asm-peephole-matching.md)
  - [Issue #967 (C99 フロントエンド 3 分割)](967-split-c99-lower-to-lir-into-modular-nanopasses.md)
  - [Issue #1001 (`test_fast` 1〜2分 Fail-Fast ＆ 並列実行化)](../1001-add-tiered-test-fast-and-parallel-test-execution.md)
  - [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm) / [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm) / [module_header.scm](../../../ulisp/compiler/module_header.scm) / [Makefile](../../../ulisp/Makefile)

---

## 3. 全 16 大スペシャリストエージェント統合レビュー / Governance Review

| エージェント | 担当観点 | 指摘事項・設計合意 |
| :--- | :--- | :--- |
| **Project Manager (PM)** | 全体統括・段階分割 | Phase 1（`133a`〜`133d` ファイル分割・機能不変確認）→ Phase 2（`Makefile` モジュラー分割＆`-j4` 並列化）→ Phase 3（ブートストラップ・Lua 33 TU SHA-256 ビット一致・速度実測）の順に段階検証する。 |
| **Information Security Specialist** | C99/Scheme 分離境界 | 分割後も `(not (lir-body-scheme-lir? ...))` / `(car *lir-c99-mode*)` ゲート、およびバウンズ／エスケープ検査の欠落・外部シンボル漏洩を起こさない。 |
| **Systems Architect** | モジュール境界・`.sbi` | `build/compiler_passes.scm`（連結用）と `MODULAR_MODULES`（並列 `.o` 生成用）の双方で循環依存が生じない DAG 境界を設計する。 |
| **QA Specialist** | 100% 非破壊保証 | 分割前後で `build/compiler_passes.scm` の実行意味論、`bin/ulisp-cc` による Lua 33 TU `.o` の SHA-256、および Stage 2 == Stage 3 ELF 不動点が完全一致することを検証する。 |
| **Database / Data Infra Specialist** | 共有状態・カウンタ一貫性 | `*lir-inl-uid*`、`*alloc-counter*`、`*label-counter*` 等のグローバルボックスは `module_header.scm` または単一親モジュールに保持し、二重定義を防ぐ。 |
| **Network Specialist** | リンク順序・静的シンボル | `MODULAR_MODULES` 分割に伴い `MODULAR_COMPILER_OBJS` と `C_DRIVER_OBJS` の静的リンク順序および未定義シンボル解決漏れがないことを Pass 144 `--ld` とホスト `ld` 双方で確認する。 |
| **IT Specialist (NLP & IR)** | LIR パス分割整合 | L1–678（Window/DSE）、L679–3934（Bitset Liveness/Sign-Ext/Forwarding）、L3935–7841（Linear-Scan Regalloc）、L7842–9956（Intra-TU Inliner & C99 O2 Passes）の責務境界を明確化する。 |
| **IT Strategist** | 並列クリティカルパス | 最重量モジュール（`133c` Regalloc 約 3,900 行 ＆ `133d` C99 Opt 約 2,100 行）を独立コンパイル単位に分離し、`Stage 2` / `Stage 3` `-j4` の最大遅延モジュール時間を平準化する。 |
| **IT Service Manager** | CI/ビルド保守 | `scripts/lint_sexpr.py`・`test_133`・`test_c99_pch_opt`・`test_hot_cold_block_splitting` 等の `Makefile` 明示ファイルリストを漏れなく更新する。 |
| **Embedded Systems Specialist** | ABI / x86 セマンティクス | 分割境界を越える呼出（特に Regalloc ↔ Inline/Forwarding 間）の引数の型・レジスタ保存規約が変わらないことを確認する。 |
| **Systems Auditor** | 翻訳検証 (TV) / Self-SAST | 分割後すべての `.scm` ファイルに対して `make -C ulisp self_sast`（違反 0 件）と `test_pass_vm_tv` を通過させる。 |
| **UI/UX & Docs Designer** | 台帳・ベンチマーク更新 | 分割前後のモジュール別所要時間・`-j4` 3-Stage 所要時間比較表を [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) および [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) に記録する。 |
| **Education Specialist** | ヘッダ規約の文書化 | 各分割ファイル冒頭に責務・主要エントリポイント・依存順コメントを明記する。 |
| **Software Development (SWD)** | ULisp セルフホスト規約 | ローカル `set!` 禁止、2 引数 `+`/`-`/`*`/`append` 限定、`(gauche ...)` 非依存、トップレベル `define` 定義順の厳守。 |
| **Application Specialist (APS)** | C99 Lua 性能維持 | Lua 5.4.7 33 TU の `all.lua`・`big.lua`・5 種 VM ベンチマークに一切の退行がないことを検証する。 |
| **IT Specialist (PLC)** | モジュール分割・初期化順 | モジュールロード時のトップレベル初期化順（`(!import-sbi ...)`、マクロ展開器・ランタイム構文の先行定義）による Stage 1→2→3 非決定性を排除する。 |

---

## 4. 脅威モデリングと安全性要件 / Threat Model & Safety Requirements

- **THREAT-1000-1 (モジュール境界分割によるクロスモジュール未定義シンボル / 二重定義)**:
  - `lir_passes` を複数コンパイル単位に分割した際、従来同一翻訳単位内で暗黙共有されていたヘルパ関数・グローバルボックス（`*lir-inl-uid*` 等）が別ユニットから未解決になり、リンクエラーや不正な外部解決を起こすリスク。
  - **緩和策**: `module_header.scm`（`build/meta/compiler_env.sbi`）にクロスモジュール参照されるシンボル・マクロ・グローバル宣言を明示集約し、分割モジュール間で初期化専用の重複 `define` を持たないよう設計する（単一所有者原則）。
- **THREAT-1000-2 (トップレベル定義順の逆転による自己ホスト Stage 1/2 不整合)**:
  - Gauche と異なり ULisp AOT コンパイラではファイル・モジュール間の定義順・マクロ展開順が厳格であり、分割ファイルの連結順や `.sbi` 依存順を誤ると初期化時に未バインドエラーや誤最適化が発生する。
  - **緩和策**: Phase 1 ではまず `LIR_PASSES` 内のファイル分割後も `build/compiler_passes.scm` と `build/lir_passes_in.scm` が同一結合列と等価であることを確認した上で Phase 2 のコンパイル単位分割へ進む。
- **THREAT-1000-3 (並列ビルド時のファイル競合・`.s`/`.o` 上書き)**:
  - `-j4` 実行時に `compiler_env.sbi` の未更新コピーや共通出力先（`runner_temp.scm` 等）が同時参照されるリスク。
  - **緩和策**: 各モジュラー分割ユニットは独立の `build/*_in.scm` / `build/stage{1,2,3}_*.o` / `build/stage{1,2,3}_*.s` ターゲットを持ち、すべて `build/meta/compiler_env.sbi` を事前条件に明示する。
- **THREAT-1000-4 (セルフホスト構文制約・CWE ルール違反)**:
  - 分割後の再編成時に誤ってローカル `set!` や多引数 arithmetic、`(gauche ...)` 分岐が混入するリスク。
  - **緩和策**: 全分割ファイルに `scripts/lint_sexpr.py`・`make -C ulisp verify_zero_gauche`・`make -C ulisp self_sast`（0 violations）を適用する。

---

## 5. 影響範囲と関連ファイル / Scope and Affected Files

### ソースコード分割計画 (`ulisp/lir/133_lir_peephole.scm` = 9,956 行)

| ファイル | 元行範囲 | 概算行数 | 責務・主要機能 |
| :--- | :---: | :---: | :--- |
| `ulisp/lir/133a_lir_window_dse.scm` | L420–L2226 移動 | ~1,860 行 | 線形 $O(N)$ 後方生存解析・Bitset Liveness Fast-Path・Stack DSE |
| `ulisp/lir/133b_lir_liveness_forward.scm` | L2227–L3934 | 1,713 行 | 代数ゼロ/符号拡張畳み込み・定数畳み込み・Intra-Block スタックスロット転送 |
| `ulisp/lir/133c_lir_regalloc.scm` | L3935–L6520 | 2,591 行 | LIR Linear-Scan ＆ Call-spanning GPR/XMM レジスタ割付 |
| `ulisp/lir/133d_lir_c99_opt.scm` | L7842–L9956 | 2,119 行 | C99 Intra-TU 静的インライナ・Phase 17 Diamond/CSE・Phase 28 Slot Dedup |
| [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm) | ピコパス + Facade | ~1,750 行 | 全 14 ピコパスルール集約（`rule-lir-f64-store-load-forward` 3分割含む）・`lir-peephole-window-pass-1..4/2b/2c/2d` ＆ `lir-peephole-optimize` |

### ビルド・テスト・ドキュメント関連ファイル

- [x] [133a_lir_window_dse.scm](../../../ulisp/lir/133a_lir_window_dse.scm), [133b_lir_liveness_forward.scm](../../../ulisp/lir/133b_lir_liveness_forward.scm), [133c_lir_regalloc.scm](../../../ulisp/lir/133c_lir_regalloc.scm), [133d_lir_c99_opt.scm](../../../ulisp/lir/133d_lir_c99_opt.scm), [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm)
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm)（クロス LIR ユニット公開シンボル `+90` 件の `declare-extern` 追加）
- [x] [Makefile](../../../ulisp/Makefile) / [bootstrap.sh](../../../ulisp/bootstrap.sh) / [test_pure_bootstrap.sh](../../../ulisp/tests/test_pure_bootstrap.sh) / [test_c_ddc_determinism.sh](../../../ulisp/tests/test_c_ddc_determinism.sh)（4 並列 LIR ユニット配線・`lint_sexpr.py` リスト更新）
- [x] [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) (§2.4, §2.5) / [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) (§18 へ `81.39s` / `5m33s` 実測記録)

---

## 6. 実装方針 / Implementation Plan

Target Branch: `feat/1000-split-133-lir-peephole-for-parallel-bootstrap-speedup`

```mermaid
flowchart TD
    A["現状: lir_passes 1モジュール (133 9,956行 -> .s 114.5万行 / 15-18分)"] --> B["Phase 1: 133_lir_peephole.scm を 133a..133d + ファサードへ5分割"]
    B --> C["Phase 1 検証: compiler_passes.scm 等価性 & test_133 / test_c99_pch_opt PASS"]
    C --> D["Phase 2: Makefile MODULAR_MODULES 内の lir_passes を 3 並列ユニットへ分割"]
    D --> E["Stage 2/3 -j4 で 4 コア均等並列コンパイル (CORE + WINDOW + REGALLOC + C99_OPT)"]
    E --> F["Phase 3: BOOTSTRAP_IN_MEMORY=1 含む Stage2==Stage3 & Lua 33 TU ビット一致検証・計測"]
```

### Phase 1: `133_lir_peephole.scm` の責務別 4+1 ファイル分割（機能不変）
1. `ulisp/lir/133_lir_peephole.scm` のトップレベル定義群（ヘルパ関数、グローバル変数、パス本体）と相互依存（前方参照の有無）を棚卸しし、上記の `133a_lir_window_dse.scm`, `133b_lir_liveness_forward.scm`, `133c_lir_regalloc.scm`, `133d_lir_c99_opt.scm`, `133_lir_peephole.scm` へトップレベル順序を保ったまま分割配置する。
2. [Makefile](../../../ulisp/Makefile) の `LIR_PASSES`（L137–L151）および `lint_sexpr.py` を明示指定しているテストターゲット（`test_c99_funcptr_and_switch_cfg`, `test_c99_pch_and_opt`, `test_hot_cold_block_splitting` 等）へ新ファイルを追加する。
3. **中間ゲート検証**:
   - `python3 ulisp/scripts/lint_sexpr.py ulisp/lir/133*.scm` で括弧整合性 PASS。
   - `make -C ulisp test_self_sast`（または `make -C ulisp self_sast`）・`make -C ulisp verify_zero_gauche`・`make -C ulisp test_lir_suite test_c99_pch_opt` が PASS することを確認する。

### Phase 2: `lir_passes` の並列モジュラー単位化（`-j4` クリティカルパス解消）
1. `LIR_PASSES` 全体を規模・依存に応じて 3 つの並列コンパイル単位へ分割する（例）：
   - `lir_core_passes`: `lir/lir_lang.scm` 〜 `lir/132_lir_braun_ssa.scm`（現行約 6,000 行規模、Braun SSA・Control・Lowering）
   - `lir_opt_passes`: `lir/133a_lir_window_dse.scm` + `lir/133b_lir_liveness_forward.scm`（約 3,935 行）
   - `lir_regalloc_passes`: `lir/133c_lir_regalloc.scm` + `lir/133d_lir_c99_opt.scm` + `lir/133_lir_peephole.scm`（約 6,020 行、必要に応じて `lir_c99_opt_passes` として 4 分割も検討し、各ユニット `.s` サイズが `backend_passes` 以下になるよう調整）
2. 分割された各 LIR ユニット間で呼び出される公開関数・マクロ・グローバル状態を [module_header.scm](../../../ulisp/compiler/module_header.scm) に宣言・統合し、`(!import-sbi "build/meta/compiler_env.sbi")` 経由で独立コンパイル可能にする（同一定義の重複禁止）。
3. [Makefile](../../../ulisp/Makefile) の以下を整合更新する：
   - `build/lir_*_in.scm`, `build/lir_*.s`, `build/lir_*.o`（`bin/ulisp-modular` ＆ `bin/ulisp-cc` 用）
   - `MODULAR_MODULES`（L2262）、`MODULAR_COMPILER_OBJS`（L2157）、`C_DRIVER_OBJS`（L2240 周辺）
   - `Stage 1 / Stage 2 / Stage 3` モジュラーパターンルール（`.s` 経路および `BOOTSTRAP_IN_MEMORY=1` `.o` 直出力経路の双方に自動適用される `build/stage{1,2,3}_%_in` / `MODULAR_MODULES` 連携を確認）

### Phase 3: フル検証・所要時間ベンチマーク計測・ドキュメント反映
1. 分割前の `bin/ulisp-cc` による Lua 33 TU `.o` の SHA-256 または実行出力と比較し、分割後の `bin/ulisp-cc` 出力に劣化・差異がないことを検証する。
2. `/usr/bin/time -p make -C ulisp -j4 BOOTSTRAP_JFLAG=-j4 bootstrap_verify_modular`（および `BOOTSTRAP_IN_MEMORY=1` モード）で clean Stage 2 + Stage 3 の wall-clock 所要時間を計測し、律速解消効果を数値確定する。
3. [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) および [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) に計測結果を追記し、Issue #1000 をクローズする。

---

## 7. 完了条件 / Success Criteria (DoD)

- [x] `ulisp/lir/133_lir_peephole.scm` が `133a_lir_window_dse.scm`, `133b_lir_liveness_forward.scm`, `133c_lir_regalloc.scm`, `133d_lir_c99_opt.scm`, `133_lir_peephole.scm` へ責務別にクリーンに分割され、`scripts/lint_sexpr.py`（77ファイル）・`verify_zero_gauche`・`make -C ulisp self_sast`（違反 0 件）を満たすこと。
- [x] `ulisp/Makefile` の `MODULAR_MODULES` で `lir_passes` が 4 つの並列コンパイル単位（`lir_passes`, `lir_ssa_passes`, `lir_peep_passes`, `lir_c99_opt_passes`）へ分割され、`BOOTSTRAP_IN_MEMORY=1` 及び標準 `.s`+`--as` 双方の 3-Stage ブートストラップで全 9 `.o`・ELF (`2bb79287...`) の Stage 2 == Stage 3 ビット完全一致を確認したこと。
- [x] 根本律速だった `rule-lir-f64-store-load-forward`（12 節 `fuse-window-rules` 指数展開）を 3×4 節ルール + `lir-peephole-window-pass-1..4/2b/2c/2d` へ分解し、`-j4 BOOTSTRAP_IN_MEMORY=1` 3-Stage ブートストラップが **`31m52s → 81.39 s`（23.5×）**、`test_aot` 全工程が **`34m07s → 5m33s`（6.14×）** へ短縮されたことを [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) ＆ [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) に記録したこと。
- [x] `make -C ulisp bin/ulisp-cc test_in_memory_pipeline test_c99_e2e test_c99_pch_opt test_passes test_aot`、`make py_compile`、`test_compile_lua.sh`（11/11 PASS、`393,768 B` 完全一致）、`test_lua_selfhost_e2e.sh`（171 checkpoints 一致、`all.lua 0.89x`）がすべて PASS し、ドキュメント内の絶対パスリンクが 0 件であること。
