---
ID: 995
種別: Feature
優先度: High
ステータス: Closed
完了日: 2026-12-03
---

# [FEAT/ENH] Self-Compile 品質ゲート：5 モジュール並列ブートストラップの完全自前ツールチェーン化（Pass 144a/144・ホスト as/ld/python 撤廃）と Stage 2 == Stage 3 ELF 完全一致検証 (ID: 995)

## 1. 概要 / Summary

現行の 3-Stage ブートストラップでは、標準の 5 モジュール並列ビルド（[bootstrap.sh](../../../ulisp/bootstrap.sh) `--modular`）がアセンブル・リンク・構文 lint・デバッグ分離にホストの GNU `as --64` / `ld` / `python` / `objcopy` / `strip` を使用しており、一方ホストツール遮断モード（`--pure`）は単一直列ビルド（`BOOTSTRAP_MODULAR=0`）へのフォールバックとなり [test_pure_bootstrap.sh](../../../ulisp/tests/test_pure_bootstrap.sh) でも事前に `build/ulisp_stdlib.o` をホスト `as` でビルドし、さらに遮断対象に `as`・`objcopy`・`strip` が含まれないなど分断が残っている。

本 Issue では標準の 5 モジュール並列ブートストラップ経路そのものを **ULisp 自前ツールチェーン（Pass 144a 自前アセンブラ `-c` / `--as` ＋ Pass 144 自前 ELF64 静的リンカ `--ld` + Dead Section GC）へ完全移行・統合** し、`ulisp_stdlib.o` および平行ランタイムアセンブリ（`context.o` 等）を含む全ブートストラップ成果物をホスト `gcc` / `clang` / `as` / `ld` / `objcopy` / `strip` / `python` / `gosh` ゼロでビルド可能にする。さらに Stage 1 前段（Stage 0）に Issue `#993`（Self-SAST）および `#994`（証明・契約ゲート）を連結し、Stage 2 と Stage 3 の **全 `.s`・`ulisp_stdlib.o`・全 5 モジュール `.o`・および最終実行可能 ELF バイナリの SHA-256 ビット完全一致** をブートストラップ標準ゲートとして義務化する。

### 事前調査で判明した現状とギャップ

1. **`bootstrap.sh` における `--pure` と `--modular` の分断**:
   - [bootstrap.sh](../../../ulisp/bootstrap.sh) 119–132 行では `BOOTSTRAP_PURE=1` / `BOOTSTRAP_PURE_ELF=1` / `USE_BUILTIN_TOOLS=1` のいずれかが指定されると強制的に `BOOTSTRAP_MODULAR=0` へ切り替えられ、高速 5 モジュール並列ビルドとホストツール非依存パスが排他になっている。
   - また `compile_asm`（354–357 行）は `USE_BUILTIN_TOOLS=1` でも `command -v as` が見つかればホスト `as --64` を優先してしまう。
2. **`ulisp/Makefile` のホストツール直書き依存**:
   - [Makefile](../../../ulisp/Makefile) 1974–1975 行（`build/ulisp_stdlib.o`）、2207–2245 行（`build/stage{1,2,3}_%.o` および `build/stage{1,2,3}-modular`）、371–385 行（`build/context.o`, `build/thread.o`, `build/futex.o`）が `$(AS)` / `$(LD)` を直接呼出している。
   - 同 21–28 行（および 2101・2263–2264 行）の `STRIP_WITH_DEBUG` マクロは `command -v objcopy` / `strip` を無条件起動するため、これらをシャドウスタブで遮断すると exit 99 で停止する。`compiler.scm`（168 行）等の `$(PYTHON) scripts/lint_sexpr.py` 依存も純粋経路では外部 Python を要求する。
3. **`test_pure_bootstrap.sh` の遮断不完全性**:
   - [test_pure_bootstrap.sh](../../../ulisp/tests/test_pure_bootstrap.sh) 27 行はツールチェーン遮断前に `make -C "$ULISP_DIR" build/ulisp_stdlib.o` を実行しており、46 行のシャドウスタブ対象列（`gcc clang ld python python3 gosh`）に `as`・`objcopy`・`strip` が抜けている。
