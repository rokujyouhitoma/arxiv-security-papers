---
ID: 1013
種別: Feature
優先度: High
ステータス: Closed (Done)
---

# [FEAT/ENH] DSN-33-43 Phase I5-1: インメモリ AOT/JIT コンパイル＋即実行（Compile-and-Go）型高速 Scheme インタプリタの実装 (ID: 1013)

## 1. 概要 / Summary
[DSN-33-43](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) §8.1・§9.2 に基づき、ULisp コンパイラのフロントエンド（リーダー・Pass 020 マクロ展開・脱糖・CP0・ANF・クロージャ変換）から LIR 生成・インメモリ x86-64 アセンブル（`144a_x86_assembler.scm`）・W^X 実行バッファ管理（`jit_buffer.scm`）・Canonical LIR VM / ネイティブ評価を直結し、外部プロセス起動（`as`/`ld`）や一時ファイル I/O を一切介さずに入力式・スクリプトをメモリ上で機械語化して即実行する **Compile-and-Go 型高速 Scheme インタプリタ／REPL エンジン** を実装する。

---

## 2. トレーサビリティ / Traceability
- **設計書**: [DSN-33-43 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§8.1, §9.1, §9.2, §9.4)
- **先行完了 Issue**:
  - [999](closed/999-implement-in-memory-compiler-pipeline-and-batch-test-runner.md)（インメモリコンパイラパイプライン ＆ `%ir-*` 構造化 IR）
  - [1006](closed/1006-implement-scheme-subset-interpreter-and-peg-grammar.md) 〜 [1011](closed/1011-verify-futamura-triad-security-defenses-and-sync-docs.md)（Phase I4 3 方式統合基盤完了）
- **並行比較対象**: [1014](1014-implement-aot-compiled-fast-bytecode-vm-scheme-interpreter.md)（Phase I5-2: AOT 化高速バイトコード VM 型 Scheme インタプリタ）

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [compile_and_go.scm](../../ulisp/driver/compile_and_go.scm)（新規作成: インメモリ Compile-and-Go エンジン・永続セッション・キャッシュ・統計 API）
- [x] [jit_buffer.scm](../../ulisp/jit/runtime/jit_buffer.scm)（`make-jit-buffer`, `jit-buffer-make-executable!`, `install-jit-machine-code!`, W^X 保護）
- [x] [144a_x86_assembler.scm](../../ulisp/backend/144a_x86_assembler.scm)（`assemble-x86-lines` による外部プロセスゼロ・インメモリ x86-64 機械語バイトベクタ生成）
- [x] [lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm)（`<lir-vm>` インメモリ即実行 ＆ Differential Testing オラクル）
- [x] [test_compile_and_go_interp.scm](../../ulisp/tests/test_compile_and_go_interp.scm)（新規作成: Compile-and-Go 単体・REPL セッション・W^X・キャッシュ・Differential 検証テスト）
- [x] [Makefile](../../ulisp/Makefile)（`test_compile_and_go_interp` ターゲット追加、`lint_sexpr` 対象登録）

---

## 4. セキュリティ脅威分析 ＆ 防御要件 / Security Threat Analysis & Mitigations
| 脅威 / CWE | リスク内容 | 防御機構 ＆ 上限パラメータ |
| :--- | :--- | :--- |
| **CWE-119 / CWE-787** (JIT バッファ溢れ・W^X 違反) | 過大な生成機械語によるバッファ破壊、または `WRITABLE` と `EXECUTABLE` の同時付与 | `jit_buffer.scm` の `*max-jit-buffer-size*` ($65,536$ B) を遵守し、`make-jit-buffer`（`WRITABLE`）$\to$ `jit-buffer-make-executable!`（`EXECUTABLE`）の厳格な W^X 遷移を保証する。 |
| **CWE-78** (外部シェル・サブプロセス注入) | 入力評価のたびに外部 `as`/`ld` やシェルを起動することによるコマンド注入リスク・遅延 | Zero Shell Invocation を徹底し、アセンブルは `144a_x86_assembler.scm` のインメモリ処理のみで完結させる。 |
| **CWE-400** (コンパイルキャッシュ爆発・無限ループ) | 悪意ある REPL 入力による無制限キャッシュ増殖または無限再帰 | セッションキャッシュ上限（最大 1,024 エントリ）および `<lir-vm>` 燃料上限（`*lir-vm-default-fuel*`）により決定論的に停止する。 |

