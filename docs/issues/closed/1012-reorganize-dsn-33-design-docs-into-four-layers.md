---
ID: 1012
種別: Feature
優先度: High
ステータス: Closed
---

# [FEAT/ENH] DSN-33 系設計書群の 4 層責務分離・再編および表現統一リファクタリング (ID: 1012)

## 1. 概要 / Summary
`DSN-33-*` 設計書群（12 文書・計 4,850 行）における親子の二重管理・基盤設計と実証シナリオの混在・20番台の重複・10番台の責務詰め込みを解消するため、4 層構成（`00: 全体地図` / `10: コアコンパイラ` / `20: 特殊化・JIT・DSL` / `30: ランタイム` / `40: 検証・実証`）へ再編する。

主な再編内容は以下の通り：
1. **親文書 `DSN-33` の全体地図化**: 詳細仕様を子文書へ移管し、全体アーキテクチャ概要・用語集・文書マップに絞って二重管理を解消する。
2. **`DSN-33-13` と `DSN-33-42` の責務分離**: `DSN-33-13`（AOT バックエンド）から参照 VM（`<lir-vm>`）記述を `DSN-33-42`（LIR 形式意味論・参照 VM・翻訳検証）へ移管する。
3. **実証シナリオの検証・実証層（40番台）への再配置**:
   - `DSN-33-24` → `DSN-33-43`（Scheme インタプリタ自動生成実証：21/22/23 との重複理論削除）
   - `DSN-33-32` → `DSN-33-44`（Lua 5.x / musl libc セルフホスト実証）
4. **表現統一リファクタリング（既存先行作業を含む）**: `DSN-33-*` 内の比喩・誇張表現（「三権分立」→「変換・解析・検査」、「三位一体」→「3方式統合」、「〜超越型」「究極」「金字塔」「ウロボロスの環」の簡潔化）および相互参照・`MNG-01` 台帳・Issue 1006〜1011 の同期。

---

