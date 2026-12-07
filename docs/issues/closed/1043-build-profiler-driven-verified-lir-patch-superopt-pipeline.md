---
ID: 1043
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] プロファイラ連動ホット関数抽出 → 検証済み LIR パッチ自動適用パイプライン (Verified Superopt E2E) (ID: 1043)

## 1. 概要 / Summary

これまで単体コマンド `--verify-equiv` で証明書検査自体は可能になっていたが、プロファイラが特定したホット関数（[Issue #1005](../1005-beat-gcc-o2-across-all-lua-547-workloads.md) の Lua 5.4.7 VM ループや文字列／UTF エンコード等）を切り出し、書き換え候補＋`equiv-proof` v2 の検証（Phase F1〜F5）に合格したパッチのみを `*proof-seal-cap*` と `:equiv-verified` 封緘付きで Pass 133 以降の `L_lir_core` / `L_lir_canonical` へ自動置換適用して x86-64 ELF / AArch64 / C99 バックエンドへ渡すパイプラインが未接続であった。

本 Issue（Phase F6）では、プロファイラ連携のホット関数 `L_lir_core` S 式抽出・エクスポート機構と、`--apply-verified-patch` 経由で **Reference VM 事前フィルタ → Axiom 極小 TCB カーネル（シミュレーション / BV-CDCL / ABI・定数時間性検査）→ `*proof-seal-cap*` 封緘 → 元 IR 一致確認** のすべてを通過したパッチのみをコンパイルパイプラインへ安全注入する E2E 統合を実装した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §4, §6 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1005 (Lua 5.4.7 全 7 ワークロード GCC -O2 全面撃破)](../1005-beat-gcc-o2-across-all-lua-547-workloads.md)
  - [Issue #1038 (Phase F1: TCB 分離 ＆ define-obs-spec)](./1038-split-proof-verifier-tcb-kernel-and-add-define-obs-spec.md)
  - [Issue #1039 (Phase F2: マルチ Matching Points ＆ ガード付き投機フォールバック検証)](./1039-implement-multi-matching-points-and-guarded-fallback-simulation.md)
  - [Issue #1040 (Phase F3: 純粋 Scheme BV/CDCL ソルバ ＆ 具体反例生成)](./1040-implement-pure-scheme-bv-cdcl-solver-and-counterexample-gen.md)
  - [Issue #1041 (Phase F4: ABI 構造安全 ＆ 定数時間性セキュリティ検査器)](./1041-implement-abi-safety-and-constant-time-security-checker.md)
  - [Issue #1042 (Phase F5: Reference VM 事前フィルタ ＆ 反例クロスチェック統合)](./1042-integrate-lir-vm-differential-prefilter-and-counterexample-crosscheck.md)
  - [Issue #1045 (Phase N2: equiv_of_meets 厳密合成ゲート)](../1045-connect-capability-unary-facts-to-dag-symexec-and-strict-equiv-of-meets.md)
  - [Issue #1046 (Phase N3: Lua/musl ホット関数の `.text` 機械語バイト突合)](../1046-implement-safe-skeleton-and-verify-text-binary-matching-tool.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [patch_apply.scm](../../../ulisp/axiom/equiv/patch_apply.scm)（新規） — verified パッチバンドル（`fn`, `obs-spec`, `orig`, `opt`, `cert`）の読み込み、事前フィルタ＋TCB カーネル全ゲート検証＋`*proof-seal-cap*` 封緘 (`axiom-verify-and-seal-patch-bundle`)、および Pass 133+ 安全置換 (`axiom-apply-verified-patches`)・ホット関数抽出 (`axiom-extract-hot-lir-functions`)
- [x] [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm) — `AXIOM-PATCH-FAIL` SAST ルール登録、`proof-apply-verified-patch-file`（CWE-22 パス検証＋構造化診断報告）および `proof-dump-hot-lir-file` 実装
- [x] [c_driver.scm](../../../ulisp/driver/c_driver.scm) ＆ [profile_lua_build.py](../../../ulisp/scripts/profile_lua_build.py) — ホット TU 特定 (`select_hot_tus`) ＆ `L_lir_core` S 式エクスポート（`--dump-hot-lir` / `--extract-lir-fn` / `--export-hot-lir`）および C99 ビルド時 `--apply-verified-patch` 接続
- [x] [driver.scm](../../../ulisp/compiler/driver.scm), [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm), [module_header.scm](../../../ulisp/compiler/module_header.scm), [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm) — `--apply-verified-patch <bundle>` CLI オプション登録および Pass 133 出口の検証済みパッチ安全置換フック接続
- [x] [Makefile](../../../ulisp/Makefile) ＆ [test_axiom_superopt_pipeline.scm](../../../ulisp/tests/test_axiom_superopt_pipeline.scm)（新規） — `COMPILER_BASE` 登録、`test_axiom_superopt_pipeline` ターゲット新設および E2E 正例・負例テスト

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **`--apply-verified-patch` / `--dump-hot-lir` 指定時のディレクトリトラバーサル** | CWE-22 | `diagnostic-safe-output-path?` ＋シェルメタ文字検証 (`%proof-safe-io-path?`) で `..` やメタ文字を含む不正パスを即座に拒否する。 |
| **未検証パッチや偽造 `%proof-seal` のコンパイルパイプライン注入** | CWE-807 / CWE-345 | `axiom-apply-patch-list-checked` は `(proof-valid-seal? sealed)`（`*proof-seal-cap*` `eq?` 一致）および `(proof-seal-has-attr? sealed ':equiv-verified)` を再検証し、偽造シールや改変パッチを全面拒否する。 |
| **別関数・旧バージョン由来パッチの取り違え適用** | CWE-345 | パッチ適用時にパッチ内 `orig` と実プログラム関数本体の一致を必須とし、不一致時は `orig-ir-mismatch` として置換を中止（元 IR 完全保持）。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1043-profiler-driven-verified-lir-patch-pipeline`

1. **`ulisp/axiom/equiv/patch_apply.scm` の構築（5 段階検証＆封印ゲート）**
   - スキーマ検証 (`axiom-valid-patch-bundle-form?`)、偽造シール検査 (`axiom-forged-ast?`)、任意 NON-TCB VM 事前フィルタ、`axiom-equiv-verify-total`、および `*proof-seal-cap*` ＋ `:equiv-verified` 封緘登録を実装。
2. **プロファイラ連携ホット関数抽出 (`c_driver.scm`, `profile_lua_build.py`)**
   - `--dump-hot-lir` / `--extract-lir-fn` / `select_hot_tus` / `export_hot_lir_for_tus` を整備。
3. **Pass 133+ ＆ CLI 接続 (`driver.scm`, `c_driver.scm`, `133_lir_peephole.scm`, `proof_verifier.scm`)**
   - `--apply-verified-patch` でファイル検証失敗時はコンパイルをフェイルクローズ終了、Pass 133 出口で封印・元 IR 一致を満たすパッチのみ適用。
4. **`ulisp/Makefile` ＆ E2E テスト (`ulisp/tests/test_axiom_superopt_pipeline.scm`)**
   - E2E パッチ適用＋x86-64/C99 降格、ICU ループ `equiv-proof` v2、および CWE-807/CWE-345/CWE-22/CWE-208 拒否テストを網羅。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `--profile-phases` / `--dump-hot-lir` 等によりホット関数 `L_lir_core` S 式が抽出でき、5 段階（事前フィルタ → 記号/BV/セキュリティ検証 → `*proof-seal-cap*` 封緘）を経て `--apply-verified-patch` へ供給できること
- [x] Pass 133+ 置換フックが `(proof-valid-seal? sealed)`・`:equiv-verified` 属性・元 `orig-insts` 一致の 3 条件をすべて満たすパッチのみを適用し、x86-64 / AArch64 / C99 出力へ反映できること
- [x] 未検証・偽造シール（CWE-807）・元 IR 不一致（CWE-345）・トラバーサルパス（CWE-22）・誤最適化パッチが 100% フェイルクローズで拒否され、元コードが維持されること
- [x] `make -C ulisp lint_sexpr test_axiom_superopt_pipeline test_axiom_kernel test_axiom_simulation test_axiom_bv_solver test_proof_equiv_v2 proof_check check_scheme_no_diff` がすべて PASS すること

---

## 7. 検証結果 / Verification Results

| 検証項目 | 結果 | 備考 |
| :--- | :--- | :--- |
| `make -C ulisp lint_sexpr` | PASS | 全 339 ファイル S 式括弧バランス検証 |
| `make -C ulisp test_axiom_superopt_pipeline` | **34/34 PASS** | 抽出・5 段階封緘・Pass 133 置換・x86-64/C99 降格・ICU ループ・CWE-807/345/22 拒否 |
| `make -C ulisp test_axiom_prefilter` | **23/23 PASS** | Phase F5 事前フィルタ回帰なし |
| `make -C ulisp test_axiom_security_check` | **48/48 PASS** | Phase F4 セキュリティ検査回帰なし |
| `make -C ulisp test_axiom_kernel` | **42/42 PASS** | Phase F1 TCB カーネル回帰なし |
| `make -C ulisp test_axiom_simulation` | **19/19 PASS** | Phase F2 投機フォールバック回帰なし |
| `make -C ulisp test_axiom_bv_solver` | **21/21 PASS** | Phase F3 BV CDCL 反例回帰なし |
| `make -C ulisp test_proof_equiv_v2` | **20/20 PASS** | Proof Verifier v2 回帰なし |
| `make -C ulisp proof_check` | PASS | ネイティブ BCE / 0-byte 定理消去検証 |
| `make -C ulisp check_scheme_no_diff` | PASS | `0 diff lines` (baseline `6a306c5c2`) |
| Python 静的検査 (`profile_lua_build.py`) | PASS | `mypy --strict`, `isort --check-only`, `black --check` 0 件 |
