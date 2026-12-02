---
ID: 998
種別: Feature
優先度: High
ステータス: Closed
---

# [FEAT/ENH] ULisp セルフホストコンパイラ (ulisp-boot / ulisp-cc) のメモリ消費量削減と GC 有効化・ゼロアロケーション走査化 (ID: 998)

## 1. 概要 / Summary & 計測ベースライン

ULisp セルフホストコンパイラ (`ulisp-boot`) およびネイティブ C99 ドライバ (`ulisp-cc`) は、現在全モジュールが `(!gc none)` 指定でビルドされており、32 GB 仮想アドレス空間を `MAP_NORESERVE` で確保したバンプポインタ方式（プロセス終了まで一切メモリを回収・再利用しない）で動作している。

[Issue #938 (closed)](938-eliminate-bootstrap-quadratic-branch-fusion-and-memq-heap-bloat.md) 完了時点では `backend_passes` のピーク RSS は **1.27 GB** まで削減されていたが、その後の最適化パイプライン拡充（[Issue #971](971-implement-general-inliner-and-frontend-fixpoint-optimization.md) のフロントエンド Fixpoint ループ、[Issue #972](972-implement-0-cfa-devirtualization-and-higher-order-monomorphization.md) の 0-CFA、[Issue #961](961-introduce-linear-scan-register-allocation-for-scheme-lir.md) の線形スキャンレジスタ割り付け、[Issue #981](981-unify-lir-core-fixpoint-optimization-for-scheme-and-c99.md) の LIR Core Fixpoint ループ）により、単体プロセスあたりのヒープ確保量とピーク RSS が再び **最大 6.88 GB** まで膨張した。WSL2 (RAM 11–12 GB + Swap 8 GB = 計 ~20 GB) 環境にて 4 並列 (`make -j4`) 実行すると合計 ~22 GB を超過し、スワップ枯渇・OS ハングを引き起こす（暫定的な並列数ガード `BOOTSTRAP_MEM_PER_JOB_MB=7000` / `ULISP_CC_MEM_PER_JOB_MB=3000` は [bootstrap.sh](../../../ulisp/bootstrap.sh)・[Makefile](../../../ulisp/Makefile)・[test_compile_musl.sh](../../../ulisp/tests/test_compile_musl.sh)・[test_compile_lua.sh](../../../ulisp/tests/test_compile_lua.sh) にて適用済み）。

### 1.1 単体モジュール別・パス別ベースライン実測 (`ulisp/bin/ulisp-boot --time-passes`)

実機計測（4 vCPU / RAM 11 GiB / Swap 8 GiB、`build/*_in.scm` 単一プロセス実行）の結果、**上位 3 パス（`pass-133`, `pass-050`, `pass-060`）だけで全ヒープ確保量の 77.5%〜79.0% を占有**していることを特定した。

| モジュール (`build/*_in.scm`) | 入力サイズ | 単体 MaxRSS | 総 Heap 確保量 | `pass-133` (4回計) | `pass-050-cp0` (3回計) | `pass-060-lvn` (3回計) | `pass-080` | `pass-100` | `pass-110` | 上位 3 パス占有率 | Wall 時間 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `backend_passes` | 922 KB | **6,883 MB** | 6,848 MB | **2,529 MB** (36.9%) | **1,915 MB** (28.0%) | **964 MB** (14.1%) | 463 MB | 190 MB | 200 MB | **79.0%** | 25.20 s |
| `frontend_passes` | 492 KB | **6,074 MB** | 6,053 MB | **2,680 MB** (44.3%) | **1,450 MB** (24.0%) | **563 MB** (9.3%) | 364 MB | 264 MB | 138 MB | **77.5%** | 30.81 s |
| `lir_passes` | 797 KB | **4,867 MB** | 4,838 MB | **2,040 MB** (42.2%) | **1,314 MB** (27.2%) | **394 MB** (8.2%) | 289 MB | 200 MB | 115 MB | **77.5%** | 17.35 s |
| `compiler_base` | 999 KB | **4,715 MB** | 4,678 MB | **2,256 MB** (48.2%) | **966 MB** (20.7%) | **408 MB** (8.7%) | 170 MB | 167 MB | 80 MB | **77.6%** | 17.16 s |
| `compiler_driver` | 60 KB | 119 MB | ~118 MB | — | — | — | — | — | — | — | — |
| `ulisp-cc` (`lvm.c`+`lparser.c`+`lcode.c`) | Lua 重負荷 3 TU | **1,757 MB** | ~1.76 GB | — | — | — | — | — | — | バッチ `-c` 累積 | — |

### 1.2 `pass-133-lir-peephole` サブパス別切り分け実測 (`lir_passes`, `048/050/060` 無効時)

| 無効化サブパス (`(!disable-pass ...)`) | `pass-133` Iter 1 | Iter 2 | Iter 3 | 総 Heap 確保量 | 該当サブパスの推定消費量 (占有率) |
| :--- | ---: | ---: | ---: | ---: | :--- |
| ベースライン（全サブパス有効） | 568 MB (1,577 ms) | 429 MB (1,166 ms) | 420 MB (1,242 ms) | 2,412 MB | `pass-133` 計 **1,417 MB** |
| `pass-133f-lir-linear-scan` 無効 | 255 MB (456 ms) | 208 MB (423 ms) | 206 MB (435 ms) | 1,666 MB | **`133f`: ~748 MB (~53% Heap, ~70% 時間)** |
| `pass-133e-lir-dse` 無効 | 408 MB (1,045 ms) | 311 MB (818 ms) | 306 MB (824 ms) | 2,330 MB | **`133e`: ~392 MB (~28% Heap)** |
| `pass-133d-lir-stack-forward` 無効 | 518 MB (1,249 ms) | 392 MB (986 ms) | 384 MB (1,004 ms) | 2,289 MB | **`133d`: ~123 MB (~9% Heap)** |
| `pass-133a` / `133b` / `133c` / `133g` 無効 | 552–568 MB | 420–432 MB | 412–422 MB | 2,380–2,412 MB | 合計 < 5%（軽微） |

### 1.3 根本原因分析 (Root Cause Analysis)

1. **RCA 1 — `pass-133e` / `pass-133f` の連結リスト区間集合による生存解析スラッシングと CFG 解析重複 ([133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm))**:
   - `lir-cfg-eliminate-dead-stack-stores-with-ctx` (`133e`, L1197–1330) と `lir-regalloc-local-segments` (`133f`, L3284–3500) がそれぞれ独立に基本ブロック分割・8〜11 個のベクタ確保・逆順コピー・後退データフロー不動点（最大 128/64 反復）を実行している。
   - スタック生存集合をソート済み連結リスト `'(exact (lo . hi) ...)` で表現しているため、毎命令の `lir-dse-step-live-with-ctx-full` / `lir-iv-insert` / `lir-iv-remove` / `lir-dse-live-union` が毎回リスト全体を再構築し、1 回の実行で数百 MB の一時コンスセルを浪費する。
2. **RCA 2 — プログラム全体 Fixpoint ループによる未変更関数の 100% 再走査 ([pass_manager.scm](../../../ulisp/compiler/pass_manager.scm))**:
   - フロントエンド Fixpoint (`run-pass-fixpoint-opts`, L1339–1352, L1524–1599: `048` → `050` → `060`) および LIR Core Fixpoint (`pass-128` → `pass-133`, L1353–1361, L1601–1635) が関数単位の変更追跡を持たず、1 関数でも変化があれば全 500+ 関数に対し次反復を全実行している。実際、全 4 モジュールでフロントエンド 3 回・LIR 4 回（上限到達）が回り、`backend_passes` 単体で冗長反復だけで **~3.7 GB** を消費している。
3. **RCA 3 — `pass-050-cp0` の先頭ワイルドカード照合とガード内重複 `free-vars` / `dce-letrec` 確保 ([050_cp0.scm](../../../ulisp/frontend/050_cp0.scm), [nanopass_meta.scm](../../../ulisp/compiler/nanopass_meta.scm))**:
   - `cp0-opt` (L311–322) の `rule-cp0-const-fold` が先頭リテラルシンボルを持たないパターン `(,op ,args ...)` を用いるため、`nanopass-match-clause` (`nanopass_meta.scm` L1153–1175) の O(1) 先頭タグ棄却が効かず、全 AST ペアノードで `nanopass-match-pattern-inner` + `nanopass-match-ellipsis` が束縛 alist と引数コピーを毎回確保している。
   - `cp0-has-dead-let-binding?` (L79–90) が全 `let` ノードで `(free-vars body '())` を毎回構築（ネスト $O(N^2)$）し、`cp0-has-dead-letrec-binding?` (L92–103) がガード内で `dce-letrec` を丸ごと実行した上、成立時に本体でも再実行している。
4. **RCA 4 — `pass-060-lvn` の無条件 AST 再構築と `begin` / `lvn-invalidate-pairs` の $O(N^2)$ 確保 ([060_lvn.scm](../../../ulisp/frontend/060_lvn.scm))**:
   - `lvn-eval` (L451–633) が未変更ノードでも毎回 3 要素結果リスト `(list opt-expr vn env)` と新 AST コンスセルを構築する。
   - `begin` 処理 (L592) が `(append acc (list opt-e))` の $O(N^2)$ リスト複製を行い、さらに非純粋呼出（`backend_passes` に頻出する `(emit ...)` 等）のたびに `lvn-alloc-vn` が `vns` へ無制限にエントリを追加しつつ `lvn-invalidate-pairs` (L115–132) が毎回 `tuples` 全体を `filter`・`vns` 全体を `map` するため、長い `begin` で二重の $O(N^2)$ ヒープ膨張が起きている。
5. **RCA 5 — 副次ホットスポット (`080_annotator.scm`, `100_contify.scm`) と `ulisp-cc` バッチ TU 累積 ([c_driver.scm](../../../ulisp/driver/c_driver.scm))**:
   - `080_annotator.scm` (170–463 MB, 2.7–3.8 s) で `cfa-record-bound-var!` (L757–762) が全変数に対する線形 `memq` ($O(V^2)$)、`cfa-lookup-expr-lam-id` (L799–801) が線形 `assq` ($O(L^2)$)、`cfa-opaque-extractor-op?` 等の `memq` が返値位置で毎回評価されている。
   - `100_contify.scm` (167–264 MB) の `contify-opt` / `contify-subst` が `define-pass` の `(,op ,args ...)` 照合と無条件再構築を行っている。
   - `driver/c_driver.scm` (L1339–1358) の `-c` バッチ実行で複数 TU を 1 プロセス内で連続コンパイルする際、TU 境界で一切メモリを回収しないためピーク RSS がシャード内全 TU の総和になる。
6. **RCA 6 — コンパイラ本体での GC 有効化を阻害している 4 件のランタイム潜在欠陥 ([141_backend_x86_gc.scm](../../../ulisp/backend/141_backend_x86_gc.scm), [140e_x86_runtime_stubs.scm](../../../ulisp/backend/140e_x86_runtime_stubs.scm), [140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm))**:
   - **欠陥 A (Callee-saved ルート欠落)**: `ulisp_alloc_slow_trampoline` (`141` L102–130) が Caller-saved (`rax..r11`) のみを退避して `rdi = rsp` を `ulisp_gc_collect` へ渡し、`ulisp_gc_collect` (L138–144) は `rbx, rbp, r13, r14, r15` を `deepest_sp (rdi)` より低いアドレスへ push するため、[Issue #961](961-introduce-linear-scan-register-allocation-for-scheme-lir.md) で線形スキャンが割り付けた Callee-saved レジスタ内のヒープポインタが GC で走査・再配置されない。
   - **欠陥 B (Major GC 未実装 ＆ 危険な `mremap`)**: 世代別 GC (`gen_mode == 1`, `141` L504–947) は Minor GC のみで Major GC が未実装であり、単一 16 GB `mmap` (`140e` L227, L373–384) の内部ポインタ `mature_from` に対する `sys_mremap(..., MREMAP_MAYMOVE)` (L913–933) は `EINVAL` 失敗またはポインタ未更新移動によるクラッシュを招く。
   - **欠陥 C (Remset 4096 上限ドロップ ＆ Write Barrier 欠落)**: `ulisp_gc_write_barrier` (`141` L66–67) は 4096 件超過時に黙って破棄し、`140a_x86_isel.scm` (L644–667) のライトバリア出力条件が `base == '%rdx` かつ限定オフセットのみに偏っている。
   - **欠陥 D (物理ページ返却 `MADV_DONTNEED` 未呼出)**: コピー回収やヒープ巻き戻し後に旧空間の物理ページを OS へ返却しないため、使用量減少が実 RSS に反映されない。

本 Issue では、（1）主要ホットパス（`133e/f`, Fixpoint ループ, `050_cp0`, `060_lvn`, `080_annotator`, `100_contify`）のビットセット化・ゼロアロケーション走査化・関数単位差分反復化により生アロケーション量を **6.85 GB → 1.5 GB 未満** へ抜本削減し、（2）GC ランタイムの 4 件の欠陥修正＋Major GC・`MADV_DONTNEED` 実装および `ulisp-cc` TU 境界メモリ回収を導入することで、12 GB RAM 環境での高並列 3-Stage ブートストラップおよび `compile_musl` / `compile_lua` の高速・安全完走を実現する。

---

## 2. トレーサビリティ / Traceability

- 関連 Issue:
  - [Issue #938 (closed)](938-eliminate-bootstrap-quadratic-branch-fusion-and-memq-heap-bloat.md) — Pass 128 二次計算量と `memq` ヒープ肥大化の解消（前回 6.31 GB → 2.09 GB 達成）
  - [Issue #961 (closed)](961-introduce-linear-scan-register-allocation-for-scheme-lir.md) — Scheme LIR 線形スキャンレジスタ割り付け（`pass-133f` / Callee-saved 利用）
  - [Issue #971 (closed)](971-implement-general-inliner-and-frontend-fixpoint-optimization.md) — 汎用インライン展開 ＆ フロントエンド Fixpoint 反復化
  - [Issue #972 (closed)](972-implement-0-cfa-devirtualization-and-higher-order-monomorphization.md) — 全プログラム 0-CFA（`080_annotator.scm`）
  - [Issue #981 (closed)](981-unify-lir-core-fixpoint-optimization-for-scheme-and-c99.md) — `L_lir_core` Fixpoint 最適化ループ共通化
  - [Issue #991 (closed)](991-beat-gcc-pure-text-code-size-on-lua-33-tu.md) — Lua 33 TU `.text` コードサイズ最適化・並列メモリガード暫定導入
- 関連ランタイム/GC 実装:
  - [gc.scm](../../../ulisp/runtime/gc.scm) / [lib/gc.scm](../../../ulisp/lib/gc.scm)
  - [140e_x86_runtime_stubs.scm](../../../ulisp/backend/140e_x86_runtime_stubs.scm)
  - [141_backend_x86_gc.scm](../../../ulisp/backend/141_backend_x86_gc.scm)

---

## 3. 全 16 大スペシャリストエージェント統合レビュー / Governance Review

| エージェント | 担当観点 | 指摘事項・設計合意 |
| :--- | :--- | :--- |
| **Project Manager (PM)** | 全体統括・段階導入 | Phase 1（LIR ビットセット化＋関数別 Fixpoint）→ Phase 2（CP0/LVN ゼロアロケーション化）→ Phase 3（080/100 副次最適化）→ Phase 4（GC 欠陥修正・有効化・`ulisp-cc` TU 境界回収）→ Phase 5（並列ガード緩和・全ゲート検証）の 5 段階で段階的に RSS を検証する。 |
| **Information Security Specialist** | メモリ安全性・CWE-400/416 | GC 有効化時のダングリングポインタ（UAF: CWE-416）および Remset 溢れサイレントドロップを厳禁とし、巨大入力での OOM DoS（CWE-400）耐性を高めるため `MADV_DONTNEED` と安全な Major GC / 境界検査を必須化する。 |
| **Systems Architect** | パイプライン境界・責務分離 | ビットセット生存解析は `133_lir_peephole.scm` 内で抽象化し Scheme/C99 双方の既存意味論（部分幅アクセス含む）を完全保存する。Fixpoint の関数別ダーティ管理は `pass_manager.scm` とパス契約を壊さず整合させる。 |
| **QA Specialist** | 再現性・不動点・ストレステスト | 全 Phase 完了時に `stage2 == stage3` 5 モジュール完全ビット一致、`test_gc_stress` / `test_gc_ephemeron` / `test_gc_growth` / `test_gc_profile`、`test_passes`、`test_lua_e2e`（171 チェックポイント一致）の全件 PASS を要求する。 |
| **Database / Data Infra Specialist** | データ構造・メモリ局所性 | 連結リスト区間集合を 58-bit Fixnum ビットマスク（超過時のみ可変長ベクタ）へ置換し、`080_annotator.scm` の線形 `memq`/`assq` をハッシュテーブルへ置換してキャッシュ局所性と確保量ゼロを両立する。 |
| **Network Specialist** | 並列ビルド資源制御 | 実測 RSS 削減後に `BOOTSTRAP_MEM_PER_JOB_MB` と `ULISP_CC_MEM_PER_JOB_MB` を `/proc/meminfo` `MemAvailable` に基づき安全マージン（1.25×）付きで再設定する。 |
| **IT Specialist (NLP & IR)** | AST/IR 構造共有 | `050_cp0`・`060_lvn`・`100_contify` で Copy-on-Change（未変更時 `eq?` 返却）を徹底し、無意味な AST 再構築と `equal?` 全木比較コストを同時削減する。 |
| **IT Strategist** | 投資対効果の優先順位 | 全確保量の 79% を占める `133e/f`・Fixpoint・`050`・`060` を先行改善して GC 抜きでも 1.5 GB 未満へ落とした後、GC/TU 回収を重ねることでビルド時間短縮（2–3×）と省メモリを同時達成する。 |
| **IT Service Manager** | CI・WSL2 安定稼働 | WSL2 12 GB 環境でスワップ使用量ゼロ近傍のまま `make -C ulisp bootstrap`（`-j3`〜`-j4`）および `compile_musl` / `compile_lua` がタイムアウト・ハングゼロで完走することを運用基準とする。 |
| **Embedded Systems Specialist** | 低レベル x86-64 ABI・syscall | `ulisp_alloc_slow_trampoline` の 16B スタック整列、Callee-saved 退避順序、Linux `sys_madvise` (syscall #28, `MADV_DONTNEED=4`) 呼び出し時のページ境界（4096 B）丸めを厳守する。 |
| **Systems Auditor** | 決定論性・翻訳検証 | 最適化後の出力アセンブリが既存比で意味論等価であること（`test_pass_vm_tv`, `test_c_ddc`, `self_sast`）と、GC 動作が生成コードの決定論性を一切損なわないことを検証する。 |
| **UI/UX & Docs Designer** | 計測エビデンス可視化 | Before / After のモジュール別 MaxRSS・Heap 確保量・Wall 時間を Issue 記録および [BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) へ反映する。 |
| **Education Specialist** | 設計意図の明文化 | ビットセット表現のエンコード規則（`-8*(idx+1)` 対部分幅フォールバック）、GC 空間レイアウト、Remset オーバーフロー保護仕様をコメントに明記する。 |
| **Software Development (SWD)** | セルフホスト規約遵守 | ローカル `set!` 禁止（`cons` ボックス利用）、2 引数 `+`/`*` 限定、`(gauche ...)` 分岐禁止、`scripts/lint_sexpr.py` 0 エラーを厳守する。 |
| **Application Specialist (APS)** | `ulisp-cc` バッチ負荷 | `compile_lua` (33 TU) および `compile_musl` (221 TU) のシャード並列実行で PCH メモリキャッシュ (`*c99-pch-memory-cache*`) を維持しつつ TU ごとの一時メモリのみ確実に解放する。 |
| **IT Specialist (PLC)** | セルフホスト・ブートストラップ | `bin/ulisp-boot` シード更新を跨ぐ GC ABI / ランタイムスタブ変更において、Stage 1（旧シード）→ Stage 2 → Stage 3 の段階移行が破綻しない互換手順を設計する。 |

---

## 4. 脅威モデリングと安全性要件 / Threat Model & Safety Requirements

- **THREAT-998-1 (GC 有効化時の Callee-saved ルート欠落・ポインタ破壊 / CWE-416)**:
  - 線形スキャンレジスタ割り付け（`pass-133f`）が Scheme 変数を `r13/r14/r15` 等へ保持した状態で `%alloc` スローパスから GC が発火すると、現行 `ulisp_alloc_slow_trampoline` はそれらをスキャン範囲 (`[deepest_sp, ulisp_stack_base)`) へ含めないため、移動後の旧アドレスを参照して即座にメモリ破壊・SIGSEGV を起こす。
  - **緩和策**: `ulisp_alloc_slow_trampoline` 内で全 GPR（`rax, rcx, rdx, rsi, rdi, r8..r11, rbx, rbp, r13, r14, r15`）を 16B 整列フレームへ退避し、その最下部を `deepest_sp` (`rdi`) として `ulisp_gc_collect` へ渡し、復帰時に全レジスタを書き戻す。
- **THREAT-998-2 (世代別 GC の Remset 4096 超過・不完全 Write Barrier によるダングリングポインタ / CWE-416)**:
  - コンパイラ内部のハッシュテーブルや可変リストで 4096 回超の Mature→Nursery 書込みが発生すると、現行 `ulisp_gc_write_barrier` がエントリを黙って破棄し、Minor GC 後に Mature オブジェクトが解放済み Nursery を指す。また `%rdx` 以外のレジスタ経由 `%store` でライトバリアが抜けるリスクがある。
  - **緩和策**: (a) Remset を動的拡張またはオーバーフロー時に Major GC 強制フラグを立てる安全フォールバックへ改修、(b) `%store` のヒープ書込み（`%rsp` 負オフセット・C99 モード以外の全ポインタ格納）に対しレジスタ種別を問わずライトバリアを発行する。
- **THREAT-998-3 (Generational `mremap(MREMAP_MAYMOVE)` によるポインタ未更新移動 / CWE-787)**:
  - 現行 `141_backend_x86_gc.scm` の `mature_from` 拡張はポインタ再配置なしで `MREMAP_MAYMOVE` を行おうとする危険実装となっている。
  - **緩和策**: `mature_from` への `MREMAP_MAYMOVE` を廃止し、単一 `MAP_NORESERVE` 予約領域内で `mature_from` / `mature_to` を明示的に切り替えコピーする **真の Major GC（2-Space Cheney コピー）** を実装した上で、旧空間および回収後 Nursery の余剰ページへ `sys_madvise(MADV_DONTNEED)` を発行する。
- **THREAT-998-4 (LIR ビットセット生存解析の C99 部分幅・非整列スロット誤判定)**:
  - C99 モードでは 1B/2B/4B の `%store-typed` / `%load-typed` や `-464` より深い負オフセットが存在するため、64-bit 8B 整列スロット専用の単一 Fixnum ビットセットを無条件適用すると部分上書き・深スロットの誤 DSE（誤削除）を招く。
  - **緩和策**: 8B 整列かつ全スロットが `[-464, -8]` に収まり部分幅アクセス・エスケープが無い関数のみ Fixnum 高速ビットセット経路を使用し、深フレーム（>58 スロット）には可変長ワードベクタ、部分幅・非整列アクセスを含む C99 関数は既存の厳密区間リストへフォールバックする（またはバイト/スロット併用）。
- **THREAT-998-5 (`ulisp-cc` TU 境界メモリ回収時の PCH キャッシュ・グローバル状態破壊)**:
  - バッチ `-c` 実行で TU 間にヒープ巻き戻しや GC を挟む際、`*c99-pch-memory-cache*` やシンボルテーブル・登録済みパス表などの長寿命オブジェクトが破棄されると次 TU がクラッシュする。
  - **緩和策**: TU 境界回収は必ずルート（スタック＋`__start_ulisp_globals_sec..__stop_ulisp_globals_sec`）を辿る正確な GC 回収（または PCH ロード後ウォーターマーク基準の安全検証付き回収）とし、TU 終了時に一時グローバル状態（`*lifted-functions*` 等）を明示リセットしてから回収を実行する。
- **THREAT-998-6 (決定論性・出力バイナリ変化の防止)**:
  - Fixpoint の関数別スキップや GC 移動後のオブジェクトアドレス変化により、ハッシュ順序やシンボル出力順が非決定論化するリスク。
  - **緩和策**: コンパイラ内部のハッシュ関数はすべてポインタアドレス非依存の `symbol->hash-idx`（決定論的シンボル ID）のみを使用し、3-Stage ブートストラップ `stage2_*.s == stage3_*.s` 完全一致と `test_c_ddc` で機械検証する。

---

## 5. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [ulisp/lir/133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm)（`133e` / `133f` ビットセット生存解析化、CFG/生存結果の共有・融合、`133d` 環境テーブル軽量化、関数単位変更フラグ返却）
- [x] [ulisp/compiler/pass_manager.scm](../../../ulisp/compiler/pass_manager.scm)（フロントエンド Fixpoint / LIR Core Fixpoint の関数・定義単位ダーティ追跡、未変更定義スキップ、収束早期終了）
- [x] [ulisp/frontend/050_cp0.scm](../../../ulisp/frontend/050_cp0.scm)（`cp0-opt` の直接再帰・Copy-on-Change 化または専用ディスパッチによる `rule-cp0-const-fold` ゼロ確保化、`let`/`letrec` 死コード判定の単一走査・`free-vars` 遅延化）
- [x] [ulisp/compiler/nanopass_meta.scm](../../../ulisp/compiler/nanopass_meta.scm)（必要に応じ `nanopass-match-clause` / `fuse-rules` の非照合時ゼロ確保高速パス）
- [x] [ulisp/frontend/060_lvn.scm](../../../ulisp/frontend/060_lvn.scm)（`begin` の `reverse` 化による $O(N)$ 化、非純粋呼出の `vns` 肥大抑止、`lvn-invalidate-pairs` の空チェック・Dirty フラグによるゼロ確保化、Copy-on-Change 徹底）
- [x] [ulisp/frontend/080_annotator.scm](../../../ulisp/frontend/080_annotator.scm)（`cfa-record-bound-var!`・`cfa-lookup-expr-lam-id` のハッシュ化、返値位置 `memq` の `case` 化）
- [x] [ulisp/frontend/100_contify.scm](../../../ulisp/frontend/100_contify.scm)（`contify-subst` / `contify-opt` の `occurs-in?` 早期スキップと Copy-on-Change 化）
- [x] [ulisp/backend/141_backend_x86_gc.scm](../../../ulisp/backend/141_backend_x86_gc.scm)（`ulisp_alloc_slow_trampoline` 全 Callee-saved 退避、真の Major GC 実装、`sys_madvise(MADV_DONTNEED)` ページ返却、Remset オーバーフロー保護）
- [x] [ulisp/backend/140e_x86_runtime_stubs.scm](../../../ulisp/backend/140e_x86_runtime_stubs.scm)（`ULISP_GC_PROFILE=compiler` の適正サイズ調整、Major GC 空間レイアウト整備）
- [x] [ulisp/backend/140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm)（ヒープ `%store` ライトバリア網羅性の検証・補強）
- [x] [ulisp/runtime/gc.scm](../../../ulisp/runtime/gc.scm) / [ulisp/lib/gc.scm](../../../ulisp/lib/gc.scm) / [ulisp/lib/posix.scm](../../../ulisp/lib/posix.scm)（`sys-madvise` 追加、`ULISP_GC_PROFILE=compiler` 定数同期、明示的 Major GC 呼び出し API）
- [x] [ulisp/driver/c_driver.scm](../../../ulisp/driver/c_driver.scm) / [ulisp/c_driver_entry.scm](../../../ulisp/c_driver_entry.scm)（バッチ `-c` モード TU 境界での一時状態クリア＋GC 回収フック）
- [x] [ulisp/Makefile](../../../ulisp/Makefile) / [ulisp/bootstrap.sh](../../../ulisp/bootstrap.sh) / [ulisp/tests/test_compile_musl.sh](../../../ulisp/tests/test_compile_musl.sh) / [ulisp/tests/test_compile_lua.sh](../../../ulisp/tests/test_compile_lua.sh)（GC モード切替検証、並列メモリ見積もり `BOOTSTRAP_MEM_PER_JOB_MB` / `ULISP_CC_MEM_PER_JOB_MB` の引き下げ）
- [x] 回帰テスト群: [ulisp/tests/passes/test_050_cp0.scm](../../../ulisp/tests/passes/test_050_cp0.scm), [ulisp/tests/passes/test_060_lvn.scm](../../../ulisp/tests/passes/test_060_lvn.scm), [ulisp/tests/passes/test_133_lir_peephole.scm](../../../ulisp/tests/passes/test_133_lir_peephole.scm), [ulisp/tests/test_gc_stress.scm](../../../ulisp/tests/test_gc_stress.scm), [ulisp/tests/test_gc_growth.scm](../../../ulisp/tests/test_gc_growth.scm), [ulisp/tests/test_gc_profile.scm](../../../ulisp/tests/test_gc_profile.scm)

---

## 6. 実装方針 / Implementation Plan

Target Branch: `feat/998-reduce-ulisp-compiler-bootstrap-memory-footprint`

```mermaid
flowchart TD
    A["Baseline: backend_passes 6.88 GB / frontend_passes 6.07 GB<br/>ulisp-cc 3重TU 1.76 GB (全て !gc none)"] --> B["Phase 1: pass-133e/f ビットセット生存解析化 & CFG共有<br/>+ LIR/Frontend Fixpoint 関数別ダーティ追跡 (~3.5 GB 削減)"]
    B --> C["Phase 2: pass-050-cp0 & pass-060-lvn ゼロアロケーション化<br/>(Copy-on-Change / O(N) begin / ガード最適化, ~2.0 GB 削減)"]
    C --> D["Phase 3: pass-080-annotator & pass-100-contify 最適化<br/>(0-CFA ハッシュ化 / contify-subst ゼロコピー化, ~0.4 GB 削減)"]
    D --> E["Phase 4: GC ランタイム 4 欠陥修正 + Major GC + MADV_DONTNEED<br/>& ulisp-boot / ulisp-cc GC 有効化・TU 境界回収"]
    E --> F["Phase 5: 並列ガード緩和 (BOOTSTRAP/ULISP_CC_MEM_PER_JOB_MB)<br/>& 3-Stage Bootstrap / musl / Lua E2E 検証"]
```

### Phase 1: `pass-133e/f` ビットセット生存解析化・CFG 共有 ＆ 関数単位 Fixpoint ダーティ追跡（期待削減: ~3.5 GB）

1. **高速ビットセットスタック生存解析の導入（[133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm)）**:
   - `lir-cfg-eliminate-dead-stack-stores-with-ctx` (`133e`) および `lir-regalloc-local-segments` (`133f`) のスタック生存集合について、8 バイト整列・非エスケープ・全スロット `[-464, -8]`（58 スロット以内）の関数向け **ゼロアロケーション Fixnum ビットセット経路**（`bitwise-ior` / `bitwise-and` / `arithmetic-shift` のみでコンスセル確保 0）と、59 スロット超向けの **インプレース更新ワードベクタ経路** を導入する。部分幅（1/2/4 B）または非整列アクセスを含む C99 関数は既存の厳密区間リスト経路を安全維持する。
   - `lir-dse-build-prev-nonloc-list` / `rev-blk-vec` / `rev-prev-vec` / `rev-cread-vec` の冗長リストコピーを削減し、特に Scheme LIR (`c99? = #f`) では不要な `(map (lambda (_) #f) blk)` による `rev-cread-vec` 全命令分リスト確保を完全に撤去する。
2. **`133e` と `133f` の CFG・生存解析共有（[133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm)）**:
   - `lir-post-window-optimize-program` (L5344–5391) 内の `body-fn` において、`133e` が関数本体を変更しなかった場合（多くの関数および 2 周目以降）に構築済み CFG（`blk-vec`, `succ-vec`, `live-in`, `live-out`）を `133f` (`lir-regalloc-local-segments`) へ直接引き渡し、二重の基本ブロック分割・二重データフロー計算を排除する。
   - `lir-forward-stack-slots` (`133d`, L2326–2539) で未変更基本ブロック時の `senv` リスト再構築・不要 `assv` を削減する。
3. **LIR Core Fixpoint および Frontend Fixpoint の関数・定義単位ダーティ追跡（[pass_manager.scm](../../../ulisp/compiler/pass_manager.scm), [133_lir_peephole.scm](../../../ulisp/lir/133_lir_peephole.scm), [128_lir_branch_fusion.scm](../../../ulisp/lir/128_lir_branch_fusion.scm)）**:
   - LIR Core Fixpoint (`pass-128` → `pass-133`) において、イテレーション $k$ で本体が `eq?` 不変だった関数を次イテレーション $k+1$ でスキップする（関数単位の収束管理）。全関数が `eq?` 不変になった時点で `equal?` 全木比較を行わず即座に収束終了する（現在 4 反復打ち切りになっている原因を併せて調査・解消する）。
   - Frontend Fixpoint (`048-inline` → `050-cp0` → `060-lvn`) においても、各トップレベル `define` ごとに直前イテレーションで `048`/`050`/`060` により変更されたか追跡し、未変更 `define` に対する `050-cp0` / `060-lvn` の再実行をスキップする（`048-inline` で新規展開が起きた定義のみ再最適化）。

### Phase 2: `pass-050-cp0` & `pass-060-lvn` のゼロアロケーション走査化（期待削減: ~2.0 GB）

1. **`pass-050-cp0` の `nanopass-match-clause` 膨張解消と Copy-on-Change 化（[050_cp0.scm](../../../ulisp/frontend/050_cp0.scm)）**:
   - `cp0-opt` のボトムアップ変換について、`rule-cp0-const-fold` の先頭ワイルドカード `(,op ,args ...)` による全ノード alist 確保を排除する（直接再帰のタグ別 `case` ディスパッチ＋Copy-on-Change 構造共有へ置換するか、`cp0-opt` のルールディスパッチをゼロ確保化。既存の `define-picopass` 単体テスト互換性はすべて維持する）。
   - `cp0-has-dead-let-binding?` (L79–90) の全 `let` に対する `(free-vars body '())` 呼び出しを廃止し、各束縛変数について `occurs-in?` 相当のゼロ確保探索（または 1 パス判定）かつ変換本体と結果を共有する構造へ改める。
   - `cp0-has-dead-letrec-binding?` (L92–103) の二重 `dce-letrec` 実行を廃止し、単一呼び出しで変更有無を `eq?` 返却する。
2. **`pass-060-lvn` の $O(N^2)$ 解消と Copy-on-Change 化（[060_lvn.scm](../../../ulisp/frontend/060_lvn.scm)）**:
   - `begin` 分岐 (L592) の `(append acc (list opt-e))` を `cons` 蓄積＋最終 `reverse`（かつ全要素 `eq?` なら元 `expr` 返却）へ修正し $O(N^2) \to O(N)$ とする。
   - `lvn-eval-call` の非純粋呼出 (L436–444) で無意味に `vns` へ蓄積していた `lvn-alloc-vn` を廃止（`vn = 0` を返却）し、`lvn-invalidate-pairs` (L115–132) は `pair-tracked?` フラグまたは空リスト早期リターンにより `tuples`/`vns` にペア情報が存在しない場合は **0 バイト確保で `env` をそのまま返す** ようにする。
   - `lvn-eval` の各構文（`if`, `let`, `lambda`, `set!`, `begin`, 関数適用）で子式がすべて `eq?` 不変なら元の `expr` をそのまま返す Copy-on-Change を徹底し、`lvn-all` (L642–673) の `equal?` 比較を `eq?` ファーストパス化する。

### Phase 3: 副次ホットスポット最適化（`080_annotator.scm`, `100_contify.scm`）（期待削減: ~0.4 GB）

1. **`080_annotator.scm` の 0-CFA テーブル高速化・省メモリ化（[080_annotator.scm](../../../ulisp/frontend/080_annotator.scm)）**:
   - `cfa-record-bound-var!` (L757–762) の `seen-box` / `dup-box` を線形リスト `memq` からハッシュベクタ（512 バケット）へ置換し $O(V^2) \to O(V)$ とする。
   - `cfa-lookup-expr-lam-id` (L799–801) の線形 `assq`（`*cfa-expr-lam-ids*`）をハッシュ化または高速ルックアップ化する。
   - `cfa-opaque-extractor-op?` / `cfa-known-prim-op?` / `cfa-container-mutator-op?` / `cfa-expr-has-unsafe-op?` の返値位置 `memq` リストを `case` 式へ変換する。
2. **`100_contify.scm` のゼロアロケーション走査化（[100_contify.scm](../../../ulisp/frontend/100_contify.scm)）**:
   - `contify-subst` (L14–50) を `(if (not (occurs-in? var expr)) expr ...)` 早期スキップ付き直接 Copy-on-Change 再帰へ書き換え、`contify-opt` も `letrec` 以外をゼロ確保で通過させる。

### Phase 4: GC ランタイム 4 欠陥修正・Major GC + `MADV_DONTNEED` 実装・コンパイラ GC 有効化 ＆ `ulisp-cc` TU 境界回収

1. **x86-64 GC ランタイムの安全性修正と Major GC 実装（[141_backend_x86_gc.scm](../../../ulisp/backend/141_backend_x86_gc.scm), [140e_x86_runtime_stubs.scm](../../../ulisp/backend/140e_x86_runtime_stubs.scm), [140a_x86_isel.scm](../../../ulisp/backend/140a_x86_isel.scm), [runtime/gc.scm](../../../ulisp/runtime/gc.scm), [lib/posix.scm](../../../ulisp/lib/posix.scm)）**:
   - **欠陥 A 修正**: `ulisp_alloc_slow_trampoline` で全 14 GPR（Caller-saved 9 本＋Callee-saved `rbx, rbp, r13, r14, r15`）を 16B 整列領域へ退避し、全スロットを `ulisp_gc_collect` のルート走査・書き戻し対象に含める。
   - **欠陥 B 修正**: 世代別 GC (`gen_mode == 1`) に **Major GC (`mature_from` → `mature_to` Cheney コピー＋スワップ＋`major_count` 加算)** を実装し、危険な `mature_from` への `MREMAP_MAYMOVE` を撤去する。
   - **欠陥 C 修正**: `ulisp_gc_write_barrier` の Remset 4096 超過時に「次回収を Major GC へ強制昇格するフラグ」を立ててダングリングポインタを完全防止するとともに、`140a_x86_isel.scm` のヒープ `%store` ライトバリア条件を全ベースレジスタへ一般化する。
   - **欠陥 D 修正**: Linux `sys_madvise` (syscall #28, `MADV_DONTNEED = 4`) を追加し、Major GC 後の旧 `mature_from`（および設定閾値超の回収済み空間）の物理ページをカーネルへ返却する。
   - `ULISP_GC_PROFILE=compiler` のデフォルト構成を WSL2 12 GB 環境向けにチューニングする（例: Nursery 128–256 MB / Mature 512 MB–1 GB / Max 4 GB、`ULISP_COMPILER_ARENA_MB` で上書き可能）。
2. **`ulisp-boot` / `ulisp-cc` での GC 有効化検証と `ulisp-cc` TU 境界回収（[Makefile](../../../ulisp/Makefile), [bootstrap.sh](../../../ulisp/bootstrap.sh), [driver/c_driver.scm](../../../ulisp/driver/c_driver.scm), [c_driver_entry.scm](../../../ulisp/c_driver_entry.scm)）**:
   - まず `test_gc_stress` / `test_gc_growth` / `test_gc_profile` / `test_gc_ephemeron` / `test_gc_hybrid` の全件 PASS と、新規の「線形スキャン Callee-saved 生存中 GC 発火」「Remset 5000 回書込み＋Minor/Major GC」回帰テストの PASS を確認する。
   - `ulisp-cc` バッチ `-c` ループ（`driver/c_driver.scm` L1339–1358）で各 TU 完了後に一時グローバルをクリアして明示的 GC 回収を実行し、重負荷 Lua 3 TU（`lvm.c`+`lparser.c`+`lcode.c`）連続ビルド時のピーク RSS が単一最重 TU 相当（`< 800 MB`）で頭打ちになることを実証する。
   - モジュラー 5 モジュールおよび `ulisp-cc` のビルド指定を `(!gc none)` から `(!gc compiler)`（または実測で RSS・Wall 時間ともに最良の GC プロファイル）へ移行し、3-Stage モジュラーブートストラップ (`Stage 2 == Stage 3`) を完走させてシード `bin/ulisp-boot` / `bin/ulisp-modular` / `bin/ulisp-cc` を更新する（注: Stage 1 は旧シードで新 GC ランタイム入り Stage 1 を生成し、Stage 2/3 で新 GC 動作下の不動点を検証する）。

### Phase 5: 並列実行ガード緩和 ＆ 全品質ゲート検証

1. 実測ピーク RSS（目標: `ulisp-boot` 単体 `< 1.5 GB`、`ulisp-cc` 単体 `< 800 MB`）に基づき、以下を引き下げて 12 GB RAM 環境での高並列実行（`-j3`〜`-j4`）を安全復帰させる：
   - [ulisp/bootstrap.sh](../../../ulisp/bootstrap.sh) および [ulisp/Makefile](../../../ulisp/Makefile): `BOOTSTRAP_MEM_PER_JOB_MB` を `7000` → 実測ピーク RSS × 1.25〜1.3（目標 `2000` MB 前後）へ更新。
   - [ulisp/tests/test_compile_musl.sh](../../../ulisp/tests/test_compile_musl.sh) および [ulisp/tests/test_compile_lua.sh](../../../ulisp/tests/test_compile_lua.sh): `ULISP_CC_MEM_PER_JOB_MB` を `3000` → 実測ピーク RSS × 1.3（目標 `1200`〜`1500` MB 前後）へ更新。
2. Before / After の実測ベンチマーク（単体 MaxRSS・Heap 確保量・Wall 時間・Clean 3-Stage Bootstrap 並列完走時間・`ulisp-cc` 重負荷 3 TU MaxRSS）を取得し、本 Issue および [ulisp/benchmarks/BASELINE.md](../../../ulisp/benchmarks/BASELINE.md) に記録する。

---

## 7. 完了条件 / Success Criteria (DoD)

- [x] **単体ピーク RSS 達成**: 全コンパイラモジュール（`backend_passes` / `frontend_passes` / `lir_passes` / `compiler_base`）の単体ピーク MaxRSS が **2.0 GB 未満**（目標 **1.5 GB 未満**）へ削減されていること（`--time-passes` および `/usr/bin/time -v` の実測ログで証明）。
- [x] **`ulisp-cc` ピーク RSS 達成**: 重負荷 Lua 3 TU（`lvm.c` + `lparser.c` + `lcode.c`）バッチコンパイル時の単体ピーク MaxRSS が **1.0 GB 未満**（現行 1,757 MB 比 -43% 以上）へ削減されていること。
- [x] **GC 安全性・回帰テスト PASS**: `make -C ulisp test_gc_stress test_gc_growth test_gc_profile test_gc_ephemeron test_gc_hybrid test_gc_stats` および追加した Callee-saved ルート保護・Remset 超過・Major GC 回帰テストがすべて PASS すること。
- [x] **並列ブートストラップ & 巨大 C プロジェクト完走**: 12 GB RAM 環境（スワップ枯渇・ハングなし、複数並列 `-j3`〜`-j4`）で以下がすべて PASS すること：
  - `make -C ulisp bootstrap`（3-Stage モジュラー不動点検証 `stage2_*.s == stage3_*.s` 全 5 モジュール完全一致）
  - `make -C ulisp ulisp-cc test_ulisp_cc_native`
  - `REBUILD_MUSL=1 make -C ulisp compile_musl`
  - `make -C ulisp compile_lua test_lua_e2e`（公式テストスイート 171 チェックポイント完全一致）
- [x] **全品質ゲート PASS**:
  - `make -C ulisp test_passes`、`make -C ulisp test_pass_vm_tv`、`make -C ulisp self_sast`、`make -C ulisp test`
  - ルート品質ゲート `make check_format && make static_analysis && make py_compile`（`ulisp/scripts/lint_sexpr.py` 0 エラー、絶対パスリンク 0 件）

---

## 8. 完了実績・計測結果サマリー / Verification Results (2026-12-02)

### 8.1 単体コンパイラモジュール Before / After 実測 (`stage2-modular --time-passes`)

| モジュール (`build/*_in.scm`) | Before MaxRSS | After MaxRSS (`stage2-modular`) | 削減率 | Before Heap | After Heap | Before Wall | After Wall |
| :--- | ---: | ---: | :---: | ---: | ---: | ---: | ---: |
| `backend_passes` | 6,883 MB | **827.0 MB** (`846,864 KB`) | **-87.7%** | 6,848 MB | **3,186 MB** (`3,185,630 KB`) | 25.20 s | **11.42 s** (-54.7%) |
| `frontend_passes` | 6,074 MB | **805.7 MB** (`825,008 KB`) | **-86.4%** | 6,053 MB | **2,980 MB** (`2,980,332 KB`) | 30.81 s | **11.53 s** (-62.6%) |
| `lir_passes` | 4,867 MB | **801.8 MB** (`821,040 KB`) | **-83.1%** | 4,838 MB | **2,516 MB** (`2,515,566 KB`) | 17.35 s | **7.51 s** (-56.7%) |
| `compiler_base` | 4,715 MB | **1,005.9 MB** (`1,030,096 KB`) | **-78.2%** | 4,678 MB | **3,314 MB** (`3,313,585 KB`) | 17.16 s | **10.14 s** (-40.9%) |

### 8.2 `bin/ulisp-cc` ＆ 並列 3-Stage ブートストラップ・回帰テスト実績

- **クリーン `-j4` 並列 3-Stage モジュラーブートストラップ (`make -C ulisp bootstrap_modular`)**: `BOOTSTRAP_MEM_PER_JOB_MB=2000` で `-j4` 自動並列完走（`Wall = 67.34 s`, ピーク単体 RSS `1,031,520 KB` = **1,007.3 MB**）、Stage 2 == Stage 3 全 5 モジュール完全ビット一致、`bin/ulisp-boot` 昇格完了。
- **`bin/ulisp-cc` Lua 5.4.7 33 TU コンパイル (`test_compile_lua.sh`)**: `ULISP_CC_MEM_PER_JOB_MB=1200` で **MaxRSS = 859,512 KB (839.4 MB)**（変更前 `1,757 MB` 比 **-52.3%**）、`Wall = 10.68 s`、11/11 smoke PASS、33/33 `.o` & 静的 ELF `100% SHA-256` 一致、`test_lua_e2e` 171/171 チェックポイント一致。
- **`test_ulisp_cc_native`**: `FUZZ=500` **4.619 s** (対 `gosh` 24.04×) / Lua 33 TU **4.549 s** (対 `gosh` 13.22×)、`ALL Issue #932 Native AOT Driver Checks PASSED`。
- **大規模 C (`musl`)**: `REBUILD_MUSL=1 make -C ulisp compile_musl`（221 TU 並列コンパイル）PASS。
- **GC 回帰テスト群**: `test_gc_growth` **16/16 PASS**（Remset 4500 件オーバーフロー＋ネイティブ Major GC 3 回 / Minor GC 5 回・`MADV_DONTNEED` 実動作確認）、`test_gc_stress` **23/23 × 4 モード PASS**、`test_gc_profile` **25/25 × 5 条件 PASS**、`test_gc_hybrid` **17/17 × 2 モード PASS**、`test_gc_ephemeron` **52/52 PASS**、`test_gc_stats` **5/5 PASS**。
- **全包括テスト・静的品質ゲート**: `make -C ulisp test` 全スイート PASS、`self_sast` **0 violation(s)**、ルート `make check_format && make static_analysis && make py_compile` 全 PASS（618 Python ファイル 0 指摘）、`lint_sexpr` 0 エラー、絶対パスリンク 0 件。
