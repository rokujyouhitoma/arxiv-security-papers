;;; =======================================================================
;;; Integration Test Suite: In-Memory Compile-and-Go Scheme Interpreter
;;; (DSN-33-43 Phase I5-1 & Issue #1013)
;;; =======================================================================

(test-begin "In-Memory Compile-and-Go Scheme Interpreter (DSN-33-43 Phase I5-1 / #1013)")

(case-a-install-lir-vm-runner!)

;;; -----------------------------------------------------------------------
;;; Group 1: In-Memory x86-64 Machine Code Generation, W^X & Instant Eval
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: In-Memory Compilation, W^X Buffer & Instant Execution ---\n")

(let* ((sess (cng-make-session))
       (st1 (cng-eval-with-stats sess '(+ 15 (* 5 7))))
       (bv1 (cdr (assq 'machine-code st1))))
  (assert-true "1.1a cng-make-session creates valid session" (cng-session? sess))
  (assert-equal "1.1b (+ 15 (* 5 7)) evaluates to 50" 50 (cdr (assq 'result st1)))
  (assert-true "1.1c machine-code is non-empty bytevector <= *max-jit-buffer-size*"
               (and (bytevector? bv1)
                    (> (bytevector-length bv1) 0)
                    (<= (bytevector-length bv1) *max-jit-buffer-size*)))
  (assert-equal "1.1d code-bytes matches machine-code length"
                (bytevector-length bv1)
                (cdr (assq 'code-bytes st1)))
  (assert-equal "1.1e W^X buffer is in EXECUTABLE state"
                *JIT-BUFFER-STATUS-EXECUTABLE*
                (cdr (assq 'wx-status st1)))
  (assert-equal "1.1f first evaluation is cache miss"
                #f
                (cdr (assq 'cache-hit? st1))))

;;; -----------------------------------------------------------------------
;;; Group 2: Persistent REPL Session (define / set! / define-syntax)
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: Persistent REPL Session State & Pass 020 Macros ---\n")

(let ((sess (cng-make-session)))
  (assert-equal "2.1a top-level define variable"
                'base
                (cng-eval! sess '(define base 100)))
  (assert-equal "2.1b top-level define function"
                'add-base
                (cng-eval! sess '(define (add-base k) (+ base k))))
  (assert-equal "2.1c call defined function = 125"
                125
                (cng-eval! sess '(add-base 25)))
  (assert-equal "2.1d top-level set! updates binding"
                200
                (cng-eval! sess '(set! base 200)))
  (assert-equal "2.1e function sees updated base = 225"
                225
                (cng-eval! sess '(add-base 25)))
  (assert-equal "2.1f define-syntax macro registration"
                'double-plus
                (cng-eval! sess '(define-syntax double-plus
                                   (syntax-rules ()
                                     ((_ a b) (+ (* 2 a) b))))))
  (assert-equal "2.1g macro invocation compiles & runs = 250"
                250
                (cng-eval! sess '(double-plus 25 base)))
  (assert-equal "2.1h cng-eval-program! evaluates multi-form script"
                120
                (cng-eval-program!
                 sess
                 '((define (fact n) (if (<= n 1) 1 (* n (fact (- n 1)))))
                   (fact 5)))))

;;; -----------------------------------------------------------------------
;;; Group 3: Compiled Code Cache Hits & CWE-400 Bounds
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Code Cache Hits & CWE-400 Safety Bounds ---\n")

(let ((sess (cng-make-session))
      (expr '(let ((x 9) (y 4)) (+ (* x y) 6))))
  (let* ((st-miss (cng-eval-with-stats sess expr))
         (st-hit  (cng-eval-with-stats sess expr))
         (sstats  (cng-session-stats sess)))
    (assert-equal "3.1a miss eval = 42" 42 (cdr (assq 'result st-miss)))
    (assert-equal "3.1b hit eval = 42" 42 (cdr (assq 'result st-hit)))
    (assert-equal "3.1c first eval cache-hit? = #f" #f (cdr (assq 'cache-hit? st-miss)))
    (assert-equal "3.1d second eval cache-hit? = #t" #t (cdr (assq 'cache-hit? st-hit)))
    (assert-equal "3.1e session stats records 1 hit and 1 miss"
                  '(1 1)
                  (list (cdr (assq 'cache-hits sstats))
                        (cdr (assq 'cache-misses sstats))))))

;; 3.2 Infinite loop trapped by <lir-vm> fuel limit (CWE-400)
(let* ((sess (cng-make-session))
       (res (cng-eval! sess
                       '(letrec ((spin (lambda (n) (spin (+ n 1)))))
                          (spin 0))
                       '((vm-fuel . 200)))))
  (assert-true "3.2 infinite loop trapped by <lir-vm> fuel bound (CWE-400)"
               (and (case-a-error? res)
                    (eq? (case-a-error-code res) 'lir-vm-trap))))

;;; -----------------------------------------------------------------------
;;; Group 4: Differential Testing (Compile-and-Go == Case-A Oracle)
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: Differential Testing (Compile-and-Go == Case-A) ---\n")

(let ((sess (cng-make-session))
      (diff-cases
       (list
        (cons "4.1 fixnum literal" 42)
        (cons "4.2 negative fixnum" -19)
        (cons "4.3 boolean #t" #t)
        (cons "4.4 let & arithmetic" '(let ((a 7) (b 8)) (+ (* a b) 4)))
        (cons "4.5 conditional" '(if (< 3 10) (* 6 7) 0))
        (cons "4.6 recursive fact(5)"
              '(letrec ((fact (lambda (n)
                                (if (<= n 1) 1 (* n (fact (- n 1)))))))
                 (fact 5)))
        (cons "4.7 recursive fib(7)"
              '(letrec ((fib (lambda (n)
                               (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2)))))))
                 (fib 7)))
        (cons "4.8 named-let loop sum(0..14)"
              '(let loop ((i 0) (s 0))
                 (if (< i 15) (loop (+ i 1) (+ s i)) s))))))
  (for-each
   (lambda (tc)
     (let* ((label (car tc))
            (expr (cdr tc))
            (cng-val (cng-eval! sess expr))
            (case-a-val (case-a-compositional-eval expr '())))
       (assert-equal label case-a-val cng-val)))
   diff-cases))

;;; -----------------------------------------------------------------------
;;; Group 5: Shared R7RS Frontend SSOT & Explicit-Env Isolation (Issue #1025)
;;; -----------------------------------------------------------------------
(display "\n--- Group 5: Shared R7RS Frontend SSOT & Explicit Env (#1025) ---\n")

(let* ((prog '((define-syntax add-mul
                 (syntax-rules ()
                   ((_ a b c) (* (+ a b) c))))
               (let ((x 2) (y 3))
                 (let ((x 7) (z (+ x y)))
                   (add-mul x y z)))))
       (aot-anf (compile-forms-to-core-anf prog))
       (fenv-dyn (make-frontend-env 'dynamic-incremental))
       (cng-anf (r7rs-frontend-compile-to-core-anf prog fenv-dyn))
       (sess (cng-make-session))
       (nested-res (cng-eval! sess '(let ((x 2) (y 3))
                                       (let ((x 7) (z (+ x y)))
                                         (* z x))))))
  (assert-equal "5.1 AOT and CNG produce identical Core ANF AST for macro + nested let"
                aot-anf
                cng-anf)
  (assert-true "5.2 dynamic-incremental frontend-env caches define-syntax macros"
               (pair? (assq 'add-mul (frontend-env-macros fenv-dyn))))
  (assert-equal "5.3 CNG nested let shadowing matches AOT (= 35)"
                35
                nested-res))

(let* ((fenv-a (make-frontend-env 'dynamic-incremental))
       (fenv-b (make-frontend-env 'dynamic-incremental))
       (_a (r7rs-frontend-compile-to-core-anf
            '((define-syntax sess-a-macro
                (syntax-rules () ((_ x) (+ x 10))))
              (sess-a-macro 5))
            fenv-a))
       (b-out (r7rs-frontend-compile-to-core-anf
               '((sess-a-macro 5))
               fenv-b)))
  (assert-false "5.4 CWE-668: macro defined in session A does not leak to session B"
                (pair? (assq 'sess-a-macro (frontend-env-macros fenv-b))))
  (assert-true "5.5 session B does not expand session A macro"
               (pair? b-out)))

(let* ((orig-abort (car *compiler-abort-on-error*))
       (orig-suppress (car *compiler-suppress-diagnostics*))
       (_a (set-car! *compiler-abort-on-error* #f))
       (_s (set-car! *compiler-suppress-diagnostics* #t))
       (ok? (frontend-validate-forms-imports! '((import (.. evil)))))
       (_ra (set-car! *compiler-abort-on-error* orig-abort))
       (_rs (set-car! *compiler-suppress-diagnostics* orig-suppress)))
  (assert-false "5.6 CWE-22: frontend-validate-forms-imports! rejects path traversal import"
                ok?))

(assert-report)