4. **Pass 144a アセンブラ（[144a_x86_assembler.scm](../../../ulisp/backend/144a_x86_assembler.scm)）のランタイムアセンブリ互換性ギャップ**:
   - 1884・2494・3003 行で `.set` / `.equiv` を処理しているが、[context.s](../../../ulisp/runtime/concurrency/context.s) 22–23 行等で用いる `.equ` 定数定義および `.equ` 定数式・シンボル即値解決の網羅検証が未完了である（[thread.s](../../../ulisp/runtime/concurrency/thread.s)・[futex.s](../../../ulisp/runtime/concurrency/futex.s) 含む）。
5. **`.o` / ELF ビット完全一致（Fixed Point）に対する `STT_FILE` 経路リーク問題**:
   - Issue `#998` の検証時、ホスト `as` は入力ファイルパス（例：`stage2_compiler_base.s` と `stage3_compiler_base.s`）を ELF `.symtab` / `.strtab` の `STT_FILE` シンボルとして埋め込むため、`.s` が 100% 一致しても `stage2_*.o` と `stage3_*.o` がバイト一致しない課題が判明した。Pass 144a / Pass 144（[elf64_builder.scm](../../../ulisp/backend/elf64_builder.scm) `build-elf64-relocatable` / `link-elf64-relocatable-objects`）でステージ名や時刻・ホストパスに依存しない決定論的バイナリ出力を保証する必要がある。
6. **並列ブートストラップのメモリ前提条件（#998 による解除）**:
   - Issue `#998`（Closed）により 5 モジュール並列コンパイルの MaxRSS は 0.80〜1.01 GB/job（`BOOTSTRAP_MEM_PER_JOB_MB=2000`, `-j4` で約 67.3 秒）へ削減済みであり、Pass 144a/144 の実行メモリをこの 2,000 MB/job 枠内に収めれば安全に並列 pure ブートストラップが成立する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-31 (ゼロ libc 純粋 Scheme ベアメタルランタイム設計)](../../designs/DSN-33-31-ulisp_zero_libc_pure_scheme_bare_metal_runtime.md)
  - [DSN-33-32 (Lua C コードベース一括コンパイル＆セルフホスト設計)](../../designs/DSN-33-32-ulisp_lua_c_codebase_compilation_and_self_hosting_architecture.md)
  - [929-implement-ddc-diverse-double-compiling-determinism-verification.md](929-implement-ddc-diverse-double-compiling-determinism-verification.md)（Closed / DDC 決定論性基盤）
  - [987-implement-per-symbol-section-splitting-and-pass-144-dead-section-gc.md](987-implement-per-symbol-section-splitting-and-pass-144-dead-section-gc.md)（Closed / Pass 144 Dead Section GC）
  - [993-implement-self-sast-fused-attopass-and-sarif-gate.md](993-implement-self-sast-fused-attopass-and-sarif-gate.md)（Closed / Stage 0 Self-SAST ゲート）
  - [996-implement-self-dast-peg-fuzzing-triple-oracle-and-shrinking.md](996-implement-self-dast-peg-fuzzing-triple-oracle-and-shrinking.md)（Closed / Self-DAST 検証）
  - [997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md](997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md)（Closed / LIR 翻訳検証）
  - [998-reduce-ulisp-compiler-bootstrap-memory-footprint.md](998-reduce-ulisp-compiler-bootstrap-memory-footprint.md)（Closed / `-j4` 省メモリ並列ブートストラップ基盤）
  - [994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md](994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md)（Closed / Stage 0 契約検証ゲート `--verify-proofs` 実装済み：連結先）

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [bootstrap.sh](../../../ulisp/bootstrap.sh)（`--pure` と `--modular` の統合、Stage 0a/0b ゲート連結、Stage 2 == Stage 3 `.s`/`ulisp_stdlib.{s,o}`/5 モジュール `.o`/ELF SHA-256 不動点検証）
- [x] [Makefile](../../../ulisp/Makefile)（`BOOTSTRAP_PURE` / `USE_BUILTIN_TOOLS` / `BOOTSTRAP_HOST_TOOLS` 対応、`ulisp_stdlib.o`・`stage{1,2,3}_*.o`・`context.o`/`thread.o`/`futex.o`・`STRIP_WITH_DEBUG` の自前ツール化、`stage0_gate` 追加、純粋モード Python 非依存化）
- [x] [144a_x86_assembler.scm](../../../ulisp/backend/144a_x86_assembler.scm)（数値局所ラベル `1:`/`1f`/`1b` 事前解決、`.equ` 定数解決、`ud2`/`leave`/`sal`/`popcnt`・`fs:0`・RIP 相対命令補完、文字列トークン引用符保持＋`asm-strip-comment`/`asm-rewrite-line-numrefs` エスケープ追跡、`ulisp_symtab_sec` 分割出力、スライス間分岐 `rel32_xslice` `R_X86_64_PLT32` 発行）
- [x] [elf64_builder.scm](../../../ulisp/backend/elf64_builder.scm)（ET_REL 18 セクションレイアウトでの `ulisp_symtab_sec` / `.rela.ulisp_symtab_sec` 生成と `--ld` 側の `__start_ulisp_symtab_sec`/`__stop_ulisp_symtab_sec`・GC ルート・Segment 2 配置統合、6 モジュール結合時の決定論的 ELF64 出力）
- [x] [driver.scm](../../../ulisp/compiler/driver.scm)（`--as`/`--ld` 互換オプション `--gc-sections`/`--no-gc-sections`/`--static`、および Stage 0 `--self-sast --audit-only` バッチ監査対応）
- [x] [context.s](../../../ulisp/runtime/concurrency/context.s) / [thread.s](../../../ulisp/runtime/concurrency/thread.s) / [futex.s](../../../ulisp/runtime/concurrency/futex.s)（Pass 144a 自己アセンブル適合性と非シャドウ再リンク整合確認）
- [x] [test_pure_bootstrap.sh](../../../ulisp/tests/test_pure_bootstrap.sh)（`gcc`/`clang`/`as`/`ld`/`objcopy`/`strip`/`python`/`python3`/`gosh` 全 9 ツール遮断環境下での `ulisp_stdlib.o`・`context.o`/`thread.o`/`futex.o`・5 モジュール並列 3-Stage SHA-256 完全一致テスト）

