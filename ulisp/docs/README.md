# ULisp 開発者・アーキテクチャ技術ガイド

本ディレクトリは、**ULisp (Underlying LISP)** ネイティブ AOT コンパイラの実装者およびコントリビューター向けの詳細技術リファレンスである。

システム全体における位置付け、高位設計思想、Tagged Pointer、ABI 規約については、正典仕様書である [DSN-33 (ULisp 包括設計仕様書)](../../docs/designs/DSN-33-ulisp_underlying_x86_native_aot_compiler_architecture_specification.md) を参照すること。

---

## 体系目次 (Documentation Catalog)

ULisp のドキュメント群は、役割プレフィックス命名規約（`spec_` 仕様書、`guide_` 手順書、`ref_` 規格リファレンス）に基づいて体系化されています。

```text
ulisp/docs/
├── spec_*.md       # アーキテクチャ・中間言語・ランタイム仕様書
├── guide_*.md      # ビルド・テスト・セルフホスト検証手順書
└── ref_*.md        # Scheme 標準規格 (R7RS) 準拠状況リファレンス
```

### 1. 設計・アーキテクチャ仕様書 (`spec_*.md`)

1. **[パイプライン・Nanopass 詳細仕様書](spec_pipeline.md)** (`spec_pipeline.md`)
   - 3層物理分離（Frontend / LIR / Backend）パイプラインデータフロー
   - Pass 010〜160 の入出力 S 式形式と不変条件（Invariants）
   - 最適化パス（CP0, LVN, ANF, Annotator, RTyper, Contification, TBAA/Escape）
2. **[Nanopass Framework 言語仕様書 (自動生成)](spec_nanopass.md)** (`spec_nanopass.md`)
   - 中間言語定義（`L_src`, `L_core` 等）の終端・非終端構文規則
   - 言語継承・構文遷移図（Mermaid Derivation Graph）
   - `ulisp/tools/generate_nanopass_docs.scm` による完全自動生成仕様
3. **[低レベル IR (LIR) 正典仕様書](spec_lir.md)** (`spec_lir.md`)
   - 機械抽象 3 番地 LIR の S 式正典構文（`%lir-program`）
   - 制御フロー、レジスタ/スタック転送、算術論理演算、ヒープアロケーション
   - Canonical LIR 境界契約と多層バリデータ（`lir_verifier.scm`）
4. **[ファーストクラス継続 (`call/cc`) & dynamic-wind 技術仕様書](spec_continuations_and_unwind.md)** (`spec_continuations_and_unwind.md`)
   - R7RS Section 6.10 準拠の完全なファーストクラス継続
   - スタックセグメントコピー（Stack-Segment Copying）方式と 8MB クランプガード
   - LCA (Lowest Common Ancestor) 探索による unwind/rewind アルゴリズム
   - 多値連携・協調型コルーチン（Coroutine Generator）
5. **[ガベージコレクション & メモリモデル仕様書](spec_gc_and_memory.md)** (`spec_gc_and_memory.md`)
   - 64-bit Tagged Pointer メモリモデル（Fixnum `00`, Heap `01`, Symbol `10`, 即値 `0x2F`〜`0x6F`）
   - Cheney 2-Space コピー GC アーキテクチャと完全ゼロアロケーション走査
   - GC Safepoint、スタックマップ生成（Pass 131）、およびエスケープ解析（Pass 120）
6. **[バックエンド & コード生成仕様書](spec_backend.md)** (`spec_backend.md`)
   - マルチターゲット（x86-64 Linux, AArch64 Linux, Portable C99）コード生成
   - Calling Convention（引数・戻り値・Callee-saved レジスタ）
   - 末尾呼出最適化（TCO: Tail-Call Optimization）と直接ジャンプ変換
   - ベアメタル・システムコール直発行（`%syscall`）と libc 依存ゼロ設計

### 2. 開発・検証・ビルド手順書 (`guide_*.md` / クイックリファレンス)

