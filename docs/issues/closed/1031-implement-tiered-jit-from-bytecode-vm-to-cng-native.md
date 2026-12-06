---
ID: 1031
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] 真の階層型 JIT（Tier-0 バイトコード VM → Tier-1 CNG W^X ネイティブ昇格）実装 (ID: 1031)

## 1. 概要 / Summary

現行の ULisp 実行系は、超軽量なバイトコード VM（`bin/ulisp-vm`：起動 **`1.57 ms`** / ピーク RSS **`1,476 KB`** / `fib_30` **`240.87 ms`** / R7RS **`847/923`**）と、ネイティブ W^X 実行の CNG モード（`ulisp-jit --mode=cng`：Cold 起動 **`8.04 ms`** / `fib_30` **`16.71 ms`** / `loop_1m` **`15.39 ms`**）に分離されており、`--mode=trace` もメタトレーシング計測主体で CNG ネイティブスラブ昇格に未接続であった。

本 Issue では Tier-0（ゼロアロケーション化済みバイトコード VM）で `~2 ms` 台（`startup (42)` 直計測 **`2.87 ms`**）の即座実行を開始し、ホット関数・ホットループ（呼出し回数または後方ジャンプ回数が閾値到達）のみを CNG の W^X `mmap` x86-64 ネイティブスラブへ動的昇格（Tier-1 Promotion）する **真の階層型 JIT パイプライン (`--mode=tiered`)** を実装し、単一実行モードで「超高速 Cold 起動」と「CNG / Chez / Gauche 超えの重負荷性能（`fib_30`: **`13.25 ms`**、`loop_1m`: **`10.25 ms`**）」を両立した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-43: ULisp 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [DSN-33-23: ULisp 内因的メタトレーシング JIT アーキテクチャ包括設計書](../../designs/DSN-33-23-ulisp_endogenous_meta_tracing_jit_architecture.md)
  - [Issue #1028: 統合ネイティブ実行系（ulisp-jit ⇄ ulisp-cng 統合）および JIT 着脱オプション実装](./1028-unify-ulisp-jit-and-cng-with-toggleable-jit-option.md)
  - [Issue #1029: ULisp CNG (JIT) の初回起動・初期化固定コスト削減](./1029-reduce-ulisp-cng-cold-startup-overhead-below-8ms.md)
  - [Issue #1030: ULisp VM 呼び出しフレームのフラット配列・ゼロアロケーション化](./1030-zero-alloc-call-frames-for-ulisp-vm-bytecode-interpreter.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [Makefile](../../../ulisp/Makefile) — `build/ulisp_jit_combined.scm` への `vm/bytecode_isa.scm`・`vm/bytecode_compiler.scm`・`vm/bytecode_vm.scm` 統合リンク構成および `test_unified_jit_toggle` Tiered JIT 回帰チェック追加
- [x] [bytecode_isa.scm](../../../ulisp/vm/bytecode_isa.scm) / [bytecode_compiler.scm](../../../ulisp/vm/bytecode_compiler.scm) — `vm-proto` 13 スロット化（`tier1-meta` / `call-count` / `tier1-entry`）、保守的自己完結適格判定 `%vm-tier1-self-contained-expr?`、named-`let` `letrec` バインディング名伝播
- [x] [bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm) — `*vm-tier1-promoter*` / `*vm-tier1-threshold*`（既定 32）、`CALL` / `TAILCALL` ホットスポット検知＆`%vm-try-tier1-call` ディスパッチ、`%eval-equal?` 参照統一
- [x] [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm) — `%cng-promote-vm-proto!` オンデマンド W^X `mmap`/`mprotect` ネイティブスラブ昇格・`4096 B` 引数メールボックス・CWE-400 キャッシュ上限・`'tier1-disabled` ベイルアウト
- [x] [jit.scm](../../../ulisp/driver/jit.scm) — `--mode=tiered`・`--tier1-threshold <N>` CLI オプション、`run-tiered-jit-execute`、`[Tiered JIT Stats]` 表示、`--no-jit` 時の厳密な `mmap=0` 不変条件維持
- [x] [lir_semantics.scm](../../../ulisp/lir/lir_semantics.scm) / [nanopass_meta.scm](../../../ulisp/compiler/nanopass_meta.scm) — `110` 個の `define-lir-op` 遅延初期化（`%init-all-lir-op-specs!`）および `nanopass-register-rule!` 初回 O(1) 登録による起動レイテンシ削減（`startup (42)`: `2.87 ms`）
- [x] [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) — Tiered JIT（`startup` 〜 `fib_30` / `loop_1m`）5 回中央値・RSS・`[Tiered JIT Stats]` 実測値更新

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **W^X 違反（RWX メモリ同時マップによる任意コード注入）** | CWE-693 / CWE-94 | CNG 同様に `PROT_READ \| PROT_WRITE` で機械語書込完了後、`mprotect` で `PROT_READ \| PROT_EXEC` へ厳格遷移し、実行中の書込可能実行ページ（RWX）を禁止する。`--no-jit` 指定時は `mmap` 自体を 0 回とする。 |
| **コンパイル失敗／連続再昇格による CPU・コードキャッシュ枯渇 (DoS)** | CWE-400 | Tier-1 キャッシュ上限（`*cng-max-native-cache-entries*` = `256`、`*cng-max-code-bytes*` = `1 MB`）および `vm-proto` 単位の一度限り `'tier1-disabled` ベイルアウトフラグを設け、昇格失敗関数での再コンパイルループを禁止する。 |
| **Tier-0 VM と Tier-1 ネイティブスラブ間の値表現・ABI 不整合** | CWE-843 / CWE-704 | 昇格対象を初期は純粋非エスケープ数値・非継続（`not escapes?` かつ `not rest?`）かつ `%vm-tier1-self-contained-expr?` 適格閉包に限定し、スカラー/ヒープ表現は同一 62-bit タグ＋`ulisp_host_export_table` ABI を共有、副作用・例外発生時は `--no-jit` と同等の結果になることを差分検証する。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1031-implement-tiered-jit-vm-to-cng`

1. **`build/ulisp_jit_combined.scm` 統合 ＆ `vm-proto` Tier-1 メタデータ拡張 (`ulisp/Makefile`, `ulisp/vm/bytecode_isa.scm`, `ulisp/vm/bytecode_compiler.scm`)**
   - `Makefile` の `ulisp_jit_combined.scm` 結合列（`lib/eval.scm` 直後）へ `vm/bytecode_isa.scm` / `vm/bytecode_compiler.scm` / `vm/bytecode_vm.scm` を追加し、`ulisp-jit` バイナリ内から直接高速バイトコード VM を利用可能にした。
   - `vm-proto` を 13 スロット化し、`%vm-compile-lambda` で保守的自己完結適格判定を満たす固定アリティ・非エスケープ関数のメタデータ `(list name fixed body-expr)` を格納しつつ、既存の Verifier 10/10 互換性を維持した。
2. **Tier-0 ホットスポット検知 ＆ Tier-1 昇格・ディスパッチ機構 (`ulisp/vm/bytecode_vm.scm`, `ulisp/driver/compile_and_go.scm`)**
   - `*vm-tier1-promoter*` および `*vm-tier1-threshold*`（既定 `32`）を導入し、`CALL` / `TAILCALL` でフレーム確保前の位置に `%vm-try-tier1-call` フックを組み込んだ。
   - `%cng-promote-vm-proto!` が W^X `mprotect` ネイティブスラブと `4096 B` 引数メールボックスを用いて関数をオンデマンドコンパイル・キャッシュし、失敗時は `'tier1-disabled` へ遷移して Tier-0 実行を安全継続する。
3. **CLI 統合・起動最適化 ＆ `--no-jit` ゼロ `mmap` 保証 (`ulisp/driver/jit.scm`, `ulisp/lir/lir_semantics.scm`, `ulisp/compiler/nanopass_meta.scm`)**
   - `--mode=tiered` と `--tier1-threshold <N>` を追加し、`--no-jit` / `--mode=eval` では `*vm-tier1-promoter*` を `#f` 固定として `mmap=0` を厳格維持した。
   - `define-lir-op`（110 件）の遅延初期化および `nanopass-register-rule!` の初回 O(1) 登録により、`bin/ulisp-jit --mode=tiered` の `startup (42)` 5 回中央値を **`2.87 ms`** へ短縮した。
4. **検証 ＆ ベンチマーク更新**
   - `test_unified_jit_toggle` へ `--mode=tiered` の起動・昇格・`loop_100k` 検証を追加し、5 回中央値＆RSS・R7RS 923 件テストを実行して [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) へ反映した。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `--mode=tiered` において短時間タスク `startup (42)` が **`< 3.0 ms`**（直計測 5 回中央値 **`2.87 ms`**、`promotions=0`、`code-bytes=0`）で起動し、かつホット関数昇格により `fib_30` **`< 35 ms`**（直計測 **`13.25 ms`** / `/usr/bin/time -v` **`14.84 ms`**、`promotions=1`、`dispatches=28`、`code-bytes=2667`）・`loop_1m` **`< 30 ms`**（直計測 **`10.25 ms`** / `/usr/bin/time -v` **`10.52 ms`**、`promotions=1`、`dispatches=1`、`code-bytes=2660`）（W^X `mprotect` 適用済みネイティブスラブ実行）を達成すること
- [x] `python3 ulisp/tests/run_r7rs_jit_cng.py --include-no-jit`（`bin/ulisp-jit`: **`848/923`**、`bin/ulisp-cng`: **`670/923`**、`ulisp-jit --no-jit`: **`848/923`**、差分一致 `923/923`）および `--mode=tiered` の R7RS 923 件テスト（**`854/923 PASS`**, `5.95 s`）において既存水準（`848/923`）から退行ゼロであること
- [x] `--no-jit` 指定時は昇格フック無効・`mmap=0` が維持され、`make -C ulisp lint_sexpr test_unified_jit_toggle test_bytecode_vm test_lir_semantics check_scheme_no_diff test_fast` がすべて PASS すること
- [x] [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) が最新実測値で同期され、絶対パス 0 件であること

---

## 7. 検証結果サマリー / Verification Summary

- **品質ゲート (`make -C ulisp ...`)**: `lint_sexpr`（331 ファイル PASS）、`test_unified_jit_toggle` PASS、`test_bytecode_vm`（Verifier 10/10 + standalone VM E2E + CWE-400 fuel PASS）、`test_lir_semantics`（141/141 PASS）、`check_scheme_no_diff`（0 diff lines PASS）、`test_fast`（Tier 1/2/3 PASS）。
- **R7RS 923 件スイート**: `--mode=tiered` **`854/923 PASS`** (`FAIL: 34, ERROR: 28, TIMEOUT: 7`, `5.95 s`)、`bin/ulisp-jit` / `ulisp-jit --no-jit` ともに **`848/923 PASS`**（差分一致 `923/923`）。
- **Cold CLI 5 回中央値 (`ulisp-jit --mode=tiered`)**:
  - `startup (42)`: 直計測 **`2.87 ms`** / `/usr/bin/time -v` `3.80 ms` (`3,556 KB`, `promotions=0 dispatches=0 code-bytes=0`)
  - `fib_30` (`832040`): 直計測 **`13.25 ms`** / `/usr/bin/time -v` `14.84 ms` (`8,036 KB`, `promotions=1 dispatches=28 code-bytes=2667`)
  - `loop_1m` (`499999500000`): 直計測 **`10.25 ms`** / `/usr/bin/time -v` `10.52 ms` (`8,036 KB`, `promotions=1 dispatches=1 code-bytes=2660`)
