;;; =======================================================================
;;; ULisp Phase I5-1: In-Memory Compile-and-Go Scheme Interpreter / REPL
;;; Conforms to DSN-33-43 §8.1, §9.2 & Issue #1013
;;; Pure Scheme. Zero External Subprocesses. Zero Temporary Files.
;;; =======================================================================
;;; Pipeline (100% In-Memory):
;;;   Input S-expr
;;;     -> Pass 020 Macro Expansion (R7RS <environment>)
;;;     -> Frontend (rewrite-top-level -> desugar-all -> cp0 -> anf -> closure-convert -> generate-lir)
;;;     -> Pass 140 In-Memory x86-64 Codegen (with-emit-line-sink + emit-x86-64)
;;;     -> Pass 144a In-Memory Native Assembler (assemble-x86-lines -> machine-code bytevector)
;;;     -> W^X JIT Buffer Registration (install-jit-machine-code!)
;;;     -> Canonical <lir-vm> Execution (eval-lir-program-scheme-checked)
;;; =======================================================================

(define *cng-max-cache-entries* 1024)
(define *cng-pc-counter* (cons 0 '()))

(define (%cng-next-pc!)
  (let ((n (car *cng-pc-counter*)))
    (set-car! *cng-pc-counter* (+ n 1))
    (string->symbol (string-append "cng_entry_" (number->string n)))))

;;; -----------------------------------------------------------------------
;;; 1. Session Management (Persistent R7RS <environment> & Code Cache)
;;; -----------------------------------------------------------------------

;; Session record (tagged list with boxed mutable cells for ULisp AOT safety):
;; (%cng-session r7rs-env cache-box hits-box misses-box bytes-box)
(define (cng-make-session)
  (list '%cng-session
        (case-a-make-r7rs-env '() #t 'cng-repl)
        (cons '() '())
        (cons 0 '())
        (cons 0 '())
        (cons 0 '())))

(define (cng-session? obj)
  (and (pair? obj) (eq? (car obj) '%cng-session)))

(define (%cng-session-env s) (cadr s))
(define (%cng-session-cache-box s) (caddr s))
(define (%cng-session-hits-box s) (cadddr s))
(define (%cng-session-misses-box s) (car (cddddr s)))
(define (%cng-session-bytes-box s) (cadr (cddddr s)))

(define (cng-session-stats s)
  (list (cons 'cache-entries (length (car (%cng-session-cache-box s))))
        (cons 'cache-hits (car (%cng-session-hits-box s)))
        (cons 'cache-misses (car (%cng-session-misses-box s)))
        (cons 'total-code-bytes (car (%cng-session-bytes-box s)))))

(define (%cng-cache-lookup session key)
  (let loop ((xs (car (%cng-session-cache-box session))))
    (if (null? xs)
        #f
        (if (string=? (caar xs) key)
            (cdar xs)
            (loop (cdr xs))))))

(define (%cng-trim-list-to-limit ls limit)
  (if (or (null? ls) (<= limit 0))
      '()
      (cons (car ls) (%cng-trim-list-to-limit (cdr ls) (- limit 1)))))

(define (%cng-cache-insert! session key payload)
  (let* ((box (%cng-session-cache-box session))
         (cur (car box))
         (trimmed (if (>= (length cur) *cng-max-cache-entries*)
                      (%cng-trim-list-to-limit cur (- *cng-max-cache-entries* 1))
                      cur)))
    (set-car! box (cons (cons key payload) trimmed))))

;;; -----------------------------------------------------------------------
;;; 2. In-Memory Scheme -> LIR -> x86-64 Machine Code Bytevector Pipeline
;;; -----------------------------------------------------------------------

(define (%cng-compile-to-x86-bytevector wrapped-expr)
  (let* ((ast0 (rewrite-top-level (list wrapped-expr)))
         (ast1 (desugar-all ast0))
         (ast2 (cp0-optimize ast1))
         (ast3 (anf-all ast2))
         (ast4 (closure-convert ast3))
         (scheme-lir (generate-lir ast4))
         (lines-box (vector '()))
         (prev-sm (car *emit-structured-mode*)))
    (set-car! *emit-structured-mode* #f)
    (with-emit-line-sink
      (lambda (line)
        (if (string? line)
            (vector-set! lines-box 0 (cons line (vector-ref lines-box 0)))))
      (lambda ()
        (emit-x86-64 scheme-lir 'all)))
    (set-car! *emit-structured-mode* prev-sm)
    (let* ((asm-lines (reverse (vector-ref lines-box 0)))
           (assembled (assemble-x86-lines asm-lines))
           (text-bv (car assembled)))
      (list scheme-lir text-bv))))

(define (%cng-compile-expr-in-memory expr env-alist pc)
  (let* ((wrapped (if (null? env-alist)
                      expr
                      (case-a-wrap-env-bindings expr env-alist)))
         (x86-res (%cng-compile-to-x86-bytevector wrapped))
         (scheme-lir (car x86-res))
         (text-bv (cadr x86-res))
         (jit-buf (install-jit-machine-code! pc scheme-lir text-bv))
         (residual (stage-poly-lower wrapped '())))
    (if (stage-csp-error? residual)
        (list '%cng-error
              (make-case-a-error (stage-csp-error-reason residual)
                                 "Compile-and-Go CSP error"
                                 residual))
        (let ((vm-lir (case-a-lower-residual-to-lir-program residual)))
          (list '%cng-compiled vm-lir text-bv jit-buf pc)))))

;;; -----------------------------------------------------------------------
;;; 3. Instant Execution Engine & REPL Session Entrypoints
;;; -----------------------------------------------------------------------

(define (cng-eval-with-stats session expr . opt-opts)
  (if (not (cng-session? session))
      (error "cng-eval-with-stats: invalid session" session))
  (let* ((opts (if (pair? opt-opts) (car opt-opts) '()))
         (vm-fuel (case-a-opt-ref opts 'vm-fuel *lir-vm-default-fuel*))
         (r7rs-env (%cng-session-env session))
         (mut-check (case-a-r7rs-env-validate-mutability! expr '() r7rs-env)))
    (if (case-a-error? mut-check)
        (list (cons 'result mut-check)
              (cons 'cache-hit? #f)
              (cons 'code-bytes 0)
              (cons 'wx-status 'none)
              (cons 'lir-prog #f)
              (cons 'machine-code #f))
        (if (and (pair? expr)
                 (memq (car expr) '(define define-syntax set!)))
            (let ((top-res (case-a-handle-mutable-top-form
                            expr r7rs-env 'tier3-vm *ctfe-default-step-limit* *ctfe-default-depth-limit*)))
              (list (cons 'result top-res)
                    (cons 'cache-hit? #f)
                    (cons 'code-bytes 0)
                    (cons 'wx-status 'none)
                    (cons 'lir-prog #f)
                    (cons 'machine-code #f)))
            (let* ((expanded (case-a-r7rs-env-expand-macros expr r7rs-env))
                   (env-alist (case-a-r7rs-env->alist r7rs-env))
                   (cache-key (sbi-canonical-expr->string (list expanded env-alist)))
                   (cached (%cng-cache-lookup session cache-key)))
              (if cached
                  (let* ((vm-lir (cadr cached))
                         (text-bv (caddr cached))
                         (jit-buf (cadddr cached))
                         (val (case-a-eval-tier3-vm-from-lir vm-lir vm-fuel)))
                    (set-car! (%cng-session-hits-box session)
                              (+ (car (%cng-session-hits-box session)) 1))
                    (list (cons 'result val)
                          (cons 'cache-hit? #t)
                          (cons 'code-bytes (bytevector-length text-bv))
                          (cons 'wx-status (jit-buffer-status jit-buf))
                          (cons 'lir-prog vm-lir)
                          (cons 'machine-code text-bv)))
                  (let* ((pc (%cng-next-pc!))
                         (compiled (%cng-compile-expr-in-memory expanded env-alist pc)))
                    (if (eq? (car compiled) '%cng-error)
                        (list (cons 'result (cadr compiled))
                              (cons 'cache-hit? #f)
                              (cons 'code-bytes 0)
                              (cons 'wx-status 'none)
                              (cons 'lir-prog #f)
                              (cons 'machine-code #f))
                        (let* ((vm-lir (cadr compiled))
                               (text-bv (caddr compiled))
                               (jit-buf (cadddr compiled))
                               (code-len (bytevector-length text-bv))
                               (val (case-a-eval-tier3-vm-from-lir vm-lir vm-fuel)))
                          (set-car! (%cng-session-misses-box session)
                                    (+ (car (%cng-session-misses-box session)) 1))
                          (set-car! (%cng-session-bytes-box session)
                                    (+ (car (%cng-session-bytes-box session)) code-len))
                          (%cng-cache-insert! session cache-key compiled)
                          (list (cons 'result val)
                                (cons 'cache-hit? #f)
                                (cons 'code-bytes code-len)
                                (cons 'wx-status (jit-buffer-status jit-buf))
                                (cons 'lir-prog vm-lir)
                                (cons 'machine-code text-bv)))))))))))

(define (cng-eval! session expr . opt-opts)
  (let* ((opts (if (pair? opt-opts) (car opt-opts) '()))
         (stats (cng-eval-with-stats session expr opts)))
    (cdr (assq 'result stats))))

(define (cng-eval-program! session forms . opt-opts)
  (let ((opts (if (pair? opt-opts) (car opt-opts) '())))
    (let loop ((fs forms) (last-val #f))
      (if (null? fs)
          last-val
          (let ((v (cng-eval! session (car fs) opts)))
            (if (case-a-error? v)
                v
                (loop (cdr fs) v)))))))
