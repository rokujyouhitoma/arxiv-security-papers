#!/bin/bash
set -euo pipefail

# =======================================================================
# Unit Test Suite: Bootstrap Diagnostics & Fallback Trace (Issue #605)
# =======================================================================

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ULISP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT_DIR="$(cd "$ULISP_DIR/.." && pwd)"
TEST_TMP="$ULISP_DIR/build/test_diagnostics_tmp"

mkdir -p "$TEST_TMP"

TESTS_RUN=0
TESTS_PASSED=0

assert_true() {
    local label="$1"
    local condition="$2"
    TESTS_RUN=$((TESTS_RUN + 1))
    if [ "$condition" = "1" ]; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo -e "  \033[1;32m[PASS]\033[0m $label"
    else
        echo -e "  \033[1;31m[FAIL]\033[0m $label" >&2
        exit 1
    fi
}

echo "======================================================="
echo " Starting Issue #605 (Bootstrap Diagnostics) Test Suite"
echo "======================================================="

# Extract diagnose_stage_failure definition from bootstrap.sh to test in isolation
EXTRACTED_LIB="$TEST_TMP/diag_lib.sh"
cat << 'EOF' > "$EXTRACTED_LIB"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
ULISP_DIR="$ROOT_DIR/ulisp"
BUILD_DIR="$ULISP_DIR/build"
PYTHON_BIN="python3"
if [ -x "$ROOT_DIR/.venv/bin/python" ]; then
    PYTHON_BIN="$ROOT_DIR/.venv/bin/python"
fi
BOOT_BIN="$ULISP_DIR/bin/ulisp-boot"
GOSH_BIN="$(command -v gosh 2>/dev/null || true)"
EOF

# Extract diagnose_stage_failure function from bootstrap.sh
sed -n '/^BOOTSTRAP_DIAGNOSE=/,/^check_asm_output()/p' "$ULISP_DIR/bootstrap.sh" | sed '$d' >> "$EXTRACTED_LIB"

# Prepare small sample Scheme input files
SAMPLE_INPUT="$TEST_TMP/sample_input.scm"
echo "(display 42)" > "$SAMPLE_INPUT"

SAMPLE_ERR_INPUT="$TEST_TMP/sample_err_input.scm"
echo "(undefined-variable-for-diag-test 1 2 3)" > "$SAMPLE_ERR_INPUT"

# --- Group 1: Advisory Banner & Error Classification ---
echo "--- Group 1: Advisory Banner & Error Classification ---"

# Test SIGSEGV classification (exit code 139)
OUT1="$TEST_TMP/out1.log"
(
    source "$EXTRACTED_LIB"
    export BOOTSTRAP_DIAGNOSE=1
    diagnose_stage_failure "Stage 2 (scheme-stage1)" "/dev/null" 139 "Crash during execution" "$SAMPLE_INPUT"
) > "$OUT1" 2>&1 || true

has_banner=$(grep -q "\[DIAGNOSTIC ADVISORY\] Bootstrap Stage Failure Detected!" "$OUT1" && echo 1 || echo 0)
assert_true "Advisory banner displayed on failure" "$has_banner"

has_sigsegv=$(grep -q "Segmentation fault (SIGSEGV)" "$OUT1" && echo 1 || echo 0)
assert_true "Exit code 139 classified as SIGSEGV" "$has_sigsegv"

# Test Scheme runtime exception classification
OUT2="$TEST_TMP/out2.log"
DUMMY_ERR_ASM="$TEST_TMP/dummy_err.s"
echo "*** ERROR: unbound variable: car" > "$DUMMY_ERR_ASM"
(
    source "$EXTRACTED_LIB"
    export BOOTSTRAP_DIAGNOSE=1
    diagnose_stage_failure "Stage 1 (native)" "$DUMMY_ERR_ASM" 0 "Runtime exception" "$SAMPLE_INPUT"
) > "$OUT2" 2>&1 || true

has_extracted=$(grep -q "\*\*\* ERROR: unbound variable: car" "$OUT2" && echo 1 || echo 0)
assert_true "Runtime error message extracted and displayed" "$has_extracted"

