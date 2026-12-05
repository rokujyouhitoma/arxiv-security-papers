---
ID: 1004
種別: Docs
優先度: Medium
ステータス: Open (New)
---

# [DOCS] AI 向け ULisp 開発クイックリファレンス（ulisp/docs/dev_cheatsheet.md）の整備 (ID: 1004)

## 1. 概要 / Summary

これまで AI エージェントが ULisp のコンパイラ修正・テスト・ベンチマーク計測を行う際、以下のような基礎的な環境知識を毎回 `Makefile` や複数ソースの検索（`grep` / `read_file`）で調べ直す必要があり、ターン数とトークンの消費、ならびにフラグ誤用（例：`gosh` 起動時のモジュール不足、`ULISP_CC_BIN` 指定漏れ）が発生していた。

本 Issue では、AI・開発者が迷わず最短手数で作業できるよう、1 枚完結のクイックリファレンス `ulisp/docs/dev_cheatsheet.md`（新規作成）を整備する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [AGENTS.md](../../.agents/AGENTS.md)
  - [Makefile](../../ulisp/Makefile)
  - [test_compile_musl.sh](../../ulisp/tests/test_compile_musl.sh) / [test_compile_lua.sh](../../ulisp/tests/test_compile_lua.sh)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] `ulisp/docs/dev_cheatsheet.md`（新規作成）
- [ ] [ulisp/docs/README.md](../../ulisp/docs/README.md)（または関連インデックスからの相対リンク追加・存在する場合）

---

## 4. 実装方針 / Implementation Plan

Target Branch: `docs/1004-create-ulisp-ai-developer-cheatsheet`

1. **`ulisp/docs/dev_cheatsheet.md` への必須記載項目の整備**:
   - **ホスト Scheme 実行コマンド**: `RUN_SCHEME`（`gosh -usrfi.9 -ugauche.uvector -ugauche.process -uscheme.file -uscheme.bitwise -uscheme.process-context -I ulisp`）と注意点
   - **ファイル別・ビルド依存と所要時間マップ**: どの `.scm` がどの `.o`（`backend_passes.o` 〜1m, `lir_passes.o` 〜12m 等）に対応し、`bin/ulisp-cc` / `ulisp-boot` 再ビルドに何分かかるか
   - **`musl` / Lua テスト実行手順**: `ULISP_CC_BIN`・`REBUILD_MUSL=1`・`REBUILD_LUA=1` の正確な環境変数指定と所要時間
   - **C99 最適化とセルフホスト制約チェックリスト**:
     - `lir/` では `(not (lir-body-scheme-lir? insts))` / `(car *lir-c99-mode*)`、`backend/` では `(eq? (car *backend-gc-mode*) 'c-tu)` のゲーティング必須箇所一覧
     - ローカル `set!` 禁止、2 引数 `+`/`-`/`*`/`append` 限定、ハードコード関数名禁止、`ulisp/` 相対リンク規則
   - **診断・デバッグ・品質ゲートコマンド一覧**: `test_c99_e2e`, `test_c99_pch_opt`, `test_aot`, `make py_compile` 等の用途別使い分け
2. **リンク整合・表記検証**:
   - 全リンクを相対パス（絶対パス 0 件）で記述し、参照先パスが実在することを確認する。

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] `ulisp/docs/dev_cheatsheet.md` が作成され、上記 4 カテゴリの正確な実測情報・コマンドが網羅されていること。
- [ ] 記載コマンド（`RUN_SCHEME`、`ULISP_CC_BIN`、主要 make ターゲット）と参照リンクが現在のリポジトリ実態（`ulisp/Makefile` 等）と 100% 一致していること。
- [ ] ドキュメント内に絶対パスリンクが存在しない（0 件）こと。
