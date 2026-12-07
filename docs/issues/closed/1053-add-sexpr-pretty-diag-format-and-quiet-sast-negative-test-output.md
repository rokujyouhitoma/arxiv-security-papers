---
ID: 1053
種別: Feature
優先度: Medium
ステータス: Closed (Done)
完了日: 2026-12-07
---

# [FEAT/ENH] `--diag-format=sexpr-pretty` 整形診断出力の追加 ＆ Stage 0c 負例テスト診断ノイズ静音化 (ID: 1053)

## 1. 概要 / Summary

現在 `--diag-format=sexpr`（[diagnostic.scm](../../../ulisp/compiler/diagnostic.scm)）は機械処理向けに 1 診断 1 行のコンパクト S 式を出力するが、`ast-path` や `fix-hint` を伴う診断では 1 行が長大になり人間が目視デバッグしづらい。一方、既存の `--diag-format=sexpr` をそのまま複数行化すると行単位パースや `grep` 互換性を損なうため、1 行互換を維持しつつ独立した人間向け整形出力 `--diag-format=sexpr-pretty` を追加した。

併せて、`make -C ulisp bootstrap` 実行時に Stage 0c（[test_sast_dast_advanced.scm](../../../ulisp/tests/test_sast_dast_advanced.scm)）の負例テストが出力する `(diagnostic (code SAST-CWE-134) ...)` や `SAST-CWE-190 (level warning)` 等の想定内テストログが標準出力/エラーに流れ、本物のビルドエラー・警告と紛らわしくなるため、通常時はテスト内で出力を抑制（`ULISP_TEST_VERBOSE=1` 時のみ表示）するよう改善した。

---

## 2. トレーサビリティ / Traceability

- 関連資料:
  - [diagnostic.scm](../../../ulisp/compiler/diagnostic.scm)（`format-diagnostic-sexpr`, `format-diagnostic-sexpr-pretty`, `set-diagnostic-format-mode!`, `report-diagnostic`）
  - [driver.scm](../../../ulisp/compiler/driver.scm)（`--diag-format=FMT` CLI オプション）
  - [test_sast_dast_advanced.scm](../../../ulisp/tests/test_sast_dast_advanced.scm)（Stage 0c Self-DAST / SAST 負例検証）

---

## 3. 影響範囲と関連ファイル / Scope and Affected Files

- [x] [diagnostic.scm](../../../ulisp/compiler/diagnostic.scm) — 共通 `%build-diagnostic-sexpr` 抽出、`format-diagnostic-sexpr`（1 行互換維持）、新規 `format-diagnostic-sexpr-pretty`（2 スペース字下げのフィールド単位整形＋`read` ラウンドトリップ等価）、`*diagnostic-format-mode*` / `report-diagnostic` への `'sexpr-pretty` 追加、および負例テスト向け出力抑制フラグ `*diagnostic-suppress-output*` / `set-diagnostic-suppress-output!` / `diagnostic-suppress-output?` 追加
- [x] [driver.scm](../../../ulisp/compiler/driver.scm) ＆ [module_header.scm](../../../ulisp/compiler/module_header.scm) — `--diag-format=FMT` ヘルプ表記を `(human, sexpr, sexpr-pretty, sarif)` へ更新および `format-diagnostic-sexpr-pretty` / `set-diagnostic-suppress-output!` / `diagnostic-suppress-output?` のエクスポート追加
- [x] [test_sast_dast_advanced.scm](../../../ulisp/tests/test_sast_dast_advanced.scm) — `%pass-verbose?` が偽のとき `set-diagnostic-suppress-output!` を有効化して負例テストの想定内診断ログを静音化（終了時に `#f` へ復元）、および `format-diagnostic-sexpr-pretty` 検証追加（**49/49 PASS**）
- [x] [test_self_sast.scm](../../../ulisp/tests/test_self_sast.scm) — `format-diagnostic-sexpr` の 1 行維持、`'sexpr-pretty` 整形 ＆ `read` ラウンドトリップ、許可リスト外モードフォールバック検証追加（**37/37 PASS**）

---

## 4. セキュリティ脅威分析と緩和策 / Security & Threat Analysis

