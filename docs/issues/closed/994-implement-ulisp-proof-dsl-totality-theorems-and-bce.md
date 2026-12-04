---
ID: 994
種別: Feature
優先度: High
ステータス: Closed
完了日: 2026-12-02
---

# [FEAT/ENH] Lean 型契約検証ゲート：ulisp/proof 宣言的証明 DSL（define/total・define-theorem・差分論理ソルバ）の実装と証明封緘属性による BCE・Fuel 省略 (ID: 994)

## 1. 概要 / Summary

言語コアへ巨大な汎用依存型カーネルを持ち込まずに、コンパイラの急所（インタプリタ・最適化パス・境界ループ）に対する停止性・配列境界安全性・局所パス健全性をコンパイル時に数学的保証する **Lean 風宣言的証明 DSL ライブラリ `ulisp/lib/ulisp/proof/`**（`set!` ゼロのセルフホスト準拠衛生的マクロ＋コンパイル時ソルバ）を構築する。

`define/total` は構造的減少または非負整数測度 `:measure` の狭義単調減少を整数差分論理（Difference Logic: $x - y \le c$ 負閉路判定）＋アフィン正規化ソルバでマクロ展開時に自動証明し、`define-theorem` は純粋関数タクティク（`unfold`, `simp-arithmetic`, `split-if`, `rewrite`, `induct-list`）で局所性質を検証した上で実行時コード 0 バイトへ消去する。さらに偽造不能な `%proof-seal` 付き信任属性（`:terminating`, `:bounds-checked`）を AST に付与し、[090_rtyper.scm](../../../ulisp/frontend/090_rtyper.scm)・[130_lir.scm](../../../ulisp/lir/130_lir.scm)・[c99_lower_mir.scm](../../../ulisp/frontend_c/c99_lower_mir.scm)・[eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) で証明済み箇所の境界チェック（BCE）および Fuel 減算を安全に省略する。

### 事前調査で判明した現状とギャップ

1. **DSL フロントエンド構文・展開器の未整備**:
   - [015_dsl_expander.scm](../../../ulisp/frontend/015_dsl_expander.scm)（`expand-dsl-forms`）は Nanopass/Attopass/ValueRepr 系フォーム（`define-language`, `define-pass`, `define-attopass`, `define-attopass-suite`, `define-value-repr` 等）のみを展開しており、`define/total`・`define-theorem` の文法・コンパイル時ソルバ起動・定理 0 バイト消去フックが存在しない。
   - [frontend_lang.scm](../../../ulisp/frontend/frontend_lang.scm)（`L_cst` / `L_src`）、[020_macro_expander.scm](../../../ulisp/frontend/020_macro_expander.scm)（`core-form-or-primitive?`）、および [lint_sexpr.py](../../../ulisp/scripts/lint_sexpr.py) でも `define/total`・`define-theorem` は特別フォームとして認識されていない。
2. **偽造不能な `%proof-seal` 信頼境界の欠如 (CWE-807 リスク)**:
   - 現行 IR/AST には、コンパイラ検証器が発行した真正な証明成果物とユーザーが手書きした偽装属性（`:terminating`, `:bounds-checked` 相当）を識別するケーパビリティトークンが存在しない。そのまま最適化器が属性を信頼すると未検証ループの Fuel 省略や範囲外メモリアクセスの BCE 誤発動につながる。
3. **Scheme / C99 における証明駆動 BCE（境界チェック除去）の未接続**:
   - Scheme 側（[090_rtyper.scm](../../../ulisp/frontend/090_rtyper.scm) および [129_lir_primitives.scm](../../../ulisp/lir/129_lir_primitives.scm)）は `vector-ref` / `string-ref` / `bytevector-u8-ref` / `vector-set!` を直接オフセット参照へ降格する一方、証明済み境界不変条件に基づくチェック付き／非チェック降格の明示的契約を持たない。
   - C99 側（[c99_lower_mir.scm](../../../ulisp/frontend_c/c99_lower_mir.scm) `%c99-san-emit-bounds-check!` および `%c99-san-emit-index-checks!`）は `--sanitize-bounds` 有効時、支配的な `if` / ループ条件により `0 <= i < arr-len` が数学的に確定している添字アクセスに対しても無条件で `mem-check-emit-bounds-lir` を生成している。
