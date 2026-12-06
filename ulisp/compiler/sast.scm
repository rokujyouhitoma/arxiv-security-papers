;;; =======================================================================
;;; ULisp Compiler: Self-SAST Security Audit Gate & Fused Attopass Suites
;;; Conforms to DSN-33-12, DSN-33-13, DSN-33-42 & Issue #993
;;; =======================================================================
;;; Provides single-walk O(N) non-destructive Self-SAST auditing over:
;;;   1. Common IR (L_mir_ssa / L_lir_core): CWE-119, CWE-843, CWE-400
;;;   2. Scheme CST/Source (L_cst / L_src): Self-Hosting Subset + Stage-Poly CSP
;;;   3. Dual machine-readable emission: S-expression & OASIS SARIF 2.1.0
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 1. Rule Catalog Registration & Boxed State
;;; -----------------------------------------------------------------------

(register-sast-rule! 'SAST-CWE-119      "CWE-119" "Static Stack/Heap Bounds or NULL Pointer Audit" "")
(register-sast-rule! 'SAST-CWE-843      "CWE-843" "Register Domain, LIR Opcode Arity & Call ABI Type Audit" "")
(register-sast-rule! 'SAST-CWE-400      "CWE-400" "Excessive Stack Frame or Unsafepointed Loop Audit" "")
(register-sast-rule! 'SAST-SELFHOST-001 "CWE-704" "Dotted Variadic Form Unsupported in Self-Host ABI" "")
(register-sast-rule! 'SAST-SELFHOST-002 "CWE-628" "case-lambda Clause Exceeds 6 Fixed Parameters" "")
(register-sast-rule! 'SAST-SELFHOST-003 "CWE-628" "Builtin Arithmetic/Constructor Arity Incompatible with Self-Host" "")
(register-sast-rule! 'SAST-SELFHOST-004 "CWE-704" "First-Class Primitive Reference Unsupported in Self-Host" "")
(register-sast-rule! 'SAST-SELFHOST-005 "CWE-843" "Mutable Local set! Prohibited in Self-Host Compiler" "")
(register-sast-rule! 'SAST-SELFHOST-006 "CWE-843" "procedure? Checked Before pair?/list? Under Shared Tag 0x1" "")
(register-sast-rule! 'SAST-CSP-001      "CWE-704" "Cross-Stage Lift of Closure/Box/Continuation Across CSP" "")
(register-sast-rule! 'SAST-CWE-134      "CWE-134" "Non-Literal Format String in C99 Call" "")
(register-sast-rule! 'SAST-CWE-190      "CWE-190" "Implicit Narrowing or Unchecked Integer Overflow" "")
(register-sast-rule! 'SAST-CWE-195      "CWE-195" "Signed-to-Unsigned Implicit Conversion" "")
(register-sast-rule! 'SAST-CWE-20       "CWE-20"  "Cross-Language FFI Tainted Sink Without Proof Seal" "")
(register-sast-rule! 'SAST-MACRO-001    "CWE-676" "Dangerous Unsafe C99 Function or Macro Expansion" "")

(define *self-sast-enabled* (cons #f '()))
(define *sast-violation-count* (cons 0 '()))
(define *sast-current-file* (cons "<unknown>" '()))
(define *sast-current-fn* (cons '%main '()))
(define *sast-current-frame-size* (cons 0 '()))
(define *sast-managed-mode* (cons #t '()))
(define *sast-max-frame-bytes* 1048576)

(define (enable-self-sast!)
  (set-car! *self-sast-enabled* #t))

(define (disable-self-sast!)
  (set-car! *self-sast-enabled* #f))

(define (self-sast-enabled?)
  (car *self-sast-enabled*))

(define (sast-reset-violations!)
  (set-car! *sast-violation-count* 0))

(define (sast-violation-count)
  (car *sast-violation-count*))

(define (%sast-make-span form)
  (let ((sp (ast-source-span form)))
    (cond
      ((source-span? sp) sp)
      ((dual-source-span? sp) (dual-source-span->source-span sp))
      (else
       (make-source-span (car *sast-current-file*) 1 1 1 1 #f 0)))))

(define (sast-report-violation! code level form message help-str)
  (if (or (eq? level 'error) (eq? level 'warning))
      (set-car! *sast-violation-count* (+ (car *sast-violation-count*) 1)))
  (let* ((sp (%sast-make-span form))
         (diag (make-diagnostic level code sp message)))
    (if (not (eq? (car *sast-current-fn*) '%main))
        (diagnostic-add-note! diag
                              (string-append "function: "
                                             (if (symbol? (car *sast-current-fn*))
                                                 (symbol->string (car *sast-current-fn*))
                                                 "?"))))
    (if (and (string? help-str) (> (string-length help-str) 0))
        (diagnostic-add-help! diag help-str))
    (report-diagnostic diag)
    #f))

(define (sast-report-violation-with-patch! code level form message help-str ast-path patch-sexpr)
  (if (or (eq? level 'error) (eq? level 'warning))
      (set-car! *sast-violation-count* (+ (car *sast-violation-count*) 1)))
  (let* ((sp (%sast-make-span form))
         (diag (make-diagnostic level code sp message)))
    (if (not (eq? (car *sast-current-fn*) '%main))
        (diagnostic-add-note! diag
                              (string-append "function: "
                                             (if (symbol? (car *sast-current-fn*))
                                                 (symbol->string (car *sast-current-fn*))
                                                 "?"))))
    (if (and (string? help-str) (> (string-length help-str) 0))
        (diagnostic-add-help! diag help-str))
    (if ast-path
        (diagnostic-set-ast-path! diag ast-path))
    (if patch-sexpr
        (diagnostic-set-fix-hint! diag patch-sexpr))
    (report-diagnostic diag)
    #f))

;;; -----------------------------------------------------------------------
;;; 2. Common IR (L_mir_ssa / L_lir_core) Helper Predicates
;;; -----------------------------------------------------------------------

(define *sast-gpr-syms*
  '(%ret %arg0 %arg1 %arg2 %arg3 %arg4 %arg5
    %tmp0 %tmp1 %tmp2 %tmp3 %hp %hlim %env %fp %sp %ret8
    %rax %rbx %rcx %rdx %rsi %rdi %rbp %rsp
    %r8 %r9 %r10 %r11 %r12 %r13 %r14 %r15 %al))

(define *sast-xmm-syms*
  '(%f0 %f1 %f2 %f3 %f4 %f5 %f6 %f7
    %f8 %f9 %f10 %f11 %f12 %f13 %f14 %f15
    %xmm0 %xmm1 %xmm2 %xmm3 %xmm4 %xmm5 %xmm6 %xmm7
    %xmm8 %xmm9 %xmm10 %xmm11 %xmm12 %xmm13 %xmm14 %xmm15))

(define (%sast-gpr-operand? x)
  (or (memq x *sast-gpr-syms*)
      (and (pair? x) (eq? (car x) '%reg) (pair? (cdr x))
           (not (memq (cadr x) '(f32 f64)))
           (not (memq (cadr x) *sast-xmm-syms*)))))

(define (%sast-xmm-operand? x)
  (or (memq x *sast-xmm-syms*)
      (and (pair? x) (eq? (car x) '%freg))
      (and (pair? x) (eq? (car x) '%reg) (pair? (cdr x))
           (memq (cadr x) '(f32 f64)))))

(define (%sast-check-stack-offset-oob off fsize form)
  (if (and (> fsize 0)
           (integer? off)
           (or (> off 0) (< off (- 0 fsize))))
      (sast-report-violation!
       'SAST-CWE-119 'error form
       (string-append "Static stack offset " (number->string off)
                      " falls outside function frame-size " (number->string fsize))
       "Keep static %rsp/%stack offsets within [-frame-size, 0].")
      #t))

;;; -----------------------------------------------------------------------
;;; 3. Common IR Fused Attopass Rules (CWE-119, CWE-843, CWE-400)
;;; -----------------------------------------------------------------------

(define-attopass atto-sast-cwe119-bounds
  :head-tags (%alloc %alloc-stack %managed-alloc %load %store %load-byte-zx %store-byte %load-typed %store-typed %stack)
  (Expr
    ((%stack ,off)
     (%sast-check-stack-offset-oob off (car *sast-current-frame-size*) ir))
    ((%alloc ,dst ,bytes . ,rest)
     (if (and (integer? bytes) (< bytes 0))
         (sast-report-violation!
          'SAST-CWE-119 'error ir
          "Negative static allocation byte size in %alloc"
          "Pass a non-negative integer allocation size.")
         #t))
    ((%managed-alloc ,dst ,bytes . ,rest)
     (if (and (integer? bytes) (< bytes 0))
         (sast-report-violation!
          'SAST-CWE-119 'error ir
          "Negative static allocation byte size in %managed-alloc"
          "Pass a non-negative integer allocation size.")
         #t))
    ((%alloc-stack ,dst ,off . ,rest)
     (let ((fsize (car *sast-current-frame-size*)))
       (if (and (integer? off) (> fsize 0) (or (> off 0) (< off (- 0 fsize))))
           (sast-report-violation!
            'SAST-CWE-119 'error ir
            "Stack allocation %alloc-stack offset exceeds declared frame-size"
            "Ensure %alloc-stack slot offset lies within [-frame-size, 0].")
           #t)))
    ((%load ,dst ,base ,off)
     (cond
       ((and (integer? base) (= base 0))
        (sast-report-violation!
         'SAST-CWE-119 'error ir
         "Static NULL pointer dereference in %load"
         "Guard pointer before dereferencing address 0."))
       ((or (eq? base '%sp) (eq? base '%rsp))
        (%sast-check-stack-offset-oob off (car *sast-current-frame-size*) ir))
       (else #t)))
    ((%store ,base ,off ,val)
     (cond
       ((and (integer? base) (= base 0))
        (sast-report-violation!
         'SAST-CWE-119 'error ir
         "Static NULL pointer write in %store"
         "Guard pointer before writing to address 0."))
       ((or (eq? base '%sp) (eq? base '%rsp))
        (%sast-check-stack-offset-oob off (car *sast-current-frame-size*) ir))
       (else #t)))
    ((%load-byte-zx ,dst ,base ,off)
     (if (and (integer? base) (= base 0))
         (sast-report-violation!
          'SAST-CWE-119 'error ir
          "Static NULL pointer dereference in %load-byte-zx"
          "Guard pointer before dereferencing address 0.")
         #t))
    ((%store-byte ,base ,off ,val)
     (if (and (integer? base) (= base 0))
         (sast-report-violation!
          'SAST-CWE-119 'error ir
          "Static NULL pointer write in %store-byte"
          "Guard pointer before writing to address 0.")
         #t))
    ((%load-typed ,mty ,dst ,base ,off)
     (cond
       ((and (integer? base) (= base 0))
        (sast-report-violation!
         'SAST-CWE-119 'error ir
         "Static NULL pointer dereference in %load-typed"
         "Guard pointer before dereferencing address 0."))
       ((or (eq? base '%sp) (eq? base '%rsp))
        (%sast-check-stack-offset-oob off (car *sast-current-frame-size*) ir))
       (else #t)))
    ((%store-typed ,mty ,base ,off ,val)
     (cond
       ((and (integer? base) (= base 0))
        (sast-report-violation!
         'SAST-CWE-119 'error ir
         "Static NULL pointer write in %store-typed"
         "Guard pointer before writing to address 0."))
       ((or (eq? base '%sp) (eq? base '%rsp))
        (%sast-check-stack-offset-oob off (car *sast-current-frame-size*) ir))
       (else #t)))))

(define (%sast-check-cwe843-inst ir)
  (let* ((op (car ir))
         (len (length ir)))
    (cond
      ((memq op '(%fadd %fsub %fmul %fdiv %fcmp))
       (let ((o1 (if (>= len 2) (list-ref ir 1) #f))
             (o2 (if (>= len 3) (list-ref ir 2) #f)))
         (if (or (%sast-gpr-operand? o1) (%sast-gpr-operand? o2))
             (sast-report-violation!
              'SAST-CWE-843 'error ir
              (string-append "Floating-point SSE2 instruction " (symbol->string op)
                             " used with GPR integer operand")
              "Use XMM/%freg operands for floating-point instructions.")
             #t)))
      ((memq op '(%box-fixnum %unbox-fixnum %add %raw-add %sub %raw-sub %imul %raw-mul %bit-and %bit-or %bit-xor))
       (let ((o1 (if (>= len 2) (list-ref ir 1) #f))
             (o2 (if (>= len 3) (list-ref ir 2) #f)))
         (if (or (%sast-xmm-operand? o1) (%sast-xmm-operand? o2))
             (sast-report-violation!
              'SAST-CWE-843 'error ir
              (string-append "Integer/Tag ALU instruction " (symbol->string op)
                             " used with XMM floating-point operand")
              "Use %fadd/%fsub/%fmul/%fdiv or %bitcast-f64-to-i64 instead.")
             #t)))
      ((memq op '(%c-call %call-foreign %call-indirect %direct-call))
       (let ((al-val (if (>= len 4) (list-ref ir 3) #f))
             (abi-info (if (>= len 5) (list-ref ir 4) #f)))
         (cond
           ((and (integer? al-val) (or (< al-val 0) (> al-val 8)))
            (sast-report-violation!
             'SAST-CWE-843 'error ir
             "Invalid SysV ABI XMM %al argument count (must be 0..8)"
             "Clamp %al vector register count to [0, 8]."))
           ((and (integer? abi-info) (or (< abi-info 0) (> abi-info 511)))
            (sast-report-violation!
             'SAST-CWE-843 'error ir
             "Corrupted 5th-operand abi_info bitmask on LIR call (#988)"
             "Encode abi_info within [0, 511] (bits 0..5 GPR args, 6..8 meta flags)."))
           (else #t))))
      (else
       (if (and (symbol? op)
                (> (string-length (symbol->string op)) 0)
                (char=? (string-ref (symbol->string op) 0) #\%)
                (not (memq op '(%lir-program %lir-functions %lir-function %lir-main)))
                (lir-op-registered? op)
                (not (lir-op-arity-ok? ir)))
           (sast-report-violation!
            'SAST-CWE-843 'error ir
            (string-append "LIR instruction arity violates define-lir-op SSOT for "
                           (symbol->string op))
            "Fix operand count to match define-lir-op specification.")
           #t)))))

(define-attopass atto-sast-cwe843-type-abi
  :head-tags *
  (Expr
    ((,op . ,args)
     (guard (symbol? op))
     (%sast-check-cwe843-inst ir))))

(define (%sast-body-has-tight-unsafepointed-loop? insts)
  (if (not (car *sast-managed-mode*))
      #f
      (let loop ((xs insts) (labels-seen '()) (has-safepoint? #f))
        (if (null? xs)
            #f
            (let ((inst (car xs)))
              (cond
                ((and (pair? inst) (eq? (car inst) '%label) (pair? (cdr inst)))
                 (loop (cdr xs) (cons (cadr inst) labels-seen) #f))
                ((and (pair? inst)
                      (memq (car inst) '(%safepoint-poll %managed-safepoint-poll %c-call %call-closure %direct-call %call-foreign %alloc %managed-alloc %return %ret)))
                 (loop (cdr xs) labels-seen #t))
                ((and (pair? inst)
                      (memq (car inst) '(%jump %direct-jump))
                      (pair? (cdr inst))
                      (memq (cadr inst) labels-seen)
                      (not has-safepoint?))
                 inst)
                (else
                 (loop (cdr xs) labels-seen has-safepoint?))))))))

(define-attopass atto-sast-cwe400-resource
  :head-tags (frame-size body)
  (Expr
    ((frame-size ,sz)
     (if (and (integer? sz) (or (< sz 0) (> sz *sast-max-frame-bytes*)))
         (sast-report-violation!
          'SAST-CWE-400 'error ir
          (string-append "Excessive or negative stack frame-size: " (number->string sz))
          "Keep stack frame-size within [0, 1048576] bytes.")
         #t))
    ((body . ,insts)
     (let ((bad (%sast-body-has-tight-unsafepointed-loop? insts)))
       (if bad
           (sast-report-violation!
            'SAST-CWE-400 'error bad
            "Tight self-loop without safepoint poll or call in managed LIR (CWE-400)"
            "Insert %safepoint-poll or disable managed GC mode via (!gc none).")
           #t)))))

(define-attopass-suite sast-lir-suite
  (atto-sast-cwe119-bounds atto-sast-cwe843-type-abi atto-sast-cwe400-resource))

(define (%sast-extract-frame-size clause)
  (let ((fs (and (list? clause) (assq 'frame-size clause))))
    (if (and fs (pair? (cdr fs)) (integer? (cadr fs))) (cadr fs) 0)))

(define (%sast-extract-body clause)
  (and (list? clause) (assq 'body clause)))

(define (sast-audit-lir-program lir)
  (if (not (and (pair? lir) (eq? (car lir) '%lir-program)))
      #t
      (let* ((fns-clause (assq '%lir-functions (cdr lir)))
             (main-clause (assq '%lir-main (cdr lir)))
             (prev-fn (car *sast-current-fn*))
             (prev-fs (car *sast-current-frame-size*))
             (ok-box (cons #t '())))
        (if (and fns-clause (pair? (cdr fns-clause)))
            (for-each
             (lambda (fn)
               (if (and (pair? fn) (eq? (car fn) '%lir-function) (pair? (cdr fn)))
                   (let* ((fn-name (cadr fn))
                          (rest (if (pair? (cdddr fn)) (cdddr fn) (cdr fn)))
                          (body-clause (%sast-extract-body rest))
                          (insts (if (and body-clause (pair? (cdr body-clause)))
                                     (cdr body-clause)
                                     '())))
                     (set-car! *sast-current-fn* fn-name)
                     (set-car! *sast-current-frame-size* (%sast-extract-frame-size rest))
                     (if (not (run-fused-attopass-suite sast-lir-suite fn))
                         (set-car! ok-box #f))
                     (let* ((taint-res (sast-analyze-mir-taint insts))
                            (tainted-regs (car taint-res))
                            (taint-sinks (cadr taint-res)))
                       (for-each
                        (lambda (sink)
                          (if (sast-needs-instrumentation? sink fn-name tainted-regs)
                              (begin
                                (set-car! ok-box #f)
                                (sast-report-violation-with-patch!
                                 'SAST-CWE-20 'error sink
                                 "Tainted value reaches memory or C-call sink without proof seal"
                                 "Validate bounds/sanitize FFI input or compile with --emit-hardened-c99."
                                 (list '%lir-function fn-name (car sink))
                                 (list 'patch 'wrap-bounds-check (car sink))))))
                        taint-sinks)))))
             (cdr fns-clause)))
        (if (and main-clause (pair? (cdr main-clause)))
            (begin
              (set-car! *sast-current-fn* '%main)
              (set-car! *sast-current-frame-size* (%sast-extract-frame-size (cdr main-clause)))
              (if (not (run-fused-attopass-suite sast-lir-suite main-clause))
                  (set-car! ok-box #f))
              (let* ((taint-res (sast-analyze-mir-taint (cdr main-clause)))
                     (tainted-regs (car taint-res))
                     (taint-sinks (cadr taint-res)))
                (for-each
                 (lambda (sink)
                   (if (sast-needs-instrumentation? sink '%main tainted-regs)
                       (begin
                         (set-car! ok-box #f)
                         (sast-report-violation-with-patch!
                          'SAST-CWE-20 'error sink
                          "Tainted value reaches memory or C-call sink in main without proof seal"
                          "Validate bounds/sanitize FFI input or compile with --emit-hardened-c99."
                          (list '%lir-main (car sink))
                          (list 'patch 'wrap-bounds-check (car sink))))))
                 taint-sinks))))
        (set-car! *sast-current-fn* prev-fn)
        (set-car! *sast-current-frame-size* prev-fs)
        (car ok-box))))

;;; -----------------------------------------------------------------------
;;; 4. Scheme CST/Source Attopass Rules (Self-Host Subset & Stage-Poly CSP)
;;; -----------------------------------------------------------------------

(define (%sast-dotted-pair? xs)
  (and (pair? xs)
       (let loop ((cur (cdr xs)))
         (cond
           ((null? cur) #f)
           ((pair? cur) (loop (cdr cur)))
           (else #t)))))

(define (%sast-cond-proc-test-var clause)
  (and (pair? clause)
       (pair? (car clause))
       (eq? (caar clause) 'procedure?)
       (pair? (cdar clause))
       (symbol? (cadar clause))
       (null? (cddar clause))
       (cadar clause)))

(define (%sast-clauses-check-pair-for? clauses var)
  (let loop ((cs clauses))
    (if (null? cs)
        #f
        (let ((c (car cs)))
          (if (and (pair? c)
                   (pair? (car c))
                   (memq (caar c) '(pair? list?))
                   (pair? (cdar c))
                   (eq? (cadar c) var))
              #t
              (loop (cdr cs)))))))

(define-attopass atto-selfhost-subset
  :head-tags (define lambda case-lambda + * - make-string set! cond)
  (Expr
    ((define . ,rest)
     (if (and (pair? rest) (%sast-dotted-pair? (car rest)))
         (sast-report-violation!
          'SAST-SELFHOST-001 'error ir
          "Dotted variadic (define (f . args) ...) is unsupported by bin/ulisp-boot ABI"
          "Use fixed-arity helpers or case-lambda (<= 6 fixed params).")
         #t))
    ((lambda . ,rest)
     (if (and (pair? rest) (%sast-dotted-pair? (car rest)))
         (sast-report-violation!
          'SAST-SELFHOST-001 'error ir
          "Dotted variadic (lambda (. args) ...) is unsupported by bin/ulisp-boot ABI"
          "Use fixed-arity parameters or case-lambda (<= 6 params).")
         #t))
    ((case-lambda . ,clauses)
     (let loop ((cs clauses) (ok? #t))
       (if (null? cs)
           ok?
           (let ((c (car cs)))
             (if (and (pair? c) (list? (car c)) (> (length (car c)) 6))
                 (begin
                   (sast-report-violation!
                    'SAST-SELFHOST-002 'error ir
                    "case-lambda clause exceeds 6 fixed parameters in bin/ulisp-boot"
                    "Split helper or pack options in a list.")
                   (loop (cdr cs) #f))
                 (loop (cdr cs) ok?))))))
    ((+ . ,args)
     (if (not (= (length args) 2))
         (sast-report-violation!
          'SAST-SELFHOST-003 'error ir
          "Builtin '+' requires exactly 2 arguments in bin/ulisp-boot"
          "Nest binary (+ a (+ b c)) calls.")
         #t))
    ((* . ,args)
     (if (not (= (length args) 2))
         (sast-report-violation!
          'SAST-SELFHOST-003 'error ir
          "Builtin '*' requires exactly 2 arguments in bin/ulisp-boot"
          "Nest binary (* a (* b c)) calls.")
         #t))
    ((- . ,args)
     (if (or (= (length args) 0) (>= (length args) 3))
         (sast-report-violation!
          'SAST-SELFHOST-003 'error ir
          "Builtin '-' expects 1 or 2 arguments in bin/ulisp-boot"
          "Use (- 0 x) or nested binary (- (- a b) c).")
         #t))
    ((make-string . ,args)
     (if (= (length args) 2)
         (sast-report-violation!
          'SAST-SELFHOST-003 'error ir
          "2-argument (make-string k ch) is unsupported in bin/ulisp-boot"
          "Use 1-arg (make-string k) with explicit fill loop.")
         #t))
    ((set! . ,rest)
     (sast-report-violation!
      'SAST-SELFHOST-005 'error ir
      "Mutable local/top-level set! is disallowed in self-hosting compiler subset"
      "Use boxed state (cons init '()) and set-car!.")
     #f)
    ((cond . ,clauses)
     (let loop ((cs clauses) (ok? #t))
       (if (null? cs)
           ok?
           (let ((pvar (%sast-cond-proc-test-var (car cs))))
             (if (and pvar (%sast-clauses-check-pair-for? (cdr cs) pvar))
                 (begin
                   (sast-report-violation!
                    'SAST-SELFHOST-006 'error ir
                    (string-append "procedure? tested before pair?/list? on variable "
                                   (symbol->string pvar)
                                   " (native ULisp closures and pairs share tag 0x1)")
                    "Test pair?/list? before procedure? on polymorphic datums.")
                   (loop (cdr cs) #f))
                 (loop (cdr cs) ok?))))))))

(define-attopass atto-stage-poly-csp
  :head-tags (stage-lift)
  (Expr
    ((stage-lift ,e)
     (if (and (pair? e)
              (or (eq? (car e) 'lambda)
                  (and (eq? (car e) 'cons)
                       (pair? (cdr e))
                       (pair? (cadr e))
                       (eq? (caadr e) 'quote)
                       (memq (cadadr e) '(%box %continuation)))))
         (sast-report-violation!
          'SAST-CSP-001 'error ir
          "Static cross-stage lift of closure, mutable box, or continuation violates CSP boundary"
          "Lift pure values/symbols or define residual lambda expressions cleanly.")
         #t))))

(define-attopass-suite sast-scheme-suite
  (atto-selfhost-subset atto-stage-poly-csp))

;;; -----------------------------------------------------------------------
;;; 5. Scope-Aware Scheme Fused Walker (Matches Compiler Self-Host Semantics)
;;; -----------------------------------------------------------------------

(define *sast-skip-forms*
  '(quote define-syntax syntax-rules define-language define-value-repr
    define-mem-check define-record-type define-attopass-suite define-macro
    define-lir-op define-peg define-c99-grammar
    %declare-extern-identifiers declare import export))

(define (%sast-check-first-class-prims args full-form)
  (let loop ((as args) (ok? #t))
    (if (null? as)
        ok?
        (if (memq (car as) '(car cdr))
            (begin
              (sast-report-violation!
               'SAST-SELFHOST-004 'error full-form
               (string-append "First-class primitive '" (symbol->string (car as))
                              "' cannot be passed as a value in bin/ulisp-boot")
               "Wrap with explicit (lambda (x) (car x)) / (lambda (x) (cdr x)).")
              (loop (cdr as) #f))
            (loop (cdr as) ok?)))))

(define (sast-audit-scheme-expr expr)
  (let walk ((e expr) (qq-depth 0) (ok? #t))
    (cond
      ((not (pair? e)) ok?)
      ((ast-has-span? e)
       (walk (ast-strip-span e) qq-depth ok?))
      ((eq? (car e) '%source-loc)
       (if (and (pair? (cdr e)) (pair? (cdddr e)) (pair? (cddddr e)))
           (walk (car (cddddr e)) qq-depth ok?)
           ok?))
      ((> qq-depth 0)
       (cond
         ((eq? (car e) 'quasiquote)
          (if (pair? (cdr e)) (walk (cadr e) (+ qq-depth 1) ok?) ok?))
         ((memq (car e) '(unquote unquote-splicing))
          (if (pair? (cdr e)) (walk (cadr e) (- qq-depth 1) ok?) ok?))
         (else
          (let qloop ((xs e) (acc ok?))
            (if (null? xs)
                acc
                (if (pair? xs)
                    (qloop (cdr xs) (walk (car xs) qq-depth acc))
                    acc))))))
      (else
       (let ((head (car e))
             (args (cdr e)))
         (cond
           ((memq head *sast-skip-forms*) ok?)
           ((eq? head '%proof-seal)
            (if (proof-valid-seal? e)
                (walk (proof-seal-inner e) 0 ok?)
                (begin
                  (sast-report-violation!
                   'PROOF-CWE-807 'error e
                   "Untrusted or forged %proof-seal attribute detected by Self-SAST (CWE-807)."
                   "Remove manual %proof-seal forms and use define/total or define-theorem.")
                  #f)))
           ((eq? head 'quasiquote)
            (if (pair? args) (walk (car args) (+ qq-depth 1) ok?) ok?))
           ((eq? head 'cond-expand)
            (let ((ulisp-br (let find-u ((bs args))
                              (cond
                                ((null? bs) #f)
                                ((and (pair? (car bs)) (eq? (caar bs) 'ulisp)) (cdar bs))
                                (else (find-u (cdr bs)))))))
              (if ulisp-br
                  (let bloop ((fs ulisp-br) (acc ok?))
                    (if (null? fs) acc (bloop (cdr fs) (walk (car fs) 0 acc))))
                  (let ((else-br (let find-e ((bs args))
                                   (cond
                                     ((null? bs) #f)
                                     ((and (pair? (car bs)) (eq? (caar bs) 'else)) (cdar bs))
                                     (else (find-e (cdr bs)))))))
                    (if else-br
                        (let eloop ((fs else-br) (acc ok?))
                          (if (null? fs) acc (eloop (cdr fs) (walk (car fs) 0 acc))))
                        ok?)))))
           ((eq? head 'define)
            (let* ((node-ok? (fused-attopass-suite-check-node sast-scheme-suite e))
                   (body-ok? (if (pair? args)
                                 (let dloop ((bs (cdr args)) (acc (and ok? node-ok?)))
                                   (if (null? bs)
                                       acc
                                       (if (and (pair? (car bs)) (eq? (caar bs) 'declare))
                                           (dloop (cdr bs) acc)
                                           (dloop (cdr bs) (walk (car bs) 0 acc)))))
                                 (and ok? node-ok?))))
              body-ok?))
           ((eq? head 'lambda)
            (let ((node-ok? (fused-attopass-suite-check-node sast-scheme-suite e)))
              (if (and (pair? args) (pair? (cdr args)))
                  (let lloop ((bs (cdr args)) (acc (and ok? node-ok?)))
                    (if (null? bs) acc (lloop (cdr bs) (walk (car bs) 0 acc))))
                  (and ok? node-ok?))))
           ((eq? head 'case-lambda)
            (let ((node-ok? (fused-attopass-suite-check-node sast-scheme-suite e)))
              (let cloop ((cs args) (acc (and ok? node-ok?)))
                (if (null? cs)
                    acc
                    (if (and (pair? (car cs)) (pair? (cdar cs)))
                        (let bloop ((bs (cdar cs)) (bacc acc))
                          (if (null? bs) (cloop (cdr cs) bacc) (bloop (cdr bs) (walk (car bs) 0 bacc))))
                        (cloop (cdr cs) acc))))))
           ((memq head '(let let* letrec letrec*))
            (if (null? args)
                ok?
                (let* ((b-idx (if (symbol? (car args)) 1 0))
                       (tail (if (= b-idx 1) (cdr args) args)))
                  (if (null? tail)
                      ok?
                      (let* ((bindings (car tail))
                             (body (cdr tail))
                             (b-ok? (if (list? bindings)
                                        (let bloop ((bs bindings) (acc ok?))
                                          (if (null? bs)
                                              acc
                                              (if (pair? (car bs))
                                                  (let iloop ((es (cdar bs)) (iacc acc))
                                                    (if (null? es)
                                                        (bloop (cdr bs) iacc)
                                                        (iloop (cdr es) (walk (car es) 0 iacc))))
                                                  (bloop (cdr bs) acc))))
                                        ok?)))
                        (let body-loop ((fs body) (acc b-ok?))
                          (if (null? fs) acc (body-loop (cdr fs) (walk (car fs) 0 acc)))))))))
           ((eq? head 'do)
            (if (or (null? args) (null? (cdr args)))
                ok?
                (let* ((inits (car args))
                       (term (cadr args))
                       (cmds (cddr args))
                       (i-ok? (if (list? inits)
                                  (let iloop ((bs inits) (acc ok?))
                                    (if (null? bs)
                                        acc
                                        (if (pair? (car bs))
                                            (let sloop ((es (cdar bs)) (sacc acc))
                                              (if (null? es)
                                                  (iloop (cdr bs) sacc)
                                                  (sloop (cdr es) (walk (car es) 0 sacc))))
                                            (iloop (cdr bs) acc))))
                                  ok?))
                       (t-ok? (if (list? term)
                                  (let tloop ((es term) (acc i-ok?))
                                    (if (null? es) acc (tloop (cdr es) (walk (car es) 0 acc))))
                                  i-ok?)))
                  (let cloop ((cs cmds) (acc t-ok?))
                    (if (null? cs) acc (cloop (cdr cs) (walk (car cs) 0 acc)))))))
           ((eq? head 'define-pass)
            (let ploop ((items args) (acc ok?))
              (if (null? items)
                  acc
                  (let ((it (car items)))
                    (cond
                      ((and (pair? it) (memq (car it) '(fuse-rules begin)))
                       (ploop (cdr items) (walk it 0 acc)))
                      ((and (pair? it) (pair? (cdr it)) (eq? (cadr it) ':))
                       (let ((saw-arrow-box (cons #f '())))
                         (let sloop ((subs (cdr it)) (sacc acc))
                           (if (null? subs)
                               (ploop (cdr items) sacc)
                               (let ((sub (car subs)))
                                 (cond
                                   ((eq? sub '->)
                                    (set-car! saw-arrow-box #t)
                                    (sloop (cdr subs) sacc))
                                   ((and (car saw-arrow-box) (pair? sub) (pair? (cdr sub)))
                                    (let aloop ((acts (cdr sub)) (aacc sacc))
                                      (if (null? acts)
                                          (sloop (cdr subs) aacc)
                                          (let ((act (car acts)))
                                            (if (and (pair? act) (eq? (car act) 'guard))
                                                (let gloop ((gs (cdr act)) (gacc aacc))
                                                  (if (null? gs)
                                                      (aloop (cdr acts) gacc)
                                                      (gloop (cdr gs) (walk (car gs) 0 gacc))))
                                                (aloop (cdr acts) (walk act 0 aacc)))))))
                                   (else
                                    (sloop (cdr subs) sacc))))))))
                      (else
                       (ploop (cdr items) acc)))))))
           ((eq? head 'define-attopass)
            (let ploop ((items (if (pair? args) (cdr args) '())) (acc ok?))
              (if (null? items)
                  acc
                  (let ((it (car items)))
                    (cond
                      ((eq? it ':head-tags)
                       (if (pair? (cdr items))
                           (ploop (cddr items) acc)
                           acc))
                      ((and (pair? it) (pair? (cdr it)))
                       (let rloop ((rs (cdr it)) (racc acc))
                         (if (null? rs)
                             (ploop (cdr items) racc)
                             (let ((r (car rs)))
                               (if (and (pair? r) (pair? (cdr r)))
                                   (let sloop ((subs (cdr r)) (sacc racc))
                                     (if (null? subs)
                                         (rloop (cdr rs) sacc)
                                         (let ((sub (car subs)))
                                           (if (and (pair? sub) (eq? (car sub) 'guard))
                                               (let gloop ((gs (cdr sub)) (gacc sacc))
                                                 (if (null? gs)
                                                     (sloop (cdr subs) gacc)
                                                     (gloop (cdr gs) (walk (car gs) 0 gacc))))
                                               (sloop (cdr subs) (walk sub 0 sacc))))))
                                   (rloop (cdr rs) racc))))))
                      (else
                       (ploop (cdr items) acc)))))))
           ((eq? head 'define-picopass)
            (let ploop ((nts (if (pair? args) (cdr args) '())) (acc ok?))
              (if (null? nts)
                  acc
                  (let ((nt (car nts)))
                    (if (and (pair? nt) (pair? (cdr nt)))
                        (let rloop ((rs (cdr nt)) (racc acc))
                          (if (null? rs)
                              (ploop (cdr nts) racc)
                              (let ((r (car rs)))
                                (if (and (pair? r) (pair? (cdr r)))
                                    (let sloop ((subs (cdr r)) (sacc racc))
                                      (if (null? subs)
                                          (rloop (cdr rs) sacc)
                                          (let ((sub (car subs)))
                                            (if (and (pair? sub) (eq? (car sub) 'guard))
                                                (let gloop ((gs (cdr sub)) (gacc sacc))
                                                  (if (null? gs)
                                                      (sloop (cdr subs) gacc)
                                                      (gloop (cdr gs) (walk (car gs) 0 gacc))))
                                                (sloop (cdr subs) (walk sub 0 sacc))))))
                                    (rloop (cdr rs) racc)))))
                        (ploop (cdr nts) acc))))))
           ((eq? head 'case)
            (if (null? args)
                ok?
                (let ((key-ok? (walk (car args) 0 ok?)))
                  (let cloop ((cs (cdr args)) (acc key-ok?))
                    (if (null? cs)
                        acc
                        (let ((c (car cs)))
                          (if (and (pair? c) (pair? (cdr c)))
                              (let* ((raw-body (cdr c))
                                     (body (if (and (eq? (car raw-body) '=>) (pair? (cdr raw-body)))
                                               (cdr raw-body)
                                               raw-body)))
                                (let bloop ((bs body) (bacc acc))
                                  (if (null? bs)
                                      (cloop (cdr cs) bacc)
                                      (bloop (cdr bs) (walk (car bs) 0 bacc)))))
                              (cloop (cdr cs) acc))))))))
           (else
            (let* ((node-ok? (fused-attopass-suite-check-node sast-scheme-suite e))
                   (prim-ok? (%sast-check-first-class-prims args e))
                   (head-ok? (if (symbol? head)
                                 (and ok? node-ok? prim-ok?)
                                 (walk head 0 (and ok? node-ok? prim-ok?)))))
              (let aloop ((as args) (acc head-ok?))
                (if (null? as)
                    acc
                    (if (pair? as)
                        (aloop (cdr as) (walk (car as) 0 acc))
                        acc)))))))))))

(define (sast-audit-scheme-forms forms filename)
  (let ((prev-file (car *sast-current-file*))
        (ok-box (cons #t '())))
    (if (string? filename)
        (set-car! *sast-current-file* filename))
    (for-each
     (lambda (f)
       (if (not (sast-audit-scheme-expr f))
           (set-car! ok-box #f)))
     forms)
    (set-car! *sast-current-file* prev-file)
    (car ok-box)))

(define (sast-audit-scheme-file path)
  (let* ((p (open-input-file path))
         (forms (let loop ((acc '()))
                  (let ((x (read p)))
                    (if (eof-object? x)
                        (reverse acc)
                        (loop (cons x acc)))))))
    (close-input-port p)
    (sast-audit-scheme-forms forms path)))

;;; =======================================================================
;;; 5. Proof-Guided Selective Instrumentation & C99 Surface CST Attopass
;;;    Conforms to DSN-33-45 §2.2/§2.3 & Issue #1015
;;; =======================================================================

(define (%sast-form-uses-tainted? form tainted-regs)
  (if (null? tainted-regs)
      #f
      (let walk ((node form))
        (cond
          ((%taint-opnd-tainted? node tainted-regs) #t)
          ((pair? node) (or (walk (car node)) (walk (cdr node))))
          (else #f)))))

(define (sast-needs-instrumentation? form fn-name tainted-regs)
  ;; Check forged capability seal unconditionally (CWE-345 / CWE-807 defense, fail-closed)
  (if (not (proof-scan-for-forged-seal! (list form)))
      #t
      (let ((tainted-hit? (%sast-form-uses-tainted? form tainted-regs)))
        (if tainted-hit?
            #t
            (let ((sealed? (or (proof-valid-seal? form)
                               (and (symbol? fn-name) (proof-fn-terminating-sealed? fn-name)))))
              (not sealed?))))))

(define (%sast-c99-var-name node)
  (cond
    ((not (pair? node)) #f)
    ((and (eq? (car node) 'c-var-ref) (pair? (cdr node)) (symbol? (cadr node)))
     (cadr node))
    ((and (eq? (car node) 'c-typed) (pair? (cdr node)) (pair? (cddr node)))
     (%sast-c99-var-name (caddr node)))
    (else #f)))

(define (%sast-c99-str-literal? node)
  (and (pair? node)
       (or (eq? (car node) 'c-str)
           (and (eq? (car node) 'c-typed)
                (pair? (cddr node))
                (%sast-c99-str-literal? (caddr node))))))

(define (%sast-c99-negative-expr? node)
  (and (pair? node)
       (or (and (eq? (car node) 'c-unop)
                (pair? (cdr node))
                (eq? (cadr node) '-))
           (and (eq? (car node) 'c-typed)
                (pair? (cddr node))
                (%sast-c99-negative-expr? (caddr node))))))

(define (%sast-c99-unsigned-type? ty)
  (or (memq ty '(u8 u16 u32 u64 bool))
      (and (pair? ty)
           (or (memq 'unsigned ty)
               (memq 'size_t ty)
               (memq 'uint8_t ty)
               (memq 'uint16_t ty)
               (memq 'uint32_t ty)
               (memq 'uint64_t ty)))))

(define (%sast-c99-fmt-arg-index sym)
  (cond
    ((memq sym '(printf)) 0)
    ((memq sym '(fprintf sprintf syslog)) 1)
    ((memq sym '(snprintf)) 2)
    (else #f)))

(define (sast-audit-c99-ast ast filename)
  (let ((prev-file (car *sast-current-file*))
        (ok-box (cons #t '())))
    (if (string? filename)
        (set-car! *sast-current-file* filename))
    (let walk ((node ast) (path '(tu)))
      (if (pair? node)
          (let ((head (car node)))
            (cond
              ((eq? head 'c-fn-def)
               (let ((fname (if (pair? (cdr node)) (cadr node) 'fn))
                     (sub (cddr node)))
                 (walk sub (append path (list (list 'c-fn-def fname))))))
              ((eq? head 'c-call)
               (let* ((fn-expr (if (pair? (cdr node)) (cadr node) #f))
                      (args (if (pair? (cddr node)) (cddr node) '()))
                      (callee (%sast-c99-var-name fn-expr))
                      (fmt-idx (and callee (%sast-c99-fmt-arg-index callee))))
                 ;; Rule 1: CWE-134 Non-literal format string
                 (if (and fmt-idx (< fmt-idx (length args)))
                     (let ((fmt-arg (list-ref args fmt-idx)))
                       (if (not (%sast-c99-str-literal? fmt-arg))
                           (begin
                             (set-car! ok-box #f)
                             (sast-report-violation-with-patch!
                              'SAST-CWE-134 'error node
                              (string-append "Non-literal format string passed to " (symbol->string callee))
                              "Pass a constant string literal format such as \"%s\"."
                              (append path (list (list 'c-call callee 'format-arg)))
                              (list 'patch 'replace (list 'c-call callee fmt-arg)
                                    (list 'c-call callee '(c-str "%s") fmt-arg)))))))
                 ;; Rule 2: CWE-676 Dangerous unsafe C library calls
                 (if (memq callee '(gets strcpy strcat sprintf))
                     (begin
                       (set-car! ok-box #f)
                       (sast-report-violation-with-patch!
                        'SAST-MACRO-001 'error node
                        (string-append "Dangerous unsafe C function call: " (symbol->string callee))
                        "Replace gets/strcpy/strcat/sprintf with bounds-checked fgets/snprintf."
                        (append path (list (list 'c-call callee)))
                        (list 'patch 'replace callee 'snprintf))))
                 (let loop ((xs args) (idx 0))
                   (if (pair? xs)
                       (begin
                         (walk (car xs) (append path (list (list 'arg idx))))
                         (loop (cdr xs) (+ idx 1)))))))
              ((or (eq? head 'c-cast) (eq? head 'c-implicit-cast))
               (let* ((ty (if (pair? (cdr node)) (cadr node) #f))
                      (inner (if (pair? (cddr node)) (caddr node) #f)))
                 (if (and (%sast-c99-unsigned-type? ty)
                          (%sast-c99-negative-expr? inner))
                     (begin
                       (set-car! ok-box #f)
                       (sast-report-violation-with-patch!
                        'SAST-CWE-195 'error node
                        "Signed negative expression converted implicitly or explicitly to unsigned type"
                        "Check signed value >= 0 before casting to unsigned/size_t."
                        (append path (list head))
                        (list 'patch 'guard-nonneg inner ty))))
                 (if (and (memq ty '(i8 u8 i16 u16 i32 u32))
                          (pair? inner)
                          (eq? (car inner) 'c-binop)
                          (pair? (cdr inner))
                          (memq (cadr inner) '(* + <<)))
                     (begin
                       (set-car! ok-box #f)
                       (sast-report-violation-with-patch!
                        'SAST-CWE-190 'warning node
                        "Potential integer overflow or narrowing cast on arithmetic expression"
                        "Use checked arithmetic (__builtin_add_overflow / --emit-hardened-c99)."
                        (append path (list head 'c-binop))
                        (list 'patch 'wrap-checked-arith inner ty))))
                 (walk inner (append path (list head)))))
              (else
               (let loop ((xs node) (idx 0))
                 (if (pair? xs)
                     (begin
                       (walk (car xs) (if (= idx 0) path path))
                       (loop (cdr xs) (+ idx 1))))))))))
    (set-car! *sast-current-file* prev-file)
    (car ok-box)))