---

## 4. 脅威モデルとセキュリティ要件 / Threat Model & Security Requirements

| 脅威 ID | 脅威カテゴリ・攻撃経路 | 緩和策・設計要件 |
| :--- | :--- | :--- |
| **THREAT-995-1** | **ホストツールへのサイレント・フォールバック（Trusting Trust / サプライチェーン汚染）**（CWE-494 / CWE-426：純粋ブートストラップ時に誤ってホスト `as` / `ld` / `gcc` / `python` / `gosh` / `objcopy` / `strip` を呼び出し、ホスト依存や外部ツール汚染が混入するリスク） | `test_pure_bootstrap.sh` で遮断スタブ対象へ `as`, `objcopy`, `strip` を追加（計 9 コマンド全てが終了コード 99 で即失敗）。`bootstrap.sh` / `Makefile` でも `BOOTSTRAP_PURE=1` または `USE_BUILTIN_TOOLS=1` 時はホストツール分岐および `BOOTSTRAP_ALLOW_HOST_FALLBACK` を完全に無効化し、純粋自前ツールチェーン（`bin/ulisp-boot` / `stage{1,2}-modular` の `--as`・`--ld`・`--self-sast`）のみを実行する。 |
| **THREAT-995-2** | **ELF 非決定性による固定点偽陽性／再現ビルド失敗**（CWE-345：`STT_FILE` 入力ファイル名・ビルド時刻・ハッシュ反復順の揺らぎにより Stage 2 と Stage 3 の `.o` / ELF バイナリが一致しない、あるいは `.s` 比較のみに逃げて ELF 差異を見逃すリスク） | [144a_x86_assembler.scm](../../../ulisp/backend/144a_x86_assembler.scm) と [elf64_builder.scm](../../../ulisp/backend/elf64_builder.scm) で入力パス名・環境変数・時刻を一切バイナリへ埋め込まない設計（正規化シンボル/セクション順序）を徹底し、`stage2` と `stage3` の全 `.s`・`ulisp_stdlib.o`・全 5 `.o`・`stage{2,3}-modular` 全てで `cmp -s` および `sha256sum` 一致を検証する。 |
| **THREAT-995-3** | **並列 Pass 144a/144 実行時のメモリ枯渇 (OOM) / スラッシング**（CWE-400：`make -j` で 5 モジュールを同時に自前アセンブル・リンクした際、Issue `#998` で削減した MaxRSS が再悪化するリスク） | Pass 144a/144 実行プロセスにも `ULISP_GC_PROFILE=compiler` と `BOOTSTRAP_MEM_PER_JOB_MB=2000` を継承適用し、`-j4` 並列 pure ブートストラップ時の各プロセス MaxRSS が `<= 2,000 MB` であることを計測検証する。 |
| **THREAT-995-4** | **Pass 144 Dead Section GC によるランタイム必須セクション誤削除**（CWE-665：GNU `ld --gc-sections` ではなく自前 `elf64-gc-parsed-objects!` で 6 個の `.o` を結合した際、`ulisp_symtab_sec`・`ulisp_globals_sec`・`.init_array`・`.tdata`/`.tbss`・ウィークシンボルが欠落し起動時 SEGV するリスク） | [elf64_builder.scm](../../../ulisp/backend/elf64_builder.scm)（1728–1750 行）の GC ルート保持ロジックを 6 モジュール構成で再検証し、リンク成果物 `stage{1,2,3}-modular` が単体スモークだけでなく全テスト（`make -C ulisp test`・`bin/ulisp-cc`）を完走することを DoD とする。 |
| **THREAT-995-5** | **ブートストラップスクリプトのパス展開／コマンドインジェクション**（CWE-78：空白含むパスや環境変数未クオート展開による意図しないシェルコマンド実行） | `bootstrap.sh` および `test_pure_bootstrap.sh` 全体で `set -euo pipefail` と厳密なダブルクオート `"$VAR"` を維持し、一時ディレクトリ処理における安全性を確保する。 |

