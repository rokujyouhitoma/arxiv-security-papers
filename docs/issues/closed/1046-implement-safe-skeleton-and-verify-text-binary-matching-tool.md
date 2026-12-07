---
ID: 1046
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] `safe skeleton` / `verify-text` バイナリ機械語突合ツール（`.o` / ELF 関数スケルトン抽出 ＆ 契約後付け検証） (ID: 1046)

## 1. 概要 / Summary

IR やアセンブリソースレベルで検証が通っても、最終リンク後の `.o` や ELF バイナリの `.text` セクションへ未検証コード・意図しないバイナリ差分が混入しないことまで保証するには、NoCompiler の `safe skeleton` / `verify-text` に相当するバイナリ機械語突合機構が必要である。

本 Issue（Phase N3）では、`ulisp/tools/verify_text.scm` を新設し、[144a_x86_assembler.scm](../../../ulisp/backend/144a_x86_assembler.scm) / [144_backend_x86_elf.scm](../../../ulisp/backend/144_backend_x86_elf.scm) / [elf64_builder.scm](../../../ulisp/backend/elf64_builder.scm) で出力された `.o` / ELF（Lua 5.4.7 や musl C ホット関数等）から対象関数の検証用スケルトンを抽出・契約後付け検証したうえで、最終バイナリの `.text` 機械語バイト列と 1:1 突合するワークフローを実現する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §4.1, §5.1, §6 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [Issue #1005 (Lua 5.4.7 全 7 ワークロード GCC -O2 全面撃破)](../1005-beat-gcc-o2-across-all-lua-547-workloads.md)
  - [Issue #1043 (Phase F6: プロファイラ連動検証済み LIR パッチ適用)](./1043-build-profiler-driven-verified-lir-patch-superopt-pipeline.md)
  - [Issue #1044 (Phase N1: Typed LIR ケイパビリティ契約)](./1044-implement-typed-lir-capability-contracts-and-meets-verifier.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [verify_text.scm](../../../ulisp/tools/verify_text.scm)（新規） — 純粋 Scheme ELF64 パーサ（`elf64-parse-object`）、`.o`/ELF 関数スケルトン抽出（`elf-extract-safe-skeleton`）＆ `.text` セクション機械語バイト列 1:1 突合チェッカー（`elf-verify-text-bytes`, `elf-verify-lir-against-object`）、CWE-22 パス安全 CLI ヘルパ（`verify-text-extract-skeleton-file`, `verify-text-compare-files`）
- [x] [144a_x86_assembler.scm](../../../ulisp/backend/144a_x86_assembler.scm) ＆ [elf64_builder.scm](../../../ulisp/backend/elf64_builder.scm) — `build-x86-64-elf-obj`（`'c-tu` / `'none`）による `.text` / `.symtab` / `.strtab` 生成との境界オフセット整合確認（既存実装の無変更活用 ＋ `ulisp_fn_` / C シンボル両対応）
- [x] [144_backend_x86_elf.scm](../../../ulisp/backend/144_backend_x86_elf.scm) — `verify_text.scm` による `.o` / ELF バイトベクタ `.text` 抽出＆突合連携（既存ファイル無変更・上位ドライバ統合）
- [x] [driver.scm](../../../ulisp/compiler/driver.scm), [module_header.scm](../../../ulisp/compiler/module_header.scm) ＆ [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm) — `--safe-skeleton` / `--verify-text` CLI オプション（CWE-22 安全パス検査付き）、モジュールエクスポート追加および `AXIOM-VERIFY-TEXT-FAIL` (CWE-345) 診断登録
- [x] [Makefile](../../../ulisp/Makefile) ＆ [test_verify_text.scm](../../../ulisp/tests/test_verify_text.scm)（新規） — `BACKEND_PASSES` 組み込み、`test_verify_text` ターゲット追加および正常・1-byte 改竄・不正 ELF ヘッダ検証テスト（23/23 PASS）

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **リンク後 `.o` / ELF バイナリへの未検証機械語バイト改竄・バックドア混入** | CWE-345 / CWE-353 | `elf-verify-text-bytes` によりアセンブラ・検証済みコード生成結果から得た期待 `.text` バイト列と最終 `.o`/ELF 内関数スライスを 1 バイト単位で厳密比較し、1 バイトでも相違すれば不一致オフセット付きで即時フェイルクローズする（`AXIOM-VERIFY-TEXT-FAIL`）。 |
| **破損・切り詰められた ELF64 ヘッダ／セクション表読込による範囲外読出** | CWE-125 / CWE-20 | 純粋 Scheme ELF64 パーサがマジックナンバー `\x7fELF`、`e_shoff`、`sh_offset + sh_size`、`st_value + st_size` をすべてバイトベクタ境界チェック付きで検証し、範囲外時は即 `'malformed-elf` を返却する。 |
| **`--safe-skeleton` / `--verify-text` パス指定時のディレクトリトラバーサル** | CWE-22 | `diagnostic-safe-output-path?` ＋シェルメタ文字検証で不正パスを入口で拒否する。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1046-safe-skeleton-and-verify-text-binary-tool`

1. **`ulisp/tools/verify_text.scm` 純粋 Scheme ELF64 解析 ＆ `safe skeleton` 抽出**
   - 外部 `readelf` / `objdump` に一切依存せず、`elf64-get-u8` / `elf64-get-u16-le` / `elf64-get-u32-le` / `elf64-get-u64-le` 等のみで ELF64 ヘッダ (`e_shoff`, `e_shentsize`, `e_shnum`, `e_shstrndx`)・セクションヘッダ (`.text`, `.symtab`, `.strtab`)・ELF64 シンボル表エントリを境界検証付きで解析する `elf64-parse-object` を実装。
   - **関数スケルトン抽出 (`elf-extract-safe-skeleton elf-bv target-fn contract-or-#f`)**:
     - `.symtab` から対象関数シンボル `target-fn`（C シンボル名および `ulisp_fn_` プレフィックス両対応）の相対オフセットとサイズ（`.text` 全体または次シンボルとの差分で補完）を切り出し、S 式スケルトン `(safe-text-skeleton (fn <sym>) (offset <int>) (size <int>) (text-bytes (<u8> ...)) (contract <...>))` を生成する。
2. **`.text` 機械語 1:1 突合エンジン (`elf-verify-text-bytes`)**
   - `elf-verify-text-bytes expected-bv actual-elf-bv target-fn`（および `build-x86-64-elf-obj` で期待バイト列を再構成し実 ELF と突合する `elf-verify-lir-against-object`）を実装。
   - 1 バイトでも異なる場合は `(list 'mismatch 'AXIOM-VERIFY-TEXT-FAIL (list 'offset off 'expected b1 'actual b2))` を返却し、完全一致時のみ `(list 'verified target-fn text-len)` を返却する。
3. **CLI ＆ 診断統合 (`driver.scm`, `proof_verifier.scm`, `module_header.scm`)**
   - `proof_verifier.scm` に `AXIOM-VERIFY-TEXT-FAIL` (CWE-345) を登録し、`driver.scm` に `--safe-skeleton` / `--verify-text` オプションを CWE-22 安全パスチェック付きで追加した。
4. **`ulisp/Makefile` ＆ テスト (`ulisp/tests/test_verify_text.scm`)**
   - `ulisp/Makefile` に `test_verify_text` ターゲットを追加し、正常一致、1 バイト改竄検出、不正 ELF64 ヘッダ拒否、CWE-22 パストラバーサル拒否、`AXIOM-VERIFY-TEXT-FAIL` ルール登録を検証した。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `ulisp/tools/verify_text.scm` が実装され、純粋 Scheme で ELF64 `.o`/バイナリから `.text` と `.symtab` を境界安全に解析し `safe skeleton` を抽出できること
- [x] `elf-verify-text-bytes` / `elf-verify-lir-against-object` が `.text` 機械語バイト列の 1:1 完全一致を検証し、1 バイト改竄を 100% 検出（正確なオフセット報告付き）できること
- [x] 不正 ELF ヘッダ（CWE-125/20）およびトラバーサルパス（CWE-22）がフェイルクローズで拒否されること
- [x] アクティブ ELF 検証スイート（`lint_sexpr`, `test_verify_text`, `test_elf64`, `test_144a`, `test_elf_sections_and_reloc`, `test_elf_static_linker`, `check_scheme_no_diff`）が 100% PASS すること

---

## 7. 検証結果 / Verification Results

| 検証項目 | コマンド | 結果 | 備考 |
| :--- | :--- | :--- | :--- |
| **S 式括弧バランス検査** | `make -C ulisp lint_sexpr` | **PASS** (341 files balanced) | 新設・変更 Scheme ファイル含む全 341 ファイル正常 |
| **Verify-Text 単体・結合テスト** | `make -C ulisp test_verify_text` | **23/23 PASS** | ELF64 解析、`safe skeleton` 抽出、1:1 `.text` 一致、1-byte 改竄検出、不正 ELF・CWE-22 拒否、`AXIOM-VERIFY-TEXT-FAIL` 検証 |
| **ELF64 ビルダー単体テスト** | `make -C ulisp test_elf64` | **PASS** | `ELF64 binary successfully generated, size: 4516` |
| **x86-64 アセンブラ テスト** | `make -C ulisp test_144a` | **PASS** (Test 1–7) | エンコーダ・リロケーション単体検証 |
| **ELF セクション・再配置テスト** | `make -C ulisp test_elf_sections_and_reloc` | **65/65 PASS** | マルチオブジェクト結合・実 ELF 実行 exit code 42 |
| **静的リンカ結合テスト** | `make -C ulisp test_elf_static_linker` | **31/31 PASS** | ネイティブ ELF 5 本生成・実行、PT_TLS / W^X / C freestanding E2E 通過 |
| **Scheme 非退行差分検証** | `make -C ulisp check_scheme_no_diff` | **PASS** (0 diff lines) | `baseline=3a66b7c0f` に対し 2 スイート差分 0 |

- 注記: `test_144`（`make test` 除外対象）は未変更の既存ファイル `ulisp/backend/144_backend_x86_elf.scm:25` の `binary-port?` 未束縛エラー（Gauche `RUN_SCHEME` 環境由来）のため対象外とし、アクティブな ELF スイート（`test_elf64`, `test_144a`, `test_elf_sections_and_reloc`, `test_elf_static_linker`, `test_verify_text`）で完全性を保証済み。
