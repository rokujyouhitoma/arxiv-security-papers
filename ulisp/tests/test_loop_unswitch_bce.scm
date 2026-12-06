;;; =======================================================================
;;; ULisp Test Suite: Speculative Loop Unswitching & Induction-Variable BCE
;;; Conforms to Issue #977
;;; =======================================================================

(test-begin "Loop Unswitching & BCE (Pass 132a5)")

(define (tlub-count-op pred tree)
  (cond
    ((not (pair? tree)) 0)
    ((pred tree) (+ 1 (tlub-count-op pred (car tree)) (tlub-count-op pred (cdr tree))))
    (else (+ (tlub-count-op pred (car tree)) (tlub-count-op pred (cdr tree))))))

;;; -----------------------------------------------------------------------
;;; Test 1: Loop-invariant %jump-if unswitched into preheader
;;; -----------------------------------------------------------------------
(let* ((prog
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions
           (%lir-function fn_unswitch (params (cond_arg n)) (frame-size 0)
                          (body
                           (%block entry ()
                                   (%mov (%reg v_cond) cond_arg)
                                   (%mov (%reg v_lim) n)
                                   (%jump hdr (0 0)))
                           (%block hdr (i acc)
                                   (%cmp (%reg i) (%reg v_lim))
                                   (%set-boolean (%reg go) <)
                                   (%jump-if (%reg go) body () exit ((%reg acc))))
                           (%block body ()
                                   (%jump-if (%reg v_cond) fast () slow ()))
                           (%block fast ()
                                   (%add (%reg acc_f) (%reg acc) 10)
                                   (%jump latch ((%reg acc_f))))
                           (%block slow ()
                                   (%add (%reg acc_s) (%reg acc) 1)
                                   (%jump latch ((%reg acc_s))))
                           (%block latch (acc_next)
                                   (%add (%reg i_next) (%reg i) 1)
                                   (%jump hdr ((%reg i_next) (%reg acc_next))))
                           (%block exit (res)
                                   (%return (%reg res))))))
          (%lir-main (frame-size 0) (body (%return 0)))))
       (opt (mir-ssa-loop-unswitch-bce-optimize prog))
       (fn-body (cdr (assq 'body (cdddr (cadr (assq '%lir-functions (cdr opt)))))))
       (vcond-jump-ifs
        (tlub-count-op
         (lambda (n)
           (and (eq? (car n) '%jump-if)
                (equal? (cadr n) '(%reg v_cond))))
         fn-body))
       (hdr-clones
        (tlub-count-op
         (lambda (n) (and (eq? (car n) '%block) (pair? (cadr n))))
         fn-body)))
  (assert-equal "invariant v_cond branch appears exactly once (hoisted to preheader)"
                1 vcond-jump-ifs)
  (assert-true "loop blocks were cloned into fast and slow loops"
               (> (length fn-body) 7)))

;;; -----------------------------------------------------------------------
;;; Test 2: Loop-variant %jump-if is NOT unswitched
;;; -----------------------------------------------------------------------
(let* ((prog
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions
           (%lir-function fn_variant (params (n)) (frame-size 0)
                          (body
                           (%block entry ()
                                   (%mov (%reg v_lim) n)
                                   (%jump hdr (0 0)))
                           (%block hdr (i acc)
                                   (%cmp (%reg i) (%reg v_lim))
                                   (%set-boolean (%reg go) <)
                                   (%jump-if (%reg go) body () exit ((%reg acc))))
                           (%block body ()
                                   (%bit-and (%reg v_var) (%reg i) 1)
                                   (%jump-if (%reg v_var) fast () slow ()))
                           (%block fast ()
                                   (%add (%reg acc_f) (%reg acc) 2)
                                   (%jump latch ((%reg acc_f))))
                           (%block slow ()
                                   (%add (%reg acc_s) (%reg acc) 1)
                                   (%jump latch ((%reg acc_s))))
                           (%block latch (acc_next)
                                   (%add (%reg i_next) (%reg i) 1)
                                   (%jump hdr ((%reg i_next) (%reg acc_next))))
                           (%block exit (res)
                                   (%return (%reg res))))))
          (%lir-main (frame-size 0) (body (%return 0)))))
       (opt (mir-ssa-loop-unswitch-bce-optimize prog)))
  (assert-equal "loop-variant condition is NOT unswitched" prog opt))

;;; -----------------------------------------------------------------------
;;; Test 3: Code-size budget guard (> 32 instructions) prevents unswitching
;;; -----------------------------------------------------------------------
(let* ((pad-insts
        (let loop ((k 0) (acc '()))
          (if (>= k 33)
              acc
              (loop (+ k 1) (cons (list '%add '(%reg acc) 1) acc)))))
       (prog
        (list '%lir-program
              '(strings ())
              '(stackmaps ())
              (list '%lir-functions
                    (list '%lir-function 'fn_huge '(params (cond_arg n)) '(frame-size 0)
                          (list 'body
                                '(%block entry ()
                                         (%mov (%reg v_cond) cond_arg)
                                         (%mov (%reg v_lim) n)
                                         (%jump hdr (0)))
                                '(%block hdr (i)
                                         (%cmp (%reg i) (%reg v_lim))
                                         (%set-boolean (%reg go) <)
                                         (%jump-if (%reg go) body () exit ()))
                                (cons '%block (cons 'body (cons '()
                                      (append pad-insts
                                              (list '(%jump-if (%reg v_cond) fast () slow ()))))))
                                '(%block fast () (%jump latch ()))
                                '(%block slow () (%jump latch ()))
                                '(%block latch ()
                                         (%add (%reg i_next) (%reg i) 1)
                                         (%jump hdr ((%reg i_next))))
                                '(%block exit () (%return 0)))))
              '(%lir-main (frame-size 0) (body (%return 0)))))
       (opt (mir-ssa-loop-unswitch-bce-optimize prog)))
  (assert-equal "code-size budget guard prevents unswitching large loops" prog opt))

;;; -----------------------------------------------------------------------
;;; Test 4: Induction-Variable Bounds Check Elimination (BCE)
;;; -----------------------------------------------------------------------
;; Positive: 0 <= i < v_lim with step +1 eliminates both (i < 0) and (i < v_lim) checks inside body
(let* ((prog
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions
           (%lir-function fn_bce_ok (params (n)) (frame-size 0)
                          (body
                           (%block entry ()
                                   (%mov (%reg v_lim) n)
                                   (%jump hdr (0)))
                           (%block hdr (i)
                                   (%cmp (%reg i) (%reg v_lim))
                                   (%set-boolean (%reg go) <)
                                   (%jump-if (%reg go) chk_lo () exit ()))
                           (%block chk_lo ()
                                   (%cmp (%reg i) 0)
                                   (%set-boolean (%reg neg) <)
                                   (%jump-if (%reg neg) trap () chk_hi ()))
                           (%block chk_hi ()
                                   (%cmp (%reg i) (%reg v_lim))
                                   (%set-boolean (%reg in_b) <)
                                   (%jump-if (%reg in_b) latch () trap ()))
                           (%block latch ()
                                   (%add (%reg i_next) (%reg i) 1)
                                   (%jump hdr ((%reg i_next))))
                           (%block trap ()
                                   (%raise))
                           (%block exit ()
                                   (%return 0)))))
          (%lir-main (frame-size 0) (body (%return 0)))))
       (opt (mir-ssa-loop-unswitch-bce-optimize prog))
       (fn-body (cdr (assq 'body (cdddr (cadr (assq '%lir-functions (cdr opt)))))))
       (trap-jumps
        (tlub-count-op
         (lambda (n)
           (and (memq (car n) '(%jump %jump-if))
                (memq 'trap n)))
         fn-body)))
  (assert-equal "BCE eliminates all jumps to bounds-trap inside verified 0..lim loop"
                0 trap-jumps))

;; Negative: negative init (-1) MUST preserve lower-bound check (i < 0)
(let* ((prog
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions
           (%lir-function fn_bce_neg_init (params (n)) (frame-size 0)
                          (body
                           (%block entry ()
                                   (%mov (%reg v_lim) n)
                                   (%jump hdr (-1)))
                           (%block hdr (i)
                                   (%cmp (%reg i) (%reg v_lim))
                                   (%set-boolean (%reg go) <)
                                   (%jump-if (%reg go) chk_lo () exit ()))
                           (%block chk_lo ()
                                   (%cmp (%reg i) 0)
                                   (%set-boolean (%reg neg) <)
                                   (%jump-if (%reg neg) trap () latch ()))
                           (%block latch ()
                                   (%add (%reg i_next) (%reg i) 1)
                                   (%jump hdr ((%reg i_next))))
                           (%block trap ()
                                   (%raise))
                           (%block exit ()
                                   (%return 0)))))
          (%lir-main (frame-size 0) (body (%return 0)))))
       (opt (mir-ssa-loop-unswitch-bce-optimize prog)))
  (assert-equal "BCE preserves bounds check when IV starts below 0" prog opt))

;;; -----------------------------------------------------------------------
;;; Test 5: Pass Manager Registration & Analysis Contracts
;;; -----------------------------------------------------------------------
(init-default-pass-registry!)
(assert-true "pass-132a5-mir-loop-unswitch-bce is registered"
             (pass-registered? 'pass-132a5-mir-loop-unswitch-bce))
(assert-true "pass-132a5 requires cfg-dominators"
             (if (memq 'cfg-dominators (pass-requires-analyses 'pass-132a5-mir-loop-unswitch-bce)) #t #f))
(assert-true "pass-132a5 requires loop-info"
             (if (memq 'loop-info (pass-requires-analyses 'pass-132a5-mir-loop-unswitch-bce)) #t #f))
(assert-true "pass-132a5 is in *aot-native-pipeline-passes*"
             (if (memq 'pass-132a5-mir-loop-unswitch-bce *aot-native-pipeline-passes*) #t #f))

(test-end "Loop Unswitching & BCE (Pass 132a5)")
