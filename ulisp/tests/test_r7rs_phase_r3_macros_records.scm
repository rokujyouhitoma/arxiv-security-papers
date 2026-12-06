;;; R7RS Phase R3 Security & Hygiene Verification Suite (Issue #1036)
;;; Tests:
;;;   1. Hygienic let-syntax / letrec-syntax & internal define-syntax scoping
;;;   2. CWE-674 / CWE-400 Macro bomb expansion depth limit guard
;;;   3. CWE-843 Dynamic define-record-type disjoint RTD type safety
;;;   4. CWE-284 / CWE-706 Macro scope isolation (no outer leakage)

(define (assert-eq label expected actual)
  (if (not (equal? expected actual))
      (error (string-append "Phase R3 test failed: " label) (list 'expected expected 'actual actual))))

;; 1. Lexical hygiene & capture
(assert-eq "hygiene-when-shadowed-if"
           'now
           (let-syntax ((when (syntax-rules ()
                                ((when test stmt1 stmt2 ...)
                                 (if test (begin stmt1 stmt2 ...))))))
             (let ((if #t))
               (when if (set! if 'now))
               if)))

(assert-eq "hygiene-outer-capture"
           'outer
           (let ((x 'outer))
             (let-syntax ((m (syntax-rules () ((m) x))))
               (let ((x 'inner))
                 (m)))))

(assert-eq "letrec-syntax-my-or"
           7
           (letrec-syntax
             ((my-or (syntax-rules ()
                       ((my-or) #f)
                       ((my-or e) e)
                       ((my-or e1 e2 ...)
                        (let ((temp e1))
                          (if temp temp (my-or e2 ...)))))))
             (let ((x #f) (y 7) (temp 8) (let odd?) (if even?))
               (my-or x (let temp) (if y) y))))

(assert-eq "let-syntax-internal-define-isolation"
           1
           (let ()
             (define x 1)
             (let-syntax ()
               (define x 2)
               #f)
             x))

(assert-eq "cond-shadowed-arrow"
           'ok
           (let ((=> #f))
             (cond (#t => 'ok))))

(assert-eq "nested-hygiene-bound-id-vs-free-id"
           'ok
           (let ()
             (define-syntax foo
               (syntax-rules ()
                 ((foo bar y)
                  (define-syntax bar
                    (syntax-rules ()
                      ((bar x) 'y))))))
             (foo local-m ok)
             (local-m 123)))

;; 2. CWE-674 / CWE-400: Macro bomb terminates cleanly with guard-catchable error
(assert-eq "cwe-674-letrec-macro-bomb-halted"
           'caught-macro-bomb
           (guard (ex (else 'caught-macro-bomb))
             (letrec-syntax
               ((loop-mac (syntax-rules ()
                            ((loop-mac x) (loop-mac (x))))))
               (loop-mac 1))))

(assert-eq "cwe-674-global-macro-bomb-halted"
           'caught-global-macro-bomb
           (begin
             (define-syntax inf-mac
               (syntax-rules ()
                 ((inf-mac x) (inf-mac (+ x 1)))))
             (guard (ex (else 'caught-global-macro-bomb))
               (inf-mac 0))))

;; 3. CWE-284 / CWE-706: Scope isolation (temporary let-syntax macro must not leak outside)
(assert-eq "cwe-706-macro-scope-isolation"
           'outer-fn
           (begin
             (define (scoped-id x) 'outer-fn)
             (define inner-res
               (let-syntax ((scoped-id (syntax-rules () ((scoped-id x) 'inner-macro))))
                 (scoped-id 1)))
             (if (not (eq? inner-res 'inner-macro))
                 (error "expected inner macro result")
                 (scoped-id 1))))

;; 4. CWE-843: Disjoint RTD record type safety
(define-record-type <pare>
  (kons x y)
  pare?
  (x kar set-kar!)
  (y kdr))

(define p (kons 10 20))
(define fake-vec (vector '%rec-pare 10 20))
(define fake-rtd-vec (vector '(%ulisp-record-rtd . <pare>) 10 20))

(assert-eq "record-pred-true" #t (pare? p))
(assert-eq "record-pred-reject-pair" #f (pare? (cons 10 20)))
(assert-eq "record-pred-reject-fake-vec" #f (pare? fake-vec))
(assert-eq "record-pred-reject-forged-rtd" #f (pare? fake-rtd-vec))
(assert-eq "record-acc-x" 10 (kar p))
(assert-eq "record-acc-y" 20 (kdr p))
(set-kar! p 99)
(assert-eq "record-mut-x" 99 (kar p))
(assert-eq "cwe-843-accessor-rejects-forged-vec"
           'caught-accessor-type-error
           (guard (ex (else 'caught-accessor-type-error))
             (kar fake-rtd-vec)))
(assert-eq "cwe-843-modifier-rejects-forged-vec"
           'caught-modifier-type-error
           (guard (ex (else 'caught-modifier-type-error))
             (set-kar! fake-vec 5)))

;; Re-defining same record name must produce a strictly disjoint RTD (CWE-843)
(let ((old-p (kons 1 2)))
  (define-record-type <pare>
    (kons2 a b)
    pare2?
    (a kar2)
    (b kdr2))
  (let ((new-p (kons2 3 4)))
    (assert-eq "disjoint-rtd-old-pred-false" #f (pare? new-p))
    (assert-eq "disjoint-rtd-new-pred-false" #f (pare2? old-p))
    (assert-eq "disjoint-rtd-new-acc-rejects-old"
               'caught-disjoint-rtd
               (guard (ex (else 'caught-disjoint-rtd))
                 (kar2 old-p)))))

'PHASE-R3-SECURITY-PASS

