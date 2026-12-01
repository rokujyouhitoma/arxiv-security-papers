---
ID: 989
種別: Bug
優先度: High
ステータス: Closed
---

# [BUG/SEC] Scheme LIR ヒープ %store / %atomic-cas! ライトバリアのレジスタ破壊メタデータ欠落および C99 専用最適化ゲート（test_call_cc type-error）の恒久修正 (ID: 989)

## 1. 概要 / Summary
`ulisp/lir/133_lir_peephole.scm` に C99 向けの積極的なレジスタ・スタック最適化を追加した際、`lir-fwd-kill-by-inst` および `lir-regalloc-global-callfree` のバックエッジ延長ロジックが Scheme LIR 実行時（`*lir-c99-mode*` が `#f`）にも適用され、`make -C ulisp test_call_cc` の Test 5（`dynamic-wind Re-entry Rewinding`）で `*** ERROR: unhandled exception: type-error` が発生した。

`add0f188d` で `*lir-c99-mode*` によるゲートと実在しない命令名 `%store-wb` の暫定バリア登録を入れたが、コードベース精査の結果、真の欠陥は **`ulisp/compiler/nanopass_meta.scm` における Scheme LIR ライトバリア付き命令（`%store` on `%rdx`, `%atomic-cas!`, `%managed-write-barrier`）のレジスタ破壊・メモリバリア契約欠落** および **Scheme `call/cc` 再突入 CFG に対するバックエッジ安全保護と回帰テストの未整備** にあることが判明した。本 Issue でメタデータ契約を実コード生成（[140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm) / [131_lower_managed_dialect.scm](../../../ulisp/lir/131_lower_managed_dialect.scm)）と完全同期させ、暫定表記を整理・回帰テストを追加する。

### 再現手順 / Steps to Reproduce
1. `add0f188d` 直前のリビジョンで `make -C ulisp bootstrap && make -C ulisp test_call_cc` を実行する。
2. Test 5（`--- Test 5: dynamic-wind Re-entry Rewinding ---`）において `*** ERROR: unhandled exception: type-error`（exit 1）で失敗する。

### 再現環境 / Environment
- OS / Env: Linux x86-64（`ulisp-boot` による Scheme LIR コンパイル経路）
- File: `ulisp/compiler/nanopass_meta.scm`, `ulisp/lir/133_lir_peephole.scm`, `ulisp/backend/140a_x86_isel.scm`, `ulisp/lir/131_lower_managed_dialect.scm`

---

## 2. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [nanopass_meta.scm](../../../ulisp/compiler/nanopass_meta.scm) — `lir-inst-defines-reg?`（L3521–L3605）および `lir-inst-memory-barrier?`（L3606–L3617）へ `%store`（`%rdx` ライトバリア経路）・`%atomic-cas!`・`%managed-write-barrier` の正確な破壊・バリア定義を追加
- [x] [140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm) — `%atomic-cas!`（L605–L615）および `%store`（L639–L663）が実際に展開する `lea rdx, ...` / `mov r10, rax` / `mov rax, ...` / `call ulisp_gc_write_barrier` の契約参照元（契約同期先）
- [x] [131_lower_managed_dialect.scm](../../../ulisp/lir/131_lower_managed_dialect.scm) — `%managed-write-barrier`（L75–L83）が破壊する `%r10` / `%r11` の契約参照元
- [x] [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm) — 非存在シンボル `%store-wb` の除去、C99 最適化ゲートと `call/cc` バックエッジ保護コメントの整理、`lir-forward-stack-slots` での `%store` ライトバリア考慮確認
- [x] [test_133_lir_peephole.scm](../../../ulisp/tests/passes/test_133_lir_peephole.scm) — `%store`（`%rdx` WB）・`%atomic-cas!`・`%managed-write-barrier` の `lir-inst-defines-reg?` / フォワーディング抑止 / `call/cc` ループ保護テスト（グループ `#28`）追加
- [x] [test_call_cc.scm](../../../ulisp/tests/test_call_cc.scm) — Test 5 含む `call/cc` / `dynamic-wind` 22 テストの確認

---

