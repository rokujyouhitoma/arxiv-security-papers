---
ID: 1008
種別: Feature
優先度: High
ステータス: Closed (Done)
---

# [FEAT/ENH] DSN-33-43 Phase I4-3: ケースB 内因的メタトレーシング JIT 付き Scheme インタプリタ統合および bin/ulisp-jit E2E 実証 (ID: 1008)

## 1. 概要 / Summary
[DSN-33-43](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) §4 に基づき、`auto_instrument.scm` による自動 `jit-merge-point!` 注入から、`pe.scm` によるオンライン第1二村射影（トレース部分評価）・`virtuals.scm` による仮想オブジェクト縮退・`deopt.scm` による無損失 Deopt 復帰までを一気通貫で駆動する **`case-b-meta-tracing-jit-eval`** を実装し、ULisp AOT ビルドによるスタンドアロン JIT インタプリタ（`bin/ulisp-jit`）の E2E 動作およびケース A（`case-a-compositional-eval`）との結果一致を実証する。

---

## 2. トレーサビリティ / Traceability
- **設計書**: [DSN-33-43 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§4.1, §4.2, §4.3, §4.4, §7, §8.1, §8.2)
- **JIT 基盤仕様**: [DSN-33-23 ULisp 内因的メタトレーシング JIT アーキテクチャ包括設計書](../designs/DSN-33-23-ulisp_endogenous_meta_tracing_jit_architecture.md)
- **先行完了 Issue**:
  - [1006](closed/1006-implement-scheme-subset-interpreter-and-peg-grammar.md)（`ulisp/workbench/scheme_interp.scm` ステージ多相・FrameDescriptor 対応 Scheme サブセット評価器）
  - [1007](closed/1007-integrate-case-a-compositional-scheme-interpreter.md)（ケース A `case-a-compositional-eval` 統合）

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [annotations.scm](../../ulisp/jit/core/annotations.scm) (`%jit-merge-point-runtime`, `%jit-guard-type-runtime`, `jit-compiled?`, `jit-reset!`)
- [x] [auto_instrument.scm](../../ulisp/jit/tracer/auto_instrument.scm) (`auto-instrument-form`, `auto-instrument-forms`)
- [x] [pe.scm](../../ulisp/jit/optimizer/pe.scm) (`optimize-trace-pe`, 支配ガード除去・定数畳み込み)
- [x] [virtuals.scm](../../ulisp/jit/optimizer/virtuals.scm) (`optimize-trace-virtuals`, `optimize-trace-full`)
- [x] [deopt.scm](../../ulisp/jit/runtime/deopt.scm) (`make-deopt-snapshot`, `restore-interpreter-frame`, `trigger-guard-deopt!`)
- [x] [jit_buffer.scm](../../ulisp/jit/runtime/jit_buffer.scm) (`make-jit-buffer`, W^X メモリ保護)
- [x] [jit.scm](../../ulisp/driver/jit.scm) (`*tracer-hot-threshold*`, `tracer-reset!`, `finish-recording!`, スタンドアロン `bin/ulisp-jit` ドライバ)
- [x] [scheme_interp.scm](../../ulisp/workbench/scheme_interp.scm) (`case-b-meta-tracing-jit-eval` エントリおよび自動計装済み評価ループ統合)
- [x] [case_b_eval.scm](../../ulisp/jit/case_b_eval.scm)（新規作成: ケース B 統合評価器）
- [x] [test_case_b_meta_tracing_jit_eval.scm](../../ulisp/tests/test_case_b_meta_tracing_jit_eval.scm)（新規作成: ケース B 単体・E2E・Deopt・CWE-400 検証テスト）
- [x] [Makefile](../../ulisp/Makefile)（`test_case_b_meta_tracing_jit_eval` ターゲット追加、`lint_sexpr` 対象登録、`ulisp_jit_combined.scm` 依存更新）

---

## 4. セキュリティ脅威分析 ＆ 防御要件 / Security Threat Analysis & Mitigations
`DSN-33-43` §7 に従い、ケース B メタトレーシング JIT 経路に対して以下の脅威・不変条件を強制する：

| 脅威 / CWE | リスク内容 | 防御機構 ＆ 上限パラメータ |
| :--- | :--- | :--- |
| **CWE-400** (リソース枯渇 / 無限トレース) | ループ非収束や過度な分岐展開によるトレースバッファ溢れ・OOM | トレース長上限 `*jit-max-trace-length*` ($1,000$) およびガード数上限 `*jit-max-guard-count*` ($256$) 超過時に `tracer-reset!` で安全中断し、ベースライン評価へフォールバックする。 |
| **CWE-119 / CWE-787** (メモリ破壊・コード注入) | JIT バッファへの書込み可能・実行可能権限の同時付与 | `jit_buffer.scm` の W^X 保護を厳守し、`PROT_WRITE \| PROT_EXEC` の同時許可を禁止する（書込後に `mprotect` で実行専用へ切替）。 |
| **CWE-617** (投機失敗による不正停止・状態破損) | `%jit-guard-type-runtime` 違反時のクラッシュまたは仮想化オブジェクト欠損 | `deopt.scm` の `make-deopt-snapshot` / `restore-interpreter-frame` / `trigger-guard-deopt!` により、失敗継続 `fail-k` から 1 ビットの欠落もなくベースライン評価へ復帰する（再発時は `deopt-blacklist-trace!` でブラックリスト化）。 |

