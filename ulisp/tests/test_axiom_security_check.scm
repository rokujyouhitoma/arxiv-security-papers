;;; =======================================================================
;;; Axiom L_lir_core ABI Safety & Constant-Time Security Test Suite
;;; Issue #1041 / Phase F4 / DSN-33-46 §3.5, §5.1 & DSN-33-45
;;; Covers:
;;;   1. AXIOM-SEC-001 (CWE-787/121): Out-of-frame / below-%rsp stack writes,
;;;      dynamic stack adjust, unbalanced %push/%pop
;;;   2. AXIOM-SEC-002 (CWE-94/114): Managed/GC opcodes (%alloc, %managed-alloc,
;;;      %managed-safepoint-poll, etc.) & unauthorized indirect jumps/calls
;;;   3. AXIOM-SEC-003 (CWE-208): Constant-Time Non-Interference on :secret
;;;      inputs (branchless xor/cmov PASS, secret branch & secret mem REJECT,
;;;      self-cancelled secret PASS)
;;;   4. End-to-End TCB Kernel Gate (axiom-equiv-verify / axiom-equiv-verify-total /
;;;      proof-verify-total-equiv): insecure patches NEVER mint *proof-seal-cap*
;;; =======================================================================

(test-begin "Axiom L_lir_core ABI Safety & Constant-Time Security (#1041)")

;;; -----------------------------------------------------------------------
;;; Group 1: AXIOM-SEC-001 — Stack Structural Safety & Bounds Checks
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: AXIOM-SEC-001 Stack Structural Safety ---\n")

