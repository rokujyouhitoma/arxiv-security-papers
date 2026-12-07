;;; =======================================================================
;;; Axiom 4-Stage Proof Audit Protocol Test Suite (#1059 / Phase V4-2)
;;; Covers:
;;;   1. Stage 1 (--audit-axioms): transitive lemma proof check, sorry/assume block,
;;;      external %c-call/%syscall reporting
;;;   2. Stage 2 (--fresh & --export-lean4): isolated fresh-state re-verification
;;;      defeating poisoned state + sorry-free Lean4 BitVec theorem export
;;;   3. Stage 3 (Vacuous Truth SAT & pp.all): LRAT contradiction check on
;;;      precondition + full canonical theorem dump
;;;   4. Stage 4 (Model Boundary & Audited Bundle E2E): proof-verify-equiv-file-audited
;;; =======================================================================

(test-begin "Axiom 4-Stage Proof Audit Protocol (#1059)")

;;; -----------------------------------------------------------------------
;;; Group 1: Stage 1 --audit-axioms Transitive Lemma & Assumption Auditor
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: Stage 1 Transitive Axiom & Lemma Auditor ---\n")

(let* ((orig '((%label L0) (%mov %rax %rdi) (%add %rax %rsi) (%ret)))
       (opt  '((%label R0) (%mov %rax %rdi) (%xor %rax %rsi) (%mov %r10 %rdi) (%and %r10 %rsi) (%shl %r10 1) (%add %rax %r10) (%ret)))
       (proof-valid
        '(equiv-proof
           (target-fn "valid_lemma_fn")
           (lemmas
             ((xor_add_eq (forall (x y)
                            (= (+ x y) (+ (bit-xor x y) (shl (bit-and x y) 1)))))))
           (matching-points ((L0 R0) (relation (equal-machine-state? L R))))
           (obs-spec sysv-amd64-obs)))
       (rep-ok (axiom-audit-dependencies proof-valid orig opt)))
  (assert-true  "1.1a verified 64-bit rewrite lemma passes audit" (axiom-audit-passed? rep-ok))
  (assert-equal "1.1b unproved-lemmas is empty" '() (cadr (assq 'unproved-lemmas (cdr rep-ok)))))

