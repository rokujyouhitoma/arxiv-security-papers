---
ID: 1054
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-07
---

# [FEAT/ENH] `RUN_SCHEME` 系テスト 54 ターゲットの並列シャード・バッチ実行化（`compiler_passes.scm` 再読込削減） (ID: 1054)

## 1. 概要 / Summary

現在 `make -C ulisp test`（全 128 ターゲット）のうち **53〜54 ターゲット**が毎回 `gosh` を新規起動して約 **4.3 MB（94,506 行）** の `build/compiler_passes.scm` をゼロからロードしており、実測 **6.23 秒/回 × 54 回 ≒ 336 秒（約 5.6 分）** の起動オーバーヘッドが発生していた。

本 Issue では、親プロセスでプレリュードを 1 回だけロードしてから各スイートを **`sys-fork` + `sys-waitpid` による Linux Copy-on-Write (CoW) 子プロセス** で隔離実行する [run_scheme_shard.scm](../../../ulisp/scripts/run_scheme_shard.scm) を新設し、[Makefile](../../../ulisp/Makefile) 上で `test_scheme_shard_1`〜`5`（`test_scheme_shards`）の 5 本の並列シャードへ統合するとともに、12 件の `.sh` E2E スクリプト群も並列実行可能な `test_c99_e2e_shells` ターゲットへ分離した。これにより **全 51 スイート＋`test_all_passes`（1,034 件）が 4 並列実時間 56.60 秒**（ロード重複分約 5 分以上の削減）で完全通過することを実証した。

---

## 2. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [run_scheme_shard.scm](../../../ulisp/scripts/run_scheme_shard.scm)（新規） — プレリュード 1 回ロード ＋ `sys-fork` / `sys-waitpid` CoW 子プロセス隔離実行ランナー（CWE-22 パス検証、`(exit 0)` / `(exit 1)` 完全隔離、数値およびボックス表現 `'(0)` 失敗カウンタ検出対応）
- [x] [common.scm](../../../ulisp/tests/passes/common.scm) — 既存ハーネスとの完全互換確認（CoW 子プロセス隔離によりトップレベル変数のスイート間汚染を根本排除）
- [x] [Makefile](../../../ulisp/Makefile) — 5 本の並列シャード（`test_scheme_shard_1`〜`5` → `test_scheme_shards`）および並列 `.sh` E2E ターゲット群（`test_c99_e2e_shells`）を定義し、`test:` へ接続（全個別 `test_*` ターゲットの単体実行互換も 100% 維持）

---

