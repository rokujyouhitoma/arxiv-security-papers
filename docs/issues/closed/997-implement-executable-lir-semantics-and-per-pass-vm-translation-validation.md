---
ID: 997
種別: Feature
優先度: High
ステータス: Closed
完了日: 2026-12-01
---

# [FEAT/ENH] LIR 実行可能形式意味論（define-lir-op・2層 poison/ub モデル）の正本化と pass_manager パス単位 VM 翻訳検証モードの実装 (ID: 997)

## 1. 概要 / Summary

[DSN-33-42](../../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md) の **第 1 段** として、LIR 命令の意味論・副作用・未定義動作を単一の実行可能な S 式 DSL（`define-lir-op`）として正本化し、コンパイラ各部での二重管理と意味論乖離（[#988](988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md)・[#989](989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md) で顕在化したようなメタデータ/コード生成/定数畳み込み間の不整合）を構造的に解消する。

あわせて、[lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm) に `L_mir_ssa`（仮想レジスタ `(vreg N)` / `(%reg type v)` / `(%freg f)` および SSA ブロック引数渡し）の完全実行サポートを追加し、[pass_manager.scm](../../../ulisp/compiler/pass_manager.scm) に `--verify-each-pass-vm[=N]` モードを導入することで、`pass-132`（Braun SSA）〜`132a*`（SCCP/GVN/LICM/ADCE）〜`133a..133g` の各サブパス変換前後で意味保存（精錬関係 `src ⊑ tgt`）を自動検証し、誤コンパイルを起こしたパスを即座に特定できるようにする。

### 事前調査で判明した具体的な不整合・ギャップ

1. **意味論乖離の実例（`%not` の解釈不一致）**:
   - [140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm) および [lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm) では `(%not dst)` を **1 オペランドの 64-bit ビット反転（`not` 命令）** として扱う一方、[132_lir_braun_ssa.scm](../../../ulisp/lir/132_lir_braun_ssa.scm) の `%mir-sccp-eval-inst` では 2 オペランドの Scheme 真偽反転（`47 <-> 1`、`(list-ref inst 2)` 参照）として畳み込んでおり、仕様の正本不在による不整合が顕在化している。
2. **未定義動作（`%poison` / `%ub`）と定数畳み込みの二重管理**:
   - [lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm) の `%idiv` はゼロ除算のみトラップし `INT64_MIN / -1` を未検査、`%shl` / `%shr` / `%sar` は常に `(bitwise-and cnt 63)` へマスクしており範囲外シフトの `%poison` 伝播が存在しない。
   - [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm)（`lir-peephole-eval-unary-const` / `lir-peephole-eval-bin-const`）は 32-bit 固定の独自演算テーブルを重複実装している。
3. **`L_mir_ssa` VM 実行におけるコールフレーム制約**:
   - `<lir-vm>` には `vregs` テーブルと `vm-dispatch-jump!` 内の `%block` 引数並列代入が既に存在するが、`vm-dispatch-return!` および関数呼出時に `vregs` がコールフレーム単位で退避・復元されないため再帰呼出で仮想レジスタが上書きされる。また `(%reg type v)` / `(%freg f)` 形式や `%switch` ブロック引数の整合対応が必要。
4. **5 モジュール分割ビルド（`MODULAR_MODULES`）の依存構造**:
   - [nanopass_meta.scm](../../../ulisp/compiler/nanopass_meta.scm)・[pass_manager.scm](../../../ulisp/compiler/pass_manager.scm) は `COMPILER_BASE`（`compiler_base.o`）、[lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm)・[132_lir_braun_ssa.scm](../../../ulisp/lir/132_lir_braun_ssa.scm)・[133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm) は `LIR_PASSES`（`lir_passes.o`）、[lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm) は `c99_vm.o`（`bin/ulisp-cc` および各種テストランナー専用）として分離されている。したがって `lir_semantics.scm` は `COMPILER_BASE` 側へ配置し、`pass_manager.scm` と VM の結合はプラガブルフック経由で疎結合に配線する必要がある。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [DSN-33-42 (LIR 実行可能形式意味論 ＆ 翻訳検証設計書)](../../designs/DSN-33-42-ulisp_lir_executable_semantics_and_translation_validation_architecture.md)
  - [DSN-33-13 (Typed Machine LIR & 多重バックエンド設計書)](../../designs/DSN-33-13-ulisp_typed_machine_lir_and_multi_target_backend_architecture.md)
  - [964-unify-vm-and-sanitizer-checks-via-define-mem-check.md](964-unify-vm-and-sanitizer-checks-via-define-mem-check.md)
  - [973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md](973-implement-ssa-sccp-gvn-adce-and-decompose-lir-peephole.md)
  - [988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md](988-harden-c99-call-arg-register-liveness-with-explicit-abi-masks.md)
  - [989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md](989-fix-scheme-lir-store-wb-clobber-metadata-and-c99-opt-gating.md)
  - [value_repr.scm](../../../ulisp/compiler/value_repr.scm)
  - [140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm)
  - [spec_lir.md](../../../ulisp/docs/spec_lir.md)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [lir_semantics.scm](../../../ulisp/lir/lir_semantics.scm)（新規作成：`define-lir-op` 正本レジストリ、O(1) `*lir-op-hash-buckets*`、2 層 `%poison`/`%ub` 値モデル、純粋演算評価器、メタデータ射出 API）
- [x] [Makefile](../../../ulisp/Makefile)（`COMPILER_BASE` への `lir/lir_semantics.scm` 追加、`test_lir_interpreter` 依存追加、`generate_spec_lir` / `test_lir_semantics` / `test_pass_vm_tv` ターゲット新設）
- [x] [module_header.scm](../../../ulisp/compiler/module_header.scm) / [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm)（5 モジュール分割・`c99_vm` 間の `(!extern ...)` 宣言追加）
- [x] [lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm)（`define-lir-op` 駆動評価、2 層 `%poison`/`%ub` モード、コールフレーム単位 `vregs` 退避・復元、`L_mir_ssa` 完全実行、精錬関係判定 `lir-vm-refines?`、TV フック登録）
- [x] [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm)（`*verify-each-pass-vm*`・プラガブルフック `*pass-vm-tv-hook*` / `register-pass-vm-tv-hook!`、パス前後 VM 差分検証・不一致レポート）
- [x] [driver.scm](../../../ulisp/compiler/driver.scm) / [c_driver.scm](../../../ulisp/driver/c_driver.scm)（`--verify-each-pass-vm` / `--verify-each-pass-vm=N` CLI オプションおよび `!verify-each-pass-vm` ディレクティブ配線）
- [x] [nanopass_meta.scm](../../../ulisp/compiler/nanopass_meta.scm)（`lir-inst-defines-reg?`・`lir-inst-memory-barrier?` の `define-lir-op` 照合・導出統合）
- [x] [132_lir_braun_ssa.scm](../../../ulisp/lir/132_lir_braun_ssa.scm)（`%mir-sccp-eval-inst` の `lir-semantics-eval-pure` 統合および `%not` 意味論不整合修正）
- [x] [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm)（`lir-peephole-eval-unary-const` / `lir-peephole-eval-bin-const` の `lir-semantics-eval-pure` 統合および `pass-133a..133g` TV 連携）
- [x] [lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm)（`lir-valid-inst?` の未登録オペコード・アリティ・オペランド制約の `define-lir-op` 照合）
- [x] [string.scm](../../../ulisp/lib/string.scm)（セルフホスト `(symbol->string)` の静的シンボル解決時に `*symbol-str-buckets*` も同時登録し、`define-lir-op` 起動時シンボル文字列化の後の `(string->symbol)` ハッシュ誤衝突を恒久防止）
- [x] [generate_spec_lir.scm](../../../ulisp/scripts/generate_spec_lir.scm)（新規作成：`lir_semantics.scm` から `spec_lir.md` オペコード辞書表を自動生成）
- [x] [spec_lir.md](../../../ulisp/docs/spec_lir.md)（生成マーカー間のオペコード辞書表の自動生成化および 2 層 `%poison`/`%ub` 節の追加）
- [x] [test_lir_semantics.scm](../../../ulisp/tests/test_lir_semantics.scm) / [test_pass_vm_tv.scm](../../../ulisp/tests/test_pass_vm_tv.scm)（新規単体・翻訳検証テスト）

---

## 4. 脅威モデルとセキュリティ要件 / Threat Model & Security Requirements

| 脅威 ID | 脅威カテゴリ・攻撃経路 | 緩和策・設計要件 |
| :--- | :--- | :--- |
| **THREAT-997-1** | **翻訳検証時の無限ループ・指数爆発によるコンパイル時 DoS**（`--verify-each-pass-vm` 有効時に非停止パス変換や深層再帰入力でコンパイラがハング） | TV 用 VM 実行には厳格な **Fuel 上限（既定 100,000 ステップ）**、最大コールスタック深度、決定論的 LCG PRNG シードおよび最大ベクトル数 `N` 上限を設定し、Fuel 枯渇時は安全にタイムアウト判定して停止する。 |
| **THREAT-997-2** | **検証実行中のホスト副作用漏洩**（`%syscall` / `%c-call` / `%inline-asm` を含む関数を TV 実行した際に実 OS 資源へアクセスするリスク） | TV 用 VM は完全にサンドボックス化された線形バイトベクタ＋シャドウメモリ上で動作し、`%syscall` や外部呼出は実カーネルへ発行せず**抽象副作用トレース（syscall/extern ログ）**として記録・突合のみ行う。 |
| **THREAT-997-3** | **Soundness 回避・新規 UB 導入の見逃し**（`%poison` 伝播漏れや変換後の新規 UB を等価と誤認するリスク） | 精錬関係 `lir-vm-refines?` は DSN-33-42 §3 に従い「元が非 UB なら変換後も非 UB」「観測可能メモリ・外部トレース完全一致」「元が具象値なら厳密一致（元が `%poison` の場合のみ具象値への確定を許容）」の 3 条件を厳格強制する。 |
| **THREAT-997-4** | **SSOT ドリフト・既知 ABI/WB バグの再発**（新命令追加時の登録漏れや `#988`/`#989` 相当の破壊レジスタ契約欠落） | `lir_verifier.scm` で未登録オペコードを検査し、`test_lir_semantics.scm` で `define-lir-op` と `nanopass_meta`（`%store` WB `%rdx`/`%rax`、`%atomic-cas!`、呼出 ABI マスク）および `spec_lir.md` のパリティを自動検証する。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/997-implement-executable-lir-semantics-and-per-pass-vm-translation-validation`

> **セルフホスト準拠制約**: 新規・変更 `.scm` はすべてローカル `set!` 禁止（ミュータブル状態は `(cons init '())` ボックスを使用）、可変長引数の内部乱用回避（固定長引数または `case-lambda`）、`scripts/lint_sexpr.py` ゼロエラーを厳守する。

1. **Step 1: `ulisp/lir/lir_semantics.scm`（`define-lir-op` 正本レジストリ・2 層 UB モデル）の構築とビルド配線**
   - [Makefile](../../../ulisp/Makefile) の `COMPILER_BASE` において `compiler/nanopass_meta.scm` より前（`compiler/primitives.scm` 直後等）に `lir/lir_semantics.scm` を追加し、`test_lir_interpreter` ターゲットのロード列にも `lir/lir_semantics.scm` を組み込む。
   - 5 モジュール分割ビルド向けに [module_header.scm](../../../ulisp/compiler/module_header.scm) と [c_driver_module_header.scm](../../../ulisp/compiler/c_driver_module_header.scm) へ公開 API の `(!extern ...)` 宣言を追加する。
   - `<lir-op-spec>` レコードとボックス化レジストリ `*lir-op-registry*`、`register-lir-op!` / `define-lir-op` マクロ、`lookup-lir-op`（256 バケット O(1) 検索）を実装する（ネイティブ ULisp でクロージャ/ペアがタグ `0x1` を共有するため `make-lir-op-spec-from-clauses` ではシンボルリスト判定を `procedure?` より前に配置）。
   - 2 層未定義動作モデル値表現（`lir-poison-val` = `(%poison reason)`、`lir-poison?`、`lir-ub-val` = `(%ub tag detail)`、`lir-ub?`）および 64/32/16/8-bit 符号・無符号正規化、純粋評価関数 `lir-semantics-eval-pure` を実装する。
   - メタデータ射出 API（`lir-op-writes`, `lir-op-clobbers`, `lir-op-mem-effect`, `lir-op-flags-effect`, `lir-op-arity-ok?`）を整備し、全 110 個の主要 LIR 命令を網羅登録する。

2. **Step 2: 5 系統単一射影のコンパイラ側統合（`nanopass_meta`・`132a`・`133a`・`lir_verifier`）**
   - [nanopass_meta.scm](../../../ulisp/compiler/nanopass_meta.scm): `lir-inst-defines-reg?` および `lir-inst-memory-barrier?` が `define-lir-op` の `:writes` / `:clobbers` / `:mem-effect` を照会するよう統合し、`%store` WB（`%rdx`/`%rax`）、`%atomic-cas!`、呼出 ABI マスク、`%inline-asm` の既存契約を完全に保持する。
   - [132_lir_braun_ssa.scm](../../../ulisp/lir/132_lir_braun_ssa.scm): `%mir-sccp-eval-inst` の定数演算評価を `lir-semantics-eval-pure` 呼び出しへ統合し、あわせて `%not` の 2 オペランド Scheme 真偽反転バグを 1 オペランド 64-bit ビット反転へ修正する（`%poison`/`%ub` を返した命令は定数化せず `'bottom` 扱いで投機評価を抑止）。
   - [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm): `lir-peephole-eval-unary-const` / `lir-peephole-eval-bin-const` の算術・論理・シフト定数評価を `lir-semantics-eval-pure` へ統合する。
   - [lir_verifier.scm](../../../ulisp/lir/lir_verifier.scm): `lir-valid-inst?` に `lir-op-registered?` および `lir-op-arity-ok?` アリティ照合を接続する。

3. **Step 3: [lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm) の `define-lir-op` 駆動化・2 層 UB・`L_mir_ssa` 完全実行**
   - VM に 2 層 UB モードフラグ（`vm-strict-ub?`）および `%poison` 値伝播・`%ub` 即時トラップ機構を追加し、範囲外シフトを `%poison` 化、分岐条件・メモリアドレス・除数到達で `%ub` トラップ、`%idiv` の `INT64_MIN / -1` およびゼロ除算を即時 `%ub` 化する。
   - `vm-dispatch-inst!` の純粋 ALU/シフト/変換処理を `lir-semantics-eval-pure` へ統一する。
   - `L_mir_ssa` 完全実行サポート：
     - `vm-eval-operand` / `vm-set-location!` が `(%reg <type> <vreg>)`・`(%freg <vreg>)`・`(vreg N)` を `vm-vregs-table` に読み書きする。
     - `vm-call-stack` に `vm-vregs-table` と `vm-current-block` を退避・復元し、再帰呼出・相互呼出時の仮想レジスタ衝突を防止する。
     - `%switch` の 5 要素 SSA ブロック引数付き形式および `%block` 並列引数代入（`vm-dispatch-jump!`）を完全動作させる。
   - `vm-mem-write-*` および `%syscall` / 外部呼出の決定論的観測トレース（`(vm-mem-trace vm)` / `(vm-syscall-trace vm)`）を記録し、プライベートのローカルスタックスピル（`addr >= *lir-vm-stack-limit*`）は非観測として除外する。

4. **Step 4: 精錬関係判定 `lir-vm-refines?` と決定論的 TV 入力ジェネレータ**
   - [lir_interpreter.scm](../../../ulisp/vm/lir_interpreter.scm) に `lir-vm-run-tv-vector` および `lir-vm-refines?` を実装する：
     - 同一初期状態（%main または対象関数の引数レジスタ `%rdi`/`%rsi`/`%rdx`/`%rcx`/`%r8`/`%r9` に境界値 `0, 1, -1, INT64_MAX, INT64_MIN` ＋ PRNG 生成値を設定、最大 Fuel 100,000）で `src-ir` と `tgt-ir` を実行。
     - DSN-33-42 §3 の 3 条件を判定し、不一致時は具体的な差分理由（`new-ub-introduced` / `mem-trace-mismatch` / `syscall-trace-mismatch` / `return-value-mismatch`）を返す。

5. **Step 5: [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm) ＆ ドライバへの `--verify-each-pass-vm[=N]` 統合**
   - [pass_manager.scm](../../../ulisp/compiler/pass_manager.scm) に `*verify-each-pass-vm*`、`enable-verify-each-pass-vm!` / `disable-verify-each-pass-vm!` / `verify-each-pass-vm-vectors`、`pass-vm-tv-verify-step!` を追加する。
   - `run-single-pass`、`run-c99-o2-fixpoint-pipeline`、および `lir-peephole-optimize`（`pass-133a..133g`）前後でフックを呼び出し、`src ⊑ tgt` 違反時は **原因パス ID・関数名・入力ベクトルインデックス・両者の実行結果** を診断出力して停止する。
   - [driver.scm](../../../ulisp/compiler/driver.scm) と [c_driver.scm](../../../ulisp/driver/c_driver.scm) に `--verify-each-pass-vm` / `--verify-each-pass-vm=N` および `!verify-each-pass-vm` を追加し、`vm/lir_interpreter.scm` ロード末尾で `(register-pass-vm-tv-hook! lir-vm-verify-pass-pair!)` を自動登録する。

6. **Step 6: [spec_lir.md](../../../ulisp/docs/spec_lir.md) オペコード辞書の自動生成化（5 系統射影 5）**
   - `ulisp/scripts/generate_spec_lir.scm` を作成し、`lir_semantics.scm` の `*lir-op-registry*` からカテゴリ別の Markdown オペコード辞書表（`<!-- BEGIN LIR_SEMANTICS_TABLE -->` 〜 `<!-- END LIR_SEMANTICS_TABLE -->`）を決定論的順序で生成・置換する。
   - [Makefile](../../../ulisp/Makefile) に `generate_spec_lir` ターゲットを追加し、[spec_lir.md](../../../ulisp/docs/spec_lir.md) に生成済み辞書表および 2 層 `%poison`/`%ub` モデル節を反映する。

7. **Step 7: テスト・回帰検証・ブートストラップ完走**
   - [test_lir_semantics.scm](../../../ulisp/tests/test_lir_semantics.scm)（141 tests PASSED）:
     - `define-lir-op` 全主要命令登録検査、`nanopass_meta`（`%store` WB・`%atomic-cas!`・呼出 ABI）整合検査、`%not` 意味論修正テスト、`%poison` 生成・伝播・`%ub` 昇格テスト、`INT64_MIN / -1` 即時 `%ub` テスト、`L_mir_ssa` 再帰・`%block`・`%switch` 実行テスト、`lir-vm-refines?` 正負両例テスト。
   - [test_pass_vm_tv.scm](../../../ulisp/tests/test_pass_vm_tv.scm)（12 tests PASSED）:
     - 正例：代表的な C99 / Scheme LIR プログラムを `--verify-each-pass-vm` で全パス（`132`〜`133g`）通過させ 0 件違反を確認。
     - 負例：意図的に誤変換を注入した擬似サブパス（`pass-133a-buggy-test` / `pass-132a-buggy-ub`）を `run-single-pass` に通し、TV が正確に原因パス ID と違反理由を特定して停止することを検証。
   - [Makefile](../../../ulisp/Makefile) に `test_lir_semantics` / `test_pass_vm_tv` を登録し、`test` へ組み込む。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `ulisp/lir/lir_semantics.scm` の `define-lir-op` が主要 LIR 命令（110 命令）と 2 層 `%poison`/`%ub` モデルを網羅し、`lir_interpreter`・`132a/133a` 定数畳み込み・`nanopass_meta`・`lir_verifier`・`spec_lir.md` と単一情報源で整合すること（`%not` の意味論不一致が解消されていること）。
- [x] `lir_interpreter.scm` が `L_mir_ssa`（再帰呼出・`%block` 引数・`%switch` 含む）と `L_lir_core`/`L_lir_mach` を同一意味論で実行でき、`pass_manager.scm` の `--verify-each-pass-vm[=N]` が意図的バグ注入時に原因サブパス ID・関数名・入力ベクトルを正確に特定して停止すること。
- [x] `python3 ulisp/scripts/lint_sexpr.py`（`make -C ulisp lint_sexpr` 294 ファイル）で新規・変更 `.scm` 全件がエラー 0 件であること。
- [x] `make -C ulisp test_lir_semantics test_pass_vm_tv test_lir_interpreter test_lir_verifier test_lir_dialect_separation test_c99_int_lowering`、`make -C ulisp test`、および `bash ulisp/tests/test_lua_selfhost_e2e.sh` が全件 PASS すること。
- [x] `make -C ulisp bootstrap`（5 モジュール並列 3-Stage ブートストラップで Stage 2 == Stage 3 ビット一致、`bin/ulisp-cc` ビルドと `--verify-each-pass-vm=4 -O2` 実機検証含む）が PASS すること。
- [x] `make -C ulisp generate_spec_lir` 実行後の 2 回目実行で `docs/spec_lir.md` の差分が 0 であること。
- [x] ルート品質ゲート（`make check_format` / `make static_analysis` / `make py_compile`）が全 PASS し、変更・新規 Markdown 内の絶対パスリンクが 0 件であること。
