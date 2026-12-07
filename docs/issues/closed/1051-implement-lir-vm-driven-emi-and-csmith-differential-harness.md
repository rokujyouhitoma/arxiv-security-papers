---
ID: 1051
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-07
---

# [FEAT/ENH] LIR VM 駆動 EMI (Equivalence Modulo Inputs) ＆ Csmith / YARPGen 差分テストハーネス (ID: 1051)

## 1. 概要 / Summary

Lua や musl のような実在 C99 コードベースでは網羅しにくい極端な制御フロー・算術/ビット境界・最適化パス相互作用の誤コンパイルを掘り起こすため、以下を構築・統合した。

1. **[lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm) への基本ブロック実行プロファイル追加 (`eval-lir-program-with-block-profile`)**:
   - LIR/MIR の全 `%label` / `%block` 実行回数を Fuel 上限付きで記録。
2. **LIR-VM 駆動 EMI ミューテータ ＆ ネイティブ ELF 一致検証 ([test_emi_and_csmith_diff.scm](../../../ulisp/tests/test_emi_and_csmith_diff.scm))**:
   - 実行回数 0 のデッドブロック限定で 3 種の EMI 変異（デッドボディ削除 / ダミー算術挿入 / 削除＋パディング）を適用し、LIR VM と `emit-x86-64` ネイティブ ELF 双方の一致検証（60/60 PASS）および生ブロック破壊を捕捉する負例テストを実装。
3. **外部依存ゼロ UB-free ランダム C99 差分ハーネス ([gen_ubfree_c99.py](../../../ulisp/scripts/gen_ubfree_c99.py) / [test_csmith_emi_diff.sh](../../../ulisp/tests/test_csmith_emi_diff.sh))**:
   - ゼロ除算・不正シフト・符号付きオーバーフロー・境界外アクセスを排除した決定論的ランダム C99 32 本＋C レベル EMI ツイン 8 本を生成し、`gcc -O2` 対 `ulisp-cc -O2` の出力チェックサムと終了コードを 40/40 一致検証（オプションの `csmith` 検出も備える）。
