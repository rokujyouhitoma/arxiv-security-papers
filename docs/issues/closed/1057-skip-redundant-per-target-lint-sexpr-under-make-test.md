---
ID: 1057
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-07
---

# [FEAT/ENH] `make -C ulisp test` 配下での重複 `lint_sexpr.py` 呼び出し（41 件）スキップ機構 (ID: 1057)

## 1. 概要 / Summary

[Makefile](../../../ulisp/Makefile) 内の `scripts/lint_sexpr.py` 呼び出し全 53 箇所（ビルド・コード生成・全体ゲート 12 箇所＋個別テスト用 41 箇所）のうち、個別テスト側の重複 41 箇所を共通マクロ `LINT_SEXPR_CHECK`＋環境/Make 変数 `SKIP_PER_TEST_LINT ?= 0` へ統一した。

あわせて一括ゲート `lint_sexpr` が個別 41 ターゲットで指定されていた全ファイル（欠落していた 36 ファイルを追加補完し、実展開 **379 ファイル**）を 100% 包含するよう同期したうえで、`make -C ulisp test` の Phase 1（`TEST_PREBUILD_TARGETS`）へ `lint_sexpr` を組み込み、Phase 2（並列テスト群）へ `SKIP_PER_TEST_LINT=1` を渡すことで、単体実行時の個別チェックを保持しつつ `make -C ulisp test` 配下での重複 Python プロセス起動をゼロ化した。

---

## 2. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [Makefile](../../../ulisp/Makefile) —
  - `SKIP_PER_TEST_LINT ?= 0` 変数および共通マクロ `LINT_SEXPR_CHECK` を定義
  - ビルド・コード生成・全体ゲート **12 箇所**（`compiler.scm`, `build/compiler_passes.scm`, `lint_sexpr`, `test_lint_sexpr`, `generate_spec_lir`, `generate_c99_parser`, `build/c_driver_runner.scm`, `build/meta/c_driver_env.sbi`, `build/c99_vm_in.scm`, `build/c99_frontend_in.scm`, `build/c99_driver_in.scm`, `build/c_driver_entry_in.scm`）は無条件ゲートのまま維持
  - 個別テスト・検査ターゲット **41 箇所**の `lint_sexpr.py` 呼び出しを `$(call LINT_SEXPR_CHECK,...)` へ置換
  - `lint_sexpr` に欠落 36 ファイルを追加補完し、41 個別ターゲットの 100% 上位集合（展開 379 ファイル）へ拡張
  - `TEST_PREBUILD_TARGETS` に `lint_sexpr` を追加し、`test:` Phase 2 呼び出しへ `SKIP_PER_TEST_LINT=1` を付与
- [x] [lint_sexpr.py](../../../ulisp/scripts/lint_sexpr.py) — 一括ターゲット `lint_sexpr` が全 379 ファイルの括弧バランスを漏れなく検証し PASS することを確認済み

---

## 3. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **全体括弧検査ゲートの偶発的バイパスによる構文欠陥見落とし** | CWE-693 / 品質ゲート迂回 | 1) 無条件ゲート 12 箇所（`lint_sexpr`, `test_lint_sexpr`, `compiler.scm`, `build/compiler_passes.scm`, 生成器・モジュールビルド群）は `SKIP_PER_TEST_LINT=1` を一切参照しない。<br>2) `TEST_PREBUILD_TARGETS` に `lint_sexpr` を組み込み、41 個別ターゲット全ファイルの上位集合（実検査 379 ファイル）を Phase 1 で検査してから Phase 2 へ `SKIP_PER_TEST_LINT=1` を渡す。<br>3) デフォルト `SKIP_PER_TEST_LINT ?= 0` により個別ターゲット直接実行時は従来通り毎回検査される。 |

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1057-skip-redundant-per-target-lint-sexpr`

1. **`SKIP_PER_TEST_LINT` ＆ `LINT_SEXPR_CHECK` マクロ定義 ([Makefile](../../../ulisp/Makefile))** — デフォルト `0` と条件付き起動マクロを導入。
2. **`lint_sexpr` 上位集合の監査・補完** — 41 個別ターゲットとの差分から未登録 36 ファイルを特定して `lint_sexpr` へ統合（不足 0 件・展開 379 ファイル）。
3. **41 個別ターゲットの共通マクロ置換** — 個別テスト 41 箇所を `$(call LINT_SEXPR_CHECK,...)` へ変換し、無条件ゲート 12 箇所を不変維持。
4. **`test:` Phase 1 / Phase 2 連携統合** — `TEST_PREBUILD_TARGETS` に `lint_sexpr` を追加し Phase 2 に `SKIP_PER_TEST_LINT=1` を付与。
5. **動作・網羅性・無条件ゲート検証** — 通常単体／スキップ単体／`SKIP_PER_TEST_LINT=1 lint_sexpr`／`make -n test`／`check_scheme_no_diff` の全 PASS を確認。

---

## 5. 完了条件 / Success Criteria (DoD)

- [x] 個別テスト用 **41 箇所** の `lint_sexpr.py` 呼び出しが `LINT_SEXPR_CHECK` 経由へ統一され、通常単体時は有効、`SKIP_PER_TEST_LINT=1` 時はスキップされること
- [x] 無条件ゲート **12 箇所**（`lint_sexpr`, `test_lint_sexpr`, `build/compiler_passes.scm`, `compiler.scm`, C99 モジュールビルド等）が `SKIP_PER_TEST_LINT=1` 下でも無条件実行されること
- [x] `TEST_PREBUILD_TARGETS` に `lint_sexpr` が含まれ、かつ 41 個別ターゲットの全ファイルを 100% 包含することが確認済みであること
- [x] `make -C ulisp -n test`、`make -C ulisp test_self_sast`、`make -C ulisp SKIP_PER_TEST_LINT=1 test_self_sast`、`make -C ulisp SKIP_PER_TEST_LINT=1 lint_sexpr`、`make -C ulisp check_scheme_no_diff` がすべて PASS すること

---

## 6. 検証結果サマリー / Verification Summary

| 検証項目 | コマンド / 条件 | 結果・実測値 |
| :--- | :--- | :--- |
| **上位集合 ＆ 呼び出し箇所数監査** | `make -C ulisp -n` 全展開 Python 監査スクリプト | `LINT_SEXPR_CHECK=41`, 無条件 `lint_sexpr.py=11` ＋ `test_lint_sexpr.py=1`, `missing=[]`（欠落 0 件） |
| **一括ゲート（通常）** | `make -C ulisp lint_sexpr` | PASS (`[PASS] S-expression parenthesis check passed for 379 file(s)`) |
| **一括ゲート（`SKIP_PER_TEST_LINT=1` 下無条件性）** | `make -C ulisp SKIP_PER_TEST_LINT=1 lint_sexpr` | **PASS**（スキップされず全 379 ファイルを検査） |
| **単体テスト（通常 vs スキップ）** | `make -C ulisp test_self_sast` 対 `SKIP_PER_TEST_LINT=1 test_self_sast` | 通常: 5 file(s) 検査後に 37/37 PASS ／ スキップ: 個別 lint 省略で 37/37 PASS |
| **`test:` 2 段階伝播ドライラン** | `make -C ulisp -n test` | Phase 1 `TEST_PREBUILD_TARGETS` に `lint_sexpr` 含まれ、Phase 2 へ `SKIP_PER_TEST_LINT=1` 伝播 |
| **Scheme 回帰ゼロ差分検査** | `make -C ulisp check_scheme_no_diff` | PASS (`0 diff lines across 2 Scheme suites (baseline=84112e14c)`) |
