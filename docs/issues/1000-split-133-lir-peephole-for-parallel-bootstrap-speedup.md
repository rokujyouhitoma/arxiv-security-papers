---
ID: 1000
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] 133_lir_peephole.scm（約10,000行）の責務別分割による並列ブートストラップ律速解消 (ID: 1000)

## 1. 概要 / Summary

現在 `ulisp/lir/133_lir_peephole.scm` は約 10,000 行に達しており、`make -C ulisp -j4` による 3-Stage モジュラーブートストラップ（Stage 1〜3）において、他の 5 モジュール（`ulisp_stdlib`, `compiler_base`, `frontend_passes`, `backend_passes`, `compiler_driver`）が数分で完了する一方、`lir_passes` 単体のコンパイルに約 10〜12 分を要し全体のボトルネック（クリティカルパス）となっている。

本 Issue では、`133_lir_peephole.scm` を責務別の小規模ファイル（定数畳み込み・ウィンドウ最適化、DSE／スタック転送、Linear Scan レジスタ割付、C99 静的関数インライナ、汎用 Peephole 等）へ整理・分割し、ブートストラップ時のモジュール並列度を向上させてクリティカルパスを 10〜12 分から 3〜4 分水準へ短縮する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [Issue #973 (`133_lir_peephole.scm` のパス分解・SSA 最適化)](closed/973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md)
  - [Issue #968 (x86-64 バックエンド 5 分割)](closed/968-split-x86-64-backend-and-eliminate-raw-asm-peephole-matching.md)
  - [Issue #967 (C99 フロントエンド 3 分割)](closed/967-split-c99-lower-to-lir-into-modular-nanopasses.md)
  - [133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm)（責務別サブモジュール群への分割）
- [ ] `ulisp/lir/133a_*.scm` 〜 `ulisp/lir/133e_*.scm` 等（新規分割ファイル群）
- [ ] [Makefile](../../ulisp/Makefile) / [test.sh](../../ulisp/test.sh) / モジュラー連結ルール（`compiler_passes.scm` / `lir_passes_in.scm` 等）

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1000-split-133-lir-peephole-for-parallel-bootstrap-speedup`

1. **責務境界の棚卸しと分割設計**:
   - `133_lir_peephole.scm` 内の関数群を相互依存・初期化順序に従って以下に分類・分離する：
     - `133a_lir_const_window.scm`: 定数畳み込み・ウィンドウピープホール・到達不能ブロック削除
     - `133b_lir_dse_forward.scm`: スタック DSE・単一定義／フォールスルー転送・スロット圧縮
     - `133c_lir_regalloc.scm`: 生存解析・Linear Scan レジスタ割付・分岐保持拡張
     - `133d_lir_c99_inline.scm`: C99 静的関数インライナ・C99 専用終盤ピープホール
2. **モジュラー並列ユニットの細分化**:
   - `lir_passes` モジュール（またはサブモジュール並列コンパイル＋リンク）を 2〜3 ユニットへ分割し、`-j4` 実行時に CPU コアを均等活用できるよう `ulisp/Makefile` のターゲットを更新する。
3. **セルフホスト制約 ＆ ビット同一性検証**:
   - グローバル変数参照・定義順を厳密に保ち、分割前後で生成 LIR / アセンブリ（`.s`）および Lua 5.4.7 33 TU のコンパイル結果が完全に一致することを確認する。

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] `133_lir_peephole.scm` が責務別サブファイル群へクリーンに分割され、ローカル `set!` や `(gauche ...)` 依存ゼロ・Self-SAST 違反 0 件を満たすこと。
- [ ] `-j4` モジュラーブートストラップの各ステージ所要時間（特に `lir_passes` 系）が短縮されたことを実測タイムスタンプで確認すること。
- [ ] `make -C ulisp test`、3-Stage ブートストラップ（Stage 2 == Stage 3）、`test_133_lir_peephole`、および `make py_compile` が 100% PASS すること。