1. **[AI・開発者クイックリファレンス](dev_cheatsheet.md)** (`dev_cheatsheet.md`)
   - `RUN_SCHEME` 実行コマンド・`MODULAR_MODULES` ビルド依存・`musl`/Lua 環境変数
   - C99 最適化ゲーティング・セルフホスト制約チェックリスト
   - `check_scheme_no_diff` / `test_fast` / `--dump-after` / `--fn` / `--disable-pass` 診断ゲート一覧
2. **[クロスプラットフォーム・コンパイル＆ビルド手順書 (macOS / Linux / BSD)](guide_portable_build.md)** (`guide_portable_build.md`)
   - Portable C バックエンド (`backend/160_backend_c.scm`) の利用方法
   - macOS (Apple Silicon / Intel Mac) および Linux/BSD でのビルド・実行手順
   - `(!target c)` ディレクティブによる C99 生成と Clang/GCC ネイティブバイナリ作成
3. **[テストおよび検証ガイド](guide_testing.md)** (`guide_testing.md`)
   - パス別単体テスト（`tests/test_passes.scm`, `tests/passes/`）
   - インクリメンタル E2E テスト（Phase 1〜7 / `test.sh`）
   - 3 段階ブートストラップ不動点検証（`diff stage2.s stage3.s == 0` / `bootstrap.sh`）
   - ファーストクラス継続 & dynamic-wind テスト（`test_call_cc.scm`）
   - Mytkowicz バイアス排除 差分テスト（`tools/differential_test_ulisp.py`）
   - 階層化 LIR 単体テスト（`test_lir.sh` & `test_backend.sh`）
4. **[3-Stage Bootstrap & 不動点自動検証プロトコル仕様書](guide_bootstrap.md)** (`guide_bootstrap.md`)
   - META II および不動点理論に基づくコンパイラ自己ホスト性（Self-Hosting）の数学的証明
   - Stage 0（シード）→ Stage 1 → Stage 2 → Stage 3 パイプライン
   - `make -C ulisp bootstrap_verify` ワンコマンド自動検証と bit-for-bit 完全一致判定

### 3. 言語規格・リファレンス (`ref_*.md`)

1. **[R7RS 仕様準拠状況リファレンス (R7RS-small / R7RS-large)](ref_r7rs_compliance.md)** (`ref_r7rs_compliance.md`)
   - R7RS-small (Section 4〜6 / 全16標準ライブラリ) の完全対応・部分対応・未対応機能一覧
   - R7RS-large (Red Edition, Tangerine Edition, 主要SRFI) の対応状況
   - AOT コンパイラとしての設計トレードオフと未実装機能ロードマップ
