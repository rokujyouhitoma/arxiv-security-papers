---
ID: 1009
種別: Feature
優先度: High
ステータス: Closed (Done)
---

# [FEAT/ENH] DSN-33-43 Phase I4-4: ケースC オフライン部分評価（Tower Collapse）＆ Direct Cogen（--cogen）自己再生閉路の統合実証 (ID: 1009)

## 1. 概要 / Summary
[DSN-33-43](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) §5 に基づき、第0二村射影（メタ評価器実行）・第1二村射影（`stage-poly-lower` / `scheme-interp-stage-specialize` による **Tower Collapse** 残余 ANF 生成）・第2二村射影（`derive-cogen-compiler` $\to$ `LIR-*` $\to$ `lir-eval`）を一気通貫で駆動する **`case-c-offline-futamura-cogen-eval`** を実装し、さらに `--cogen` CLI（`run-cogen-cli` / `bin/ulisp-cogen` / `compiler.scm --cogen`）によるスタンドアロン Scheme コンパイラの自己再生閉路を実証する。

---

## 2. トレーサビリティ / Traceability
- **設計書**: [DSN-33-43 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§5.1, §5.2, §5.3, §5.4, §6.2, §7, §8.1, §8.2)
- **基盤仕様**:
  - [DSN-33-21 ULisp ステージ多相メタコンパイラ ＆ 二村射影フラクタル実行基盤設計書](../designs/DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)
  - [DSN-33-22 ULisp 言語ワークベンチ・Direct Cogen コンパイラ自動生成設計書](../designs/DSN-33-22-ulisp_language_workbench_interpreter_generator_and_guest_runtime_architecture.md)
- **先行完了 Issue**:
  - [1006](closed/1006-implement-scheme-subset-interpreter-and-peg-grammar.md)（`scheme_interp.scm` ＆ `scheme_s_expr.peg`）
  - [1007](closed/1007-integrate-case-a-compositional-scheme-interpreter.md)（ケース A `case-a-compositional-eval`）
  - [1008](closed/1008-integrate-case-b-meta-tracing-jit-scheme-interpreter.md)（ケース B `case-b-meta-tracing-jit-eval`）

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [cogen.scm](../../ulisp/workbench/cogen.scm) (`derive-cogen-compiler`, `cogen-lower-ast`, `lir-eval`, `synthesize-compiler-cli-source`, `run-cogen-cli`, `cogen-validate-path`, `cogen-validate-output-path`)
- [x] [frame.scm](../../ulisp/workbench/frame.scm) (`make-guest-frame-descriptor`, `gfd-lookup-slot`, `gfd-slot-count`)
- [x] [scheme_interp.scm](../../ulisp/workbench/scheme_interp.scm) (`make-scheme-cogen-interp-spec`, `scheme-interp-stage-specialize`, `case-c-offline-futamura-cogen-eval` 統合)
- [x] [eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm) (`stage-poly-lower`, `eval-residual-anf-expr`, `stage-csp-valid?`)
- [x] [scheme_s_expr.peg](../../tools/grammars/scheme_s_expr.peg)（Scheme S 式 PEG 文法）
- [x] [test_case_c_offline_futamura_cogen.scm](../../ulisp/tests/test_case_c_offline_futamura_cogen.scm)（新規作成: Tower Collapse・Direct Cogen・`--cogen` CLI 自己再生・CWE 検証テスト）
- [x] [Makefile](../../ulisp/Makefile)（`test_case_c_offline_futamura_cogen` ターゲット追加、`lint_sexpr` 対象登録）

---

## 4. セキュリティ脅威分析 ＆ 防御要件 / Security Threat Analysis & Mitigations
`DSN-33-43` §7 に従い、ケース C のステージ多相部分評価・Direct Cogen 経路に対して以下の脅威・上限パラメータを強制する：

| 脅威 / CWE | リスク内容 | 防御機構 ＆ 上限パラメータ |
| :--- | :--- | :--- |
| **CWE-22 / CWE-78** (パストラバーサル・シェル注入) | `--interpreter` / `--grammar` / `-o` に `..` やシェルメタ文字を含む不正パスが渡される | `cogen-validate-path` / `cogen-validate-output-path` により `..`・制御文字・シェルメタ文字を拒絶し、Zero Shell Invocation を徹底する。 |
| **CWE-400** (部分評価・Cogen 無限再帰 / リソース枯渇) | 再帰マクロや深い AST による `stage-poly-lower` / `cogen-lower-ast` の暴走・OOM | Stage-Poly 層 `*ctfe-default-step-limit*` ($10,000$) / `*ctfe-default-depth-limit*` ($256$) 到達時に `%ctfe-failure`、Direct Cogen 層 `*cogen-default-fuel*` ($100,000$) / `*cogen-max-recursion-depth*` ($500$) 到達時に `'recursion-limit-exceeded` / `'depth-limit-exceeded` で安全停止する。 |
| **CWE-94 / CWE-95** (クロスステージ越境) | 生クロージャや I/O ポートが `Now` から `Later` ステージへ越境混入する | `stage-csp-valid?` により未許可オブジェクトの `Later` 越境を遮断し、`stage-csp-error` を送出する。 |

