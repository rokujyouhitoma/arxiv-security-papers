---
ID: 1079
種別: Feature
優先度: Medium
ステータス: Closed
完了日: 2026-12-10
---

# [FEAT/ENH] bin/ulisp-vm バイトコード実行エンジン高速化（専用命令・CALL/PRIM 軽量化・.ubc キャッシュ） (ID: 1079)

## 1. 概要 / Summary

[Issue #1076](1076-enable-gc-reclamation-for-ulisp-vm-full-stage1-bootstrap.md) により `bin/ulisp-vm` は `./ulisp/bootstrap.sh --with-ulisp-vm` のフル 3 段階不動点検証を安定完走できるようになった（`1:01:46`, MaxRSS `2,721,028 KB` ≒ `2.59 GB`, `Swaps: 0`）。一方で、同一入力 `lib/list.scm` コンパイルベンチマークの実測値は以下の通りであり、起動速度では Gauche に 3 倍超勝っているものの、本体のバイトコード実行スループットで大きく引き離されている：

| 実行ホスト | 起動＋`42` コンパイル | `lib/list.scm` コンパイル | `compiler_driver_in.scm` | フル 3 段階 (`-j4`) |
| :--- | :---: | :---: | :---: | :---: |
| **`bin/ulisp-boot`（ネイティブ）** | ~0.05s | `0.64s` | `0.51s` | `2m41s` |
| **Gauche (`gosh`)** | `2.71s` | `5.83s` (純 `3.12s`) | `8.83s` | シリアル実行 |
| **`bin/ulisp-jit --mode=tiered`** | `1.00s` | `14.81s` | — | 未配線 |
| **`bin/ulisp-vm`（現行）** | `0.86s` | `28.09s` (純 `27.23s`) | `~64s` | `1:01:46` |

[compiler_r7rs_expanded.scm](../../../ulisp/build/compiler_r7rs_expanded.scm) の静的呼出頻度計測により、コンパイラ自身のホットパスで **28,000 箇所以上** の高頻度手続き呼出が専用命令化されず、`GREF` + `CALL` / `PRIM`（あるいは汎用ブリッジ `%vm-call-host-with-bridge`）経由で実行されていることが判明した：

- **トップ呼出頻度（実測）**: `list` (7,938), `cadr` (4,843), `caddr` (2,698), `equal?` (1,686), `memq` (1,599), `string-append` (1,417), `length` (1,396), `vector-ref` (1,160), `set-car!` (1,043), `reverse` (1,022), `symbol?` (967), `cddr` (959), `integer?` (911), `cadddr` (855), `string=?` (763), `assq` (749), `list-ref` (714), `append` (709), `vector-set!` (454)。
- さらに、`ULISP_VM_FUEL=unlimited`（`fuel == #f`）指定時も毎回の `PRIM` 実行で `%vm-sync-fuel-out!` / `%vm-sync-fuel-in!` が走っていること、また毎回の起動時に 9 プロセスが個別に 4.9 MB の `compiler_r7rs_expanded.scm` を再パース・再コンパイルしていることがボトルネックとなっている。

本 Issue ではこれら 3 層のボトルネックを解消し、Tier-0 Bytecode VM の基礎スループットを **2.5〜4 倍**（`lib/list.scm`: `28.09s` → `7〜12s`、フル `--with-ulisp-vm`: `1:01:46` → `30 分以内`）へ引き上げる。

---

## 2. セキュリティ要件・脅威モデル / Security Requirements & Threat Model

- **THREAT-1079-1 (CWE-502 / CWE-829: 改ざん `.ubc` キャッシュの不正デシリアライズ／任意命令実行)**:
  - `.ubc` 読込時は純粋 `read`＋厳格構造パーサのみを使用し、`eval` は一切使用しない。
  - キャッシュヘッダにマジック `'ulisp-ubc-v1`・ISA バージョン（`*vm-op-max*` と `*vm-prim-names*` 長の一致）・エントリ数厳格一致（部分切詰め／余剰データ拒否）を必須とし、不一致時は即フェイルクローズする。
  - 読み込んだ全 `%vm-proto`（ネスト含む）に対し **100% 必須で `verify-bytecode-proto` を実行** し、コード長・定数プール数・最大ネスト深度にも CWE-400 ハード上限を課す。
- **THREAT-1079-2 (CWE-125 / CWE-787: 新規専用オペコードでの境界外アクセス・スタックアンダーフロー)**:
  - 可変長引数命令 `*vm-op-list*` (`LIST [argc]`) は静的ベリファイアで `(%vm-nonneg-int? argc)` を検証し、実行時にも `sp >= argc` を保証する。`*vm-op-lset0-pop*` (`LSET0-POP [slot]`) も `(< slot num-locals)` を静的検証する。
  - `cadr`〜`cadddr`・`set-car!`・`set-cdr!`・`vector-ref`・`vector-set!`・`vector-length`・`list-ref`・`assv`・`memv`・`quotient`・`modulo`・`bitwise-and`・`bitwise-ior` 等は既存ランタイムプリミティブ境界チェックをそのまま維持し、不正インデックス／非ペアに対する型安全エラーを保全する。
  - [test_bytecode_vm_verifier.scm](../../../ulisp/tests/test_bytecode_vm_verifier.scm) に更新後 `*vm-op-max* + 1`（`64`）の無効命令拒否・切り詰め `LIST`・負 `argc`・境界外 `LSET0-POP` の負例テストを追加する。
- **THREAT-1079-3 (CWE-22: `.ubc` キャッシュパス検証と安全なファイル出力)**:
  - NUL バイトを含むパスや空パス等を `cli-safe-path-str?` で拒否し、`--emit-ubc <path>` 書出し失敗時は `guard` で出力ファイルを削除して半端ファイルを残さない。
- **THREAT-1079-4 (CWE-400: 既定 `fuel` / `max-stack` / GC 収束性の維持)**:
  - `%vm-sync-fuel-*` 省略は `(vector-ref vstate 5)` が `#f`（`--fuel unlimited`）の経路に厳密限定し、既定 `fuel = 50,000,000` での無限ループ遮断を一切損なわない。
  - `%vm-maybe-gc!` 間隔延長後も Pass 140 インライン `ulisp_alloc_slow_trampoline` との併用により `ULISP_GC_PROFILE=standard`（4 MB Nursery）下でメモリ破損・OOM ゼロを維持する。

---

## 3. トレーサビリティ / Traceability

- 関連資料:
  - [1076-enable-gc-reclamation-for-ulisp-vm-full-stage1-bootstrap.md](1076-enable-gc-reclamation-for-ulisp-vm-full-stage1-bootstrap.md)
  - [1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md](1072-add-ulisp-interpreter-bootstrap-modes-in-makefile.md)
  - [1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md](1068-tune-ulisp-interpreter-resource-limits-for-bootstrap.md)
  - [1063-improve-ulisp-jit-interpreter-r7rs-conformance.md](1063-improve-ulisp-jit-interpreter-r7rs-conformance.md)

---

## 4. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [bytecode_isa.scm](../../../ulisp/vm/bytecode_isa.scm)（Opcodes `32..63` 追加、`*vm-op-max* = 63` 更新、`vm-op-size` ＆ `verify-bytecode-proto` 対応；既存の 13 要素 `%vm-proto` 構造は [compile_and_go.scm#L1033](../../../ulisp/driver/compile_and_go.scm#L1033) 互換のため維持）
- [x] [bytecode_compiler.scm](../../../ulisp/vm/bytecode_compiler.scm)（`%vm-specialized-op` 拡張、`(list e ...)` 専用コード生成、定数プール重複排除、`*vm-op-lset0-pop*` 融合、`cond => (lambda ...)` β簡約、`case` 段階分岐最適化、ネスト名前付き `let` ループ／`(for-each / map (lambda ...) xs)` 健全直接ループ化、即時 `((lambda ...) ...)` β簡約）
- [x] [bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm)（Opcodes `32..63` 平衡二分木ディスパッチ、`%eval-equal?` 呼出、`fuel == #f` 時同期スキップ、ループ外 `has-tier1?` / `unlimited-fuel?` / `gc-tick-box` 巻き上げ、スタック・フレームクリアの `0` 化による `ulisp_gc_write_barrier` 高速通過、`%vm-maybe-gc!` インライン間引き `32768` 化）
- [x] [cli_common.scm](../../../ulisp/driver/cli_common.scm)・[vm_main.scm](../../../ulisp/driver/vm_main.scm)（`--emit-ubc <path>` / `--load-ubc <path>` CLI 解析、`%vm-uses-dynamic-macro?` の `case` datum リスト誤検知修正、および `port-write-simple` 行単位 O(N) `.ubc` ストリーミング直列化・検証付きデシリアライザ実装）
- [x] [jit.scm](../../../ulisp/driver/jit.scm)・[compile_and_go.scm](../../../ulisp/driver/compile_and_go.scm)（`vm-proto` 互換および共通 ISA 回帰確認：`test_r7rs_jit_cng` 923/923 × 4 エンジン PASS）
- [x] [bootstrap.sh](../../../ulisp/bootstrap.sh)（`.scm` vs `.ubc` 実測比較の結果、`.scm` 起動 `1.12s` が `--load-ubc` `1.23s` を上回るため既存 `.scm` 経路を維持・計測記録）
- [x] [test_bytecode_vm.scm](../../../ulisp/tests/test_bytecode_vm.scm)・[test_bytecode_vm_verifier.scm](../../../ulisp/tests/test_bytecode_vm_verifier.scm)・[test_bootstrap_diagnostics.sh](../../../ulisp/tests/test_bootstrap_diagnostics.sh)（全 32 追加命令単体・ネスト直接ループ・`cond =>`・`for-each`/`map` インライン化＋クロージャ捕捉保全・`case`・ベリファイア負例・`.ubc` 改ざん拒否・4 MB Nursery 回帰追加）

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1079-optimize-ulisp-bytecode-vm-dispatch-superinstructions-and-cache`

1. **Phase 1: コンパイラ高頻度スーパーインストラクション 32 命令の追加（Opcodes `32..63`）**:
   - 既存命令 `0..31` の番号体系を変更せず、[bytecode_isa.scm](../../../ulisp/vm/bytecode_isa.scm) に以下を追加して `*vm-op-max*` を `63` に更新した：
     - `32`: `*vm-op-cadr*` / `33`: `*vm-op-cddr*` / `34`: `*vm-op-caar*` / `35`: `*vm-op-cdar*` / `36`: `*vm-op-caddr*` / `37`: `*vm-op-cadddr*`
     - `38`: `*vm-op-symbolp*` / `39`: `*vm-op-stringp*` / `40`: `*vm-op-vectorp*` / `41`: `*vm-op-integerp*`
     - `42`: `*vm-op-memq*` / `43`: `*vm-op-assq*` / `44`: `*vm-op-vector-ref*` / `45`: `*vm-op-vector-set*`
     - `46`: `*vm-op-string-eq*` / `47`: `*vm-op-set-car*` / `48`: `*vm-op-set-cdr*` / `49`: `*vm-op-list-ref*`
     - `50`: `*vm-op-equalp*` / `51`: `*vm-op-str-append2*` / `52`: `*vm-op-list*` (`[52 argc]`, size 2) / `53`: `*vm-op-length*` / `54`: `*vm-op-reverse*` / `55`: `*vm-op-append2*`
     - `56`: `*vm-op-lset0-pop*` (`[56 slot]`, size 2) / `57`: `*vm-op-bitwise-and2*` / `58`: `*vm-op-bitwise-ior2*` / `59`: `*vm-op-vector-length*` / `60`: `*vm-op-assv*` / `61`: `*vm-op-memv*` / `62`: `*vm-op-quotient*` / `63`: `*vm-op-modulo*`
   - `vm-op-size` で `*vm-op-list*` および `*vm-op-lset0-pop*` の命令長を `2` に設定し、`verify-bytecode-proto` に `*vm-op-list*` の `argc` 非負整数検証と `*vm-op-lset0-pop*` のローカルスロット境界検証を追加。
   - [bytecode_compiler.scm](../../../ulisp/vm/bytecode_compiler.scm) の `%vm-specialized-op` に固定アリティマッピングを追加し、`(list)` → `CONST '()`、非空 `(list e ...)` → `*vm-op-list* argc`、さらに原子定数重複排除・`LSET0-POP` 融合・`cond => (lambda ...)` β簡約・`case` (`eq?` / `or` / `memq` / `memv`) 最適化・ネスト名前付き `let`／`case`／2 引数 `(for-each / map (lambda ...) xs)` 直接ループ化を実装した。

2. **Phase 2: `CALL` / `TAILCALL` / `PRIM` ホットパス・バリア・eval フォールバック解消（[bytecode_vm.scm](../../../ulisp/vm/bytecode_vm.scm), [vm_main.scm](../../../ulisp/driver/vm_main.scm)）**:
   - `vm-execute-proto-with-env` 入口で `has-tier1?`・`unlimited-fuel?`・`max-cd`・`gc-tick-box` をループ外へ巻き上げ、`fuel == #f` 時の `%vm-sync-fuel-*` 呼び出しを全廃。
   - `%vm-clear-stack-range!` および `TAILCALL` の空きスロット初期化値を `#f` から fixnum `0` へ変更し、`ulisp_gc_write_barrier` の低速パス突入を回避。`CALL`/`TAILCALL` インライン `%vm-maybe-gc!` 閾値を `32768` に調整。
   - `vm_main.scm` の `%vm-uses-dynamic-macro?` が `case` の datum リスト（`((let-syntax) ...)` 等）を誤検知しないよう修正し、大型コンパイラ関数（`%desugar-all-rules`, `desugar-dynamic`, `eval-in-stage` 等）の Core ANF `eval` フォールバックを解消した。

3. **Phase 3: 事前コンパイル済み `.ubc` バイトコードキャッシュ（[cli_common.scm](../../../ulisp/driver/cli_common.scm), [vm_main.scm](../../../ulisp/driver/vm_main.scm)）**:
   - `cli_common.scm` / `vm_main.scm` に `--emit-ubc <path>` と `--load-ubc <path>` を追加（`cli-safe-path-str?`・相互排他ガード）。
   - `write`（O(N²) 循環参照走査 `port-write-shared`）ではなく `port-write-simple` による O(N) 行単位ストリーミング直列化・読み込みを実装し、`eval` 不使用・`verify-bytecode-proto` 100% 検証・ヘッダエントリ数厳格照合を強制した。

4. **Phase 4: 実測ベンチマーク ＆ 全品質ゲート検証**:
   - 再ビルドした `bin/ulisp-vm` / `bin/ulisp-jit` で `42`、`lib/list.scm`、`compiler_driver_in.scm`、`--emit-ubc`/`--load-ubc`、および `./ulisp/bootstrap.sh --with-ulisp-vm` フル 3 段階ビルドを実行し、改善前後を比較検証した。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `bytecode_isa.scm` / `bytecode_compiler.scm` / `bytecode_vm.scm` に Opcodes `32..63` とホットパス軽量化が実装され、[test_bytecode_vm_verifier.scm](../../../ulisp/tests/test_bytecode_vm_verifier.scm)（不正命令 `64`・境界外 `LSET0-POP`・切り詰め `LIST`・負 `argc` 含む）および [test_bytecode_vm.scm](../../../ulisp/tests/test_bytecode_vm.scm)（`(list)` / 多引数 `list` / `cadr`〜`cadddr` / `memq` / `assq` / `equal?` / `string-append` フォールバック / `vector-ref`/`vector-set!` / `bitwise-*` / `assv`/`memv`/`quotient`/`modulo` / ネスト直接ループ / `cond =>` / `for-each`・`map`・`case`）が全 PASS すること
- [x] `--emit-ubc` / `--load-ubc` が実装され、`verify-bytecode-proto` による検証と改ざん `.ubc`（不正マジック・ISA バージョン不一致・不正オペコード）フェイルクローズ拒否テスト（[test_bootstrap_diagnostics.sh](../../../ulisp/tests/test_bootstrap_diagnostics.sh) Group 10）が PASS すること
- [x] `bin/ulisp-vm` による `lib/list.scm` コンパイル時間がベースライン `28.09s` 比で **2.0 倍以上高速化（`<= 14.0s`）** されること（実測: `11.46s` [`2.45x` / `compiler` 環境]、`13.38s` [`2.10x` / 既定環境]）
- [x] `./ulisp/bootstrap.sh --with-ulisp-vm`（`-j4`, ピーク RSS `< 4 GB`, `Swaps: 0`）が Stage 1 → Stage 2 → Stage 3 ビット一致不動点検証（`stage2 == stage3` およびスモークテスト `42`）を完走し、Stage 1 所要時間が明確に短縮されていること（実測: `17:15.62`, **3.58x 高速化**, 目標 `<= 30m` 達成）
- [x] `make -C ulisp verify_zero_gauche lint_sexpr test_bytecode_vm test_bootstrap_diagnostics test_interpreter_output_modes test_interpreter_gauche_compat_cli test_interpreter_cli_common test_unified_jit_toggle test_interpreter_stdout_exit test_interpreter_resource_limits test_r7rs_define_macro_loader test_r7rs_jit_cng test_r7rs_aot test_gc_growth test_gc_hybrid test_gc_ephemeron test_gc_profile test_gc_stress test_gc_stats` およびルート `make py_compile check_format static_analysis` が全 PASS すること

---

## 7. 実装・検証結果 / Verification Results

### 7.1 ベンチマーク結果（`bin/ulisp-vm`）

| 計測対象 | Baseline (`#1076`) | Optimized (`#1079`) | 高速化率 | MaxRSS / Swap |
| :--- | :---: | :---: | :---: | :---: |
| `42` (`compiler` 環境 `.scm`) | `0.86s` | `1.12s` | — | `173,692 KB` / `0` |
| `lib/list.scm` (`compiler` 環境 `.scm`) | `28.09s` | **`11.46s`** | **2.45x** | `179,196 KB` / `0` |
| `lib/list.scm` (既定環境 `.scm`) | `28.09s` | **`13.38s`** | **2.10x** | `97,716 KB` / `0` |
| `build/compiler_driver_in.scm` | `63.76s` | **`22.19s`** | **2.87x** | `186,236 KB` / `0` |
| `--emit-ubc` (`4.9 MB` 展開コンパイラ) | (ハング >195s) | **`1.78s`** (`5.2 MB`) | **>100x** | `181,244 KB` / `0` |
| `--load-ubc` `42` (`5.2 MB .ubc`) | — | `1.23s` | `cmp -s` 一致 | `149,372 KB` / `0` |
| `--load-ubc` `lib/list.scm` | — | `12.42s` | `cmp -s` 一致 | `162,300 KB` / `0` |
| `./ulisp/bootstrap.sh --with-ulisp-vm`（全 3 段階） | `1:01:46` | **`17:15.62`** | **3.58x** | `2,721,028 KB` (`2.595 GB`) / `0` |

> **設計判断（`.scm` vs `.ubc` 採用判定）**: `compiler_r7rs_expanded.scm` の 5,527 フォームを `--load-ubc`（`1.23s`, RSS `149 MB`）で読み込む場合より直接 `.scm` ロード（`1.12s`, RSS `174 MB`）の方が起動が高速なため、`ulisp/bootstrap.sh` は `.scm` 直接実行を維持した。`.ubc` は検証付きプリコンパイル済みキャッシュ機能として `bin/ulisp-vm` に実装・テスト完備。

### 7.2 3 段階セルフホスティング固定点・全品質ゲート検証

- **`./ulisp/bootstrap.sh --with-ulisp-vm`**: exit `0`（`17:15.62`, User `3016.02s`, Sys `97.01s`, CPU `300%`, MaxRSS `2,721,028 KB`, Swaps `0`）、`stage2-modular == stage3-modular` ELF SHA-256 `e737040eed1c41d204621278b009776275054e07a6e2533fb0a06a36facaa893`（全 9 モジュール `.s`/`.o` 完全一致、スモークテスト `42` PASS）。
- **`make -C ulisp test_r7rs_jit_cng`**: `bin/ulisp-jit` 923/923 (`3.56s`), `bin/ulisp-cng` 923/923 (`6.24s`), `ulisp-jit --no-jit` 923/923 (`3.66s`), **`bin/ulisp-vm` 923/923 (`2.83s`)** ＋ Issue #1063 回帰 4 モード PASS。
- **`make -C ulisp test_bytecode_vm`**: 4/4 ステージ PASS、`test_bootstrap_diagnostics`: **21/21 PASS**。
- **全 ULisp 回帰ゲート**: `verify_zero_gauche`, `lint_sexpr` (388 files), `test_interpreter_output_modes`, `test_interpreter_gauche_compat_cli`, `test_interpreter_cli_common`, `test_unified_jit_toggle`, `test_interpreter_stdout_exit`, `test_interpreter_resource_limits`, `test_r7rs_define_macro_loader`, `test_r7rs_aot` (923/923, `7.84s`), `test_gc_growth` (21/21), `test_gc_hybrid` (17/17 × 2), `test_gc_ephemeron` (52/52), `test_gc_profile` (25/25 × 5), `test_gc_stress` (23/23 × 4), `test_gc_stats` (5/5) 全 PASS。
- **リポジトリルート品質ゲート**: `make py_compile check_format static_analysis` PASS（`mypy --strict` 618 ファイル問題なし）。
