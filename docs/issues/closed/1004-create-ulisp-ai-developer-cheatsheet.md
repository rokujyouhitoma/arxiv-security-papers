---
ID: 1004
種別: Docs
優先度: Medium
ステータス: Closed
完了日: 2026-12-06
---

# [DOCS] AI 向け ULisp 開発クイックリファレンス（ulisp/docs/dev_cheatsheet.md）の整備 (ID: 1004)

## 1. 概要 / Summary

これまで AI エージェントが ULisp のコンパイラ修正・テスト・ベンチマーク計測を行う際、以下のような基礎的な環境知識を毎回 `Makefile` や複数ソースの検索（`grep` / `read_file`）で調べ直す必要があり、ターン数とトークンの消費、ならびにフラグ誤用（例：`gosh` 起動時のモジュール不足、`ULISP_CC_BIN` 指定漏れ）が発生していた。

本 Issue では、AI・開発者が迷わず最短手数で作業できるよう、1 枚完結のクイックリファレンス [dev_cheatsheet.md](../../../ulisp/docs/dev_cheatsheet.md) を新規作成し、[README.md](../../../ulisp/docs/README.md) へ登録した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [AGENTS.md](../../../.agents/AGENTS.md)
  - [Makefile](../../../ulisp/Makefile)
  - [test_compile_musl.sh](../../../ulisp/tests/test_compile_musl.sh) / [test_compile_lua.sh](../../../ulisp/tests/test_compile_lua.sh)
  - [Issue #1000 (LIR 4並列モジュール化)](1000-split-133-lir-peephole-for-parallel-bootstrap-speedup.md)
  - [Issue #1001 (`test_fast` ＆ `-j4 test`)](1001-add-tiered-test-fast-and-parallel-test-execution.md)
  - [Issue #1002 (`check_scheme_no_diff` 10秒ゲート)](1002-add-scheme-mode-zero-diff-fast-gate.md)
  - [Issue #1003 (`--dump-after` / `--fn` / `--disable-pass`)](1003-add-compiler-pass-dump-and-disable-bisect-flags.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [dev_cheatsheet.md](../../../ulisp/docs/dev_cheatsheet.md)（新規作成）
- [x] [README.md](../../../ulisp/docs/README.md)（`dev_cheatsheet.md` への相対リンク追加・連番整理）

---

## 4. 実装方針 / Implementation Plan

Target Branch: `docs/1004-create-ulisp-ai-developer-cheatsheet`

1. **[dev_cheatsheet.md](../../../ulisp/docs/dev_cheatsheet.md) への必須記載項目の整備**:
   - **ホスト Scheme 実行コマンド（`RUN_SCHEME`）**: `gosh` 全必須モジュールフラグ、`USE_GOSH=0`（ILisp）フォールバック、および `--nostdlib` 時の注意点を整理した。
   - **モジュール別・ビルド依存と所要時間マップ**: Issue #1000 の LIR 4 分割（`LIR_CORE_PASSES` / `LIR_SSA_PASSES` / `LIR_PEEP_PASSES` / `LIR_C99_OPT_PASSES`）を含む `MODULAR_MODULES` 8 モジュール構成、`bin/ulisp-cc`・`bin/ulisp-boot` 再ビルド手順を整理した。
   - **`musl` / Lua 5.4.7 テスト実行手順**: `ULISP_CC_BIN`、`REBUILD_MUSL=1`、`REBUILD_LUA=1`、`compile_musl` / `compile_lua` / `test_lua_e2e` / `profile_lua` を明記した。
   - **C99 最適化とセルフホスト制約チェックリスト**: `lir-body-scheme-lir?` / `*lir-c99-mode*` / `(eq? (car *backend-gc-mode*) 'c-tu)` ゲーティング、ローカル `set!` 禁止、2 引数限定プリミティブ、ハードコード関数名禁止、相対パスリンク規約を整理した。
   - **診断・バイセクト・品質ゲートコマンド一覧**: `check_scheme_no_diff`、`test_fast`、`make -C ulisp -j4 test`、`--dump-after` / `--fn` / `--disable-pass`、`test_c99_e2e`、`test_c99_pch_opt`、`test_passes`、`make py_compile` を整理した。
2. **インデックス登録とリンク整合検証**:
   - [README.md](../../../ulisp/docs/README.md) に `dev_cheatsheet.md` への相対リンクを追加し、リンク先実在・絶対パス 0 件を自動検証した。

---

## 5. 完了条件 / Success Criteria (DoD)

- [x] [dev_cheatsheet.md](../../../ulisp/docs/dev_cheatsheet.md) が作成され、上記 5 カテゴリの正確な実測情報・コマンドが最新リポジトリ実態（#1000〜#1003 反映済み）と 100% 一致して網羅されていること。
- [x] [README.md](../../../ulisp/docs/README.md) から `dev_cheatsheet.md` への相対リンクが追加されていること。
- [x] ドキュメント内に絶対パスリンクが存在しない（0 件）こと、および全リンク先ファイルの実在確認と `make py_compile` が PASS すること。