---

## 5. 16 大専門エージェント多角的ガバナンスレビュー / 16-Agent Governance Review

| エージェント役割 | 本 Issue における設計観点・合意事項 |
| :--- | :--- |
| **1. Project Manager (PM)** | `#993`・`#998` 完了済みの現在、標準並列ブートストラップと `--pure` を一本化する好機。旧来の単一直列フォールバックとホスト `as`/`ld` 依存を整理し段階的移行を指揮。 |
| **2. Information Security Specialist** | Trusting Trust 対策として Stage 0（SAST＋証明）＋ Stage 2 == Stage 3 ELF SHA-256 完全一致＋全ホストツール 99 番遮断テストを厳格化。 |
| **3. Systems Architect** | 「Stage $k$ コンパイラバイナリが自身のアセンブラ・リンカ（`--as`/`--ld`）と Stage 0 SAST で Stage $k+1$ 全 `.s`/`.o`/ELF を生成する」閉じた自己循環アーキテクチャを確立。 |
| **4. Software Quality Assurance Specialist** | `test_pure_bootstrap.sh` で `gcc`/`clang`/`as`/`ld`/`objcopy`/`strip`/`python`/`python3`/`gosh` 全遮断下の E2E 再現性を自動保証。 |
| **5. Database / Data Infrastructure Specialist** | `.o` / `.s` / ELF の `sha256sum` マニフェストを確定成果物として扱い、セクション表・シンボル台帳（`ulisp_symtab_sec`）の破損を即時検出。 |
| **6. Network Specialist** | オフライン完全自給ビルドを保証し、外部パッケージやホストシステムツールチェイン更新の影響をゼロ化。 |
| **7. IT Specialist (NLP & IR)** | アセンブリパース（`144a_x86_assembler.scm`）の `.equ`/ラベルエラー診断や Stage 差異 `diff` / `sha256sum` 不一致出力を明確化。 |
| **8. IT Strategist** | `#998` で達成した約 67 秒高速並列ブートストラップの利点を `--pure` でも享受し、遅い直列純粋ビルドへの退避を解消。 |
| **9. IT Service Manager** | CI・定期バッチ実行における単一コマンド `make -C ulisp bootstrap test_pure_bootstrap` での運用統一・デバッグ容易性確保。 |
| **10. Embedded Systems Specialist** | `runtime/concurrency/context.s` 等の低水準システム命令（`syscall`, `ARCH_SET_FS` 等）・アラインメント（`.p2align 4`）の Pass 144a 正確エンコードを検証。 |
| **11. Systems Auditor** | 再現可能ビルド（Reproducible Builds）証跡として全 5 モジュール `.o` + `ulisp_stdlib.o` + 最終 ELF の SHA-256 一致ログをブートストラップ完了時に出力。 |
| **12. UI/UX & Documentation Designer** | `bootstrap.sh --help` とログ表示（Stage 0 / Stage 1 / Stage 2 / Stage 3 / Fixed-Point SHA-256 Table）を人間が見て即判別できる構成に刷新。 |
| **13. Education Specialist** | 新規フラグと環境変数（`BOOTSTRAP_PURE`, `BOOTSTRAP_USE_BUILTIN_TOOLS`）の既定挙動と互換フォールバックを明確に文書化。 |
| **14. Software Development (SWD)** | `144a_x86_assembler.scm` と `elf64_builder.scm` のアロケーション削減・高速ハッシュ参照により `stage{1,2,3}` の時間・RSS 増加を抑制。 |
| **15. Application Specialist (APS)** | `ulisp-cc` や通常ユーザ向け `-c` / `--ld` CLI フラグ互換（`-static`, `--gc-sections` 無視・吸収）を改善し、Makefile 共通化を実現。 |
| **16. IT Specialist (PLC)** | `bin/ulisp-boot`（Pass 144a + 144 内蔵）のみで `ulisp_stdlib.o` から 5 モジュール並列 ELF リンクまでを完結させる真のセルフホスト閉包を完遂。 |