(let* ((orig '((%label L0) (%mov %rax %rdi) (%ret)))
       (opt  '((%label R0) (%mov %rax %rdi) (%ret)))
       (proof-bogus-lem
        '(equiv-proof
           (target-fn "bogus_lemma_fn")
           (lemmas
             ((fake_xor_is_add (forall (x y) (= (bit-xor x y) (+ x y))))))
           (matching-points ((L0 R0) (relation (equal-machine-state? L R))))
           (obs-spec sysv-amd64-obs)))
       (rep-bad (axiom-audit-dependencies proof-bogus-lem orig opt)))
  (assert-false "1.2a unproved bogus lemma rejected by audit" (axiom-audit-passed? rep-bad))
  (assert-true  "1.2b unproved-lemmas non-empty" (pair? (cadr (assq 'unproved-lemmas (cdr rep-bad))))))

(let* ((proof-sorry
        '(equiv-proof
           (target-fn "sorry_fn")
           (lemmas ((lem_sorry (sym-in %rdi) sorry)))
           (matching-points ((L0 R0) (relation (equal-machine-state? L R))))
           (obs-spec sysv-amd64-obs)))
       (rep-sorry (axiom-audit-dependencies proof-sorry '((%c-call external_helper)) '())))
  (assert-false "1.3a sorry marker rejected by --audit-axioms" (axiom-audit-passed? rep-sorry))
  (assert-true  "1.3b external %c-call recorded in external-assumptions"
                (pair? (cadr (assq 'external-assumptions (cdr rep-sorry))))))

;;; -----------------------------------------------------------------------
;;; Group 2: Stage 2 --fresh Clean-State Re-Verification & --export-lean4
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: Stage 2 Fresh Re-Verification & Lean4 Export ---\n")

(let ((orig-fn (car *axiom-bv-search-proc*))
      (orig '((%label L0) (%mov %rax %rdi) (%xor %rax %rsi) (%mov %r10 %rdi) (%and %r10 %rsi) (%shl %r10 1) (%add %rax %r10) (%ret)))
      (opt  '((%label R0) (%mov %rax %rdi) (%add %rax %rsi) (%ret)))
      (proof '(equiv-proof
                (target-fn "fresh_fn")
                (matching-points ((L0 R0) (relation (equal-machine-state? L R))))
                (obs-spec sysv-amd64-obs)))
      (bad-opt '((%label R0) (%mov %rax %rdi) (%xor %rax %rsi) (%ret))))
  ;; Poison search proc with broken dummy lambda
  (axiom-bv-set-search-proc! (lambda (nv cls max-c) (list 'unsat '((add 99999 () (1))))))
  ;; Without --fresh, poisoned proc causes verification to fail closed ('unknown -> rejected)
  ;; With axiom-verify-fresh, clean bv-search-solve is restored cleanly and proves equivalence!
  (let ((res-ok (axiom-verify-fresh 'fresh_fn orig opt 'sysv-amd64-obs 0 proof '()))
        (res-bad (axiom-verify-fresh 'bad_fn orig bad-opt 'sysv-amd64-obs 0 proof '())))
    (assert-equal "2.1a axiom-verify-fresh recovers from poisoned search state and proves equiv"
                  'proved (car res-ok))
    (assert-equal "2.1b axiom-verify-fresh still rejects unsound opt candidate"
                  'rejected (car res-bad)))
  ;; Verify outer poisoned proc was restored cleanly, then restore real orig-fn
  (axiom-bv-set-search-proc! orig-fn))

(let* ((orig '((%mov %rax %rdi) (%not %rax) (%shr %rax 1) (%add %rax %rsi) (%ret)))
       (opt  '((%mov %rax %rdi) (%xor %rax %rsi) (%ret)))
       (lean-str (proof-export-lean4-obligation 'audit_lean_test orig opt '(%rax))))
  (assert-false "2.2a Lean4 export for add/xor/shr/not contains NO sorry"
                (proof-lean4-contains-sorry? lean-str))
  (assert-true  "2.2b proof-lean4-contains-sorry? detects explicit sorry string"
                (proof-lean4-contains-sorry? "theorem t (in_rdi : BitVec 64) : in_rdi = sorry := by bv_decide\n")))

;;; -----------------------------------------------------------------------
;;; Group 3: Stage 3 Vacuous Truth SAT Check & pp.all Canonical Dump
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Stage 3 Vacuous Truth SAT & pp.all Theorem Dump ---\n")

(let ((sat1 (axiom-check-precondition-sat #t))
      (sat2 (axiom-check-precondition-sat '(= (sym-in %rdi) 42)))
      (sat3 (axiom-check-precondition-sat '(non-overlapping? %rdi %rsi)))
      (bad1 (axiom-check-precondition-sat #f))
      (bad2 (axiom-check-precondition-sat '(and (= (sym-in %rdi) 1) (= (sym-in %rdi) 2))))
      (bad3 (axiom-check-precondition-sat '(= (sym-in %rdi) (+ (sym-in %rdi) 1))))
      (bad4 (axiom-check-precondition-sat '(and (<u (sym-in %rdi) 5) (>u (sym-in %rdi) 10)))))
  (assert-true  "3.1a #t precondition is satisfiable" (car sat1))
  (assert-true  "3.1b (= %rdi 42) precondition is satisfiable" (car sat2))
  (assert-true  "3.1c (non-overlapping? %rdi %rsi) passes" (car sat3))
  (assert-false "3.2a #f precondition rejected as vacuous" (car bad1))
  (assert-false "3.2b contradictory (= %rdi 1) /\\ (= %rdi 2) rejected as vacuous" (car bad2))
  (assert-false "3.2c impossible x = x + 1 precondition rejected as vacuous" (car bad3))
  (assert-false "3.2d impossible range (<u x 5) /\\ (>u x 10) rejected as vacuous" (car bad4)))

;; Vacuous Truth blocked end-to-end inside axiom-verify-simulation even when code is buggy!
(let* ((orig '((%label L0) (%mov %rax 100) (%ret)))
       (bad-opt '((%label R0) (%mov %rax 999) (%ret)))
       (vac-proof '(equiv-proof
                     (target-fn "vacuous_trap")
                     (precondition (and (= %rdi 7) (= %rdi 8)))
                     (matching-points ((L0 R0) (relation (equal-machine-state? L R))))
                     (obs-spec sysv-amd64-obs)))
       (sim-res (axiom-verify-simulation vac-proof orig bad-opt '())))
  (assert-equal "3.3a simulation rejects vacuous precondition even on divergent code"
                'rejected (car sim-res))
  (assert-equal "3.3b rejection reason is vacuous-precondition"
                'vacuous-precondition (cadr sim-res)))

;; pp.all fully expanded theorem dump
(let* ((orig '((%label L0) (%mov %rax %rdi) (%add %rax 0) (%ret)))
       (opt  '((%label R0) (%mov %rax %rdi) (%ret)))
       (proof '(equiv-proof
                 (target-fn "dump_fn")
                 (precondition (= %rdi 10))
                 (matching-points ((L0 R0) (relation (equal-machine-state? L R))))
                 (obs-spec sysv-amd64-obs)))
       (dumped (axiom-dump-expanded-theorem 'dump_fn proof orig opt 'sysv-amd64-obs)))
  (assert-equal "3.4a dump head is theorem-pp-all" 'theorem-pp-all (car dumped))
  (assert-equal "3.4b dump records 64-bit semantics" 64 (cadr (assq 'bitwidth (cdr dumped))))
  (assert-true  "3.4c dump expands precondition register to sym-in"
                (equal? '(= (sym-in %rdi) 10) (cadr (assq 'precondition (cdr dumped)))))
  (assert-true  "3.4d dump includes orig-output and opt-output"
                (and (assq 'orig-output (cdr dumped)) (assq 'opt-output (cdr dumped)))))

;;; -----------------------------------------------------------------------
;;; Group 4: Stage 4 Model Boundary Report & File Bundle Audited E2E
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: Stage 4 Model Boundary & File Bundle Audit E2E ---\n")

(let ((mb (axiom-model-boundary-report)))
  (assert-equal "4.1a model boundary head" 'axiom-model-boundary (car mb))
  (assert-true  "4.1b lists verified-scope" (pair? (cadr (assq 'verified-scope (cdr mb)))))
  (assert-true  "4.1c lists out-of-scope-trusted-boundary"
                (pair? (cadr (assq 'out-of-scope-trusted-boundary (cdr mb)))))
  (assert-true  "4.1d lists continuous-monitoring"
                (pair? (cadr (assq 'continuous-monitoring (cdr mb))))))

(let ((valid-path "build/test_audit_valid_bundle.scm")
      (bad-path   "build/test_audit_bad_bundle.scm"))
  (let ((p1 (open-output-file valid-path)))
    (write '(equiv-bundle
              (:fn audit_e2e_ok)
              (:orig ((%mov %rax %rdi) (%add %rax 0) (%ret)))
              (:opt  ((%mov %rax %rdi) (%ret)))
              (:obs-regs (%rax)))
           p1)
    (close-output-port p1))
  (let ((p2 (open-output-file bad-path)))
    (write '(equiv-bundle
              (:fn audit_e2e_bad)
              (:orig ((%mov %rax %rdi) (%ret)))
              (:opt  ((%mov %rax %rdi) (%ret)))
              (:obs-regs (%rax))
              (:lemmas ((bogus_lem (sym-xor (sym-in %rdi) (sym-in %rsi))
                                   (sym-add (sym-in %rdi) (sym-in %rsi))))))
           p2)
    (close-output-port p2))
  (assert-true  "4.2a audited bundle E2E accepts valid bundle with all 4 stages enabled"
                (proof-verify-equiv-file-audited valid-path #f #t #t #t #t))
  (assert-false "4.2b audited bundle E2E rejects bundle with unproved lemma under --audit-axioms"
                (proof-verify-equiv-file-audited bad-path #f #t #t #f #f)))

(test-end)
