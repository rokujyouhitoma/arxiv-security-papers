---
ID: 1055
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-07
---

# [FEAT/ENH] AOT テスト 38 ターゲットの事前ビルド済み `build/ulisp_stdlib.o` リンク移行 (ID: 1055)

## 1. 概要 / Summary

現在 `make -C ulisp test` 配下の AOT コンパイル系テストのうち、標準 `$(ULISP_STD_LIBS)` を使用する **33 ターゲット**（`test_exceptions`, `test_srfi1` 等）＋特殊 GC/拡張構成 **5 ターゲット**（`test_gc_*`）が、毎回 `cat $(ULISP_STD_LIBS) tests/test_*.scm` を生成してテストごとに標準ライブラリ全体を再コンパイル・アセンブルしていた（[Makefile](../../../ulisp/Makefile) の `test_arena` や `test_numeric_tower` 等は事前ビルド済み `build/ulisp_stdlib.o` リンク方式を採用）。

`build/ulisp_stdlib.o` を 1 回だけコンパイルしてリンク＋マクロ定義（[stdlib_macros.scm](../../../ulisp/lib/stdlib_macros.scm)）の読み込みへ統一する共通マクロ `RUN_AOT_STDLIB_TEST` を導入し、互換な **28 ターゲット**を事前ビルド済みリンク方式へ移行した（別コンパイル・`(!allow-extern #t)` 非互換の **5 ターゲット**および特殊 GC **5 ターゲット**は理由コメント付きで `$(ULISP_STD_LIBS)` を維持）。

---

## 2. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [Makefile](../../../ulisp/Makefile) — 共通マクロ `RUN_AOT_STDLIB_TEST` を追加し、互換な **28 ターゲット**を `build/ulisp_stdlib.o` + [stdlib_macros.scm](../../../ulisp/lib/stdlib_macros.scm) リンク方式へ移行。`(!allow-extern #t)` / 別オブジェクト初期化非互換の **5 ターゲット**（`test_record`, `test_srfi_180`, `test_srfi_101`, `test_file_port`, `test_max_min`）および特殊 GC フラグを使う **5 ターゲット**（`test_gc_ephemeron`, `test_gc_growth`, `test_gc_profile`, `test_gc_hybrid`, `test_gc_stress`）は理由コメント付きで `$(ULISP_STD_LIBS)` レシピを維持。
- [x] [stdlib_macros.scm](../../../ulisp/lib/stdlib_macros.scm) — 既存マクロ定義のみで 28 ターゲット全件が追加修正なしにコンパイル・リンク・PASS することを確認済み。

### 移行状況内訳 (38 ターゲット)

- **移行完了（28 ターゲット, `RUN_AOT_STDLIB_TEST`）**:
  `test_exceptions`, `test_values`, `test_call_cc`, `test_eqv`, `test_syntax_rules`, `test_ports`, `test_promise`, `test_case_lambda`, `test_stdlib`, `test_base_procedures`, `test_srfi1`, `test_srfi_133`, `test_srfi_151`, `test_srfi_143`, `test_yellow_docket_macros`, `test_srfi_115`, `test_srfi_214`, `test_srfi_135`, `test_hashtable`, `test_letrec_star`, `test_string_to_number`, `test_format`, `test_sort`, `test_bignum`, `test_ieee754`, `test_printer`, `test_char`, `test_process_context`
- **`$(ULISP_STD_LIBS)` 維持（5 ターゲット — 分割コンパイル・`(!allow-extern #t)` 非互換）**:
  - `test_record`: `define-library` 内の `define-record-type` でエクスポートされたアクセス手順に対して `(!allow-extern #t)` 下で直接 `ulisp_fn_*` 参照が出力されリンクエラーとなる。
  - `test_srfi_180`: `lib/json.scm` の `make-parameter` グローバル束縛（`json-nesting-depth-limit` 等）に対して直接 `ulisp_fn_*` 参照が出力されリンクエラーとなる。
  - `test_srfi_101`: プロシージャエイリアス束縛（`list->rlist` / `rlist->list`）に対して直接 `ulisp_fn_*` 参照が出力されリンクエラーとなる。
  - `test_max_min`: トップレベル手順エイリアス（`(define my-max max)` / `(define my-min min)`）に対して直接 `ulisp_fn_*` 参照が出力されリンクエラーとなる。
  - `test_file_port`: `build/ulisp_stdlib.o` が `current-output-port` パラメータセル（`ulisp_gvar__starcurrent_output_port_cell_star`）をモジュール初期化子経由で再初期化しないため、別オブジェクト間での動的ポートリダイレクト（`with-output-to-file`）が反映されない。
