;;; =======================================================================
;;; Axiom Phase N2 Capability Unary Facts & Strict equiv_of_meets Suite
;;; Issue #1045 / Conforms to DSN-33-46 §3.1, §3.2, §3.3, §3.6
;;; Covers:
;;;   1. Capability borrow exclusivity -> disjoint-base / disjoint-range
;;;      Unary Facts -> Term DAG Read-over-Write simplification PASS
;;;   2. Absence of disjoint borrow rejects unsound store-load forwarding
;;;   3. Precondition implication P_L => P_R:
;;;      - Weakened P_R (<=u 100 => <=u 255) & trivial P_R=#t PASS
;;;      - Strengthened P_R (<=u 255 =/=> <=u 100 & #t =/=> <=u 255) REJECT
;;;   4. Strict Meets(c_L) /\ Meets(c_R) enforcement + :equiv-of-meets seal
;;; =======================================================================

(test-begin "Axiom Phase N2 Capability Unary Facts & Strict equiv_of_meets (#1045)")

;;; -----------------------------------------------------------------------
;;; Group 1: Capability Unary Facts -> Term DAG RoW Simplification
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: Capability Unary Facts -> Term DAG RoW ---\n")

(let* ((c-disjoint '(define-lir-contract buf_reorder
                      (:reg-types ((%rdi ptr) (%rsi ptr)))
                      (:borrow ((%rdi 64 rw) (%rsi 64 rw)))))
       (c-facts (axiom-contract->unary-facts c-disjoint))
       (df-facts (dataflow-export-unary-facts-with-contract
                  '((%mov %rcx 11) (%store (%mem %rdi 0) %rcx))
                  c-disjoint))
       (orig '((%store %rdi 0 11)
               (%store %rsi 0 22)
               (%load %rax %rdi 0)))
       (opt  '((%store %rsi 0 22)
               (%store %rdi 0 11)
               (%mov %rax 11)))
       (res-ok (axiom-equiv-of-meets-verify
                'buf_reorder orig opt c-disjoint c-disjoint 'sysv-amd64-obs 64 #f))
       ;; Same store reorder without disjoint rw borrow fails equivalence
       (res-no-borrow (axiom-equiv-verify-total
                       'buf_reorder orig opt 'sysv-amd64-obs 64 #f '())))
  (assert-true "1.1a capability contract exports disjoint-base/disjoint-range"
               (and (assq 'disjoint-base c-facts) (assq 'disjoint-range c-facts) #t))
  (assert-true "1.1b dataflow-export-unary-facts-with-contract merges df & cap facts"
               (and (assq 'in-range df-facts) (assq 'disjoint-range df-facts) #t))
  (assert-equal "1.2a equiv_of_meets discharges RoW reorder via capability facts"
                'proved (car res-ok))
  (assert-true "1.2b sealed with *proof-seal-cap* & :equiv-of-meets"
               (and (eq? (cadr res-ok) *proof-seal-cap*)
                    (proof-valid-seal? (list-ref res-ok 3))
                    (proof-seal-has-attr? (list-ref res-ok 3) ':equiv-of-meets)
                    (proof-seal-has-attr? (list-ref res-ok 3) ':equiv-verified)))
  (assert-equal "1.3 unguarded aliasing store-load forwarding rejected without borrow"
                'rejected (car res-no-borrow)))

;;; -----------------------------------------------------------------------
;;; Group 2: Strict Precondition Non-Strengthening (P_L => P_R)
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: Precondition Implication Verification (P_L => P_R) ---\n")

(let* ((orig-id '((%mov %rax %rdi) (%add %rax %rdi)))
       (opt-id  '((%mov %rax %rdi) (%shl %rax 1)))
       (c-tight '(define-lir-contract fn_pre
                   (:reg-types ((%rdi u64) (%rdx u64)))
                   (:borrow ((%rdi 64 rw)))
                   (:pre (<=u %rdx 100))))
       (c-weak  '(define-lir-contract fn_pre
                   (:reg-types ((%rdi u64) (%rdx u64)))
                   (:borrow ((%rdi 64 rw)))
                   (:pre (<=u %rdx 255))))
       (c-triv  '(define-lir-contract fn_pre
                   (:reg-types ((%rdi u64) (%rdx u64)))
                   (:borrow ((%rdi 64 rw)))))
       ;; Weakening (<=u 100) => (<=u 255) and (<=u 100) => #t must PASS
       (r-weaken (axiom-equiv-of-meets-verify 'fn_pre orig-id opt-id c-tight c-weak 'sysv-amd64-obs 64 #f))
       (r-triv   (axiom-equiv-of-meets-verify 'fn_pre orig-id opt-id c-tight c-triv 'sysv-amd64-obs 64 #f))
       ;; Strengthening (<=u 255) =/=> (<=u 100) and #t =/=> (<=u 255) must REJECT!
       (r-str1   (axiom-equiv-of-meets-verify 'fn_pre orig-id opt-id c-weak c-tight 'sysv-amd64-obs 64 #f))
       (r-str2   (axiom-equiv-of-meets-verify 'fn_pre orig-id opt-id c-triv c-weak 'sysv-amd64-obs 64 #f)))
  (assert-equal "2.1 weakened P_R (<=u 100 => <=u 255) passes equiv_of_meets" 'proved (car r-weaken))
  (assert-equal "2.2 trivial P_R=#t passes equiv_of_meets" 'proved (car r-triv))
  (assert-equal "2.3a strengthened P_R (<=u 255 =/=> <=u 100) rejected" 'rejected (car r-str1))
  (assert-equal "2.3b reason is precondition-strengthened" 'precondition-strengthened (cadr r-str1))
  (assert-equal "2.4a strengthened P_R (#t =/=> <=u 255) rejected" 'rejected (car r-str2))
  (assert-equal "2.4b reason is precondition-strengthened" 'precondition-strengthened (cadr r-str2)))

;;; -----------------------------------------------------------------------
;;; Group 3: Strict Meets(c_L) /\ Meets(c_R) Gate & Diagnostics
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Strict Meets(c_L) / Meets(c_R) Failure Blocking ---\n")

(let* ((c-ro '(define-lir-contract ro_chk
                (:reg-types ((%rdi ptr) (%rsi ptr)))
                (:borrow ((%rdi 64 rw) (%rsi 64 ro)))))
       (ok-code '((%load %rax %rsi 0) (%store %rdi 0 %rax)))
       (bad-ro  '((%store %rsi 0 1) (%load %rax %rsi 0) (%store %rdi 0 %rax)))
       (r-bad-l (axiom-equiv-of-meets-verify 'ro_chk bad-ro ok-code c-ro c-ro 'sysv-amd64-obs 64 #f))
       (r-bad-r (axiom-equiv-of-meets-verify 'ro_chk ok-code bad-ro c-ro c-ro 'sysv-amd64-obs 64 #f)))
  (assert-equal "3.1a Meets(c_L) failure rejected" 'rejected (car r-bad-l))
  (assert-equal "3.1b reason is meets-left-failed" 'meets-left-failed (cadr r-bad-l))
  (assert-equal "3.2a Meets(c_R) failure rejected" 'rejected (car r-bad-r))
  (assert-equal "3.2b reason is meets-right-failed" 'meets-right-failed (cadr r-bad-r))
  (assert-true  "3.3 AXIOM-EQUIV-OF-MEETS-FAIL SAST rule registered"
                (and (lookup-sast-rule 'AXIOM-EQUIV-OF-MEETS-FAIL) #t)))

(test-end)
