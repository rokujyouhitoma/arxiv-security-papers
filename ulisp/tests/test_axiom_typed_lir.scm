;;; =======================================================================
;;; Axiom Phase N1 Typed LIR Contracts & Meets Verifier Test Suite (#1044)
;;; Conforms to DSN-33-46 §3.1, §3.6, §5.1
;;; Covers:
;;;   1. Valid define-lir-contract (ro/rw borrow, reg-types, decreases k) -> Meets PASS
;;;   2. AXIOM-MEETS-001 (CWE-125/787): ro write, borrow OOB, mutable borrow alias
;;;   3. AXIOM-MEETS-002 (CWE-835): non-decreasing loop rank / missing decreases
;;;   4. AXIOM-MEETS-003 (CWE-807): forged :meets-verified / %proof-seal rejection
;;;   5. Proven bounds-check elimination (BCE) + :bounds-checked seal
;;;   6. Integration with kernel.scm Meets hook, lir_verifier, & 120_alias_escape
;;; =======================================================================

(test-begin "Axiom Phase N1 Typed LIR Capability Contracts & Meets (#1044)")

;;; -----------------------------------------------------------------------
;;; Group 1: Valid Typed LIR Contracts, Borrow Capabilities & Decreases Rank
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: Valid Typed LIR Contracts & Meets Verification ---\n")

(let* ((contract-copy
        '(define-lir-contract safe_buf_copy
           (:reg-types ((%rdi ptr) (%rsi ptr) (%rcx u64)))
           (:borrow ((%rdi 64 rw) (%rsi 32 ro)))
           (:decreases %rcx)))
       (valid-loop
        '((%label L_loop)
          (%cmp %rcx 0)
          (%jump-cond je L_done)
          (%load %rax %rsi 8)
          (%store %rdi 16 %rax)
          (%sub %rcx 1)
          (%jump L_loop)
          (%label L_done)
          (%ret)))
       (res (axiom-check-lir-meets 'safe_buf_copy valid-loop contract-copy '())))
  (assert-true  "1.1a valid contract schema passes axiom-valid-lir-contract?"
                (axiom-valid-lir-contract? contract-copy))
  (assert-true  "1.1b valid rw/ro borrow + decreases loop passes Meets" (car res))
  (assert-true  "1.1c genuine *proof-seal-cap* with :meets-verified emitted"
                (and (proof-valid-seal? (list-ref (cadr res) 2))
                     (proof-seal-has-attr? (list-ref (cadr res) 2) ':meets-verified))))

;;; -----------------------------------------------------------------------
;;; Group 2: Security Rejections (AXIOM-MEETS-001 / 002 / 003)
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: Borrow, Decreases Rank & Forged Seal Rejections ---\n")

(let ((c-base '(define-lir-contract buf_chk
                 (:reg-types ((%rdi ptr) (%rsi ptr) (%rcx u64)))
                 (:borrow ((%rdi 64 rw) (%rsi 32 ro)))
                 (:decreases %rcx))))
  ;; 2.1 Write to read-only borrow (%rsi is ro)
  (let ((r-ro (axiom-check-lir-meets
               'buf_chk
               '((%store %rsi 0 %rax) (%ret))
               c-base '())))
    (assert-false "2.1a write to ro borrow rejected" (car r-ro))
    (assert-equal "2.1b code is AXIOM-MEETS-001" 'AXIOM-MEETS-001 (car (cadr r-ro)))
    (assert-equal "2.1c reason is write-to-ro-borrow" 'write-to-ro-borrow (cadr (cadr r-ro))))

  ;; 2.2 Borrow out-of-bounds positive (32 + 8 > 32) and negative (-8 < 0)
  (let ((r-oob-hi (axiom-check-lir-meets 'buf_chk '((%load %rax %rsi 32) (%ret)) c-base '()))
        (r-oob-lo (axiom-check-lir-meets 'buf_chk '((%store %rdi -8 %rax) (%ret)) c-base '())))
    (assert-false "2.2a borrow upper OOB (32+8 > 32) rejected" (car r-oob-hi))
    (assert-equal "2.2b reason is borrow-oob-access" 'borrow-oob-access (cadr (cadr r-oob-hi)))
    (assert-false "2.2c borrow negative offset (-8 < 0) rejected" (car r-oob-lo)))

  ;; 2.3 Mutable borrow aliasing ((%rdi 64 rw) (%rdi 32 ro))
  (let* ((c-alias '(define-lir-contract bad_alias
                     (:reg-types ((%rdi ptr)))
                     (:borrow ((%rdi 64 rw) (%rdi 32 ro)))))
         (r-al (axiom-check-lir-meets 'bad_alias '((%mov %rax 0) (%ret)) c-alias '())))
    (assert-false "2.3a mutable borrow alias rejected" (car r-al))
    (assert-equal "2.3b reason is mutable-borrow-alias" 'mutable-borrow-alias (cadr (cadr r-al))))

  ;; 2.4 Non-decreasing rank (%add %rcx 1 instead of %sub) & missing decreases on loop
  (let* ((r-inc (axiom-check-lir-meets
                 'buf_chk
                 '((%label L_inf) (%cmp %rcx 0) (%jump-cond je L_exit) (%add %rcx 1) (%jump L_inf) (%label L_exit) (%ret))
                 c-base '()))
         (c-nodec '(define-lir-contract no_dec
                     (:reg-types ((%rdi ptr)))
                     (:borrow ((%rdi 64 rw)))))
         (r-missing (axiom-check-lir-meets
                     'no_dec
                     '((%label L_l) (%sub %rcx 1) (%jump L_l) (%ret))
                     c-nodec '())))
    (assert-false "2.4a non-decreasing rank rejected" (car r-inc))
    (assert-equal "2.4b code is AXIOM-MEETS-002" 'AXIOM-MEETS-002 (car (cadr r-inc)))
    (assert-equal "2.4c reason is non-decreasing-rank" 'non-decreasing-rank (cadr (cadr r-inc)))
    (assert-false "2.4d loop missing :decreases rejected" (car r-missing))
    (assert-equal "2.4e reason is missing-decreases-rank" 'missing-decreases-rank (cadr (cadr r-missing))))

  ;; 2.5 Forged :meets-verified / %proof-seal in instructions rejected (CWE-807)
  (let* ((fake-cap (make-vector 1 '%proof-seal-cap))
         (r-forged (axiom-check-lir-meets
                    'buf_chk
                    (list '(%mov %rax 0) (list '%proof-seal fake-cap '(:meets-verified) '(%nop)) '(%ret))
                    c-base '())))
    (assert-false "2.5a forged %proof-seal rejected" (car r-forged))
    (assert-equal "2.5b code is AXIOM-MEETS-003" 'AXIOM-MEETS-003 (car (cadr r-forged)))))

;;; -----------------------------------------------------------------------
;;; Group 3: Proven Bounds-Check Elimination (BCE) & Sealing
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Proven Bounds-Check Elimination (BCE) ---\n")

(let* ((c-bce '(define-lir-contract safe_bce
                 (:reg-types ((%rdi ptr)))
                 (:borrow ((%rdi 64 rw)))))
       (insts-ok '((%bounds-check %rdi 16 64 L_trap)
                   (%store %rdi 16 42)
                   (%ret)))
       (res-ok (axiom-eliminate-proven-bounds-checks insts-ok c-bce))
       (insts-oob '((%bounds-check %rdi 60 64 L_trap)
                    (%store %rdi 16 42)
                    (%ret)))
       (res-oob (axiom-eliminate-proven-bounds-checks insts-oob c-bce)))
  (assert-equal "3.1a proven bounds check eliminated" 'eliminated (car res-ok))
  (assert-equal "3.1b 1 check removed" 1 (list-ref res-ok 2))
  (assert-true  "3.1c sealed with :meets-verified & :bounds-checked"
                (and (proof-seal-has-attr? (list-ref res-ok 3) ':meets-verified)
                     (proof-seal-has-attr? (list-ref res-ok 3) ':bounds-checked)))
  (assert-equal "3.2 unprovable bounds check at off=60 NOT removed" 0 (list-ref res-oob 2)))

;;; -----------------------------------------------------------------------
;;; Group 4: Kernel Meets Hook, LIR Verifier & 120_alias_escape Integration
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: Kernel Meets Hook, LIR Verifier & Alias Escape Integration ---\n")

(axiom-reset-lir-contracts!)
(axiom-meets-hooks-clear!)

(let ((c-reg '(define-lir-contract safe_fn_n1
                (:reg-types ((%rdi ptr) (%rsi ptr)))
                (:borrow ((%rdi 64 rw) (%rsi 64 ro))))))
  (assert-true "4.1 contract registration succeeds" (and (axiom-register-lir-contract! c-reg) #t))
  (assert-true "4.2 lir-verify-function-contract accepts safe body"
               (lir-verify-function-contract 'safe_fn_n1 '((%load %rax %rsi 0) (%store %rdi 0 %rax))))
  (assert-false "4.3 lir-verify-function-contract rejects ro write"
                (lir-verify-function-contract 'safe_fn_n1 '((%store %rsi 0 1))))

  (axiom-install-typed-lir-meets-hook!)
  (let ((tot-ok (axiom-equiv-verify-total
                 'safe_fn_n1
                 '((%load %rax %rsi 0) (%store %rdi 0 %rax))
                 '((%load %rax %rsi 0) (%store %rdi 0 %rax))
                 'sysv-amd64-obs 64 #f '()))
        (tot-bad (axiom-equiv-verify-total
                  'safe_fn_n1
                  '((%store %rsi 0 1))
                  '((%store %rsi 0 1))
                  'sysv-amd64-obs 64 #f '())))
    (assert-equal "4.4 TotalEquiv accepts when registered Meets contract holds" 'proved (car tot-ok))
    (assert-equal "4.5a TotalEquiv rejects when registered Meets contract violated" 'rejected (car tot-bad))
    (assert-equal "4.5b rejection reason is meets-failed" 'meets-failed (cadr tot-bad))))

;; 4.6 FBIP / escape analysis borrow hints from 120_alias_escape.scm
(let ((hints (alias-export-borrow-hints '(%function leaf_sum (buf idx) (if (pair? buf) (zero? idx) #f))))
      (hints-esc (alias-export-borrow-hints '(%function esc_fn (buf idx) (begin (set-car! buf 1) (zero? idx))))))
  (assert-true "4.6a alias-export-borrow-hints identifies non-escaped params"
               (and (assq 'buf hints) (assq 'idx hints) #t))
  (assert-true "4.6b escaped buf excluded while non-escaped idx kept"
               (and (not (assq 'buf hints-esc)) (assq 'idx hints-esc) #t)))

;; 4.7 SAST rule catalog registration
(assert-true "4.7a AXIOM-MEETS-001 registered" (and (lookup-sast-rule 'AXIOM-MEETS-001) #t))
(assert-true "4.7b AXIOM-MEETS-002 registered" (and (lookup-sast-rule 'AXIOM-MEETS-002) #t))
(assert-true "4.7c AXIOM-MEETS-003 registered" (and (lookup-sast-rule 'AXIOM-MEETS-003) #t))

(axiom-meets-hooks-clear!)
(axiom-reset-lir-contracts!)

;;; -----------------------------------------------------------------------
;;; Group 5: Separation Logic Frame Rule (:modifies / :preserves) (#1062)
;;; -----------------------------------------------------------------------
(display "\n--- Group 5: Separation Logic Frame Rule (:modifies / :preserves) (#1062) ---\n")

(let* ((frame-ok-c
        '(define-lir-contract frame_fn_ok
           (:reg-types ((%rdi ptr) (%rsi ptr)))
           (:borrow ((%rdi 64 rw) (%rsi 64 ro)))
           (:modifies ((%rdi 0 32)))
           (:preserves ((%rsi 0 64) (%rdi 32 64)))))
       (frame-bad-disj-c
        '(define-lir-contract frame_fn_overlap
           (:modifies ((%rdi 0 32)))
           (:preserves ((%rdi 16 48)))))
       (ok-body  '((%load %rax %rsi 0) (%store %rdi 0 %rax) (%store %rdi 8 77) (%ret)))
       (bad-pres '((%store %rsi 8 99) (%ret)))
       (bad-undec '((%store %rdi 40 99) (%ret)))
       (bad-other '((%store %rdx 0 11) (%ret)))
       (res-ok    (axiom-check-lir-meets 'frame_fn_ok ok-body frame-ok-c '()))
       (res-disj  (axiom-check-lir-meets 'frame_fn_overlap ok-body frame-bad-disj-c '()))
       (res-pres  (axiom-check-lir-meets 'frame_fn_ok bad-pres frame-ok-c '()))
       (res-undec (axiom-check-lir-meets 'frame_fn_ok bad-undec frame-ok-c '()))
       (res-other (axiom-check-lir-meets 'frame_fn_ok bad-other frame-ok-c '())))
  (assert-true  "5.1a valid :modifies / :preserves contract accepted" (axiom-valid-lir-contract? frame-ok-c))
  (assert-equal "5.1b extracted modifies region count" 1 (length (lir-contract-modifies frame-ok-c)))
  (assert-equal "5.1c extracted preserves region count" 2 (length (lir-contract-preserves frame-ok-c)))
  (assert-true  "5.1d writes strictly within :modifies pass axiom-check-lir-meets" (car res-ok))
  (assert-false "5.2a overlapping :modifies / :preserves rejected" (car res-disj))
  (assert-equal "5.2b reason is AXIOM-FRAME-001" 'AXIOM-FRAME-001 (car (cadr res-disj)))
  (assert-false "5.3a write to :preserves base (%rsi) rejected" (car res-pres))
  (assert-false "5.3b write to split-preserved tail (%rdi+40 in [32,64)) rejected" (car res-undec))
  (assert-equal "5.3c reason for :preserves tail write is AXIOM-FRAME-002" 'AXIOM-FRAME-002 (car (cadr res-undec)))
  (assert-false "5.4a undeclared base (%rdx) write rejected" (car res-other))

  ;; DAG Read-over-Write simplification driven by frame-preserved unary facts
  (let* ((facts (axiom-contract->unary-facts frame-ok-c))
         (fuel (cons 256 '()))
         (st-orig '((%load %rax %rsi 8) (%store %rdi 0 99) (%load %rcx %rsi 8)))
         (sym-expr '(sym-load
                      (sym-store
                        (sym-store (sym-mem init) (sym-addr (sym-in %rdi) 0) 99)
                        (sym-addr (sym-in %rdi) 16) 55)
                      (sym-addr (sym-in %rsi) 8)))
         (sym-tail '(sym-load
                      (sym-store (sym-mem init) (sym-addr (sym-in %rdi) 0) 99)
                      (sym-addr (sym-in %rdi) 40)))
         (norm-rsi (equiv-norm-expr sym-expr '() facts fuel))
         (norm-tail (equiv-norm-expr sym-tail '() facts fuel)))
    (assert-true  "5.5a axiom-contract->unary-facts emits frame-preserved facts"
                  (and (member '(frame-preserved %rsi 0 64) facts)
                       (member '(frame-preserved %rdi 32 64) facts)
                       #t))
    (assert-equal "5.5b Read-over-Write eliminates store to %rdi when reading preserved %rsi"
                  '(sym-load (sym-mem init) (sym-addr (sym-in %rsi) 8))
                  norm-rsi)
    (assert-equal "5.5c Read-over-Write eliminates store to [0,32) when reading preserved [32,64)"
                  '(sym-load (sym-mem init) (sym-addr (sym-in %rdi) 40))
                  norm-tail)))

(test-end)