4. **CTFE インタプリタの Fuel 無条件消費**:
   - [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm)（`eval-in-stage-apply`・`eval-in-stage`）は全関数呼び出し・式評価で `*ctfe-default-step-limit*`（`10000`）および `*ctfe-default-depth-limit*`（`256`）を基準に一律 `fuel` を減算しており、停止性が事前証明された純粋関数（`%proof-seal` 付き `:terminating`）に対する安全な Fuel 省略経路がない。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-11 (多言語フロントエンド & CTFE アーキテクチャ)](../../designs/DSN-33-11-ulisp_multilingual_frontend_and_ctfe_architecture.md)
  - [DSN-33-21 (ステージ多相メタコンパイラ & 二村射影設計)](../../designs/DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)
  - [977-implement-speculative-loop-unswitching-and-bounds-tag-check-elimination.md](../977-implement-speculative-loop-unswitching-and-bounds-tag-check-elimination.md)
  - [992-beat-gcc-execution-speed-on-lua-547-workloads.md](../992-beat-gcc-execution-speed-on-lua-547-workloads.md)
  - [993-implement-self-sast-fused-attopass-and-sarif-gate.md](993-implement-self-sast-fused-attopass-and-sarif-gate.md)（Closed / 前段品質ゲート）
  - [997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md](997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md)（Closed / LIR 意味論基盤）
  - [998-reduce-ulisp-compiler-bootstrap-memory-footprint.md](998-reduce-ulisp-compiler-bootstrap-memory-footprint.md)（Closed / 省メモリ並列ブートストラップ基盤）
  - [995-unify-modular-pure-bootstrap-and-elf-fixpoint-gate.md](995-unify-modular-pure-bootstrap-and-elf-fixpoint-gate.md)（Closed / 後段 Pure Bootstrap Stage 0 接続先）

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

### 新規作成ファイル
- [x] [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm)（コンパイラ内蔵証明検証・`%proof-seal` ケーパビリティベクタ生成／照合・`COMPILER_BASE` 追加）
- [x] [diff_logic.scm](../../../ulisp/lib/ulisp/proof/diff_logic.scm)（整数差分論理 $x - y \le c$ Bellman-Ford 負閉路判定＋アフィン式正規化ソルバ）
- [x] [tactics.scm](../../../ulisp/lib/ulisp/proof/tactics.scm)（純粋関数タクティクエンジン：`unfold`, `simp-arithmetic`, `split-if`, `rewrite`, `induct-list`）
- [x] [proof.sld](../../../ulisp/lib/ulisp/proof/proof.sld)（R7RS ライブラリ宣言 `(ulisp proof)`＋`Traceability` ヘッダ準拠）
- [x] [test_proof_dsl.scm](../../../ulisp/tests/test_proof_dsl.scm)（正例・負例・0 バイト消去・CWE-807 偽造拒否・C99 BCE・CTFE Fuel 省略の 28 件総合テスト）
- [x] [test_proof_compiler_contracts.scm](../../../ulisp/tests/test_proof_compiler_contracts.scm)（`bin/ulisp-boot --verify-proofs --proof-stats` によるネイティブ契約検証・定理 0 バイト消去テスト）

