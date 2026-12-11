---
ID: 1081
種別: Bug
優先度: High
ステータス: Closed
---

# [BUG/SEC] CNG / Tier-1 スラブ内アロケーションの既定ヒープ OOM 修正とホスト GC 協調化 (ID: 1081)

## 1. 概要 / Summary
既定（Standard）GC プロファイル（`nursery_size = 4 MB`）で `ulisp-jit --mode=tiered` やデフォルト `ulisp-cng` を実行すると、ヒープ消費量の大きいワークロードにおいてホスト側の Minor GC が起動せず即座に `Fatal Error: ULisp Heap Limit Exhausted (OOM)` で異常終了していた。

実測ベースライン（2026-12-11）:
- `ulisp-jit --mode=tiered` での `list(100k)`: 既定プロファイルで OOM（`rc=1`）、`ULISP_GC_PROFILE=compiler` 指定時は **`13.91 ms`**（Peak RSS `14.0 MB`）で完走。
- `ulisp-cng`（デフォルトモード）での `sieve(1M)`: OOM（`rc=1`）、`--cng-whole-module` 時は **`39.35 ms`**（Peak RSS `17.4 MB`）で完走。
- `sieve(1M)`（`make-vector 1000001 #t` ≒ 8 MB 単発ベクタ）: 既定プロファイル（4 MB Nursery）では `ulisp-vm` / `ulisp-jit --mode=tiered` / `ulisp-cng` / `ulisp-cng --cng-whole-module` 全 4 モードで OOM（`rc=1`）。

本 Issue では、(1) デフォルト `ulisp-cng` ＆ Tier-1 JIT スラブへのホスト GC 協調接続（`gc-mode = 'all` + `ulisp_cng_globals_start/stop` 連携 + `'host-gc` 同期）、および (2) 24 GB `MAP_NORESERVE` 領域内の仮想 Nursery 天井ギャップを活用した大オブジェクト向け一時 Nursery 拡張（`ulisp_grow_nursery_for_large_alloc`）と次回 Minor GC 時の `MADV_DONTNEED` 自動縮小を実装し、`ULISP_GC_PROFILE` 未指定（4 MB Standard Nursery）のまま全 4 モードで `list(100k)`・`list(300k)`・`sieve(1M)`・反復 8 MB ベクタ割り当てを OOM ゼロで完走させた。

### 再現手順 / Steps to Reproduce
1. `ULISP_GC_PROFILE` を指定せず、`./ulisp/bin/ulisp-jit --mode=tiered --max-stack 524288 --fuel unlimited` で `list(100k)`（`iota 100000`＋リスト総和）を実行し、`Fatal Error: ULisp Heap Limit Exhausted (OOM)`（`rc=1`）となることを確認する。
2. `ULISP_GC_PROFILE` を指定せず、`./ulisp/bin/ulisp-cng --max-stack 524288 --fuel unlimited` または `./ulisp/bin/ulisp-cng --cng-whole-module` で `sieve(1M)`（`make-vector 1000001 #t` を含むエラトステネスの篩）を実行し、OOM（`rc=1`）となることを確認する。

### 再現環境 / Environment
- OS / Env: Linux x86-64（Intel Core i7-1165G7, 11 GiB RAM）, Standard GC プロファイル（Nursery 4 MB）
- File: `ulisp/driver/compile_and_go.scm`, `ulisp/driver/jit.scm`, `ulisp/vm/bytecode_vm.scm`, `ulisp/backend/140e_x86_runtime_stubs.scm`, `ulisp/backend/141_backend_x86_gc.scm`, `ulisp/backend/140a_x86_isel.scm`

---

