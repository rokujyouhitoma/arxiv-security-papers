---
ID: 997
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] LIR 実行可能形式意味論（define-lir-op・2層 poison/ub モデル）の正本化と pass_manager パス単位 VM 翻訳検証モードの実装 (ID: 997)

## 1. 概要 / Summary
[DSN-33-42](../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md) の **第 1 段** として、LIR 命令の意味論・副作用・未定義動作を単一の実行可能な S 式 DSL（`define-lir-op`）として正本化し、コンパイラ各部での二重管理と意味論乖離（[#988](closed/988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md)・[#989](closed/989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md) で顕在化したようなメタデータ/コード生成/定数畳み込み間の不整合）を構造的に解消する。

あわせて、[lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm) に `L_mir_ssa`（仮想レジスタ `(vreg N)` および SSA ブロック引数渡し）の直接実行サポートを追加し、[pass_manager.scm](../../ulisp/compiler/pass_manager.scm) に `--verify-each-pass-vm` モードを導入することで、`pass-132`（Braun SSA）〜`132a`（SCCP/GVN/LICM/ADCE）〜`133a..133g` の各サブパス変換前後で意味保存（精錬関係 `src ⊑ tgt`）を自動検証し、誤コンパイルを起こしたパスを即座に特定できるようにする。

---

## 2. トレーサビリティ / Traceability
- 関連資料:
  - [DSN-33-42 (LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [DSN-33-13 (Typed Machine LIR & 多重バックエンド設計書)](../designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
  - [964-unify-vm-and-sanitizer-checks-via-define-mem-check.md](closed/964-unify-vm-and-sanitizer-checks-via-define-mem-check.md)
  - [973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md](closed/973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md)
  - [988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md](closed/988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md)
  - [989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md](closed/989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md)
  - [spec_lir.md](../../ulisp/docs/spec_lir.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [ ] `ulisp/lir/lir_semantics.scm`（新規作成：`define-lir-op` 正本レジストリ、2 層 `%poison`/`%ub` 評価器）
- [ ] [lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm)（`define-lir-op` 駆動ステップ化および `L_mir_ssa` 仮想レジスタ・ブロック引数実行サポート追加）
- [ ] [pass_manager.scm](../../ulisp/compiler/pass_manager.scm)（`--verify-each-pass-vm` パス単位 VM 差分翻訳検証フックと不一致パス自動特定レポート追加）
- [ ] [nanopass_meta.scm](../../ulisp/compiler/nanopass_meta.scm)（`lir-inst-defines-reg?`・`lir-inst-memory-barrier?` の `define-lir-op` 照合・導出統合）
- [ ] [132_lir_braun_ssa.scm](../../ulisp/lir/132_lir_braun_ssa.scm)（`132a` SCCP/GVN 畳み込みと `define-lir-op` 正本の整合）
- [ ] [133_lir_peephole.scm](../../ulisp/lir/133_lir_peephole.scm)（`133a` 定数畳み込みと `define-lir-op` 正本の整合）
- [ ] [lir_verifier.scm](../../ulisp/lir/lir_verifier.scm)（オペランド数・型制約の `define-lir-op` 照合）
- [ ] [spec_lir.md](../../ulisp/docs/spec_lir.md)（オペコード辞書表の `lir_semantics.scm` からの自動生成化）

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation`

1. （`polish-issue` 時に詳細設計を記入）

---

## 5. 完了条件 / Success Criteria (DoD)
- [ ] `ulisp/lir/lir_semantics.scm` の `define-lir-op` が主要 LIR 命令（制御フロー・算術/論理/シフト・メモリアクセス/WB/呼出）と 2 層 `%poison`/`%ub` モデルを網羅し、`lir_interpreter`・`132a/133a` 定数畳み込み・`nanopass_meta`・`spec_lir.md` と単一情報源で整合すること。
- [ ] `lir_interpreter.scm` が `L_mir_ssa` と `L_lir_core`/`L_lir_mach` を同一意味論で実行でき、`pass_manager.scm` の `--verify-each-pass-vm` が意図的バグ注入時に原因サブパス名（例：`pass-133a` 等）を正確に特定して停止すること。
- [ ] 既存の C99・Lua・Scheme テスト群を `--verify-each-pass-vm` モードで完走させ 0 件の精錬違反を確認し、`make -C ulisp bootstrap`（Stage 2 == Stage 3 ビット一致）および `make -C ulisp test` が全件 PASS すること。
