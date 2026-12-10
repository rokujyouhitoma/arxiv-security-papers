.PHONY: all test test_fast check_scheme_no_diff test_scheme_shards test_scheme_shard_1 test_scheme_shard_2 test_scheme_shard_3 test_scheme_shard_4 test_scheme_shard_5 test_c99_e2e_shells test_sh_c99_gnu_ext test_sh_c99_struct_union_layout test_sh_c99_pointers_and_escape test_sh_c99_funcptr_and_switch_cfg test_sh_c99_stdarg test_sh_c99_setjmp_longjmp test_sh_c99_bounds_sanitizer test_sh_c99_floating_point test_sh_sse2_xmm_abi test_sh_c99_e2e test_sh_c99_pch_opt test_sh_elf_static_linker test_aot test_jit test_c test_aarch64 test_aarch64_env test_aarch64_qemu test_freestanding bootstrap bootstrap_modular bootstrap_quick quick bootstrap_diagnose test_bootstrap_diagnostics bootstrap_verify clean distclean run_42 run_c_42 core compiler test_nanopass test_passes test_verifier test_lir_verifier test_pass_manager test_pass_manager_cache_invalidation test_profiler test_dataflow test_scope test_runtime test_annotator test_lvn test_rtyper test_contify test_alias_escape test_lir test_lir_suite test_backend test_hierarchical stage1 stage2 stage3 bootstrap_stage1 bootstrap_stage2 bootstrap_stage3 jit bin run_jit bench bench_baseline bench_verify demo \
        test_delimcc test_tracer test_jit_tracer test_auto_instrument test_jit_annotations test_optimizer test_jit_optimizer test_jit_buffer test_guard_elimination test_bridge test_examples test_exceptions test_values test_call_cc test_eqv test_syntax_rules test_let_syntax test_ports test_record test_promise test_case_lambda test_stdlib test_base_procedures test_srfi1 test_srfi_133 test_srfi_151 test_srfi_143 test_yellow_docket_macros test_srfi_115 test_srfi_180 test_srfi_214 test_srfi_101 test_srfi_135 test_gc_ephemeron test_hashtable test_letrec_star test_file_port test_string_to_number test_max_min test_format test_sort test_printer test_char test_r7rs_cond_expand test_r7rs_include_ci test_r7rs_bytevector_ports test_r7rs_time test_srfi_141_division test_srfi_111_boxes test_srfi_145_assume test_srfi_64 test_srfi_78 test_srfi_252 test_bignum test_ieee754 test_gc_growth test_gc_profile test_gc_hybrid test_gc_stress test_gc_stats \
        test_split_link test_incremental test_differential_elf test_builtin_as test_builtin_ld test_onestep_compile lint_sexpr test_lint_sexpr test_reader_eof test_arena test_atomic test_queue test_channel test_boundary test_epoch test_context_switch test_context_switch_aarch64 test_scheduler test_multithread_scheduler test_links_monitors test_task_mailbox test_let_it_crash test_supervisor test_futex test_registry test_crash_logger test_io_uring test_concurrency_osal test_preemption test_eval_adapter test_concurrency_harness test_concurrency_ci test_concurrency_stress test_pass_split_planes test_pass_check_affine test_pass_fbip test_pass_inline_hotpath test_pass_inject_safepoints test_nanopass_source_span test_diagnostic_reporter test_eval_in_language test_stage_dict test_psds_provenance test_eval_in_stage test_single_source_oracle test_bta_lattice test_speculative_trap_demotion test_csp_boundary_validator test_specialization_widening test_nanopass_stagepoly_lang test_stage_poly_lower test_grammar_conformance_assertion test_stage_oracle test_residual_contification test_freeze_graph_rodata test_dataplane_tag_stripping test_futamura_projection test_case_a_compositional_eval test_case_b_meta_tracing_jit_eval test_case_c_offline_futamura_cogen test_quadruple_futamura_oracle test_futamura_triad_security test_compile_and_go_interp test_residual_anf_to_lir test_self_hosting_fixed_point test_typed_lir test_braun_ssa_arbitrary_cfg test_loop_unswitch_bce test_lir_overflow_and_unsigned test_sysv_abi_calls test_elf_sections_and_reloc test_fuzz_lir test_lir_interpreter test_lir_semantics test_pass_vm_tv test_self_sast test_lir_dialect_separation test_parallel_move_resolver test_value_representation test_scope_and_binding test_inline_asm test_ir_serialization test_workbench_frame test_workbench_tagging test_workbench_cogen \
        test_workbench_dwarf test_workbench_cti_ql_e2e \
        test_peg test_peg_runtime test_peg_compiler test_peg_self_hosting test_peg_emit_scheme test_peg_self_hosting_aot test_peg_cpython_e2e test_peg_grammars test_c99_peg_grammar test_c99_lexer test_c99_preprocessor test_c99_parser test_c99_gnu_ext test_c99_int_lowering test_c99_struct_union_layout test_c99_pointers_and_escape test_c99_funcptr_and_switch_cfg test_c99_stdarg test_c99_setjmp_longjmp test_c99_bounds_sanitizer test_c99_lir_vm_checked test_c99_floating_point test_sse2_xmm_abi test_fuzz_xmm_float test_c99_e2e test_c99_stdlib_headers test_c99_lua_idioms test_c99_pch_opt test_c_ddc_unit test_c_ddc test_elf_static_linker test_emi_csmith_diff test_post_pass_checkers test_axiom_audit test_axiom_trace_refinement test_sysv_abi_fuzz test_sh_sysv_abi_fuzz compile_musl compile_lua test_lua_e2e profile_lua ulisp-cc test_ulisp_cc_native \
        bootstrap_pure bootstrap_pure_elf bootstrap_pure_tools test_pure_bootstrap \
        bootstrap_verify_modular bootstrap_verify_monolithic generate_spec_lir test_self_sast self_sast test_proof_dsl proof_check stage0_gate test_self_dast_smoke fuzz_self_dast_deep cng test_r7rs_jit_cng test_r7rs_aot test_r7rs_define_macro_loader test_interpreter_resource_limits test_interpreter_stdout_exit test_interpreter_cli_common test_interpreter_gauche_compat_cli test_interpreter_output_modes bootstrap_with_ulisp_vm bootstrap_with_ulisp_jit bootstrap_with_ulisp_no_jit bootstrap_with_ulisp_cng

.DELETE_ON_ERROR:

AS ?= as
LD ?= ld
OBJCOPY ?= objcopy
STRIP ?= strip
ASFLAGS ?= --64
LDFLAGS ?= -m elf_x86_64 -static --gc-sections
CC ?= gcc

# Issue #952: Split debug symbols (.symtab / .strtab) into <bin>.debug and strip release binary.
# Preserves allocatable runtime sections (ulisp_symtab_sec, ulisp_globals_sec) and attaches .gnu_debuglink.
define STRIP_WITH_DEBUG
	@if [ "$(BOOTSTRAP_PURE)" != "1" ] && command -v $(OBJCOPY) >/dev/null 2>&1 && command -v $(STRIP) >/dev/null 2>&1 && command -v readelf >/dev/null 2>&1 && readelf -S $(1) 2>/dev/null | grep -q "\.symtab"; then \
		rm -f $(1).debug && \
		$(OBJCOPY) --only-keep-debug $(1) $(1).debug && \
		$(STRIP) --strip-all $(1) && \
		(cd $(dir $(1)) && $(OBJCOPY) --add-gnu-debuglink=$(notdir $(1)).debug $(notdir $(1))); \
	fi
endef
CFLAGS = -Wall -Wextra -O0 -g
CFLAGS_JIT = -no-pie -Wall -O2

# Pure self-hosting toolchain toggle (Issue #995)
BOOTSTRAP_PURE ?= 0
BOOTSTRAP_IN_MEMORY ?= 0
BOOTSTRAP_HOST_TOOLS ?= 0
USE_BUILTIN_TOOLS ?= $(if $(filter 1,$(BOOTSTRAP_HOST_TOOLS)),0,1)

# AArch64 Cross-Toolchain & QEMU Emulation
CROSS_AS_AARCH64 ?= aarch64-linux-gnu-as
CROSS_LD_AARCH64 ?= aarch64-linux-gnu-ld
CROSS_CC_AARCH64 ?= aarch64-linux-gnu-gcc
QEMU_AARCH64 ?= $(shell command -v qemu-aarch64 2>/dev/null || command -v qemu-aarch64-static 2>/dev/null)

# Windows x64 Cross-Toolchain (MinGW-w64) & Wine Emulation (Issue #694)
CROSS_CC_WIN64 ?= x86_64-w64-mingw32-gcc
CROSS_AS_WIN64 ?= x86_64-w64-mingw32-as
CROSS_LD_WIN64 ?= x86_64-w64-mingw32-ld
WINE64 ?= $(shell command -v wine64 2>/dev/null || command -v wine 2>/dev/null || if [ -x /usr/lib/wine/wine64 ]; then echo /usr/lib/wine/wine64; fi)

%.o: %.s
	$(AS) $(ASFLAGS) $< -o $@

ROOT_DIR = $(shell dirname $(CURDIR))
PYTHON = $(shell if [ -x $(ROOT_DIR)/.venv/bin/python ]; then echo $(ROOT_DIR)/.venv/bin/python; else echo python3; fi)
ILISP = $(PYTHON) -m ilisp
ULISP_BOOT = bin/ulisp-boot
GOSH_BIN = $(shell command -v gosh 2>/dev/null)
USE_GOSH ?= $(if $(GOSH_BIN),1,0)
ifeq ($(USE_GOSH),1)
RUN_SCHEME = $(GOSH_BIN) -usrfi.9 -ugauche.uvector -ugauche.process -uscheme.file -uscheme.bitwise -uscheme.process-context -I $(CURDIR) -I $(ROOT_DIR)
else
RUN_SCHEME = PYTHONPATH=$(ROOT_DIR) $(ILISP)
endif
export ULISP_GC_PROFILE ?= compiler

# --- 処理系エンジンの決定 (ULISP_BOOT または ULISP_MODULAR があれば優先、なければ ILISP を使用) ---
ifeq ($(shell test -x $(ULISP_BOOT) && echo yes),yes)
    ULISP_COMPILER ?= env ULISP_GC_PROFILE=compiler ./$(ULISP_BOOT) <
    COMPILER_DEP = $(ULISP_BOOT)
    USE_NATIVE_BOOT = 1
else ifeq ($(shell test -x build/ulisp-modular && echo yes),yes)
    ULISP_COMPILER ?= env ULISP_GC_PROFILE=compiler ./build/ulisp-modular <
    COMPILER_DEP = build/ulisp-modular
    USE_NATIVE_BOOT = 1
else
    ULISP_COMPILER ?= $(RUN_SCHEME) compiler.scm <
    COMPILER_DEP =
    USE_NATIVE_BOOT = 0
endif

ULISP_RUNTIME_LIBS = runtime/gc.scm runtime/io.scm runtime/printer.scm runtime/entry.scm

ULISP_STD_LIBS = lib/posix.scm lib/list.scm lib/predicates.scm lib/math.scm lib/char.scm lib/string.scm lib/port.scm lib/printer.scm \
                 lib/reader.scm lib/equality.scm lib/bytevector.scm \
                 lib/vector.scm lib/bignum.scm lib/bitwise.scm lib/ieee754.scm lib/promise.scm lib/exception.scm lib/values.scm \
                 lib/continuation.scm lib/parameter.scm lib/hashtable.scm lib/comparator.scm \
                 lib/format.scm lib/sort.scm lib/box.scm lib/ephemeron.scm lib/test.scm lib/check.scm lib/property.scm lib/gc.scm lib/eval.scm \
                 $(ULISP_RUNTIME_LIBS)

ULISP_LARGE_LIBS = lib/set.scm lib/stream.scm lib/generator.scm lib/list-queue.scm lib/lseq.scm lib/charset.scm lib/mapping.scm lib/ilist.scm lib/ideque.scm lib/rlist.scm lib/text.scm lib/fixnum.scm lib/maybe.scm

COMPILER_BASE_CORE = compiler/helpers.scm \
                     compiler/diagnostic.scm \
                     compiler/primitives.scm \
                     lir/lir_semantics.scm \
                     compiler/nanopass_meta.scm \
                     compiler/nanopass.scm \
                     compiler/verifier.scm \
                     compiler/sast.scm

COMPILER_BASE_PROOF = lib/ulisp/proof/diff_logic.scm \
                      lib/ulisp/proof/tactics.scm \
                      axiom/equiv/obs_spec.scm \
                      axiom/equiv/normalize.scm \
                      axiom/equiv/lrat_checker.scm \
                      axiom/equiv/bv_search.scm \
                      axiom/equiv/bv_solver.scm \
                      axiom/equiv/symexec.scm \
                      axiom/equiv/simulation.scm \
                      axiom/equiv/security_check.scm \
                      axiom/equiv/kernel.scm \
                      axiom/equiv/audit.scm \
                      axiom/equiv/patch_apply.scm \
                      axiom/typed_lir.scm \
                      compiler/proof_verifier.scm \
                      compiler/pass_manager.scm

COMPILER_BASE_RUNTIME = compiler/dataflow.scm \
                        compiler/binding.scm \
                        compiler/scope.scm \
                        compiler/eval_in_language.scm \
                        compiler/value_repr.scm \
                        workbench/frame.scm \
                        workbench/value_tagging.scm \
                        workbench/nan_boxing.scm \
                        workbench/cogen.scm \
                        compiler/calling_convention.scm \
                        compiler/sbi.scm

COMPILER_BASE = $(COMPILER_BASE_CORE) $(COMPILER_BASE_PROOF) $(COMPILER_BASE_RUNTIME)

FRONTEND_DESUGAR_PASSES = frontend/frontend_lang.scm \
                          frontend/010_library.scm \
                          frontend/015_dsl_expander.scm \
                          frontend/020_macro_expander.scm \
                          frontend/025_top_level.scm \
                          frontend/026_desugar_constructors.scm \
                          frontend/027_desugar_conditionals.scm \
                          frontend/028_desugar_bindings.scm \
                          frontend/029_desugar_dynamic.scm \
                          frontend/030_desugar.scm \
                          frontend/040_analysis.scm \
                          lib/ulisp/concurrency/passes/pass_inject_safepoints.scm

FRONTEND_OPT_PASSES = frontend/050_cp0.scm \
                      frontend/060_lvn.scm \
                      frontend/070_anf.scm \
                      frontend/072_r7rs_frontend_ssot.scm \
                      frontend/080_annotator.scm \
                      frontend/090_rtyper.scm \
                      frontend/100_contify.scm \
                      frontend/110_closure_convert.scm \
                      frontend/120_alias_escape.scm

FRONTEND_PASSES = $(FRONTEND_DESUGAR_PASSES) $(FRONTEND_OPT_PASSES)

LIR_CORE_PASSES = lir/lir_lang.scm \
                  lir/lir_verifier.scm \
                  lir/lir_parallel_move.scm \
                  lir/123_lir_closures.scm \
                  lir/124_lir_call_abi.scm \
                  lir/125_lir_continuation.scm \
                  lir/126_lir_control.scm \
                  lir/127_lir_runtime.scm \
                  lir/128_lir_branch_fusion.scm \
                  lir/129_lir_primitives.scm \
                  lir/130_lir.scm \
                  lir/131_lower_managed_dialect.scm \
                  lir/131_lir_safepoint.scm

LIR_SSA_PASSES = lir/132a_braun_ssa_core.scm \
                 lir/132b_c99_mem2reg.scm \
                 lir/132c_mir_ssa_opts.scm \
                 lir/132_lir_braun_ssa.scm \
                 lir/133a_lir_window_dse.scm

LIR_PEEP_PASSES = lir/133b_lir_liveness_forward.scm \
                  lir/133c_lir_regalloc.scm

LIR_C99_OPT_PASSES = lir/133d_lir_c99_opt.scm \
                     lir/133_lir_peephole.scm

LIR_PASSES = $(LIR_CORE_PASSES) $(LIR_SSA_PASSES) $(LIR_PEEP_PASSES) $(LIR_C99_OPT_PASSES)

BACKEND_X86_CODEGEN_PASSES = backend/backend_lang.scm \
                             backend/140a_x86_isel.scm \
                             backend/140c_x86_layout.scm \
                             backend/140d_x86_emit.scm \
                             backend/140e_x86_runtime_stubs.scm \
                             backend/140_backend_x86_64.scm \
                             backend/141_backend_x86_gc.scm \
                             backend/142_backend_x86_freestanding.scm

BACKEND_X86_PEEPHOLE_PASSES = backend/143a_x86_peephole_rules.scm \
                              backend/143b_x86_peephole_cf.scm \
                              backend/143c_x86_peephole_reg_mem.scm \
                              backend/143_backend_x86_peephole.scm

BACKEND_X86_ELF_PASSES = backend/elf64_builder.scm \
                         backend/144a_x86_assembler.scm \
                         backend/144_backend_x86_elf.scm

BACKEND_MULTI_TOOLS_PASSES = backend/150_backend_aarch64.scm \
                             backend/160_backend_c.scm \
                             tools/verify_text.scm \
                             tools/analyze_diff.scm \
                             tools/peephole_exhaustive_verifier.scm

BACKEND_PASSES = $(BACKEND_X86_CODEGEN_PASSES) $(BACKEND_X86_PEEPHOLE_PASSES) $(BACKEND_X86_ELF_PASSES) $(BACKEND_MULTI_TOOLS_PASSES)

PASSES_LIB = $(COMPILER_BASE) $(FRONTEND_PASSES) $(LIR_PASSES) $(BACKEND_PASSES)

PASSES = $(PASSES_LIB) compiler/driver.scm

all: test

compiler: compiler.scm

compiler.scm: $(PASSES)
	@if [ "$(BOOTSTRAP_PURE)" != "1" ]; then $(PYTHON) scripts/lint_sexpr.py $(PASSES); fi
	cat $(PASSES) > $@

build/compiler_passes.scm: $(PASSES_LIB)
	@mkdir -p build
	@$(PYTHON) scripts/lint_sexpr.py $(PASSES_LIB)
	cat $^ > $@

SKIP_PER_TEST_LINT ?= 0
define LINT_SEXPR_CHECK
	@if [ "$(SKIP_PER_TEST_LINT)" != "1" ]; then $(PYTHON) scripts/lint_sexpr.py $(1); fi
endef

lint_sexpr:
	@$(PYTHON) scripts/lint_sexpr.py $(PASSES) workbench/scheme_interp.scm tests/test_scheme_subset_interp.scm tests/test_case_a_compositional_eval.scm jit/case_b_eval.scm tests/test_case_b_meta_tracing_jit_eval.scm tests/test_case_c_offline_futamura_cogen.scm tests/test_quadruple_futamura_oracle.scm tests/test_futamura_triad_security.scm driver/compile_and_go.scm driver/cng_aot_stubs.scm driver/cli_common.scm driver/vm_main.scm driver/jit.scm tests/test_compile_and_go_interp.scm $(ULISP_STD_LIBS) $(ULISP_LARGE_LIBS) $(C99_FRONTEND_SOURCES) c_driver_entry.scm compiler/c_driver_module_header.scm $(PEG_SOURCES) frontend_c/generated_c99_parser.scm scripts/generate_spec_lir.scm lib/ulisp/proof/proof.sld tests/test_proof_dsl.scm tests/test_proof_equiv_v2.scm tests/test_proof_compiler_contracts.scm tests/test_lir_semantics.scm tests/test_pass_vm_tv.scm tests/test_self_sast.scm peg/fuzzer.scm tests/shrinker.scm tests/test_self_dast.scm tests/test_sast_dast_advanced.scm tests/test_peg_self_hosting.scm tests/test_peg_emit_scheme.scm tests/test_futamura_projection.scm tests/passes/common.scm tests/test_numeric_tower.scm tests/test_aarch64_qemu_smoke.scm lib/srfi/1.sld lib/scheme/list.sld tests/test_srfi1.scm lib/srfi/133.sld lib/srfi/133.scm lib/scheme/vector.sld tests/test_srfi_133.scm lib/srfi/151.sld lib/scheme/bitwise.sld tests/test_srfi_151.scm lib/fixnum.scm lib/srfi/143.sld lib/scheme/fixnum.sld tests/test_srfi_143.scm lib/srfi/8.sld lib/srfi/26.sld lib/srfi/31.sld lib/srfi/2.sld lib/srfi/61.sld tests/test_yellow_docket_macros.scm lib/regex.scm lib/srfi/115.sld lib/scheme/regex.sld tests/test_srfi_115.scm lib/json.scm lib/srfi/180.sld lib/scheme/json.sld tests/test_srfi_180.scm lib/flexvector.scm lib/srfi/214.sld lib/scheme/flexvector.sld tests/test_srfi_214.scm lib/maybe.scm lib/srfi/189.sld lib/scheme/maybe.sld tests/test_srfi_189.scm lib/srfi/101.sld lib/scheme/rlist.sld tests/test_srfi_101.scm lib/srfi/135.sld lib/scheme/text.sld tests/test_srfi_135.scm lib/ephemeron.scm lib/srfi/124.sld lib/scheme/ephemeron.sld tests/test_gc_ephemeron.scm lib/srfi/64.sld tests/test_srfi_64.scm lib/srfi/78.sld tests/test_srfi_78.scm lib/srfi/252.sld tests/test_srfi_252.scm lib/srfi/69.sld lib/srfi/125.sld lib/scheme/hash-table.sld tests/test_hashtable.scm lib/scheme/file.sld tests/test_file_port.scm tests/test_string_to_number.scm tests/test_max_min.scm lib/srfi/28.sld lib/srfi/48.sld lib/scheme/format.sld tests/test_format.scm lib/srfi/132.sld lib/srfi/95.sld lib/scheme/sort.sld tests/test_sort.scm lib/scheme/write.sld tests/test_printer.scm runtime/concurrency/arena.scm lib/ulisp/concurrency/arena.sld $(ROOT_DIR)/tests/concurrency/test_arena.scm runtime/concurrency/atomic.scm lib/ulisp/concurrency/atomic.sld $(ROOT_DIR)/tests/concurrency/test_atomic.scm runtime/concurrency/queue.scm lib/ulisp/concurrency/queue.sld $(ROOT_DIR)/tests/concurrency/test_queue.scm runtime/concurrency/channel.scm lib/ulisp/concurrency/channel.sld $(ROOT_DIR)/tests/concurrency/test_channel.scm runtime/concurrency/boundary.scm lib/ulisp/concurrency/boundary.sld $(ROOT_DIR)/tests/concurrency/test_boundary.scm runtime/concurrency/epoch.scm lib/ulisp/concurrency/epoch.sld $(ROOT_DIR)/tests/concurrency/test_epoch.scm runtime/concurrency/context.scm lib/ulisp/concurrency/context.sld $(ROOT_DIR)/tests/concurrency/test_context_switch.scm $(ROOT_DIR)/tests/concurrency/test_context_switch_aarch64.scm runtime/concurrency/deque.scm lib/ulisp/concurrency/deque.sld runtime/concurrency/futex.scm lib/ulisp/concurrency/futex.sld $(ROOT_DIR)/tests/concurrency/test_futex.scm runtime/concurrency/registry.scm lib/ulisp/concurrency/registry.sld $(ROOT_DIR)/tests/concurrency/test_registry.scm runtime/concurrency/crash_logger.scm lib/ulisp/concurrency/crash_logger.sld $(ROOT_DIR)/tests/concurrency/test_crash_logger.scm runtime/concurrency/io_uring.scm lib/ulisp/concurrency/io_uring.sld $(ROOT_DIR)/tests/concurrency/test_io_uring.scm runtime/concurrency/io_kqueue.scm lib/ulisp/concurrency/io_kqueue.sld runtime/concurrency/osal.scm lib/ulisp/concurrency/osal.sld $(ROOT_DIR)/tests/concurrency/test_concurrency_osal.scm runtime/concurrency/scheduler.scm lib/ulisp/concurrency/scheduler.sld $(ROOT_DIR)/tests/concurrency/test_scheduler.scm runtime/concurrency/preempt.scm lib/ulisp/concurrency/preempt.sld $(ROOT_DIR)/tests/concurrency/test_preemption.scm runtime/concurrency/eval_adapter.scm lib/ulisp/concurrency/eval_adapter.sld $(ROOT_DIR)/tests/concurrency/test_eval_adapter.scm $(ROOT_DIR)/tests/concurrency/concurrency_harness.scm lib/ulisp/concurrency/passes/pass_split_planes.scm lib/ulisp/concurrency/passes/split_planes.sld $(ROOT_DIR)/tests/concurrency/test_pass_split_planes.scm lib/ulisp/concurrency/passes/pass_check_affine.scm lib/ulisp/concurrency/passes/check_affine.sld $(ROOT_DIR)/tests/concurrency/test_pass_check_affine.scm lib/ulisp/concurrency/passes/pass_fbip.scm lib/ulisp/concurrency/passes/fbip.sld $(ROOT_DIR)/tests/concurrency/test_pass_fbip.scm lib/ulisp/concurrency/passes/pass_inline_hotpath.scm lib/ulisp/concurrency/passes/inline_hotpath.sld $(ROOT_DIR)/tests/concurrency/test_pass_inline_hotpath.scm lib/ulisp/concurrency/passes/pass_inject_safepoints.scm lib/ulisp/concurrency/passes/inject_safepoints.sld $(ROOT_DIR)/tests/concurrency/test_pass_inject_safepoints.scm $(ROOT_DIR)/benchmarks/concurrency/bench_microtasks.scm $(ROOT_DIR)/benchmarks/concurrency/bench_latency_under_gc.scm axiom/equiv/prefilter.scm compiler/module_header.scm driver/c_driver.scm vm/lir_interpreter.scm tests/fuzz_xmm_float_gen.scm tests/test_0cfa_devirt_monomorph.scm tests/test_analyze_diff.scm tests/test_axiom_bv_solver.scm tests/test_axiom_equiv_of_meets.scm tests/test_axiom_kernel.scm tests/test_axiom_prefilter.scm tests/test_axiom_security_check.scm tests/test_axiom_simulation.scm tests/test_axiom_superopt_pipeline.scm tests/test_axiom_typed_lir.scm tests/test_c99_bounds_sanitizer.scm tests/test_c99_e2e_hello.scm tests/test_c99_floating_point.scm tests/test_c99_funcptr_and_switch_cfg.scm tests/test_c99_gnu_ext.scm tests/test_c99_lir_vm_checked.scm tests/test_c99_lua_idioms.scm tests/test_c99_pch_and_opt.scm tests/test_c99_pointers_and_escape.scm tests/test_c99_setjmp_longjmp.scm tests/test_c99_stdarg.scm tests/test_c99_struct_union_layout.scm tests/test_c_ddc_determinism.scm tests/test_elf_static_linker.scm tests/test_general_inliner_fixpoint.scm tests/test_hot_cold_block_splitting.scm tests/test_mix_equation_property.scm tests/test_parallel_move_resolver.scm tests/test_peephole_exhaustive.scm tests/test_sse2_xmm_abi.scm tests/test_verify_text.scm tests/test_emi_and_csmith_diff.scm tests/test_post_pass_checkers.scm tests/test_axiom_audit.scm tests/test_axiom_trace_refinement.scm

test_lint_sexpr:
	@$(PYTHON) tests/test_lint_sexpr.py

test_r7rs_traceability:
	@$(PYTHON) $(ROOT_DIR)/scripts/verify_r7rs_traceability.py

# --- AOT Nanopass Tests ---
test_nanopass: build/compiler_passes.scm
	@mkdir -p build
	cat build/compiler_passes.scm tests/test_nanopass_framework.scm > build/test_nanopass_runner.scm
	@$(RUN_SCHEME) build/test_nanopass_runner.scm
	cat build/compiler_passes.scm tests/test_nanopass_tracer.scm > build/test_nanopass_tracer_runner.scm
	@$(RUN_SCHEME) build/test_nanopass_tracer_runner.scm

docs_nanopass: build/compiler_passes.scm frontend_c/c_lang.scm
	@mkdir -p build docs
	cat build/compiler_passes.scm frontend_c/c_lang.scm tools/generate_nanopass_docs.scm > build/generate_docs_runner.scm
	@$(RUN_SCHEME) build/generate_docs_runner.scm > docs/spec_nanopass.md
	@echo "Generated docs/spec_nanopass.md"

generate_spec_lir: lir/lir_semantics.scm scripts/generate_spec_lir.scm docs/spec_lir.md
	@mkdir -p build docs
	@$(PYTHON) scripts/lint_sexpr.py lir/lir_semantics.scm scripts/generate_spec_lir.scm
	cat lir/lir_semantics.scm scripts/generate_spec_lir.scm > build/generate_spec_lir_runner.scm
	@$(RUN_SCHEME) build/generate_spec_lir_runner.scm > docs/spec_lir.md.tmp
	mv docs/spec_lir.md.tmp docs/spec_lir.md
	@echo "Generated docs/spec_lir.md"

test_passes: build/compiler_passes.scm test_all_passes $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_passes.scm > build/test_passes_runner.scm
	@$(RUN_SCHEME) build/test_passes_runner.scm

NANOPASS_TESTS = tests/passes/test_000_compiler_diagnostics.scm \
                 tests/passes/test_power_assert.scm \
                 tests/passes/test_traceback.scm \
                 tests/passes/test_010_library.scm \
                 tests/passes/test_015_dsl_expander.scm \
                 tests/passes/test_020_macro_expander.scm \
                 tests/passes/test_025_top_level.scm \
                 tests/passes/test_026_desugar_constructors.scm \
                 tests/passes/test_027_desugar_conditionals.scm \
                 tests/passes/test_028_desugar_bindings.scm \
                 tests/passes/test_029_desugar_dynamic.scm \
                 tests/passes/test_030_desugar.scm \
                 tests/passes/test_040_analysis.scm \
                 tests/passes/test_050_cp0.scm \
                 tests/passes/test_060_lvn.scm \
                 tests/passes/test_070_anf.scm \
                 tests/passes/test_080_annotator.scm \
                 tests/passes/test_090_rtyper.scm \
                 tests/passes/test_100_contify.scm \
                 tests/passes/test_110_closure_convert.scm \
                 tests/passes/test_120_alias_escape.scm \
                 tests/passes/test_123_lir_closures.scm \
                 tests/passes/test_124_lir_call_abi.scm \
                 tests/passes/test_125_lir_continuation.scm \
                 tests/passes/test_126_lir_control.scm \
                 tests/passes/test_127_lir_runtime.scm \
                 tests/passes/test_128_lir_branch_fusion.scm \
                 tests/passes/test_129_lir_primitives.scm \
                 tests/passes/test_130_lir.scm \
                 tests/passes/test_131_lir_safepoint.scm \
                 tests/passes/test_132_lir_braun_ssa.scm \
                 tests/passes/test_133_lir_peephole.scm \
                 tests/passes/test_140_backend_x86_64.scm \
                 tests/passes/test_141_backend_x86_gc.scm \
                 tests/passes/test_142_backend_x86_freestanding.scm \
                 tests/passes/test_143_backend_x86_peephole.scm \
                 tests/passes/test_150_backend_aarch64.scm \
                 tests/passes/test_160_backend_c.scm \
                 tests/passes/test_extern_symbols.scm

