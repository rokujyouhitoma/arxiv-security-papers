---
ID: 1047
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-07
---

# [FEAT/ENH] 自前 ELF 構造・意味論的差分解析ツールキット (`analyze diff`：逆アセンブル・CFG 復元・固定点/回帰診断) (ID: 1047)

## 1. 概要 / Summary

現在 [bootstrap.sh](../../../ulisp/bootstrap.sh) の Stage 2 vs Stage 3 セルフホスト固定点検証やバイナリ同一性確認は `cmp` による完全一致判定のみを行っており、最適化変更時や固定点不一致発生時に「どの関数の・どの CFG ブロックの・どの命令/レジスタ割り当てで差異が生じたか」を構造的に特定できない。

本 Issue（Phase N4）では、NoCompiler の `analyze diff` に相当する自前 ELF/オブジェクト構造解析ツールキット（[analyze_diff.scm](../../../ulisp/tools/analyze_diff.scm)）を純粋 Scheme で実装し、関数単位の逆アセンブル・CFG 復元・意味論的命令差分表示を実現してセルフホスト固定点診断および最適化回帰解析を高速化する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §4.1, §5.1, §6 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1046 (Phase N3: safe skeleton / verify-text)](./1046-implement-safe-skeleton-and-verify-text-binary-matching-tool.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [analyze_diff.scm](../../../ulisp/tools/analyze_diff.scm)（新規） — 純粋 Scheme ELF64 関数抽出、境界検証付き x86-64 命令デコーダ（`x86-decode-inst`, `x86-disasm-slice`）、基本ブロック CFG 復元（`cfg-build-from-disasm`）、関数・ブロック単位の構造的/意味論的差分レポータ（`elf-analyze-diff`, `analyze-diff-files`）
- [x] [verify_text.scm](../../../ulisp/tools/verify_text.scm) — セクション・シンボル列挙ヘルパ `elf64-list-text-functions` を共有実装し、境界安全 ELF64 パーサを一本化
- [x] [driver.scm](../../../ulisp/compiler/driver.scm) ＆ [module_header.scm](../../../ulisp/compiler/module_header.scm) — `--analyze-diff <elf1> <elf2> [fn]` CLI オプション追加（CWE-22 パス検証付き）および API エクスポート追加
- [x] [bootstrap.sh](../../../ulisp/bootstrap.sh) — Stage 2 vs Stage 3 `.o` / ELF 固定点不一致時の自動 `analyze diff` 診断フック接続（`run_analyze_diff_diag`）
- [x] [Makefile](../../../ulisp/Makefile) ＆ [test_analyze_diff.scm](../../../ulisp/tests/test_analyze_diff.scm)（新規） — `BACKEND_PASSES` への組み込みと `test_analyze_diff` 検証ターゲット追加（**24/24 PASS**）

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **切り詰め・不正 ELF64 や不正 x86-64 オペコード/ModRM/SIB/即値による範囲外読出・無限デコード** | CWE-125 / CWE-20 / CWE-835 / CWE-400 | 全バイト読込を `%ad-u8` / `%ad-u32-le` / `%ad-u64-le` の境界チェック経由に限定し、Intel SDM 準拠の最大命令長 15 バイト制限と最大命令数フューエル上限を設定。未知・切り詰めバイト列は 1 バイト消費の `(db <u8>)` へ安全フォールバックし、単調前進・確実停止を保証した。 |
| **`--analyze-diff` ファイル引数指定時のディレクトリトラバーサル・コマンド注入** | CWE-22 / CWE-78 | 入力パスに対して `%proof-safe-io-path?` 検査を実施し、外部 `objdump` / `readelf` サブプロセスは一切起動しない純粋 Scheme 解析を実現した。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1047-elf-disasm-cfg-and-analyze-diff-toolkit`

1. **共通 ELF64 関数一覧ヘルパ整備 ([verify_text.scm](../../../ulisp/tools/verify_text.scm))**
   - `.symtab` / `.strtab` / `.text` から `(fn-name sym-offset sym-size text-slice)` のソート済みリストを境界安全に列挙する `elf64-list-text-functions` を実装。
2. **純粋 Scheme x86-64 命令デコーダ ([analyze_diff.scm](../../../ulisp/tools/analyze_diff.scm))**
   - `REX`、`0x66`、`push`/`pop`、`mov`/`lea`/`movsxd`/`movzx`/`movsx`、`add`/`sub`/`xor`/`and`/`or`/`cmp`/`test`/`imul`、`jcc` (rel8/rel32)、`jmp` (rel8/rel32)、`call` (rel32)、`ret`、`nop` 等をデコードする `x86-decode-inst` / `x86-disasm-slice` を実装。
3. **基本ブロック CFG 復元 (`cfg-build-from-disasm`)**
   - 分岐・終端命令境界から leader オフセットを算出し、`(bb (id ...) (start-off ...) (end-off ...) (insts ...) (succs ...))` 形式の CFG を復元。
4. **構造的・意味論的差分エンジン (`elf-analyze-diff`, `analyze-diff-files`)**
   - 関数追加/削除を検出し、共通関数はバイト完全一致高速パスまたは CFG 復元＋内部ラベル正規化比較で差異のある基本ブロック ID・命令オフセット・逆アセンブル差分を報告する。
5. **CLI・ビルド・`bootstrap.sh` 統合**
   - `--analyze-diff <elf1> <elf2> [fn]` を [driver.scm](../../../ulisp/compiler/driver.scm) に追加し、[bootstrap.sh](../../../ulisp/bootstrap.sh) のモジュラ固定点検証エラー経路へ接続した。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] [analyze_diff.scm](../../../ulisp/tools/analyze_diff.scm) の純粋 Scheme x86-64 逆アセンブラ＆CFG 復元器が `build-x86-64-elf-obj` 出力 `.o` 関数を外部 `objdump`/`readelf` なしで解析できること
- [x] `elf-analyze-diff` が同一バイナリで `'identical` を返し、命令・レジスタ変更時に差異関数名・基本ブロック ID・命令オフセット・逆アセンブル差分を正確に特定できること
- [x] 破損・切り詰め ELF64、不正オペコード列、および `../` トラバーサルパスが範囲外読出や無限ループを起こさずフェイルクローズで拒否されること
- [x] [bootstrap.sh](../../../ulisp/bootstrap.sh) の固定点不一致診断経路に `--analyze-diff` フックが統合されていること
- [x] `make -C ulisp lint_sexpr test_analyze_diff test_verify_text check_scheme_no_diff` および `bash -n ulisp/bootstrap.sh` がすべて PASS すること

---

## 7. 検証結果 / Verification Results

| 検証項目 | コマンド | 結果 | 備考 |
| :--- | :--- | :--- | :--- |
| **S 式括弧バランス検査** | `make -C ulisp lint_sexpr` | **PASS** (342 files balanced) | 新設・変更ファイル含む全 342 ファイル正常 |
| **Analyze-Diff 単体・結合テスト** | `make -C ulisp test_analyze_diff` | **24/24 PASS** | ELF64 関数列挙、x86-64 逆アセンブル、複ブロック CFG 復元、`'identical` / `fn_add` `[bb0] changed @0 "lea rax, (mem rdi 1)" vs @0 "lea rax, (mem rdi 2)"` 検出、不正 ELF・切り詰めオペコード・CWE-22/78 拒否 |
| **Verify-Text 回帰テスト** | `make -C ulisp test_verify_text` | **23/23 PASS** | Issue #1046 スイート全件維持 |
| **Scheme 非退行差分検証** | `make -C ulisp check_scheme_no_diff` | **PASS** (0 diff lines) | `baseline=87b3e6e5c` に対し 2 スイート差分 0 |
| **Bootstrap シェル構文検査** | `bash -n ulisp/bootstrap.sh` | **PASS** | 構文エラー 0 |
