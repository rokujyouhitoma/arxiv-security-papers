---
ID: 998
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] ULisp セルフホストコンパイラ (ulisp-boot / ulisp-cc) のメモリ消費量削減と GC 有効化・ゼロアロケーション走査化 (ID: 998)

## 1. 概要 / Summary

ULisp セルフホストコンパイラ (`ulisp-boot`) およびネイティブ C99 ドライバ (`ulisp-cc`) は、現在 `(!gc none)` 指定でビルドされており、32 GB 仮想アドレス空間を `MAP_NORESERVE` で確保したバンプポインタ方式（プロセス終了まで一切メモリを回収・再利用しない）で動作している。

WSL2 (RAM 12 GB + Swap 8 GB = 計 20 GB) 環境にてモジュラー 5-way ブートストラップのピーク RSS を単体実測したところ、以下の通り 1 プロセスあたり最大約 6.7 GB を消費しており、4 並列 (`make -j4`) 同時実行時に合計約 21.9 GB に達して物理 RAM とスワップを完全に枯渇させ、OS/WSL2 ハングを引き起こしていた（暫定的な並列数ガードは [ulisp/bootstrap.sh](../../ulisp/bootstrap.sh) および [ulisp/Makefile](../../ulisp/Makefile) にて適用済み）。

| 実行対象 / モジュール | 入力規模 | 単体ピーク RSS | 備考 |
| :--- | ---: | ---: | :--- |
| `ulisp-boot` (`backend_passes`) | 899 KB / 18,681 行 | **6,691.7 MB** | 最大消費モジュール |
| `ulisp-boot` (`frontend_passes`) | 481 KB / 10,970 行 | **5,907.9 MB** | |
| `ulisp-boot` (`lir_passes`) | 779 KB / 16,482 行 | **4,729.8 MB** | |
| `ulisp-boot` (`compiler_base`) | 976 KB / 23,517 行 | **4,579.5 MB** | |
| `ulisp-boot` (`compiler_driver`) | 59 KB / 1,059 行 | 118.6 MB | |
| `ulisp-cc` (`lvm.c` + `lparser.c` + `lcode.c`) | Lua 5.4.7 重負荷 3 TU | **1,757.2 MB** | 4 並列時 ~7 GB |

本 Issue では、各コンパイラパスでの不要な AST/IR/リスト複製を削減するとともに、コンパイラ本体での GC 有効化または関数・フェーズ単位のメモリ再利用を導入し、1 プロセスあたりのピーク RSS を **1.5〜2.0 GB 未満** に抑えて 12 GB 環境でも安全に高並列ブートストラップおよび `compile_musl` / `compile_lua` を完走できる状態を実現する。

---

## 2. トレーサビリティ / Traceability

- 関連 Issue: [Issue #938 (closed)](closed/938-eliminate-bootstrap-quadratic-branch-fusion-and-memq-heap-bloat.md) — Pass 128 二次計算量と `memq` ヒープ肥大化の解消
- 関連ランタイム/GC 実装:
  - [gc.scm](../../ulisp/runtime/gc.scm) (`ULISP_GC_PROFILE=compiler`: nursery 2 GB / mature 2 GB / max 8 GB)
  - [140e_x86_runtime_stubs.scm](../../ulisp/backend/140e_x86_runtime_stubs.scm) (`(!gc none)` 時の 32 GB `MAP_NORESERVE` バンプアロケータおよび世代別 GC スタブ)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [ulisp/Makefile](../../ulisp/Makefile)
- [ ] [ulisp/bootstrap.sh](../../ulisp/bootstrap.sh)
- [ ] [ulisp/runtime/gc.scm](../../ulisp/runtime/gc.scm)
- [ ] [ulisp/backend/140e_x86_runtime_stubs.scm](../../ulisp/backend/140e_x86_runtime_stubs.scm)
- [ ] [ulisp/backend/141_backend_x86_gc.scm](../../ulisp/backend/141_backend_x86_gc.scm)
- [ ] [ulisp/backend/143_backend_x86_peephole.scm](../../ulisp/backend/143_backend_x86_peephole.scm)
- [ ] [ulisp/lir/133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm)
- [ ] [ulisp/frontend/](../../ulisp/frontend/)
- [ ] [ulisp/tests/test_compile_musl.sh](../../ulisp/tests/test_compile_musl.sh)
- [ ] [ulisp/tests/test_compile_lua.sh](../../ulisp/tests/test_compile_lua.sh)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/998-reduce-ulisp-compiler-bootstrap-memory-footprint`

1. **パス別アロケーションプロファイリングとホットスポット特定**:
   - `frontend_passes` (~5.9 GB) および `backend_passes` (~6.7 GB) 内で最もヒープを消費しているパス・データ構造を計測・特定する。
2. **コンパイラビルドでの GC 有効化 / 関数・フェーズ単位メモリ回収の検討と導入**:
   - `ulisp-boot` / `ulisp-cc` において `(!gc none)` から世代別 GC (`ULISP_GC_PROFILE=compiler` の適正チューニング) またはフェーズ／関数単位のアリーナ回収へ移行可能か検証し、安全かつ高速な回収機構を導入する。
3. **ゼロアロケーション走査化 (Copy-on-Change) と作業テーブル再利用**:
   - フロントエンド・LIR・バックエンドの各種書き換えパスで未変更ノード・命令列を `cons`/`map`/`reverse` で再構築しない構造共有を徹底し、一時テーブル（`assoc` リスト等）の繰り返し生成を抑制する。
4. **並列ブートストラップの制限緩和**:
   - 単体ピーク RSS 削減後、`BOOTSTRAP_MEM_PER_JOB_MB` および `ULISP_CC_MEM_PER_JOB_MB` の見積もりを実測値に合わせて引き下げ、12 GB RAM 環境でも複数並列実行を安全に復帰させる。

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] `backend_passes` / `frontend_passes` / `lir_passes` / `compiler_base` の単体ピーク RSS が目標値（例: 2.0 GB 以下）に削減されていること（実測ログで証明）
- [ ] `ulisp-cc` の重負荷 Lua TU コンパイル時のピーク RSS が削減されていること
- [ ] 12 GB RAM 環境でスワップ枯渇やハングを起こさず、3-Stage モジュラー `bootstrap` 不動点検証 (`stage2 == stage3`) および `compile_musl` / `compile_lua` / `test_lua_e2e` が完走すること
- [ ] `make -C ulisp test` およびルート品質ゲート (`make check_format static_analysis test`) が全件 PASS すること
