---
ID: 1041
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] `L_lir_core` ABI 構造安全 ＆ 定数時間性セキュリティ検査器 (`security_check.scm`) 実装 (ID: 1041)

## 1. 概要 / Summary

AI エージェントや超最適化器が生成する低水準 `L_lir_core` 命令列が入出力の数学的機能等価性を満たしていても、ABI 違反のスタック領域外書込、未検証の間接ジャンプや GC/Managed 命令の混入、あるいは暗号・定数時間文字列比較関数において秘密入力（`:secret` タグ）に依存した条件分岐・メモリアドレスアクセス（キャッシュ／分岐タイミングサイドチャネル）を新たに導入してしまうセキュリティリスクがある。

本 Issue（Phase F4）では、`ulisp/axiom/equiv/security_check.scm` を実装し、書き換え後の `L_lir_core` に対する構造・ABI 安全規則検査および記号実行状態上の分岐・メモリアドレス計算式に対する秘密非依存（Constant-Time Non-Interference）検査を Phase F1 カーネル（`kernel.scm`）の必須ゲートとして組み込んだ。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §3.5, §5.1 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [DSN-33-45 (コンパイラ内蔵 SAST / DAST ＆ ハードニング C99)](../../designs/DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)
  - [Issue #1038 (Phase F1: TCB 分離 ＆ define-obs-spec)](./1038-split-proof-verifier-tcb-kernel-and-add-define-obs-spec.md)
  - [Issue #1039 (Phase F2: 記号実行 ＆ 正規化)](./1039-implement-multi-matching-points-and-guarded-fallback-simulation.md)
  - [Issue #1040 (Phase F3: 純粋 Scheme BV/CDCL ソルバ ＆ 具体反例生成)](./1040-implement-pure-scheme-bv-cdcl-solver-and-counterexample-gen.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [security_check.scm](../../../ulisp/axiom/equiv/security_check.scm)（新規） — `L_lir_core` 構造・ABI 安全検査（スタック下位書込禁止、未許可間接ジャンプ・Managed 命令禁止）および `:secret` 定数時間性検査（記号分岐条件・メモリアドレス式の秘密変数非依存検証）
- [x] [lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm) — `managed-dialect-opcode?` を単一正本（SSOT）として `security_check.scm` から直接参照・整合連携
- [x] [kernel.scm](../../../ulisp/axiom/equiv/kernel.scm) — `*proof-seal-cap*` 封緘前の必須セキュリティゲート統合と `%sec-arity-safe?` 連携
- [x] [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm) — 違反コード（`AXIOM-SEC-001`〜`003`）の SAST ルール登録と構造化診断報告
- [x] [Makefile](../../../ulisp/Makefile) — `COMPILER_BASE` への `axiom/equiv/security_check.scm` 追加と `test_axiom_security_check` ターゲット追加
- [x] [test_axiom_security_check.scm](../../../ulisp/tests/test_axiom_security_check.scm)（新規） — CWE-787（スタック下位書込）・CWE-94/CWE-114（不正間接ジャンプ/Managed 命令）・CWE-208（秘密依存分岐／秘密依存テーブル引当て）の拒否＆無害化（`cmov`/ビットマスク）受理テスト

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **秘密データ依存の分岐・テーブルルックアップによるタイミングサイドチャネル** | CWE-208 | 関数スペック／事前条件の `:secret` タグ入力変数に静的テイントを付与し、`symexec.scm` 実行中の全分岐条件式および全 `load`/`store` 実効アドレス式を `equiv-norm-expr` で簡約後に検査して秘密記号変数が出現する場合は拒否する（`AXIOM-SEC-003`）。 |
| **`%rsp` 下位領域・フレーム境界外への不正メモリ書込** | CWE-787 / CWE-121 | 宣言済みスクラッチフレーム `[-frame-bytes, 0)` 外への書込、動的非定数 `%rsp` 変更、および `%push`/`%pop` アンバランスを構造安全規則で拒否する（`AXIOM-SEC-001`）。 |
| **未許可の間接ジャンプや GC/Managed 命令の低水準パッチ混入** | CWE-94 / CWE-114 | `lir_verifier.scm` の `managed-dialect-opcode?` を用いて Managed 命令混入を全面拒否し、`%jump`/`%jump-cond`/`%call` の未定義ラベル・間接ターゲットをホワイトリスト外で拒否する（`AXIOM-SEC-002`）。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1041-abi-safety-and-constant-time-security-checker`

1. **`ulisp/axiom/equiv/security_check.scm` 構造・ABI 安全検査器 (`axiom-check-lir-safety`)**
   - Managed/GC 命令禁止 (`AXIOM-SEC-002`)、命令アリティ整合、関数内ラベル・ホワイトリスト外ジャンプ／間接呼出禁止 (`AXIOM-SEC-002`)、フレーム下位書込・動的 `%rsp` 変更・`%push`/`%pop` アンバランス検出 (`AXIOM-SEC-001`) を実装。
2. **定数時間性（秘密非依存）記号検査器 (`axiom-check-constant-time`)**
   - `(:secret ...)` 注釈および `secret-regs` を基に、`%cmov` や自己相殺 (`xor rdi rdi -> 0`) を偽陽性なく許容しつつ、`:secret` 依存の分岐条件およびメモリアドレスアクセスを `AXIOM-SEC-003` で拒否。
3. **`kernel.scm` 統合・診断登録・テスト (`ulisp/tests/test_axiom_security_check.scm`)**
   - `proof_verifier.scm` に `AXIOM-SEC-001`〜`003` を登録し、`kernel.scm` の `axiom-equiv-verify` / `axiom-equiv-verify-total` がセキュリティ違反時に `*proof-seal-cap*` を発行しないよう統合。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `ulisp/axiom/equiv/security_check.scm` が `lir_verifier.scm` と連携し、Managed 命令・不正間接ジャンプ（`AXIOM-SEC-002`）および `%rsp` 下位不正書込（`AXIOM-SEC-001`）を 100% 静的拒否すること
- [x] `:secret` 入力に依存する分岐条件およびメモリアドレスアクセス（`AXIOM-SEC-003`）が機能等価であっても 100% 拒否され、真に定数時間な分岐レス/`cmov` 実装のみが通過すること
- [x] `kernel.scm` の `*proof-seal-cap*` 封緘パスに統合され、セキュリティ検査不合格のパッチは封印されないこと
- [x] `make -C ulisp lint_sexpr test_axiom_security_check test_axiom_kernel test_proof_equiv_v2 check_scheme_no_diff` がすべて PASS すること

---

## 7. 検証結果 / Verification Results

| 検証項目 | 結果 | 備考 |
| :--- | :--- | :--- |
| `make -C ulisp lint_sexpr` | PASS | 全 338 ファイル S 式括弧バランス検証 |
| `make -C ulisp test_axiom_security_check` | **48/48 PASS** | AXIOM-SEC-001/002/003, cmov/自己相殺許容, カーネル封緘拒否 |
| `make -C ulisp test_axiom_kernel` | **42/42 PASS** | Phase F1 ObsSpec / CWE-807 / Meets 境界回帰なし |
| `make -C ulisp test_axiom_simulation` | **19/19 PASS** | Phase F2 投機フォールバック回帰なし |
| `make -C ulisp test_axiom_bv_solver` | **21/21 PASS** | Phase F3 BV CDCL 反例回帰なし |
| `make -C ulisp test_proof_equiv_v2` | **20/20 PASS** | Proof Verifier v2 回帰なし |
| `make -C ulisp test_proof_dsl` | **28/28 PASS** | Proof DSL / CWE-807 / BCE 回帰なし |
| `make -C ulisp proof_check` | PASS | ネイティブ BCE / 0-byte 定理消去検証 |
| `make -C ulisp check_scheme_no_diff` | PASS | 0 diff lines (Scheme モード無影響) |
| TCB 分離監査 (`axiom/equiv/*.scm`) | PASS | CLI/stats/DSL/Lean4/file I/O コード参照 0 件 |