---

## 6. 実装方針 / Implementation Plan

Target Branch: `feat/995-unify-modular-pure-bootstrap-and-elf-fixpoint-gate`

```mermaid
flowchart TD
    S0["Stage 0 Gate: Native --self-sast (#993) + Optional --verify-proofs (#994)"] --> S1
    S1["Stage 1 Modular Parallel (-jN): bin/ulisp-boot compiles 5 modules + ulisp_stdlib.s"] --> S1A["Pass 144a (--as) -> stage1_*.o & stage1_ulisp_stdlib.o"]
    S1A --> S1L["Pass 144 (--ld + Dead Section GC) -> build/stage1-modular"]
    S1L --> S2["Stage 2 Modular Parallel: stage1-modular -> stage2_*.s -> Pass 144a -> Pass 144 -> build/stage2-modular"]
    S2 --> S3["Stage 3 Modular Parallel: stage2-modular -> stage3_*.s -> Pass 144a -> Pass 144 -> build/stage3-modular"]
    S3 --> FP["Fixed-Point Gate: cmp -s & sha256sum (stage2 == stage3 across .s, .o, ulisp_stdlib.o, ELF)"]
    FP -->|"All Identical"| SM["Smoke Test & Promote stage3-modular -> bin/ulisp-boot"]
    FP -->|"Mismatch"| FAIL["Abort with Module Diff & SHA-256 Mismatch"]
```

1. **Step 1: Pass 144a 自前アセンブラ（[144a_x86_assembler.scm](../../../ulisp/backend/144a_x86_assembler.scm)）のランタイム＆決定論的完全対応**
   - `.equ <name>, <val>` ディレクティブの Pass 1 / Pass 2 サポートおよび `.equ` 定義シンボルへの即値展開を追加し、[context.s](../../../ulisp/runtime/concurrency/context.s)・[thread.s](../../../ulisp/runtime/concurrency/thread.s)・[futex.s](../../../ulisp/runtime/concurrency/futex.s) に含まれる全命令・ディレクティブ（`.equ`, `.weak`, `.p2align`, `.intel_syntax noprefix`, `syscall`, TLS/レジスタ操作）の自己アセンブルを 100% 検証する。
   - `build/ulisp_stdlib.s` および 5 モジュール（`compiler_base`, `frontend_passes`, `lir_passes`, `backend_passes`, `compiler_driver`）の `.s` 出力に対する `assemble-x86-relocatable` のエラー・メモリ使用量を確認し、不十分な命令や構文があれば補完する。
   - 入力パス名や可変順テーブルに依存しない決定論的 `.symtab` / `.strtab` / セクション配置を保証する（`STT_FILE` 非依存・固定順序出力）。

