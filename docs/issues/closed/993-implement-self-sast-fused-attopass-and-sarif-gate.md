---
ID: 993
種別: Feature
優先度: High
ステータス: Closed
完了日: 2026-12-01
---

# [FEAT/ENH] Self-SAST 品質ゲート：共通 IR 単一走査 Fused attopass 監査（CWE-119/843/400・セルフホスト制約違反 0 件）と S 式・SARIF 2.1.0 二重診断出力 (ID: 993)

## 1. 概要 / Summary

コンパイラ自身のソースコード（Scheme 層・C99 ランタイム層）および各種フロントエンド言語（C99・CTI-QL・Python 風 DSL 等）が合流する共通 IR（`L_mir_ssa` / `L_lir_core`）上で動作する、非破壊・単一走査型の **Self-SAST（自己静的アプリケーションセキュリティ検査）品質ゲート** を構築する。

### 事前調査で判明した現状とギャップ

1. **`define-attopass` の単一走査融合 (`define-attopass-suite`) 未実装**:
   - 現行の [verifier.scm](../../../ulisp/compiler/verifier.scm) には 5 個の個別 `define-attopass`（`atto-no-desugar-sugar`, `atto-anf-invariants`, `atto-closure-invariants`, `atto-safepoint-invariants`, `atto-ssa-invariants`）が存在し、`verifier-walk-attopass` でルールごとに個別に AST を再走査している。
   - [nanopass.scm](../../../ulisp/compiler/nanopass.scm)（`nanopass-expand-define-attopass`）・[015_dsl_expander.scm](../../../ulisp/frontend/015_dsl_expander.scm)・[frontend_lang.scm](../../../ulisp/frontend/frontend_lang.scm)・[nanopass_meta.scm](../../../ulisp/compiler/nanopass_meta.scm) は単体 `define-attopass` と `head-tags` メタデータのみに対応しており、複数の `attopass` ルールを **先頭シンボル（head-tag）別 256 バケット＋ワイルドカードバケットへ融合し 1 回の `O(N)` 木/IR 走査で検査する `define-attopass-suite`** が未実装である。
2. **S 式・OASIS SARIF 2.1.0 二重診断出力の欠落**:
   - [diagnostic.scm](../../../ulisp/compiler/diagnostic.scm) の `<diagnostic>` と `format-diagnostic` は人間向け ANSI/テキスト描画（`--color=auto|always|never`）とファイル単位カウンタ（`*diagnostic-error-count*` / `*diagnostic-warning-count*`）のみを備えており、`--diag-format=human|sexpr|sarif`、`--sarif-out <path>`、CWE ID/ルール ID の構造化保持、および診断コレクション `*diagnostic-collected-list*` が存在しない。
