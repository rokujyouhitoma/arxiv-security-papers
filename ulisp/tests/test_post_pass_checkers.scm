;;; =======================================================================
;;; Post-Pass O(V+E) Result Checkers Test Suite (Issue #1052 / DSN-33-42 §7)
;;; Covers:
;;;   1. verify-ssa-dominance-and-phis (Cooper-Harvey-Kennedy doms, single-def, block-args)
;;;   2. verify-regalloc-equivalence    (Rideau & Leroy symbolic location map + ABI/clobber/sp)
;;;   3. verify-safepoint-stackmaps     (Backward managed slot liveness vs stackmap bitmap)
;;;   4. O(V+E) 100-block CFG scale test + unified gate + hook integration
;;; =======================================================================

(test-begin "Post-Pass O(V+E) Result Checkers (Issue #1052)")

;;; -----------------------------------------------------------------------
;;; Group 1: SSA Dominance, Single-Def & Block-Arg Parity Checker
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: verify-ssa-dominance-and-phis ---\n")

(define *ssa-valid-prog*
  '(%lir-program
    (strings ())
    (stackmaps ())
    (%lir-functions
     (%lir-function diamond_ssa (params ()) (frame-size 16)
       (body
        (%block .L_entry ()
          (%mov (%reg v0) 10)
          (%cmp (%reg v0) 5)
          (%jump-if (%flags) .L_then ((%reg v0)) .L_else ((%reg v0))))
        (%block .L_then (vt)
          (%add (%reg v1) (%reg vt) 1)
          (%jump .L_join ((%reg v1))))
        (%block .L_else (ve)
          (%sub (%reg v2) (%reg ve) 1)
          (%jump .L_join ((%reg v2))))
        (%block .L_join (vj)
          (%mov %ret (%reg vj))
          (%return)))))
    (%lir-main (frame-size 16)
      (body (%direct-call diamond_ssa 16 #f) (%return %ret)))))

(define *ssa-loop-prog*
  '(%lir-program
    (strings ())
    (stackmaps ())
    (%lir-functions
     (%lir-function loop_ssa (params ()) (frame-size 16)
       (body
        (%block .L_entry ()
          (%mov (%reg v0) 0)
          (%jump .L_hdr ((%reg v0))))
        (%block .L_hdr (vi)
          (%cmp (%reg vi) 10)
          (%jump-if (%flags) .L_body ((%reg vi)) .L_exit ((%reg vi))))
        (%block .L_body (vb)
          (%add (%reg vnext) (%reg vb) 1)
          (%jump .L_hdr ((%reg vnext))))
        (%block .L_exit (vres)
          (%mov %ret (%reg vres))
          (%return)))))
    (%lir-main (frame-size 16)
      (body (%direct-call loop_ssa 16 #f) (%return %ret)))))

(let ((r1 (verify-ssa-dominance-and-phis *ssa-valid-prog*))
      (r2 (verify-ssa-dominance-and-phis *ssa-loop-prog*)))
  (assert-equal "1.1 Valid diamond SSA passes" #t (car r1))
  (assert-equal "1.2 Diamond SSA counted 4 blocks" 4 (cdr (assq 'blocks (caddr r1))))
  (assert-equal "1.3 Valid loop SSA passes" #t (car r2)))

;; Test real C99 lowered through lir-to-mir-ssa
(let* ((c-src "
int main(void) {
  int acc = 0;
  for (int i = 0; i < 5; i++) {
    if ((i & 1) == 0) acc += i * 3; else acc += i + 1;
  }
  return acc;
}
")
       (lir (c99-compile-string-to-lir c-src "<ssa_real>" '((opt-level . 0))))
       (mir (lir-to-mir-ssa lir))
       (r3 (verify-ssa-dominance-and-phis mir)))
  (assert-equal "1.4 Real C99 lowered to MIR SSA passes checker" #t (car r3)))

;; Negative 1: Non-dominated use across diamond branches (v1 defined in .L_then used in .L_else)
(let* ((bad-dom
        '(%lir-program
          (strings ()) (stackmaps ())
          (%lir-functions
           (%lir-function bad_dom_fn (params ()) (frame-size 16)
             (body
              (%block .L_entry ()
                (%mov (%reg v0) 1)
                (%cmp (%reg v0) 0)
                (%jump-if (%flags) .L_then () .L_else ()))
              (%block .L_then ()
                (%mov (%reg v1) 42)
                (%jump .L_join ()))
              (%block .L_else ()
                (%mov (%reg v2) (%reg v1))
                (%jump .L_join ()))
              (%block .L_join ()
                (%mov %ret 0)
                (%return)))))
          (%lir-main (frame-size 16) (body (%return)))))
       (res (verify-ssa-dominance-and-phis bad-dom)))
  (assert-equal "1.5 Rejects non-dominated vreg use" #f (car res))
  (assert-equal "1.6 Reason is ssa-dominance-violation" 'ssa-dominance-violation (cadr res)))

;; Negative 2: Block-arg arity mismatch on %jump
(let* ((bad-phi
        '(%lir-program
          (strings ()) (stackmaps ())
          (%lir-functions
           (%lir-function bad_phi_fn (params ()) (frame-size 16)
             (body
              (%block .L_entry ()
                (%mov (%reg v0) 7)
                (%jump .L_join ((%reg v0) (%reg v0))))
              (%block .L_join (x)
                (%mov %ret (%reg x))
                (%return)))))
          (%lir-main (frame-size 16) (body (%return)))))
       (res (verify-ssa-dominance-and-phis bad-phi)))
  (assert-equal "1.7 Rejects %block edge arg arity mismatch" #f (car res))
  (assert-equal "1.8 Reason is ssa-phi-arity-mismatch" 'ssa-phi-arity-mismatch (cadr res)))

;; Negative 3: Duplicate SSA definition of same vreg
(let* ((bad-dup
        '(%lir-program
          (strings ()) (stackmaps ())
          (%lir-functions
           (%lir-function bad_dup_fn (params ()) (frame-size 16)
             (body
              (%block .L_entry ()
                (%mov (%reg v0) 1)
                (%mov (%reg v0) 2)
                (%mov %ret (%reg v0))
                (%return)))))
          (%lir-main (frame-size 16) (body (%return)))))
       (res (verify-ssa-dominance-and-phis bad-dup)))
  (assert-equal "1.9 Rejects duplicate SSA vreg definition" #f (car res))
  (assert-equal "1.10 Reason is ssa-duplicate-def" 'ssa-duplicate-def (cadr res)))

;;; -----------------------------------------------------------------------
;;; Group 2: Regalloc Symbolic Equivalence Checker
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: verify-regalloc-equivalence ---\n")

(let* ((pre-valid
        '((%mov %arg0 42)
          (%store %sp -8 %arg0)
          (%add %arg0 1)
          (%load %arg1 %sp -8)
          (%mov %ret %arg1)
          (%return)))
       (post-valid
        '((%mov %arg0 42)
          (%mov %tmp2 %arg0)
          (%add %arg0 1)
          (%mov %arg1 %tmp2)
          (%mov %ret %arg1)
          (%return)))
       (res (verify-regalloc-equivalence pre-valid post-valid)))
  (assert-equal "2.1 Valid stack-slot -> callee-saved %tmp2 promotion passes" #t (car res)))

;; Valid reload after call
(let* ((pre-call-ok
        '((%mov %arg0 9)
          (%store %sp -8 %arg0)
          (%direct-call helper 16 #f)
          (%load %arg1 %sp -8)
          (%mov %ret %arg1)
          (%return)))
       (post-call-ok
        '((%mov %arg0 9)
          (%store %sp -8 %arg0)
          (%direct-call helper 16 #f)
          (%load %arg1 %sp -8)
          (%mov %ret %arg1)
          (%return)))
       (res (verify-regalloc-equivalence pre-call-ok post-call-ok)))
  (assert-equal "2.2 Unpromoted reload across call passes" #t (car res)))

;; Negative 1: Promoted register clobbered before read
(let* ((pre-clob
        '((%mov %arg0 11)
          (%store %sp -8 %arg0)
          (%load %arg1 %sp -8)
          (%return)))
       (post-clob
        '((%mov %arg0 11)
          (%mov %tmp2 %arg0)
          (%mov %tmp2 999)
          (%mov %arg1 %tmp2)
          (%return)))
       (res (verify-regalloc-equivalence pre-clob post-clob)))
  (assert-equal "2.3 Rejects clobbered promoted register" #f (car res))
  (assert-equal "2.4 Reason is regalloc-clobbered-value" 'regalloc-clobbered-value (cadr res)))

;; Negative 2: Caller-saved register held promoted across %direct-call without spill
(let* ((pre-call
        '((%mov %arg0 12)
          (%store %sp -8 %arg0)
          (%direct-call helper 16 #f)
          (%load %arg1 %sp -8)
          (%return)))
       (post-call
        '((%mov %arg0 12)
          (%mov %arg3 %arg0)
          (%direct-call helper 16 #f)
          (%mov %arg1 %arg3)
          (%return)))
       (res (verify-regalloc-equivalence pre-call post-call)))
  (assert-equal "2.5 Rejects caller-saved promoted reg held across call" #f (car res))
  (assert-equal "2.6 Reason is regalloc-caller-saved-across-call" 'regalloc-caller-saved-across-call (cadr res)))

;; Negative 3: %sp corrupted by arbitrary scratch arithmetic
(let* ((pre-sp '((%mov %ret 0) (%return)))
       (bad-sp '((%mov %sp 42) (%mov %ret 0) (%return)))
       (res (verify-regalloc-equivalence pre-sp bad-sp)))
  (assert-equal "2.7 Rejects %sp corruption in post-regalloc LIR" #f (car res))
  (assert-equal "2.8 Reason is regalloc-sp-corrupted" 'regalloc-sp-corrupted (cadr res)))

;;; -----------------------------------------------------------------------
;;; Group 3: GC Safepoint Stackmap Liveness Checker
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: verify-safepoint-stackmaps ---\n")

;; frame-size = 16 -> k=0 is off=-16, k=1 is off=-8 -> both live = bitmap 3
(let* ((valid-sm-prog
        '(%lir-program
          (strings ())
          (stackmaps ((__safepoint_1 16 3)))
          (%lir-functions
           (%lir-function gc_fn (params ()) (frame-size 16)
             (body
              (%label .L0)
              (%store %sp -16 %arg0)
              (%store %sp -8 %arg1)
              (%direct-call alloc_helper 16 __safepoint_1)
              (%load %arg0 %sp -16)
              (%load %arg1 %sp -8)
              (%add %arg0 %arg1)
              (%mov %ret %arg0)
              (%return))))
          (%lir-main (frame-size 16) (body (%direct-call gc_fn 16 #f) (%return %ret)))))
       (res (verify-safepoint-stackmaps valid-sm-prog)))
  (assert-equal "3.1 Valid stackmap covering live managed slots passes" #t (car res))
  (assert-equal "3.2 Audited 1 safepoint" 1 (cdr (assq 'safepoints (caddr res)))))

;; Dead slot before safepoint (or raw C99 int32 slot) need not be marked
(let* ((raw-and-dead-prog
        '(%lir-program
          (strings ())
          (stackmaps ((__safepoint_2 24 2))) ;; frame=24: -24 (k=0 raw dead/i32), -16 (k=1 live ptr bit 2)
          (%lir-functions
           (%lir-function gc_mixed (params ()) (frame-size 24)
             (body
              (%label .L0)
              (%store-typed i32 %sp -24 %arg0)
              (%store %sp -16 %arg1)
              (%direct-call alloc_helper 24 __safepoint_2)
              (%load-typed i32 %arg2 %sp -24)
              (%load %arg1 %sp -16)
              (%mov %ret %arg1)
              (%return))))
          (%lir-main (frame-size 16) (body (%return)))))
       (res (verify-safepoint-stackmaps raw-and-dead-prog)))
  (assert-equal "3.3 Stackmap ignores raw i32 slot and validates managed slot" #t (car res)))

;; Negative 1: Live managed pointer slot (-8, bit k=1) missing from bitmap (bitmap=1 only marks -16)
(let* ((missing-bit-prog
        '(%lir-program
          (strings ())
          (stackmaps ((__safepoint_bad 16 1)))
          (%lir-functions
           (%lir-function gc_leak (params ()) (frame-size 16)
             (body
              (%label .L0)
              (%store %sp -16 %arg0)
              (%store %sp -8 %arg1)
              (%direct-call alloc_helper 16 __safepoint_bad)
              (%load %arg0 %sp -16)
              (%load %arg1 %sp -8)
              (%mov %ret %arg1)
              (%return))))
          (%lir-main (frame-size 16) (body (%return)))))
       (res (verify-safepoint-stackmaps missing-bit-prog)))
  (assert-equal "3.4 Rejects safepoint missing live managed pointer bit in bitmap" #f (car res))
  (assert-equal "3.5 Reason is stackmap-missing-live-root" 'stackmap-missing-live-root (cadr res)))

;; Negative 2: Referenced safepoint label missing from (stackmaps ...) clause
(let* ((missing-lbl-prog
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions
           (%lir-function gc_nolbl (params ()) (frame-size 16)
             (body
              (%label .L0)
              (%store %sp -8 %arg0)
              (%direct-call alloc_helper 16 __safepoint_missing)
              (%load %arg0 %sp -8)
              (%return))))
          (%lir-main (frame-size 16) (body (%return)))))
       (res (verify-safepoint-stackmaps missing-lbl-prog)))
  (assert-equal "3.6 Rejects missing safepoint label in stackmaps table" #f (car res))
  (assert-equal "3.7 Reason is stackmap-label-missing" 'stackmap-label-missing (cadr res)))

;;; -----------------------------------------------------------------------
;;; Group 4: O(V+E) Scalability (100-block CFG) & Unified Gate Toggle
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: O(V+E) 100-Block CFG Scale & Pass Manager Toggle ---\n")

(let* ((n-blocks 100)
       (blocks
        (let loop ((i 0) (acc '()))
          (if (= i n-blocks)
              (reverse acc)
              (let ((lbl (string->symbol (string-append ".L_b" (number->string i))))
                    (v (string->symbol (string-append "v_" (number->string i)))))
                (cond
                  ((= i 0)
                   (loop (+ i 1)
                         (cons `(%block ,lbl ()
                                  (%mov (%reg ,v) 1)
                                  (%jump .L_b1 ((%reg ,v))))
                               acc)))
                  ((< i (- n-blocks 1))
                   (let ((nlbl (string->symbol (string-append ".L_b" (number->string (+ i 1)))))
                         (pv (string->symbol (string-append "p_" (number->string i)))))
                     (loop (+ i 1)
                           (cons `(%block ,lbl (,pv)
                                    (%add (%reg ,v) (%reg ,pv) 1)
                                    (%jump ,nlbl ((%reg ,v))))
                                 acc))))
                  (else
                   (loop (+ i 1)
                         (cons `(%block ,lbl (p_last)
                                  (%mov %ret (%reg p_last))
                                  (%return))
                               acc))))))))
       (big-ssa
        `(%lir-program
          (strings ()) (stackmaps ())
          (%lir-functions
           (%lir-function scale_100 (params ()) (frame-size 16)
             (body ,@blocks)))
          (%lir-main (frame-size 16) (body (%return)))))
       (res (verify-ssa-dominance-and-phis big-ssa))
       (res-all (verify-post-pass-invariants *ssa-valid-prog*)))
  (assert-equal "4.1 100-block SSA chain verifies cleanly in linear time" #t (car res))
  (assert-equal "4.2 100-block count matches 100" 100 (cdr (assq 'blocks (caddr res))))
  (assert-equal "4.3 Unified verify-post-pass-invariants passes" #t (car res-all))
  (assert-equal "4.4 Default post-pass-checkers-enabled? is #f" #f (post-pass-checkers-enabled?))
  (enable-post-pass-checkers!)
  (assert-equal "4.5 enable-post-pass-checkers! sets #t" #t (post-pass-checkers-enabled?))
  (assert-equal "4.6 Hook fires cleanly on valid MIR SSA" #t
                (post-pass-checkers-verify-step! 'pass-132-lir-braun-ssa *ssa-valid-prog* *ssa-valid-prog*))
  (disable-post-pass-checkers!)
  (assert-equal "4.7 disable-post-pass-checkers! restores #f" #f (post-pass-checkers-enabled?)))

(test-end)
(assert-report)
