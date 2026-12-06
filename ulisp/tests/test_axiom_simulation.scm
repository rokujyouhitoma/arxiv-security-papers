;;; =======================================================================
;;; Axiom Multi-Matching-Point & Guarded Speculative Fallback Suite
;;; Issue #1039 / Phase F2 / DSN-33-46 §3.3, §3.4
;;; Covers:
;;;   1. ICU-style register promotion + guarded speculative fallback
;;;      (L_reload_point <-> R_fallback) verification PASS
;;;   2. Multi-loop sequential Matching Points verification PASS
;;;   3. Precondition (non-overlapping? ...) -> Read-over-Write store reorder PASS
;;;   4. Rejections: fallback state corruption, CWE-835 uncut loop cycle,
;;;      CWE-754 missing/unmatched fallback branch, CWE-20 malformed schema,
;;;      CWE-807 forged seal
;;; =======================================================================

(test-begin "Axiom Multi-Matching-Points & Guarded Fallback Simulation (#1039)")

;;; -----------------------------------------------------------------------
;;; Group 1: ICU-Style Register Promotion + Guarded Speculative Fallback
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: ICU Speculative Register Promotion + Guarded Fallback ---\n")

(let* ((orig-loop
        '((%label L_entry)
          (%mov %rax 0)
          (%label L_loop_head)
          (%cmp %rcx 0)
          (%jump-cond je L_exit)
          (%label L_reload_point)
          (%load %r8 %rsp -8)
          (%add %rax %r8)
          (%sub %rcx 1)
          (%jump L_loop_head)
          (%label L_exit)
          (%ret)))
       (opt-loop
        '((%label R_entry)
          (%mov %rax 0)
          (%load %r8 %rsp -8)
          (%label R_loop_head)
          (%cmp %rcx 0)
          (%jump-cond je R_exit)
          (%load %r10 %rsp -8)
          (%cmp %r8 %r10)
          (%jump-cond jne R_fallback)
          (%add %rax %r8)
          (%sub %rcx 1)
          (%jump R_loop_head)
          (%label R_fallback)
          (%load %r8 %rsp -8)
          (%add %rax %r8)
          (%sub %rcx 1)
          (%jump R_loop_head)
          (%label R_exit)
          (%ret)))
       (proof-v2
        '(equiv-proof
           (target-fn "icu_utf16_cached_reload")
           (precondition (and (non-overlapping? %rdi %rsi %rdx)
                              (aligned? %rsp 16)))
           (matching-points
             ((L_entry R_entry)
              (relation (equal-machine-state? L R)))
             ((L_loop_head R_loop_head)
              (relation (and (= L.%rax R.%rax)
                             (= L.%rcx R.%rcx)
                             (= R.%r8 (load64 L.mem (%mem %rsp -8)))
                             (mem-eq-outside-scratch? L.mem R.mem))))
             ((L_reload_point R_fallback)
              (relation (and (= L.%rax R.%rax)
                             (= L.%rcx R.%rcx)
                             (mem-eq-outside-scratch? L.mem R.mem))))
             ((L_exit R_exit)
              (relation (and (= L.%rax R.%rax)
                             (mem-eq-outside-scratch? L.mem R.mem)))))
           (obs-spec sysv-amd64-obs)))
       (sim-res (axiom-verify-simulation proof-v2 orig-loop opt-loop '()))
       (tot-res (axiom-equiv-verify-total 'icu_utf16_cached_reload orig-loop opt-loop 'sysv-amd64-obs 64 proof-v2 '())))
  (assert-equal "1.1a ICU guarded fallback simulation proved" 'proved (car sim-res))
  (assert-true  "1.1b genuine *proof-seal-cap* emitted" (eq? (cadr sim-res) *proof-seal-cap*))
  (assert-true  "1.1c sealed with :simulation-equiv"
                (proof-seal-has-attr? (list-ref sim-res 3) ':simulation-equiv))
  (assert-equal "1.2 TotalEquiv accepts equiv-proof v2 loop witness" 'proved (car tot-res)))

;; 1.3 Fallback handoff into unoptimized loop using (equal-machine-state? L R) at unoptimized loop
(let* ((orig-fb2
        '((%label L_loop)
          (%cmp %rcx 0)
          (%jump-cond je L_exit)
          (%label L_reload_point)
          (%load %r10 %rsp -8)
          (%add %rax %r10)
          (%sub %rcx 1)
          (%jump L_loop)
          (%label L_exit) (%ret)))
       (opt-fb2
        '((%label R_loop)
          (%cmp %rcx 0)
          (%jump-cond je R_exit)
          (%load %r10 %rsp -8)
          (%cmp %r8 %r10)
          (%jump-cond jne R_fallback)
          (%add %rax %r8)
          (%sub %rcx 1)
          (%jump R_loop)
          (%label R_fallback)
          (%load %r10 %rsp -8)
          (%add %rax %r10)
          (%sub %rcx 1)
          (%jump R_unopt_loop)
          (%label R_unopt_loop)
          (%cmp %rcx 0)
          (%jump-cond je R_exit)
          (%load %r10 %rsp -8)
          (%add %rax %r10)
          (%sub %rcx 1)
          (%jump R_unopt_loop)
          (%label R_exit) (%ret)))
       (proof-fb2
        '(equiv-proof
           (target-fn "icu_equal_machine_state_fb")
           (matching-points
             ((L_loop R_loop)
              (relation (and (= L.%rax R.%rax)
                             (= L.%rcx R.%rcx)
                             (= R.%r8 (load64 L.mem (%mem %rsp -8)))
                             (mem-eq-outside-scratch? L.mem R.mem))))
             ((L_reload_point R_fallback)
              (relation (and (= L.%rax R.%rax)
                             (= L.%rcx R.%rcx)
                             (mem-eq-outside-scratch? L.mem R.mem))))
             ((L_loop R_unopt_loop)
              (relation (equal-machine-state? L R)))
             ((L_exit R_exit)
              (relation (and (= L.%rax R.%rax) (mem-eq-outside-scratch? L.mem R.mem)))))
           (obs-spec sysv-amd64-obs)))
       (res (axiom-verify-simulation proof-fb2 orig-fb2 opt-fb2 '())))
  (assert-equal "1.3 post-guard handoff with unopt fallback loop (equal-machine-state? L R) proved" 'proved (car res)))

;;; -----------------------------------------------------------------------
;;; Group 2: Multi-Loop Sequential Matching Points & Precondition RoW
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: Multi-Loop Matching Points & Precondition RoW ---\n")

(let* ((orig-2loop
        '((%label L0)
          (%mov %rax 0)
          (%label L1)
          (%cmp %rcx 0)
          (%jump-cond je L2)
          (%add %rax 1)
          (%sub %rcx 1)
          (%jump L1)
          (%label L2)
          (%cmp %rdx 0)
          (%jump-cond je L_done)
          (%add %rax 2)
          (%sub %rdx 1)
          (%jump L2)
          (%label L_done)
          (%ret)))
       (opt-2loop
        '((%label R0)
          (%xor %rax %rax)
          (%label R1)
          (%cmp %rcx 0)
          (%jump-cond je R2)
          (%sub %rcx 1)
          (%add %rax 1)
          (%jump R1)
          (%label R2)
          (%cmp %rdx 0)
          (%jump-cond je R_done)
          (%sub %rdx 1)
          (%add %rax 2)
          (%jump R2)
          (%label R_done)
          (%ret)))
       (proof-2loop
        '(equiv-proof
           (target-fn "two_seq_loops")
           (matching-points
             ((L0 R0) (relation (equal-machine-state? L R)))
             ((L1 R1) (relation (and (= L.%rax R.%rax) (= L.%rcx R.%rcx) (= L.%rdx R.%rdx) (mem-eq-outside-scratch? L.mem R.mem))))
             ((L2 R2) (relation (and (= L.%rax R.%rax) (= L.%rdx R.%rdx) (mem-eq-outside-scratch? L.mem R.mem))))
             ((L_done R_done) (relation (and (= L.%rax R.%rax) (mem-eq-outside-scratch? L.mem R.mem)))))
           (obs-spec sysv-amd64-obs)))
       (res (axiom-verify-simulation proof-2loop orig-2loop opt-2loop '())))
  (assert-equal "2.1 multi-loop 4-MP simulation proved" 'proved (car res)))

;; 2.2 Precondition (non-overlapping? %rdi %rsi) feeds disjoint-base into RoW simplification
(let* ((orig-mem
        '((%label L_e)
          (%store (%mem %rdi 0) %arg1)
          (%store (%mem %rsi 0) %arg2)
          (%load %rax (%mem %rdi 0))
          (%ret)))
       (opt-mem
        '((%label R_e)
          (%store (%mem %rsi 0) %arg2)
          (%store (%mem %rdi 0) %arg1)
          (%mov %rax %arg1)
          (%ret)))
       (proof-mem
        '(equiv-proof
           (target-fn "disjoint_row")
           (precondition (non-overlapping? %rdi %rsi))
           (matching-points
             ((L_e R_e) (relation (equal-machine-state? L R))))
           (obs-spec sysv-amd64-obs)))
       (res (axiom-verify-simulation proof-mem orig-mem opt-mem '())))
  (assert-equal "2.2 non-overlapping? precondition discharges RoW reorder" 'proved (car res)))

;; 2.3 Inline quantified rewrite lemma in equiv-proof v2
(let* ((orig-lem '((%label L_e) (%mov %rax %rdi) (%add %rax %rsi) (%ret)))
       (opt-lem  '((%label R_e)
                   (%mov %rax %rdi) (%xor %rax %rsi)
                   (%mov %r10 %rdi) (%and %r10 %rsi) (%shl %r10 1)
                   (%add %rax %r10) (%ret)))
       (proof-lem
        '(equiv-proof
           (target-fn "lemma_add_xor")
           (matching-points
             ((L_e R_e) (relation (equal-machine-state? L R))))
           (lemmas
             ((add-xor-carry (forall (x y) (= (+ (bit-xor x y) (* (bit-and x y) 2)) (+ x y))))))
           (obs-spec sysv-amd64-obs)))
       (res (axiom-verify-simulation proof-lem orig-lem opt-lem '())))
  (assert-equal "2.3 equiv-proof inline lemma proved" 'proved (car res)))

;;; -----------------------------------------------------------------------
;;; Group 3: Rejections (Fallback Corruption, Uncut Cycle, Unmatched, Schema)
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Security & Soundness Rejections ---\n")

;; 3.1 Broken fallback: R_fallback forgets to reload %r8 (adds stale cached %r8 instead)
(let* ((orig-bad-fb
        '((%label L_entry)
          (%mov %rax 0)
          (%label L_loop_head)
          (%cmp %rcx 0)
          (%jump-cond je L_exit)
          (%label L_reload_point)
          (%load %r8 %rsp -8)
          (%add %rax %r8)
          (%sub %rcx 1)
          (%jump L_loop_head)
          (%label L_exit)
          (%ret)))
       (opt-bad-fb
        '((%label R_entry)
          (%mov %rax 0)
          (%load %r8 (%mem %rsp -8))
          (%label R_loop_head)
          (%cmp %rcx 0)
          (%jump-cond je R_exit)
          (%load %r10 (%mem %rsp -8))
          (%cmp %r8 %r10)
          (%jump-cond jne R_fallback)
          (%add %rax %r8)
          (%sub %rcx 1)
          (%jump R_loop_head)
          (%label R_fallback)
          ;; BUG: missing (%load %r8 (%mem %rsp -8))!
          (%add %rax %r8)
          (%sub %rcx 1)
          (%jump R_loop_head)
          (%label R_exit)
          (%ret)))
       (proof-bad-fb
        '(equiv-proof
           (target-fn "buggy_fallback")
           (matching-points
             ((L_entry R_entry) (relation (equal-machine-state? L R)))
             ((L_loop_head R_loop_head)
              (relation (and (= L.%rax R.%rax)
                             (= L.%rcx R.%rcx)
                             (= R.%r8 (load64 L.mem (%mem %rsp -8)))
                             (mem-eq-outside-scratch? L.mem R.mem))))
             ((L_reload_point R_fallback) (relation (equal-machine-state? L R)))
             ((L_exit R_exit) (relation (and (= L.%rax R.%rax) (mem-eq-outside-scratch? L.mem R.mem)))))
           (obs-spec sysv-amd64-obs)))
       (res (axiom-verify-simulation proof-bad-fb orig-bad-fb opt-bad-fb '())))
  (assert-equal "3.1a stale register in fallback rejected" 'rejected (car res))
  (assert-equal "3.1b rejected at relation-failed" 'relation-failed (cadr res)))

;; 3.2 Clobbered callee-saved %rbx before jumping to R_fallback -> rejected
(let* ((orig-cs
        '((%label L_loop)
          (%cmp %rcx 0)
          (%jump-cond je L_exit)
          (%label L_reload)
          (%mov %rax 1)
          (%jump L_loop)
          (%label L_exit) (%ret)))
       (opt-cs
        '((%label R_loop)
          (%cmp %rcx 0)
          (%jump-cond je R_exit)
          (%cmp %rdi 0)
          (%mov %rbx 999)
          (%jump-cond jne R_fallback)
          (%mov %rbx %rbx)
          (%mov %rax 1)
          (%jump R_loop)
          (%label R_fallback)
          (%mov %rax 1)
          (%jump R_loop)
          (%label R_exit) (%ret)))
       (proof-cs
        '(equiv-proof
           (target-fn "clobber_fallback")
           (matching-points
             ((L_loop R_loop) (relation (equal-machine-state? L R)))
             ((L_reload R_fallback) (relation (equal-machine-state? L R)))
             ((L_exit R_exit) (relation (equal-machine-state? L R))))
           (obs-spec sysv-amd64-obs)))
       (res (axiom-verify-simulation proof-cs orig-cs opt-cs '())))
  (assert-equal "3.2 callee-saved %rbx clobber into fallback rejected" 'rejected (car res)))

;; 3.3 CWE-835 Uncut cycle (loop with no Matching Point cutting the backedge) -> REJECT
(let* ((loop-no-cut
        '((%label L_e)
          (%label L_inner)
          (%sub %rcx 1)
          (%cmp %rcx 0)
          (%jump-cond jne L_inner)
          (%ret)))
       (proof-no-cut
        '(equiv-proof
           (target-fn "uncut")
           (matching-points
             ((L_e L_e) (relation (equal-machine-state? L R))))
           (obs-spec sysv-amd64-obs)))
       (res (axiom-verify-simulation proof-no-cut loop-no-cut loop-no-cut '())))
  (assert-equal "3.3 CWE-835 uncut backedge cycle rejected" 'rejected (car res))
  (assert-equal "3.3b reason is uncut-cycle" 'uncut-cycle (cadr res)))

;; 3.4 CWE-754 Speculative fallback jumping to unreachable/unmatched MP -> REJECT unmatched-path
(let* ((orig-u '((%label L_e) (%cmp %rcx 0) (%jump-cond je L_exit) (%mov %rax 1) (%jump L_exit)
                 (%label L_fb) (%mov %rax 2) (%label L_exit) (%ret)))
       (opt-u  '((%label R_e) (%cmp %rcx 0) (%jump-cond je R_exit) (%jump-cond jne R_fb) (%mov %rax 1) (%jump R_exit)
                 (%label R_fb) (%mov %rax 1) (%jump R_exit) (%label R_exit) (%ret)))
       (proof-u
        '(equiv-proof
           (target-fn "unmatched_fb")
           (matching-points
             ((L_e R_e) (relation (equal-machine-state? L R)))
             ((L_fb R_fb) (relation (equal-machine-state? L R)))
             ((L_exit R_exit) (relation (equal-machine-state? L R))))
           (obs-spec sysv-amd64-obs)))
       (res (axiom-verify-simulation proof-u orig-u opt-u '())))
  (assert-equal "3.4 CWE-754 unmatched fallback transition rejected" 'rejected (car res))
  (assert-equal "3.4b reason is unmatched-path" 'unmatched-path (cadr res)))

;; 3.5 CWE-20 malformed schema & CWE-807 forged seal in opt
(let ((mal-res (axiom-verify-simulation '(equiv-proof (target-fn "bad")) '((%ret)) '((%ret)) '()))
      (fake-cap (make-vector 1 '%proof-seal-cap)))
  (assert-equal "3.5a CWE-20 malformed equiv-proof rejected" 'rejected (car mal-res))
  (assert-equal "3.5b reason is malformed-equiv-proof" 'malformed-equiv-proof (cadr mal-res))
  (let ((forged-res (axiom-verify-simulation
                     '(equiv-proof (matching-points ((L_e R_e) (relation (equal-machine-state? L R)))) (obs-spec sysv-amd64-obs))
                     '((%label L_e) (%ret))
                     (list (list '%proof-seal fake-cap '(:simulation-equiv) '((%label R_e) (%ret))))
                     '())))
    (assert-equal "3.5c CWE-807 forged seal rejected" 'rejected (car forged-res))
    (assert-equal "3.5d reason is forged-seal" 'forged-seal (cadr forged-res))))

(test-end)