## 2. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm)（`%cng-host-gc-ready?`・デフォルト CNG / Tier-1 スラブの `gc-mode = 'all` 接続・`ulisp_cng_globals_start/stop` 退避復元・`'host-gc` ディスパッチ）
- [x] [jit.scm](../../../ulisp/driver/jit.scm)（`run-cng-execute-opts` で `%cng-install-host-heap-hooks!` 有効化・終了/例外時リセット）
- [x] [bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm)（`%vm-tier1-call-alloc-vec` の `'host-gc` モードおよび Minor GC 後 `nr12` 同期対応）
- [x] [140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm)（動的割り当てスローパスへの `ulisp_grow_nursery_for_large_alloc` 連携）
- [x] [140e_x86_runtime_stubs.scm](../../../ulisp/backend/140e_x86_runtime_stubs.scm)（仮想 Nursery ギャップ導入・`ulisp_gc_state + 240` `base_nursery_size` 記録・`ulisp_grow_nursery_for_large_alloc` 弱スタブおよびホストエクスポート追加）
- [x] [141_backend_x86_gc.scm](../../../ulisp/backend/141_backend_x86_gc.scm)（`ulisp_grow_nursery_for_large_alloc` 実装・Minor GC 時 `MADV_DONTNEED` 自動縮小）
- [x] [test_bootstrap_diagnostics.sh](../../../ulisp/tests/test_bootstrap_diagnostics.sh)（Group 13: 既定 4 MB Nursery 協調 GC・大オブジェクト拡張・CWE-400 上限テスト 13 項目追加）

---

## 3. 根本原因分析 (RCA) / Root Cause Analysis

1. **デフォルト `ulisp-cng` のホストヒープフック未接続 (`jit.scm`)**:
   - `run-cng-execute-opts`（[jit.scm](../../../ulisp/driver/jit.scm)）が `(%cng-install-host-heap-hooks!)` を呼ばないため、デフォルトのフォーム単位 `ulisp-cng` は GC なしの固定 4 MB スクラッチ `mmap`（`*cng-scratch-heap-bytes*`）で実行され、`ULISP_GC_PROFILE=compiler` を指定しても 4 MB 超の割り当てで即 OOM となっていた。
2. **CNG / Tier-1 スラブの `gc-mode = 'none` 固定と VM 側ヒープ同期制限 (`compile_and_go.scm` / `bytecode_vm.scm`)**:
   - `%cng-compile-native-slab-with-fenv`（[compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm)）がデフォルト `ulisp-cng` と Tier-1 JIT スラブ双方を `gc-mode = 'none'` でコンパイルするため、スラブ内に `ulisp_alloc_slow_trampoline: jmp ulisp_oom_panic` が出力され、4 MB Nursery を跨いだ時点でホスト Minor GC を呼ばず OOM パニックを起こしていた。
   - さらに `%vm-tier1-call-alloc-vec`（[bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm)）が空き Nursery 512 KB 未満でディスパッチを拒否し、Minor GC 発生後に `nr12 < hcur-addr` になるとホスト `%set-heap-ptr!` への書き戻しをスキップする制約があった。
3. **4 MB 超単発大オブジェクトの Nursery 容量超過 (`140e_x86_runtime_stubs.scm` / `141_backend_x86_gc.scm` / `140a_x86_isel.scm`)**:
   - Standard プロファイルでは `mature_from = base + 4 MB` に隣接配置されており、かつ動的アロケータ（`make-vector`, `make-string`, `make-bytevector`）は Minor GC 後も再検査で `r11 > ulisp_heap_limit` となれば即 `ulisp_oom_panic` へ分岐していた。そのため `(make-vector 1000001 #t)`（約 8 MB）等の単発大オブジェクトは、Minor GC で Nursery を空にしても収容できず全 4 モードで OOM となっていた。

---