- **`$(ULISP_STD_LIBS)` 維持（5 ターゲット — 特殊 GC / デバッグ構成）**:
  `test_gc_ephemeron`, `test_gc_growth`, `test_gc_profile`, `test_gc_hybrid`, `test_gc_stress`

---

## 3. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **古い `build/ulisp_stdlib.o` 参照による ABI/シンボル不整合** | CWE-682 / ビルド整合性 | `build/ulisp_stdlib.o` の Make 依存関係に `$(ULISP_STD_LIBS)` と `$(COMPILER_DEP)` を維持し、標準ライブラリ更新時は自動再ビルドされることを保証する。 |
| **並列テスト実行時の中間 `.s` / `.o` 競合** | CWE-362 | 各ターゲットは固有の `build/<target>_input.scm` / `.s` / `.o` / バイナリパスを使用し、共有 `build/ulisp_stdlib.o` は事前構築後に読み取り専用入力としてリンクする。 |

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1055-link-precompiled-stdlib-in-aot-tests`

1. **`build/ulisp_stdlib.o` リンキング規約の確認 ([Makefile](../../../ulisp/Makefile))**
   - `build/ulisp_stdlib.o` が公開するシンボル群と `(!allow-extern #t)` + `lib/stdlib_macros.scm` を使う既存パターンを確認した。
2. **`RUN_AOT_STDLIB_TEST` 共通マクロ実装 ＆ 28 ターゲット移行**
   - `RUN_AOT_STDLIB_TEST` で `(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)` ＋ `lib/stdlib_macros.scm` ＋対象ソースを生成・コンパイルし、リンク時に `build/ulisp_stdlib.o` を結合するよう実装。
   - 非互換の 5 ターゲットを特定・原因分離し、`$(ULISP_STD_LIBS)` 直接コンパイルへ戻して理由コメントを付与した。
3. **実測ベンチマーク ＆ 全件回帰検証**
   - 移行前後のコンパイル所要時間比較、対象 33 ターゲット＋GC 5 ターゲットの 100% PASS、`lint_sexpr` および `check_scheme_no_diff` の PASS を確認した。

---

## 5. 完了条件 / Success Criteria (DoD)

- [x] `build/ulisp_stdlib.o` リンク方式に移行した全 AOT ターゲット（28 ターゲット）が 100% PASS すること
- [x] `$(ULISP_STD_LIBS)` 毎回再コンパイル比較で明確なビルド・テスト時間短縮が確認できること（3 ターゲットベンチマーク `11.77s -> 0.97s`, **12.1x 高速化**）
- [x] `make -C ulisp lint_sexpr` および対象 33 ターゲット＋GC 5 ターゲットがすべて PASS すること

---

## 6. 検証結果サマリー / Verification Summary

| 検証項目 | コマンド / 条件 | 結果・実測値 |
| :--- | :--- | :--- |
| **3 ターゲット事前ベンチマーク (移行前)** | `make -C ulisp test_exceptions test_srfi1 test_bignum` (`$(ULISP_STD_LIBS)` 直接コンパイル) | `real 11.77s` (`user 8.65s`, `sys 2.27s`) — PASS (`exceptions`: 11/11, `srfi-1`: 104/104, `bignum`: 161/161) |
| **3 ターゲット事後ベンチマーク (移行後)** | `time -p make -C ulisp test_exceptions test_srfi1 test_bignum` (`build/ulisp_stdlib.o` リンク) | **`real 0.97s`** (`user 0.57s`, `sys 0.31s`) — **12.1x 高速化**、全アサーション PASS |
| **全 33 標準テストターゲット一括実行** | `time -p make -C ulisp -j4 <33 targets>` (28 移行 + 5 `ULISP_STD_LIBS` 維持, `-k` なし) | **33/33 PASS** (`grep -c "\[RESULT\]" = 33`, exit 0), **`real 9.76s`** (`user 28.02s`, `sys 8.64s`) |
| **特殊 GC 5 ターゲット実行** | `time -p make -C ulisp -j4 test_gc_ephemeron test_gc_growth test_gc_profile test_gc_hybrid test_gc_stress` | **5/5 PASS** (exit 0), `real 14.43s` (`user 21.87s`, `sys 5.42s`) |
| **S 式構文チェック ＆ スキーム差分検査** | `make -C ulisp lint_sexpr check_scheme_no_diff` | PASS (`343 file(s)` 括弧バランス正常 / `0 diff lines across 2 Scheme suites`) |