---

## 5. 実装方針 / Implementation Plan
Target Branch: `feat/1008-integrate-case-b-meta-tracing-jit-scheme-interpreter`

1. **自動ループ計装 (`auto_instrument.scm`) と Scheme 評価器の接続**:
   - `scheme_interp.scm` の評価ループおよびゲスト Scheme プログラムの AST（名前付き `let`、`letrec` 末尾再帰）に対し、`auto-instrument-form` / `auto-instrument-forms` を適用して `jit-merge-point!` と状態キャプチャ `state-env` を自動注入する経路を整備する。
2. **3 状態オートマトンとオンライン第 1 二村射影 (`pe.scm` / `virtuals.scm`) の駆動**:
   - `*tracer-hot-threshold*`（デフォルト 3 回）到達時に `IDLE` $\to$ `RECORDING` へ遷移させ、バックエッジ再到達（`finish-recording!`）で `%trace-loop` S 式を確定する。
   - 確定したトレースに対し `optimize-trace-pe`（ディスパッチ分岐の蒸発・支配ガード除去・定数畳み込み）および `optimize-trace-full`（`virtuals.scm` による非エスケープペア・環境の仮想オブジェクト縮退）を適用し、`make-jit-buffer` 経由で `COMPILED` 状態へ遷移させる。
   - 記録中にトレース長 $> 1,000$ またはガード数 $> 256$ を検知した場合は即座に `tracer-reset!` を呼び出して `IDLE` へ戻す（CWE-400 防御）。
3. **投機的型ガード (`jit-guard-type!`) と無損失 Deopt 復帰 (`deopt.scm`) の配線**:
   - 記録中・実行中に型仮定（例：`fixnum`）が崩れるケース（ループ途中で `fixnum` から浮動小数点・文字列・ペア等へ型変化する入力）について、`register-deopt-snapshot!` で仮想オブジェクトを再実体化（`rematerialize-virtuals`）可能なスナップショットを登録し、`%jit-guard-type-runtime` 失敗時に `trigger-guard-deopt!` $\to$ `restore-interpreter-frame` でベースライン評価へシームレスに復帰・完走させる。
4. **`case-b-meta-tracing-jit-eval` API 統合と `bin/ulisp-jit` E2E 検証**:
   - `ulisp/workbench/scheme_interp.scm`（または `ulisp/driver/jit.scm` と連携した共通ドライバ）に `case-b-meta-tracing-jit-eval`（`(expr [env])` を受け取り、自動計装＋メタトレーシング JIT 評価結果を返す）を提供する。
   - `make -C ulisp bin/ulisp-jit` でスタンドアロンネイティブ ELF バイナリをビルドし、Scheme プログラムを直接実行して正しく評価値が返ることを確認する。
5. **回帰テストスイートおよび `Makefile` 統合**:
   - `ulisp/tests/test_case_b_meta_tracing_jit_eval.scm` を新設し、以下を自動検証する：
     1. ホットループ検知（`IDLE` $\to$ `RECORDING` $\to$ `COMPILED`）および `optimize-trace-pe` / `optimize-trace-full` による残余トレース最適化（冗長ディスパッチ・ガード消去）。
     2. 途中での型変化による投機失敗時の `trigger-guard-deopt!` 無損失復帰と計算結果の正確性。
     3. `*jit-max-trace-length*` ($1,000$) / `*jit-max-guard-count*` ($256$) 超過時の `tracer-reset!` 安全停止（CWE-400）。
     4. `case-a-compositional-eval`（ケース A）との複数プログラムにおける評価結果 100% 一致。
   - `ulisp/Makefile` に `test_case_b_meta_tracing_jit_eval` ターゲットを追加し、`lint_sexpr` チェック対象リストへ登録する。

---

## 6. 完了条件 / Success Criteria (DoD)
- [x] `case-b-meta-tracing-jit-eval` が `auto_instrument.scm` $\to$ 3 状態トレーサ $\to$ `pe.scm` / `virtuals.scm` $\to$ `deopt.scm` / `jit_buffer.scm` を一気通貫で駆動すること。
- [x] `make -C ulisp test_case_b_meta_tracing_jit_eval` が全テスト（ループ JIT 最適化、Deopt 無損失復帰、CWE-400 上限停止、ケース A との結果一致）PASS すること（32/32 PASS）。
- [x] `make -C ulisp bin/ulisp-jit && make -C ulisp run_jit` が正常終了し、スタンドアロン `bin/ulisp-jit` の E2E 動作が確認できること（`Result: 45`, `Dispatched Native JIT Loops: 8`, `fact 5 = 120`）。
- [x] `make -C ulisp lint_sexpr verify_zero_gauche` および `make py_compile && make static_analysis` がエラー 0 件で PASS すること。
- [x] 新設・変更した `.md` ファイルに絶対パス参照が 0 件であること。
