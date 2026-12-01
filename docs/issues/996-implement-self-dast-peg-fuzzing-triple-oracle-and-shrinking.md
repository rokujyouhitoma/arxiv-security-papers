---
ID: 996
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] Self-DAST 品質ゲート：PEG 文法反転ファジング・真の 3 重差分オラクル（Now 評価 × LIR Shadow VM × Native ELF）接続・構造認識型 AST Shrinking の実装 (ID: 996)

## 1. 概要 / Summary
現行の [eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm) 内の `run-triple-differential-oracle` は、実際には「① Now 評価器」と「残余 ANF 評価」の 2 経路比較に留まっており、シャドウメモリ・厳格境界検査付き LIR Reference VM（②）や最適化後ネイティブ ELF 実行（③）と未接続である。また、既存 15 本の `.peg` 文法を反転利用する文法駆動ファザーおよび異常入力の自動最小化（Shrinking）も未整備である。

本 Issue では、PEG AST（[ast.scm](../../ulisp/peg/compiler/ast.scm)）をシード付き Fuel 上限付きで反転走査して境界入力・深層ネスト・不正バイト列・意味保存メタモルフィック変異を生成する `ulisp/peg/fuzzer.scm` を新設し、**① Now 辞書評価（参照意味論）・② LIR Reference VM（#962 シャドウメモリ + #964 `define-mem-check` + 命令 Fuel 上限）・③ ネイティブ x86-64 ELF（`-O0`/`-O2`）の真の 3 重差分オラクル** を接続する。さらに 1 ビットでも結果・終了コード・トラップ種別が食い違った際に最小再現ケースを自動抽出する構造認識型 Shrinker `ulisp/tests/shrinker.scm` を実装し、高速スモークゲート＋深層 `/goal` ファズの二層でサイレントバグを根絶する。

---

## 2. トレーサビリティ / Traceability
- 関連資料:
  - [DSN-33-21 (ステージ多相メタコンパイラ & 二村射影設計)](../designs/DSN-33-21-ulisp_stage_polymorphic_metacompiler_and_futamura_projection_architecture.md)
  - [DSN-33-24 (二村射影 Scheme インタプリタ合成設計)](../designs/DSN-33-24-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [943-verify-and-extend-lir-vm-as-checked-c99-interpreter.md](closed/943-verify-and-extend-lir-vm-as-checked-c99-interpreter.md)
  - [962-implement-lir-vm-shadow-memory-for-heap-oob-uaf-and-double-free.md](closed/962-implement-lir-vm-shadow-memory-for-heap-oob-uaf-and-double-free.md)
  - [964-unify-vm-and-sanitizer-checks-via-define-mem-check.md](closed/964-unify-vm-and-sanitizer-checks-via-define-mem-check.md)
  - [995-unify-modular-pure-bootstrap-and-elf-fixpoint-gate.md](995-unify-modular-pure-bootstrap-and-elf-fixpoint-gate.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [ ] `ulisp/peg/fuzzer.scm`（PEG 文法反転ジェネレータ＆メタモルフィック変異器の新設）
- [ ] `ulisp/tests/shrinker.scm`（構造認識型 AST / トークンデルタ Shrinker の新設）
- [ ] [ast.scm](../../ulisp/peg/compiler/ast.scm)
- [ ] [eval_in_language.scm](../../ulisp/compiler/eval_in_language.scm)
- [ ] [lir_interpreter.scm](../../ulisp/vm/lir_interpreter.scm)
- [ ] [test_stage_oracle.scm](../../ulisp/tests/test_stage_oracle.scm)
- [ ] [fuzz_lir_differential.scm](../../ulisp/tests/fuzz_lir_differential.scm)
- [ ] [peg_meta.peg](../../tools/grammars/peg_meta.peg)
- [ ] [c99.peg](../../tools/grammars/c99.peg)
- [ ] [cti_ql.peg](../../ulisp/workbench/examples/cti_ql.peg)

---

## 4. 実装方針 / Implementation Plan
Target Branch: `feat/996-implement-self-dast-peg-fuzzing-triple-oracle-and-shrinking`

1. （`polish-issue` 時に詳細設計を記入）

---

## 5. 完了条件 / Success Criteria (DoD)
- [ ] `ulisp/peg/fuzzer.scm` が `c99.peg` / `cti_ql.peg` / Scheme CST 等から決定論的シードかつ Fuel 上限付きで境界・深層ネスト・メタモルフィック入力を生成できること。
- [ ] `run-triple-differential-oracle` が ① Now 参照評価・② LIR Shadow VM・③ ネイティブ ELF 実行の 3 経路を実突合し、意図的に注入したサイレントバグおよび消去された境界チェックを 100% 検出すること。
- [ ] 不一致検出時に `ulisp/tests/shrinker.scm` が最小再現ケースを自動出力でき、`make -C ulisp test` の高速 DAST スモークゲート（0 クラッシュ・0 不一致）が PASS すること。