## 4. 暫定対処と恒久対策 / Workaround & Permanent Fix
* **暫定対処 (Workaround)**: `ULISP_GC_PROFILE=compiler`（Nursery 2 GB）を指定して実行する（デフォルト `ulisp-cng` のスクラッチヒープ 4 MB 超過は回避不可）。
* **恒久対策 (Permanent Fix)**:
  1. **仮想 Nursery 天井ギャップと一時拡張・自動縮小 (`140e` / `141` / `140a`)**: 既存の 24 GB `MAP_NORESERVE` 仮想予約内で `mature_from` 開始位置に仮想ギャップ（Standard/Server: 1 GB、Compiler: 4 GB）を設け、スロット `+240` に `base_nursery_size` を保持する。動的割り当てのスローパスで Minor GC 実行後も要求サイズが `ulisp_heap_limit` を超える場合のみ、`ulisp_grow_nursery_for_large_alloc` が上限（`min(gap, max_mature / 2)`、CWE-190 オーバーフロー防止検証付き）の範囲内で一時的に `nursery_size` と `ulisp_heap_limit` を拡張し、次回の Minor GC 完了時に `sys_madvise(MADV_DONTNEED)` で余剰物理ページを解放して元の `base_nursery_size` へ自動縮小する。
  2. **デフォルト `ulisp-cng` ＆ Tier-1 JIT スラブのホスト GC 協調 (`jit.scm` / `compile_and_go.scm` / `bytecode_vm.scm`)**: `run-cng-execute-opts` でホストヒープフックを有効化し、ホスト GC エクスポートが揃っている場合はデフォルト `ulisp-cng` スラブおよびアロケーションを行う Tier-1 スラブを `gc-mode = 'all` でコンパイルする（ホストの `ulisp_alloc_slow_trampoline` / `ulisp_heap_limit` / `ulisp_gc_write_barrier` / `ulisp_grow_nursery_for_large_alloc` / `ulisp_cng_globals_start/stop` を共有）。また `%vm-tier1-call-alloc-vec` で `'host-gc` モードを追加し、Minor GC 後の `nr12` も正しくホスト `r12` へ同期する。

---

## 5. 実装方針 / Implementation Plan
Target Branch: `fix/1081-fix-cng-tier1-slab-default-heap-oom-via-host-gc-cooperation`

1. [140e_x86_runtime_stubs.scm](../../../ulisp/backend/140e_x86_runtime_stubs.scm): Standard/Server/Compiler の `mature_from` に仮想ギャップを設けて `ulisp_gc_state + 240` に `base_nursery_size` を保存し、`ulisp_grow_nursery_for_large_alloc` を弱シンボルスタブおよび `ulisp_host_export_table` へ追加。
2. [141_backend_x86_gc.scm](../../../ulisp/backend/141_backend_x86_gc.scm): `ulisp_grow_nursery_for_large_alloc`（境界・オーバーフロー検査付き一時 Nursery 拡張）および Minor GC 終了時の `MADV_DONTNEED` 自動縮小を実装。
3. [140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm): 動的アロケーション（`make-vector` / `make-string` / `make-bytevector`）のスローパスに `ulisp_grow_nursery_for_large_alloc` 呼び出しを追加（ホットパス不変）。
4. [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm) / [jit.scm](../../../ulisp/driver/jit.scm) / [bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm): `%cng-host-gc-ready?`・デフォルト CNG / Tier-1 スラブの `gc-mode = 'all` 接続・`ulisp_cng_globals_start/stop` 退避復元・`%vm-tier1-call-alloc-vec` の `'host-gc` 同期を実装。
5. `compiler.scm` 再生成、3 段階固定点ブートストラップ（`./ulisp/bootstrap.sh`）、および `bin/ulisp-vm`・`bin/ulisp-jit`・`bin/ulisp-cng` 再ビルドを実施。
6. [test_bootstrap_diagnostics.sh](../../../ulisp/tests/test_bootstrap_diagnostics.sh) に Group 13（既定 GC 下の `list(100k)`・`list(300k)`・`sieve(1M)`・反復大ベクタ回収・クロスフォーム世代間バリア・CWE-400 上限拒否）を追加し、全回帰ゲートを検証。

---

