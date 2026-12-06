---
ID: 1032
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-06
---

# [FEAT/ENH] ULisp CNG モードの R7RS 適合率向上（666/923 → 832/923） (ID: 1032)

## 1. 概要 / Summary

R7RS-small 923 件互換性テストにおいて、Phase R1/R2（[Issue #1034](./1034-export-r7rs-stdlib-bindings-and-optional-args-to-eval-core-anf.md)・[Issue #1035](./1035-enhance-r7rs-reader-datum-labels-and-unicode-char-string-folding.md)）完了後の `bin/ulisp-jit` は **`848/923 (91.9%)`** に到達した一方、最速ネイティブ実行系である `bin/ulisp-cng`（`--mode=cng`）は **`666/923 (72.2%)`**（再構成後 `670/923`）に留まっていた。

本 Issue では、`%cng-normalize-literals` による `#u8(...)` リテラルのネイティブ LIR 正規化、ネイティブモードでのトップレベル `define`/`set!`/`define-syntax` 環境維持修正、`*cng-r7rs-core-prelude*`（`equal?` → `%eval-equal?`, `write-string` 3/4 引数, `read-string`, `read-bytevector`）拡充、ならびにコンパイル時 `%cng-error` 検出時における `make-interaction-environment` / `eval` への 1 回限り非再帰 SSOT フォールバックを実装し、CNG のネイティブ高速性を損なわずに **`832/923 (90.1%)`** へ引き上げた。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-43: ULisp 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md)
  - [Issue #1024: bin/ulisp-cng・bin/ulisp-jit の ulisp_stdlib リンク・AOT パス整合・R7RS 適合率大幅向上](./1024-align-ulisp-cng-jit-with-aot-stdlib-and-r7rs-conformance.md)
  - [Issue #1028: 統合ネイティブ実行系（ulisp-jit ⇄ ulisp-cng 統合）および JIT 着脱オプション実装](./1028-unify-ulisp-jit-and-cng-with-toggleable-jit-option.md)
  - [Issue #1029: ULisp CNG (JIT) の初回起動・初期化固定コスト削減](./1029-reduce-ulisp-cng-cold-startup-overhead-below-8ms.md)
  - [Issue #1034: R7RS Phase R1 動的環境バインディング補完](./1034-export-r7rs-stdlib-bindings-and-optional-args-to-eval-core-anf.md)
  - [Issue #1035: R7RS Phase R2 Reader ＆ Unicode ケース折りたたみ強化](./1035-enhance-r7rs-reader-datum-labels-and-unicode-char-string-folding.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm) — `%cng-normalize-literals` による `#u8(...)` リテラル正規化、ネイティブモード `define`/`set!`/`define-syntax` の `r7rs-env` 直接更新、`*cng-ssot-fallback-hook*` ＆ 非再帰 `%cng-invoke-ssot-fallback!`（CWE-284/CWE-400/CWE-755 準拠）
- [x] [jit.scm](../../../ulisp/driver/jit.scm) — `*cng-r7rs-core-prelude*`（`equal?` → `%eval-equal?`, `write-string` 3/4 引数, `read-string`, `read-bytevector`）拡充、`%eval-equal?` の `never-prune-stdlib` 同期、`run-cng-execute` セッション単位遅延 `ssot-env` 同期＋例外時フック解放
- [x] [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) — `bin/ulisp-cng` 実測適合率向上（`832/923 = 90.1%`）の反映

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **フォールバック時の不変環境（`scheme-report-environment`）改変** | CWE-284 | `cng-eval-with-stats` 入口の `case-a-r7rs-env-validate-mutability!` を変更せず、`define`/`define-values`/`define-record-type`/`set!` 分岐より前に不変環境改変を厳格遮断する。 |
| **実行時例外（`raise` / `error`）のフォールバック誤嚥によるエラー隠蔽** | CWE-755 | `guard` によるフォールバック捕捉対象を **コンパイル時**（`%cng-compile-native-slab-with-fenv` のビルド段階とマクロ展開失敗、およびトップレベル `define-values` / `define-record-type`）に厳密限定し、`%cng-exec-native-slab!` 実行中のランタイム例外を握りつぶさない。 |
| **フォールバック再入ループ・無制限タイムアウト** | CWE-400 | `%cng-invoke-ssot-fallback!` 実行中は `*cng-ssot-fallback-hook*` を一時的に `#f` へ退避し、単一評価での SSOT 委譲を強制して再帰的 CNG 再突入を禁止した。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1032-raise-ulisp-cng-r7rs-conformance`

1. **`#u8(...)` リテラル ＆ stdlib シンボルの CNG 対応 (`ulisp/driver/compile_and_go.scm`, `ulisp/driver/jit.scm`)**
   - `%cng-normalize-literals` で即値および `(quote <bv>)` 内の `bytevector?` リテラルを `(make-bytevector 0 0)` / `(bytevector b0 ...)` へ正規化し、`6.9 Bytevectors` の `Invalid syntax in LIR compiler` 47 件および SBI UTF-8 エンコード例外をネイティブのまま解消した。
   - `*cng-r7rs-core-prelude*` に `equal?`（`%eval-equal?`）、`write-string`（3/4 引数 `port-write-string-range`）、`read-string`（`port-read-string`）、`read-bytevector`（`port-read-bytevector`）を追加し、`never-prune-stdlib` に `%eval-equal?` を同期した。
2. **ネイティブ `define` 修復 ＆ コンパイル時 `%cng-error` 透過フォールバック (`ulisp/driver/compile_and_go.scm`, `ulisp/driver/jit.scm`)**
   - `cng-eval-with-stats` の `*cng-native-exec-enabled*` 分岐における `case-a-handle-mutable-top-form ... 'tier3-vm` 呼び出し（`lir-vm-not-registered` で `define x 10` 等が失敗していた問題）を解消し、`r7rs-env` へ直接関数／変数バインディングを登録するよう修正した。
   - コンパイル時 `%cng-error` 発生時（`cng-code-limit` / `cng-mmap-error` / `cng-mprotect-error` を除く）は `*compiler-suppress-diagnostics*` で不要な stderr エラーログを抑止しつつ、セッション内で共有・遅延同期される `make-interaction-environment` へ 1 回限りフォールバックする構成を実装した。
3. **検証 ＆ ベンチマーク比較**
   - `python3 ulisp/tests/run_r7rs_jit_cng.py --include-no-jit --include-vm` により `bin/ulisp-cng` **`832/923 (90.1%)`** を確認し、計算ベンチマーク（`startup`: `7.37 ms`、`fib_30`: `12.76 ms`、`loop_1m`: `9.56 ms`）と全 Make 品質ゲートを通過した。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `bin/ulisp-cng`（`ulisp-jit --mode=cng`）の R7RS 923 件適合率が `666/923 (72.2%)` → **`832/923 (90.1%)`**（`>= 830/923`）へ向上し、`6.9 Bytevectors` の `Invalid syntax in LIR compiler` が解消（`37/39 PASS`）されていること
- [x] `fib_30`（直計測 **`12.76 ms`** / `/usr/bin/time -v` **`14.09 ms`**、`misses=1 code-bytes=2619`）・`loop_1m`（直計測 **`9.56 ms`** / `/usr/bin/time -v` **`10.33 ms`**、`misses=1 code-bytes=2532`）・Cold 起動（直計測 **`7.37 ms`** / `/usr/bin/time -v` **`8.40 ms`**、`misses=1 code-bytes=2255`）に退行がないこと
- [x] `make -C ulisp lint_sexpr test_compile_and_go_interp test_unified_jit_toggle check_scheme_no_diff test_fast` がすべて PASS すること
- [x] [ref_r7rs_compliance.md](../../../ulisp/docs/ref_r7rs_compliance.md) が最新実測値で同期され、絶対パス 0 件であること