## 3. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **スイート内の明示的 `(exit 0)` による後続スキップや `(exit 1)` の取りこぼし** | CWE-754 | `sys-fork` により各テストを独立子プロセスで実行するため、`(exit 0)` は当該テストのみ終了して親シャードは次のテストへ確実に進行し、`(exit 1)` / シグナル / `*suite-tests-failed*` / `*pass-tests-failed*` / `*tests-failed*`（スカラー・ボックス両対応）の失敗時は親が非ゼロ終了コードを収集して確実に FAIL させる。 |
| **先行スイートのグローバル状態・`set!` 残留による偽陽性・偽陰性** | CWE-665 | OS ページテーブルの Copy-on-Write 隔離により、各スイートは常にクリーンな初期ヒープ・グローバル変数状態から開始する。 |
| **テストパス引数経由のトラバーサル・コマンド注入** | CWE-22 / CWE-78 | `%shard-safe-path?` が `..`（先頭の `../tests/` を除く）、NUL バイト、シェルメタ文字（`; \| & $ \``）、および存在しないパスを入口で拒否して終了コード `1` でフェイルクローズする。 |

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1054-batch-run-scheme-test-shards`

1. **CoW `sys-fork` バッチシャードランナー ([run_scheme_shard.scm](../../../ulisp/scripts/run_scheme_shard.scm))**
   - `--name`, `--prelude`, `--tests` を受け取り、`--prelude` を親プロセスで 1 回だけロードした後、`--tests` 各ファイルを `(sys-fork)` 子プロセス内で `(load tf)` ＋カウンタ検査付きで実行する。
2. **5 並列シャード ＆ 並列 `.sh` ターゲット分割 ([Makefile](../../../ulisp/Makefile))**
   - `test_scheme_shard_1`（`S1-BaseA`: 7 スイート + `test_all_passes` 前提）
   - `test_scheme_shard_2`（`S2-BaseB`: 11 スイート）
   - `test_scheme_shard_3`（`S3-LIR-C99`: 16 スイート）
   - `test_scheme_shard_4`（`S4-C99-E2E`: Scheme 部 12 スイート）
   - `test_scheme_shard_5`（`S5-Concurrency`: 5 スイート）
   - `test_c99_e2e_shells`: 上記 S4 完了後に 12 本の `.sh` 検証を並列実行可能に分離。
   - 補足: 単体実行時点から既存失敗していた `test_parallel_move_resolver`（`2.1b scratch selected is neither %r10 nor %r11 nor %r12 nor %rsp`）は隠蔽せず独立ターゲットのまま `test:` に残置し、本シャードでカバレッジ 100% の再現性を維持。

---

## 5. 完了条件 / Success Criteria (DoD)

- [x] [run_scheme_shard.scm](../../../ulisp/scripts/run_scheme_shard.scm) が `build/compiler_passes.scm` をシャードあたり 1 回のみロードし、`(exit 0)` を後続スキップなしで通過させつつ `(exit 1)`・例外・失敗カウンタ・CWE-22 不正パスで確実停止すること
- [x] `make -C ulisp -j4 test_scheme_shards` が全 5 シャード・51 スイート（＋ `test_all_passes` 1,034 件）を 100% PASS し、直列ベースライン比で大幅高速化（実時間 **56.60 秒**）されること
- [x] 個別テストターゲット（`make -C ulisp test_self_sast`, `make -C ulisp test_c99_lexer`）が従来どおり単体実行できること
- [x] `make -C ulisp lint_sexpr test_scheme_shards check_scheme_no_diff` がすべて PASS すること

---

## 6. 検証結果 / Verification Results

| 検証項目 | コマンド | 結果 | 備考 |
| :--- | :--- | :--- | :--- |
| **S 式括弧バランス検査** | `make -C ulisp lint_sexpr` | **PASS** (343 files balanced) | 新設ランナー含む全 343 ファイル正常 |
| **5 並列 CoW シャード全実行** | `time -p make -C ulisp -j4 test_scheme_shards` | **51/51 PASS (`real 56.60s`)** | `S1`: 7/7 (+ `test_all_passes` 1034/1034), `S2`: 11/11, `S3`: 16/16, `S4`: 12/12, `S5`: 5/5（`user 99.21s`, `sys 7.00s`） |
| **負例フェイルクローズ検査** | `run_scheme_shard.scm --tests ../etc/passwd` / `(exit 1)` | **PASS (both exit 1)** | CWE-22 トラバーサル拒否 ＆ `(exit 1)` 子プロセス失敗伝播を確認 |
| **単体ターゲット後方互換** | `make -C ulisp test_self_sast test_c99_lexer` | **37/37 & 75/75 PASS** | 既存の単体ターゲット呼び出しが影響なく動作 |
| **Scheme 非退行差分検証** | `make -C ulisp check_scheme_no_diff` | **PASS** (0 diff lines) | `baseline=414f752bf` に対し 2 スイート差分 0 |

- 注記: 既存の `test_parallel_move_resolver`（単体実行 `make -C ulisp test_parallel_move_resolver` 時点で `2.1b` アサーション失敗）はシャードに紛れ込ませず、`test:` 内の独立ターゲットとして切り分けた。また 12 本の `.sh` スイート（`test_c99_e2e_shells`）も並列実行可能な構成へ分離済み。
