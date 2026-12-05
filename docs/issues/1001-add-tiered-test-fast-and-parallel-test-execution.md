---
ID: 1001
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] make -C ulisp test の階層化（test_fast 1〜2分 Fail-Fast スイート新設 ＆ -j4 並列実行化） (ID: 1001)

## 1. 概要 / Summary

現在 `make -C ulisp test` は、多数の独立した Scheme/C99/PEG テストスイートと重い 3-Stage ブートストラップ（`test_aot`）が単一経路で逐次実行される構造となっており、全体完了まで約 50〜60 分を要する。また、後段の重要スイート（`test_c99_e2e` / `test_c99_pch_opt` / `test_aot`）の失敗に気づくまでに長時間の待ち時間が発生し、開発・AI デバッグ時のターンアラウンドが著しく悪い。

本 Issue では、（1）1〜2 分で主要リグレッションを検知する Fail-Fast 階層ターゲット `make -C ulisp test_fast` の新設、（2）ビルドディレクトリ・一時ファイルの衝突排除による `make -C ulisp -j4 test` の安全な並列実行対応を実施する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [Makefile](../../ulisp/Makefile)
  - [test.sh](../../ulisp/test.sh)
  - [Issue #999 (インメモリ・パイプライン＆常駐バッチ実行基盤)](closed/999-implement-in-memory-compiler-pipeline-and-batch-test-runner.md)
  - [Issue #1002 (`check_scheme_no_diff` 10秒ゲート)](1002-add-scheme-mode-zero-diff-fast-gate.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [Makefile](../../ulisp/Makefile)（`test_fast` ターゲット追加、テストターゲットの並列安全化）
- [ ] [test_c99_e2e_hello.sh](../../ulisp/tests/test_c99_e2e_hello.sh) / その他 `tests/*.sh`（並列実行時の一時パス競合解消）

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1001-add-tiered-test-fast-and-parallel-test-execution`

1. **`test_fast` ターゲットの新設（目安 1〜2 分）**:
   - S 式括弧チェック・Gauche 依存ゼロ検査・`check_scheme_no_diff`（[Issue #1002](1002-add-scheme-mode-zero-diff-fast-gate.md)）
   - C99 ユニット／E2E コア（`test_c99_e2e`, `test_c99_pch_opt`, `test_c99_int_lowering`, `test_passes`）
   - Scheme 基本スモーク
   を短い順に Fail-Fast 実行する `make -C ulisp test_fast` を定義する。
2. **各テストスイートの一時ファイル隔離（並列実行安全化）**:
   - `build/*` や一時ランナー名・中間 `.s`/`.o` が別ターゲット間で衝突しないよう、ターゲット固有のサブディレクトリ（例：`build/tmp_<target>/` または `mktemp -d`）へ隔離する。
3. **トップレベル `test` の段階・並列実行対応**:
   - `make -C ulisp -j4 test` 実行時に独立したテストターゲット群が並列走行し、全体所要時間が大幅に短縮されるよう依存関係（prerequisite）を整理する。

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] `make -C ulisp test_fast` が 2 分以内（実測記録）で完了し、主要な C99・LIR・Scheme 回帰を捕捉できること。
- [ ] `make -C ulisp -j4 test` が一時ファイル競合やレースコンディションなく 100% PASS し、直列実行比で明確な高速化が確認できること。
- [ ] ルート `make py_compile` を含め全テストが PASS すること。
