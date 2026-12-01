---
ID: 995
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] Self-Compile 品質ゲート：5 モジュール並列ブートストラップの完全自前ツールチェーン化（Pass 144a/144・ホスト as/ld/python 撤廃）と Stage 2 == Stage 3 ELF 完全一致検証 (ID: 995)

## 1. 概要 / Summary
現行の 3-Stage ブートストラップでは、標準の 5 モジュール並列ビルド（`bootstrap.sh --modular`）がアセンブル・リンクにホストの GNU `as --64` / `ld` を使用しており、一方ホストツール遮断モード（`--pure`）は単一直列ビルド（`BOOTSTRAP_MODULAR=0`）へのフォールバックとなり [test_pure_bootstrap.sh](../../ulisp/tests/test_pure_bootstrap.sh) でも事前に `ulisp_stdlib.o` をホスト `as` でビルドするなど分断が残っている。

本 Issue では標準の 5 モジュール並列ブートストラップ経路そのものを **ULisp 自前ツールチェーン（Pass 144a 自前アセンブラ `-c` ＋ Pass 144 自前 ELF64 静的リンカ `--ld` + Dead Section GC）へ完全移行** し、`ulisp_stdlib.o` / `context.o` を含む全成果物をホスト `gcc` / `clang` / `as` / `ld` / `python` / `gosh` ゼロでビルド可能にする。さらに Stage 1 前段に Issue `#993`（Self-SAST）および `#994`（契約検証）を連結し、Stage 2 と Stage 3 の **全 5 モジュール `.o` および最終実行可能 ELF バイナリの SHA-256 ビット完全一致** をブートストラップ標準ゲートとして義務化する。

---

## 2. トレーサビリティ / Traceability
- 関連資料:
  - [DSN-33-31 (ゼロ libc 純粋 Scheme ベアメタルランタイム設計)](../designs/DSN-33-31-ulisp_zero_libc_pure_scheme_bare_metal_runtime.md)
  - [DSN-33-32 (Lua C コードベース一括コンパイル＆セルフホスト設計)](../designs/DSN-33-32-ulisp_lua_c_codebase_compilation_and_self_hosting_architecture.md)
  - [929-implement-ddc-diverse-double-compiling-determinism-verification.md](closed/929-implement-ddc-diverse-double-compiling-determinism-verification.md)
  - [987-implement-per-symbol-section-splitting-and-pass-144-dead-section-gc.md](closed/987-implement-per-symbol-section-splitting-and-pass-144-dead-section-gc.md)
  - [993-implement-self-sast-fused-attopass-and-sarif-gate.md](993-implement-self-sast-fused-attopass-and-sarif-gate.md)
  - [994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md](994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [ ] [bootstrap.sh](../../ulisp/bootstrap.sh)
- [ ] [Makefile](../../ulisp/Makefile)
- [ ] [144a_x86_assembler.scm](../../ulisp/backend/144a_x86_assembler.scm)
- [ ] [144_backend_x86_elf.scm](../../ulisp/backend/144_backend_x86_elf.scm)
- [ ] [elf64_builder.scm](../../ulisp/backend/elf64_builder.scm)
- [ ] [driver.scm](../../ulisp/compiler/driver.scm)
- [ ] [test_pure_bootstrap.sh](../../ulisp/tests/test_pure_bootstrap.sh)

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/995-unify-modular-pure-bootstrap-and-elf-fixpoint-gate`

1. （`polish-issue` 時に詳細設計を記入）

---

## 5. 完了条件 / Success Criteria (DoD)
- [ ] `gcc` / `clang` / `as` / `ld` / `python` / `gosh` をシャドウスタブで完全遮断した環境下で、5 モジュール並列ブートストラップ（`ulisp_stdlib.o` ビルド含む）が完走すること。
- [ ] Stage 2 と Stage 3 の全アセンブリ・全 `.o`・最終静的 ELF バイナリ（`stage2-modular == stage3-modular`）が SHA-256 ビット完全一致すること。
- [ ] `make -C ulisp bootstrap test_pure_bootstrap test` が全件 PASS すること。
