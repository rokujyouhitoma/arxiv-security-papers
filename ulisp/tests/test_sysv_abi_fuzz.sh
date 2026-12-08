#!/usr/bin/env bash
# ==============================================================================
# SysV AMD64 ABI Random Cross-Link Test Harness (GCC / Clang <-> ulisp-cc)
# Issue #1050 (Phase T3)
# Verifies:
#   1. Layout parity (sizeof / _Alignof / __builtin_offsetof) across 48 random
#      SysV aggregate shapes (nested structs, unions, bitfields, :0, arrays)
#   2. Bidirectional cross-linking (Host -> ulisp-cc & ulisp-cc -> Host) across:
#      - Host GCC -O2 (default PIE & -no-pie) <-> ulisp-cc -O2 / -O0
#      - Host Clang -O2 (default PIE & -no-pie) <-> ulisp-cc -O2 / -O0
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ULISP_DIR="$(dirname "$SCRIPT_DIR")"
ROOT_DIR="$(dirname "$ULISP_DIR")"
BUILD_DIR="$ULISP_DIR/build/test_sysv_abi_fuzz_$$"
DRIVER_RUNNER="$ULISP_DIR/build/c_driver_runner.scm"
SEED="${ABI_FUZZ_SEED:-1050}"
COUNT="${ABI_FUZZ_COUNT:-48}"

if [ -x "$ROOT_DIR/.venv/bin/python" ]; then
    PYTHON="$ROOT_DIR/.venv/bin/python"
else
    PYTHON="python3"
fi

run_ucc() {
    if [ -n "${ULISP_CC_BIN:-}" ] && [ -x "${ULISP_CC_BIN}" ]; then
        "$ULISP_CC_BIN" "$@"
    elif [ "${USE_GOSH:-0}" = "1" ] && command -v gosh >/dev/null 2>&1; then
        gosh -ugauche.uvector -ugauche.process -uscheme.file -uscheme.bitwise -uscheme.process-context \
             -I "$ULISP_DIR" -I "$ROOT_DIR" "$DRIVER_RUNNER" "$@"
    else
        PYTHONPATH="$ROOT_DIR" "$PYTHON" -m ilisp "$DRIVER_RUNNER" -- "$@"
    fi
}

cleanup() {
    rm -rf "$BUILD_DIR"
}
trap cleanup EXIT

mkdir -p "$BUILD_DIR"

echo "=== Generating $COUNT deterministic SysV AMD64 ABI cross-link cases (seed=$SEED) ==="
"$PYTHON" "$ULISP_DIR/scripts/gen_sysv_abi_tests.py" --seed "$SEED" --count "$COUNT" --out-dir "$BUILD_DIR"

echo "=== Compiling ulisp-cc target object at -O2 and -O0 ==="
run_ucc -O2 -c -I "$BUILD_DIR" "$BUILD_DIR/abi_ulisp.c" -o "$BUILD_DIR/abi_ulisp_O2.o"
run_ucc -O0 -c -I "$BUILD_DIR" "$BUILD_DIR/abi_ulisp.c" -o "$BUILD_DIR/abi_ulisp_O0.o"

PASS_MATRIX=0
TOTAL_MATRIX=0
EXPECTED="SYSV_ABI_FUZZ_PASS:$COUNT"

run_matrix_check() {
    local label="$1"
    local host_obj="$2"
    local ulisp_obj="$3"
    local linker="$4"
    local link_flag="$5"
    local out_bin="$BUILD_DIR/bin_${PASS_MATRIX}"

    TOTAL_MATRIX=$((TOTAL_MATRIX + 1))
    if [ -n "$link_flag" ]; then
        "$linker" "$link_flag" "$host_obj" "$ulisp_obj" -o "$out_bin"
    else
        "$linker" "$host_obj" "$ulisp_obj" -o "$out_bin"
    fi

    set +e
    local actual
    actual="$(timeout 10 "$out_bin")"
    local rc=$?
    set -e

    if [ "$rc" -ne 0 ] || [ "$actual" != "$EXPECTED" ]; then
        echo "  [FAIL] $label (rc=$rc)"
        echo "    expected: $EXPECTED"
        echo "    actual:   $actual"
        exit 1
    fi
    echo "  [PASS] $label -> $actual"
    PASS_MATRIX=$((PASS_MATRIX + 1))
}

# 1. Host GCC <-> ulisp-cc bidirectional cross-linking
gcc -std=gnu99 -O2 -Wall -Wextra -c -I "$BUILD_DIR" "$BUILD_DIR/abi_host.c" -o "$BUILD_DIR/abi_host_gcc_pie.o"
gcc -std=gnu99 -O2 -Wall -Wextra -fno-pie -c -I "$BUILD_DIR" "$BUILD_DIR/abi_host.c" -o "$BUILD_DIR/abi_host_gcc_nopie.o"

run_matrix_check "GCC (PIE)     <-> ulisp-cc -O2 ($COUNT bidirectional cases)" "$BUILD_DIR/abi_host_gcc_pie.o"   "$BUILD_DIR/abi_ulisp_O2.o" gcc ""
run_matrix_check "GCC (-no-pie) <-> ulisp-cc -O2 ($COUNT bidirectional cases)" "$BUILD_DIR/abi_host_gcc_nopie.o" "$BUILD_DIR/abi_ulisp_O2.o" gcc "-no-pie"
run_matrix_check "GCC (-no-pie) <-> ulisp-cc -O0 ($COUNT bidirectional cases)" "$BUILD_DIR/abi_host_gcc_nopie.o" "$BUILD_DIR/abi_ulisp_O0.o" gcc "-no-pie"

# 2. Host Clang <-> ulisp-cc bidirectional cross-linking
if command -v clang >/dev/null 2>&1; then
    clang -std=gnu99 -O2 -Wall -Wextra -c -I "$BUILD_DIR" "$BUILD_DIR/abi_host.c" -o "$BUILD_DIR/abi_host_clang_pie.o"
    clang -std=gnu99 -O2 -Wall -Wextra -fno-pie -c -I "$BUILD_DIR" "$BUILD_DIR/abi_host.c" -o "$BUILD_DIR/abi_host_clang_nopie.o"

    run_matrix_check "Clang (PIE)     <-> ulisp-cc -O2 ($COUNT bidirectional cases)" "$BUILD_DIR/abi_host_clang_pie.o"   "$BUILD_DIR/abi_ulisp_O2.o" clang ""
    run_matrix_check "Clang (-no-pie) <-> ulisp-cc -O2 ($COUNT bidirectional cases)" "$BUILD_DIR/abi_host_clang_nopie.o" "$BUILD_DIR/abi_ulisp_O2.o" clang "-no-pie"
    run_matrix_check "Clang (-no-pie) <-> ulisp-cc -O0 ($COUNT bidirectional cases)" "$BUILD_DIR/abi_host_clang_nopie.o" "$BUILD_DIR/abi_ulisp_O0.o" clang "-no-pie"
else
    echo "  [WARN] clang not found; skipped Clang cross-link matrix"
fi

echo "========================================================================"
echo " SysV AMD64 ABI Random Cross-Link Matrix (#1050): $PASS_MATRIX / $TOTAL_MATRIX PASS"
echo "========================================================================"
