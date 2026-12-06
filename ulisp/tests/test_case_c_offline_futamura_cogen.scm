;;; =======================================================================
;;; Integration Test Suite: Case-C Offline Futamura PE (Tower Collapse)
;;; & Direct Cogen (--cogen) Self-Regeneration Cycle (DSN-33-43 §5 / #1009)
;;; =======================================================================

(test-begin "Case-C Offline Futamura PE & Direct Cogen Cycle (DSN-33-43 Phase I4-4 / #1009)")

(case-a-install-lir-vm-runner!)
(register-case-a-cogen-spec! (make-scheme-cogen-interp-spec))

;;; -----------------------------------------------------------------------
;;; Group 1: 1st Futamura Projection (stage-poly-lower) & Tower Collapse
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: 1st Futamura Projection & Tower Collapse Assertions ---\n")

(let* ((expr '(let ((a (+ x 3))) (* a 2)))
       (env '((x . 7)))
       (stats (case-c-offline-futamura-cogen-eval-with-stats expr env 'tagging))
       (res (cdr (assq 'result stats)))
       (anf (cdr (assq 'residual-anf stats)))
       (lir (cdr (assq 'lir-tree stats)))
       (collapsed? (cdr (assq 'tower-collapsed? stats))))
  (assert-equal "1.1a Case-C evaluates (let ((a (+ x 3))) (* a 2)) with x=7 => 20" 20 res)
  (assert-true "1.1b Tower Collapse verified (0 interpreter/stage symbols in ANF & LIR)"
               collapsed?)
  (assert-true "1.1c residual ANF contains zero stage-now/stage-later/eval-dispatch"
               (and (not (case-c-ast-contains-symbol? anf 'stage-now))
                    (not (case-c-ast-contains-symbol? anf 'stage-later))
                    (not (case-c-ast-contains-symbol? anf 'eval-dispatch))
                    (not (case-c-ast-contains-symbol? lir 'gfd-lookup-slot)))))

;; Constant folding in Now stage with Dynamic Later value
(let* ((staged-expr '(let ((dyn (stage-later 5)))
                       (if (stage-now (< 2 5))
                           (+ dyn (stage-now (* 6 10)))
                           0)))
       (stats (case-c-offline-futamura-cogen-eval-with-stats staged-expr '() 'tagging))
       (res (cdr (assq 'result stats)))
       (anf (cdr (assq 'residual-anf stats)))
       (collapsed? (cdr (assq 'tower-collapsed? stats))))
  (assert-equal "1.2a staged conditional folds Now-branch to 65" 65 res)
  (assert-true "1.2b Tower Collapse eliminates all stage-now/stage-later markers"
               (and collapsed?
                    (not (case-c-ast-contains-symbol? anf 'stage-now))
                    (not (case-c-ast-contains-symbol? anf 'stage-later)))))

;; Verify forbidden symbol detector catches synthetic uncollapsed AST
(assert-true "1.3 tower-collapse detector rejects uncollapsed eval-dispatch/assq"
             (and (not (case-c-verify-tower-collapse '(eval-dispatch (assq x env))))
                  (not (case-c-verify-tower-collapse '(stage-now (+ 1 2))))))

;;; -----------------------------------------------------------------------
;;; Group 2: 2nd Futamura Projection (Direct Cogen -> lir-eval) & Models
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: 2nd Futamura Projection (derive-cogen-compiler -> lir-eval) ---\n")

(let* ((expr '(let ((a (+ x 5)) (b (* y 4))) (+ a b)))
       (env '((x . 10) (y . 3)))
       (stats-tag (case-c-offline-futamura-cogen-eval-with-stats expr env 'tagging))
       (stats-nan (case-c-offline-futamura-cogen-eval-with-stats expr env 'nanbox)))
  (assert-true "2.1a tagging runtime-model executes 2nd projection lir-eval directly"
               (cdr (assq 'proj2-supported? stats-tag)))
  (assert-equal "2.1b tagging 1st & 2nd projection results match (= 27)"
                (cdr (assq 'proj1-result stats-tag))
                (cdr (assq 'proj2-result stats-tag)))
  (assert-equal "2.1c tagging 2nd projection evaluates to 27"
                27
                (cdr (assq 'proj2-result stats-tag)))
  (assert-true "2.1d FrameDescriptor allocates >= 2 O(1) slots"
               (>= (cdr (assq 'slot-count stats-tag)) 2))
  (assert-true "2.2a nanbox runtime-model executes 2nd projection lir-eval directly"
               (cdr (assq 'proj2-supported? stats-nan)))
  (assert-equal "2.2b nanbox 2nd projection matches tagging (= 27)"
                27
                (cdr (assq 'proj2-result stats-nan))))

;; 2.3 Staged expression through both 1st & 2nd Futamura projections
(let* ((expr2 '(let ((x (stage-later 8)))
                 (let* ((y (+ x (stage-now (* 2 3))))
                        (z (cond ((< y 10) 1) (else (+ y 10)))))
                   z)))
       (stats2 (case-c-offline-futamura-cogen-eval-with-stats expr2 '() 'tagging)))
  (assert-true "2.3a let*/cond/stage-now expression supported by 2nd projection"
               (cdr (assq 'proj2-supported? stats2)))
  (assert-equal "2.3b 1st & 2nd projection parity = 24"
                24
                (cdr (assq 'proj2-result stats2))))

;;; -----------------------------------------------------------------------
;;; Group 3: Tri-Paradigm Semantic Parity (Case-A == Case-B == Case-C)
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Case-A / Case-B / Case-C Semantic Parity ---\n")

(let ((tri-cases
       (list
        (cons "3.1 literal fixnum" 42)
        (cons "3.2 negative fixnum" -17)
        (cons "3.3 boolean #t" #t)
        (cons "3.4 arithmetic & let"
              '(let ((x 10) (y 15)) (+ (* x 2) (* y 2))))
        (cons "3.5 conditional & stage-now"
              '(let ((dyn (stage-later 5)))
                 (if (stage-now (< 2 5))
                     (+ dyn (stage-now (* 6 10)))
                     0)))
        (cons "3.6 recursive factorial (fact 5)"
              '(letrec ((fact (lambda (n)
                                (if (<= n 1) 1 (* n (fact (- n 1)))))))
                 (fact (stage-later 5))))
        (cons "3.7 recursive fibonacci (fib 7)"
              '(letrec ((fib (lambda (n)
                               (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2)))))))
                 (fib (stage-later 7))))
        (cons "3.8 named-let loop sum(0..14)"
              '(let loop ((i 0) (s 0))
                 (if (< i 15) (loop (+ i 1) (+ s i)) s))))))
  (for-each
   (lambda (tc)
     (let* ((label (car tc))
            (expr (cdr tc))
            (va (case-a-compositional-eval expr '()))
            (vb (case-b-meta-tracing-jit-eval expr '()))
            (vc (case-c-offline-futamura-cogen-eval expr '())))
       (assert-equal (string-append label " (Case-A == Case-C)") va vc)
       (assert-equal (string-append label " (Case-B == Case-C)") vb vc)))
   tri-cases))

;;; -----------------------------------------------------------------------
;;; Group 4: Security Bounds (CWE-22, CWE-400, CWE-94/95 CSP)
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: Security Bounds (CWE-22 Path, CWE-400 Depth/Fuel, CWE-94 CSP) ---\n")

;; 4.1 CWE-22 path traversal & CWE-78 shell metachar rejection
(assert-equal "4.1a cogen-validate-path accepts safe relative path"
              "workbench/scheme_interp.scm"
              (cogen-validate-path "workbench/scheme_interp.scm"))
(let ((orig-abort (car *compiler-abort-on-error*))
      (orig-suppress (car *compiler-suppress-diagnostics*)))
  (set-car! *compiler-abort-on-error* #f)
  (set-car! *compiler-suppress-diagnostics* #t)
  (assert-true "4.1b cogen-validate-output-path rejects '..' traversal (CWE-22)"
               (memq (cogen-validate-output-path "../evil_out")
                     '(suspicious-path-sequence path-traversal-attempt)))
  (assert-equal "4.1c cogen-validate-path rejects shell metachar ';' (CWE-78)"
                'unsafe-path-char
                (cogen-validate-path "foo;rm"))
  (set-car! *compiler-abort-on-error* orig-abort)
  (set-car! *compiler-suppress-diagnostics* orig-suppress))

;; 4.2 CWE-400 Direct Cogen recursion depth limit
(let ((orig-abort (car *compiler-abort-on-error*))
      (orig-suppress (car *compiler-suppress-diagnostics*))
      (deep-ast (let loop ((n 0) (e 1))
                  (if (>= n (+ *cogen-max-recursion-depth* 5))
                      e
                      (loop (+ n 1) (list '+ 1 e)))))
      (gfd (gfd-empty)))
  (set-car! *compiler-abort-on-error* #f)
  (set-car! *compiler-suppress-diagnostics* #t)
  (assert-equal "4.2 Cogen depth limit exceeded returns 'depth-limit-exceeded (CWE-400)"
                'depth-limit-exceeded
                (cogen-lower-ast deep-ast (make-scheme-cogen-interp-spec) gfd 'tagging 0))
  (set-car! *compiler-abort-on-error* orig-abort)
  (set-car! *compiler-suppress-diagnostics* orig-suppress))

;; 4.3 CWE-94/95 CSP violation rejection in Case-C
(let* ((bad-env (list (cons 'host-fn (lambda (x) x))))
       (csp-res (case-c-offline-futamura-cogen-eval '(stage-lift host-fn) bad-env)))
  (assert-true "4.3 raw closure crossing Later boundary returns Case-C CSP error (CWE-94)"
               (case-a-error? csp-res)))

;;; -----------------------------------------------------------------------
;;; Group 5: Direct Cogen CLI Source Synthesis (Self-Regeneration Cycle)
;;; -----------------------------------------------------------------------
(display "\n--- Group 5: Direct Cogen CLI Source Synthesis (2nd Projection Output) ---\n")

(let* ((peg-src "program <- expr+\nexpr <- '(' symbol expr* ')' / number / symbol\n")
       (cli-src (synthesize-compiler-cli-source peg-src (make-scheme-cogen-interp-spec) 'tagging)))
  (assert-true "5.1 synthesized CLI source is non-empty string"
               (and (string? cli-src) (> (string-length cli-src) 200)))
  (assert-true "5.2 synthesized CLI embeds runtime model 'tagging"
               (let* ((needle "(define *cogen-runtime-model* 'tagging)")
                      (nlen (string-length needle))
                      (slen (string-length cli-src)))
                 (let loop ((i 0))
                   (cond ((> (+ i nlen) slen) #f)
                         ((string=? (substring cli-src i (+ i nlen)) needle) #t)
                         (else (loop (+ i 1))))))))

(assert-report)
