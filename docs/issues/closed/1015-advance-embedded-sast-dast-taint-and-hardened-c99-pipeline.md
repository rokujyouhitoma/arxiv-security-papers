---
ID: 1015
種別: Feature
優先度: High
ステータス: Closed (Done)
---

# [FEAT/ENH] 内蔵 SAST/DAST 高度化：MIR クロス言語テイント・Proof 連動計装・Pass 160 ハードニング C99 ＆ 四重オラクル統合 (ID: 1015)

## 1. 概要 / Summary

[Issue #993](993-implement-self-sast-fused-attopass-and-sarif-gate.md)（Self-SAST Fused attopass ＆ SARIF 基盤）および [Issue #996](996-implement-self-dast-peg-fuzzing-triple-oracle-and-shrinking.md)（PEG 反転ファジング・3 重差分オラクル・Shrinker）で構築した初期 SAST/DAST 基盤を、[DSN-33-45](../../designs/DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md) に基づき次の 4 軸で高度化・閉ループ統合した。

1. **SAST の構造検査からデータフロー・クロス言語テイント＆証明連携への拡張**
   - 表層 CST 監査（C99 向け `sast-audit-c99-ast`：フォーマット文字列 `SAST-CWE-134`、暗黙符号変換 `SAST-CWE-195`、整数オーバーフロー・狭小キャスト `SAST-CWE-190`、危険関数 `SAST-MACRO-001` / CWE-676）を実装。
   - 共通 MIR SSA 上の疎なクロス言語テイント追跡（`sast-analyze-mir-taint`）と Proof-Guided 選択的計装（`sast-needs-instrumentation?`：証明済み無汚染箇所は計装ゼロ、未証明・テイント到達および偽造シールは fail-closed で計装強制）を統合。
   - 構造化診断 S 式（`(ast-path ...)` ＋ `(fix-hint (patch ...))`）を `diagnostic.scm` に実装。
2. **DAST・四重差分オラクル・メタモルフィック変異の強化**
   - 既存 3 重差分オラクル（Now `eval-in-language` / LIR Shadow VM / Native x86-64 ELF）に **Pass 160（`emit-c` → `gcc`）** を第 4 経路として接続した四重差分オラクルおよび `peg/fuzzer.scm` メタモルフィック変異検証を統合。
3. **Pass 160（C99 バックエンド）のセキュリティ特化出力モード追加**
   - `--emit-hardened-c99`: `ULISP_HARDENED_C99` ガード（`ulisp_fuel_tick`, `ulisp_bounds_check`, `ulisp_checked_add/sub/mul_i64`）自動挿入 C99 生成。
   - `--emit-libfuzzer-harness`: `LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)` ラッパー自動生成。
4. **ブートストラップ閉ループ品質ゲートの完全統合**
   - `Makefile` `stage0_gate` / `bootstrap.sh`（Stage 0a Self-SAST 0 件 ＋ Stage 0b Proof Contracts ＋ Stage 0c 時間制限付き Self-DAST ＆ 4 重オラクル、`--skip-dast` 対応）を統合。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-45 (ULisp コンパイラ内蔵 SAST/DAST・ハードニング C99 設計書)](../../designs/DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)
  - [DSN-33-42 (LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [Issue #993 (Self-SAST Fused attopass & SARIF)](993-implement-self-sast-fused-attopass-and-sarif-gate.md)
  - [Issue #994 (ulisp/proof 契約検証 DSL & BCE)](994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md)
  - [Issue #996 (Self-DAST PEG 反転ファジング & 3重オラクル)](996-implement-self-dast-peg-fuzzing-triple-oracle-and-shrinking.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [sast.scm](../../../ulisp/compiler/sast.scm) / [dataflow.scm](../../../ulisp/compiler/dataflow.scm) / [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm)（MIR SSA テイント追跡・C99 CST 監査・Proof-Guided 選択的計装判定）
- [x] [diagnostic.scm](../../../ulisp/compiler/diagnostic.scm)（`ast-path` / `fix-hint` `(patch ...)` メタデータテーブル・S 式出力拡張）
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm) / [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm) / [driver.scm](../../../ulisp/compiler/driver.scm) / [c_driver.scm](../../../ulisp/driver/c_driver.scm)（CLI フラグ `--emit-hardened-c99` / `--emit-libfuzzer-harness`・C99 AST 監査接続・シンボルエクスポート）
- [x] [160_backend_c.scm](../../../ulisp/backend/160_backend_c.scm)（ハードニング C99 出力・`LLVMFuzzerTestOneInput` ハーネス生成）
- [x] [fuzzer.scm](../../../ulisp/peg/fuzzer.scm) / [test_sast_dast_advanced.scm](../../../ulisp/tests/test_sast_dast_advanced.scm)（メタモルフィック摂動拡充・48/48 統合回帰テスト）
- [x] [bootstrap.sh](../../../ulisp/bootstrap.sh) / [Makefile](../../../ulisp/Makefile)（Stage 0c Self-DAST 閉ループゲート統合および `test_sast_dast_advanced` 追加）

---

## 4. 実装結果・検証実績 / Verification Summary

Target Branch: `feat/1015-advance-embedded-sast-dast-taint-and-hardened-c99-pipeline`

- **単体・統合テスト**: `make -C ulisp test_sast_dast_advanced` **48/48 PASS**、`make -C ulisp test_self_sast` **33/33 PASS**、`make -C ulisp test_proof_dsl` **28/28 PASS**、`make -C ulisp test_self_dast_smoke` **55/55 PASS**。
- **CLI・C99 コンパイル実証**: `build/ulisp-modular --emit-libfuzzer-harness` 出力の `gcc -O1 -Wall` 実コンパイル＆実行 (`42`) および `-DULISP_LIBFUZZER_HARNESS -c` オブジェクト生成成功。
- **ブートストラップ閉ループ**: `./ulisp/bootstrap.sh` にて Stage 0a (`0 violation(s)`)・Stage 0b (Proof Contracts)・Stage 0c (`test_sast_dast_advanced` 48/48) を全通過し、Stage 2 == Stage 3 モジュラー ELF ビット同一 (`SHA-256: cd4a696cd5...`) を確認。
- **コア回帰ゲート**: `make -C ulisp test_fast lint_sexpr verify_zero_gauche` 100% PASS。

---

## 5. 完了条件 / Success Criteria (DoD)

- [x] `make -C ulisp test_self_sast`、`make -C ulisp test_proof_dsl`、`make -C ulisp test_fast`、`make -C ulisp lint_sexpr verify_zero_gauche` が 100% PASS。
- [x] 新規テスト `test_sast_dast_advanced`（48/48 PASS）にて C99 CST 監査（CWE-134 / 190 / 195 / 676）、MIR SSA クロス言語テイント追跡（`SAST-CWE-20`）、偽造 `*proof-seal-cap*` 拒否、および `ast-path`/`fix-hint` `(patch ...)` 出力を検証済み。
- [x] `--emit-hardened-c99` と `--emit-libfuzzer-harness` の生成 C99 が `gcc -Wall` で警告エラーなくコンパイル・実行できることを実証。
- [x] Now / LIR Shadow VM / Native ELF / Pass 160 C99 の 4 重差分オラクル＋メタモルフィック変異が不一致 0 件で通過。
- [x] 3 段階セルフホスティング（`Stage 2 == Stage 3`）および `bootstrap.sh` Stage 0a/0b/0c 閉ループゲートを通過。
