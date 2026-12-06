#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ULISP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT_DIR="$(cd "$ULISP_DIR/.." && pwd)"
cd "$ULISP_DIR"

TMP_DIR="$ULISP_DIR/build/check_scheme_no_diff_$$"
mkdir -p "$TMP_DIR"
trap 'rm -rf "$TMP_DIR"' EXIT

if [ -z "${RUN_SCHEME:-}" ]; then
  if command -v gosh >/dev/null 2>&1; then
    RUN_SCHEME="gosh -usrfi.9 -ugauche.uvector -ugauche.process -uscheme.file -uscheme.bitwise -uscheme.process-context -I $ULISP_DIR -I $ROOT_DIR"
  else
    PYTHON_BIN="${PYTHON:-python3}"
    RUN_SCHEME="PYTHONPATH=$ROOT_DIR $PYTHON_BIN -m ilisp"
  fi
fi

# Representative Scheme suites (1: runtime + stdlib macros, 2: arith/control/closures/vectors)
RUNTIME_SMOKE_SCM="$TMP_DIR/runtime_smoke.scm"
{
  echo '(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)'
  cat lib/stdlib_macros.scm tests/test_scheme_runtime.scm
} > "$RUNTIME_SMOKE_SCM"

ARITH_CONTROL_SCM="$TMP_DIR/arith_control.scm"
cat <<'EOF' > "$ARITH_CONTROL_SCM"
(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)
(define (fib n)
  (if (< n 2)
      n
      (+ (fib (- n 1)) (fib (- n 2)))))
(define (fact-acc n acc)
  (if (<= n 1)
      acc
      (fact-acc (- n 1) (* acc n))))
(define (make-adder k)
  (lambda (x) (+ x k)))
(define (sum-vec v)
  (let loop ((i 0) (acc 0))
    (if (= i (vector-length v))
        acc
        (loop (+ i 1) (+ acc (vector-ref v i))))))
(define (even-odd-test n)
  (letrec ((even? (lambda (k) (if (= k 0) #t (odd? (- k 1)))))
           (odd? (lambda (k) (if (= k 0) #f (even? (- k 1))))))
    (if (even? n) 1 0)))
(define (main)
  (let* ((add5 (make-adder 5))
         (v (vector 1 2 3 4 5))
         (q (quotient 47 5))
         (r (remainder 47 5))
         (xs (list 10 20 30)))
    (+ (fib 7)
       (fact-acc 5 1)
       (add5 10)
       (sum-vec v)
       (even-odd-test 12)
       q
       r
       (car xs)
       (cadr xs))))
EOF

SAMPLES=("runtime_smoke" "arith_control")
SAMPLE_FILES=("$RUNTIME_SMOKE_SCM" "$ARITH_CONTROL_SCM")

BASE_REF="${ULISP_BASELINE_REF:-HEAD}"
BASE_SHA="custom"
CACHE_DIR=""
BASELINE_COMPILER="${ULISP_BASELINE_COMPILER:-}"

if [ -z "$BASELINE_COMPILER" ]; then
  BASE_SHA="$(git -C "$ROOT_DIR" rev-parse --short "$BASE_REF")"
  CACHE_DIR="$ULISP_DIR/build/scheme_no_diff_cache/${BASE_SHA}"
  mkdir -p "$CACHE_DIR"
fi

ensure_baseline_compiler() {
  if [ -n "$BASELINE_COMPILER" ]; then
    return 0
  fi
  if [ -f "$TMP_DIR/baseline_compiler.scm" ]; then
    return 0
  fi
  local passes_list="${ULISP_PASSES:-}"
  if [ -z "$passes_list" ]; then
    passes_list="$(make -s -C "$ULISP_DIR" --no-print-directory -f - print-passes <<'MK'
include Makefile
print-passes:
	@echo $(PASSES)
MK
)"
  fi
  : > "$TMP_DIR/baseline_compiler.scm"
  local missing_in_base=0
  for f in $passes_list; do
    if ! git -C "$ROOT_DIR" cat-file -e "${BASE_REF}:ulisp/${f}" 2>/dev/null; then
      missing_in_base=1
      break
    fi
  done
  if [ "$missing_in_base" -eq 1 ] && git -C "$ROOT_DIR" cat-file -e "${BASE_REF}:ulisp/compiler.scm" 2>/dev/null; then
    git -C "$ROOT_DIR" show "${BASE_REF}:ulisp/compiler.scm" > "$TMP_DIR/baseline_compiler.scm"
  else
    for f in $passes_list; do
      git -C "$ROOT_DIR" show "${BASE_REF}:ulisp/${f}" >> "$TMP_DIR/baseline_compiler.scm"
    done
  fi
  BASELINE_COMPILER="$RUN_SCHEME $TMP_DIR/baseline_compiler.scm"
}

CANDIDATE_COMPILER="${ULISP_CANDIDATE_COMPILER:-$RUN_SCHEME compiler.scm}"

total_diff_lines=0
for idx in "${!SAMPLES[@]}"; do
  name="${SAMPLES[$idx]}"
  input_scm="${SAMPLE_FILES[$idx]}"
  cand_s="$TMP_DIR/cand_${name}.s"

  if [ -n "$CACHE_DIR" ]; then
    base_s="$CACHE_DIR/${name}.s"
    if [ ! -f "$base_s" ]; then
      ensure_baseline_compiler
      tmp_cache_s="$CACHE_DIR/.tmp_${name}_$$.s"
      eval "$BASELINE_COMPILER" < "$input_scm" > "$tmp_cache_s"
      mv -f "$tmp_cache_s" "$base_s"
    fi
  else
    base_s="$TMP_DIR/base_${name}.s"
    eval "$BASELINE_COMPILER" < "$input_scm" > "$base_s"
  fi

  eval "$CANDIDATE_COMPILER" < "$input_scm" > "$cand_s"

  diff_file="$TMP_DIR/diff_${name}.patch"
  diff -u "$base_s" "$cand_s" > "$diff_file" || true
  if [ -s "$diff_file" ]; then
    diff_lines=$(wc -l < "$diff_file")
    total_diff_lines=$((total_diff_lines + diff_lines))
    echo "[DIFF] Sample '$name' produced $diff_lines diff line(s) against baseline ($BASE_SHA):"
    head -n 40 "$diff_file"
  fi
done

if [ "$total_diff_lines" -gt 0 ]; then
  if [ "${ALLOW_SCHEME_CODEGEN_DIFF:-0}" = "1" ]; then
    echo "[WARN] check_scheme_no_diff: $total_diff_lines diff line(s) detected, bypassed via ALLOW_SCHEME_CODEGEN_DIFF=1."
    exit 0
  fi
  echo "[FAIL] check_scheme_no_diff: Scheme codegen changed ($total_diff_lines diff line(s)). Set ALLOW_SCHEME_CODEGEN_DIFF=1 if intentional."
  exit 1
fi

echo "[PASS] check_scheme_no_diff: 0 diff lines across ${#SAMPLES[@]} Scheme suites (baseline=${BASE_SHA})."
