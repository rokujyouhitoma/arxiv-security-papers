# Issue #978: 高水準リスト・ストリーム融合（Loop Fusion / Deforestation）パスの導入

- **ID**: 978
- **Status**: Closed (2026-12-06)
- **Type**: Feature / Optimization
- **Priority**: Medium
- **Target Branch**: `feat/978-list-and-stream-loop-fusion`
- **Created**: 2026-04-06
- **Updated**: 2026-12-06

---

## 1. 概要 / Summary

現在 ULisp コンパイラは、[`050_cp0.scm`](../../../ulisp/frontend/050_cp0.scm)（`cp0-optimize` / `frontend-inline-pass`）および [`065_escape.scm`](../../../ulisp/frontend/065_escape.scm)〜[`132_lir_braun_ssa.scm`](../../../ulisp/lir/132_lir_braun_ssa.scm) における SROA・エスケープ解析（Issue #974）を通じて定数畳み込みや局所アロケーション除去を行っている。しかし、R7RS / SRFI-1 の高階リスト演算（[`list.scm`](../../../ulisp/lib/list.scm) の `map`, `filter`, `fold`, `fold-right`, `unfold`, `for-each`）や SRFI-41 ストリーム演算（[`stream.scm`](../../../ulisp/lib/stream.scm) の `stream-map`, `stream-filter`, `stream-fold`, `stream-unfold`）を連結する関数型パイプラインでは、各コンビネータ呼び出しごとに中間コンスセル群やストリームサンクがヒープに確保されて直後に破棄される。

現在の実測ベースライン（[`BASELINE.md`](../../../ulisp/benchmarks/BASELINE.md) §2・§5）では、**List Alloc & Traverse (100k)** の実行性能およびヒープ負荷は次の水準に留まっている。

| メトリクス（List Alloc & Traverse 100k） | x86-64 Native | ULisp C -O2 | Pure C -O2 | Chez Scheme | 対 Pure C 比率 |
|---|---:|---:|---:|---:|:---:|
| 実行時間 (ms) | `2.17 ± 0.61` (med: `1.97`) | `1.60 ± 0.20` | `1.14 ± 0.15` | `48.02 ± 1.40` | **1.90x** |
| 累積ヒープ割当量 | **2,400,000 bytes** | — | — | — | 100k 要素 × 24 B/cons |

本 Issue では、フロントエンドの `L_core` IR 上に **Loop Fusion / Deforestation（融合・森林伐採）パス**（`pass-049-loop-fusion`）を新設し、`(map f (map g xs))`、`(filter p (map f xs))`、`(fold k z (filter p (map f xs)))`、`(fold k z (iota n))`、`(stream-fold k z (stream-filter p (stream-map f s)))` 等の中間コレクション生成・消費チェーンを**中間アロケーション 0 回の単一末尾再帰ループ**へコンパイル時融合する。

---

## 2. トレーサビリティ / Traceability

