---
ID: 999
種別: Feature
優先度: High
ステータス: Open (New)
---

# [FEAT/ENH] コンパイラ・アセンブラ・リンカの完全インメモリ・パイプライン化および常駐バッチテスト実行基盤の構築 (ID: 999)

## 1. 概要 / Summary

現在 `make -C ulisp test`（全体で約 55 分）および 3-Stage モジュラーブートストラップ（約 20〜30 分）は、テスト 1 件・コンパイル単位ごとに以下の重いプロセス境界とディスク I/O を数百回反復している：

1. 巨大な連結 `.scm` ファイルの生成（`cat`）・ファイル読み込み
2. コンパイラプロセス起動 → `.s` アセンブリテキストのディスク書き出し
3. ホスト `as` 起動による `.s` の再パース → `.o` 生成
4. ホスト `ld` 起動 → 実行ファイル生成 → 子プロセス実行

本 Issue では、x86 IR（S 式）から Pass 144a（メモリ上バイトベクタ機械語エンコード）・Pass 144 ELF リンカ（メモリ上直接 ELF64 生成）までをディスク書き出し無しで単一プロセス・完全インメモリで完結させ、さらに `test_aot` / `test_passes` / C99 スイート向けの常駐バッチワーカー（`.sbi` 環境をメモリ保持したまま複数 TU・複数テストを連続コンパイル＆実行）を導入することで、ビルド＆テスト時間を **数倍〜10 倍短縮** する。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [Issue #995 (Self-Compile 品質ゲート：完全自前ツールチェーン化)](closed/995-unify-modular-pure-bootstrap-and-elf-fixpoint-gate.md)
  - [Issue #932 (C99 コンパイラドライバ `ulisp-cc` ネイティブ AOT 化)](closed/932-build-native-aot-ulisp-cc-compiler-driver-binary.md)
  - [Issue #992 (C99 / Lua 5.4.7 実行速度での GCC -O2 撃破)](closed/992-beat-gcc-execution-speed-on-lua-547-workloads.md)
  - [144a_x86_assembler.scm](../../ulisp/backend/144a_x86_assembler.scm)
  - [144_backend_x86_elf.scm](../../ulisp/backend/144_backend_x86_elf.scm)

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [ ] [140_backend_x86_64.scm](../../ulisp/backend/140_backend_x86_64.scm) / [144a_x86_assembler.scm](../../ulisp/backend/144a_x86_assembler.scm) / [144_backend_x86_elf.scm](../../ulisp/backend/144_backend_x86_elf.scm)
- [ ] [driver.scm](../../ulisp/compiler/driver.scm) / [c_driver.scm](../../ulisp/driver/c_driver.scm)
- [ ] [Makefile](../../ulisp/Makefile) / [test.sh](../../ulisp/test.sh)

---

## 4. 実装方針 / Implementation Plan

Target Branch: `feat/999-implement-in-memory-compiler-pipeline-and-batch-test-runner`

1. **x86 IR → Pass 144a メモリバイトベクタ直結経路**:
   - `.s` テキスト文字列を経由せず、バックエンドの x86 IR リストをそのまま Pass 144a アセンブラのインメモリバイトベクタ出力へ供給する内部パイプラインを整備する。
2. **Pass 144 インメモリ ELF オブジェクト / 静的実行ファイル生成**:
   - 複数 TU の `.o` 相当バイトベクタをディスクへ書き出さずメモリ上に保持したまま Pass 144 リンカへ渡し、最終 ELF イメージのみを書き出す（または `memfd_create` / 直接ロード実行する）モードを追加する。
3. **常駐バッチコンパイル／テストワーカー (`--batch` モード)**:
   - `.sbi` プリコンパイル済み環境とコンパイラ本体を 1 回だけロードした常駐プロセスが、標準入力／制御リスト経由で複数のテスト・モジュールを順次または並列コンパイルし、プロセス起動・環境初期化オーバーヘッドを排除する。
4. **`make test` / `bootstrap` 統合**:
   - 既存の `.s` 生成経路とのバイナリビット一致を検証した上で、`test_aot` / `test_passes` / C99 テストハーネスへ段階適用する。

---

## 5. 完了条件 / Success Criteria (DoD)

- [ ] `ulisp-boot` / `stage1-modular` が `.s` 中間ファイルをディスクに出力せずインメモリで Pass 144a / Pass 144 を経由してモジュール `.o` / ELF を直接生成でき、従来経路とビット一致（または機能等価）すること。
- [ ] 常駐バッチ実行モードにより `test_passes` およびモジュラーブートストラップの実行時間が従来比で大幅に短縮（実測ベンチマークを記録）されること。
- [ ] `make -C ulisp test`、3-Stage ブートストラップ（Stage 2 == Stage 3）、および `make py_compile` が 100% PASS すること。