PASS_COMMON = tests/passes/common.scm

test_all_passes: build/compiler_passes.scm $(PASS_COMMON)
	@echo "=== Running 1:1 Nanopass Unit Tests (Batch Runner for $(words $(NANOPASS_TESTS)) Passes) ==="
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) $(NANOPASS_TESTS) > build/test_all_passes_batch_runner.scm
	@echo "(assert-report)" >> build/test_all_passes_batch_runner.scm
	@$(RUN_SCHEME) build/test_all_passes_batch_runner.scm
	@echo "SUCCESS: All $(words $(NANOPASS_TESTS)) 1:1 Nanopass Unit Tests PASSED!"

test_extern_symbols: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	@cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_extern_symbols.scm > build/runner_$@.scm
	@$(RUN_SCHEME) build/runner_$@.scm

test_power_assert: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	@cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_power_assert.scm > build/runner_$@.scm
	@$(RUN_SCHEME) build/runner_$@.scm

test_traceback: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	@cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_traceback.scm > build/runner_$@.scm
	@$(RUN_SCHEME) build/runner_$@.scm

test_140: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	@cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_140_backend_x86_64.scm > build/runner_$@.scm
	@$(RUN_SCHEME) build/runner_$@.scm

test_143: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	@cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_143_backend_x86_peephole.scm > build/runner_$@.scm
	@$(RUN_SCHEME) build/runner_$@.scm

test_144a: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	@cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_144a_x86_assembler.scm > build/runner_$@.scm
	@$(RUN_SCHEME) build/runner_$@.scm

test_elf64: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	@cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_elf64_builder.scm > build/runner_$@.scm
	@$(RUN_SCHEME) build/runner_$@.scm

test_144: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	@cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_144_backend_x86_elf.scm > build/runner_$@.scm
	@$(RUN_SCHEME) build/runner_$@.scm

test_in_memory_pipeline: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	@cat build/compiler_passes.scm $(PASS_COMMON) tests/test_in_memory_pipeline.scm > build/runner_$@.scm
	@$(RUN_SCHEME) build/runner_$@.scm
	@bash tests/test_in_memory_pipeline.sh

test_library: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_library.scm > build/test_library_runner.scm
	@$(RUN_SCHEME) build/test_library_runner.scm
	$(AS) $(ASFLAGS) build/test_library.s -o build/test_library.o
	$(LD) $(LDFLAGS) build/test_library.o -o build/test_library
	@echo "=== Executing compiled library x86-64 binary ==="
	@res=$$(./build/test_library); echo "Output: $$res"; test "$$res" = "260"
	@echo "SUCCESS: library x86-64 output 260 matches expected!"
	$(CC) $(CFLAGS_JIT) -o build/test_library_c build/test_library.c
	@echo "=== Executing compiled library Portable C binary ==="
	@res_c=$$(./build/test_library_c); echo "Output: $$res_c"; test "$$res_c" = "260"
	@echo "SUCCESS: library C output 260 matches expected!"

test_runtime: $(COMPILER_DEP) build/ulisp_stdlib.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/test_runtime_input.scm
	@cat lib/stdlib_macros.scm tests/test_scheme_runtime.scm >> build/test_runtime_input.scm
	$(ULISP_COMPILER) build/test_runtime_input.scm > build/test_runtime.s
	$(AS) $(ASFLAGS) build/test_runtime.s -o build/test_runtime.o
	$(LD) $(LDFLAGS) build/test_runtime.o build/ulisp_stdlib.o -o build/test_runtime
	./build/test_runtime < /dev/null

test_arena: $(COMPILER_DEP) build/ulisp_stdlib.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/test_arena_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_arena.scm >> build/test_arena_input.scm
	$(ULISP_COMPILER) build/test_arena_input.scm > build/test_arena.s
	$(AS) $(ASFLAGS) build/test_arena.s -o build/test_arena.o
	$(LD) $(LDFLAGS) build/test_arena.o build/ulisp_stdlib.o -o build/test_arena
	./build/test_arena < /dev/null

test_atomic: $(COMPILER_DEP) build/ulisp_stdlib.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/test_atomic_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_atomic.scm >> build/test_atomic_input.scm
	$(ULISP_COMPILER) build/test_atomic_input.scm > build/test_atomic.s
	$(AS) $(ASFLAGS) build/test_atomic.s -o build/test_atomic.o
	$(LD) $(LDFLAGS) build/test_atomic.o build/ulisp_stdlib.o -o build/test_atomic
	./build/test_atomic < /dev/null

test_queue: $(COMPILER_DEP) build/ulisp_stdlib.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/test_queue_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_queue.scm >> build/test_queue_input.scm
	$(ULISP_COMPILER) build/test_queue_input.scm > build/test_queue.s
	$(AS) $(ASFLAGS) build/test_queue.s -o build/test_queue.o
	$(LD) $(LDFLAGS) build/test_queue.o build/ulisp_stdlib.o -o build/test_queue
	./build/test_queue < /dev/null

test_channel: $(COMPILER_DEP) build/ulisp_stdlib.o build/futex.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t)" > build/test_channel_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_channel.scm >> build/test_channel_input.scm
	$(ULISP_COMPILER) build/test_channel_input.scm > build/test_channel.s
	$(AS) $(ASFLAGS) build/test_channel.s -o build/test_channel.o
	$(LD) $(LDFLAGS) build/test_channel.o build/ulisp_stdlib.o build/futex.o -o build/test_channel
	./build/test_channel < /dev/null

test_boundary: $(COMPILER_DEP) build/ulisp_stdlib.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t)" > build/test_boundary_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_boundary.scm >> build/test_boundary_input.scm
	$(ULISP_COMPILER) build/test_boundary_input.scm > build/test_boundary.s
	$(AS) $(ASFLAGS) build/test_boundary.s -o build/test_boundary.o
	$(LD) $(LDFLAGS) build/test_boundary.o build/ulisp_stdlib.o -o build/test_boundary
	./build/test_boundary < /dev/null

test_epoch: $(COMPILER_DEP) build/ulisp_stdlib.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t)" > build/test_epoch_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_epoch.scm >> build/test_epoch_input.scm
	$(ULISP_COMPILER) build/test_epoch_input.scm > build/test_epoch.s
	$(AS) $(ASFLAGS) build/test_epoch.s -o build/test_epoch.o
	$(LD) $(LDFLAGS) build/test_epoch.o build/ulisp_stdlib.o -o build/test_epoch
	./build/test_epoch < /dev/null

define ASSEMBLE_S_TO_O
	@if [ "$(BOOTSTRAP_HOST_TOOLS)" != "1" ] && { [ "$(USE_BUILTIN_TOOLS)" = "1" ] || [ "$(BOOTSTRAP_PURE)" = "1" ]; } && [ -x "$(ULISP_BOOT)" ]; then \
		env ULISP_GC_PROFILE=compiler ./$(ULISP_BOOT) --as --64 $(1) -o $(2); \
	else \
		$(AS) $(ASFLAGS) $(1) -o $(2); \
	fi
endef

build/context.o: runtime/concurrency/context.s
	@mkdir -p build
	$(call ASSEMBLE_S_TO_O,runtime/concurrency/context.s,build/context.o)

build/context_aarch64.o: runtime/concurrency/context_aarch64.s
	@mkdir -p build
	$(CROSS_AS_AARCH64) -march=armv8.1-a runtime/concurrency/context_aarch64.s -o build/context_aarch64.o

build/thread.o: runtime/concurrency/thread.s
	@mkdir -p build
	$(call ASSEMBLE_S_TO_O,runtime/concurrency/thread.s,build/thread.o)

build/futex.o: runtime/concurrency/futex.s
	@mkdir -p build
	$(call ASSEMBLE_S_TO_O,runtime/concurrency/futex.s,build/futex.o)

build/io_uring.o: runtime/concurrency/io_uring.s
	@mkdir -p build
	$(call ASSEMBLE_S_TO_O,runtime/concurrency/io_uring.s,build/io_uring.o)

test_context_switch: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/test_context_switch_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_context_switch.scm >> build/test_context_switch_input.scm
	$(ULISP_COMPILER) build/test_context_switch_input.scm > build/test_context_switch.s
	$(AS) $(ASFLAGS) build/test_context_switch.s -o build/test_context_switch.o
	$(LD) $(LDFLAGS) build/test_context_switch.o build/ulisp_stdlib.o build/context.o -o build/test_context_switch
	./build/test_context_switch < /dev/null

test_context_switch_aarch64: compiler.scm build/context_aarch64.o build/ulisp_stdlib_aarch64.o
	@mkdir -p build
	@echo "=== Compiling AArch64 Native Context Switch Test Suite (#692) ==="
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/test_context_switch_aarch64_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_context_switch_aarch64.scm >> build/test_context_switch_aarch64_input.scm
	cd $(ROOT_DIR) && $(RUN_SCHEME) ulisp/compiler.scm --target=aarch64 < ulisp/build/test_context_switch_aarch64_input.scm > ulisp/build/test_context_switch_aarch64.s
	$(CROSS_AS_AARCH64) -march=armv8.1-a build/test_context_switch_aarch64.s -o build/test_context_switch_aarch64.o
	$(CROSS_LD_AARCH64) -static build/test_context_switch_aarch64.o build/ulisp_stdlib_aarch64.o build/context_aarch64.o -o build/test_context_switch_aarch64
	@echo "=== Running AArch64 Native Context Switch Test Suite under QEMU ==="
	$(QEMU_AARCH64) ./build/test_context_switch_aarch64

test_scheduler: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t)" > build/test_scheduler_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_scheduler.scm >> build/test_scheduler_input.scm
	$(ULISP_COMPILER) build/test_scheduler_input.scm > build/test_scheduler.s
	$(AS) $(ASFLAGS) build/test_scheduler.s -o build/test_scheduler.o
	$(LD) $(LDFLAGS) build/test_scheduler.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/test_scheduler
	./build/test_scheduler < /dev/null

test_multithread_scheduler: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t)" > build/test_multithread_scheduler_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_multithread_scheduler.scm >> build/test_multithread_scheduler_input.scm
	$(ULISP_COMPILER) build/test_multithread_scheduler_input.scm > build/test_multithread_scheduler.s
	$(AS) $(ASFLAGS) build/test_multithread_scheduler.s -o build/test_multithread_scheduler.o
	$(LD) $(LDFLAGS) build/test_multithread_scheduler.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/test_multithread_scheduler
	./build/test_multithread_scheduler < /dev/null

test_links_monitors: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t)" > build/test_links_monitors_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_links_monitors.scm >> build/test_links_monitors_input.scm
	$(ULISP_COMPILER) build/test_links_monitors_input.scm > build/test_links_monitors.s
	$(AS) $(ASFLAGS) build/test_links_monitors.s -o build/test_links_monitors.o
	$(LD) $(LDFLAGS) build/test_links_monitors.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/test_links_monitors
	./build/test_links_monitors < /dev/null

test_task_mailbox: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t)" > build/test_task_mailbox_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_task_mailbox.scm >> build/test_task_mailbox_input.scm
	$(ULISP_COMPILER) build/test_task_mailbox_input.scm > build/test_task_mailbox.s
	$(AS) $(ASFLAGS) build/test_task_mailbox.s -o build/test_task_mailbox.o
	$(LD) $(LDFLAGS) build/test_task_mailbox.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/test_task_mailbox
	./build/test_task_mailbox < /dev/null

test_let_it_crash: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t)" > build/test_let_it_crash_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_let_it_crash.scm >> build/test_let_it_crash_input.scm
	$(ULISP_COMPILER) build/test_let_it_crash_input.scm > build/test_let_it_crash.s
	$(AS) $(ASFLAGS) build/test_let_it_crash.s -o build/test_let_it_crash.o
	$(LD) $(LDFLAGS) build/test_let_it_crash.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/test_let_it_crash
	./build/test_let_it_crash < /dev/null

test_supervisor: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t)" > build/test_supervisor_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_supervisor.scm >> build/test_supervisor_input.scm
	$(ULISP_COMPILER) build/test_supervisor_input.scm > build/test_supervisor.s
	$(AS) $(ASFLAGS) build/test_supervisor.s -o build/test_supervisor.o
	$(LD) $(LDFLAGS) build/test_supervisor.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/test_supervisor
	./build/test_supervisor < /dev/null

test_futex: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/test_futex_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_futex.scm >> build/test_futex_input.scm
	$(ULISP_COMPILER) build/test_futex_input.scm > build/test_futex.s
	$(AS) $(ASFLAGS) build/test_futex.s -o build/test_futex.o
	$(LD) $(LDFLAGS) build/test_futex.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/test_futex
	./build/test_futex < /dev/null

test_registry: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t)" > build/test_registry_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_registry.scm >> build/test_registry_input.scm
	$(ULISP_COMPILER) build/test_registry_input.scm > build/test_registry.s
	$(AS) $(ASFLAGS) build/test_registry.s -o build/test_registry.o
	$(LD) $(LDFLAGS) build/test_registry.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/test_registry
	./build/test_registry < /dev/null

test_crash_logger: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t)" > build/test_crash_logger_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_crash_logger.scm >> build/test_crash_logger_input.scm
	$(ULISP_COMPILER) build/test_crash_logger_input.scm > build/test_crash_logger.s
	$(AS) $(ASFLAGS) build/test_crash_logger.s -o build/test_crash_logger.o
	$(LD) $(LDFLAGS) build/test_crash_logger.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/test_crash_logger
	./build/test_crash_logger < /dev/null

test_io_uring: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o build/io_uring.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t)" > build/test_io_uring_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_io_uring.scm >> build/test_io_uring_input.scm
	$(ULISP_COMPILER) build/test_io_uring_input.scm > build/test_io_uring.s
	$(AS) $(ASFLAGS) build/test_io_uring.s -o build/test_io_uring.o
	$(LD) $(LDFLAGS) build/test_io_uring.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o build/io_uring.o -o build/test_io_uring
	./build/test_io_uring < /dev/null

test_concurrency_osal: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o build/io_uring.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/test_concurrency_osal_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_concurrency_osal.scm >> build/test_concurrency_osal_input.scm
	$(ULISP_COMPILER) build/test_concurrency_osal_input.scm > build/test_concurrency_osal.s
	$(AS) $(ASFLAGS) build/test_concurrency_osal.s -o build/test_concurrency_osal.o
	$(LD) $(LDFLAGS) build/test_concurrency_osal.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o build/io_uring.o -o build/test_concurrency_osal
	./build/test_concurrency_osal < /dev/null

test_preemption: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t)" > build/test_preemption_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_preemption.scm >> build/test_preemption_input.scm
	$(ULISP_COMPILER) build/test_preemption_input.scm > build/test_preemption.s
	$(AS) $(ASFLAGS) build/test_preemption.s -o build/test_preemption.o
	$(LD) $(LDFLAGS) build/test_preemption.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/test_preemption
	./build/test_preemption < /dev/null

test_eval_adapter: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t)" > build/test_eval_adapter_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/test_eval_adapter.scm >> build/test_eval_adapter_input.scm
	$(ULISP_COMPILER) build/test_eval_adapter_input.scm > build/test_eval_adapter.s
	$(AS) $(ASFLAGS) build/test_eval_adapter.s -o build/test_eval_adapter.o
	$(LD) $(LDFLAGS) build/test_eval_adapter.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/test_eval_adapter
	./build/test_eval_adapter < /dev/null

test_concurrency_harness: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/test_concurrency_harness_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/tests/concurrency/concurrency_harness.scm >> build/test_concurrency_harness_input.scm
	$(ULISP_COMPILER) build/test_concurrency_harness_input.scm > build/test_concurrency_harness.s
	$(AS) $(ASFLAGS) build/test_concurrency_harness.s -o build/test_concurrency_harness.o
	$(LD) $(LDFLAGS) build/test_concurrency_harness.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/test_concurrency_harness
	./build/test_concurrency_harness < /dev/null

test_concurrency: test_multithread_scheduler test_let_it_crash test_supervisor test_scheduler test_links_monitors test_task_mailbox test_preemption test_concurrency_osal test_concurrency_harness

test_concurrency_ci: test_concurrency

test_concurrency_stress: test_concurrency
	@echo "=== [Stress Gate] Running 10-Iteration Multithreaded & Supervisor Concurrency Stress (#799) ==="
	@for i in $$(seq 1 10); do \
		echo "--- Stress Iteration $$i / 10 ---"; \
		./build/test_multithread_scheduler < /dev/null || exit 1; \
		./build/test_supervisor < /dev/null || exit 1; \
	done
	@echo "[PASS] 10-Iteration Concurrency Stress Testing Completed with 0 Failures (#799)"

bench_microtasks: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/bench_microtasks_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/benchmarks/concurrency/bench_microtasks.scm >> build/bench_microtasks_input.scm
	$(ULISP_COMPILER) build/bench_microtasks_input.scm > build/bench_microtasks.s
	$(AS) $(ASFLAGS) build/bench_microtasks.s -o build/bench_microtasks.o
	$(LD) $(LDFLAGS) build/bench_microtasks.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/bench_microtasks
	./build/bench_microtasks < /dev/null

bench_latency_under_gc: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p build
	@echo "(!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/bench_latency_under_gc_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/benchmarks/concurrency/bench_latency_under_gc.scm >> build/bench_latency_under_gc_input.scm
	$(ULISP_COMPILER) build/bench_latency_under_gc_input.scm > build/bench_latency_under_gc.s
	$(AS) $(ASFLAGS) build/bench_latency_under_gc.s -o build/bench_latency_under_gc.o
	$(LD) $(LDFLAGS) build/bench_latency_under_gc.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/bench_latency_under_gc
	./build/bench_latency_under_gc < /dev/null

bench_concurrency: bench_microtasks bench_latency_under_gc

bench_scaling: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/bench_microtasks_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/benchmarks/concurrency/bench_microtasks.scm >> build/bench_microtasks_input.scm
	$(ULISP_COMPILER) build/bench_microtasks_input.scm > build/bench_microtasks.s
	$(AS) $(ASFLAGS) build/bench_microtasks.s -o build/bench_microtasks.o
	$(LD) $(LDFLAGS) build/bench_microtasks.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/bench_microtasks
	ULISP_BENCH_SCALING=1 ./build/bench_microtasks < /dev/null

bench_concurrency_gate: $(COMPILER_DEP) build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o
	@mkdir -p $(ROOT_DIR)/build
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/bench_microtasks_input.scm
	@cat lib/stdlib_macros.scm $(ROOT_DIR)/benchmarks/concurrency/bench_microtasks.scm >> build/bench_microtasks_input.scm
	$(ULISP_COMPILER) build/bench_microtasks_input.scm > build/bench_microtasks.s
	$(AS) $(ASFLAGS) build/bench_microtasks.s -o build/bench_microtasks.o
	$(LD) $(LDFLAGS) build/bench_microtasks.o build/ulisp_stdlib.o build/context.o build/thread.o build/futex.o -o build/bench_microtasks
	ULISP_BENCH_JSON_OUT=$(ROOT_DIR)/build/current_concurrency.json ./build/bench_microtasks < /dev/null
	$(PYTHON) $(ROOT_DIR)/scripts/verify_concurrency_regression.py \
		--current $(ROOT_DIR)/build/current_concurrency.json \
		--baseline $(ROOT_DIR)/docs/benchmarks/baseline_concurrency.json

test_lvn: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_lvn.scm > build/test_lvn_runner.scm
	@$(RUN_SCHEME) build/test_lvn_runner.scm

test_annotator: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_annotator.scm > build/test_annotator_runner.scm
	@$(RUN_SCHEME) build/test_annotator_runner.scm

test_rtyper: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_rtyper.scm > build/test_rtyper_runner.scm
	@$(RUN_SCHEME) build/test_rtyper_runner.scm

test_stackmap: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_stackmap.scm > build/test_stackmap_runner.scm
	@$(RUN_SCHEME) build/test_stackmap_runner.scm

test_contify: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_contify.scm > build/test_contify_runner.scm
	@$(RUN_SCHEME) build/test_contify_runner.scm

test_alias_escape: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_alias_escape.scm > build/test_alias_escape_runner.scm
	@$(RUN_SCHEME) build/test_alias_escape_runner.scm

test_toplevel: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_toplevel_direct_call.scm > build/test_toplevel_runner.scm
	@$(RUN_SCHEME) build/test_toplevel_runner.scm

test_loop_reg: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_loop_register_allocation.scm > build/test_loop_reg_runner.scm
	@$(RUN_SCHEME) build/test_loop_reg_runner.scm
	$(AS) $(ASFLAGS) build/test_loop_reg.s -o build/test_loop_reg.o
	$(LD) $(LDFLAGS) build/test_loop_reg.o -o build/test_loop_reg
	@echo "=== Executing compiled loop_sum binary (1,000,000 iters) ==="
	@res=$$(./build/test_loop_reg); echo "Output: $$res"; test "$$res" = "499999500000"
	@echo "SUCCESS: loop_sum output 499999500000 matches expected exactly!"

test_branch_fusion: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_branch_fusion.scm > build/test_branch_fusion_runner.scm
	@$(RUN_SCHEME) build/test_branch_fusion_runner.scm
	$(AS) $(ASFLAGS) build/test_predicates_fusion.s -o build/test_predicates_fusion.o
	$(LD) $(LDFLAGS) build/test_predicates_fusion.o -o build/test_predicates_fusion
	@echo "=== Executing compiled predicates fusion binary ==="
	@res=$$(./build/test_predicates_fusion); echo "Output: $$res"; test "$$res" = "255"
	@echo "SUCCESS: branch fusion predicates output 255 (1+2+4+8+16+32+64+128) matches expected!"

test_inplace_shuffle: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_inplace_shuffle.scm > build/test_inplace_shuffle_runner.scm
	@$(RUN_SCHEME) build/test_inplace_shuffle_runner.scm
	$(AS) $(ASFLAGS) build/test_inplace_shuffle.s -o build/test_inplace_shuffle.o
	$(LD) $(LDFLAGS) build/test_inplace_shuffle.o -o build/test_inplace_shuffle
	@echo "=== Executing compiled inplace shuffle loop_sum binary ==="
	@res=$$(./build/test_inplace_shuffle); echo "Output: $$res"; test "$$res" = "499999500000"
	@echo "SUCCESS: inplace shuffle loop_sum output 499999500000 matches expected exactly!"
	$(AS) $(ASFLAGS) build/test_swap_loop.s -o build/test_swap_loop.o
	$(LD) $(LDFLAGS) build/test_swap_loop.o -o build/test_swap_loop
	@echo "=== Executing compiled swap_loop binary ==="
	@res=$$(./build/test_swap_loop); echo "Output: $$res"; test "$$res" = "10"
	@echo "SUCCESS: swap_loop output 10 (swap 10 20 -> 20 10 -> returns b=10) matches expected exactly!"
	$(AS) $(ASFLAGS) build/test_countdown.s -o build/test_countdown.o
	$(LD) $(LDFLAGS) build/test_countdown.o -o build/test_countdown
	@echo "=== Executing compiled countdown binary ==="
	@res=$$(./build/test_countdown); echo "Output: $$res"; test "$$res" = "5050"
	@echo "SUCCESS: countdown sum(1..100) output 5050 matches expected exactly!"

test_lir: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/passes/test_lir.scm > build/test_lir_runner.scm
	@$(RUN_SCHEME) build/test_lir_runner.scm

test_lir_suite: compiler.scm
	@bash test_lir.sh

test_backend: compiler.scm
	@bash test_backend.sh

test_differential_elf: build/ulisp-modular
	@bash tests/test_differential_elf.sh

test_builtin_as: build/ulisp-modular build/ulisp_stdlib.o
	@bash tests/test_builtin_as.sh

test_builtin_ld: build/scheme-stage1 build/ulisp_stdlib.o
	@bash tests/test_builtin_ld.sh

test_elf_static_linker: build/compiler_passes.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm build/c_driver_runner.scm tests/test_elf_static_linker.scm tests/test_elf_static_linker.sh
	@mkdir -p build/test_elf_static_linker
	$(call LINT_SEXPR_CHECK,backend/elf64_builder.scm backend/144_backend_x86_elf.scm compiler/driver.scm driver/c_driver.scm tests/test_elf_static_linker.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_elf_static_linker.scm > build/test_elf_static_linker_runner.scm
	@$(RUN_SCHEME) build/test_elf_static_linker_runner.scm
	@USE_GOSH="$(USE_GOSH)" bash tests/test_elf_static_linker.sh

test_onestep_compile: build/scheme-stage1 build/ulisp_stdlib.o
	@bash tests/test_onestep_compile.sh

# --- Minimal DWARF Debug Info Verification (Issue #619) ---
test-debug test_dwarf_debug: build/ulisp-modular
	@bash tests/test_dwarf_debug.sh

test_hierarchical: test_lir_suite test_backend
	@echo "=== All Hierarchical LIR Tests Passed ==="

test_aarch64: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_backend_aarch64.scm > build/test_aarch64_runner.scm
	@$(RUN_SCHEME) build/test_aarch64_runner.scm

test_aarch64_env:
	@CROSS_AS_AARCH64="$(CROSS_AS_AARCH64)" \
	 CROSS_LD_AARCH64="$(CROSS_LD_AARCH64)" \
	 CROSS_CC_AARCH64="$(CROSS_CC_AARCH64)" \
	 QEMU_AARCH64="$(QEMU_AARCH64)" \
	 bash scripts/test_aarch64_env.sh

test_aarch64_qemu: compiler build/ulisp_stdlib_aarch64.o test_context_switch_aarch64
	@CROSS_AS_AARCH64="$(CROSS_AS_AARCH64)" \
	 CROSS_LD_AARCH64="$(CROSS_LD_AARCH64)" \
	 QEMU_AARCH64="$(QEMU_AARCH64)" \
	 bash scripts/test_aarch64_qemu_regression.sh

test-aarch64-qemu: test_aarch64_qemu

test_wine_env:
	@CROSS_CC_WIN64="$(CROSS_CC_WIN64)" \
	 CROSS_AS_WIN64="$(CROSS_AS_WIN64)" \
	 CROSS_LD_WIN64="$(CROSS_LD_WIN64)" \
	 WINE64="$(WINE64)" \
	 bash scripts/test_wine_env.sh

test-wine-env: test_wine_env

test_verifier: build/compiler_passes.scm test_lir_verifier
	@mkdir -p build
	cat build/compiler_passes.scm tests/test_verifier.scm > build/test_verifier_runner.scm
	@$(RUN_SCHEME) build/test_verifier_runner.scm

test_lir_verifier: build/compiler_passes.scm
	@mkdir -p build
	cat build/compiler_passes.scm tests/test_lir_verifier.scm > build/test_lir_verifier_runner.scm
	@$(RUN_SCHEME) build/test_lir_verifier_runner.scm

test_pass_manager: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_pass_manager.scm > build/test_pass_manager_runner.scm
	@$(RUN_SCHEME) build/test_pass_manager_runner.scm

test_pass_manager_cache_invalidation: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_pass_manager_cache_invalidation.scm > build/test_pass_manager_cache_invalidation_runner.scm
	@$(RUN_SCHEME) build/test_pass_manager_cache_invalidation_runner.scm

test_pass_split_planes: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) lib/ulisp/concurrency/passes/pass_split_planes.scm $(ROOT_DIR)/tests/concurrency/test_pass_split_planes.scm > build/test_pass_split_planes_runner.scm
	@$(RUN_SCHEME) build/test_pass_split_planes_runner.scm

test_pass_check_affine: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) lib/ulisp/concurrency/passes/pass_split_planes.scm lib/ulisp/concurrency/passes/pass_check_affine.scm $(ROOT_DIR)/tests/concurrency/test_pass_check_affine.scm > build/test_pass_check_affine_runner.scm
	@$(RUN_SCHEME) build/test_pass_check_affine_runner.scm

test_pass_fbip: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) lib/ulisp/concurrency/passes/pass_split_planes.scm lib/ulisp/concurrency/passes/pass_check_affine.scm lib/ulisp/concurrency/passes/pass_fbip.scm $(ROOT_DIR)/tests/concurrency/test_pass_fbip.scm > build/test_pass_fbip_runner.scm
	@$(RUN_SCHEME) build/test_pass_fbip_runner.scm

test_pass_inline_hotpath: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) lib/ulisp/concurrency/passes/pass_split_planes.scm lib/ulisp/concurrency/passes/pass_check_affine.scm lib/ulisp/concurrency/passes/pass_fbip.scm lib/ulisp/concurrency/passes/pass_inline_hotpath.scm lib/ulisp/concurrency/passes/pass_inject_safepoints.scm $(ROOT_DIR)/tests/concurrency/test_pass_inline_hotpath.scm > build/test_pass_inline_hotpath_runner.scm
	@$(RUN_SCHEME) build/test_pass_inline_hotpath_runner.scm

test_pass_inject_safepoints: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) lib/ulisp/concurrency/passes/pass_split_planes.scm lib/ulisp/concurrency/passes/pass_check_affine.scm lib/ulisp/concurrency/passes/pass_fbip.scm lib/ulisp/concurrency/passes/pass_inline_hotpath.scm lib/ulisp/concurrency/passes/pass_inject_safepoints.scm $(ROOT_DIR)/tests/concurrency/test_pass_inject_safepoints.scm > build/test_pass_inject_safepoints_runner.scm
	@$(RUN_SCHEME) build/test_pass_inject_safepoints_runner.scm

test_profiler: compiler.scm
	@bash tests/test_pass_profiler.sh

test_dataflow: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_dataflow.scm > build/test_dataflow_runner.scm
	@$(RUN_SCHEME) build/test_dataflow_runner.scm

test_scope: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_scope.scm > build/test_scope_runner.scm
	@$(RUN_SCHEME) build/test_scope_runner.scm

test_scope_and_binding: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_scope_and_binding.scm > build/test_scope_and_binding_runner.scm
	@$(RUN_SCHEME) build/test_scope_and_binding_runner.scm

test_include_source_loc: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_include_source_loc.scm > build/test_include_source_loc_runner.scm
	@$(RUN_SCHEME) build/test_include_source_loc_runner.scm

test_nanopass_source_span: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_nanopass_source_span.scm > build/test_nanopass_source_span_runner.scm
	@$(RUN_SCHEME) build/test_nanopass_source_span_runner.scm

test_diagnostic_reporter: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_diagnostic_reporter.scm > build/test_diagnostic_reporter_runner.scm
	@$(RUN_SCHEME) build/test_diagnostic_reporter_runner.scm

test_eval_in_language: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_eval_in_language.scm > build/test_eval_in_language_runner.scm
	@$(RUN_SCHEME) build/test_eval_in_language_runner.scm

test_stage_dict: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_stage_dict.scm > build/test_stage_dict_runner.scm
	@$(RUN_SCHEME) build/test_stage_dict_runner.scm

test_psds_provenance: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_psds_provenance.scm > build/test_psds_provenance_runner.scm
	@$(RUN_SCHEME) build/test_psds_provenance_runner.scm

