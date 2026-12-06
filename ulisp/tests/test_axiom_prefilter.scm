;;; =======================================================================
;;; Axiom Reference VM Differential Prefilter & CEX Cross-Check Suite
;;; Issue #1042 / Phase F5 / DSN-33-46 §4, §5.1 & DSN-33-42
;;; Covers:
;;;   1. Boundary & INT64_MAX/PRNG differential fast rejection (prefilter-reject)
;;;   2. Precondition-guided input generation (<=u, non-overlapping? heap,
;;;      seeded reproducibility CWE-330)
;;;   3. CWE-400 / CWE-835 infinite-loop candidate fuel termination
;;;   4. Phase F3 BV/CDCL counterexample VM reproduction (cex-confirmed) &
;;;      spurious CEX detection (AXIOM-INTERNAL-SPURIOUS-CEX, CWE-754)
;;;   5. Post-acceptance TCB soundness fuzzing hook & SAST rule registration
;;; =======================================================================

(test-begin "Axiom Reference VM Differential Prefilter & CEX Cross-Check (#1042)")

;;; -----------------------------------------------------------------------
;;; Group 1: Boundary & Mis-Optimization Fast Differential Rejection
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: Fast Differential Rejection on Reference VM ---\n")

;; 1.1 Buggy rewrite: (x + 1) vs (x | 1) -> fails cleanly at boundary/odd values
(let* ((orig '((%mov %rax %rdi) (%add %rax 1) (%ret)))
       (bad  '((%mov %rax %rdi) (%or  %rax 1) (%ret)))
       (res  (axiom-vm-prefilter orig bad '() 'sysv-amd64-obs 1042 16)))
  (assert-equal "1.1a buggy add1 vs or1 rejected by prefilter" 'prefilter-reject (car res))
  (assert-equal "1.1b rejection includes seed metadata" 'seed (car (cadr res))))

;; 1.2 Buggy rewrite: (x + y) vs (x ^ y) -> rejected with outs-mismatch
(let* ((orig '((%mov %rax %rdi) (%add %rax %rsi) (%ret)))
       (bad  '((%mov %rax %rdi) (%xor %rax %rsi) (%ret)))
       (res  (axiom-vm-prefilter orig bad '() 'sysv-amd64-obs 1042 16)))
  (assert-equal "1.2a buggy add vs xor rejected" 'prefilter-reject (car res))
  (assert-equal "1.2b mismatch kind is outs-mismatch" 'outs-mismatch (car (cadr (caddr res)))))

;; 1.3 ABI Callee-saved clobber (%rbx modified without restore) under sysv-amd64-obs
(let* ((orig '((%mov %rax %rdi) (%ret)))
       (bad  '((%mov %rbx 99999) (%mov %rax %rdi) (%ret)))
       (res  (axiom-vm-prefilter orig bad '() 'sysv-amd64-obs 7 8)))
  (assert-equal "1.3a callee-saved clobber rejected on VM" 'prefilter-reject (car res))
  (assert-equal "1.3b mismatch kind is callee-saved-mismatch" 'callee-saved-mismatch (car (cadr (caddr res)))))

;; 1.4 Reordered independent heap stores with (non-overlapping? %rdi %rsi) -> PASS!
(let* ((orig '((%store (%mem %rdi 0) 11)
               (%store (%mem %rsi 0) 22)
               (%load %rax (%mem %rdi 0))
               (%ret)))
       (opt  '((%store (%mem %rsi 0) 22)
               (%store (%mem %rdi 0) 11)
               (%mov %rax 11)
               (%ret)))
       (pre  '(non-overlapping? %rdi %rsi))
       (res  (axiom-vm-prefilter orig opt pre 'sysv-amd64-obs 42 12)))
  (assert-equal "1.4 reordered non-overlapping stores pass VM prefilter" 'prefilter-pass (car res)))

;;; -----------------------------------------------------------------------
;;; Group 2: Precondition-Guided Vector Generation & Determinism (CWE-330)
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: Precondition-Guided Vectors & Reproducible PRNG ---\n")

(let* ((pre '(<=u %rdi 255))
       (v1 (axiom-vm-generate-vectors pre '(%rdi) 1042 20))
       (v2 (axiom-vm-generate-vectors pre '(%rdi) 1042 20))
       (all-in-range?
        (let loop ((xs v1))
          (if (null? xs)
              #t
              (let ((val (cdr (assq '%rdi (car xs)))))
                (if (and (>= val 0) (<= val 255))
                    (loop (cdr xs))
                    #f)))))
       ;; (x & #xff) == x holds under (<=u %rdi 255), fails unconditionally!
       (orig-mask '((%mov %rax %rdi) (%and %rax 255) (%ret)))
       (opt-id    '((%mov %rax %rdi) (%ret)))
       (res-pre   (axiom-vm-prefilter orig-mask opt-id pre 'sysv-amd64-obs 1042 20))
       (res-nopre (axiom-vm-prefilter orig-mask opt-id '() 'sysv-amd64-obs 1042 20)))
  (assert-equal "2.1 deterministic PRNG produces identical vectors from same seed" v1 v2)
  (assert-equal "2.2 vector count matches requested 20" 20 (length v1))
  (assert-true  "2.3 all generated %rdi values satisfy (<=u %rdi 255)" all-in-range?)
  (assert-equal "2.4 (x & 255) == x passes prefilter when guarded by (<=u %rdi 255)" 'prefilter-pass (car res-pre))
  (assert-equal "2.5 (x & 255) == x rejected at boundaries when unguarded" 'prefilter-reject (car res-nopre)))

;;; -----------------------------------------------------------------------
;;; Group 3: Infinite Loop Fuel Cap Safety (CWE-400 / CWE-835)
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Fuel-Bounded Infinite Loop Rejection (CWE-400) ---\n")

(let* ((orig '((%mov %rax %rdi) (%ret)))
       (loop-bad '((%label L_inf) (%jump L_inf)))
       (res (axiom-vm-prefilter-with-fuel orig loop-bad '() 'sysv-amd64-obs 99 4 64 200)))
  (assert-equal "3.1 infinite loop right-hand candidate rejected safely" 'prefilter-reject (car res))
  (assert-equal "3.2 rejection kind is target-diverged" 'target-diverged (car (cadr (caddr res)))))

;;; -----------------------------------------------------------------------
;;; Group 4: Phase F3 BV/CDCL CEX VM Cross-Check & Spurious CEX Detection
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: Phase F3 CEX Reproduction & AXIOM-INTERNAL-SPURIOUS-CEX ---\n")

;; 4.1 Real counterexample from Phase F3 (xor(x, y) != x + y) confirmed on VM
(let* ((orig-add '((%mov %rax %rdi) (%add %rax %rsi) (%ret)))
       (bad-xor  '((%mov %rax %rdi) (%xor %rax %rsi) (%ret)))
       (bv-res   (axiom-bv-prove-implication
                  '()
                  '(sym-xor (sym-in %rdi) (sym-in %rsi))
                  '(sym-add (sym-in %rdi) (sym-in %rsi))
                  '() '() (cons 4096 '())))
       (chk      (axiom-vm-crosscheck-cex orig-add bad-xor bv-res 'sysv-amd64-obs 64 5000)))
  (assert-equal "4.1a bv_solver refuted xor=add" 'invalid (car bv-res))
  (assert-equal "4.1b VM crosscheck confirms BV counterexample" 'cex-confirmed (car chk)))

;; 4.2 CWE-681 64-bit counterexample ((x & 255) != x) confirmed on VM
(let* ((orig-mask '((%mov %rax %rdi) (%and %rax 255) (%ret)))
       (opt-id    '((%mov %rax %rdi) (%ret)))
       (bv-res    (axiom-bv-prove-implication
                   '()
                   '(sym-and (sym-in %rdi) 255)
                   '(sym-in %rdi)
                   '() '() (cons 4096 '())))
       (chk       (axiom-vm-crosscheck-cex orig-mask opt-id bv-res 'sysv-amd64-obs 64 5000)))
  (assert-equal "4.2a CWE-681 64-bit CEX generated" 'invalid (car bv-res))
  (assert-equal "4.2b VM crosscheck confirms CWE-681 CEX" 'cex-confirmed (car chk)))

;; 4.3 Deliberately injected spurious CEX on genuinely equivalent (x + x) vs (x << 1)
(let* ((orig-eq '((%mov %rax %rdi) (%add %rax %rdi) (%ret)))
       (opt-eq  '((%mov %rax %rdi) (%shl %rax 1) (%ret)))
       (fake-cex '(invalid (counterexample ((%rdi . 42) (%rsi . 7)))))
       (chk (axiom-vm-crosscheck-cex orig-eq opt-eq fake-cex 'sysv-amd64-obs 64 5000)))
  (assert-equal "4.3a spurious CEX flagged as cex-spurious" 'cex-spurious (car chk))
  (assert-equal "4.3b code is AXIOM-INTERNAL-SPURIOUS-CEX" 'AXIOM-INTERNAL-SPURIOUS-CEX (cadr chk)))

;;; -----------------------------------------------------------------------
;;; Group 5: Post-Acceptance TCB Soundness Fuzzing & SAST Rule Registration
;;; -----------------------------------------------------------------------
(display "\n--- Group 5: Post-Acceptance Soundness Hook & Diagnostics ---\n")

(let* ((orig '((%mov %rax %rdi) (%add %rax %rdi)))
       (opt  '((%mov %rax %rdi) (%shl %rax 1)))
       (tcb-res (axiom-equiv-verify-total 'dbl orig opt 'sysv-amd64-obs 64 #f '()))
       (fuzz-res (axiom-fuzz-check-accepted-pair orig opt '() 'sysv-amd64-obs 1042 20)))
  (assert-equal "5.1a TCB kernel accepted x+x == x<<1" 'proved (car tcb-res))
  (assert-equal "5.1b Reference VM soundness check confirmed match across 20 vectors"
                'soundness-ok (car fuzz-res))
  (assert-true  "5.2 AXIOM-INTERNAL-SPURIOUS-CEX registered in SAST table"
                (and (lookup-sast-rule 'AXIOM-INTERNAL-SPURIOUS-CEX) #t)))

(test-end)