# --- Group 2: Suppression with BOOTSTRAP_DIAGNOSE=0 ---
echo "--- Group 2: Suppression with BOOTSTRAP_DIAGNOSE=0 ---"

OUT3="$TEST_TMP/out3.log"
(
    source "$EXTRACTED_LIB"
    export BOOTSTRAP_DIAGNOSE=0
    diagnose_stage_failure "Stage 2 (scheme-stage1)" "/dev/null" 139 "Crash" "$SAMPLE_INPUT"
) > "$OUT3" 2>&1 || true

is_suppressed=$([ ! -s "$OUT3" ] && echo 1 || echo 0)
assert_true "Diagnostics completely suppressed when BOOTSTRAP_DIAGNOSE=0" "$is_suppressed"

# --- Group 3: Recursion Guard ---
echo "--- Group 3: Recursion Guard ---"

OUT4="$TEST_TMP/out4.log"
(
    source "$EXTRACTED_LIB"
    export BOOTSTRAP_DIAGNOSE=1
    _DIAGNOSING=1
    diagnose_stage_failure "Stage 2" "/dev/null" 1 "Recursive call test" "$SAMPLE_INPUT"
) > "$OUT4" 2>&1 || true

is_recursion_guarded=$([ ! -s "$OUT4" ] && echo 1 || echo 0)
assert_true "Recursion guard (_DIAGNOSING=1) prevents repeated diagnosis" "$is_recursion_guarded"

# --- Group 4: Direct Fallback Command Output ---
echo "--- Group 4: Direct Fallback Command Output ---"

has_repro_cmd=$(grep -q "Direct Reproduction Command" "$OUT1" && echo 1 || echo 0)
assert_true "Direct reproduction command provided in output" "$has_repro_cmd"

# --- Group 5: Secondary Diagnostic Trace Execution ---
echo "--- Group 5: Secondary Diagnostic Trace Execution ---"

OUT5="$TEST_TMP/out5.log"
(
    source "$EXTRACTED_LIB"
    export BOOTSTRAP_DIAGNOSE=1
    diagnose_stage_failure "Stage 2 (scheme-stage1)" "/dev/null" 1 "Unbound variable error" "$SAMPLE_ERR_INPUT"
) > "$OUT5" 2>&1 || true

has_fallback_attempt=$(grep -E -q "Executing Secondary Diagnostic Fallback Trace" "$OUT5" && echo 1 || echo 0)
assert_true "Secondary diagnostic fallback execution triggered" "$has_fallback_attempt"

# --- Group 6: ULisp Interpreter Stage 1 Flags in --help (Issue #1072) ---
echo "--- Group 6: ULisp Interpreter Stage 1 Flags in --help (Issue #1072) ---"

HELP_OUT="$TEST_TMP/help.log"
bash "$ULISP_DIR/bootstrap.sh" --help > "$HELP_OUT" 2>&1
for flag in --with-ulisp-vm --with-ulisp-jit --with-ulisp-no-jit --with-ulisp-cng; do
    has_flag=$(grep -q -- "$flag" "$HELP_OUT" && echo 1 || echo 0)
    assert_true "bootstrap.sh --help lists $flag" "$has_flag"
done

# --- Group 7: Mutually Exclusive Stage 1 Host Interpreter Validation (Issue #1072) ---
echo "--- Group 7: Mutually Exclusive Stage 1 Host Interpreter Validation (Issue #1072) ---"

check_mutex_conflict() {
    local desc="$1"
    shift
    local err_file="$TEST_TMP/mutex_$(echo "$desc" | tr ' /-' '___').log"
    local rc=0
    bash "$ULISP_DIR/bootstrap.sh" "$@" > "$err_file" 2>&1 || rc=$?
    local failed_cleanly=0
    if [ "$rc" -ne 0 ] && grep -qiE "mutually exclusive|conflict" "$err_file"; then
        failed_cleanly=1
    fi
    assert_true "Mutually exclusive flags fail closed ($desc)" "$failed_cleanly"
}

check_mutex_conflict "vm+gosh" --with-ulisp-vm --with-gosh
check_mutex_conflict "vm+jit" --with-ulisp-vm --with-ulisp-jit
check_mutex_conflict "jit+no-jit" --with-ulisp-jit --with-ulisp-no-jit
check_mutex_conflict "cng+ilisp" --with-ulisp-cng --from-ilisp