test_eval_in_stage: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_eval_in_stage.scm > build/test_eval_in_stage_runner.scm
	@$(RUN_SCHEME) build/test_eval_in_stage_runner.scm

test_single_source_oracle: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_single_source_oracle.scm > build/test_single_source_oracle_runner.scm
	@$(RUN_SCHEME) build/test_single_source_oracle_runner.scm

test_bta_lattice: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_bta_lattice.scm > build/test_bta_lattice_runner.scm
	@$(RUN_SCHEME) build/test_bta_lattice_runner.scm

test_speculative_trap_demotion: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_speculative_trap_demotion.scm > build/test_speculative_trap_demotion_runner.scm
	@$(RUN_SCHEME) build/test_speculative_trap_demotion_runner.scm

test_csp_boundary_validator: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_csp_boundary_validator.scm > build/test_csp_boundary_validator_runner.scm
	@$(RUN_SCHEME) build/test_csp_boundary_validator_runner.scm

test_specialization_widening: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_specialization_widening.scm > build/test_specialization_widening_runner.scm
	@$(RUN_SCHEME) build/test_specialization_widening_runner.scm

test_nanopass_stagepoly_lang: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_nanopass_stagepoly_lang.scm > build/test_nanopass_stagepoly_lang_runner.scm
	@$(RUN_SCHEME) build/test_nanopass_stagepoly_lang_runner.scm

test_stage_poly_lower: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_stage_poly_lower.scm > build/test_stage_poly_lower_runner.scm
	@$(RUN_SCHEME) build/test_stage_poly_lower_runner.scm

test_grammar_conformance_assertion: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_grammar_conformance_assertion.scm > build/test_grammar_conformance_assertion_runner.scm
	@$(RUN_SCHEME) build/test_grammar_conformance_assertion_runner.scm

test_stage_oracle: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_stage_oracle.scm > build/test_stage_oracle_runner.scm
	@$(RUN_SCHEME) build/test_stage_oracle_runner.scm

test_self_dast_smoke: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm peg/fuzzer.scm tests/shrinker.scm tests/test_self_dast.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,peg/fuzzer.scm tests/shrinker.scm tests/test_self_dast.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm peg/fuzzer.scm tests/shrinker.scm tests/test_self_dast.scm > build/test_self_dast_runner.scm
	@$(RUN_SCHEME) build/test_self_dast_runner.scm

fuzz_self_dast_deep: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm peg/fuzzer.scm tests/shrinker.scm tests/test_self_dast.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,peg/fuzzer.scm tests/shrinker.scm tests/test_self_dast.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm peg/fuzzer.scm tests/shrinker.scm tests/test_self_dast.scm > build/test_self_dast_runner.scm
	@ULISP_DAST_DEEP=1 $(RUN_SCHEME) build/test_self_dast_runner.scm

test_residual_contification: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_residual_contification.scm > build/test_residual_contification_runner.scm
	@$(RUN_SCHEME) build/test_residual_contification_runner.scm

test_freeze_graph_rodata: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_freeze_graph_rodata.scm > build/test_freeze_graph_rodata_runner.scm
	@$(RUN_SCHEME) build/test_freeze_graph_rodata_runner.scm

test_dataplane_tag_stripping: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_dataplane_tag_stripping.scm > build/test_dataplane_tag_stripping_runner.scm
	@$(RUN_SCHEME) build/test_dataplane_tag_stripping_runner.scm

test_futamura_projection: build/compiler_passes.scm $(PASS_COMMON) $(PEG_SOURCES)
	@mkdir -p build build/test_emit_scm
	cat build/compiler_passes.scm $(PASS_COMMON) $(PEG_SOURCES) tests/test_futamura_projection.scm > build/test_futamura_projection_runner.scm
	@$(RUN_SCHEME) build/test_futamura_projection_runner.scm

test_case_a_compositional_eval: build/compiler_passes.scm vm/lir_interpreter.scm workbench/scheme_interp.scm $(PASS_COMMON)
	@rm -rf build/tmp_case_a_*
	@mkdir -p build build/tmp_case_a_sbi_cache
	cat build/compiler_passes.scm vm/lir_interpreter.scm workbench/scheme_interp.scm $(PASS_COMMON) tests/test_case_a_compositional_eval.scm > build/test_case_a_compositional_eval_runner.scm
	@$(RUN_SCHEME) build/test_case_a_compositional_eval_runner.scm
	@rm -rf build/tmp_case_a_*

test_case_b_meta_tracing_jit_eval: build/compiler_passes.scm vm/lir_interpreter.scm jit/core/delimcc.scm jit/tracer/tracer.scm jit/core/annotations.scm jit/tracer/auto_instrument.scm jit/optimizer/pe.scm jit/optimizer/virtuals.scm jit/runtime/deopt.scm jit/runtime/jit_buffer.scm jit/bridge/to_lir.scm workbench/scheme_interp.scm jit/case_b_eval.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm vm/lir_interpreter.scm jit/core/delimcc.scm jit/tracer/tracer.scm jit/core/annotations.scm jit/tracer/auto_instrument.scm jit/optimizer/pe.scm jit/optimizer/virtuals.scm jit/runtime/deopt.scm jit/runtime/jit_buffer.scm jit/bridge/to_lir.scm workbench/scheme_interp.scm jit/case_b_eval.scm $(PASS_COMMON) tests/test_case_b_meta_tracing_jit_eval.scm > build/test_case_b_meta_tracing_jit_eval_runner.scm
	@$(RUN_SCHEME) build/test_case_b_meta_tracing_jit_eval_runner.scm

test_case_c_offline_futamura_cogen: build/compiler_passes.scm vm/lir_interpreter.scm jit/core/delimcc.scm jit/tracer/tracer.scm jit/core/annotations.scm jit/tracer/auto_instrument.scm jit/optimizer/pe.scm jit/optimizer/virtuals.scm jit/runtime/deopt.scm jit/runtime/jit_buffer.scm jit/bridge/to_lir.scm workbench/scheme_interp.scm jit/case_b_eval.scm $(PASS_COMMON) bin/ulisp-cogen
	@mkdir -p build
	cat build/compiler_passes.scm vm/lir_interpreter.scm jit/core/delimcc.scm jit/tracer/tracer.scm jit/core/annotations.scm jit/tracer/auto_instrument.scm jit/optimizer/pe.scm jit/optimizer/virtuals.scm jit/runtime/deopt.scm jit/runtime/jit_buffer.scm jit/bridge/to_lir.scm workbench/scheme_interp.scm jit/case_b_eval.scm $(PASS_COMMON) tests/test_case_c_offline_futamura_cogen.scm > build/test_case_c_offline_futamura_cogen_runner.scm
	@$(RUN_SCHEME) build/test_case_c_offline_futamura_cogen_runner.scm
	@echo "--- E2E Direct Cogen Self-Regeneration Cycle (--cogen -> Scheme Compiler CLI) ---"
	cp $(ROOT_DIR)/tools/grammars/scheme_s_expr.peg build/tmp_scheme_s_expr.peg
	./bin/ulisp-cogen --interpreter workbench/scheme_interp.scm --grammar build/tmp_scheme_s_expr.peg --output build/test_scheme_cogen_cli --runtime-model tagging
	./build/test_scheme_cogen_cli --help > /dev/null
	printf "(let ((a (+ 10 5))) (* a 2))\n" > build/tmp_scheme_cogen_input.scm
	./build/test_scheme_cogen_cli build/tmp_scheme_cogen_input.scm -o build/tmp_scheme_cogen_out.bin > /dev/null
	@rm -f build/tmp_scheme_s_expr.peg build/test_scheme_cogen_cli build/tmp_scheme_cogen_input.scm build/tmp_scheme_cogen_out.bin

test_quadruple_futamura_oracle: build/compiler_passes.scm vm/lir_interpreter.scm jit/core/delimcc.scm jit/tracer/tracer.scm jit/core/annotations.scm jit/tracer/auto_instrument.scm jit/optimizer/pe.scm jit/optimizer/virtuals.scm jit/runtime/deopt.scm jit/runtime/jit_buffer.scm jit/bridge/to_lir.scm workbench/scheme_interp.scm jit/case_b_eval.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm vm/lir_interpreter.scm jit/core/delimcc.scm jit/tracer/tracer.scm jit/core/annotations.scm jit/tracer/auto_instrument.scm jit/optimizer/pe.scm jit/optimizer/virtuals.scm jit/runtime/deopt.scm jit/runtime/jit_buffer.scm jit/bridge/to_lir.scm workbench/scheme_interp.scm jit/case_b_eval.scm $(PASS_COMMON) tests/test_quadruple_futamura_oracle.scm > build/test_quadruple_futamura_oracle_runner.scm
	@$(RUN_SCHEME) build/test_quadruple_futamura_oracle_runner.scm

test_futamura_triad_security: build/compiler_passes.scm vm/lir_interpreter.scm jit/core/delimcc.scm jit/tracer/tracer.scm jit/core/annotations.scm jit/tracer/auto_instrument.scm jit/optimizer/pe.scm jit/optimizer/virtuals.scm jit/runtime/deopt.scm jit/runtime/jit_buffer.scm jit/bridge/to_lir.scm workbench/scheme_interp.scm jit/case_b_eval.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm vm/lir_interpreter.scm jit/core/delimcc.scm jit/tracer/tracer.scm jit/core/annotations.scm jit/tracer/auto_instrument.scm jit/optimizer/pe.scm jit/optimizer/virtuals.scm jit/runtime/deopt.scm jit/runtime/jit_buffer.scm jit/bridge/to_lir.scm workbench/scheme_interp.scm jit/case_b_eval.scm $(PASS_COMMON) tests/test_futamura_triad_security.scm > build/test_futamura_triad_security_runner.scm
	@$(RUN_SCHEME) build/test_futamura_triad_security_runner.scm

test_compile_and_go_interp: lib/bytevector.scm build/compiler_passes.scm vm/lir_interpreter.scm jit/runtime/deopt.scm jit/runtime/jit_buffer.scm driver/compile_and_go.scm $(PASS_COMMON)
	@mkdir -p build
	cat lib/bytevector.scm build/compiler_passes.scm vm/lir_interpreter.scm jit/runtime/deopt.scm jit/runtime/jit_buffer.scm driver/compile_and_go.scm $(PASS_COMMON) tests/test_compile_and_go_interp.scm > build/test_compile_and_go_interp_runner.scm
	@$(RUN_SCHEME) build/test_compile_and_go_interp_runner.scm

test_workbench_frame: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_workbench_frame.scm > build/test_workbench_frame_runner.scm
	@$(RUN_SCHEME) build/test_workbench_frame_runner.scm

test_workbench_tagging: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_workbench_tagging.scm > build/test_workbench_tagging_runner.scm
	@$(RUN_SCHEME) build/test_workbench_tagging_runner.scm

test_scheme_subset_interp: build/compiler_passes.scm workbench/scheme_interp.scm $(PEG_SOURCES) $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm workbench/scheme_interp.scm $(PEG_SOURCES) $(PASS_COMMON) tests/test_scheme_subset_interp.scm > build/test_scheme_subset_interp_runner.scm
	@$(RUN_SCHEME) build/test_scheme_subset_interp_runner.scm

test_workbench_cogen: compiler.scm build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_workbench_cogen.scm > build/test_workbench_cogen_runner.scm
	@$(RUN_SCHEME) build/test_workbench_cogen_runner.scm
	@echo "--- E2E Standalone CLI Generation Verification (ulisp-cogen) ---"
	./bin/ulisp-cogen --interpreter build/test_sample_interp.scm --grammar build/test_sample_grammar.peg --output build/test_calc_compiler_cli --runtime-model tagging
	./build/test_calc_compiler_cli --help > /dev/null
	./build/test_calc_compiler_cli build/sample_input.expr -o build/sample_output.bin > /dev/null
	@echo "--- E2E Direct Cogen Compiler Option Verification (compiler.scm --cogen) ---"
	@$(RUN_SCHEME) compiler.scm -- --cogen --interpreter=build/test_sample_interp.scm --grammar=build/test_sample_grammar.peg -o build/test_compiler_opt_cli --runtime-model=nanbox
	./build/test_compiler_opt_cli --help > /dev/null
	./build/test_compiler_opt_cli build/sample_input.expr -o build/sample_output2.bin > /dev/null
	@echo "[PASS] All Direct Cogen tests, compiler option --cogen, and E2E CLI generation passed successfully."

test_workbench_dwarf: compiler.scm build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_workbench_dwarf.scm > build/test_workbench_dwarf_runner.scm
	@$(RUN_SCHEME) build/test_workbench_dwarf_runner.scm
	@echo "--- readelf --debug-dump=decodedline Verification ---"
	readelf --debug-dump=decodedline build/test_dwarf_guest.elf | grep "sample_rule.cti" > /dev/null
	@echo "[PASS] readelf decodedline verified: sample_rule.cti line mappings successfully bound in DWARF .debug_line"

test_workbench_cti_ql_e2e: compiler.scm build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_workbench_cti_ql_e2e.scm > build/test_workbench_cti_ql_e2e_runner.scm
	@$(RUN_SCHEME) build/test_workbench_cti_ql_e2e_runner.scm
	@echo "--- CTI-QL E2E readelf DWARF Line Table Verification ---"
	readelf --debug-dump=decodedline build/test_cti_detector.elf | grep "sample_rule.cti" > /dev/null
	@echo "[PASS] readelf decodedline verified: sample_rule.cti line mappings successfully bound in CTI-QL ELF"


# --- Pure Scheme PEG Parser Generator Tests (Issue #894 / #948) ---
PEG_SOURCES = peg/runtime.scm peg/compiler/ast.scm peg/compiler/optimizer.scm peg/compiler/parser.scm peg/compiler/codegen.scm peg/compiler/emit_scheme.scm peg.scm

test_peg: test_peg_runtime test_peg_compiler test_peg_self_hosting test_peg_emit_scheme test_peg_self_hosting_aot test_peg_cpython_e2e test_peg_grammars test_c99_peg_grammar
	@echo "[PASS] All Pure Scheme PEG Parser Generator tests passed successfully."

test_peg_runtime: $(PASS_COMMON) $(PEG_SOURCES)
	@mkdir -p build
	cat $(PASS_COMMON) peg/runtime.scm tests/test_peg_runtime.scm > build/test_peg_runtime_runner.scm
	@$(RUN_SCHEME) build/test_peg_runtime_runner.scm

test_peg_compiler: $(PASS_COMMON) $(PEG_SOURCES)
	@mkdir -p build
	cat $(PASS_COMMON) $(PEG_SOURCES) tests/test_peg_compiler.scm > build/test_peg_compiler_runner.scm
	@$(RUN_SCHEME) build/test_peg_compiler_runner.scm

test_peg_self_hosting: $(PASS_COMMON) $(PEG_SOURCES)
	@mkdir -p build
	cat $(PASS_COMMON) $(PEG_SOURCES) tests/test_peg_self_hosting.scm > build/test_peg_self_hosting_runner.scm
	@$(RUN_SCHEME) build/test_peg_self_hosting_runner.scm

test_peg_emit_scheme: $(PASS_COMMON) $(PEG_SOURCES)
	@mkdir -p build build/test_emit_scm
	cat $(PASS_COMMON) $(PEG_SOURCES) tests/test_peg_emit_scheme.scm > build/test_peg_emit_scheme_runner.scm
	@$(RUN_SCHEME) build/test_peg_emit_scheme_runner.scm

test_peg_self_hosting_aot: $(COMPILER_DEP) build/ulisp_stdlib.o test_peg_self_hosting test_peg_emit_scheme tests/test_peg_self_hosting_aot.sh
	@ULISP_COMPILER_CMD="$(ULISP_COMPILER)" AS="$(AS)" ASFLAGS="$(ASFLAGS)" LD="$(LD)" LDFLAGS="$(LDFLAGS)" RUN_SCHEME="$(RUN_SCHEME)" PYTHON="$(PYTHON)" bash tests/test_peg_self_hosting_aot.sh

test_peg_cpython_e2e: $(PASS_COMMON) $(PEG_SOURCES)
	@mkdir -p build
	cat $(PASS_COMMON) $(PEG_SOURCES) tests/test_peg_cpython_e2e.scm > build/test_peg_cpython_e2e_runner.scm
	@$(RUN_SCHEME) build/test_peg_cpython_e2e_runner.scm

test_peg_grammars: $(PASS_COMMON) $(PEG_SOURCES)
	@mkdir -p build
	cat $(PASS_COMMON) $(PEG_SOURCES) tests/test_peg_grammars.scm > build/test_peg_grammars_runner.scm
	@$(RUN_SCHEME) build/test_peg_grammars_runner.scm

generate_c99_parser: build/compiler_passes.scm $(PASS_COMMON) $(PEG_SOURCES) frontend_c/c_lang.scm frontend_c/parser.scm scripts/generate_c99_parser.scm $(ROOT_DIR)/tools/grammars/c99.peg
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) $(PEG_SOURCES) frontend_c/c_lang.scm frontend_c/parser.scm scripts/generate_c99_parser.scm > build/gen_c99_parser_runner.scm
	@$(RUN_SCHEME) build/gen_c99_parser_runner.scm
	@$(PYTHON) scripts/lint_sexpr.py frontend_c/generated_c99_parser.scm

test_c99_generated_parser_freshness: build/compiler_passes.scm $(PASS_COMMON) $(PEG_SOURCES) frontend_c/c_lang.scm frontend_c/parser.scm scripts/generate_c99_parser.scm $(ROOT_DIR)/tools/grammars/c99.peg frontend_c/generated_c99_parser.scm
	@mkdir -p build
	cp frontend_c/generated_c99_parser.scm build/generated_c99_parser.bak.scm
	cat build/compiler_passes.scm $(PASS_COMMON) $(PEG_SOURCES) frontend_c/c_lang.scm frontend_c/parser.scm scripts/generate_c99_parser.scm > build/gen_c99_parser_runner.scm
	@$(RUN_SCHEME) build/gen_c99_parser_runner.scm
	diff -u build/generated_c99_parser.bak.scm frontend_c/generated_c99_parser.scm && rm -f build/generated_c99_parser.bak.scm
	@echo "[PASS] frontend_c/generated_c99_parser.scm is deterministically up-to-date."

test_c99_peg_grammar: build/compiler_passes.scm $(PASS_COMMON) $(PEG_SOURCES) frontend_c/c_lang.scm frontend_c/parser.scm frontend_c/generated_c99_parser.scm test_c99_generated_parser_freshness
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) $(PEG_SOURCES) frontend_c/c_lang.scm frontend_c/parser.scm frontend_c/generated_c99_parser.scm tests/test_c99_peg_grammar.scm > build/test_c99_peg_grammar_runner.scm
	@$(RUN_SCHEME) build/test_c99_peg_grammar_runner.scm

test_c99_lexer: build/compiler_passes.scm $(PASS_COMMON) $(PEG_SOURCES) frontend_c/c_lang.scm frontend_c/parser.scm frontend_c/generated_c99_parser.scm frontend_c/lexer.scm
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) $(PEG_SOURCES) frontend_c/c_lang.scm frontend_c/parser.scm frontend_c/generated_c99_parser.scm frontend_c/lexer.scm tests/test_c99_lexer.scm > build/test_c99_lexer_runner.scm
	@$(RUN_SCHEME) build/test_c99_lexer_runner.scm

test_c99_preprocessor: build/compiler_passes.scm $(PASS_COMMON) $(PEG_SOURCES) frontend_c/c_lang.scm frontend_c/parser.scm frontend_c/generated_c99_parser.scm frontend_c/lexer.scm frontend_c/preprocessor.scm
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) $(PEG_SOURCES) frontend_c/c_lang.scm frontend_c/parser.scm frontend_c/generated_c99_parser.scm frontend_c/lexer.scm frontend_c/preprocessor.scm tests/test_c99_preprocessor.scm > build/test_c99_preprocessor_runner.scm
	@$(RUN_SCHEME) build/test_c99_preprocessor_runner.scm

test_c99_parser: build/compiler_passes.scm $(PASS_COMMON) $(PEG_SOURCES) frontend_c/c_lang.scm frontend_c/parser.scm frontend_c/generated_c99_parser.scm frontend_c/lexer.scm frontend_c/preprocessor.scm
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) $(PEG_SOURCES) frontend_c/c_lang.scm frontend_c/parser.scm frontend_c/generated_c99_parser.scm frontend_c/lexer.scm frontend_c/preprocessor.scm tests/test_c99_parser.scm > build/test_c99_parser_runner.scm
	@$(RUN_SCHEME) build/test_c99_parser_runner.scm

test_c99_int_lowering: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(PEG_SOURCES) lib/c_runtime_builtins.scm frontend_c/c_lang.scm frontend_c/float_ieee754.scm frontend_c/type_layout.scm frontend_c/parser.scm frontend_c/generated_c99_parser.scm frontend_c/lexer.scm frontend_c/preprocessor.scm frontend_c/sema.scm frontend_c/c99_lower_mir.scm frontend_c/c99_lower_abi.scm frontend_c/c99_lower_inline_asm.scm frontend_c/lower_to_lir.scm
	@mkdir -p build
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(PEG_SOURCES) lib/c_runtime_builtins.scm frontend_c/c_lang.scm frontend_c/float_ieee754.scm frontend_c/type_layout.scm frontend_c/parser.scm frontend_c/generated_c99_parser.scm frontend_c/lexer.scm frontend_c/preprocessor.scm frontend_c/sema.scm frontend_c/c99_lower_mir.scm frontend_c/c99_lower_abi.scm frontend_c/c99_lower_inline_asm.scm frontend_c/lower_to_lir.scm tests/test_c99_int_lowering.scm > build/test_c99_int_lowering_runner.scm
	@$(RUN_SCHEME) build/test_c99_int_lowering_runner.scm

C99_FRONTEND_SOURCES = $(PEG_SOURCES) lib/c_runtime_builtins.scm runtime/c99_fast_rt.scm frontend_c/c_lang.scm frontend_c/float_ieee754.scm frontend_c/type_layout.scm frontend_c/parser.scm frontend_c/generated_c99_parser.scm frontend_c/lexer.scm frontend_c/preprocessor.scm frontend_c/sema.scm frontend_c/c99_lower_mir.scm frontend_c/c99_lower_abi.scm frontend_c/c99_lower_inline_asm.scm frontend_c/lower_to_lir.scm

test_c99_struct_union_layout: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm build/c_driver_runner.scm tests/test_c99_struct_union_layout.scm tests/test_c99_struct_union_layout.sh
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,frontend_c/type_layout.scm frontend_c/sema.scm frontend_c/c99_lower_mir.scm frontend_c/c99_lower_abi.scm frontend_c/c99_lower_inline_asm.scm frontend_c/lower_to_lir.scm tests/test_c99_struct_union_layout.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c99_struct_union_layout.scm > build/test_c99_struct_union_layout_runner.scm
	@$(RUN_SCHEME) build/test_c99_struct_union_layout_runner.scm
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_struct_union_layout.sh

test_c99_pointers_and_escape: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm build/c_driver_runner.scm tests/test_c99_pointers_and_escape.scm tests/test_c99_pointers_and_escape.sh
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,frontend_c/sema.scm frontend_c/c99_lower_mir.scm frontend_c/c99_lower_abi.scm frontend_c/c99_lower_inline_asm.scm frontend_c/lower_to_lir.scm tests/test_c99_pointers_and_escape.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c99_pointers_and_escape.scm > build/test_c99_pointers_and_escape_runner.scm
	@$(RUN_SCHEME) build/test_c99_pointers_and_escape_runner.scm
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_pointers_and_escape.sh

test_c99_funcptr_and_switch_cfg: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm build/c_driver_runner.scm tests/test_c99_funcptr_and_switch_cfg.scm tests/test_c99_funcptr_and_switch_cfg.sh
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,frontend_c/c_lang.scm frontend_c/parser.scm frontend_c/sema.scm frontend_c/c99_lower_mir.scm frontend_c/c99_lower_abi.scm frontend_c/c99_lower_inline_asm.scm frontend_c/lower_to_lir.scm lir/lir_lang.scm lir/lir_verifier.scm lir/lir_parallel_move.scm lir/132a_braun_ssa_core.scm lir/132b_c99_mem2reg.scm lir/132c_mir_ssa_opts.scm lir/132_lir_braun_ssa.scm lir/133a_lir_window_dse.scm lir/133b_lir_liveness_forward.scm lir/133c_lir_regalloc.scm lir/133d_lir_c99_opt.scm lir/133_lir_peephole.scm backend/140a_x86_isel.scm backend/140c_x86_layout.scm backend/140d_x86_emit.scm backend/140e_x86_runtime_stubs.scm backend/140_backend_x86_64.scm backend/144a_x86_assembler.scm backend/150_backend_aarch64.scm backend/160_backend_c.scm vm/lir_interpreter.scm tests/test_c99_funcptr_and_switch_cfg.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c99_funcptr_and_switch_cfg.scm > build/test_c99_funcptr_and_switch_cfg_runner.scm
	@$(RUN_SCHEME) build/test_c99_funcptr_and_switch_cfg_runner.scm
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_funcptr_and_switch_cfg.sh

test_c99_stdarg: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm build/c_driver_runner.scm tests/test_c99_stdarg.scm tests/test_c99_stdarg.sh
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,frontend_c/c_lang.scm frontend_c/preprocessor.scm frontend_c/parser.scm frontend_c/sema.scm frontend_c/c99_lower_mir.scm frontend_c/c99_lower_abi.scm frontend_c/c99_lower_inline_asm.scm frontend_c/lower_to_lir.scm compiler/calling_convention.scm backend/160_backend_c.scm vm/lir_interpreter.scm driver/c_driver.scm tests/test_c99_stdarg.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c99_stdarg.scm > build/test_c99_stdarg_runner.scm
	@$(RUN_SCHEME) build/test_c99_stdarg_runner.scm
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_stdarg.sh

test_c99_setjmp_longjmp: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm build/c_driver_runner.scm tests/test_c99_setjmp_longjmp.scm tests/test_c99_setjmp_longjmp.sh
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,lib/c_runtime_builtins.scm frontend_c/preprocessor.scm frontend_c/sema.scm frontend_c/c99_lower_mir.scm frontend_c/c99_lower_abi.scm frontend_c/c99_lower_inline_asm.scm frontend_c/lower_to_lir.scm lir/lir_parallel_move.scm lir/132a_braun_ssa_core.scm lir/132b_c99_mem2reg.scm lir/132c_mir_ssa_opts.scm lir/132_lir_braun_ssa.scm backend/140a_x86_isel.scm backend/140c_x86_layout.scm backend/140d_x86_emit.scm backend/140e_x86_runtime_stubs.scm backend/140_backend_x86_64.scm backend/160_backend_c.scm vm/lir_interpreter.scm driver/c_driver.scm tests/test_c99_setjmp_longjmp.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c99_setjmp_longjmp.scm > build/test_c99_setjmp_longjmp_runner.scm
	@$(RUN_SCHEME) build/test_c99_setjmp_longjmp_runner.scm
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_setjmp_longjmp.sh

test_c99_bounds_sanitizer: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm build/c_driver_runner.scm tests/test_c99_bounds_sanitizer.scm tests/test_c99_bounds_sanitizer.sh
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,lib/c_runtime_builtins.scm frontend_c/sema.scm frontend_c/c99_lower_mir.scm frontend_c/c99_lower_abi.scm frontend_c/c99_lower_inline_asm.scm frontend_c/lower_to_lir.scm backend/140a_x86_isel.scm backend/140c_x86_layout.scm backend/140d_x86_emit.scm backend/140e_x86_runtime_stubs.scm backend/140_backend_x86_64.scm backend/160_backend_c.scm vm/lir_interpreter.scm driver/c_driver.scm tests/test_c99_bounds_sanitizer.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c99_bounds_sanitizer.scm > build/test_c99_bounds_sanitizer_runner.scm
	@$(RUN_SCHEME) build/test_c99_bounds_sanitizer_runner.scm
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_bounds_sanitizer.sh

test_c99_lir_vm_checked: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c99_lir_vm_checked.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,vm/lir_interpreter.scm driver/c_driver.scm compiler/c_driver_module_header.scm tests/test_c99_lir_vm_checked.scm)
	@printf ';; Host Gauche compatibility shim for process-exec (Issue #943)\n(cond-expand\n  (gauche\n   (define (process-exec argv)\n     (let ((p (run-process argv :wait #t)))\n       (sys-wait-exit-status (process-exit-status p)))))\n  (else))\n' > build/test_c99_lir_vm_checked_runner.scm
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c99_lir_vm_checked.scm >> build/test_c99_lir_vm_checked_runner.scm
	@$(RUN_SCHEME) build/test_c99_lir_vm_checked_runner.scm

test_c99_floating_point: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm build/c_driver_runner.scm tests/test_c99_floating_point.scm tests/test_c99_floating_point.sh
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,frontend_c/float_ieee754.scm frontend_c/lexer.scm frontend_c/type_layout.scm frontend_c/sema.scm frontend_c/c99_lower_mir.scm frontend_c/c99_lower_abi.scm frontend_c/c99_lower_inline_asm.scm frontend_c/lower_to_lir.scm lir/lir_lang.scm lir/lir_verifier.scm lir/lir_parallel_move.scm compiler/nanopass_meta.scm backend/140a_x86_isel.scm backend/140c_x86_layout.scm backend/140d_x86_emit.scm backend/140e_x86_runtime_stubs.scm backend/140_backend_x86_64.scm backend/144a_x86_assembler.scm backend/150_backend_aarch64.scm backend/160_backend_c.scm vm/lir_interpreter.scm tests/test_c99_floating_point.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c99_floating_point.scm > build/test_c99_floating_point_runner.scm
	@$(RUN_SCHEME) build/test_c99_floating_point_runner.scm
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_floating_point.sh

test_sse2_xmm_abi: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm build/c_driver_runner.scm tests/test_sse2_xmm_abi.scm tests/test_sse2_xmm_abi.sh
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,frontend_c/preprocessor.scm frontend_c/type_layout.scm frontend_c/c99_lower_mir.scm frontend_c/c99_lower_abi.scm frontend_c/c99_lower_inline_asm.scm frontend_c/lower_to_lir.scm backend/140a_x86_isel.scm backend/140c_x86_layout.scm backend/140d_x86_emit.scm backend/140e_x86_runtime_stubs.scm backend/140_backend_x86_64.scm backend/144a_x86_assembler.scm backend/160_backend_c.scm vm/lir_interpreter.scm driver/c_driver.scm tests/test_sse2_xmm_abi.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_sse2_xmm_abi.scm > build/test_sse2_xmm_abi_runner.scm
	@$(RUN_SCHEME) build/test_sse2_xmm_abi_runner.scm
	@USE_GOSH="$(USE_GOSH)" bash tests/test_sse2_xmm_abi.sh

