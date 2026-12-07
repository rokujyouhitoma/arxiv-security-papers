#!/usr/bin/env bash
# ==============================================================================
# UB-Free Random C99 Differential & C-Level EMI Test Harness (Issue #1051)
# Compares gcc -O2 vs ulisp-cc -O2 across deterministic UB-free C99 programs
# and C-level dead-branch EMI twin variants. Uses PID-scoped temp dir (CWE-377).
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ULISP_DIR="$(dirname "$SCRIPT_DIR")"
ROOT_DIR="$(dirname "$ULISP_DIR")"
BUILD_DIR="$ULISP_DIR/build/test_csmith_emi_$$"
DRIVER_RUNNER="$ULISP_DIR/build/c_driver_runner.scm"
SEED="${EMI_SEED:-1051}"
COUNT="${EMI_COUNT:-32}"

if [ -x "$ROOT_DIR/.venv/bin/python" ]; then
    PYTHON="$ROOT_DIR/.venv/bin/python"
else
    PYTHON="python3"
fi

cleanup() {
    rm -rf "$BUILD_DIR"
}
trap cleanup EXIT

mkdir -p "$BUILD_DIR/src" "$BUILD_DIR/gcc_bin" "$BUILD_DIR/ucc_bin"

echo "=== Generating $COUNT deterministic UB-free C99 programs (seed=$SEED) ==="
"$PYTHON" "$ULISP_DIR/scripts/gen_ubfree_c99.py" --seed "$SEED" --count "$COUNT" --out-dir "$BUILD_DIR/src"

if command -v csmith >/dev/null 2>&1; then
    echo "INFO: external csmith detected at $(command -v csmith)"
else
    echo "INFO: running self-contained deterministic UB-free C99 generator (csmith optional)"
fi

# Compile all generated C99 sources with ULisp C99 driver (-O2)
C_FILES=()
for f in "$BUILD_DIR"/src/fuzz_*.c; do
    C_FILES+=("$f")
done

if [ -n "${ULISP_CC_BIN:-}" ] && [ -x "${ULISP_CC_BIN}" ]; then
    for cfile in "${C_FILES[@]}"; do
        base="$(basename "$cfile" .c)"
        "$ULISP_CC_BIN" -O2 "$cfile" -o "$BUILD_DIR/ucc_bin/$base"
    done
elif [ "${USE_GOSH:-0}" = "1" ] && command -v gosh >/dev/null 2>&1; then
    BATCH_SCM="$BUILD_DIR/compile_batch.scm"
    sed '/^(exit (c-driver-cli-main/d' "$DRIVER_RUNNER" > "$BATCH_SCM"
    {
        for cfile in "${C_FILES[@]}"; do
            base="$(basename "$cfile" .c)"
            printf '(c-driver-main (list "-O2" "%s" "-o" "%s/ucc_bin/%s"))\n' "$cfile" "$BUILD_DIR" "$base"
        done
        printf '(exit 0)\n'
    } >> "$BATCH_SCM"
    gosh -ugauche.uvector -ugauche.process -uscheme.file -uscheme.bitwise -uscheme.process-context \
         -I "$ULISP_DIR" -I "$ROOT_DIR" "$BATCH_SCM"
else
    for cfile in "${C_FILES[@]}"; do
        base="$(basename "$cfile" .c)"
        PYTHONPATH="$ROOT_DIR" "$PYTHON" -m ilisp "$DRIVER_RUNNER" -- -O2 "$cfile" -o "$BUILD_DIR/ucc_bin/$base"
    done
fi

PASS=0
for cfile in "${C_FILES[@]}"; do
    base="$(basename "$cfile" .c)"
    gcc_out_bin="$BUILD_DIR/gcc_bin/$base"
    ucc_out_bin="$BUILD_DIR/ucc_bin/$base"

    gcc -std=c99 -O2 -Wall -Wextra -Werror "$cfile" -o "$gcc_out_bin"

    set +e
    gcc_stdout="$(timeout 5 "$gcc_out_bin")"
    gcc_rc=$?
    ucc_stdout="$(timeout 5 "$ucc_out_bin")"
    ucc_rc=$?
    set -e

    if [ "$gcc_rc" -ne "$ucc_rc" ] || [ "$gcc_stdout" != "$ucc_stdout" ]; then
        echo "[FAIL] Differential mismatch on $base ($cfile):"
        echo "  gcc -O2 rc=$gcc_rc stdout='$gcc_stdout'"
        echo "  ucc -O2 rc=$ucc_rc stdout='$ucc_stdout'"
        exit 1
    fi
    PASS=$((PASS + 1))
done

# Also verify C-level EMI twin equivalence against original base output
EMI_PASS=0
for emi_file in "$BUILD_DIR"/src/fuzz_*_emi.c; do
    base_name="$(basename "$emi_file" _emi.c)"
    set +e
    orig_stdout="$("$BUILD_DIR/ucc_bin/$base_name")"
    orig_rc=$?
    emi_stdout="$("$BUILD_DIR/ucc_bin/${base_name}_emi")"
    emi_rc=$?
    set -e
    if [ "$orig_rc" -ne "$emi_rc" ] || [ "$orig_stdout" != "$emi_stdout" ]; then
        echo "[FAIL] C-level EMI mismatch on $base_name:"
        echo "  orig(rc=$orig_rc)='$orig_stdout' emi(rc=$emi_rc)='$emi_stdout'"
        exit 1
    fi
    EMI_PASS=$((EMI_PASS + 1))
done

echo " [RESULT] ub-free-c99-diff: $PASS/$PASS matched gcc -O2 (including $EMI_PASS C-level EMI twins)"
