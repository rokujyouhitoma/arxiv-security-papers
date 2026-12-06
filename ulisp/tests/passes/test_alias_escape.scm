;;; =======================================================================
;;; ULisp Test Suite: TBAA & Escape Analysis Nanopass (Pass 6b)
;;; Conforms to DSN-33 Section 8.5 & Issue #525
;;;
;;; Verifies:
;;; 1. TBAA type-class categorization & provable disjointness
;;; 2. TBAA load preservation across disjoint stores (vector-set!, etc.)
;;; 3. Invalidation of cached loads on non-disjoint stores
;;; 4. Local non-escaping `cons` promotion to `%stack-cons`
;;; 5. Escaping `cons` (tail-return or heap escape) preservation as `cons`
;;; 6. Local non-escaping `%make-closure` promotion to `%make-stack-closure`
;;; 7. End-to-end LIR generation with `%alloc-stack`
;;; =======================================================================





(test-begin "Pass 120 (TBAA & Escape Analysis)")

;;; -----------------------------------------------------------------------
;;; Test Group 1: TBAA Type Classes & Disjointness Theorems
;;; -----------------------------------------------------------------------
(display "--- Group 1: TBAA Type Classes & Disjointness ---")
(newline)

(assert-equal "pair type class for (car p)" 'pair (tbaa-type-class '(car p)))
(assert-equal "pair type class for (set-car! p v)" 'pair (tbaa-type-class '(set-car! p v)))
(assert-equal "closure type class for (%closure-ref c 1)" 'closure (tbaa-type-class '(%closure-ref c 1)))
(assert-equal "vector type class for (vector-set! v 0 x)" 'vector (tbaa-type-class '(vector-set! v 0 x)))
(assert-equal "raw type class for (%raw-store! ptr 0 v)" 'raw (tbaa-type-class '(%raw-store! ptr 0 v)))

;; Non-interference across disjoint memory classes
(assert-true "pair and vector are disjoint" (tbaa-disjoint? 'pair 'vector))
(assert-true "closure and pair are disjoint" (tbaa-disjoint? 'closure 'pair))
(assert-true "closure and vector are disjoint" (tbaa-disjoint? 'closure 'vector))
(assert-true "raw and pair are disjoint" (tbaa-disjoint? 'raw 'pair))
(assert-false "pair and pair are not disjoint" (tbaa-disjoint? 'pair 'pair))
(assert-false "unknown and pair are not disjoint" (tbaa-disjoint? 'unknown 'pair))

;;; -----------------------------------------------------------------------
;;; Test Group 2: TBAA Cache Invalidation Across Disjoint vs Non-Disjoint Stores
;;; -----------------------------------------------------------------------
(display "--- Group 2: TBAA Cache Preservation & Invalidation ---")
(newline)

(let* ((initial-loads '(((car p) pair r_car)
                        ((cdr p) pair r_cdr)
                        ((%closure-ref c 1) closure r_env1)))
       ;; A store to vector MUST NOT invalidate pair or closure loads
       (after-vec-store (tbaa-invalidate-loads '(vector-set! v 0 42) initial-loads)))
  (assert-equal "disjoint store preserves pair and closure loads"
                initial-loads
                after-vec-store))

(let* ((initial-loads '(((car p) pair r_car)
                        ((cdr p) pair r_cdr)
                        ((%closure-ref c 1) closure r_env1)))
       ;; A store to pair MUST invalidate pair loads but PRESERVE closure loads
       (after-pair-store (tbaa-invalidate-loads '(set-car! p 99) initial-loads)))
  (assert-equal "pair store preserves closure load but invalidates pair"
                '(((%closure-ref c 1) closure r_env1))
                after-pair-store))

;;; -----------------------------------------------------------------------
;;; Test Group 3: Flow-Sensitive Escape Analysis & Stack Promotion
;;; -----------------------------------------------------------------------
(display "--- Group 3: Flow-Sensitive Escape Analysis ---")
(newline)

;; Case 3.1: Non-escaping pair in local arithmetic
;; (let ((p (cons 10 20))) (+ (car p) (cdr p)))
;; Expected: p does not escape -> (cons 10 20) promoted to (%stack-cons 10 20)
(let* ((expr '(let ((p (cons 10 20)))
                (+ (car p) (cdr p))))
       (res (alias-escape-all expr)))
  (assert-equal "local non-escaping pair is promoted to %stack-cons"
                '(let ((p (%stack-cons 10 20)))
                   (+ (car p) (cdr p)))
                res))

;; Case 3.2: Escaping pair returned from function
;; (let ((p (cons 10 20))) p)
;; Expected: p escapes via tail position -> remains (cons 10 20)
(let* ((expr '(let ((p (cons 10 20)))
                p))
       (res (alias-escape-all expr)))
  (assert-equal "escaping pair returned in tail position remains (cons)"
                '(let ((p (cons 10 20)))
                   p)
                res))

