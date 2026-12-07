;;; =======================================================================
;;; ULisp Axiom Minimal TCB Kernel: Pure-Scheme LRAT Proof Checker
;;; Conforms to DSN-33-46 §1.1, §3.5, §5.1 & Issue #1058 (Phase V4-1)
;;; =======================================================================
;;; Provides:
;;;   - Standalone, zero-dependency RUP / RAT LRAT certificate verifier
;;;   - Strict 1-based clause ID monotonicity, range, deletion & bounds checks
;;;   - Step budget cap (CWE-400/CWE-835) and fail-closed verification
;;;   - Literal encoding: pos(v) = 2*v, neg(v) = 2*v+1 for variable v >= 1
;;;
;;; TCB & Self-hosting constraints:
;;;   - ZERO external Lean4/Z3/CDCL/process/file/CLI dependencies
;;;   - Zero local set!, 2-arg arithmetic only, no dotted variadics, no Gauche
;;; =======================================================================

(define *lrat-max-steps* (cons 262144 '()))

(define (lrat-max-steps)
  (car *lrat-max-steps*))

(define (lrat-set-max-steps! n)
  (if (and (integer? n) (> n 0))
      (begin
        (set-car! *lrat-max-steps* n)
        #t)
      #f))

(define (%lrat-lit-var l)  (quotient l 2))
(define (%lrat-lit-sign l) (remainder l 2))
(define (%lrat-lit-neg l)
  (if (= (remainder l 2) 0)
      (+ l 1)
      (- l 1)))

(define (%lrat-lit-valid? l num-vars)
  (and (integer? l)
       (>= l 2)
       (<= (%lrat-lit-var l) num-vars)))

(define (%lrat-lit-val assign l)
  (let ((a (vector-ref assign (%lrat-lit-var l))))
    (cond
      ((= a 0) 0)
      ((= (%lrat-lit-sign l) 0) a)
      (else (- 0 a)))))

(define (%lrat-proper-list? x)
  (let loop ((cur x))
    (cond
      ((null? cur) #t)
      ((pair? cur) (loop (cdr cur)))
      (else #f))))

(define (%lrat-ensure-cap! tbl-box min-idx)
  (let* ((v (car tbl-box))
         (cap (vector-length v)))
    (if (>= min-idx cap)
        (let calc ((nc (+ cap cap)))
          (if (<= nc min-idx)
              (calc (+ nc nc))
              (let ((nv (make-vector nc #f)))
                (let cp ((i 0))
                  (if (< i cap)
                      (begin
                        (vector-set! nv i (vector-ref v i))
                        (cp (+ i 1)))))
                (set-car! tbl-box nv)))))))

(define (%lrat-table-ref tbl-box cid)
  (let ((v (car tbl-box)))
    (if (and (integer? cid) (>= cid 1) (< cid (vector-length v)))
        (vector-ref v cid)
        #f)))

(define (%lrat-table-set! tbl-box cid val)
  (%lrat-ensure-cap! tbl-box cid)
  (vector-set! (car tbl-box) cid val))

(define (%lrat-assign-lit! assign trail-box lit)
  (let* ((v (%lrat-lit-var lit))
         (want (if (= (%lrat-lit-sign lit) 0) 1 -1))
         (cur (vector-ref assign v)))
    (cond
      ((= cur want) 'already)
      ((= cur 0)
       (vector-set! assign v want)
       (set-car! trail-box (cons v (car trail-box)))
       'assigned)
      (else 'conflict))))

(define (%lrat-undo-to! assign trail-box target-len)
  (let loop ((cur-len (length (car trail-box))))
    (if (> cur-len target-len)
        (let ((tl (car trail-box)))
          (if (pair? tl)
              (begin
                (vector-set! assign (car tl) 0)
                (set-car! trail-box (cdr tl))
                (loop (- cur-len 1))))))))

(define (%lrat-validate-lits-list lits num-vars)
  (if (not (%lrat-proper-list? lits))
      #f
      (let loop ((xs lits))
        (cond
          ((null? xs) #t)
          ((%lrat-lit-valid? (car xs) num-vars) (loop (cdr xs)))
          (else #f)))))

(define (%lrat-clause-contains-lit? cvec target)
  (let ((n (vector-length cvec)))
    (let loop ((i 0))
      (cond
        ((>= i n) #f)
        ((= (vector-ref cvec i) target) #t)
        (else (loop (+ i 1)))))))

;; Split hints into (cons positive-rup-hints rat-groups) or #f on invalid hints.
;; Each RAT group starts at a negative hint (- d) followed by non-negative unit hints.
(define (%lrat-split-hints hints)
  (if (not (%lrat-proper-list? hints))
      #f
      (let loop ((xs hints) (rup-rev '()) (groups-rev '()) (in-rat? #f) (cur-grp-rev '()))
        (cond
          ((null? xs)
           (let ((final-groups (if in-rat?
                                   (reverse (cons (reverse cur-grp-rev) groups-rev))
                                   (reverse groups-rev))))
             (cons (reverse rup-rev) final-groups)))
          ((not (and (integer? (car xs)) (not (= (car xs) 0))))
           #f)
          ((> (car xs) 0)
           (if in-rat?
               (loop (cdr xs) rup-rev groups-rev #t (cons (car xs) cur-grp-rev))
               (loop (cdr xs) (cons (car xs) rup-rev) groups-rev #f '())))
          (else
           ;; Negative integer (- d): starts a new RAT witness group
           (let ((next-groups (if in-rat?
                                  (cons (reverse cur-grp-rev) groups-rev)
                                  groups-rev)))
             (loop (cdr xs) rup-rev next-groups #t (list (car xs)))))))))

;; Evaluate a single hint clause under assign.
;; Returns 'conflict, 'hint-satisfied, 'hint-not-unit, 'missing-clause, or (cons 'unit lit).
(define (%lrat-eval-hint-clause tbl-box assign hid)
  (let ((cvec (%lrat-table-ref tbl-box hid)))
    (if (not cvec)
        'missing-clause
        (let ((n (vector-length cvec)))
          (let loop ((i 0) (sat? #f) (unassigned-lit -1) (multi-unassigned? #f))
            (cond
              (sat? 'hint-satisfied)
              (multi-unassigned? 'hint-not-unit)
              ((>= i n)
               (if (= unassigned-lit -1)
                   'conflict
                   (cons 'unit unassigned-lit)))
              (else
               (let* ((l (vector-ref cvec i))
                      (v (%lrat-lit-val assign l)))
                 (cond
                   ((= v 1) (loop (+ i 1) #t unassigned-lit multi-unassigned?))
                   ((= v -1) (loop (+ i 1) #f unassigned-lit multi-unassigned?))
                   ((= unassigned-lit -1)
                    (loop (+ i 1) #f l #f))
                   ((= unassigned-lit l)
                    (loop (+ i 1) #f unassigned-lit #f))
                   (else
                    (loop (+ i 1) #f unassigned-lit #t)))))))))))

;; Replay positive RUP hint IDs under current assign.
;; Returns (list #t 'conflict) or (list #f reason detail).
(define (%lrat-replay-rup tbl-box assign trail-box rup-hints)
  (let loop ((xs rup-hints))
    (if (null? xs)
        (list #f 'lrat-no-conflict '())
        (let* ((hid (car xs))
               (st (%lrat-eval-hint-clause tbl-box assign hid)))
          (cond
            ((eq? st 'conflict)
             (list #t 'conflict))
            ((pair? st)
             (%lrat-assign-lit! assign trail-box (cdr st))
             (loop (cdr xs)))
            ((eq? st 'missing-clause)
             (list #f 'lrat-missing-hint-clause hid))
            ((eq? st 'hint-satisfied)
             (list #f 'lrat-hint-satisfied hid))
            (else
             (list #f 'lrat-hint-not-unit hid)))))))

;; Assume negation of all literals in lits (skipping skip-lit if >= 0).
;; Returns 'ok or 'tautology (when assuming ~l conflicts with an earlier assumed literal).
(define (%lrat-assume-negated! assign trail-box lits skip-lit)
  (let loop ((xs lits))
    (if (null? xs)
        'ok
        (let ((l (car xs)))
          (if (and (>= skip-lit 0) (= l skip-lit))
              (loop (cdr xs))
              (let ((res (%lrat-assign-lit! assign trail-box (%lrat-lit-neg l))))
                (if (eq? res 'conflict)
                    'tautology
                    (loop (cdr xs)))))))))

(define (%lrat-rat-group-has-cid? groups cid)
  (let loop ((gs groups))
    (cond
      ((null? gs) #f)
      ((= (- 0 (caar gs)) cid) #t)
      (else (loop (cdr gs))))))

(define (%lrat-verify-rat-groups tbl-box max-cid assign trail-box lits rat-groups)
  (if (null? lits)
      (list #f 'lrat-rat-empty-clause '())
      (let* ((pivot (car lits))
             (neg-pivot (%lrat-lit-neg pivot)))
        ;; Every active clause containing ~pivot must have a matching negative RAT group
        (let cl-chk ((c 1) (cover-err #f))
          (cond
            (cover-err cover-err)
            ((> c max-cid)
             ;; Now check each RAT group (- d-cid h1 ...)
             (let grp-loop ((gs rat-groups) (grp-err #f))
               (cond
                 (grp-err grp-err)
                 ((null? gs) (list #t 'rat-verified))
                 (else
                  (let* ((g (car gs))
                         (dcid (- 0 (car g)))
                         (dhints (cdr g))
                         (dvec (%lrat-table-ref tbl-box dcid)))
                    (if (or (not dvec) (not (%lrat-clause-contains-lit? dvec neg-pivot)))
                        (grp-loop '() (list #f 'lrat-invalid-rat-clause dcid))
                        (let ((saved-len (length (car trail-box)))
                              (dlits (vector->list dvec)))
                          (let ((asm (%lrat-assume-negated! assign trail-box dlits neg-pivot)))
                            (if (eq? asm 'tautology)
                                (begin
                                  (%lrat-undo-to! assign trail-box saved-len)
                                  (grp-loop (cdr gs) #f))
                                (let ((rup (%lrat-replay-rup tbl-box assign trail-box dhints)))
                                  (%lrat-undo-to! assign trail-box saved-len)
                                  (if (car rup)
                                      (grp-loop (cdr gs) #f)
                                      (grp-loop '() (list #f 'lrat-rat-check-failed
                                                          (list dcid (cadr rup) (caddr rup)))))))))))))))
            (else
             (let ((cv (%lrat-table-ref tbl-box c)))
               (if (and cv (%lrat-clause-contains-lit? cv neg-pivot)
                        (not (%lrat-rat-group-has-cid? rat-groups c)))
                   (cl-chk (+ c 1) (list #f 'lrat-rat-missing-witness c))
                   (cl-chk (+ c 1) #f)))))))))

(define (%lrat-apply-del-step! tbl-box max-cid ids)
  (if (not (%lrat-proper-list? ids))
      (list #f 'lrat-invalid-del-syntax ids)
      (let loop ((xs ids))
        (if (null? xs)
            (list #t 'del-ok)
            (let ((cid (car xs)))
              (if (not (and (integer? cid) (>= cid 1) (<= cid max-cid) (%lrat-table-ref tbl-box cid)))
                  (list #f 'lrat-invalid-del-cid cid)
                  (begin
                    (%lrat-table-set! tbl-box cid #f)
                    (loop (cdr xs)))))))))

(define (%lrat-verify-add-step! tbl-box num-vars max-cid assign trail-box cid lits hints)
  (cond
    ((not (and (integer? cid) (> cid max-cid)))
     (list #f 'lrat-non-monotonic-cid cid))
    ((not (%lrat-validate-lits-list lits num-vars))
     (list #f 'lrat-invalid-clause-lits lits))
    (else
     (let ((split (%lrat-split-hints hints)))
       (if (not split)
           (list #f 'lrat-invalid-hints hints)
           (let* ((rup-hints (car split))
                  (rat-groups (cdr split))
                  (saved-len (length (car trail-box)))
                  (asm (%lrat-assume-negated! assign trail-box lits -1)))
             (if (eq? asm 'tautology)
                 (begin
                   (%lrat-undo-to! assign trail-box saved-len)
                   (list #f 'lrat-tautology cid))
                 (let ((rup-res (%lrat-replay-rup tbl-box assign trail-box rup-hints)))
                   (cond
                     ((car rup-res)
                      (%lrat-undo-to! assign trail-box saved-len)
                      (%lrat-table-set! tbl-box cid (list->vector lits))
                      (list #t (null? lits)))
                     ((null? rat-groups)
                      (%lrat-undo-to! assign trail-box saved-len)
                      (list #f (cadr rup-res) (list cid (caddr rup-res))))
                     (else
                      (let ((rat-res (%lrat-verify-rat-groups tbl-box max-cid assign trail-box lits rat-groups)))
                        (%lrat-undo-to! assign trail-box saved-len)
                        (if (car rat-res)
                            (begin
                              (%lrat-table-set! tbl-box cid (list->vector lits))
                              (list #t (null? lits)))
                            rat-res))))))))))))

(define (lrat-verify-unsat-detailed num-vars init-clauses lrat-proof)
  (cond
    ((not (and (integer? num-vars) (>= num-vars 0)))
     (list #f 'lrat-invalid-num-vars num-vars))
    ((not (%lrat-proper-list? init-clauses))
     (list #f 'lrat-invalid-init-clauses init-clauses))
    ((not (%lrat-proper-list? lrat-proof))
     (list #f 'lrat-invalid-proof-list lrat-proof))
    ((null? lrat-proof)
     (list #f 'lrat-empty-proof '()))
    (else
     (let* ((init-len (length init-clauses))
            (tbl-box (cons (make-vector (if (> init-len 32) (+ init-len init-len) 64) #f) '()))
            (assign (make-vector (+ num-vars 1) 0))
            (trail-box (cons '() '()))
            (max-steps (car *lrat-max-steps*))
            (load-err-box (cons #f '())))
       ;; Load initial CNF clauses with 1-based IDs 1 .. m
       (let iloop ((cs init-clauses) (cid 1))
         (if (and (pair? cs) (not (car load-err-box)))
             (if (not (%lrat-validate-lits-list (car cs) num-vars))
                 (set-car! load-err-box (list #f 'lrat-invalid-init-clause cid))
                 (begin
                   (%lrat-table-set! tbl-box cid (list->vector (car cs)))
                   (iloop (cdr cs) (+ cid 1))))))
       (if (car load-err-box)
           (car load-err-box)
           (let sloop ((steps lrat-proof) (max-cid init-len) (step-n 0) (empty-derived? #f))
             (cond
               ((null? steps)
                (if empty-derived?
                    (list #t 'lrat-verified step-n)
                    (list #f 'lrat-missing-empty-clause '())))
               ((>= step-n max-steps)
                (list #f 'lrat-step-budget-exceeded step-n))
               (else
                (let ((st (car steps)))
                  (cond
                    ((not (and (pair? st) (%lrat-proper-list? st)))
                     (list #f 'lrat-malformed-step st))
                    ((eq? (car st) 'add)
                     (if (not (= (length st) 4))
                         (list #f 'lrat-malformed-add st)
                         (let* ((cid (cadr st))
                                (lits (caddr st))
                                (hints (cadddr st))
                                (res (%lrat-verify-add-step! tbl-box num-vars max-cid assign trail-box cid lits hints)))
                           (if (not (car res))
                               res
                               (sloop (cdr steps) cid (+ step-n 1) (or empty-derived? (cadr res)))))))
                    ((eq? (car st) 'del)
                     (let* ((ids (cond
                                   ((and (= (length st) 2) (%lrat-proper-list? (cadr st))) (cadr st))
                                   (else (cdr st))))
                            (dres (%lrat-apply-del-step! tbl-box max-cid ids)))
                       (if (not (car dres))
                           dres
                           (sloop (cdr steps) max-cid (+ step-n 1) empty-derived?))))
                    (else
                     (list #f 'lrat-unknown-step-op (car st)))))))))))))

(define (lrat-verify-unsat num-vars init-clauses lrat-proof)
  (let ((res (lrat-verify-unsat-detailed num-vars init-clauses lrat-proof)))
    (and (pair? res) (eq? (car res) #t))))
