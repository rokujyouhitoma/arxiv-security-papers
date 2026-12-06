---
ID: 1023
種別: Feature
優先度: High
ステータス: Closed (Done)
---

# [FEAT/ENH] DSN-33-43 Phase I5-1b: bin/ulisp-cng スタンドアロン AOT ビルドおよび W^X mmap/mprotect 真のネイティブ x86-64 実行化 (ID: 1023)

## 1. 概要 / Summary
[Issue #1013](1013-implement-in-memory-compile-and-go-scheme-interpreter.md) で実装したインメモリ Compile-and-Go 型 Scheme インタプリタ（[compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm)）について、ILisp ベンチマーク（`arith_let`, `fact_12`, `fib_15`, `loop_10k`）による実測評価を実施した結果、以下の構造的課題が判明した。

1. **スタンドアロンバイナリの `make` ターゲット未整備**:
   - 現状 [Makefile](../../../ulisp/Makefile) にはホスト `gosh` 上で動かすテストターゲット `test_compile_and_go_interp` のみが存在し、`bin/ulisp-jit` に相当する `make -C ulisp bin/ulisp-cng` ターゲットが存在しない。
2. **`<lir-vm>` インタプリタ経由による実行ボトルネックとスタックトラップ**:
   - インメモリで x86-64 機械語 `bytevector`（約 11.3 KB）を生成し W^X `jit_buffer` へ登録するところまでは動作しているが、実際の評価は `gosh` 上の Scheme 製 `<lir-vm>`（`eval-lir-program-scheme-checked`）で行っているため、キャッシュヒット時（Warm）でも ILisp より大幅に低速（`fib_15`: `474.41 ms` vs ILisp `9.712 ms`）であり、また末尾呼び出し最適化（TCO）未対応のため `loop_10k` がコールスタック深度上限トラップ（`Maximum call depth exceeded`）を起こす。

### 完了時実測成果（`bin/ulisp-cng` W^X `mmap`/`mprotect` 真のネイティブ実行）

| ワークロード | 期待値 | ILisp (Python eval) | `#1013` 旧 (`gosh`+`<lir-vm>`) Warm | `bin/ulisp-jit` (CLI) | `#1023` `bin/ulisp-cng` Cold (CLI) | `#1023` `bin/ulisp-cng` Warm (Native W^X) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `arith_let` | `60` | `0.008 ms` | `138.68 ms` | `4.101 ms` (`60`) | `27.108 ms` | **`0.0120 ms`** (`60`) |
| `fact_12` | `479001600` | `0.063 ms` | `3.31 ms` | `4.051 ms` (未対応 `0`) | `29.503 ms` | **`0.0211 ms`** (`479001600`) |
| `fib_15` | `610` | `4.273 ms` | `474.41 ms` | `3.969 ms` (未対応 `0`) | `27.995 ms` | **`0.0402 ms`** (`610`) |
| `loop_10k` | `49995000` | `17.308 ms` | **TRAP** (`67.40 ms`) | `15.323 ms` (`49995000`) | `27.406 ms` | **`0.0186 ms`** (`49995000`) |

### `ilisp/tests/r7rs_tests.scm` 両系統検証結果（923 テストケース）

| エンジン | PASS | FAIL | ERROR | TIMEOUT | TOTAL | 実行時間 |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `bin/ulisp-jit` | `168` | `747` | `0` | `8` | `923` | `4.86 s` |
| `bin/ulisp-cng` | `232` | `11` | `556` | `124` | `923` | `103.35 s` |

- 差分内訳: 両方 PASS = `77`, `ulisp-cng` のみ PASS = `155`, `ulisp-jit` のみ PASS = `91`

---

## 2. トレーサビリティ / Traceability
- 関連資料: [DSN-33-43 3方式統合・二村射影 Scheme インタプリタ自動生成・双対導出 ＆ メタ循環統合アーキテクチャ設計書](../../designs/DSN-33-43-ulisp_futamura_projection_scheme_interpreter_synthesis_architecture.md) (§8.1, §9)
- 前提 Issue: [#1013](1013-implement-in-memory-compile-and-go-scheme-interpreter.md)
- 関連 Issue: [#1014](../1014-implement-aot-compiled-fast-bytecode-vm-scheme-interpreter.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [ulisp/lib/posix.scm](../../../ulisp/lib/posix.scm) (`sys-mprotect`, `sys-mmap-32bit` 追加)
- [x] [ulisp/lib/reader.scm](../../../ulisp/lib/reader.scm) (R7RS ネスト `#| ... |#`, `#;` データムコメント, `|...|` シンボル, 文字名対応)
- [x] [ulisp/compiler/primitives.scm](../../../ulisp/compiler/primitives.scm) & [ulisp/compiler/scope.scm](../../../ulisp/compiler/scope.scm) (`%raw-store-u8!`, `%jit-call-raw1` 登録)
- [x] [ulisp/lir/129_lir_primitives.scm](../../../ulisp/lir/129_lir_primitives.scm) & [ulisp/backend/140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm) (`%raw-store-u8!`, callee-saved 保存付き `%call-indirect` 実装)
- [x] [ulisp/backend/144a_x86_assembler.scm](../../../ulisp/backend/144a_x86_assembler.scm) (`assemble-x86-lines-at-base`, 16B アラインメント対応)
- [x] [ulisp/driver/compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm), [cng_main.scm](../../../ulisp/driver/cng_main.scm), [cng_aot_stubs.scm](../../../ulisp/driver/cng_aot_stubs.scm)
- [x] [ulisp/Makefile](../../../ulisp/Makefile) (`bin/ulisp-cng`, `cng`, `test_r7rs_jit_cng` ターゲット追加)
- [x] [ulisp/tests/run_r7rs_jit_cng.py](../../../ulisp/tests/run_r7rs_jit_cng.py)
- [x] [ilisp/tests/r7rs_tests.scm](../../../ilisp/tests/r7rs_tests.scm) (`bin/ulisp-jit` / `bin/ulisp-cng` 両系統 R7RS 検証対象)

---

## 4. セキュリティ要件と脅威対策 / Security Requirements (W^X & Memory Safety)
1. **W^X（Write XOR Execute）厳守（CWE-94 / CWE-693）**:
   - `PROT_READ|PROT_WRITE|PROT_EXEC`（RWX）の同時付与を禁止し、`sys-mmap-32bit`（`PROT_READ|PROT_WRITE` = `3`）→ 機械語コピー → `sys-mprotect`（`PROT_READ|PROT_EXEC` = `5`）を厳守。
2. **メモリ境界・コードサイズ上限検査（CWE-119 / CWE-400 / CWE-787）**:
   - 実行コード領域上限 `*cng-max-code-bytes*` (1 MiB) および全体スラブ上限 `*cng-max-slab-bytes*` (32 MiB) を検証し、4096 B ページ境界整合・`sys-munmap` による解放を実施。
3. **システムコール戻り値・不正アドレス防御**:
   - `sys-mmap-32bit` / `sys-mprotect` のエラー戻り値を検査し、異常時は即座に開放してエラー返却。

---

## 5. 実装方針 / Implementation Plan
Target Branch: `feat/1023-ulisp-cng-native-mmap-execution`

1. POSIX W^X（`sys-mprotect`, `sys-mmap-32bit`）・`%raw-store-u8!`・`%jit-call-raw1`（全 callee-saved 保存付き `%call-indirect`）整備
2. `assemble-x86-lines-at-base` による連続スラブ `[text(16B align)|rodata(rx)|data(16B align)|bss(rw)]` のライブベースリロケーション実装
3. `compile_and_go.scm` の W^X ネイティブ実行接続（`gosh` テスト時 `<lir-vm>` フォールバック維持）＋ `cng_main.scm` CLI・R7RS コアプレリュード整備
4. `ulisp/Makefile` に `bin/ulisp-cng`, `cng`, `test_r7rs_jit_cng` を追加してビルド・検証
5. `ulisp/lib/reader.scm` の R7RS リーダー強化（`#|...|#`, `#;`, `|...|`）と `bin/ulisp-jit` / `bin/ulisp-cng` での `ilisp/tests/r7rs_tests.scm` およびベンチマーク実測

---

## 6. 完了条件 / Success Criteria (DoD)
- [x] `make -C ulisp bin/ulisp-cng` および `make -C ulisp bin/ulisp-jit` がエラーなくビルドできること。
- [x] `bin/ulisp-cng` が生成 x86-64 機械語 `bytevector` を W^X `mmap`/`mprotect` 経由で直接ネイティブ実行し、`RWX` マッピングを一切作成しないこと（`strace` で `PROT_READ|PROT_WRITE` -> `PROT_READ|PROT_EXEC` 遷移を確認）。
- [x] **`bin/ulisp-jit` と `bin/ulisp-cng` の両方**に対して [r7rs_tests.scm](../../../ilisp/tests/r7rs_tests.scm) の検証を実行し、PASS/FAIL 結果と差分が確認・記録されていること（`bin/ulisp-jit`: 168/923、`bin/ulisp-cng`: 232/923）。
- [x] `loop_10k` が `bin/ulisp-cng` 上でコールスタックトラップを起こさず `49995000` を返すこと（Warm `0.0186 ms`）。
- [x] `make -C ulisp test_compile_and_go_interp`（28/28）、`make -C ulisp run_jit`、`make -C ulisp lint_sexpr`（322 ファイル）、`test_lir_verifier`（57/57）、`test_lir_semantics`（141/141）が全件 PASS すること。
- [x] すべてのリンクが相対パスで記述され、絶対パス混入が 0 件であること。