test_fuzz_xmm_float: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm build/c_driver_runner.scm tests/fuzz_xmm_float_gen.scm tests/test_fuzz_xmm_float.sh
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,backend/140a_x86_isel.scm backend/140c_x86_layout.scm backend/140d_x86_emit.scm backend/140e_x86_runtime_stubs.scm backend/140_backend_x86_64.scm backend/144a_x86_assembler.scm backend/160_backend_c.scm vm/lir_interpreter.scm tests/fuzz_xmm_float_gen.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/fuzz_xmm_float_gen.scm > build/fuzz_xmm_float_runner.scm
	@USE_GOSH="$(USE_GOSH)" bash tests/test_fuzz_xmm_float.sh

build/c_driver_runner.scm: build/compiler_passes.scm vm/lir_interpreter.scm $(C99_FRONTEND_SOURCES) driver/c_driver.scm
	@mkdir -p build
	@$(PYTHON) scripts/lint_sexpr.py driver/c_driver.scm
	@printf ';; Host Gauche compatibility shim for process-exec & CLOCK_MONOTONIC (Issue #932/#945)\n(cond-expand\n  (gauche\n   (use scheme.time)\n   (define %%host-current-jiffy current-jiffy)\n   (define %%host-jiffies-per-second jiffies-per-second)\n   (define (process-exec argv)\n     (let ((p (run-process argv :wait #t)))\n       (sys-wait-exit-status (process-exit-status p)))))\n  (else))\n' > $@
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(C99_FRONTEND_SOURCES) driver/c_driver.scm >> $@
	@printf '\n(cond-expand\n  (gauche\n   (define (sys-clock-gettime-monotonic)\n     (let* ((j (%%host-current-jiffy))\n            (jps (%%host-jiffies-per-second))\n            (sec (quotient j jps))\n            (rem (modulo j jps))\n            (ns (quotient (* rem 1000000000) jps)))\n       (cons sec ns))))\n  (else))\n' >> $@
	@printf '\n(exit (c-driver-cli-main (cdr (command-line))))\n' >> $@

test_c99_e2e: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm build/c_driver_runner.scm tests/test_c99_e2e_hello.scm tests/test_c99_e2e_hello.sh
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,driver/c_driver.scm tests/test_c99_e2e_hello.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c99_e2e_hello.scm > build/test_c99_e2e_runner.scm
	@$(RUN_SCHEME) build/test_c99_e2e_runner.scm
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_e2e_hello.sh

test_c99_gnu_ext: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c99_gnu_ext.scm tests/test_c99_gnu_ext.sh
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,frontend_c/c_lang.scm frontend_c/parser.scm frontend_c/preprocessor.scm frontend_c/sema.scm frontend_c/c99_lower_mir.scm frontend_c/c99_lower_abi.scm frontend_c/c99_lower_inline_asm.scm frontend_c/lower_to_lir.scm tests/test_c99_gnu_ext.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c99_gnu_ext.scm > build/test_c99_gnu_ext_runner.scm
	@$(RUN_SCHEME) build/test_c99_gnu_ext_runner.scm
	@chmod +x tests/test_c99_gnu_ext.sh
	@bash tests/test_c99_gnu_ext.sh

test_c99_stdlib_headers: build/c_driver_runner.scm tests/test_c99_stdlib_headers.sh
	@mkdir -p build
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_stdlib_headers.sh

test_c99_lua_idioms: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm build/c_driver_runner.scm tests/test_c99_lua_idioms.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,driver/c_driver.scm tests/test_c99_lua_idioms.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c99_lua_idioms.scm > build/test_c99_lua_idioms_runner.scm
	@$(RUN_SCHEME) build/test_c99_lua_idioms_runner.scm

test_c99_pch_opt: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm build/c_driver_runner.scm tests/test_c99_pch_and_opt.scm tests/test_c99_pch_and_opt.sh
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,compiler/sbi.scm compiler/pass_manager.scm lir/128_lir_branch_fusion.scm lir/lir_parallel_move.scm lir/132a_braun_ssa_core.scm lir/132b_c99_mem2reg.scm lir/132c_mir_ssa_opts.scm lir/132_lir_braun_ssa.scm lir/133a_lir_window_dse.scm lir/133b_lir_liveness_forward.scm lir/133c_lir_regalloc.scm lir/133d_lir_c99_opt.scm lir/133_lir_peephole.scm frontend_c/type_layout.scm frontend_c/preprocessor.scm frontend_c/parser.scm frontend_c/sema.scm driver/c_driver.scm tests/test_c99_pch_and_opt.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c99_pch_and_opt.scm > build/test_c99_pch_opt_runner.scm
	@$(RUN_SCHEME) build/test_c99_pch_opt_runner.scm
	@chmod +x tests/test_c99_pch_and_opt.sh
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_pch_and_opt.sh

test_c_ddc_unit: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c_ddc_determinism.scm
	@mkdir -p build/test_c_ddc/dir_a/out1 build/test_c_ddc/dir_a/out2 build/test_c_ddc/dir_b
	$(call LINT_SEXPR_CHECK,backend/144a_x86_assembler.scm backend/elf64_builder.scm frontend_c/preprocessor.scm driver/c_driver.scm tests/test_c_ddc_determinism.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_c_ddc_determinism.scm > build/test_c_ddc_determinism_runner.scm
	@$(RUN_SCHEME) build/test_c_ddc_determinism_runner.scm

test_c_ddc: test_c_ddc_unit build/c_driver_runner.scm tests/test_c_ddc_determinism.sh
	@mkdir -p build
	@chmod +x tests/test_c_ddc_determinism.sh
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c_ddc_determinism.sh

compile_musl: build/c_driver_runner.scm tests/test_compile_musl.sh
	@mkdir -p build
	@chmod +x tests/test_compile_musl.sh
	@USE_GOSH="$(USE_GOSH)" bash tests/test_compile_musl.sh

compile_lua: build/c_driver_runner.scm tests/test_compile_musl.sh tests/test_compile_lua.sh
	@mkdir -p build
	@USE_GOSH="$(USE_GOSH)" bash tests/test_compile_lua.sh

test_lua_e2e: build/c_driver_runner.scm tests/test_compile_lua.sh tests/test_lua_selfhost_e2e.sh
	@mkdir -p build
	@USE_GOSH="$(USE_GOSH)" bash tests/test_lua_selfhost_e2e.sh

profile_lua: bin/ulisp-cc build/c_driver_runner.scm scripts/profile_lua_build.py tests/test_compile_lua.sh
	@mkdir -p build
	@$(PYTHON) scripts/profile_lua_build.py

test_residual_anf_to_lir: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_residual_anf_to_lir.scm > build/test_residual_anf_to_lir_runner.scm
	@$(RUN_SCHEME) build/test_residual_anf_to_lir_runner.scm

test_self_hosting_fixed_point: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_self_hosting_fixed_point.scm > build/test_self_hosting_fixed_point_runner.scm
	@$(RUN_SCHEME) build/test_self_hosting_fixed_point_runner.scm

test_typed_lir: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_typed_lir.scm > build/test_typed_lir_runner.scm
	@$(RUN_SCHEME) build/test_typed_lir_runner.scm

test_braun_ssa_arbitrary_cfg: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_braun_ssa_arbitrary_cfg.scm > build/test_braun_ssa_arbitrary_cfg_runner.scm
	@$(RUN_SCHEME) build/test_braun_ssa_arbitrary_cfg_runner.scm

test_loop_unswitch_bce: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_loop_unswitch_bce.scm > build/test_loop_unswitch_bce_runner.scm
	@$(RUN_SCHEME) build/test_loop_unswitch_bce_runner.scm

test_loop_fusion: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_loop_fusion.scm > build/test_loop_fusion_runner.scm
	@$(RUN_SCHEME) build/test_loop_fusion_runner.scm

test_lir_overflow_and_unsigned: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_lir_overflow_and_unsigned.scm > build/test_lir_overflow_and_unsigned_runner.scm
	@$(RUN_SCHEME) build/test_lir_overflow_and_unsigned_runner.scm

test_sysv_abi_calls: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_sysv_abi_calls.scm > build/test_sysv_abi_calls_runner.scm
	@$(RUN_SCHEME) build/test_sysv_abi_calls_runner.scm

test_elf_sections_and_reloc: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_elf_sections_and_reloc.scm > build/test_elf_sections_and_reloc_runner.scm
	@$(RUN_SCHEME) build/test_elf_sections_and_reloc_runner.scm
	@chmod +x build/test_linked_multi_obj && ./build/test_linked_multi_obj || [ $$? -eq 42 ]
	@echo "  [PASS] Executable multi-object link run verified (exit code: 42)"

test_fuzz_lir: build/compiler_passes.scm $(PASS_COMMON)
	@tests/test_fuzz_lir.sh

test_lir_interpreter: lir/lir_semantics.scm vm/lir_interpreter.scm $(PASS_COMMON)
	@mkdir -p build
	@echo '(define *static-constants* (cons '\''() '\''()))' > build/test_lir_interpreter_runner.scm
	cat lir/lir_semantics.scm vm/lir_interpreter.scm $(PASS_COMMON) tests/test_lir_interpreter.scm >> build/test_lir_interpreter_runner.scm
	@$(RUN_SCHEME) build/test_lir_interpreter_runner.scm

test_lir_semantics: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) tests/test_lir_semantics.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,lir/lir_semantics.scm tests/test_lir_semantics.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) tests/test_lir_semantics.scm > build/test_lir_semantics_runner.scm
	@$(RUN_SCHEME) build/test_lir_semantics_runner.scm

test_pass_vm_tv: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) tests/test_pass_vm_tv.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,compiler/pass_manager.scm tests/test_pass_vm_tv.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) tests/test_pass_vm_tv.scm > build/test_pass_vm_tv_runner.scm
	@$(RUN_SCHEME) build/test_pass_vm_tv_runner.scm

test_self_sast: build/compiler_passes.scm $(PASS_COMMON) tests/test_self_sast.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,compiler/sast.scm compiler/diagnostic.scm compiler/nanopass_meta.scm compiler/nanopass.scm tests/test_self_sast.scm)
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_self_sast.scm > build/test_self_sast_runner.scm
	@$(RUN_SCHEME) build/test_self_sast_runner.scm

test_sast_dast_advanced: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm peg/fuzzer.scm tests/test_sast_dast_advanced.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,compiler/sast.scm compiler/dataflow.scm compiler/diagnostic.scm backend/160_backend_c.scm tests/test_sast_dast_advanced.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm peg/fuzzer.scm tests/test_sast_dast_advanced.scm > build/test_sast_dast_advanced_runner.scm
	@$(RUN_SCHEME) build/test_sast_dast_advanced_runner.scm

test_emi_csmith_diff: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm build/c_driver_runner.scm tests/test_emi_and_csmith_diff.scm tests/test_csmith_emi_diff.sh scripts/gen_ubfree_c99.py
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,vm/lir_interpreter.scm tests/test_emi_and_csmith_diff.scm)
	@cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_emi_and_csmith_diff.scm > build/test_emi_and_csmith_diff_runner.scm
	@$(RUN_SCHEME) build/test_emi_and_csmith_diff_runner.scm
	@USE_GOSH="$(USE_GOSH)" bash tests/test_csmith_emi_diff.sh

test_post_pass_checkers: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_post_pass_checkers.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,lir/lir_verifier.scm tests/test_post_pass_checkers.scm)
	@cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm tests/test_post_pass_checkers.scm > build/test_post_pass_checkers_runner.scm
	@$(RUN_SCHEME) build/test_post_pass_checkers_runner.scm

self_sast: build/compiler_passes.scm $(PASS_COMMON) $(PASSES)
	@mkdir -p build
	@echo "=== Running Self-SAST Gate over ULisp Compiler Sources ==="
	@cp build/compiler_passes.scm build/self_sast_runner.scm
	@printf '(reset-diagnostic-state!)\n(sast-reset-violations!)\n(enable-self-sast!)\n' >> build/self_sast_runner.scm
	@for f in $(PASSES); do \
		printf '(sast-audit-scheme-file "%s")\n' "$$f" >> build/self_sast_runner.scm; \
	done
	@printf '(let ((n (sast-violation-count)))\n  (display "Self-SAST compiler audit complete: ") (display n) (display " violation(s).") (newline)\n  (when (> n 0) (exit 1)))\n' >> build/self_sast_runner.scm
	@$(RUN_SCHEME) build/self_sast_runner.scm

test_proof_dsl: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) tests/test_proof_dsl.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,lib/ulisp/proof/diff_logic.scm lib/ulisp/proof/tactics.scm compiler/proof_verifier.scm tests/test_proof_dsl.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(C99_FRONTEND_SOURCES) $(PASS_COMMON) tests/test_proof_dsl.scm > build/test_proof_dsl_runner.scm
	@$(RUN_SCHEME) build/test_proof_dsl_runner.scm

test_proof_equiv_v2: build/compiler_passes.scm $(PASS_COMMON) tests/test_proof_equiv_v2.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,axiom/equiv/obs_spec.scm axiom/equiv/kernel.scm compiler/proof_verifier.scm lir/lir_semantics.scm compiler/dataflow.scm tests/test_proof_equiv_v2.scm)
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_proof_equiv_v2.scm > build/test_proof_equiv_v2_runner.scm
	@$(RUN_SCHEME) build/test_proof_equiv_v2_runner.scm

test_axiom_kernel: build/compiler_passes.scm $(PASS_COMMON) tests/test_axiom_kernel.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,axiom/equiv/obs_spec.scm axiom/equiv/normalize.scm axiom/equiv/lrat_checker.scm axiom/equiv/bv_search.scm axiom/equiv/bv_solver.scm axiom/equiv/symexec.scm axiom/equiv/simulation.scm axiom/equiv/security_check.scm axiom/equiv/kernel.scm compiler/proof_verifier.scm lir/lir_semantics.scm tests/test_axiom_kernel.scm)
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_axiom_kernel.scm > build/test_axiom_kernel_runner.scm
	@$(RUN_SCHEME) build/test_axiom_kernel_runner.scm

test_axiom_simulation: build/compiler_passes.scm $(PASS_COMMON) tests/test_axiom_simulation.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,axiom/equiv/obs_spec.scm axiom/equiv/normalize.scm axiom/equiv/lrat_checker.scm axiom/equiv/bv_search.scm axiom/equiv/bv_solver.scm axiom/equiv/symexec.scm axiom/equiv/simulation.scm axiom/equiv/security_check.scm axiom/equiv/kernel.scm compiler/proof_verifier.scm lir/lir_semantics.scm tests/test_axiom_simulation.scm)
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_axiom_simulation.scm > build/test_axiom_simulation_runner.scm
	@$(RUN_SCHEME) build/test_axiom_simulation_runner.scm

test_axiom_bv_solver: build/compiler_passes.scm $(PASS_COMMON) tests/test_axiom_bv_solver.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,axiom/equiv/obs_spec.scm axiom/equiv/normalize.scm axiom/equiv/lrat_checker.scm axiom/equiv/bv_search.scm axiom/equiv/bv_solver.scm axiom/equiv/symexec.scm axiom/equiv/simulation.scm axiom/equiv/security_check.scm axiom/equiv/kernel.scm compiler/proof_verifier.scm lir/lir_semantics.scm tests/test_axiom_bv_solver.scm)
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_axiom_bv_solver.scm > build/test_axiom_bv_solver_runner.scm
	@$(RUN_SCHEME) build/test_axiom_bv_solver_runner.scm

test_axiom_security_check: build/compiler_passes.scm $(PASS_COMMON) tests/test_axiom_security_check.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,axiom/equiv/obs_spec.scm axiom/equiv/normalize.scm axiom/equiv/lrat_checker.scm axiom/equiv/bv_search.scm axiom/equiv/bv_solver.scm axiom/equiv/symexec.scm axiom/equiv/simulation.scm axiom/equiv/security_check.scm axiom/equiv/kernel.scm compiler/proof_verifier.scm lir/lir_semantics.scm tests/test_axiom_security_check.scm)
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_axiom_security_check.scm > build/test_axiom_security_check_runner.scm
	@$(RUN_SCHEME) build/test_axiom_security_check_runner.scm

test_axiom_prefilter: build/compiler_passes.scm vm/lir_interpreter.scm axiom/equiv/prefilter.scm $(PASS_COMMON) tests/test_axiom_prefilter.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,axiom/equiv/prefilter.scm vm/lir_interpreter.scm tests/test_axiom_prefilter.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm axiom/equiv/prefilter.scm $(PASS_COMMON) tests/test_axiom_prefilter.scm > build/test_axiom_prefilter_runner.scm
	@$(RUN_SCHEME) build/test_axiom_prefilter_runner.scm

test_axiom_superopt_pipeline: build/compiler_passes.scm vm/lir_interpreter.scm axiom/equiv/prefilter.scm $(PASS_COMMON) tests/test_axiom_superopt_pipeline.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,axiom/equiv/patch_apply.scm axiom/equiv/prefilter.scm axiom/equiv/kernel.scm compiler/proof_verifier.scm lir/133_lir_peephole.scm compiler/driver.scm driver/c_driver.scm tests/test_axiom_superopt_pipeline.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm axiom/equiv/prefilter.scm $(PASS_COMMON) tests/test_axiom_superopt_pipeline.scm > build/test_axiom_superopt_pipeline_runner.scm
	@$(RUN_SCHEME) build/test_axiom_superopt_pipeline_runner.scm

test_axiom_typed_lir: build/compiler_passes.scm $(PASS_COMMON) tests/test_axiom_typed_lir.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,axiom/typed_lir.scm axiom/equiv/kernel.scm lir/lir_verifier.scm frontend/120_alias_escape.scm compiler/proof_verifier.scm tests/test_axiom_typed_lir.scm)
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_axiom_typed_lir.scm > build/test_axiom_typed_lir_runner.scm
	@$(RUN_SCHEME) build/test_axiom_typed_lir_runner.scm

test_axiom_equiv_of_meets: build/compiler_passes.scm $(PASS_COMMON) tests/test_axiom_equiv_of_meets.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,axiom/equiv/normalize.scm axiom/equiv/lrat_checker.scm axiom/equiv/bv_search.scm axiom/equiv/bv_solver.scm axiom/equiv/kernel.scm axiom/typed_lir.scm compiler/dataflow.scm compiler/proof_verifier.scm tests/test_axiom_equiv_of_meets.scm)
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_axiom_equiv_of_meets.scm > build/test_axiom_equiv_of_meets_runner.scm
	@$(RUN_SCHEME) build/test_axiom_equiv_of_meets_runner.scm

test_axiom_audit: build/compiler_passes.scm $(PASS_COMMON) tests/test_axiom_audit.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,axiom/equiv/audit.scm axiom/equiv/simulation.scm axiom/equiv/kernel.scm compiler/proof_verifier.scm compiler/driver.scm tests/test_axiom_audit.scm)
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_axiom_audit.scm > build/test_axiom_audit_runner.scm
	@$(RUN_SCHEME) build/test_axiom_audit_runner.scm

test_axiom_trace_refinement: build/compiler_passes.scm vm/lir_interpreter.scm jit/runtime/deopt.scm workbench/scheme_interp.scm $(PEG_SOURCES) $(PASS_COMMON) tests/test_axiom_trace_refinement.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,axiom/equiv/obs_spec.scm axiom/equiv/symexec.scm axiom/equiv/simulation.scm axiom/equiv/kernel.scm lir/lir_semantics.scm jit/runtime/deopt.scm workbench/scheme_interp.scm tests/test_axiom_trace_refinement.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm jit/runtime/deopt.scm workbench/scheme_interp.scm $(PEG_SOURCES) $(PASS_COMMON) tests/test_axiom_trace_refinement.scm > build/test_axiom_trace_refinement_runner.scm
	@$(RUN_SCHEME) build/test_axiom_trace_refinement_runner.scm

test_verify_text: build/compiler_passes.scm $(PASS_COMMON) tests/test_verify_text.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,tools/verify_text.scm backend/elf64_builder.scm backend/144_backend_x86_elf.scm compiler/driver.scm compiler/proof_verifier.scm tests/test_verify_text.scm)
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_verify_text.scm > build/test_verify_text_runner.scm
	@$(RUN_SCHEME) build/test_verify_text_runner.scm

test_analyze_diff: build/compiler_passes.scm $(PASS_COMMON) tests/test_analyze_diff.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,tools/verify_text.scm tools/analyze_diff.scm compiler/driver.scm compiler/module_header.scm tests/test_analyze_diff.scm)
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_analyze_diff.scm > build/test_analyze_diff_runner.scm
	@$(RUN_SCHEME) build/test_analyze_diff_runner.scm

test_peephole_exhaustive: build/compiler_passes.scm $(PASS_COMMON) tests/test_peephole_exhaustive.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,lir/lir_semantics.scm lir/133_lir_peephole.scm backend/143_backend_x86_peephole.scm tools/peephole_exhaustive_verifier.scm compiler/module_header.scm tests/test_peephole_exhaustive.scm)
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_peephole_exhaustive.scm > build/test_peephole_exhaustive_runner.scm
	@$(RUN_SCHEME) build/test_peephole_exhaustive_runner.scm

test_mix_equation_property: build/compiler_passes.scm lib/box.scm lib/test.scm lib/property.scm $(PASS_COMMON) tests/test_mix_equation_property.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,compiler/eval_in_language.scm lib/property.scm tests/test_mix_equation_property.scm)
	cat build/compiler_passes.scm lib/box.scm lib/test.scm lib/property.scm $(PASS_COMMON) tests/test_mix_equation_property.scm > build/test_mix_equation_property_runner.scm
	@$(RUN_SCHEME) build/test_mix_equation_property_runner.scm

proof_check: $(COMPILER_DEP) build/ulisp_stdlib.o tests/test_proof_compiler_contracts.scm
	@mkdir -p build
	@echo "=== Running Native Proof Contract & 0-Byte Theorem Erasure Verification (Issue #994) ==="
	$(call LINT_SEXPR_CHECK,tests/test_proof_compiler_contracts.scm)
	@echo "(!gc none) (!allow-extern #t) (!verify-proofs) (!proof-stats)" > build/proof_contracts_input.scm
	@cat lib/stdlib_macros.scm tests/test_proof_compiler_contracts.scm >> build/proof_contracts_input.scm
	$(ULISP_COMPILER) build/proof_contracts_input.scm > build/proof_contracts.s
	@if grep -qE "thm_sum_add_zero|thm_abs_nonneg|thm_list_append_len|thm_arith_id" build/proof_contracts.s; then \
		echo "ERROR: Erased define-theorem symbols leaked into assembly output!" && exit 1; \
	fi
	@echo "[PASS] Confirmed 0-byte theorem erasure in compiled assembly output."
	$(AS) $(ASFLAGS) build/proof_contracts.s -o build/proof_contracts.o
	$(LD) $(LDFLAGS) build/proof_contracts.o build/ulisp_stdlib.o -o build/proof_contracts
	@res=$$(./build/proof_contracts); echo "Output: $$res"; test "$$res" = "PROOF_CONTRACTS_OK"
	@echo "[PASS] Native proof contracts & BCE executable passed!"

# Stage 0 Native Pure Self-SAST & Proof Gate (Issues #993, #994, #995 — zero Python/Gauche)
stage0_gate:
	@if [ -x "$(ULISP_BOOT)" ]; then \
		echo "=== [0/3] Stage 0a: Native Self-SAST Audit Gate ($(ULISP_BOOT) --self-sast --audit-only) ==="; \
		env ULISP_GC_PROFILE=compiler ./$(ULISP_BOOT) --self-sast --audit-only $(PASSES); \
		if [ -f tests/test_proof_compiler_contracts.scm ]; then \
			echo "=== [0/3] Stage 0b: Native Proof Contracts & 0-Byte Erasure Gate (Issue #994) ==="; \
			mkdir -p build; \
			echo "(!gc none) (!allow-extern #t) (!verify-proofs) (!proof-stats)" > build/stage0_proof_in.scm; \
			cat lib/stdlib_macros.scm tests/test_proof_compiler_contracts.scm >> build/stage0_proof_in.scm; \
			env ULISP_GC_PROFILE=compiler ./$(ULISP_BOOT) < build/stage0_proof_in.scm > build/stage0_proof.s; \
			if grep -qE "thm_sum_add_zero|thm_abs_nonneg|thm_list_append_len|thm_arith_id" build/stage0_proof.s; then \
				echo "ERROR: Erased define-theorem symbols leaked into Stage 0 proof output!" >&2; \
				exit 1; \
			fi; \
			echo "  [PASS] Stage 0b Proof Contracts & 0-Byte Theorem Erasure verified natively."; \
		fi; \
		if [ "${BOOTSTRAP_SKIP_DAST:-0}" != "1" ] && [ -f tests/test_sast_dast_advanced.scm ]; then \
			echo "=== [0/3] Stage 0c: Time-Bounded Self-DAST & 4-Way Oracle Gate (Issue #1015) ==="; \
			timeout 60 $(MAKE) test_sast_dast_advanced; \
			echo "  [PASS] Stage 0c Self-DAST & 4-Way Oracle verified."; \
		fi; \
	else \
		echo "Stage 0 skipped (no native $(ULISP_BOOT) seed yet)."; \
	fi

test_lir_dialect_separation: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) tests/test_lir_dialect_separation.scm > build/test_lir_dialect_separation_runner.scm
	@$(RUN_SCHEME) build/test_lir_dialect_separation_runner.scm

test_parallel_move_resolver: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) tests/test_parallel_move_resolver.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,lir/lir_parallel_move.scm lir/lir_verifier.scm lir/125_lir_continuation.scm lir/132a_braun_ssa_core.scm lir/132b_c99_mem2reg.scm lir/132c_mir_ssa_opts.scm lir/132_lir_braun_ssa.scm tests/test_parallel_move_resolver.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) tests/test_parallel_move_resolver.scm > build/test_parallel_move_resolver_runner.scm
	@$(RUN_SCHEME) build/test_parallel_move_resolver_runner.scm

test_hot_cold_block_splitting: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) tests/test_hot_cold_block_splitting.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,lir/128_lir_branch_fusion.scm lir/130_lir.scm lir/133a_lir_window_dse.scm lir/133b_lir_liveness_forward.scm lir/133c_lir_regalloc.scm lir/133d_lir_c99_opt.scm lir/133_lir_peephole.scm backend/140a_x86_isel.scm backend/140c_x86_layout.scm tests/test_hot_cold_block_splitting.scm)
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) tests/test_hot_cold_block_splitting.scm > build/test_hot_cold_block_splitting_runner.scm
	@$(RUN_SCHEME) build/test_hot_cold_block_splitting_runner.scm

test_general_inliner_fixpoint: build/compiler_passes.scm $(PASS_COMMON) tests/test_general_inliner_fixpoint.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,frontend/050_cp0.scm frontend/060_lvn.scm frontend/frontend_lang.scm compiler/pass_manager.scm tests/test_general_inliner_fixpoint.scm)
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_general_inliner_fixpoint.scm > build/test_general_inliner_fixpoint_runner.scm
	@$(RUN_SCHEME) build/test_general_inliner_fixpoint_runner.scm

test_0cfa_devirt_monomorph: build/compiler_passes.scm $(PASS_COMMON) tests/test_0cfa_devirt_monomorph.scm
	@mkdir -p build
	$(call LINT_SEXPR_CHECK,frontend/080_annotator.scm frontend/090_rtyper.scm frontend/110_closure_convert.scm compiler/module_header.scm tests/test_0cfa_devirt_monomorph.scm)
	cat build/compiler_passes.scm $(PASS_COMMON) tests/test_0cfa_devirt_monomorph.scm > build/test_0cfa_devirt_monomorph_runner.scm
	@$(RUN_SCHEME) build/test_0cfa_devirt_monomorph_runner.scm

test_value_representation: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) tests/test_value_representation.scm > build/test_value_representation_runner.scm
	@$(RUN_SCHEME) build/test_value_representation_runner.scm

test_inline_asm: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON)
	@mkdir -p build
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) tests/test_inline_asm.scm > build/test_inline_asm_runner.scm
	@$(RUN_SCHEME) build/test_inline_asm_runner.scm

test_ir_serialization: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON)
	@mkdir -p build
	@rm -f build/tmp_sbi_*
	cat build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) tests/test_ir_serialization.scm > build/test_ir_serialization_runner.scm
	@$(RUN_SCHEME) build/test_ir_serialization_runner.scm
	@rm -f build/tmp_sbi_*




define RUN_AOT_STDLIB_TEST
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/$(1)_input.scm
	@cat lib/stdlib_macros.scm $(2) >> build/$(1)_input.scm
	$(ULISP_COMPILER) build/$(1)_input.scm > build/$(1).s
	$(AS) $(ASFLAGS) build/$(1).s -o build/$(1).o
	$(LD) $(LDFLAGS) build/$(1).o build/ulisp_stdlib.o -o build/$(1)
	./build/$(1)
endef

test_exceptions: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_exn,tests/test_exceptions.scm)

test_values: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_values,tests/test_values.scm)

test_call_cc: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_call_cc,tests/test_call_cc.scm)

test_eqv: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_eqv,tests/test_eqv.scm)

test_syntax_rules: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_syntax_rules,tests/test_syntax_rules.scm)

test_let_syntax: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_let_syntax.scm > build/test_let_syntax_input.scm
	$(ULISP_COMPILER) build/test_let_syntax_input.scm > build/test_let_syntax.s
	$(AS) $(ASFLAGS) build/test_let_syntax.s -o build/test_let_syntax.o
	$(LD) $(LDFLAGS) build/test_let_syntax.o -o build/test_let_syntax
	./build/test_let_syntax

test_ports: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_ports,tests/test_ports.scm)

test_phase1_r7rs: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_phase1_r7rs.scm > build/test_phase1_r7rs_input.scm
	$(ULISP_COMPILER) build/test_phase1_r7rs_input.scm > build/test_phase1_r7rs.s
	$(AS) $(ASFLAGS) build/test_phase1_r7rs.s -o build/test_phase1_r7rs.o
	$(LD) $(LDFLAGS) build/test_phase1_r7rs.o -o build/test_phase1_r7rs
	./build/test_phase1_r7rs


test_reader_eof: $(COMPILER_DEP) build/ulisp_stdlib.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/test_reader_eof_input.scm
	@cat lib/stdlib_macros.scm tests/test_reader_eof.scm >> build/test_reader_eof_input.scm
	$(ULISP_COMPILER) build/test_reader_eof_input.scm > build/test_reader_eof.s
	$(AS) $(ASFLAGS) build/test_reader_eof.s -o build/test_reader_eof.o
	$(LD) $(LDFLAGS) build/test_reader_eof.o build/ulisp_stdlib.o -o build/test_reader_eof
	./build/test_reader_eof < /dev/null

test_cli_diagnostics: $(ULISP_BOOT)
	@bash tests/test_cli_diagnostics.sh

# Kept on ULISP_STD_LIBS: (!allow-extern #t) emits direct ulisp_fn_* refs for exported define-library record accessors
test_record: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_record.scm > build/test_record_input.scm
	$(ULISP_COMPILER) build/test_record_input.scm > build/test_record.s
	$(AS) $(ASFLAGS) build/test_record.s -o build/test_record.o
	$(LD) $(LDFLAGS) build/test_record.o -o build/test_record
	./build/test_record

test_promise: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_promise,tests/test_promise.scm)