2. **Step 2: Pass 144 自前 ELF64 静的リンカ（[elf64_builder.scm](../../../ulisp/backend/elf64_builder.scm), [144_backend_x86_elf.scm](../../../ulisp/backend/144_backend_x86_elf.scm)）＆ [driver.scm](../../../ulisp/compiler/driver.scm) 統合強化**
   - [elf64_builder.scm](../../../ulisp/backend/elf64_builder.scm) の `elf64-gc-parsed-objects!` および `link-elf64-relocatable-objects` が 6 モジュール分割リンク（`ulisp_stdlib.o` + 5 コンパイラモジュール）および `context.o` リンク時に以下を 100% 保持・決定論化することを検証・是正する：
     - `_start`, `main`, `_init`, `_fini`, `.init_array`, `.fini_array`, `ulisp_globals_sec`, `ulisp_symtab_sec`, `.tdata`/`.tbss`, weak/global シンボル優先解決。
     - 同一内容オブジェクト集合・同一引数順に対する厳密バイト再現性。
   - [driver.scm](../../../ulisp/compiler/driver.scm) の CLI パーサを拡張し、`--ld` モードが一般的なリンカフラグ（`-m elf_x86_64`, `-static`, `--gc-sections`, `--no-gc-sections` 等）や `-c` / `--as --64` を Makefile 経由で円滑に受け付けられるよう整備する。
   - Stage 0 向けバッチ監査呼び出し（例：`--self-sast` による複数 `.scm` 一括監査パス、および `#994` 導入後の `--verify-proofs` 連携）を [driver.scm](../../../ulisp/compiler/driver.scm) に配線する。

3. **Step 3: [Makefile](../../../ulisp/Makefile) の完全自前ツールチェーン変数化と Python/GNU 依存脱却**
   - `BOOTSTRAP_PURE` / `USE_BUILTIN_TOOLS`（標準・純粋モードで有効、明示的なホスト互換用 `BOOTSTRAP_HOST_TOOLS=1` のみ GNU ツール使用）を導入し、Stage $k$ の `.o` 生成・`stage{1,2,3}_ulisp_stdlib.o`・`stage{1,2,3}-modular` リンクを「Stage $k-1$ コンパイラ自身の `--as` / `--ld`」で実行するルールへ統一する：
     - Stage 1: `$(BOOT_BIN)` でアセンブル・リンク
     - Stage 2: `./build/stage1-modular` でアセンブル・リンク
     - Stage 3: `./build/stage2-modular` でアセンブル・リンク
   - `STRIP_WITH_DEBUG` を `BOOTSTRAP_PURE=1` または `USE_BUILTIN_TOOLS=1`（あるいは非純粋明示フラグ不在時）に外部 `objcopy`/`strip` を呼ばないよう条件分岐し、`build/context.o` 等も純粋モード時は自前 `--as` を選択できるようにする。
   - 5 モジュールビルド入力（`build/*_in.scm`, `build/stdlib_input.scm`）の組立経路が外部 `$(PYTHON)` に依存せず完結するよう整理する（`lint_sexpr.py` 検査はネイティブ `--self-sast` による Stage 0 検査へ統合または互換維持）。

4. **Step 4: [bootstrap.sh](../../../ulisp/bootstrap.sh) の一本化・Stage 0 ゲート・Stage 2 == Stage 3 ELF 完全一致検証**
   - `BOOTSTRAP_MODULAR=auto` ロジック（119–132 行）を是正し、`--pure` / `--pure-tools` 指定時も **標準の 5 モジュール並列ブートストラップ（`BOOTSTRAP_MODULAR=1`）で実行** する（`--monolithic` / `--split-link` 指定時のみ直列）。さらに `--modular` 既定経路自身で自前ツールチェーン（`--as` + `--ld`）を使用する統合設計とする（ホスト `as`/`ld` が必要なデバッグ用途には明示フラグを残す）。
   - Stage 1 実行前の Stage 0 品質ゲートとして、ネイティブシード（`$BOOT_BIN`）を用いた `--self-sast` 自己監査（`#993`）および（有効時・実装済時）`--verify-proofs`（`#994`）を実行する。
   - Stage 2 vs Stage 3 検証（565–577 行）を拡張し、5 モジュール全ての `.s` に加えて以下すべての **`cmp -s` + `sha256sum` ビット完全一致** を義務化し一覧表示する：
     - `stage2_<mod>.s == stage3_<mod>.s`（5 モジュール）
     - `stage2_<mod>.o == stage3_<mod>.o`（5 モジュール）
     - `stage2_ulisp_stdlib.o == stage3_ulisp_stdlib.o`
     - `stage2-modular == stage3-modular`（最終静的 ELF64 バイナリ）

