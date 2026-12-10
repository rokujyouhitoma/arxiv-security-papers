#!/bin/bash
set -euo pipefail

echo "=== ULisp Self-Hosting Bootstrap Verification ==="

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ULISP_DIR="$ROOT_DIR/ulisp"
BUILD_DIR="$ULISP_DIR/build"

# Configuration Flags (Issue #776, Issue #777, Issue #778, Issue #779 & Issue #617)
BOOTSTRAP_QUICK="${BOOTSTRAP_QUICK:-0}"
BOOTSTRAP_RUN_TESTS="${BOOTSTRAP_RUN_TESTS:-0}"
BOOTSTRAP_FAST="${BOOTSTRAP_FAST:-0}"
FULL_BOOTSTRAP="${FULL_BOOTSTRAP:-0}"
BOOTSTRAP_FROM_ILISP="${BOOTSTRAP_FROM_ILISP:-0}"
BOOTSTRAP_WITH_GOSH="${BOOTSTRAP_WITH_GOSH:-0}"
BOOTSTRAP_WITH_ULISP_VM="${BOOTSTRAP_WITH_ULISP_VM:-0}"
BOOTSTRAP_WITH_ULISP_JIT="${BOOTSTRAP_WITH_ULISP_JIT:-0}"
BOOTSTRAP_WITH_ULISP_NO_JIT="${BOOTSTRAP_WITH_ULISP_NO_JIT:-0}"
BOOTSTRAP_WITH_ULISP_CNG="${BOOTSTRAP_WITH_ULISP_CNG:-0}"
BOOTSTRAP_SPLIT_LINK="${BOOTSTRAP_SPLIT_LINK:-1}"
BOOTSTRAP_MODULAR="${BOOTSTRAP_MODULAR:-auto}"
BOOTSTRAP_EMIT_ELF="${BOOTSTRAP_EMIT_ELF:-0}"
BOOTSTRAP_PURE="${BOOTSTRAP_PURE:-0}"
BOOTSTRAP_PURE_ELF="${BOOTSTRAP_PURE_ELF:-0}"
BOOTSTRAP_HOST_TOOLS="${BOOTSTRAP_HOST_TOOLS:-0}"
BOOTSTRAP_SKIP_STAGE0="${BOOTSTRAP_SKIP_STAGE0:-0}"
BOOTSTRAP_SKIP_DAST="${BOOTSTRAP_SKIP_DAST:-0}"
if [ "${BOOTSTRAP_HOST_TOOLS}" = "1" ]; then
    USE_BUILTIN_TOOLS=0
else
    USE_BUILTIN_TOOLS="${USE_BUILTIN_TOOLS:-1}"
fi

while [ $# -gt 0 ]; do
    case "$1" in
        --quick|-q|--stage1-only)
            BOOTSTRAP_QUICK=1
            shift
            ;;
        --full)
            FULL_BOOTSTRAP=1
            BOOTSTRAP_QUICK=0
            shift
            ;;
        --modular)
            BOOTSTRAP_MODULAR=1
            BOOTSTRAP_SPLIT_LINK=1
            shift
            ;;
        --split-link)
            BOOTSTRAP_SPLIT_LINK=1
            BOOTSTRAP_MODULAR=0
            shift
            ;;
        --monolithic)
            BOOTSTRAP_SPLIT_LINK=0
            BOOTSTRAP_MODULAR=0
            shift
            ;;
        --emit-elf)
            BOOTSTRAP_EMIT_ELF=1
            shift
            ;;
        --test)
            BOOTSTRAP_RUN_TESTS=1
            shift
            ;;
        --no-test)
            BOOTSTRAP_RUN_TESTS=0
            shift
            ;;
        --fast)
            BOOTSTRAP_FAST=1
            shift
            ;;
        --with-gosh)
            BOOTSTRAP_WITH_GOSH=1
            shift
            ;;
        --from-ilisp)
            BOOTSTRAP_FROM_ILISP=1
            shift
            ;;
        --with-ulisp-vm)
            BOOTSTRAP_WITH_ULISP_VM=1
            shift
            ;;
        --with-ulisp-jit)
            BOOTSTRAP_WITH_ULISP_JIT=1
            shift
            ;;
        --with-ulisp-no-jit)
            BOOTSTRAP_WITH_ULISP_NO_JIT=1
            shift
            ;;
        --with-ulisp-cng)
            BOOTSTRAP_WITH_ULISP_CNG=1
            shift
            ;;
        --pure|--pure-self-host)
            BOOTSTRAP_PURE=1
            BOOTSTRAP_HOST_TOOLS=0
            USE_BUILTIN_TOOLS=1
            shift
            ;;
        --pure-elf)
            BOOTSTRAP_PURE=1
            BOOTSTRAP_HOST_TOOLS=0
            BOOTSTRAP_PURE_ELF=1
            BOOTSTRAP_EMIT_ELF=1
            shift
            ;;
        --pure-tools)
            BOOTSTRAP_PURE=1
            BOOTSTRAP_HOST_TOOLS=0
            USE_BUILTIN_TOOLS=1
            shift
            ;;
        --host-tools)
            BOOTSTRAP_HOST_TOOLS=1
            USE_BUILTIN_TOOLS=0
            shift
            ;;
        --skip-stage0)
            BOOTSTRAP_SKIP_STAGE0=1
            shift
            ;;
        --skip-dast)
            BOOTSTRAP_SKIP_DAST=1
            shift
            ;;
        --help|-h)
            echo "Usage: $0 [OPTIONS]"
            echo "Options:"
            echo "  --quick, -q, --stage1-only  Stop after Stage 1 smoke test (fast dev cycle)"
            echo "  --full                      Run full 3-stage bootstrap fixed-point verification"
            echo "  --pure, --pure-self-host    Run self-contained 5-module parallel bootstrap (no host tools)"
            echo "  --pure-elf                  Run Direct-to-ELF bootstrap mode (--target-elf) without intermediate .s files"
            echo "  --pure-tools                Run builtin toolchain bootstrap using ULisp --as and --ld"
            echo "  --host-tools                Use host GNU as/ld/objcopy/strip instead of ULisp Pass 144a/144"
            echo "  --skip-stage0               Skip Stage 0 Self-SAST & Proof contract gate"
            echo "  --modular                   Run 5-module parallel incremental bootstrap (make -j) (default)"
            echo "  --split-link                Bootstrap compiler_entry.scm linked with ulisp_stdlib.o (serial fallback)"
            echo "  --monolithic                Bootstrap monolithic ulisp_core.scm (stdlib + runtime + compiler)"
            echo "  --emit-elf                  Use Direct-to-ELF backend (--target-elf) for smoke test verification"
            echo "  --test                      Run post-bootstrap test suite (test_incremental)"
            echo "  --no-test                   Skip post-bootstrap test suite (default)"
            echo "  --fast                      Reuse existing scheme-stage1 if newer than sources"
            echo "  --with-gosh                 Force using Gauche for Stage 1 compilation"
            echo "  --from-ilisp                Force using Python ILisp for Stage 1 compilation"
            echo "  --with-ulisp-vm             Force using ULisp Bytecode VM (bin/ulisp-vm) + R7RS loader for Stage 1"
            echo "  --with-ulisp-jit            Force using ULisp JIT (bin/ulisp-jit) + R7RS loader for Stage 1"
            echo "  --with-ulisp-no-jit         Force using ULisp JIT with --no-jit + R7RS loader for Stage 1"
            echo "  --with-ulisp-cng            Force using ULisp CNG (bin/ulisp-cng) + R7RS loader for Stage 1"
            echo "  --help, -h                  Show this help message"
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            echo "Use --help for usage information." >&2
            exit 1
            ;;
    esac
done

