#!/usr/bin/env python3
"""Multi-engine R7RS conformance test runner for ulisp-jit, ulisp-cng, and ulisp-vm.

Parses ilisp/tests/r7rs_tests.scm (Chibi-Scheme R7RS small test suite),
rewrites top-level (test ...) and (test-assert ...) forms into minimal portable
check expressions, and evaluates them across native binaries with per-test
timeout and section-level reporting.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import os
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass


ROOT_DIR = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ULISP_DIR = os.path.join(ROOT_DIR, "ulisp")
R7RS_TESTS_PATH = os.path.join(ROOT_DIR, "ilisp", "tests", "r7rs_tests.scm")
JIT_BIN = os.path.join(ULISP_DIR, "bin", "ulisp-jit")
CNG_BIN = os.path.join(ULISP_DIR, "bin", "ulisp-cng")
VM_BIN = os.path.join(ULISP_DIR, "bin", "ulisp-vm")


@dataclass
class SExprItem:
    start_line: int
    raw: str
    head: str
    section: str


def _skip_ws_and_comments(src: str, idx: int, ln: int) -> tuple[int, int]:
    n = len(src)
    while idx < n:
        c = src[idx]
        if c in " \t\r\n":
            if c == "\n":
                ln += 1
            idx += 1
        elif c == ";":
            while idx < n and src[idx] != "\n":
                idx += 1
        elif src[idx : idx + 2] == "#|":
            depth = 1
            idx += 2
            while idx < n and depth > 0:
                if src[idx : idx + 2] == "#|":
                    depth += 1
                    idx += 2
                elif src[idx : idx + 2] == "|#":
                    depth -= 1
                    idx += 2
                else:
                    if src[idx] == "\n":
                        ln += 1
                    idx += 1
        elif src[idx : idx + 2] == "#;":
            idx += 2
            idx, ln = _skip_ws_and_comments(src, idx, ln)
            idx, ln = _read_one_datum_span(src, idx, ln)
        else:
            break
    return idx, ln


def _read_one_datum_span(src: str, idx: int, ln: int) -> tuple[int, int]:
    n = len(src)
    idx, ln = _skip_ws_and_comments(src, idx, ln)
    if idx >= n:
        return idx, ln
    c = src[idx]
    if c in "'`,":
        idx += 1
        if c == "," and idx < n and src[idx] == "@":
            idx += 1
        return _read_one_datum_span(src, idx, ln)
    if c == '"':
        idx += 1
        while idx < n:
            ch = src[idx]
            if ch == "\n":
                ln += 1
            if ch == "\\":
                idx += 2
                continue
            idx += 1
            if ch == '"':
                break
        return idx, ln
    if c == "|":
        idx += 1
        while idx < n:
            ch = src[idx]
            if ch == "\n":
                ln += 1
            if ch == "\\":
                idx += 2
                continue
            idx += 1
            if ch == "|":
                break
        return idx, ln
    if src[idx : idx + 2] == "#\\":
        idx += 2
        if idx < n:
            if src[idx] == "\n":
                ln += 1
            idx += 1
            while idx < n and src[idx] not in " \t\r\n();\"|":
                idx += 1
        return idx, ln
    if c == "(":
        depth = 1
        idx += 1
        while idx < n and depth > 0:
            idx, ln = _skip_ws_and_comments(src, idx, ln)
            if idx >= n:
                break
            ch = src[idx]
            if ch == "(":
                depth += 1
                idx += 1
            elif ch == ")":
                depth -= 1
                idx += 1
            elif ch in ('"', "|") or src[idx : idx + 2] == "#\\":
                idx, ln = _read_one_datum_span(src, idx, ln)
            else:
                if ch == "\n":
                    ln += 1
                idx += 1
        return idx, ln
    if src[idx : idx + 2] == "#(":
        idx += 1
        return _read_one_datum_span(src, idx, ln)
    if src[idx : idx + 4] == "#u8(":
        idx += 3
        return _read_one_datum_span(src, idx, ln)
    while idx < n and src[idx] not in " \t\r\n();\"":
        idx += 1
    return idx, ln


def split_list_elements(raw_list: str) -> list[str]:
    """Return raw substrings of immediate elements of a top-level '(...)' form."""
    s = raw_list.strip()
    if not (s.startswith("(") and s.endswith(")")):
        return []
    inner = s[1:-1]
    elems: list[str] = []
    idx = 0
    ln = 1
    n = len(inner)
    while True:
        idx, ln = _skip_ws_and_comments(inner, idx, ln)
        if idx >= n:
            break
        start = idx
        idx, ln = _read_one_datum_span(inner, idx, ln)
        part = inner[start:idx].strip()
        if part:
            elems.append(part)
    return elems


def extract_top_level_forms(src: str) -> list[SExprItem]:
    items: list[SExprItem] = []
    n = len(src)
    i = 0
    line = 1
    section_stack: list[str] = ["R7RS"]
    while True:
        i, line = _skip_ws_and_comments(src, i, line)
        if i >= n:
            break
        start_i = i
        start_line = line
        i, line = _read_one_datum_span(src, i, line)
        raw = src[start_i:i].strip()
        if not raw:
            continue
        head = ""
        if raw.startswith("("):
            elems = split_list_elements(raw)
            if elems:
                head = elems[0]
        if head == "test-begin":
            q1 = raw.find('"')
            q2 = raw.find('"', q1 + 1) if q1 >= 0 else -1
            if q1 >= 0 and q2 > q1:
                section_stack.append(raw[q1 + 1 : q2])
        elif head == "test-end":
            if len(section_stack) > 1:
                section_stack.pop()
        items.append(SExprItem(start_line=start_line, raw=raw, head=head, section=section_stack[-1]))
    return items


def _is_bare_symbol(expr: str) -> bool:
    s = expr.strip()
    if not s or s[0] in ("(", "'", "`", '"', "#"):
        return False
    if any(ch.isspace() for ch in s):
        return False
    return s[0] not in "0123456789+-"


def rewrite_test_item(item: SExprItem, prev_expr: str | None = None) -> str | None:
    """Rewrite (test ...) / (test-assert ...) into standalone boolean/PASS-FAIL expression."""
    elems = split_list_elements(item.raw)
    if item.head == "test":
        if len(elems) == 3:
            expected, expr = elems[1], elems[2]
        elif len(elems) >= 4:
            expected, expr = elems[2], elems[3]
        else:
            return None
        core = f"(if (equal? {expr} {expected}) 'PASS 'FAIL)"
        if prev_expr is not None and _is_bare_symbol(expr):
            return f"(begin {prev_expr} {core})"
        return core
    if item.head == "test-assert":
        if len(elems) == 2:
            expr = elems[1]
        elif len(elems) >= 3:
            expr = elems[2]
        else:
            return None
        return f"(if {expr} 'PASS 'FAIL)"
    return None


def run_engine_expr(binary: str, context_defs: list[str], expr_raw: str, timeout_s: float) -> tuple[str, str]:
    if isinstance(binary, tuple):
        bin_path, extra_flags = binary
        label_bin = bin_path
        uses_quiet_cli = "-q" in extra_flags or "--quiet" in extra_flags
    else:
        bin_path, extra_flags = binary, []
        label_bin = binary
        uses_quiet_cli = label_bin.endswith("ulisp-cng") or label_bin.endswith("ulisp-vm")
    script = ("\n".join(context_defs) + "\n" if context_defs else "") + expr_raw + "\n"
    with tempfile.NamedTemporaryFile("w", suffix=".scm", delete=False) as tf:
        tf.write(script)
        path = tf.name
    try:
        cmd = [bin_path] + extra_flags + (["-q"] if (uses_quiet_cli and "-q" not in extra_flags and "--quiet" not in extra_flags) else []) + [path]
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout_s)
        out = proc.stdout + "\n" + proc.stderr
        if proc.returncode != 0 or "*** ERROR" in out or "%case-a-error" in out or "ERROR:" in out:
            first_err = next((l.strip() for l in out.splitlines() if "ERROR" in l or "error" in l), out.strip()[:120])
            return "ERROR", first_err
        if uses_quiet_cli:
            lines = [l.strip() for l in proc.stdout.splitlines() if l.strip()]
            res = lines[-1] if lines else ""
        else:
            res = ""
            for l in proc.stdout.splitlines():
                if l.startswith("=> Result:"):
                    res = l[len("=> Result:") :].strip()
        if res in ("PASS", "#t"):
            return "PASS", ""
        if res in ("FAIL", "#f"):
            return "FAIL", f"returned {res}"
        return "ERROR", f"unexpected result: {res!r}"
    except subprocess.TimeoutExpired:
        return "TIMEOUT", f"exceeded {timeout_s:.1f}s"
    finally:
        if os.path.exists(path):
            os.unlink(path)


def prepare_jobs(binary: str, items: list[SExprItem], def_timeout: float) -> list[tuple[int, str, list[str], str]]:
    """Build per-test evaluation jobs with verified section definitions."""
    jobs: list[tuple[int, str, list[str], str]] = []
    section_defs: list[str] = []
    defined_macros: set[str] = set()
    cur_section = ""
    prev_test_expr: str | None = None
    test_idx = 0

    for item in items:
        if item.head in ("import", "test-begin", "test-end"):
            continue
        if item.section != cur_section:
            cur_section = item.section
            section_defs = []
            defined_macros = set()
            prev_test_expr = None
        if item.head == "define-syntax":
            elems = split_list_elements(item.raw)
            if len(elems) >= 2:
                defined_macros.add(elems[1])
            st, _ = run_engine_expr(binary, section_defs, item.raw + "\n'PASS", def_timeout)
            if st == "PASS":
                section_defs.append(item.raw)
            prev_test_expr = None
            continue
        if item.head == "define-record-type" or item.head in defined_macros:
            st, _ = run_engine_expr(binary, section_defs, item.raw + "\n'PASS", def_timeout)
            if st == "PASS":
                section_defs.append(item.raw)
            prev_test_expr = None
            continue
        if item.head in ("define", "set!"):
            if item.head == "define" and any(
                k in item.raw for k in ("test-read-error", "test-write-syntax", "test-numeric-syntax", "test-precision")
            ):
                continue
            st, _ = run_engine_expr(binary, section_defs, item.raw + "\n'PASS", def_timeout)
            if st == "PASS":
                section_defs.append(item.raw)
            prev_test_expr = None
            continue
        rewritten = rewrite_test_item(item, prev_test_expr)
        if rewritten is not None:
            jobs.append((test_idx, item.section, list(section_defs), rewritten))
            elems = split_list_elements(item.raw)
            if item.head == "test":
                prev_test_expr = elems[2] if len(elems) == 3 else (elems[3] if len(elems) >= 4 else None)
            elif item.head == "test-assert":
                prev_test_expr = elems[1] if len(elems) == 2 else (elems[2] if len(elems) >= 3 else None)
            test_idx += 1
    return jobs


def evaluate_engine(name: str, binary: str | tuple[str, list[str]], items: list[SExprItem], per_test_timeout: float) -> dict:
    t0 = time.perf_counter()
    jobs = prepare_jobs(binary, items, per_test_timeout)
    stats = {"PASS": 0, "FAIL": 0, "ERROR": 0, "TIMEOUT": 0}
    section_stats: dict[str, dict[str, int]] = {}
    per_idx: dict[int, str] = {}
    failures: list[tuple[int, str, str, str, str]] = []

    def _run_job(job: tuple[int, str, list[str], str]) -> tuple[int, str, str, str, str]:
        idx, sec, defs, expr = job
        st, detail = run_engine_expr(binary, defs, expr, per_test_timeout)
        return idx, sec, st, detail, expr

    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
        for idx, sec, st, detail, expr in ex.map(_run_job, jobs):
            stats[st] += 1
            per_idx[idx] = st
            section_stats.setdefault(sec, {"PASS": 0, "FAIL": 0, "ERROR": 0, "TIMEOUT": 0})
            section_stats[sec][st] += 1
            if st != "PASS":
                failures.append((idx, sec, st, detail, expr))

    elapsed = time.perf_counter() - t0
    return {
        "name": name,
        "stats": stats,
        "sections": section_stats,
        "per_idx": per_idx,
        "failures": failures,
        "elapsed": elapsed,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="R7RS conformance runner for ulisp-jit, ulisp-cng, and ulisp-vm.")
    parser.add_argument("--include-vm", action="store_true", help="Also benchmark and compare bin/ulisp-vm.")
    parser.add_argument("--include-no-jit", action="store_true", help="Also evaluate bin/ulisp-jit --no-jit.")
    parser.add_argument(
        "--include-pure-aot",
        action="store_true",
        help="Also evaluate bin/ulisp-cng --pure-aot (SSOT fallback disabled).",
    )
    parser.add_argument(
        "--only-pure-aot",
        action="store_true",
        help="Evaluate only bin/ulisp-cng --pure-aot for fast AOT conformance iteration.",
    )
    parser.add_argument(
        "--dump-failures",
        action="store_true",
        help="Print detailed failure list for non-PASS test cases.",
    )
    parser.add_argument(
        "--strict",
        action="store_true",
        help="Exit non-zero if any evaluated engine has FAIL > 0, ERROR > 0, or TIMEOUT > 0.",
    )
    args = parser.parse_args()

    req_bins = [CNG_BIN] if args.only_pure_aot else ([JIT_BIN, CNG_BIN] + ([VM_BIN] if args.include_vm else []))
    for b in req_bins:
        if not os.path.exists(b):
            print(f"ERROR: Missing binary {b}", file=sys.stderr)
            return 1
    with open(R7RS_TESTS_PATH, "r", encoding="utf-8") as f:
        src = f.read()
    items = extract_top_level_forms(src)
    test_count = sum(1 for it in items if rewrite_test_item(it) is not None)
    print(f"Parsed {len(items)} top-level forms ({test_count} top-level test/test-assert cases) from ilisp/tests/r7rs_tests.scm")

    results: list[dict] = []
    if args.only_pure_aot:
        pure_aot_res = evaluate_engine("cng --pure-aot", (CNG_BIN, ["--pure-aot", "-q"]), items, per_test_timeout=3.0)
        results.append(pure_aot_res)
        jit_res = None
        cng_res = None
        nojit_res = None
        vm_res = None
    else:
        jit_res = evaluate_engine("bin/ulisp-jit", JIT_BIN, items, per_test_timeout=1.5)
        cng_res = evaluate_engine("bin/ulisp-cng", CNG_BIN, items, per_test_timeout=3.0)
        results = [jit_res, cng_res]
        nojit_res = None
        vm_res = None
        if args.include_no_jit:
            nojit_res = evaluate_engine("ulisp-jit --no-jit", (JIT_BIN, ["--no-jit", "-q"]), items, per_test_timeout=1.5)
            results.append(nojit_res)
        if args.include_vm:
            vm_res = evaluate_engine("bin/ulisp-vm", VM_BIN, items, per_test_timeout=1.5)
            results.append(vm_res)
        if args.include_pure_aot:
            pure_aot_res = evaluate_engine("cng --pure-aot", (CNG_BIN, ["--pure-aot", "-q"]), items, per_test_timeout=3.0)
            results.append(pure_aot_res)

    header = "Pure-AOT" if args.only_pure_aot else ("Multi-Engine" if (args.include_vm or args.include_no_jit or args.include_pure_aot) else "Dual-Engine")
    print(f"\n=== R7RS {header} Summary (ilisp/tests/r7rs_tests.scm) ===")
    print(f"{'Engine':<20} {'PASS':>6} {'FAIL':>6} {'ERROR':>6} {'TIMEOUT':>8} {'TOTAL':>7} {'Time(s)':>9}")
    for r in results:
        s = r["stats"]
        tot = s["PASS"] + s["FAIL"] + s["ERROR"] + s["TIMEOUT"]
        print(f"{r['name']:<20} {s['PASS']:>6} {s['FAIL']:>6} {s['ERROR']:>6} {s['TIMEOUT']:>8} {tot:>7} {r['elapsed']:>8.2f}s")

    if jit_res is not None and cng_res is not None:
        both_pass = sum(1 for i in range(test_count) if jit_res["per_idx"].get(i) == "PASS" and cng_res["per_idx"].get(i) == "PASS")
        cng_only = sum(1 for i in range(test_count) if jit_res["per_idx"].get(i) != "PASS" and cng_res["per_idx"].get(i) == "PASS")
        jit_only = sum(1 for i in range(test_count) if jit_res["per_idx"].get(i) == "PASS" and cng_res["per_idx"].get(i) != "PASS")
        print(f"\nDifferential Agreement (jit vs cng): both PASS={both_pass}, ulisp-cng-only PASS={cng_only}, ulisp-jit-only PASS={jit_only}")
    if nojit_res is not None and jit_res is not None:
        jit_nojit_same = sum(1 for i in range(test_count) if jit_res["per_idx"].get(i) == nojit_res["per_idx"].get(i))
        jit_nojit_both_pass = sum(1 for i in range(test_count) if jit_res["per_idx"].get(i) == "PASS" and nojit_res["per_idx"].get(i) == "PASS")
        print(f"Differential Agreement (jit vs --no-jit): identical status={jit_nojit_same}/{test_count}, both PASS={jit_nojit_both_pass}")

    if vm_res is not None and jit_res is not None and cng_res is not None:
        all3 = sum(
            1
            for i in range(test_count)
            if jit_res["per_idx"].get(i) == "PASS"
            and cng_res["per_idx"].get(i) == "PASS"
            and vm_res["per_idx"].get(i) == "PASS"
        )
        vm_cng = sum(
            1
            for i in range(test_count)
            if vm_res["per_idx"].get(i) == "PASS" and cng_res["per_idx"].get(i) == "PASS"
        )
        vm_only = sum(
            1
            for i in range(test_count)
            if vm_res["per_idx"].get(i) == "PASS"
            and cng_res["per_idx"].get(i) != "PASS"
            and jit_res["per_idx"].get(i) != "PASS"
        )
        print(f"Differential Agreement (3-way with ulisp-vm): all-3 PASS={all3}, vm+cng PASS={vm_cng}, vm-only PASS={vm_only}")

    print("\n=== Per-Section Breakdown (PASS / TOTAL) ===")
    all_secs = list(dict.fromkeys(sum((list(r["sections"].keys()) for r in results), [])))
    col_hdrs = "".join(f" {r['name'][:14]:>14}" for r in results)
    print(f"{'Section':<42}{col_hdrs}")
    for sec in all_secs:
        row_cells = []
        any_nonzero = False
        for r in results:
            rs = r["sections"].get(sec, {})
            tot = sum(rs.values())
            if tot > 0:
                any_nonzero = True
            cell = f"{rs.get('PASS', 0)}/{tot}"
            row_cells.append(f" {cell:>14}")
        if any_nonzero:
            print(f"{sec[:42]:<42}{''.join(row_cells)}")

    if args.dump_failures:
        for r in results:
            if r["failures"]:
                print(f"\n=== Failures for {r['name']} ({len(r['failures'])}) ===")
                for idx, sec, st, detail, expr in r["failures"]:
                    one_line_expr = " ".join(expr.splitlines())[:160]
                    print(f"#{idx:<4} [{st}] ({sec}) :: {detail} :: {one_line_expr}")

    if any(r["stats"]["PASS"] == 0 for r in results):
        return 1
    if args.strict and any(
        r["stats"]["FAIL"] > 0 or r["stats"]["ERROR"] > 0 or r["stats"]["TIMEOUT"] > 0 for r in results
    ):
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
