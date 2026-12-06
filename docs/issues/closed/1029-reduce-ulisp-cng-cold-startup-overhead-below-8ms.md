---
ID: 1029
種別: Feature
優先度: High
ステータス: Closed (Done)
---

# [FEAT/ENH] ULisp CNG (JIT) の初回起動・初期化固定コスト削減（~35ms → <8ms） (ID: 1029)

## 1. 概要 / Summary

Gauche 0.9.15・Chez Scheme 9.5.8 等とのベンチマーク比較において、`ULisp CNG (JIT)`（`ulisp-jit --mode=cng`）は `fib_30` で高速動作する一方、`startup (42)` が `44.32 ms`、`loop_1m` が `36.95 ms` と起動・初期化だけで約 35 ms の固定コストを消費していた。

本 Issue では、`cng-jit-slab-mode?` 時の不要スタブ・未使用 GC 出力除外、ホストエクスポートテーブルのゼロコピー遅延検索化、単一パススラブアセンブリ統合、および I/O 不要時の `flush-output-port` ラップ省略を実施し、Cold CLI 起動時間を **`8.04 ms`**（`/usr/bin/time -v` 計測 `8.98 ms`、ピーク RSS **`7,692 KB`**）へ短縮して Gauche 0.9.15・Chez 9.5.8・Guile 3.0.9・Chibi 0.9.1 を全面上回る性能を達成した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-43: ULisp 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [Issue #1023: bin/ulisp-cng スタンドアロン AOT ビルドおよび W^X mmap/mprotect 真のネイティブ x86-64 実行化](1023-build-ulisp-cng-binary-and-native-mmap-execution.md)
  - [Issue #1028: 統合ネイティブ実行系（ulisp-jit ⇄ ulisp-cng 統合）および JIT 着脱オプション実装](1028-unify-ulisp-jit-and-cng-with-toggleable-jit-option.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [jit.scm](../../../ulisp/driver/jit.scm) — `%cng-raw-cstr=?` によるゼロコピー遅延ホストシンボル検索化
- [x] [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm) — 手続き型 `ext-sym-map` 対応、単一パススラブアセンブリ、`%cng-expr-may-output?` による不要フラッシュラップ省略
- [x] [140e_x86_runtime_stubs.scm](../../../ulisp/backend/140e_x86_runtime_stubs.scm) — `cng-jit-slab-mode?` 時の `_start:`・`ulisp_stdlib_init`・`oom/arity`・GC stats・未使用 GC (`gc-mode = 'none`) の出力除外
- [x] [142_backend_x86_freestanding.scm](../../../ulisp/backend/142_backend_x86_freestanding.scm) — `cng-jit-slab-mode?` 時の `__ulisp_slow_*` スタブ重複出力のスキップ
- [x] [144a_x86_assembler.scm](../../../ulisp/backend/144a_x86_assembler.scm) — コールバックによる単一パススラブアセンブリおよびクロージャ/手順ベースの `ext-sym-map` ルックアップ対応
- [x] [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) — 改善後ベンチマークおよび 7 系統 Scheme 比較実測値の更新

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **遅延シンボル検索時の範囲外メモリアクセス・NULL 参照** | CWE-125 / CWE-476 | `%get-host-export-table` の `cnt` 境界検査（`0 < cnt <= 65536`）と `name-ptr`/`addr` の非 0 チェックを必須化し、境界外読出しを遮断。 |
| **単一パスアセンブリ／スラブ確保時の W^X 違反** | CWE-119 / CWE-400 | パス 1 サイズ確定後コールバック内での上限チェック（1MB / 32MB）、`sys-mmap-32bit` (`RW`)、バイト列書込後の `sys-mprotect(RX)`、エラー時 `sys-munmap` 解放を厳守。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1029-reduce-ulisp-cng-cold-startup-overhead`

1. `140e_x86_runtime_stubs.scm` / `142_backend_x86_freestanding.scm` のスラブ不要スタブ・`gc-mode='none` 時 GC 出力スキップ（AOT `check_scheme_no_diff` 0 diff 維持） — 完了
2. `jit.scm` / `compile_and_go.scm` / `144a_x86_assembler.scm` のゼロコピー遅延ホストエクスポート検索 — 完了
3. `144a_x86_assembler.scm` / `compile_and_go.scm` の単一パススラブアセンブリ統合＋I/O 不要時フラッシュラップ省略 — 完了
4. 実測ベンチマーク・R7RS 923 件互換性テスト・ドキュメント更新 — 完了

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `ulisp-jit --mode=cng -q` の `startup (42)` Cold CLI レイテンシが `44.32 ms` → `8.04 ms`（`/usr/bin/time -v` 計測 `8.98 ms`）へ短縮され、`42` スラブ `code-bytes` が `10,704 B` → `2,255 B` へ縮小したこと
- [x] `fib_25` (`10.70 ms`)・`fib_30` (`16.71 ms`)・`loop_100k` (`11.41 ms`)・`loop_1m` (`15.39 ms`) で Gauche 0.9.15・Chez Scheme 9.5.8・GNU Guile 3.0.9・Chibi-Scheme 0.9.1 を全面撃破したこと
- [x] `make -C ulisp lint_sexpr run_jit test_unified_jit_toggle test_compile_and_go_interp check_scheme_no_diff test_fast` および `python3 ulisp/tests/run_r7rs_jit_cng.py --include-no-jit`（`bin/ulisp-jit` `697/923`、`bin/ulisp-cng` `610/923` in `14.70 s`）がすべて PASS したこと
- [x] `ulisp/docs/ref_benchmarks.md` が最新実測値で同期され、絶対パス 0 件であること

---

## 7. 完了報告 / Completion Summary (2026-12-06)

- **成果概要**:
  - `startup (42)` が `44.32 ms → 8.04 ms`（`min=7.61 ms`、`/usr/bin/time -v` 計測 `8.98 ms` / ピーク RSS `7,692 KB`）へ **約 5 倍高速化・半減メモリ化**。
  - `fib_25`（`10.70 ms`, Gauche 比 **1.82x**）、`fib_30`（`16.71 ms`, Chez 比 **3.55x** / Gauche 比 **9.39x**）、`loop_100k`（`11.41 ms`, Gauche 比 **1.44x**）、`loop_1m`（`15.39 ms`, Gauche 比 **1.93x** / Chez 比 **3.37x**）で外部 4 処理系すべてを上回る性能・省メモリを実測確認。
  - `bin/ulisp-cng` の R7RS 923 件実行時間も `21.81 s → 14.70 s` へ短縮し、退行ゼロ（`610/923`）を確認済み。
