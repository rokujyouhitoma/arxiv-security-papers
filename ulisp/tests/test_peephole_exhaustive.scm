;;; =======================================================================
;;; Axiom Phase T1 Small-Bitwidth Exhaustive Peephole Verifier Suite (#1048)
;;; Conforms to DSN-33-42 §5, §8
;;; Covers:
;;;   1. W-bit arithmetic & %poison/%ub monotonic refinement (lir-sem-refines-w?)
;;;   2. Exhaustive verification of all Pass 133 & Pass 143 rules at W=4 & W=8
;;;   3. Concrete counterexample detection for unsound peephole rewrites:
;;;      - CF clobber (add r0,1 -> inc r0 when CF is live)
;;;      - Flag clobber (mov r0,0 -> xor r0,r0 when ZF is live)
;;;      - Sign-extension loss (movzx + movsxd -> movzx)
;;;      - Unsound concrete -> %poison introduction (shift by W)
;;;   4. CWE-400 combinatorial budget guard & 64-bit SMT-LIB2 (QF_BV) output
;;; =======================================================================

(test-begin "Axiom Phase T1 W-Bit Exhaustive Peephole Rule Verifier (#1048)")

(define (%pevt-str-contains? hay needle)
  (let ((hn (string-length hay))
        (nn (string-length needle)))
    (if (= nn 0)
        #t
        (let loop ((i 0))
          (cond
            ((> (+ i nn) hn) #f)
            ((string=? (substring hay i (+ i nn)) needle) #t)
            (else (loop (+ i 1))))))))

;;; -----------------------------------------------------------------------
;;; Group 1: W-Bit Semantics & %poison/%ub Monotonic Refinement (CWE-754)
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: W-Bit Arithmetic & %poison/%ub Refinement ---\n")

(assert-equal "1.1a 4-bit signed wrap 7+1 = -8" -8 (lir-sem-sW 4 (+ 7 1)))
(assert-equal "1.1b 4-bit unsigned 15 = -1 signed" -1 (lir-sem-sW 4 15))
(assert-equal "1.1c 8-bit signed wrap 127+1 = -128" -128 (lir-sem-sW 8 (+ 127 1)))
(assert-equal "1.2a %ub refines to concrete (#t)"
              #t (lir-sem-refines-w? 4 (lir-ub-val 'div-zero 'sdiv) 3))
(assert-equal "1.2b %poison refines to concrete (#t)"
              #t (lir-sem-refines-w? 4 (lir-poison-val 'shift-oob) 0))
(assert-equal "1.2c %poison cannot refine to %ub (#f)"
              #f (lir-sem-refines-w? 4 (lir-poison-val 'shift-oob) (lir-ub-val 'div-zero 'sdiv)))
(assert-equal "1.2d concrete cannot refine to %poison (#f)"
              #f (lir-sem-refines-w? 4 5 (lir-poison-val 'shift-oob)))
(assert-equal "1.2e concrete refines only to equal modulo 2^W (#t/#f)"
              #t (and (lir-sem-refines-w? 4 -1 15)
                      (not (lir-sem-refines-w? 4 3 4))))

;;; -----------------------------------------------------------------------
;;; Group 2: Exhaustive Pass 133 & Pass 143 Verification (W = 4 and W = 8)
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: Exhaustive Pass 133 & Pass 143 Verification (W=4, W=8) ---\n")

(let ((rules (get-registered-peephole-verif-rules))
      (res4  (verify-all-registered-peephole-rules 4))
      (res8  (verify-all-registered-peephole-rules 8)))
  (assert-true  "2.1 >= 15 Pass 133 + Pass 143 rules registered" (>= (length rules) 15))
  (assert-equal "2.2 all registered rules PASS exhaustively at W=4" 'ok (car res4))
  (assert-equal "2.3 verified count at W=4 equals registered rule count"
                (length rules) (length (cadr res4)))
  (assert-equal "2.4 all registered rules PASS exhaustively at W=8" 'ok (car res8))
  (assert-equal "2.5 verified count at W=8 equals registered rule count"
                (length rules) (length (cadr res8))))

;;; -----------------------------------------------------------------------
;;; Group 3: Concrete Counterexamples for Intentionally Unsound Rules
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Counterexample Detection on Unsound Peephole Rewrites ---\n")

(let* ((bug-cf-rule
        '(bug-add-to-inc-with-live-cf x86 1 (zf sf of cf)
          ((add r0 1)) ((inc r0))))
       (bug-flag-rule
        '(bug-zero-xor-with-live-zf x86 1 (zf)
          ((mov r0 0)) ((xor r0 r0))))
       (bug-sext-rule
        '(bug-drop-movsxd-after-movzx x86 1 ()
          ((movzx-half r0 r0) (movsxd-half r0 r0)) ((movzx-half r0 r0))))
       (bug-poison-rule
        '(bug-introduce-shift-poison lir 1 ()
          ((add r0 r0 0)) ((shl r0 r0 4))))
       (r-cf     (verify-peephole-rule-w bug-cf-rule 4 #t))
       (r-flag   (verify-peephole-rule-w bug-flag-rule 4 #t))
       (r-sext   (verify-peephole-rule-w bug-sext-rule 4 #t))
       (r-poison (verify-peephole-rule-w bug-poison-rule 4 #t)))
  (assert-equal "3.1 CF clobber (add r0,1 -> inc r0 with live CF) rejected"
                'counterexample (car r-cf))
  (assert-equal "3.2 Flag clobber (mov r0,0 -> xor r0,r0 with live ZF) rejected"
                'counterexample (car r-flag))
  (assert-equal "3.3 Sign-extension loss (movzx+movsxd -> movzx) rejected at W=4"
                'counterexample (car r-sext))
  (assert-equal "3.4 Unsound concrete -> %poison shift-by-W rejected"
                'counterexample (car r-poison)))

;;; -----------------------------------------------------------------------
;;; Group 4: CWE-400 Budget Guard & 64-Bit SMT-LIB2 (QF_BV) Output
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: CWE-400 Combinatorial Budget & QF_BV SMT-LIB2 Export ---\n")

(let* ((heavy-rule '(heavy-3op lir 3 () ((add r0 r1 r2)) ((add r0 r2 r1))))
       (budget-res (verify-peephole-rule-w heavy-rule 8 #t))
       (sample-rule (car (get-registered-peephole-verif-rules)))
       (smt2 (rewrite-rule->smt2 sample-rule)))
  (assert-equal "4.1 arity=3 at W=8 triggers CWE-400 budget-exceeded fail-closed"
                'error (car budget-res))
  (assert-equal "4.2 budget error tag matches" 'budget-exceeded (cadr budget-res))
  (assert-true  "4.3 QF_BV SMT-LIB2 export contains set-logic, BitVec 64, check-sat"
                (and (string? smt2)
                     (%pevt-str-contains? smt2 "(set-logic QF_BV)")
                     (%pevt-str-contains? smt2 "(_ BitVec 64)")
                     (%pevt-str-contains? smt2 "(check-sat)"))))

(test-end)