### 既存変更対象ファイル
- [x] [frontend_lang.scm](../../../ulisp/frontend/frontend_lang.scm)（`L_cst` へ `define/total`, `define-theorem` 追加、`L_src` で消去）
- [x] [010_library.scm](../../../ulisp/frontend/010_library.scm)（`builtin-library-name?` へ `'proof` 認識追加）
- [x] [015_dsl_expander.scm](../../../ulisp/frontend/015_dsl_expander.scm)（CWE-807 スキャン、`define/total`, `define-theorem` 展開およびチェック付き添字の `%proof-seal` 付与）
- [x] [020_macro_expander.scm](../../../ulisp/frontend/020_macro_expander.scm)（`core-form-or-primitive?` 保護キーワード・`%proof-seal` 再帰展開）
- [x] [025_top_level.scm](../../../ulisp/frontend/025_top_level.scm) / [scope.scm](../../../ulisp/compiler/scope.scm) / [040_analysis.scm](../../../ulisp/frontend/040_analysis.scm) / [050_cp0.scm](../../../ulisp/frontend/050_cp0.scm) / [060_lvn.scm](../../../ulisp/frontend/060_lvn.scm) / [070_anf.scm](../../../ulisp/frontend/070_anf.scm) / [080_annotator.scm](../../../ulisp/frontend/080_annotator.scm)（`%proof-seal` ケーパビリティ保存伝播）
- [x] [primitives.scm](../../../ulisp/compiler/primitives.scm) / [090_rtyper.scm](../../../ulisp/frontend/090_rtyper.scm) / [130_lir.scm](../../../ulisp/lir/130_lir.scm)（`vector-ref/checked` 等の登録、`%proof-seal` 検証付き Scheme BCE 降格および未証明時 `'bounds-error` 送出）
- [x] [c99_lower_mir.scm](../../../ulisp/frontend_c/c99_lower_mir.scm) / [c99_lower_abi.scm](../../../ulisp/frontend_c/c99_lower_abi.scm)（支配的不等式・`c-for` 誘導変数に基づく `--sanitize-bounds` `%c99-san-emit-bounds-check!` 省略とエスケープ変数除外）
- [x] [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm)（真正 `%proof-seal` 付き `:terminating` 関数の Fuel 減算省略と安全バックストップ）
- [x] [sast.scm](../../../ulisp/compiler/sast.scm)（`SAST-PROOF-CWE-807` 静的監査追加、`proof_verifier.scm` の `PROOF-*` 診断ルール登録と統合）
- [x] [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm) / [driver.scm](../../../ulisp/compiler/driver.scm)（`--verify-proofs`, `--proof-stats`, `reset-proof-state!`, `error[PROOF-*]` 終了制御）
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm) / [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm)（5 モジュール分割・`ulisp-cc` 向け `(!extern ...)` 宣言追加）
- [x] [lint_sexpr.py](../../../ulisp/scripts/lint_sexpr.py) / [Makefile](../../../ulisp/Makefile)（特別フォーム認識、`COMPILER_BASE` 更新、`test_proof_dsl` / `proof_check` ターゲット追加、`test` 組込、および `bin/ulisp-boot` / `compiler.scm` 再構築）

---

## 4. 脅威モデルとセキュリティ要件 / Threat Model & Security Requirements

| 脅威 ID | 脅威カテゴリ・攻撃経路 | 緩和策・設計要件 |
| :--- | :--- | :--- |
| **THREAT-994-1** | **証明属性および `%proof-seal` 偽造による最適化器の誤信頼**（CWE-807：ユーザーコードや外部 S 式入力に `(%proof-seal ...)` や `:terminating`・`:bounds-checked` を手書きし、未検証ループや範囲外アクセスで Fuel 省略・BCE を不正発動させる攻撃） | `L_cst` / 入力読込直後の [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm)・[sast.scm](../../../ulisp/compiler/sast.scm) で生 `%proof-seal` 記法を無条件拒否（`PROOF-CWE-807`）する。封印はコンパイラ内部ベクタ `*proof-seal-cap*`（`ast-strip-span-all` 下でも `eq?` を保持）へのポインタ同値検証＋コンパイラ私的テーブル `*proof-verified-table*` 照合でのみ有効化し、シリアライズされた S 式単体では偽造不能とする。 |
| **THREAT-994-2** | **62-bit fixnum オーバーフロー／ラップアラウンドによる差分論理の破綻**（CWE-190 / CWE-682：$x + 1 > x$ 等のアフィン仮定が `max-fixnum` 付近のラップで崩れ、範囲外添字の BCE が誤発動する脅威） | 差分論理ソルバは厳密整数領域（`ctfe-valid-fixnum?` かつ安全上限内）または明示的オーバーフロー不成立条件（支配比較の非オーバーフローガード）が成立する場合に限り不等式 $x - y \le c$ を受理し、非線形項（乗除・ビット演算・未境界加算）や飽和危険のある式では **Fail-Closed**（証明失敗としてチェック残存）とする。 |
| **THREAT-994-3** | **指数関数的 `split-if` や密制約グラフによるコンパイル時 DoS**（CWE-400：大規模分岐展開や複雑な補題でソルバが停止・メモリ枯渇する脅威） | ソルバおよびタクティクエンジンに厳格なハード上限（`*proof-max-vars* = 128`, `*proof-max-edges* = 512`, `*proof-max-tactic-steps* = 2048`, Bellman-Ford 最大反復 $|V|$ 回）を設定する。上限超過時は `PROOF-BUDGET-EXCEEDED` として **Fail-Closed** で停止・警告し、絶対に証明封緘を発行しない。 |
| **THREAT-994-4** | **エイリアス・副作用書き換え後の古い不変条件による不健全な BCE**（CWE-119 / CWE-125：添字変数や配列長がガード検査後からアクセスまでの間に変更・エスケープされ、境界外読み書きを見逃す脅威） | Scheme 側は不変束縛（`let` 束縛または純粋尾再帰パラメータ）かつ検査〜参照間で副作用（`vector-set!` 等の長さ変更やエスケープ書換）が介入しない区間のみ BCE を許可する。C99 側は対象添字変数がアドレス取得（escape）されていない SSA/非エスケープ変数である場合に限定する。 |
| **THREAT-994-5** | **Fuel 省略による CTFE コールスタック枯渇およびセルフホスト制約違反**（CWE-674 / 自己ブートストラップ破損） | `define/total` + `%proof-seal` により `:terminating` と証明された関数はステップ単位 `fuel` 減算を省略できるが、スタック溢れや異常深度を防ぐためハード深度セーフティバックストップ（再帰上限監視）を [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) に残置する。すべての証明モジュールはローカル `set!` ゼロ・6 引数以下・2 引数演算厳守で記述し、`self_sast` と 3-Stage ブートストラップで検証する。 |

