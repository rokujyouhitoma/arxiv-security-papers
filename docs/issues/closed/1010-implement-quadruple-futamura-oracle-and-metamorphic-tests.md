---
ID: 1010
種別: Feature
優先度: High
ステータス: Closed (Done)
---

# [FEAT/ENH] DSN-33-43 Phase I4-5: 四重差分オラクル（Now/Case-A/B/C）・Tower Collapse 構文消去・メタモルフィック検証ハーネス構築 (ID: 1010)

## 1. 概要 / Summary
[DSN-33-43](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) §6 に基づき、4 系統の実行エンジン（`Now` / `Case-A` / `Case-B` / `Case-C`）が同一の純粋 Scheme プログラムに対してビット単位で同一の評価結果を返すことを自動検証する **`run-quadruple-futamura-oracle`**、Case-B / Case-C 双方の生成コードからインタプリタディスパッチおよびステージ構文が完全消去されることを検証する **Tower Collapse 構文消去アサーション**、および意味保存摂動に対する **メタモルフィック等価変形テスト** を構築する。

---

## 2. トレーサビリティ / Traceability
- **設計書**: [DSN-33-43 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§6.1, §6.2, §7, §8.1, §8.2)
- **先行完了 Issue**:
  - [1006](closed/1006-implement-scheme-subset-interpreter-and-peg-grammar.md)（`scheme_interp.scm`）
  - [1007](closed/1007-integrate-case-a-compositional-scheme-interpreter.md)（ケース A `case-a-compositional-eval`）
  - [1008](closed/1008-integrate-case-b-meta-tracing-jit-scheme-interpreter.md)（ケース B `case-b-meta-tracing-jit-eval`）
  - [1009](closed/1009-integrate-case-c-offline-pe-and-direct-cogen-cycle.md)（ケース C `case-c-offline-futamura-cogen-eval`）

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm) (`eval-with-now-oracle-opt`, `case-a-compositional-eval`)
- [x] [case_b_eval.scm](../../ulisp/jit/case_b_eval.scm) (`case-b-meta-tracing-jit-eval`, `case-b-meta-tracing-jit-eval-with-stats`)
- [x] [scheme_interp.scm](../../ulisp/workbench/scheme_interp.scm) (`case-c-offline-futamura-cogen-eval`, `case-c-offline-futamura-cogen-eval-with-stats`, `case-c-ast-contains-symbol?`, `case-c-verify-tower-collapse`, `run-quadruple-futamura-oracle`)
- [x] [cogen.scm](../../ulisp/workbench/cogen.scm) (`derive-cogen-compiler`, `lir-eval`)
- [x] [test_quadruple_futamura_oracle.scm](../../ulisp/tests/test_quadruple_futamura_oracle.scm)（新規作成: 四重差分オラクル・Tower Collapse・メタモルフィック検証ハーネス）
- [x] [Makefile](../../ulisp/Makefile)（`test_quadruple_futamura_oracle` ターゲット追加、`lint_sexpr` 対象登録）

---

## 4. セキュリティ脅威分析 ＆ 防御要件 / Security Threat Analysis & Mitigations
`DSN-33-43` §7 に従い、四重差分オラクルおよびメタモルフィック摂動テストの実行経路に対して以下を保証する：

| 脅威 / CWE | リスク内容 | 防御機構 ＆ 上限パラメータ |
| :--- | :--- | :--- |
| **CWE-400** (摂動増幅によるリソース枯渇) | メタモルフィック変形（ネスト `let`・死分岐・再帰増幅）による無限評価やトレース爆発 | `Now` / `Case-A` / `Case-C` は `*ctfe-default-step-limit*` ($10,000$) / `*ctfe-default-depth-limit*` ($256$) / `*cogen-max-recursion-depth*` ($500$)、`Case-B` は `*jit-max-trace-length*` ($1,000$) / `*jit-max-guard-count*` ($256$) の各上限下で決定論的に動作する。 |
| **サイレント意味論乖離** (オラクル不一致見逃し) | 4 系統のうち 1 系統のみ誤った値や未正規化値を返しても検知漏れする | `run-quadruple-futamura-oracle` が `(list all-eq? v-now v-case-a v-case-b v-case-c)` の全要素 `equal?` 一致を厳格検査し、1 ビットでも異なれば即座に失敗させる。 |