## 3. 根本原因分析 (RCA) / Root Cause Analysis
1. **ヒープ `%store` の暗黙ライトバリア破壊の未記述**:
   `(box-set! counter-box ...)` 等の Scheme LIR ミューテーションは `(%load %rdx %rsp -24)` に続けて `(%store %rdx -1 %rax)`（独立命令ではなく一般 `%store` 形式）を生成する。[140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm)（L639–L663）は `(*backend-gc-mode* != 'none / 'c-tu)` かつ `(not (integer? src))` かつ `base == '%rdx` かつ `offset ∈ {-1, 7, '%rcx, (%sib ...)}` の場合、`lea rdx, [rdx - 1]` / `[rdx + 7]` / `[rdx + ...]` によって **`%rdx` 自身をその場で上書き（ペアタグ `1` を剥離）** し、さらに `%rcx`/`%sib` オフセット時には `mov rax, r10` によって **`%rax` も上書き** してから `ulisp_gc_write_barrier` を呼ぶ。しかし `nanopass_meta.scm` の `lir-inst-defines-reg?` に `((%store) ...)` 節が一切存在しなかったため、`lir-regalloc-inst-writes-or-clobbers?` が `%rdx` 非破壊と誤判定し、`lir-forward-stack-slots` がタグ喪失済み `%rdx` を後続の `(box-ref counter-box)` へフォワードして `ulisp_pair_type_error` を引き起こした。
2. **`%atomic-cas!` と `%managed-write-barrier` の破壊定義漏れ**:
   - `140a_x86_isel.scm`（L605–L615）の `%atomic-cas!` は managed GC 時に `%r10` と `%rdx` も書き換えるが、`nanopass_meta.scm:3583` は `dst` と `%rax` しか返さず、`lir-inst-memory-barrier?`（L3609）からも漏れていた。
   - `131_lower_managed_dialect.scm`（L75–L83）の `%managed-write-barrier` は `%r10` と `%r11` を破壊するが、`nanopass_meta.scm` の双方から漏れていた。
3. **非存在シンボル `%store-wb` の残存**:
   `add0f188d` の緊急対応で `133_lir_peephole.scm:2296` に存在しない命令名 `%store-wb` が混入しており、実際の命令 `(%store %rdx -1 %rax)` ではなく `%rdx` メンション全体抑止だけで回避している状態である。
4. **`call/cc` 再突入とバックエッジ延長**:
   Scheme LIR では `%capture-cc` による継続再突入があり得るため、C99 向けの `first-is-store?` によるループバックエッジ非延長は `*lir-c99-mode*`（`c99-pre?`）限定に保つ必要がある。

---

## 4. 暫定対処と恒久対策 / Workaround & Permanent Fix
* **暫定対処 (Workaround)**: コミット `add0f188d` で `lir-fwd-kill-by-inst` および `lir-regalloc-global-callfree` の `first-is-store?` を `(car *lir-c99-mode*)` でゲート済み（`test_call_cc` 22/22 復旧済み）。
* **恒久対策 (Permanent Fix)**: `nanopass_meta.scm` の `lir-inst-defines-reg?` と `lir-inst-memory-barrier?` に `%store`（`%rdx` ヒープ WB 条件）・`%atomic-cas!`・`%managed-write-barrier` の正確な破壊・バリア契約を実装し、非存在シンボル `%store-wb` を削除した上で、Pass 133 単体回帰テストで契約とフォワーディング抑止を常時検証する。

---

## 5. 実装方針 / Implementation Plan
Target Branch: `fix/989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating`

1. **`ulisp/compiler/nanopass_meta.scm` の LIR 副作用・破壊メタデータ修正**:
   - `lir-inst-defines-reg?`（L3521–L3605）に以下を追加・更新する:
     - `((%store) ...)`: `(>= (length inst) 4)` かつ `(not (integer? (cadddr inst)))` かつ `(eq? (cadr inst) '%rdx)` かつ `(let ((off (caddr inst))) (or (eqv? off -1) (eqv? off 7) (eq? off '%rcx) (and (pair? off) (eq? (car off) '%sib))))` のとき、`%rdx`（および `off` が `'%rcx` または `%sib` の場合は `%rax`）の `lir-reg-aliases?` を `#t` とする。
       ※ `c-tu` で同パターンの `%store %rdx -1 <reg>` が万一出現しても、保守的に `%rdx`/`%rax` を clobber 扱いとするだけなので C99/Scheme 双方で 100% 健全かつモジュール間状態依存を持たない。
     - `((%atomic-cas!) ...)`（L3583）に `(lir-reg-aliases? reg '%rdx)` および `(lir-reg-aliases? reg '%r10)` を追加する。
     - `((%managed-write-barrier) ...)` 節を追加し、`(or (lir-reg-aliases? reg '%r10) (lir-reg-aliases? reg '%r11))` を返す。
   - `lir-inst-memory-barrier?`（L3606–L3617）に `%atomic-cas!` および `%managed-write-barrier` を追加する。