---

## 5. 16 大専門エージェント多角的ガバナンスレビュー / 16-Agent Governance Review

| エージェント役割 | 本 Issue における設計観点・合意事項 |
| :--- | :--- |
| **1. Project Manager (PM)** | Issue `#993`（Self-SAST）・`#997`（LIR 意味論）・`#998`（並列メモリ削減）完了を受け、依存順序に従い Step 1〜7 で段階導入。DoD 全項目の 100% 実測検証を完了条件とする。 |
| **2. Information Security Specialist** | CWE-807（信任境界破り）防止を最優先とし、ケーパビリティトークン `eq?` 照合＋`PROOF-CWE-807` 即時拒否・Fail-Closed 原則を義務化。 |
| **3. Systems Architect** | `define/total`・`define-theorem` を言語コア肥大化（依存型カーネル常駐）なしに Pass 015/020 前段 + `COMPILER_BASE` 証明検証器として疎結合配置。 |
| **4. Software Quality Assurance Specialist** | 負例（非停止再帰・偽装 `%proof-seal`・範囲外添字・ソルバ予算超過）の 100% 拒否テストと、定理 0 バイト消去のオブジェクトシンボル検査を必須化。 |
| **5. Database / Data Infrastructure Specialist** | 証明キャッシュ／`*proof-verified-table*` は軽量リストテーブル（O(1) `*proof-seal-cap*` 照合連携）で管理し、SBI/PCH 越えの信頼昇格を遮断する設計に合意。 |
| **6. Network Specialist** | オフライン完結・外部証明器プロセス通信ゼロ（ピュア Scheme 実装）により、将来的な Pure Bootstrap（`#995`）環境でも外部依存なしで動作。 |
| **7. IT Specialist (NLP & IR)** | エラー診断（`PROOF-TOTALITY-FAIL`, `PROOF-THEOREM-FAIL`, `PROOF-CWE-807`）を [diagnostic.scm](../../../ulisp/compiler/diagnostic.scm) 経由でソース位置付き S 式/SARIF/人間可読形式で統一出力。 |
| **8. IT Strategist** | Lua 5.4.7 / C99 `--sanitize-bounds` および Scheme ホットループにおける BCE 削減効果とコンパイラ内 CTFE 高速化の費用対効果を計測・記録。 |
| **9. IT Service Manager** | `--verify-proofs` ゲートを通常の `make test` および将来的な `bootstrap.sh` Stage 0 へ低オーバーヘッドで運用統合可能に設計。 |
| **10. Embedded Systems Specialist** | 実行時バイナリへの定理コード残存 0 バイト保証とチェックコード削減による `.text` フットプリント縮小（`#991` との相乗効果）を重視。 |
| **11. Systems Auditor** | 各証明成功関数に生成する `%proof-seal` 証跡・減算測度の追跡性（`--proof-stats` 出力）を確保。 |
| **12. UI/UX & Documentation Designer** | 宣言的 DSL 構文（`define/total`, `:measure`, `define-theorem`, タクティク名）を簡潔で一貫した S 式記法に統一し、診断ヘルプに修正指針を提示。 |
| **13. Education Specialist** | 非専門家にも意図が伝わる失敗診断メッセージ（どの再帰呼出で測度減少が示せなかったか・どの制約が反例か）を設計。 |
| **14. Software Development (SWD)** | 差分論理ソルバ（Bellman-Ford）の軽量データ構造で `#998` の省メモリ予算内に収める。 |
| **15. Application Specialist (APS)** | C99 フロントエンド（`c99_lower_mir.scm`）と Scheme フロントエンド（`090_rtyper.scm`）の双方へ一貫した BCE 恩恵を提供。 |
| **16. IT Specialist (PLC)** | S 式 AST の衛生的マクロ展開・アフィン正規化・停止性検証とネイティブ AOT 契約テストスイートの統合を主導。 |

