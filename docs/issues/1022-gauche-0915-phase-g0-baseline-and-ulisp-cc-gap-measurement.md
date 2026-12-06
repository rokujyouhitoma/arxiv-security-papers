---
ID: 1022
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] Gauche 0.9.15 Phase G0 ベースライン確立・`ulisp-cc` ギャップ実測および Phase G1 統合計画 (ID: 1022)

## 1. 概要 / Summary
ULisp C フロントエンド（`ulisp-cc`）を Lua 5.4.7（[DSN-33-44](../designs/DSN-33-44-ulisp_lua_c_codebase_compilation_and_self_hosting_architecture.md)）から、GNU C 拡張・POSIX `pthreads`・Boehm GC・共有ライブラリ・`autoconf` を含む現実のシステムソフトウェア（**Gauche 0.9.15**）コンパイルレベルへ成熟させる。
本 Issue では [DSN-33-47](../designs/DSN-33-47-ulisp_gauche_c_codebase_compilation_and_cross_bootstrap_architecture.md) に基づく Phase G0（ソース取得・GCC 最小ベースライン確立・91 TU 初回ギャップ実測）を完了し、後続の Phase G1〜G5 実装への基盤・タスク分解を確定する。

---

## 2. トレーサビリティ / Traceability
- 関連設計書: [DSN-33-47: ULisp Gauche 0.9.15 コンパイル ＆ クロス・ブートストラップ実証アーキテクチャ設計書](../designs/DSN-33-47-ulisp_gauche_c_codebase_compilation_and_cross_bootstrap_architecture.md)
- 関連先行設計書: [DSN-33-44](../designs/DSN-33-44-ulisp_lua_c_codebase_compilation_and_self_hosting_architecture.md), [DSN-33-11](../designs/DSN-33-11-ulisp_multilingual_frontend_and_ctfe_architecture.md), [DSN-33-13](../designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files
- [x] [DSN-33-47](../designs/DSN-33-47-ulisp_gauche_c_codebase_compilation_and_cross_bootstrap_architecture.md)（新規作成済）
- [ ] [c_driver.scm](../../ulisp/driver/c_driver.scm)（`configure` 互換 CLI フラグ、`-pthread`, `-shared`, `-M*`, `-include` 等）
- [ ] [lexer.scm](../../ulisp/frontend_c/lexer.scm)（`_Complex` 虚数リテラル `1.0fi` / `1.0iF` 等）
- [ ] [preprocessor.scm](../../ulisp/frontend_c/preprocessor.scm)（`SCM_FOR_EACH` 等ネスト括弧/改行マクロ、`stdatomic.h` 内蔵化）
- [ ] [sema.scm](../../ulisp/frontend_c/sema.scm)（`sigsetjmp`/`siglongjmp` と `struct __jmp_buf_tag[]` 型互換、`void*` 加算、`dlsym` ポインタ初期化、`__builtin_alloca`、`_Complex` 型・定数配列サイズ）
- [ ] [c99_lower_abi.scm](../../ulisp/frontend_c/c99_lower_abi.scm) / [c99_lower_mir.scm](../../ulisp/frontend_c/c99_lower_mir.scm)（`_Complex` SysV ABI、`__atomic_*`、`__builtin_alloca`）
- [ ] [140a_x86_isel.scm](../../ulisp/backend/140a_x86_isel.scm) / [144a_x86_assembler.scm](../../ulisp/backend/144a_x86_assembler.scm)（`GOTPCREL` リロケーション発行、PIC 相対ジャンプテーブル）

---

## 4. Phase G0 実測結果 ＆ 後続実装方針 / Phase G0 Findings & Implementation Plan
Target Branch: `feat/1022-gauche-phase-g0-and-g1-foundation`

### 4.1 Phase G0 実測サマリー（完了）
1. **GCC ベースライン (`ulisp/build/gauche_gcc_min`)**:
   - `Gauche-0.9.15.tgz`（SHA-256: `3643e27bc7c8822cfd6fb2892db185f658e8e364938bc2ccfcedb239e35af783`）を取得・展開。
   - Linux では `configure.ac` が `--enable-threads=none` を無視し常に `GAUCHE_THREAD_TYPE=pthreads`（`HAVE_STDATOMIC_H=1`）となること、また `--disable-shared` は `libgauche-0.98.so` と `gc` のリンク不整合を起こすことを確認。
   - `--disable-ipv6 --with-tls=no` で `src/gosh`（91 `.o`）をビルドし、`make -C src check` 全 **51 テストスイート PASS**（失敗 0 件）を確認。
2. **`ulisp/bin/ulisp-cc -c` 全 91 TU 初回トライアル（15s タイムアウト）**:
   - デフォルト内蔵ヘッダのみ: **2 PASS / 89 FAIL**（`sys/stat.h` 欠如 88、`alloca.h` 欠如 1）。
   - `musl 1.2.5` ヘッダ併用: **2 PASS / 89 FAIL**（全 89 TU が `musl/include/complex.h:10` の `1.0fi` で `C99-LEX-003`）。
   - `musl` + `complex.h`/`fpu_control.h` 最小シム: **49 PASS (53.8%) / 30 FAIL / 12 TIMEOUT**。
     - 残り 42 TU の内訳: `stdatomic.h` 欠如 (13)、`TIMEOUT >15s` (12: `char.c`, `libdict.c` 等)、`sigsetjmp`/`siglongjmp` `jmp_buf` 型不一致 (8)、`_Complex` `crealf`/比較 (3)、`void*` 演算 (2)、`__builtin_alloca` (1)、関数ポインタ $\to$ `void*` 初期化 (1)、`SCM_FOR_EACH` マクロ引数 (1)、配列サイズ定数式 (1)。

### 4.2 Phase G1〜G5 実装計画
1. **Phase G1（ドライバ ＆ ヘッダ/フロントエンド基盤）**:
   - `c_driver.scm` に `configure` 互換フラグ（`-pthread`, `-shared`, `-M*`, `-include`, `-Wl,*`, 未知 `-W*`/`-f*` 許容）を追加し、`CC=ulisp-cc ./configure` を完走させる。
   - `lexer.scm` に虚数リテラル（`1.0fi` 等）を追加し、`include/stdatomic.h` および `sigsetjmp` 型互換を整備する。
2. **Phase G2（コア 91 TU 完動）**:
   - `__atomic_*` Lowering、`_Complex` SysV ABI、`void*` 演算、`__builtin_alloca`、`SCM_FOR_EACH` 修正、巨大 TU（`char.c`, `compile.c` 等）のタイムアウト解消を行い、外部 `libgc` リンクで `src/gosh` を起動させる。
3. **Phase G3〜G5（クロス・ブートストラップ ＆ GC/PIC 完全化）**:
   - `ulisp-cc` 製 `gosh` で `make -C src check` 51 スイート PASS および `c_driver_runner.scm` による Lua 再ビルド実証後、Boehm GC 自前ビルドおよび `-fPIC`（`GOTPCREL`）/ `-shared`（`ext/*.so`）へ拡張する。

---

## 5. 完了条件 / Success Criteria (DoD)
- [x] `Gauche-0.9.15.tgz` の取得・SHA-256 検証・展開、および GCC 最小ベースライン（`make -C src check` 51 スイート PASS）の確立
- [x] `ulisp/bin/ulisp-cc -c` による Gauche `src/` 全 91 TU のギャップ定量計測
- [x] [DSN-33-47](../designs/DSN-33-47-ulisp_gauche_c_codebase_compilation_and_cross_bootstrap_architecture.md) 設計書の策定と 4 大技術領域（`-fPIC`/`-shared`、Boehm GC、`_Complex`/SysV ABI/GNU C、`configure` 互換）の設計確定
- [ ] Phase G1 以降の個別実装 Issue の起票および `CC=ulisp-cc ./configure` 完走（次期 Issue へ引き継ぎまたは本 Issue 拡張で実施）
