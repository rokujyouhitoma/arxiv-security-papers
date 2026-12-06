---
ID: 1002
種別: Feature
優先度: High
ステータス: Closed
完了日: 2026-12-06
---

# [FEAT/ENH] 10秒「Scheme モード無影響（Zero-Diff）ゲート」（check_scheme_no_diff）の新設 (ID: 1002)

## 1. 概要 / Summary

Issue `#992` 等における C99 向け最適化追加において、Stage 3 モジュラーブートストラップ（約 20〜30 分）が失敗した主因は、**C99 (`c99?` / `'c-tu`) 専用であるべき最適化や判定が Scheme モード側へ漏れ出し、Scheme コード生成を意図せず変化させたこと**（例：`%imul` 強度低減による `OF` フラグ破壊、`lir-forward-stack-slots` のフォールスルー誤適用等）であった。

しかし現状ではそれを検知する軽量ゲートが無く、毎回 20 分以上の `test_aot` を完走させて初めて異常に気づく状態となっていた。本 Issue では、代表的な Scheme ソース（`runtime_smoke` および `arith_control`）について基準コミット出力キャッシュ（`build/scheme_no_diff_cache/<sha>/`）と現行コンパイラの出力アセンブリ差分が 0 行であることを **10 秒前後で検証する `make -C ulisp check_scheme_no_diff` ゲート** を新設した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [Issue #989 (C99 専用最適化ゲートの恒久修正)](989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md)
  - [Issue #992 (C99 / Lua 5.4.7 実行速度での GCC -O2 撃破)](992-beat-gcc-execution-speed-on-lua-547-workloads.md)
  - [Issue #1001 (`test_fast` 1〜2分 Fail-Fast ＆ 並列実行化)](1001-add-tiered-test-fast-and-parallel-test-execution.md)
  - [Makefile](../../../ulisp/Makefile)
  - [check_scheme_no_diff.sh](../../../ulisp/tests/check_scheme_no_diff.sh)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [Makefile](../../../ulisp/Makefile)（`.PHONY` への `check_scheme_no_diff` 追加、`check_scheme_no_diff` ターゲット定義、`test_fast` Tier 1 への統合）
- [x] [check_scheme_no_diff.sh](../../../ulisp/tests/check_scheme_no_diff.sh)（新規作成：基準コミットキャッシュと現行 `compiler.scm` 間の Scheme コード生成ゼロ差分検証スクリプト）

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1002-add-scheme-mode-zero-diff-fast-gate`

1. **検証スクリプト [check_scheme_no_diff.sh](../../../ulisp/tests/check_scheme_no_diff.sh) の実装**:
   - 並列実行（`-j4`）安全のため、`build/check_scheme_no_diff_$$`（`trap 'rm -rf "$TMP_DIR"' EXIT`）を一時ディレクトリとして使用し、キャッシュ書き込みも一時ファイル経由の `mv -f` で原子化した。
   - 基準出力は `ULISP_BASELINE_REF`（既定 `HEAD`）のソースを `git show` で組み立ててコンパイルし、`build/scheme_no_diff_cache/<sha>/` へキャッシュする（`ULISP_BASELINE_COMPILER` による外部指定も可）。
   - 代表的な Scheme 入力 2 スイート（`runtime_smoke`: `lib/stdlib_macros.scm` + `tests/test_scheme_runtime.scm`、`arith_control`: 整数算術・再帰・クロージャ・`letrec`・ベクタ・制御構文）を現行 `compiler.scm` でコンパイルし、`diff -u` で完全一致（0 行）を検証する。
   - 差分検出時は差分行数と先頭 diff を出力して即座に非 0 終了し、`ALLOW_SCHEME_CODEGEN_DIFF=1` 指定時のみ `[WARN]` を出力して exit 0 を許可する。
2. **10 秒以内完了の保証と自己診断**:
   - ウォームキャッシュ実測 **0m8.510s**（コールドキャッシュ実測 **0m14.264s**）で完了することを確認した。
3. **[Makefile](../../../ulisp/Makefile) および `test_fast` への統合**:
   - `.PHONY` に `check_scheme_no_diff` を追加し、`check_scheme_no_diff: compiler` ターゲットを定義した。
   - `test_fast`（[Issue #1001](1001-add-tiered-test-fast-and-parallel-test-execution.md)）の Tier 1 に `check_scheme_no_diff` を組み込んだ。

---

## 5. 完了条件 / Success Criteria (DoD)

- [x] `time make -C ulisp check_scheme_no_diff` が約 10 秒以内で完了し、差分 0 行で PASS すること（実測: ウォームキャッシュ **0m8.510s** / コールドキャッシュ **0m14.264s**、0 diff lines）。
- [x] 一時的に Scheme 側出力を 1 行変化させたネガティブテストで、diff 行数を表示して非 0 終了すること（`14 diff line(s)` 検出・Exit 2、および `ALLOW_SCHEME_CODEGEN_DIFF=1` で `[WARN]` + Exit 0 のバイパス動作を確認）。
- [x] `make -C ulisp -j4 test_fast`（実測 **0m58.528s**）、`make -C ulisp test_c99_e2e`（14/14 PASS）、`make py_compile` がすべて PASS すること。
- [x] 全 Markdown リンクが相対パスであること（絶対パス 0 件）。
