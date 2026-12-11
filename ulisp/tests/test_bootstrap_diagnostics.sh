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

echo "--- Group 11: Tiered JIT External Symbol & Pure Named-Let Promotion (Issue #1078) ---"
TIER1_SRC="$TEST_TMP/tier1_cov.scm"
TIER1_ERR="$TEST_TMP/tier1_err.log"
cat << 'EOF' > "$TIER1_SRC"
(define (hot-tier1-fn xs target s)
  (let loop ((cur xs) (idx 0) (acc 0))
    (if (null? cur)
        (if (and (equal? target (cadddr xs))
                 (assq 'b '((a . 1) (b . 2)))
                 (pair? (memq 'y '(x y z)))
                 (string=? s "kv")
                 (= (length xs) 4)
                 (eqv? (caddr xs) 3))
            acc
            -1)
        (loop (cdr cur) (+ idx 1) (+ acc (car cur))))))

(let lp ((k 0) (res 0))
  (if (= k 80)
      res
      (let ((tmp (list 1 2 3 (+ 4 0))))
        (lp (+ k 1) (hot-tier1-fn tmp 4 "kv")))))
EOF

tier1_ok=0
tier1_stats_ok=0
TIER1_OUT="$("$ULISP_DIR/bin/ulisp-jit" --mode=tiered --stats -p "$TIER1_SRC" 2> "$TIER1_ERR" || true)"
if [ "$TIER1_OUT" = "10" ] && ! grep -q "Unbound Symbol" "$TIER1_ERR"; then
    tier1_ok=1
fi
if grep -qE "promotions=[1-9][0-9]* dispatches=[1-9][0-9]*" "$TIER1_ERR"; then
    tier1_stats_ok=1
fi
assert_true "bin/ulisp-jit --mode=tiered resolves equal?/memq/assq/named-let with 0 Unbound Symbol errors" "$tier1_ok"
assert_true "bin/ulisp-jit --mode=tiered reports promotions>=1 and dispatches>=1" "$tier1_stats_ok"

tier1_gc_ok=0
TIER1_GC_OUT="$(ULISP_GC_PROFILE=standard "$ULISP_DIR/bin/ulisp-jit" --mode=tiered -p "$TIER1_SRC" 2> "$TEST_TMP/tier1_gc_err.log" || true)"
if [ "$TIER1_GC_OUT" = "10" ] && ! grep -q "Unbound Symbol" "$TEST_TMP/tier1_gc_err.log"; then
    tier1_gc_ok=1
fi
assert_true "bin/ulisp-jit --mode=tiered survives ULISP_GC_PROFILE=standard (4MB nursery) under host allocation stress" "$tier1_gc_ok"

TIER1_TRANS_SRC="$TEST_TMP/tier1_trans.scm"
cat <<'EOF' > "$TIER1_TRANS_SRC"
(define (pure-leaf a b)
  (if (even? a) (+ a b) (- a b)))

(define (pure-caller x y)
  (if (positive? x)
      (+ (pure-leaf x y) (pure-leaf (+ x 1) y))
      0))

(define first-sum
  (let lp ((k 0) (acc 0))
    (if (= k 60)
        acc
        (lp (+ k 1) (+ acc (pure-caller 4 1))))))

(set! pure-leaf (lambda (a b) (+ (* a b) 10)))

(define second-val (pure-caller 4 1))
(+ first-sum second-val)
EOF

tier1_trans_ok=0
TIER1_TRANS_OUT="$("$ULISP_DIR/bin/ulisp-jit" --mode=tiered --stats -p "$TIER1_TRANS_SRC" 2> "$TEST_TMP/tier1_trans_err.log" || true)"
if [ "$TIER1_TRANS_OUT" = "569" ] && \
   ! grep -q "Unbound Symbol" "$TEST_TMP/tier1_trans_err.log" && \
   grep -qE "promotions=[1-9][0-9]* dispatches=[1-9][0-9]*" "$TEST_TMP/tier1_trans_err.log"; then
    tier1_trans_ok=1
fi
assert_true "bin/ulisp-jit --mode=tiered promotes transitive pure callees and invalidates on set!" "$tier1_trans_ok"

