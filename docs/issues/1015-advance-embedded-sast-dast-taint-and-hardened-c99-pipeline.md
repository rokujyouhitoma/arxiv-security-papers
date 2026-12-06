---
ID: 1015
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] 内蔵 SAST/DAST 高度化：MIR クロス言語テイント・Proof 連動計装・Pass 160 ハードニング C99 ＆ 四重オラクル統合 (ID: 1015)

## 1. 概要 / Summary

[Issue #993](closed/993-implement-self-sast-fused-attopass-and-sarif-gate.md)（Self-SAST Fused attopass ＆ SARIF 基盤）および [Issue #996](closed/996-implement-self-dast-peg-fuzzing-triple-oracle-and-shrinking.md)（PEG 反転ファジング・3 重差分オラクル・Shrinker）で構築した初期 SAST/DAST 基盤を、[DSN-33-45](../designs/DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md) に基づき次の 4 軸で高度化・閉ループ統合する。

1. **SAST の構造検査からデータフロー・クロス言語テイント＆証明連携への拡張**
   - 表層 CST 監査（C99 向け `frontend-attopass`：フォーマット文字列 CWE-134、暗黙符号変換 CWE-190/195、危険マクロ展開）の導入。
   - 共通 MIR SSA 上の疎なクロス言語テイント追跡（Scheme/DSL ⇄ C99 FFI 境界）と、Proof-Guided 選択的計装（証明済み箇所はゼロオーバーヘッド、未証明/テイント到達箇所のみ境界チェック・Fuel 注入）。
   - 構造化診断 S 式（`ast-path` ＋ `fix-hint`）による AI エージェント向け最小 `(patch ...)` 自動修復ループの標準化。
2. **DAST・四重差分オラクル・メタモルフィック変異の強化**
   - 既存 3 重差分オラクル（Now / LIR Shadow VM / Native ELF）に **Pass 160（C99 出力 → GCC/Clang）** を第 4 経路として接続し、束縛時間摂動・死分岐/最適化切替によるメタモルフィック差分検証を統合する。
3. **Pass 160（C99 バックエンド）のセキュリティ特化出力モード追加**
   - `--emit-hardened-c99`: レガシー C99（および Scheme/DSL + C99 混在コード）のマクロ正規化＋SAST/Proof 連動境界チェック・Fuel 注入済みポータブル単一 C99 生成。
   - `--emit-libfuzzer-harness`: `LLVMFuzzerTestOneInput` 互換ラッパー自動生成による libFuzzer / AFL++ ＆ ASan/UBSan 連携。
4. **ブートストラップ閉ループ品質ゲートの完全統合**
   - `bootstrap.sh`（Stage 1 → Stage 2 → Stage 3）における Self-SAST 違反 0 件および時間制限付き Self-DAST 通過の必須ゲート化。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-45 (ULisp コンパイラ内蔵 SAST/DAST・ハードニング C99 設計書)](../designs/DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)
  - [DSN-33-42 (LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [Issue #993 (Self-SAST Fused attopass & SARIF)](closed/993-implement-self-sast-fused-attopass-and-sarif-gate.md)
  - [Issue #994 (ulisp/proof 契約検証 DSL & BCE)](closed/994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md)
  - [Issue #996 (Self-DAST PEG 反転ファジング & 3重オラクル)](closed/996-implement-self-dast-peg-fuzzing-triple-oracle-and-shrinking.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [sast.scm](../../ulisp/compiler/sast.scm) / [dataflow.scm](../../ulisp/compiler/dataflow.scm) / [proof_verifier.scm](../../ulisp/compiler/proof_verifier.scm)（MIR SSA テイント追跡・Proof-Guided 選択的計装判定）
- [ ] [diagnostic.scm](../../ulisp/compiler/diagnostic.scm)（`ast-path` / `fix-hint` 構造化パッチ提案フィールド標準化）
- [ ] [pass_manager.scm](../../ulisp/compiler/pass_manager.scm) / [driver.scm](../../ulisp/compiler/driver.scm) / [c_driver.scm](../../ulisp/driver/c_driver.scm)（CLI フラグ `--emit-hardened-c99` / `--emit-libfuzzer-harness` 等の接続）
- [ ] [ulisp/frontend_c/](../../ulisp/frontend_c/)（C99 表層 CST 監査 `frontend-attopass`）
- [ ] [160_backend_c.scm](../../ulisp/backend/160_backend_c.scm)（ハードニング C99 出力・`LLVMFuzzerTestOneInput` ハーネス生成）
- [ ] [fuzzer.scm](../../ulisp/peg/fuzzer.scm) / [eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm) / [lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm)（メタモルフィック摂動・四重差分オラクル拡張）
- [ ] [bootstrap.sh](../../ulisp/bootstrap.sh) / [Makefile](../../ulisp/Makefile) / [ulisp/tests/](../../ulisp/tests/)（ブートストラップ閉ループゲート統合および回帰テスト追加）

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/1015-advance-embedded-sast-dast-taint-and-hardened-c99-pipeline`

> ※ 詳細なステップ分割・アルゴリズム設計・セルフホスト制約検証は `polish-issue` フェーズで確定する。

1. **Phase 2A**: C99 `frontend-attopass` ＆ `dataflow.scm` MIR SSA クロス言語テイント追跡・`proof_verifier.scm` 連動選択的計装の実装。
2. **Phase 2B**: Pass 160（`160_backend_c.scm`）への `--emit-hardened-c99` / `--emit-libfuzzer-harness` 実装。
3. **Phase 3A**: Pass 160 を第 4 経路とする四重差分オラクル、メタモルフィック変異、`diagnostic.scm` `(patch ...)` ヒント出力の統合。
4. **Phase 3B**: `bootstrap.sh` への Self-SAST / Self-DAST 必須ゲート組み込みおよび E2E テスト拡充。

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] `polish-issue` にて詳細な実装手順・脅威モデル・各 Phase の受け入れ基準を策定済みである。
- [ ] 実装完了後、`make -C ulisp test_fast` / `test_self_sast` / `test_self_dast` および新規追加テストが 100% PASS すること。
- [ ] 3 段階セルフホスティング（`Stage 2 == Stage 3`）および Self-SAST / Self-DAST ブートストラップゲートを通過すること。