test_case_lambda: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_case_lambda,tests/test_case_lambda.scm)

test_stdlib: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_stdlib,tests/test_stdlib_r7rs.scm)

test_base_procedures: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_base_procedures,tests/test_base_procedures.scm)

test_srfi1: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_srfi1,tests/test_srfi1.scm)

test_srfi_133: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_srfi_133,lib/srfi/133.scm tests/test_srfi_133.scm)

test_srfi_151: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_srfi_151,tests/test_srfi_151.scm)

test_srfi_143: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_srfi_143,lib/fixnum.scm tests/test_srfi_143.scm)

test_yellow_docket_macros: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_yellow_docket_macros,tests/test_yellow_docket_macros.scm)

test_srfi_115: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_srfi_115,lib/regex.scm tests/test_srfi_115.scm)

# Kept on ULISP_STD_LIBS: (!allow-extern #t) emits direct ulisp_fn_* refs for make-parameter bindings in lib/json.scm
test_srfi_180: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) lib/json.scm tests/test_srfi_180.scm > build/test_srfi_180_input.scm
	$(ULISP_COMPILER) build/test_srfi_180_input.scm > build/test_srfi_180.s
	$(AS) $(ASFLAGS) build/test_srfi_180.s -o build/test_srfi_180.o
	$(LD) $(LDFLAGS) build/test_srfi_180.o -o build/test_srfi_180
	./build/test_srfi_180

test_srfi_214: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_srfi_214,lib/flexvector.scm tests/test_srfi_214.scm)

test_srfi_189: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) lib/maybe.scm tests/test_srfi_189.scm > build/test_srfi_189_input.scm
	$(ULISP_COMPILER) build/test_srfi_189_input.scm > build/test_srfi_189.s
	$(AS) $(ASFLAGS) build/test_srfi_189.s -o build/test_srfi_189.o
	$(LD) $(LDFLAGS) build/test_srfi_189.o -o build/test_srfi_189
	./build/test_srfi_189

# Kept on ULISP_STD_LIBS: (!allow-extern #t) emits direct ulisp_fn_* refs for procedure alias bindings (list->rlist/rlist->list)
test_srfi_101: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) lib/rlist.scm tests/test_srfi_101.scm > build/test_srfi_101_input.scm
	$(ULISP_COMPILER) build/test_srfi_101_input.scm > build/test_srfi_101.s
	$(AS) $(ASFLAGS) build/test_srfi_101.s -o build/test_srfi_101.o
	$(LD) $(LDFLAGS) build/test_srfi_101.o -o build/test_srfi_101
	./build/test_srfi_101

test_srfi_135: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_srfi_135,lib/text.scm tests/test_srfi_135.scm)

test_gc_ephemeron: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_gc_ephemeron.scm > build/test_gc_ephemeron_input.scm
	$(ULISP_COMPILER) build/test_gc_ephemeron_input.scm > build/test_gc_ephemeron.s
	$(AS) $(ASFLAGS) build/test_gc_ephemeron.s -o build/test_gc_ephemeron.o
	$(LD) $(LDFLAGS) build/test_gc_ephemeron.o -o build/test_gc_ephemeron
	./build/test_gc_ephemeron

test_hashtable: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_hashtable,tests/test_hashtable.scm)

test_letrec_star: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_letrec_star,tests/test_letrec_star.scm)

# Kept on ULISP_STD_LIBS: ulisp_stdlib.o does not initialize current-output-port parameter cells across separate objects
test_file_port: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_file_port.scm > build/test_file_port_input.scm
	$(ULISP_COMPILER) build/test_file_port_input.scm > build/test_file_port.s
	$(AS) $(ASFLAGS) build/test_file_port.s -o build/test_file_port.o
	$(LD) $(LDFLAGS) build/test_file_port.o -o build/test_file_port
	./build/test_file_port

test_string_to_number: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_string_to_number,tests/test_string_to_number.scm)

# Kept on ULISP_STD_LIBS: (!allow-extern #t) emits direct ulisp_fn_* refs for top-level procedure aliases (define my-max max)
test_max_min: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_max_min.scm > build/test_max_min_input.scm
	$(ULISP_COMPILER) build/test_max_min_input.scm > build/test_max_min.s
	$(AS) $(ASFLAGS) build/test_max_min.s -o build/test_max_min.o
	$(LD) $(LDFLAGS) build/test_max_min.o -o build/test_max_min
	./build/test_max_min

test_format: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_format,tests/test_format.scm)

test_sort: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_sort,tests/test_sort.scm)

test_bignum: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_bignum,tests/test_bignum.scm)

test_ieee754: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_ieee754,tests/test_ieee754.scm)

test_printer: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_printer,tests/test_printer.scm)

test_char: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_char,tests/test_char.scm)

test_process_context: $(COMPILER_DEP) build/ulisp_stdlib.o
	$(call RUN_AOT_STDLIB_TEST,test_process_context,tests/test_process_context.scm)

test_eval_load_repl: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_eval_load_repl.scm > build/test_eval_load_repl_input.scm
	$(ULISP_COMPILER) build/test_eval_load_repl_input.scm > build/test_eval_load_repl.s
	$(AS) $(ASFLAGS) build/test_eval_load_repl.s -o build/test_eval_load_repl.o
	$(LD) $(LDFLAGS) build/test_eval_load_repl.o -o build/test_eval_load_repl
	./build/test_eval_load_repl

test_r7rs_cond_expand: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_r7rs_cond_expand.scm > build/test_r7rs_cond_expand_input.scm
	$(ULISP_COMPILER) build/test_r7rs_cond_expand_input.scm > build/test_r7rs_cond_expand.s
	$(AS) $(ASFLAGS) build/test_r7rs_cond_expand.s -o build/test_r7rs_cond_expand.o
	$(LD) $(LDFLAGS) build/test_r7rs_cond_expand.o -o build/test_r7rs_cond_expand
	./build/test_r7rs_cond_expand

test_r7rs_include_ci: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_r7rs_include_ci.scm > build/test_r7rs_include_ci_input.scm
	$(ULISP_COMPILER) build/test_r7rs_include_ci_input.scm > build/test_r7rs_include_ci.s
	$(AS) $(ASFLAGS) build/test_r7rs_include_ci.s -o build/test_r7rs_include_ci.o
	$(LD) $(LDFLAGS) build/test_r7rs_include_ci.o -o build/test_r7rs_include_ci
	./build/test_r7rs_include_ci

test_r7rs_bytevector_ports: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_r7rs_bytevector_ports.scm > build/test_r7rs_bytevector_ports_input.scm
	$(ULISP_COMPILER) build/test_r7rs_bytevector_ports_input.scm > build/test_r7rs_bytevector_ports.s
	$(AS) $(ASFLAGS) build/test_r7rs_bytevector_ports.s -o build/test_r7rs_bytevector_ports.o
	$(LD) $(LDFLAGS) build/test_r7rs_bytevector_ports.o -o build/test_r7rs_bytevector_ports
	./build/test_r7rs_bytevector_ports

test_r7rs_time: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_r7rs_time.scm > build/test_r7rs_time_input.scm
	$(ULISP_COMPILER) build/test_r7rs_time_input.scm > build/test_r7rs_time.s
	$(AS) $(ASFLAGS) build/test_r7rs_time.s -o build/test_r7rs_time.o
	$(LD) $(LDFLAGS) build/test_r7rs_time.o -o build/test_r7rs_time
	./build/test_r7rs_time

test_srfi_141_division: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_srfi_141_division.scm > build/test_srfi_141_division_input.scm
	$(ULISP_COMPILER) build/test_srfi_141_division_input.scm > build/test_srfi_141_division.s
	$(AS) $(ASFLAGS) build/test_srfi_141_division.s -o build/test_srfi_141_division.o
	$(LD) $(LDFLAGS) build/test_srfi_141_division.o -o build/test_srfi_141_division
	./build/test_srfi_141_division

test_srfi_111_boxes: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_srfi_111_boxes.scm > build/test_srfi_111_boxes_input.scm
	$(ULISP_COMPILER) build/test_srfi_111_boxes_input.scm > build/test_srfi_111_boxes.s
	$(AS) $(ASFLAGS) build/test_srfi_111_boxes.s -o build/test_srfi_111_boxes.o
	$(LD) $(LDFLAGS) build/test_srfi_111_boxes.o -o build/test_srfi_111_boxes
	./build/test_srfi_111_boxes

test_srfi_145_assume: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_srfi_145_assume.scm > build/test_srfi_145_assume_input.scm
	$(ULISP_COMPILER) build/test_srfi_145_assume_input.scm > build/test_srfi_145_assume.s
	$(AS) $(ASFLAGS) build/test_srfi_145_assume.s -o build/test_srfi_145_assume.o
	$(LD) $(LDFLAGS) build/test_srfi_145_assume.o -o build/test_srfi_145_assume
	./build/test_srfi_145_assume

test_srfi_64: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_srfi_64.scm > build/test_srfi_64_input.scm
	$(ULISP_COMPILER) build/test_srfi_64_input.scm > build/test_srfi_64.s
	$(AS) $(ASFLAGS) build/test_srfi_64.s -o build/test_srfi_64.o
	$(LD) $(LDFLAGS) build/test_srfi_64.o -o build/test_srfi_64
	./build/test_srfi_64

test_srfi_78: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_srfi_78.scm > build/test_srfi_78_input.scm
	$(ULISP_COMPILER) build/test_srfi_78_input.scm > build/test_srfi_78.s
	$(AS) $(ASFLAGS) build/test_srfi_78.s -o build/test_srfi_78.o
	$(LD) $(LDFLAGS) build/test_srfi_78.o -o build/test_srfi_78
	./build/test_srfi_78

test_srfi_252: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_srfi_252.scm > build/test_srfi_252_input.scm
	$(ULISP_COMPILER) build/test_srfi_252_input.scm > build/test_srfi_252.s
	$(AS) $(ASFLAGS) build/test_srfi_252.s -o build/test_srfi_252.o
	$(LD) $(LDFLAGS) build/test_srfi_252.o -o build/test_srfi_252
	./build/test_srfi_252

test_comparator: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_comparator.scm > build/test_comparator_input.scm
	$(ULISP_COMPILER) build/test_comparator_input.scm > build/test_comparator.s
	$(AS) $(ASFLAGS) build/test_comparator.s -o build/test_comparator.o
	$(LD) $(LDFLAGS) build/test_comparator.o -o build/test_comparator
	./build/test_comparator

test_set: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) lib/set.scm tests/test_set.scm > build/test_set_input.scm
	$(ULISP_COMPILER) build/test_set_input.scm > build/test_set.s
	$(AS) $(ASFLAGS) build/test_set.s -o build/test_set.o
	$(LD) $(LDFLAGS) build/test_set.o -o build/test_set
	./build/test_set

test_srfi_41_streams: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) lib/stream.scm tests/test_srfi_41_streams.scm > build/test_srfi_41_streams_input.scm
	$(ULISP_COMPILER) build/test_srfi_41_streams_input.scm > build/test_srfi_41_streams.s
	$(AS) $(ASFLAGS) build/test_srfi_41_streams.s -o build/test_srfi_41_streams.o
	$(LD) $(LDFLAGS) build/test_srfi_41_streams.o -o build/test_srfi_41_streams
	./build/test_srfi_41_streams

test_generator: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) lib/generator.scm tests/test_generator.scm > build/test_generator_input.scm
	$(ULISP_COMPILER) build/test_generator_input.scm > build/test_generator.s
	$(AS) $(ASFLAGS) build/test_generator.s -o build/test_generator.o
	$(LD) $(LDFLAGS) build/test_generator.o -o build/test_generator
	./build/test_generator

test_list_queue_lseq: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) lib/generator.scm lib/list-queue.scm lib/lseq.scm tests/test_list_queue_lseq.scm > build/test_list_queue_lseq_input.scm
	$(ULISP_COMPILER) build/test_list_queue_lseq_input.scm > build/test_list_queue_lseq.s
	$(AS) $(ASFLAGS) build/test_list_queue_lseq.s -o build/test_list_queue_lseq.o
	$(LD) $(LDFLAGS) build/test_list_queue_lseq.o -o build/test_list_queue_lseq
	./build/test_list_queue_lseq

test_charset: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) lib/charset.scm tests/test_charset.scm > build/test_charset_input.scm
	$(ULISP_COMPILER) build/test_charset_input.scm > build/test_charset.s
	$(AS) $(ASFLAGS) build/test_charset.s -o build/test_charset.o
	$(LD) $(LDFLAGS) build/test_charset.o -o build/test_charset
	./build/test_charset

test_mapping: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) lib/mapping.scm tests/test_mapping.scm > build/test_mapping_input.scm
	$(ULISP_COMPILER) build/test_mapping_input.scm > build/test_mapping.s
	$(AS) $(ASFLAGS) build/test_mapping.s -o build/test_mapping.o
	$(LD) $(LDFLAGS) build/test_mapping.o -o build/test_mapping
	./build/test_mapping

test_ilist_ideque: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) lib/ilist.scm lib/ideque.scm tests/test_ilist_ideque.scm > build/test_ilist_ideque_input.scm
	$(ULISP_COMPILER) build/test_ilist_ideque_input.scm > build/test_ilist_ideque.s
	$(AS) $(ASFLAGS) build/test_ilist_ideque.s -o build/test_ilist_ideque.o
	$(LD) $(LDFLAGS) build/test_ilist_ideque.o -o build/test_ilist_ideque
	./build/test_ilist_ideque

test_gc_growth: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_gc_growth.scm > build/test_gc_growth_input.scm
	$(ULISP_COMPILER) build/test_gc_growth_input.scm > build/test_gc_growth.s
	$(AS) $(ASFLAGS) build/test_gc_growth.s -o build/test_gc_growth.o
	$(LD) $(LDFLAGS) build/test_gc_growth.o -o build/test_gc_growth
	./build/test_gc_growth

test_gc_profile: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_gc_profile.scm > build/test_gc_profile_input.scm
	$(ULISP_COMPILER) build/test_gc_profile_input.scm > build/test_gc_profile.s
	$(AS) $(ASFLAGS) build/test_gc_profile.s -o build/test_gc_profile.o
	$(LD) $(LDFLAGS) build/test_gc_profile.o -o build/test_gc_profile
	@echo "--- 1. Testing Default (Standard) Profile ---"
	env -u ULISP_GC_PROFILE ./build/test_gc_profile
	@echo "--- 2. Testing ULISP_GC_PROFILE=compiler ---"
	ULISP_GC_PROFILE=compiler ./build/test_gc_profile
	@echo "--- 2b. Testing ULISP_GC_PROFILE=compiler with ULISP_COMPILER_ARENA_MB=2048 & 1024 ---"
	ULISP_GC_PROFILE=compiler ULISP_COMPILER_ARENA_MB=2048 ./build/test_gc_profile
	ULISP_GC_PROFILE=compiler ULISP_COMPILER_ARENA_MB=1024 ./build/test_gc_profile
	@echo "--- 3. Testing ULISP_GC_PROFILE=server ---"
	ULISP_GC_PROFILE=server ./build/test_gc_profile

test_gc_hybrid: $(COMPILER_DEP)
	@mkdir -p build
	cat $(ULISP_STD_LIBS) tests/test_gc_hybrid.scm > build/test_gc_hybrid_input.scm
	$(ULISP_COMPILER) build/test_gc_hybrid_input.scm > build/test_gc_hybrid.s
	$(AS) $(ASFLAGS) build/test_gc_hybrid.s -o build/test_gc_hybrid.o
	$(LD) $(LDFLAGS) build/test_gc_hybrid.o -o build/test_gc_hybrid
	@echo "--- 1. Testing Hybrid Exact-Conservative Scanning (Standard) ---"
	./build/test_gc_hybrid
	@echo "--- 2. Testing Hybrid Scanning with DEBUG_GC=1 ---"
	DEBUG_GC=1 ./build/test_gc_hybrid

test_gc_stress: $(COMPILER_DEP)
	@mkdir -p build
	@echo "--- 1. Testing Native x86-64 Backend with ULISP_GC_STRESS=1 ---"
	cat $(ULISP_STD_LIBS) tests/test_gc_stress.scm > build/test_gc_stress_input.scm
	$(ULISP_COMPILER) build/test_gc_stress_input.scm > build/test_gc_stress_native.s
	$(AS) $(ASFLAGS) build/test_gc_stress_native.s -o build/test_gc_stress_native.o
	$(LD) $(LDFLAGS) build/test_gc_stress_native.o -o build/test_gc_stress_native
	ULISP_GC_STRESS=1 ./build/test_gc_stress_native
	@echo "--- 2. Testing Native x86-64 Backend with (!gc stress) Directive ---"
	echo '(!gc stress)' > build/test_gc_stress_directive_input.scm
	cat $(ULISP_STD_LIBS) tests/test_gc_stress.scm >> build/test_gc_stress_directive_input.scm
	$(ULISP_COMPILER) build/test_gc_stress_directive_input.scm > build/test_gc_stress_directive.s
	$(AS) $(ASFLAGS) build/test_gc_stress_directive.s -o build/test_gc_stress_directive.o
	$(LD) $(LDFLAGS) build/test_gc_stress_directive.o -o build/test_gc_stress_directive
	./build/test_gc_stress_directive
	@echo "--- 3. Testing Portable C Backend with ULISP_GC_STRESS=1 ---"
	echo '(!target c)' > build/test_gc_stress_c_input.scm
	cat lib/list.scm lib/char.scm lib/string.scm lib/vector.scm tests/test_gc_stress.scm >> build/test_gc_stress_c_input.scm
	$(ULISP_COMPILER) build/test_gc_stress_c_input.scm > build/test_gc_stress_c.c
	$(CC) $(CFLAGS) build/test_gc_stress_c.c -o build/test_gc_stress_c
	ULISP_GC_STRESS=1 ./build/test_gc_stress_c
	@echo "--- 4. Testing Portable C Backend with (!gc stress) Directive ---"
	echo '(!target c)' > build/test_gc_stress_c_directive_input.scm
	echo '(!gc stress)' >> build/test_gc_stress_c_directive_input.scm
	cat lib/list.scm lib/char.scm lib/string.scm lib/vector.scm tests/test_gc_stress.scm >> build/test_gc_stress_c_directive_input.scm
	$(ULISP_COMPILER) build/test_gc_stress_c_directive_input.scm > build/test_gc_stress_c_directive.c
	$(CC) $(CFLAGS) build/test_gc_stress_c_directive.c -o build/test_gc_stress_c_directive
	./build/test_gc_stress_c_directive

test_freestanding: compiler
	@echo "=== Running Zero-libc Bare-Metal Freestanding Tests ==="
	@PYTHONPATH=$(ROOT_DIR) $(PYTHON) -m pytest $(ROOT_DIR)/tests/test_bare_metal_ulisp.py -v

test_freestanding_syscall: compiler
	@echo "=== Running Zero-libc Bare-Metal Freestanding Raw Syscall Test ==="
	@PYTHONPATH=$(ROOT_DIR) $(PYTHON) -m pytest $(ROOT_DIR)/tests/test_bare_metal_ulisp.py -k test_bare_metal_raw_syscall_suite -v

test_freestanding_gc: compiler
	@echo "=== Running Zero-libc Bare-Metal Freestanding Demand-Paged BSS GC Test ==="
	@PYTHONPATH=$(ROOT_DIR) $(PYTHON) -m pytest $(ROOT_DIR)/tests/test_bare_metal_ulisp.py -k test_bare_metal_freestanding_gc_suite -v

test_freestanding_e2e: compiler
	@echo "=== Running Zero-libc Bare-Metal Freestanding E2E Test Suite ==="
	@bash tests/test_freestanding_e2e.sh

test_c_windows: build/compiler_passes.scm $(PASS_COMMON)
	@echo "=== Running ULisp C99 Backend Windows (MinGW-w64 / Wine64) Tests ==="
	@mkdir -p build
	@cat build/compiler_passes.scm $(PASS_COMMON) tests/test_c_backend_windows.scm > build/test_c_windows_runner.scm
	@$(RUN_SCHEME) build/test_c_windows_runner.scm
	@rm -f build/test_c_windows_runner.scm
	@echo "SUCCESS: ULisp C99 Backend Windows Tests PASSED!"

test_c_clang: build/compiler_passes.scm $(PASS_COMMON)
	@echo "=== Running ULisp C99 Backend Clang (macOS / Linux) Tests ==="
	@mkdir -p build
	@cat build/compiler_passes.scm $(PASS_COMMON) tests/test_c_backend_clang.scm > build/test_c_clang_runner.scm
	@$(RUN_SCHEME) build/test_c_clang_runner.scm
	@rm -f build/test_c_clang_runner.scm
	@echo "SUCCESS: ULisp C99 Backend Clang Tests PASSED!"

test_c_macos: test_c_clang

test_c: compiler
	./test_c.sh

core: build/ulisp_core.scm

build/ulisp_core.scm: entry_core.scm $(ULISP_STD_LIBS) compiler.scm
	@mkdir -p build
	cp entry_core.scm $@

build/compiler_input.scm: compiler_entry.scm $(PASSES)
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > $@
	@cat compiler_entry.scm >> $@

build/stage1_compiler.s: compiler.scm build/compiler_input.scm
	@mkdir -p build
	@if [ -x "$(ULISP_BOOT)" ] && [ "$(FULL_BOOTSTRAP)" != "1" ]; then \
		echo "=== Stage 1: Fast compiling compiler_entry.scm with native seed $(ULISP_BOOT) ==="; \
		./$(ULISP_BOOT) < build/compiler_input.scm > $@; \
	else \
		echo "=== Stage 1: Compiling compiler_entry.scm with ILisp $(ILISP) ==="; \
		$(RUN_SCHEME) compiler.scm < build/compiler_input.scm > $@; \
	fi
	@cp -f $@ build/stage1.s

build/stage1_compiler.o: build/stage1_compiler.s
	$(AS) $(ASFLAGS) $< -o $@

build/scheme-stage1: build/ulisp_stdlib.o build/stage1_compiler.o
	$(LD) $(LDFLAGS) $^ -o $@

stage1: build/scheme-stage1
bootstrap_stage1: stage1

build/stage2_compiler.s: build/scheme-stage1 build/compiler_input.scm
	@mkdir -p build
	./build/scheme-stage1 < build/compiler_input.scm > $@
	@cp -f $@ build/stage2.s

build/stage2_compiler.o: build/stage2_compiler.s
	$(AS) $(ASFLAGS) $< -o $@

build/scheme-stage2: build/ulisp_stdlib.o build/stage2_compiler.o
	$(LD) $(LDFLAGS) $^ -o $@

stage2: build/scheme-stage2
bootstrap_stage2: stage2

build/stage3_compiler.s: build/scheme-stage2 build/compiler_input.scm
	@mkdir -p build
	./build/scheme-stage2 < build/compiler_input.scm > $@
	@cp -f $@ build/stage3.s

build/stage3_compiler.o: build/stage3_compiler.s
	$(AS) $(ASFLAGS) $< -o $@

build/scheme-stage3: build/ulisp_stdlib.o build/stage3_compiler.o
	$(LD) $(LDFLAGS) $^ -o $@

stage3: build/scheme-stage3
bootstrap_stage3: stage3

BOOTSTRAP_MEM_PER_JOB_MB ?= 2000
BOOTSTRAP_JOBS ?= $(shell cpu=$$(nproc 2>/dev/null || echo 4); mem_kb=$$(awk '/^MemAvailable:/ {print $$2; exit}' /proc/meminfo 2>/dev/null || echo 0); if [ "$${mem_kb:-0}" -gt 0 ]; then mj=$$(( mem_kb / ($(BOOTSTRAP_MEM_PER_JOB_MB) * 1024) )); [ "$$mj" -lt 1 ] && mj=1; [ "$$mj" -lt "$$cpu" ] && echo "$$mj" || echo "$$cpu"; else echo "$$cpu"; fi)
BOOTSTRAP_JFLAG = $(if $(filter -j% --jobserver%,$(MAKEFLAGS)),,-j$(BOOTSTRAP_JOBS))

ifeq ($(MONOLITHIC_BOOTSTRAP),1)
bootstrap_verify: bootstrap_verify_monolithic
else
bootstrap_verify: bootstrap_verify_modular
endif

bootstrap_verify_monolithic: stage2 stage3
	@echo "=== Verifying 3-Stage Monolithic Bootstrap Fixed Point (stage2_compiler.s vs stage3_compiler.s) ==="
	@if cmp -s build/stage2_compiler.s build/stage3_compiler.s; then \
		echo "SUCCESS: Fixed-point convergence confirmed (Stage 2 and Stage 3 outputs are bit-for-bit identical)!"; \
		mkdir -p bin; \
		cp -f build/scheme-stage3 bin/ulisp-boot; \
		if command -v $(OBJCOPY) >/dev/null 2>&1 && command -v $(STRIP) >/dev/null 2>&1; then \
			rm -f bin/ulisp-boot.debug && \
			$(OBJCOPY) --only-keep-debug bin/ulisp-boot bin/ulisp-boot.debug && \
			$(STRIP) --strip-all bin/ulisp-boot && \
			(cd bin && $(OBJCOPY) --add-gnu-debuglink=ulisp-boot.debug ulisp-boot); \
		fi; \
		cp -f build/scheme-stage3 build/ulisp-fast; \
		chmod +x bin/ulisp-boot build/ulisp-fast; \
		echo "Seed binary bin/ulisp-boot updated successfully."; \
	else \
		echo "FAILURE: Discrepancy detected between stage2_compiler.s and stage3_compiler.s"; \
		diff -u build/stage2_compiler.s build/stage3_compiler.s | head -n 50; \
		exit 1; \
	fi

# --- SCM to x86_64 Assembly Compilation Macro ---
# Prioritizes:
# 1. Verified seed binary bin/ulisp-boot (fastest & most stable host)
# 2. Fully self-hosted modular binary build/ulisp-modular
# 3. Intermediate split binary build/ulisp-fast
# 4. Bootstrap stages (stage2 -> stage1)
# 5. External host Scheme (gosh -> python/ilisp)
define COMPILE_SCM_TO_S
	@if [ -n "$(STAGE1_COMPILE_CMD)" ]; then \
		$(STAGE1_COMPILE_CMD) < $(1) > $(2); \
	elif [ -x "$(ULISP_BOOT)" ] && [ "$(FULL_BOOTSTRAP)" != "1" ]; then \
		env ULISP_GC_PROFILE=compiler ./$(ULISP_BOOT) < $(1) > $(2); \
	elif [ -x "build/ulisp-modular" ]; then \
		env ULISP_GC_PROFILE=compiler ./build/ulisp-modular < $(1) > $(2); \
	elif [ -x "build/ulisp-fast" ]; then \
		env ULISP_GC_PROFILE=compiler ./build/ulisp-fast < $(1) > $(2); \
	elif [ -x "build/scheme-stage2" ]; then \
		env ULISP_GC_PROFILE=compiler ./build/scheme-stage2 < $(1) > $(2); \
	elif [ -x "build/scheme-stage1" ]; then \
		env ULISP_GC_PROFILE=compiler ./build/scheme-stage1 < $(1) > $(2); \
	else \
		$(RUN_SCHEME) compiler.scm < $(1) > $(2); \
	fi
endef

build/stdlib_input.scm: stdlib_entry.scm $(ULISP_STD_LIBS)
	@mkdir -p build
	@echo "(!gc none) (!module #t) (!disable-pass pass-synapse-inject-safepoints)" > $@
	@cat stdlib_entry.scm >> $@

# --- Modular 2-Split Static Linking Targets (Issue #607) ---
build/ulisp_stdlib.s: build/stdlib_input.scm
	@mkdir -p build
	@echo "=== Compiling Standard Library Module (stdlib_entry.scm) ==="
	$(call COMPILE_SCM_TO_S,build/stdlib_input.scm,$@)

build/ulisp_stdlib.o: build/ulisp_stdlib.s
	$(call ASSEMBLE_S_TO_O,$<,$@)

build/ulisp_stdlib_aarch64.s: stdlib_entry.scm $(ULISP_STD_LIBS) | compiler.scm
	@mkdir -p build
	@echo "=== Compiling AArch64 Standard Library Module (stdlib_entry.scm) ==="
	@echo "(!gc none) (!module #t) (!disable-pass pass-synapse-inject-safepoints)" > build/stdlib_aarch64_input.scm
	@cat stdlib_entry.scm >> build/stdlib_aarch64_input.scm
	cd $(ROOT_DIR) && $(RUN_SCHEME) ulisp/compiler.scm --target=aarch64 < ulisp/build/stdlib_aarch64_input.scm > ulisp/build/ulisp_stdlib_aarch64.s

build/ulisp_stdlib_aarch64.o: build/ulisp_stdlib_aarch64.s
	$(CROSS_AS_AARCH64) -march=armv8.1-a $< -o $@

build/ulisp_compiler.s: compiler.scm compiler_entry.scm $(COMPILER_BASE) $(FRONTEND_PASSES) $(LIR_PASSES) $(BACKEND_PASSES) compiler/driver.scm
	@mkdir -p build
	@echo "=== Compiling Compiler Module (compiler_entry.scm) ==="
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/compiler_input.scm
	@cat compiler_entry.scm >> build/compiler_input.scm
	$(call COMPILE_SCM_TO_S,build/compiler_input.scm,$@)

build/ulisp_compiler.o: build/ulisp_compiler.s
	$(AS) $(ASFLAGS) $< -o $@

build/ulisp-fast: build/ulisp_stdlib.o build/ulisp_compiler.o
	@mkdir -p build
	@echo "=== Statically Linking Split Objects (ulisp_stdlib.o + ulisp_compiler.o) ==="
	$(LD) $(LDFLAGS) $^ -o $@

test_split_link: build/ulisp-fast build/ulisp_stdlib.o
	@echo "=== Verifying 2-Split Statically Linked Compiler Binary (build/ulisp-fast) ==="
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/test_split_input.scm
	@cat lib/stdlib_macros.scm >> build/test_split_input.scm
	@echo '(display "Hello from split-linked ULisp!\n") (display (+ 123 456)) (newline)' >> build/test_split_input.scm
	./build/ulisp-fast build/test_split_input.scm > build/test_split.s
	$(AS) $(ASFLAGS) build/test_split.s -o build/test_split.o
	$(LD) $(LDFLAGS) build/test_split.o build/ulisp_stdlib.o -o build/test_split
	@echo "Executing compiled test binary:"
	@res=$$(./build/test_split | tr -d '\r\n'); \
	echo "Output: $$res"; \
	test "$$res" = "Hello from split-linked ULisp!579"
	@echo "SUCCESS: 2-split static linking verification PASSED!"

# --- Modular Separate Compilation & Incremental Build (Issue #608 & Issue #778) ---
# Issue #951: The compiler itself is single-threaded (no task spawning / scheduler use),
# so safepoint injection is disabled for every compiler module (mfence-only polls are pure overhead).
# Revisit this if the compiler is ever parallelized with synapse tasks.
build/meta/compiler_env.sbi: compiler/module_header.scm
	@mkdir -p build/meta
	cp $< $@