4. **発見・修正した実バグ ([143a_x86_peephole_rules.scm](../../../ulisp/backend/143a_x86_peephole_rules.scm))**:
   - ハーネス最初のランダムケース（`fuzz_000.c`）で `gcc -O2` / `ulisp-cc -O0`（`6163481120152951024 rc=112`）と `ulisp-cc -O2`（`17249781128636841004 rc=44`）の不一致を検出。調査の結果、`x86-asm-reg-canon64` が 16-bit サブレジスタ（`ax`, `bx`, `cx`, `dx`, `si`, `di`, `bp`, `sp`, `r8w`–`r15w`）および 8-bit 上位レジスタ（`ah`, `bh`, `ch`, `dh`）を欠落していたため、`movzx ecx, ax` の読み出しが生存解析から見落とされ `mov rax, rbp; xor rax, rcx; mov rbp, rax` が誤融合されていたことを特定・修正した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-42 §6, §8 (ULisp LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [DSN-33-45 (内蔵 SAST/DAST ＆ ハードニング C99)](../../designs/DSN-33-45-ulisp_embedded_sast_dast_and_hardened_c99_architecture.md)
  - [Issue #996 (Self-DAST ファジング ＆ 3重差分オラクル)](996-implement-self-dast-peg-fuzzing-triple-oracle-and-shrinking.md)

---

## 3. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **ランダム生成プログラム／変異コードによる無限ループ DoS** | CWE-835 | `eval-lir-program-with-block-profile` にステップ Fuel 上限を必須設定し（テスト 1.8 で `out-of-fuel` 捕捉検証済み）、ネイティブ／GCC 実行時も `timeout 5` で制限時間超過を安全捕捉する。 |
| **テスト実行時のシェルスクリプト引数インジェクション／Temp 競合** | CWE-78 / CWE-377 | `gcc`・`ulisp-cc` 呼び出しはクォート済み直接実行とし、作業ディレクトリを `build/test_csmith_emi_$$` と `build/emi_tmp_<pid>` に隔離して `trap` / cleanup で回収する。 |

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm) — `lir-collect-block-labels` ＆ `eval-lir-program-with-block-profile` 実装
- [x] [143a_x86_peephole_rules.scm](../../../ulisp/backend/143a_x86_peephole_rules.scm) — ハーネスが検出した `-O2` 誤コンパイル原因（`x86-asm-reg-canon64` の 16-bit / 8-bit high サブレジスタ欠落）を修正
- [x] [test_emi_and_csmith_diff.scm](../../../ulisp/tests/test_emi_and_csmith_diff.scm) — ブロックプロファイル＋3 種 EMI 変異（LIR VM ＆ Native ELF 一致）＋生ブロック破壊負例テスト（60/60 PASS）
- [x] [gen_ubfree_c99.py](../../../ulisp/scripts/gen_ubfree_c99.py) — 決定論 UB-free ランダム C99 ＆ C レベル EMI ツイン生成器（独立 `dead_rng` 採用）
- [x] [test_csmith_emi_diff.sh](../../../ulisp/tests/test_csmith_emi_diff.sh) — `gcc -O2` vs `ulisp-cc -O2` 差分検証ハーネス（40/40 PASS）
- [x] [Makefile](../../../ulisp/Makefile) — `.PHONY` / `lint_sexpr` 登録および `test_emi_csmith_diff` ターゲット追加

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1051-lir-vm-emi-and-csmith-differential-harness`

1. `lir_interpreter.scm` に全 `%block` / `%label` ヒット数プロファイリング `eval-lir-program-with-block-profile` を実装。
2. 死んだブロック限定 3 種変異ミューテータ・Native ELF 検証・生ブロック破壊負例テストを含む `test_emi_and_csmith_diff.scm` を実装。
3. 独立 `dead_rng` を持つ UB-free C99 ＆ EMI ツイン生成器 `gen_ubfree_c99.py` と `test_csmith_emi_diff.sh` を実装。
4. ハーネス検出バグ `x86-asm-reg-canon64`（`143a_x86_peephole_rules.scm`）を修正し、`test_emi_csmith_diff` 等全ゲート PASS を確認。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `eval-lir-program-with-block-profile` が `%block` ごとの実行回数を正確に記録し、Fuel 超過時に安全停止すること
- [x] `test_emi_and_csmith_diff.scm` でデッドブロック限定 EMI 変異の全ケースが LIR VM / Native 間で一致し、生ブロック変異の負例テストも PASS すること（60/60 PASS）
- [x] `test_csmith_emi_diff.sh` で 30 本以上の UB-free ランダム C99 プログラムについて `gcc -O2` 対 `ulisp-cc -O2` のチェックサムが 100% 一致すること（40/40 PASS、C レベル EMI ツイン 8 組含む）
- [x] `make -C ulisp test_emi_csmith_diff lint_sexpr check_scheme_no_diff` がすべて PASS すること

---

## 7. 検証結果サマリー / Verification Summary

| 検証項目 | コマンド / 条件 | 結果・実測値 |
| :--- | :--- | :--- |
| **構文・コンパイル検査** | `python3 -m py_compile ulisp/scripts/gen_ubfree_c99.py && bash -n ulisp/tests/test_csmith_emi_diff.sh` | PASS (exit 0) |
| **LIR-VM 駆動 EMI 差分検証** | `test_emi_and_csmith_diff.scm` (ブロック計測・Fuel 400 無限ループ捕捉・6 種 C99 × 3 変異 × VM/ELF・生ブロック負例) | **60 passed (Total: 60)**, Failed: 0 |
| **UB-free ランダム C99 差分検証** | `test_csmith_emi_diff.sh` (`seed=1051`, Base 32 本 + EMI ツイン 8 本, `gcc -O2` vs `ulisp-cc -O2`) | **40/40 matched `gcc -O2`** (C-level EMI ツイン 8/8 一致) |
| **LIR VM 回帰テスト** | `make -C ulisp test_lir_interpreter` | **65 passed (Total: 65)** |
| **ピープホール規則網羅検証** | `make -C ulisp test_peephole_exhaustive` (`143a_x86_peephole_rules.scm` 修正後) | **20 passed (Total: 20)** |
| **S 式括弧 ＆ スキーム差分検査** | `make -C ulisp lint_sexpr check_scheme_no_diff` | PASS (`380 file(s)` balanced / `0 diff lines across 2 Scheme suites`) |
