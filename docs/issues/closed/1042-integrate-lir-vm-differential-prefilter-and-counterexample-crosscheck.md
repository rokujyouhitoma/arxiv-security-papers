---
ID: 1042
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] Reference VM (`lir_interpreter.scm`) 高速差分事前フィルタ ＆ 反例クロスチェック統合 (ID: 1042)

## 1. 概要 / Summary

記号実行（Phase F2）や純粋 Scheme ビットベクトル CDCL ソルバ（Phase F3）は厳密な反例・証明を与えられる一方、明らかに壊れた最適化候補（境界値 `0` / `-1` / `INT64_MIN` / `INT64_MAX` 等で出力やメモリが即座に食い違うパッチ）を毎回記号実行＋SAT ソルバへ投入すると探索スループットが低下する。また、ソルバや正規化器の実装バグによって実際には等価な入力が「反例」として誤報告されるリスク（False Positive Counterexample）を防ぐため、Ground Truth である Reference VM 上で反例を実測再現確認する仕組みが不可欠である。

本 Issue（Phase F5）では、[lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm) 上で境界値＋決定論的 PRNG 入力をミリ秒級で差分評価する事前フィルタ（[prefilter.scm](../../../ulisp/axiom/equiv/prefilter.scm)）と、Phase F3 ソルバが生成した反例を Reference VM で自動再現検証するクロスチェック機構を統合し、あわせて TCB カーネル自体の健全性（`kernel.scm` が受理した組が VM 上でも一致すること）の継続ファジング検証フックを整備した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-46 §4, §5.1 (ULisp コンパイラ内蔵証明検証器アーキテクチャ設計書)](../../designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md)
  - [DSN-33-42 (LIR 実行可能形式意味論・参照 VM・翻訳検証)](../../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [Issue #1038 (Phase F1: TCB 分離 ＆ define-obs-spec)](./1038-split-proof-verifier-tcb-kernel-and-add-define-obs-spec.md)
  - [Issue #1039 (Phase F2: マルチ Matching Points ＆ ガード付き投機フォールバック検証)](./1039-implement-multi-matching-points-and-guarded-fallback-simulation.md)
  - [Issue #1040 (Phase F3: BV/CDCL ソルバ ＆ 具体反例生成)](./1040-implement-pure-scheme-bv-cdcl-solver-and-counterexample-gen.md)
  - [Issue #1041 (Phase F4: L_lir_core ABI 構造安全 ＆ 定数時間性検査)](./1041-implement-abi-safety-and-constant-time-security-checker.md)
  - [Issue #1043 (Phase F6: プロファイラ連動検証済み LIR パッチ適用パイプライン)](../1043-build-profiler-driven-verified-lir-patch-superopt-pipeline.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [prefilter.scm](../../../ulisp/axiom/equiv/prefilter.scm)（新規・非 TCB） — 事前条件準拠の境界値・決定論的 PRNG テストベクタ生成、$c_L$ vs $c_R$ 高速差分実行（[obs_spec.scm](../../../ulisp/axiom/equiv/obs_spec.scm) 準拠比較）、[bv_solver.scm](../../../ulisp/axiom/equiv/bv_solver.scm) 反例モデルの Reference VM 再現クロスチェック、[kernel.scm](../../../ulisp/axiom/equiv/kernel.scm) 受理ペア健全性ファジング検証
- [x] [lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm) — `make-lir-vm-with-size`, `lir-vm-load!`, `lir-vm-run!`, `set-lir-vm-tracer!`, `vm-mem-trace` 経由の観測スナップショット連携（命令意味論の非改変）
- [x] [proof_verifier.scm](../../../ulisp/compiler/proof_verifier.scm) — `AXIOM-INTERNAL-SPURIOUS-CEX` (CWE-754) SAST ルール登録
- [x] [Makefile](../../../ulisp/Makefile) — `test_axiom_prefilter` ターゲット登録（`lint_sexpr` 含め連携）
- [x] [test_axiom_prefilter.scm](../../../ulisp/tests/test_axiom_prefilter.scm)（新規） — 誤最適化ミリ秒棄却、BV 反例 VM 再現検証、疑似偽陽性反例に対する `AXIOM-INTERNAL-SPURIOUS-CEX` 検知、および非 TCB 隔離確認テスト

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **事前フィルタを証明と誤認することによる未検証パッチ通過** | CWE-693 | `prefilter.scm` を **TCB 外（NON-TCB）** に厳密隔離し、`*proof-seal-cap*` / 封緘関数への参照を 0 件に維持。 |
| **未信頼候補 $c_R$ の無限ループによる事前フィルタハング** | CWE-400 / CWE-835 | `axiom-vm-exec-snapshot` に固定燃料上限（デフォルト 5,000 ステップ）を設定し、右辺のみタイムアウトした場合は即時 `target-diverged` 棄却とする。 |
| **ソルバ反例の偽陽性による探索ループ空転・誤学習** | CWE-754 | Phase F3 反例を `axiom-vm-crosscheck-cex` で実測再実行し、VM 上で完全一致してしまう場合は `AXIOM-INTERNAL-SPURIOUS-CEX` を発報。 |
| **再現性のない乱数ファジングによるデバッグ不能化** | CWE-330 | 入力生成に固定シード可能な決定論的 64-bit LCG を使用し、不一致検出時はシードとベクタを出力。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1042-lir-vm-differential-prefilter-and-crosscheck`

1. **観測スナップショット連携 (`lir_interpreter.scm` 活用・意味論非改変)**
   - `make-lir-vm-with-size` (256KB) 上で `outs` レジスタ、Callee-saved 復元確認、スクラッチフレーム `[-frame-bytes, 0)` 外の最終メモリ写像（アドレス昇順・重複統合）、`set-lir-vm-tracer!` 経由 `%c-call` / `%syscall` トレースを抽出。
2. **`ulisp/axiom/equiv/prefilter.scm` — 高速差分事前フィルタ (`axiom-vm-prefilter`)**
   - 事前条件 S 式（`<=u`/`<u`/`>=u`/`<=s`/`aligned?`/`non-overlapping?`/`=`）準拠の境界値＋決定論的 PRNG ベクタ生成器と高速差分実行を実装。
3. **Phase F3 反例クロスチェッカー (`axiom-vm-crosscheck-cex`) ＆ TCB 健全性フック (`axiom-fuzz-check-accepted-pair`)**
   - `(cex-confirmed ...)` / `(cex-spurious 'AXIOM-INTERNAL-SPURIOUS-CEX ...)` 分類と、受理ペアの事後ファジング検証を提供。
4. **`ulisp/Makefile` ＆ テスト (`ulisp/tests/test_axiom_prefilter.scm`)**
   - `test_axiom_prefilter` で全パス・拒否・偽反例検出・無限ループ燃料停止を検証。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `ulisp/axiom/equiv/prefilter.scm` が実装され、境界値＋決定論的 PRNG ベクタで誤最適化を `lir_interpreter.scm` 上で事前棄却できること
- [x] Phase F3 (`bv_solver.scm`) の具体反例モデルを `lir_interpreter.scm` で再現実行する `axiom-vm-crosscheck-cex` が実装され、真の反例を 100% 確認し、偽反例を `AXIOM-INTERNAL-SPURIOUS-CEX` として検出できること
- [x] `prefilter.scm` が非 TCB（`*proof-seal-cap*` への参照 0 件）に保たれ、無限ループ候補も燃料制限で安全停止すること
- [x] `make -C ulisp lint_sexpr test_axiom_prefilter test_axiom_bv_solver test_proof_equiv_v2 check_scheme_no_diff` がすべて PASS すること

---

## 7. 検証結果 / Verification Results

| 検証項目 | 結果 | 備考 |
| :--- | :--- | :--- |
| `make -C ulisp lint_sexpr` | PASS | 全 338 ファイル S 式括弧バランス検証 |
| `make -C ulisp test_axiom_prefilter` | **23/23 PASS** | 境界値・PRNG 決定性・無限ループ燃料停止・BV 反例再現・偽反例検出・事後健全性フック |
| `make -C ulisp test_axiom_security_check` | **48/48 PASS** | Phase F4 セキュリティ検査回帰なし |
| `make -C ulisp test_axiom_bv_solver` | **21/21 PASS** | Phase F3 BV CDCL 反例回帰なし |
| `make -C ulisp test_axiom_kernel` | **42/42 PASS** | Phase F1 TCB カーネル回帰なし |
| `make -C ulisp test_proof_equiv_v2` | **20/20 PASS** | Proof Verifier v2 回帰なし |
| `make -C ulisp check_scheme_no_diff` | PASS | `0 diff lines` (Scheme モード無影響) |
| NON-TCB 境界監査 (`prefilter.scm`) | PASS | `proof-seal-cap` / `proof-make-seal` / `axiom-equiv-seal` 参照 0 件 |
