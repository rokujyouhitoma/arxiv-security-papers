[ULisp トップ](../README.md) > [ドキュメント一覧](README.md) > **パイプライン・Nanopass 詳細仕様書**

---

# ULisp パイプライン・Nanopass 詳細仕様書

本ドキュメントは、ULisp コンパイラ内部の各 Nanopass の役割、入出力データ構造、最適化パス、およびパス間で維持される不変条件（Invariants）を定義する。

- 正典アーキテクチャ仕様書: [DSN-33 (ULisp 包括設計仕様書)](../../docs/designs/DSN-33-ulisp_underlying_x86_native_aot_compiler_architecture_specification.md)
- 関連仕様書:
  - [Nanopass 言語仕様書 (自動生成)](spec_nanopass.md)
  - [LIR 命令セット仕様書](spec_lir.md)
  - [継続・dynamic-wind 仕様書](spec_continuations_and_unwind.md)
  - [GC & メモリモデル仕様書](spec_gc_and_memory.md)
  - [バックエンド & コード生成仕様書](spec_backend.md)
  - [テスト実行ガイド](guide_testing.md)

---

## 1. 3層物理分離パイプライン構成図 (Architecture Overview)

ULisp コンパイラは、Issue 589（Canonical LIR 境界の確立）および Issue 590（物理層分離）に基づき、以下の 3 つの独立した物理ディレクトリ層によって構成される：

```mermaid
graph TD
    subgraph Input ["入力 (Input Source)"]
        SRC["Scheme ソースコード (forms) / ディレクティブ (!target, !gc)"]
        CSRC["C99 ソースコード (翻訳単位 / TU)"]
        DRIVER["compiler/driver.scm / c_driver_entry.scm"]
    end

    subgraph Frontend ["1. Scheme Frontend メタコンパイラ層 (ulisp/frontend/)"]
        P010["Pass 010: desugar-libraries-and-imports<br/>(frontend/010_library.scm)"]
        P015["Pass 015: expand-dsl-forms<br/>(frontend/015_dsl_expander.scm)"]
        P020["Pass 020: expand-macros-in-forms<br/>(frontend/020_macro_expander.scm)"]
        P025["Pass 025: rewrite-top-level<br/>(frontend/025_top_level.scm)"]
        P026_029["Pass 026-029: 構文別脱糖<br/>(Constructors, Conditionals, Bindings, Dynamic)"]
        P030["Pass 030: desugar-all<br/>(frontend/030_desugar.scm)"]
        P035["Pass 035: scope-resolve-all<br/>(compiler/scope.scm)"]
        P040["Pass 040: static analysis & free-vars<br/>(frontend/040_analysis.scm)"]
        subgraph FEFix ["Frontend Fixpoint Loop (run-frontend-fixpoint / -O1+)"]
            P048["Pass 048: frontend-inline-pass<br/>(frontend/050_cp0.scm)"]
            P050["Pass 050: cp0-optimize<br/>(frontend/050_cp0.scm)"]
            P060["Pass 060: lvn-all (CSE & Memoization)<br/>(frontend/060_lvn.scm)"]
            P048 --> P050 --> P060
        end
        P070["Pass 070: anf-all (L_core -> L_anf)<br/>(frontend/070_anf.scm)"]
        P075["Pass 075: stage-poly-lower<br/>(L-StagePoly -> L-Residual-ANF / ステージ構文時)"]
        P080["Pass 080: annotate-all (0-CFA, HOF Monomorph & Abstract Interp)<br/>(frontend/080_annotator.scm)"]
        P090["Pass 090: rtyper-all (Unboxing Inference)<br/>(frontend/090_rtyper.scm)"]
        P100["Pass 100: contify-all (Closure Elimination)<br/>(frontend/100_contify.scm)"]
        P110["Pass 110: closure-convert (L_anf -> L_lifted)<br/>(frontend/110_closure_convert.scm)"]
        P120["Pass 120: alias-escape-all (TBAA & Stack Allocation)<br/>(frontend/120_alias_escape.scm)"]
    end

    subgraph CFrontend ["1b. C99 Frontend 層 (ulisp/frontend_c/)"]
        CAST["C99 Parser & Elaborator<br/>(L_c_ast -> L_c_typed)"]
        CMIR["pass-c99-lower-mir (L_lir_core -> L_mir_ssa)<br/>(frontend_c/c99_lower_mir.scm)"]
        CABI["pass-c99-lower-abi (L_mir_ssa -> L_lir_core)<br/>(frontend_c/c99_lower_abi.scm)"]
        CASM["pass-c99-lower-inline-asm (L_lir_core)<br/>(frontend_c/c99_lower_inline_asm.scm)"]
        CAST --> CMIR --> CABI --> CASM
    end

    subgraph MiddleEnd ["2. LIR / Middle-End 層 (ulisp/lir/)"]
        P130["Pass 130: generate-lir (L_lifted / L-Residual-ANF -> L_lir_managed)<br/>(lir/130_lir.scm & Pass 123-129)"]
        P131["Pass 131: lower-managed-dialect (L_lir_managed -> L_lir_core)<br/>(lir/131_lower_managed_dialect.scm)"]
        P132M["Pass 132: lir-to-mir-ssa (L_lir_core -> L_mir_ssa)<br/>(lir/132a_braun_ssa_core.scm & 132_lir_braun_ssa.scm)"]
        P132OPT["Pass 132c: MIR SSA 最適化群<br/>(SCCP, GVN, Loop/LICM, ADCE, BCE / lir/132c_mir_ssa_opts.scm)"]
        P132B["Pass 132b: lower-mir-ssa-to-mach-lir (L_mir_ssa -> L_lir_mach)<br/>(lir/132_lir_braun_ssa.scm & lir_parallel_move.scm)"]
        subgraph LIRFix ["Unified L_lir_core Fixpoint Loop (run-lir-core-fixpoint-pipeline / -O2+)"]
            P132C["Pass 132 (C99): c99-lir-mem2reg-optimize<br/>(lir/132b_c99_mem2reg.scm)"]
            P128["Pass 128: lir-fuse-branches & Hot/Cold Split<br/>(lir/128_lir_branch_fusion.scm)"]
            P133["Pass 133 (133a..133g): lir-peephole-optimize<br/>(lir/133_lir_peephole.scm & 133a/b/c/d)"]
            P132C --> P128 --> P133
        end
        VERIFY_LIR["validate-lir / validate-core-lir / validate-mir-ssa / validate-mach-lir<br/>(lir/lir_verifier.scm)"]
    end

    subgraph Backend ["3. Backend コード生成層 (ulisp/backend/)"]
        P140["Pass 140: emit-x86-64 (5モジュール構成)<br/>(backend/140_backend_x86_64.scm & 140a/c/d/e)"]
        P141["Pass 141: emit-gc-collector<br/>(backend/141_backend_x86_gc.scm)"]
        P142["Pass 142: emit-freestanding-runtime<br/>(backend/142_backend_x86_freestanding.scm)"]
        P150["Pass 150: emit-aarch64<br/>(backend/150_backend_aarch64.scm)"]
        P160["Pass 160: emit-c<br/>(backend/160_backend_c.scm)"]
    end

    SRC --> DRIVER --> P010
    P010 --> P015 --> P020 --> P025 --> P026_029 --> P030 --> P035
    P035 --> P040 --> P048
    P060 --> P070 --> P075
    P075 --> P080 --> P090 --> P100 --> P110 --> P120 --> P130
    P075 -.->|二村射影・残余プログラム直接 Lowering| P130
    P130 -->|L_lir_managed| P131 -->|L_lir_core| P132M -->|L_mir_ssa| P132OPT -->|L_mir_ssa| P132B -->|L_lir_mach| P128
    CSRC --> CAST
    CASM -->|L_lir_core 合流| P132C
    P133 --> VERIFY_LIR
    VERIFY_LIR --> P140
    VERIFY_LIR --> P150
    VERIFY_LIR --> P160
    P140 --- P141
    P140 --- P142
```