;; Case 3.3: Escaping pair stored into another data structure
;; (let ((p (cons 1 2))) (vector-set! vec 0 p) 0)
;; Expected: p escapes into vec -> remains (cons 1 2)
(let* ((expr '(let ((p (cons 1 2)))
                (begin
                  (vector-set! vec 0 p)
                  0)))
       (res (alias-escape-all expr)))
  (assert-equal "pair stored into vector escapes and remains (cons)"
                '(let ((p (cons 1 2)))
                   (begin
                     (vector-set! vec 0 p)
                     0))
                res))

;; Case 3.4: Local temporary closure promotion
;; (let ((c (%make-closure 'L_add1 x))) (%closure-ref c 1))
;; Expected: c does not escape -> promoted to %make-stack-closure
(let* ((expr '(let ((c (%make-closure 'L_add1 x)))
                (%closure-ref c 1)))
       (res (alias-escape-all expr)))
  (assert-equal "local temporary closure is promoted to %make-stack-closure"
                '(let ((c (%make-stack-closure 'L_add1 x)))
                   (%closure-ref c 1))
                res))

;;; -----------------------------------------------------------------------
;;; Test Group 4: TBAA Redundant Load Elimination in AST
;;; -----------------------------------------------------------------------
(display "--- Group 4: TBAA Redundant Load Elimination ---")
(newline)

;; (let ((a (car p)))
;;   (let ((dummy (vector-set! v 0 100)))
;;     (let ((b (car p)))
;;       (+ a b))))
;; Since vector-set! does not alias pair, second (car p) is replaced with `a`!
(let* ((expr '(let ((a (car p)))
                (let ((dummy (vector-set! v 0 100)))
                  (let ((b (car p)))
                    (+ a b)))))
       (res (alias-escape-all expr)))
  (assert-equal "second (car p) is eliminated and replaced with a"
                '(let ((a (car p)))
                   (let ((dummy (vector-set! v 0 100)))
                    (let ((b a))
                      (+ a b))))
                res))

;; Mutable pair target of set-car! / set-cdr! remains heap (cons) for GC write barrier & call/cc safety
(let* ((expr '(let ((p (cons 0 '())))
                (begin
                  (set-car! p 1)
                  (car p))))
       (res (alias-escape-all expr)))
  (assert-equal "pair mutated via set-car! remains heap (cons)"
                expr
                res))
(let* ((expr '(let ((head (let ((inner (cons 1 mid)))
                            inner)))
                (capture-write-shared head)))
       (res (alias-escape-all expr)))
  (assert-equal "inner let pair returned to escaping outer let remains heap (cons)"
                expr
                res))

;;; -----------------------------------------------------------------------
;;; Test Group 5: LIR Generation with %alloc-stack
;;; -----------------------------------------------------------------------
(display "--- Group 5: LIR Generation with %alloc-stack ---")
(newline)

