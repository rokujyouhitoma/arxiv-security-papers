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

;;; -----------------------------------------------------------------------
;;; Group 4: Compositional Region Splitting (Phase V4-3 / Issue #1060)
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: Compositional Region Splitting (Phase V4-3 / Issue #1060) ---\n")

;; 4.1 3-region compositional proof (r_init, r_loop, r_exit) on pseudo-Lua/C dispatch loop
(let* ((orig-vm
        '((%label L_init)
          (%mov %rax 0)
          (%mov %rcx %rdx)
          (%jump L_loop)
          (%label L_loop)
          (%cmp %rcx 0)
          (%jump-cond je L_exit)
          (%load %r8 %rsi 0)
          (%cmp %r8 0)
          (%jump-cond je L_op0)
          (%load %r9 %rdi 0)
          (%add %r9 1)
          (%add %r9 2)
          (%store %rdi 0 %r9)
          (%add %rax %r9)
          (%jump L_next)
          (%label L_op0)
          (%load %r9 %rdi 0)
          (%add %r9 4)
          (%store %rdi 0 %r9)
          (%add %rax %r9)
          (%label L_next)
          (%sub %rcx 1)
          (%jump L_loop)
          (%label L_exit)
          (%ret)))
       (opt-vm
        '((%label R_init)
          (%xor %rax %rax)
          (%mov %rcx %rdx)
          (%jump R_loop)
          (%label R_loop)
          (%cmp %rcx 0)
          (%jump-cond je R_exit)
          (%load %r8 %rsi 0)
          (%cmp %r8 0)
          (%jump-cond je R_op0)
          (%load %r9 %rdi 0)
          (%add %r9 3)
          (%store %rdi 0 %r9)
          (%add %rax %r9)
          (%jump R_next)
          (%label R_op0)
          (%load %r9 %rdi 0)
          (%add %r9 4)
          (%store %rdi 0 %r9)
          (%add %rax %r9)
          (%label R_next)
          (%sub %rcx 1)
          (%jump R_loop)
          (%label R_exit)
          (%ret)))
       (proof-reg
        '(equiv-proof
           (target-fn "lua_vm_compositional_dispatch")
           (precondition (non-overlapping? %rdi %rsi))
           (matching-points
             ((L_init R_init)
              (relation (equal-machine-state? L R)))
             ((L_loop R_loop)
              (relation (and (= L.%rax R.%rax)
                             (= L.%rcx R.%rcx)
                             (= L.%rdi R.%rdi)
                             (= L.%rsi R.%rsi)
                             (= L.%rbx R.%rbx)
                             (= L.%r13 R.%r13)
                             (mem-eq-outside-scratch? L.mem R.mem))))
             ((L_exit R_exit)
              (relation (and (= L.%rax R.%rax)
                             (= L.%rbx R.%rbx)
                             (= L.%r13 R.%r13)
                             (mem-eq-outside-scratch? L.mem R.mem)))))
           (regions
             ((region r_init
                (entry (L_init R_init))
                (exits ((L_loop R_loop)))
                (frame (preserved-regs (%rdi %rsi %rbx %r13))
                       (preserved-mem (%rdi %rsi))))
              (region r_loop
                (entry (L_loop R_loop))
                (exits ((L_loop R_loop) (L_exit R_exit)))
                (frame (preserved-regs (%rdi %rsi %rbx %r13))
                       (preserved-mem (%rsi))))
              (region r_exit
                (entry (L_exit R_exit))
                (exits ((%return %return)))
                (frame (preserved-regs (%rax %rbx %r13))
                       (preserved-mem (%rdi %rsi))))))
           (obs-spec sysv-amd64-obs)))
       (parsed (parse-equiv-proof-v2 proof-reg))
       (sim-res (axiom-verify-simulation proof-reg orig-vm opt-vm '()))
       (tot-res (axiom-equiv-verify-total 'lua_vm_compositional_dispatch orig-vm opt-vm 'sysv-amd64-obs 64 proof-reg '()))
       (fresh-res (axiom-verify-fresh 'lua_vm_compositional_dispatch orig-vm opt-vm 'sysv-amd64-obs 64 proof-reg '()))
       (dumped (axiom-dump-expanded-theorem 'lua_vm_compositional_dispatch proof-reg orig-vm opt-vm 'sysv-amd64-obs))
       (mb (axiom-model-boundary-report)))
  (assert-true "4.1a parsed equiv-proof includes 3 regions"
               (and parsed (= (length (list-ref parsed 7)) 3)))
  (assert-equal "4.1b compositional simulation proved" 'proved (car sim-res))
  (assert-equal "4.1c proof tag is CompositionalRegionEquiv" 'CompositionalRegionEquiv (caddr sim-res))
  (assert-true "4.1d simulation seal carries :compositional-regions"
               (and (proof-valid-seal? (cadddr sim-res))
                    (proof-seal-has-attr? (cadddr sim-res) ':compositional-regions)
                    (proof-seal-has-attr? (cadddr sim-res) ':equiv-verified)))
  (assert-equal "4.2a TotalEquiv proved via compositional regions" 'proved (car tot-res))
  (assert-true "4.2b TotalEquiv seal preserves :compositional-regions"
               (and (proof-valid-seal? (cadddr tot-res))
                    (proof-seal-has-attr? (cadddr tot-res) ':total-equiv)
                    (proof-seal-has-attr? (cadddr tot-res) ':compositional-regions)))
  (assert-equal "4.2c fresh audited verification passes" 'proved (car fresh-res))
  (assert-true "4.2d pp.all theorem dump records regions"
               (and (assq 'regions (cdr dumped))
                    (= (length (cadr (assq 'regions (cdr dumped)))) 3)))
  (assert-true "4.2e model boundary lists compositional-region-splitting"
               (and (memq 'compositional-region-splitting (cadr (assq 'verified-scope (cdr mb))))
                    #t))
  ;; Direct unit check of effect helpers in symexec.scm
  (let* ((fuel (cons 256 '()))
         (st0 (list '((%rax . 0) (%rcx . 5) (%rdi . (sym-in %rdi))) '(sym-mem init) #f '() '()))
         (rleaves (axiom-sym-exec-region opt-vm 'R_loop '(R_loop R_exit) st0 '() '() fuel))
         (st-loop (list-ref (cadr rleaves) 3)))
    (assert-true "4.2f axiom-sym-exec-region produces 3 paths for 2 dispatch branches + exit"
                 (= (length rleaves) 3))
    (assert-true "4.2g axiom-region-modified-regs reports modified %r9 without spurious %rbx"
                 (and (memq '%r9 (axiom-region-modified-regs st0 st-loop))
                      (not (memq '%rbx (axiom-region-modified-regs st0 st-loop)))))
    (assert-true "4.2h axiom-region-written-addrs detects %rdi write across branches"
                 (not (null? (axiom-region-written-addrs (%sym-state-mem st-loop) '(sym-mem init)))))))

;; 4.3 equiv_of_meets composition with compositional regions + define-lir-contract
(let* ((cL '(define-lir-contract comp_fn
              (:borrow ((%rdi 64 rw) (%rsi 64 ro)))
              (:pre (= %rcx 4))))
       (cR '(define-lir-contract comp_fn
              (:borrow ((%rdi 64 rw) (%rsi 64 ro)))
              (:pre (= %rcx 4))))
       (orig-c
        '((%label L0) (%mov %rax 1) (%jump L1)
          (%label L1) (%add %rax 2) (%add %rax 3) (%ret)))
       (opt-c
        '((%label R0) (%mov %rax 1) (%jump R1)
          (%label R1) (%add %rax 5) (%ret)))
       (proof-c
        '(equiv-proof
           (target-fn "comp_fn")
           (matching-points
             ((L0 R0) (relation (equal-machine-state? L R)))
             ((L1 R1) (relation (and (= L.%rax R.%rax) (mem-eq-outside-scratch? L.mem R.mem)))))
           (regions
             ((region reg0 (entry (L0 R0)) (exits ((L1 R1))) (frame (preserved-regs (%rbx)) (preserved-mem (%rsi))))
              (region reg1 (entry (L1 R1)) (exits ((%return %return))) (frame (preserved-regs (%rbx)) (preserved-mem (%rsi))))))
           (obs-spec sysv-amd64-obs)))
       (res (axiom-equiv-of-meets-verify 'comp_fn orig-c opt-c cL cR 'sysv-amd64-obs 64 proof-c)))
  (assert-equal "4.3 equiv_of_meets composes with compositional regions" 'proved (car res)))

;; 4.4 Negative test: missing exit region (r_exit omitted -> uncovered exit) -> REJECT AXIOM-REGION-001
(let* ((orig-m '((%label L0) (%mov %rax 1) (%jump L1) (%label L1) (%ret)))
       (opt-m  '((%label R0) (%mov %rax 1) (%jump R1) (%label R1) (%ret)))
       (proof-uncov
        '(equiv-proof
           (matching-points
             ((L0 R0) (relation (equal-machine-state? L R)))
             ((L1 R1) (relation (equal-machine-state? L R))))
           (regions
             ((region r0 (entry (L0 R0)) (exits ((L1 R1))))))
           (obs-spec sysv-amd64-obs)))
       (res (axiom-verify-simulation proof-uncov orig-m opt-m '())))
  (assert-equal "4.4a incomplete region coverage rejected" 'rejected (car res))
  (assert-equal "4.4b reason is region-coverage-failed" 'region-coverage-failed (cadr res)))

;; 4.5 Negative test: unreachable disconnected fake region + missing entry region -> REJECT AXIOM-REGION-001
(let* ((orig-u '((%label L0) (%jump L1) (%label L1) (%ret)))
       (opt-u  '((%label R0) (%jump R1) (%label R1) (%ret)))
       (proof-unreach
        '(equiv-proof
           (matching-points
             ((L0 R0) (relation (equal-machine-state? L R)))
             ((L1 R1) (relation (equal-machine-state? L R))))
           (regions
             ((region r0 (entry (L0 R0)) (exits ((L1 R1))))
              (region r1 (entry (L1 R1)) (exits ((%return %return))))
              (region r_dup (entry (L1 R1)) (exits ((%return %return))))))
           (obs-spec sysv-amd64-obs)))
       (res-dup (axiom-verify-simulation proof-unreach orig-u opt-u '()))
       (proof-no-entry
        '(equiv-proof
           (matching-points
             ((L0 R0) (relation (equal-machine-state? L R)))
             ((L1 R1) (relation (equal-machine-state? L R))))
           (regions
             ((region r1 (entry (L1 R1)) (exits ((%return %return))))))
           (obs-spec sysv-amd64-obs)))
       (res-no-entry (axiom-verify-simulation proof-no-entry orig-u opt-u '())))
  (assert-equal "4.5a duplicate region entry rejected" 'rejected (car res-dup))
  (assert-equal "4.5b reason is region-coverage-failed" 'region-coverage-failed (cadr res-dup))
  (assert-equal "4.5c missing entry region rejected" 'rejected (car res-no-entry))
  (assert-equal "4.5d reason is region-coverage-failed" 'region-coverage-failed (cadr res-no-entry)))

;; 4.6 Negative test: uncut internal loop cycle inside a region -> REJECT uncut-cycle
(let* ((loop-cfg '((%label L0) (%label L_bad) (%sub %rcx 1) (%cmp %rcx 0) (%jump-cond jne L_bad) (%ret)))
       (proof-cyc
        '(equiv-proof
           (matching-points ((L0 L0) (relation (equal-machine-state? L R))))
           (regions
             ((region r0 (entry (L0 L0)) (exits ((%return %return))))))
           (obs-spec sysv-amd64-obs)))
       (res (axiom-verify-simulation proof-cyc loop-cfg loop-cfg '())))
  (assert-equal "4.6a uncut cycle inside region rejected" 'rejected (car res))
  (assert-equal "4.6b reason is uncut-cycle" 'uncut-cycle (cadr res)))

;; 4.7 Negative test: register frame violation (opt clobbers preserved callee-saved %rbx) -> REJECT AXIOM-REGION-002
(let* ((orig-fr '((%label L0) (%mov %rax 7) (%jump L1) (%label L1) (%ret)))
       (opt-fr  '((%label R0) (%mov %rbx 999) (%mov %rax 7) (%jump R1) (%label R1) (%ret)))
       (proof-fr
        '(equiv-proof
           (matching-points
             ((L0 R0) (relation (equal-machine-state? L R)))
             ((L1 R1) (relation (and (= L.%rax R.%rax) (mem-eq-outside-scratch? L.mem R.mem)))))
           (regions
             ((region r0 (entry (L0 R0)) (exits ((L1 R1))) (frame (preserved-regs (%rbx))))
              (region r1 (entry (L1 R1)) (exits ((%return %return))))))
           (obs-spec sysv-amd64-obs)))
       (res (axiom-verify-simulation proof-fr orig-fr opt-fr '())))
  (assert-equal "4.7a preserved-regs clobber rejected" 'rejected (car res))
  (assert-equal "4.7b reason is region-frame-violated" 'region-frame-violated (cadr res)))

;; 4.8 Negative test: memory frame violation (direct write to preserved-mem OR write without non-overlapping?)
(let* ((orig-m0 '((%label L0) (%store %rdi 0 5) (%mov %rax 5) (%jump L1) (%label L1) (%ret)))
       (opt-m0  '((%label R0) (%store %rdi 0 5) (%mov %rax 5) (%jump R1) (%label R1) (%ret)))
       (opt-m-bad '((%label R0) (%store %rsi 8 42) (%store %rdi 0 5) (%mov %rax 5) (%jump R1) (%label R1) (%ret)))
       (proof-m1
        '(equiv-proof
           (precondition (non-overlapping? %rdi %rsi))
           (matching-points
             ((L0 R0) (relation (equal-machine-state? L R)))
             ((L1 R1) (relation (= L.%rax R.%rax))))
           (regions
             ((region r0 (entry (L0 R0)) (exits ((L1 R1))) (frame (preserved-mem (%rsi))))
              (region r1 (entry (L1 R1)) (exits ((%return %return))))))
           (obs-spec sysv-amd64-obs)))
       (res1 (axiom-verify-simulation proof-m1 orig-m0 opt-m-bad '()))
       ;; Without (non-overlapping? %rdi %rsi), writing %rdi may alias %rsi!
       (proof-m2
        '(equiv-proof
           (matching-points
             ((L0 R0) (relation (equal-machine-state? L R)))
             ((L1 R1) (relation (= L.%rax R.%rax))))
           (regions
             ((region r0 (entry (L0 R0)) (exits ((L1 R1))) (frame (preserved-mem (%rsi))))
              (region r1 (entry (L1 R1)) (exits ((%return %return))))))
           (obs-spec sysv-amd64-obs)))
       (res2 (axiom-verify-simulation proof-m2 orig-m0 opt-m0 '())))
  (assert-equal "4.8a direct write to preserved-mem rejected" 'rejected (car res1))
  (assert-equal "4.8b reason is region-frame-violated" 'region-frame-violated (cadr res1))
  (assert-equal "4.8c unproved non-aliasing write against preserved-mem rejected" 'rejected (car res2))
  (assert-equal "4.8d reason is region-frame-violated" 'region-frame-violated (cadr res2)))

;; 4.9 Negative test: malformed (regions ...) schema (CWE-20), undeclared jump exit, & vacuous precondition
(let* ((mal-r (axiom-verify-simulation
               '(equiv-proof
                  (matching-points ((L0 R0) (relation (equal-machine-state? L R))))
                  (regions ((bad-region-form)))
                  (obs-spec sysv-amd64-obs))
               '((%label L0) (%ret)) '((%label R0) (%ret)) '()))
       (orig-j '((%label L0) (%jump L1) (%label L1) (%ret)))
       (opt-j  '((%label R0) (%jump R1) (%label R1) (%ret)))
       (proof-undec
        '(equiv-proof
           (matching-points
             ((L0 R0) (relation (equal-machine-state? L R)))
             ((L1 R1) (relation (equal-machine-state? L R))))
           (regions
             ((region r0 (entry (L0 R0)) (exits ((%return %return))))
              (region r1 (entry (L1 R1)) (exits ((%return %return))))))
           (obs-spec sysv-amd64-obs)))
       (res-undec (axiom-verify-simulation proof-undec orig-j opt-j '()))
       (proof-vac
        '(equiv-proof
           (precondition (and (= %rdi 1) (= %rdi 2)))
           (matching-points
             ((L0 R0) (relation (equal-machine-state? L R))))
           (regions
             ((region r0 (entry (L0 R0)) (exits ((%return %return))))))
           (obs-spec sysv-amd64-obs)))
       (res-vac (axiom-verify-simulation proof-vac '((%label L0) (%ret)) '((%label R0) (%ret)) '())))
  (assert-equal "4.9a malformed regions rejected (CWE-20)" 'rejected (car mal-r))
  (assert-equal "4.9b reason is malformed-equiv-proof" 'malformed-equiv-proof (cadr mal-r))
  (assert-equal "4.9c undeclared region exit jump rejected" 'rejected (car res-undec))
  (assert-equal "4.9d reason is region-coverage-failed" 'region-coverage-failed (cadr res-undec))
  (assert-equal "4.9e vacuous precondition in region proof rejected" 'rejected (car res-vac))
  (assert-equal "4.9f reason is vacuous-precondition" 'vacuous-precondition (cadr res-vac)))

(test-end)