---

## 6. 実装方針 / Implementation Plan

Target Branch: `feat/994-implement-ulisp-proof-dsl-totality-theorems-and-bce`

> **セルフホスト準拠制約**: 新規・変更 `.scm` ファイルはすべてローカル `set!` 禁止（状態は `(cons init '())` ボックスまたはベクタ）、ドット可変長引数および 7 引数以上の `case-lambda` 禁止、2 引数以外の `+`/`-`/`*` 禁止、クロージャとペアのタグ衝突対策（`pair?` を `procedure?` より先に判定）、および `(gauche ...)` 分岐ゼロを厳守する。

```mermaid
flowchart LR
    Src["L_cst Source: (define/total / define-theorem)"] --> Guard["CWE-807 Raw Seal Guard"]
    Guard -->|"Reject forged %proof-seal"| Err["PROOF-CWE-807 Compile Error"]
    Guard -->|"Valid Proof Form"| Solver["Diff-Logic Solver + Tactics (diff_logic.scm / tactics.scm)"]
    Solver -->|"Fail-Closed / Budget Exceeded"| ProofErr["PROOF-TOTALITY-FAIL / PROOF-THEOREM-FAIL"]
    Solver -->|"Verified"| Seal["Compiler-Private %proof-seal Cap Vector (*proof-seal-cap*)"]
    Seal -->|"define-theorem"| Erase["0-Byte Theorem Erasure (AST Removed)"]
    Seal -->|"Scheme :bounds-checked"| Rtyper["090_rtyper & 130_lir BCE"]
    C99Dom["C99 Dominating Index Constraints"] -->|"SSA Non-Escaped Index"| C99BCE["c99_lower_mir BCE (--sanitize-bounds)"]
    Seal -->|"CTFE :terminating"| CTFE["eval_in_language Fuel Elision + Depth Guard"]
```

1. **Step 1: 整数差分論理ソルバ ＆ アフィン正規化エンジン（[diff_logic.scm](../../../ulisp/lib/ulisp/proof/diff_logic.scm)）**
   - 制約表現 `x - y <= c`（零基準変数 `$zero` 導入により `x <= c` / `-y <= c` を統一表現）および有限状態予算（`*proof-max-vars* = 128`, `*proof-max-edges* = 512`, `*proof-safe-int-bound* = 576460752303423487`）を実装する。
   - アフィン正規化器を実装し、`(+ i 1)`, `(- n 1)`, `(< i n)`, `(<= (+ i 1) n)`, `(not (< n i))` 等を標準不等式 `a - b <= c` へ正規化する（62-bit fixnum オーバーフロー安全判定付き、非線形／オーバーフロー恐れ式は Fail-Closed 扱い）。
   - Bellman-Ford 法による負閉路検出（含意判定 `G |= P` は `G U {!P}` に負閉路が存在すれば妥当）を実装する。

2. **Step 2: 宣言的証明 DSL・タクティク ＆ `%proof-seal` 検証器（[tactics.scm](../../../ulisp/lib/ulisp/proof/tactics.scm), [proof.sld](../../../ulisp/lib/ulisp/proof/proof.sld), [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm)）**
   - `define/total` の 2 モード検証（構造的減少および `:measure` 差分論理証明）を実装する。
   - `define-theorem` の純粋関数タクティクエンジン（`unfold`, `simp-arithmetic`, `split-if`, `rewrite`, `induct-list`、最大ステップ `*proof-max-tactic-steps* = 2048`）を実装し、成功時は **出力 AST から定理定義を完全に削除（実行時コード 0 バイト）** し、失敗時は `PROOF-THEOREM-FAIL` を送出する。
   - コンパイラ内部ベクタ `*proof-seal-cap*`（`ast-strip-span-all` を通過しても `eq?` 同値性を維持）と検証台帳 `*proof-verified-table*` を実装し、ユーザー入力中の生 `%proof-seal` / 偽装属性を `PROOF-CWE-807` として即時拒否する。