---

## 5. 実装方針 / Implementation Plan
Target Branch: `feat/1013-in-memory-compile-and-go-scheme-interpreter`

1. **フロントエンド〜LIR インメモリコンパイルパイプライン直結 (`ulisp/driver/compile_and_go.scm`)**:
   - 入力 Scheme 式／トップレベルプログラムを受け取り、外部プロセス・一時ファイルなしで、マクロ展開（`expand-macros-in-forms`）$\to$ `rewrite-top-level` $\to$ `desugar-all` $\to$ `cp0-optimize` $\to$ `anf-all` $\to$ `closure-convert` $\to$ `generate-lir` をインメモリ実行する。
2. **インメモリ x86-64 機械語生成 ＆ W^X バッファ登録**:
   - LIR プログラムから `emit-x86-64`（または `emit-x86-64-lines` / `trace->x86-machine-code` 等価のインメモリ行生成）で x86-64 アセンブリ行を生成し、`assemble-x86-lines`（`144a_x86_assembler.scm`）でネイティブ機械語バイトベクタを得る。
   - 得られたバイトベクタを `install-jit-machine-code!`（`jit_buffer.scm`）へ登録し、W^X 状態が `EXECUTABLE` であることと `*max-jit-buffer-size*` 以下であることを保証する。
3. **永続セッション・キャッシュ・即実行 API の整備**:
   - `(cng-make-session)`：トップレベル定義（`define`, `set!`, `define-syntax`）・コンパイル済み機械語キャッシュ（最大 1,024 エントリ）・実行統計を保持するセッションを生成する。
   - `(cng-eval! session expr)` / `(cng-eval-program! session forms)` / `(cng-eval-with-stats session expr)`：同一 AST 再評価時のキャッシュヒット判定、x86-64 機械語サイズ計測（`code-bytes`）、W^X バッファ状態（`wx-status`）、および Canonical LIR VM（`<lir-vm>`）での安全なインメモリ即実行結果を返す。
4. **Differential Testing ＆ 性能計測互換**:
   - `Case-A`（`case-a-compositional-eval`）および `<lir-vm>` との 100% 結果一致を検証し、算術・`let`/`letrec`・クロージャ・`syntax-rules` マクロ・複数式 REPL セッション（状態引き継ぎ）を網羅する。
5. **テストスイート新設 ＆ `Makefile` 統合**:
   - `ulisp/tests/test_compile_and_go_interp.scm` を作成し、単一式評価・REPL セッション状態保持（`define`/`set!`/`define-syntax`）・インメモリ機械語バイトベクタ生成＆W^X 検証・キャッシュヒット＆CWE-400 上限・Differential 一致を自動検証する。
   - `ulisp/Makefile` に `test_compile_and_go_interp` ターゲットを追加し、`lint_sexpr` 対象へ `driver/compile_and_go.scm` と `tests/test_compile_and_go_interp.scm` を登録する。

---

## 6. 完了条件 / Success Criteria (DoD)
- [x] `ulisp/driver/compile_and_go.scm` が外部プロセス・一時ファイル I/O ゼロで Scheme 式をインメモリ LIR ＋ x86-64 機械語バイトベクタへ変換・W^X バッファ登録・即実行できること。
- [x] `cng-make-session` / `cng-eval!` / `cng-eval-program!` / `cng-eval-with-stats` がトップレベル `define`/`set!`/`define-syntax` および再帰・クロージャを正しく評価し、キャッシュヒットと統計を返すこと。
- [x] `make -C ulisp test_compile_and_go_interp` が全件 PASS すること（28/28 PASS）。
- [x] `make -C ulisp lint_sexpr verify_zero_gauche` および `make py_compile && make static_analysis` がエラー 0 件で PASS すること。
- [x] 新設・変更した `.md` ファイルに絶対パス参照が 0 件であること。
