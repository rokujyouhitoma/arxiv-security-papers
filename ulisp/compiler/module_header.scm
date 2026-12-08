;;; =======================================================================
;;; ULisp Compiler Module Header & Interface Specification
;;; Conforms to DSN-33 Architecture Specification & Issue #608
;;; =======================================================================

;; I/O Compatibility Macros (expanding to stdlib runtime ports)
(define-syntax newline
  (syntax-rules ()
    ((newline) (port-newline *stdout-port*))
    ((newline p) (port-newline p))))

(define-syntax display
  (syntax-rules ()
    ((display val) (port-display val *stdout-port*))
    ((display val p) (port-display val p))))

(define-syntax write
  (syntax-rules ()
    ((write val) (port-write val *stdout-port*))
    ((write val p) (port-write val p))))

(define-syntax read
  (syntax-rules ()
    ((read) (port-read *stdin-port*))
    ((read p) (port-read p))))

(define-syntax read-u8
  (syntax-rules ()
    ((read-u8) (port-read-u8 *stdin-port*))
    ((read-u8 p) (port-read-u8 p))))

(define-syntax read-char
  (syntax-rules ()
    ((read-char) (port-read-char (current-input-port)))
    ((read-char p) (port-read-char p))))

(define-syntax read-string
  (syntax-rules ()
    ((read-string k) (port-read-string k (current-input-port)))
    ((read-string k p) (port-read-string k p))))

(define-syntax write-string
  (syntax-rules ()
    ((write-string s) (port-write-string s (current-output-port)))
    ((write-string s p) (port-write-string s p))))

(define-syntax flush-output-port
  (syntax-rules ()
    ((flush-output-port) (port-flush-output (current-output-port)))
    ((flush-output-port p) (port-flush-output p))))

(define-syntax write-u8
  (syntax-rules ()
    ((write-u8 b) (port-write-u8 b *stdout-port*))
    ((write-u8 b p) (port-write-u8 b p))))

(define-syntax write-bytevector
  (syntax-rules ()
    ((write-bytevector bv)
     (let ((b bv))
       (port-write-bytevector-range b *stdout-port* 0 (bytevector-length b))))
    ((write-bytevector bv p)
     (let ((b bv))
       (port-write-bytevector-range b p 0 (bytevector-length b))))
    ((write-bytevector bv p start)
     (let ((b bv))
       (port-write-bytevector-range b p start (bytevector-length b))))
    ((write-bytevector bv p start end)
     (port-write-bytevector-range bv p start end))))

;; String-append macro (expanding to stdlib string-append2)
(define-syntax string-append
  (syntax-rules ()
    ((string-append) "")
    ((string-append s) s)
    ((string-append s1 s2) (string-append2 s1 s2))
    ((string-append s1 s2 s3) (string-append2 s1 (string-append2 s2 s3)))
    ((string-append s1 s2 s3 s4) (string-append2 s1 (string-append2 s2 (string-append2 s3 s4))))
    ((string-append s1 s2 s3 s4 s5) (string-append2 s1 (string-append2 s2 (string-append2 s3 (string-append2 s4 s5)))))
    ((string-append s1 s2 s3 s4 s5 s6 ...) (string-append2 s1 (string-append s2 s3 s4 s5 s6 ...)))))

