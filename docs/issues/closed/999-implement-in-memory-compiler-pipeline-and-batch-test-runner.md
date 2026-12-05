---
ID: 999
種別: Feature
優先度: High
ステータス: Closed
完了日: 2026-12-06
---

# [FEAT/ENH] コンパイラ・アセンブラ・リンカの完全インメモリ・パイプライン化および常駐バッチテスト実行基盤の構築 (ID: 999)

## 1. 概要 / Summary

現在 `make -C ulisp test`（全体で約 50〜60 分）および 3-Stage モジュラーブートストラップ（`make -C ulisp test_aot`、Stage 1〜3 で約 20〜30 分）は、ビルド対象・テスト 1 件ごとに以下のプロセス起動・ディスク I/O・テキスト往復を数百回反復している：

1. **巨大 `.scm` ファイル生成・再読込**: `cat` による連結ファイル（`compiler_passes.scm` 等）のディスク書出とプロセス起動毎の `.sbi`／`.scm` 再パース
2. **`.s` アセンブリテキストのディスク書出＆再パース (`Makefile:2330-2352`)**:
   - `stage1-modular < build/*_in.scm > build/stage2_*.s` で数万行のテキスト `.s` を書き出し、
   - 直後に `./build/stage1-modular --as --64 stage2_*.s -o stage2_*.o` を別プロセスで起動して全行を再字句・再構文解析（`assemble-x86-relocatable`）している
   - さらにC99 経路（`build-x86-64-elf-obj` in [144_backend_x86_elf.scm](../../../ulisp/backend/144_backend_x86_elf.scm)）でも、メモリ上で一度 `emit-x86-64` により文字列行リストを生成してから `assemble-x86-relocatable` で文字列を再パースしている
3. **`.o` 単位のディスク書出＆リンカ別起動 (`Makefile:2321-2328, 2354-2361`)**:
   - `--ld $^ -o $@` が `link-elf64-relocatable-objects` で全 `.o` ファイルをディスクから再読込してリンクしている
4. **`test.sh` / C99 単体テストのプロセス毎起動**: 数十個の小テストごとに `ulisp-boot` + `as` + `ld` を新規起動して実行ファイルを生成している

