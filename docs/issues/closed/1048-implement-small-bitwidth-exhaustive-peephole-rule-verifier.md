---
ID: 1048
種別: Feature
優先度: High
ステータス: Closed (Done)
完了日: 2026-12-07
---

# [FEAT/ENH] ピープホール（Pass 133 / 143）＆ 命令選択規則の 4-bit / 8-bit 網羅等価性検証チェッカー (ID: 1048)

## 1. 概要 / Summary

Pass `133` ([133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm)) および Pass `143` ([143_backend_x86_peephole.scm](../../../ulisp/backend/143_backend_x86_peephole.scm)) の書き換え規則や命令選択パターンは数が限られる一方、1 件のフラグ破壊（`ZF`/`SF`/`OF`/`CF`）や符号拡張誤りがコンパイル結果全体へ波及するリスクが高い。

本 Issue（Phase T1）では、[lir_semantics.scm](../../../ulisp/lir/lir_semantics.scm) の `define-lir-op` 単一正本を $W \in \{4, 8\}$ ビット幅に縮退評価する純粋 Scheme 網羅検証チェッカーを実装し、各書換え規則の全入力組合せについて出力値・フラグ効果・`%poison`/`%ub` 精錬関係をミリ秒で全数検証する（必要に応じて 64-bit CI 検証用 SMT-LIB2 出力も接続可能とした）。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-42 §5, §8 (ULisp LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [Issue #997 (LIR 実行可能形式意味論 SSOT)](./997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [lir_semantics.scm](../../../ulisp/lir/lir_semantics.scm) — $W$-bit パラメータ化折返し・符号付解釈・演算意味論（`lir-sem-uW`, `lir-sem-sW`, `lir-sem-eval-op-w`）、`%poison`/`%ub` 単調精錬述語（`lir-sem-refines-w?`）、および検証規則レジストリ（`register-peephole-verif-rule!`, `get-registered-peephole-verif-rules`）追加
- [x] [peephole_exhaustive_verifier.scm](../../../ulisp/tools/peephole_exhaustive_verifier.scm)（新規） — 純粋 Scheme 網羅検証器（`verify-peephole-rule-w`, `verify-all-registered-peephole-rules`）、x86-64 フラグ状態 `(regs zf sf of cf)` マイクロ意味論、および 64-bit SMT-LIB2 (`QF_BV`) 出力器（`rewrite-rule->smt2`）
- [x] [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm) — ミドルエンドピープホール書換え規則 8 件（self-mov 除去、roundtrip-mov、加減乗恒等簡約、mul-2->add、xor-self->0、and-self）の宣言的検証スペック登録
- [x] [143_backend_x86_peephole.scm](../../../ulisp/backend/143_backend_x86_peephole.scm) — x86-64 フラグ感受性ピープホール規則 7 件（`zero-xor`, `cmp-zero-to-test`, `add-one-to-inc-no-cf`, `sub-one-to-dec-no-cf`, `redundant-movsxd-elim`, `mov-neg1-to-or`, `lea-add-preserve-flags`）の検証スペック接続
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm), [Makefile](../../../ulisp/Makefile) ＆ [test_peephole_exhaustive.scm](../../../ulisp/tests/test_peephole_exhaustive.scm)（新規） — API エクスポート、`BACKEND_PASSES` 組み込み、および `test_peephole_exhaustive`（**20/20 PASS**）

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **誤ったピープホール簡約（符号拡張欠落・シフト幅 UB・`CF` 非保存の `add`/`inc` 置換）によるサイレント誤コンパイル** | CWE-682 / CWE-190 | $W \in \{4, 8\}$ 全ビットパターン（`INT_MIN`, `-1`, `0`, `1`, `INT_MAX` 含む）で出力値とライブフラグマスク `(zf sf of cf)` を全数照合し、不一致時は最小具体反例 `(counterexample ...)` を返却して拒否する。 |
| **高アリティ規則での組み合わせ爆発による検証 DoS** | CWE-400 | 入力アリティに応じた組み合わせ総数上限 (`> 65536` で `(error budget-exceeded ...)` を返すフェイルクローズガード）を強制する。 |
| **`%poison` / `%ub` 精錬方向の逆転による未定義動作露出** | CWE-754 | `lir-sem-refines-w?` により `src = %ub => any dst ok`、`src = %poison => concrete or %poison`、`src = concrete => exact concrete` の単調精錬関係を厳格検査する。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1048-small-bitwidth-exhaustive-peephole-verifier`

1. **$W$-bit パラメータ化 LIR 意味論 ([lir_semantics.scm](../../../ulisp/lir/lir_semantics.scm))**
   - `lir-sem-uW` / `lir-sem-sW` / `lir-sem-eval-op-w` / `lir-sem-refines-w?` および `register-peephole-verif-rule!` を実装。
2. **x86-64 フラグ追跡マイクロ意味論 ([peephole_exhaustive_verifier.scm](../../../ulisp/tools/peephole_exhaustive_verifier.scm))**
   - `(regs zf sf of cf)` を追跡し、`add`/`sub` の `CF` 更新と `inc`/`dec` の `CF` 保存、`lea` の全フラグ保存、`xor`/`and`/`test` の `OF=0, CF=0` クリアを正確にモデル化。
3. **全数網羅検証エンジン ＆ 64-bit `QF_BV` SMT-LIB2 エクスポータ**
   - `verify-peephole-rule-w` / `verify-all-registered-peephole-rules` および `rewrite-rule->smt2` を実装。
4. **Pass 133 / Pass 143 接続 ＆ テスト ([test_peephole_exhaustive.scm](../../../ulisp/tests/test_peephole_exhaustive.scm))**
   - 登録済み 15 規則の $W=4, 8$ 100% PASS、および 4 種の意図的不健全規則（`CF` 破壊、`ZF` 破壊、符号拡張欠落、`concrete -> %poison` 逆精錬）と `arity=3, W=8` CWE-400 予算超過の検出を実証。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] [lir_semantics.scm](../../../ulisp/lir/lir_semantics.scm) が $W$-bit パラメータ化評価および `%poison`/`%ub` 精錬判定を提供していること
- [x] [peephole_exhaustive_verifier.scm](../../../ulisp/tools/peephole_exhaustive_verifier.scm) が Pass 133 / Pass 143 登録済み規則を $W \in \{4, 8\}$ でミリ秒単位で全数検証し、不健全規則に対して `CF`/`OF`/`ZF`/`SF` や符号拡張誤りを具体反例付きで検出すること
- [x] 64-bit SMT-LIB2 (`QF_BV`) 生成器が登録済み規則に対して有効な SMT 式を出力できること
- [x] `make -C ulisp lint_sexpr test_peephole_exhaustive check_scheme_no_diff` がすべて PASS すること

---

## 7. 検証結果 / Verification Results

| 検証項目 | コマンド | 結果 | 備考 |
| :--- | :--- | :--- | :--- |
| **S 式括弧バランス検査** | `make -C ulisp lint_sexpr` | **PASS** (343 files balanced) | 新設・変更含む全 343 ファイル正常 |
| **W-bit 網羅ピープホール検証** | `make -C ulisp test_peephole_exhaustive` | **20/20 PASS** | Pass 133+143 登録 15 規則が $W=4$ / $W=8$ 共に 100% PASS、4 種バグ規則の具体反例検出、`arity=3, W=8` CWE-400 予算拒否、`QF_BV` SMT-LIB2 出力確認 |
| **Scheme 非退行差分検証** | `make -C ulisp check_scheme_no_diff` | **PASS** (0 diff lines) | `baseline=ecbc9a2f8` に対し 2 スイート差分 0 |
