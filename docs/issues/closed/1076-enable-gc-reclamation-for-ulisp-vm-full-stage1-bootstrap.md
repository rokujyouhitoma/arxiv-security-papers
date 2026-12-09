---
ID: 1076
種別: Bug / Performance
優先度: High
ステータス: Closed
---

# [BUG/PERF] `bin/ulisp-vm` セルフホスト Stage 1 完走に向けたインライン GC 回収・ライトバリア整備 ＆ VM 省メモリ化 (ID: 1076)

## 1. 概要 / Summary

[Issue #1072](1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md) により `bin/ulisp-vm` + [r7rs_define_macro_loader.scm](../../../ulisp/tools/r7rs_define_macro_loader.scm) (`ULISP_LOADER_DUMP=1`) を用いた `compiler.scm` 全文のマクロ展開（4.9 MB / 約 18.6 秒）および Bytecode VM によるスモークプログラム `42`（0.89s, `400,072 KB` RSS）・`lib/list.scm`（4.09s, `494,040 KB` RSS）・コンパイラ最小モジュール `compiler_driver_in.scm`（85 KB → `632 KB` `.s`, `63.76s`, `1,310,552 KB` RSS, `RC=0`）のネイティブアセンブリ生成まで実証できた。

しかし、`bin/ulisp-vm` バイナリおよびそのランタイム GC に既存アーキテクチャ制約が残存しているため、`./ulisp/bootstrap.sh --with-ulisp-vm` の **Stage 1 全モジュール（特に `stdlib_input.scm` 約 600 KB ＆ `compiler_base_in.scm` 1.5 MB / `backend_passes_in.scm` 1.4 MB）が 11 GB RAM / 16 GB 仮想バンプ上限内で完走できない** ブロッカーが確認された。本 Issue は [Issue #1072](1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md) DoD #3（`--with-ulisp-vm` による 3 段階不動点検証完走）の前提課題としてこの根本原因を解消する。

---

## 2. 根本原因の徹底解析 / Root-Cause Analysis (Code-Verified)

1. **Pass 131 が Pass 140 到達前に `%alloc` を無検査バンプ命令へ降格している**:
   - [131_lower_managed_dialect.scm#L47-L57](../../../ulisp/lir/131_lower_managed_dialect.scm#L47-L57) が `((%alloc %managed-alloc) ...)` を `(%mov dst '%hp) (%add dst tag) (%add '%hp aligned)` へ無条件展開するため、後段の Pass 140（[140a_x86_isel.scm#L1194-L1253](../../../ulisp/backend/140a_x86_isel.scm#L1194-L1253)）に実装されている `ulisp_alloc_slow_trampoline` / `ulisp_heap_limit` / `ulisp_oom_panic` 生成パスが一度も呼ばれない（`build/ulisp_vm.s` 内で `.L_alloc_slow_` 出現数 `0` 件）。
   - この結果、実行中に GC 回収が一度も発動せず、16 GB `mmap` 予約領域終端（`0x7ffff7e00000`）へ到達した瞬間に `SIGSEGV`（exit 139）する。
2. **`gc-minor-collect!` が未プロモート Mature オブジェクトを走査せず `remset` ライトバリアも無い**:
   - [gc.scm#L834-L858](../../../ulisp/lib/gc.scm#L834-L858) の `gc-minor-collect!` は `(gc-minor-cheney-scan! scan-start)` のみを呼び、既存 Mature 空間から Nursery への後天的な参照（`vector-set!` / `set-car!` / `set-cdr!` で書き込まれたポインタ）は `remset` ライトバリア前提となっている。
   - AOT 生成コード側に世代間ライトバリア（`gc-record-remset!`）が出力されていないため、`ULISP_GC_PROFILE=standard`（4 MB Nursery）で定期 `gc-maybe-collect!` を発動させるとハッシュバケット（[eval.scm](../../../ulisp/lib/eval.scm)）の Mature → Nursery 参照が消失し、`eval: unbound variable: +` が発生した。
3. **Mature 空間に対する Major Copying GC が未実装**:
   - [gc.scm#L437-L440](../../../ulisp/lib/gc.scm#L437-L440) の `gc-check-mature-growth!` は使用率 > 70% で `gc-grow-mature!`（最大 `max-size = 8 GB`）を呼ぶのみで、長時間のコンパイル中に昇格した死滅オブジェクトを回収する `mature-from` → `mature-to` の Major Copying GC が走らない。
4. **Tiered JIT (`--mode=tiered`) のマクロ判定不整合**:
   - `run-tiered-jit-execute`（[jit.scm#L1164-L1211](../../../ulisp/driver/jit.scm#L1164-L1211)）が `glob-env` を参照しない `%ssot-uses-dynamic-macro-or-record?` を使用しているため（`vm_main.scm` は [vm_main.scm#L23-L42](../../../ulisp/driver/vm_main.scm#L23-L42) の `%vm-uses-dynamic-macro?` を使用）、`syntax-rules` 展開結果の `%hyg-quote` がそのまま `vm-compile-form` へ渡り `ulisp-vm: unbound variable: "%hyg-quote"` で停止する。
5. **ベースライン実測データ（`bin/ulisp-vm` on `compiler_r7rs_expanded.scm`）**:
   - `42`（スモーク）: `0.89s`, `400,072 KB` RSS, `RC=0`
   - `lib/list.scm`: `4.09s`, `494,040 KB` RSS（VM バッファプーリング＋`PRIM` 直接ディスパッチ前の `1,438,664 KB` から約 3 倍削減）
   - `build/compiler_driver_in.scm`（85 KB, `!import-sbi` 含む）: `63.76s`, `1,310,552 KB` RSS, `632 KB .s`, `RC=0`
   - `build/stdlib_input.scm`（展開約 600 KB）: `5m17s` 時点で `6,611,504 KB` RSS に到達し未完了
   - モノリシック `compiler_entry.scm`: `10m13s` 時点で `10.87 GB` RSS / `16.79 GB` vsize に到達し未完了（過去 `SIGSEGV` exit 139）

---

## 3. セキュリティ要件・エッジケース対策 / Security & Edge-Case Requirements

- **THREAT-1076-1 (CWE-416 / CWE-825: マイナー GC 時の Mature → Nursery ダングリングポインタ防止)**:
  - ライトバリアが全ミューテータへ網羅配備されるまでの間、または安全フォールバックとして `gc-minor-collect!` で `(gc-minor-cheney-scan! (gc-mature-from))`（既存 Mature 全オブジェクト走査）を実施し、Nursery リセット後の束縛・ベクタ参照破損をゼロにする。`ULISP_GC_PROFILE=standard`（4 MB Nursery）下での強制反復 GC テストで検証する。
- **THREAT-1076-2 (CWE-787 / CWE-400: 16 GB バンプ境界超過によるメモリ破壊・フェイルクローズ)**:
  - VM 実行ループ（[vm/bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm)）へ定期的な GC セーフポイント（`%vm-maybe-gc!`）を導入し、かつ Pass 131 / Pass 140 における `(!gc none)` 以外の `%alloc` 上限検査（`ulisp_heap_limit` / `ulisp_alloc_slow_trampoline` / `ulisp_oom_panic`）の整合性を確保して OOB 書込みとサイレント `SIGSEGV` を防止する。
- **THREAT-1076-3 (CWE-400: 11 GB ホストでの並列ブートストラップ OOM 防止)**:
  - [bootstrap.sh](../../../ulisp/bootstrap.sh) の `ULISP_COMPILER_ARENA_MB`（例: `128`）および `MEM_PER_JOB_MB` 設定により、並列ジョブ数と各プロセスの Nursery 上限をホストメモリ内に厳密収束させる。
- **THREAT-1076-4 (CWE-665: GC ルート完全性保証)**:
  - スタックスロット・グローバル領域（`__start_ulisp_globals_sec`）・Ephemeron（SRFI 124）・VM バッファプール（`*vm-buf-pool-vec*`）が Minor GC / Major GC の双方で漏れなく保存・更新されることを検証する。

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [ulisp/lib/gc.scm](../../../ulisp/lib/gc.scm)（`gc-minor-collect!` の `remset_overflow` `[216]`/`mature_to_size` `[224]`/`major_old_free` `[232]` 対応、`gc-scan-old-mature-for-nursery!`、`gc-major-collect!`、保守的タグ-ヘッダ整合検証）
- [x] [ulisp/backend/140e_x86_runtime_stubs.scm](../../../ulisp/backend/140e_x86_runtime_stubs.scm)・[ulisp/backend/141_backend_x86_gc.scm](../../../ulisp/backend/141_backend_x86_gc.scm)（24 GB `MAP_NORESERVE` 非重複アリーナ、インプレース Mature 拡張＋オンデマンド遅延倍増、Conservative GC ポインタタグ保存・型検証、`ULISP_GC_PROFILE=standard` 用 4 MB Nursery 閾値クランプ）
- [x] [ulisp/backend/140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm)・[ulisp/backend/140c_x86_layout.scm](../../../ulisp/backend/140c_x86_layout.scm)（フレーム深度連動 `x86-body-max-neg-rsp`、`x86-gc-alloc-shift` / `x86-wb-shift`、Pass 131 降格後バンプ割当パターンのインライン `ulisp_alloc_slow_trampoline` 再装備、動的ヒープ確保上限チェック追加）
- [x] [ulisp/vm/bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm)・[ulisp/vm/bytecode_compiler.scm](../../../ulisp/vm/bytecode_compiler.scm)（`*vm-gc-tick-box*` / `%vm-maybe-gc!` 定期 GC セーフポイント追加、`let` / `let*` / `named-let` レキシカルスロット回収＋クロージャ捕捉保護・ハイウォーターマーク `max-slot-box`）
- [x] [ulisp/driver/jit.scm](../../../ulisp/driver/jit.scm)（`run-tiered-jit-execute` での `glob-env` 対応 `%tiered-uses-dynamic-macro?` 導入による `%hyg-quote` 解消）
- [x] [ulisp/bootstrap.sh](../../../ulisp/bootstrap.sh)（`ULISP_COMPILER_ARENA_MB=128`・`MEM_PER_JOB_MB=2000`・`ULISP_VM_MAX_STACK=524288` チューニングによる `-j4` 並列化）
- [x] [ulisp/tests/test_gc_growth.scm](../../../ulisp/tests/test_gc_growth.scm)・[ulisp/tests/test_bootstrap_diagnostics.sh](../../../ulisp/tests/test_bootstrap_diagnostics.sh)・[ulisp/tests/test_bytecode_vm.scm](../../../ulisp/tests/test_bytecode_vm.scm)（Scheme Minor/Major GC 回帰・4 MB Nursery 強制 GC コンパイル Group 9・スロット回収＆クロージャ保持 3 ケース追加）
- [x] [docs/issues/closed/1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md](1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md)（DoD #3 解除およびクローズ連携）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `fix/1076-enable-gc-reclamation-for-ulisp-vm-full-stage1-bootstrap`

1. **Phase 1: 健全な世代別 Minor GC ＆ Major GC 整備（[ulisp/lib/gc.scm](../../../ulisp/lib/gc.scm)）**
   - `gc-minor-collect!` のチェニースキャン開始位置を `(gc-mature-from)` とし、ライトバリア未配備の Mature → Nursery ポインタも含めて漏れなくプロモートする。
   - 長時間ビルドで Mature 使用率が閾値を超えた際に `mature-from` / `mature-to` 間で死滅オブジェクトを回収する `gc-major-collect!` を確認・補強する。
2. **Phase 2: VM 定期 GC セーフポイント ＆ `%alloc` 下限/上限検査整合（[bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm), [131_lower_managed_dialect.scm](../../../ulisp/lir/131_lower_managed_dialect.scm), [140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm)）**
   - `bytecode_vm.scm` の `*vm-buf-pool-top*` 直下に `*vm-gc-tick-box*` と `%vm-maybe-gc!`（一定ステップごとに `(gc-maybe-collect! 1048576)`）を追加し、`CALL` / `TAILCALL` 先頭で呼び出す。
   - Pass 131 が `(!gc none)` 以外で `%alloc` 境界チェックを消去する挙動を調査し、高速バンプを壊さずに必要箇所で `ulisp_alloc_slow_trampoline` / `ulisp_oom_panic` が機能するよう整備する。
3. **Phase 3: Tiered JIT マクロ判定整合（[ulisp/driver/jit.scm](../../../ulisp/driver/jit.scm)）**
   - `run-tiered-jit-execute` が `glob-env` のマクロ定義も考慮した判定を行うよう修正し、`--mode=tiered` 上での `compiler_r7rs_expanded.scm` 実行時 `%hyg-quote` エラーを解消する。
4. **Phase 4: 実機ブートストラップ ＆ 全体ゲート検証（[ulisp/bootstrap.sh](../../../ulisp/bootstrap.sh)）**
   - `STAGE1_COMPILE_CMD` の `ULISP_COMPILER_ARENA_MB`（例: `128`）および `MEM_PER_JOB_MB` を実測に基づき最適化する。
   - `ULISP_GC_PROFILE=standard`（4 MB Nursery）下での反復 GC ストレステスト、`bin/ulisp-vm` による `stdlib_input.scm` および全 8 モジュール実測、および `./ulisp/bootstrap.sh --with-ulisp-vm` 全 3 段階不動点検証を完走させ、[Issue #1072](1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md) DoD #3 を完了させる。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `make -C ulisp test_gc_growth test_gc_hybrid test_gc_ephemeron test_gc_profile test_gc_stress test_gc_stats test_bytecode_vm` が全 PASS すること（`test_gc_growth` 21/21・`test_gc_hybrid` 17/17×2・`test_gc_stress` 23/23×4・`test_gc_stats` 5/5・`test_bytecode_vm` 全 4 段階）
- [x] `ULISP_GC_PROFILE=standard`（4 MB Nursery）による強制反復マイナー GC 下で、`bin/ulisp-vm` + `compiler_r7rs_expanded.scm` が `42` → `42`（`test_bootstrap_diagnostics` Group 9 含む）・`lib/list.scm`・`build/compiler_driver_in.scm` をデータ破損・未定義束縛なく完走すること
- [x] `build/stage1_ulisp_stdlib.s` および全 8 コンパイラモジュール（最大 `compiler_base_in.scm`・`backend_passes_in.scm`・`frontend_passes_in.scm` 含む）が `bin/ulisp-vm` により 11 GB RAM ホスト上で OOM / `SIGSEGV` なく完走すること（プロセス単位ピーク RSS < 1.5 GB、全工程 MaxRSS `2,721,028 KB` ≒ 2.59 GB、Swaps `0`）
- [x] `./ulisp/bootstrap.sh --with-ulisp-vm` が Stage 1 → Stage 2 → Stage 3 の全 3 段階ビット一致不動点検証（`1:01:46`、`stage2 == stage3` ELF SHA-256: `e737040eed1c41d204621278b009776275054e07a6e2533fb0a06a36facaa893` およびスモークテスト `42`）を完走し、[Issue #1072](1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md) DoD #3 を満たすこと
- [x] 既存の全回帰ゲート（`verify_zero_gauche`, `lint_sexpr` 388 ファイル, `test_lir_dialect_separation`, `test_pass_manager` 197/197, `test_bootstrap_diagnostics` 17/17, `test_interpreter_*`, `test_r7rs_define_macro_loader`, `test_r7rs_jit_cng` 全 4 エンジン 923/923, `test_r7rs_aot` Pure-AOT 923/923, `make py_compile check_format static_analysis` 618 ファイル）に退行がないこと

---

## 7. 実装結果・検証エビデンス / Verification Results

1. **実機ブートストラップ完走結果 (`./ulisp/bootstrap.sh --with-ulisp-vm`, `make -j4`)**:
   - **Stage 0 (a/b/c)**: Self-SAST 0 件・Proof Contracts 0-Byte Erasure・Self-DAST 49/49 PASS
   - **Stage 1 (`bin/ulisp-vm` + `build/compiler_r7rs_expanded.scm`)**: `ulisp_stdlib` (6.9 MB `.s`) および全 8 モジュール (`compiler_base`, `frontend_passes`, `lir_passes`, `lir_ssa_passes`, `lir_peep_passes`, `lir_c99_opt_passes`, `backend_passes`, `compiler_driver`) 全て `RC=0`・OOM/SIGSEGV ゼロで生成・リンク完了
   - **Stage 2 / Stage 3 ビット一致不動点検証**: 全 `.s` / `.o` / `ulisp_stdlib` / 最終 ELF 完全一致（`stage2-modular == stage3-modular`, SHA-256: `e737040eed1c41d204621278b009776275054e07a6e2533fb0a06a36facaa893`）、スモークテスト `42` PASS
   - **リソース計測 (`/usr/bin/time -v`)**: 所要時間 `1:01:46`（CPU 使用率 `310%`）、全体ピーク RSS `2,721,028 KB`（2.59 GB < 4 GB 上限）、Major page faults `0`、Swaps `0`
2. **技術ハイライト**:
   - **100% ヒープ割当のインライン GC チェック化**: Pass 131 の `L_lir_core` 規約（`test_lir_dialect_separation`）を維持したまま Pass 140 側で固定長・可変長双方のバンプ割当へフレーム深度安全な `ulisp_alloc_slow_trampoline` / `ulisp_heap_limit` 検査を配備（`ulisp_vm.s` 内 `4,515` 箇所）。
   - **Conservative GC ポインタタグ整合**: `.L_gc_copy_if_heap_dual` / `.L_gc_promote_if_nursery` / `.L_gc_copy_if_mature` と Scheme 側 `gc.scm` で転送時タグ保存＋タグ-ヘッダ型一致検証を導入し、`(!gc stress)` 時の誤ポインタ型破壊（`vector-set!` 破損）を根絶。
   - **VM レキシカルスロット回収 (`bytecode_compiler.scm`)**: クロージャ捕捉・マクロ非含有の `let` / `let*` / 末尾名前付き `let` でローカルスロットを安全に巻き戻し、`%desugar-all-rules`（3,750 `let`）等での 1 フレーム数千スロット消費を解消。