(let ((ok-scratch (axiom-check-lir-safety
                   '((%store (%mem %rsp -8) %r10)
                     (%mov %rax %rdi)
                     (%ret))
                   '%rsp 64 '()))
      (oob-below (axiom-check-lir-safety
                  '((%store (%mem %rsp -96) %r10)
                    (%mov %rax %rdi)
                    (%ret))
                  '%rsp 64 '()))
      (no-frame-oob (axiom-check-lir-safety
                     '((%store (%mem %rsp -8) 1)
                       (%ret))
                     '%rsp 0 '()))
      (three-arg-oob (axiom-check-lir-safety
                      '((%store %rsp -128 %rax)
                        (%ret))
                      '%rsp 64 '()))
      (unbal-push (axiom-check-lir-safety
                   '((%push %rbx)
                     (%mov %rax %rdi)
                     (%ret))
                   '%rsp 64 '()))
      (bal-push-pop (axiom-check-lir-safety
                     '((%push %rbx)
                       (%mov %rax %rdi)
                       (%pop %rbx)
                       (%ret))
                     '%rsp 64 '()))
      (dyn-sp (axiom-check-lir-safety
               '((%sub %rsp %rdi)
                 (%ret))
               '%rsp 64 '())))
  (assert-true  "1.1a valid scratch store within frame [-64, 0) passes" (car ok-scratch))
  (assert-false "1.1b below-frame store (%rsp -96) rejected" (car oob-below))
  (assert-equal "1.1c code is AXIOM-SEC-001" 'AXIOM-SEC-001 (car (cadr oob-below)))
  (assert-equal "1.1d reason is stack-oob-write" 'stack-oob-write (cadr (cadr oob-below)))
  (assert-false "1.2a below-%rsp write with frame-bytes=0 rejected" (car no-frame-oob))
  (assert-equal "1.2b code is AXIOM-SEC-001" 'AXIOM-SEC-001 (car (cadr no-frame-oob)))
  (assert-false "1.3 3-arg below-frame %store %rsp -128 %rax rejected" (car three-arg-oob))
  (assert-false "1.4a unbalanced %push without %pop rejected" (car unbal-push))
  (assert-equal "1.4b reason is unbalanced-stack-push-pop" 'unbalanced-stack-push-pop (cadr (cadr unbal-push)))
  (assert-true  "1.5 balanced %push/%pop pair passes" (car bal-push-pop))
  (assert-false "1.6a dynamic non-constant %rsp adjust rejected" (car dyn-sp))
  (assert-equal "1.6b reason is dynamic-stack-adjust" 'dynamic-stack-adjust (cadr (cadr dyn-sp))))

;;; -----------------------------------------------------------------------
;;; Group 2: AXIOM-SEC-002 — Managed Opcodes & Indirect Control-Flow Whitelist
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: AXIOM-SEC-002 Managed Dialect & Jump/Call Integrity ---\n")

(let ((r-alloc (axiom-check-lir-safety '((%alloc %rax 16) (%ret)) '%rsp 64 '()))
      (r-malloc (axiom-check-lir-safety '((%managed-alloc %rax 16) (%ret)) '%rsp 64 '()))
      (r-safe (axiom-check-lir-safety '((%managed-safepoint-poll) (%ret)) '%rsp 64 '()))
      (r-wb (axiom-check-lir-safety '((%managed-write-barrier %rdi %rsi) (%ret)) '%rsp 64 '()))
      (r-ijmp (axiom-check-lir-safety '((%jump %rax) (%ret)) '%rsp 64 '()))
      (r-miss (axiom-check-lir-safety '((%jump L_missing) (%ret)) '%rsp 64 '()))
      (r-icall (axiom-check-lir-safety '((%call %rax) (%ret)) '%rsp 64 '()))
      (r-valid-jmp (axiom-check-lir-safety '((%jump L_done) (%label L_done) (%ret)) '%rsp 64 '())))
  (assert-false "2.1a %alloc rejected" (car r-alloc))
  (assert-equal "2.1b code is AXIOM-SEC-002" 'AXIOM-SEC-002 (car (cadr r-alloc)))
  (assert-equal "2.1c reason is managed-dialect-opcode" 'managed-dialect-opcode (cadr (cadr r-alloc)))
  (assert-false "2.2a %managed-alloc rejected" (car r-malloc))
  (assert-false "2.2b %managed-safepoint-poll rejected" (car r-safe))
  (assert-false "2.2c %managed-write-barrier rejected" (car r-wb))
  (assert-false "2.3a unauthorized indirect jump (%jump %rax) rejected" (car r-ijmp))
  (assert-equal "2.3b code is AXIOM-SEC-002" 'AXIOM-SEC-002 (car (cadr r-ijmp)))
  (assert-equal "2.3c reason is unauthorized-jump-target" 'unauthorized-jump-target (cadr (cadr r-ijmp)))
  (assert-false "2.4 jump to undefined label L_missing rejected" (car r-miss))
  (assert-false "2.5a unauthorized indirect call (%call %rax) rejected" (car r-icall))
  (assert-equal "2.5b reason is unauthorized-indirect-call" 'unauthorized-indirect-call (cadr (cadr r-icall)))
  (assert-true  "2.6 valid internal label jump passes" (car r-valid-jmp)))

;;; -----------------------------------------------------------------------
;;; Group 3: AXIOM-SEC-003 — Constant-Time Verification on :secret Inputs
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: AXIOM-SEC-003 Constant-Time Verification ---\n")

(let ((ct-xor-cmov
       (axiom-check-constant-time
        '((%mov %r10 %rdi)
          (%xor %r10 %rsi)
          (%mov %r11 %rdx)
          (%xor %r11 %rcx)
          (%or %r10 %r11)
          (%cmp %r10 0)
          (%mov %rax 0)
          (%mov %r9 1)
          (%cmovne %rax %r9)
          (%ret))
        '(%rdi %rsi %rdx %rcx) '() '()))
      (ct-cancelled
       (axiom-check-constant-time
        '((%xor %r10 %rdi %rdi)
          (%cmp %r10 0)
          (%jump-cond jne L_end)
          (%mov %rax 1)
          (%label L_end)
          (%ret))
        '(%rdi) '() '()))
      (leak-branch
       (axiom-check-constant-time
        '((%cmp %rdi %rsi)
          (%jump-cond jne L_early)
          (%mov %rax 0)
          (%ret)
          (%label L_early)
          (%mov %rax 1)
          (%ret))
        '(%rdi %rsi) '() '()))
      (leak-sbox
       (axiom-check-constant-time
        '((%mov %r8 %rdx)
          (%add %r8 %rdi)
          (%load %rax %r8 0)
          (%ret))
        '(%rdi) '() '()))
      (leak-cmov-then-branch
       (axiom-check-constant-time
        '((%cmp %rdi 0)
          (%mov %rax 0)
          (%mov %r9 1)
          (%cmovne %rax %r9)
          (%cmp %rax 0)
          (%jump-cond jne L_leak)
          (%ret)
          (%label L_leak)
          (%mov %rax 2)
          (%ret))
        '(%rdi) '() '())))
  (assert-true  "3.1 constant-time xor+or+cmov passes with :secret inputs" (car ct-xor-cmov))
  (assert-true  "3.2 self-cancelled secret (xor rdi rdi -> 0) passes without false positive" (car ct-cancelled))
  (assert-false "3.3a secret-dependent early-exit branch rejected" (car leak-branch))
  (assert-equal "3.3b code is AXIOM-SEC-003" 'AXIOM-SEC-003 (car (cadr leak-branch)))
  (assert-equal "3.3c reason is secret-branch" 'secret-branch (cadr (cadr leak-branch)))
  (assert-false "3.4a secret-indexed S-box table lookup rejected" (car leak-sbox))
  (assert-equal "3.4b code is AXIOM-SEC-003" 'AXIOM-SEC-003 (car (cadr leak-sbox)))
  (assert-equal "3.4c reason is secret-mem-addr" 'secret-mem-addr (cadr (cadr leak-sbox)))
  (assert-false "3.5a secret-tainted %cmov flowed into branch rejected" (car leak-cmov-then-branch))
  (assert-equal "3.5b reason is secret-branch" 'secret-branch (cadr (cadr leak-cmov-then-branch))))

;;; -----------------------------------------------------------------------
;;; Group 4: End-to-End TCB Kernel Sealing Gate Integration
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: TCB Kernel *proof-seal-cap* Gate & SAST Diagnostics ---\n")

(reset-proof-state!)
(reset-diagnostic-state!)
(set-diagnostic-format-mode! 'sexpr)

;; 4.1 Functionally equivalent branchless constant-time rewrite PASSES & mints *proof-seal-cap*
(let* ((orig-ct '((%mov %rax %rdi)
                  (%xor %rax %rsi)))
       (opt-ct  '((%mov %r10 %rdi)
                  (%xor %r10 %rsi)
                  (%mov %rax %r10)))
       (res-ok  (axiom-equiv-verify-total
                 'ct_xor_eq orig-ct opt-ct 'sysv-amd64-obs 64 #f '((:secret %rdi %rsi)))))
  (assert-equal "4.1a constant-time rewrite passes TotalEquiv" 'proved (car res-ok))
  (assert-true  "4.1b genuine *proof-seal-cap* minted"
                (and (eq? (cadr res-ok) *proof-seal-cap*)
                     (proof-valid-seal? (list-ref res-ok 3)))))

;; 4.2 Functionally equivalent early-return secret branch BLOCKED before *proof-seal-cap*!
(let* ((orig-cmp '((%cmp %rdi %rsi)
                   (%jump-cond jne L_diff)
                   (%mov %rax 0)
                   (%ret)
                   (%label L_diff)
                   (%mov %rax 1)
                   (%ret)))
       (opt-cmp  '((%cmp %rdi %rsi)
                   (%jump-cond je L_same)
                   (%mov %rax 1)
                   (%ret)
                   (%label L_same)
                   (%mov %rax 0)
                   (%ret)))
       (res-leak (axiom-equiv-verify-total
                  'leaky_cmp orig-cmp opt-cmp 'sysv-amd64-obs 64 #f '((:secret %rdi %rsi)))))
  (assert-equal "4.2a functionally equivalent secret-branch candidate rejected" 'rejected (car res-leak))
  (assert-equal "4.2b rejection reason is security-violation" 'security-violation (cadr res-leak))
  (assert-equal "4.2c violation code is AXIOM-SEC-003" 'AXIOM-SEC-003 (car (caddr res-leak))))

;; 4.3 Below-frame store and managed opcode blocked via proof-verify-total-equiv with diagnostic
(let* ((orig-id '((%mov %rax %rdi)))
       (opt-oob '((%store (%mem %rsp -96) 1) (%mov %rax %rdi)))
       (opt-gc  '((%managed-safepoint-poll) (%mov %rax %rdi)))
       (prev-errs (proof-error-count))
       (res-oob (proof-verify-total-equiv 'oob_fn orig-id opt-oob 'sysv-amd64-obs #f '()))
       (res-gc  (proof-verify-total-equiv 'gc_fn  orig-id opt-gc  'sysv-amd64-obs #f '())))
  (assert-equal "4.3a below-frame %rsp -96 blocked in proof-verify-total-equiv" 'rejected (car res-oob))
  (assert-equal "4.3b violation code is AXIOM-SEC-001" 'AXIOM-SEC-001 (car (caddr res-oob)))
  (assert-equal "4.3c managed opcode blocked in proof-verify-total-equiv" 'rejected (car res-gc))
  (assert-equal "4.3d violation code is AXIOM-SEC-002" 'AXIOM-SEC-002 (car (caddr res-gc)))
  (assert-equal "4.3e proof-error-count incremented twice" (+ prev-errs 2) (proof-error-count)))

;; 4.4 AXIOM-SEC-001/002/003 registered in SAST rule table
(assert-true "4.4a AXIOM-SEC-001 SAST rule registered" (and (lookup-sast-rule 'AXIOM-SEC-001) #t))
(assert-true "4.4b AXIOM-SEC-002 SAST rule registered" (and (lookup-sast-rule 'AXIOM-SEC-002) #t))
(assert-true "4.4c AXIOM-SEC-003 SAST rule registered" (and (lookup-sast-rule 'AXIOM-SEC-003) #t))

(test-end)