2. **[ベンチマーク・性能実測リファレンス (Lua 5.4.7 `lua_gcc` vs `lua_ulisp` & Scheme AOT)](ref_benchmarks.md)** (`ref_benchmarks.md`)
   - 無改変 Lua 5.4.7 全 33 TU ビルドにおける `lua_gcc` (GCC `-O2`) vs `lua_ulisp` (ULisp `-O2`) のバイナリサイズ・命令数・`all.lua` / `big.lua`・VM マイクロベンチマーク比較と最適化推移 (#925〜#936)
   - Scheme ネイティブ AOT / Portable C / Pure C / Chez Scheme / Gauche の正典実行性能ベースライン要約

---

## クイックリファレンス

### ディレクトリ構成
```text
ulisp/
├── Makefile                 # モジュラービルド・単一 compiler.scm 結合・テスト自動化
├── compiler.scm             # $(PASSES) を結合して自動生成されるコンパイラ本体
├── test.sh / test_c.sh / test_lir.sh / test_backend.sh / bootstrap.sh
├── lib/                     # Scheme 標準ライブラリ (.scm / .sld)
│   ├── continuation.scm     # ファーストクラス継続 call/cc & dynamic-wind (Issue #540)
│   ├── values.scm           # R7RS 多値 values & call-with-values (Issue #538)
│   ├── exception.scm        # R7RS 例外 guard & raise (Issue #531)
│   ├── gc.scm               # Cheney's 2-Space コピー GC (完全ゼロアロケーション, Issue #501)
│   ├── posix.scm            # POSIX システムコール & I/O
│   ├── reader.scm / printer.scm / string.scm ...
│   └── ulisp/proof/         # Proof DSL ライブラリ (diff_logic.scm, tactics.scm, proof.sld)
├── compiler/                # コンパイラ基盤ユーティリティ & ドライバ
│   ├── helpers.scm          # 共通AST操作・シンボル/ラベル生成
│   ├── primitives.scm       # プリミティブ述語分類・定数畳み込み
│   ├── nanopass.scm         # Nanopass/Picopass/Femtopass/Attopass DSL エンジン
│   ├── pass_manager.scm     # 統一 Pass Manager・依存DAG・解析キャッシュ・不動点ドライバ
│   ├── verifier.scm         # 軽量 IR Verifier フレームワーク (Issue #576)
│   ├── sast.scm             # Self-SAST 監査ゲート (Issue #993)
│   ├── proof_verifier.scm   # コンパイル時 Proof DSL 検証器 (Issue #994)
│   └── driver.scm           # コンパイルドライバ・CLI・--batch 常駐モード
├── frontend/                # Scheme Frontend メタコンパイラ層 (Pass 010〜120)
│   ├── frontend_lang.scm    # L_cst -> L_src -> L_core -> L_anf -> L_lifted, L-StagePoly
│   ├── 010_library.scm      # Pass 010: R7RS define-library & import (Issue #548)
│   ├── 015_dsl_expander.scm # Pass 015: Nanopass DSL 手続き型展開 (Issue #587)
│   ├── 020_macro_expander.scm # Pass 020: 衛生的マクロ展開器 (Issue #533)
│   ├── 025_top_level.scm    # Pass 025: トップレベル定義巻き上げ (Issue #570)
│   ├── 026_029_desugar_*.scm# Pass 026-029: 構文別脱糖 (Issue #574)
│   ├── 030_desugar.scm      # Pass 030: 構文脱糖 (fuse-rules 単一走査)
│   ├── 040_analysis.scm     # Pass 040: 静的スコープ・高速自由変数解析 (Issue #529)
│   ├── 050_cp0.scm          # Pass 048/050: インライン展開・CP0 最適化
│   ├── 060_lvn.scm          # Pass 060: ローカル値番号付け LVN (Issue #521)
│   ├── 070_anf.scm          # Pass 070: ANF 正規化 (3 番地コード化, Scoped Pool)
│   ├── 080_annotator.scm    # Pass 080: 0-CFA・抽象解釈型アノテータ (Issue #517)
│   ├── 090_rtyper.scm       # Pass 090: RType 推論 & アンボクシング (Issue #518)
│   ├── 100_contify.scm      # Pass 100: Contification 最適化 (Issue #522)
│   ├── 110_closure_convert.scm # Pass 110: クロージャ変換 (ラムダリフティング, フラット環境)
│   └── 120_alias_escape.scm # Pass 120: TBAA & エスケープ解析 (Issue #525)
├── frontend_c/              # C99 Frontend 層 (Lexer/CPP/Parser/Sema/Lowering)
│   ├── c_lang.scm           # L_c_ast -> L_c_typed 定義
│   └── c99_lower_*.scm      # MIR / ABI / Inline Asm 低レベル化 (Issue #967)
├── lir/                     # LIR / Middle-End 中間表現層 (Pass 123〜133)
│   ├── lir_lang.scm         # L_lir_managed / L_lir_core / L_mir_ssa / L_lir_mach (Issues #835, #966)
│   ├── lir_semantics.scm    # LIR 実行可能形式意味論 SSOT (Issue #997)
│   ├── lir_verifier.scm     # Canonical LIR バリデータ (Issue #589)
│   ├── 123_127_lir_*.scm    # Pass 123-127: 機能責務別 LIR 低レベル化 (Issue #583)
│   ├── 128_lir_branch_fusion.scm # Pass 128: 分岐融合 & Hot/Cold 分離
│   ├── 129_lir_primitives.scm # Pass 129: 命令選択 (Issue #573)
│   ├── 130_lir.scm          # Pass 130: 低レベル IR (LIR) 生成 (Issue #502)
│   ├── 131_lower_managed_dialect.scm / 131_lir_safepoint.scm # Managed 降格 & Safepoint
│   ├── 132_lir_braun_ssa.scm / 132a..c_*.scm # Pass 132: 4 モジュール構成 Braun SSA・C99 mem2reg・MIR 最適化・降格 (Issue #1019)
│   └── 133_lir_peephole.scm / 133a..d_*.scm # Pass 133: 5 モジュール並列最適化群 (Issue #1000)
├── backend/                 # Backend コード生成層 (Pass 140〜160)
│   ├── backend_lang.scm     # L_asm_x86 / L_asm_aarch64 言語定義
│   ├── 140_backend_x86_64.scm / 140a,c,d,e_*.scm # Pass 140: x86-64 ISel/Layout/Emit/Stubs
│   ├── 141_backend_x86_gc.scm # Pass 141: x86 世代別コピー GC ルーチン (Issue #569)
│   ├── 142_backend_x86_freestanding.scm # Pass 142: x86 ベアメタルランタイム (Issue #569)
│   ├── 143_backend_x86_peephole.scm # Pass 143: x86 機械語覗き穴最適化
│   ├── 144_backend_x86_elf.scm / 144a_x86_assembler.scm / elf64_builder.scm # 内蔵アセンブラ & ELF64 リンカ
│   ├── 150_backend_aarch64.scm # Pass 150: AArch64 GNU アセンブリコード生成
│   └── 160_backend_c.scm    # Pass 160: Portable C99 コード生成 (Issue #504)
├── vm/                      # 参照 LIR 仮想マシン
│   └── lir_interpreter.scm  # LIR リファレンス VM & 翻訳検証 (Issue #997)
├── tests/                   # 統合テストスイート
│   ├── passes/              # 各 Nanopass 1:1 対応単体テスト (Issue #572)
│   └── ...
└── docs/                    # 本技術リファレンス
    ├── README.md            # 総合目次 (本ファイル)
    ├── dev_cheatsheet.md    # AI・開発者クイックリファレンス (Issue #1004)
    ├── spec_pipeline.md     # パイプライン・Nanopass 詳細仕様書
    ├── spec_nanopass.md     # Nanopass Framework 言語仕様書 (自動生成)
    ├── spec_lir.md          # Canonical 低レベル IR 正典仕様書
    ├── spec_continuations_and_unwind.md # ファーストクラス継続技術仕様書
    ├── spec_gc_and_memory.md# GC & メモリモデル仕様書
    ├── spec_backend.md      # バックエンド & コード生成仕様書
    ├── guide_portable_build.md # ポータブル C ビルド手順書
    ├── guide_testing.md     # テストおよび検証ガイド
    ├── guide_bootstrap.md   # 3-Stage Bootstrap 仕様書
    ├── ref_r7rs_compliance.md # R7RS 言語仕様準拠状況リファレンス
    └── ref_benchmarks.md    # ベンチマーク・性能実測リファレンス
```

### 主要コマンド
```bash
# 高速回帰スイート & 10秒 Scheme ゼロ差分ゲート
make -C ulisp -j4 test_fast
make -C ulisp check_scheme_no_diff

# 全テスト (並列実行)
make -C ulisp -j4 test

# 階層化テスト (Frontend LIR 単体テスト + Backend 単体テスト)
make -C ulisp test_lir
make -C ulisp test_backend

# 3段階モジュラー不動点検証
make -C ulisp -j4 bootstrap_verify_modular

# 仕様書 (Nanopass / LIR 意味論表) の自動再生成
make -C ulisp docs_nanopass
make -C ulisp generate_spec_lir
```