| 脅威・リスク | 対象 CWE | 緩和策 |
| :--- | :--- | :--- |
| **負例テスト診断の標準エラー流出によるアラート疲労・実障害の見落とし** | CWE-117 / 運用視認性 | テスト実行中のみ `set-diagnostic-suppress-output! #t` を有効化し、`diagnostic-collected-list`・件数カウント・S 式生成の検証網羅率は 100% 維持したまま画面出力のみを抑止（`ULISP_TEST_VERBOSE=1` で再現表示可能）。 |
| **不正な `--diag-format` 指定への耐性** | CWE-20 | `set-diagnostic-format-mode!` 内で許可リスト `'(human sexpr sexpr-pretty sarif)` のみを受理し、未知モードは安全に `'human` へフォールバック。 |
| **セルフホスト ABI 準拠 (`SAST-SELFHOST-004`/`005`)** | CWE-704 / CWE-843 | ローカル `set!` 不使用（トップレベル `(cons ...)` ＋ `set-car!`）、Stage 0a Self-SAST 違反 0 件および Stage 2 == Stage 3 固定点一致で実証。 |

---

## 5. 実装方針 / Implementation Plan

Target Branch: `feat/1053-sexpr-pretty-diag-and-quiet-sast-tests`

1. **`%build-diagnostic-sexpr` 抽出 ＆ `format-diagnostic-sexpr-pretty` ([diagnostic.scm](../../../ulisp/compiler/diagnostic.scm))**
   - `format-diagnostic-sexpr` を 1 行のまま保ちつつ、フィールドごとに 2 スペース字下げ改行して `read` 等価性を保つ `format-diagnostic-sexpr-pretty` を実装。
2. **モード拡張 ＆ 出力抑制フラグ**
   - `'sexpr-pretty` を `set-diagnostic-format-mode!` / `report-diagnostic` に統合し、`set-diagnostic-suppress-output!` / `diagnostic-suppress-output?` を追加。
3. **CLI・エクスポート・テスト整備**
   - [driver.scm](../../../ulisp/compiler/driver.scm) のヘルプ、[module_header.scm](../../../ulisp/compiler/module_header.scm) のエクスポート、[test_sast_dast_advanced.scm](../../../ulisp/tests/test_sast_dast_advanced.scm) の静音化、および [test_self_sast.scm](../../../ulisp/tests/test_self_sast.scm) の回帰アサーションを追加。

---

## 6. 完了条件 / Success Criteria (DoD)

- [x] `format-diagnostic-sexpr` が 1 診断 1 行互換を維持しつつ、`format-diagnostic-sexpr-pretty` がフィールド単位で字下げ整形された複数行 S 式を出力し、R7RS `read` で同一 S 式へ復元できること
- [x] `--diag-format=sexpr-pretty` が [driver.scm](../../../ulisp/compiler/driver.scm) のヘルプおよび CLI 引数として動作すること
- [x] `make -C ulisp test_sast_dast_advanced` の通常実行時に `(diagnostic (code SAST-CWE-...))` 等の負例テスト出力が抑止されてクリーンに表示され、`ULISP_TEST_VERBOSE=1` 指定時は従来どおり表示されること
- [x] `make -C ulisp lint_sexpr test_self_sast test_sast_dast_advanced check_scheme_no_diff` および `make -C ulisp bootstrap`（Stage 0a 違反 0 件 ＋ Stage 2 == Stage 3 固定点一致）がすべて PASS すること

---

## 7. 検証結果 / Verification Results

| 検証項目 | コマンド | 結果 | 備考 |
| :--- | :--- | :--- | :--- |
| **S 式括弧バランス検査** | `make -C ulisp lint_sexpr` | **PASS** (343 files balanced) | 変更ファイル含む全 343 ファイル正常 |
| **Self-SAST 単体テスト** | `make -C ulisp test_self_sast` | **37/37 PASS** | 1 行 `sexpr` 互換、`sexpr-pretty` 整形・`read` ラウンドトリップ、未知フォーマットフォールバック検証 |
| **Stage 0c SAST/DAST テスト (通常/詳細)** | `make -C ulisp test_sast_dast_advanced` | **49/49 PASS** | 通常時は負例診断出力 0 件、`ULISP_TEST_VERBOSE=1` 指定時は `SAST-CWE-134` 出力再現確認 |
| **Scheme 非退行差分検証** | `make -C ulisp check_scheme_no_diff` | **PASS** (0 diff lines) | `baseline=7f7b5d267` に対し 2 スイート差分 0 |
| **セルフホスト・ブートストラップ** | `make -C ulisp bootstrap` | **PASS** (Stage 0〜3 完走) | Stage 0a 違反 0 件、Stage 0c ノイズゼロ 49/49、Stage 2 == Stage 3 最終 ELF 固定点一致 (SHA-256: `309c4ce8d9378c2bd1115d9d238ff30b8417190721e6cc6d8bccc972f464ca3b`)、Smoke test 出力 `42` |
| **CLI ヘルプ検証** | `./ulisp/bin/ulisp-boot --help \| grep sexpr-pretty` | **PASS** | `(human, sexpr, sexpr-pretty, sarif)` 出力確認 |
