---
ID: 1018
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] 143_backend_x86_peephole.scm（6,445 行）の責務別モジュール分割と大型 x86 最適化の分離 (ID: 1018)

## 1. 概要 / Summary

[143_backend_x86_peephole.scm](../../../ulisp/backend/143_backend_x86_peephole.scm)（旧 6,445 行）の後半には、宣言的な `define-picopass` / `fuse-window-rules` に基づく窓覗き穴最適化だけでなく、大型の x86 固有最適化（Direct-Threaded Switch Dispatch、Jump Threading、Post-Inc / LEA Fusion、XMM コアレッシング、スタックスロット前方置換、Callee-saved コピー伝播等）が手書きで集積し、単一ファイルへのロジック集中・肥大化を招いていた。

本 Issue では、[133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm) の 5 分割（Issue #1000）と同様に、`143_backend_x86_peephole.scm` を 4 つの責務別モジュールへ分割し、並列ビルド性・保守性・最適化パスの直交性を向上させた。

---

## 2. トレーサビリティ / Traceability

- 関連設計書: [DSN-33-12](../../designs/DSN-33-12-ulisp_pipeline_pass_nanopass_picopass_dag_architecture.md), [DSN-33-13](../../designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
- 関連仕様書: [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md), [spec_backend.md](../../../ulisp/docs/spec_backend.md)
- 関連 Issue: [1000-split-133-lir-peephole-for-parallel-bootstrap-speedup.md](1000-split-133-lir-peephole-for-parallel-bootstrap-speedup.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [143_backend_x86_peephole.scm](../../../ulisp/backend/143_backend_x86_peephole.scm)（1,186 行：ドライバ & `x86-peephole-pass` 融合ウィンドウ本体へスリム化）
- [x] [143a_x86_peephole_rules.scm](../../../ulisp/backend/143a_x86_peephole_rules.scm)（1,477 行・新規：オペランド/レジスタ解析ヘルパ + 24 個の `define-picopass` 規則）
- [x] [143b_x86_peephole_cf.scm](../../../ulisp/backend/143b_x86_peephole_cf.scm)（1,194 行・新規：分岐・CFG・ディスパッチ・整数強還元系）
- [x] [143c_x86_peephole_reg_mem.scm](../../../ulisp/backend/143c_x86_peephole_reg_mem.scm)（2,610 行・新規：XMM/LEA/フラグ/スタック/`[rsp]`/Callee-saved 最適化系）
- [x] [Makefile](../../../ulisp/Makefile) / [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md) / [spec_backend.md](../../../ulisp/docs/spec_backend.md) / [check_scheme_no_diff.sh](../../../ulisp/tests/check_scheme_no_diff.sh)（新規ファイル追加時の `BASE_REF:ulisp/compiler.scm` フォールバック対応）
- ※ [140_backend_x86_64.scm](../../../ulisp/backend/140_backend_x86_64.scm) / [module_header.scm](../../../ulisp/compiler/module_header.scm) / [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm) は `backend_passes` ユニット内の結合順維持と既存公開シンボル不変により変更不要であることを確認。

---

## 4. 実装方針 / Implementation Plan

Target Branch: `refactor/1018-modularize-143-backend-x86-peephole`

### 4.1 安全性・正当性リスクと緩和策
- **パス実行順序・x86 フラグ破壊による非決定性/コード変化（CWE-703 / セルフホスト不一致）**: 最適化パス間・関数定義順の変化は未定義シンボル参照や Stage 2 != Stage 3 差分を引き起こす。
- **緩和策**: 各モジュールの結合順を `143a -> 143b -> 143c -> 143` に固定し、最適化適用順序は既存 `optimize-x86-peephole-insts` と 100% 同一に保つことで生成アセンブリ・ELF のビット同一性を保証する。また全ファイルでローカル `set!`・ドット付き可変長引数を禁止し Self-SAST 0 件を維持する。

### 4.2 4 分割モジュール設計と手順
1. **`ulisp/backend/143a_x86_peephole_rules.scm` の抽出（1,477 行）**
   - オペランド／レジスタ・メタデータ補助関数群および 24 個の `define-picopass` 規則（`rule-x86-self-mov-elim`〜`rule-x86-lea-zero-or-inc-dec`）＋ `x86-fold-const-test-insts` を配置。
2. **`ulisp/backend/143b_x86_peephole_cf.scm` の抽出（1,194 行）**
   - 分岐・ディスパッチ・強還元系の大型パスを配置：`x86-collect-jmp-trampolines`, `x86-thread-jumps-insts`, `x86-coalesce-postinc-and-lea-insts`, `x86-thread-switch-dispatch-insts`, `x86-thread-short-tail-dispatch-insts`, `x86-elim-redundant-movsxd-insts`, `x86-thread-const-cond-jumps-insts`, `x86-strength-reduce-udiv-const-insts`, `x86-elim-masked-switch-bounds-insts`。
3. **`ulisp/backend/143c_x86_peephole_reg_mem.scm` の抽出（2,610 行）**
   - レジスタ／メモリ／XMM 最適化系パスを配置：`x86-coalesce-xmm-moves-pass` / `-insts`, `x86-fuse-bitfield-shift-insts`, `x86-fold-addr-and-cmp-pass`, `x86-thread-known-zero-jcc-insts`, `x86-forward-rsp-spills-insts`, および Callee-saved コピー伝播・プロローグ/エピローグ圧縮・TCO フレーム省略・ホットラベル整列群。
4. **`ulisp/backend/143_backend_x86_peephole.scm` のドライバ化（1,186 行）**
   - `x86-peephole-pass`（`fuse-window-rules`）および `x86-post-peephole-insts` / `optimize-x86-peephole-insts` / `optimize-x86-peephole` を残置し、モジュール末尾を集約。
5. **ビルド・テスト・仕様書統合**
   - [Makefile](../../../ulisp/Makefile) の `BACKEND_PASSES` 配列に `backend/143a_x86_peephole_rules.scm` → `backend/143b_x86_peephole_cf.scm` → `backend/143c_x86_peephole_reg_mem.scm` → `backend/143_backend_x86_peephole.scm` の順で登録（`lint_sexpr` は `$(PASSES)` / 全ソースを自動検査し 327 ファイル PASS）。
   - [check_scheme_no_diff.sh](../../../ulisp/tests/check_scheme_no_diff.sh) の `ensure_baseline_compiler` にて、`$(PASSES)` 内の新規ファイルが `BASE_REF` に未存在の場合は `BASE_REF:ulisp/compiler.scm` へフォールバックするよう修正。
   - [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md) と [spec_backend.md](../../../ulisp/docs/spec_backend.md) に 4 分割構成を反映。

---

## 5. 完了条件 / Success Criteria (DoD) & 検証結果

- [x] [143_backend_x86_peephole.scm](../../../ulisp/backend/143_backend_x86_peephole.scm) が `143a`（1,477 行） / `143b`（1,194 行） / `143c`（2,610 行） / `143`（1,186 行）の 4 ファイルへ責務別に分離され、`lint_sexpr`（327 files all balanced）および `verify_zero_gauche` が 100% PASS。
- [x] `make -C ulisp test_143`（49/49 PASS）、`make -C ulisp check_scheme_no_diff`（0 diff lines across 2 Scheme suites, baseline=`bd02281e0`）、`make -C ulisp test_fast`（Tier 1〜3 全スイート PASS）が 100% PASS。
- [x] `./ulisp/bootstrap.sh`（Stage 0a Self-SAST: 0 violation(s)、Stage 0b Proof: 5/5 proved, 4 theorem erased、Stage 0c Self-DAST: 48/48 PASS、`stage2-modular == stage3-modular` ELF ビット一致 SHA-256: `efb8847c3a43714b18bf94ee8cdb6bd7953cb392445c880c58d63c15e95fed1c`）が PASS。
- [x] [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md) および [spec_backend.md](../../../ulisp/docs/spec_backend.md) が最新構成と同期済み（絶対パス・リンク切れ 0 件）。