# --- Group 8: ULisp VM + R7RS Loader Smoke Compilation of 42 (Issue #1072) ---
echo "--- Group 8: ULisp VM + R7RS Loader Smoke Compilation of 42 (Issue #1072) ---"

if [ ! -x "$ULISP_DIR/bin/ulisp-vm" ]; then
    make -C "$ULISP_DIR" bin/ulisp-vm > "$TEST_TMP/build_vm.log" 2>&1
fi

SMOKE_ASM="$TEST_TMP/smoke_42.s"
SMOKE_OBJ="$TEST_TMP/smoke_42.o"
SMOKE_BIN="$TEST_TMP/smoke_42"
SMOKE_ERR="$TEST_TMP/smoke_42.err"
SMOKE_OUT=""
smoke_ok=0
if printf '42\n' | env ULISP_GC_PROFILE=compiler ULISP_VM_MAX_STACK=131072 ULISP_VM_FUEL=unlimited \
    ULISP_LOADER_COMPAT=1 ULISP_LOADER_SILENT=1 ULISP_LOADER_TARGET="$ULISP_DIR/compiler.scm" \
    "$ULISP_DIR/bin/ulisp-vm" --max-stack 131072 --fuel unlimited \
    "$ULISP_DIR/tools/r7rs_define_macro_loader.scm" > "$SMOKE_ASM" 2> "$SMOKE_ERR"; then
    if as --64 "$SMOKE_ASM" -o "$SMOKE_OBJ" && \
       ld -m elf_x86_64 -static --gc-sections "$SMOKE_OBJ" -o "$SMOKE_BIN"; then
        SMOKE_OUT="$(ULISP_PRINT_RESULT=1 "$SMOKE_BIN" 2>/dev/null || true)"
        if [ "$SMOKE_OUT" = "42" ]; then
            smoke_ok=1
        fi
    fi
fi
assert_true "bin/ulisp-vm + r7rs_define_macro_loader + compiler.scm compiles 42 -> 42" "$smoke_ok"

# --- Group 9: Forced 4 MB Nursery Minor GC Compilation (ULISP_GC_PROFILE=standard, Issue #1076) ---
echo "--- Group 9: Forced 4 MB Nursery Minor GC Compilation (Issue #1076) ---"

STD_ASM="$TEST_TMP/std_42.s"
STD_OBJ="$TEST_TMP/std_42.o"
STD_BIN="$TEST_TMP/std_42"
STD_ERR="$TEST_TMP/std_42.err"
STD_OUT=""
std_ok=0
if printf '42\n' | env ULISP_GC_PROFILE=standard ULISP_VM_MAX_STACK=131072 ULISP_VM_FUEL=unlimited \
    ULISP_LOADER_COMPAT=1 ULISP_LOADER_SILENT=1 ULISP_LOADER_TARGET="$ULISP_DIR/compiler.scm" \
    "$ULISP_DIR/bin/ulisp-vm" --max-stack 131072 --fuel unlimited \
    "$ULISP_DIR/tools/r7rs_define_macro_loader.scm" > "$STD_ASM" 2> "$STD_ERR"; then
    if ! grep -q "unbound variable" "$STD_ERR" && \
       as --64 "$STD_ASM" -o "$STD_OBJ" && \
       ld -m elf_x86_64 -static --gc-sections "$STD_OBJ" -o "$STD_BIN"; then
        STD_OUT="$(ULISP_PRINT_RESULT=1 "$STD_BIN" 2>/dev/null || true)"
        if [ "$STD_OUT" = "42" ]; then
            std_ok=1
        fi
    fi
fi
assert_true "bin/ulisp-vm under ULISP_GC_PROFILE=standard (4MB nursery) compiles 42 -> 42 cleanly" "$std_ok"

# --- Group 10: Precompiled .ubc Bytecode Cache Round-Trip & Tamper Rejection (Issue #1079) ---
echo "--- Group 10: Precompiled .ubc Bytecode Cache Round-Trip & Tamper Rejection (Issue #1079) ---"