3. **Step 3: フロントエンド構文・DSL 展開・SAST 診断統合**
   - [frontend_lang.scm](../../../ulisp/frontend/frontend_lang.scm)・[010_library.scm](../../../ulisp/frontend/010_library.scm)・[015_dsl_expander.scm](../../../ulisp/frontend/015_dsl_expander.scm)・[020_macro_expander.scm](../../../ulisp/frontend/020_macro_expander.scm) および下流パス群（`025`/`scope`/`040`/`050`/`060`/`070`/`080`）を更新し、`(ulisp proof)` 宣言、`define/total`、`define-theorem`、`%proof-seal` 伝播を接続する。
   - [sast.scm](../../../ulisp/compiler/sast.scm) と [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm) に `PROOF-CWE-807`, `PROOF-TOTALITY-FAIL`, `PROOF-THEOREM-FAIL`, `PROOF-BUDGET-EXCEEDED`, `SAST-PROOF-CWE-807` を登録し、`--diag-format=human|sexpr|sarif` と互換化する。
   - [lint_sexpr.py](../../../ulisp/scripts/lint_sexpr.py) が `define/total`・`define-theorem` を特別フォームとして認識するよう更新する。

4. **Step 4: `%proof-seal` 駆動 BCE（Scheme / C99）**
   - **Scheme 側**: [090_rtyper.scm](../../../ulisp/frontend/090_rtyper.scm) と [130_lir.scm](../../../ulisp/lir/130_lir.scm) で、真正 `%proof-seal`（`:bounds-checked`）付き `vector-ref/checked` 等を非チェック高速プリミティブへ降格し、未証明のチェック付きアクセスには `'bounds-error` 送出ガードを維持する。
   - **C99 側**: [c99_lower_mir.scm](../../../ulisp/frontend_c/c99_lower_mir.scm) と [c99_lower_abi.scm](../../../ulisp/frontend_c/c99_lower_abi.scm) に差分論理コンテキスト追跡（支配的 `if` / `c-for` 条件、非エスケープ変数追跡 `*c99-proof-escaped-vars*`）を導入し、`--sanitize-bounds` 有効下でも `0 <= idx < arr-len` が証明された添字アクセスでは `%c99-san-emit-bounds-check!` の呼び出しを安全に省略する。

5. **Step 5: CTFE Fuel 省略（[eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm)）とコンパイラ基盤配線**
   - [eval_in_language.scm](../../../ulisp/compiler/eval_in_language.scm) で、真正 `%proof-seal` 付き `:terminating` 関数（`*ctfe-fuel-elided-active*`）に対してステップ単位の `fuel` 減算・深度減算を省略し、上限安全バックストップ `*ctfe-elided-hard-limit* = 1000000` を維持する。
   - [Makefile](../../../ulisp/Makefile)、[module_header.scm](../../../ulisp/compiler/module_header.scm)、[c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm)、[pass_manager.scm](../../../ulisp/compiler/pass_manager.scm)、[driver.scm](../../../ulisp/compiler/driver.scm)（`--verify-proofs`, `--proof-stats`）を接続する。

6. **Step 6: ネイティブ AOT 契約検証（[test_proof_compiler_contracts.scm](../../../ulisp/tests/test_proof_compiler_contracts.scm)）**
   - `bin/ulisp-boot --verify-proofs --proof-stats` により `define/total`・Scheme BCE・未証明 `'bounds-error`・4 種 `define-theorem` の 0 バイト消去を実コンパイル＋実行検証する（Stage 1 シード互換のためコンパイラソース自体は `define/total` 非依存とし、Promoted `bin/ulisp-boot` 上のネイティブ `proof_check` ターゲットで継続検証する）。

7. **Step 7: 正例・負例・BCE・Fuel 省略・セルフホスト総合検証**
   - [test_proof_dsl.scm](../../../ulisp/tests/test_proof_dsl.scm) および `make -C ulisp` 各ゲート・ルート品質ゲートで全体検証を完了する。

---

## 7. 完了条件 / Success Criteria (DoD)

