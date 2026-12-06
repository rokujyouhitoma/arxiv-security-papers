;;; =======================================================================
;;; Integration Test Suite: Quadruple Futamura Oracle (Now/Case-A/B/C),
;;; Tower Collapse Syntax Elimination, & Metamorphic Equivalence Tests
;;; Conforms to DSN-33-43 §6.1, §6.2 & Issue #1010
;;; =======================================================================

(test-begin "Quadruple Futamura Oracle & Metamorphic Verification (DSN-33-43 Phase I4-5 / #1010)")

(case-a-install-lir-vm-runner!)
(register-case-a-cogen-spec! (make-scheme-cogen-interp-spec))

;;; -----------------------------------------------------------------------
;;; Group 1: Quadruple Differential Oracle (Now == Case-A == Case-B == Case-C)
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: Quadruple Differential Oracle (Now / Case-A / Case-B / Case-C) ---\n")

(let ((oracle-suite
       (list
        (list "1.1 positive fixnum" 42 '() 42)
        (list "1.2 negative fixnum" -17 '() -17)
        (list "1.3 boolean #t" #t '() #t)
        (list "1.4 boolean #f" #f '() #f)
        (list "1.5 nested arithmetic & let"
              '(let ((x 10) (y 15)) (+ (* x 2) (* y 2)))
              '() 50)
        (list "1.6 let* & cond sequential bindings"
              '(let* ((a 4) (b (+ a 6)))
                 (cond ((< b 5) 0)
                       ((= b 10) (* b 3))
                       (else 99)))
              '() 30)
        (list "1.7 stage-now / stage-later conditional folding"
              '(let ((dyn (stage-later 5)))
                 (if (stage-now (< 2 5))
                     (+ dyn (stage-now (* 6 10)))
                     0))
              '() 65)
        (list "1.8 env variable binding across all 4 engines"
              '(let ((a (+ x 3))) (* a 2))
              '((x . 7)) 20)
        (list "1.9 recursive factorial (fact 5 = 120)"
              '(letrec ((fact (lambda (n)
                                (if (<= n 1) 1 (* n (fact (- n 1)))))))
                 (fact (stage-later 5)))
              '() 120)
        (list "1.10 recursive fibonacci (fib 7 = 13)"
              '(letrec ((fib (lambda (n)
                               (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2)))))))
                 (fib (stage-later 7)))
              '() 13)
        (list "1.11 hot named-let loop sum(0..19) = 190"
              '(let loop ((i 0) (s 0))
                 (if (< i 20) (loop (+ i 1) (+ s i)) s))
              '() 190))))
  (for-each
   (lambda (tc)
     (let* ((label (car tc))
            (expr (cadr tc))
            (env (caddr tc))
            (expected (cadddr tc))
            (ores (run-quadruple-futamura-oracle expr env)))
       (assert-true (string-append label " [all-eq?]") (car ores))
       (assert-equal (string-append label " [Now]") expected (cadr ores))
       (assert-equal (string-append label " [Case-A]") expected (caddr ores))
       (assert-equal (string-append label " [Case-B]") expected (cadddr ores))
       (assert-equal (string-append label " [Case-C]") expected (car (cddddr ores)))))
   oracle-suite))

;;; -----------------------------------------------------------------------
;;; Group 2: Tower Collapse Syntax Elimination (Case-B & Case-C)
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: Tower Collapse Syntax Elimination Assertions ---\n")

