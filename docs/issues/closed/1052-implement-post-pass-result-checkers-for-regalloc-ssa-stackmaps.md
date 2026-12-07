---
ID: 1052
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-07
---

# [FEAT/ENH] 複雑アルゴリズム O(V+E) 事後チェッカー 3 点セット (Regalloc / Braun SSA / GC Stackmap) (ID: 1052)

## 1. 概要 / Summary

[132_lir_braun_ssa.scm](../../../ulisp/lir/132_lir_braun_ssa.scm)（Braun SSA 構築）、レジスタ割り付け／コアレシング（[133c_lir_regalloc.scm](../../../ulisp/lir/133c_lir_regalloc.scm)）、および [131_lir_safepoint.scm](../../../ulisp/lir/131_lir_safepoint.scm)（GC スタックマップ生成）はアルゴリズム自体を形式証明するコストが高いため、Rideau & Leroy (CC 2010) 方式にならい、変換後の IR/CFG 出力が満たすべき不変条件だけを $O(V+E)$ で検査する **軽量事後チェッカー（Result Checkers）** を組み込むことが最も費用対効果が高い。

本 Issue（Phase T5）では、`verify-ssa-dominance-and-phis`（狭義支配・$\phi$/ブロック引数整合検査）、`verify-regalloc-equivalence`（各使用地点での物理レジスタ／スタックスロット値一致＋ABI/ライトバリア非破壊検査）、および `verify-safepoint-stackmaps`（全セーフポイント生存管理ポインタ包含検査）の 3 点セットを実装し、[lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm) へ統合する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-42 §7, §8 (ULisp LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [Issue #990 (大域 SSA レジスタ割付 ＆ XMM 昇格)](990-reduce-c99-rsp-accesses-by-80-percent-via-global-ssa-and-xmm-regalloc.md)
  - [Issue #992 (Lua 5.4.7 GCC -O2 最適化基盤)](992-beat-gcc-execution-speed-on-lua-547-workloads.md)

---

## 3. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **レジスタ割付バグによるサイレント値破壊・誤最適化** | CWE-682 | 割付前後ペアに対し命令ごとの記号位置マップ（vreg → preg/slot）を追跡し、上書き・ABI 破壊があれば即座にコンパイラ検証エラーとして停止する。 |
| **GC スタックマップ漏れによるヒープポインタ解放後参照 (UAF)** | CWE-416 / CWE-825 | 全 `%safepoint` で生存中の管理ポインタ集合を逆向きデータフロー解析し、`compute-stackmap-bitmap` に 1 ビットでも欠落があればコンパイル拒否する。 |
| **チェッカー計算量爆発によるコンパイル時間劣化 (DoS)** | CWE-400 | 3 チェッカーすべてを CFG 頂点数 $V$・辺数 $E$ に対し $O(V+E)$（あるいはビットベクタ線形走査）に収め、大型関数（Lua 等）でも高速完了させる。 |

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm) — `verify-ssa-dominance-and-phis`, `verify-regalloc-equivalence`, `verify-safepoint-stackmaps`, `verify-post-pass-invariants` 実装
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm) — `verify-ssa-dominance-and-phis` 等 8 シンボルのエクスポート追加
- [x] [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm) — `post-pass-checkers-enabled?` / `enable-post-pass-checkers!` / `disable-post-pass-checkers!` / `register-post-pass-checkers-hook!` および `finalize-pass-output` からの事後検証フック統合
- [x] [test_post_pass_checkers.scm](../../../ulisp/tests/test_post_pass_checkers.scm) — 正例・意図的バグ注入（負例）・100 ブロック $O(V+E)$ スケールテストスイート（32 テスト）
- [x] [Makefile](../../../ulisp/Makefile) — `test_post_pass_checkers` ターゲット追加および `lint_sexpr` 連携

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1052-post-pass-result-checkers-regalloc-ssa-stackmaps`

1. **`verify-ssa-dominance-and-phis` 実装 ([lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm))**
   - 任意 CFG に対する Cooper-Harvey-Kennedy 反復（$O(V+E)$ 規模）で支配木を算出。
   - 全ブロック・命令の SSA 不変条件（単一定義、すべての仮想レジスタ使用が定義ブロックに狭義支配またはブロック内先定義されていること、全 `%jmp` / `%br` 辺の実引数が遷移先 `%block` 仮引数数・型と一致すること）を検査する。
2. **`verify-regalloc-equivalence` 実装 ([lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm))**
   - Rideau & Leroy (CC 2010) 型の抽象位置マップ（`vreg -> 物理レジスタ | スタックスロット`）を用いて、割付前 (`L_mir_ssa` / 割付前 `L_lir`) と割付後 (`133c_lir_regalloc.scm` 適用後) の各ブロック・制御フロー辺を検査。
   - 各使用地点での値保存、caller-saved 越え生存値の退避、callee-saved 復元、および `%sp/%rsp`・write-barrier / GC タグ演算の非破壊を検証する。
3. **`verify-safepoint-stackmaps` 実装 ([lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm))**
   - Managed LIR / `%safepoint` 近傍で後退生存解析を実行し、セーフポイントを越えて生存するすべてのヒープ参照（ポインタ値スロット／レジスタ）が `compute-stackmap-bitmap`（[131_lir_safepoint.scm](../../../ulisp/lir/131_lir_safepoint.scm)）の出力ビットマップに漏れなく登録されていることを検査する。
4. **パイプライン統合 ＆ 故障注入テスト ([test_post_pass_checkers.scm](../../../ulisp/tests/test_post_pass_checkers.scm), [Makefile](../../../ulisp/Makefile))**
   - [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm) から 3 チェッカーを起動可能にし（デフォルト無効、オプトイン有効化）、既存コンパイル・Lua/Scheme ビルドで偽陽性 0 件を確認する。
   - 正例テストに加え、意図的に「非支配使用」「ブロック引数数不一致」「レジスタ上書き破壊」「スタックマップ 1 ビット欠落」を注入する負例テストを含む [test_post_pass_checkers.scm](../../../ulisp/tests/test_post_pass_checkers.scm) を作成し、`make -C ulisp verify_zero_gauche test_post_pass_checkers test_lir test_lir_verifier lint_sexpr check_scheme_no_diff` の全 PASS を確認する。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `verify-ssa-dominance-and-phis` / `verify-regalloc-equivalence` / `verify-safepoint-stackmaps` の 3 点セットが [lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm) に実装され $O(V+E)$ で動作すること
- [x] 意図的に注入した 4 種の欠陥（非支配使用・辺引数不一致・レジスタ上書き・スタックマップ漏れ）がすべて検査エラーとして検出され、正例では 100% PASS すること
- [x] `make -C ulisp verify_zero_gauche test_post_pass_checkers test_lir test_lir_verifier lint_sexpr check_scheme_no_diff` がすべて PASS すること

---

## 7. 検証結果 / Verification Results

コマンド `make -C ulisp verify_zero_gauche test_post_pass_checkers test_lir test_lir_verifier lint_sexpr check_scheme_no_diff` を実行し、全ターゲットが終了コード 0 で完了した:

- `verify_zero_gauche`: `[PASS] Zero Gauche dependency check passed.`
- `test_post_pass_checkers`: `Total Tests: 32, Passed: 32, Failed: 0`（正例・負例・100 ブロック $O(V+E)$ スケール・フックトグル全通過）
- `test_lir`: `[RESULT] Pass 130 (Block Arguments SSA & Braun LIR): 25 passed (Total: 25)`
- `test_lir_verifier`: `All Canonical LIR Verifier Tests PASSED: 62/62`
- `lint_sexpr`: `381 file(s)` および `96 file(s)` すべて括弧バランス PASS
- `check_scheme_no_diff`: `[PASS] check_scheme_no_diff: 0 diff lines across 2 Scheme suites (baseline=7f0ca0111).`
