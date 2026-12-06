;;; =======================================================================
;;; Axiom Minimal TCB Kernel & Fixed ABI ObsSpec Suite (Issue #1038 / F1)
;;; Covers:
;;;   1. Built-in sysv-amd64-obs & aapcs64-obs + define-obs-spec registry & CWE-20 checks
;;;   2. Scratch reg & self-frame scratch store filtering (mem-eq-outside-scratch?)
;;;   3. Callee-saved clobber, outside-scratch memory write, & %c-call/%syscall trace mismatch
;;;   4. Unforgeable *proof-seal-cap* sealing & PROOF-CWE-807 forged seal rejection
;;;   5. Phase N1/N2 Meets hook composition & full TCB TotalEquiv gate
;;; =======================================================================

(test-begin "Axiom TCB Kernel Separation & Fixed ABI ObsSpec (#1038)")

;;; -----------------------------------------------------------------------
;;; Group 1: define-obs-spec Registry & Built-in ABI Templates
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: define-obs-spec Registry & CWE-20 Validation ---\n")

(let ((sysv (lookup-obs-spec 'sysv-amd64-obs))
      (arm  (lookup-obs-spec 'aapcs64-obs)))
  (assert-true  "1.1 sysv-amd64-obs registered" (axiom-valid-obs-spec? sysv))
  (assert-true  "1.2 aapcs64-obs registered" (axiom-valid-obs-spec? arm))
  (assert-equal "1.3 sysv outs" '(%rax %rdx %xmm0) (obs-spec-outs sysv))
  (assert-equal "1.4 sysv callee-saved" '(%rbx %rbp %r12 %r13 %r14 %r15) (obs-spec-callee-saved sysv))
  (assert-equal "1.5 arm outs" '(x0 x1 v0) (obs-spec-outs arm))
  (assert-equal "1.6 arm stack-reg" 'sp (obs-spec-stack-reg arm)))

(let ((custom (expand-define-obs-spec
               '(define-obs-spec custom-mini-obs
                  (:outs (%rax))
                  (:callee-saved (%rbx %r12))
                  (:stack-reg %rsp)
                  (:scratch-frame-bytes 32)
                  (:trace-ops (%c-call))))))
  (assert-true "1.7 expand-define-obs-spec accepts valid form" (axiom-valid-obs-spec? custom))
  (assert-true "1.8 custom-mini-obs lookup succeeds" (axiom-valid-obs-spec? (lookup-obs-spec 'custom-mini-obs)))
  (assert-equal "1.9 custom scratch frame bytes" 32 (obs-spec-scratch-frame-bytes custom)))

;; CWE-20 malformed define-obs-spec rejection
(assert-false "1.10 missing callee-saved rejected"
              (expand-define-obs-spec '(define-obs-spec bad1 (:outs (%rax)) (:stack-reg %rsp) (:trace-ops (%c-call)))))
(assert-false "1.11 negative frame-bytes rejected"
              (expand-define-obs-spec '(define-obs-spec bad2 (:outs (%rax)) (:callee-saved (%rbx)) (:stack-reg %rsp) (:scratch-frame-bytes -8) (:trace-ops (%c-call)))))
(assert-false "1.12 non-symbol outs rejected"
              (expand-define-obs-spec '(define-obs-spec bad3 (:outs (123)) (:callee-saved (%rbx)) (:stack-reg %rsp) (:trace-ops (%c-call)))))

;;; -----------------------------------------------------------------------
;;; Group 2: sysv-amd64-obs / aapcs64-obs State Equivalence & Rejections
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: Scratch Regs/Frame Tolerance vs ABI Violations ---\n")

;; 2.1 Scratch register (%r10) + self-frame scratch store (%rsp - 8) tolerated under sysv-amd64-obs
(let* ((orig '((%mov %r10 111)
               (%store (%mem %rsp -8) %r10)
               (%mov %rax %rdi)
               (%add %rax %rdi)))
       (opt  '((%mov %r10 999)
               (%mov %r11 777)
               (%mov %rax %rdi)
               (%shl %rax 1)))
       (res  (axiom-equiv-verify orig opt 'sysv-amd64-obs 64 '())))
  (assert-equal "2.1a scratch reg & self-frame store tolerated under sysv-amd64-obs" 'proved (car res))
  (assert-true  "2.1b genuine capability returned" (eq? (cadr res) *proof-seal-cap*)))

;; 2.2 Negative scratch frame boundaries: store outside frame (%rsp - 96) is NOT scratch -> REJECT
(let* ((orig '((%mov %rax %rdi)))
       (opt  '((%store (%mem %rsp -96) 42)
               (%mov %rax %rdi)))
       (res  (axiom-equiv-verify orig opt 'sysv-amd64-obs 64 '())))
  (assert-equal "2.2 out-of-frame stack store rejected" 'rejected (car res))
  (assert-equal "2.2b reason is obs-mismatch" 'obs-mismatch (cadr res))
  (assert-equal "2.2c detail is mem-mismatch" 'mem-mismatch (car (caddr res))))

;; 2.3 Non-scratch heap/caller memory store [%rdi + 0] mismatch -> REJECT
(let* ((orig '((%store (%mem %rdi 0) 1) (%mov %rax 0)))
       (opt  '((%store (%mem %rdi 0) 2) (%mov %rax 0)))
       (res  (axiom-equiv-verify orig opt 'sysv-amd64-obs 64 '())))
  (assert-equal "2.3 external memory mismatch rejected" 'rejected (car res))
  (assert-equal "2.3b detail is mem-mismatch" 'mem-mismatch (car (caddr res))))

;; 2.4 SysV Callee-saved clobber (%rbx modified without restoring) -> REJECT
(let* ((orig '((%mov %rax %rdi)))
       (opt  '((%mov %rbx 12345) (%mov %rax %rdi)))
       (res  (axiom-equiv-verify orig opt 'sysv-amd64-obs 64 '())))
  (assert-equal "2.4 sysv callee-saved clobber rejected" 'rejected (car res))
  (assert-equal "2.4b detail tag is callee-saved-mismatch" 'callee-saved-mismatch (car (caddr res)))
  (assert-equal "2.4c offending reg is %rbx" '%rbx (cadr (caddr res))))

;; 2.5 AAPCS64 equivalent vs x19 callee-saved clobber
(let* ((orig '((%mov x9 10) (%mov x0 x1)))
       (opt  '((%mov x12 99) (%mov x0 x1)))
       (res  (axiom-equiv-verify orig opt 'aapcs64-obs 64 '())))
  (assert-equal "2.5a aapcs64 scratch x9 vs x12 proved" 'proved (car res)))

(let* ((orig '((%mov x0 x1)))
       (opt  '((%mov x19 7) (%mov x0 x1)))
       (res  (axiom-equiv-verify orig opt 'aapcs64-obs 64 '())))
  (assert-equal "2.5b aapcs64 callee-saved x19 clobber rejected" 'rejected (car res))
  (assert-equal "2.5c offending reg is x19" 'x19 (cadr (caddr res))))

;; 2.6 Unknown obs-spec fail-closed rejection (CWE-20)
(let ((res (axiom-equiv-verify '((%mov %rax 1)) '((%mov %rax 1)) 'nonexistent-abi 64 '())))
  (assert-equal "2.6 unknown obs-spec rejected" 'rejected (car res))
  (assert-equal "2.6b reason is unknown-obs-spec" 'unknown-obs-spec (cadr res)))

;;; -----------------------------------------------------------------------
;;; Group 3: External Call Trace (%c-call / %syscall) Equivalence
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: External Call Trace Equivalence ---\n")

(let* ((orig '((%mov %rdi %arg0) (%c-call log_event 0) (%mov %rax 0)))
       (opt  '((%mov %r10 5) (%mov %rdi %arg0) (%c-call log_event 0) (%xor %rax %rax)))
       (res  (axiom-equiv-verify orig opt 'sysv-amd64-obs 64 '())))
  (assert-equal "3.1 matching %c-call trace proved" 'proved (car res)))

(let* ((orig '((%mov %rdi 10) (%c-call log_event 0) (%mov %rax 0)))
       (opt  '((%mov %rdi 20) (%c-call log_event 0) (%mov %rax 0)))
       (res  (axiom-equiv-verify orig opt 'sysv-amd64-obs 64 '())))
  (assert-equal "3.2 %c-call arg mismatch rejected" 'rejected (car res))
  (assert-equal "3.2b detail tag is trace-mismatch" 'trace-mismatch (car (caddr res))))

(let* ((orig '((%mov %rax 1) (%syscall) (%mov %rax 0)))
       (opt  '((%mov %rax 0)))
       (res  (axiom-equiv-verify orig opt 'sysv-amd64-obs 64 '())))
  (assert-equal "3.3 dropped %syscall rejected" 'rejected (car res))
  (assert-equal "3.3b detail tag is trace-mismatch" 'trace-mismatch (car (caddr res))))

;;; -----------------------------------------------------------------------
;;; Group 4: Capability Forgery Defense (CWE-807) & Meets Hook (N1/N2)
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: Forged Seal Defense & Meets Composition Hook ---\n")

(let* ((fake-cap (make-vector 1 '%proof-seal-cap))
       (forged-insts (list (list '%proof-seal fake-cap '(:equiv-verified) '((%mov %rax 1)))))
       (res (axiom-equiv-verify '((%mov %rax 1)) forged-insts 'sysv-amd64-obs 64 '())))
  (assert-equal "4.1 forged %proof-seal rejected in opt-insts" 'rejected (car res))
  (assert-equal "4.1b reason is forged-seal" 'forged-seal (cadr res))
  (assert-false "4.1c proof-valid-seal? rejects fake cap" (proof-valid-seal? (car forged-insts))))

(let ((fake-seal-res (axiom-equiv-seal! (make-vector 1 '%proof-seal-cap) '(:equiv-verified) 'x))
      (real-seal-res (axiom-equiv-seal! *proof-seal-cap* '(:equiv-verified) 'x)))
  (assert-equal "4.2a axiom-equiv-seal! rejects fake cap" 'rejected (car fake-seal-res))
  (assert-true  "4.2b axiom-equiv-seal! validates genuine cap" (proof-valid-seal? real-seal-res))
  (assert-true  "4.2c attribute :equiv-verified present" (proof-seal-has-attr? real-seal-res ':equiv-verified)))

;; 4.3 TotalEquiv + Meets Hook Composition (Phase N1/N2 boundary)
(axiom-meets-hooks-clear!)
(axiom-meets-hook-register!
 'test-reject-gate
 (lambda (fn-name orig opt facts)
   (if (eq? fn-name 'blocked_fn)
       '(unsafe-borrow-alias)
       #t)))

(let ((pass-res (axiom-equiv-verify-total
                 'allowed_fn
                 '((%mov %rax %rdi) (%add %rax %rdi))
                 '((%mov %rax %rdi) (%shl %rax 1))
                 'sysv-amd64-obs 64 #f '()))
      (fail-res (axiom-equiv-verify-total
                 'blocked_fn
                 '((%mov %rax %rdi) (%add %rax %rdi))
                 '((%mov %rax %rdi) (%shl %rax 1))
                 'sysv-amd64-obs 64 #f '())))
  (assert-equal "4.3a TotalEquiv passes when Meets hook accepts" 'proved (car pass-res))
  (assert-true  "4.3b TotalEquiv seal contains :total-equiv & :equiv-verified"
                (and (proof-seal-has-attr? (list-ref pass-res 3) ':total-equiv)
                     (proof-seal-has-attr? (list-ref pass-res 3) ':equiv-verified)))
  (assert-equal "4.3c TotalEquiv rejects when Meets hook fails" 'rejected (car fail-res))
  (assert-equal "4.3d rejection reason is meets-failed" 'meets-failed (cadr fail-res)))

(axiom-meets-hooks-clear!)

(test-end)
