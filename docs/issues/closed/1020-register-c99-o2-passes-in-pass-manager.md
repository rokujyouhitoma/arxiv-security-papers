---
ID: 1020
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] run-c99-o2-fixpoint-pipeline の未登録最適化関数を Pass Manager 宣言的スケジューリングへ統合 (ID: 1020)

## 1. 概要 / Summary

[pass_manager.scm](../../../ulisp/compiler/pass_manager.scm)（旧 L2380〜2395）の C99 向け `-O2` ドライバ `run-c99-o2-fixpoint-pipeline` において、`lir-fold-local-stack-addr-derefs`, `lir-inline-static-c99-functions`, `lir-elim-diamond-slot-joins`, `lir-ebb-heap-cse`, `lir-color-stack-slots-in-ir`, `lir-forward-stack-slots-in-ir` の 6 パスが Pass Manager 未登録のまま固定順で直接ネスト呼び出しされており、`:requires` / `:preserves` / `:invalidates` 解析キャッシュ契約、プロファイリング（`--time-passes`）、IR ダンプ（`--dump-after`）、パス無効化（`--disable-pass`）、VM 翻訳検証（`--verify-each-pass-vm`）といった宣言的スケジューリング基盤から外れていた。

本 Issue では、これら 6 つの C99 `-O2` 最適化パスを `pass-descriptor` として Pass Manager に正式登録し、`run-registered-pass` 経由の統一的な宣言的パイプライン制御へ統合した。

---

## 2. トレーサビリティ / Traceability

- 関連設計書: [DSN-33-12](../../designs/DSN-33-12-ulisp_pipeline_pass_nanopass_picopass_dag_architecture.md), [DSN-33-13](../../designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
- 関連仕様書: [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm)（`pass-133h`〜`pass-133m` 登録、`run-registered-pass` 新設、`run-c99-o2-fixpoint-pipeline` リファクタリング）
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm) / [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm)（`run-registered-pass` エクスポート追加）
- [x] [test_pass_manager.scm](../../../ulisp/tests/test_pass_manager.scm)（登録・`--disable-pass`・`--time-passes`・解析キャッシュ統計検証テスト `14.27`〜`14.29` 追加）
- [x] [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md)（Pass 133 節に `133h`〜`133m` 反映）
- ※ [133d_lir_c99_opt.scm](../../../ulisp/lir/133d_lir_c99_opt.scm) / [133c_lir_regalloc.scm](../../../ulisp/lir/133c_lir_regalloc.scm) / [c_driver.scm](../../../ulisp/driver/c_driver.scm) / [test_c99_pch_and_opt.scm](../../../ulisp/tests/test_c99_pch_and_opt.scm) は既存関数シグネチャ・ドライバ API 不変のまま統合完了（変更不要）。

---

## 4. 実装方針 / Implementation Plan

Target Branch: `refactor/1020-register-c99-o2-passes-in-pass-manager`

### 4.1 安全性・正当性リスクと緩和策
- **解析キャッシュ無効化漏れ・`L_lir_core` スキーマ違反（CWE-843 / 誤最適化）**: `:invalidates` 契約が不足すると stale な `cfg-dominators` / `variable-liveness` / `alias-sets` を後続パスが誤用する危険がある。
- **緩和策**: 各パスに適切な `:requires` / `:preserves` / `:invalidates` を宣言し、`run-registered-pass` が `run-single-pass` を通じて解析キャッシュ無効化・`--time-passes`・`--dump-after`・Self-SAST・`--verify-each-pass-vm` を自動執行する構造とした。

### 4.2 登録パス一覧と段階的実装ステップ
1. **`pass_manager.scm` への 6 パス登録（`make-pass-descriptor-with-opts`）**
   - `pass-133h-c99-local-addr-fold`: `lir-fold-local-stack-addr-derefs`（`'c99-opt`, opt-level 2, `L_lir_core -> L_lir_core`, `:invalidates '(variable-liveness alias-sets)`）
   - `pass-133i-c99-static-inline`: `lir-inline-static-c99-functions`（`'c99-opt`, opt-level 2, `L_lir_core -> L_lir_core`, `:invalidates '(cfg-dominators loop-info variable-liveness reaching-defs alias-sets)`）
   - `pass-133j-c99-diamond-slot-joins`: `lir-elim-diamond-slot-joins`（`'c99-opt`, opt-level 2, `L_lir_core -> L_lir_core`, `:requires '(cfg-dominators)`, `:invalidates '(cfg-dominators loop-info variable-liveness reaching-defs alias-sets)`）
   - `pass-133k-c99-ebb-heap-cse`: `lir-ebb-heap-cse`（`'c99-opt`, opt-level 2, `L_lir_core -> L_lir_core`, `:requires '(alias-sets)`, `:preserves '(cfg-dominators)`, `:invalidates '(variable-liveness)`）
   - `pass-133l-c99-stack-slot-coloring`: `lir-color-stack-slots-in-ir`（`'c99-opt`, opt-level 2, `L_lir_core -> L_lir_core`, `:requires '(variable-liveness)`, `:preserves '(cfg-dominators)`, `:invalidates '(variable-liveness alias-sets)`）
   - `pass-133m-c99-stack-slot-forward`: `lir-forward-stack-slots-in-ir`（`'c99-opt`, opt-level 2, `L_lir_core -> L_lir_core`, `:preserves '(cfg-dominators)`, `:invalidates '(variable-liveness alias-sets)`）
2. **`run-c99-o2-fixpoint-pipeline` の宣言的リファクタリング**
   - `run-registered-pass` を新設し、6 パスおよび再クリーンアップ時の `pass-133c-lir-ext-fold` / `pass-133g-lir-reg-coalesce` 呼び出しを統合。
   - ハードコードされていた手動 `(pass-vm-tv-verify-step! 'pass-133h-stack-slot-coloring ...)` を `run-single-pass` 標準フックへ統一。
3. **単体テストと仕様書更新**
   - [test_pass_manager.scm](../../../ulisp/tests/test_pass_manager.scm) にテスト `14.27`〜`14.29` を追加。
   - [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md) に `pass-133h`〜`pass-133m` を追記。

---

## 5. 完了条件 / Success Criteria (DoD) & 検証結果

- [x] 6 つの C99 `-O2` 最適化が [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm) に登録され、`run-c99-o2-fixpoint-pipeline` が `run-registered-pass` 経由で実行されることを確認（`--time-passes` / `--dump-after` / `--disable-pass` / `--verify-each-pass-vm` 対応）。
- [x] `make -C ulisp test_pass_manager`（197/197 PASS）、`make -C ulisp test_pass_vm_tv`（12/12 PASS）、`make -C ulisp test_c99_pch_opt`（28/28 ＆ 18/18 E2E PASS）、`make -C ulisp test_c99_e2e`（14/14 PASS）、`make -C ulisp check_scheme_no_diff`（0 diff across 2 suites, baseline=`2235dd42c`）、`make -C ulisp test_fast`（Tier 1〜3 PASS）が 100% PASS。
- [x] `./ulisp/bootstrap.sh`（Stage 0a Self-SAST: 0 violation(s)、Stage 0b Proof: 5/5 proved, 4 theorem erased、Stage 0c Self-DAST: 48/48 PASS、`stage2-modular == stage3-modular` ELF SHA-256: `48f56c2b41900938b203d4f996909992af01b8f12edfc867bc2df7d625e222eb`）および `lint_sexpr`（330 files balanced）・`verify_zero_gauche` が PASS。
- [x] [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md) が最新の登録パス一覧と同期済み（絶対パス・リンク切れ 0 件）。