(define *test-tower-forbidden-syms*
  '(eval-dispatch assq gfd-lookup-slot PUSH-CONST LOAD-VAR stage-now stage-later stage-lift %merge))

(define (assert-zero-forbidden-symbols label tree)
  (for-each
   (lambda (sym)
     (assert-true (string-append label " contains zero '" (symbol->string sym))
                  (not (case-c-ast-contains-symbol? tree sym))))
   *test-tower-forbidden-syms*))

;; 2.1 Case-B optimized JIT trace has zero interpreter dispatch / %merge / stage symbols
(let* ((hot-loop '(let loop ((i 0) (acc 0))
                    (if (< i 12) (loop (+ i 1) (+ acc i)) acc)))
       (b-stats (case-b-meta-tracing-jit-eval-with-stats hot-loop '()))
       (opt-traces (cdr (assq 'optimized-traces b-stats))))
  (assert-equal "2.1a Case-B hot loop result = 66" 66 (cdr (assq 'result b-stats)))
  (assert-true "2.1b Case-B produced >= 1 optimized trace" (>= (length opt-traces) 1))
  (assert-zero-forbidden-symbols "2.1c Case-B optimized trace" (cdar opt-traces)))

;; 2.2 Case-C residual ANF (1st proj.) and LIR tree (2nd proj.) have zero forbidden symbols
(let* ((staged-prog '(let ((a (+ (stage-later x) (stage-now (* 2 4)))))
                       (if (stage-now (= 1 1))
                           (* a 3)
                           0)))
       (c-stats (case-c-offline-futamura-cogen-eval-with-stats staged-prog '((x . 5)) 'tagging))
       (anf (cdr (assq 'residual-anf c-stats)))
       (lir (cdr (assq 'lir-tree c-stats))))
  (assert-equal "2.2a Case-C staged program result = 39" 39 (cdr (assq 'result c-stats)))
  (assert-true "2.2b Case-C tower-collapsed? flag is #t" (cdr (assq 'tower-collapsed? c-stats)))
  (assert-true "2.2c Case-C 2nd projection lir-eval matches = 39"
               (and (cdr (assq 'proj2-supported? c-stats))
                    (= 39 (cdr (assq 'proj2-result c-stats)))))
  (assert-zero-forbidden-symbols "2.2d Case-C residual ANF" anf)
  (assert-zero-forbidden-symbols "2.2e Case-C LIR tree" lir))

;;; -----------------------------------------------------------------------
;;; Group 3: Metamorphic Equivalence Transformations (T1, T2, T3 & Composed)
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Metamorphic Equivalence & Perturbation Verification ---\n")

(define (meta-t1-arith-identity e)
  ;; (+ (* e 1) 0)
  (list '+ (list '* e 1) 0))

(define (meta-t2-redundant-let e)
  ;; (let ((__mtmp 0)) (+ e __mtmp))
  (list 'let '((__mtmp 0)) (list '+ e '__mtmp)))

(define (meta-t3-dead-branch e)
  ;; (if (stage-now (< 1 2)) (if #f 99999 e) 0)
  (list 'if '(stage-now (< 1 2)) (list 'if #f 99999 e) 0))

(define (meta-t-composed e)
  (meta-t3-dead-branch (meta-t2-redundant-let (meta-t1-arith-identity e))))

(let ((base-programs
       (list
        (list "3.1 constant arithmetic" '(+ 12 (* 3 4)) '())
        (list "3.2 bound let expression" '(let ((a (+ x 5))) (* a 3)) '((x . 4)))
        (list "3.3 staged conditional"
              '(let ((k (stage-later 6))) (if (stage-now (< 3 9)) (+ k 10) 0))
              '())
        (list "3.4 recursive fact(5)"
              '(letrec ((fact (lambda (n)
                                (if (<= n 1) 1 (* n (fact (- n 1)))))))
                 (fact (stage-later 5)))
              '())
        (list "3.5 hot loop sum(0..9)"
              '(let loop ((i 0) (s 0)) (if (< i 10) (loop (+ i 1) (+ s i)) s))
              '()))))
  (for-each
   (lambda (tc)
     (let* ((label (car tc))
            (orig (cadr tc))
            (env (caddr tc))
            (o-base (run-quadruple-futamura-oracle orig env))
            (expected (cadr o-base))
            (p-t1 (meta-t1-arith-identity orig))
            (p-t2 (meta-t2-redundant-let orig))
            (p-t3 (meta-t3-dead-branch orig))
            (p-all (meta-t-composed orig))
            (o-t1 (run-quadruple-futamura-oracle p-t1 env))
            (o-t2 (run-quadruple-futamura-oracle p-t2 env))
            (o-t3 (run-quadruple-futamura-oracle p-t3 env))
            (o-all (run-quadruple-futamura-oracle p-all env))
            (c-all (case-c-offline-futamura-cogen-eval-with-stats p-all env 'tagging)))
       (assert-true (string-append label " [base all-eq?]") (car o-base))
       (assert-true (string-append label " [T1 arith-id all-eq? & value]")
                    (and (car o-t1) (equal? (cadr o-t1) expected)))
       (assert-true (string-append label " [T2 redundant-let all-eq? & value]")
                    (and (car o-t2) (equal? (cadr o-t2) expected)))
       (assert-true (string-append label " [T3 dead-branch all-eq? & value]")
                    (and (car o-t3) (equal? (cadr o-t3) expected)))
       (assert-true (string-append label " [T3oT2oT1 composed all-eq? & value]")
                    (and (car o-all) (equal? (cadr o-all) expected)))
       (assert-true (string-append label " [composed Case-C Tower Collapse & dead 99999 eliminated]")
                    (and (cdr (assq 'tower-collapsed? c-all))
                         (not (case-c-ast-contains-symbol? (cdr (assq 'residual-anf c-all)) 'stage-now))))))
   base-programs))

;;; -----------------------------------------------------------------------
;;; Group 4: Unified 1st/2nd/3rd Futamura Projections & 5-Way Equivalence (#1026)
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: 5-Way Equivalence (Direct / 1st / 2nd / 3rd Futamura / AOT LIR) (#1026) ---\n")

(let ((five-way-suite
       (list
        (list "4.1 literal fixnum" 42 '() 42)
        (list "4.2 nested arithmetic & let" '(let ((x 10) (y 15)) (+ (* x 2) (* y 2))) '() 50)
        (list "4.3 staged constant folding & conditional"
              '(let ((dyn (stage-later 5)))
                 (if (stage-now (< 2 5))
                     (+ dyn (stage-now (* 6 10)))
                     0))
              '() 65)
        (list "4.4 env variable binding" '(let ((a (+ x 3))) (* a 2)) '((x . 7)) 20)
        (list "4.5 recursive factorial (fact 5 = 120)"
              '(letrec ((fact (lambda (n)
                                (if (<= n 1) 1 (* n (fact (- n 1)))))))
                 (fact (stage-later 5)))
              '() 120))))
  (for-each
   (lambda (tc)
     (let* ((label (car tc))
            (expr (cadr tc))
            (env (caddr tc))
            (expected (cadddr tc))
            (res5 (verify-core-anf-five-way-equivalence expr env))
            (p1-ast (futamura-first-projection expr env)))
       (assert-true (string-append label " [5-way all-eq?]") (car res5))
       (assert-equal (string-append label " [Direct Eval]") expected (list-ref res5 1))
       (assert-equal (string-append label " [1st Projection]") expected (list-ref res5 2))
       (assert-equal (string-append label " [2nd Projection]") expected (list-ref res5 3))
       (assert-equal (string-append label " [3rd Projection]") expected (list-ref res5 4))
       (assert-equal (string-append label " [AOT/LIR]") expected (list-ref res5 5))
       (assert-true (string-append label " [1st Projection residual conforms to L-Residual-ANF]")
                    (and (not (stage-csp-error? p1-ast))
                         (verify-residual-anf-conformance p1-ast)))))
   five-way-suite))

(let* ((spec (make-scheme-cogen-interp-spec))
       (comp2 (futamura-second-projection spec 'tagging))
       (comp3 ((futamura-third-projection 'tagging) spec))
       (staged '(let ((x 12)) (+ (stage-now (* 2 3)) x)))
       (lir2 (comp2 staged (gfd-empty)))
       (lir3 (comp3 staged (gfd-empty))))
  (assert-equal "4.6 2nd and 3rd Futamura projections synthesize identical LIR"
                lir2 lir3)
  (assert-equal "4.7 LIR from 2nd/3rd Futamura projection evaluates to 18"
                18 (lir-eval lir2 (make-vector 1 #f))))

(assert-report)