5. **Step 5: [test_pure_bootstrap.sh](../../../ulisp/tests/test_pure_bootstrap.sh) の完全遮断テスト化**
   - `gcc`, `clang`, `as`, `ld`, `objcopy`, `strip`, `python`, `python3`, `gosh` の全 9 ツールを終了コード 99 のシャドウスタブで遮断した**後に**、事前の `ulisp_stdlib.o` ビルド無しで以下を検証するよう更新する：
     - Step 1: 全 9 シャドウスタブの遮断確認（exit 99）。
     - Step 2–4: `--target-elf`、`-c` / `--ld`、およびスタブ遮断下での `ulisp_stdlib.o` 自前生成＋分割リンク検証。
     - Step 5: `runtime/concurrency/context.s` の Pass 144a（`--as`）単体アセンブル検証。
     - Step 6: `./bootstrap.sh --pure`（5 モジュール並列 pure 3-Stage ブートストラップ）を遮断環境下で完走し、`stage2 == stage3`（全 `.s`, 全 `.o`, `ulisp_stdlib.o`, `stage{2,3}-modular` ELF）の SHA-256 ビット完全一致を検証。

6. **Step 6: メモリ・所要時間・全テスト回帰検証**
   - `-j4` 並列 pure ブートストラップ実行時の MaxRSS（`/usr/bin/time -v`）を計測し、`<= 2,000 MB`/job（`#998` 基準維持）を確認する。
   - `make -C ulisp bootstrap test_pure_bootstrap self_sast test test_ulisp_cc_native` が全件 PASS することを検証する。

---

## 7. 完了条件 / Success Criteria (DoD)

- [x] `gcc`, `clang`, `as`, `ld`, `objcopy`, `strip`, `python`, `python3`, `gosh` を全て終了コード 99 のシャドウスタブで遮断した環境下において、事前ビルド済み `ulisp_stdlib.o` 無しの状態から **5 モジュール並列 pure ブートストラップ**（`ulisp_stdlib.o` ビルド・`context.s`/`thread.s`/`futex.s` 自前アセンブル検証・5 モジュール並列コンパイル/リンク）が 100% 完走すること。
- [x] Stage 1 前段（Stage 0）でネイティブコンパイラによる `--self-sast` 品質ゲート（`#993`：0 違反）および（導入済時）`--verify-proofs` 契約ゲート（`#994`）が連動実行されること。
- [x] Stage 2 と Stage 3 において、全 5 モジュール `.s`・`stage{2,3}_ulisp_stdlib.{s,o}`・全 5 モジュール `.o`・最終静的 ELF64 バイナリ（`build/stage2-modular == build/stage3-modular`）の **全成果物が SHA-256 ビット完全一致**（`cmp -s` PASS）すること。
- [x] `-j4` 並列 pure ブートストラップ実行時の各ワーカー MaxRSS が `#998` 既定枠（`BOOTSTRAP_MEM_PER_JOB_MB=2000`）以内に収まり、OOM スラッシングが発生しないこと。
- [x] `make -C ulisp bootstrap test_pure_bootstrap verify_zero_gauche test` および `bin/ulisp-cc`（`test_ulisp_cc_native`）が昇格済み自前リンク版 `bin/ulisp-boot` 上で全件 PASS すること。

---

## 8. 検証結果 / Verification Results

### 8.1 Stage 0 Gate & Unified Pure 3-Stage Modular Fixpoint (SHA-256 Bit-Identity Across All 13 Outputs)

- **Stage 0a (`./bin/ulisp-boot --self-sast --audit-only`)**: `0 violation(s)` (PASS)
- **Stage 0b (`--verify-proofs --proof-stats` & 0-Byte Theorem Erasure Gate)**: `total-proved=5 theorem-proved=4 theorem-erased=4 scheme-bce=3 c99-bce=0 fuel-elided=0` (PASS)