## 2. トレーサビリティ / Traceability
- 関連資料: [DSN-33 ULISP 包括設計仕様書](../../designs/DSN-33-ulisp_underlying_x86_native_aot_compiler_architecture_specification.md), [MNG-01 ドキュメント台帳](../../processes/MNG-01-document_ledger.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [DSN-33 本体](../../designs/DSN-33-ulisp_underlying_x86_native_aot_compiler_architecture_specification.md)
- [x] [DSN-33-11](../../designs/DSN-33-11-ulisp_multilingual_frontend_and_ctfe_architecture.md)
- [x] [DSN-33-12](../../designs/DSN-33-12-ulisp_pipeline_pass_nanopass_picopass_dag_architecture.md)
- [x] [DSN-33-13](../../designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
- [x] [DSN-33-21](../../designs/DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)
- [x] [DSN-33-22](../../designs/DSN-33-22-ulisp_language_workbench_interpreter_generator_and_guest_runtime_architecture.md)
- [x] [DSN-33-23](../../designs/DSN-33-23-ulisp_endogenous_meta_tracing_jit_architecture.md)
- [x] [DSN-33-43](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) *(旧 `DSN-33-24`)*
- [x] [DSN-33-31](../../designs/DSN-33-31-ulisp_zero_libc_pure_scheme_bare_metal_runtime.md)
- [x] [DSN-33-44](../../designs/DSN-33-44-ulisp_lua_c_codebase_compilation_and_self_hosting_architecture.md) *(旧 `DSN-33-32`)*
- [x] [DSN-33-41](../../designs/DSN-33-41-ulisp_ilisp_aot_jit_continuous_benchmarking_framework.md)
- [x] [DSN-33-42](../../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
- [x] [MNG-01-document_ledger.md](../../processes/MNG-01-document_ledger.md)
- [x] [Issue 台帳](../README.md) およびアクティブ Issue（[1006](../1006-implement-scheme-subset-interpreter-and-peg-grammar.md) 〜 [1011](../1011-verify-futamura-triad-security-defenses-and-sync-docs.md)）

---

## 4. 実装方針 / Implementation Plan
Target Branch: `refactor/1012-reorganize-dsn-33-design-docs-into-four-layers`

1. **Step 1: 表現統一リファクタリング（実施済み）**
   - `DSN-33-*`・`MNG-01`・Issue `1006`〜`1011` の「三権分立」→「変換・解析・検査」、「三位一体」→「3方式統合」、「〜超越型」「究極」「金字塔」「ウロボロスの環」の簡潔化（完了済み）。
2. **Step 2: 実証シナリオ文書の 40 番台への再配置（リネーム ＆ 相互参照同期）**
   - `git mv` で以下を再配置し、各文書メタデータに `*(旧 DSN-33-24)*` / `*(旧 DSN-33-32)*` を明記する：
     - `docs/designs/DSN-33-24-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md` → `docs/designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md`
     - `docs/designs/DSN-33-32-ulisp_lua_c_codebase_compilation_and_self_hosting_architecture.md` → `docs/designs/DSN-33-44-ulisp_lua_c_codebase_compilation_and_self_hosting_architecture.md`
   - `docs/designs/DSN-33*.md`、`docs/processes/MNG-01-document_ledger.md`、`docs/benchmarks/lua_547_build_phase_profile.md`、アクティブ Issue（`1006`〜`1011`）および [README.md](../README.md) のリンク・文書番号を新番号へ一括更新する（クローズ済み Issue 履歴および `ulisp/` ソースコード内の旧コメントはビルド影響を避けるため今回は対象外）。
3. **Step 3: `DSN-33-13`（AOT バックエンド）と `DSN-33-42`（LIR 意味論・参照 VM・翻訳検証）の責務分離**
   - `DSN-33-13` から参照 VM（`<lir-vm>`）の詳細仕様を `DSN-33-42` へ移管し、`DSN-33-13` は型付き LIR・x86-64 / Portable C コード生成・ELF リンカに専念させ、参照 VM については `DSN-33-42` へのリンク参照のみを残す。
4. **Step 4: `DSN-33-43`（旧 `DSN-33-24`）の重複削減**
   - `DSN-33-21`（部分評価・4値 BTA）、`DSN-33-22`（Direct Cogen・`FrameDescriptor`）、`DSN-33-23`（メタトレーシング JIT）と重複している基礎理論・セキュリティ制約の再掲を簡潔な参照リンクへ置き換え、`DSN-33-43` を「3方式統合アーキテクチャ・四重差分オラクル・Phase I4 実証仕様」に特化させる。
5. **Step 5: 親文書 `DSN-33` の全体地図化（スリム化）**
   - `DSN-33`（現在 830 行）から個別設計書（`11`〜`44`）へ切り出し済みの詳細仕様を整理・委譲し、「全体アーキテクチャ概要・4 層文書マップ・共通用語集・全体ロードマップ」を中心とする 200〜300 行規模のインデックス設計書へ再構成する。

---

## 5. 完了条件 / Success Criteria (DoD)
- [x] `DSN-33-43`（旧 `24`）および `DSN-33-44`（旧 `32`）への再配置が完了し、`docs/` 内の相対リンク切れが 0 件であること。
- [x] `DSN-33-13` と `DSN-33-42` の参照 VM 責務分離、および `DSN-33-43` の重複削減が完了していること。
- [x] 親文書 `DSN-33` が全体地図としてスリム化され、子文書との二重管理が解消されていること。
- [x] [MNG-01-document_ledger.md](../../processes/MNG-01-document_ledger.md) および [README.md](../README.md)・アクティブ Issue（`1006`〜`1011`）の文書番号・リンクがすべて最新化されていること。
- [x] `docs/designs/DSN-33*.md` において絶対パス参照が 0 件、かつ対象比喩表現（「三権分立」「三位一体」「ウロボロス」「超越型」「究極」「金字塔」）が 0 件であること。
