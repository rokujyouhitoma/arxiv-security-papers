---
ID: 1002
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] 10秒「Scheme モード無影響（Zero-Diff）ゲート」（check_scheme_no_diff）の新設 (ID: 1002)

## 1. 概要 / Summary

Issue `#992` 等における C99 向け最適化追加において、Stage 3 モジュラーブートストラップ（約 20〜30 分）が失敗した主因は、**C99 (`c99?` / `'c-tu`) 専用であるべき最適化や判定が Scheme モード側へ漏れ出し、Scheme コード生成を意図せず変化させたこと**（例：`%imul` 強度低減による `OF` フラグ破壊、`lir-forward-stack-slots` のフォールスルー誤適用等）であった。

しかし現状ではそれを検知する軽量ゲートが無く、毎回 20 分以上の `test_aot` を完走させて初めて異常に気づく状態となっていた。本 Issue では、代表的な Scheme ソース数本（例：`050_cp0.scm`, `compiler/nanopass.scm` 等）について基準バイナリと変更後コンパイラの出力アセンブリ（または LIR）差分が 0 行であることを **10 秒前後で検証する `make -C ulisp check_scheme_no_diff` ゲート** を新設する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [Issue #989 (C99 専用最適化ゲートの恒久修正)](closed/989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md)
  - [Issue #992 (C99 / Lua 5.4.7 実行速度での GCC -O2 撃破)](closed/992-beat-gcc-execution-speed-on-lua-547-workloads.md)
  - [Makefile](../../ulisp/Makefile)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [Makefile](../../ulisp/Makefile)（`check_scheme_no_diff` ターゲット追加および `test_fast` への統合）
- [ ] `ulisp/tests/check_scheme_no_diff.sh`（基準バイナリ／変更後バイナリ間のゼロ差分検証スクリプト）

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1002-add-scheme-mode-zero-diff-fast-gate`

1. **検証対象・基準出力の設計**:
   - 代表的な Scheme ファイル（または `compiler_base` のサブセット）を入力とし、ホスト Scheme（またはキャッシュ済み `ulisp-boot` 基準出力）と新規構築コンパイラ生成アセンブリ／LIR の完全一致を検証する。
   - Scheme 自体の最適化を変更する Issue では明示的フラグ（例：`ALLOW_SCHEME_CODEGEN_DIFF=1`）で上書き可能にしつつ、通常時・C99 最適化時は **ゼロ差分を強制** する。
2. **10 秒以内完了の保証**:
   - フルビルドを伴わない単一入力コンパイル＋`diff -u`（`gosh` または `stage1` 単発実行）により約 10 秒以内で合否を返す。
3. **品質ゲート統合**:
   - `make -C ulisp check_scheme_no_diff` として独立実行可能にし、`test_fast`（[Issue #1001](1001-add-tiered-test-fast-and-parallel-test-execution.md)）の先頭段階へ組み込む。

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] `make -C ulisp check_scheme_no_diff` が約 10 秒以内に完了し、Scheme コード生成に意図しない変更が入った場合は即座に diff 行数を表示して非 0 終了すること。
- [ ] C99 モード専用変更に対して正常に PASS（差分 0 行）し、意図的に Scheme LIR/Backend の `c99?` ゲートを外したテストで確実に失敗検知できること。
- [ ] `make -C ulisp test_c99_e2e`・`make py_compile` 等に悪影響を与えないこと。