---

## 2. 各層および各パスの詳細仕様 (Pass Specifications)

### 基盤: コンパイラユーティリティ & Pass Manager (`compiler/helpers.scm`, `compiler/primitives.scm`, `compiler/verifier.scm`, `compiler/pass_manager.scm`)
- **責務**: 全パス共通の述語、アキュムレータ、一意シンボル/ラベル生成ルーチン、IR Verifier、および統一 Pass Manager パイプラインスケジューラの提供。
- **主要機能**:
  - `atomic-expr?`, `pure-prim?`, `closure-prim?`, `type-predicate-op?`
  - `unique-label`, `unique-symbol`, `set-diff`, `set-union`
  - ビットマスク・型タグ定数（Fixnum, Pair, Closure, String, Vector, Continuation）
  - 軽量 IR Verifier フレームワーク (`verify-pass-output`)
  - **統一 Pass Manager 基盤 (`ulisp/compiler/pass_manager.scm` - Issue #598)**:
    - `pass-descriptor`: 各コンパイラパスのメタデータ（ID, 名前, カテゴリ, 最適化レベル, 述語/関数, Verifierフェーズ, 入出力言語, 前提依存関係, 必須フラグ）をカプセル化。
    - 最適化レベルスケジューリング:
      - `-O0`: 最小限の必須パスのみ実行（高速コンパイル）
      - `-O1`: 基本的最適化（CP0, LIR ピープホール）を有効化
      - `-O2`: 高度最適化（LVN, Annotator, RTyper, Contify, エスケープ解析, 分岐融合等）を全開実行
    - 前提条件（Prerequisites）DAG 自動検証およびサイクル検出
    - 動的パス注入機構 (Pass Injection API - Issue #637):
      - `(inject-pass-after! target-id descriptor)`: 既存パスの直後に拡張パスを安全に挿入
      - `(inject-pass-before! target-id descriptor)`: 指定パスの直前に挿入
      - `(remove-injected-pass! id)`: 注入された拡張パスを除去
      - ライブラリ側（`lib/ulisp/.../passes/`）からプラグイン的にパイプラインを拡張可能とし、コンパイラコアの純粋性を維持
    - 観測性・診断・バイセクトフック:
      - `--time-passes`（ミリ秒/ティック・ヒープ消費プロファイラ）
      - `--dump-ir=<pass>` / `--dump-after=<pass>`（指定パス直後または `all` / `lir-final` / `x86-peephole` の中間 IR ダンプ）、`--fn=<name>`（特定関数のみフィルタ）、`--print-after-all`、`--trace-passes`（AST 差分表示）
      - `--disable-pass=<list>`（カンマ区切りでの任意最適化パス無効化）
    - 自動検証・静的セキュリティ・証明ゲート連携:
      - **IR Verifier 自動連携**: パス実行直後の宣言的バリデーション実行
      - **`--verify-each-pass-vm[=N]`** (Issue #997): 参照 LIR VM ([lir_interpreter.scm](../vm/lir_interpreter.scm)) によるパス単位の翻訳検証 (Translation Validation)
      - **`--self-sast` / `--audit-only`** (Issue #993): Fused 単一走査 Attopass による CWE 検知・セルフホスト制約静的監査
      - **`--verify-proofs` / `--proof-stats`** (Issue #994): コンパイル時 Proof DSL (`define/total`, `define-theorem`) の全称性・境界チェック省略 (BCE)・CTFE fuel 消去検証
    - 省メモリ不動点・バッチ実行基盤:
      - **Dirty-Mask 有界不動点 & GC 回収** (Issue #998): `pm-run-frontend-dirty-fixpoint` / `pm-run-lir-core-dirty-fixpoint` により変更された関数・定義のみ再最適化し、パス境界で `gc-reclaim-if-over!` によりコンパイラ RSS を抑制
      - **インメモリ ELF64 & `--batch` 常駐ランナー** (Issues #999, #992): `driver.scm` による ELF64 オブジェクト／実行バイナリのインメモリ直生成・リンクおよび複数ジョブの一括コンパイル

---

### 第 1 層: Frontend メタコンパイラ層 (`ulisp/frontend/`)

#### Pass 010: R7RS ライブラリ構文脱糖 (`frontend/010_library.scm`)
- **責務**: `define-library`, `import`, `export` の解析と静的名前空間プレフィックス化。

#### Pass 015: Nanopass DSL 手続き型展開器 (`frontend/015_dsl_expander.scm` - Issue #587)
- **責務**: `define-language`, `define-pass`, `define-parser`, `define-unparser` の手続き型展開、およびホスト専用 `define-macro` の除去。
- **不変条件**: 本パス通過後、DSL 構文およびホスト専用マクロはすべて標準 Scheme 構文（`define`, `lambda` 等）へ展開され、下流のマクロ展開器（Pass 020）へ純粋な式列として渡される。

#### Pass 020: 衛生的マクロ展開器 (`frontend/020_macro_expander.scm`)
- **責務**: `define-syntax` / `syntax-rules` によるコンパイル時マクロ定義の評価と AST 展開。
- **不変条件**: 本パス通過後、ユーザー定義マクロはすべて基本構文へ置換される。

#### Pass 025: トップレベル定義巻き上げ (`frontend/025_top_level.scm` - Issue #570)
- **責務**:
  - `rewrite-top-level`: トップレベル `(define ...)` および `(define-record-type ...)` 群を解析し、単一の正規化された `(%program unique-defs body)` へ巻き上げる。

#### Pass 026〜029: 構文別ナノ脱糖パス群 (Issue #574)
- **`frontend/026_desugar_constructors.scm`**: リスト・ベクタ・文字列・バイトベクタ構築構文（`list`, `vector`, `string-append` 等）の脱糖。
- **`frontend/027_desugar_conditionals.scm`**: 条件構文（`cond`, `case`, `and`, `or`, `when`, `unless`）の基本 `if` 分岐連鎖への脱糖。
- **`frontend/028_desugar_bindings.scm`**: 束縛構文（`let*`, `named-let`, `do` 反復構文）の `letrec` / 相互再帰への脱糖。
- **`frontend/029_desugar_dynamic.scm`**: 動的スコープ・多値・例外構文（`let-values`, `let*-values`, `parameterize`, `guard`）のプリミティブ脱糖。

#### Pass 030: 統合構文脱糖コア (`frontend/030_desugar.scm`)
- **責務**:
  - `desugar-all`: 構文別ナノパスを束ね、高水準構文から Core 構文（`if`, `let`, `letrec`, `lambda`, 基本プリミティブ）への完全展開を統制。
  - `%raw-call/cc`: ファーストクラス継続プリミティブの透過的パイプライン伝搬。

#### Pass 035: レキシカルスコープ解決 & α変換 (`compiler/scope.scm`)
- **責務**: `scope-resolve-all`: レキシカル束縛の一意化（α変換）とシャドウイング解決。`L_core -> L_core`。

#### Pass 040: 静的スコープ・高速自由変数解析 (`frontend/040_analysis.scm`)
- **責務**: 式内の自由変数集合（`free-vars`）の正確な算出。ビットセットおよび順序付きリストによる高速集合演算（Issue #529）。
- **エスケープ解析**: 関数が外部へエスケープするか、直接呼び出し（Contification）可能かを判定。

#### Pass 048 / 050 / 060: フロントエンド有界不動点最適化 (`frontend/050_cp0.scm`, `frontend/060_lvn.scm` - Issues #521, #971)
- **フロントエンド不動点ループ (`run-frontend-fixpoint`)**:
  - `-O1`（`pass-048-inline` ↔ `pass-050-cp0`）および `-O2`（`pass-048-inline` → `pass-050-cp0` → `pass-060-lvn`）を最大 4 反復の有界不動点ループとして実行し、インライン展開が露出した定数畳み込み・CSE 機会とそれに伴う再インライン化を自動収束させる。
- **Pass 048 (`pass-048-inline` / `frontend-inline-pass`)**: 小規模手続きの汎用インライン展開および β-簡約（`cp0-beta-reduce` / αリネーム）を実行（`L_core -> L_core`）。
- **Pass 050 (`pass-050-cp0` / `cp0-optimize`)**:
  1. **定数畳み込み (Constant Folding)**: 四則演算、ビット演算、論理述語のボトムアップ事前計算。
  2. **自明分岐剪定 (Dead Branch Pruning)**: `(if #t ...)` / `(if #f ...)` の静的剪定。
  3. **自明 begin 平坦化**: ネストした `begin` 式の解除。
  4. **不要束縛削除 (Dead Let Elimination)**: 未使用な純粋束縛の削除。
- **Pass 060 (`pass-060-lvn` / `lvn-all`)**: 基本ブロック内における共通部分式除去（CSE）およびペア・クロージャアクセサ（`car`, `cdr`, `%closure-ref`）のメモ化・冗長ロード削除。

#### Pass 070: ANF 正規化 (`frontend/070_anf.scm`)
- **責務**: 式を 3 番地コード形式（A-Normal Form）へ平坦化（`L_core -> L_anf`）。
- **Scoped Temporary Variable Pool (`%t0`〜`%t8`)**: セルフホスティング時のシンボルアロケーションを抑制。

#### Pass 075: ステージ多相部分評価 & 残余 ANF 生成 (`compiler/eval_in_language.scm` - Issues #878, #887, #981)
- **入力 / 出力宣言**: `L-StagePoly -> L-Residual-ANF`（`-O1` 以降で `pass-070-anf` 直後に実行）。
- **パイプライン接続関係（厳格有向契約）**:
  1. **通常パイプライン（条件付き実行）**: 入力 AST にステージメタ構文（`stage-now`, `stage-later`, `stage-lift`, `stage-quasiquote`）が含まれる場合（`(contains-stage-meta-syntax? forms)`）のみ `stage-poly-lower-all` を実行し、非含有時は入力 `L_anf` をそのまま後続の `Pass 080`〜`110` へ素通しする。`nanopass-language-compatible?` は `L_anf -> L-StagePoly`、`L-Residual-ANF -> L_anf`、`L-Residual-ANF -> L_lir_managed` の有向遷移のみを受理し、逆方向遷移（`L-Residual-ANF -> L-StagePoly`, `L-StagePoly -> L_anf`）は静的に拒否する。実行直後は `verify-residual-anf-conformance` でメタ構文残存ゼロを検証する。
  2. **二村射影・残余プログラム直接 Lowering 経路 (`lir/130_lir.scm:539`)**: 混合器（`mix`）が生成した残余 AST（`L-Residual-ANF`: `let-anf`, `let-call`, `atom-value`）を直接 `Pass 130 (generate-lir)` で LIR へ変換するブリッジに接続している。

#### Pass 080: 全プログラム 0-CFA 脱仮想化・HOF 単相化 & 抽象解釈型アノテータ (`frontend/080_annotator.scm` - Issues #517, #972)
- **責務**:
  - **0-CFA 制御フロー解析 & 高階関数単相化 (`cfa-analyze-program`, `cfa-monomorphize-all`)**: ワークリスト固定点反復によるクロージャ束集合解析、`apply` / コンチニュエーション呼び出しターゲットのシングルトン解決（脱仮想化）、および高階関数（`map`, `fold` 等）の特化クローン生成。
  - **抽象解釈型アノテータ (`annotate-all`)**: 式ごとの型・値域制約（Fixnum, Boolean, Pair, Non-Null）を推論し、型アノテーションタグを付与。

#### Pass 090: RType 推論 & アンボクシング (`frontend/090_rtyper.scm` - Issue #518)
- **責務**: RPython 型推論エンジンに準拠し、純粋な数値演算ループにおいて Tagged Pointer のタグ付け/外しを省略（Raw Integer 演算の選定）。

#### Pass 100: Contification & クロージャ除去 (`frontend/100_contify.scm` - Issue #522)
- **責務**: エスケープしない既知のローカル関数呼び出しを、ヒープクロージャアロケーションを伴わない直接ジャンプ（継続化）へ最適化。

#### Pass 110: 明示的クロージャ変換 (`frontend/110_closure_convert.scm`)
- **責務**:
  - **Lambda Lifting**: ネストした無名 `lambda` をトップレベルの `%function` へ巻き上げ。
  - **Flat Closures**: 自由変数を環境タプルとしてキャプチャする `%make-closure` の生成。
  - **相互再帰の正規化**: `letrec` を初期化と `%closure-set!` バックパッチシーケンスへ平坦化。

#### Pass 120: TBAA & エスケープ解析 (`frontend/120_alias_escape.scm` - Issue #525)
- **責務**: 型ベースのエイリアス解析（TBAA）とローカルオブジェクトのエスケープ解析。短命オブジェクトのスタック配置最適化の判定。

---

### 第 2 層: LIR / Middle-End 層 (`ulisp/lir/`)

#### Canonical LIR Verifier (`lir/lir_verifier.scm` - Issue #589)
- **責務**: Canonical LIR AST の正典構文、全オペコード、レジスタ・メモリオペランド境界、CFG 閉包、SSA ブロック引数アリティ、および Safepoint アライメント不変条件の機械的検証。

#### Pass 123〜127: 機能責務別 LIR 低レベル化 (Issue #583)
- **`lir/123_lir_closures.scm`**: クロージャ生成（`%make-closure`, `%alloc-stack`）および自由変数タプルの低レベル化。
- **`lir/124_lir_call_abi.scm`**: 関数呼び出し ABI（引数設定、末尾呼び出し `%direct-jump`、通常呼び出し `%direct-call` / `%call-closure`）の低レベル化。
- **`lir/125_lir_continuation.scm`**: ファーストクラス継続および dynamic-wind スタック退避・復元命令の低レベル化。
- **`lir/126_lir_control.scm`**: 条件分岐（`%jump-if-false`）、シーケンス、局所変数フレーム操作の低レベル化。
- **`lir/127_lir_runtime.scm`**: 多値返却バッファ操作（`%values`, `%call-with-values`）および例外ハンドラスタック（`%push-handler`, `%pop-handler`）の低レベル化。

#### Pass 128: LIR 分岐融合・条件比較低レベル化 ＆ Hot/Cold 基本ブロック分離 (`lir/128_lir_branch_fusion.scm` - Issues #571, #970)
- **責務**:
  - `if` 条件式における比較述語（`=`, `<`, `>`, `<=`, `>=`, `eq?`, `eqv?`, `zero?`, `null?`, `pair?`, `boolean?`, `symbol?`, `string?`, `vector?`, `bytevector?`, `port?`, `procedure?`, `promise?` 等）を直接 LIR 条件分岐命令 (`%jump-cond cc label`) へ直接融合。
  - 中間ブール値（`#t`/`#f`）のヒープ・レジスタアロケーション（`%set-boolean`）および無駄な再判定ジャンプ（`%jump-if-false`）を完全に排除。
  - **Hot/Cold 基本ブロック分離 (`lir-split-hot-cold-blocks`)**: `%raise` / slow-path trap 等の Cold ブロックを関数末尾へ再配置し、フォールスルー性能と命令キャッシュ局所性を向上。

#### Pass 129: LIR プリミティブ命令選択 (`lir/129_lir_primitives.scm` - Issue #573)
- **責務**: 単項演算子・二項演算子・型検査述語（70種以上）の Canonical LIR 命令選択。

#### Pass 130: LIR プログラム生成コア (`lir/130_lir.scm` - Issues #835, #979)
- **責務**: `generate-lir`: `%program` AST（`L_lifted`）または残余プログラム（`L-Residual-ANF`）から `%lir-program`（`L_lir_managed`）を生成。

#### Pass 131 (Pipeline): Managed Runtime Dialect Lowering (`lir/131_lower_managed_dialect.scm` - Issues #835, #979)
- **責務**: `lower-managed-dialect`: `L_lir_managed` に含まれる高水準ランタイム擬似命令（`%alloc`, `%managed-alloc`, `%alloc-stack`, `%box-*`, `%unbox-*`, `%managed-safepoint-poll`, `%managed-write-barrier` 等）を展開し、純粋なマシン LIR（`L_lir_core`）へ変換する。`nanopass-language-compatible?` により本パスを経由しない `L_lir_managed -> L_lir_core` 遷移は静的に拒否される。

#### Pass 131 (Safepoint Helper): GC Safepoint & スタックマップ生成 (`lir/131_lir_safepoint.scm` - Issue #519)
- **責務**: 関数呼び出し地点における GC Safepoint の自動追跡および正確なスタックマップ（Exact GC Stackmap Bitmap）の生成。

#### Pass 132 (`132a`〜`132c`): Braun MIR SSA・C99 mem2reg・MIR 最適化群 ＆ Machine LIR 2 層分離 (`lir/132a_braun_ssa_core.scm`, `132b_c99_mem2reg.scm`, `132c_mir_ssa_opts.scm`, `132_lir_braun_ssa.scm`, `lir/lir_parallel_move.scm` - Issues #523, #827, #966, #969, #973, #976, #983, #1019)
- **責務**:
  - Issue #1019 により、Pass 132 は結合順 `132a -> 132b -> 132c -> 132` の 4 モジュール構成へ分離されている（SSA 構築・支配木・CFG 検証 `132a_braun_ssa_core.scm`、C99 `mem2reg` ＆ `returns-twice` 安全判定 `132b_c99_mem2reg.scm`、MIR SSA ループ解析・LICM/SCCP/GVN/ADCE/Loop Unswitching・BCE 最適化群 `132c_mir_ssa_opts.scm`、`L_mir_ssa <-> L_lir_mach` 境界変換ドライバ `132_lir_braun_ssa.scm`）。
  - **Pass 132 (`pass-132-mir-ssa` / `lir-to-mir-ssa`: `L_lir_core -> L_mir_ssa`)**: Braun et al. (2013) に基づくオンザフライ SSA 構築・仮想レジスタ ＆ 基本ブロック引数生成（検証: `verify-mir-ssa`）。
  - **`L_mir_ssa` 解析・最適化パス群 (`opt-level 2`, Issues #973, #976)**:
    - **`'loop-info` 解析プロパティ (`pm-compute-loop-info` / `braun-detect-natural-loops`)**: `cfg-dominators` を前提に自然ループ・最内優先ネスト深度を検出。
    - **`pass-132a-mir-sccp` (`mir-ssa-sccp-optimize`)**: Sparse Conditional Constant Propagation による定数畳み込みと到達不能枝刈り。
    - **`pass-132a2-mir-gvn` (`mir-ssa-gvn-optimize`)**: 支配木スコープ値番号付け（可換演算・メモリエポック追跡による冗長ロード除去）。
    - **`pass-132a4-mir-licm` (`mir-ssa-licm-optimize`)**: 自然ループ Preheader 挿入および副作用・トラップ安全性を検証したループ不変コード移動。
    - **`pass-132a3-mir-adce` (`mir-ssa-adce-optimize`)**: 不要命令および未使用 SSA ブロック引数・分岐引数の積極的デッドコード除去。
  - **Pass 132b (`pass-132b-lower-mir-to-mach` / `lower-mir-ssa-to-mach-lir`: `L_mir_ssa -> L_lir_mach`)**: 仮想レジスタの線形走査レジスタ割り付けと `lir/lir_parallel_move.scm`（Parallel Move Resolver / 記号検証付きシャッフル計画）を用いた物理レジスタ機械 LIR への Lowering（検証: `verify-mach-lir`）。`L_lir_mach` は `L_lir_core` の厳密部分言語として後続 `L_lir_core` パスに接続する。
  - **C99 モジュラー 3 分割パス (`frontend_c/c99_lower_mir.scm`, `c99_lower_abi.scm`, `c99_lower_inline_asm.scm` - Issues #967, #983)**: `pass-c99-lower-mir`（`L_lir_core -> L_mir_ssa`）→ `pass-c99-lower-abi`（`L_mir_ssa -> L_lir_core`）→ `pass-c99-lower-inline-asm`（`L_lir_core -> L_lir_core`）の連続パスチェーン、アグリゲート／エスケープ変数の上位フレーム事前配置、および C99 スカラ昇格 `pass-132-c99-mem2reg`（部分エスケープ床・`%r12` 含む 6 本の Callee-Saved プール対応）。

#### Pass 133 (`133a`〜`133m`) ＆ 統一 `L_lir_core` 不動点最適化ループ (`lir/133_lir_peephole.scm`, `133a`〜`133d`, `compiler/pass_manager.scm` - Issues #577, #973, #979, #981, #983, #1000, #1020)
- **責務**:
  - Issue #1000 により、Pass 133 は並列ビルド可能な 5 ファイル構成（ファサード `133_lir_peephole.scm`、窓最適化・CFG-DSE `133a_lir_window_dse.scm`、生存解析・スタックフォワーディング `133b_lir_liveness_forward.scm`、Linear Scan レジスタ割当・コアレシング `133c_lir_regalloc.scm`、C99 専用最適化 `133d_lir_c99_opt.scm`）へモジュール分割されている。
  - `lir-peephole-optimize`（`pass-133-lir-peephole`: `L_lir_core -> L_lir_core`, `verifier-phase = 'core-lir'`）：単一責務化された `'lir-subpass` 群（`pass-133a-lir-const-fold` 定数畳み込み、`pass-133b-lir-window-peephole` 窓覗き穴最適化、`pass-133c-lir-ext-fold` 冗長符号/ゼロ拡張除去、`pass-133d-lir-stack-forward` ブロック内 Load-Store Forwarding、`pass-133e-lir-dse` 部分エスケープ追跡付き CFG 死ストア除去、`pass-133f-lir-linear-scan` Linear Scan（x86-64 C99 モード `%r12` 含む 12bit マスク）＋スロット圧縮、`pass-133g-lir-reg-coalesce` レジスタコアレシング）を `pipeline-disabled-passes` 連携付きで実行し、`verify-core-lir` による managed 命令残存ゼロを保証。
  - **C99 `-O2` 宣言的登録パス群 (`'c99-opt`, Issue #1020)**: `pass-133h-c99-local-addr-fold`（ローカルアドレス畳み込み）、`pass-133i-c99-static-inline`（TU 内 `static` インライン展開）、`pass-133j-c99-diamond-slot-joins`（ダイヤモンド合流スロット除去）、`pass-133k-c99-ebb-heap-cse`（EBB ヒープロード CSE）、`pass-133l-c99-stack-slot-coloring`（大域スタックスロット彩色）、`pass-133m-c99-stack-slot-forward`（彩色後スロット前方置換）がすべて Pass Manager に登録されており、`run-c99-o2-fixpoint-pipeline` から `run-registered-pass` 経由で実行される（`--time-passes`・`--dump-after`・`--disable-pass`・`--verify-each-pass-vm` および `:requires`/`:preserves`/`:invalidates` 解析キャッシュ制御に対応）。
  - **統一 `L_lir_core` 不動点ループ (`run-lir-core-fixpoint-pipeline`)**: `-O2` 以上において、Scheme 経路では `pass-128-lir-branch-fusion` ↔ `pass-133-lir-peephole`、C99 経路では `pass-132-c99-mem2reg` → `pass-128-lir-branch-fusion` → `pass-133-lir-peephole` を最大 4 反復の有界不動点（Dirty-Mask 差分収束）として共通実行する。

---

### 第 3 層: Backend コード生成層 (`ulisp/backend/`)

#### Pass 140 / 140a〜e, 143 / 143a〜c, 144 / 144a: x86-64 ネイティブ AOT コード生成・ELF 直接生成 (`backend/140_backend_x86_64.scm` 他 - Issues #968, #999, #1018)
- **責務**: 5 モジュール分割（`140a_x86_isel.scm` 命令選択、`140c_x86_layout.scm` レイアウト/スタックフレーム、`140d_x86_emit.scm` GNU アセンブラテキスト生成、`140e_x86_runtime_stubs.scm` ランタイム共有スタブ、`140_backend_x86_64.scm` 統合ドライバ）による x86-64 ネイティブコードおよび `%capture-cc` / `ulisp_continuation_invoke` 生成。さらに 4 モジュール分割の Pass 143（`143a_x86_peephole_rules.scm` 24 picopass 規則・解析補助、`143b_x86_peephole_cf.scm` 分岐・Direct-Threaded Switch/UDiv 強還元、`143c_x86_peephole_reg_mem.scm` XMM・LEA・`[rsp]` 前方置換・Callee-saved 圧縮、`143_backend_x86_peephole.scm` `fuse-window-rules` 融合本体・ドライバ）による機械語覗き穴最適化、および `144a_x86_assembler.scm` / `144_backend_x86_elf.scm` / `elf64_builder.scm` によるインメモリ ELF64 オブジェクト／実行バイナリ直接生成を行う。

#### Pass 141: x86 世代別コピー GC ルーチン (`backend/141_backend_x86_gc.scm` - Issue #569)
- **責務**: x86-64 インラインGCコレクタ (`emit-gc-collector`)、スタック走査、成熟世代昇格、および OOM パニックルーチンのアセンブリ生成。

#### Pass 142: x86 フリースタンディングベアメタルランタイム (`backend/142_backend_x86_freestanding.scm` - Issue #569)
- **責務**: libc 完全非依存ベアメタル環境向けフリースタンディングランタイムルーチン (`emit-freestanding-runtime`) 生成。

#### Pass 150: AArch64 (ARM64) ネイティブコード生成 (`backend/150_backend_aarch64.scm`)
- **責務**: AArch64 GNU アセンブラテキスト生成。レジスタ規約（`x0`〜`x30`）および呼出規約の低レベル化。

#### Pass 160: Portable ANSI C99 コード生成 (`backend/160_backend_c.scm`)
- **責務**: ANSI C99 ソースコード生成。クロスプラットフォーム（Linux, macOS, Windows, WebAssembly）向け実行バイナリ生成基盤。

---

## 3. 3層構造における Nanopass 言語・パス設計指針 (Frontend / LIR / Backend)

Frontend, LIR (Middle-End), Backend の3層物理分離に伴い、各層の抽象度（式木 vs CFG/線形命令 vs ターゲット機械語）に特化した `define-language` および `define-pass` を定義・運用する。

### 3.1 層別中間言語（Languages）の推移と `L_lir_core` / `L_mir_ssa` 合流構造

Scheme フロントエンドと C99 フロントエンドはそれぞれの高水準・型付き AST を経た後、**共通の仮想レジスタ SSA IR（`L_mir_ssa`）および物理レジスタ機械 LIR（`L_lir_mach` ⊂ `L_lir_core`）を経て共通 `L_lir_core` 不動点ループで合流**し、バックエンド（x86-64 / AArch64 / C99）へ接続される（Issues #835, #915, #966, #967, #979, #980, #981 準拠）。

```mermaid
flowchart LR
    subgraph SchemeFE ["Scheme Frontend 層"]
        L_cst --> L_src --> L_core --> L_anf
        L_anf -.->|"Pass 075 (メタ構文時)"| L_StagePoly["L-StagePoly"]
        L_StagePoly --> L_Residual["L-Residual-ANF"]
        L_Residual -.->|"Pass 080-110 継続"| L_anf
        L_anf --> L_lifted
    end

    subgraph C99FE ["C99 Frontend 層"]
        L_c_ast --> L_c_typed
    end

    subgraph LIRLayer ["Middle-End / LIR 層 (全 17 言語対応)"]
        L_lifted -->|"Pass 130"| L_lir_managed
        L_Residual -.->|"Pass 130 直接ブリッジ"| L_lir_managed
        L_lir_managed -->|"Pass 131<br/>(Managed Lowering)"| S_CORE["L_lir_core"]
        S_CORE -->|"Pass 132"| L_mir_ssa["L_mir_ssa (MIR SSA)"]
        L_mir_ssa -->|"Pass 132b (RegAlloc + PMov)"| L_lir_mach["L_lir_mach (⊂ L_lir_core)"]
        L_c_typed -->|"c99-lower-mir"| L_mir_ssa_c["L_mir_ssa"]
        L_mir_ssa_c -->|"c99-lower-abi"| C_CORE["L_lir_core"]
        L_lir_mach -->|"合流"| L_lir_core_opt["L_lir_core"]
        C_CORE -->|"c99-lower-inline-asm / 合流"| L_lir_core_opt
        L_lir_core_opt <-->|"run-lir-core-fixpoint-pipeline<br/>(132-mem2reg / 128 / 133)"| L_lir_core_opt
    end

    subgraph BackendLayer ["Backend コード生成層"]
        L_lir_core_opt --> L_asm_x86["L_asm_x86 (Pass 140a-e/143/144)"]
        L_lir_core_opt --> L_asm_aarch64["L_asm_aarch64 (Pass 150)"]
        L_lir_core_opt --> L_c_out["Portable C99 (Pass 160)"]
    end
```

- **Scheme Frontend 層 (式木・高水準 AST)**:
  - `L_cst` (R7RS ライブラリ・DSL 構文) $\to$ `L_src` (マクロ展開済み Scheme 構文) $\to$ `L_core` (コア構文脱糖済み AST) $\to$ `L_anf` (3 番地 ANF 正規形) $\to$ `L_lifted` (クロージャ変換・ラムダリフティング済み)
  - 部分評価経路 (`Pass 075`): `L_anf` $\to$ `L-StagePoly` (ステージメタ構文付き AST) $\to$ `L-Residual-ANF` (メタ構文完全除去・ANF 化された残余プログラム) $\to$ `L_anf` / `L_lir_managed` の有向遷移のみ許可
- **C99 Frontend 層 (型付き C AST ＆ モジュラー Lowering)**:
  - `L_c_ast` (C99 構文解析 AST) $\to$ `L_c_typed` (型検査・暗黙型変換・ABI 属性解決済み C AST)
  - モジュラー Lowering (#967): `pass-c99-lower-mir` (`L_lir_core` $\to$ `L_mir_ssa`) $\to$ `pass-c99-lower-abi` (`L_mir_ssa` $\to$ `L_lir_core`) $\to$ `pass-c99-lower-inline-asm` (`L_lir_core` $\to$ `L_lir_core`)
- **Middle-End / LIR 層 (`L_mir_ssa` / `L_lir_mach` / `L_lir_core` 合流)**:
  - Scheme 経路: `L_lifted` (または `L-Residual-ANF`) $\xrightarrow{\text{Pass 130}}$ `L_lir_managed` $\xrightarrow{\text{Pass 131}}$ `L_lir_core` $\xrightarrow{\text{Pass 132}}$ `L_mir_ssa`（仮想レジスタ SSA）$\xrightarrow{\text{Pass 132b}}$ `L_lir_mach`（物理レジスタ機械 LIR、`L_lir_core` 互換サブセット）
  - 統一 Core LIR 最適化 (#981): **`L_lir_core`** $\xrightarrow{\text{run-lir-core-fixpoint-pipeline}}$ **`L_lir_core`**（検証には `verify-core-lir` / `validate-core-lir` を強制し、`L_lir_managed` 命令残存ゼロを保証）
  - *注（レガシー互換スキーマ階層）*: `L_lir_raw` $\to$ `L_lir_canonical` は旧系統スキーマ定義（`lir/lir_lang.scm`）として `lir_verifier.scm` の汎用 Tier-1 構文検査（`L_lir_canonical?`）および内部 `define-pass` ルール用に残置されている（Pass Manager のパイプライン遷移互換判定からは除外）。
- **Backend 層 (低水準・ターゲット命令表現)**:
  - `L_asm_x86` / `L_asm_aarch64` / Portable ANSI C99 (`backend/160_backend_c.scm`)

### 3.2 3層分離ロードマップ (Issues 593〜601)
1. **[Issue 593](../../docs/issues/closed/593-define-lir-canonical-language-and-verifier-integration.md)**: LIR層 `define-language L_lir_canonical` の導入と `lir_verifier.scm` の宣言的統合 (完了: `lir/lir_lang.scm`)
2. **[Issue 594](../../docs/issues/closed/594-define-frontend-anf-and-lifted-languages.md)**: Frontend層 `define-language L_anf` / `L_lifted` の導入と不変条件自動検証 (完了)
3. **[Issue 595](../../docs/issues/closed/595-define-pass-lir-optimizations-and-peephole.md)**: LIR層 `define-pass` による分岐融合・DCE・ピープホール最適化の宣言化 (完了)
4. **[Issue 596](../../docs/issues/closed/596-backend-instruction-selection-and-emission-separation.md)**: Backend層 `define-language L_asm` 導入による命令選択とコード生成の2段階分離 (完了)
5. **[Issue 597](../../docs/issues/closed/597-unify-ir-verifier-framework-and-optimize-lir-performance.md)**: IR Verifier 基盤の共通化・階層分離と LIR 検証パフォーマンス最適化 (完了)
6. **[Issue 598](../../docs/issues/closed/598-implement-unified-compiler-pass-manager.md)**: 統一 Pass Manager の導入によるパイプライン制御・最適化レベルスケジューリング (完了: `compiler/pass_manager.scm`)
7. **[Issue 599](../../docs/issues/closed/599-implement-generic-dataflow-analysis-framework.md)**: 汎用データフロー解析フレームワーク（半順序束・伝達関数・固定点反復） (完了)
8. **[Issue 600](../../docs/issues/closed/600-implement-unified-lexical-scope-and-alpha-conversion-engine.md)**: 統合シンボル・スコープ解決基盤および α 変換エンジンの導入 (完了)
9. **ドキュメント体系再構築 ([ulisp/docs/README.md](README.md))**: ULisp ドキュメント体系の再構築と役割プレフィックス命名規約の適用 (完了)
10. **[Issue 617](../../docs/issues/closed/617-establish-self-contained-bootstrap-chain-free-from-external-toolchains.md)**: 外部ツール完全非依存な自給自足 3-Stage セルフホスティングブートストラップの確立 (完了)

---

## 4. 外部ツール完全非依存 3-Stage セルフホスティングブートストラップ連鎖 (Issue #617)

ULisp は、外部ビルドツール（ホストの GNU `ld`, `as`, `gcc`, `clang`, `python`, `gosh`）に依存せず、ULisp 自体が備えるコード生成エンジンおよび内蔵ツールチェイン（`--ld`, `--target-elf`）のみで自給自足の 3-Stage ブートストラップ不動点を確立する。

```mermaid
flowchart TD
    subgraph PureChain ["完全自給自足ブートストラップ連鎖 (ULisp 内蔵ツール)"]
        Seed["bin/ulisp-boot\n(検証済みネイティブシード)"]
        S1["build/scheme-stage1"]
        S2["build/scheme-stage2"]
        S3["build/scheme-stage3"]
        
        Seed -->|Stage 1: compile + builtin --ld| S1
        S1 -->|Stage 2: compile + stage1 --ld| S2
        S2 -->|Stage 3: compile + stage2 --ld| S3
        
        S2 -.->|cmp -s stage2_compiler.s stage3_compiler.s| FP_Asm{"アセンブリ不動点検証\n(100% bit-for-bit 一致)"}
        S3 -.-> FP_Asm
        
        S2 -.->|cmp -s scheme-stage2 scheme-stage3| FP_Bin{"バイナリ不動点検証\n(100% bit-for-bit 一致)"}
        S3 -.-> FP_Bin
        
        FP_Bin -->|PASS| Smoke["Smoke Test (--target-elf -> 42)"]
        Smoke -->|PASS| Promote["bin/ulisp-boot 昇格"]
    end
```

### 4.1 動作モード
1. **内蔵ツールチェインモード (`--pure` / `--pure-tools`)**:
   - ホストの `ld` や `python` を完全遮断。
   - 各 Stage のリンクは直前世代の ULisp バイナリ内蔵静的リンカ（`--ld`）を用いて `ulisp_stdlib.o` と結合。
   - 不動点検証は `cmp -s` および純粋 POSIX `sed`/`diff` フォールバックで実行。
2. **Direct-to-ELF モード (`--pure-elf`)**:
   - 中間アセンブリファイル `.s` やリロケータブルオブジェクト `.o` を介さず、Scheme S 式から直接 ELF64 静的実行可能バイナリをインメモリ生成。
3. **完全遮断・隔離検証 (`make test_pure_bootstrap`)**:
   - `ulisp/tests/test_pure_bootstrap.sh` により、`gcc`, `clang`, `ld`, `python`, `python3`, `gosh` を終了コード 99 の強制失敗スタブで完全にシャドウイングした環境下でブートストラップが完遂することを自動検証。

---

## 5. 階層型 Pass Fusion ＆ DAG 最適化アーキテクチャ (DSN-33-01 / Issue #753 〜 #770)

`DSN-33-01` 仕様に基づき、ULisp は直列 Nanopass 型アーキテクチャにおける「走査回数増大に伴う $O(P \times N)$ の中間表現複製コスト（Nanopass の粒度ジレンマ）」を解消するため、4 階層パス体系（Nanopass / Picopass / Femtopass / Attopass）および Pass Fusion エンジンを導入した。

```mermaid
graph TD
    subgraph PassFusionArch ["4階層 Pass Fusion アーキテクチャ"]
        N["Nanopass<br/>(言語間 lowering / 走査境界)"]
        P["Picopass<br/>(単一ノード書き換え / Head-Tag O(1) ディスパッチ)"]
        F["Femtopass<br/>(属性合成 / キャッシュ維持)"]
        A["Attopass<br/>(述語アサーション / Verifier フック)"]
        
        N -->|fuse-rules / fuse-window-rules| P
        N -->|synthesize| F
        N -->|assert| A
    end
```

### 5.1 統合された主要最適化・診断機構
1. **Frontend 脱糖パス融合 (`pass-030-desugar`)**:
   - 旧 `026_desugar_constructors`, `027_desugar_conditionals`, `028_desugar_bindings`, `029_desugar_dynamic` を単一の再帰走査パスへ統合。
   - 先頭タグ（Head Symbol）による $O(1)$ ディスパッチと局所再適用（Re-dispatch）により、中間 AST の複製を極小化。
2. **HIR/MIR Hash-Consing Term DAG カタモルフィズム (`pass-050-cp0`)**:
   - 同一構文構造を持つ部分木を Hash-Consing により DAG 化し、訪問済みノードの変換結果を $O(1)$ メモ化再利用。
3. **LIR 命令データ依存 DAG ピープホール (`pass-133-lir-peephole`)**:
   - 基本ブロック内の RAW/WAW データ依存エッジを解析し、非隣接 Store-Reload や不要 move を 1 走査で除去。
4. **用途別パイプライン編成 (`define-pipeline`)**:
   - `aot-native-pipeline`（AOT 最適化）、`repl-fast-pipeline`（低遅延対話評価）、`static-check-pipeline`（検証専用）を宣言的に編成。
5. **来歴追跡トレーサ ＆ Rule-level Auto-Bisect (`pass_manager.scm`)**:
   - 融合ルール単位の発火回数集計（Provenance Tracking）、AST Diff 連携、および Delta Debugging による不具合ルールの自動二分探索。

### 5.2 実測プロファイルレポート (`--time-passes`)

Issue #770（タスク T6.3）において実測された代表的コンパイルプロファイル：

```text
========================================================================================
ULisp Nanopass Execution Profile (--time-passes)
========================================================================================
Pass ID                  Pass Name                         Time (ms)  Share (%)   Heap (KB)
----------------------------------------------------------------------------------------
pass-010-library         Desugar Libraries and Imports        0.01 ms       0.1%       2 KB
pass-015-dsl-expander    DSL Expander                         0.00 ms       0.0%       1 KB
pass-020-macro-expander  Hygienic Macro Expander              0.02 ms       0.2%      10 KB
pass-025-top-level       Rewrite Top-Level                    0.00 ms       0.0%       2 KB
pass-030-desugar         Core Desugar All                     3.16 ms      46.1%      34 KB
pass-035-scope-resolve   Lexical Scope Resolution and Alpha   0.06 ms       0.9%      20 KB
pass                     Static Arity & Scope Analysis        0.09 ms       1.3%     102 KB
pass                     Synapse Safepoint Injection          0.04 ms       0.5%       7 KB
pass-050-cp0             CP0 Source Optimization              0.41 ms       5.9%     257 KB
pass-060-lvn             Local Value Numbering                0.14 ms       1.9%     121 KB
pass-070-anf             A-Normal Form Conversion             0.01 ms       0.2%      10 KB
pass-080-annotator       Abstract Interpretation Annotator    0.01 ms       0.1%       5 KB
pass-090-rtyper          Representation Typer & Unboxing      0.07 ms       1.0%      50 KB
pass-100-contify         Contification                        0.07 ms       1.0%      62 KB
pass-110-closure-convert Closure Conversion                   0.16 ms       2.3%     227 KB
pass-120-alias-escape    TBAA and Escape Analysis             0.04 ms       0.5%      16 KB
pass-130-lir             LIR Lowering and Generation          0.35 ms       5.1%     174 KB
pass-128-lir-branch-fusion LIR Branch Fusion                  0.21 ms       3.0%      19 KB
pass-133-lir-peephole    LIR Peephole Optimization            0.81 ms      11.8%     397 KB
pass-140-backend-x86-64  Backend Code Generation (x86-64)     1.17 ms      17.0%     242 KB
----------------------------------------------------------------------------------------
Total Compilation Time : 6.84 ms
Total Heap Allocation  : 1749 KB
========================================================================================
```

- **脱糖走査回数**: 4 パスから 1 パスへ削減（75% 削減）
- **脱糖時ヒープ消費**: 34 KB（旧構造対比 約 70% 削減）
- **5モジュール並列ブートストラップ**: 15〜25 秒で完走し、Stage 2 と Stage 3 の生成コードが bit-for-bit で完全一致（Fixed-Point）。



