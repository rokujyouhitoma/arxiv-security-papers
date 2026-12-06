;;; =======================================================================
;;; Integration Test Suite: Case-B Endogenous Meta-Tracing JIT
;;; Scheme Interpreter Integration & Parity with Case-A (DSN-33-43 §4 / #1008)
;;; =======================================================================

(test-begin "Case-B Meta-Tracing JIT Scheme Interpreter (DSN-33-43 Phase I4-3 / #1008)")

;; Ensure Case-A LIR VM runner is registered for parity tests
(case-a-install-lir-vm-runner!)

;;; -----------------------------------------------------------------------
;;; Group 1: Auto-Instrumentation & 3-State Automaton (IDLE -> RECORDING -> COMPILED)
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: Auto-Instrumentation & 3-State Trace Automaton ---\n")

(let* ((loop-expr '(let loop ((i 0) (acc 0))
                     (if (< i 10)
                         (loop (+ i 1) (+ acc i))
                         acc)))
       (stats (case-b-meta-tracing-jit-eval-with-stats loop-expr))
       (res (cdr (assq 'result stats)))
       (inst-ast (cdr (assq 'instrumented stats)))
       (compiled-cnt (cdr (assq 'compiled-traces stats)))
       (opt-traces (cdr (assq 'optimized-traces stats)))
       (buf-cnt (cdr (assq 'jit-buffers stats))))
  (assert-equal "1.1 sum(0..9) = 45 via Case-B JIT eval" 45 res)
  (assert-true "1.2 auto-instrument-form injected jit-merge-point into named let"
               (already-instrumented? (cdddr inst-ast)))
  (assert-true "1.3 hot loop reached COMPILED state (>= 1 compiled trace)"
               (>= compiled-cnt 1))
  (assert-true "1.4 online 1st Futamura projection produced optimized trace(s)"
               (>= (length opt-traces) 1))
  (assert-true "1.5 W^X JIT buffer installed"
               (>= buf-cnt 1))
  (assert-true "1.6 installed JIT buffer is in EXECUTABLE (W^X) state"
               (eq? (jit-buffer-status (cdar *jit-buffer-table*))
                    *JIT-BUFFER-STATUS-EXECUTABLE*))
  (assert-true "1.7 native JIT dispatch counter incremented (> 0)"
               (> *jit-stats-executed* 0)))

;; Nested / factorial loop test
(let* ((fact-expr '(letrec ((fact (lambda (n)
                                    (if (<= n 1)
                                        1
                                        (* n (fact (- n 1)))))))
                     (fact 6)))
       (res (case-b-meta-tracing-jit-eval fact-expr)))
  (assert-equal "1.8 recursive fact(6) = 720 via Case-B evaluator" 720 res))

;;; -----------------------------------------------------------------------
;;; Group 2: Online 1st Futamura Projection (PE + Virtuals)
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: Online 1st Futamura Projection (pe.scm & virtuals.scm) ---\n")

(let* ((sample-trace
        '(%trace-loop
          (%pc loop_pe_test)
          (%body ((%trace-loop-entry loop_pe_test)
                  (%merge loop_pe_test (0 1))
                  (%mov x x)
                  (%add c1 10 20)
                  (%guard fixnum a fixnum bail_0)
                  (%guard fixnum a fixnum bail_1)
                  (%alloc-pair p 1 2)
                  (%pair-car q p)
                  (%trace-loop-jump loop_pe_test)))))
       (opt-pe (optimize-trace-pe sample-trace))
       (opt-full (optimize-trace-full opt-pe))
       (body (cadr (caddr opt-full)))
       (guard-cnt (let loop ((xs body) (c 0))
                    (cond ((null? xs) c)
                          ((and (pair? (car xs)) (eq? (caar xs) '%guard))
                           (loop (cdr xs) (+ c 1)))
                          (else (loop (cdr xs) c))))))
  (assert-true "2.1 %merge hint marker evaporated in PE"
               (not (assq '%merge body)))
  (assert-true "2.2 redundant self-move (%mov x x) eliminated"
               (not (member '(%mov x x) body)))
  (assert-true "2.3 constant arithmetic (%add c1 10 20) folded to (%mov c1 30)"
               (member '(%mov c1 30) body))
  (assert-true "2.4 dominating duplicate guard eliminated (<= 1 guard remains)"
               (<= guard-cnt 1))
  (assert-true "2.5 non-escaping virtual pair allocation eliminated by virtuals.scm"
               (not (assq '%alloc-pair body))))

;;; -----------------------------------------------------------------------
;;; Group 3: Speculative Type Guard & Lossless Deopt Recovery (CWE-617)
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Speculative Guard Bailout & Lossless Deopt Recovery ---\n")

;; 3.1 Loop switches accumulator type mid-execution (fixnum -> flonum) after JIT compilation
(let* ((poly-loop '(let loop ((i 0) (acc 0))
                     (if (< i 8)
                         (loop (+ i 1) (if (= i 5) (+ acc 0.5) (+ acc 1)))
                         acc)))
       (stats (case-b-meta-tracing-jit-eval-with-stats poly-loop))
       (res (cdr (assq 'result stats)))
       (deopt-cnt (cdr (assq 'deopt-count stats))))
  (assert-true "3.1a deopt count incremented on fixnum->flonum speculation mismatch"
               (>= deopt-cnt 1))
  (assert-equal "3.1b lossless Deopt fallback preserves exact final sum = 7.5"
                7.5
                res))

;; 3.2 Direct deopt.scm snapshot rematerialization & thrash blacklisting
(begin
  (reset-deopt-runtime!)
  (let* ((v-defs (list (cons 'vp (make-virtual-pair 'r0 'r1))))
         (snap (make-deopt-snapshot 'pc_deopt_test
                                    '((x . r0) (p . vp))
                                    v-defs))
         (_ (register-deopt-snapshot! 'lbl_deopt_0 snap))
         (mstate '((r0 . 100) (r1 . 200)))
         (res (trigger-guard-deopt!
               'pc_deopt_test
               'lbl_deopt_0
               mstate
               (lambda (pc lbl frame blk?) (list pc frame blk?)))))
    (assert-equal "3.2a virtual pair rematerialized cleanly during deopt"
                  (cons 100 200)
                  (cdr (assq 'p (cadr res))))
    (assert-equal "3.2b scalar register r0 restored to x = 100"
                  100
                  (cdr (assq 'x (cadr res))))
    ;; Trigger remaining thrash failures to verify blacklisting
    (trigger-guard-deopt! 'pc_deopt_test 'lbl_deopt_0 mstate #f)
    (trigger-guard-deopt! 'pc_deopt_test 'lbl_deopt_0 mstate #f)
    (assert-true "3.2c repeated deopt thrashing blacklists trace PC"
                 (deopt-blacklisted? 'pc_deopt_test))))

;;; -----------------------------------------------------------------------
;;; Group 4: CWE-400 Hard Limits & CWE-119 W^X Buffer Protection
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: Security Bounds (CWE-400 Trace/Guard Limits & W^X) ---\n")

;; 4.1 CWE-400 trace length limit (*jit-max-trace-length* = 1000)
(begin
  (case-b-reset!)
  (start-recording! 'pc_cwe400_len)
  (let loop ((i 0))
    (when (< i (+ *jit-max-trace-length* 5))
      (trace-record! '%add 'r0 'r0 1)
      (loop (+ i 1))))
  (%jit-merge-point-runtime 'pc_cwe400_len '())
  (assert-true "4.1 exceeding *jit-max-trace-length* aborts recording safely (IDLE)"
               (not (jit-recording?))))

;; 4.2 CWE-400 guard count limit (*jit-max-guard-count* = 256)
(begin
  (case-b-reset!)
  (start-recording! 'pc_cwe400_guard)
  (let loop ((i 0))
    (when (< i (+ *jit-max-guard-count* 2))
      (%jit-guard-type-runtime 42 'fixnum 'bail_cwe400)
      (loop (+ i 1))))
  (assert-true "4.2 exceeding *jit-max-guard-count* triggers tracer-reset! safely"
               (not (jit-recording?))))

;; 4.3 W^X lifecycle & machine-code buffer size bound (CWE-119 / CWE-787)
(let* ((wx-trace '(%trace-loop
                   (%pc pc_wx_check)
                   (%body ((%trace-loop-entry pc_wx_check)
                           (%add r0 1 2)
                           (%trace-loop-jump pc_wx_check)))))
       (lir-prog (trace->lir-program wx-trace))
       (mcode-bv (trace->x86-machine-code wx-trace))
       (buf (make-jit-buffer 'pc_wx_check lir-prog mcode-bv)))
  (assert-true "4.3a native JIT machine code is non-empty and <= *max-jit-buffer-size*"
               (and (bytevector? mcode-bv)
                    (> (bytevector-length mcode-bv) 0)
                    (<= (bytevector-length mcode-bv) *max-jit-buffer-size*)))
  (assert-equal "4.3b new JIT buffer starts WRITABLE (never W+X simultaneously)"
                *JIT-BUFFER-STATUS-WRITABLE*
                (jit-buffer-status buf))
  (jit-buffer-make-executable! buf)
  (assert-equal "4.3c JIT buffer transitions to EXECUTABLE (W^X)"
                *JIT-BUFFER-STATUS-EXECUTABLE*
                (jit-buffer-status buf))
  (jit-buffer-invalidate! buf)
  (assert-equal "4.3d JIT buffer invalidates cleanly"
                *JIT-BUFFER-STATUS-INVALIDATED*
                (jit-buffer-status buf)))

;;; -----------------------------------------------------------------------
;;; Group 5: Case-A vs Case-B Semantic Parity Oracle
;;; -----------------------------------------------------------------------
(display "\n--- Group 5: Case-A (Compositional) vs Case-B (Meta-Tracing JIT) Parity ---\n")

(let ((parity-cases
       (list
        (cons "5.1 literal fixnum" 42)
        (cons "5.2 negative fixnum" -17)
        (cons "5.3 boolean #t" #t)
        (cons "5.4 arithmetic & let"
              '(let ((x 10) (y 15)) (+ (* x 2) (* y 2))))
        (cons "5.5 conditional & stage-now"
              '(let ((dyn (stage-later 5)))
                 (if (stage-now (< 2 5))
                     (+ dyn (stage-now (* 6 10)))
                     0)))
        (cons "5.6 recursive factorial (fact 5)"
              '(letrec ((fact (lambda (n)
                                (if (<= n 1) 1 (* n (fact (- n 1)))))))
                 (fact (stage-later 5))))
        (cons "5.7 recursive fibonacci (fib 7)"
              '(letrec ((fib (lambda (n)
                               (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2)))))))
                 (fib (stage-later 7))))
        (cons "5.8 hot named-let loop sum(0..19)"
              '(let loop ((i 0) (s 0))
                 (if (< i 20) (loop (+ i 1) (+ s i)) s))))))
  (for-each
   (lambda (tc)
     (let* ((label (car tc))
            (expr (cdr tc))
            (case-a-val (case-a-compositional-eval expr '()))
            (case-b-val (case-b-meta-tracing-jit-eval expr '())))
       (assert-equal label case-a-val case-b-val)))
   parity-cases))

;;; -----------------------------------------------------------------------
;;; Group 6: Core ANF SSOT Bridge, Shared Frontend & call/cc Deopt (#1027)
;;; -----------------------------------------------------------------------
(display "\n--- Group 6: Case-B Core ANF SSOT & Fail-Closed Deopt (#1027) ---\n")

(let ((res-anf '(let-anf ((a (+ x 2)))
                  (if-anf (= a 12)
                          (let-call ((f (lambda (v) (* v 3))))
                            (call-anf f a))
                          (atom-value 0)))))
  (assert-equal "6.1a case-b-eval-core-anf matches eval-core-anf-value on L-Residual-ANF"
                (eval-core-anf-value res-anf '((x . 10)))
                (case-b-eval-core-anf res-anf '((x . 10)))))

(let ((r7rs-forms '((define (sum-to n acc)
                      (if (<= n 0) acc (sum-to (- n 1) (+ acc n))))
                    (sum-to 10 0))))
  (assert-equal "6.1b case-b-eval-r7rs-via-core-anf matches eval-r7rs-via-core-anf (#1025+#1026 SSOT)"
                (eval-r7rs-via-core-anf r7rs-forms (make-frontend-env 'aot-static) (make-now-dict))
                (case-b-eval-r7rs-via-core-anf r7rs-forms (make-frontend-env 'aot-static))))

(let* ((loop-with-callcc
        '(let loop ((i 0))
           (if (< i 5)
               (if (= i 2)
                   (call/cc (lambda (k) (+ 1 (k 99))))
                   (loop (+ i 1)))
               0)))
       (stats (case-b-meta-tracing-jit-eval-with-stats loop-with-callcc '())))
  (assert-equal "6.2a call/cc inside hot loop produces exact value 99"
                99 (cdr (assq 'result stats)))
  (assert-true "6.2b call/cc while trace recording triggers Fail-Closed deopt (>= 1)"
               (>= (cdr (assq 'deopt-count stats)) 1)))

(assert-report)
