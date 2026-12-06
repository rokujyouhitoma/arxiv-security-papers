---
ID: 977
種別: Feature
優先度: High
ステータス: Open (In Progress)
---

# [FEAT/ENH] 投機的ループ・アンチェック化（Loop Unswitching / 型タグ検査・配列境界チェックのループ外巻き上げ）の実装 (ID: 977)

## 1. 概要 / Summary

ホットループ内部で反復ごとに実行される型タグ検査（`emit-lir-bin-tag-check!`）や配列・ベクタ境界チェック（Scheme `vector-ref` および C99 `--sanitize-bounds`）をループ手前へ 1 回だけ持ち出し、チェックを完全に排除した高速パスとフォールバックパスへ分岐させる Loop Unswitching / Bounds Check Elimination (BCE) パスを実装する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [Issue #976](closed/976-implement-ssa-loop-analysis-and-licm-pass.md)
  - [Issue #930](closed/930-implement-c99-bounds-checking-sanitizer-mode.md)
  - [Issue #994](closed/994-implement-ulisp-proof-dsl-totality-theorems-and-bce.md)
  - [BASELINE.md](../../ulisp/benchmarks/BASELINE.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [128_lir_branch_fusion.scm](../../ulisp/lir/128_lir_branch_fusion.scm)
- [ ] [129_lir_primitives.scm](../../ulisp/lir/129_lir_primitives.scm)
- [ ] [132_lir_braun_ssa.scm](../../ulisp/lir/132_lir_braun_ssa.scm)
- [ ] [pass_manager.scm](../../ulisp/compiler/pass_manager.scm)
- [ ] [proof_verifier.scm](../../ulisp/compiler/proof_verifier.scm)
- [ ] [test_loop_unswitch_bce.scm](../../ulisp/tests/test_loop_unswitch_bce.scm) (新規テスト)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/977-loop-unswitching-and-bce`

1. **ループ不変条件・誘導変数レンジの解析基盤 (`132_lir_braun_ssa.scm`, `pass_manager.scm`)**:
   - `'loop-info`（`braun-detect-natural-loops`）および `mir-ssa-licm-optimize` の解析基盤を活用し、自然ループ内で参照されるループ不変な型タグ検査・ベクタ/配列長・定数境界条件を抽出する。
   - 基本帰納変数 `i = init + step * k` の単調性および上限・下限レンジ（オーバーフローなし条件を含む）を `L_mir_ssa` 上で導出する。
2. **投機的 Loop Unswitching パス (`132_lir_braun_ssa.scm`, `pass_manager.scm`)**:
   - ループ内にループ不変条件（型タグ判定や配列長 `0 <= N <= len` 判定）が存在する場合、ループ手前に一括ガード判定を挿入し、条件成立時にチェックを完全削除した **Fast Path ループ**、不成立時に元の検査を維持する **Slow Path ループ** へクローン分岐する。
   - コードサイズ爆発（Code Bloat）を防ぐため、対象ループの命令数上限およびネスト深度ガードを設ける。
3. **Bounds Check Elimination (BCE) (`128_lir_branch_fusion.scm`, `129_lir_primitives.scm`, `132_lir_braun_ssa.scm`, `proof_verifier.scm`)**:
   - Scheme の `vector-ref` / `vector-set!` / `bytevector-u8-ref` および C99 `--sanitize-bounds` が生成する境界検査ブロックについて、誘導変数レンジと不変長（または Issue #994 Proof DSL で証明済みの制約）からチェックが恒真と証明できる場合、ループ内部の境界検査分岐を除去する。
   - Pass Manager へ宣言的パスとして登録し、`:requires '(cfg-dominators loop-info)`・`:invalidates '(cfg-dominators loop-info variable-liveness)` を設定する。
4. **セキュリティ・健全性不変条件（Security & Soundness Invariants）**:
   - 符号付き整数オーバーフローによるラップアラウンド（`i + step` が負値へ折り返すケース）や、ループ内メモリ書込みによる配列長・ベクタ長のエイリアシング変更の可能性がある場合は、絶対に BCE / Unswitching を行わない。
   - 境界外アクセス／型エラー時は必ず Slow Path（または明示的トラップ）へフォールバックし、R7RS 例外・C99 サニタイザのセキュリティ検知能力を 100% 維持する。
5. **検証テスト (`test_loop_unswitch_bce.scm`)**:
   - `vector-ref` 走査ループ・C99 `--sanitize-bounds` 配列ループでの境界チェック削減、境界外アクセス時の正しいエラー送出、およびラップアラウンド境界値での誤削除防止テストを追加する。

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] ホットループ内の重複型タグ検査・境界チェックがループ外へ巻き上げ・消去されること
- [ ] 境界外アクセス・型不一致・整数オーバーフロー境界値において安全性（エラー/トラップ検知）が損なわれないこと
- [ ] Vector 走査および `--sanitize-bounds` 有効時ベンチマークの高速化が確認されること
- [ ] 以下の検証がすべて PASS すること：
  - `make -C ulisp test_c99_bounds_sanitizer test_proof_dsl test_pass_vm_tv`
  - `make -C ulisp -j4 test_fast`
  - `make -C ulisp test_lint_sexpr && make format && make static_analysis`