- [x] `define/total`（構造的減少および `:measure` 差分論理証明）と `define-theorem`（`unfold` / `simp-arithmetic` / `split-if` / `rewrite` / `induct-list`）がマクロ展開・コンパイル時に完結し、違反コードは明確な診断コード（`PROOF-TOTALITY-FAIL` / `PROOF-THEOREM-FAIL`）で拒否されること。
- [x] `define-theorem` 成功後の出力アセンブリ（`.s`）およびオブジェクト（`.o`）に定理用関数シンボル・命令列が一切生成されない（0 バイト消去）ことが自動テストで検証されていること。
- [x] ケーパビリティトークン `*proof-seal-cap*` の `eq?` ポインタ照合により、`%proof-seal` 証明書付き AST に対してのみ BCE および CTFE Fuel 省略が発動し、ソースコード上の手書き偽装属性（CWE-807）および予算超過（CWE-400）が 100% Fail-Closed で拒否されること。
- [x] `--sanitize-bounds` 有効時の C99 ループ（例: `for (int i = 0; i < N; i++) a[i]`）および Scheme 境界保護アクセスの生成コードから冗長な境界チェックトラップが安全に削減され、かつ真の範囲外アクセス検出は維持されること。
- [x] `eval_in_language.scm` で真正 `%proof-seal` 付き `:terminating` 関数が既定 `fuel=10000` を超える純粋 CTFE（>= 25,000 ステップ）を完走し、未証明関数は従来通り `ctfe-fuel-exhausted` でガードされること。
- [x] `python3 ulisp/scripts/lint_sexpr.py`（`lint_sexpr` 0 エラー）、`make -C ulisp verify_zero_gauche`、`make -C ulisp self_sast`（0 違反）、`make -C ulisp test_proof_dsl proof_check test_c99_bounds_sanitizer bootstrap test`、`bin/ulisp-cc`（`test_ulisp_cc_native`）、ルート `make check_format static_analysis py_compile` が全件 PASS し、Stage 2 == Stage 3 不動点および 5 モジュール並列ブートストラップが維持されること。

---

## 8. 検証結果 / Verification Results

| 検証項目 | コマンド / ターゲット | 観測結果 |
| :--- | :--- | :--- |
| **Proof DSL 総合テスト** | `make -C ulisp test_proof_dsl` | **28 / 28 PASS**（0 failed：差分論理、構造的/` :measure` 停止性、4 種タクティク、0 バイト消去、CWE-807 偽造拒否、CWE-400 予算超過、Scheme/C99 BCE、CTFE 25,000+ ステップ Fuel 省略） |
| **ネイティブ契約・0 バイト消去** | `make -C ulisp proof_check` | **PASS**（`bin/ulisp-boot --verify-proofs --proof-stats`：`total-proved=5 theorem-proved=4 theorem-erased=4 scheme-bce=3`、アセンブリ内定理シンボル 0 件、実行出力 `PROOF_CONTRACTS_OK`） |
| **Self-SAST & Lint ゲート** | `make -C ulisp lint_sexpr test_lint_sexpr self_sast verify_zero_gauche` | **PASS**（`lint_sexpr` 305 files balanced、`test_lint_sexpr` 23/23 OK、`self_sast` 0 violations、`verify_zero_gauche` PASS、`test_r7rs_traceability` 112/112 `.sld` & 49/49 `.scm` PASS） |
| **3-Stage 並列ブートストラップ** | `make -C ulisp bootstrap` | **PASS**（5 モジュールすべてで `stage2_*.s == stage3_*.s` ビット完全一致、Stage 3 スモークテスト `42`、`bin/ulisp-boot` 更新） |
| **C99 サニタイザ & `ulisp-cc`** | `make -C ulisp ulisp-cc test_ulisp_cc_native test_c99_bounds_sanitizer` | **PASS**（`ulisp-cc` SHA-256 ビット一致＋Lua 5.4.7 E2E 全通過、`test_c99_bounds_sanitizer` 106/106 unit + 20/20 E2E PASS、サニタイズ済 `lua` の `all.lua` 完走） |
| **ULisp フルテスト & ルート品質** | `make -C ulisp test` / `make check_format && make static_analysis && make py_compile` | **PASS**（Phase 1〜7 全スイート通過、`mypy --strict src`: `Success: no issues found in 618 source files`） |
