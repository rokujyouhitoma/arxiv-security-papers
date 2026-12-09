---
ID: 1076
種別: Bug / Performance
優先度: High
ステータス: New
---

# [BUG/PERF] `bin/ulisp-vm` セルフホスト Stage 1 完走に向けたインライン GC 回収・ライトバリア整備 ＆ VM 省メモリ化 (ID: 1076)

## 1. 概要 / Summary

[Issue #1072](1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md) により `bin/ulisp-vm` + [r7rs_define_macro_loader.scm](../../ulisp/tools/r7rs_define_macro_loader.scm) (`ULISP_LOADER_DUMP=1`) を用いた `compiler.scm` 全文のマクロ展開（4.9 MB / 18.6s）および Bytecode VM によるスモークプログラム `42`（0.89s, 400 MB RSS）・`lib/list.scm`（4.09s, 494 MB RSS）・コンパイラ最小モジュール `compiler_driver_in.scm`（85 KB → 632 KB `.s`, 63.76s, 1.31 GB RSS, `RC=0`）のネイティブアセンブリ生成まで実証できた。

しかし、`bin/ulisp-vm` バイナリおよびそのランタイム GC に以下の既存アーキテクチャ制約が残存しているため、`./ulisp/bootstrap.sh --with-ulisp-vm` の **Stage 1 全モジュール（特に `stdlib_input.scm` 約 600 KB ＆ `compiler_base_in.scm` 1.5 MB / `backend_passes_in.scm` 1.4 MB）が 11 GB RAM / 16 GB 仮想バンプ上限内で完走できない** ブロッカーが確認された。本 Issue は DoD #3（`--with-ulisp-vm` による 3 段階不動点検証完走）の前提課題としてこの根本原因を解消する。

---

## 2. 根本原因の計測結果 / Root-Cause Measurements

1. **インタプリタバイナリにインライン GC 回収チェックが生成されていない**:
   - `build/ulisp_vm.s` 内で `ulisp_alloc_slow_trampoline` の呼び出し箇所が `0` 件であり、すべてのヒープ割り当てが `add r12, 24` の無検査バンプアロケーションになっている。
   - このため実行中に GC 回収が一度も走らず、16 GB `mmap` 領域終端で `SIGSEGV`（exit 139）する。
2. **`gc-minor-collect!` 呼び出し時に Mature → Nursery 世代間ポインタのライトバリア（`remset` 登録）が欠落している**:
   - `lib/eval.scm` の評価ループから定期的（8192 回ごと）に `gc-maybe-collect!` を呼び出し `ULISP_GC_PROFILE=standard`（4 MB Nursery）で強制マイナー GC を発動させた検証では、`vector-set!` で書き込まれたオブジェクトが `remset` に追跡されず `eval: unbound variable: +` として束縛が消失した。
3. **モジュール別実測データ（`bin/ulisp-vm` on `compiler_r7rs_expanded.scm`）**:
   - `42` (スモーク): `0.89s`, `400,072 KB` (~391 MB RSS), `RC=0`
   - `lib/list.scm`: `4.09s`, `494,040 KB` (~482 MB RSS)（※ VM バッファプーリング＋`PRIM` 直接ディスパッチ前比 1.44 GB → 494 MB）
   - `build/compiler_driver_in.scm` (85 KB, `!import-sbi` 含む): `63.76s`, `1,310,552 KB` (~1.25 GB RSS), `632 KB .s`, `RC=0`
   - `build/stdlib_input.scm` (~600 KB 展開): `5m17s` 時点で `6,611,504 KB` (~6.31 GB RSS) に到達し未完了
   - 単体モノリシック `compiler_entry.scm`: `10m13s` 時点で `10.87 GB` RSS / `16.79 GB` 仮想領域に到達し未完了（過去 `SIGSEGV` exit 139）
4. **Tier-1 / JIT / CNG 経路の未整備ギャップ**:
   - `bin/ulisp-jit --mode=tiered` は `compiler_r7rs_expanded.scm` 実行時に `ulisp-vm: unbound variable: "%hyg-quote"` で停止、既定 `trace` / `cng` 経路は `eval` 互換テーブル不足で早期失敗する。

---

## 3. 対策方針 / Remediation Plan

1. **AOT ランタイムのインライン GC チェック ＆ `vector-set!` / `set-car!` / `set-cdr!` ライトバリア完備**:
   - [backend/140a_x86_isel.scm](../../ulisp/backend/140a_x86_isel.scm) / [lib/gc.scm](../../ulisp/lib/gc.scm) の世代別 GC `remset` ライトバリアを有効化し、`ULISP_GC_PROFILE=standard` ＆ `compiler` 下でマイナー GC が繰り返し発生しても環境バケット・ベクタ参照が破損しないことを検証する。
   - `build/ulisp_vm_combined.scm` ビルド時にインライン GC チェックを適用し、16 GB バンプ枯渇 `SIGSEGV` を根絶する。
2. **コンパイラ／VM の追加メモリ削減（LIR/ASM バッファストリーミング化・Tier-1 JIT 昇格有効化）**:
   - [driver/jit.scm](../../ulisp/driver/jit.scm) / [vm/bytecode_vm.scm](../../ulisp/vm/bytecode_vm.scm) の `%hyg-quote` 未定義エラー等を解消し、Tier-1 CNG 昇格やストリーミング出力で `stdlib_input.scm` および `compiler_base_in.scm` のピーク RSS を 4 GB 未満に抑制する。
3. **検証**:
   - `./ulisp/bootstrap.sh --with-ulisp-vm`（`-j1` モジュラー Stage 1 → Stage 2 → Stage 3）を完走させ、ビット一致不動点（`stage2 == stage3`）を達成して [Issue #1072](1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md) DoD #3 を完了させる。

---

## 4. 完了条件 / Definition of Done

- [ ] `ULISP_GC_PROFILE=standard`（4 MB Nursery）下での反復マイナー GC を伴う `bin/ulisp-vm` 実行（`compiler_r7rs_expanded.scm` による `42`・`lib/list.scm`・`compiler_driver_in.scm` コンパイル）が破損なく PASS すること
- [ ] `build/stage1_ulisp_stdlib.s` および全 8 モジュール（最大 `compiler_base_in.scm` 含む）が `bin/ulisp-vm` により 11 GB RAM ホスト上で OOM / `SIGSEGV` なく完走すること
- [ ] `./ulisp/bootstrap.sh --with-ulisp-vm` による Stage 1 → Stage 2 → Stage 3 不動点検証が完走し、[Issue #1072](1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md) DoD #3 が PASS すること