## 6. 完了条件 / Success Criteria (DoD)
- [x] 既定 GC プロファイル（`ULISP_GC_PROFILE` 未設定）で `list(100k)`・`list(300k)`・`sieve(1M)` が `bin/ulisp-vm` / `bin/ulisp-jit --mode=tiered` / `bin/ulisp-cng` / `bin/ulisp-cng --cng-whole-module` で OOM なく完走すること
- [x] 既定 GC プロファイルで反復的な大ベクタ割り当て（累積 `> 64 MB`）が Minor GC 回収・Nursery 自動縮小により OOM せず完走し、上限超過サイズ（`> 512 MB`）が CWE-400 フェイルクローズすること
- [x] `./ulisp/bootstrap.sh` フル 3 段階不動点検証（`stage2-modular == stage3-modular` ELF 一致）が PASS すること
- [x] `make -C ulisp test_bootstrap_diagnostics test_gc_growth test_gc_profile test_gc_hybrid test_gc_stress test_gc_ephemeron test_gc_stats test_r7rs_jit_cng test_r7rs_aot lint_sexpr verify_zero_gauche` が全 PASS すること
- [x] `make py_compile check_format static_analysis` が全 PASS すること

---

## 7. 実測ベンチマーク・検証結果 / Measured Results

### 7.1 既定 GC プロファイル（`ULISP_GC_PROFILE` 未設定 / 4 MB Nursery）実測結果（中央値・5 回試行）

| 実行系 | `list(100k)` 修正前 | `list(100k)` 修正後 | `list(300k)` 修正後 | `sieve(1M)` 修正前 | `sieve(1M)` 修正後 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **`ulisp-cng --cng-whole-module`** | `14.46 ms` | **`14.31 ms`** (`13.9 MB`) | **`18.72 ms`** (`17.9 MB`) | **OOM (`rc=1`)** | **`40.95 ms`** (`16.2 MB`) |
| **`ulisp-cng` (default)** | `13.38 ms` | **`17.04 ms`** (`15.0 MB`) | **`22.01 ms`** (`19.0 MB`) | **OOM (`rc=1`)** | **`44.31 ms`** (`17.3 MB`) |
| **`ulisp-jit --mode=tiered`** | **OOM (`rc=1`)** | **`17.36 ms`** (`14.4 MB`) | **`22.31 ms`** (`18.6 MB`) | **OOM (`rc=1`)** | **`452.30 ms`** (`21.3 MB`) |
| **`ulisp-vm`** | `25.26 ms` | **`22.51 ms`** (`13.3 MB`) | **`65.41 ms`** (`13.3 MB`) | **OOM (`rc=1`)** | **`425.93 ms`** (`13.3 MB`) |

### 7.2 検証ゲート結果
- `./ulisp/bootstrap.sh`: **PASS**（全 14 モジュール + `ulisp_stdlib.s`/`.o` + `stage2-modular == stage3-modular` ELF SHA-256 `e5d715aa5e468559d6db94501c7108bd77f9d74e7e50331c0afff74502a7836b` 完全一致）
- `make -C ulisp test_bootstrap_diagnostics`: **47/47 PASS**（新規 Group 13 13/13 含む）
- `make -C ulisp test_gc_growth test_gc_profile test_gc_hybrid test_gc_stress test_gc_ephemeron test_gc_stats`: **ALL PASS**（`gc-growth` 21/21, `gc-profile` 25/25×5, `gc-hybrid` 17/17×2, `gc-stress` 23/23×4, `srfi-124-ephemerons` 52/52, `gc-stats` 5/5）
- `make -C ulisp test_r7rs_jit_cng test_r7rs_aot`: **ALL PASS**（`ulisp-jit` 923/923, `ulisp-cng` 923/923, `ulisp-jit --no-jit` 923/923, `ulisp-vm` 923/923, `cng --pure-aot` 923/923 + #1063/#1064 回帰 PASS）
- `make -C ulisp test_incremental test_pure_bootstrap`: **ALL PASS**（`test_pure_bootstrap` 16/16）
- `make -C ulisp lint_sexpr verify_zero_gauche`: **PASS**（388 ファイル括弧整合・Gauche 依存 0）
- `make py_compile check_format static_analysis`: **PASS**（`mypy --strict src` 618 ファイル 0 件・`xenon` A）
- *(参考)* `make -C ulisp test_compile_and_go_interp`: Groups 1–4 PASS、Group 5.1 は既存の `020_macro_expander.scm` グローバル衛生カウンタ（`__hyg_x_0` vs `__hyg_x_1`）由来のため Issue #1081 スコープ外。