2. **`ulisp/lir/133_lir_peephole.scm` の整理と契約整合**:
   - `lir-forward-stack-slots`（L2296）のバリア一覧から実在しないシンボル `%store-wb` を削除する。
   - `lir-regalloc-global-callfree`（L3396）の `(lambda (s) (and c99-pre? (car (cdr (cddddr s)))))` による Scheme LIR 保護ゲートを維持し、`call/cc` 再突入時のバックエッジ延長が必要な理由をコメントで明記する。
   - 念のため `(%store %rdx -1 %rax)` 等に対して `lir-fwd-kill-by-inst` が（`lir-regalloc-inst-mentions-or-writes?` でも `lir-regalloc-inst-writes-or-clobbers?` でも）確実に `%rdx` エントリを kill することを確認する。
3. **回帰単体テストの追加（`ulisp/tests/passes/test_133_lir_peephole.scm`）**:
   - `lir-inst-defines-reg?` および `lir-inst-memory-barrier?` の単体アサーション:
     - `(%store %rdx -1 %rax)` が `%rdx` を定義・破壊扱い（`#t`）すること。
     - `(%store %rdx %rcx %rsi)` が `%rdx` と `%rax` の双方を定義・破壊扱い（`#t`）すること。
     - `(%store %rsp -24 %rax)`（通常のスタックスピル）や `(%store %rdx -1 0)`（即値ストアで WB 不要）は `%rdx` を破壊扱い（`#f`）にしないこと。
     - `(%atomic-cas! %rcx %rdi %rsi)` が `%rdx` / `%r10` / `%rax` / `%rcx` を破壊扱いし、メモリバリアであること。
     - `(%managed-write-barrier %rdi -1 %rax)` が `%r10` / `%r11` を破壊扱いし、メモリバリアであること。
   - `test_call_cc` Test 5 再現テスト: Scheme モード（`*lir-c99-mode* = #f`）で `(%load %rdx %rsp -24) (%store %rdx -1 %rax) (%load %rax %rsp -24)` に対し `lir-forward-stack-slots` が `(%mov %rax %rdx)` へ誤フォワードしないこと。
   - Scheme モードで `lir-regalloc-global-callfree` が `first-is-store?` ループ変数の生存区間をバックエッジ末尾まで延長すること。

---

## 6. 完了条件 / Success Criteria (DoD)
- [x] `ulisp/compiler/nanopass_meta.scm` の `lir-inst-defines-reg?`・`lir-inst-memory-barrier?` が `140a_x86_isel.scm`・`131_lower_managed_dialect.scm` の実コード展開と 100% 一致していること。
- [x] `ulisp/lir/133_lir_peephole.scm` から非存在シンボル `%store-wb` が除去され、Scheme LIR ガード理由が明文化されていること。
- [x] `make -C ulisp lint_sexpr test_passes test_pass_manager`（`test_133_lir_peephole.scm` 新規テストグループ `#28` 含む）が PASS すること。
- [x] `make -C ulisp bootstrap` で Stage 2 == Stage 3 がビット単位一致すること。
- [x] `make -C ulisp test`（`test_call_cc` 22/22 含む）が全件 PASS すること。

---

## 7. 検証結果サマリー / Verification Summary
- **メタデータ契約 & 回帰テスト**: `ulisp/compiler/nanopass_meta.scm` の `lir-inst-defines-reg?` / `lir-inst-memory-barrier?` 更新、および [spec_nanopass.md](../../../ulisp/docs/spec_nanopass.md) 再生成（`make -C ulisp docs_nanopass`）を完了。`test_133_lir_peephole.scm` テストグループ `#28`・`test_passes`・`test_pass_manager` (194/194)・`test_lir_verifier` (57/57)・`test_call_cc` (22/22) が全件 PASS。
- **3-Stage ブートストラップ ＆ フルテスト**: `make -C ulisp bootstrap`（Stage 2 == Stage 3 ビット完全一致）および `make -C ulisp test`（Phase 1–7 全件 PASS）を確認済み。