build/compiler_base_core_in.scm: $(COMPILER_BASE_CORE) build/meta/compiler_env.sbi
	@mkdir -p build
	@echo '(!gc none) (!module-name compiler_base_core) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/compiler_env.sbi")' > $@
	@cat $(COMPILER_BASE_CORE) >> $@

build/compiler_base_core.s: build/compiler_base_core_in.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== Compiling Compiler Base Core Module ==="
	$(call COMPILE_SCM_TO_S,build/compiler_base_core_in.scm,$@)

build/compiler_base_core.o: build/compiler_base_core.s
	$(AS) $(ASFLAGS) $< -o $@

build/compiler_base_proof_in.scm: $(COMPILER_BASE_PROOF) build/meta/compiler_env.sbi
	@mkdir -p build
	@echo '(!gc none) (!module-name compiler_base_proof) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/compiler_env.sbi")' > $@
	@cat $(COMPILER_BASE_PROOF) >> $@

build/compiler_base_proof.s: build/compiler_base_proof_in.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== Compiling Compiler Base Proof & Axiom Module ==="
	$(call COMPILE_SCM_TO_S,build/compiler_base_proof_in.scm,$@)

build/compiler_base_proof.o: build/compiler_base_proof.s
	$(AS) $(ASFLAGS) $< -o $@

build/compiler_base_runtime_in.scm: $(COMPILER_BASE_RUNTIME) build/meta/compiler_env.sbi
	@mkdir -p build
	@echo '(!gc none) (!module-name compiler_base_runtime) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/compiler_env.sbi")' > $@
	@cat $(COMPILER_BASE_RUNTIME) >> $@

build/compiler_base_runtime.s: build/compiler_base_runtime_in.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== Compiling Compiler Base Runtime & SBI Module ==="
	$(call COMPILE_SCM_TO_S,build/compiler_base_runtime_in.scm,$@)

build/compiler_base_runtime.o: build/compiler_base_runtime.s
	$(AS) $(ASFLAGS) $< -o $@

build/frontend_desugar_passes_in.scm: $(FRONTEND_DESUGAR_PASSES) build/meta/compiler_env.sbi
	@mkdir -p build
	@echo '(!gc none) (!module-name frontend_desugar_passes) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/compiler_env.sbi")' > $@
	@cat $(FRONTEND_DESUGAR_PASSES) >> $@

build/frontend_desugar_passes.s: build/frontend_desugar_passes_in.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== Compiling Frontend Desugar Passes Module ==="
	$(call COMPILE_SCM_TO_S,build/frontend_desugar_passes_in.scm,$@)

build/frontend_desugar_passes.o: build/frontend_desugar_passes.s
	$(AS) $(ASFLAGS) $< -o $@

build/frontend_opt_passes_in.scm: $(FRONTEND_OPT_PASSES) build/meta/compiler_env.sbi
	@mkdir -p build
	@echo '(!gc none) (!module-name frontend_opt_passes) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/compiler_env.sbi")' > $@
	@cat $(FRONTEND_OPT_PASSES) >> $@

build/frontend_opt_passes.s: build/frontend_opt_passes_in.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== Compiling Frontend Optimization & Closure Passes Module ==="
	$(call COMPILE_SCM_TO_S,build/frontend_opt_passes_in.scm,$@)

build/frontend_opt_passes.o: build/frontend_opt_passes.s
	$(AS) $(ASFLAGS) $< -o $@

build/lir_passes_in.scm: $(LIR_CORE_PASSES) build/meta/compiler_env.sbi
	@mkdir -p build
	@echo '(!gc none) (!module-name lir_passes) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/compiler_env.sbi")' > $@
	@cat $(LIR_CORE_PASSES) >> $@

build/lir_passes.s: build/lir_passes_in.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== Compiling LIR Core Passes Module ==="
	$(call COMPILE_SCM_TO_S,build/lir_passes_in.scm,$@)

build/lir_passes.o: build/lir_passes.s
	$(AS) $(ASFLAGS) $< -o $@

build/lir_ssa_passes_in.scm: $(LIR_SSA_PASSES) build/meta/compiler_env.sbi
	@mkdir -p build
	@echo '(!gc none) (!module-name lir_ssa_passes) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/compiler_env.sbi")' > $@
	@cat $(LIR_SSA_PASSES) >> $@

build/lir_ssa_passes.s: build/lir_ssa_passes_in.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== Compiling LIR SSA & Window/DSE Passes Module ==="
	$(call COMPILE_SCM_TO_S,build/lir_ssa_passes_in.scm,$@)

build/lir_ssa_passes.o: build/lir_ssa_passes.s
	$(AS) $(ASFLAGS) $< -o $@

build/lir_peep_passes_in.scm: $(LIR_PEEP_PASSES) build/meta/compiler_env.sbi
	@mkdir -p build
	@echo '(!gc none) (!module-name lir_peep_passes) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/compiler_env.sbi")' > $@
	@cat $(LIR_PEEP_PASSES) >> $@

build/lir_peep_passes.s: build/lir_peep_passes_in.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== Compiling LIR Peephole & Regalloc Passes Module ==="
	$(call COMPILE_SCM_TO_S,build/lir_peep_passes_in.scm,$@)

build/lir_peep_passes.o: build/lir_peep_passes.s
	$(AS) $(ASFLAGS) $< -o $@

build/lir_c99_opt_passes_in.scm: $(LIR_C99_OPT_PASSES) build/meta/compiler_env.sbi
	@mkdir -p build
	@echo '(!gc none) (!module-name lir_c99_opt_passes) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/compiler_env.sbi")' > $@
	@cat $(LIR_C99_OPT_PASSES) >> $@

build/lir_c99_opt_passes.s: build/lir_c99_opt_passes_in.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== Compiling LIR C99 Opt & Peephole Facade Module ==="
	$(call COMPILE_SCM_TO_S,build/lir_c99_opt_passes_in.scm,$@)

build/lir_c99_opt_passes.o: build/lir_c99_opt_passes.s
	$(AS) $(ASFLAGS) $< -o $@

build/backend_x86_codegen_in.scm: $(BACKEND_X86_CODEGEN_PASSES) build/meta/compiler_env.sbi
	@mkdir -p build
	@echo '(!gc none) (!module-name backend_x86_codegen) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/compiler_env.sbi")' > $@
	@cat $(BACKEND_X86_CODEGEN_PASSES) >> $@

build/backend_x86_codegen.s: build/backend_x86_codegen_in.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== Compiling Backend x86-64 Codegen Module ==="
	$(call COMPILE_SCM_TO_S,build/backend_x86_codegen_in.scm,$@)

build/backend_x86_codegen.o: build/backend_x86_codegen.s
	$(AS) $(ASFLAGS) $< -o $@

build/backend_x86_peephole_in.scm: $(BACKEND_X86_PEEPHOLE_PASSES) build/meta/compiler_env.sbi
	@mkdir -p build
	@echo '(!gc none) (!module-name backend_x86_peephole) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/compiler_env.sbi")' > $@
	@cat $(BACKEND_X86_PEEPHOLE_PASSES) >> $@

build/backend_x86_peephole.s: build/backend_x86_peephole_in.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== Compiling Backend x86-64 Peephole Module ==="
	$(call COMPILE_SCM_TO_S,build/backend_x86_peephole_in.scm,$@)

build/backend_x86_peephole.o: build/backend_x86_peephole.s
	$(AS) $(ASFLAGS) $< -o $@

build/backend_x86_elf_in.scm: $(BACKEND_X86_ELF_PASSES) build/meta/compiler_env.sbi
	@mkdir -p build
	@echo '(!gc none) (!module-name backend_x86_elf) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/compiler_env.sbi")' > $@
	@cat $(BACKEND_X86_ELF_PASSES) >> $@

build/backend_x86_elf.s: build/backend_x86_elf_in.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== Compiling Backend x86-64 ELF Assembler Module ==="
	$(call COMPILE_SCM_TO_S,build/backend_x86_elf_in.scm,$@)

build/backend_x86_elf.o: build/backend_x86_elf.s
	$(AS) $(ASFLAGS) $< -o $@

build/backend_multi_tools_in.scm: $(BACKEND_MULTI_TOOLS_PASSES) build/meta/compiler_env.sbi
	@mkdir -p build
	@echo '(!gc none) (!module-name backend_multi_tools) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/compiler_env.sbi")' > $@
	@cat $(BACKEND_MULTI_TOOLS_PASSES) >> $@

build/backend_multi_tools.s: build/backend_multi_tools_in.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== Compiling Backend AArch64/C & Verification Tools Module ==="
	$(call COMPILE_SCM_TO_S,build/backend_multi_tools_in.scm,$@)

build/backend_multi_tools.o: build/backend_multi_tools.s
	$(AS) $(ASFLAGS) $< -o $@

build/compiler_driver_in.scm: compiler/driver.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo '(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/compiler_env.sbi")' > $@
	@cat compiler/driver.scm >> $@

build/compiler_driver.s: build/compiler_driver_in.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== Compiling Driver Module ==="
	$(call COMPILE_SCM_TO_S,build/compiler_driver_in.scm,$@)

build/compiler_driver.o: build/compiler_driver.s
	$(AS) $(ASFLAGS) $< -o $@

MODULAR_COMPILER_OBJS = build/ulisp_stdlib.o \
                        build/compiler_base_core.o \
                        build/compiler_base_proof.o \
                        build/compiler_base_runtime.o \
                        build/frontend_desugar_passes.o \
                        build/frontend_opt_passes.o \
                        build/lir_passes.o \
                        build/lir_ssa_passes.o \
                        build/lir_peep_passes.o \
                        build/lir_c99_opt_passes.o \
                        build/backend_x86_codegen.o \
                        build/backend_x86_peephole.o \
                        build/backend_x86_elf.o \
                        build/backend_multi_tools.o \
                        build/compiler_driver.o

build/ulisp-modular: $(MODULAR_COMPILER_OBJS)
	@mkdir -p build bin
	@echo "=== Statically Linking Modular ULisp Binary ($@) ==="
	$(LD) $(LDFLAGS) $(MODULAR_COMPILER_OBJS) -o $@
	cp -f $@ bin/ulisp-modular
	$(call STRIP_WITH_DEBUG,bin/ulisp-modular)

# --- Native AOT C99 Compiler Driver Binary: bin/ulisp-cc (Issue #932) ---
build/c99_grammar_embedded.scm: $(ROOT_DIR)/tools/grammars/c99.peg scripts/embed_c99_grammar.py
	@mkdir -p build
	$(PYTHON) scripts/embed_c99_grammar.py --input $< --output $@

build/meta/c_driver_env.sbi: compiler/module_header.scm compiler/c_driver_module_header.scm
	@mkdir -p build/meta
	@$(PYTHON) scripts/lint_sexpr.py compiler/module_header.scm compiler/c_driver_module_header.scm
	cat $^ > $@

build/c99_vm_in.scm: vm/lir_interpreter.scm build/meta/c_driver_env.sbi
	@mkdir -p build
	@$(PYTHON) scripts/lint_sexpr.py vm/lir_interpreter.scm
	@echo '(!gc none) (!module-name c99_vm) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/c_driver_env.sbi")' > $@
	@cat vm/lir_interpreter.scm >> $@

build/c99_vm.s: build/c99_vm_in.scm $(COMPILER_DEP)
	@mkdir -p build
	@echo "=== Compiling C99 Reference LIR VM Module (c99_vm) ==="
	$(call COMPILE_SCM_TO_S,build/c99_vm_in.scm,$@)

build/c99_vm.o: build/c99_vm.s
	$(AS) $(ASFLAGS) $< -o $@

build/c99_frontend_in.scm: $(C99_FRONTEND_SOURCES) build/c99_grammar_embedded.scm build/meta/c_driver_env.sbi
	@mkdir -p build
	@$(PYTHON) scripts/lint_sexpr.py $(C99_FRONTEND_SOURCES)
	@echo '(!gc none) (!module-name c99_frontend) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/c_driver_env.sbi")' > $@
	@cat $(C99_FRONTEND_SOURCES) build/c99_grammar_embedded.scm >> $@

build/c99_frontend.s: build/c99_frontend_in.scm $(COMPILER_DEP)
	@mkdir -p build
	@echo "=== Compiling C99 Frontend & Embedded PEG Module (c99_frontend) ==="
	$(call COMPILE_SCM_TO_S,build/c99_frontend_in.scm,$@)

build/c99_frontend.o: build/c99_frontend.s
	$(AS) $(ASFLAGS) $< -o $@

build/c99_driver_in.scm: driver/c_driver.scm build/meta/c_driver_env.sbi
	@mkdir -p build
	@$(PYTHON) scripts/lint_sexpr.py driver/c_driver.scm
	@echo '(!gc none) (!module-name c99_driver) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/c_driver_env.sbi")' > $@
	@cat driver/c_driver.scm >> $@

build/c99_driver.s: build/c99_driver_in.scm $(COMPILER_DEP)
	@mkdir -p build
	@echo "=== Compiling C99 Driver Module (c99_driver) ==="
	$(call COMPILE_SCM_TO_S,build/c99_driver_in.scm,$@)

build/c99_driver.o: build/c99_driver.s
	$(AS) $(ASFLAGS) $< -o $@

build/c_driver_entry_in.scm: c_driver_entry.scm build/meta/c_driver_env.sbi
	@mkdir -p build
	@$(PYTHON) scripts/lint_sexpr.py c_driver_entry.scm
	@echo '(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints) (!import-sbi "build/meta/c_driver_env.sbi")' > $@
	@cat c_driver_entry.scm >> $@

build/c_driver_entry.s: build/c_driver_entry_in.scm $(COMPILER_DEP)
	@mkdir -p build
	@echo "=== Compiling C99 Driver Entrypoint (c_driver_entry) ==="
	$(call COMPILE_SCM_TO_S,build/c_driver_entry_in.scm,$@)

build/c_driver_entry.o: build/c_driver_entry.s
	$(AS) $(ASFLAGS) $< -o $@

C_DRIVER_OBJS = build/ulisp_stdlib.o \
                build/compiler_base_core.o \
                build/compiler_base_proof.o \
                build/compiler_base_runtime.o \
                build/frontend_desugar_passes.o \
                build/frontend_opt_passes.o \
                build/lir_passes.o \
                build/lir_ssa_passes.o \
                build/lir_peep_passes.o \
                build/lir_c99_opt_passes.o \
                build/backend_x86_codegen.o \
                build/backend_x86_peephole.o \
                build/backend_x86_elf.o \
                build/backend_multi_tools.o \
                build/c99_vm.o \
                build/c99_frontend.o \
                build/c99_driver.o \
                build/c_driver_entry.o

bin/ulisp-cc: $(C_DRIVER_OBJS)
	@mkdir -p bin build
	@echo "=== Statically Linking Native AOT C99 Compiler Driver ($@) ==="
	$(LD) $(LDFLAGS) $^ -o $@
	$(call STRIP_WITH_DEBUG,$@)
	@chmod +x $@

ulisp-cc: bin/ulisp-cc

test_ulisp_cc_native: bin/ulisp-cc build/c_driver_runner.scm tests/test_ulisp_cc_native.sh
	@mkdir -p build
	@chmod +x tests/test_ulisp_cc_native.sh
	@USE_GOSH="$(USE_GOSH)" bash tests/test_ulisp_cc_native.sh

# --- Stage-Specific Modular Parallel Bootstrap Targets (Issue #778 / #1080) ---
# Topological .init_array link order MUST be preserved when passing inputs to linker.
MODULAR_MODULES = compiler_base_core compiler_base_proof compiler_base_runtime \
                  frontend_desugar_passes frontend_opt_passes \
                  lir_passes lir_ssa_passes lir_peep_passes lir_c99_opt_passes \
                  backend_x86_codegen backend_x86_peephole backend_x86_elf backend_multi_tools \
                  compiler_driver

# Longest-Processing-Time-first (LPT) Make scheduling order (Issue #1080)
# Decoupled from link order so heaviest modules start immediately on parallel workers.
MODULAR_MODULES_SCHED = compiler_base_core compiler_base_runtime compiler_base_proof \
                        frontend_opt_passes backend_x86_codegen lir_passes \
                        backend_x86_peephole backend_x86_elf backend_multi_tools \
                        lir_ssa_passes frontend_desugar_passes lir_peep_passes \
                        lir_c99_opt_passes compiler_driver

STAGE1_MOD_ASM        = $(patsubst %,build/stage1_%.s,$(MODULAR_MODULES))
STAGE1_MOD_OBJS       = $(patsubst %,build/stage1_%.o,$(MODULAR_MODULES))
STAGE1_MOD_OBJS_SCHED = $(patsubst %,build/stage1_%.o,$(MODULAR_MODULES_SCHED))

STAGE2_MOD_ASM        = $(patsubst %,build/stage2_%.s,$(MODULAR_MODULES))
STAGE2_MOD_OBJS       = $(patsubst %,build/stage2_%.o,$(MODULAR_MODULES))
STAGE2_MOD_OBJS_SCHED = $(patsubst %,build/stage2_%.o,$(MODULAR_MODULES_SCHED))

STAGE3_MOD_ASM        = $(patsubst %,build/stage3_%.s,$(MODULAR_MODULES))
STAGE3_MOD_OBJS       = $(patsubst %,build/stage3_%.o,$(MODULAR_MODULES))
STAGE3_MOD_OBJS_SCHED = $(patsubst %,build/stage3_%.o,$(MODULAR_MODULES_SCHED))

.SECONDARY: build/stage1_ulisp_stdlib.s build/stage1_ulisp_stdlib.o \
            build/stage2_ulisp_stdlib.s build/stage2_ulisp_stdlib.o \
            build/stage3_ulisp_stdlib.s build/stage3_ulisp_stdlib.o \
            $(STAGE1_MOD_ASM) $(STAGE1_MOD_OBJS) $(STAGE2_MOD_ASM) $(STAGE2_MOD_OBJS) $(STAGE3_MOD_ASM) $(STAGE3_MOD_OBJS)

build/stage1_ulisp_stdlib.s: build/stdlib_input.scm
	@mkdir -p build
	@echo "=== [Stage 1 Modular] Compiling ulisp_stdlib ==="
	$(call COMPILE_SCM_TO_S,$<,$@)

build/stage1_ulisp_stdlib.o: build/stage1_ulisp_stdlib.s
	$(call ASSEMBLE_S_TO_O,$<,$@)

build/stage1_%.s: build/%_in.scm build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== [Stage 1 Modular] Compiling $* ==="
	$(call COMPILE_SCM_TO_S,$<,$@)

build/stage1_%.o: build/stage1_%.s
	$(call ASSEMBLE_S_TO_O,$<,$@)

build/stage1-modular: $(STAGE1_MOD_OBJS_SCHED) build/stage1_ulisp_stdlib.o
	@mkdir -p build
	@echo "=== [Stage 1 Modular] Linking $@ ==="
	@if [ "$(BOOTSTRAP_HOST_TOOLS)" != "1" ] && { [ "$(USE_BUILTIN_TOOLS)" = "1" ] || [ "$(BOOTSTRAP_PURE)" = "1" ]; } && [ -x "$(ULISP_BOOT)" ]; then \
		env ULISP_GC_PROFILE=compiler ./$(ULISP_BOOT) --ld build/stage1_ulisp_stdlib.o $(STAGE1_MOD_OBJS) -o $@; \
	else \
		$(LD) $(LDFLAGS) build/stage1_ulisp_stdlib.o $(STAGE1_MOD_OBJS) -o $@; \
	fi

ifeq ($(BOOTSTRAP_IN_MEMORY),1)
build/stage2_ulisp_stdlib.o: build/stdlib_input.scm build/stage1-modular
	@mkdir -p build
	@echo "=== [Stage 2 Modular In-Memory] Compiling ulisp_stdlib -> ELF .o ==="
	env ULISP_GC_PROFILE=compiler ./build/stage1-modular --emit-obj --nostdlib $< -o $@

build/stage2_%.o: build/%_in.scm build/stage1-modular build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== [Stage 2 Modular In-Memory] Compiling $* -> ELF .o ==="
	env ULISP_GC_PROFILE=compiler ./build/stage1-modular --emit-obj --nostdlib $< -o $@
else
build/stage2_ulisp_stdlib.s: build/stdlib_input.scm build/stage1-modular
	@mkdir -p build
	@echo "=== [Stage 2 Modular] Compiling ulisp_stdlib ==="
	env ULISP_GC_PROFILE=compiler ./build/stage1-modular < $< > $@

build/stage2_ulisp_stdlib.o: build/stage2_ulisp_stdlib.s build/stage1-modular
	@if [ "$(BOOTSTRAP_HOST_TOOLS)" != "1" ] && { [ "$(USE_BUILTIN_TOOLS)" = "1" ] || [ "$(BOOTSTRAP_PURE)" = "1" ]; }; then \
		env ULISP_GC_PROFILE=compiler ./build/stage1-modular --as --64 $< -o $@; \
	else \
		$(AS) $(ASFLAGS) $< -o $@; \
	fi

build/stage2_%.s: build/%_in.scm build/stage1-modular build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== [Stage 2 Modular] Compiling $* ==="
	env ULISP_GC_PROFILE=compiler ./build/stage1-modular < $< > $@

build/stage2_%.o: build/stage2_%.s build/stage1-modular
	@if [ "$(BOOTSTRAP_HOST_TOOLS)" != "1" ] && { [ "$(USE_BUILTIN_TOOLS)" = "1" ] || [ "$(BOOTSTRAP_PURE)" = "1" ]; }; then \
		env ULISP_GC_PROFILE=compiler ./build/stage1-modular --as --64 $< -o $@; \
	else \
		$(AS) $(ASFLAGS) $< -o $@; \
	fi
endif

build/stage2-modular: $(STAGE2_MOD_OBJS_SCHED) build/stage2_ulisp_stdlib.o
	@mkdir -p build
	@echo "=== [Stage 2 Modular] Linking $@ ==="
	@if [ "$(BOOTSTRAP_HOST_TOOLS)" != "1" ] && { [ "$(USE_BUILTIN_TOOLS)" = "1" ] || [ "$(BOOTSTRAP_PURE)" = "1" ]; }; then \
		env ULISP_GC_PROFILE=compiler ./build/stage1-modular --ld build/stage2_ulisp_stdlib.o $(STAGE2_MOD_OBJS) -o $@; \
	else \
		$(LD) $(LDFLAGS) build/stage2_ulisp_stdlib.o $(STAGE2_MOD_OBJS) -o $@; \
	fi

ifeq ($(BOOTSTRAP_IN_MEMORY),1)
build/stage3_ulisp_stdlib.o: build/stdlib_input.scm build/stage2-modular
	@mkdir -p build
	@echo "=== [Stage 3 Modular In-Memory] Compiling ulisp_stdlib -> ELF .o ==="
	env ULISP_GC_PROFILE=compiler ./build/stage2-modular --emit-obj --nostdlib $< -o $@

build/stage3_%.o: build/%_in.scm build/stage2-modular build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== [Stage 3 Modular In-Memory] Compiling $* -> ELF .o ==="
	env ULISP_GC_PROFILE=compiler ./build/stage2-modular --emit-obj --nostdlib $< -o $@
else
build/stage3_ulisp_stdlib.s: build/stdlib_input.scm build/stage2-modular
	@mkdir -p build
	@echo "=== [Stage 3 Modular] Compiling ulisp_stdlib ==="
	env ULISP_GC_PROFILE=compiler ./build/stage2-modular < $< > $@

build/stage3_ulisp_stdlib.o: build/stage3_ulisp_stdlib.s build/stage2-modular
	@if [ "$(BOOTSTRAP_HOST_TOOLS)" != "1" ] && { [ "$(USE_BUILTIN_TOOLS)" = "1" ] || [ "$(BOOTSTRAP_PURE)" = "1" ]; }; then \
		env ULISP_GC_PROFILE=compiler ./build/stage2-modular --as --64 $< -o $@; \
	else \
		$(AS) $(ASFLAGS) $< -o $@; \
	fi

build/stage3_%.s: build/%_in.scm build/stage2-modular build/meta/compiler_env.sbi
	@mkdir -p build
	@echo "=== [Stage 3 Modular] Compiling $* ==="
	env ULISP_GC_PROFILE=compiler ./build/stage2-modular < $< > $@

build/stage3_%.o: build/stage3_%.s build/stage2-modular
	@if [ "$(BOOTSTRAP_HOST_TOOLS)" != "1" ] && { [ "$(USE_BUILTIN_TOOLS)" = "1" ] || [ "$(BOOTSTRAP_PURE)" = "1" ]; }; then \
		env ULISP_GC_PROFILE=compiler ./build/stage2-modular --as --64 $< -o $@; \
	else \
		$(AS) $(ASFLAGS) $< -o $@; \
	fi
endif

build/stage3-modular: $(STAGE3_MOD_OBJS_SCHED) build/stage3_ulisp_stdlib.o
	@mkdir -p build
	@echo "=== [Stage 3 Modular] Linking $@ ==="
	@if [ "$(BOOTSTRAP_HOST_TOOLS)" != "1" ] && { [ "$(USE_BUILTIN_TOOLS)" = "1" ] || [ "$(BOOTSTRAP_PURE)" = "1" ]; }; then \
		env ULISP_GC_PROFILE=compiler ./build/stage2-modular --ld build/stage3_ulisp_stdlib.o $(STAGE3_MOD_OBJS) -o $@; \
	else \
		$(LD) $(LDFLAGS) build/stage3_ulisp_stdlib.o $(STAGE3_MOD_OBJS) -o $@; \
	fi

bootstrap_verify_modular:
	@$(MAKE) $(BOOTSTRAP_JFLAG) build/stage2-modular build/stage3-modular
	@echo "=== Verifying 3-Stage Modular Bootstrap Fixed Point (stage2 == stage3 across .s, .o, ulisp_stdlib.o, ELF) ==="
	@for f in ulisp_stdlib.s ulisp_stdlib.o; do \
		if [ "$$f" = "ulisp_stdlib.s" ] && [ "$(BOOTSTRAP_IN_MEMORY)" = "1" ]; then continue; fi; \
		if [ "$$f" = "ulisp_stdlib.o" ] && [ "$(BOOTSTRAP_HOST_TOOLS)" = "1" ]; then continue; fi; \
		if ! cmp -s build/stage2_$$f build/stage3_$$f; then \
			echo "FAILURE: Discrepancy detected between build/stage2_$$f and build/stage3_$$f"; \
			exit 1; \
		fi; \
		echo "  [PASS] Fixed-point verified: $$f ($$(sha256sum build/stage3_$$f | cut -d' ' -f1))"; \
	done
	@if [ "$(BOOTSTRAP_IN_MEMORY)" != "1" ]; then \
		cp -f build/stage3_ulisp_stdlib.s build/ulisp_stdlib.s; \
	fi
	@cp -f build/stage3_ulisp_stdlib.o build/ulisp_stdlib.o
	@for mod in $(MODULAR_MODULES); do \
		if [ "$(BOOTSTRAP_IN_MEMORY)" != "1" ]; then \
			if ! cmp -s build/stage2_$$mod.s build/stage3_$$mod.s; then \
				echo "FAILURE: Discrepancy detected between build/stage2_$$mod.s and build/stage3_$$mod.s"; \
				diff -u build/stage2_$$mod.s build/stage3_$$mod.s | head -n 50; \
				exit 1; \
			fi; \
		fi; \
		if [ "$(BOOTSTRAP_HOST_TOOLS)" != "1" ]; then \
			if ! cmp -s build/stage2_$$mod.o build/stage3_$$mod.o; then \
				echo "FAILURE: Discrepancy detected between build/stage2_$$mod.o and build/stage3_$$mod.o"; \
				exit 1; \
			fi; \
		fi; \
		echo "  [PASS] Module fixed-point verified: $$mod (.s/.o SHA-256 $$(sha256sum build/stage3_$$mod.o | cut -d' ' -f1))"; \
		if [ "$(BOOTSTRAP_IN_MEMORY)" != "1" ]; then cp -f build/stage3_$$mod.s build/$$mod.s; fi; \
		cp -f build/stage3_$$mod.o build/$$mod.o; \
	done
	@if [ "$(BOOTSTRAP_HOST_TOOLS)" != "1" ]; then \
		if ! cmp -s build/stage2-modular build/stage3-modular; then \
			echo "FAILURE: Discrepancy detected between build/stage2-modular and build/stage3-modular ELF binaries"; \
			exit 1; \
		fi; \
		echo "  [PASS] Final ELF fixed-point verified: stage2-modular == stage3-modular ($$(sha256sum build/stage3-modular | cut -d' ' -f1))"; \
	fi
	@echo "SUCCESS: All 5 modules, ulisp_stdlib, and ELF binaries are bit-for-bit IDENTICAL!"
	@mkdir -p bin
	@cp -f build/stage3-modular bin/ulisp-boot
	@cp -f build/stage3-modular bin/ulisp-modular
	$(call STRIP_WITH_DEBUG,bin/ulisp-boot)
	$(call STRIP_WITH_DEBUG,bin/ulisp-modular)
	@cp -f build/stage3-modular build/ulisp-modular
	@cp -f build/stage3-modular build/ulisp-fast
	@chmod +x bin/ulisp-boot bin/ulisp-modular build/ulisp-modular build/ulisp-fast
	@echo "Seed binaries bin/ulisp-boot and bin/ulisp-modular updated successfully."

test_incremental: build/ulisp-modular
	@bash tests/test_incremental_build.sh


bootstrap:
	./bootstrap.sh

bootstrap_modular:
	./bootstrap.sh --modular

bootstrap_serial:
	./bootstrap.sh --split-link

bootstrap_quick quick:
	./bootstrap.sh --quick

bootstrap_diagnose:
	BOOTSTRAP_DIAGNOSE=1 ./bootstrap.sh

test_bootstrap_diagnostics:
	@bash tests/test_bootstrap_diagnostics.sh

bootstrap_pure:
	./bootstrap.sh --pure

bootstrap_pure_elf:
	./bootstrap.sh --pure-elf

bootstrap_pure_tools:
	./bootstrap.sh --pure-tools

bootstrap_with_ulisp_vm:
	./bootstrap.sh --with-ulisp-vm

bootstrap_with_ulisp_jit:
	./bootstrap.sh --with-ulisp-jit

bootstrap_with_ulisp_no_jit:
	./bootstrap.sh --with-ulisp-no-jit

bootstrap_with_ulisp_cng:
	./bootstrap.sh --with-ulisp-cng

test_pure_bootstrap:
	@bash tests/test_pure_bootstrap.sh

# --- JIT Component Tests (94 Tests) ---
build/test_delimcc_runner.scm: jit/core/delimcc.scm $(PASS_COMMON) tests/jit/test_delimcc.scm
	@mkdir -p build
	cat $^ > $@

test_delimcc: build/test_delimcc_runner.scm
	@$(RUN_SCHEME) build/test_delimcc_runner.scm

build/test_tracer_runner.scm: jit/core/delimcc.scm jit/tracer/tracer.scm $(PASS_COMMON) tests/jit/test_tracer.scm
	@mkdir -p build
	cat $^ > $@