| 種別 | 参照ドキュメント / Issue | 関連内容 |
|---|---|---|
| 親アーキテクチャ仕様 | [DSN-33 (ULisp 包括設計仕様書)](../../designs/DSN-33-ulisp_underlying_x86_native_aot_compiler_architecture_specification.md) | `L_core` IR、Tagged Pointer、24B コンスセルレイアウト、末尾再帰最適化 |
| パイプライン設計書 | [DSN-33-12 (Nanopass / Picopass DAG 設計)](../../designs/DSN-33-12-ulisp_pipeline_pass_nanopass_picopass_dag_architecture.md) | 4 階層パス体系、Pass Manager 契約（`:requires` / `:preserves` / `:invalidates`） |
| 実装仕様書 | [spec_pipeline.md](../../../ulisp/docs/spec_pipeline.md) | フロントエンド直列・有界不動点パス群（`pass-048-inline`〜`pass-060-lvn`） |
| ベンチマーク規約・実測 | [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) | `List Alloc & Traverse (100k)` 実測値（`2.17 ms` / `2,400,000 bytes`） |
| ベンチマーク参照集 | [ref_benchmarks.md](../../../ulisp/docs/ref_benchmarks.md) | 性能目標管理と回帰ゲート運用ルール |
| 先行関連 Issue (Closed) | [#971 (汎用インライナ & フロントエンド不動点)](971-implement-general-inliner-and-frontend-fixpoint-optimization.md) | `frontend-inline-pass`・`cp0-alpha-rename-expr`・`cp0-beta-reduce` 基盤 |
| 先行関連 Issue (Closed) | [#974 (エイリアス解析統合 & SROA)](974-refactor-alias-escape-and-implement-scalar-replacement-of-aggregates.md) | 融合後の局所環境・タプルに対するスカラ置換との協調 |
| 兄弟最適化 Issue (Closed) | [#977 (投機的ループ非スイッチ化 & BCE)](977-implement-speculative-loop-unswitching-and-bounds-tag-check-elimination.md) | `L_mir_ssa` 側ループ最適化との前後連携 |

---

## 3. 全 16 大スペシャリストエージェント統合レビュー / Governance Review

[`.agents/AGENTS.md`](../../../.agents/AGENTS.md) §1 に基づき、PM 主導のもと全 16 名の専門エージェントによる多角的レビューを実施し、設計制約を確定した。

| # | エージェント | 設計観点・指摘事項および採用方針 |
|---:|---|---|
| 1 | **Project Manager (PM)** | Issue #971 の汎用インライナと #974 の SROA の間を埋める最優先メモリ削減施策として位置付け。4 フェーズ分割と定量 DoD による段階的ゲート検証を承認。 |
| 2 | **Information Security Specialist** | R7RS の `set-car!` / `set-cdr!` や継続捕捉（`call/cc`）を含むラムダへの誤融合はメモリ安全性・意味論破壊に繋がるため、`cp0-has-unsafe-inline-op?` 拡張と保守的副作用解析を必須ゲート化。 |
| 3 | **Systems Architect** | パイプライン配置は [`pass_manager.scm`](../../../ulisp/compiler/pass_manager.scm) の `pass-048-inline` と `pass-050-cp0` の間（`pass-049-loop-fusion`）または `cp0` 不動点内部とし、融合後のラムダ即座適用を後続の `pass-050-cp0` がβ簡約できるよう設計。 |
| 4 | **Software Quality Assurance Specialist** | `test_srfi1.scm` による意味論同値検証に加え、融合あり/なしの **Differential Testing**（特に左畳み込み順序・エラー発生タイミング・無限ストリーム境界）と累積ヒープ割当カウント検査をテスト必須化。 |
| 5 | **Database / Data Infrastructure Specialist** | コンスセル（24 B）およびストリームサンクの中間生成数を評価し、融合変換の成果とトレーサビリティ紐付けを実施。 |
| 6 | **Network Specialist** | 本変更はコンパイラフロントエンド IR 変換のみでありネットワーク I/O を伴わないが、オフラインセルフホストビルド時の依存外部取得ゼロを維持。 |
| 7 | **IT Specialist (NLP & Info Retrieval)** | AST 上の合成パターン照合（`(map f (map g xs))` 等の S 式木パターン）を高速・線形時間で走査し、大規模ソースでのコンパイル時間劣化を抑制。 |
| 8 | **IT Strategist** | 「ヒープ割当削減 + 分岐予測安定化」により、単なる GC 負荷軽減だけでなくキャッシュ局所性向上による対 Pure C 比率改善を狙う戦略的価値を確認。 |
| 9 | **IT Service Manager** | `-O0` / `-O1` では保守的に無効化し `-O2` 以上でのみ標準有効化。異常系（例外・継続・可変バインディング）検出時は無変換フォールバックしてビルド安定性を担保。 |
| 10 | **Embedded Systems Specialist** | フリースタンディングバイナリ環境および小ヒープ組み込み環境において、一時コンス生成排除はヒープ枯渇回避（OOM 防止）に直結するためメモリ効率最重視で推進。 |
| 11 | **Systems Auditor** | 各融合変換が `%proof-seal` やソース位置メタデータ（`%source-loc`）を欠落させないこと、および `make lint_sexpr` への完全準拠を監査要件に設定。 |
| 12 | **UI/UX & Documentation Designer** | 本 Issue 設計書および関連仕様に融合規則対応表と Mermaid フロー図を整備し、可視性を確保。 |
| 13 | **Education Specialist** | 融合用語（Deforestation / Build-Fold / Stream Fusion）と R7RS 正格評価意味論（左から右・早期評価順の例外保持）の差異をコメントとドキュメントで明確化。 |
| 14 | **Software Development (SWD)** | 実装コードは ULisp セルフホスト制限（ローカル `set!` 禁止・2 引数算術）に厳密準拠し、ハイジェニックなαリネームは既存の `cp0-alpha-rename-expr` を再利用してロジック重複を排除。 |
| 15 | **Application Specialist (APS)** | リスト処理主体ワークロードへの透過的適用と、`let`-束縛を介した複数段パイプライン（`(let ((ys (map g xs))) (fold k z ys))`）の単一参照融合（Use-Count = 1 限定）を推奨。 |
| 16 | **IT Specialist (Programming Languages & Compilers / PLC)** | R7RS における `map` の引数評価順序は未規定だが、同一要素に対する `f` と `g` のインターリーブは各関数が純粋または局所効果のみの場合に限られる点を指摘。`fold` / `stream-fold` 引数順の差異や共有結合の安全性条件を形式化。 |

---

## 4. 脅威モデリングと安全性要件 / Threat Model & Safety Requirements

正格評価言語である R7RS Scheme において、高階ループ融合は副作用順序・例外発生点・部分評価・エイリアシングに関する意味論変更リスクを伴う。以下の 5 つの脅威に対する技術的防御策を設計に組み込む。

| Threat ID | 脅威 / リスク内容 | 影響 | 対策・不変条件 (Invariant / Mitigation) |
|---|---|---|---|
| **THREAT-978-1** | **評価順序・副作用インターリーブによる意味論破壊**: `(map f (map g xs))` を `f(g(x))` へ融合すると、`g` 全要素適用後の `f` 適用から要素毎の交互実行へ評価順が変化する。`f` や `g` が I/O・`set!`・ミュータブル状態を持つ場合に観測結果が変わる。 | 誤った計算結果・副作用順序逆転 | `fusion-pure-unary?` / `fusion-pure-binary?` / `fusion-has-side-effect?` 判定により、`cp0-has-unsafe-inline-op?` およびミューテータ・I/O 演算（`set!`, `set-car!`, `vector-set!`, `display`, `write`, `error`, `raise`, `call/cc` 等）を含むラムダや未知関数への融合を拒否する。 |
| **THREAT-978-2** | **共有変数・複数回参照の二重評価／脱森林破壊**: `(let ((ys (map g xs))) (list (length ys) (fold + 0 ys)))` のように中間リスト `ys` が 2 箇所以上で参照されるかクロージャへ捕捉される場合、融合すると `xs` や `g` が二重評価される。 | 副作用二重実行・計算量悪化 | 出現回数解析（`cp0-count-var-occurrences == 1`）、非 `set!` 検査、非クロージャ捕捉検査（`fusion-var-in-closure?`）、および `cp0-alpha-rename-expr` によるキャプチャ回避の上、結合子数減少時のみ `let` 越し融合を許可する。 |
| **THREAT-978-3** | **不正リスト・非同長多引数リストでの例外発火タイミング変化**: 循環リスト・ドットリストや長さが異なる 2 引数 `(map + xs ys)` で異常系エラーを投げるべきケースを消去してしまうリスク。 | 契約違反のサイレント通過 | 融合対象を **単一入力リスト版**（1 引数入力の `map` / `filter` / `fold` / `for-each` および `iota` / `stream-*`）にアリティ検査（`fusion-call-match?`）で厳密限定し、多引数版は無変換フォールバックする。 |
| **THREAT-978-4** | **ローカル／トップレベルシャドウイングによる誤認識**: ユーザコード内で `(let ((map my-map)) ...)` や `(define map ...)` が存在する場合に組み込みリスト演算と誤認するリスク。 | 完全な誤コンパイル・不正コード生成 | `fusion-collect-program-shadows` および `lambda`/`let`/`letrec` 走査により環境 `shadowed` を追跡し、非シャドウ状態の識別子に対してのみ書き換えを行う。 |
| **THREAT-978-5** | **SRFI-41 遅延ストリームのメモ化・発散意味論の破壊**: `(stream-car (stream-map err-fn ...))` は未使用要素を評価しない一方、`stream-fold` の引数順序は `(k acc elem)` であり SRFI-1 `fold` の `(k elem acc)` と逆である。 | 遅延プログラムの発散・引数順序誤り | `stream-*` 融合では中間 `stream-cons` サンクのみを除去し、`stream-null?` / `stream-car` / `stream-cdr` で駆動する単一 Pull 型ループへ変換するとともに、`stream-fold` では `(fusion-apply-binary k acc elem)` 順序を厳守する。 |

---

## 5. 影響範囲と関連ファイル / Scope and Affected Files

| カテゴリ | ファイルパス | 変更内容・役割 |
|---|---|---|
| フロントエンド最適化 | [`050_cp0.scm`](../../../ulisp/frontend/050_cp0.scm) | `loop-fusion-optimize`、純粋性・副作用ガード、2段/3段リスト・ストリーム融合規則、線形 `let` 融合を実装 |
| パイプライン統合 | [`pass_manager.scm`](../../../ulisp/compiler/pass_manager.scm) | `pass-049-loop-fusion` 登録、`frontend-fixpoint-pass-id?`・`run-frontend-fixpoint` (`-O2`)・`*aot-native-pipeline-passes*` へ配線 |
| モジュールエクスポート | [`module_header.scm`](../../../ulisp/compiler/module_header.scm) | `loop-fusion-optimize` をエクスポート |
| 標準ライブラリ参考仕様 | [`list.scm`](../../../ulisp/lib/list.scm), [`stream.scm`](../../../ulisp/lib/stream.scm) | `fold` `(k elem acc)` と `stream-fold` `(k acc elem)` 意味論・引数順序との整合確認（無変更） |
| 単体・回帰テスト | [`test_loop_fusion.scm`](../../../ulisp/tests/test_loop_fusion.scm) (新規), [`test_srfi1.scm`](../../../ulisp/tests/test_srfi1.scm), [`test_pass_manager.scm`](../../../ulisp/tests/test_pass_manager.scm) | 48 件の融合・意味論等価・THREAT ガード・Pass Manager 契約テストを追加・検証 |
| ビルド設定 | [`Makefile`](../../../ulisp/Makefile) | `test_loop_fusion` ターゲットを追加 |

---

## 6. 実装方針 / Implementation Plan

対象ブランチ `feat/978-list-and-stream-loop-fusion` 上で、以下のアーキテクチャに従い実装を完了した。

```mermaid
flowchart TD
    In["L_core AST (from pass-048-inline)"] --> Scope["Phase 1: Lexical Scope & Combinator Recognition"]
    Scope --> Guard{"Phase 1: Purity & Alias Check\n(Non-shadowed, Pure/Local, Linear Use=1)"}
    Guard -- Unsafe / Escaped --> Fallback["Preserve Original AST"]
    Guard -- Safe Pipeline --> Rules["Phase 2: Algebraic Fusion Rewriter"]
    Rules --> ListFusion["List Deforestation\n(map/filter/iota -> tail letrec loop)"]
    Rules --> StreamFusion["Stream Pull-Loop Fusion\n(stream-map/filter/fold -> state step)"]
    ListFusion --> TailLoop["Fused Tail-Recursive Loop\n(L_core letrec + explicit accumulator)"]
    StreamFusion --> TailLoop
    TailLoop --> CP0["Phase 3: Downstream pass-050-cp0 & pass-060-lvn\n(Beta-Reduction, Constant Folding, CSE)"]
    Fallback --> CP0
```

---

## 7. 完了条件 / Success Criteria (DoD)

- [x] **コア機能完遂**: `pass-049-loop-fusion` が [`pass_manager.scm`](../../../ulisp/compiler/pass_manager.scm) に統合され、`-O2` 以上で `(map f (map g xs))`、`(filter p (filter q xs))`、`(fold k z (map f xs))`、`(fold k z (filter p xs))`、`(fold k z (filter p (map f xs)))`、`(fold k z (iota n))`、`(for-each f (filter p (map g xs)))`、`(stream-fold k z (stream-filter p (stream-map f s)))` 等の主要チェーンが中間リスト/サンク生成ゼロの単一 `letrec` ループへ変換されること。
- [x] **安全性要件 100% 遵守 (`THREAT-978-1..5`)**: 副作用を含むコールバック、複数回参照される中間変数、クロージャ捕捉、多引数 `map`、ローカル/トップレベルシャドウ名に対して誤融合が発生しないことを自動テストで実証すること。
- [x] **中間割当排除の検証**: `-O1`（`pass-049` 無効）では `fold` / `reverse` による中間リスト構築が残存し、`-O2`（`pass-049` 有効）の `run-frontend-fixpoint` 実行で中間リスト構築（`map`/`filter`/`fold`/`reverse`）が 0 化されることを定量アサーションで確認すること。
- [x] **品質ゲート・回帰ゼロ保証**: `make -C ulisp test_loop_fusion`（48/48 PASS）、`make -C ulisp test_pass_manager`（194/194 PASS）、`make -C ulisp test_srfi1`（104/104 PASS）、`make -C ulisp -j4 test_fast`（exit code 0・`check_scheme_no_diff` 0 diff）、`make check_format`、`make static_analysis`（618 ファイルエラー 0 件）、`make -C ulisp test_lint_sexpr`（77 ファイルバランス PASS）、およびドキュメント絶対パス 0 件を確認すること。

---

## 8. 実装・検証サマリー

### 主な変更点
- [`050_cp0.scm`](../../../ulisp/frontend/050_cp0.scm): `loop-fusion-optimize`（純粋性・副作用検査 `fusion-has-side-effect?` / `fusion-pure-unary?` / `fusion-pure-binary?`、`fusion-collect-program-shadows`、キャプチャ回避アルファ変換付き線形 `let` 融合、2段・3段リスト融合、SRFI-41 ストリーム Pull ループ融合）を実装。
- [`module_header.scm`](../../../ulisp/compiler/module_header.scm): `loop-fusion-optimize` をエクスポート。
- [`pass_manager.scm`](../../../ulisp/compiler/pass_manager.scm): `pass-049-loop-fusion` を `*pass-id-names*`、`frontend-fixpoint-pass-id?`、`run-frontend-fixpoint`（`-O2`）、`*aot-native-pipeline-passes*`、および `init-default-pass-registry!`（`'frontend`, opt-level `2`, `L_core -> L_core`）に登録・配線。
- [`test_loop_fusion.scm`](../../../ulisp/tests/test_loop_fusion.scm) & [`Makefile`](../../../ulisp/Makefile): 5 グループ（48 テスト項目）の単体・意味論等価・脅威モデル負例テストと `test_loop_fusion` ターゲットを追加。

### 検証結果
- `make -C ulisp test_lint_sexpr test_loop_fusion test_pass_manager test_srfi1`:
  - `test_lint_sexpr`: PASS
  - `test_loop_fusion`: **48 / 48 PASS**
  - `test_pass_manager`: **194 / 194 PASS**
  - `test_srfi1`: **104 / 104 PASS**
- `make -C ulisp -j4 test_fast && make check_format && make static_analysis`: **exit code 0 PASS**（`test_lint_sexpr` 77 files balanced、`check_scheme_no_diff` 0 diff lines across 2 Scheme suites、`xenon`・`mypy --strict src` 618 source files エラー 0 件）