TIER1_ALLOC_SRC="$TEST_TMP/tier1_alloc_gc.scm"
cat <<'EOF' > "$TIER1_ALLOC_SRC"
(define (make-pair-chain n)
  (let loop ((i 0) (acc '()))
    (if (= i n)
        (car (car acc))
        (loop (+ i 1) (cons (list i (+ i 1)) acc)))))

(let outer ((k 0) (sum 0))
  (if (= k 400)
      sum
      (outer (+ k 1) (+ sum (make-pair-chain 700)))))
EOF

tier1_alloc_gc_ok=0
TIER1_ALLOC_OUT="$(ULISP_GC_PROFILE=standard "$ULISP_DIR/bin/ulisp-jit" --mode=tiered --tier1-threshold=16 --stats -p "$TIER1_ALLOC_SRC" 2> "$TEST_TMP/tier1_alloc_err.log" || true)"
if [ "$TIER1_ALLOC_OUT" = "279600" ] && \
   ! grep -q "Unbound Symbol" "$TEST_TMP/tier1_alloc_err.log" && \
   grep -qE "promotions=[1-9][0-9]* dispatches=[1-9][0-9]*" "$TEST_TMP/tier1_alloc_err.log"; then
    tier1_alloc_gc_ok=1
fi
assert_true "bin/ulisp-jit --mode=tiered allocating cons/list survives 4MB nursery GC (>19MB allocs)" "$tier1_alloc_gc_ok"

TIER1_GVAR_SRC="$TEST_TMP/tier1_gvar_sym.scm"
cat <<'EOF' > "$TIER1_GVAR_SRC"
(define *gbox* (cons 10 '()))
(define *gmult* 2)

(define (use-gvar-and-sym sym)
  (+ (* (car *gbox*) *gmult*)
     (string-length (symbol->string sym))))

(define p1
  (let lp ((k 0) (acc 0))
    (if (= k 50)
        acc
        (lp (+ k 1) (+ acc (use-gvar-and-sym 'alpha))))))

(set-car! *gbox* 20)
(set! *gmult* 3)
(define p2 (use-gvar-and-sym 'beta))
(+ p1 p2)
EOF

tier1_gvar_ok=0
TIER1_GVAR_OUT="$("$ULISP_DIR/bin/ulisp-jit" --mode=tiered --tier1-threshold=16 --stats -p "$TIER1_GVAR_SRC" 2> "$TEST_TMP/tier1_gvar_err.log" || true)"
if [ "$TIER1_GVAR_OUT" = "1314" ] && \
   ! grep -q "Unbound Symbol" "$TEST_TMP/tier1_gvar_err.log" && \
   grep -qE "promotions=[1-9][0-9]* dispatches=[1-9][0-9]*" "$TEST_TMP/tier1_gvar_err.log"; then
    tier1_gvar_ok=1
fi
assert_true "bin/ulisp-jit --mode=tiered promotes global reads + symbol->string with live updates" "$tier1_gvar_ok"

# ---------------------------------------------------------
# Group 12: Whole-Module CNG & CoW Batch Execution (Issue #1077)
# ---------------------------------------------------------
echo ""
echo "[Group 12] Testing bin/ulisp-cng --cng-whole-module & --cng-batch (Issue #1077)..."

CNG_WM_OUT="$(ULISP_GC_PROFILE=standard "$ULISP_DIR/bin/ulisp-cng" --cng-whole-module --stats -p -e '(define *g* (cons 0 (quote ()))) (let loop ((i 0)) (if (= i 100000) (car *g*) (begin (set-car! *g* (+ (car *g*) 1)) (let ((tmp (list i (+ i 1)))) (loop (+ i 1))))))' 2> "$TEST_TMP/cng_wm_err.log" || true)"
cng_wm_ok=0
if [ "$CNG_WM_OUT" = "100000" ] && grep -q "CNG Whole-Module Stats" "$TEST_TMP/cng_wm_err.log"; then
    cng_wm_ok=1
fi
assert_true "bin/ulisp-cng --cng-whole-module executes with cooperative 4MB nursery GC" "$cng_wm_ok"

CNG_BATCH_PROG="$TEST_TMP/cng_batch_prog.scm"
cat <<'EOF' > "$CNG_BATCH_PROG"
(define (sum-stream)
  (let loop ((acc 0))
    (let ((x (read)))
      (if (eof-object? x)
          (begin
            (display acc)
            (newline))
          (loop (+ acc x))))))
(sum-stream)
EOF
printf "10\n20\n12\n" > "$TEST_TMP/cng_in1.txt"
printf "100\n23\n" > "$TEST_TMP/cng_in2.txt"
cat <<EOF > "$TEST_TMP/cng_batch_manifest.scm"
("$TEST_TMP/cng_in1.txt" "$TEST_TMP/cng_out1.txt")
("$TEST_TMP/cng_in2.txt" "$TEST_TMP/cng_out2.txt")
EOF
cng_batch_ok=0
if "$ULISP_DIR/bin/ulisp-cng" --cng-whole-module --cng-batch "$TEST_TMP/cng_batch_manifest.scm" --cng-jobs 2 --stats "$CNG_BATCH_PROG" 2> "$TEST_TMP/cng_batch_err.log"; then
    out1="$(tr -d '\r\n' < "$TEST_TMP/cng_out1.txt")"
    out2="$(tr -d '\r\n' < "$TEST_TMP/cng_out2.txt")"
    if [ "$out1" = "42" ] && [ "$out2" = "123" ] && grep -q "jobs=2 workers=2" "$TEST_TMP/cng_batch_err.log"; then
        cng_batch_ok=1
    fi
fi
assert_true "bin/ulisp-cng --cng-batch --cng-jobs 2 runs CoW workers accurately" "$cng_batch_ok"

cng_neg_jobs0=0
if ! "$ULISP_DIR/bin/ulisp-cng" --cng-jobs 0 -p -e "(+ 1 1)" >/dev/null 2>&1; then
    cng_neg_jobs0=1
fi
assert_true "bin/ulisp-cng --cng-jobs 0 fails closed" "$cng_neg_jobs0"

cng_neg_jobs99=0
if ! "$ULISP_DIR/bin/ulisp-cng" --cng-jobs 99 -p -e "(+ 1 1)" >/dev/null 2>&1; then
    cng_neg_jobs99=1
fi
assert_true "bin/ulisp-cng --cng-jobs 99 fails closed" "$cng_neg_jobs99"

cng_neg_arena=0
if ! ULISP_CNG_WORKER_ARENA_MB=99999 "$ULISP_DIR/bin/ulisp-cng" --cng-whole-module -p -e "(+ 1 1)" >/dev/null 2>&1; then
    cng_neg_arena=1
fi
assert_true "ULISP_CNG_WORKER_ARENA_MB=99999 fails closed" "$cng_neg_arena"

cng_neg_missing=0
if ! "$ULISP_DIR/bin/ulisp-cng" --cng-batch "$TEST_TMP/no_such_manifest.scm" "$CNG_BATCH_PROG" >/dev/null 2>&1; then
    cng_neg_missing=1
fi
assert_true "bin/ulisp-cng --cng-batch with missing manifest fails closed" "$cng_neg_missing"

cat <<EOF > "$TEST_TMP/cng_fail_manifest.scm"
("$TEST_TMP/no_such_input_file.txt" "$TEST_TMP/cng_fail_out.txt")
EOF
cng_neg_worker=0
if ! "$ULISP_DIR/bin/ulisp-cng" --cng-whole-module --cng-batch "$TEST_TMP/cng_fail_manifest.scm" --cng-jobs 1 "$CNG_BATCH_PROG" >/dev/null 2>&1; then
    cng_neg_worker=1
fi
assert_true "bin/ulisp-cng --cng-batch propagates worker failure exit code" "$cng_neg_worker"

echo "--- Group 13: Cooperative Host GC & Large-Object Nursery Expansion (Issue #1081) ---"
LIST100K_PROG="$TEST_TMP/g13_list100k.scm"
cat <<'EOF' > "$LIST100K_PROG"
(define (iota n acc) (if (= n 0) acc (iota (- n 1) (cons n acc))))
(define (sum-list lst acc) (if (pair? lst) (sum-list (cdr lst) (+ acc (car lst))) acc))
(display (sum-list (iota 100000 '()) 0))
(newline)
EOF

LIST300K_PROG="$TEST_TMP/g13_list300k.scm"
cat <<'EOF' > "$LIST300K_PROG"
(define (iota n acc) (if (= n 0) acc (iota (- n 1) (cons n acc))))
(define (sum-list lst acc) (if (pair? lst) (sum-list (cdr lst) (+ acc (car lst))) acc))
(display (sum-list (iota 300000 '()) 0))
(newline)
EOF

SIEVE1M_PROG="$TEST_TMP/g13_sieve1m.scm"
cat <<'EOF' > "$SIEVE1M_PROG"
(define (sieve limit)
  (let ((flags (make-vector (+ limit 1) #t)))
    (define (mark j step) (if (<= j limit) (begin (vector-set! flags j #f) (mark (+ j step) step))))
    (define (outer i count)
      (if (> i limit) count
          (if (vector-ref flags i)
              (begin (if (<= (* i i) limit) (mark (* i i) i)) (outer (+ i 1) (+ count 1)))
              (outer (+ i 1) count))))
    (outer 2 0)))
(display (sieve 1000000))
(newline)
EOF

REPLARGE_PROG="$TEST_TMP/g13_rep_large.scm"
cat <<'EOF' > "$REPLARGE_PROG"
(define (run-rep n acc)
  (if (= n 0) acc
      (let ((v (make-vector 1000001 1)))
        (vector-set! v 0 n)
        (vector-set! v 1000000 n)
        (run-rep (- n 1) (+ acc (+ (vector-ref v 0) (vector-ref v 1000000)))))))
(display (run-rep 20 0))
(newline)
EOF

CROSSWB_PROG="$TEST_TMP/g13_cross_wb.scm"
cat <<'EOF' > "$CROSSWB_PROG"
(define v (make-vector 100 0))
(define (burn n acc) (if (= n 0) acc (burn (- n 1) (+ acc (car (cons n 1))))))
(burn 250000 0)
(vector-set! v 0 (cons 40 2))
(burn 250000 0)
(display (+ (car (vector-ref v 0)) (cdr (vector-ref v 0))))
(newline)
EOF

g13_tiered_100k=0
if [ "$(env -u ULISP_GC_PROFILE "$ULISP_DIR/bin/ulisp-jit" --mode=tiered --max-stack 524288 --fuel unlimited "$LIST100K_PROG" 2>/dev/null | tr -d '\r\n')" = "5000050000" ]; then
    g13_tiered_100k=1
fi
assert_true "default GC: ulisp-jit --mode=tiered completes list(100k)" "$g13_tiered_100k"

g13_cng_100k=0
if [ "$(env -u ULISP_GC_PROFILE "$ULISP_DIR/bin/ulisp-cng" --max-stack 524288 --fuel unlimited "$LIST100K_PROG" 2>/dev/null | tr -d '\r\n')" = "5000050000" ]; then
    g13_cng_100k=1
fi
assert_true "default GC: ulisp-cng completes list(100k)" "$g13_cng_100k"

g13_tiered_300k=0
if [ "$(env -u ULISP_GC_PROFILE "$ULISP_DIR/bin/ulisp-jit" --mode=tiered --max-stack 524288 --fuel unlimited "$LIST300K_PROG" 2>/dev/null | tr -d '\r\n')" = "45000150000" ]; then
    g13_tiered_300k=1
fi
assert_true "default GC: ulisp-jit --mode=tiered completes list(300k) with Minor GC" "$g13_tiered_300k"

g13_cng_300k=0
if [ "$(env -u ULISP_GC_PROFILE "$ULISP_DIR/bin/ulisp-cng" --max-stack 524288 --fuel unlimited "$LIST300K_PROG" 2>/dev/null | tr -d '\r\n')" = "45000150000" ]; then
    g13_cng_300k=1
fi
assert_true "default GC: ulisp-cng completes list(300k) with Minor GC" "$g13_cng_300k"

g13_vm_sieve=0
if [ "$(env -u ULISP_GC_PROFILE "$ULISP_DIR/bin/ulisp-vm" --max-stack 524288 --fuel unlimited "$SIEVE1M_PROG" 2>/dev/null | tr -d '\r\n')" = "78498" ]; then
    g13_vm_sieve=1
fi
assert_true "default GC: ulisp-vm completes sieve(1M) (>4MB vector)" "$g13_vm_sieve"

g13_tiered_sieve=0
if [ "$(env -u ULISP_GC_PROFILE "$ULISP_DIR/bin/ulisp-jit" --mode=tiered --max-stack 524288 --fuel unlimited "$SIEVE1M_PROG" 2>/dev/null | tr -d '\r\n')" = "78498" ]; then
    g13_tiered_sieve=1
fi
assert_true "default GC: ulisp-jit --mode=tiered completes sieve(1M) (>4MB vector)" "$g13_tiered_sieve"

g13_cng_sieve=0
if [ "$(env -u ULISP_GC_PROFILE "$ULISP_DIR/bin/ulisp-cng" --max-stack 524288 --fuel unlimited "$SIEVE1M_PROG" 2>/dev/null | tr -d '\r\n')" = "78498" ]; then
    g13_cng_sieve=1
fi
assert_true "default GC: ulisp-cng completes sieve(1M) (>4MB vector)" "$g13_cng_sieve"

g13_cng_wm_sieve=0
if [ "$(env -u ULISP_GC_PROFILE "$ULISP_DIR/bin/ulisp-cng" --cng-whole-module --max-stack 524288 --fuel unlimited "$SIEVE1M_PROG" 2>/dev/null | tr -d '\r\n')" = "78498" ]; then
    g13_cng_wm_sieve=1
fi
assert_true "default GC: ulisp-cng --cng-whole-module completes sieve(1M) (>4MB vector)" "$g13_cng_wm_sieve"

g13_rep_cng=0
if [ "$(env -u ULISP_GC_PROFILE "$ULISP_DIR/bin/ulisp-cng" --max-stack 524288 --fuel unlimited "$REPLARGE_PROG" 2>/dev/null | tr -d '\r\n')" = "420" ]; then
    g13_rep_cng=1
fi
assert_true "default GC: ulisp-cng reclaims 20x 8MB vectors (160MB cumulative) without OOM" "$g13_rep_cng"

g13_rep_vm=0
if [ "$(env -u ULISP_GC_PROFILE "$ULISP_DIR/bin/ulisp-vm" --max-stack 524288 --fuel unlimited "$REPLARGE_PROG" 2>/dev/null | tr -d '\r\n')" = "420" ]; then
    g13_rep_vm=1
fi
assert_true "default GC: ulisp-vm reclaims 20x 8MB vectors (160MB cumulative) without OOM" "$g13_rep_vm"

g13_wb_cng=0
if [ "$(env -u ULISP_GC_PROFILE "$ULISP_DIR/bin/ulisp-cng" --max-stack 524288 --fuel unlimited "$CROSSWB_PROG" 2>/dev/null | tr -d '\r\n')" = "42" ]; then
    g13_wb_cng=1
fi
assert_true "default GC: ulisp-cng preserves cross-form mature write-barrier + Minor GC" "$g13_wb_cng"

g13_cwe400_cng=0
if ! env -u ULISP_GC_PROFILE "$ULISP_DIR/bin/ulisp-cng" -e "(display (vector-length (make-vector 100000000 #t)))" >/dev/null 2>&1; then
    g13_cwe400_cng=1
fi
assert_true "default GC: ulisp-cng fails closed on >512MB vector allocation (CWE-400)" "$g13_cwe400_cng"

g13_cwe400_vm=0
if ! env -u ULISP_GC_PROFILE "$ULISP_DIR/bin/ulisp-vm" -e "(display (vector-length (make-vector 100000000 #t)))" >/dev/null 2>&1; then
    g13_cwe400_vm=1
fi
assert_true "default GC: ulisp-vm fails closed on >512MB vector allocation (CWE-400)" "$g13_cwe400_vm"

# Cleanup temporary test files
rm -rf "$TEST_TMP"

echo "======================================================="
echo " Test Suite Results: $TESTS_PASSED / $TESTS_RUN Passed"
echo "======================================================="