test_tracer: build/test_tracer_runner.scm
	@$(RUN_SCHEME) build/test_tracer_runner.scm

build/test_jit_tracer_runner.scm: jit/core/delimcc.scm jit/tracer/tracer.scm jit/core/annotations.scm jit/bridge/to_lir.scm $(PASS_COMMON) tests/jit/test_jit_tracer.scm
	@mkdir -p build
	cat $^ > $@

test_jit_tracer: build/test_jit_tracer_runner.scm
	@$(RUN_SCHEME) build/test_jit_tracer_runner.scm

build/test_auto_instrument_runner.scm: jit/core/delimcc.scm jit/tracer/tracer.scm jit/tracer/auto_instrument.scm $(PASS_COMMON) tests/jit/test_auto_instrument.scm
	@mkdir -p build
	cat $^ > $@

test_auto_instrument: build/test_auto_instrument_runner.scm
	@$(RUN_SCHEME) build/test_auto_instrument_runner.scm

build/test_jit_annotations_runner.scm: jit/core/delimcc.scm jit/tracer/tracer.scm jit/core/annotations.scm jit/tracer/auto_instrument.scm $(PASS_COMMON) tests/jit/test_jit_annotations.scm
	@mkdir -p build
	cat $^ > $@

test_jit_annotations: build/test_jit_annotations_runner.scm
	@$(RUN_SCHEME) build/test_jit_annotations_runner.scm

build/test_optimizer_runner.scm: jit/core/delimcc.scm jit/tracer/tracer.scm jit/optimizer/pe.scm jit/optimizer/virtuals.scm $(PASS_COMMON) tests/jit/test_optimizer.scm
	@mkdir -p build
	cat $^ > $@

test_optimizer: build/test_optimizer_runner.scm
	@$(RUN_SCHEME) build/test_optimizer_runner.scm

build/test_jit_optimizer_runner.scm: jit/core/delimcc.scm jit/core/annotations.scm jit/tracer/tracer.scm jit/tracer/auto_instrument.scm jit/optimizer/pe.scm jit/optimizer/virtuals.scm jit/runtime/deopt.scm jit/runtime/jit_buffer.scm jit/bridge/to_lir.scm $(PASS_COMMON) tests/jit/test_jit_optimizer.scm
	@mkdir -p build
	cat $^ > $@

test_jit_optimizer: build/test_jit_optimizer_runner.scm
	@$(RUN_SCHEME) build/test_jit_optimizer_runner.scm

build/test_jit_buffer_runner.scm: lib/bytevector.scm backend/elf64_builder.scm backend/144a_x86_assembler.scm jit/core/delimcc.scm jit/core/annotations.scm jit/tracer/tracer.scm jit/optimizer/pe.scm jit/optimizer/virtuals.scm jit/runtime/deopt.scm jit/runtime/jit_buffer.scm jit/bridge/to_lir.scm $(PASS_COMMON) tests/jit/test_jit_buffer.scm
	@mkdir -p build
	cat $^ > $@

test_jit_buffer: build/test_jit_buffer_runner.scm
	@$(RUN_SCHEME) build/test_jit_buffer_runner.scm

build/test_bridge_runner.scm: jit/core/delimcc.scm jit/tracer/tracer.scm jit/optimizer/pe.scm jit/optimizer/virtuals.scm jit/bridge/to_lir.scm jit/runtime/deopt.scm jit/runtime/jit_buffer.scm $(PASS_COMMON) tests/jit/test_bridge.scm
	@mkdir -p build
	cat $^ > $@

test_bridge: build/test_bridge_runner.scm
	@$(RUN_SCHEME) build/test_bridge_runner.scm

build/test_examples_runner.scm: jit/core/delimcc.scm jit/tracer/tracer.scm jit/optimizer/pe.scm jit/optimizer/virtuals.scm jit/bridge/to_lir.scm jit/runtime/deopt.scm jit/runtime/jit_buffer.scm jit/examples/tiny_vm.scm jit/examples/scheme_eval.scm $(PASS_COMMON) tests/jit/test_examples.scm
	@mkdir -p build
	cat $^ > $@

test_examples: build/test_examples_runner.scm
	@$(RUN_SCHEME) build/test_examples_runner.scm

build/test_guard_elimination_runner.scm: jit/core/delimcc.scm jit/tracer/tracer.scm jit/optimizer/pe.scm jit/optimizer/virtuals.scm jit/bridge/to_lir.scm jit/runtime/deopt.scm jit/runtime/jit_buffer.scm $(PASS_COMMON) tests/jit/test_guard_elimination.scm
	@mkdir -p build
	cat $^ > $@

test_guard_elimination: build/test_guard_elimination_runner.scm
	@$(RUN_SCHEME) build/test_guard_elimination_runner.scm

test_jit: test_delimcc test_tracer test_jit_tracer test_auto_instrument test_jit_annotations test_optimizer test_jit_optimizer test_jit_buffer test_guard_elimination test_bridge test_examples

build/demo_runner.scm: jit/core/delimcc.scm jit/tracer/tracer.scm jit/optimizer/pe.scm jit/optimizer/virtuals.scm jit/bridge/to_lir.scm jit/runtime/jit_buffer.scm jit/examples/tiny_vm.scm jit/examples/scheme_eval.scm jit/examples/demo.scm
	@mkdir -p build
	cat $^ > $@

demo: build/demo_runner.scm
	@$(RUN_SCHEME) build/demo_runner.scm


# --- Unified Native Runtime Binary: bin/ulisp-jit & bin/ulisp-cng alias (#1028) ---
build/ulisp_jit_combined.scm: lib/posix.scm lib/list.scm lib/predicates.scm lib/math.scm lib/char.scm lib/string.scm lib/port.scm lib/printer.scm lib/reader.scm lib/equality.scm lib/bytevector.scm lib/vector.scm lib/bignum.scm lib/bitwise.scm lib/ieee754.scm lib/promise.scm lib/exception.scm lib/values.scm lib/continuation.scm lib/parameter.scm lib/hashtable.scm lib/comparator.scm lib/format.scm lib/sort.scm lib/box.scm lib/ephemeron.scm lib/gc.scm lib/eval.scm vm/bytecode_isa.scm vm/bytecode_compiler.scm vm/bytecode_vm.scm driver/cli_common.scm build/compiler_passes.scm vm/lir_interpreter.scm driver/cng_aot_stubs.scm driver/compile_and_go.scm driver/jit.scm
	@mkdir -p build
	cat $^ > $@

build/ulisp_jit.s: build/ulisp_jit_combined.scm compiler.scm
	@mkdir -p build
	@if [ -x build/ulisp-modular ]; then \
		echo "=== Compiling unified ulisp_jit using build/ulisp-modular ==="; \
		env ULISP_GC_PROFILE=compiler ./build/ulisp-modular < build/ulisp_jit_combined.scm > $@; \
	elif [ -x build/scheme-stage2 ]; then \
		echo "=== Compiling unified ulisp_jit using Stage 2 compiler ==="; \
		env ULISP_GC_PROFILE=compiler ./build/scheme-stage2 < build/ulisp_jit_combined.scm > $@; \
	elif [ -x "$(ULISP_BOOT)" ]; then \
		echo "=== Compiling unified ulisp_jit using native seed $(ULISP_BOOT) ==="; \
		env ULISP_GC_PROFILE=compiler ./$(ULISP_BOOT) < build/ulisp_jit_combined.scm > $@; \
	else \
		echo "=== Compiling unified ulisp_jit with ILisp $(ILISP) ==="; \
		$(RUN_SCHEME) compiler.scm < $< > $@; \
	fi

build/ulisp_jit.o: build/ulisp_jit.s
	$(AS) $(ASFLAGS) $< -o $@

bin/ulisp-jit: build/ulisp_jit.o
	@mkdir -p bin
	$(LD) $(LDFLAGS) -o $@ $<
	@echo "Successfully compiled unified native runtime binary: $@"

jit: bin/ulisp-jit

# --- Compile-and-Go Alias Symlink: bin/ulisp-cng -> bin/ulisp-jit (Issues #1013 / #1023 / #1028) ---
bin/ulisp-cng: bin/ulisp-jit
	@mkdir -p bin
	ln -sf ulisp-jit $@
	@echo "Linked unified native runtime alias: $@ -> ulisp-jit"

cng: bin/ulisp-cng

# --- Standalone AOT Fast Bytecode VM Binary: bin/ulisp-vm (Issue #1014 / DSN-33-43 Phase I5-2) ---
build/ulisp_vm_combined.scm: lib/posix.scm lib/list.scm lib/predicates.scm lib/math.scm lib/char.scm lib/string.scm lib/port.scm lib/printer.scm lib/reader.scm lib/equality.scm lib/bytevector.scm lib/vector.scm lib/bignum.scm lib/bitwise.scm lib/ieee754.scm lib/promise.scm lib/exception.scm lib/values.scm lib/continuation.scm lib/parameter.scm lib/hashtable.scm lib/comparator.scm lib/format.scm lib/sort.scm lib/box.scm lib/ephemeron.scm lib/gc.scm lib/eval.scm vm/bytecode_isa.scm vm/bytecode_compiler.scm vm/bytecode_vm.scm driver/cli_common.scm driver/vm_main.scm
	@mkdir -p build
	cat $^ > $@

build/ulisp_vm.s: build/ulisp_vm_combined.scm compiler.scm
	@mkdir -p build
	@if [ -x build/ulisp-modular ]; then \
		echo "=== Compiling ulisp_vm using build/ulisp-modular ==="; \
		env ULISP_GC_PROFILE=compiler ./build/ulisp-modular < build/ulisp_vm_combined.scm > $@; \
	elif [ -x build/scheme-stage2 ]; then \
		echo "=== Compiling ulisp_vm using Stage 2 compiler ==="; \
		env ULISP_GC_PROFILE=compiler ./build/scheme-stage2 < build/ulisp_vm_combined.scm > $@; \
	elif [ -x "$(ULISP_BOOT)" ]; then \
		echo "=== Compiling ulisp_vm using native seed $(ULISP_BOOT) ==="; \
		env ULISP_GC_PROFILE=compiler ./$(ULISP_BOOT) < build/ulisp_vm_combined.scm > $@; \
	else \
		echo "=== Compiling ulisp_vm with ILisp $(ILISP) ==="; \
		$(RUN_SCHEME) compiler.scm < $< > $@; \
	fi

build/ulisp_vm.o: build/ulisp_vm.s
	$(AS) $(ASFLAGS) $< -o $@

bin/ulisp-vm: build/ulisp_vm.o
	@mkdir -p bin
	$(LD) $(LDFLAGS) -o $@ $<
	@echo "Successfully compiled native standalone ulisp-vm binary: $@"

vm: bin/ulisp-vm

test_bytecode_vm: bin/ulisp-vm vm/bytecode_isa.scm tests/test_bytecode_vm.scm tests/test_bytecode_vm_verifier.scm
	@mkdir -p build
	@echo "=== [1/4] Static Bytecode Verifier Security Tests (CWE-125/787/829) ==="
	cat vm/bytecode_isa.scm tests/test_bytecode_vm_verifier.scm > build/test_bytecode_vm_verifier_runner.scm
	@$(RUN_SCHEME) build/test_bytecode_vm_verifier_runner.scm
	@echo "=== [2/4] Standalone bin/ulisp-vm E2E R7RS Functional Suite ==="
	@res="$$(./bin/ulisp-vm -p tests/test_bytecode_vm.scm)"; \
	echo "bin/ulisp-vm result: $$res"; \
	test "$$res" = "PASS"
	@echo "=== [3/4] Fuel Limit Exhaustion Check (CWE-400) ==="
	@if ./bin/ulisp-vm --fuel 200 -p -e "(let loop () (loop))" >/dev/null 2>&1; then \
		echo "ERROR: Expected --fuel 200 infinite loop to fail"; exit 1; \
	else \
		echo "PASS: Fuel limit cleanly halted infinite loop (CWE-400)"; \
	fi
	@echo "=== [4/4] Bounded VM Resource Limit Overrides & Fail-Closed Guards (#1068) ==="
	@if ./bin/ulisp-vm --fuel -1 -p -e "(+ 1 1)" >/dev/null 2>&1; then echo "FAIL: --fuel -1 must fail closed"; exit 1; fi
	@if ./bin/ulisp-vm --max-stack 0 -p -e "(+ 1 1)" >/dev/null 2>&1; then echo "FAIL: --max-stack 0 must fail closed"; exit 1; fi
	@if ./bin/ulisp-vm --max-stack 99999999 -p -e "(+ 1 1)" >/dev/null 2>&1; then echo "FAIL: over-cap --max-stack must fail closed"; exit 1; fi
	@if ULISP_VM_MAX_STACK=bad ./bin/ulisp-vm -p -e "(+ 1 1)" >/dev/null 2>&1; then echo "FAIL: invalid ULISP_VM_MAX_STACK must fail closed"; exit 1; fi
	@if ./bin/ulisp-vm -p -e "(letrec ((f (lambda (n) (if (= n 0) 0 (+ 1 (f (- n 1))))))) (f 5000))" >/dev/null 2>&1; then \
		echo "FAIL: default VM stack/call-depth limit must halt depth 5000"; exit 1; \
	fi
	@res_cli="$$(./bin/ulisp-vm --max-stack 65536 --fuel unlimited -p -e "(letrec ((f (lambda (n) (if (= n 0) 0 (+ 1 (f (- n 1))))))) (f 5000))")"; \
	test "$$res_cli" = "5000" || { echo "FAIL: --max-stack 65536 -> $$res_cli"; exit 1; }
	@res_env="$$(ULISP_VM_MAX_STACK=65536 ULISP_VM_FUEL=unlimited ./bin/ulisp-vm -p -e "(letrec ((f (lambda (n) (if (= n 0) 0 (+ 1 (f (- n 1))))))) (f 5000))")"; \
	test "$$res_env" = "5000" || { echo "FAIL: ULISP_VM_MAX_STACK=65536 -> $$res_env"; exit 1; }
	@echo "  [PASS] VM bounded resource limit overrides & CWE-400 fail-closed checks passed"

test_interpreter_resource_limits: bin/ulisp-vm bin/ulisp-jit bin/ulisp-cng
	@echo "=== Testing Interpreter Resource Limits & Bootstrap Profiles (#1068) ==="
	@res_cng="$$(ULISP_GC_PROFILE=compiler ULISP_CNG_PROFILE=bootstrap ./bin/ulisp-cng -p -e "(+ 20 22)")"; \
	test "$$res_cng" = "42" || { echo "FAIL: CNG bootstrap profile -> $$res_cng"; exit 1; }
	@if ULISP_CNG_PROFILE=invalid ./bin/ulisp-cng -p -e "(+ 1 1)" >/dev/null 2>&1; then \
		echo "FAIL: invalid ULISP_CNG_PROFILE must fail closed"; exit 1; \
	fi
	@if ULISP_CNG_MAX_SLAB_BYTES=999999999999 ./bin/ulisp-cng -p -e "(+ 1 1)" >/dev/null 2>&1; then \
		echo "FAIL: over-cap ULISP_CNG_MAX_SLAB_BYTES must fail closed"; exit 1; \
	fi
	@res_jit="$$(ULISP_GC_PROFILE=compiler ULISP_VM_MAX_STACK=65536 ULISP_VM_FUEL=unlimited ./bin/ulisp-jit --mode=tiered --tier1-threshold 999999 -p -e "(letrec ((f (lambda (n) (if (= n 0) 0 (+ 1 (f (- n 1))))))) (f 5000))")"; \
	test "$$res_jit" = "5000" || { echo "FAIL: ulisp-jit tiered deep recursion -> $$res_jit"; exit 1; }
	@echo "  [PASS] Interpreter resource limits & bootstrap profile checks passed"

test_interpreter_output_modes: bin/ulisp-vm bin/ulisp-jit bin/ulisp-cng
	@echo "=== Testing Silent Default, -p/--print-result & --stats/-v Stderr Across All 4 Modes (#1075) ==="
	@mkdir -p build/cli1075
	@printf '(define x 42)\n(+ x 1)\n' > build/cli1075/probe.scm
	@for cmd in "./bin/ulisp-vm" "./bin/ulisp-jit" "./bin/ulisp-jit --no-jit" "./bin/ulisp-cng"; do \
		$$cmd build/cli1075/probe.scm >build/cli1075/out.txt 2>build/cli1075/err.txt || { echo "FAIL: $$cmd default file"; exit 1; }; \
		test ! -s build/cli1075/out.txt && test ! -s build/cli1075/err.txt || { echo "FAIL: $$cmd default file not silent"; cat build/cli1075/out.txt build/cli1075/err.txt; exit 1; }; \
		$$cmd -e '(define x 42) (+ x 1)' >build/cli1075/out.txt 2>build/cli1075/err.txt || { echo "FAIL: $$cmd default -e"; exit 1; }; \
		test ! -s build/cli1075/out.txt && test ! -s build/cli1075/err.txt || { echo "FAIL: $$cmd default -e not silent"; exit 1; }; \
		rp=$$($$cmd -p build/cli1075/probe.scm 2>build/cli1075/err.txt); \
		test "$$rp" = "43" && test ! -s build/cli1075/err.txt || { echo "FAIL: $$cmd -p -> [$$rp]"; exit 1; }; \
		rpl=$$($$cmd --print-result -e '(define x 42) (+ x 1)' 2>build/cli1075/err.txt); \
		test "$$rpl" = "43" && test ! -s build/cli1075/err.txt || { echo "FAIL: $$cmd --print-result -> [$$rpl]"; exit 1; }; \
		$$cmd --stats build/cli1075/probe.scm >build/cli1075/out.txt 2>build/cli1075/err.txt || { echo "FAIL: $$cmd --stats"; exit 1; }; \
		test ! -s build/cli1075/out.txt || { echo "FAIL: $$cmd --stats polluted stdout"; cat build/cli1075/out.txt; exit 1; }; \
		grep -q "Stats" build/cli1075/err.txt || { echo "FAIL: $$cmd --stats missing stderr Stats"; cat build/cli1075/err.txt; exit 1; }; \
		$$cmd -v build/cli1075/probe.scm >build/cli1075/out.txt 2>build/cli1075/err.txt || { echo "FAIL: $$cmd -v"; exit 1; }; \
		test ! -s build/cli1075/out.txt && grep -q "Stats" build/cli1075/err.txt || { echo "FAIL: $$cmd -v bad stdio"; exit 1; }; \
		rps=$$($$cmd -p --stats build/cli1075/probe.scm 2>build/cli1075/err.txt); \
		test "$$rps" = "43" && grep -q "Stats" build/cli1075/err.txt || { echo "FAIL: $$cmd -p --stats -> [$$rps]"; exit 1; }; \
		$$cmd -q build/cli1075/probe.scm >build/cli1075/out.txt 2>build/cli1075/err.txt || { echo "FAIL: $$cmd -q"; exit 1; }; \
		test ! -s build/cli1075/out.txt && test ! -s build/cli1075/err.txt || { echo "FAIL: $$cmd -q must be silent"; exit 1; }; \
		$$cmd --script build/cli1075/probe.scm >build/cli1075/out.txt 2>build/cli1075/err.txt || { echo "FAIL: $$cmd --script"; exit 1; }; \
		test ! -s build/cli1075/out.txt && test ! -s build/cli1075/err.txt || { echo "FAIL: $$cmd --script must be silent"; exit 1; }; \
		rex=$$($$cmd -p -e '(begin (display "hello\n") (exit 0))'); \
		test "$$rex" = "hello" || { echo "FAIL: $$cmd -p + exit 0 -> [$$rex]"; exit 1; }; \
		echo "  [PASS] $$cmd (silent default/-p/--stats/-v/-q/--script/(exit 0)) -> PASS"; \
	done

test_interpreter_gauche_compat_cli: bin/ulisp-vm bin/ulisp-jit bin/ulisp-cng tools/r7rs_define_macro_loader.scm
	@echo "=== Testing Gauche/Chibi Compat CLI Options (-l/-e/-I/-A/-F) & Auto (command-line) Shift Across All 4 Modes (#1074) ==="
	@mkdir -p build/cli1074/dir_a build/cli1074/dir_b
	@printf '(define x 42)\n' > build/cli1074/preload.scm
	@printf '(define lib-origin (quote from-a))\n' > build/cli1074/dir_a/lib_probe_1074.scm
	@printf '(define lib-origin (quote from-b))\n' > build/cli1074/dir_b/lib_probe_1074.scm
	@printf '(define only-b-val 77)\n' > build/cli1074/dir_b/only_b_1074.scm
	@printf '(define inc-origin (quote inc-from-a))\n' > build/cli1074/dir_a/inc_probe_1074.scm
	@printf '(define inc-origin (quote inc-from-b))\n' > build/cli1074/dir_b/inc_probe_1074.scm
	@printf '(command-line)\n' > build/cli1074/main_args.scm
	@printf '(begin (write (command-line)) (newline))\n' > build/cli1074/loader_target.scm
	@for cmd in "./bin/ulisp-vm" "./bin/ulisp-jit" "./bin/ulisp-jit --no-jit" "./bin/ulisp-cng"; do \
		rm -f build/cli1074/err.txt; \
		r1=$$($$cmd -p -l build/cli1074/preload.scm -e '(set! x (+ x 10))' -e 'x'); \
		test "$$r1" = "52" || { echo "FAIL: $$cmd -l/-e/-e -> $$r1"; exit 1; }; \
		r2=$$($$cmd -p -e '(define y 10)' -e '(set! y (* y 3))' -l build/cli1074/preload.scm -e '(+ y x)'); \
		test "$$r2" = "72" || { echo "FAIL: $$cmd interleaved -e/-e/-l/-e -> $$r2"; exit 1; }; \
		r3=$$($$cmd -p -I build/cli1074/dir_a -A build/cli1074/dir_b -l lib_probe_1074.scm -e 'lib-origin'); \
		test "$$r3" = "from-a" || { echo "FAIL: $$cmd -I vs -A load -> $$r3"; exit 1; }; \
		r4=$$($$cmd -p -A build/cli1074/dir_b -l only_b_1074.scm -e 'only-b-val'); \
		test "$$r4" = "77" || { echo "FAIL: $$cmd -A load -> $$r4"; exit 1; }; \
		r5=$$($$cmd -p -F my-custom-1074 -e '(list (and (memq (quote my-custom-1074) (features)) #t) (cond-expand (my-custom-1074 (quote yes)) (else (quote no))))'); \
		test "$$r5" = "(#t yes)" || { echo "FAIL: $$cmd -F add -> $$r5"; exit 1; }; \
		r6=$$($$cmd -p -F -r7rs -e '(list (and (memq (quote r7rs) (features)) #t) (cond-expand (r7rs (quote has)) (else (quote gone))))'); \
		test "$$r6" = "(#f gone)" || { echo "FAIL: $$cmd -F remove -> $$r6"; exit 1; }; \
		r7=$$($$cmd -p -I build/cli1074/dir_a build/cli1074/main_args.scm -o out.s --foo bar); \
		test "$$r7" = '("build/cli1074/main_args.scm" "-o" "out.s" "--foo" "bar")' || { echo "FAIL: $$cmd (command-line) shift -> $$r7"; exit 1; }; \
		r8=$$(ULISP_LOADER_SILENT=1 $$cmd -p -I build/cli1074/dir_a -F my-custom-1074 tools/r7rs_define_macro_loader.scm build/cli1074/loader_target.scm --flag arg1); \
		echo "$$r8" | grep -q '("build/cli1074/loader_target.scm" "--flag" "arg1")' || { echo "FAIL: $$cmd loader (command-line) -> $$r8"; exit 1; }; \
		if $$cmd -l /nonexistent/missing_1074.scm -e '1' >build/cli1074/out.txt 2>build/cli1074/err.txt; then echo "FAIL: $$cmd missing -l must fail"; exit 1; fi; \
		test ! -s build/cli1074/out.txt && test -s build/cli1074/err.txt || { echo "FAIL: $$cmd missing -l polluted stdout or empty stderr"; exit 1; }; \
		if $$cmd -F "" -e '1' >build/cli1074/out.txt 2>build/cli1074/err.txt; then echo "FAIL: $$cmd empty -F must fail"; exit 1; fi; \
		test ! -s build/cli1074/out.txt && test -s build/cli1074/err.txt || { echo "FAIL: $$cmd empty -F bad stdio"; exit 1; }; \
		if $$cmd -F "-" -e '1' >build/cli1074/out.txt 2>build/cli1074/err.txt; then echo "FAIL: $$cmd dash -F must fail"; exit 1; fi; \
		test ! -s build/cli1074/out.txt && test -s build/cli1074/err.txt || { echo "FAIL: $$cmd dash -F bad stdio"; exit 1; }; \
		if $$cmd -F "bad feat" -e '1' >build/cli1074/out.txt 2>build/cli1074/err.txt; then echo "FAIL: $$cmd whitespace -F must fail"; exit 1; fi; \
		test ! -s build/cli1074/out.txt && test -s build/cli1074/err.txt || { echo "FAIL: $$cmd whitespace -F bad stdio"; exit 1; }; \
		if $$cmd -I "" -e '1' >build/cli1074/out.txt 2>build/cli1074/err.txt; then echo "FAIL: $$cmd empty -I must fail"; exit 1; fi; \
		test ! -s build/cli1074/out.txt && test -s build/cli1074/err.txt || { echo "FAIL: $$cmd empty -I bad stdio"; exit 1; }; \
		echo "  [PASS] $$cmd (-l/multi -e/-I/-A/-F/(command-line)/loader/neg-guards) -> PASS"; \
	done
	@for cmd in "./bin/ulisp-jit" "./bin/ulisp-jit --no-jit" "./bin/ulisp-cng"; do \
		ri=$$($$cmd -p -I build/cli1074/dir_a -A build/cli1074/dir_b -e '(include "inc_probe_1074.scm")' -e 'inc-origin'); \
		test "$$ri" = "inc-from-a" || { echo "FAIL: $$cmd -I include -> $$ri"; exit 1; }; \
		echo "  [PASS] $$cmd (-I include search path) -> PASS"; \
	done

test_interpreter_cli_common: bin/ulisp-vm bin/ulisp-jit bin/ulisp-cng
	@echo "=== Testing Unified CLI Parser & Core Options Across All 4 Modes (#1073) ==="
	@mkdir -p build
	@printf '(+ 40 2)\n' > build/cli_1073_probe.scm
	@for cmd in "./bin/ulisp-vm" "./bin/ulisp-jit" "./bin/ulisp-jit --no-jit" "./bin/ulisp-cng"; do \
		$$cmd -h >build/out_1073.txt 2>build/err_1073.txt || { echo "FAIL: $$cmd -h"; exit 1; }; \
		grep -q "Usage:" build/out_1073.txt || { echo "FAIL: $$cmd -h missing Usage:"; exit 1; }; \
		$$cmd --help >build/out_1073.txt 2>build/err_1073.txt || { echo "FAIL: $$cmd --help"; exit 1; }; \
		grep -q "Usage:" build/out_1073.txt || { echo "FAIL: $$cmd --help missing Usage:"; exit 1; }; \
		$$cmd -V >build/out_1073.txt 2>build/err_1073.txt || { echo "FAIL: $$cmd -V"; exit 1; }; \
		grep -q "ULisp" build/out_1073.txt && grep -q "2.0" build/out_1073.txt || { echo "FAIL: $$cmd -V invalid"; cat build/out_1073.txt; exit 1; }; \
		$$cmd --version >build/out_1073.txt 2>build/err_1073.txt || { echo "FAIL: $$cmd --version"; exit 1; }; \
		grep -q "ULisp" build/out_1073.txt && grep -q "2.0" build/out_1073.txt || { echo "FAIL: $$cmd --version invalid"; cat build/out_1073.txt; exit 1; }; \
		if $$cmd --unknown-opt-1073 >build/out_1073.txt 2>build/err_1073.txt; then echo "FAIL: $$cmd unknown opt must fail"; exit 1; fi; \
		test ! -s build/out_1073.txt || { echo "FAIL: $$cmd unknown opt polluted stdout"; exit 1; }; \
		test -s build/err_1073.txt || { echo "FAIL: $$cmd unknown opt empty stderr"; exit 1; }; \
		r0=$$($$cmd --fuel 0 -p -e "(+ 20 22)"); test "$$r0" = "42" || { echo "FAIL: $$cmd --fuel 0 -> $$r0"; exit 1; }; \
		ru=$$($$cmd --fuel unlimited -p -e "(+ 20 22)"); test "$$ru" = "42" || { echo "FAIL: $$cmd --fuel unlimited -> $$ru"; exit 1; }; \
		if $$cmd --fuel -1 -p -e "(+ 1 1)" >build/out_1073.txt 2>build/err_1073.txt; then echo "FAIL: $$cmd --fuel -1 must fail"; exit 1; fi; \
		test ! -s build/out_1073.txt && test -s build/err_1073.txt || { echo "FAIL: $$cmd --fuel -1 bad stdio"; exit 1; }; \
		if $$cmd --max-stack 100 -p -e "(+ 1 1)" >build/out_1073.txt 2>build/err_1073.txt; then echo "FAIL: $$cmd --max-stack 100 must fail"; exit 1; fi; \
		test ! -s build/out_1073.txt && test -s build/err_1073.txt || { echo "FAIL: $$cmd --max-stack 100 bad stdio"; exit 1; }; \
		rb=$$($$cmd -p build/cli_1073_probe.scm --unknown-script-flag); test "$$rb" = "42" || { echo "FAIL: $$cmd script boundary -> $$rb"; exit 1; }; \
		echo "  [PASS] $$cmd (-h/-V/unknown-opt/--fuel 0|--fuel -1/--max-stack 100/script-boundary) -> PASS"; \
	done