UBC_SRC="$TEST_TMP/ubc_prog.scm"
UBC_FILE="$TEST_TMP/ubc_prog.ubc"
UBC_ERR="$TEST_TMP/ubc_err.log"
cat << 'EOF' > "$UBC_SRC"
(define (ubc-helper x y) (list x (+ x y) (string-append "k" "v")))
(ubc-helper 10 32)
EOF

ubc_roundtrip_ok=0
if "$ULISP_DIR/bin/ulisp-vm" --emit-ubc "$UBC_FILE" "$UBC_SRC" > /dev/null 2> "$UBC_ERR" && [ -s "$UBC_FILE" ]; then
    UBC_OUT="$("$ULISP_DIR/bin/ulisp-vm" -p --load-ubc "$UBC_FILE" 2> "$UBC_ERR" || true)"
    if [ "$UBC_OUT" = '(10 42 "kv")' ]; then
        ubc_roundtrip_ok=1
    fi
fi
assert_true "bin/ulisp-vm --emit-ubc / --load-ubc round-trip executes cleanly" "$ubc_roundtrip_ok"

# Tamper check 1: invalid magic header
UBC_BAD_MAGIC="$TEST_TMP/bad_magic.ubc"
sed 's/ulisp-ubc-v1/evil-magic-v9/' "$UBC_FILE" > "$UBC_BAD_MAGIC"
bad_magic_rejected=0
if ! "$ULISP_DIR/bin/ulisp-vm" --load-ubc "$UBC_BAD_MAGIC" > "$TEST_TMP/bad1.out" 2> "$TEST_TMP/bad1.err"; then
    if [ ! -s "$TEST_TMP/bad1.out" ] && grep -qi "verification failed" "$TEST_TMP/bad1.err"; then
        bad_magic_rejected=1
    fi
fi
assert_true ".ubc tamper rejected on invalid magic header" "$bad_magic_rejected"

# Tamper check 2: mismatched ISA op-max version
UBC_BAD_ISA="$TEST_TMP/bad_isa.ubc"
sed 's/(ulisp-ubc-v1 [0-9]\+/(ulisp-ubc-v1 999/' "$UBC_FILE" > "$UBC_BAD_ISA"
bad_isa_rejected=0
if ! "$ULISP_DIR/bin/ulisp-vm" --load-ubc "$UBC_BAD_ISA" > "$TEST_TMP/bad2.out" 2> "$TEST_TMP/bad2.err"; then
    if [ ! -s "$TEST_TMP/bad2.out" ] && grep -qi "verification failed" "$TEST_TMP/bad2.err"; then
        bad_isa_rejected=1
    fi
fi
assert_true ".ubc tamper rejected on mismatched ISA op-max version" "$bad_isa_rejected"

# Tamper check 3: corrupt code vector caught by verify-bytecode-proto (#(15) -> #(99 15))
UBC_BAD_OP="$TEST_TMP/bad_op.ubc"
sed 's/#(15)/#(99 15)/' "$UBC_FILE" > "$UBC_BAD_OP"
# Fallback if no #(15) occurred: inject illegal opcode 999 at any code vector #(
if cmp -s "$UBC_FILE" "$UBC_BAD_OP"; then
    python3 -c '
s = open("'"$UBC_FILE"'").read()
i = s.find("(p ")
j = s.find("#(", i)
open("'"$UBC_BAD_OP"'", "w").write(s[:j+2] + "999 " + s[j+2:])
'
fi
bad_op_rejected=0
if ! "$ULISP_DIR/bin/ulisp-vm" --load-ubc "$UBC_BAD_OP" > "$TEST_TMP/bad3.out" 2> "$TEST_TMP/bad3.err"; then
    if [ ! -s "$TEST_TMP/bad3.out" ] && grep -qi "verification failed" "$TEST_TMP/bad3.err"; then
        bad_op_rejected=1
    fi
fi
assert_true ".ubc tamper rejected on invalid opcode via verify-bytecode-proto" "$bad_op_rejected"

# Cleanup temporary test files
rm -rf "$TEST_TMP"

echo "======================================================="
echo " Test Suite Results: $TESTS_PASSED / $TESTS_RUN Passed"
echo "======================================================="
