#!/usr/bin/env bash
# ==============================================================================
# ULisp Pure Self-Contained Bootstrap & Toolchain Isolation Test Suite
# Conforms to DSN-33 Architecture Specification & Issue #617
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ULISP_DIR="$(dirname "$SCRIPT_DIR")"
BUILD_DIR="$ULISP_DIR/build/test_pure_bootstrap"
STUBS_DIR="$BUILD_DIR/isolated_stubs"
COMPILER="$ULISP_DIR/bin/ulisp-boot"

mkdir -p "$BUILD_DIR" "$STUBS_DIR"

echo "========================================================================"
echo " Starting Pure Self-Contained Bootstrap Isolation Suite (#617 / #995)"
echo " Environment: gcc, clang, as, ld, objcopy, strip, python, python3, gosh"
echo "              completely masked by exit-99 shadow stubs BEFORE any build"
echo "========================================================================"

if [ ! -x "$COMPILER" ]; then
    echo "FATAL: Bootstrap seed compiler $COMPILER not found!" >&2
    exit 1
fi

PASS_COUNT=0
TOTAL_COUNT=0

# ------------------------------------------------------------------------------
# 1. Setup Shadow Stubs (Exit code 99 upon invocation) BEFORE any build
# ------------------------------------------------------------------------------
create_failing_stub() {
    local tool_name="$1"
    local stub_path="$STUBS_DIR/$tool_name"
    cat <<EOF > "$stub_path"
#!/bin/sh
echo "FATAL: Host external tool '$tool_name' was unexpectedly invoked in pure bootstrap mode!" >&2
exit 99
EOF
    chmod +x "$stub_path"
}

MASKED_TOOLS="gcc clang as ld objcopy strip python python3 gosh"
for tool in $MASKED_TOOLS; do
    create_failing_stub "$tool"
done

# Prepend stubs directory to PATH to completely mask external toolchains
ORIGINAL_PATH="$PATH"
export PATH="$STUBS_DIR:$PATH"

# ------------------------------------------------------------------------------
# 2. Verify Stub Masking
# ------------------------------------------------------------------------------
echo "--- Step 1: Verifying Host Toolchain Shadowing (9 tools) ---"
for tool in $MASKED_TOOLS; do
    TOTAL_COUNT=$((TOTAL_COUNT + 1))
    set +e
    "$tool" >/dev/null 2>&1
    tool_rc=$?
    set -e
    if [ "$tool_rc" -ne 99 ]; then
        echo "  [FAIL] Tool '$tool' was not properly masked (exit code: $tool_rc, expected 99)"
        exit 1
    fi
    PASS_COUNT=$((PASS_COUNT + 1))
    printf "  \033[32m[PASS]\033[0m Shadow stub verified for '%s' (exited with code 99)\n" "$tool"
done

# ------------------------------------------------------------------------------
# 3. Direct-to-ELF Mode Isolation Verification
# ------------------------------------------------------------------------------
echo "--- Step 2: Direct-to-ELF (--target-elf) Zero-Host-Tool Verification ---"
TOTAL_COUNT=$((TOTAL_COUNT + 1))
TEST1_BIN="$BUILD_DIR/pure_direct_elf"
"$COMPILER" -e '(display (+ (* 6 7) 0)) (newline)' --target-elf -o "$TEST1_BIN"
OUT1="$("$TEST1_BIN")"
if [ "$OUT1" != "42" ]; then
    echo "  [FAIL] Direct-to-ELF returned unexpected output: '$OUT1'"
    exit 1
fi
PASS_COUNT=$((PASS_COUNT + 1))
printf "  \033[32m[PASS]\033[0m Direct-to-ELF executable generated without external tools (output: %s)\n" "$OUT1"

# ------------------------------------------------------------------------------
# 4. Built-in Relocatable Object (-c) & Linker (--ld) Isolation Verification
# ------------------------------------------------------------------------------
echo "--- Step 3: Built-in Relocatable Object (-c) & Static Linker (--ld) Verification ---"
TOTAL_COUNT=$((TOTAL_COUNT + 1))
TEST2_SCM="$BUILD_DIR/test_pure_obj.scm"
TEST2_OBJ="$BUILD_DIR/test_pure_obj.o"
TEST2_BIN="$BUILD_DIR/test_pure_obj_bin"
cat <<'EOF' > "$TEST2_SCM"
(define (fact n)
  (if (<= n 1)
      1
      (* n (fact (- n 1)))))
(fact 5)
EOF
"$COMPILER" -c "$TEST2_SCM" -o "$TEST2_OBJ"
"$COMPILER" --ld "$TEST2_OBJ" -o "$TEST2_BIN"
OUT2="$(ULISP_PRINT_RESULT=1 "$TEST2_BIN")"
if [ "$OUT2" != "120" ]; then
    echo "  [FAIL] Built-in -c and --ld returned unexpected output: '$OUT2'"
    exit 1
fi
PASS_COUNT=$((PASS_COUNT + 1))
printf "  \033[32m[PASS]\033[0m Built-in object compiler & static linker produced working executable (output: %s)\n" "$OUT2"