| Artifact Pair (`stage2 == stage3`) | `cmp -s` | SHA-256 Digest |
| :--- | :---: | :--- |
| `ulisp_stdlib.s` | PASS | `fec6bb5cc1a0ba8f4a31a067f2635b5476b3db44d22030b9771e8f9845510eea` |
| `ulisp_stdlib.o` | PASS | `7a68f14f8d3f7358a482e4d1a8fce71fd0794933445a34d102e947fdfb01038d` |
| `compiler_base.s` | PASS | `16847a34718f45eb8ca764e242c16d24674a1b4a70e51fdc08c02b03c9806677` |
| `compiler_base.o` | PASS | `43bfc0f639f1af27b6e638f17eda49374c9d94b356daece9a0974ee569fac849` |
| `frontend_passes.s` | PASS | `a58ed338e54781a35a5369ff5536588db083d21f5be906712e37efe050faac3d` |
| `frontend_passes.o` | PASS | `98aa4209ee4ab241022a0de68c87b643726e0d93786b9a86c60499ddfec7c544` |
| `lir_passes.s` | PASS | `e80a917a40e7f84cebd4c3a6ce72a45f6ee8b845e381b174022bdc87e31cf00d` |
| `lir_passes.o` | PASS | `dd0e445383701a2bd6a0d53f0179f2f3a95d21da1b0a90fed5d3d8a7cb48fbc6` |
| `backend_passes.s` | PASS | `2b02e24cd87790c73bfb5ff608f6610386cd1362dfc821bc8f309479d780a8b5` |
| `backend_passes.o` | PASS | `da4e1c37f63298ba93b1c2bac5c749b920b30271fd2611b64b4c0f37e3240abc` |
| `compiler_driver.s` | PASS | `5b27271c4ccd39a2425b90a986bbb631203acfec340480c03b1871598e726aa1` |
| `compiler_driver.o` | PASS | `d4847e2286e9fab107688224545632389f73ddef51dcc0ce7f0575748a6a8dce` |
| **`stage2-modular` == `stage3-modular` (ELF) == `bin/ulisp-boot`** | **PASS** | **`05555f2527d2205b328ffbbac660a7dc0a9e3fa967de205c599134e03046531c`** |

### 8.2 Worker Memory Footprint (MaxRSS vs `#998` 2,000 MB Budget)

| Worker Phase (Largest Module `compiler_base` / Link) | MaxRSS | Elapsed | Status |
| :--- | ---: | ---: | :---: |
| Compile (`./bin/ulisp-boot < build/compiler_base_in.scm`) | `1,094,312 KB` (`~1,068.7 MB`) | `11.95s` | PASS (`<= 2,000 MB`) |
| Assemble (`./bin/ulisp-boot --as --64`) | `1,965,980 KB` (`~1,919.9 MB`) | `5.32s` | PASS (`<= 2,000 MB`) |
| Static Link (`./bin/ulisp-boot --ld -static --gc-sections`) | `143,900 KB` (`~140.5 MB`) | `1.13s` | PASS (`<= 2,000 MB`) |

### 8.3 Test Suites & Repository Quality Gates (Promoted Self-Linked `bin/ulisp-boot`)

- **`make -C ulisp bootstrap`**: **PASS** (Stage 0a/0b + Stage 1–3 Pass 144a/144 + 13/13 bit-identity + promotion).
- **`make -C ulisp test_pure_bootstrap`**: **16 / 16 PASS** under 9-tool exit-99 masking (`gcc`, `clang`, `as`, `ld`, `objcopy`, `strip`, `python`, `python3`, `gosh`), covering `--target-elf` (42), `-c` + `--ld` (120), pure `ulisp_stdlib.o` + split link (`PureBootstrap:42`), Pass 144a `--as` on `context.s` (8,984 B) / `thread.s` (4,344 B) / `futex.s` (3,232 B), and full 5-module parallel `./bootstrap.sh --pure` bit-identical ELF fixpoint.
- **`make -C ulisp test_cli_diagnostics`**: **12 / 12 PASS** (resolved cross-slice `.text` branch relocation bug via `rel32_xslice` `R_X86_64_PLT32`).
- **`make -C ulisp verify_zero_gauche lint_sexpr test_lint_sexpr self_sast proof_check ulisp-cc test_ulisp_cc_native`**: **ALL PASS** (`305` + `72` files S-expr balanced, `23` Python lint unit tests, `0` SAST violations, `PROOF_CONTRACTS_OK`, Lua 5.4.7 33-TU SHA-256 parity + official `all.lua` `final OK !!!` + `23.35x` / `12.30x` native speedup over `gosh`).
- **`make -C ulisp test`**: **ALL PASS** (Phase 1–7 complete ULisp compiler, C99 frontend, sanitizer, concurrency, and PEG suite).
- **Root Quality Gates (`make check_format && make static_analysis && make py_compile`)**: **ALL PASS** (`xenon` A-grade, `mypy --strict src`: `Success: no issues found in 618 source files`).