3. **共通 IR CWE-119/843/400 ルールの未接続**:
   - Issue [#997](997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md) で [lir_semantics.scm](../../../ulisp/lir/lir_semantics.scm)（`define-lir-op` SSOT 110 命令）とアリティ/メモリ効果/破壊レジスタ射出が確立し、[#988](988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md)・[#989](989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md)・[value_repr.scm](../../../ulisp/compiler/value_repr.scm)・`define-mem-check`（[#964](964-unify-vm-and-sanitizer-checks-via-define-mem-check.md)）が揃ったが、これらを用いて `L_mir_ssa` / `L_lir_core` 上で CWE-119（静的境界外・NULL 参照）、CWE-843（GPR/XMM 混同・`abi_info` 異常・%store WB/アリティ違反）、CWE-400（過度なフレーム・管理モード下での無停止ループ/過剰確保）を検出する SAST スイートが未整備である。
4. **セルフホスト許容サブセット検査の Python 依存**:
   - 現状のセルフホスト制約検査（可変長ドット引数 `define`/`lambda`、6 引数超 `case-lambda`、2 引数以外の `+`/`*`、3 引数以上の `-`、2 引数 `make-string`/`make-vector`、ローカル `set!`、`car`/`cdr` 第一級参照、さらに `#997` ブートストラップで顕在化したネイティブタグ `0x1` 衝突に起因する `pair?` より前の無防備な `procedure?`）は外部 Python の [lint_sexpr.py](../../../ulisp/scripts/lint_sexpr.py) に依存しており、ULisp 自身の内因的 `atto-selfhost-subset` + Stage-Poly CSP 境界検査が欠落している。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-12 (パイプライン・Nanopass/Attopass アーキテクチャ)](../../designs/DSN-33-12-ulisp_pipeline_pass_nanopass_picopass_dag_architecture.md)
  - [DSN-33-13 (Typed Machine LIR & マルチターゲット設計)](../../designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
  - [DSN-33-42 (LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [964-unify-vm-and-sanitizer-checks-via-define-mem-check.md](964-unify-vm-and-sanitizer-checks-via-define-mem-check.md)
  - [988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md](988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md)
  - [989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md](989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md)
  - [997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md](997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md)
  - [995-unify-modular-pure-bootstrap-and-elf-fixpoint-gate.md](../995-unify-modular-pure-bootstrap-and-elf-fixpoint-gate.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [sast.scm](../../../ulisp/compiler/sast.scm)（新規作成：`define-attopass-suite` 融合実行基盤、CWE-119/843/400 IR 検査群、`atto-selfhost-subset`、`atto-stage-poly-csp`、`COMPILER_BASE` へ追加）
- [x] [nanopass.scm](../../../ulisp/compiler/nanopass.scm) / [nanopass_meta.scm](../../../ulisp/compiler/nanopass_meta.scm) / [015_dsl_expander.scm](../../../ulisp/frontend/015_dsl_expander.scm) / [frontend_lang.scm](../../../ulisp/frontend/frontend_lang.scm)（`define-attopass-suite` DSL 定義・展開・先頭タグ別 256 バケット融合テーブル生成）
- [x] [diagnostic.scm](../../../ulisp/compiler/diagnostic.scm)（CWE/ルールメタデータカタログ `*sast-rule-catalog*`、`*diagnostic-format-mode*` (`human` | `sexpr` | `sarif`)、`*diagnostic-collected-list*`、`format-diagnostic-sexpr`、`write-sarif-file!`）
- [x] [verifier.scm](../../../ulisp/compiler/verifier.scm) / [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm)（`enable-self-sast!` / `disable-self-sast!`・パイプライン境界での単一走査 Self-SAST 接続）
- [x] [value_repr.scm](../../../ulisp/compiler/value_repr.scm) / [lir_semantics.scm](../../../ulisp/lir/lir_semantics.scm) / [lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm)（型タグ境界定数・`define-lir-op` アリティ/レジスタ種別・`define-mem-check` メタデータの SAST 側参照連携）
- [x] [driver.scm](../../../ulisp/compiler/driver.scm) / [c_driver.scm](../../../ulisp/driver/c_driver.scm)（`--self-sast`、`--diag-format=human|sexpr|sarif`、`--sarif-out <path>`、`!self-sast` ディレクティブ）
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm) / [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm)（5 モジュール分割・`bin/ulisp-cc` 向け `(!extern ...)` 宣言追加）
- [x] [lint_sexpr.py](../../../ulisp/scripts/lint_sexpr.py) / [Makefile](../../../ulisp/Makefile)（`define-attopass-suite` の特別フォーム認識、`COMPILER_BASE` への `sast.scm` 追加、`self_sast` / `test_self_sast` ターゲット追加）
- [x] [test_self_sast.scm](../../../ulisp/tests/test_self_sast.scm)（新規作成：CWE-119/843/400 負例検出、セルフホスト制約違反検出、S 式・SARIF 2.1.0 スキーマ検証、性能オーバーヘッド計測テスト）
- [x] 副次的修正（Self-SAST・ブートストラップ整合）：[eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm)（`pair?` より前の `procedure?` 検査是正）、[nan_boxing.scm](../../../ulisp/workbench/nan_boxing.scm)（3 引数 `+` の 2 引数化）、[helpers.scm](../../../ulisp/compiler/helpers.scm)（`*diagnostic-finalize-hook*`）、[025_top_level.scm](../../../ulisp/frontend/025_top_level.scm) / [080_annotator.scm](../../../ulisp/frontend/080_annotator.scm) / [090_rtyper.scm](../../../ulisp/frontend/090_rtyper.scm) / [130_lir.scm](../../../ulisp/lir/130_lir.scm)（62-bit exact-fixnum 判定正常化）

---

## 4. 脅威モデルとセキュリティ要件 / Threat Model & Security Requirements

| 脅威 ID | 脅威カテゴリ・攻撃経路 | 緩和策・設計要件 |
| :--- | :--- | :--- |
| **THREAT-993-1** | **SARIF JSON / S 式インジェクションと `--sarif-out` パストラバーサル**（CWE-22 / CWE-74 / CWE-116：ソースファイル名や診断メッセージ中の `"`・`\`・制御文字・`..` による出力改ざん・任意ファイル上書き） | SARIF JSON 文字列生成時は全文字を厳密エスケープ（`\"`, `\\`, `\n`, `\r`, `\t`, `< 0x20` の `\u00XX`）し、`--sarif-out <path>` では `..` セグメント・NUL バイトを拒否する（`sanitize-source-path` 連動）。S 式出力も `write` クオートで完全ラウンドトリップ性を保証する。 |
| **THREAT-993-2** | **多ルール SAST 走査によるコンパイル時 DoS / 性能劣化**（CWE-400：大規模 AST / Lua 33 TU / `compiler.scm` での多重走査や深い式での時間爆発） | `define-attopass-suite` が登録ルールの `head-tags` を 256 バケット配列＋ワイルドカード表へ事前コンパイルし、ノード 1 個あたり `O(1)` ディスパッチの **単一 `O(N)` 走査** で全ルールを同時評価する。`--self-sast` 無効時はゼロオーバーヘッド、有効時も通常コンパイル時間比 1% 未満をベンチマーク検証する。 |
| **THREAT-993-3** | **型タグ混同・ABI マスク・WB 契約違反の見逃し**（CWE-843：`#988` / `#989` / `#997` 級のサイレント破壊を見落とすリスク） | `L_mir_ssa` / `L_lir_core` 検査で `define-lir-op`（`lir-op-arity-ok?` 等）と GPR/XMM レジスタ種別、`abi_info` ビットマスク範囲、`%store` WB 破壊契約を直接照合し、Scheme AST 層でも `pair?` より前の無防備な `procedure?` 使用を静的警告・検査する。 |
| **THREAT-993-4** | **セルフホスト 5 モジュール分割ビルド不整合**（新規コードのローカル `set!` や `> 6` 引数 `case-lambda`、`(!extern ...)` 漏れによるブートストラップ破損） | `compiler/sast.scm` を含む全 `.scm` を `(cons v '())` ボックス・固定長引数/`case-lambda` で記述し、`lint_sexpr.py` + `atto-selfhost-subset` 自身で自己検査した上で 3-Stage ブートストラップ（`Stage 2 == Stage 3`）を完走させる。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/993-implement-self-sast-fused-attopass-and-sarif-gate`

> **セルフホスト準拠制約**: 新規・変更 `.scm` はすべてローカル `set!` 禁止（状態は `(cons init '())` ボックス）、可変長ドット引数および 7 引数以上の `case-lambda` 禁止、2 引数以外の `+`/`*` 禁止、クロージャとペアがタグ `0x1` を共有するため `procedure?` と `pair?` の順序規則（#997 教訓）を厳守する。

1. **Step 1: `define-attopass-suite` 単一走査 Fused Attopass エンジンの実装**
   - [frontend_lang.scm](../../../ulisp/frontend/frontend_lang.scm)・[015_dsl_expander.scm](../../../ulisp/frontend/015_dsl_expander.scm)・[nanopass_meta.scm](../../../ulisp/compiler/nanopass_meta.scm)・[nanopass.scm](../../../ulisp/compiler/nanopass.scm) を拡張し、複数の `attopass` ルール宣言をまとめて 1 本の `O(N)` 木走査手続きへ展開する `(define-attopass-suite <suite-name> (<pass-or-rule-specs> ...))` を実装する。
   - 実行時ディスパッチャは 256 スロットのシンボルハッシュベクタ（既知先頭タグ `head-tags` のみ O(1) で関連ルール列を起動）＋ワイルドカードスロット（記号変数先頭ルール用）で構成し、`function` / `block` / `source-span` コンテキストを追跡しながら全ノードを 1 度だけ非破壊走査する。
   - [lint_sexpr.py](../../../ulisp/scripts/lint_sexpr.py)（436行付近・DSL特別フォーム扱い）が `define-attopass-suite` 定義内の DSL 構文で誤反応しないよう整合させる。

2. **Step 2: S 式 `(diagnostic ...)` ＆ OASIS SARIF 2.1.0 二重出力基盤（[diagnostic.scm](../../../ulisp/compiler/diagnostic.scm)）**
   - `*sast-rule-catalog*`（ルールコード → `(rule-id, cwe-id, short-name, help-uri)` マッピング）、`*diagnostic-format-mode*`（`'human` 既定 / `'sexpr` / `'sarif`）、および `*diagnostic-collected-list*`（`reset-diagnostic-state!` で初期化）を追加する。
   - `format-diagnostic-sexpr` を実装し、機械可読な S 式形式で診断を出力する：
     ```scheme
     (diagnostic
       (code SAST-CWE-119)
       (cwe "CWE-119")
       (level error)
       (location (file "foo.c") (line 12) (col 5))
       (message "...")
       (notes (...))
       (help ("...")))
     ```
   - Pure Scheme の JSON シリアライザ（厳密な文字列エスケープ付き）と `write-sarif-file!` を実装し、OASIS SARIF 2.1.0 仕様準拠（`"$schema"`, `"version": "2.1.0"`, `"runs"` -> `"tool.driver"` + `"rules"` + `"results"` + `"physicalLocation.artifactLocation.uri"` 相対パス + `"region"` + `"properties.cwe"`）でファイル（`--sarif-out`）または標準エラー（`--diag-format=sarif`）へ出力する。

3. **Step 3: 共通 IR (`L_mir_ssa` / `L_lir_core`) 向け CWE-119 / CWE-843 / CWE-400 セキュリティルール（[sast.scm](../../../ulisp/compiler/sast.scm)）**
   - **`atto-sast-cwe119-bounds` (`SAST-CWE-119`)**:
     - `(%lir-function ... (frame-size F) (body ...))` のフレームサイズ `F` を走査コンテキストに保持し、`(%stack off)` または `(%load/%store ... %rsp off ...)` の静的定数オフセットがフレーム範囲外・負の確保サイズ `(%alloc dst bytes tag)` / `(%alloc-stack dst off tag)`・定数ゼロ番地（NULL）への `(%load/%store/%load-typed/%store-typed)` をエラー/警告検出する。
   - **`atto-sast-cwe843-type-abi` (`SAST-CWE-843`)**:
     - [lir_semantics.scm](../../../ulisp/lir/lir_semantics.scm) の `lir-op-arity-ok?`・`lookup-lir-op` と連携し、未定義命令・アリティ不正・GPR 対 XMM（`%fadd..%fdiv`/`%fcmp` に汎用レジスタ、`%add`/`%imul`/`%box-fixnum` に `%xmm*`/`%freg`）混同を検出する。
     - `#988` 契約：`%c-call` / `%call-foreign` / `%call-indirect` の 5 オペランド目 `abi_info` 整数マスク範囲・`al_val > 8`・XMM レジスタ ABI 不整合を検査する。
   - **`atto-sast-cwe400-resource` (`SAST-CWE-400`)**:
     - 異常に巨大な静的フレーム（例: `frame-size > 1048576`）・単一基本ブロック内の無上限アロケーション・管理 GC モード下で `(declare (no-safepoints))` 指定のない自己直接バックエッジ無条件ループ（セーフポイント欠落）を検出する。

4. **Step 4: セルフホスト許容サブセット ＆ Stage-Poly CSP 規則（`atto-selfhost-subset` / `atto-stage-poly-csp`）**
   - `L_cst` / `L_src` 上で動作する `atto-selfhost-subset` スイート（`SAST-SELFHOST-001..006`）を実装し、`define`/`lambda` のドット可変長、7 引数超 `case-lambda`、ローカル `set!`（許可されたボックス関数以外）、2 引数以外の `+`/`*`、2 引数 `make-string`/`make-vector`、第一級 `car`/`cdr` 値参照、および多相ディスパッチ内で `pair?` より前に無検査で使われる `procedure?`（#997 知見）を診断する。
   - Stage-Poly AST（`stage-now` / `stage-later` / `stage-lift`）向けに、`stage-later` 内へ生ポインタや未リフトクロージャを直接永続化する CSP 境界違反を検出する `atto-stage-poly-csp` を統合する。

5. **Step 5: パイプライン・ドライバ・5 モジュール分割ビルド配線とコンパイラ自己監査**
   - [Makefile](../../../ulisp/Makefile) の `COMPILER_BASE`（`compiler/verifier.scm` 直後）に `compiler/sast.scm` を追加し、[module_header.scm](../../../ulisp/compiler/module_header.scm) と [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm) に公開 API の `(!extern ...)` を追加する。
   - [driver.scm](../../../ulisp/compiler/driver.scm)・[c_driver.scm](../../../ulisp/driver/c_driver.scm)・[pass_manager.scm](../../../ulisp/compiler/pass_manager.scm) に `--self-sast`、`--diag-format=human|sexpr|sarif`、`--sarif-out <file>`、`!self-sast` を配線する（`--self-sast` 有効時はコンパイル各境界で `sast-audit-lir-program` / `sast-audit-scheme-forms` を起動し、エラー > 0 なら SARIF/S 式出力後に非ゼロ終了する）。
   - `make -C ulisp self_sast` ターゲットを新設し、コンパイラ全 `.scm` ファイル群（`$(PASSES)` 70 ファイル）に対するセルフホスト・IR Self-SAST 監査を実行し、0 件を達成する。

6. **Step 6: 単体・CWE 負例・SARIF 検証・オーバーヘッドベンチマーク＆全体回帰テスト**
   - [test_self_sast.scm](../../../ulisp/tests/test_self_sast.scm) を新設し、以下を検証する：
     - CWE-119（範囲外 `%stack`、NULL `%load`、負 `%alloc`）、CWE-843（GPR/XMM 混同、不正 `abi_info`、アリティ不正）、CWE-400（過大フレーム、セーフポイント欠落ループ）、セルフホスト違反（`SAST-SELFHOST-001..006`）の各意図的違反 IR/AST が 100% 検出されること（単一走査ディスパッチ動作確認含む）。
     - 正常な Scheme/C99 IR および `compiler/*.scm` で誤検知（False Positive）0 件であること。
     - `--diag-format=sexpr` の `read` ラウンドトリップ検証および `--diag-format=sarif` / `--sarif-out` の JSON 構文＋SARIF 2.1.0 必須フィールド（`version == "2.1.0"`, `runs[0].tool.driver.rules`, `runs[0].results[].ruleId`, `locations`）自動検証。
     - コンパイル時間オーバーヘッド計測：200 回反復で LIR 監査時間 0 jiffies / フルパイプライン比 1% 未満を確認。
   - [Makefile](../../../ulisp/Makefile) に `test_self_sast` を追加して `test` ターゲットへ組み込み、`lint_sexpr`・3-Stage `bootstrap`（`Stage 2 == Stage 3`）・`bin/ulisp-cc`・`make -C ulisp test`・`test_lua_selfhost_e2e.sh` を完走させる。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `define-attopass-suite` による 256 バケット先頭シンボルディスパッチ＋単一 `O(N)` 走査融合が `ulisp/compiler/nanopass.scm` / `ulisp/compiler/sast.scm` で動作すること。
- [x] `L_mir_ssa` / `L_lir_core` 上で CWE-119 / CWE-843 / CWE-400、および Scheme AST 上でセルフホスト許容サブセット `atto-selfhost-subset` と Stage-Poly CSP 規則が意図的違反を 100% 検出し、かつコンパイラ本体全体（`make -C ulisp self_sast`）で違反 0 件を達成すること。
- [x] `--diag-format=human|sexpr|sarif` および `--sarif-out <file>`（パストラバーサル拒否＋厳密 JSON エスケープ付き）が動作し、S 式の `read` 再読込と OASIS SARIF 2.1.0 スキーマ必須構造検証に PASS すること。
- [x] Self-SAST ゲートの単一走査オーバーヘッドが通常コンパイル比 1% 未満（ベンチマーク実測記録）であること。
- [x] `python3 ulisp/scripts/lint_sexpr.py`・`make -C ulisp test_self_sast`・`make -C ulisp bootstrap`（`Stage 2 == Stage 3` ビット一致）・`make -C ulisp test`・`bash ulisp/tests/test_lua_selfhost_e2e.sh`・ルート品質ゲート（`make check_format`, `make static_analysis`, `make py_compile`, 絶対パスリンク 0 件）がすべて PASS すること。