# Validate mutual exclusion among explicit Stage 1 host interpreters (Issue #1072)
_stage1_host_flags=""
[ "${BOOTSTRAP_FROM_ILISP:-0}" = "1" ] && _stage1_host_flags="${_stage1_host_flags} --from-ilisp"
[ "${BOOTSTRAP_WITH_GOSH:-0}" = "1" ] && _stage1_host_flags="${_stage1_host_flags} --with-gosh"
[ "${BOOTSTRAP_WITH_ULISP_VM:-0}" = "1" ] && _stage1_host_flags="${_stage1_host_flags} --with-ulisp-vm"
[ "${BOOTSTRAP_WITH_ULISP_JIT:-0}" = "1" ] && _stage1_host_flags="${_stage1_host_flags} --with-ulisp-jit"
[ "${BOOTSTRAP_WITH_ULISP_NO_JIT:-0}" = "1" ] && _stage1_host_flags="${_stage1_host_flags} --with-ulisp-no-jit"
[ "${BOOTSTRAP_WITH_ULISP_CNG:-0}" = "1" ] && _stage1_host_flags="${_stage1_host_flags} --with-ulisp-cng"
set -- $_stage1_host_flags
if [ $# -gt 1 ]; then
    echo "[ERROR] Mutually exclusive Stage 1 host interpreter options specified:$_stage1_host_flags" >&2
    echo "Choose at most one of: --with-ulisp-vm, --with-ulisp-jit, --with-ulisp-no-jit, --with-ulisp-cng, --with-gosh, --from-ilisp" >&2
    exit 1
fi

# Auto-resolve bootstrap mode (Issue #869 & Issue #995 unified pure parallel)
if [ "$BOOTSTRAP_MODULAR" = "auto" ]; then
    if [ "${BOOTSTRAP_PURE_ELF:-0}" = "1" ] || \
       [ "${BOOTSTRAP_SPLIT_LINK:-1}" = "0" ] || \
       [ "${BOOTSTRAP_FROM_ILISP:-0}" = "1" ] || \
       [ "${BOOTSTRAP_WITH_GOSH:-0}" = "1" ]; then
        # Direct-to-ELF or monolithic or external-interpreter mode requires serial compilation
        BOOTSTRAP_MODULAR=0
    else
        # Unified parallel modular bootstrap (used for standard, --pure, and --with-ulisp-* modes)
        BOOTSTRAP_MODULAR=1
    fi
fi

mkdir -p "$BUILD_DIR"

# Apply compiler profile for self-hosting compiler execution (Issue #567)
export ULISP_GC_PROFILE=compiler

if [ "${BOOTSTRAP_MODULAR:-0}" = "1" ]; then
    echo "[0/4] Preparing modular 5-way parallel bootstrap..."
elif [ "${BOOTSTRAP_SPLIT_LINK:-1}" = "1" ]; then
    echo "[0/4] Preparing split-linked bootstrap (compiler_entry.scm + build/ulisp_stdlib.o)..."
    make -C "$ULISP_DIR" compiler build/ulisp_stdlib.o
    echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > "$BUILD_DIR/compiler_input.scm"
    cat "$ULISP_DIR/compiler_entry.scm" >> "$BUILD_DIR/compiler_input.scm"
    BOOTSTRAP_INPUT="$BUILD_DIR/compiler_input.scm"
    BOOTSTRAP_TARGET_NAME="compiler_entry.scm"
    STAGE1_ASM="$BUILD_DIR/stage1_compiler.s"
    STAGE2_ASM="$BUILD_DIR/stage2_compiler.s"
    STAGE3_ASM="$BUILD_DIR/stage3_compiler.s"
    STAGE4_ASM="$BUILD_DIR/stage4_compiler.s"
else
    echo "[0/4] Preparing unified monolithic compiler (entry_core.scm)..."
    make -C "$ULISP_DIR" compiler
    if [ ! -f "$BUILD_DIR/ulisp_core.scm" ] || ! cmp -s "$ULISP_DIR/entry_core.scm" "$BUILD_DIR/ulisp_core.scm"; then
        cp "$ULISP_DIR/entry_core.scm" "$BUILD_DIR/ulisp_core.scm"
    fi
    BOOTSTRAP_INPUT="$BUILD_DIR/ulisp_core.scm"
    BOOTSTRAP_TARGET_NAME="ulisp_core.scm"
    STAGE1_ASM="$BUILD_DIR/stage1.s"
    STAGE2_ASM="$BUILD_DIR/stage2.s"
    STAGE3_ASM="$BUILD_DIR/stage3.s"
    STAGE4_ASM="$BUILD_DIR/stage4.s"
fi

PYTHON_BIN="python3"
if [ "${BOOTSTRAP_PURE:-0}" = "1" ]; then
    PYTHON_BIN=""
elif [ -x "$ROOT_DIR/.venv/bin/python" ]; then
    PYTHON_BIN="$ROOT_DIR/.venv/bin/python"
fi
BOOT_BIN="$ULISP_DIR/bin/ulisp-boot"
GOSH_BIN=""
if [ "${BOOTSTRAP_PURE:-0}" != "1" ]; then
    GOSH_BIN="$(command -v gosh 2>/dev/null || true)"
fi

# Diagnostic mode configuration (Issue #605)
BOOTSTRAP_DIAGNOSE="${BOOTSTRAP_DIAGNOSE:-1}"
_DIAGNOSING=0

diagnose_stage_failure() {
    local stage_name="$1"
    local asm_file="$2"
    local rc="$3"
    local reason="${4:-"Execution failure"}"
    local input_file="${5:-"$BUILD_DIR/ulisp_core.scm"}"

    # Prevent recursive invocation if fallback diagnosis itself fails
    if [ "${_DIAGNOSING:-0}" = "1" ]; then
        return
    fi
    _DIAGNOSING=1

    if [ "${BOOTSTRAP_DIAGNOSE:-1}" = "0" ] || [ "${BOOTSTRAP_DIAGNOSE:-1}" = "false" ] || [ "${BOOTSTRAP_DIAGNOSE:-1}" = "no" ]; then
        return
    fi

    local file_size=0
    if [ -f "$asm_file" ]; then
        file_size=$(wc -c < "$asm_file" 2>/dev/null || stat -c%s "$asm_file" 2>/dev/null || echo 0)
    fi

    # Classify error
    local err_category="Unknown Failure"
    if [ "$rc" -eq 139 ]; then
        err_category="Segmentation fault (SIGSEGV)"
    elif [ "$rc" -eq 134 ]; then
        err_category="Abort / Assertion Failure (SIGABRT)"
    elif [ "$rc" -ne 0 ]; then
        err_category="Non-zero exit code ($rc)"
    elif [ ! -s "$asm_file" ]; then
        err_category="Empty assembly output (0 bytes)"
    elif [ -s "$asm_file" ] && grep -q "^\*\*\* ERROR:" "$asm_file" 2>/dev/null; then
        err_category="Scheme runtime exception"
    fi

    echo >&2
    echo -e "\033[1;35m======================================================================\033[0m" >&2
    echo -e "\033[1;35m[DIAGNOSTIC ADVISORY] Bootstrap Stage Failure Detected!\033[0m" >&2
    echo -e "  \033[1mStage:\033[0m       $stage_name" >&2
    echo -e "  \033[1mExit Code:\033[0m   $rc" >&2
    echo -e "  \033[1mCategory:\033[0m    $err_category" >&2
    echo -e "  \033[1mReason:\033[0m      $reason" >&2
    echo -e "  \033[1mOutput File:\033[0m $asm_file (${file_size} bytes)" >&2
    echo -e "\033[1;35m======================================================================\033[0m" >&2

    # If the output file contained an error message, highlight it
    if [ -s "$asm_file" ] && grep -q "^\*\*\* ERROR:" "$asm_file" 2>/dev/null; then
        echo -e "\033[1;33m>>> Extracted Runtime Error Messages from Output:\033[0m" >&2
        grep -n "^\*\*\* ERROR:" "$asm_file" | head -n 10 >&2 || true
        echo -e "\033[1;35m----------------------------------------------------------------------\033[0m" >&2
    fi

    # Secondary diagnostic trace execution
    local diag_input="$BUILD_DIR/diag_input.scm"
    local diag_output="$BUILD_DIR/diag_trace.log"
    rm -f "$diag_output"

    # Prepend (!debug #t) to activate Issue #604 call stack tracking
    echo '(!debug #t)' > "$diag_input"
    if [ -f "$input_file" ]; then
        cat "$input_file" >> "$diag_input"
    fi

    if [ -n "$GOSH_BIN" ]; then
        echo -e "\033[1;36m>>> Executing Secondary Diagnostic Fallback Trace via Gauche ($GOSH_BIN)...\033[0m" >&2
        echo -e "\033[1;36m----------------------------------------------------------------------\033[0m" >&2
        local diag_rc=0
        if command -v timeout >/dev/null 2>&1; then
            timeout 30s "$GOSH_BIN" "$ULISP_DIR/compiler.scm" < "$diag_input" > "$diag_output" 2>&1 || diag_rc=$?
        else
            "$GOSH_BIN" "$ULISP_DIR/compiler.scm" < "$diag_input" > "$diag_output" 2>&1 || diag_rc=$?
        fi

        if [ -s "$diag_output" ]; then
            if grep -E -q "(\*\*\* ERROR|Stack Trace:|Compiler Pass:|\[[0-9]+\] \(pass-)" "$diag_output"; then
                grep -E -C 3 "(\*\*\* ERROR|Stack Trace:|Compiler Pass:|\[[0-9]+\] \(pass-)" "$diag_output" | head -n 50 >&2
            else
                tail -n 30 "$diag_output" >&2
            fi
        else
            echo "  (Fallback trace completed with no output, exit code: $diag_rc)" >&2
        fi
        echo -e "\033[1;36m----------------------------------------------------------------------\033[0m" >&2
        echo -e "\033[1m>>> Direct Reproduction Command (Gauche):\033[0m" >&2
        echo -e "    gosh $ULISP_DIR/compiler.scm < $input_file" >&2
    elif [ -x "$PYTHON_BIN" ]; then
        echo -e "\033[1;36m>>> Executing Secondary Diagnostic Fallback Trace via ILisp ($PYTHON_BIN)...\033[0m" >&2
        echo -e "\033[1;36m----------------------------------------------------------------------\033[0m" >&2
        local diag_rc=0
        if command -v timeout >/dev/null 2>&1; then
            timeout 30s env PYTHONPATH="$ROOT_DIR" "$PYTHON_BIN" -m ilisp "$ULISP_DIR/compiler.scm" < "$diag_input" > "$diag_output" 2>&1 || diag_rc=$?
        else
            env PYTHONPATH="$ROOT_DIR" "$PYTHON_BIN" -m ilisp "$ULISP_DIR/compiler.scm" < "$diag_input" > "$diag_output" 2>&1 || diag_rc=$?
        fi

        if [ -s "$diag_output" ]; then
            if grep -E -q "(Traceback|\*\*\* ERROR|Exception|Compiler Pass:|\[[0-9]+\] \(pass-)" "$diag_output"; then
                grep -E -C 3 "(Traceback|\*\*\* ERROR|Exception|Compiler Pass:|\[[0-9]+\] \(pass-)" "$diag_output" | head -n 50 >&2
            else
                tail -n 30 "$diag_output" >&2
            fi
        else
            echo "  (Fallback trace completed with no output, exit code: $diag_rc)" >&2
        fi
        echo -e "\033[1;36m----------------------------------------------------------------------\033[0m" >&2
        echo -e "\033[1m>>> Direct Reproduction Command (ILisp):\033[0m" >&2
        echo -e "    PYTHONPATH=$ROOT_DIR $PYTHON_BIN -m ilisp $ULISP_DIR/compiler.scm < $input_file" >&2
    fi

    rm -f "$diag_input" "$diag_output"
    echo -e "\033[1;35m======================================================================\033[0m" >&2
    echo >&2
}

check_asm_output() {
    local stage_name="$1"
    local asm_file="$2"
    local in_file="${3:-"$BOOTSTRAP_INPUT"}"
    if [ ! -s "$asm_file" ]; then
        echo -e "\033[1;31m[ERROR] $stage_name produced an empty assembly file: $asm_file\033[0m" >&2
        diagnose_stage_failure "$stage_name" "$asm_file" 0 "Empty assembly output produced" "$in_file"
        rm -f "$asm_file"
        exit 1
    fi
    if grep -q "^\*\*\* ERROR:" "$asm_file"; then
        echo -e "\033[1;31m[ERROR] $stage_name failed with Scheme runtime exception:\033[0m" >&2
        cat "$asm_file" >&2
        diagnose_stage_failure "$stage_name" "$asm_file" 0 "Scheme runtime exception detected in output" "$in_file"
        rm -f "$asm_file"
        exit 1
    fi
}

ensure_ulisp_interp_bin() {
    local bin_path="$1"
    local make_target="$2"
    if [ ! -x "$bin_path" ]; then
        echo "[1/3] Stage 1: Building missing ULisp interpreter ($make_target)..."
        make -C "$ULISP_DIR" "$make_target"
    fi
}

prepare_ulisp_expanded_compiler() {
    local interp_bin="$1"
    local expanded="$BUILD_DIR/compiler_r7rs_expanded.scm"
    if [ ! -s "$expanded" ] || [ "$ULISP_DIR/compiler.scm" -nt "$expanded" ] || [ "$ULISP_DIR/tools/r7rs_define_macro_loader.scm" -nt "$expanded" ]; then
        echo "[1/3] Stage 1: Expanding compiler.scm macros to R7RS via r7rs_define_macro_loader.scm..."
        env ULISP_GC_PROFILE=compiler ULISP_COMPILER_ARENA_MB="${ULISP_COMPILER_ARENA_MB:-128}" ULISP_VM_MAX_STACK=524288 ULISP_VM_FUEL=unlimited \
            ULISP_LOADER_COMPAT=1 ULISP_LOADER_DUMP=1 ULISP_LOADER_SILENT=1 \
            ULISP_LOADER_TARGET="$ULISP_DIR/compiler.scm" \
            "$interp_bin" --max-stack 524288 --fuel unlimited \
            "$ULISP_DIR/tools/r7rs_define_macro_loader.scm" > "${expanded}.tmp"
        mv -f "${expanded}.tmp" "$expanded"
    fi
}

run_stage() {
    local stage_name="$1"
    local asm_file="$2"
    local err_file="${asm_file}.err"
    shift 2
    local rc=0
    "$@" < "$BOOTSTRAP_INPUT" > "$asm_file" 2> "$err_file" || rc=$?
    if [ "$rc" -ne 0 ]; then
        echo -e "\033[1;31m[ERROR] $stage_name execution failed with exit code $rc:\033[0m" >&2
        if [ -s "$err_file" ]; then
            cat "$err_file" >&2
            cat "$err_file" >> "$asm_file"
        fi
        if [ -s "$asm_file" ]; then
            cat "$asm_file" >&2
        fi
        diagnose_stage_failure "$stage_name" "$asm_file" "$rc" "Execution returned non-zero exit code ($rc)" "$BOOTSTRAP_INPUT"
        rm -f "$asm_file" "$err_file"
        exit 1
    fi
    if [ -s "$err_file" ] && grep -q "^\*\*\* ERROR:" "$err_file"; then
        cat "$err_file" >> "$asm_file"
    fi
    rm -f "$err_file"
    check_asm_output "$stage_name" "$asm_file" "$BOOTSTRAP_INPUT"
}

compile_asm() {
    local stage_name="$1"
    local asm_file="$2"
    local bin_file="$3"
    local in_file="${4:-"$BOOTSTRAP_INPUT"}"
    local compiler_bin="${5:-"$BOOT_BIN"}"
    local obj_file="${asm_file%.s}.o"
    local tool_err="$BUILD_DIR/as_ld_err.log"
    local rc=0

    # 1. Assembler step
    if [ "${BOOTSTRAP_HOST_TOOLS:-0}" != "1" ] && { [ "${USE_BUILTIN_TOOLS:-0}" = "1" ] || [ "${BOOTSTRAP_PURE:-0}" = "1" ]; } && [ -n "$compiler_bin" ] && [ -x "$compiler_bin" ]; then
        "$compiler_bin" --as --64 "$asm_file" -o "$obj_file" > "$tool_err" 2>&1 || rc=$?
    elif [ "${BOOTSTRAP_HOST_TOOLS:-0}" != "1" ] && { [ "${USE_BUILTIN_TOOLS:-0}" = "1" ] || [ "${BOOTSTRAP_PURE:-0}" = "1" ]; } && [ -x "$BOOT_BIN" ]; then
        "$BOOT_BIN" --as --64 "$asm_file" -o "$obj_file" > "$tool_err" 2>&1 || rc=$?
    elif command -v as >/dev/null 2>&1; then
        as --64 "$asm_file" -o "$obj_file" > "$tool_err" 2>&1 || rc=$?
    elif [ -n "$compiler_bin" ] && [ -x "$compiler_bin" ]; then
        "$compiler_bin" --as --64 "$asm_file" -o "$obj_file" > "$tool_err" 2>&1 || rc=$?
    elif [ -x "$BOOT_BIN" ]; then
        "$BOOT_BIN" --as --64 "$asm_file" -o "$obj_file" > "$tool_err" 2>&1 || rc=$?
    else
        echo -e "\033[1;31m[ERROR] $stage_name: no assembler available (as command not found and no compiler --as)\033[0m" >&2
        exit 1
    fi
    if [ "$rc" -ne 0 ]; then
        echo -e "\033[1;31m[ERROR] $stage_name: as (assembler) failed with exit code $rc:\033[0m" >&2
        cat "$tool_err" >&2
        diagnose_stage_failure "$stage_name (as)" "$asm_file" "$rc" "Assembler failed to compile generated .s file" "$in_file"
        rm -f "$obj_file" "$tool_err"
        exit 1
    fi

    # 2. Linker step
    rc=0
    if [ "${USE_BUILTIN_TOOLS:-0}" = "1" ] || [ "${BOOTSTRAP_PURE:-0}" = "1" ] || ! command -v ld >/dev/null 2>&1; then
        local linker="$compiler_bin"
        if [ ! -x "$linker" ]; then
            linker="$BOOT_BIN"
        fi
        if [ "${BOOTSTRAP_SPLIT_LINK:-1}" = "1" ]; then
            "$linker" --ld "$BUILD_DIR/ulisp_stdlib.o" "$obj_file" -o "$bin_file" > "$tool_err" 2>&1 || rc=$?
        else
            "$linker" --ld "$obj_file" -o "$bin_file" > "$tool_err" 2>&1 || rc=$?
        fi
    else
        if [ "${BOOTSTRAP_SPLIT_LINK:-1}" = "1" ]; then
            ld -m elf_x86_64 -static --gc-sections "$BUILD_DIR/ulisp_stdlib.o" "$obj_file" -o "$bin_file" > "$tool_err" 2>&1 || rc=$?
        else
            ld -m elf_x86_64 -static --gc-sections "$obj_file" -o "$bin_file" > "$tool_err" 2>&1 || rc=$?
        fi
    fi
    if [ "$rc" -ne 0 ]; then
        echo -e "\033[1;31m[ERROR] $stage_name: ld (linker) failed with exit code $rc:\033[0m" >&2
        cat "$tool_err" >&2
        diagnose_stage_failure "$stage_name (ld)" "$asm_file" "$rc" "Linker failed to link generated .o file" "$in_file"
        rm -f "$tool_err"
        exit 1
    fi
    rm -f "$tool_err"
}

run_stage_try() {
    local stage_name="$1"
    local asm_file="$2"
    local err_file="${asm_file}.err"
    shift 2
    local rc=0
    local stage_timeout="${BOOTSTRAP_STAGE_TIMEOUT:-600s}"
    timeout "$stage_timeout" "$@" < "$BOOTSTRAP_INPUT" > "$asm_file" 2> "$err_file" || rc=$?
    if [ "$rc" -eq 124 ]; then
        echo -e "\033[1;33m[WARN] $stage_name timed out after $stage_timeout.\033[0m" >&2
        rm -f "$asm_file" "$err_file"
        return 1
    elif [ "$rc" -ne 0 ] || grep -q "^\*\*\* ERROR:" "$asm_file" || grep -q "^\*\*\* ERROR:" "$err_file" || [ ! -s "$asm_file" ]; then
        rm -f "$asm_file" "$err_file"
        return 1
    fi
    rm -f "$err_file"
    return 0
}

check_label_only_diff() {
    local file1="$1"
    local file2="$2"
    if cmp -s "$file1" "$file2"; then
        return 0
    fi
    if [ -n "${PYTHON_BIN:-}" ] && command -v "$PYTHON_BIN" >/dev/null 2>&1 && "$PYTHON_BIN" -c 'import sys; sys.exit(0)' 2>/dev/null; then
        "$PYTHON_BIN" -c '
import re, sys
def norm(t):
    t = re.sub(r"\.L_([a-zA-Z0-9_]+)_[0-9]+", r".L_\1_#", t)
    t = re.sub(r"__safepoint_[0-9]+", r"__safepoint_#", t)
    return t
with open(sys.argv[1]) as f1, open(sys.argv[2]) as f2:
    if norm(f1.read()) == norm(f2.read()):
        sys.exit(0)
    sys.exit(1)
' "$file1" "$file2" 2>/dev/null
    else
        # POSIX sed/diff fallback without Python dependency
        diff -u <(sed -E 's/\.L_([a-zA-Z0-9_]+)_[0-9]+/\.L_\1_#/g; s/__safepoint_[0-9]+/__safepoint_#/g' "$file1") \
                <(sed -E 's/\.L_([a-zA-Z0-9_]+)_[0-9]+/\.L_\1_#/g; s/__safepoint_[0-9]+/__safepoint_#/g' "$file2") >/dev/null 2>&1
    fi
}

strip_with_debug() {
    local target_bin="$1"
    if [ "${BOOTSTRAP_PURE:-0}" != "1" ] && [ "${USE_BUILTIN_TOOLS:-0}" != "1" ] && command -v objcopy >/dev/null 2>&1 && command -v strip >/dev/null 2>&1; then
        rm -f "${target_bin}.debug"
        if objcopy --only-keep-debug "$target_bin" "${target_bin}.debug" 2>/dev/null; then
            strip --strip-all "$target_bin" 2>/dev/null || true
            (cd "$(dirname "$target_bin")" && objcopy --add-gnu-debuglink="$(basename "$target_bin").debug" "$(basename "$target_bin")" 2>/dev/null) || true
        fi
    fi
}

verify_and_promote() {
    local final_compiler="$1"
    local final_stage_name="$2"
    local should_promote="${3:-1}"

    echo "=== Running Smoke Test on $final_stage_name Binary ==="
    rm -f "$BUILD_DIR/smoke_test.s" "$BUILD_DIR/smoke_test"
    if [ "${BOOTSTRAP_EMIT_ELF:-0}" = "1" ] || [ "${BOOTSTRAP_PURE:-0}" = "1" ] || [ "${USE_BUILTIN_TOOLS:-0}" = "1" ] || ! command -v as >/dev/null 2>&1; then
        echo "42" > "$BUILD_DIR/smoke_in.scm"
        "$final_compiler" --target-elf -o "$BUILD_DIR/smoke_test" "$BUILD_DIR/smoke_in.scm" 2>/dev/null || true
        if [ ! -s "$BUILD_DIR/smoke_test" ]; then
            "$final_compiler" --target-elf < "$BUILD_DIR/smoke_in.scm" > "$BUILD_DIR/smoke_test" 2>/dev/null
        fi
        rm -f "$BUILD_DIR/smoke_in.scm"
        chmod +x "$BUILD_DIR/smoke_test"
    else
        echo "42" | "$final_compiler" > "$BUILD_DIR/smoke_test.s" 2>/dev/null
        if [ ! -s "$BUILD_DIR/smoke_test.s" ]; then
            echo "42" > "$BUILD_DIR/smoke_in.scm"
            "$final_compiler" "$BUILD_DIR/smoke_in.scm" > "$BUILD_DIR/smoke_test.s" 2>/dev/null
            rm -f "$BUILD_DIR/smoke_in.scm"
        fi
        as --64 "$BUILD_DIR/smoke_test.s" -o "$BUILD_DIR/smoke_test.o"
        ld -m elf_x86_64 -static --gc-sections "$BUILD_DIR/smoke_test.o" -o "$BUILD_DIR/smoke_test"
    fi
    local smoke_out
    smoke_out="$(ULISP_PRINT_RESULT=1 "$BUILD_DIR/smoke_test" 2>/dev/null || true)"
    if [ "$smoke_out" = "42" ]; then
        echo -e "\033[1;32mPASS: $final_stage_name binary produced functional executable (output: 42).\033[0m"
    else
        echo -e "\033[1;31mFAIL: $final_stage_name smoke test returned unexpected output: '$smoke_out'\033[0m" >&2
        exit 1
    fi

    if [ "${BOOTSTRAP_MODULAR:-0}" = "1" ]; then
        mkdir -p "$ULISP_DIR/bin"
        cp -f "$final_compiler" "$BUILD_DIR/ulisp-modular"
        cp -f "$final_compiler" "$ULISP_DIR/bin/ulisp-modular"
        strip_with_debug "$ULISP_DIR/bin/ulisp-modular"
        chmod +x "$BUILD_DIR/ulisp-modular" "$ULISP_DIR/bin/ulisp-modular"
    elif [ "${BOOTSTRAP_SPLIT_LINK:-1}" = "1" ]; then
        cp -f "$final_compiler" "$BUILD_DIR/ulisp-fast"
        chmod +x "$BUILD_DIR/ulisp-fast"
    fi

    if [ "$should_promote" = "1" ]; then
        mkdir -p "$ULISP_DIR/bin"
        cp -f "$final_compiler" "$BOOT_BIN"
        strip_with_debug "$BOOT_BIN"
        chmod +x "$BOOT_BIN"
        echo "Updated local bootstrap seed cache ($BOOT_BIN) with verified $final_stage_name compiler."
    else
        echo "Quick mode: Built $final_stage_name successfully ($final_compiler). Preserving stable bootstrap seed ($BOOT_BIN)."
    fi

    if [ "${BOOTSTRAP_RUN_TESTS:-0}" = "1" ]; then
        echo "=== Running Modular Separate Compilation & Incremental Verification (Issue #608) ==="
        make -C "$ULISP_DIR" test_incremental
    else
        echo "Skipping post-bootstrap incremental test (enable with --test or BOOTSTRAP_RUN_TESTS=1)."
    fi
    exit 0
}

if [ "${BOOTSTRAP_MODULAR:-0}" = "1" ]; then
    CPU_JOBS="$(nproc 2>/dev/null || echo 4)"
    if [ "${BOOTSTRAP_WITH_ULISP_VM:-0}" = "1" ] || \
       [ "${BOOTSTRAP_WITH_ULISP_JIT:-0}" = "1" ] || \
       [ "${BOOTSTRAP_WITH_ULISP_NO_JIT:-0}" = "1" ] || \
       [ "${BOOTSTRAP_WITH_ULISP_CNG:-0}" = "1" ]; then
        MEM_PER_JOB_MB="${BOOTSTRAP_MEM_PER_JOB_MB:-2000}"
    else
        MEM_PER_JOB_MB="${BOOTSTRAP_MEM_PER_JOB_MB:-2000}"
    fi
    if [ -n "${BOOTSTRAP_JOBS:-}" ]; then
        JOBS="$BOOTSTRAP_JOBS"
    elif [ -r /proc/meminfo ]; then
        MEM_AVAIL_KB="$(awk '/^MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
        if [ "${MEM_AVAIL_KB:-0}" -gt 0 ]; then
            # Reserve ~2.0 GB per concurrent compiler process (modules peak ~0.80-1.01 GB RSS; see Issue #998)
            MEM_JOBS=$(( MEM_AVAIL_KB / (MEM_PER_JOB_MB * 1024) ))
            if [ "$MEM_JOBS" -lt 1 ]; then
                MEM_JOBS=1
            fi
            if [ "$MEM_JOBS" -lt "$CPU_JOBS" ]; then
                JOBS="$MEM_JOBS"
            else
                JOBS="$CPU_JOBS"
            fi
        else
            JOBS="$CPU_JOBS"
        fi
    else
        JOBS="$CPU_JOBS"
    fi
    echo "=== [MODULAR PARALLEL BOOTSTRAP] Running 5-Module Parallel Compilation (make -j$JOBS; CPU=$CPU_JOBS; pure=${BOOTSTRAP_PURE:-0}; builtin_tools=${USE_BUILTIN_TOOLS:-0}) ==="
    if [ "${BOOTSTRAP_SKIP_STAGE0:-0}" != "1" ]; then
        make -C "$ULISP_DIR" BOOTSTRAP_PURE="${BOOTSTRAP_PURE:-0}" USE_BUILTIN_TOOLS="${USE_BUILTIN_TOOLS:-0}" BOOTSTRAP_HOST_TOOLS="${BOOTSTRAP_HOST_TOOLS:-0}" BOOTSTRAP_SKIP_DAST="${BOOTSTRAP_SKIP_DAST:-0}" stage0_gate
    fi
    make -C "$ULISP_DIR" -j"$JOBS" BOOTSTRAP_PURE="${BOOTSTRAP_PURE:-0}" USE_BUILTIN_TOOLS="${USE_BUILTIN_TOOLS:-0}" BOOTSTRAP_HOST_TOOLS="${BOOTSTRAP_HOST_TOOLS:-0}" build/meta/compiler_env.sbi build/stdlib_input.scm

    STAGE1_COMPILE_CMD=""
    STAGE1_HOST_LABEL="native seed"
    if [ "${BOOTSTRAP_WITH_ULISP_VM:-0}" = "1" ]; then
        ensure_ulisp_interp_bin "$ULISP_DIR/bin/ulisp-vm" "bin/ulisp-vm"
        prepare_ulisp_expanded_compiler "$ULISP_DIR/bin/ulisp-vm"
        STAGE1_COMPILE_CMD="env ULISP_GC_PROFILE=compiler ULISP_COMPILER_ARENA_MB=${ULISP_COMPILER_ARENA_MB:-128} ULISP_VM_MAX_STACK=524288 ULISP_VM_FUEL=unlimited $ULISP_DIR/bin/ulisp-vm --max-stack 524288 --fuel unlimited $BUILD_DIR/compiler_r7rs_expanded.scm"
        STAGE1_HOST_LABEL="ULisp VM"
    elif [ "${BOOTSTRAP_WITH_ULISP_JIT:-0}" = "1" ]; then
        ensure_ulisp_interp_bin "$ULISP_DIR/bin/ulisp-jit" "bin/ulisp-jit"
        prepare_ulisp_expanded_compiler "$ULISP_DIR/bin/ulisp-jit"
        STAGE1_COMPILE_CMD="env ULISP_GC_PROFILE=compiler ULISP_COMPILER_ARENA_MB=${ULISP_COMPILER_ARENA_MB:-128} ULISP_CNG_PROFILE=bootstrap ULISP_VM_MAX_STACK=524288 ULISP_VM_FUEL=unlimited $ULISP_DIR/bin/ulisp-jit --mode=tiered --tier1-threshold=8192 --max-stack 524288 --fuel unlimited $BUILD_DIR/compiler_r7rs_expanded.scm"
        STAGE1_HOST_LABEL="ULisp JIT"
    elif [ "${BOOTSTRAP_WITH_ULISP_NO_JIT:-0}" = "1" ]; then
        ensure_ulisp_interp_bin "$ULISP_DIR/bin/ulisp-jit" "bin/ulisp-jit"
        prepare_ulisp_expanded_compiler "$ULISP_DIR/bin/ulisp-jit"
        STAGE1_COMPILE_CMD="env ULISP_GC_PROFILE=compiler ULISP_COMPILER_ARENA_MB=${ULISP_COMPILER_ARENA_MB:-128} ULISP_VM_MAX_STACK=524288 ULISP_VM_FUEL=unlimited $ULISP_DIR/bin/ulisp-jit --no-jit --max-stack 524288 --fuel unlimited $BUILD_DIR/compiler_r7rs_expanded.scm"
        STAGE1_HOST_LABEL="ULisp JIT --no-jit"
    elif [ "${BOOTSTRAP_WITH_ULISP_CNG:-0}" = "1" ]; then
        ensure_ulisp_interp_bin "$ULISP_DIR/bin/ulisp-cng" "bin/ulisp-cng"
        prepare_ulisp_expanded_compiler "$ULISP_DIR/bin/ulisp-cng"
        STAGE1_COMPILE_CMD="cng-batch"
        STAGE1_HOST_LABEL="ULisp CNG (Whole-Module Batch)"
    fi

    if [ -n "$STAGE1_COMPILE_CMD" ]; then
        rm -f "$BUILD_DIR"/stage1_*.s "$BUILD_DIR"/stage1_*.o "$BUILD_DIR"/stage1-modular
    fi

    echo "[1/3] Stage 1 (Modular): Parallel compiling stdlib + 14 compiler modules using ${STAGE1_HOST_LABEL}..."
    if [ "${BOOTSTRAP_WITH_ULISP_CNG:-0}" = "1" ]; then
        make -C "$ULISP_DIR" -j"$JOBS" BOOTSTRAP_PURE="${BOOTSTRAP_PURE:-0}" USE_BUILTIN_TOOLS="${USE_BUILTIN_TOOLS:-0}" BOOTSTRAP_HOST_TOOLS="${BOOTSTRAP_HOST_TOOLS:-0}" \
            build/meta/compiler_env.sbi build/stdlib_input.scm \
            build/compiler_base_core_in.scm build/compiler_base_proof_in.scm build/compiler_base_runtime_in.scm \
            build/frontend_desugar_passes_in.scm build/frontend_opt_passes_in.scm \
            build/lir_passes_in.scm build/lir_ssa_passes_in.scm build/lir_peep_passes_in.scm build/lir_c99_opt_passes_in.scm \
            build/backend_x86_codegen_in.scm build/backend_x86_peephole_in.scm build/backend_x86_elf_in.scm build/backend_multi_tools_in.scm \
            build/compiler_driver_in.scm
        cat <<EOF > "$BUILD_DIR/stage1_cng_batch.scm"
("build/compiler_base_core_in.scm" "build/stage1_compiler_base_core.s")
("build/compiler_base_runtime_in.scm" "build/stage1_compiler_base_runtime.s")
("build/compiler_base_proof_in.scm" "build/stage1_compiler_base_proof.s")
("build/stdlib_input.scm" "build/stage1_ulisp_stdlib.s")
("build/frontend_opt_passes_in.scm" "build/stage1_frontend_opt_passes.s")
("build/backend_x86_codegen_in.scm" "build/stage1_backend_x86_codegen.s")
("build/lir_passes_in.scm" "build/stage1_lir_passes.s")
("build/backend_x86_peephole_in.scm" "build/stage1_backend_x86_peephole.s")
("build/backend_x86_elf_in.scm" "build/stage1_backend_x86_elf.s")
("build/backend_multi_tools_in.scm" "build/stage1_backend_multi_tools.s")
("build/lir_c99_opt_passes_in.scm" "build/stage1_lir_c99_opt_passes.s")
("build/lir_ssa_passes_in.scm" "build/stage1_lir_ssa_passes.s")
("build/frontend_desugar_passes_in.scm" "build/stage1_frontend_desugar_passes.s")
("build/lir_peep_passes_in.scm" "build/stage1_lir_peep_passes.s")
("build/compiler_driver_in.scm" "build/stage1_compiler_driver.s")
EOF
        cng_jobs="${ULISP_CNG_JOBS:-2}"
        if [ "$cng_jobs" -gt 16 ]; then
            cng_jobs=16
        fi
        (cd "$ULISP_DIR" && env ULISP_GC_PROFILE=compiler ULISP_COMPILER_ARENA_MB="${ULISP_COMPILER_ARENA_MB:-128}" ULISP_CNG_PROFILE=bootstrap ULISP_CNG_WORKER_ARENA_MB="${ULISP_CNG_WORKER_ARENA_MB:-1536}" \
            "$ULISP_DIR/bin/ulisp-cng" --cng-whole-module --cng-batch "$BUILD_DIR/stage1_cng_batch.scm" --cng-jobs "$cng_jobs" --stats "$BUILD_DIR/compiler_r7rs_expanded.scm")
        make -C "$ULISP_DIR" -j"$JOBS" BOOTSTRAP_PURE="${BOOTSTRAP_PURE:-0}" USE_BUILTIN_TOOLS="${USE_BUILTIN_TOOLS:-0}" BOOTSTRAP_HOST_TOOLS="${BOOTSTRAP_HOST_TOOLS:-0}" build/stage1-modular
    else
        make -C "$ULISP_DIR" -j"$JOBS" BOOTSTRAP_PURE="${BOOTSTRAP_PURE:-0}" USE_BUILTIN_TOOLS="${USE_BUILTIN_TOOLS:-0}" BOOTSTRAP_HOST_TOOLS="${BOOTSTRAP_HOST_TOOLS:-0}" STAGE1_COMPILE_CMD="$STAGE1_COMPILE_CMD" build/stage1-modular
    fi

    if [ "${BOOTSTRAP_QUICK:-0}" = "1" ]; then
        echo -e "\033[1;36m=== [QUICK MODULAR BOOTSTRAP] Stage 1 built successfully. Skipping Stage 2 & 3 ===\033[0m"
        cp -f "$BUILD_DIR/stage1_ulisp_stdlib.o" "$BUILD_DIR/ulisp_stdlib.o"
        verify_and_promote "$BUILD_DIR/stage1-modular" "Stage 1 (Modular)" 0
        exit 0
    fi

    echo "[2/3] Stage 2 (Modular): Parallel compiling stdlib + 14 compiler modules with Stage 1 modular compiler..."
    make -C "$ULISP_DIR" -j"$JOBS" BOOTSTRAP_PURE="${BOOTSTRAP_PURE:-0}" USE_BUILTIN_TOOLS="${USE_BUILTIN_TOOLS:-0}" BOOTSTRAP_HOST_TOOLS="${BOOTSTRAP_HOST_TOOLS:-0}" build/stage2-modular

    echo "[3/3] Stage 3 (Modular): Parallel compiling stdlib + 14 compiler modules with Stage 2 modular compiler..."
    make -C "$ULISP_DIR" -j"$JOBS" BOOTSTRAP_PURE="${BOOTSTRAP_PURE:-0}" USE_BUILTIN_TOOLS="${USE_BUILTIN_TOOLS:-0}" BOOTSTRAP_HOST_TOOLS="${BOOTSTRAP_HOST_TOOLS:-0}" build/stage3-modular

    run_analyze_diff_diag() {
        local f1="$1"
        local f2="$2"
        if [ -x "$BUILD_DIR/stage2-modular" ]; then
            "$BUILD_DIR/stage2-modular" --analyze-diff "$f1" "$f2" || true
        elif [ -n "${BOOT_BIN:-}" ] && [ -x "$BOOT_BIN" ]; then
            "$BOOT_BIN" --analyze-diff "$f1" "$f2" || true
        fi
    }

    echo "=== Verifying Modular Fixed Point (stage2 == stage3 across .s, .o, ulisp_stdlib.o, ELF) ==="
    for f in ulisp_stdlib.s ulisp_stdlib.o; do
        if [ "$f" = "ulisp_stdlib.o" ] && [ "${BOOTSTRAP_HOST_TOOLS:-0}" = "1" ]; then
            continue
        fi
        if ! cmp -s "$BUILD_DIR/stage2_${f}" "$BUILD_DIR/stage3_${f}"; then
            echo -e "\033[1;31mFAILURE: Discrepancy in $f\033[0m" >&2
            if [ "${f##*.}" = "o" ]; then
                run_analyze_diff_diag "$BUILD_DIR/stage2_${f}" "$BUILD_DIR/stage3_${f}"
            fi
            exit 1
        fi
        f_sha="$(sha256sum "$BUILD_DIR/stage3_${f}" | cut -d' ' -f1)"
        echo -e "  \033[1;32m[PASS]\033[0m Fixed-point verified: ${f} (SHA-256: ${f_sha})"
    done
    cp -f "$BUILD_DIR/stage3_ulisp_stdlib.s" "$BUILD_DIR/ulisp_stdlib.s"
    cp -f "$BUILD_DIR/stage3_ulisp_stdlib.o" "$BUILD_DIR/ulisp_stdlib.o"
    for mod in compiler_base_core compiler_base_proof compiler_base_runtime \
               frontend_desugar_passes frontend_opt_passes \
               lir_passes lir_ssa_passes lir_peep_passes lir_c99_opt_passes \
               backend_x86_codegen backend_x86_peephole backend_x86_elf backend_multi_tools \
               compiler_driver; do
        if ! cmp -s "$BUILD_DIR/stage2_${mod}.s" "$BUILD_DIR/stage3_${mod}.s"; then
            echo -e "\033[1;31mFAILURE: Discrepancy in module .s: $mod\033[0m" >&2
            diff -u "$BUILD_DIR/stage2_${mod}.s" "$BUILD_DIR/stage3_${mod}.s" | head -n 50
            exit 1
        fi
        if [ "${BOOTSTRAP_HOST_TOOLS:-0}" != "1" ]; then
            if ! cmp -s "$BUILD_DIR/stage2_${mod}.o" "$BUILD_DIR/stage3_${mod}.o"; then
                echo -e "\033[1;31mFAILURE: Discrepancy in module .o: $mod\033[0m" >&2
                run_analyze_diff_diag "$BUILD_DIR/stage2_${mod}.o" "$BUILD_DIR/stage3_${mod}.o"
                exit 1
            fi
        fi
        mod_sha="$(sha256sum "$BUILD_DIR/stage3_${mod}.o" | cut -d' ' -f1)"
        echo -e "  \033[1;32m[PASS]\033[0m Module fixed-point verified: ${mod} (.s/.o SHA-256: ${mod_sha})"
        cp -f "$BUILD_DIR/stage3_${mod}.s" "$BUILD_DIR/${mod}.s"
        cp -f "$BUILD_DIR/stage3_${mod}.o" "$BUILD_DIR/${mod}.o"
    done
    if [ "${BOOTSTRAP_HOST_TOOLS:-0}" != "1" ]; then
        if ! cmp -s "$BUILD_DIR/stage2-modular" "$BUILD_DIR/stage3-modular"; then
            echo -e "\033[1;31mFAILURE: Discrepancy between stage2-modular and stage3-modular ELF binaries!\033[0m" >&2
            run_analyze_diff_diag "$BUILD_DIR/stage2-modular" "$BUILD_DIR/stage3-modular"
            exit 1
        fi
        elf_sha="$(sha256sum "$BUILD_DIR/stage3-modular" | cut -d' ' -f1)"
        echo -e "  \033[1;32m[PASS]\033[0m Final ELF fixed-point verified: stage2-modular == stage3-modular (SHA-256: ${elf_sha})"
    fi
    echo -e "\033[1;32mSUCCESS: All 14 modules, ulisp_stdlib (.s/.o), and final ELF binaries are bit-for-bit IDENTICAL!\033[0m"
    verify_and_promote "$BUILD_DIR/stage3-modular" "Stage 3 (Modular)" 1
fi

if [ "${BOOTSTRAP_FAST:-0}" = "1" ] && [ -x "$BUILD_DIR/scheme-stage1" ] && [ "$BUILD_DIR/scheme-stage1" -nt "$BOOTSTRAP_INPUT" ]; then
    echo "[1/3] Stage 1: Skipping compilation (BOOTSTRAP_FAST=1, reusing existing scheme-stage1)..."
elif [ "${FULL_BOOTSTRAP:-0}" != "1" ] && \
     [ "${BOOTSTRAP_FROM_ILISP:-0}" != "1" ] && \
     [ "${BOOTSTRAP_WITH_GOSH:-0}" != "1" ] && \
     [ "${BOOTSTRAP_WITH_ULISP_VM:-0}" != "1" ] && \
     [ "${BOOTSTRAP_WITH_ULISP_JIT:-0}" != "1" ] && \
     [ "${BOOTSTRAP_WITH_ULISP_NO_JIT:-0}" != "1" ] && \
     [ "${BOOTSTRAP_WITH_ULISP_CNG:-0}" != "1" ] && \
     [ -x "$BOOT_BIN" ]; then
    echo "[1/3] Stage 1: Fast compiling $BOOTSTRAP_TARGET_NAME using native seed ($BOOT_BIN)..."
    if run_stage_try "Stage 1 ($BOOT_BIN)" "$STAGE1_ASM" "$BOOT_BIN" "$BOOTSTRAP_INPUT" && compile_asm "Stage 1 ($BOOT_BIN)" "$STAGE1_ASM" "$BUILD_DIR/scheme-stage1" "$BOOTSTRAP_INPUT" "$BOOT_BIN"; then
        echo "  -> Stage 1 successfully compiled with native seed."
    elif [ "${BOOTSTRAP_ALLOW_HOST_FALLBACK:-0}" = "1" ] && [ -n "$GOSH_BIN" ]; then
        echo -e "\033[1;33m[WARN] Native seed ($BOOT_BIN) failed (e.g. exit code 139 / timeout / ABI drift). Falling back to Gauche ($GOSH_BIN)...\033[0m"
        run_stage "Stage 1 (Gauche)" "$STAGE1_ASM" "$GOSH_BIN" "$ULISP_DIR/compiler.scm"
        compile_asm "Stage 1 (Gauche)" "$STAGE1_ASM" "$BUILD_DIR/scheme-stage1" "$BOOTSTRAP_INPUT" "$BOOT_BIN"
    else
        echo -e "\033[1;33m[WARN] Native seed ($BOOT_BIN) failed. Automatically falling back to ILisp ($PYTHON_BIN)...\033[0m"
        run_stage "Stage 1 (ILisp)" "$STAGE1_ASM" env PYTHONPATH="$ROOT_DIR" "$PYTHON_BIN" -m ilisp "$ULISP_DIR/compiler.scm"
        compile_asm "Stage 1 (ILisp)" "$STAGE1_ASM" "$BUILD_DIR/scheme-stage1" "$BOOTSTRAP_INPUT" "$BOOT_BIN"
    fi
elif [ "${BOOTSTRAP_WITH_ULISP_VM:-0}" = "1" ]; then
    ensure_ulisp_interp_bin "$ULISP_DIR/bin/ulisp-vm" "bin/ulisp-vm"
    prepare_ulisp_expanded_compiler "$ULISP_DIR/bin/ulisp-vm"
    echo "[1/3] Stage 1: Compiling $BOOTSTRAP_TARGET_NAME using ULisp VM ($ULISP_DIR/bin/ulisp-vm)..."
    run_stage "Stage 1 (ULisp VM)" "$STAGE1_ASM" env ULISP_GC_PROFILE=compiler ULISP_COMPILER_ARENA_MB="${ULISP_COMPILER_ARENA_MB:-128}" ULISP_VM_MAX_STACK=524288 ULISP_VM_FUEL=unlimited "$ULISP_DIR/bin/ulisp-vm" --max-stack 524288 --fuel unlimited "$BUILD_DIR/compiler_r7rs_expanded.scm"
    compile_asm "Stage 1 (ULisp VM)" "$STAGE1_ASM" "$BUILD_DIR/scheme-stage1" "$BOOTSTRAP_INPUT" "$BOOT_BIN"
elif [ "${BOOTSTRAP_WITH_ULISP_JIT:-0}" = "1" ]; then
    ensure_ulisp_interp_bin "$ULISP_DIR/bin/ulisp-jit" "bin/ulisp-jit"
    prepare_ulisp_expanded_compiler "$ULISP_DIR/bin/ulisp-jit"
    echo "[1/3] Stage 1: Compiling $BOOTSTRAP_TARGET_NAME using ULisp JIT --mode=tiered ($ULISP_DIR/bin/ulisp-jit)..."
    run_stage "Stage 1 (ULisp JIT)" "$STAGE1_ASM" env ULISP_GC_PROFILE=compiler ULISP_COMPILER_ARENA_MB="${ULISP_COMPILER_ARENA_MB:-128}" ULISP_CNG_PROFILE=bootstrap ULISP_VM_MAX_STACK=524288 ULISP_VM_FUEL=unlimited "$ULISP_DIR/bin/ulisp-jit" --mode=tiered --tier1-threshold=8192 --max-stack 524288 --fuel unlimited "$BUILD_DIR/compiler_r7rs_expanded.scm"
    compile_asm "Stage 1 (ULisp JIT)" "$STAGE1_ASM" "$BUILD_DIR/scheme-stage1" "$BOOTSTRAP_INPUT" "$BOOT_BIN"
elif [ "${BOOTSTRAP_WITH_ULISP_NO_JIT:-0}" = "1" ]; then
    ensure_ulisp_interp_bin "$ULISP_DIR/bin/ulisp-jit" "bin/ulisp-jit"
    prepare_ulisp_expanded_compiler "$ULISP_DIR/bin/ulisp-jit"
    echo "[1/3] Stage 1: Compiling $BOOTSTRAP_TARGET_NAME using ULisp JIT --no-jit ($ULISP_DIR/bin/ulisp-jit --no-jit)..."
    run_stage "Stage 1 (ULisp JIT --no-jit)" "$STAGE1_ASM" env ULISP_GC_PROFILE=compiler ULISP_COMPILER_ARENA_MB="${ULISP_COMPILER_ARENA_MB:-128}" ULISP_VM_MAX_STACK=524288 ULISP_VM_FUEL=unlimited "$ULISP_DIR/bin/ulisp-jit" --no-jit --max-stack 524288 --fuel unlimited "$BUILD_DIR/compiler_r7rs_expanded.scm"
    compile_asm "Stage 1 (ULisp JIT --no-jit)" "$STAGE1_ASM" "$BUILD_DIR/scheme-stage1" "$BOOTSTRAP_INPUT" "$BOOT_BIN"
elif [ "${BOOTSTRAP_WITH_ULISP_CNG:-0}" = "1" ]; then
    ensure_ulisp_interp_bin "$ULISP_DIR/bin/ulisp-cng" "bin/ulisp-cng"
    prepare_ulisp_expanded_compiler "$ULISP_DIR/bin/ulisp-cng"
    echo "[1/3] Stage 1: Compiling $BOOTSTRAP_TARGET_NAME using ULisp CNG --cng-whole-module ($ULISP_DIR/bin/ulisp-cng)..."
    run_stage "Stage 1 (ULisp CNG)" "$STAGE1_ASM" env ULISP_GC_PROFILE=compiler ULISP_COMPILER_ARENA_MB="${ULISP_COMPILER_ARENA_MB:-128}" ULISP_CNG_PROFILE=bootstrap ULISP_CNG_WORKER_ARENA_MB="${ULISP_CNG_WORKER_ARENA_MB:-1536}" ULISP_VM_MAX_STACK=524288 ULISP_VM_FUEL=unlimited "$ULISP_DIR/bin/ulisp-cng" --cng-whole-module --max-stack 524288 --fuel unlimited "$BUILD_DIR/compiler_r7rs_expanded.scm"
    compile_asm "Stage 1 (ULisp CNG)" "$STAGE1_ASM" "$BUILD_DIR/scheme-stage1" "$BOOTSTRAP_INPUT" "$BOOT_BIN"
elif [ "${BOOTSTRAP_WITH_GOSH:-0}" = "1" ] && [ -n "$GOSH_BIN" ]; then
    echo "[1/3] Stage 1: Fast compiling $BOOTSTRAP_TARGET_NAME using Gauche ($GOSH_BIN)..."
    run_stage "Stage 1 (Gauche)" "$STAGE1_ASM" "$GOSH_BIN" "$ULISP_DIR/compiler.scm"
    compile_asm "Stage 1 (Gauche)" "$STAGE1_ASM" "$BUILD_DIR/scheme-stage1" "$BOOTSTRAP_INPUT" "$BOOT_BIN"
else
    echo "[1/3] Stage 1: Compiling $BOOTSTRAP_TARGET_NAME with ILisp ($PYTHON_BIN)..."
    run_stage "Stage 1 (ILisp)" "$STAGE1_ASM" env PYTHONPATH="$ROOT_DIR" "$PYTHON_BIN" -m ilisp "$ULISP_DIR/compiler.scm"
    compile_asm "Stage 1 (ILisp)" "$STAGE1_ASM" "$BUILD_DIR/scheme-stage1" "$BOOTSTRAP_INPUT" "$BOOT_BIN"
fi
[ "$STAGE1_ASM" != "$BUILD_DIR/stage1.s" ] && cp -f "$STAGE1_ASM" "$BUILD_DIR/stage1.s"

# Quick Bootstrap early exit (Issue #776)
if [ "${BOOTSTRAP_QUICK:-0}" = "1" ]; then
    echo -e "\033[1;36m=== [QUICK BOOTSTRAP] Stage 1 built successfully. Skipping Stage 2 & 3 (Issue #776) ===\033[0m"
    verify_and_promote "$BUILD_DIR/scheme-stage1" "Stage 1" 0
    exit 0
fi

echo "[2/3] Stage 2: Compiling $BOOTSTRAP_TARGET_NAME with Stage 1 compiler..."
run_stage "Stage 2 (scheme-stage1)" "$STAGE2_ASM" "$BUILD_DIR/scheme-stage1" "$BOOTSTRAP_INPUT"
compile_asm "Stage 2 (scheme-stage1)" "$STAGE2_ASM" "$BUILD_DIR/scheme-stage2" "$BOOTSTRAP_INPUT" "$BUILD_DIR/scheme-stage1"
[ "$STAGE2_ASM" != "$BUILD_DIR/stage2.s" ] && cp -f "$STAGE2_ASM" "$BUILD_DIR/stage2.s"

echo "[3/3] Stage 3: Compiling $BOOTSTRAP_TARGET_NAME with Stage 2 compiler..."
run_stage "Stage 3 (scheme-stage2)" "$STAGE3_ASM" "$BUILD_DIR/scheme-stage2" "$BOOTSTRAP_INPUT"
compile_asm "Stage 3 (scheme-stage2)" "$STAGE3_ASM" "$BUILD_DIR/scheme-stage3" "$BOOTSTRAP_INPUT" "$BUILD_DIR/scheme-stage2"
[ "$STAGE3_ASM" != "$BUILD_DIR/stage3.s" ] && cp -f "$STAGE3_ASM" "$BUILD_DIR/stage3.s"

STAGE2_BASE="$(basename "$STAGE2_ASM")"
STAGE3_BASE="$(basename "$STAGE3_ASM")"
echo "=== Verifying Fixed Point (diff $STAGE2_BASE $STAGE3_BASE) ==="
if cmp -s "$STAGE2_ASM" "$STAGE3_ASM"; then
    echo -e "\033[1;32mSUCCESS: Stage 2 and Stage 3 outputs are bit-for-bit IDENTICAL!\033[0m"
    echo "Fixed-point bootstrap verified successfully with Thin Debug Runtime & Scheme stdlib."
    verify_and_promote "$BUILD_DIR/scheme-stage3" "Stage 3"
elif check_label_only_diff "$STAGE2_ASM" "$STAGE3_ASM"; then
    echo -e "\033[1;33m[INFO] Stage 2 and Stage 3 differ ONLY in auto-incremented label counters (1-generation bootstrap lag).\033[0m"
    echo "[INFO] Running Stage 4 to verify convergence at Fixed Point..."

    echo "[4/4] Stage 4: Compiling $BOOTSTRAP_TARGET_NAME with Stage 3 compiler..."
    run_stage "Stage 4 (scheme-stage3)" "$STAGE4_ASM" "$BUILD_DIR/scheme-stage3" "$BOOTSTRAP_INPUT"
    compile_asm "Stage 4 (scheme-stage3)" "$STAGE4_ASM" "$BUILD_DIR/scheme-stage4" "$BOOTSTRAP_INPUT"
    [ "$STAGE4_ASM" != "$BUILD_DIR/stage4.s" ] && cp -f "$STAGE4_ASM" "$BUILD_DIR/stage4.s"

    STAGE4_BASE="$(basename "$STAGE4_ASM")"
    echo "=== Verifying Fixed Point (diff $STAGE3_BASE $STAGE4_BASE) ==="
    if cmp -s "$STAGE3_ASM" "$STAGE4_ASM"; then
        echo -e "\033[1;32mSUCCESS: Stage 3 and Stage 4 outputs are bit-for-bit IDENTICAL!\033[0m"
        echo "Fixed-point bootstrap verified successfully after 1-generation seed optimization convergence."
        verify_and_promote "$BUILD_DIR/scheme-stage4" "Stage 4"
    else
        echo -e "\033[1;31mFAILURE: Discrepancy detected between $STAGE3_BASE and $STAGE4_BASE\033[0m" >&2
        diff -u "$STAGE3_ASM" "$STAGE4_ASM" | head -n 50
        exit 1
    fi
else
    echo -e "\033[1;31mFAILURE: Semantic discrepancy detected between $STAGE2_BASE and $STAGE3_BASE\033[0m" >&2
    diff -u "$STAGE2_ASM" "$STAGE3_ASM" | head -n 50
    exit 1
fi

