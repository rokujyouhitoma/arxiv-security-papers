;;; =======================================================================
;;; ULisp Case-B Endogenous Meta-Tracing JIT Scheme Interpreter Integration
;;; Conforms to DSN-33-43 §4.1–§4.4, §7, §8.1 & Issue #1008
;;; Pure Scheme. Zero External Dependencies. Zero Shell Invocation.
;;; =======================================================================
;;; Integrates:
;;;   1. auto_instrument.scm  (auto-instrument-form / jit-merge-point)
;;;   2. annotations.scm      (%jit-merge-point-runtime / %jit-guard-type-runtime / CWE-400 limits)
;;;   3. tracer.scm           (IDLE -> RECORDING -> COMPILED 3-state automaton)
;;;   4. pe.scm & virtuals.scm(optimize-trace-pe / optimize-trace-full online 1st Futamura proj.)
;;;   5. to_lir.scm           (trace->lir-program)
;;;   6. jit_buffer.scm       (install-jit-code! W^X buffer & dispatch-jit-loop)
;;;   7. deopt.scm            (make-deopt-snapshot / trigger-guard-deopt! lossless bailout)
;;; =======================================================================

(define *case-b-default-fuel* 500000)
(define *case-b-default-depth* 512)

;; Runtime statistics cells (boxed pairs for ULisp AOT compatibility)
(define *case-b-optimized-traces* (cons '() '()))
(define *case-b-deopt-count* (cons 0 '()))
(define *case-b-speculated-types* (cons '() '()))
(define *case-b-tmp-counter* (cons 0 '()))

(define (case-b-reset!)
  (tracer-reset!)
  (set-hot-threshold! 3)
  (jit-runtime-reset!)
  (reset-auto-loop-counter!)
  (set-jit-enabled! #t)
  (set-car! *case-b-optimized-traces* '())
  (set-car! *case-b-deopt-count* 0)
  (set-car! *case-b-speculated-types* '())
  (set-car! *case-b-tmp-counter* 0))

(define (%case-b-next-tmp prefix)
  (let* ((n (car *case-b-tmp-counter*))
         (sym (string->symbol (string-append prefix (number->string n)))))
    (set-car! *case-b-tmp-counter* (+ n 1))
    sym))

;;; -----------------------------------------------------------------------
;;; 1. Environment Helpers (Lexical Frames for Meta-Tracing Evaluator)
;;; -----------------------------------------------------------------------

(define (%case-b-make-cell val) (cons val '()))
(define (%case-b-cell-ref cell) (car cell))
(define (%case-b-cell-set! cell val) (set-car! cell val))

(define (%case-b-lookup var env)
  (let ((entry (assq var env)))
    (if entry
        (%case-b-cell-ref (cdr entry))
        (list '%case-b-unbound var))))

(define (%case-b-set-var! var val env)
  (let ((entry (assq var env)))
    (if entry
        (begin
          (%case-b-cell-set! (cdr entry) val)
          val)
        (error "Case-B unbound variable in set!" var))))

(define (%case-b-zip-cons ks vs)
  (if (or (null? ks) (null? vs))
      '()
      (cons (cons (car ks) (car vs))
            (%case-b-zip-cons (cdr ks) (cdr vs)))))

(define (%case-b-extend-env vars vals env)
  (if (null? vars)
      env
      (cons (cons (car vars) (%case-b-make-cell (car vals)))
            (%case-b-extend-env (cdr vars) (cdr vals) env))))

(define (%case-b-init-env env)
  (if (null? env)
      '()
      (let ((entry (car env)))
        (if (pair? entry)
            (cons (cons (car entry) (%case-b-make-cell (cdr entry)))
                  (%case-b-init-env (cdr env)))
            (%case-b-init-env (cdr env))))))

(define (%case-b-snapshot-alist env)
  (let loop ((xs env) (acc '()))
    (if (null? xs)
        (reverse acc)
        (let* ((entry (car xs))
               (k (car entry))
               (v (%case-b-cell-ref (cdr entry))))
          (if (%case-b-closure? v)
              (loop (cdr xs) acc)
              (loop (cdr xs) (cons (cons k v) acc)))))))

(define (%case-b-make-closure params body env)
  (list '%case-b-closure params body env))

(define (%case-b-closure? obj)
  (and (pair? obj) (eq? (car obj) '%case-b-closure)))

;;; -----------------------------------------------------------------------
;;; 2. Trace Recording, Speculative Guards, PE/Virtuals & Deopt Bridge
;;; -----------------------------------------------------------------------

(define (%case-b-type-of val)
  (cond
    ((and (integer? val) (exact? val)) 'fixnum)
    ((and (number? val) (inexact? val)) 'flonum)
    ((boolean? val) 'boolean)
    ((pair? val) 'pair)
    ((string? val) 'string)
    ((symbol? val) 'symbol)
    ((null? val) 'null)
    (else 'any)))

(define (%case-b-record-prim-op op arg-vals res env)
  (when (jit-recording?)
    (let ((dst (%case-b-next-tmp "r_")))
      (cond
        ((and (memq op '(+ - *)) (= (length arg-vals) 2))
         (let ((a (car arg-vals))
               (b (cadr arg-vals))
               (tr-op (case op
                        ((+) '%add)
                        ((-) '%sub)
                        ((*) '%mul))))
           (when (and (integer? a) (exact? a) (integer? b) (exact? b))
             (let ((fail-lbl (%case-b-next-tmp "deopt_")))
               (register-deopt-snapshot!
                fail-lbl
                (make-deopt-snapshot *current-recording-pc*
                                     (%case-b-snapshot-alist env)
                                     '()))
               (%jit-guard-type-runtime a 'fixnum fail-lbl)
               (%jit-guard-type-runtime b 'fixnum fail-lbl)))
           (trace-record! tr-op dst a b)))
        ((and (memq op '(< <= > >= =)) (= (length arg-vals) 2))
         (let ((a (car arg-vals))
               (b (cadr arg-vals))
               (cmp-op (case op
                         ((<) 'cmp-lt)
                         ((<=) 'cmp-le)
                         ((>) 'cmp-gt)
                         ((>=) 'cmp-ge)
                         ((=) 'cmp-eq)))
               (fail-lbl (%case-b-next-tmp "deopt_")))
           (register-deopt-snapshot!
            fail-lbl
            (make-deopt-snapshot *current-recording-pc*
                                 (%case-b-snapshot-alist env)
                                 '()))
           (trace-guard! cmp-op a b fail-lbl)))
        ((and (eq? op 'cons) (= (length arg-vals) 2))
         (trace-record! '%alloc-pair dst (car arg-vals) (cadr arg-vals)))
        (else
         (trace-record! '%mov dst res))))))

(define (%case-b-handle-merge-point! tag state-vals env)
  ;; Enforce speculation check if compiled trace exists and guard was registered
  (let* ((spec-entry (assq tag (car *case-b-speculated-types*)))
         (existing-buf (lookup-jit-buffer tag)))
    (if (and existing-buf spec-entry (pair? state-vals))
        (let ((expected-types (cdr spec-entry)))
          (let check-loop ((vs state-vals) (ts expected-types))
            (if (and (pair? vs) (pair? ts))
                (let ((v (car vs))
                      (t (car ts)))
                  (if (or (eq? t 'any) (%jit-val-matches-type? v t))
                      (check-loop (cdr vs) (cdr ts))
                      ;; Speculative mismatch on compiled trace! Trigger lossless Deopt bailout
                      (let ((fail-lbl (%case-b-next-tmp "bailout_")))
                        (register-deopt-snapshot!
                         fail-lbl
                         (make-deopt-snapshot tag (%case-b-snapshot-alist env) '()))
                        (trigger-guard-deopt!
                         tag
                         fail-lbl
                         (%case-b-snapshot-alist env)
                         (lambda (pc lbl frame blacklisted?)
                           (set-car! *case-b-deopt-count* (+ (car *case-b-deopt-count*) 1))
                           (jit-buffer-invalidate! existing-buf)
                           #f)))))
                (dispatch-jit-loop tag state-vals))))
        (let ((res (%jit-merge-point-runtime tag state-vals)))
          (cond
            ((eq? res 'started-recording)
             ;; Record expected types for state variables at loop entry
             (let ((types (map %case-b-type-of state-vals)))
               (set-car! *case-b-speculated-types*
                         (cons (cons tag types) (car *case-b-speculated-types*))))
             #f)
            ((and (pair? res) (eq? (car res) '%trace-loop))
             ;; Trace completed: perform online 1st Futamura projection (PE + Virtuals + LIR + W^X)
             (let* ((opt-pe (optimize-trace-pe res))
                    (opt-full (optimize-trace-full opt-pe))
                    (lir-prog (trace->lir-program opt-full)))
               (set-car! *case-b-optimized-traces*
                         (cons (cons tag opt-full) (car *case-b-optimized-traces*)))
               (install-jit-code! tag lir-prog)
               (dispatch-jit-loop tag state-vals)))
            (else res))))))

;;; -----------------------------------------------------------------------
;;; 3. Pure Scheme Meta-Tracing Evaluator Core
;;; -----------------------------------------------------------------------

(define (%case-b-desugar-cond clauses)
  (if (null? clauses)
      #f
      (let ((cl (car clauses)))
        (if (eq? (car cl) 'else)
            (cons 'begin (cdr cl))
            (list 'if (car cl)
                  (if (null? (cdr cl)) (car cl) (cons 'begin (cdr cl)))
                  (%case-b-desugar-cond (cdr clauses)))))))

(define (%case-b-desugar-let* bindings body)
  (if (null? bindings)
      (cons 'begin body)
      (list 'let (list (car bindings))
            (%case-b-desugar-let* (cdr bindings) body))))

(define (%case-b-desugar-and exprs)
  (cond
    ((null? exprs) #t)
    ((null? (cdr exprs)) (car exprs))
    (else (list 'if (car exprs) (%case-b-desugar-and (cdr exprs)) #f))))

(define (%case-b-desugar-or exprs)
  (cond
    ((null? exprs) #f)
    ((null? (cdr exprs)) (car exprs))
    (else (let ((tmp (%case-b-next-tmp "__or_")))
            (list 'let (list (list tmp (car exprs)))
                  (list 'if tmp tmp (%case-b-desugar-or (cdr exprs))))))))

(define (%case-b-eval-seq exprs env fuel depth)
  (if (null? exprs)
      #f
      (if (null? (cdr exprs))
          (%case-b-eval (car exprs) env fuel depth)
          (begin
            (%case-b-eval (car exprs) env (- fuel 1) depth)
            (%case-b-eval-seq (cdr exprs) env (- fuel 1) depth)))))

(define (%case-b-eval-list exprs env fuel depth)
  (if (null? exprs)
      '()
      (cons (%case-b-eval (car exprs) env (- fuel 1) (- depth 1))
            (%case-b-eval-list (cdr exprs) env (- fuel 1) depth))))

(define (%case-b-apply fn arg-vals env fuel depth)
  (cond
    ((%case-b-closure? fn)
     (let* ((params (cadr fn))
            (body (caddr fn))
            (cap-env (cadddr fn))
            (call-env (%case-b-extend-env params arg-vals cap-env)))
       (%case-b-eval-seq body call-env (- fuel 1) (- depth 1))))
    ((and (pair? fn) (eq? (car fn) '%case-b-prim))
     (let* ((op (cadr fn))
            (res (scheme-interp-apply-prim op arg-vals)))
       (%case-b-record-prim-op op arg-vals res env)
       res))
    ((procedure? fn)
     (apply fn arg-vals))
    (else
     (error "Case-B attempt to call non-procedure" fn))))

(define (%case-b-eval expr env fuel depth)
  (cond
    ((<= fuel 0)
     (error "Case-B evaluation fuel exhausted (CWE-400)" fuel))
    ((<= depth 0)
     (error "Case-B evaluation depth limit exceeded (CWE-400)" depth))
    ((or (number? expr) (boolean? expr) (string? expr) (char? expr) (null? expr))
     expr)
    ((symbol? expr)
     (let ((v (%case-b-lookup expr env)))
       (if (and (pair? v) (eq? (car v) '%case-b-unbound))
           (if (scheme-interp-allowed-prim? expr)
               (list '%case-b-prim expr)
               (error "Case-B unbound variable" expr))
           v)))
    ((pair? expr)
     (let ((op (car expr)))
       (case op
         ((quote) (cadr expr))

         ((atom-value)
          (let ((v (cadr expr)))
            (if (and (pair? v) (eq? (car v) 'quote))
                (cadr v)
                (%case-b-eval v env (- fuel 1) (- depth 1)))))

         ((%global-ref)
          (%case-b-eval (cadr expr) env (- fuel 1) (- depth 1)))

         ((%program)
          (let* ((defs (cadr expr))
                 (main-expr (caddr expr))
                 (def-specs
                  (let lp ((ds defs) (acc '()))
                    (if (null? ds)
                        (reverse acc)
                        (let ((d (car ds)))
                          (if (and (pair? d) (eq? (car d) 'define) (pair? (cdr d)))
                              (let ((tgt (cadr d)))
                                (if (pair? tgt)
                                    (lp (cdr ds)
                                        (cons (list (car tgt) (cons 'lambda (cons (cdr tgt) (cddr d)))) acc))
                                    (lp (cdr ds)
                                        (cons (list tgt (caddr d)) acc))))
                              (lp (cdr ds) (cons (list #f d) acc)))))))
                 (vars (let lp ((ss def-specs) (acc '()))
                         (if (null? ss)
                             (reverse acc)
                             (if (caar ss)
                                 (lp (cdr ss) (cons (caar ss) acc))
                                 (lp (cdr ss) acc)))))
                 (cells (map (lambda (_) (%case-b-make-cell #f)) vars))
                 (prog-env (append (%case-b-zip-cons vars cells) env)))
            (let bind-f ((ss def-specs) (cs cells))
              (if (pair? ss)
                  (let ((v (caar ss)) (rhs (cadar ss)))
                    (if v
                        (begin
                          (if (and (pair? rhs) (eq? (car rhs) 'lambda))
                              (%case-b-cell-set! (car cs) (%case-b-eval rhs prog-env (- fuel 1) (- depth 1))))
                          (bind-f (cdr ss) (cdr cs)))
                        (bind-f (cdr ss) cs)))))
            (let eval-d ((ss def-specs) (cs cells))
              (if (pair? ss)
                  (let ((v (caar ss)) (rhs (cadar ss)))
                    (if v
                        (begin
                          (if (not (and (pair? rhs) (eq? (car rhs) 'lambda)))
                              (%case-b-cell-set! (car cs) (%case-b-eval rhs prog-env (- fuel 1) (- depth 1))))
                          (eval-d (cdr ss) (cdr cs)))
                        (begin
                          (%case-b-eval rhs prog-env (- fuel 1) (- depth 1))
                          (eval-d (cdr ss) cs))))))
            (%case-b-eval main-expr prog-env (- fuel 1) (- depth 1))))

         ((stage-now stage-later)
          (%case-b-eval (cadr expr) env (- fuel 1) (- depth 1)))

         ((if if-anf)
          (let ((cval (%case-b-eval (cadr expr) env (- fuel 1) (- depth 1))))
            (when (jit-recording?)
              (let ((fail-lbl (%case-b-next-tmp "if_deopt_")))
                (register-deopt-snapshot!
                 fail-lbl
                 (make-deopt-snapshot *current-recording-pc*
                                      (%case-b-snapshot-alist env)
                                      '()))
                (trace-guard! 'type-bool (if cval #t #f) 'boolean fail-lbl)))
            (if cval
                (%case-b-eval (caddr expr) env (- fuel 1) (- depth 1))
                (if (pair? (cdddr expr))
                    (%case-b-eval (cadddr expr) env (- fuel 1) (- depth 1))
                    #f))))

         ((begin)
          (%case-b-eval-seq (cdr expr) env (- fuel 1) (- depth 1)))

         ((cond)
          (%case-b-eval (%case-b-desugar-cond (cdr expr)) env (- fuel 1) (- depth 1)))

         ((and)
          (%case-b-eval (%case-b-desugar-and (cdr expr)) env (- fuel 1) (- depth 1)))

         ((or)
          (%case-b-eval (%case-b-desugar-or (cdr expr)) env (- fuel 1) (- depth 1)))

         ((let-anf let-call)
          (let* ((bindings (cadr expr))
                 (body (cddr expr))
                 (vars (map car bindings))
                 (vals (%case-b-eval-list (map cadr bindings) env (- fuel 1) (- depth 1)))
                 (new-env (%case-b-extend-env vars vals env)))
            (%case-b-eval-seq body new-env (- fuel 1) (- depth 1))))

         ((call-anf)
          (let ((op-sym (cadr expr))
                (arg-exprs (cddr expr)))
            (if (scheme-interp-allowed-prim? op-sym)
                (let* ((arg-vals (%case-b-eval-list arg-exprs env (- fuel 1) (- depth 1)))
                       (res (scheme-interp-apply-prim op-sym arg-vals)))
                  (%case-b-record-prim-op op-sym arg-vals res env)
                  res)
                (let ((fn (%case-b-eval op-sym env (- fuel 1) (- depth 1)))
                      (arg-vals (%case-b-eval-list arg-exprs env (- fuel 1) (- depth 1))))
                  (%case-b-apply fn arg-vals env fuel depth)))))

         ((values %values)
          (let ((vals (%case-b-eval-list (cdr expr) env (- fuel 1) (- depth 1))))
            (if (= (length vals) 1)
                (car vals)
                (cons '%case-b-values vals))))

         ((call-with-values %call-with-values)
          (let* ((prod (%case-b-eval (cadr expr) env (- fuel 1) (- depth 1)))
                 (cons-fn (%case-b-eval (caddr expr) env (- fuel 1) (- depth 1)))
                 (produced (%case-b-apply prod '() env (- fuel 1) (- depth 1)))
                 (args (if (and (pair? produced) (eq? (car produced) '%case-b-values))
                           (cdr produced)
                           (list produced))))
            (%case-b-apply cons-fn args env (- fuel 1) (- depth 1))))

         ((call/cc call-with-current-continuation %raw-call/cc)
          (if (jit-recording?)
              (let ((fail-lbl (%case-b-next-tmp "callcc_deopt_"))
                    (pc (or *current-recording-pc* 'case-b-callcc-boundary)))
                (register-deopt-snapshot!
                 fail-lbl
                 (make-deopt-snapshot pc (%case-b-snapshot-alist env) '()))
                (trigger-guard-deopt!
                 pc fail-lbl (%case-b-snapshot-alist env)
                 (lambda (p l frame blk?)
                   (set-car! *case-b-deopt-count* (+ (car *case-b-deopt-count*) 1))
                   (tracer-reset!)
                   #f))))
          (let ((proc (%case-b-eval (cadr expr) env (- fuel 1) (- depth 1))))
            (call-with-current-continuation
             (lambda (k)
               (%case-b-apply proc (list (lambda (v) (k v))) env (- fuel 1) (- depth 1))))))

         ((let*)
          (%case-b-eval (%case-b-desugar-let* (cadr expr) (cddr expr)) env (- fuel 1) (- depth 1)))

         ((let)
          (if (symbol? (cadr expr))
              ;; Named let loop
              (let* ((loop-name (cadr expr))
                     (bindings (caddr expr))
                     (body (cdddr expr))
                     (vars (map car bindings))
                     (init-vals (%case-b-eval-list (map cadr bindings) env (- fuel 1) (- depth 1)))
                     (loop-cell (%case-b-make-cell #f))
                     (loop-env (cons (cons loop-name loop-cell) env))
                     (loop-fn (%case-b-make-closure vars body loop-env)))
                (%case-b-cell-set! loop-cell loop-fn)
                (%case-b-apply loop-fn init-vals env fuel depth))
              ;; Standard let
              (let* ((bindings (cadr expr))
                     (body (cddr expr))
                     (vars (map car bindings))
                     (vals (%case-b-eval-list (map cadr bindings) env (- fuel 1) (- depth 1)))
                     (new-env (%case-b-extend-env vars vals env)))
                (%case-b-eval-seq body new-env (- fuel 1) (- depth 1)))))

         ((letrec)
          (let* ((bindings (cadr expr))
                 (body (cddr expr))
                 (vars (map car bindings))
                 (cells (map (lambda (_) (%case-b-make-cell #f)) bindings))
                 (rec-env (append (%case-b-zip-cons vars cells) env)))
            (let loop ((bs bindings) (cs cells))
              (when (pair? bs)
                (%case-b-cell-set! (car cs)
                                   (%case-b-eval (cadr (car bs)) rec-env (- fuel 1) (- depth 1)))
                (loop (cdr bs) (cdr cs))))
            (%case-b-eval-seq body rec-env (- fuel 1) (- depth 1))))

         ((lambda)
          (%case-b-make-closure (cadr expr) (cddr expr) env))

         ((set!)
          (let ((val (%case-b-eval (caddr expr) env (- fuel 1) (- depth 1))))
            (%case-b-set-var! (cadr expr) val env)))

         ((jit-merge-point jit-merge-point!)
          (let ((tag (%case-b-eval (cadr expr) env (- fuel 1) (- depth 1)))
                (state-vals (%case-b-eval (caddr expr) env (- fuel 1) (- depth 1))))
            (%case-b-handle-merge-point! tag state-vals env)))

         ((jit-guard-type jit-guard-type!)
          (let ((val (%case-b-eval (cadr expr) env (- fuel 1) (- depth 1)))
                (type-sym (%case-b-eval (caddr expr) env (- fuel 1) (- depth 1)))
                (fail-k (%case-b-eval (cadddr expr) env (- fuel 1) (- depth 1))))
            (if (%jit-val-matches-type? val type-sym)
                (%jit-guard-type-runtime val type-sym fail-k)
                (let ((fail-lbl (if (symbol? fail-k) fail-k (%case-b-next-tmp "guard_fail_")))
                      (pc (or *current-recording-pc* 'case-b-explicit-guard)))
                  (register-deopt-snapshot!
                   fail-lbl
                   (make-deopt-snapshot pc (%case-b-snapshot-alist env) '()))
                  (trigger-guard-deopt!
                   pc
                   fail-lbl
                   (%case-b-snapshot-alist env)
                   (lambda (p l frame blk?)
                     (set-car! *case-b-deopt-count* (+ (car *case-b-deopt-count*) 1))
                     (if (procedure? fail-k)
                         (fail-k val)
                         val)))))))

         (else
          (if (scheme-interp-allowed-prim? op)
              (let* ((arg-vals (%case-b-eval-list (cdr expr) env (- fuel 1) (- depth 1)))
                     (res (scheme-interp-apply-prim op arg-vals)))
                (%case-b-record-prim-op op arg-vals res env)
                res)
              (let ((fn (%case-b-eval op env (- fuel 1) (- depth 1)))
                    (arg-vals (%case-b-eval-list (cdr expr) env (- fuel 1) (- depth 1))))
                (%case-b-apply fn arg-vals env fuel depth)))))))
    (else expr)))

;;; -----------------------------------------------------------------------
;;; 4. Public Case-B API (DSN-33-43 §4 / Issue #1008)
;;; -----------------------------------------------------------------------

(define (case-b-meta-tracing-jit-eval-with-stats expr . opt-env)
  (let* ((init-env (if (pair? opt-env) (car opt-env) '()))
         (_ (case-b-reset!))
         (inst-ast (auto-instrument-form expr))
         (eval-env (%case-b-init-env init-env))
         (res (%case-b-eval inst-ast eval-env *case-b-default-fuel* *case-b-default-depth*)))
    (list (cons 'result res)
          (cons 'instrumented inst-ast)
          (cons 'compiled-traces (jit-compiled-trace-count))
          (cons 'optimized-traces (car *case-b-optimized-traces*))
          (cons 'jit-buffers (length *jit-buffer-table*))
          (cons 'deopt-count (car *case-b-deopt-count*))
          (cons 'state *tracer-state*))))

(define (case-b-meta-tracing-jit-eval expr . opt-env)
  (let* ((init-env (if (pair? opt-env) (car opt-env) '()))
         (stats (case-b-meta-tracing-jit-eval-with-stats expr init-env)))
    (cdr (assq 'result stats))))

(define (case-b-meta-tracing-jit-scheme-eval expr env)
  (case-b-meta-tracing-jit-eval expr env))

(define (case-b-eval-core-anf expr env)
  (case-b-meta-tracing-jit-eval expr env))

(define (case-b-eval-r7rs-via-core-anf forms fenv)
  (let* ((env-handle (if (frontend-env? fenv) fenv (make-frontend-env 'aot-static)))
         (core-anf (r7rs-frontend-compile-to-core-anf forms env-handle)))
    (case-b-eval-core-anf core-anf '())))