;; Check that (%stack-cons 42 99) emits %alloc-stack instruction in LIR
(let* ((prog '(%program () (%stack-cons 42 99)))
       (lir (generate-lir prog)))
  (let* ((lir-main (cadddr (cdr lir)))
         (body-entry (caddr lir-main))
         (insts (cdr body-entry))
         (has-alloc-stack?
          (let loop ((is insts))
            (cond
              ((null? is) #f)
              ((and (pair? (car is)) (eq? (caar is) '%alloc-stack)) #t)
              (else (loop (cdr is)))))))
    (assert-true "LIR contains %alloc-stack for %stack-cons" has-alloc-stack?)))

;;; -----------------------------------------------------------------------
;;; Test Group 6: Pass Manager Analysis Properties & pass-121-sra (Issue #974)
;;; -----------------------------------------------------------------------
(display "--- Group 6: Pass Manager Analysis Properties & pass-121-sra ---")
(newline)

(init-default-pass-registry!)
(reset-analysis-cache!)
(assert-true "escape-summary property is registered" (analysis-property-registered? 'escape-summary))
(assert-true "tbaa-alias property is registered" (analysis-property-registered? 'tbaa-alias))
(assert-true "pass-121-sra is registered" (pass-registered? 'pass-121-sra))
(assert-true "pass-120-alias-escape requires escape-summary"
             (if (memq 'escape-summary (pass-requires-analyses 'pass-120-alias-escape)) #t #f))
(assert-true "pass-120-alias-escape requires tbaa-alias"
             (if (memq 'tbaa-alias (pass-requires-analyses 'pass-120-alias-escape)) #t #f))
(assert-true "pass-121-sra requires escape-summary"
             (if (memq 'escape-summary (pass-requires-analyses 'pass-121-sra)) #t #f))

(let* ((sample-prog '(%program ((%function L_sum (p) (+ (car p) (cdr p))))
                               (let ((pair1 (cons 3 4)))
                                 (%direct-call L_sum pair1))))
       (sum1 (require-analysis 'escape-summary sample-prog))
       (sum2 (require-analysis 'escape-summary sample-prog)))
  (assert-equal "L_sum parameter does not escape" '((L_sum #f)) sum1)
  (assert-true "escape-summary is cached on second require-analysis"
               (analysis-valid? 'escape-summary sample-prog))
  (assert-equal "cached escape-summary equals initial computation" sum1 sum2))

;;; -----------------------------------------------------------------------
;;; Test Group 7: Interprocedural Escape Summary (Issue #974)
;;; -----------------------------------------------------------------------
(display "--- Group 7: Interprocedural Escape Summary ---")
(newline)

;; Case 7.1: Local cons passed via %direct-call to a non-escaping callee -> %stack-cons
(let* ((prog '(%program ((%function L_pair_sum (p) (+ (car p) (cdr p))))
                        (let ((q (cons 10 20)))
                          (%direct-call L_pair_sum q))))
       (res (alias-escape-all prog)))
  (assert-equal "non-escaping callee arg promotes caller cons to %stack-cons"
                '(%program ((%function L_pair_sum (p) (+ (car p) (cdr p))))
                           (let ((q (%stack-cons 10 20)))
                             (%direct-call L_pair_sum q)))
                res))

;; Case 7.2: Local cons passed via %direct-call to a callee that returns/mutates it -> stays heap cons
(let* ((prog '(%program ((%function L_pair_ret (p) p))
                        (let ((q (cons 10 20)))
                          (%direct-call L_pair_ret q))))
       (res (alias-escape-all prog)))
  (assert-equal "escaping callee arg keeps caller cons on heap"
                prog
                res))

(let* ((prog '(%program ((%function L_pair_mut (p) (begin (set-car! p 99) 0)))
                        (let ((q (cons 10 20)))
                          (%direct-call L_pair_mut q))))
       (res (alias-escape-all prog)))
  (assert-equal "mutating callee arg keeps caller cons on heap"
                prog
                res))

;;; -----------------------------------------------------------------------
;;; Test Group 8: Scheme Scalar Replacement of Aggregates (sra-all / Issue #974)
;;; -----------------------------------------------------------------------
(display "--- Group 8: Scheme Scalar Replacement of Aggregates (SRA) ---")
(newline)

;; Case 8.1: Non-escaping cons/stack-cons with only car/cdr uses is completely eliminated
(let* ((prog '(%program ()
                        (let ((p (%stack-cons 10 20)))
                          (+ (car p) (cdr p)))))
       (res (sra-all prog)))
  (assert-equal "SRA eliminates non-escaping stack-cons and replaces car/cdr"
                '(%program () (+ 10 20))
                res))

;; Case 8.2: Non-escaping closure with only %closure-ref uses is completely eliminated
(let* ((prog '(%program ()
                        (let ((x 7)
                              (c (%make-stack-closure 'L_fn x)))
                          (+ (%closure-ref c 1) 5))))
       (res (sra-all prog)))
  (assert-equal "SRA eliminates non-escaping stack closure and replaces %closure-ref"
                '(%program () (let ((x 7)) (+ x 5)))
                res))

;; Case 8.3: Mutated or escaping pairs are NOT scalar-replaced; mutated captured var is NOT replaced
(let* ((prog '(%program ()
                        (let ((p (cons 1 2)))
                          (begin (set-car! p 9) (car p)))))
       (res (sra-all prog)))
  (assert-equal "SRA preserves mutated pair" prog res))

(let* ((prog '(%program ()
                        (let ((x 1))
                          (let ((p (cons x 2)))
                            (begin (set! x 99) (car p))))))
       (res (sra-all prog)))
  (assert-equal "SRA does not replace field when captured symbol is mutated in body"
                prog
                res))

;;; -----------------------------------------------------------------------
;;; Test Group 9: C99 Local Struct Slot Scalar Promotion (mem2reg / Issue #974)
;;; -----------------------------------------------------------------------
(display "--- Group 9: C99 Local Struct Scalar Promotion (mem2reg) ---")
(newline)

(set-car! *lir-c99-m2r-first-iter* #t)
(let* ((c99-struct-lir
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions
           (%lir-function c99_struct_sum (params ()) (frame-size 16)
                          (body (%label L_entry)
                                (%store %rsp -8 12)
                                (%store %rsp -16 30)
                                (%load %rax %rsp -8)
                                (%load %rcx %rsp -16)
                                (%add %rax %rcx)
                                (%return %rax))))
          (%lir-main (frame-size 0) (body (%return 0)))))
       (opt-lir (c99-lir-mem2reg-optimize c99-struct-lir))
       (fns-clause (assq '%lir-functions (cdr opt-lir)))
       (fn-body (cdr (assq 'body (cdddr (cadr fns-clause)))))
       (has-rsp-mem?
        (let loop ((is fn-body))
          (cond
            ((null? is) #f)
            ((and (pair? (car is))
                  (memq (caar is) '(%load %store %load-typed %store-typed))
                  (memq '%rsp (car is)))
             #t)
            (else (loop (cdr is)))))))
  (assert-false "C99 non-escaping local struct slots promoted out of stack memory"
                has-rsp-mem?))

(test-end "Pass 120 (TBAA & Escape Analysis)")
