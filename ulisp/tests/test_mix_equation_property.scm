;;; =======================================================================
;;; Axiom Phase T2 SRFI 252 Property Tests for Futamura `mix` Equation (#1049)
;;; [[mix]](p, s)(d) = [[p]](s, d)
;;; Conforms to DSN-33-42 §6, §8 & DSN-33-21
;;; Covers 5 program families across 130 deterministic SRFI 252 trials:
;;;   1. Random Arithmetic & Conditional Trees (30 trials)
;;;   2. Nested `let` / `let*` & Variable Shadowing (25 trials)
;;;   3. `case` Multi-Branch Dispatch (25 trials)
;;;   4. Bounded Named `let` Loops (static & dynamic trip counts) (25 trials)
;;;   5. Bounded `letrec` Self & Mutual Recursion (25 trials)
;;;   6. Negative Mutation Verification via `test-property-expect-fail`
;;; =======================================================================

(test-begin "SRFI 252 Property Tests for Futamura mix Equation (#1049)")

(property-random-seed-set! 20261049)

(define %mix-int-gen (exact-integer-generator -10 10))
(define (%mix-small-nonneg-gen) (%property-random-range 0 6))

(define (%mix-pick vec)
  (vector-ref vec (%property-random-range 0 (- (vector-length vec) 1))))

(define (%mix-tree-contains-any? expr syms)
  (cond
    ((symbol? expr) (and (memq expr syms) #t))
    ((not (pair? expr)) #f)
    (else (or (%mix-tree-contains-any? (car expr) syms)
              (%mix-tree-contains-any? (cdr expr) syms)))))

(define (%mix-prop-check-case prog static-env dyn-env)
  (let* ((direct (mix-eval-direct prog static-env dyn-env))
         (spec (mix-specialize-and-eval prog static-env dyn-env))
         (residual (list-ref spec 0))
         (conformed? (list-ref spec 1))
         (res-val (list-ref spec 2))
         (no-stage-leak?
          (not (%mix-tree-contains-any? residual '(stage-later stage-lift stage-now)))))
    (if (and conformed? no-stage-leak? (equal? direct res-val))
        #t
        (begin
          (display "[MIX-PROP-MISMATCH] seed=") (display (property-random-seed-get)) (newline)
          (display "  prog=") (write prog) (newline)
          (display "  static-env=") (write static-env) (newline)
          (display "  dyn-env=") (write dyn-env) (newline)
          (display "  direct=") (write direct) (newline)
          (display "  residual=") (write residual) (newline)
          (display "  conformed?=") (write conformed?) (display " res-val=") (write res-val) (newline)
          #f))))

;;; -----------------------------------------------------------------------
;;; Family 1: Random Arithmetic & Conditional Expression Trees (30 trials)
;;; -----------------------------------------------------------------------
(define (%gen-arith-atom)
  (let ((k (%property-random-range 0 5)))
    (cond
      ((= k 0) 's1)
      ((= k 1) 's2)
      ((= k 2) 'd1)
      ((= k 3) 'd2)
      (else (%mix-int-gen)))))

(define (%gen-arith-expr depth)
  (if (<= depth 0)
      (%gen-arith-atom)
      (let ((choice (%property-random-range 0 4)))
        (if (= choice 4)
            (let ((cmp (%mix-pick '#(< = >)))
                  (l (%gen-arith-atom))
                  (r (%gen-arith-atom))
                  (t (%gen-arith-expr (- depth 1)))
                  (e (%gen-arith-expr (- depth 1))))
              (list 'if (list cmp l r) t e))
            (let ((op (%mix-pick '#(+ - *)))
                  (l (%gen-arith-expr (- depth 1)))
                  (r (%gen-arith-expr (- depth 1))))
              (list op l r))))))

(define (gen-arith-if-case)
  (list (%gen-arith-expr 2)
        (list (cons 's1 (%mix-int-gen)) (cons 's2 (%mix-int-gen)))
        (list (cons 'd1 (%mix-int-gen)) (cons 'd2 (%mix-int-gen)))))

;;; -----------------------------------------------------------------------
;;; Family 2: Nested `let` / `let*` & Variable Shadowing (25 trials)
;;; -----------------------------------------------------------------------
(define (gen-let-shadow-case)
  (let* ((op1 (%mix-pick '#(+ - *)))
         (op2 (%mix-pick '#(+ - *)))
         (c1 (%mix-int-gen))
         (c2 (%mix-int-gen))
         (prog
          (list 'let (list (list 't (list op1 's1 'd1))
                           (list 'u (list '+ 's2 c1)))
                (list 'let* (list (list 't (list op2 't 'd2))
                                  (list 'w (list '+ 't 'u)))
                      (list '- (list '+ 'w 's1) c2)))))
    (list prog
          (list (cons 's1 (%mix-int-gen)) (cons 's2 (%mix-int-gen)))
          (list (cons 'd1 (%mix-int-gen)) (cons 'd2 (%mix-int-gen))))))

;;; -----------------------------------------------------------------------
;;; Family 3: `case` Multi-Branch Dispatch (25 trials)
;;; -----------------------------------------------------------------------
(define (gen-case-dispatch-case)
  (let* ((static-op? (= (%property-random-range 0 1) 0))
         (op-choices '#(add sub mul fallback))
         (op-val (%mix-pick op-choices))
         (c1 (%mix-int-gen))
         (prog
          (list 'case 'op
                (list '(add) (list '+ 'd1 (list '* 's1 2)))
                (list '(sub) (list '- 'd2 's1))
                (list '(mul) (list '* (list '+ 'd1 c1) 's1))
                (list 'else (list '+ 'd1 'd2)))))
    (if static-op?
        (list prog
              (list (cons 'op op-val) (cons 's1 (%mix-int-gen)))
              (list (cons 'd1 (%mix-int-gen)) (cons 'd2 (%mix-int-gen))))
        (list prog
              (list (cons 's1 (%mix-int-gen)))
              (list (cons 'op op-val)
                    (cons 'd1 (%mix-int-gen))
                    (cons 'd2 (%mix-int-gen)))))))

;;; -----------------------------------------------------------------------
;;; Family 4: Bounded Named `let` Loops (25 trials)
;;; -----------------------------------------------------------------------
(define (gen-named-let-case)
  (let* ((static-trip? (= (%property-random-range 0 1) 0))
         (n-val (%mix-small-nonneg-gen))
         (step-k (%mix-int-gen))
         (prog
          (list 'let 'loop (list (list 'i 'n) (list 'acc 'd1))
                (list 'if '(<= i 0)
                      'acc
                      (list 'loop '(- i 1)
                            (list '+ 'acc (list '+ 'i (list '* 's1 step-k))))))))
    (if static-trip?
        (list prog
              (list (cons 'n n-val) (cons 's1 (%mix-int-gen)))
              (list (cons 'd1 (%mix-int-gen))))
        (list prog
              (list (cons 's1 (%mix-int-gen)))
              (list (cons 'n n-val) (cons 'd1 (%mix-int-gen)))))))

;;; -----------------------------------------------------------------------
;;; Family 5: Bounded `letrec` Self & Mutual Recursion (25 trials)
;;; -----------------------------------------------------------------------
(define (gen-letrec-case)
  (let* ((static-k? (= (%property-random-range 0 1) 0))
         (k-val (%mix-small-nonneg-gen))
         (mult-c (%mix-int-gen))
         (prog
          (list 'letrec
                (list (list 'even-acc
                            (list 'lambda '(n acc)
                                  (list 'if '(<= n 0)
                                        'acc
                                        (list 'odd-acc '(- n 1) (list '+ 'acc 's1)))))
                      (list 'odd-acc
                            (list 'lambda '(n acc)
                                  (list 'if '(<= n 0)
                                        (list '+ 'acc 'd1)
                                        (list 'even-acc '(- n 1) (list '+ 'acc mult-c))))))
                '(even-acc k 0))))
    (if static-k?
        (list prog
              (list (cons 'k k-val) (cons 's1 (%mix-int-gen)))
              (list (cons 'd1 (%mix-int-gen))))
        (list prog
              (list (cons 's1 (%mix-int-gen)))
              (list (cons 'k k-val) (cons 'd1 (%mix-int-gen)))))))

(define (%mix-check-tuple c)
  (%mix-prop-check-case (list-ref c 0) (list-ref c 1) (list-ref c 2)))

;;; -----------------------------------------------------------------------
;;; Run SRFI 252 Property Suites (130 Positive + 10 Negative Trials)
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: Arithmetic & Conditional Trees (30 SRFI 252 trials) ---\n")
(assert-true "1.1 mix equation holds across 30 random arith/if programs"
             (test-property "mix-eq-arith-if" %mix-check-tuple (list gen-arith-if-case) 30))

(display "\n--- Group 2: Nested let / let* & Shadowing (25 SRFI 252 trials) ---\n")
(assert-true "2.1 mix equation holds across 25 random let/let* programs"
             (test-property "mix-eq-let-shadow" %mix-check-tuple (list gen-let-shadow-case) 25))

(display "\n--- Group 3: case Multi-Branch Dispatch (25 SRFI 252 trials) ---\n")
(assert-true "3.1 mix equation holds across 25 random case programs"
             (test-property "mix-eq-case-dispatch" %mix-check-tuple (list gen-case-dispatch-case) 25))

(display "\n--- Group 4: Bounded Named let Loops (25 SRFI 252 trials) ---\n")
(assert-true "4.1 mix equation holds across 25 random named-let loops"
             (test-property "mix-eq-named-let" %mix-check-tuple (list gen-named-let-case) 25))

(display "\n--- Group 5: Bounded letrec Mutual Recursion (25 SRFI 252 trials) ---\n")
(assert-true "5.1 mix equation holds across 25 random letrec programs"
             (test-property "mix-eq-letrec" %mix-check-tuple (list gen-letrec-case) 25))

(display "\n--- Group 6: Negative Mutation Verification (test-property-expect-fail) ---\n")
(assert-true "6.1 intentionally broken specialization (+1 mutation) fails property check"
             (test-property-expect-fail
              "mix-eq-broken-mutation"
              (lambda (c)
                (let* ((prog (list-ref c 0))
                       (senv (list-ref c 1))
                       (denv (list-ref c 2))
                       (direct (mix-eval-direct prog senv denv))
                       (res-val (list-ref (mix-specialize-and-eval prog senv denv) 2)))
                  (equal? direct (+ res-val 1))))
              (list gen-arith-if-case)
              10))

(test-end)