---

## 5. 実装方針 / Implementation Plan
Target Branch: `feat/1009-integrate-case-c-offline-pe-and-direct-cogen-cycle`

1. **第 0 射影 ＆ 第 1 二村射影（Tower Collapse）統合**:
   - `scheme_interp.scm` の `scheme-interp-stage-specialize` および `eval_in_language.scm` の `stage-poly-lower` を接続し、Static (`Now`) 構文ディスパッチ・`FrameDescriptor` スロット解決（`gfd-lookup-slot`）をコンパイル時に完全蒸発させ、平坦化された残余 ANF / `L-Residual-ANF` を生成する。
   - 生成された残余コードに対して `ast-contains-symbol?` 走査を行い、`eval-dispatch`, `assq`, `gfd-lookup-slot`, `PUSH-CONST`, `LOAD-VAR`, `stage-now`, `stage-later`, `stage-lift` 等のメタ／インタプリタ構文が **完全 0 件** である Tower Collapse アサーションを実装する。
2. **第 2 二村射影（Direct Cogen `derive-cogen-compiler` $\to$ `lir-eval`）統合**:
   - `derive-cogen-compiler` に `make-scheme-cogen-interp-spec` とランタイムモデル（`'tagging` および `'nanbox`）を適用し、Scheme AST を受けて直接 `LIR-*` 命令木（`LIR-CONST`, `LIR-SLOT-REF`, `LIR-SLOT-SET!`, `LIR-BINOP`, `LIR-IF`, `LIR-SEQ`, `LIR-CALL`）を導出・`lir-eval` で実行する経路を統合する（必要に応じ `make-scheme-cogen-interp-spec` へ `let` / `letrec` / `cond` / `stage-now` / `stage-later` 等の規則を補完）。
3. **`case-c-offline-futamura-cogen-eval` API の実装**:
   - `ulisp/workbench/scheme_interp.scm`（または統合補助モジュール）へ `case-c-offline-futamura-cogen-eval expr [env]`、`case-c-offline-futamura-cogen-eval-with-stats expr [env]`、および `case-c-offline-futamura-scheme-eval expr env` を実装し、第 0 / 第 1 / 第 2 射影の出力結果と生成された `residual-anf` / `lir-tree` / `slot-count` を取得可能にする。
4. **`--cogen` CLI 自己再生閉路の E2E 実証**:
   - `run-cogen-cli`（および `bin/ulisp-cogen` / `compiler.scm --cogen`）に対し `--interpreter=workbench/scheme_interp.scm --grammar=tools/grammars/scheme_s_expr.peg --runtime-model=tagging` を指定してスタンドアロン Scheme コンパイラ（ソース生成・ビルド・テスト入力評価）の自己再生閉路を検証する。
5. **回帰テストスイート新設 ＆ `Makefile` 登録**:
   - `ulisp/tests/test_case_c_offline_futamura_cogen.scm` を作成し、以下を検証する：
     - 第 0 / 第 1 / 第 2 射影の一致（リテラル、算術、`let`、`if`、関数呼び出し、再帰）
     - Tower Collapse 構文完全消去アサーション（`0` 件確認）
     - `'tagging` ＆ `'nanbox` 両ランタイムモデルでの Direct Cogen 動作
     - `Case-A`（`case-a-compositional-eval`）および `Case-B`（`case-b-meta-tracing-jit-eval`）との評価結果 100% 一致
     - CWE-22（`..` パス拒絶）・CWE-400（深度/燃料超過停止）・CWE-94（`stage-csp-error`）検証
     - `run-cogen-cli` による Scheme コンパイラソース生成（`synthesize-compiler-cli-source`）と CLI 自己再生閉路 E2E
   - `ulisp/Makefile` に `test_case_c_offline_futamura_cogen` ターゲット（および E2E `--cogen` 確認）と `lint_sexpr` 登録を追加する。

---

## 6. 完了条件 / Success Criteria (DoD)
- [x] `case-c-offline-futamura-cogen-eval` が第 0 射影・第 1 射影（Tower Collapse）・第 2 射影（Direct Cogen $\to$ `lir-eval`）を一気通貫で駆動し、同一評価結果を返すこと。
- [x] Tower Collapse 構文完全消去アサーションが PASS し、残余 AST / LIR 内にインタプリタディスパッチ構文およびステージ注釈が 0 件であること。
- [x] `make -C ulisp test_case_c_offline_futamura_cogen` および `make -C ulisp test_workbench_cogen` が全件 PASS すること（37/37 PASS）。
- [x] `--cogen` CLI による Scheme コンパイラ生成の自己再生閉路 E2E が正常動作すること。
- [x] `make -C ulisp lint_sexpr verify_zero_gauche` および `make py_compile && make static_analysis` がエラー 0 件で PASS し、`.md` ファイル内の絶対パスリンクが 0 件であること。
