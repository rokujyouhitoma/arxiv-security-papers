;;; =======================================================================
;;; Integration Test Suite: Case-A Compositional Scheme Interpreter,
;;; R7RS <environment> Integration, & .sbi v2 Warm-Start Cache
;;; Conforms to DSN-33-43 §3, §6.1, §7 & Issue #1007
;;; =======================================================================

(test-begin "Case-A Compositional Scheme Interpreter (DSN-33-43 Phase I4-2 / #1007)")

;; Install Tier-3 <lir-vm> runner and Direct Cogen Scheme rules
(case-a-install-lir-vm-runner!)
(register-case-a-cogen-spec! (make-scheme-cogen-interp-spec))

;;; -----------------------------------------------------------------------
;;; Group 1: Multi-Tier Compositional Evaluator (Tier-1 / Tier-2 / Tier-3)
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: Multi-Tier Compositional Evaluation & All-Tier Parity ---\n")

(assert-true "1.1 LIR VM runner is registered" (case-a-lir-vm-available?))

;; 1.2 Tagged value decoding parity across literals
(assert-equal "1.2a positive fixnum across all tiers"
              '(#t 42 42 42)
              (case-a-verify-all-tiers 42 '()))
(assert-equal "1.2b negative fixnum across all tiers"
              '(#t -17 -17 -17)
              (case-a-verify-all-tiers -17 '()))
(assert-equal "1.2c boolean #t across all tiers"
              '(#t #t #t #t)
              (case-a-verify-all-tiers #t '()))
(assert-equal "1.2d boolean #f across all tiers"
              '(#t #f #f #f)
              (case-a-verify-all-tiers #f '()))
(assert-equal "1.2e empty list '() across all tiers"
              '(#t () () ())
              (case-a-verify-all-tiers '(quote ()) '()))
(assert-equal "1.2f char literal across all tiers"
              '(#t #\Z #\Z #\Z)
              (case-a-verify-all-tiers #\Z '()))

;; 1.3 Arithmetic, conditionals, and stage-now folding across all tiers
(assert-equal "1.3a nested arithmetic & let across all tiers"
              '(#t 50 50 50)
              (case-a-verify-all-tiers
                '(let ((x 10) (y 15))
                   (+ (* x 2) (* y 2)))
                '()))

(assert-equal "1.3b conditional & stage-now constant folding across all tiers"
              '(#t 65 65 65)
              (case-a-verify-all-tiers
                '(let ((dyn (stage-later 5)))
                   (if (stage-now (< 2 5))
                       (+ dyn (stage-now (* 6 10)))
                       0))
                '()))

;; 1.4 Recursive letrec (factorial & fibonacci) across all tiers
(assert-equal "1.4a recursive factorial (fact 5 = 120) across all tiers"
              '(#t 120 120 120)
              (case-a-verify-all-tiers
                '(letrec ((fact (lambda (n)
                                  (if (<= n 1)
                                      1
                                      (* n (fact (- n 1)))))))
                   (fact (stage-later 5)))
                '()))

(assert-equal "1.4b recursive fibonacci (fib 7 = 13) across all tiers"
              '(#t 13 13 13)
              (case-a-verify-all-tiers
                '(letrec ((fib (lambda (n)
                                 (if (< n 2)
                                     n
                                     (+ (fib (- n 1)) (fib (- n 2)))))))
                   (fib (stage-later 7)))
                '()))

;; 1.5 Default 2-arg case-a-compositional-eval & alias parity with Now oracle
(let ((expr '(let ((a 7) (b 6)) (+ (* a b) 8))))
  (assert-equal "1.5a 2-arg case-a-compositional-eval matches Now oracle"
                (eval-with-now-oracle-opt expr '() *ctfe-default-step-limit* *ctfe-default-depth-limit*)
                (case-a-compositional-eval expr '()))
  (assert-equal "1.5b case-a-compositional-scheme-eval alias returns 50"
                50
                (case-a-compositional-scheme-eval expr '())))

;; 1.6 Tier-3b Workbench slot VM (lir-eval) parity
(assert-equal "1.6 Tier-3b lir-eval with FrameDescriptor slots"
              34
              (case-a-compositional-eval
                '(let ((a 10) (b 12))
                   (if (< a b) (+ (* a 2) (+ b 2)) 0))
                '()
                'tier3-slot))

;;; -----------------------------------------------------------------------
;;; Group 2: R7RS (scheme eval) First-Class <environment> Integration
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: R7RS First-Class <environment> & Pass 020 Macro Integration ---\n")

;; 2.1 Immutable environment protection (THREAT-1007-1)
(let ((immut-env (case-a-make-r7rs-env '((x . 10) (y . 20)) #f 'immutable-test)))
  (assert-true "2.1a case-a-r7rs-env? recognizes <environment>"
               (case-a-r7rs-env? immut-env))
  (assert-equal "2.1b immutable env evaluates pure expression across all tiers"
                '(#t 30 30 30)
                (case-a-verify-all-tiers '(+ x y) immut-env))
  (let ((err-def (case-a-compositional-eval '(define forbidden 99) immut-env 'tier2)))
    (assert-true "2.1c immutable env rejects top-level define"
                 (and (case-a-error? err-def)
                      (eq? (case-a-error-code err-def) 'immutable-environment))))
  (let ((err-syn (case-a-compositional-eval
                   '(define-syntax m (syntax-rules () ((_ a) a)))
                   immut-env
                   'tier2)))
    (assert-true "2.1d immutable env rejects define-syntax"
                 (and (case-a-error? err-syn)
                      (eq? (case-a-error-code err-syn) 'immutable-environment))))
  (let ((err-set (case-a-compositional-eval '(set! x 99) immut-env 'tier2)))
    (assert-true "2.1e immutable env rejects free set!"
                 (and (case-a-error? err-set)
                      (eq? (case-a-error-code err-set) 'immutable-environment))))
  (assert-equal "2.1f immutable env allows lexical set! inside local let"
                42
                (case-a-compositional-eval
                  '(let ((loc 1)) (set! loc 42) loc)
                  immut-env
                  'tier3-slot)))

;; 2.2 Mutable environment define / set! / define-syntax + Pass 020 expansion
(let ((mut-env (case-a-make-r7rs-env '((base . 100)) #t 'mutable-test)))
  (assert-equal "2.2a mutable env define variable"
                'delta
                (case-a-compositional-eval '(define delta 25) mut-env 'tier2))
  (assert-equal "2.2b mutable env set! variable"
                30
                (case-a-compositional-eval '(set! delta 30) mut-env 'tier2))
  (assert-equal "2.2c mutable env define function"
                'add-base
                (case-a-compositional-eval '(define (add-base k) (+ base k)) mut-env 'tier2))
  (assert-equal "2.2d mutable env function + variable across all tiers"
                '(#t 130 130 130)
                (case-a-verify-all-tiers '(add-base delta) mut-env))

  ;; Register syntax-rules macro and verify Pass 020 expansion across Tier-1/2/3
  (assert-equal "2.2e mutable env define-syntax my-swap-add"
                'my-swap-add
                (case-a-compositional-eval
                  '(define-syntax my-swap-add
                     (syntax-rules ()
                       ((_ a b) (+ (* a 10) b))))
                  mut-env
                  'tier2))
  (assert-equal "2.2f syntax-rules macro expands via Pass 020 across all tiers"
                '(#t 45 45 45)
                (case-a-verify-all-tiers '(my-swap-add 4 5) mut-env)))

;; 2.3 Parent chain shadowing in <environment>
(let* ((parent-env (case-a-make-r7rs-env '((x . 10) (y . 20)) #f 'parent))
       (child-env (case-a-make-r7rs-env '((x . 50)) '() parent-env #t 'child)))
  (assert-equal "2.3 child env shadows parent binding x=50, inherits y=20"
                '(#t 70 70 70)
                (case-a-verify-all-tiers '(+ x y) child-env)))

;;; -----------------------------------------------------------------------
;;; Group 3: .sbi v2 DAG Cache 0ms Warm-Start & Integrity Verification
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: .sbi v2 DAG Cache Warm-Start & Tamper Detection ---\n")

;; 3.1 In-memory .sbi v2 warm-start for Tier-2 (MIR) and Tier-3 (LIR)
(let* ((cache (sbi-make-warm-cache))
       (env (case-a-make-r7rs-env '((k . 7)) #t 'cache-env))
       (expr '(let ((m 6)) (+ (* m k) 8))))
  (let ((r1 (case-a-compositional-eval-cached expr env 'tier2 cache))
        (r2 (case-a-compositional-eval-cached expr env 'tier2 cache)))
    (assert-equal "3.1a Tier-2 cold run returns miss and 50"
                  'miss (car r1))
    (assert-equal "3.1b Tier-2 cold value is 50"
                  50 (cadr r1))
    (assert-equal "3.1c Tier-2 warm run returns hit (0ms frontend skip)"
                  'hit (car r2))
    (assert-equal "3.1d Tier-2 warm value matches cold value (50)"
                  50 (cadr r2)))

  (let ((r3 (case-a-compositional-eval-cached expr env 'tier3-vm cache))
        (r4 (case-a-compositional-eval-cached expr env 'tier3-vm cache))
        (st (sbi-warm-cache-stats cache)))
    (assert-equal "3.1e Tier-3 cold run returns miss and 50"
                  (list 'miss 50) (list (car r3) (cadr r3)))
    (assert-equal "3.1f Tier-3 warm run returns hit and 50"
                  (list 'hit 50) (list (car r4) (cadr r4)))
    (assert-equal "3.1g warm cache stats show 2 hits, 2 misses, 2 frontend-runs"
                  '((hits . 2) (misses . 2) (frontend-runs . 2) (invalidations . 0))
                  st))

  ;; Macro change invalidates key automatically
  (case-a-compositional-eval
    '(define-syntax inc-k (syntax-rules () ((_ z) (+ z 1))))
    env
    'tier2)
  (let ((r5 (case-a-compositional-eval-cached '(inc-k k) env 'tier3-vm cache)))
    (assert-equal "3.1h macro-expanded warm-cache cold compile evaluates to 8"
                  (list 'miss 8) (list (car r5) (cadr r5))))
  (let ((r6 (case-a-compositional-eval-cached '(inc-k k) env 'tier3-vm cache)))
    (assert-equal "3.1i macro-expanded warm-cache hit evaluates to 8"
                  (list 'hit 8) (list (car r6) (cadr r6)))))

;; 3.2 Disk-backed .sbi v2 warm cache, source modification invalidation, tamper & path checks
(let* ((cache-dir "build/tmp_case_a_sbi_cache")
       (src-file "build/tmp_case_a_src.scm"))
  (let ((p (open-output-file src-file)))
    (write '(+ 20 22) p)
    (close-output-port p))
  (let* ((disk-cache (sbi-make-warm-cache cache-dir))
         (compile-fn (lambda ()
                       (let* ((in (open-input-file src-file))
                              (e (read in)))
                         (close-input-port in)
                         (lower-residual-anf-to-lir (stage-poly-lower e '())))))
         (res1 (sbi-warm-file-load-or-compile disk-cache src-file 'lir compile-fn))
         (res2 (sbi-warm-file-load-or-compile disk-cache src-file 'lir compile-fn))
         (disk-cache-2 (sbi-make-warm-cache cache-dir))
         (res3 (sbi-warm-file-load-or-compile disk-cache-2 src-file 'lir compile-fn)))
    (assert-equal "3.2a disk file warm compile cold miss" 'miss (car res1))
    (assert-equal "3.2b disk file warm compile hit" 'hit (car res2))
    (assert-equal "3.2c fresh cache instance loads verified .sbi from disk (hit)" 'hit (car res3))
    (let ((vm-out (eval-lir-program-scheme-checked (cadr res3))))
      (assert-equal "3.2d deserialized .sbi executes on <lir-vm> = 42"
                    42 (cadr vm-out)))

    ;; Tamper 1 byte in disk .sbi and verify SHA-256 detection (THREAT-1007-4)
    (let* ((key (caddr res3))
           (sbi-path (string-append cache-dir "/" key ".sbi"))
           (orig-bv (sbi-read-file-bytes sbi-path))
           (tamper-idx (- (bytevector-length orig-bv) 1)))
      (bytevector-u8-set! orig-bv tamper-idx
                          (modulo (+ (bytevector-u8-ref orig-bv tamper-idx) 1) 256))
      (sbi-write-file-bytes sbi-path orig-bv)
      (let* ((disk-cache-3 (sbi-make-warm-cache cache-dir))
             (looked (sbi-warm-cache-lookup disk-cache-3 key 'lir))
             (st3 (sbi-warm-cache-stats disk-cache-3)))
        (assert-false "3.2e tampered .sbi rejected by SHA-256 check" looked)
        (assert-equal "3.2f invalidations counter incremented on tamper"
                      1 (cdr (assq 'invalidations st3)))))

    ;; Modify source file -> SHA-256 mismatch triggers clean recompile
    (let ((p (open-output-file src-file)))
      (write '(+ 50 50) p)
      (close-output-port p))
    (let* ((res4 (sbi-warm-file-load-or-compile disk-cache-2 src-file 'lir compile-fn))
           (vm-out4 (eval-lir-program-scheme-checked (cadr res4))))
      (assert-equal "3.2g modified source triggers cache miss" 'miss (car res4))
      (assert-equal "3.2h modified source executes new value = 100" 100 (cadr vm-out4))))

  ;; Path traversal rejection (THREAT-1007-4)
  (assert-true "3.2i path traversal in warm cache dir rejected"
               (guard (ex (else #t))
                 (sbi-make-warm-cache "../evil_dir")
                 #f)))

;;; -----------------------------------------------------------------------
;;; Group 4: Security Bounds (CWE-400 Fuel/Depth, CSP, LIR VM Traps)
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: Security Bounds & Multi-Layer Defense Verification ---\n")

(let ((inf-expr '(letrec ((loop (lambda (n) (loop (+ n 1)))))
                   (loop (stage-later 0)))))
  (let ((t1-res (case-a-compositional-eval inf-expr '() 'tier1 '((fuel . 50) (depth . 32))))
        (t2-res (case-a-compositional-eval inf-expr '() 'tier2 '((fuel . 50) (depth . 32))))
        (t3-res (case-a-compositional-eval inf-expr '() 'tier3-vm '((vm-fuel . 200)))))
    (assert-true "4.1 Tier-1 stops infinite loop on fuel/depth bound"
                 (and (case-a-error? t1-res)
                      (memq (case-a-error-code t1-res) '(ctfe-fuel-exhausted ctfe-depth-overflow))))
    (assert-true "4.2 Tier-2 stops infinite loop on fuel/depth bound"
                 (and (case-a-error? t2-res)
                      (memq (case-a-error-code t2-res) '(fuel-exhausted depth-limit-exceeded))))
    (assert-true "4.3 Tier-3 <lir-vm> traps infinite loop on vm-fuel bound"
                 (and (case-a-error? t3-res)
                      (eq? (case-a-error-code t3-res) 'lir-vm-trap)))))

;; 4.4 LIR VM NULL-page memory safety trap (CWE-119)
(let* ((null-deref-prog
        (list '%lir-program
              '(strings ())
              '(stackmaps ())
              '(%lir-functions)
              (list '%lir-main
                    '(frame-size 32)
                    '(body (%mov %tmp2 0)
                           (%load %ret %tmp2 0)
                           (%return)))))
       (vm-res (eval-lir-program-scheme-checked null-deref-prog)))
  (assert-true "4.4 <lir-vm> traps NULL page dereference"
               (and (pair? vm-res) (eq? (car vm-res) 'trap))))

;; 4.5 CSP cross-stage violation rejection (THREAT-1007-3)
(let* ((bad-env (list (cons 'host-fn (lambda (x) x))))
       (csp-res (case-a-compositional-eval '(stage-lift host-fn) bad-env 'tier2)))
  (assert-true "4.5 raw closure crossing Later boundary triggers CSP error"
               (case-a-error? csp-res)))

;;; -----------------------------------------------------------------------
;;; Group 5: Core ANF Stage-Polymorphic Evaluator SSOT & Frontend Bridge (#1026)
;;; -----------------------------------------------------------------------
(display "\n--- Group 5: Core ANF SSOT (eval-core-anf) & Frontend Integration (#1026) ---\n")

;; 5.1 Direct eval-core-anf on L-Residual-ANF forms (atom-value, if-anf, let-anf, let-call, call-anf)
(let ((res-ast '(let-anf ((a (+ x 5)))
                  (if-anf (= a 15)
                          (let-call ((fn (lambda (k) (* k 2))))
                            (call-anf fn a))
                          (atom-value 0)))))
  (assert-equal "5.1 eval-core-anf evaluates L-Residual-ANF forms directly"
                30
                (eval-core-anf-value res-ast '((x . 10)))))

;; 5.2 Multi-value %values / %call-with-values, %program & set!, and call/cc in Now dict
(assert-equal "5.2a eval-core-anf handles %values and %call-with-values"
              42
              (eval-core-anf-value
                '(%call-with-values (lambda () (%values 10 32))
                                    (lambda (a b) (+ a b)))
                '()))

(assert-equal "5.2b eval-core-anf handles %program with mutually recursive defines & set!"
              120
              (eval-core-anf-value
                '(%program
                  ((define *acc* 1)
                   (define (fact n)
                     (if (<= n 1)
                         *acc*
                         (begin
                           (set! *acc* (* *acc* n))
                           (fact (- n 1))))))
                  (fact 5))
                '()))

(assert-equal "5.2c eval-core-anf handles call/cc escape continuation"
              42
              (eval-core-anf-value
                '(call/cc (lambda (k) (+ 1 (k 42))))
                '()))

;; 5.3 End-to-end R7RS SSOT Frontend (#1025 r7rs-frontend-compile-to-core-anf) -> eval-core-anf (#1026)
(let ((forms '((define (fib n)
                 (if (< n 2)
                     n
                     (+ (fib (- n 1)) (fib (- n 2)))))
               (fib 7))))
  (assert-equal "5.3a eval-r7rs-via-core-anf evaluates R7RS forms via #1025 SSOT frontend"
                13
                (eval-r7rs-via-core-anf forms (make-frontend-env 'aot-static) (make-now-dict)))
  (let ((later-ast (eval-r7rs-via-core-anf
                     '((let ((x 10) (y 32)) (+ x y)))
                     (make-frontend-env 'aot-static)
                     (make-later-dict))))
    (assert-true "5.3b eval-r7rs-via-core-anf Later mode emits valid L-Residual-ANF"
                 (and (not (stage-csp-error? later-ast))
                      (verify-residual-anf-conformance later-ast)))
    (assert-equal "5.3c re-evaluating residual L-Residual-ANF yields 42"
                  42
                  (eval-core-anf-value later-ast '()))))

;; 5.4 CWE-835 / CWE-674 fuel & depth exhaustion guards on eval-core-anf
(let* ((spin '(letrec ((loop (lambda (n) (loop (+ n 1))))) (loop 0)))
       (fuel-err (eval-core-anf-value spin '() 25 64))
       (depth-err (eval-core-anf-value spin '() 500 8)))
  (assert-true "5.4a eval-core-anf stops on fuel exhaustion (CWE-835)"
               (and (case-a-error? fuel-err)
                    (eq? (case-a-error-code fuel-err) 'ctfe-fuel-exhausted)))
  (assert-true "5.4b eval-core-anf stops on depth overflow (CWE-674)"
               (and (case-a-error? depth-err)
                    (eq? (case-a-error-code depth-err) 'ctfe-depth-overflow))))

;; 5.5 Dynamic eval-core-anf TCO reuse, closure-capture safety & non-tail CWE-674 guard (#1033)
(let* ((tail-loop '(letrec ((loop (lambda (i acc)
                                    (if (= i 15000) acc (loop (+ i 1) (+ acc i))))))
                     (loop 0 0)))
       (cap-loop '(letrec ((loop (lambda (i fns)
                                   (if (= i 5)
                                       (list ((car fns)) ((cadr fns)) ((caddr fns)))
                                       (loop (+ i 1) (cons (lambda () i) fns))))))
                    (loop 0 '())))
       (bad-nontail '(letrec ((bad (lambda (n) (+ 1 (bad (+ n 1)))))) (bad 0))))
  (assert-equal "5.5a with-core-anf-dynamic-eval runs 15k tail loop past CTFE 10k limit"
                112492500
                (with-core-anf-dynamic-eval
                 (lambda ()
                   (stage-val-payload (eval-core-anf tail-loop '() (make-now-dict) #f 64)))))
  (assert-equal "5.5b closure-capturing tail loop preserves captured bindings"
                '(4 3 2)
                (with-core-anf-dynamic-eval
                 (lambda ()
                   (stage-val-payload (eval-core-anf cap-loop '() (make-now-dict) #f 64)))))
  (let ((nontail-err (with-core-anf-dynamic-eval
                      (lambda ()
                        (eval-core-anf-value bad-nontail '() #f 16)))))
    (assert-true "5.5c with-core-anf-dynamic-eval still enforces depth limit on non-tail recursion"
                 (and (case-a-error? nontail-err)
                      (eq? (case-a-error-code nontail-err) 'ctfe-depth-overflow)))))

(assert-report)
