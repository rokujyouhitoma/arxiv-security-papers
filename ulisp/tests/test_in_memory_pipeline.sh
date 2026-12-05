#!/usr/bin/env bash
set -euo pipefail

ULISP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ULISP_DIR"

COMPILER_BIN="${ULISP_BIN:-./bin/ulisp-boot}"
if [ ! -x "$COMPILER_BIN" ]; then
    echo "FAIL: Compiler binary not found or not executable: $COMPILER_BIN"
    exit 1
fi

TMPDIR="$(mktemp -d /tmp/ulisp_inmem_test.XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT

cat > "$TMPDIR/prog1.scm" << 'EOF'
(let ((x 20))
  (+ x 22))
EOF

cat > "$TMPDIR/prog2.scm" << 'EOF'
(define (fact n)
  (if (<= n 1) 1 (* n (fact (- n 1)))))
(display (fact 5))
(newline)
EOF

cat > "$TMPDIR/prog3.scm" << 'EOF'
(define (fib n)
  (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2)))))
(display (fib 8))
(newline)
EOF

echo "=== [1] CLI --emit-obj --nostdlib vs legacy .s -> --as bit-identity ==="
"$COMPILER_BIN" --nostdlib "$TMPDIR/prog1.scm" > "$TMPDIR/prog1_legacy.s"
"$COMPILER_BIN" --as --64 "$TMPDIR/prog1_legacy.s" -o "$TMPDIR/prog1_legacy.o"
"$COMPILER_BIN" --emit-obj --nostdlib "$TMPDIR/prog1.scm" -o "$TMPDIR/prog1_direct.o"

if ! cmp -s "$TMPDIR/prog1_legacy.o" "$TMPDIR/prog1_direct.o"; then
    echo "FAIL: --emit-obj output differs from legacy .s + --as output!"
    exit 1
fi
echo "  [PASS] --emit-obj --nostdlib .o == legacy .s -> --as .o byte-for-byte"

echo "=== [2] CLI --batch resident worker (3x compile-obj + 1x compile-link) ==="
cat > "$TMPDIR/batch_jobs.scm" << EOF
(compile-obj "$TMPDIR/prog1.scm" "$TMPDIR/batch_p1.o" nostdlib)
(compile-obj "$TMPDIR/prog2.scm" "$TMPDIR/batch_p2.o")
(compile-obj "$TMPDIR/prog3.scm" "$TMPDIR/batch_p3.o")
(compile-link ("$TMPDIR/prog2.scm") "$TMPDIR/prog2_bin")
(compile-link ("$TMPDIR/prog3.scm") "$TMPDIR/prog3_bin")
EOF

"$COMPILER_BIN" --batch "$TMPDIR/batch_jobs.scm"

if ! cmp -s "$TMPDIR/prog1_direct.o" "$TMPDIR/batch_p1.o"; then
    echo "FAIL: --batch compile-obj output differs from single-shot --emit-obj!"
    exit 1
fi
echo "  [PASS] --batch compile-obj matches single-shot --emit-obj (zero cross-job leak)"

"$COMPILER_BIN" --emit-obj "$TMPDIR/prog2.scm" -o "$TMPDIR/prog2_single.o"
"$COMPILER_BIN" --emit-obj "$TMPDIR/prog3.scm" -o "$TMPDIR/prog3_single.o"
if ! cmp -s "$TMPDIR/prog2_single.o" "$TMPDIR/batch_p2.o"; then
    echo "FAIL: --batch compile-obj #2 differs from single-shot --emit-obj!"
    exit 1
fi
if ! cmp -s "$TMPDIR/prog3_single.o" "$TMPDIR/batch_p3.o"; then
    echo "FAIL: --batch compile-obj #3 differs from single-shot --emit-obj!"
    exit 1
fi
echo "  [PASS] Multi-job compiler session state isolation verified across 3 jobs"

if [ -f "build/ulisp_stdlib.o" ] || [ -f "build/stage3_ulisp_stdlib.o" ]; then
    chmod +x "$TMPDIR/prog2_bin" "$TMPDIR/prog3_bin"
    OUT2="$("$TMPDIR/prog2_bin")"
    OUT3="$("$TMPDIR/prog3_bin")"
    if [ "$OUT2" != "120" ]; then
        echo "FAIL: prog2_bin expected 120, got '$OUT2'"
        exit 1
    fi
    if [ "$OUT3" != "21" ]; then
        echo "FAIL: prog3_bin expected 21, got '$OUT3'"
        exit 1
    fi
    echo "  [PASS] --batch compile-link produced runnable ET_EXEC ELFs (120, 21) with zero intermediate .s/.o"
else
    echo "  [SKIP] build/ulisp_stdlib.o not present; skipping compile-link execution check"
fi

echo "=== [3] Security Gate: --batch unsafe path rejection (CWE-22 / CWE-78) ==="
check_unsafe_manifest() {
    local label="$1"
    local bad_out="$2"
    local manifest="$TMPDIR/bad_manifest.scm"
    printf '(compile-obj "%s/prog1.scm" "%s" nostdlib)\n' "$TMPDIR" "$bad_out" > "$manifest"
    if "$COMPILER_BIN" --batch "$manifest" 2>/dev/null; then
        echo "FAIL: --batch accepted unsafe path ($label): $bad_out"
        exit 1
    fi
    if [ -e "$bad_out" ]; then
        echo "FAIL: --batch created file for unsafe path ($label): $bad_out"
        exit 1
    fi
    echo "  [PASS] Rejected unsafe path ($label)"
}

check_unsafe_manifest "CWE-22 traversal" "$TMPDIR/../escape.o"
check_unsafe_manifest "CWE-78 semicolon" "$TMPDIR/a;b.o"
check_unsafe_manifest "CWE-78 dollar" "$TMPDIR/\$(id).o"
check_unsafe_manifest "CWE-78 backtick" "$TMPDIR/\`id\`.o"

echo "ALL IN-MEMORY PIPELINE CLI & SECURITY CHECKS PASSED!"