test_interpreter_stdout_exit: bin/ulisp-vm bin/ulisp-jit bin/ulisp-cng tools/r7rs_define_macro_loader.scm
	@echo "=== Testing Clean Stdout, Stderr Routing & R7RS Exit Normalization Across All 4 Modes (#1071) ==="
	@mkdir -p build
	@printf '(display ".text\\n")\n' > build/dm_silent_probe.scm
	@for cmd in "./bin/ulisp-vm" "./bin/ulisp-jit" "./bin/ulisp-jit --no-jit" "./bin/ulisp-cng"; do \
		$$cmd -e "(exit)" >/dev/null 2>&1 || { echo "FAIL: $$cmd (exit)"; exit 1; }; \
		$$cmd -e "(exit #t)" >/dev/null 2>&1 || { echo "FAIL: $$cmd (exit #t)"; exit 1; }; \
		$$cmd -e "(exit 0)" >/dev/null 2>&1 || { echo "FAIL: $$cmd (exit 0)"; exit 1; }; \
		if $$cmd -e "(exit #f)" >/dev/null 2>&1; then echo "FAIL: $$cmd (exit #f) must exit 1"; exit 1; fi; \
		if $$cmd -e "(exit 1)" >/dev/null 2>&1; then echo "FAIL: $$cmd (exit 1) must exit 1"; exit 1; fi; \
		$$cmd -e "(eval '(exit) (interaction-environment))" >/dev/null 2>&1 || { echo "FAIL: $$cmd eval (exit)"; exit 1; }; \
		$$cmd -e "(eval '(exit #t) (interaction-environment))" >/dev/null 2>&1 || { echo "FAIL: $$cmd eval (exit #t)"; exit 1; }; \
		if $$cmd -e "(eval '(exit #f) (interaction-environment))" >/dev/null 2>&1; then echo "FAIL: $$cmd eval (exit #f) must exit 1"; exit 1; fi; \
		out_scr=$$($$cmd --script -e '(display ".text\n")'); \
		test "$$out_scr" = ".text" || { echo "FAIL: $$cmd --script stdout -> [$$out_scr]"; exit 1; }; \
		out_sil=$$(ULISP_LOADER_SILENT=1 ULISP_LOADER_TARGET=build/dm_silent_probe.scm $$cmd tools/r7rs_define_macro_loader.scm); \
		test "$$out_sil" = ".text" || { echo "FAIL: $$cmd ULISP_LOADER_SILENT=1 stdout -> [$$out_sil]"; exit 1; }; \
		if $$cmd /nonexistent/ulisp_missing_1071.scm >build/out_1071.txt 2>build/err_1071.txt; then \
			echo "FAIL: $$cmd missing file must fail"; exit 1; \
		fi; \
		test ! -s build/out_1071.txt || { echo "FAIL: $$cmd missing file polluted stdout"; cat build/out_1071.txt; exit 1; }; \
		test -s build/err_1071.txt || { echo "FAIL: $$cmd missing file emitted empty stderr"; exit 1; }; \
		echo "  [PASS] $$cmd (exit codes, --script, ULISP_LOADER_SILENT, stderr routing) -> PASS"; \
	done

test_r7rs_jit_cng: bin/ulisp-jit bin/ulisp-cng bin/ulisp-vm
	$(PYTHON) tests/run_r7rs_jit_cng.py --include-vm --include-no-jit --strict
	@echo "=== Running Issue #1063 Regression Suite Across All 4 Interpreter Modes ==="
	@for cmd in "./bin/ulisp-jit -p" "./bin/ulisp-jit --no-jit -p" "./bin/ulisp-cng -p" "./bin/ulisp-vm -p"; do \
		out=$$($$cmd tests/test_r7rs_conformance_regressions.scm | tail -n 1); \
		test "$$out" = "PASS" || { echo "FAIL: $$cmd -> $$out"; exit 1; }; \
		echo "  [PASS] $$cmd -> PASS"; \
	done

test_r7rs_vm_cng: bin/ulisp-jit bin/ulisp-cng bin/ulisp-vm
	$(PYTHON) tests/run_r7rs_jit_cng.py --include-vm --strict

test_r7rs_aot: bin/ulisp-jit bin/ulisp-cng
	$(PYTHON) tests/run_r7rs_jit_cng.py --only-pure-aot --strict
	@echo "=== Running Issue #1064 Pure-AOT Regression Suite ==="
	@out=$$(./bin/ulisp-cng --pure-aot -p tests/test_r7rs_aot_regressions.scm | tail -n 1); \
	test "$$out" = "PASS" || { echo "FAIL: ulisp-cng --pure-aot -> $$out"; exit 1; }; \
	echo "  [PASS] ./bin/ulisp-cng --pure-aot -p -> PASS"

test_r7rs_define_macro_loader: bin/ulisp-jit bin/ulisp-cng bin/ulisp-vm tools/r7rs_define_macro_loader.scm tests/test_r7rs_define_macro_loader.scm
	@echo "=== [1/6] Testing R7RS define-macro Loader Across All 4 Interpreter Modes (#1067) ==="
	@for cmd in "./bin/ulisp-vm -p" "./bin/ulisp-jit -p" "./bin/ulisp-jit --no-jit -p" "./bin/ulisp-cng -p"; do \
		out=$$(ULISP_LOADER_TARGET=tests/test_r7rs_define_macro_loader.scm $$cmd tools/r7rs_define_macro_loader.scm | tail -n 1); \
		test "$$out" = "PASS" || { echo "FAIL: $$cmd -> $$out"; exit 1; }; \
		echo "  [PASS] $$cmd (loader) -> PASS"; \
	done
	@echo "=== [2/6] Verifying Dump Mode (ULISP_LOADER_DUMP=1) ==="
	@mkdir -p build
	@ULISP_LOADER_DUMP=1 ULISP_LOADER_TARGET=tests/test_r7rs_define_macro_loader.scm ./bin/ulisp-vm tools/r7rs_define_macro_loader.scm > build/dm_loader_dump.scm
	@test -s build/dm_loader_dump.scm || { echo "FAIL: empty dump output"; exit 1; }
	@if grep -q "^(define-macro " build/dm_loader_dump.scm; then echo "FAIL: unexpanded top-level define-macro in dump"; exit 1; fi
	@dump_res=$$(./bin/ulisp-vm -p build/dm_loader_dump.scm | tail -n 1); \
	test "$$dump_res" = "PASS" || { echo "FAIL: standalone dump execution -> $$dump_res"; exit 1; }; \
	echo "  [PASS] Dump output non-empty, stripped of top-level define-macro, and standalone PASS"
	@echo "=== [3/6] Verifying CWE-400 Cyclic Macro Depth Guard (> 256) ==="
	@printf "(define-macro (dm-cyc x) (list 'dm-cyc x))\n(dm-cyc 1)\n" > build/dm_cyclic_test.scm
	@if ULISP_LOADER_TARGET=build/dm_cyclic_test.scm ./bin/ulisp-vm tools/r7rs_define_macro_loader.scm > build/dm_cyclic_out.txt 2>&1; then \
		echo "FAIL: cyclic macro should have failed"; exit 1; \
	fi
	@grep -q "CWE-400" build/dm_cyclic_out.txt || { echo "FAIL: expected CWE-400 diagnostic"; cat build/dm_cyclic_out.txt; exit 1; }
	@echo "  [PASS] Cyclic macro halted with CWE-400 guard"
	@echo "=== [4/6] Verifying Fail-Closed Behavior on Missing Input File ==="
	@if ULISP_LOADER_TARGET=/nonexistent/ulisp_no_such_file.scm ./bin/ulisp-vm tools/r7rs_define_macro_loader.scm >/dev/null 2>&1; then \
		echo "FAIL: missing file should fail closed"; exit 1; \
	fi
	@echo "  [PASS] Missing input file failed closed"
	@echo "=== [5/6] Testing R7RS sys-* Compat Shims Across All 4 Interpreter Modes (#1069) ==="
	@if [ -f tests/test_r7rs_sys_compat_shim.scm ]; then \
		mkdir -p build; \
		for cmd in "./bin/ulisp-vm -p" "./bin/ulisp-jit -p" "./bin/ulisp-jit --no-jit -p" "./bin/ulisp-cng -p"; do \
			out=$$(ULISP_LOADER_COMPAT=1 ULISP_COMPAT_TEST_VAR=compat-ok ULISP_LOADER_TARGET=tests/test_r7rs_sys_compat_shim.scm $$cmd tools/r7rs_define_macro_loader.scm | tail -n 1); \
			test "$$out" = "PASS" || { echo "FAIL: $$cmd -> $$out"; exit 1; }; \
			echo "  [PASS] $$cmd (sys-* compat) -> PASS"; \
		done; \
	else \
		echo "  [SKIP] tests/test_r7rs_sys_compat_shim.scm not present (tracked under #1069)"; \
	fi
	@echo "=== [6/6] Testing Loader (command-line) Argument Shift Across All 4 Modes (#1070) ==="
	@mkdir -p build
	@printf "(command-line)\n" > build/dm_argv_probe.scm
	@for cmd in "./bin/ulisp-vm -p" "./bin/ulisp-jit -p" "./bin/ulisp-jit --no-jit -p" "./bin/ulisp-cng -p"; do \
		out_a=$$(ULISP_LOADER_TARGET=build/dm_argv_probe.scm $$cmd tools/r7rs_define_macro_loader.scm -- -o out.s --target-elf -e x input.scm | tail -n 1); \
		test "$$out_a" = '("build/dm_argv_probe.scm" "-o" "out.s" "--target-elf" "-e" "x" "input.scm")' || { echo "FAIL Mode A: $$cmd -> $$out_a"; exit 1; }; \
		out_b=$$($$cmd tools/r7rs_define_macro_loader.scm build/dm_argv_probe.scm -o out.s --target-elf input.scm | tail -n 1); \
		test "$$out_b" = '("build/dm_argv_probe.scm" "-o" "out.s" "--target-elf" "input.scm")' || { echo "FAIL Mode B: $$cmd -> $$out_b"; exit 1; }; \
		out_c=$$(ULISP_LOADER_TARGET=build/dm_argv_probe.scm $$cmd tools/r7rs_define_macro_loader.scm | tail -n 1); \
		test "$$out_c" = '("build/dm_argv_probe.scm")' || { echo "FAIL Mode C: $$cmd -> $$out_c"; exit 1; }; \
		echo "  [PASS] $$cmd (Modes A/B/C command-line shift) -> PASS"; \
	done
	@if ./bin/ulisp-vm tools/r7rs_define_macro_loader.scm -- >/dev/null 2>&1; then \
		echo "FAIL: isolated -- without target must fail closed"; exit 1; \
	fi
	@echo "  [PASS] Isolated -- without target failed closed"

run_jit: bin/ulisp-jit
	@echo "=== [1/2] Verifying ulisp-jit JIT Loop Execution ==="
	@echo "(let loop ((i 0) (sum 0)) (if (< i 10) (loop (+ i 1) (+ sum i)) sum))" > build/test_jit_eval.scm
	@./bin/ulisp-jit -p --stats build/test_jit_eval.scm
	@echo "=== [2/2] Verifying ulisp-jit AOT Compilation ==="
	@printf "(!compile)\n(define (fact n) (if (<= n 1) 1 (* n (fact (- n 1)))))\n(fact 5)\n" > build/test_jit_aot.scm
	@./bin/ulisp-jit build/test_jit_aot.scm > build/test_jit_aot.s
	@$(AS) $(ASFLAGS) build/test_jit_aot.s -o build/test_jit_aot.o
	@$(LD) $(LDFLAGS) -o build/test_jit_aot build/test_jit_aot.o
	@test "$$(ULISP_PRINT_RESULT=1 ./build/test_jit_aot)" = "120"
	@echo "SUCCESS: ulisp-jit AOT compilation verified (fact 5) = 120!"

test_unified_jit_toggle: bin/ulisp-jit bin/ulisp-cng
	@echo "=== Verifying Unified Runtime Alias & Toggleable JIT Options (#1028) ==="
	@test -L bin/ulisp-cng
	@./bin/ulisp-jit --help >/dev/null
	@if ./bin/ulisp-jit --unknown-flag >/dev/null 2>&1; then exit 1; fi
	@if ./bin/ulisp-jit --mode=invalid -e "1" >/dev/null 2>&1; then exit 1; fi
	@EXPR="(let loop ((i 0) (s 0)) (if (< i 10) (loop (+ i 1) (+ s i)) s))"; \
	for FLAGS in "--no-jit -p" "--jit=off -p" "--mode=eval -p" "--jit -p" "--jit=on -p" "--mode=trace -p" "--mode=cng -p" "--mode=tiered -p"; do \
		RES="$$(./bin/ulisp-jit $$FLAGS -e "$$EXPR")"; \
		test "$$RES" = "45" || { echo "FAIL: $$FLAGS returned $$RES"; exit 1; }; \
	done; \
	RES_CNG="$$(./bin/ulisp-cng -p -e "$$EXPR")"; \
	test "$$RES_CNG" = "45" || { echo "FAIL: ulisp-cng returned $$RES_CNG"; exit 1; }; \
	OUT_NOJIT="$$(./bin/ulisp-jit --no-jit -p --stats -e "$$EXPR" 2>build/err_nojit.txt)"; \
	test "$$OUT_NOJIT" = "45" || { echo "FAIL: --no-jit stdout -> $$OUT_NOJIT"; exit 1; }; \
	grep -q "\[No-JIT Stats\]" build/err_nojit.txt || { echo "FAIL: missing No-JIT Stats on stderr"; exit 1; }; \
	if grep -q "Dispatched Native JIT Loops" build/err_nojit.txt; then echo "FAIL: trace stats leaked into --no-jit"; exit 1; fi; \
	OUT_TRACE="$$(./bin/ulisp-jit --mode=trace -p --stats -e "$$EXPR" 2>build/err_trace.txt)"; \
	test "$$OUT_TRACE" = "45" && grep -q "Dispatched Native JIT Loops:" build/err_trace.txt || { echo "FAIL: missing trace stats on stderr"; exit 1; }; \
	OUT_CNG="$$(./bin/ulisp-jit --mode=cng -p --stats -e "$$EXPR" 2>build/err_cng.txt)"; \
	test "$$OUT_CNG" = "45" && grep -q "\[CNG Native Stats\]" build/err_cng.txt || { echo "FAIL: missing CNG stats on stderr"; exit 1; }; \
	OUT_CNG_ALIAS="$$(./bin/ulisp-cng -p --stats -e "$$EXPR" 2>build/err_cnga.txt)"; \
	test "$$OUT_CNG_ALIAS" = "45" && grep -q "\[CNG Native Stats\]" build/err_cnga.txt || { echo "FAIL: missing CNG alias stats on stderr"; exit 1; }; \
	OUT_TIERED_STARTUP="$$(./bin/ulisp-jit --mode=tiered -p --stats -e "42" 2>build/err_ts.txt)"; \
	test "$$OUT_TIERED_STARTUP" = "42" || { echo "FAIL: tiered startup did not return 42: $$OUT_TIERED_STARTUP"; exit 1; }; \
	grep -q "\[Tiered JIT Stats\]" build/err_ts.txt || { echo "FAIL: missing Tiered JIT Stats on startup"; exit 1; }; \
	grep -q "promotions=0" build/err_ts.txt || { echo "FAIL: expected promotions=0 on startup"; exit 1; }; \
	grep -q "code-bytes=0" build/err_ts.txt || { echo "FAIL: expected code-bytes=0 on startup"; exit 1; }; \
	OUT_TIERED_HOT="$$(./bin/ulisp-jit --mode=tiered --tier1-threshold=8 -p --stats -e "(letrec ((f (lambda (n) (if (< n 2) n (+ (f (- n 1)) (f (- n 2))))))) (f 20))" 2>build/err_th.txt)"; \
	test "$$OUT_TIERED_HOT" = "6765" || { echo "FAIL: tiered hot fib(20) did not return 6765: $$OUT_TIERED_HOT"; exit 1; }; \
	grep -q "\[Tiered JIT Stats\]" build/err_th.txt || { echo "FAIL: missing Tiered JIT Stats on hot path"; exit 1; }; \
	grep -q "promotions=1" build/err_th.txt || { echo "FAIL: expected promotions=1 on hot fib(20)"; exit 1; }; \
	LOOP100K="(let loop ((i 0) (acc 0)) (if (= i 100000) acc (loop (+ i 1) (+ acc i))))"; \
	RES_L100K_NJ="$$(./bin/ulisp-jit --no-jit -p -e "$$LOOP100K")"; \
	test "$$RES_L100K_NJ" = "4999950000" || { echo "FAIL: --no-jit loop_100k returned $$RES_L100K_NJ"; exit 1; }; \
	RES_L100K_TR="$$(./bin/ulisp-jit --mode=trace -p -e "$$LOOP100K")"; \
	test "$$RES_L100K_TR" = "4999950000" || { echo "FAIL: --mode=trace loop_100k returned $$RES_L100K_TR"; exit 1; }; \
	RES_L100K_TIERED="$$(./bin/ulisp-jit --mode=tiered -p -e "$$LOOP100K")"; \
	test "$$RES_L100K_TIERED" = "4999950000" || { echo "FAIL: --mode=tiered loop_100k returned $$RES_L100K_TIERED"; exit 1; }; \
	CAP_EXPR="(let loop ((i 0) (fns (quote ()))) (if (= i 5) (map (lambda (f) (f)) fns) (loop (+ i 1) (cons (lambda () i) fns))))"; \
	RES_CAP_NJ="$$(./bin/ulisp-jit --no-jit -p -e "$$CAP_EXPR")"; \
	test "$$RES_CAP_NJ" = "(4 3 2 1 0)" || { echo "FAIL: --no-jit closure capture returned $$RES_CAP_NJ"; exit 1; }; \
	if ./bin/ulisp-jit --no-jit --fuel 200 -e "(let loop ((n 0)) (loop (+ n 1)))" >/dev/null 2>&1; then echo "FAIL: --fuel 200 did not stop"; exit 1; fi
	@echo "PASS: All unified JIT toggle & alias checks passed!"

# --- Performance Benchmark ---
bench: compiler
	@mkdir -p build
	$(PYTHON) benchmarks/benchmark_c_vs_x86.py

bench_baseline: compiler
	@mkdir -p build
	$(PYTHON) benchmarks/benchmark_c_vs_x86.py --perf --iterations 30 --warmup 5 --baseline

bench_verify: compiler
	@mkdir -p build
	$(PYTHON) benchmarks/benchmark_c_vs_x86.py --perf --iterations 5
	$(PYTHON) benchmarks/verify_regression.py --threshold-latency 15.0 --threshold-size 5.0

bench_stage2_vs_jit: bin/ulisp-jit
	$(PYTHON) benchmarks/benchmark_stage2_vs_ulisp_jit.py

bench_trio: bin/ulisp-jit
	$(PYTHON) $(ROOT_DIR)/tools/benchmark_ilisp_ulisp.py --iterations 10

bench_perf: compiler
	$(PYTHON) benchmarks/benchmark_c_vs_x86.py --perf

bench_ci: bin/ulisp-jit
	$(PYTHON) $(ROOT_DIR)/tools/benchmark_ilisp_ulisp.py --iterations 5 --compare $(ROOT_DIR)/outputs/benchmarks/latest.json --threshold 2.5

diff_test: bin/ulisp-jit
	$(PYTHON) $(ROOT_DIR)/tools/differential_test_ulisp.py

# --- Comprehensive Test Suite ---
test_aot: core compiler test_passes test_annotator test_rtyper test_lir
	ULISP_TEST_SKIP_UNIT=1 ./test.sh

test_gc_stats: compiler
	@bash tests/test_gc_stats.sh

test_numeric_tower: $(COMPILER_DEP) build/ulisp_stdlib.o
	@mkdir -p build
	@echo "(!gc none) (!allow-extern #t) (!disable-pass pass-synapse-inject-safepoints)" > build/test_numeric_tower_input.scm
	@cat lib/stdlib_macros.scm tests/test_numeric_tower.scm >> build/test_numeric_tower_input.scm
	$(ULISP_COMPILER) build/test_numeric_tower_input.scm > build/test_numeric_tower.s
	$(AS) $(ASFLAGS) build/test_numeric_tower.s -o build/test_numeric_tower.o
	$(LD) $(LDFLAGS) build/test_numeric_tower.o build/ulisp_stdlib.o -o build/test_numeric_tower
	./build/test_numeric_tower < /dev/null

verify_zero_gauche:
	@echo "=== Checking for unexpected Gauche references in compiler & runner sources ==="
	@if git grep -n "([g]auche" -- compiler/ backend/ runtime/ driver/ build/*.scm 2>/dev/null; then \
		echo "ERROR: Unexpected Gauche branch found in compiler/runner sources!" && exit 1; \
	fi
	@echo "[PASS] Zero Gauche dependency check passed."

check_scheme_no_diff: compiler
	@RUN_SCHEME="$(RUN_SCHEME)" ULISP_PASSES="$(PASSES)" bash tests/check_scheme_no_diff.sh

test_fast:
	@echo "=== [test_fast Tier 1/3] Static, S-expr Lint & Zero-Gauche Gates ==="
	@$(MAKE) --no-print-directory verify_zero_gauche test_lint_sexpr test_r7rs_traceability check_scheme_no_diff
	@echo "=== [test_fast Tier 2/3] Nanopass & C99 Core Regression Gates ==="
	@$(MAKE) --no-print-directory test_passes test_c99_int_lowering test_c99_e2e test_c99_pch_opt
	@echo "=== [test_fast Tier 3/3] Runtime & In-Memory Pipeline Smoke ==="
	@$(MAKE) --no-print-directory test_runtime test_in_memory_pipeline
	@echo "[PASS] make test_fast completed successfully."

test_scheme_shard_1: build/compiler_passes.scm $(PASS_COMMON) test_all_passes
	@mkdir -p build
	@$(RUN_SCHEME) scripts/run_scheme_shard.scm --name S1-BaseA \
		--prelude build/compiler_passes.scm $(PASS_COMMON) \
		--tests tests/test_passes.scm \
		        tests/test_pass_manager.scm \
		        tests/test_pass_manager_cache_invalidation.scm \
		        tests/test_nanopass_source_span.scm \
		        tests/test_diagnostic_reporter.scm \
		        tests/test_dataflow.scm \
		        tests/test_scope.scm

test_scheme_shard_2: build/compiler_passes.scm $(PASS_COMMON)
	@mkdir -p build
	@$(RUN_SCHEME) scripts/run_scheme_shard.scm --name S2-BaseB \
		--prelude build/compiler_passes.scm $(PASS_COMMON) \
		--tests tests/test_scope_and_binding.scm \
		        tests/test_include_source_loc.scm \
		        tests/passes/test_annotator.scm \
		        tests/passes/test_rtyper.scm \
		        tests/passes/test_lir.scm \
		        tests/test_sysv_abi_calls.scm \
		        tests/test_elf_sections_and_reloc.scm \
		        tests/test_self_sast.scm \
		        tests/test_general_inliner_fixpoint.scm \
		        tests/test_0cfa_devirt_monomorph.scm \
		        tests/test_backend_aarch64.scm

test_scheme_shard_3: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm peg/fuzzer.scm tests/shrinker.scm
	@mkdir -p build
	@$(RUN_SCHEME) scripts/run_scheme_shard.scm --name S3-LIR-C99 \
		--prelude build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) \
		          $(C99_FRONTEND_SOURCES) driver/c_driver.scm peg/fuzzer.scm tests/shrinker.scm \
		--tests tests/test_lir_semantics.scm \
		        tests/test_lir_dialect_separation.scm \
		        tests/test_hot_cold_block_splitting.scm \
		        tests/test_value_representation.scm \
		        tests/test_inline_asm.scm \
		        tests/test_ir_serialization.scm \
		        tests/test_c99_lexer.scm \
		        tests/test_c99_preprocessor.scm \
		        tests/test_c99_parser.scm \
		        tests/test_c99_int_lowering.scm \
		        tests/test_pass_vm_tv.scm \
		        tests/test_proof_dsl.scm \
		        tests/test_c99_lir_vm_checked.scm \
		        tests/test_c99_lua_idioms.scm \
		        tests/test_c_ddc_determinism.scm \
		        tests/test_self_dast.scm

test_scheme_shard_4: build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) $(C99_FRONTEND_SOURCES) driver/c_driver.scm build/c_driver_runner.scm
	@mkdir -p build
	@$(RUN_SCHEME) scripts/run_scheme_shard.scm --name S4-C99-E2E \
		--prelude build/compiler_passes.scm vm/lir_interpreter.scm $(PASS_COMMON) \
		          $(C99_FRONTEND_SOURCES) driver/c_driver.scm \
		--tests tests/test_c99_gnu_ext.scm \
		        tests/test_c99_struct_union_layout.scm \
		        tests/test_c99_pointers_and_escape.scm \
		        tests/test_c99_funcptr_and_switch_cfg.scm \
		        tests/test_c99_stdarg.scm \
		        tests/test_c99_setjmp_longjmp.scm \
		        tests/test_c99_bounds_sanitizer.scm \
		        tests/test_c99_floating_point.scm \
		        tests/test_sse2_xmm_abi.scm \
		        tests/test_c99_e2e_hello.scm \
		        tests/test_c99_pch_and_opt.scm \
		        tests/test_elf_static_linker.scm

test_scheme_shard_5: build/compiler_passes.scm $(PASS_COMMON) \
                     lib/ulisp/concurrency/passes/pass_split_planes.scm \
                     lib/ulisp/concurrency/passes/pass_check_affine.scm \
                     lib/ulisp/concurrency/passes/pass_fbip.scm \
                     lib/ulisp/concurrency/passes/pass_inline_hotpath.scm \
                     lib/ulisp/concurrency/passes/pass_inject_safepoints.scm
	@mkdir -p build
	@$(RUN_SCHEME) scripts/run_scheme_shard.scm --name S5-Concurrency \
		--prelude build/compiler_passes.scm $(PASS_COMMON) \
		          lib/ulisp/concurrency/passes/pass_split_planes.scm \
		          lib/ulisp/concurrency/passes/pass_check_affine.scm \
		          lib/ulisp/concurrency/passes/pass_fbip.scm \
		          lib/ulisp/concurrency/passes/pass_inline_hotpath.scm \
		          lib/ulisp/concurrency/passes/pass_inject_safepoints.scm \
		--tests $(ROOT_DIR)/tests/concurrency/test_pass_split_planes.scm \
		        $(ROOT_DIR)/tests/concurrency/test_pass_check_affine.scm \
		        $(ROOT_DIR)/tests/concurrency/test_pass_fbip.scm \
		        $(ROOT_DIR)/tests/concurrency/test_pass_inline_hotpath.scm \
		        $(ROOT_DIR)/tests/concurrency/test_pass_inject_safepoints.scm

test_scheme_shards: test_scheme_shard_1 test_scheme_shard_2 test_scheme_shard_3 test_scheme_shard_4 test_scheme_shard_5

test_sh_c99_gnu_ext: test_scheme_shard_4
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_gnu_ext.sh

test_sh_c99_struct_union_layout: test_scheme_shard_4
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_struct_union_layout.sh

test_sh_c99_pointers_and_escape: test_scheme_shard_4
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_pointers_and_escape.sh

test_sh_c99_funcptr_and_switch_cfg: test_scheme_shard_4
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_funcptr_and_switch_cfg.sh

test_sh_c99_stdarg: test_scheme_shard_4
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_stdarg.sh

test_sh_c99_setjmp_longjmp: test_scheme_shard_4
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_setjmp_longjmp.sh

test_sh_c99_bounds_sanitizer: test_scheme_shard_4
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_bounds_sanitizer.sh

test_sh_c99_floating_point: test_scheme_shard_4
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_floating_point.sh

test_sh_sse2_xmm_abi: test_scheme_shard_4
	@USE_GOSH="$(USE_GOSH)" bash tests/test_sse2_xmm_abi.sh

test_sh_c99_e2e: test_scheme_shard_4
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_e2e_hello.sh

test_sh_c99_pch_opt: test_scheme_shard_4
	@USE_GOSH="$(USE_GOSH)" bash tests/test_c99_pch_and_opt.sh

test_sh_elf_static_linker: test_scheme_shard_4
	@USE_GOSH="$(USE_GOSH)" bash tests/test_elf_static_linker.sh

test_sysv_abi_fuzz: build/c_driver_runner.scm scripts/gen_sysv_abi_tests.py tests/test_sysv_abi_fuzz.sh
	@USE_GOSH="$(USE_GOSH)" bash tests/test_sysv_abi_fuzz.sh

test_sh_sysv_abi_fuzz: test_scheme_shard_4 scripts/gen_sysv_abi_tests.py tests/test_sysv_abi_fuzz.sh
	@USE_GOSH="$(USE_GOSH)" bash tests/test_sysv_abi_fuzz.sh

test_c99_e2e_shells: test_sh_c99_gnu_ext test_sh_c99_struct_union_layout test_sh_c99_pointers_and_escape test_sh_c99_funcptr_and_switch_cfg test_sh_c99_stdarg test_sh_c99_setjmp_longjmp test_sh_c99_bounds_sanitizer test_sh_c99_floating_point test_sh_sse2_xmm_abi test_sh_c99_e2e test_sh_c99_pch_opt test_sh_elf_static_linker test_sh_sysv_abi_fuzz

TEST_MEM_PER_JOB_MB ?= 512
TEST_JOBS ?= $(shell cpu=$$(nproc 2>/dev/null || echo 4); mem_kb=$$(awk '/^MemAvailable:/ {print $$2; exit}' /proc/meminfo 2>/dev/null || echo 0); if [ "$${mem_kb:-0}" -gt 0 ]; then mj=$$(( mem_kb / ($(TEST_MEM_PER_JOB_MB) * 1024) )); [ "$$mj" -lt 1 ] && mj=1; [ "$$mj" -lt "$$cpu" ] && echo "$$mj" || echo "$$cpu"; else echo "$$cpu"; fi)
TEST_JFLAG = $(if $(filter -j% --jobserver%,$(MAKEFLAGS)),,-j$(TEST_JOBS))

TEST_PREBUILD_TARGETS = verify_zero_gauche lint_sexpr test_lint_sexpr test_r7rs_traceability build/compiler_passes.scm build/ulisp_stdlib.o build/c_driver_runner.scm compiler core
TEST_PARALLEL_TARGETS = test_cli_diagnostics test_reader_eof test_peg test_fuzz_xmm_float test_c99_stdlib_headers test_scheme_shards test_c99_e2e_shells test_parallel_move_resolver test_profiler test_runtime test_arena test_atomic test_queue test_channel test_boundary test_epoch test_context_switch test_scheduler test_multithread_scheduler test_links_monitors test_task_mailbox test_let_it_crash test_supervisor test_futex test_registry test_crash_logger test_io_uring test_concurrency_osal test_preemption test_eval_adapter test_concurrency_harness test_fuzz_lir test_lir_interpreter test_axiom_trace_refinement test_exceptions test_values test_call_cc test_eqv test_syntax_rules test_ports test_record test_promise test_case_lambda test_stdlib test_base_procedures test_srfi1 test_srfi_133 test_srfi_151 test_srfi_143 test_yellow_docket_macros test_srfi_115 test_srfi_180 test_srfi_214 test_srfi_101 test_srfi_135 test_gc_ephemeron test_hashtable test_letrec_star test_file_port test_string_to_number test_max_min test_format test_sort test_printer test_char test_bignum test_ieee754 test_process_context test_gc_growth test_gc_profile test_gc_hybrid test_gc_stress test_gc_stats test_jit test_c test_aot test_in_memory_pipeline

test:
	@echo "=== [ulisp test Phase 1/2] Prebuilding shared artifacts & static gates ==="
	@$(MAKE) --no-print-directory $(TEST_PREBUILD_TARGETS)
	@echo "=== [ulisp test Phase 2/2] Running parallel test suites (TEST_JOBS=$(TEST_JOBS), flag='$(TEST_JFLAG)') ==="
	@$(MAKE) --no-print-directory $(TEST_JFLAG) SKIP_PER_TEST_LINT=1 $(TEST_PARALLEL_TARGETS)

clean:
	rm -f tmp tmp_bin *.s *.o *.log
	@if [ -d build ]; then \
		find build -mindepth 1 ! -name 'scheme-stage*' ! -name 'stage*.s' ! -name 'stage*.o' -delete; \
	fi

distclean:
	rm -f tmp tmp_bin *.s *.o *.log
	rm -rf build bin

