;;; =======================================================================
;;; MLisp Standalone Native JIT Binary Driver: ulisp-jit (ulisp_jit.scm)
;;; Conforms to DSN-34 & Issue #511
;;;
;;; 100% Pure Scheme Standalone JIT-Embedded Scheme VM:
;;; - ULisp S-expression Reader (standard input reader)
;;; - MLisp Auto-Instrumentation (zero-invasive loop detection & jit-merge-point injection)
;;; - Endogenous Meta-Tracing JIT (tracer, PE optimizer, LIR bridge, JIT buffer)
;;; - Complete Scheme Evaluator supporting named let, recursive define, environments, and primitives
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 1. Standard Pure Scheme Helpers
;;; -----------------------------------------------------------------------

(define *unified-no-print-result* (cons #f '()))

(define (%unified-stderr-line msg)
  (let ((ep (current-error-port)))
    (display msg ep)
    (newline ep)
    (flush-output-port ep)))

(define (display-string s) (display s))
;; NOTE: Standard equal?, list?, list-ref, cddddr, caadr, cdadr are provided by lib/*.scm.
(define (equal? a b) (%eval-equal? a b))

;;; -----------------------------------------------------------------------
;;; 2. MLisp Meta-Tracer (Boxed Mutable Cells for AOT)
;;; -----------------------------------------------------------------------
;;; Tracer states: 0 = IDLE, 1 = RECORDING, 2 = COMPILED

(define *tracer-hot-threshold* (cons 3 '()))
(define *tracer-state* (cons 0 '()))
(define *loop-counters* (cons '() '()))
(define *current-recording-pc* (cons #f '()))
(define *current-trace-buffer* (cons '() '()))
(define *compiled-traces* (cons '() '()))

(define (tracer-reset!)
  (set-car! *tracer-state* 0)
  (set-car! *loop-counters* '())
  (set-car! *current-recording-pc* #f)
  (set-car! *current-trace-buffer* '())
  (set-car! *compiled-traces* '()))

(define (set-hot-threshold! n)
  (set-car! *tracer-hot-threshold* n))

(define (get-loop-count pc)
  (let ((entry (assq pc (car *loop-counters*))))
    (if entry (cdr entry) 0)))

(define (inc-loop-count! pc)
  (let ((entry (assq pc (car *loop-counters*))))
    (if entry
        (begin
          (set-cdr! entry (+ (cdr entry) 1))
          (cdr entry))
        (begin
          (set-car! *loop-counters* (cons (cons pc 1) (car *loop-counters*)))
          1))))

(define *jit-max-trace-length* 1000)
(define *jit-max-guard-count* 256)

(define (trace-record! op dst a1 a2)
  (if (= (car *tracer-state*) 1)
      (if (>= (length (car *current-trace-buffer*)) *jit-max-trace-length*)
          (begin
            (tracer-reset!)
            #f)
          (let ((inst (if (null? a2)
                          (if (null? a1)
                              (list op dst)
                              (list op dst a1))
                          (list op dst a1 a2))))
            (set-car! *current-trace-buffer* (cons inst (car *current-trace-buffer*)))))))

(define (trace-guard! cond-type var expected fail-k)
  (if (= (car *tracer-state*) 1)
      (let ((guard-count
             (let loop ((buf (car *current-trace-buffer*)) (c 0))
               (cond
                 ((null? buf) c)
                 ((and (pair? (car buf)) (eq? (caar buf) '%guard))
                  (loop (cdr buf) (+ c 1)))
                 (else (loop (cdr buf) c))))))
        (if (>= guard-count *jit-max-guard-count*)
            (begin
              (tracer-reset!)
              #f)
            (let ((inst (list '%guard cond-type var expected fail-k)))
              (set-car! *current-trace-buffer* (cons inst (car *current-trace-buffer*))))))))

(define (start-recording! pc)
  (set-car! *tracer-state* 1)
  (set-car! *current-recording-pc* pc)
  (set-car! *current-trace-buffer* (list (list '%trace-loop-entry pc))))

(define (finish-recording! pc)
  (let* ((insts (reverse (cons (list '%trace-loop-jump pc) (car *current-trace-buffer*))))
         (trace (list '%trace-loop
                      (list '%pc pc)
                      (list '%body insts))))
    (set-car! *compiled-traces* (cons (cons pc trace) (car *compiled-traces*)))
    (set-car! *tracer-state* 2)
    (set-car! *current-recording-pc* #f)
    (set-car! *current-trace-buffer* '())
    trace))

(define (lookup-compiled-trace pc)
  (let ((entry (assq pc (car *compiled-traces*))))
    (if entry (cdr entry) #f)))

;;; -----------------------------------------------------------------------
;;; 3. MLisp Pure Scheme Trace Optimizations (PE + Virtuals)
;;; -----------------------------------------------------------------------

(define (constant? x)
  (or (number? x) (boolean? x) (string? x)))

(define (pe-eval-op op v1 v2)
  (case op
    ((%add) (if (and (number? v1) (number? v2)) (+ v1 v2) #f))
    ((%sub) (if (and (number? v1) (number? v2)) (- v1 v2) #f))
    ((%mul) (if (and (number? v1) (number? v2)) (* v1 v2) #f))
    (else #f)))

(define (pe-find-known var env)
  (let ((entry (assq var env)))
    (if entry (cdr entry) #f)))

(define (pe-find-type var tenv)
  (cond
    ((number? var) 'fixnum)
    ((symbol? var)
     (let ((entry (assq var tenv)))
       (if entry (cdr entry) #f)))
    (else #f)))

(define (optimize-pe-pure trace)
  (let* ((body (cadr (caddr trace)))
         (opt-body
          (let loop ((insts body) (known '()) (tenv '()) (acc '()))
            (if (null? insts)
                (reverse acc)
                (let* ((inst (car insts))
                       (op (car inst)))
                   (case op
                    ((%mov)
                     (let* ((dst (cadr inst))
                            (src (caddr inst))
                            (k-src (if (constant? src) src (pe-find-known src known)))
                            (t-src (if k-src (pe-find-type k-src tenv) (pe-find-type src tenv)))
                            (new-tenv (if t-src
                                          (cons (cons dst t-src) (filter (lambda (e) (not (eq? (car e) dst))) tenv))
                                          (filter (lambda (e) (not (eq? (car e) dst))) tenv))))
                       (if k-src
                           (loop (cdr insts)
                                 (cons (cons dst k-src) (filter (lambda (e) (not (eq? (car e) dst))) known))
                                 new-tenv
                                 (cons (list '%mov dst k-src) acc))
                           (loop (cdr insts)
                                 (filter (lambda (e) (not (eq? (car e) dst))) known)
                                 new-tenv
                                 (cons inst acc)))))

                    ((%add %sub %mul)
                     (let* ((dst (cadr inst))
                            (a1 (caddr inst))
                            (a2 (cadddr inst))
                            (v1 (if (constant? a1) a1 (pe-find-known a1 known)))
                            (v2 (if (constant? a2) a2 (pe-find-known a2 known)))
                            (t1 (or (if v1 (pe-find-type v1 tenv) #f) (pe-find-type a1 tenv)))
                            (t2 (or (if v2 (pe-find-type v2 tenv) #f) (pe-find-type a2 tenv)))
                            (res (if (and v1 v2) (pe-eval-op op v1 v2) #f))
                            (is-fixnum (or (number? res)
                                           (and (or (number? a1) (eq? t1 'fixnum))
                                                (or (number? a2) (eq? t2 'fixnum)))))
                            (new-tenv (if is-fixnum
                                          (cons (cons dst 'fixnum) (filter (lambda (e) (not (eq? (car e) dst))) tenv))
                                          (filter (lambda (e) (not (eq? (car e) dst))) tenv))))
                       (if res
                           (loop (cdr insts)
                                 (cons (cons dst res) (filter (lambda (e) (not (eq? (car e) dst))) known))
                                 new-tenv
                                 (cons (list '%mov dst res) acc))
                           (loop (cdr insts)
                                 (filter (lambda (e) (not (eq? (car e) dst))) known)
                                 new-tenv
                                 (cons inst acc)))))

                    ((%guard)
                     (let* ((cond-type (cadr inst))
                            (arg1 (caddr inst))
                            (v1 (if (symbol? arg1) (pe-find-known arg1 known) arg1))
                            (t1 (pe-find-type (if v1 v1 arg1) tenv)))
                       (cond
                         ;; Type guard elimination (Issue #520)
                         ((memq cond-type '(type-fixnum fixnum-check))
                          (if (or (number? arg1) (number? v1) (eq? t1 'fixnum))
                              ;; Statically guaranteed to be fixnum -> ELIMINATE guard!
                              (loop (cdr insts) known (if (symbol? arg1) (cons (cons arg1 'fixnum) tenv) tenv) acc)
                              ;; First-time guard: keep guard, bind type for future instructions
                              (loop (cdr insts) known (if (symbol? arg1) (cons (cons arg1 'fixnum) tenv) tenv) (cons inst acc))))
                         (else
                          (loop (cdr insts) known tenv (cons inst acc))))))

                    (else
                     (loop (cdr insts) known tenv (cons inst acc)))))))))
    (list '%trace-loop (cadr trace) (list '%body opt-body))))

(define (optimize-virtuals-pure trace)
  (let* ((body (cadr (caddr trace)))
         (writes
          (let loop ((insts body) (acc '()))
            (if (null? insts)
                acc
                (let ((op (caar insts)))
                  (if (or (eq? op '%mov) (eq? op '%add) (eq? op '%sub) (eq? op '%mul))
                      (loop (cdr insts) (cons (cadar insts) acc))
                      (loop (cdr insts) acc))))))
         (reads
          (let loop ((insts body) (acc '()))
            (if (null? insts)
                acc
                (let* ((inst (car insts))
                       (op (car inst)))
                  (case op
                    ((%mov)
                     (let ((src (caddr inst)))
                       (loop (cdr insts) (if (symbol? src) (cons src acc) acc))))
                    ((%add %sub %mul)
                     (let ((a1 (caddr inst)) (a2 (cadddr inst)))
                       (loop (cdr insts)
                             (let ((ac1 (if (symbol? a1) (cons a1 acc) acc)))
                               (if (symbol? a2) (cons a2 ac1) ac1)))))
                    ((%guard)
                     (let ((v (caddr inst)))
                       (loop (cdr insts) (if (symbol? v) (cons v acc) acc))))
                    (else (loop (cdr insts) acc)))))))
         (dead-writes
          (filter (lambda (w) (not (memq w reads))) writes))
         (opt-body
          (filter (lambda (inst)
                    (let ((op (car inst)))
                      (if (or (eq? op '%mov) (eq? op '%add) (eq? op '%sub) (eq? op '%mul))
                          (not (memq (cadr inst) dead-writes))
                          #t)))
                  body)))
    (list '%trace-loop (cadr trace) (list '%body opt-body))))

(define (optimize-trace-full trace)
  (let* ((t1 (optimize-pe-pure trace))
         (t2 (optimize-virtuals-pure t1)))
    t2))

;;; -----------------------------------------------------------------------
;;; 4. MLisp Pure Scheme Bridge: Trace to ULisp Canonical Pass 6 LIR
;;; -----------------------------------------------------------------------

(define (trace-inst->lir inst)
  (let ((op (car inst)))
    (case op
      ((%trace-loop-entry)
       (list (list 'label (string-append "trace_loop_" (if (symbol? (cadr inst)) (symbol->string (cadr inst)) (number->string (cadr inst)))))))

      ((%trace-loop-jump)
       (list (list 'jmp (string-append "trace_loop_" (if (symbol? (cadr inst)) (symbol->string (cadr inst)) (number->string (cadr inst)))))))

      ((%mov)
       (let ((dst (cadr inst)) (src (caddr inst)))
         (list (list 'mov (list 'reg dst) (if (number? src) (list 'imm src) (list 'reg src))))))

      ((%add)
       (let ((dst (cadr inst)) (a1 (caddr inst)) (a2 (cadddr inst)))
         (list (list 'mov (list 'reg dst) (if (number? a1) (list 'imm a1) (list 'reg a1)))
               (list 'add (list 'reg dst) (if (number? a2) (list 'imm a2) (list 'reg a2))))))

      ((%sub)
       (let ((dst (cadr inst)) (a1 (caddr inst)) (a2 (cadddr inst)))
         (list (list 'mov (list 'reg dst) (if (number? a1) (list 'imm a1) (list 'reg a1)))
               (list 'sub (list 'reg dst) (if (number? a2) (list 'imm a2) (list 'reg a2))))))

      ((%guard)
       (let ((cond-type (cadr inst)) (var (caddr inst)) (fail-k (list-ref inst 4)))
         (list (list 'cmp (list 'reg var) (list 'imm 0))
               (list 'jne (string-append "bailout_" (if (symbol? fail-k) (symbol->string fail-k) (number->string fail-k)))))))

      (else '()))))

(define (trace->lir-program trace)
  (let* ((pc (cadr (cadr trace)))
         (body (cadr (caddr trace)))
         (lir-insts
          (let loop ((insts body) (acc '()))
            (if (null? insts)
                (reverse acc)
                (let ((lowered (trace-inst->lir (car insts))))
                  (loop (cdr insts) (append (reverse lowered) acc)))))))
    (list 'lir-module
          (list 'entry (string-append "jit_loop_" (if (symbol? pc) (symbol->string pc) (number->string pc))))
          (list 'instructions lir-insts))))

;;; -----------------------------------------------------------------------
;;; 5. MLisp JIT Execution Buffer & Dispatch
;;; -----------------------------------------------------------------------

(define *jit-buffer-table* (cons '() '()))
(define *jit-stats-executed* (cons 0 '()))
(define *jit-stats-bailouts* (cons 0 '()))

(define (jit-runtime-reset!)
  (set-car! *jit-buffer-table* '())
  (set-car! *jit-stats-executed* 0)
  (set-car! *jit-stats-bailouts* 0))

(define (make-jit-buffer pc lir-prog)
  (let ((pc-str (if (symbol? pc) (symbol->string pc) (number->string pc))))
    (list 'jit-buffer
          (cons 'pc pc)
          (cons 'status 'WRITABLE)
          (cons 'lir-prog lir-prog)
          (cons 'entry-point (string-append "jit_entry_" pc-str)))))

(define (jit-buffer-make-executable! buf)
  (let ((status-entry (assq 'status (cdr buf))))
    (if status-entry
        (set-cdr! status-entry 'EXECUTABLE))))

(define (install-jit-code! pc lir-prog)
  (let ((buf (make-jit-buffer pc lir-prog)))
    (jit-buffer-make-executable! buf)
    (set-car! *jit-buffer-table* (cons (cons pc buf) (car *jit-buffer-table*)))
    buf))

(define (lookup-jit-buffer pc)
  (let ((entry (assq pc (car *jit-buffer-table*))))
    (if entry (cdr entry) #f)))

(define (dispatch-jit-loop pc initial-state)
  (let ((buf (lookup-jit-buffer pc)))
    (if (not buf)
        #f
        (begin
          (set-car! *jit-stats-executed* (+ (car *jit-stats-executed*) 1))
          (list 'jit-executed pc initial-state)))))

;;; -----------------------------------------------------------------------
;;; 6. MLisp Auto-Instrumentation (Zero-Invasive)
;;; -----------------------------------------------------------------------

(define *auto-loop-counter* (cons 0 '()))

(define (reset-auto-loop-counter!)
  (set-car! *auto-loop-counter* 0))

(define (next-auto-loop-tag prefix)
  (let* ((cnt (car *auto-loop-counter*))
         (tag (string->symbol (string-append (symbol->string prefix)
                                             "_"
                                             (number->string cnt)))))
    (set-car! *auto-loop-counter* (+ cnt 1))
    tag))

(define (already-instrumented? body)
  (and (pair? body)
       (pair? (car body))
       (eq? (caar body) 'jit-merge-point)))

(define (last-element ls)
  (if (null? (cdr ls))
      (car ls)
      (last-element (cdr ls))))

(define (tail-calls? expr target-name)
  (cond
    ((not (pair? expr)) #f)
    ((eq? (car expr) 'quote) #f)
    ((eq? (car expr) target-name) #t)
    ((eq? (car expr) 'if)
     (let ((then-part (caddr expr))
           (else-part (if (pair? (cdddr expr)) (cadddr expr) #f)))
       (or (tail-calls? then-part target-name)
           (and else-part (tail-calls? else-part target-name)))))
    ((eq? (car expr) 'if-anf)
     (let ((then-part (caddr expr))
           (else-part (if (pair? (cdddr expr)) (cadddr expr) #f)))
       (or (tail-calls? then-part target-name)
           (and else-part (tail-calls? else-part target-name)))))
    ((eq? (car expr) 'call-anf)
     (and (pair? (cdr expr)) (eq? (cadr expr) target-name)))
    ((eq? (car expr) 'begin)
     (let ((forms (cdr expr)))
       (and (pair? forms)
            (tail-calls? (last-element forms) target-name))))
    ((eq? (car expr) 'cond)
     (let loop ((clauses (cdr expr)))
       (if (null? clauses)
           #f
           (let ((clause (car clauses)))
             (or (and (pair? (cdr clause))
                      (tail-calls? (last-element (cdr clause)) target-name))
                 (loop (cdr clauses)))))))
    ((memq (car expr) '(let let* letrec let-anf let-call))
     (if (and (eq? (car expr) 'let)
              (pair? (cdr expr))
              (symbol? (cadr expr)))
         (let ((body (cdddr expr)))
           (and (pair? body)
                (tail-calls? (last-element body) target-name)))
         (let ((body (cddr expr)))
           (and (pair? body)
                (tail-calls? (last-element body) target-name)))))
    (else #f)))

(define (jit-extract-binding-vars bindings)
  (if (null? bindings)
      '()
      (let ((b (car bindings)))
        (cons (if (pair? b) (car b) b)
              (jit-extract-binding-vars (cdr bindings))))))

(define (auto-instrument-form form)
  (cond
    ((not (pair? form)) form)
    ((eq? (car form) 'quote) form)

    ;; Named let
    ((and (eq? (car form) 'let)
          (pair? (cdr form))
          (symbol? (cadr form))
          (pair? (cddr form))
          (list? (caddr form)))
     (let* ((loop-name (cadr form))
            (raw-bindings (caddr form))
            (raw-body (cdddr form))
            (vars (jit-extract-binding-vars raw-bindings))
            (inst-bindings
             (map (lambda (b)
                    (if (and (pair? b) (pair? (cdr b)))
                        (list (car b) (auto-instrument-form (cadr b)))
                        b))
                  raw-bindings))
            (inst-body (map (lambda (e) (auto-instrument-form e)) raw-body)))
       (if (already-instrumented? inst-body)
           (cons 'let (cons loop-name (cons inst-bindings inst-body)))
           (let* ((tag (next-auto-loop-tag loop-name))
                  (jmp (list 'jit-merge-point (list 'quote tag) (cons 'list vars))))
             (cons 'let (cons loop-name (cons inst-bindings (cons jmp inst-body))))))))

    ;; Standard let / let* / letrec
    ((memq (car form) '(let let* letrec))
     (let* ((op (car form))
            (raw-bindings (cadr form))
            (raw-body (cddr form))
            (inst-bindings
             (map (lambda (b)
                    (if (and (pair? b) (pair? (cdr b)))
                        (list (car b) (auto-instrument-form (cadr b)))
                        b))
                  raw-bindings))
            (inst-body (map (lambda (e) (auto-instrument-form e)) raw-body)))
       (cons op (cons inst-bindings inst-body))))

    ;; Tail-recursive define
    ((and (eq? (car form) 'define)
          (pair? (cdr form))
          (pair? (cadr form))
          (symbol? (caadr form)))
     (let* ((func-name (caadr form))
            (params (cdadr form))
            (raw-body (cddr form))
            (inst-body (map (lambda (e) (auto-instrument-form e)) raw-body))
            (is-tail-rec? (tail-calls? (if (= (length raw-body) 1)
                                           (car raw-body)
                                           (cons 'begin raw-body))
                                       func-name)))
       (if (and is-tail-rec? (not (already-instrumented? inst-body)))
           (let* ((head (cons func-name params))
                  (jmp (list 'jit-merge-point (list 'quote func-name) (cons 'list params))))
             (cons 'define (cons head (cons jmp inst-body))))
           (cons 'define (cons (cons func-name params) inst-body)))))

    ;; lambda
    ((eq? (car form) 'lambda)
     (let ((params (cadr form))
           (body (cddr form)))
       (cons 'lambda (cons params (map (lambda (e) (auto-instrument-form e)) body)))))

    ;; if
    ((eq? (car form) 'if)
     (let ((test (auto-instrument-form (cadr form)))
           (then (auto-instrument-form (caddr form)))
           (else (if (pair? (cdddr form))
                     (list (auto-instrument-form (cadddr form)))
                     '())))
       (if (null? else)
           (list 'if test then)
           (list 'if test then (car else)))))

    ;; cond
    ((eq? (car form) 'cond)
     (let ((clauses
            (map (lambda (cl)
                   (cons (auto-instrument-form (car cl))
                         (map (lambda (e) (auto-instrument-form e)) (cdr cl))))
                 (cdr form))))
       (cons 'cond clauses)))

    ;; begin
    ((eq? (car form) 'begin)
     (cons 'begin (map (lambda (e) (auto-instrument-form e)) (cdr form))))

    ;; set!
    ((eq? (car form) 'set!)
     (list 'set! (cadr form) (auto-instrument-form (caddr form))))

    (else
     (map (lambda (e) (auto-instrument-form e)) form))))

(define (auto-instrument-forms forms)
  (map (lambda (f) (auto-instrument-form f)) forms))

;;; -----------------------------------------------------------------------
;;; 7. JIT Merge Point Hook & Core ANF SSOT Integration (#1027 — mini-eval retired)
;;; -----------------------------------------------------------------------

(define *jit-quiet-mode* (cons #f '()))

(define (jit-merge-point-hook tag state-vals)
  (let ((compiled (lookup-compiled-trace tag)))
    (if compiled
        (dispatch-jit-loop tag state-vals)
        (let ((cnt (inc-loop-count! tag)))
          (if (>= cnt (car *tracer-hot-threshold*))
              (cond
                ((= (car *tracer-state*) 0)
                 (if (not (car *jit-quiet-mode*))
                     (begin
                       (display-string "[JIT] Hot loop detected! Recording trace: ")
                       (display tag)
                       (newline)))
                 (start-recording! tag))

                ((and (= (car *tracer-state*) 1)
                      (eq? (car *current-recording-pc*) tag))
                 (let* ((raw-trace (finish-recording! tag))
                        (opt-trace (optimize-trace-full raw-trace))
                        (lir-prog (trace->lir-program opt-trace)))
                   (install-jit-code! tag lir-prog)
                   (if (not (car *jit-quiet-mode*))
                       (begin
                         (display-string "[JIT] Compiled and installed native trace for loop: ")
                         (display tag)
                         (newline)))
                   (dispatch-jit-loop tag state-vals))))
              #f)))))

(define (jit-core-anf-trace-hook event a1 a2 a3)
  (cond
    ((eq? event 'merge-point)
     (jit-merge-point-hook a1 a2))
    ((eq? event 'guard-type)
     (trace-guard! 'type-check a1 a2 a3))
    ((eq? event 'prim-op)
     (if (= (car *tracer-state*) 1)
         (cond
           ((and (memq a1 '(+ fx+)) (= (length a2) 2))
            (trace-record! '%add 'res (car a2) (cadr a2)))
           ((and (memq a1 '(- fx-)) (= (length a2) 2))
            (trace-record! '%sub 'res (car a2) (cadr a2)))
           ((and (memq a1 '(* fx*)) (= (length a2) 2))
            (trace-record! '%mul 'res (car a2) (cadr a2)))
           ((and (eq? a1 '<) (= (length a2) 2))
            (trace-guard! 'cmp-lt (car a2) (cadr a2) 'exit-guard))
           ((and (eq? a1 '<=) (= (length a2) 2))
            (trace-guard! 'cmp-le (car a2) (cadr a2) 'exit-guard))
           ((and (eq? a1 '>) (= (length a2) 2))
            (trace-guard! 'cmp-gt (car a2) (cadr a2) 'exit-guard))
           ((and (eq? a1 '>=) (= (length a2) 2))
            (trace-guard! 'cmp-ge (car a2) (cadr a2) 'exit-guard))
           ((and (eq? a1 '=) (= (length a2) 2))
            (trace-guard! 'cmp-eq (car a2) (cadr a2) 'exit-guard))
           (else #f))))
    ((eq? event 'deopt-callcc)
     (if (not (= (car *tracer-state*) 0))
         (begin
           (set-car! *jit-stats-bailouts* (+ (car *jit-stats-bailouts*) 1))
           (tracer-reset!)))
     #f)
    (else #f)))

;; Core ANF Loop Instrumentation (inserts jit-merge-point into self-tail-recursive Core ANF lambdas)
(define (jit-instrument-core-anf expr)
  (cond
    ((not (pair? expr)) expr)
    ((eq? (car expr) 'quote) expr)
    ((eq? (car expr) '%program)
     (list '%program
           (map jit-instrument-core-anf (cadr expr))
           (jit-instrument-core-anf (caddr expr))))
    ((and (eq? (car expr) 'define)
          (pair? (cdr expr))
          (symbol? (cadr expr))
          (pair? (cddr expr))
          (pair? (caddr expr))
          (eq? (caaddr expr) 'lambda)
          (pair? (cdaddr expr))
          (list? (cadr (caddr expr)))
          (pair? (cddr (caddr expr))))
     (let* ((fn-name (cadr expr))
            (lam (caddr expr))
            (params (cadr lam))
            (body-forms (cddr lam))
            (inst-body (map jit-instrument-core-anf body-forms))
            (body-single (if (= (length inst-body) 1) (car inst-body) (cons 'begin inst-body))))
       (if (and (tail-calls? body-single fn-name)
                (not (already-instrumented? inst-body)))
           (let ((jmp (list 'jit-merge-point (list 'quote fn-name) (cons 'list params))))
             (list 'define fn-name (cons 'lambda (cons params (cons jmp inst-body)))))
           (list 'define fn-name (cons 'lambda (cons params inst-body))))))
    ((and (eq? (car expr) 'letrec)
          (pair? (cdr expr))
          (list? (cadr expr))
          (pair? (cddr expr)))
     (let* ((bindings (cadr expr))
            (body (cddr expr))
            (inst-bindings
             (map (lambda (b)
                    (if (and (pair? b) (pair? (cdr b))
                             (pair? (cadr b)) (eq? (caadr b) 'lambda)
                             (pair? (cdadr b)) (list? (cadadr b)) (pair? (cddr (cadr b))))
                        (let* ((fn-name (car b))
                               (lam (cadr b))
                               (params (cadr lam))
                               (lbody (map jit-instrument-core-anf (cddr lam)))
                               (body-single (if (= (length lbody) 1) (car lbody) (cons 'begin lbody))))
                          (if (and (tail-calls? body-single fn-name)
                                   (not (already-instrumented? lbody)))
                              (let ((jmp (list 'jit-merge-point (list 'quote fn-name) (cons 'list params))))
                                (list fn-name (cons 'lambda (cons params (cons jmp lbody)))))
                              (list fn-name (cons 'lambda (cons params lbody)))))
                        (list (car b) (jit-instrument-core-anf (cadr b)))))
                  bindings)))
       (cons 'letrec (cons inst-bindings (map jit-instrument-core-anf body)))))
    (else
     (map jit-instrument-core-anf expr))))

;;; -----------------------------------------------------------------------
;;; 8. Unified CNG Support & CLI Entry Point (#1028)
;;; -----------------------------------------------------------------------

(define (cng-flatten-begins forms)
  (let loop ((fs forms) (acc '()))
    (if (null? fs)
        (reverse acc)
        (let ((f (car fs)))
          (if (and (pair? f) (eq? (car f) 'begin))
              (let ((inner (cng-flatten-begins (cdr f))))
                (loop (cdr fs) (append (reverse inner) acc)))
              (loop (cdr fs) (cons f acc)))))))

(define *cng-r7rs-core-prelude*
  '((define-syntax newline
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
    (define-syntax write-char
      (syntax-rules ()
        ((write-char c) (port-write-char c (current-output-port)))
        ((write-char c p) (port-write-char c p))))
    (define-syntax write-u8
      (syntax-rules ()
        ((write-u8 byte) (port-write-u8 byte (current-output-port)))
        ((write-u8 byte p) (port-write-u8 byte p))))
    (define-syntax write-string
      (syntax-rules ()
        ((write-string s) (port-write-string s (current-output-port)))
        ((write-string s p) (port-write-string s p))
        ((write-string s p start)
         (let ((str s))
           (port-write-string-range str p start (string-length str))))
        ((write-string s p start end)
         (port-write-string-range s p start end))))
    (define-syntax write-bytevector
      (syntax-rules ()
        ((write-bytevector bv)
         (let ((b bv))
           (port-write-bytevector-range b (current-output-port) 0 (bytevector-length b))))
        ((write-bytevector bv p)
         (let ((b bv))
           (port-write-bytevector-range b p 0 (bytevector-length b))))
        ((write-bytevector bv p start)
         (let ((b bv))
           (port-write-bytevector-range b p start (bytevector-length b))))
        ((write-bytevector bv p start end)
         (port-write-bytevector-range bv p start end))))
    (define-syntax flush-output-port
      (syntax-rules ()
        ((flush-output-port) (port-flush-output (current-output-port)))
        ((flush-output-port p) (port-flush-output p))))
    (define-syntax read
      (syntax-rules ()
        ((read) (port-read *stdin-port*))
        ((read p) (port-read p))))
    (define-syntax read-char
      (syntax-rules ()
        ((read-char) (port-read-char (current-input-port)))
        ((read-char p) (port-read-char p))))
    (define-syntax peek-char
      (syntax-rules ()
        ((peek-char) (port-peek-char (current-input-port)))
        ((peek-char p) (port-peek-char p))))
    (define-syntax read-line
      (syntax-rules ()
        ((read-line) (port-read-line (current-input-port)))
        ((read-line p) (port-read-line p))))
    (define-syntax read-string
      (syntax-rules ()
        ((read-string k) (port-read-string k (current-input-port)))
        ((read-string k p) (port-read-string k p))))
    (define-syntax read-u8
      (syntax-rules ()
        ((read-u8) (port-read-u8 (current-input-port)))
        ((read-u8 p) (port-read-u8 p))))
    (define-syntax peek-u8
      (syntax-rules ()
        ((peek-u8) (port-peek-u8 (current-input-port)))
        ((peek-u8 p) (port-peek-u8 p))))
    (define-syntax read-bytevector
      (syntax-rules ()
        ((read-bytevector k) (port-read-bytevector k (current-input-port)))
        ((read-bytevector k p) (port-read-bytevector k p))))
    (define-syntax read-bytevector!
      (syntax-rules ()
        ((read-bytevector! bv)
         (let ((b bv))
           (port-read-bytevector! b (current-input-port) 0 (bytevector-length b))))
        ((read-bytevector! bv p)
         (let ((b bv))
           (port-read-bytevector! b p 0 (bytevector-length b))))
        ((read-bytevector! bv p start)
         (let ((b bv))
           (port-read-bytevector! b p start (bytevector-length b))))
        ((read-bytevector! bv p start end)
         (port-read-bytevector! bv p start end))))
    (define-syntax char-ready?
      (syntax-rules ()
        ((char-ready?) (port-char-ready? (current-input-port)))
        ((char-ready? p) (port-char-ready? p))))
    (define-syntax u8-ready?
      (syntax-rules ()
        ((u8-ready?) (port-u8-ready? (current-input-port)))
        ((u8-ready? p) (port-u8-ready? p))))
    (define-syntax string->number
      (syntax-rules ()
        ((string->number s) (string->number-core s 10 #f))
        ((string->number s r) (string->number-core s r #t))))
    (define-syntax eqv?
      (syntax-rules ()
        ((_ a b) (%eqv? a b))))
    (define-syntax equal?
      (syntax-rules ()
        ((_ a b) (%eval-equal? a b))))
    (define-syntax number?
      (syntax-rules ()
        ((_ x) (%number? x))))
    (define-syntax complex?
      (syntax-rules ()
        ((_ x) (%complex? x))))
    (define-syntax real?
      (syntax-rules ()
        ((_ x) (%real? x))))
    (define-syntax rational?
      (syntax-rules ()
        ((_ x) (%rational? x))))
    (define-syntax integer?
      (syntax-rules ()
        ((_ x) (%integer? x))))
    (define-syntax exact?
      (syntax-rules ()
        ((_ x) (%exact? x))))
    (define-syntax inexact?
      (syntax-rules ()
        ((_ x) (%inexact? x))))
    (define-syntax exact-integer?
      (syntax-rules ()
        ((_ x) (%exact-integer? x))))
    (define-syntax with-exception-handler
      (syntax-rules ()
        ((_ h t) (%r7rs-with-exception-handler h t))))
    (define-syntax open-input-file
      (syntax-rules ()
        ((_ fn) (%r7rs-open-input-file fn))))
    (define-syntax string-length
      (syntax-rules ()
        ((_ s) (%utf8-string-length s))))
    (define-syntax string-ref
      (syntax-rules ()
        ((_ s i) (%utf8-string-ref s i))))
    (define-syntax map
      (syntax-rules ()
        ((_ f l1) (%r7rs-map f l1))
        ((_ f l1 l2) (%r7rs-map f l1 l2))
        ((_ f l1 l2 l3 ...) (%r7rs-map f l1 l2 l3 ...))))
    (define-syntax for-each
      (syntax-rules ()
        ((_ f l1) (%r7rs-for-each f l1))
        ((_ f l1 l2) (%r7rs-for-each f l1 l2))
        ((_ f l1 l2 l3 ...) (%r7rs-for-each f l1 l2 l3 ...))))
    (define (test-begin . o) #t)
    (define (test-end . o) #t)))

(define (%cng-raw-cstr=? ptr str)
  (let ((n (string-length str)))
    (let loop ((i 0))
      (if (< i n)
          (if (= (%raw-load-u8 ptr i) (char->integer (string-ref str i)))
              (loop (+ i 1))
              #f)
          (= (%raw-load-u8 ptr n) 0)))))

(define (cng-load-host-export-map!)
  (let ((tbl (%get-host-export-table)))
    (if (= tbl 0)
        #f
        (let ((cnt (%to-fixnum (%raw-load tbl 0))))
          (if (or (<= cnt 0) (> cnt 65536))
              #f
              (let ((cache (make-symbol-map 256)))
                (lambda (sym-str)
                  (let ((cached (symbol-map-get cache sym-str)))
                    (if cached
                        (if (eq? (cdr cached) 'cng-not-found) #f cached)
                        (let* ((slen (string-length sym-str))
                               (has-ch? (> slen 0))
                               (c0 (if has-ch? (char->integer (string-ref sym-str 0)) 0)))
                          (let loop ((i 0))
                            (if (< i cnt)
                                (let* ((off (+ 8 (* i 16)))
                                       (name-ptr (%raw-load tbl off)))
                                  (if (and (not (= name-ptr 0))
                                           (or (not has-ch?) (= (%raw-load-u8 name-ptr 0) c0))
                                           (%cng-raw-cstr=? name-ptr sym-str))
                                      (let ((addr (%to-fixnum (%raw-load tbl (+ off 8)))))
                                        (if (= addr 0)
                                            (begin
                                              (symbol-map-set! cache sym-str 'cng-not-found)
                                              #f)
                                            (begin
                                              (symbol-map-set! cache sym-str addr)
                                              (cons sym-str addr))))
                                      (loop (+ i 1))))
                                (begin
                                  (symbol-map-set! cache sym-str 'cng-not-found)
                                  #f)))))))))))))

(define (cng-seed-r7rs-core! sess)
  (let ((env (%cng-session-env sess))
        (fenv (%cng-session-fenv sess)))
    (if fenv
        (frontend-env-seed-macros! fenv *cng-r7rs-core-prelude*))
    (let loop ((fs *cng-r7rs-core-prelude*))
      (if (pair? fs)
          (begin
            (case-a-handle-mutable-top-form
             (car fs) env 'tier3-vm *ctfe-default-step-limit* *ctfe-default-depth-limit*)
            (loop (cdr fs)))))))

(define (unified-string-ends-with? s suffix)
  (let ((ls (string-length s))
        (lx (string-length suffix)))
    (and (>= ls lx)
         (string=? (substring s (- ls lx) ls) suffix))))

(define (unified-string-starts-with? s prefix)
  (let ((ls (string-length s))
        (lp (string-length prefix)))
    (and (>= ls lp)
         (string=? (substring s 0 lp) prefix))))

(define (unified-default-jit-mode args)
  (if (and (pair? args)
           (string? (car args))
           (unified-string-ends-with? (car args) "ulisp-cng"))
      'cng
      'trace))

(define (unified-parse-mode-str m)
  (cond
    ((string=? m "cng") 'cng)
    ((string=? m "trace") 'trace)
    ((string=? m "eval") 'eval)
    ((string=? m "tiered") 'tiered)
    (else #f)))

(define (unified-parse-pos-int-str s)
  (let ((n (string->number s)))
    (if (and n (integer? n) (exact? n) (> n 0))
        n
        #f)))

(define (unified-parse-fuel-str s)
  (if (string=? s "unlimited")
      (cons 'ok #f)
      (let ((n (string->number s)))
        (if (and n (integer? n) (exact? n) (>= n 0))
            (cons 'ok (if (= n 0) #f n))
            #f))))

(define (unified-parse-max-stack-str s)
  (let ((n (string->number s)))
    (if (and n (integer? n) (exact? n) (>= n 512) (<= n *vm-hard-max-stack-size*))
        n
        #f)))

(define (unified-parse-cli-args args)
  ;; Returns (list input-mode target quiet? exec-mode fuel-limit tier1-threshold max-stack)
  ;; input-mode: 'stdin | 'file | 'expr | 'help | 'error
  ;; exec-mode:  'trace | 'cng | 'eval | 'tiered
  ;; fuel-limit: 'default | #f (unlimited) | positive exact integer
  ;; tier1-threshold: positive exact integer (default 32)
  ;; max-stack: #f (default) | integer 512..*vm-hard-max-stack-size*
  (let* ((default-jit (unified-default-jit-mode args))
         (env-fuel-str (get-environment-variable "ULISP_VM_FUEL"))
         (env-fuel-parsed
          (if (and (string? env-fuel-str) (> (string-length env-fuel-str) 0))
              (unified-parse-fuel-str env-fuel-str)
              (cons 'ok 'default)))
         (env-stack-str (get-environment-variable "ULISP_VM_MAX_STACK"))
         (env-stack-ok?
          (or (not (and (string? env-stack-str) (> (string-length env-stack-str) 0)))
              (unified-parse-max-stack-str env-stack-str)))
         (init-fuel (if env-fuel-parsed (cdr env-fuel-parsed) 'default))
         (init-stack (if (and (string? env-stack-str) (> (string-length env-stack-str) 0) env-stack-ok?)
                         env-stack-ok?
                         #f)))
    (cond
      ((not env-fuel-parsed)
       (list 'error (string-append "ulisp-jit: invalid ULISP_VM_FUEL: " env-fuel-str) #f default-jit 'default 32 #f))
      ((not env-stack-ok?)
       (list 'error (string-append "ulisp-jit: invalid ULISP_VM_MAX_STACK (expected 512..1048576): " env-stack-str) #f default-jit 'default 32 #f))
      (else
       (let loop ((xs (if (pair? args) (cdr args) '()))
                  (input-mode 'stdin)
                  (target #f)
                  (quiet? #f)
                  (exec-mode default-jit)
                  (fuel-limit init-fuel)
                  (tier1-threshold 32)
                  (max-stack init-stack))
         (if (null? xs)
             (list input-mode target quiet? exec-mode fuel-limit tier1-threshold max-stack)
             (let ((a (car xs)))
               (cond
                 ((or (string=? a "-h") (string=? a "--help"))
                  (list 'help #f quiet? exec-mode fuel-limit tier1-threshold max-stack))
                 ((or (string=? a "-q") (string=? a "--quiet"))
                  (loop (cdr xs) input-mode target #t exec-mode fuel-limit tier1-threshold max-stack))
                 ((or (string=? a "--script") (string=? a "--no-print-result"))
                  (set-car! *unified-no-print-result* #t)
                  (loop (cdr xs) input-mode target #t exec-mode fuel-limit tier1-threshold max-stack))
                 ((or (string=? a "--jit") (string=? a "--jit=on"))
                  (loop (cdr xs) input-mode target quiet?
                        (if (eq? exec-mode 'eval) default-jit exec-mode)
                        fuel-limit tier1-threshold max-stack))
                 ((or (string=? a "--no-jit") (string=? a "--jit=off"))
                  (loop (cdr xs) input-mode target quiet? 'eval fuel-limit tier1-threshold max-stack))
                 ((or (string=? a "--pure-aot") (string=? a "--no-fallback"))
                  (loop (cdr xs) input-mode target quiet? 'cng-pure fuel-limit tier1-threshold max-stack))
                 ((unified-string-starts-with? a "--mode=")
                  (let* ((val-str (substring a 7 (string-length a)))
                         (m (unified-parse-mode-str val-str)))
                    (if m
                        (loop (cdr xs) input-mode target quiet? m fuel-limit tier1-threshold max-stack)
                        (list 'error (string-append "ulisp-jit: unknown --mode value: " val-str) quiet? exec-mode fuel-limit tier1-threshold max-stack))))
                 ((string=? a "--mode")
                  (if (pair? (cdr xs))
                      (let ((m (unified-parse-mode-str (cadr xs))))
                        (if m
                            (loop (cddr xs) input-mode target quiet? m fuel-limit tier1-threshold max-stack)
                            (list 'error (string-append "ulisp-jit: unknown --mode value: " (cadr xs)) quiet? exec-mode fuel-limit tier1-threshold max-stack)))
                      (list 'error "ulisp-jit: --mode requires an argument (cng|trace|eval|tiered)" quiet? exec-mode fuel-limit tier1-threshold max-stack)))
                 ((unified-string-starts-with? a "--tier1-threshold=")
                  (let* ((val-str (substring a 18 (string-length a)))
                         (tv (unified-parse-pos-int-str val-str)))
                    (if tv
                        (loop (cdr xs) input-mode target quiet? exec-mode fuel-limit tv max-stack)
                        (list 'error (string-append "ulisp-jit: invalid --tier1-threshold integer: " val-str) quiet? exec-mode fuel-limit tier1-threshold max-stack))))
                 ((string=? a "--tier1-threshold")
                  (if (pair? (cdr xs))
                      (let ((tv (unified-parse-pos-int-str (cadr xs))))
                        (if tv
                            (loop (cddr xs) input-mode target quiet? exec-mode fuel-limit tv max-stack)
                            (list 'error (string-append "ulisp-jit: invalid --tier1-threshold integer: " (cadr xs)) quiet? exec-mode fuel-limit tier1-threshold max-stack)))
                      (list 'error "ulisp-jit: --tier1-threshold requires a positive integer argument" quiet? exec-mode fuel-limit tier1-threshold max-stack)))
                 ((unified-string-starts-with? a "--fuel=")
                  (let* ((val-str (substring a 7 (string-length a)))
                         (parsed (unified-parse-fuel-str val-str)))
                    (if parsed
                        (loop (cdr xs) input-mode target quiet? exec-mode (cdr parsed) tier1-threshold max-stack)
                        (list 'error (string-append "ulisp-jit: invalid --fuel value: " val-str) quiet? exec-mode fuel-limit tier1-threshold max-stack))))
                 ((string=? a "--fuel")
                  (if (pair? (cdr xs))
                      (let ((parsed (unified-parse-fuel-str (cadr xs))))
                        (if parsed
                            (loop (cddr xs) input-mode target quiet? exec-mode (cdr parsed) tier1-threshold max-stack)
                            (list 'error (string-append "ulisp-jit: invalid --fuel value: " (cadr xs)) quiet? exec-mode fuel-limit tier1-threshold max-stack)))
                      (list 'error "ulisp-jit: --fuel requires an integer or unlimited argument" quiet? exec-mode fuel-limit tier1-threshold max-stack)))
                 ((unified-string-starts-with? a "--max-stack=")
                  (let* ((val-str (substring a 12 (string-length a)))
                         (sv (unified-parse-max-stack-str val-str)))
                    (if sv
                        (loop (cdr xs) input-mode target quiet? exec-mode fuel-limit tier1-threshold sv)
                        (list 'error (string-append "ulisp-jit: invalid --max-stack value (expected 512..1048576): " val-str) quiet? exec-mode fuel-limit tier1-threshold max-stack))))
                 ((string=? a "--max-stack")
                  (if (pair? (cdr xs))
                      (let ((sv (unified-parse-max-stack-str (cadr xs))))
                        (if sv
                            (loop (cddr xs) input-mode target quiet? exec-mode fuel-limit tier1-threshold sv)
                            (list 'error (string-append "ulisp-jit: invalid --max-stack value (expected 512..1048576): " (cadr xs)) quiet? exec-mode fuel-limit tier1-threshold max-stack)))
                      (list 'error "ulisp-jit: --max-stack requires an integer argument" quiet? exec-mode fuel-limit tier1-threshold max-stack)))
                 ((or (string=? a "-e") (string=? a "--eval"))
                  (if (pair? (cdr xs))
                      (loop (cddr xs) 'expr (cadr xs) quiet? exec-mode fuel-limit tier1-threshold max-stack)
                      (list 'error "ulisp-jit: -e requires an expression argument" quiet? exec-mode fuel-limit tier1-threshold max-stack)))
                 ((string=? a "--")
                  (if (pair? (cdr xs))
                      (let ((next (cadr xs)))
                        (if (string=? next "-")
                            (list 'stdin #f quiet? exec-mode fuel-limit tier1-threshold max-stack)
                            (list 'file next quiet? exec-mode fuel-limit tier1-threshold max-stack)))
                      (list input-mode target quiet? exec-mode fuel-limit tier1-threshold max-stack)))
                 ((string=? a "-")
                  (list 'stdin #f quiet? exec-mode fuel-limit tier1-threshold max-stack))
                 ((and (> (string-length a) 1)
                       (char=? (string-ref a 0) #\-))
                  (list 'error (string-append "ulisp-jit: unknown option: " a) quiet? exec-mode fuel-limit tier1-threshold max-stack))
                 (else
                  (list 'file a quiet? exec-mode fuel-limit tier1-threshold max-stack))))))))))

(define (print-unified-help)
  (display-string "Usage: ulisp-jit [OPTIONS] [file | -] [-- script-args...]\n")
  (display-string "       ulisp-cng [OPTIONS] [file | -] [-- script-args...]   (alias defaulting to --mode=cng)\n\n")
  (display-string "Options:\n")
  (display-string "  --jit, --jit=on            Enable JIT (default for ulisp-jit: trace, ulisp-cng: cng)\n")
  (display-string "  --no-jit, --jit=off        Disable JIT completely (pure Core ANF interpreter, mmap=0)\n")
  (display-string "  --pure-aot, --no-fallback  Disable SSOT fallback in CNG (pure AOT compilation only)\n")
  (display-string "  --mode=cng|trace|eval|tiered Select execution engine explicitly\n")
  (display-string "  --tier1-threshold <N>      Set Tier-0 VM -> Tier-1 CNG promotion threshold (default 32)\n")
  (display-string "  --fuel <N|unlimited>       Limit evaluation steps (0 or unlimited disables fuel limit)\n")
  (display-string "  --max-stack <N>            Set VM operand stack size limit (512..1048576, default 16384)\n")
  (display-string "  -e, --eval <expr>          Evaluate Scheme expression string\n")
  (display-string "  -q, --quiet                Print result value only (suppress banner & stats)\n")
  (display-string "  --script, --no-print-result Suppress banner, stats, and final result output\n")
  (display-string "  --                         End of host options; remaining args are forwarded to script\n")
  (display-string "  -h, --help                 Show this help message and exit\n")
  (flush-output-port)
  0)

(define (read-all-forms-from-port p)
  (let loop ((acc '()))
    (let ((form (read p)))
      (if (eof-object? form)
          (reverse acc)
          (loop (cons form acc))))))

(define (is-compile-request? forms)
  (and (pair? forms)
       (pair? (car forms))
       (or (eq? (caar forms) '!target)
           (eq? (caar forms) '!compile))))

(define (run-aot-compile forms)
  (let* ((first (car forms))
         (target (if (eq? (car first) '!target)
                     (cadar forms)
                     'x86_64))
         (clean-forms (if (or (eq? (car first) '!target)
                              (eq? (car first) '!compile))
                          (cdr forms)
                          forms)))
    (if (null? clean-forms)
        0
        (let* ((ast3 (compile-forms-to-core-anf clean-forms))
               (ast4 (closure-convert ast3))
               (lir  (generate-lir ast4)))
          (cond
            ((eq? target 'c) (emit-c lir 'all))
            ((eq? target 'aarch64) (emit-aarch64 lir 'all))
            (else (emit-x86-64 lir 'all)))
          (flush-output-port)))))

(define (run-cng-execute-opts forms quiet? pure-aot?)
  (if (eq? *cng-pc-counter* 'never-prune-stdlib)
      (list (interaction-environment)
            (scheme-report-environment 5)
            port-newline port-display port-write port-write-simple port-write-shared
            port-write-char port-write-u8 port-write-string port-write-string-range
            port-write-bytevector-range port-write-bytevector port-flush-output
            port-read port-read-char port-peek-char port-read-line port-read-string
            port-read-u8 port-peek-u8 port-char-ready? port-u8-ready?
            port-read-bytevector port-read-bytevector! port-open?
            string->number-core %number? %complex? %real? %rational? %integer?
            %exact? %inexact? %exact-integer? %eqv? %eval-equal?
            bytevector-copy-range bytevector-copy-range! bytevector-append2
            string-copy-range string-copy-range! string-fill-range!
            vector-copy-range vector-copy-range! make-vector-fill make-bytevector-fill
            string-downcase string-upcase string-foldcase
            string-ci=? string-ci<? string-ci<=? string-ci>? string-ci>=?
            string>? string<=? string>=? string-map string-for-each
            %utf8-string-length %utf8-string-ref
            char>? char<=? char>=? char-ci=? char-ci<? char-ci>? char-ci<=? char-ci>=?
            positive? negative? odd? even? abs
            vector-map vector-for-each make-list-fill string->utf8-range utf8->string-range
            member-with-pred assoc-with-pred %cng-env-ref %r7rs-map %r7rs-for-each
            %r7rs-with-exception-handler raise-continuable file-error? %r7rs-open-input-file
            exact-integer-sqrt digit-value nan? infinite? finite?
            make-polar make-rectangular real-part imag-part magnitude angle rationalize square))
  (set-car! *cng-native-exec-enabled* #t)
  (register-core-anf-trace-hook! #f)
  (cng-set-host-export-map! (cng-load-host-export-map!))
  (%r7rs-set-eval-backend!
   (make-r7rs-core-anf-eval-backend
    (lambda (e env) (%eval-core e '() env))))
  (let* ((flat-forms (cng-flatten-begins forms))
         (sess (cng-make-session))
         (ssot-env-box (cons #f '()))
         (synced-box (cons '() '()))
         (fallback-fn
          (lambda (s expr raw-env-alist)
            (let ((senv (or (car ssot-env-box)
                            (let ((e (make-interaction-environment)))
                              (eval '(define (test-begin . o) #t) e)
                              (eval '(define (test-end . o) #t) e)
                              (set-car! ssot-env-box e)
                              e))))
              (let sync ((bs raw-env-alist))
                (if (pair? bs)
                    (let* ((sym (caar bs))
                           (val (cdar bs)))
                      (if (not (memq sym '(test-begin test-end)))
                          (let ((prev (assq sym (car synced-box))))
                            (if (not (and prev (eq? (cdr prev) val)))
                                (begin
                                  (if (and (pair? val) (eq? (car val) '%case-a-lambda))
                                      (eval (list 'define sym (list 'lambda (cadr val) (caddr val))) senv)
                                      (%r7rs-env-define! senv sym val))
                                  (set-car! synced-box (cons (cons sym val) (car synced-box)))))))
                      (sync (cdr bs)))))
              (eval expr senv))))
         (_seed (cng-seed-r7rs-core! sess)))
    (set-car! *cng-ssot-session-sticky* #f)
    (cng-set-ssot-fallback-hook! (if pure-aot? #f fallback-fn))
    (let* ((res (guard (ex (else
                            (set-car! *cng-ssot-session-sticky* #f)
                            (cng-set-ssot-fallback-hook! #f)
                            (cng-close-session! sess)
                            (raise ex)))
                  (cng-eval-program! sess flat-forms)))
           (err? (case-a-error? res))
           (stats (cng-session-stats sess)))
      (set-car! *cng-ssot-session-sticky* #f)
      (cng-set-ssot-fallback-hook! #f)
      (if (not quiet?)
          (begin
            (display "=> Result: ")
            (write res)
            (newline)
            (display " [CNG Native Stats] hits=")
            (display (cdr (assq 'cache-hits stats)))
            (display " misses=")
            (display (cdr (assq 'cache-misses stats)))
            (display " code-bytes=")
            (display (cdr (assq 'total-code-bytes stats)))
            (newline))
          (if (not (car *unified-no-print-result*))
              (begin
                (write res)
                (newline))))
      (flush-output-port)
      (cng-close-session! sess)
      (if err?
          (exit 1)
          0))))

(define *ssot-fuel-exhausted-token* (cons '%ssot-fuel-exhausted '()))

(define (%ssot-fuel-exhausted? v)
  (and (pair? v) (eq? (car v) *ssot-fuel-exhausted-token*)))

(define (%ssot-uses-dynamic-macro-or-record? x)
  (cond
    ((not (pair? x)) #f)
    ((eq? (car x) 'quote) #f)
    ((memq (car x) '(define-syntax let-syntax letrec-syntax syntax-rules define-record-type
                      delay delay-force with-exception-handler raise raise-continuable
                      guard rationalize))
     #t)
    ((and (memq (car x) '(let let* letrec letrec*))
          (pair? (cdr x))
          (list? (cadr x))
          (let loop ((bs (cadr x)))
            (and (pair? bs)
                 (or (and (pair? (car bs))
                          (memq (caar bs) '(=> else)))
                     (loop (cdr bs))))))
     #t)
    (else
     (or (%ssot-uses-dynamic-macro-or-record? (car x))
         (%ssot-uses-dynamic-macro-or-record? (cdr x))))))

(define (%eval-forms-ssot forms instrument? fuel-limit)
  (let* ((skip-core-anf? (%ssot-uses-dynamic-macro-or-record? forms))
         (fenv (if skip-core-anf? #f (make-frontend-env 'dynamic-incremental)))
         (ssot-res
          (if skip-core-anf?
              (list '%jit-fallback)
              (guard (ex (else (list '%jit-fallback)))
                (let* ((core-anf (r7rs-frontend-compile-to-core-anf forms fenv))
                       (target-anf (if instrument?
                                       (jit-instrument-core-anf core-anf)
                                       core-anf))
                       (res (with-core-anf-dynamic-eval
                             (lambda ()
                               (eval-core-anf target-anf
                                              '()
                                              (make-now-dict)
                                              fuel-limit
                                              *core-anf-dynamic-depth-limit*)))))
                  (cond
                    ((and fuel-limit
                          (stage-csp-error? res)
                          (eq? (stage-csp-error-reason res) 'ctfe-fuel-exhausted))
                     (list '%jit-fuel-exhausted fuel-limit))
                    ((stage-val? res)
                     (list '%jit-ok (stage-val-payload res)))
                    (else
                     (list '%jit-fallback))))))))
    (cond
      ((and (pair? ssot-res) (eq? (car ssot-res) '%jit-fuel-exhausted))
       (cons *ssot-fuel-exhausted-token* (cadr ssot-res)))
      ((and (pair? ssot-res) (eq? (car ssot-res) '%jit-ok))
       (cadr ssot-res))
      (else
       (let ((r7rs-env (make-interaction-environment)))
         (eval '(define (test-begin . o) #t) r7rs-env)
         (eval '(define (test-end . o) #t) r7rs-env)
         (let loop ((fs forms) (res #f))
           (if (null? fs)
               res
               (let ((v (eval (car fs) r7rs-env)))
                 (loop (cdr fs) v)))))))))

(define (run-cng-execute forms quiet?)
  (run-cng-execute-opts forms quiet? #f))

(define (run-trace-jit-execute forms quiet? fuel-limit)
  (set-car! *cng-native-exec-enabled* #f)
  (set-car! *jit-quiet-mode* quiet?)
  (if (not quiet?)
      (begin
        (display-string "==================================================================\n")
        (display-string "       ULisp-JIT: Standalone Scheme VM with Automatic JIT         \n")
        (display-string "        Powered by Shared Frontend & Core ANF SSOT (#1028)        \n")
        (display-string "==================================================================\n")))
  (tracer-reset!)
  (set-hot-threshold! 3)
  (jit-runtime-reset!)
  (reset-auto-loop-counter!)
  (register-core-anf-trace-hook! jit-core-anf-trace-hook)
  (%r7rs-set-eval-backend!
   (make-r7rs-core-anf-eval-backend
    (lambda (e env) (%eval-core e '() env))))
  (let ((last-res (%eval-forms-ssot forms #t fuel-limit)))
    (if (%ssot-fuel-exhausted? last-res)
        (begin
          (let ((ep (current-error-port)))
            (display "ulisp-jit: evaluation halted: fuel exhausted (limit=" ep)
            (display (cdr last-res) ep)
            (display ")\n" ep)
            (flush-output-port ep))
          (exit 1))
        (begin
          (if quiet?
              (if (not (car *unified-no-print-result*))
                  (begin
                    (write last-res)
                    (newline)))
              (begin
                (display-string "\n=> Result: ")
                (write last-res)
                (newline)
                (display-string "==================================================================\n")
                (display-string " [JIT Stats] Dispatched Native JIT Loops: ")
                (display (car *jit-stats-executed*))
                (newline)
                (display-string "==================================================================\n")))
          (flush-output-port)
          0))))

(define (run-eval-no-jit-execute forms quiet? fuel-limit)
  (set-car! *cng-native-exec-enabled* #f)
  (set-car! *vm-tier1-promoter* #f)
  (register-core-anf-trace-hook! #f)
  (%r7rs-set-eval-backend!
   (make-r7rs-core-anf-eval-backend
    (lambda (e env) (%eval-core e '() env))))
  (let ((last-res (%eval-forms-ssot forms #f fuel-limit)))
    (if (%ssot-fuel-exhausted? last-res)
        (begin
          (let ((ep (current-error-port)))
            (display "ulisp-jit: evaluation halted: fuel exhausted (limit=" ep)
            (display (cdr last-res) ep)
            (display ")\n" ep)
            (flush-output-port ep))
          (exit 1))
        (begin
          (if quiet?
              (if (not (car *unified-no-print-result*))
                  (begin
                    (write last-res)
                    (newline)))
              (begin
                (display-string "=> Result: ")
                (write last-res)
                (newline)
                (display-string " [No-JIT Stats] Pure Core ANF Interpreter (JIT disabled, mmap=0)\n")))
          (flush-output-port)
          0))))

(define (%tiered-flatten-begins forms)
  (let loop ((fs forms) (acc '()))
    (if (null? fs)
        (reverse acc)
        (let ((f (car fs)))
          (if (and (pair? f) (eq? (car f) 'begin))
              (loop (append (cdr f) (cdr fs)) acc)
              (loop (cdr fs) (cons f acc)))))))

(define (run-tiered-jit-execute forms quiet? fuel-limit tier1-threshold)
  (set-car! *cng-native-exec-enabled* #t)
  (register-core-anf-trace-hook! #f)
  (vm-tier1-reset-stats!)
  (set-car! *vm-tier1-threshold* tier1-threshold)
  (let* ((sess-box (cons #f '()))
         (ensure-sess
          (lambda ()
            (or (car sess-box)
                (begin
                  (cng-set-host-export-map! (cng-load-host-export-map!))
                  (let ((s (cng-make-session)))
                    (set-car! sess-box s)
                    s)))))
         (promoter
          (lambda (proto)
            (%cng-promote-vm-proto! (ensure-sess) proto)))
         (vm-fuel (if (eq? fuel-limit 'default) *vm-default-fuel* fuel-limit))
         (glob-env (%vm-make-global-env))
         (flat (%tiered-flatten-begins forms)))
    (set-car! *vm-tier1-promoter* promoter)
    (%eval-set-foreign-apply-hook!
     (lambda (proc args)
       (if (vm-closure? proc)
           (vm-apply-closure proc args glob-env (cons vm-fuel '()))
           (error "ulisp-jit: not a procedure" proc))))
    (let ((eval-res
           (guard (ex (else
                       (%eval-set-foreign-apply-hook! #f)
                       (set-car! *vm-tier1-promoter* #f)
                       (if (car sess-box) (cng-close-session! (car sess-box)))
                       (cng-free-tier1-arg-buf!)
                       (raise ex)))
             (let loop ((fs flat) (last-val (if #f #f)))
               (if (null? fs)
                   last-val
                   (let ((f (car fs)))
                     (if (and (pair? f) (eq? (car f) 'begin))
                         (loop (append (%tiered-flatten-begins (cdr f)) (cdr fs)) last-val)
                         (let ((use-eval? (%ssot-uses-dynamic-macro-or-record? f))
                               (compiled (if (%ssot-uses-dynamic-macro-or-record? f)
                                             '(%vm-compile-fallback dynamic)
                                             (guard (cex (else (list '%vm-compile-fallback cex)))
                                               (list '%vm-compiled (vm-compile-form f glob-env))))))
                           (let ((v (if (and (not use-eval?) (eq? (car compiled) '%vm-compiled))
                                        (vm-run (cadr compiled) glob-env vm-fuel)
                                        (eval f glob-env))))
                             (loop (cdr fs) v))))))))))
      (%eval-set-foreign-apply-hook! #f)
      (set-car! *vm-tier1-promoter* #f)
      (let* ((sess (car sess-box))
             (stats (if sess (cng-session-stats sess) #f))
             (code-bytes (if stats (cdr (assq 'total-code-bytes stats)) 0)))
        (if sess (cng-close-session! sess))
        (cng-free-tier1-arg-buf!)
        (if quiet?
            (if (not (car *unified-no-print-result*))
                (begin
                  (write eval-res)
                  (newline)))
            (begin
              (display-string "=> Result: ")
              (write eval-res)
              (newline)
              (display-string " [Tiered JIT Stats] promotions=")
              (display (car *vm-tier1-promotions*))
              (display-string " dispatches=")
              (display (car *vm-tier1-dispatches*))
              (display-string " code-bytes=")
              (display code-bytes)
              (newline)))
        (flush-output-port)
        0))))

(define (main)
  (let* ((parsed (unified-parse-cli-args (command-line)))
         (input-mode (car parsed))
         (target (cadr parsed))
         (quiet? (caddr parsed))
         (exec-mode (cadddr parsed))
         (tail-opts (cddddr parsed))
         (fuel-limit (car tail-opts))
         (tier1-threshold (cadr tail-opts))
         (max-stack (caddr tail-opts))
         (ssot-fuel (if (eq? fuel-limit 'default) #f fuel-limit)))
    (cond
      ((eq? input-mode 'help)
       (print-unified-help))
      ((eq? input-mode 'error)
       (%unified-stderr-line target)
       (exit 1))
      (else
       (if max-stack
           (vm-set-max-stack-size! max-stack))
       (let ((forms
              (cond
                ((eq? input-mode 'expr)
                 (let* ((p (open-input-string target))
                        (fs (read-all-forms-from-port p)))
                   (close-input-port p)
                   fs))
                ((eq? input-mode 'file)
                 (let ((p (open-input-file target)))
                   (if (not p)
                       (begin
                         (%unified-stderr-line (string-append "ulisp-jit: failed to open file: " target))
                         (exit 1)))
                   (let ((fs (read-all-forms-from-port p)))
                     (close-port p)
                     fs)))
                (else
                 (read-all-forms-from-port (current-input-port))))))
         (if (null? forms)
             (begin
               (if (not quiet?)
                   (display-string "ulisp-jit: No input expressions provided.\n"))
               0)
             (if (is-compile-request? forms)
                 (run-aot-compile forms)
                 (cond
                   ((eq? exec-mode 'cng) (run-cng-execute forms quiet?))
                   ((eq? exec-mode 'cng-pure) (run-cng-execute-opts forms quiet? #t))
                   ((eq? exec-mode 'eval) (run-eval-no-jit-execute forms quiet? ssot-fuel))
                   ((eq? exec-mode 'tiered) (run-tiered-jit-execute forms quiet? fuel-limit tier1-threshold))
                   (else (run-trace-jit-execute forms quiet? ssot-fuel))))))))))

(main)