(define-syntax string->number
  (syntax-rules ()
    ((string->number s) (string->number-core s 10 #f))
    ((string->number s r) (string->number-core s r #t))))

;; Declare inter-module extern identifiers so the compiler's reader interns them into *symbol-registry*
(define-syntax %declare-extern-identifiers
  (syntax-rules ()
    ((%declare-extern-identifiers id ...)
     (begin))))

(%declare-extern-identifiers
  quote
  quasiquote
  unquote
  unquote-splicing
  vector
  bytevector
  ...
  _
  guard
  cons
  list
  append
  map
  nanopass-map2
  nanopass-map3
  lambda
  let
  let*
  letrec
  if
  begin
  set!
  define
  %program
  entry
  exit
  L_cst
  L_src
  L_core
  L_anf
  L_lifted
  L_lir_core
  L_lir_managed
  L_mir_ssa
  L_lir_mach
  __lang_L_mir_ssa
  __lang_L_lir_mach
  parse-L_mir_ssa
  unparse-L_mir_ssa
  parse-L_lir_mach
  unparse-L_lir_mach
  L_asm_x86
  L_asm_aarch64
  L_x86_64
  L_aarch64
  L_c
  L_cst?
  L_src?
  L_core?
  L_anf?
  L_lifted?
  L_lir_core?
  L_lir_managed?
  L_mir_ssa?
  L_lir_mach?
  *abstract-lir-registers*
  *abstract-lir-float-registers*
  *x86-mach-registers*
  *x86-mach-float-registers*
  lir-abstract-register?
  lir-x86-physical-register?
  lir-abstract-reg->x86
  lir-lower-abstract-regs-to-x86
  lir-verify-no-x86-physical-regs
  L_asm_x86?
  L_asm_aarch64?
  string-append2
  vector-append2
  bytevector-append2
  nanopass-try-clause
  nanopass-catamorphism-step
  set-current-pass!
  nanopass-verifier-enabled?
  nanopass-verify-ast
  with-call-frame
  nanopass-display-ast-diff
  nanopass-trace-enabled?
  nanopass-register-language!
  nanopass-parse-language-spec
  nanopass-parse
  nanopass-unparse
  nanopass-ast-valid?
  nanopass-parse-nt
  current-jiffy
  jiffies-per-second
  sys-getenv
  get-environment-variable
  get-environment-variables
  command-line
  sys-chmod
  sys-fork
  sys-execve
  sys-wait4
  sys-waitpid
  process-exec
  file-exists?
  delete-file
  open-input-file
  open-output-file
  close-input-port
  close-output-port
  call-with-input-file
  call-with-output-file
  current-input-port
  current-output-port
  current-error-port
  port-read-string
  port-write-string
  port-flush-output
  num-bitwise-and
  num-bitwise-ior
  ulisp_fn_num_bitwise_and
  ulisp_fn_num_bitwise_ior
  bitwise-not
  bitwise-xor
  arithmetic-shift
  sys-bench-passes?
  sys-clock-gettime-monotonic
  gc-current-heap-bytes
  gc-reclaim-if-over!
  occurs-in?
  unboxed-fn?
  *top-level-vars*
  *top-level-fns*
  slurp-single-file
  desugar-libraries-and-imports
  expand-dsl-forms
  expand-macros-in-forms
  rewrite-top-level
  desugar-all
  fold-const-op-boxed
  cp0-fold-expr-boxed
  cp0-asm-or-runtime-stub-name?
  cp0-has-unsafe-inline-op?
  cp0-expr-cost
  cp0-collect-use-counts
  cp0-alpha-rename-expr
  cp0-beta-reduce
  frontend-inline-pass
  loop-fusion-optimize
  cp0-optimize
  frontend-fixpoint-max-iterations
  set-frontend-fixpoint-max-iterations!
  run-frontend-fixpoint
  lir-core-fixpoint-max-iterations
  set-lir-core-fixpoint-max-iterations!
  lir-core-fixpoint-pass-id?
  run-lir-core-fixpoint-pipeline
  run-registered-pass
  lvn-all
  anf-all
  expand-macros-in-forms-with-env
  *frontend-default-macro-fuel*
  make-frontend-env
  frontend-env?
  frontend-env-mode
  frontend-env-macros
  frontend-env-set-macros!
  frontend-env-imports
  frontend-env-add-import!
  frontend-env-r7rs-env
  frontend-env-set-r7rs-env!
  frontend-env-fuel-limit
  frontend-env-seed-macros!
  frontend-validate-import-spec!
  frontend-validate-forms-imports!
  r7rs-frontend-compile-to-core-anf
  compile-forms-to-core-anf
  reset-last-resolved-scope-tree!
  reset-cfa-state!
  cfa-analyze-program
  cfa-monomorphize-all
  get-cfa-closure-set
  get-cfa-singleton-target
  get-cfa-lambda-info
  cfa-lam-owner
  cfa-lam-arity
  annotate-all
  type-flonum
  type-flonum?
  rtyper-all
  record-unboxed-flonum-fn!
  unboxed-flonum-fn?
  rtyper-wrap-box-flonum
  rtyper-wrap-unbox-flonum
  rtyper-flonum-binop
  contify-all
  closure-convert
  tbaa-type-class
  tbaa-disjoint?
  tbaa-invalidate-loads
  tbaa-find-load
  collect-escaped-vars-with-summary
  compute-interprocedural-escape-summary
  alias-escape-all
  sra-all
  generate-lir
  *enable-lir-linear-scan*
  lir-linear-scan-enabled?
  set-lir-linear-scan-enabled!
  lir-imm32-constant
  lir-cold-label-sym?
  lir-hot-exit-label-sym?
  lir-split-unconditional-terminator?
  lir-split-extract-flat-label
  lir-cold-raise-or-trap-block?
  lir-split-hot-cold-in-body
  lir-split-hot-cold-blocks
  lir-fuse-branches
  lir-regalloc-inst-branches-to-cold-slow?
  lir-peephole-optimize
  lir-compact-stack-slots
  lir-compact-stack-slots-in-ir
  lir-color-stack-slots
  lir-color-stack-slots-in-ir
  lir-collect-escaped-stack-ivs
  lir-pass-133a-const-fold
  lir-pass-133b-window-peephole
  lir-pass-133c-ext-fold
  lir-pass-133d-stack-forward
  lir-pass-133e-dse
  lir-pass-133f-linear-scan
  lir-pass-133g-reg-coalesce
  *x86-cold-asm-insts*
  lir-physical-register-sym?
  lir-virtual-register?
  lir-tree-has-virtual-reg?
  lir-block-param-physical?
  lir-check-no-virtual-regs
  lir-verify-mach-purity
  validate-mir-ssa
  verify-mir-ssa
  validate-mach-lir
  verify-mach-lir
  lir-verify-parallel-move-plan
  *lir-pmov-gpr-scratch-pool*
  *lir-pmov-fpr-scratch-pool*
  lir-pmov-unwrap-reg
  lir-pmov-phys-reg-sym?
  lir-pmov-canon-exact-reg
  lir-pmov-canon-gpr-family
  lir-pmov-loc-equal?
  lir-pmov-reg-aliases?
  lir-pmov-float-loc?
  lir-pmov-stack-loc?
  lir-pmov-mem-loc?
  lir-pmov-rsp-loc?
  lir-pmov-loc-reads?
  lir-pmov-select-scratch
  lir-parallel-move-plan
  lir-emit-single-move
  lir-emit-parallel-moves
  lir-emit-parallel-moves-with-usage
  lir-to-mir-ssa
  braun-ssa-transform-program
  lower-mir-ssa-to-mach-lir
  braun-dominates?
  braun-detect-natural-loops
  pm-compute-loop-info
  braun-ensure-loop-preheader
  mir-ssa-licm-optimize
  braun-ssa-licm
  mir-ssa-loop-unswitch-bce-optimize
  mir-ssa-sccp-optimize
  braun-ssa-sccp
  mir-ssa-gvn-optimize
  braun-ssa-gvn
  mir-ssa-adce-optimize
  braun-ssa-adce
  *c99-lower-mir-hook*
  *c99-lower-abi-hook*
  *c99-lower-inline-asm-hook*
  c99-lower-mir-pass-run
  c99-lower-abi-pass-run
  c99-lower-inline-asm-pass-run
  *enable-lir-linear-scan*
  lir-linear-scan-enabled?
  set-lir-linear-scan-enabled!
  port-write-bytevector-range
  port-write-bytevector
  port-read-char
  %file-input-port
  assemble-and-build-elf-obj
  emit-x86-64-elf-obj
  build-x86-64-elf-obj
  emit-x86-64-profiled
  build-x86-64-elf-obj-profiled
  assemble-x86-relocatable-profiled
  profile-x86-asm-parse-only
  assemble-stream-to-elf-obj
  record-picopass-firing!
  picopass-enabled?
  register-mandatory-picopass!
  disable-picopass!
  enable-picopass!
  auto-bisect-picopasses
  with-disabled-picopasses
  reset-disabled-picopasses!
  reset-picopass-provenance!
  enable-picopass-provenance!
  disable-picopass-provenance!
  picopass-provenance-enabled?
  get-picopass-firing-counts
  get-picopass-firing-log
  rule-mandatory?
  picopass-mandatory?
  femto-get-cached-attr
  femto-register-attr-dependencies!
  femto-cache-invalidate-tags!
  femto-cache-invalidate-node!
  femto-cache-reset!
  femto-cache-stats
  femto-cache-hit-rate
  expr-size-le?
  define-value-repr
  repr:scheme-64bit-tagged
  repr:c-unboxed
  repr:nan-boxing-64bit
  repr:guest-3bit-tagged
  scheme-standard
  c-unboxed
  nan-boxing-64bit
  guest-3bit-tagged
  guest-tagged
  current-value-repr
  value-repr-name
  with-value-repr
  *static-const-counter*
  *static-constants*
  can-emit-static-quoted-datum?
  intern-static-constant!
  repr-encode-immediate
  repr-emit-box-fixnum
  repr-emit-unbox-fixnum
  repr-emit-box-flonum
  repr-emit-unbox-flonum
  repr-special-tag
  repr-special-shift
  repr-encode-special-with
  repr-encode-special
  repr-decode-special-with
  repr-decode-special
  repr-encode-undef
  repr-nan-box-base
  repr-nan-box-payload-mask
  repr-nan-box-tag-shift
  repr-nan-box-tag-unit
  repr-nan-box-subtag
  repr-nan-boxed-value?
  repr-nan-tag-of
  repr-nan-box-pointer
  repr-nan-pointer?
  repr-nan-unbox-pointer
  repr-nan-box-special
  repr-nan-special?
  repr-nan-unbox-special
  repr-gc-heap-tags-with
  repr-gc-heap-tags
  repr-gc-heap-value?
  repr-gc-untag-ptr
  repr-format-tagged-value
  repr-runtime-constant-alist
  repr-generate-runtime-printer-defs
  make-binding
  binding?
  binding-id
  binding-source-name
  binding-unique-sym
  binding-kind
  binding-namespace
  binding-scope-id
  binding-storage-class
  binding-type-attr
  binding-visibility
  binding-scope-set
  binding-source-span
  lookup-binding-by-id
  lookup-binding-by-symbol
  binding-id-set-union
  binding-id-set-difference
  binding-id-set-intersection
  resolve-hygienic-binding
  scope-define!
  scope-lookup-binding
  scope-lookup-kind
  scope-typedef-name?
  make-scope-manager
  scope-manager-push!
  scope-manager-pop!
  free-binding-ids
  closure-capture-binding-ids
  symbol->hash-idx
  open-binary-input-file
  open-binary-output-file
  port-read-u8
  port-write-u8
  bitwise-and
  bitwise-ior
  source-span?
  make-source-span
  %make-source-span-raw
  dual-source-span?
  make-dual-source-span
  %make-dual-source-span-raw
  any-source-span?
  span-guest-file
  span-guest-line
  span-guest-col
  span-interp-file
  span-interp-line
  span-interp-col
  span-effective-file
  span-effective-line
  span-effective-col
  span-effective-interp-file
  span-effective-interp-line
  span-effective-interp-col
  dual-source-span->source-span
  span-file
  span-start-line
  span-start-col
  span-end-line
  span-end-col
  span-macro-origin
  span-node-id
  sbi-serialize
  sbi-deserialize
  sbi-deserialize-full
  sbi-write-file
  sbi-read-file
  sbi-read-file-full
  sbi-binary-bytevector?
  sbi-binary-file?
  sbi-import-forms
  sbi-cache-valid?
  sbi-load-or-build-pch
  sbi-merge-lir-modules
  sbi-sha256-bytevector
  sbi-sha256-string
  sbi-sha256-file
  sbi-sha256-hex
  *pass-analysis-contracts*
  *pass-proc-analysis-contracts*
  *nanopass-pre-pass-analysis-hook*
  *nanopass-post-pass-analysis-hook*
  normalize-analysis-spec-list
  alist-upsert-eq
  register-pass-analysis-contract!
  register-pass-proc-analysis-contract!
  lookup-pass-analysis-contract
  reset-pass-analysis-contracts!
  nanopass-invoke-pre-pass-analysis!
  nanopass-invoke-post-pass-analysis!
  set-pass-analysis-contract!
  pass-analysis-contract
  pass-requires-analyses
  pass-preserves-analyses
  pass-invalidates-analyses
  make-analysis-descriptor
  register-analysis-property!
  lookup-analysis-property
  require-analysis
  invalidate-analysis!
  invalidate-all-analyses!
  ensure-pass-required-analyses!
  apply-pass-analysis-invalidation!
  reset-analysis-cache!
  analysis-cache-stats
  analysis-valid?
  get-cached-analysis
  analysis-compute-count
  analysis-hit-count
  analysis-invalidation-count
  init-default-analysis-properties!
  *last-fixpoint-iterations*
  *last-fixpoint-converged?*
  last-fixpoint-iterations
  last-fixpoint-converged?
  frontend-dirty-mask
  set-frontend-dirty-mask!
  resolve-fixpoint-pass-descriptor
  make-pass-descriptor-with-opts
  scope-define-opts
  cdr*
  memv
  assv
  member
  string->number-core
  run-pass-fixpoint
  stage-poly-lower
  stage-poly-lower-form
  stage-poly-lower-all
  contains-stage-meta-syntax?
  eval-in-stage
  eval-core-anf
  eval-core-anf-value
  eval-r7rs-via-core-anf
  make-now-dict
  make-later-dict
  futamura-first-projection
  futamura-second-projection
  futamura-third-projection
  verify-core-anf-five-way-equivalence
  register-core-anf-trace-hook!
  make-r7rs-core-anf-eval-backend
  with-spec-limits
  current-max-spec-instances
  current-max-spec-depth
  run-triple-differential-oracle
  run-true-triple-differential-oracle
  verify-residual-anf-conformance
  %number?
  %complex?
  %real?
  %rational?
  %integer?
  %exact?
  %inexact?
  %exact-integer?
  lower-lir-reg8
  canonical-x86-set-cc
  x86-reg8->reg64
  x86-set-overflow-cc?
  x86-set-eq-ne-cc?
  *lir-sem-two8*
  *lir-sem-sign8*
  *lir-sem-two16*
  *lir-sem-sign16*
  *lir-sem-two32*
  *lir-sem-sign32*
  *lir-sem-two64*
  *lir-sem-sign64*
  *lir-sem-max-s64*
  *lir-sem-min-s64*
  *lir-sem-max-u64*
  lir-sem-u64
  lir-sem-s64
  lir-sem-u32
  lir-sem-s32
  lir-sem-u16
  lir-sem-s16
  lir-sem-u8
  lir-sem-s8
  lir-sem-u64-and
  lir-sem-u64-ior
  lir-sem-u64-xor
  lir-sem-u64-not
  lir-sem-shl64
  lir-sem-shr64
  lir-sem-sar64
  lir-poison-val
  lir-poison?
  lir-poison-reason
  lir-ub-val
  lir-ub?
  lir-ub-tag
  lir-ub-detail
  lir-concrete-val?
  *pass-vm-tv-hook*
  register-pass-vm-tv-hook!
  current-pass-vm-tv-hook
  *lir-op-registry*
  make-lir-op-spec
  lir-op-spec?
  lir-op-spec-name
  lir-op-spec-category
  lir-op-spec-syntax
  lir-op-spec-arity-min
  lir-op-spec-arity-max
  lir-op-spec-flags-effect
  lir-op-spec-writes-fn
  lir-op-spec-clobbers-fn
  lir-op-spec-mem-effect-fn
  lir-op-spec-pure-eval-fn
  lir-op-spec-summary
  register-lir-op!
  lookup-lir-op
  lir-op-registered?
  all-lir-op-specs
  make-lir-op-spec-from-clauses
  lir-op-arity-ok?
  lir-op-writes
  lir-op-clobbers
  lir-op-mem-effect
  lir-op-flags-effect
  lir-op-memory-barrier?
  lir-op-defines-reg?
  lir-semantics-eval-pure
  *verify-each-pass-vm*
  verify-each-pass-vm-vectors
  enable-verify-each-pass-vm!
  disable-verify-each-pass-vm!
  lir-tv-eligible-lang?
  pass-vm-tv-verify-step!
  *diagnostic-finalize-hook*
  *diagnostic-format-mode*
  *diagnostic-sarif-out-path*
  *diagnostic-collected-list*
  *diagnostic-sarif-emitted*
  *sast-rule-catalog*
  *diagnostic-meta-table*
  diagnostic-set-ast-path!
  diagnostic-ast-path
  diagnostic-set-fix-hint!
  diagnostic-fix-hint
  diagnostic-collected-list
  set-diagnostic-format-mode!
  diagnostic-format-mode
  diagnostic-safe-output-path?
  set-diagnostic-sarif-out!
  diagnostic-sarif-out
  register-sast-rule!
  lookup-sast-rule
  set-diagnostic-suppress-output!
  diagnostic-suppress-output?
  format-diagnostic-sexpr
  format-diagnostic-sexpr-pretty
  sarif-json-escape-string
  format-diagnostics-sarif-json
  write-sarif-file!
  finalize-diagnostics!
  *attopass-visit-counter*
  attopass-reset-visit-counter!
  attopass-visit-counter
  make-fused-attopass-suite
  fused-attopass-suite?
  fused-attopass-suite-name
  fused-attopass-suite-rules
  fused-attopass-suite-check-node
  run-fused-attopass-suite
  nanopass-expand-define-attopass-suite
  *self-sast-enabled*
  *sast-violation-count*
  *sast-current-file*
  *sast-current-fn*
  *sast-current-frame-size*
  *sast-managed-mode*
  *sast-max-frame-bytes*
  enable-self-sast!
  disable-self-sast!
  self-sast-enabled?
  sast-reset-violations!
  sast-violation-count
  sast-report-violation!
  atto-sast-cwe119-bounds
  atto-sast-cwe843-type-abi
  atto-sast-cwe400-resource
  sast-lir-suite
  sast-audit-lir-program
  atto-selfhost-subset
  atto-stage-poly-csp
  sast-scheme-suite
  sast-audit-scheme-expr
  sast-audit-scheme-forms
  sast-audit-scheme-file
  sast-report-violation-with-patch!
  sast-needs-instrumentation?
  sast-audit-c99-ast
  *taint-untainted*
  *taint-tainted*
  *taint-top*
  taint-leq?
  taint-join
  taint-meet
  taint-tainted?
  make-taint-lattice
  *taint-default-lattice*
  sast-analyze-mir-taint
  *c-backend-hardened-mode*
  *c-backend-libfuzzer-mode*
  enable-c-hardened-mode!
  disable-c-hardened-mode!
  c-hardened-mode?
  enable-c-libfuzzer-mode!
  disable-c-libfuzzer-mode!
  c-libfuzzer-mode?
  ;; Issue #994: Proof DSL, Difference Logic, Tactics & Seal Verifier
  *proof-max-vars*
  *proof-max-edges*
  *proof-max-tactic-steps*
  *proof-safe-int-bound*
  proof-safe-int?
  proof-safe-add
  proof-safe-sub
  proof-safe-mul
  proof-len-sym
  proof-len-sym?
  proof-make-affine
  proof-affine?
  proof-affine-const
  proof-affine-terms
  proof-affine-insert-term
  proof-affine-add
  proof-affine-scale
  proof-affine-sub
  proof-affine-zero?
  proof-affine-equal?
  proof-normalize-affine
  proof-dl-empty
  proof-dl-ctx?
  proof-dl-vars
  proof-dl-edges
  proof-dl-ensure-var
  proof-dl-add-edge
  proof-dl-add-affine-le
  proof-dl-add-cmp
  proof-dl-add-formula-impl
  proof-dl-add-formula
  proof-dl-unsat?
  proof-dl-build-ctx-from-hyps
  proof-dl-entails?
  *proof-tactic-gensym-counter*
  proof-tactic-gensym
  proof-make-goal
  proof-goal-hyps
  proof-goal-target
  proof-make-state
  proof-state-goals
  proof-state-fn-defs
  proof-state-thm-env
  proof-state-step-box
  proof-state-with-goals
  proof-tactic-tick!
  proof-subst-expr
  proof-match-pattern
  proof-rewrite-first
  proof-unfold-expr
  proof-simp-expr
  proof-find-first-if
  proof-replace-exact-node
  proof-goal-discharged?
  proof-apply-tactic-to-goal
  proof-run-tactics
  *proof-seal-cap*
  *proof-verify-enabled*
  *proof-stats-enabled*
  *proof-error-count*
  *proof-verified-table*
  *proof-fn-defs*
  *proof-theorem-env*
  *proof-stats*
  enable-proof-verification!
  disable-proof-verification!
  proof-verification-enabled?
  enable-proof-stats!
  proof-stats-enabled?
  proof-error-count
  proof-stat-inc!
  proof-stats-summary
  reset-proof-state!
  print-proof-stats-report
  %proof-make-span
  proof-report-error!
  proof-make-seal
  proof-valid-seal?
  proof-seal-has-attr?
  proof-seal-inner
  proof-report-forged-seal!
  proof-record-verified-fn!
  proof-fn-terminating-sealed?
  proof-mint-c99-bce-seal!
  proof-record-scheme-bce!
  proof-record-fuel-elided!
  proof-forged-declare-item?
  proof-scan-for-forged-seal!
  proof-collect-set-vars
  proof-checked-prim-spec
  proof-negate-formula
  proof-branch-hyps-true
  proof-branch-hyps-false
  proof-hyps-have-pair?
  proof-structural-cdr-of?
  proof-try-seal-checked-access
  proof-parse-define-total
  proof-verify-call-measure
  proof-verify-and-seal-expr
  proof-expand-define-total
  proof-parse-forall-preds
  proof-parse-define-theorem
  proof-expand-define-theorem
  proof-record-and-seal-form
  *proof-equiv-max-nodes*
  *proof-equiv-max-steps*
  *proof-rewrite-lemmas*
  lir-sem-op-sym-kind
  dataflow-export-unary-facts
  proof-register-rewrite-lemma!
  equiv-norm-expr
  proof-sym-init-state
  proof-sym-step
  proof-sym-exec-block
  proof-sym-exec-cfg
  proof-verify-partial-equiv
  proof-verify-equiv-certificate
  proof-verify-total-equiv
  proof-verify-superopt-candidate
  proof-export-lean4-obligation
  proof-verify-equiv-file
  *axiom-verified-patches*
  axiom-reset-verified-patches!
  axiom-reset-benchmark-gate!
  axiom-evaluate-benchmark-gate
  axiom-register-benchmark-gate!
  axiom-load-benchmark-gate-file!
  axiom-verify-and-seal-patch-bundle
  axiom-apply-verified-patches
  axiom-extract-hot-lir-functions
  proof-apply-verified-patch-file
  proof-dump-hot-lir-file
  elf64-parse-object
  elf64-list-text-functions
  elf-extract-safe-skeleton
  elf-verify-text-bytes
  elf-verify-lir-against-object
  verify-text-extract-skeleton-file
  verify-text-compare-files
  x86-decode-inst
  x86-disasm-slice
  cfg-build-from-disasm
  elf-analyze-diff
  analyze-diff-files
  lir-sem-uW
  lir-sem-sW
  lir-sem-eval-op-w
  lir-sem-refines-w?
  register-peephole-verif-rule!
  get-registered-peephole-verif-rules
  verify-peephole-rule-w
  verify-all-registered-peephole-rules
  rewrite-rule->smt2
  *ctfe-elided-hard-limit*
  *ctfe-fuel-elided-active*
  *ctfe-elided-steps*
  ctfe-step-fuel
  mix-eval-direct
  mix-specialize-and-eval
  ;; Cross-LIR-Unit Exports (#1000 Split)
  %lir-copy-prefix
  %lir-make-filled-vector
  %lir-map-keep-eq
  %lir-opt-gpr-bit
  %lir-transform-fn-body
  %lir-transform-ir-bodies
  *canonical-lir-float-registers*
  *lir-c99-mode*
  *lir-c99-m2r-first-iter*
  *lir-inl-uid*
  *lir-allow-nonstatic-inline*
  lir-set-c99-mode!
  lir-bm1-step-live
  lir-bm1-union
  lir-bmw-copy
  lir-bmw-copy-into!
  lir-bmw-equal?
  lir-bmw-make-empty
  lir-bmw-reset-empty!
  lir-bmw-step-live!
  lir-bmw-union-into!
  lir-body-scheme-lir?
  lir-c99-safe-typed-int-slots
  lir-collect-call-arg-ivs
  lir-collect-prologue-cs-ivs
  lir-cond-fallthrough-branch?
  lir-dedup-immutable-slot-copies
  lir-dse-analyze-bitset-eligibility
  lir-dse-any-live-dead?
  lir-dse-block-succs
  lir-dse-build-call-arg-reads-list
  lir-dse-build-prev-nonloc-list
  lir-dse-c99-call-arg-reads
  lir-dse-call-read-ivs
  lir-dse-cfg-hard-barrier-mode?
  lir-dse-inst-escapes-rsp?
  lir-dse-inst-modifies-rsp?
  lir-dse-live-union
  lir-dse-neg-store-range
  lir-dse-rsp-load-range
  lir-dse-split-blocks
  lir-dse-step-live-with-ctx-full
  lir-dse-tree-contains-sym?
  lir-dse-type-width
  lir-ebb-heap-cse
  lir-elim-diamond-slot-joins
  lir-eliminate-dead-stack-stores-in-ir
  lir-eliminate-dead-stack-stores-with-sp-ctx
  lir-ext-safe-intra-block-op?
  lir-extend-slot-backward-jumps!
  lir-extract-switch-case-label
  lir-extract-switch-cases
  lir-float-register?
  lir-floor8
  lir-fold-gpr-dead-after?
  lir-fold-local-stack-addr-derefs
  lir-fold-redundant-extensions
  lir-fold-redundant-extensions-in-ir
  lir-forward-stack-slots
  lir-forward-stack-slots-in-ir
  lir-fsa-flags-dead-after?
  lir-fsa-gpr?
  lir-has-nested-blocks?
  lir-inline-static-c99-functions
  lir-iv-insert
  lir-iv-overlaps?
  lir-iv-union
  lir-label-inst?
  lir-linear-scan-allocate-body-with-ctx
  lir-linear-scan-allocate-ir
  lir-peephole-fold-consts-in-ir
  lir-peephole-fold-int-const-ops
  lir-peephole-has-argc-prologue?
  lir-peephole-imm32?
  lir-peephole-inst-returns-twice?
  lir-peephole-reg?
  lir-peephole-rsp-lea-offset
  lir-peephole-stack-op-subst-safe?
  lir-peephole-subst-stack-read
  lir-peephole-window-pass
  lir-prune-unreachable-blocks
  lir-regalloc-compute-masks-pair
  lir-regalloc-inst-clobbers-rcx?
  lir-regalloc-skip-locs-idx
  lir-sp-label-hash
  lir-xmm-bit
  lower-managed-dialect
  managed-dialect-opcode?
  optimize-peephole-fixpoint
  post-pass-checkers-enabled?
  enable-post-pass-checkers!
  disable-post-pass-checkers!
  register-post-pass-checkers-hook!
  verify-ssa-dominance-and-phis
  verify-regalloc-equivalence
  verify-safepoint-stackmaps
  verify-post-pass-invariants
  lrat-max-steps
  lrat-set-max-steps!
  lrat-verify-unsat
  lrat-verify-unsat-detailed
  bv-search-solve
  axiom-bv-max-conflicts
  axiom-bv-set-max-conflicts!
  axiom-bv-set-search-proc!
  axiom-bv-reset-search-proc!
  axiom-bv-check-formula
  axiom-bv-prove-implication
  axiom-audit-dependencies
  axiom-audit-passed?
  axiom-with-fresh-audit-state
  axiom-verify-fresh
  axiom-check-precondition-sat
  axiom-dump-expanded-theorem
  axiom-model-boundary-report
  axiom-sym-exec-region
  axiom-region-modified-regs
  axiom-region-written-addrs
  axiom-verify-region-coverage
  axiom-verify-region-frame
  axiom-verify-compositional-regions
  obs-spec-check-trace-prefix
  axiom-sym-exec-trace-bounded
  axiom-verify-trace-prefix-simulation
  axiom-verify-jit-deopt-equivalence
  axiom-verify-interpreter-refinement
  proof-lean4-contains-sorry?
  proof-verify-equiv-file-audited)

(define-syntax number?
  (syntax-rules ()
    ((_ x) (let ((__v x)) (if (fixnum? __v) #t (%number? __v))))))
(define-syntax complex?
  (syntax-rules ()
    ((_ x) (let ((__v x)) (if (fixnum? __v) #t (%complex? __v))))))
(define-syntax real?
  (syntax-rules ()
    ((_ x) (let ((__v x)) (if (fixnum? __v) #t (%real? __v))))))
(define-syntax rational?
  (syntax-rules ()
    ((_ x) (let ((__v x)) (if (fixnum? __v) #t (%rational? __v))))))
(define-syntax integer?
  (syntax-rules ()
    ((_ x) (let ((__v x)) (if (fixnum? __v) #t (%integer? __v))))))
(define-syntax exact?
  (syntax-rules ()
    ((_ x) (let ((__v x)) (if (fixnum? __v) #t (%exact? __v))))))
(define-syntax inexact?
  (syntax-rules ()
    ((_ x) (let ((__v x)) (if (fixnum? __v) #f (%inexact? __v))))))
(define-syntax exact-integer?
  (syntax-rules ()
    ((_ x) (let ((__v x)) (if (fixnum? __v) #t (%exact-integer? __v))))))