---

## 5. 実装方針 / Implementation Plan
Target Branch: `feat/1010-implement-quadruple-futamura-oracle-and-metamorphic-tests`

1. **`run-quadruple-futamura-oracle` の実装**:
   - `DSN-33-43` §6.1 のリファレンス仕様に基づき、`ulisp/workbench/scheme_interp.scm`（または統合ハーネス）に `(run-quadruple-futamura-oracle expr env)` を定義する。
   - 4 系統（`eval-with-now-oracle-opt`, `case-a-compositional-eval`, `case-b-meta-tracing-jit-eval`, `case-c-offline-futamura-cogen-eval`）をすべて実行し、`(list all-eq? v-now v-case-a v-case-b v-case-c)` を返す。
   - テスト対象はリテラル・算術・`let`/`let*`/`cond`・`stage-now`/`stage-later`・`letrec` 再帰（`fact`, `fib`）・ホットループ（名前付き `let`）を網羅する。
2. **Tower Collapse 構文完全消去アサーション**:
   - **Case-B 側**: `case-b-meta-tracing-jit-eval-with-stats` が出力する `optimized-traces`（`pe.scm` + `virtuals.scm` 適用後）を `case-c-ast-contains-symbol?` で走査し、`'eval-dispatch`, `'assq`, `'gfd-lookup-slot`, `'PUSH-CONST`, `'LOAD-VAR`, `'stage-now`, `'stage-later`, `'stage-lift`, `'%merge` が **0 件** であることを検証する。
   - **Case-C 側**: `case-c-offline-futamura-cogen-eval-with-stats` が出力する `residual-anf`（第 1 射影）および `lir-tree`（第 2 射影）の双方に対し、`case-c-verify-tower-collapse` が `#t`（禁止シンボル 0 件）であることを検証する。
3. **メタモルフィック等価変形検証**:
   - 任意の式 $e$ に対して以下の意味保存変換 $T_1, T_2, T_3$（および合成 $T_3 \circ T_2 \circ T_1$）を定義する：
     - $T_1$（算術恒等変換）: $e \mapsto (+ e\ 0)$ および $(* e\ 1)$
     - $T_2$（冗長 `let` 束縛挿入）: $e \mapsto (\text{let } ((\_\_\text{mtmp } 0))\ (+ e\ \_\_\text{mtmp}))$
     - $T_3$（死分岐挿入）: $e \mapsto (\text{if } (\text{stage-now } (< 1\ 2))\ e\ 0)$ および $(\text{if } \#\text{f } 999\ e)$
   - 元式 $p$ と変形後 $p'$ の双方に対して `run-quadruple-futamura-oracle` を実行し、全 4 系統の値が $p$ と $p'$ で完全に一致すること、かつ Case-C 第 1・第 2 射影が正規形・評価値において同値かつ死分岐・`stage-now` が残余化されないことを検証する。
4. **テストスイート新設 ＆ `Makefile` 統合**:
   - `ulisp/tests/test_quadruple_futamura_oracle.scm` を作成し、上記 1〜3 を自動検証する。
   - `ulisp/Makefile` に `test_quadruple_futamura_oracle` ターゲットを追加し、`lint_sexpr` 対象リストへ登録する。

---

## 6. 完了条件 / Success Criteria (DoD)
- [x] `run-quadruple-futamura-oracle` が `Now` / `Case-A` / `Case-B` / `Case-C` の全 4 系統において 100% 一致（`all-eq? = #t`）を返すこと。
- [x] Case-B 最適化後トレースおよび Case-C 残余 ANF / LIR の双方で Tower Collapse 構文完全消去（0 件）が PASS すること。
- [x] 算術恒等・冗長 `let`・死分岐のメタモルフィック等価変形テストが全件 PASS すること。
- [x] `make -C ulisp test_quadruple_futamura_oracle`（117/117 PASS）、`make -C ulisp lint_sexpr verify_zero_gauche`、および `make py_compile && make static_analysis` がすべてエラー 0 件で PASS すること。
- [x] 新設・変更した `.md` ファイルに絶対パス参照が 0 件であること。