本 Issue では、（1）Scheme コンパイラからの直接 ELF64 `.o` 出力（`--emit-obj`）、（2）x86 IR（S 式）→ Pass 144a エンコーダ直接接続によるテキスト化・再パース削減、（3）複数オブジェクトバイトベクタのインメモリリンク（`link-elf64-relocatable-bytevectors`）＆ 常駐 `--batch` コンパイル／テストワーカーの実装により、プロセス起動・`.s` 中間 I/O・文字列往復コストを削減し、`bootstrap` / `make test` の所要時間を劇的に短縮する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [Issue #995 (Self-Compile 品質ゲート：完全自前ツールチェーン化)](995-unify-modular-pure-bootstrap-and-elf-fixpoint-gate.md)
  - [Issue #932 (C99 コンパイラドライバ `ulisp-cc` ネイティブ AOT 化)](932-build-native-aot-ulisp-cc-compiler-driver-binary.md)
  - [Issue #992 (C99 / Lua 5.4.7 実行速度最適化：安定版マイルストーン)](992-beat-gcc-execution-speed-on-lua-547-workloads.md)
  - [Issue #1000 (`133_lir_peephole.scm` の責務別分割)](../1000-split-133-lir-peephole-for-parallel-bootstrap-speedup.md) / [Issue #1001 (`test_fast` ＆ 並列実行化)](../1001-add-tiered-test-fast-and-parallel-test-execution.md) / [Issue #1002 (`check_scheme_no_diff` 10秒ゲート)](../1002-add-scheme-mode-zero-diff-fast-gate.md)
  - [144_backend_x86_elf.scm](../../../ulisp/backend/144_backend_x86_elf.scm) / [144a_x86_assembler.scm](../../../ulisp/backend/144a_x86_assembler.scm) / [elf64_builder.scm](../../../ulisp/backend/elf64_builder.scm)
  - [driver.scm](../../../ulisp/compiler/driver.scm) / [c_driver.scm](../../../ulisp/driver/c_driver.scm) / [Makefile](../../../ulisp/Makefile)

---

## 3. 全 16 大スペシャリストエージェント統合レビュー / Governance Review

| エージェント | 担当観点 | 指摘事項・設計合意 |
| :--- | :--- | :--- |
| **Project Manager (PM)** | 全体統括・段階移行 | Phase 1 (`--emit-obj`) → Phase 2 (Direct x86 IR→144a) → Phase 3 (In-Memory Link / `--batch`) の順に段階投入し、毎 Phase で従来 `.s`→`--as`→`--ld` とのビット一致を検証する。 |
| **Information Security Specialist** | バッチ入力・ELF 安全性 | `--batch` マニフェストのパス走査（CWE-22）・コマンド注入（CWE-78）を禁止し、インメモリ実行・生成 ELF でも `PT_GNU_STACK=RW`（`W^X`）を厳守する。 |
| **Systems Architect** | パイプライン境界 | `140d_x86_emit.scm` / `144a` / `elf64_builder.scm` の責務を明確分離し、C99 と Scheme の両ドライバから共通のインメモリ ABI を利用可能にする。 |
| **QA Specialist** | ビット同一性・状態隔離 | Phase 1〜3 生成物が従来パスと **100% SHA-256 ビット一致**（または ELF 等価）、`--batch` で連続 10 コンパイル後に単発実行と完全一致することを必須ゲートとする。 |
| **Database / Data Infra Specialist** | ヒープ＆RSS 制御 | 常駐 `--batch` でモジュール群を連続処理する際、`gc-reclaim-if-over!` と一時テーブル破棄を毎ジョブ末尾に挟み RSS 肥大（CWE-400）を防ぐ。 |
| **Network Specialist** | I/O・並列シャード | `-j4` 等並列起動時でも `--batch` ワーカー間の一時ファイル・標準出力が混線しないよう明示 `-o` 出力・単位別プロファイル出力とする。 |
| **IT Specialist (NLP & IR)** | 構造化 IR 直結 | `(mov reg1 reg2)` 等の構造化 x86 IR を文字列経由せず Pass 144a エンコーダへ直接供給し、`%raw-asm` のみ既存パーサへフォールバックする設計とする。 |
| **IT Strategist** | 投資対効果 (ROI) | まず Phase 1 (`Makefile:2330-2352` の `--emit-obj` 化) だけで `.s` 書出＋Stage 1〜3 各 6 回の `--as` 起動を即時削減し、続いて Direct IR ＆ `--batch` へ進む。 |
| **IT Service Manager** | CI/ブートストラップ運用 | 従来通り `.s` 出力を残す `--save-temps` / レガシーフォールバックを維持し、デバッグ・障害調査性を損なわない。 |
| **Embedded Systems Specialist** | ELF 構造・再配置厳密性 | `.rela.text`, `.symtab`, `.strtab`, セクションアラインメント（`16B`/`.p2align`）のバイトレイアウトを `build-elf64-relocatable` 基準と 1 バイト違わず一致させる。 |
| **Systems Auditor** | 決定論性・再現性検証 | DDC / 3-Stage ブートストラップ `stage2-modular == stage3-modular` 検証を `--emit-obj` / インメモリモード双方で再現可能にする。 |
| **UI/UX & Docs Designer** | CLI・測定レポート | `--emit-obj` / `--batch` / `--batch-link` フラグを `driver.scm` ヘルプおよび [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) へ反映する。 |
| **Education Specialist** | パイプライン規約明文化 | 各グローバル状態（カウンタ・ジャンプテーブル・文字列テーブル）のジョブ間リセット表をソースコメントに明記する。 |
| **Software Development (SWD)** | セルフホスト制約 | ローカル `set!` 禁止、2 引数 `+`/`-`/`*`/`append` 限定、`(gauche ...)` 非依存の純 ULisp 構文で実装する。 |
| **Application Specialist (APS)** | `test.sh` / テスト効率化 | `test.sh` 内の小テスト群を `--batch` モードで一括コンパイル・連続実行し、`as`/`ld` プロセス起動回数を抜本削減する。 |
| **IT Specialist (PLC)** | エンコード互換性 | x86 IR オペランド表現（`%disp`, `%sib`, `%imm`, `%mem`, `movsxd` 等）と Pass 144a 命令エンコーダのマッピング漏れ・符号拡張差異を 0 件に抑える。 |

---

## 4. 脅威モデリングと安全性要件 / Threat Model & Safety Requirements

- **THREAT-999-1 (`--batch` ジョブ指定のパストラバーサル / コマンド注入: CWE-22 / CWE-78)**:
  - `--batch` へ外部・未検証の入力ファイルリストや出力先を渡した際、相対上位パス逸脱やメタ文字（`;`, `` ` ``, `$()`）による意図しないファイル破壊・コマンド実行のリスク。
  - **緩和策**: `driver.scm` / `c_driver.scm` の既存安全検査（`C99-DRV-002` 相当）を適用し、入出力パス・シンボルの妥当性検証と安全でない文字の即時拒否を行う。外部シェル呼び出し（`system` 等）は一切使用しない。
- **THREAT-999-2 (`--batch` 常駐実行時の RSS / ヒープ枯渇: CWE-400)**:
  - 大規模モジュール（`lir_passes` 等）を同一プロセスで連続コンパイルすると、中間 IR・ハッシュ表・文字列ベクタが累積し OOM を引き起こすリスク。
  - **緩和策**: ジョブ 1 件完了ごとにコンパイラ内の一時環境・ワークスペース参照を解放し、`gc-reclaim-if-over!`（[Issue #998](998-reduce-ulisp-compiler-bootstrap-memory-footprint.md)）で物理メモリを OS へ返却する。また `--batch` 上限ジョブ数を境界付けする。
- **THREAT-999-3 (インメモリ生成 ELF の `W^X` 違反・非決定性ドリフト)**:
  - Direct x86 IR→144a 経路と `.s`→`--as` 経路の間で、`.p2align` パディング、`disp8/disp32` 短縮符号化、シンボル出現順が微妙に食い違うリスク、および実行可能スタック生成リスク。
  - **緩和策**: インメモリ `PT_GNU_STACK` は常に非実行 (`RW`) を強制し、Stage 1〜3 各モジュールの `.o` と最終 ELF をレガシー `.s`→`--as`→`--ld` 経路と **`cmp -s` / SHA-256 完全一致** 検証するテストを必須化する。
- **THREAT-999-4 (`--batch` 複数回実行時のグローバル状態汚染)**:
  - `*lir-inl-uid*`, `*x86-switch-jump-tables*`, `*x86-switch-jt-counter*`, `*c99-lbl*`, `*inline-asm-*`, 文字列リテラル／シンボルの連番カウンタが前ジョブから持ち越されると、誤ラベル参照や非決定的バイナリが発生する。
  - **緩和策**: `reset-compiler-session-state!`（Scheme / C99 共用リセット関数）を新規定義し、`--batch` の各コンパイル単位開始前に全グローバルカウンタ・テーブルを初期化する。

---

## 5. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [144_backend_x86_elf.scm](../../../ulisp/backend/144_backend_x86_elf.scm)（`build-x86-64-elf-obj` の構造化 IR 直接受付、`link-elf64-bytevectors-to-file`）
- [x] [144a_x86_assembler.scm](../../../ulisp/backend/144a_x86_assembler.scm)（構造化 x86 IR インストラクション `%ir-lbl`/`%ir-align`/`%ir-sec`/`%ir-inst` 直接エンコード入口・`%raw-asm` 混在・`profile-x86-asm-parse-only` 対応）
- [x] [elf64_builder.scm](../../../ulisp/backend/elf64_builder.scm)（ファイル読込を経由せず ELF64 `u8vector` リストから直接静的リンクする `link-elf64-relocatable-bytevectors`）
- [x] [140_backend_x86_64.scm](../../../ulisp/backend/140_backend_x86_64.scm) / [140d_x86_emit.scm](../../../ulisp/backend/140d_x86_emit.scm)（構造化 IR 直接発行モード `*emit-structured-mode*` ＆ `compile-x86-64-ir` ヘルパ）
- [x] [driver.scm](../../../ulisp/compiler/driver.scm)（`--emit-obj`, `--batch` マニフェスト対応、ジョブ毎 `reset-compiler-session-state!`、CWE-22/78/400 防御）
- [x] [Makefile](../../../ulisp/Makefile)（`BOOTSTRAP_IN_MEMORY ?= 0` モジュラーブートストラップ・`test_in_memory_pipeline` 統合・`STRIP_WITH_DEBUG` セクション保護）
- [x] [test_in_memory_pipeline.scm](../../../ulisp/tests/test_in_memory_pipeline.scm) / [test_in_memory_pipeline.sh](../../../ulisp/tests/test_in_memory_pipeline.sh)（構造化 IR ビット一致・インメモリリンク・`--batch` 状態隔離・CWE-22/78 検証）

---

## 6. 実装方針 / Implementation Plan

Target Branch: `feat/999-implement-in-memory-compiler-pipeline-and-batch-test-runner`

```mermaid
flowchart LR
    A["x86 IR (L_asm_x86)"] -->|"従来: emit-x86-64 -> .s -> --as"| B["文字列再パース (遅)"]
    A -->|"Phase 1: --emit-obj"| C["build-x86-64-elf-obj (.s 書出・--as 起動 廃止)"]
    A -->|"Phase 2: Direct IR -> 144a"| D["構造化命令直接エンコード (%raw-asm のみテキスト解析)"]
    C --> E["インメモリ ET_REL bytevector"]
    D --> E
    E -->|"Phase 3: link-elf64-relocatable-bytevectors / --batch"| F["単一プロセス完結 ELF64 生成・連続テスト実行"]
```

### Phase 1: `ulisp-boot` / `stage1-modular` の直接 `.o` 出力 (`--emit-obj`) ＆ ブートストラップ `.s` I/O 廃止
1. `ulisp/compiler/driver.scm` (`parse-cli-arguments` 周辺) に `--emit-obj` オプションを追加する（`-o <out.o>` 指定必須）。
2. Scheme モードで `--emit-obj` 指定時は `.s` を出力せず、`ulisp/backend/144_backend_x86_elf.scm` 既存の `build-x86-64-elf-obj` を呼び出して生成された ELF64 `ET_REL` バイトベクタを直接 `<out.o>` へ書き出す（`elf64-write-binary-file!` 利用）。
3. `ulisp/Makefile`（L2311〜2353 付近）の Stage 1 / Stage 2 / Stage 3 モジュラービルドにおいて、通常時は `.s` 中間ステップ＋`--as --64` 子プロセス起動をバイパスし、`ulisp-boot --emit-obj` / `stage1-modular --emit-obj` で直接 `.o` を生成できるよう切り替える（`BOOTSTRAP_VERIFY_ASM=1` 時のみ `.s` 比較を保持）。

### Phase 2: x86 IR → Pass 144a 構造化エンコード直結（テキスト往復の撤廃）
1. `ulisp/backend/140_backend_x86_64.scm` に、最適化済み x86 IR（`L_asm_x86`）リストおよび `.data`/`.rodata`/文字列定数・ジャンプローカルセクション情報を文字列化せず返す `emit-x86-64-structured` を用意する。
2. `ulisp/backend/144a_x86_assembler.scm` の `assemble-x86-relocatable` に構造化ノード直受け入口 `%assemble-x86-structured-impl` を追加し、`mov` / `lea` / `cmp` / `test` / `jcc` / `jmp` / `push` / `pop` / `%label` / ALU 等の構造化命令は文字列トークナイザを経由せず直接エンコーダ・シンボル解決へ渡す（`%raw-asm` 文字列命令とディレクティブのみ既存パーサを通す）。
3. `ulisp/backend/144_backend_x86_elf.scm` の `build-x86-64-elf-obj`（および `c_driver.scm` の `-c` 経路）を新入口へ接続し、レガシー文字列経路との `.o` **100% バイト完全一致**を検証する。

### Phase 3: インメモリ ELF64 静的リンク ＆ `--batch` 常駐ワーカー実装
1. `ulisp/backend/elf64_builder.scm`（`link-elf64-relocatable-objects`, L1953）から「ファイル読込部」と「パーズ済み `u8vector` オブジェクトリストからの静的リンク本体 `link-elf64-relocatable-bytevectors`」を分離する。
2. `ulisp/compiler/driver.scm` に `--batch <manifest.scm>`（または stdin S 式コマンドプロトコル：`(compile-obj in.scm out.o)`, `(compile-link (list in1.scm ...) stdlib.o out.elf)`, `(compile-c99-obj opts ...)`）を実装する。
3. 各ジョブの実行前に `reset-compiler-session-state!` で全グローバル状態（カウンタ・ラベル・文字列/データリスト・キャッシュ）を初期化し、完了後に `gc-reclaim-if-over!` を呼び出して状態リークおよび RSS 肥大を防ぐ。

### Phase 4: `test_aot` / `test.sh` 統合とベンチマーク検証
1. `ulisp/test.sh` の多段コンパイル・リンクテスト群およびモジュラービルドの一部を `--batch` / `--emit-obj` 対応へ段階移行する。
2. 新設テスト `ulisp/tests/test_in_memory_pipeline.scm` で以下を自動検証する：
   - Direct IR → 144a `.o` == 従来 `.s` → `--as` `.o`（`cmp -s` / SHA-256 完全一致）
   - `link-elf64-relocatable-bytevectors` == `link-elf64-relocatable-objects`
   - `--batch` による連続 10 件コンパイル後の状態非汚染性（単発実行との完全一致）
   - 誤パス・危険文字の拒否（CWE-22 / CWE-78 ガード）
3. `ulisp/docs/ref_benchmarks.md` および `ulisp/benchmarks/BASELINE.md` へ高速化前後の所要時間実測値を記録する。

---

## 7. 完了条件 / Success Criteria (DoD)

- [x] `ulisp-boot` / `stage1-modular` が `--emit-obj` により `.s` ディスク書出・`--as` サブプロセス起動なしで直接 `.o` を生成でき、レガシー `.s` → `--as` 生成物と ELF `.o`（`cmp -s` / Stage 2 == Stage 3 全 6 `.o` ＆ ELF `d18455f2...`）が **100% 一致**すること。
- [x] Phase 2 の構造化 x86 IR → Pass 144a 直接エンコード経路と Phase 3 の `link-elf64-relocatable-bytevectors` が動作し、`test_in_memory_pipeline`（`.scm` 6/6 ＋ CLI `--emit-obj`・`--batch` 状態隔離・`compile-link`・CWE-22/78 4種拒否）が PASS すること。
- [x] `--batch` モードおよび `--emit-obj` の実測値を [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) (§2.4, §2.5) および [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) (§17) へ記録したこと（単体 `compiler_driver_in.scm` `-15.1%`、`--batch` 20 ジョブ起動 40→1・中間 `.s`/`.o` 0 件、`BOOTSTRAP_IN_MEMORY=1` Stage 2 == Stage 3 完全一致）。
- [x] `test_aot`（3-Stage ブートストラップ）、`test_in_memory_pipeline`、`test_c99_e2e`、`test_c99_pch_opt`（28/28 + E2E 18/18）、`make py_compile`、`test_compile_lua.sh`（11/11）、`test_lua_selfhost_e2e.sh`（171 checkpoints）、`self_sast` がすべて PASS し、ドキュメント内の絶対パスリンクが 0 件であること。
