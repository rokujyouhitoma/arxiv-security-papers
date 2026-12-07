;;; =======================================================================
;;; Axiom Pure-Scheme Bitvector CDCL SAT Solver & CEX Test Suite
;;; Issue #1040 / Phase F3 / DSN-33-46 §3.5, §4
;;; Covers:
;;;   1. Zero-lemma 64-bit bit-trick equivalence proofs via CDCL SAT
;;;   2. End-to-end simulation verification WITHOUT manual lemmas
;;;   3. Concrete counterexample generation, CWE-681 64-bit exactness check,
;;;      and structured (diagnostic ...) S-expression formatting
;;;   4. CWE-400 conflict budget fail-closed behavior ('unknown) & 0 external deps
;;; =======================================================================

(test-begin "Axiom Pure-Scheme BV CDCL SAT Solver & Counterexamples (#1040)")

(define (bv-str-contains? hay needle)
  (let ((hlen (string-length hay))
        (nlen (string-length needle)))
    (if (= nlen 0)
        #t
        (let loop ((i 0))
          (cond
            ((> (+ i nlen) hlen) #f)
            ((string=? (substring hay i (+ i nlen)) needle) #t)
            (else (loop (+ i 1))))))))

;;; -----------------------------------------------------------------------
;;; Group 1: Zero-Lemma 64-Bit Bit-Trick Proofs
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: Zero-Lemma 64-Bit Bitvector Equivalence Proofs ---\n")

;; 1.1 (+ x y) == (+ (bit-xor x y) (shl (bit-and x y) 1)) with NO lemmas!
(let* ((lhs '(sym-add (sym-in %rdi) (sym-in %rsi)))
       (rhs '(sym-add (sym-xor (sym-in %rdi) (sym-in %rsi))
                      (sym-shl (sym-and (sym-in %rdi) (sym-in %rsi)) 1)))
       (res (axiom-bv-prove-implication '() lhs rhs '() '() (cons 4096 '()))))
  (assert-equal "1.1 (+ x y) = xor + (and << 1) proved in exact 64-bit CDCL" 'valid (car res)))

;; 1.2 Double bitwise not, two's complement subtraction, x & ~x = 0
(let ((r1 (axiom-bv-prove-implication '() '(sym-not (sym-not (sym-in %rdi))) '(sym-in %rdi) '() '() (cons 4096 '())))
      (r2 (axiom-bv-prove-implication '() '(sym-sub (sym-in %rdi) (sym-in %rsi))
                                          '(sym-add (sym-in %rdi) (sym-add (sym-not (sym-in %rsi)) 1))
                                          '() '() (cons 4096 '())))
      (r3 (axiom-bv-prove-implication '() '(sym-and (sym-in %rdi) (sym-not (sym-in %rdi))) 0 '() '() (cons 4096 '()))))
  (assert-equal "1.2a (not (not x)) = x proved" 'valid (car r1))
  (assert-equal "1.2b x - y = x + (~y + 1) proved" 'valid (car r2))
  (assert-equal "1.2c x & ~x = 0 proved" 'valid (car r3)))

;; 1.3 Signed negative bit test: (<s x 0) <=> (!= (shr x 63) 0)
(let ((res (axiom-bv-check-formula
            '()
            '(<=> (<s (sym-in %rdi) 0) (!= (shr (sym-in %rdi) 63) 0)))))
  (assert-equal "1.3 (<s x 0) <=> (!= (shr x 63) 0) proved in 64-bit" 'valid (car res)))

;; 1.4 Conditional ite + assumption implication
(let ((res (axiom-bv-check-formula
            '((= (sym-in %rdi) (sym-in %rsi)))
            '(= (+ (sym-in %rdi) 5) (ite (= (sym-in %rdi) 0) 5 (+ (sym-in %rsi) 5))))))
  (assert-equal "1.4 conditional ite under equality assumption proved" 'valid (car res)))

;;; -----------------------------------------------------------------------
;;; Group 2: End-to-End Simulation Without Manual Lemmas
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: End-to-End Simulation Closed by BV Solver (No Lemmas) ---\n")

(let* ((orig '((%label L_e)
               (%mov %rax %rdi)
               (%add %rax %rsi)
               (%ret)))
       (opt  '((%label R_e)
               (%mov %rax %rdi)
               (%xor %rax %rsi)
               (%mov %r10 %rdi)
               (%and %r10 %rsi)
               (%shl %r10 1)
               (%add %rax %r10)
               (%ret)))
       (proof-no-lem
        '(equiv-proof
           (target-fn "bv_auto_xor_add")
           (matching-points
             ((L_e R_e) (relation (equal-machine-state? L R))))
           (obs-spec sysv-amd64-obs)))
       (res (axiom-verify-simulation proof-no-lem orig opt '())))
  (assert-equal "2.1a simulation closed automatically via bv_solver with zero lemmas" 'proved (car res))
  (assert-true  "2.1b genuine *proof-seal-cap* issued" (eq? (cadr res) *proof-seal-cap*)))

;;; -----------------------------------------------------------------------
;;; Group 3: Concrete Counterexamples, CWE-681 Exactness & (diagnostic ...)
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Concrete Counterexamples, CWE-681 & Diagnostic Output ---\n")

;; 3.1 Buggy rewrite: xor(x, y) != x + y -> returns concrete counterexample model verified at 64-bit
(let* ((lhs '(sym-xor (sym-in %rdi) (sym-in %rsi)))
       (rhs '(sym-add (sym-in %rdi) (sym-in %rsi)))
       (res (axiom-bv-prove-implication '() lhs rhs '() '() (cons 4096 '()))))
  (assert-equal "3.1a buggy xor=add refuted as invalid" 'invalid (car res))
  (assert-equal "3.1b counterexample wrapper present" 'counterexample (car (cadr res)))
  (let* ((cex-model (cadr (cadr res)))
         (m-sym (map (lambda (p) (cons (list 'sym-in (car p)) (cdr p))) cex-model))
         (vL (%bv-eval-u64 lhs m-sym))
         (vR (%bv-eval-u64 rhs m-sym)))
    (assert-true "3.1c counterexample binds non-empty registers" (pair? cex-model))
    (assert-false "3.1d concrete 64-bit evaluation confirms LHS != RHS" (= vL vR))))

;; 3.2 CWE-681 Staged-Width Soundness: (x & #xff) == x is TRUE at 8-bit, FALSE at 64-bit!
(let* ((lhs '(sym-and (sym-in %rdi) 255))
       (rhs '(sym-in %rdi))
       (res (axiom-bv-prove-implication '() lhs rhs '() '() (cons 4096 '()))))
  (assert-equal "3.2a (x & 0xff) = x MUST NOT be fooled by 8-bit UNSAT (CWE-681)" 'invalid (car res))
  (let* ((cex-model (cadr (cadr res)))
         (rdi-val (cdr (assoc '%rdi cex-model))))
    (assert-true "3.2b counterexample assigns value >= 256 in 64-bit" (>= rdi-val 256))))

;; 3.3 Structured (diagnostic ...) S-expression emission
(let ((prev-mode (diagnostic-format-mode))
      (prev-list (diagnostic-collected-list)))
  (set-diagnostic-format-mode! 'sexpr)
  (proof-format-bv-counterexample-diagnostic!
   'buggy_fn
   '(L_loop_head R_loop_head)
   '((%rdi . 1) (%rsi . 1)))
  (let ((last-d (car (diagnostic-collected-list))))
    (assert-true "3.3a AXIOM-EQUIV-CEX diagnostic recorded" (diagnostic? last-d))
    (assert-equal "3.3b diagnostic code is AXIOM-EQUIV-CEX" 'AXIOM-EQUIV-CEX (diagnostic-code last-d))
    (assert-equal "3.3c ast-path contains matching point pair"
                  '(equiv (L_loop_head R_loop_head))
                  (diagnostic-ast-path last-d))
    (assert-equal "3.3d fix-hint contains concrete counterexample"
                  '(counterexample ((%rdi . 1) (%rsi . 1)))
                  (diagnostic-fix-hint last-d)))
  (set-diagnostic-format-mode! prev-mode))

;;; -----------------------------------------------------------------------
;;; Group 4: CWE-400 Fail-Closed Budget Limit
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: Conflict Budget Fail-Closed Verification (CWE-400) ---\n")

(let ((saved (axiom-bv-max-conflicts)))
  (axiom-bv-set-max-conflicts! 1)
  (let ((res (axiom-bv-check-formula
              '()
              '(= (+ (sym-mul (sym-in %rdi) (sym-in %rsi)) 1)
                  (+ (sym-mul (sym-in %rdi) (sym-in %rsi)) 2)))))
    (assert-false "4.1a conflict budget 1 never falsely returns valid" (eq? (car res) 'valid)))
  (let ((res2 (axiom-bv-check-formula
               '()
               '(= (sym-mul (sym-in %rdi) (sym-in %rsi))
                   (sym-mul (sym-in %rdi) (sym-in %rdx))))))
    (assert-true "4.1b non-trivial formula hits conflict cap cleanly with 'unknown or 'invalid"
                 (not (eq? (car res2) 'valid))))
  (axiom-bv-set-max-conflicts! saved)
  (assert-equal "4.2 default max conflicts restored" saved (axiom-bv-max-conflicts)))

;;; -----------------------------------------------------------------------
;;; Group 5: Minimal-TCB LRAT Verification, Tamper Rejection & Fake UNSAT Guard
;;; -----------------------------------------------------------------------
(display "\n--- Group 5: LRAT Proof Checking & Tampered Certificate Rejection (#1058) ---\n")

;; 5.1 Positive LRAT proofs: unit chain, RUP resolution, valid RAT, and bv-search-solve UNSAT
;; Variables: v1 -> pos=2, neg=3; v2 -> pos=4, neg=5; v3 -> pos=6, neg=7
(let* ((cnf-pigeon '((2 4) (3 4) (2 5) (3 5)))
       (proof-rup '((add 5 (4) (1 2))
                    (add 6 (5) (3 4))
                    (add 7 ()  (5 6)))))
  (assert-true "5.1a valid multi-step RUP LRAT proof accepted"
               (lrat-verify-unsat 2 cnf-pigeon proof-rup)))

;; RAT step check: formula ((2 4) (3 4) (5)), add (2) via RAT witness (-2 1), then derive () via (3 4 2)
(let* ((cnf-rat '((2 4) (3 4) (5)))
       (proof-rat '((add 4 (2) (-2 1))
                    (add 5 ()  (3 4 2)))))
  (assert-true "5.1b valid RAT LRAT step with negative hint ID accepted"
               (lrat-verify-unsat 2 cnf-rat proof-rat)))

;; Direct bv-search-solve -> UNSAT certificate must pass lrat-verify-unsat
(let* ((cnf-unsat '((2 4) (3 4) (2 5) (3 5)))
       (sres (bv-search-solve 2 cnf-unsat 1024)))
  (assert-equal "5.1c bv-search-solve returns unsat with certificate" 'unsat (car sres))
  (assert-true  "5.1d emitted certificate is non-empty LRAT trace" (pair? (cadr sres)))
  (assert-true  "5.1e lrat-verify-unsat verifies bv-search-solve certificate"
                (lrat-verify-unsat 2 cnf-unsat (cadr sres))))

;; Harder UNSAT needing level-1 branching & 1-UIP learned clauses (v1..v3):
;; (v1 v2), (~v1 v2), (v1 ~v2), (~v1 ~v2 v3), (~v1 ~v2 ~v3) ->Wait: use 3-var pure conflict at dlevel >= 1
(let* ((cnf-3 '((2 4 6) (2 4 7) (2 5 6) (2 5 7)
                (3 4 6) (3 4 7) (3 5 6) (3 5 7)))
       (sres (bv-search-solve 3 cnf-3 1024)))
  (assert-equal "5.1f 3-var full unsatisfiable CNF solved as unsat" 'unsat (car sres))
  (assert-true  "5.1g multi-branch 1-UIP LRAT trace passes lrat-verify-unsat"
                (lrat-verify-unsat 3 cnf-3 (cadr sres))))

;; 5.2 Tampered / Forged LRAT Certificate 100% Rejection
(let ((cnf '((2 4) (3 4) (2 5) (3 5))))
  (assert-false "5.2a empty LRAT proof rejected"
                (lrat-verify-unsat 2 cnf '()))
  (assert-false "5.2b valid add step missing empty clause rejected"
                (lrat-verify-unsat 2 cnf '((add 5 (4) (1 2)))))
  (assert-false "5.2c wrong hint clause ID rejected"
                (lrat-verify-unsat 2 cnf '((add 5 (4) (1 3))
                                           (add 6 () (5)))))
  (assert-false "5.2d deleted clause ID referenced in hint rejected"
                (lrat-verify-unsat 2 cnf '((del (1))
                                           (add 5 (4) (1 2))
                                           (add 6 () (5)))))
  (assert-false "5.2e non-unit hint (2+ unassigned lits) rejected"
                (lrat-verify-unsat 2 cnf '((add 5 () (1 4)))))
  (assert-false "5.2f non-monotonic / overwrite clause ID rejected"
                (lrat-verify-unsat 2 cnf '((add 4 () (1 2 3 4)))))
  (assert-false "5.2g out-of-range variable literal rejected"
                (lrat-verify-unsat 2 cnf '((add 5 (99) (1))
                                           (add 6 () (5)))))
  (let ((saved-steps (lrat-max-steps)))
    (lrat-set-max-steps! 1)
    (assert-false "5.2h LRAT step budget exceeded rejected (CWE-400)"
                  (lrat-verify-unsat 2 cnf '((add 5 (4) (1 2))
                                             (add 6 (5) (3 4))
                                             (add 7 () (5 6)))))
    (lrat-set-max-steps! saved-steps))
  ;; Missing active RAT witness for ~pivot (neg(2) = 3 appears in clauses 2 & 4, only -2 provided)
  (assert-false "5.2i RAT step missing active ~pivot witness rejected"
                (lrat-verify-unsat 2 cnf '((add 5 (2) (-2 1))
                                           (add 6 () (5))))))

;; 5.3 Simulated Buggy Solver (Fake UNSAT) Must Fail-Closed in bv_solver TCB Bridge
(let ((orig-fn (car *axiom-bv-search-proc*)))
  (axiom-bv-set-search-proc!
   (lambda (nv cls max-c)
     ;; Buggy / adversarial untrusted solver claims UNSAT with a forged empty proof!
     (list 'unsat '((add 99999 () (1))))))
  (let ((res (axiom-bv-check-formula
              '()
              '(= (sym-xor (sym-in %rdi) (sym-in %rsi))
                  (sym-add (sym-in %rdi) (sym-in %rsi))))))
    (assert-equal "5.3a fake UNSAT from buggy search proc MUST NOT return valid" 'unknown (car res))
    (assert-equal "5.3b failure reason identifies lrat-verification-failed"
                  'lrat-verification-failed (car (cadr res))))
  (axiom-bv-reset-search-proc!)
  (assert-true "5.3c original bv-search-solve restored" (eq? (car *axiom-bv-search-proc*) orig-fn))
  ;; Confirm restored verifier still proves real 64-bit theorem
  (let ((res-ok (axiom-bv-check-formula
                 '()
                 '(= (sym-add (sym-in %rdi) (sym-in %rsi))
                     (sym-add (sym-xor (sym-in %rdi) (sym-in %rsi))
                              (sym-shl (sym-and (sym-in %rdi) (sym-in %rsi)) 1))))))
    (assert-equal "5.3d restored LRAT-verified solver proves 64-bit theorem as valid" 'valid (car res-ok))))

(test-end)