# ------------------------------------------------------------------------------
# 5. Pure Build of ulisp_stdlib.o & Split-Link Integration Under Isolation
# ------------------------------------------------------------------------------
echo "--- Step 4: Pure Build of build/ulisp_stdlib.o & Split-Link Runtime Integration ---"
TOTAL_COUNT=$((TOTAL_COUNT + 1))
rm -f "$ULISP_DIR/build/ulisp_stdlib.s" "$ULISP_DIR/build/ulisp_stdlib.o"
BOOTSTRAP_PURE=1 USE_BUILTIN_TOOLS=1 make -C "$ULISP_DIR" build/ulisp_stdlib.o
TEST3_SCM="$BUILD_DIR/test_pure_split.scm"
TEST3_OBJ="$BUILD_DIR/test_pure_split.o"
TEST3_BIN="$BUILD_DIR/test_pure_split_bin"
cat <<'EOF' > "$TEST3_SCM"
(include "ulisp/lib/stdlib_macros.scm")
(display "PureBootstrap:")
(display (+ 40 2))
(newline)
EOF
"$COMPILER" -I "$ULISP_DIR/.." -c "$TEST3_SCM" -o "$TEST3_OBJ" --allow-extern
"$COMPILER" --ld "$ULISP_DIR/build/ulisp_stdlib.o" "$TEST3_OBJ" -o "$TEST3_BIN"
OUT3="$("$TEST3_BIN")"
if [ "$OUT3" != "PureBootstrap:42" ]; then
    echo "  [FAIL] Split-link built-in static linker returned unexpected output: '$OUT3'"
    exit 1
fi
PASS_COUNT=$((PASS_COUNT + 1))
printf "  \033[32m[PASS]\033[0m Pure ulisp_stdlib.o + split-link executable passed (output: %s)\n" "$OUT3"

# ------------------------------------------------------------------------------
# 6. Runtime Assembly Self-Assemble Verification (--as on context.s, thread.s, futex.s)
# ------------------------------------------------------------------------------
echo "--- Step 5: Runtime Assembly (--as) Under 9-Tool Isolation ---"
for rt_asm in context thread futex; do
    TOTAL_COUNT=$((TOTAL_COUNT + 1))
    RT_SRC="$ULISP_DIR/runtime/concurrency/${rt_asm}.s"
    RT_OBJ="$BUILD_DIR/${rt_asm}_pure.o"
    rm -f "$RT_OBJ"
    "$COMPILER" --as --64 "$RT_SRC" -o "$RT_OBJ"
    if [ ! -s "$RT_OBJ" ]; then
        echo "  [FAIL] Pass 144a produced empty object for ${rt_asm}.s"
        exit 1
    fi
    PASS_COUNT=$((PASS_COUNT + 1))
    printf "  \033[32m[PASS]\033[0m Assembled runtime/concurrency/%s.s cleanly via Pass 144a (%s bytes)\n" \
        "$rt_asm" "$(wc -c < "$RT_OBJ")"
done

# ------------------------------------------------------------------------------
# 7. Full 5-Module Parallel 3-Stage Pure Bootstrap Under Toolchain Isolation
# ------------------------------------------------------------------------------
echo "--- Step 6: Full 5-Module Parallel Pure 3-Stage Bootstrap (./bootstrap.sh --pure) ---"
TOTAL_COUNT=$((TOTAL_COUNT + 1))
rm -f "$ULISP_DIR/build"/stage{1,2,3}_* "$ULISP_DIR/build"/stage{1,2,3}-modular "$ULISP_DIR/build/ulisp_stdlib.s" "$ULISP_DIR/build/ulisp_stdlib.o"
cd "$ULISP_DIR"
./bootstrap.sh --pure

# Verify bit-for-bit identical fixed point across ALL outputs (.s, .o, ulisp_stdlib, ELF)
for art in ulisp_stdlib.s ulisp_stdlib.o \
           compiler_base_core.s compiler_base_core.o \
           compiler_base_proof.s compiler_base_proof.o \
           compiler_base_runtime.s compiler_base_runtime.o \
           frontend_desugar_passes.s frontend_desugar_passes.o \
           frontend_opt_passes.s frontend_opt_passes.o \
           lir_passes.s lir_passes.o \
           lir_ssa_passes.s lir_ssa_passes.o \
           lir_peep_passes.s lir_peep_passes.o \
           lir_c99_opt_passes.s lir_c99_opt_passes.o \
           backend_x86_codegen.s backend_x86_codegen.o \
           backend_x86_peephole.s backend_x86_peephole.o \
           backend_x86_elf.s backend_x86_elf.o \
           backend_multi_tools.s backend_multi_tools.o \
           compiler_driver.s compiler_driver.o; do
    if ! cmp -s "$ULISP_DIR/build/stage2_${art}" "$ULISP_DIR/build/stage3_${art}"; then
        echo "  [FAIL] Stage 2 and Stage 3 ${art} are not bit-for-bit identical!"
        exit 1
    fi
done
if ! cmp -s "$ULISP_DIR/build/stage2-modular" "$ULISP_DIR/build/stage3-modular"; then
    echo "  [FAIL] Stage 2 and Stage 3 modular ELF binaries are not bit-for-bit identical!"
    exit 1
fi
PASS_COUNT=$((PASS_COUNT + 1))
printf "  \033[32m[PASS]\033[0m Full 5-module parallel pure 3-stage bootstrap reached ELF bit-for-bit fixed point\n"

# Restore original PATH
export PATH="$ORIGINAL_PATH"

echo "========================================================================"
printf " All %d / %d Pure Self-Contained Bootstrap Tests PASSED!\n" "$PASS_COUNT" "$TOTAL_COUNT"
echo "========================================================================"
