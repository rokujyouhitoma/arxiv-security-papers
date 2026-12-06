;;; =======================================================================
;;; Embedded Proof Verifier v2 Test Suite (Issue #1016 / DSN-33-46)
;;; Covers:
;;;   1. Straight-line & Branching PartialEquiv (sym-step + mod 2^64 DAG)
;;;   2. Unsound Rewrite Rejection, Counterexample Diagnostic & Forged Seal
;;;   3. Loop Cut-Point Certificate (define-equiv-certificate), Rewrite
;;;      Lemma, Unary Fact Non-Alias Reuse & TotalEquiv (equiv-of-meets)
;;;   4. AI Superopt Candidate Gate, Lean 4 Export & Loose-Coupling Boundary
;;; =======================================================================

(test-begin "Embedded Proof Verifier v2: Relational Equivalence & AI Superopt (#1016)")

(define (equiv-str-contains? hay needle)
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
;;; Group 1: Straight-line & Branching PartialEquiv + Pass 133/143 Peepholes
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: Straight-Line, Strength Reduction, Store-Load & Branch PartialEquiv ---\n")

;; 1.1 Strength reduction: (shl %rdi 1) == (add %rdi %rdi) == (mul %rdi 2)
(let* ((orig '((%mov %ret %arg0) (%mul %ret 2)))
       (opt  '((%mov %ret %arg0) (%shl %ret 1)))
       (res  (proof-verify-partial-equiv orig opt '(%ret) '())))
  (assert-equal "1.1a mul 2 == shl 1 proved" 'proved (car res))
  (assert-true  "1.1b genuine *proof-seal-cap* minted" (eq? (cadr res) *proof-seal-cap*)))

(let* ((orig '((%mov %ret %arg0) (%add %ret %arg0)))
       (opt  '((%mov %ret %arg0) (%shl %ret 1)))
       (res  (proof-verify-partial-equiv orig opt '(%ret) '())))
  (assert-equal "1.2 add x x == shl x 1 proved" 'proved (car res)))

;; 1.3 Peephole identities: + 0, xor x x => 0, mod 2^64 constant folding
(let* ((orig '((%mov %ret %arg0) (%add %ret 0) (%xor %tmp2 %tmp2)))
       (opt  '((%mov %ret %arg0) (%mov %tmp2 0)))
       (res  (proof-verify-partial-equiv orig opt '(%ret %tmp2) '())))
  (assert-equal "1.3 +0 & self-xor elimination proved" 'proved (car res)))

;; 1.4 Independent store reordering & store-to-load forwarding via Unary Facts
(let* ((prog-insts '((%store (%mem %arg0 0) %arg1)
                     (%store (%mem %arg0 8) %arg2)
                     (%load %ret (%mem %arg0 0))))
       (facts (dataflow-export-unary-facts prog-insts))
       (opt-insts '((%store (%mem %arg0 8) %arg2)
                    (%store (%mem %arg0 0) %arg1)
                    (%mov %ret %arg1)))
       (res (proof-verify-partial-equiv prog-insts opt-insts '(%ret) facts)))
  (assert-true "1.4a Unary non-alias facts exported" (pair? facts))
  (assert-equal "1.4b Store reorder + store-load forward proved" 'proved (car res)))

;; 1.5 Branching CFG Path Condition Equivalence
(let* ((orig '((%cmp %arg0 0)
               (%jump-cond je L_then)
               (%mov %ret %arg0)
               (%mul %ret 4)
               (%jump L_end)
               (%label L_then)
               (%mov %ret 0)
               (%label L_end)))
       (opt  '((%cmp %arg0 0)
               (%jump-cond je L_then)
               (%mov %ret %arg0)
               (%shl %ret 2)
               (%jump L_end)
               (%label L_then)
               (%xor %ret %ret)
               (%label L_end)))
       (res (proof-verify-partial-equiv orig opt '(%ret) '())))
  (assert-equal "1.5 Branching CFG PartialEquiv across all leaves proved" 'proved (car res)))

;;; -----------------------------------------------------------------------
;;; Group 2: Unsound Rewrite Rejection, Counterexample & Forged Seal Defense
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: Unsound Candidate Rejection, Diagnostics & Forged Seal ---\n")

(reset-diagnostic-state!)
(set-diagnostic-format-mode! 'sexpr)

;; 2.1 Unsound: mul x 3 vs shl x 1
(let* ((orig '((%mov %ret %arg0) (%mul %ret 3)))
       (bad  '((%mov %ret %arg0) (%shl %ret 1)))
       (res  (proof-verify-partial-equiv orig bad '(%ret) '())))
  (assert-equal "2.1a Unsound (mul 3) vs (shl 1) rejected" 'rejected (car res))
  (assert-true  "2.1b Counterexample diagnostic recorded"
                (pair? (diagnostic-collected-list))))

;; 2.2 Unsound store-load forwarding without non-aliasing fact when pointers may alias
(let* ((orig '((%store (%mem %arg0 0) 10)
               (%store (%mem %arg1 0) 20)
               (%load %ret (%mem %arg0 0))))
       (bad  '((%store (%mem %arg0 0) 10)
               (%store (%mem %arg1 0) 20)
               (%mov %ret 10)))
       (res  (proof-verify-partial-equiv orig bad '(%ret) '())))
  (assert-equal "2.2 Possibly-aliasing store forwarding rejected" 'rejected (car res)))

;; 2.3 Forged *proof-seal-cap* inside candidate rejected immediately (CWE-345)
(let* ((orig '((%mov %ret %arg0)))
       (forged (list '(%mov %ret %arg0)
                     (list '%proof-seal (vector '%proof-seal-cap) '(:loop-equiv) '(%nop))))
       (res (proof-verify-partial-equiv orig forged '(%ret) '())))
  (assert-equal "2.3 Forged *proof-seal-cap* rejected (CWE-345)" 'rejected (car res))
  (assert-equal "2.3b Rejected reason is forged-seal" 'forged-seal (cadr res)))

;;; -----------------------------------------------------------------------
;;; Group 3: Loop Certificates, Rewrite Lemmas & TotalEquiv (equiv-of-meets)
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Loop Certificates, Rewrite Lemmas & TotalEquiv (equiv-of-meets) ---\n")

(reset-proof-state!)
;; Register algebraic carry/associativity lemma for loop invariant normalization
(proof-register-rewrite-lemma! 'add-const-2 '(sym-add (sym-add ?x 1) 1) '(sym-add ?x 2))

(let* ((orig-loop '((%mov %ret 0)
                    (%label L_loop)
                    (%add %ret 1)
                    (%add %ret 1)
                    (%jump L_loop)
                    (%mov %tmp2 %ret)))
       (opt-loop  '((%mov %ret 0)
                    (%label L_loop)
                    (%add %ret 2)
                    (%jump L_loop)
                    (%mov %tmp2 %ret)))
       (cert '(define-equiv-certificate loop_unroll_step
                (:cut-point L_loop)
                (:invariant ((%ret . %ret)))
                (:obs-regs (%tmp2))))
       ;; Uncertified loop must FAIL TotalEquiv termination gate
       (res-nocert (proof-verify-total-equiv 'loop_fn orig-loop opt-loop '(%tmp2) #f '()))
       ;; Certified loop passes LoopEquiv + TotalEquiv (equiv-of-meets)
       (res-total  (proof-verify-total-equiv 'loop_fn orig-loop opt-loop '(%tmp2) cert '())))
  (assert-equal "3.1 Uncertified loop rejected for TotalEquiv" 'rejected (car res-nocert))
  (assert-equal "3.2a Certified loop passes TotalEquiv (equiv-of-meets)" 'proved (car res-total))
  (assert-true  "3.2b Genuine *proof-seal-cap* attached to TotalEquiv result"
                (and (eq? (cadr res-total) *proof-seal-cap*)
                     (proof-valid-seal? (list-ref res-total 3)))))

;; Loop register renaming invariant ((%rax . %r8))
(let* ((orig-ren '((%mov %ret 0)
                   (%label L_ren)
                   (%add %ret 1)
                   (%jump L_ren)
                   (%mov %arg2 %ret)))
       (opt-ren  '((%mov %arg4 0)
                   (%label L_ren)
                   (%add %arg4 1)
                   (%jump L_ren)
                   (%mov %arg2 %arg4)))
       (cert-ren '(define-equiv-certificate loop_reg_rename
                    (:cut-point L_ren)
                    (:invariant ((%ret . %arg4)))
                    (:obs-regs (%arg2))))
       (res-ren (proof-verify-equiv-certificate cert-ren orig-ren opt-ren '())))
  (assert-equal "3.3 Register-renaming loop certificate proved" 'proved (car res-ren)))

;;; -----------------------------------------------------------------------
;;; Group 4: Verified AI Superopt Adoption, Lean 4 Export & Loose Coupling
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: Verified AI Superopt Gate, Lean 4 Export & Loose Coupling ---\n")

(let* ((orig '((%mov %ret %arg0) (%mul %ret 8)))
       (good '((%mov %ret %arg0) (%shl %ret 3)))
       (bad  '((%mov %ret %arg0) (%shl %ret 2)))
       (acc  (proof-verify-superopt-candidate 'hot_mul8 orig good '(%ret) #f '()))
       (rej  (proof-verify-superopt-candidate 'hot_mul8 orig bad  '(%ret) #f '()))
       (lean4 (proof-export-lean4-obligation 'hot_mul8_equiv orig good '(%ret))))
  (assert-equal "4.1a Superopt gate accepts sound candidate with sealed AST"
                'accepted (car acc))
  (assert-true  "4.1b Accepted AST carries valid *proof-seal-cap*"
                (proof-valid-seal? (cadr acc)))
  (assert-equal "4.2 Superopt gate rejects unsound candidate"
                'rejected (car rej))
  (assert-true  "4.3 Lean 4 obligation string exported cleanly"
                (and (equiv-str-contains? lean4 "theorem hot_mul8_equiv")
                     (equiv-str-contains? lean4 "BitVec 64")
                     (equiv-str-contains? lean4 "decide_or_bv_decide"))))

(test-end)
