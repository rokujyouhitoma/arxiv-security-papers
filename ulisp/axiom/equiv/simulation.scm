;;; =======================================================================
;;; ULisp Axiom TCB Kernel: Multi-Matching-Point & Guarded Fallback Verifier
;;; Conforms to DSN-33-46 §3.3, §3.4, §5.1 & Issue #1039 (Phase F2)
;;; =======================================================================
;;; Provides:
;;;   - parse-equiv-proof-v2 (validates equiv-proof v2 S-expr schema)
;;;   - Multi-Matching-Point inductive verification (Entry/Loop/Fallback/Return)
;;;   - Guarded speculative fallback discharge (L_reload_point <-> R_fallback)
;;;   - (equal-machine-state? L R) & arbitrary conjunction relation checker
;;;
;;; TCB & Self-hosting constraints:
;;;   - ZERO references to CLI, stats, define/total DSL, Lean4 export, file I/O
;;;   - Zero local set!, 2-arg arithmetic only, no dotted variadics, no Gauche
;;; =======================================================================

(define (%sim-clause fields tag)
  (let loop ((xs fields))
    (cond
      ((null? xs) #f)
      ((and (pair? (car xs)) (eq? (caar xs) tag)) (cdar xs))
      (else (loop (cdr xs))))))

(define (%sim-subst-qvars form qvars)
  (cond
    ((symbol? form)
     (if (memq form qvars)
         (string->symbol (string-append "?" (symbol->string form)))
         form))
    ((pair? form)
     (cons (%sim-subst-qvars (car form) qvars)
           (%sim-subst-qvars (cdr form) qvars)))
    (else form)))

(define (%sim-conv-lemma-expr e)
  (if (not (pair? e))
      e
      (let ((op (car e)))
        (cond
          ((eq? op '+) (list 'sym-add (%sim-conv-lemma-expr (cadr e)) (%sim-conv-lemma-expr (caddr e))))
          ((eq? op '-)
           (if (= (length e) 2)
               (list 'sym-neg (%sim-conv-lemma-expr (cadr e)))
               (list 'sym-sub (%sim-conv-lemma-expr (cadr e)) (%sim-conv-lemma-expr (caddr e)))))
          ((eq? op '*) (list 'sym-mul (%sim-conv-lemma-expr (cadr e)) (%sim-conv-lemma-expr (caddr e))))
          ((eq? op 'shl) (list 'sym-shl (%sim-conv-lemma-expr (cadr e)) (%sim-conv-lemma-expr (caddr e))))
          ((eq? op 'shr) (list 'sym-shr (%sim-conv-lemma-expr (cadr e)) (%sim-conv-lemma-expr (caddr e))))
          ((eq? op 'sar) (list 'sym-sar (%sim-conv-lemma-expr (cadr e)) (%sim-conv-lemma-expr (caddr e))))
          ((eq? op 'bit-and) (list 'sym-and (%sim-conv-lemma-expr (cadr e)) (%sim-conv-lemma-expr (caddr e))))
          ((eq? op 'bit-or)  (list 'sym-or  (%sim-conv-lemma-expr (cadr e)) (%sim-conv-lemma-expr (caddr e))))
          ((eq? op 'bit-xor) (list 'sym-xor (%sim-conv-lemma-expr (cadr e)) (%sim-conv-lemma-expr (caddr e))))
          ((eq? op 'bit-not) (list 'sym-not (%sim-conv-lemma-expr (cadr e))))
          (else (cons op (map %sim-conv-lemma-expr (cdr e))))))))

(define (%sim-parse-lemmas raw-lemmas)
  (if (not (list? raw-lemmas))
      #f
      (let loop ((ls raw-lemmas) (acc '()))
        (if (null? ls)
            (reverse acc)
            (let ((lem (car ls)))
              (cond
                ((not (pair? lem)) #f)
                ((and (= (length lem) 3) (symbol? (car lem)))
                 (loop (cdr ls) (cons lem acc)))
                ((and (= (length lem) 2)
                      (symbol? (car lem))
                      (pair? (cadr lem))
                      (eq? (caadr lem) 'forall)
                      (= (length (cadr lem)) 3)
                      (list? (cadr (cadr lem)))
                      (pair? (caddr (cadr lem)))
                      (eq? (car (caddr (cadr lem))) '=)
                      (= (length (caddr (cadr lem))) 3))
                 (let* ((qvars (cadr (cadr lem)))
                        (eq-form (caddr (cadr lem)))
                        (raw-lhs (%sim-conv-lemma-expr (%sim-subst-qvars (cadr eq-form) qvars)))
                        (lhs (equiv-norm-expr raw-lhs '() '() (cons 128 '())))
                        (rhs (equiv-norm-expr (%sim-conv-lemma-expr (%sim-subst-qvars (caddr eq-form) qvars))
                                              '() '() (cons 128 '()))))
                   (loop (cdr ls) (cons (list (car lem) lhs rhs) acc))))
                (else #f)))))))

(define (%sim-extract-non-overlapping pre-form)
  (let ((acc-box (cons '() '())))
    (let walk ((e pre-form))
      (if (pair? e)
          (cond
            ((eq? (car e) 'non-overlapping?)
             (let p1 ((rs (cdr e)))
               (if (pair? rs)
                   (begin
                     (let p2 ((qs (cdr rs)))
                       (if (pair? qs)
                           (begin
                             (set-car! acc-box
                                       (cons (list 'disjoint-base
                                                   (list 'sym-in (car rs))
                                                   (list 'sym-in (car qs)))
                                             (car acc-box)))
                             (p2 (cdr qs)))))
                     (p1 (cdr rs))))))
            (else
             (walk (car e))
             (walk (cdr e))))))
    (reverse (car acc-box))))

(define (%sim-parse-matching-points raw-mps)
  (if (or (not (list? raw-mps)) (null? raw-mps))
      #f
      (let loop ((mps raw-mps) (acc '()))
        (if (null? mps)
            (reverse acc)
            (let ((mp (car mps)))
              (if (and (list? mp)
                       (= (length mp) 2)
                       (list? (car mp))
                       (= (length (car mp)) 2)
                       (symbol? (caar mp))
                       (symbol? (cadar mp))
                       (pair? (cadr mp))
                       (eq? (caadr mp) 'relation)
                       (= (length (cadr mp)) 2))
                  (loop (cdr mps)
                        (cons (list (caar mp) (cadar mp) (cadr (cadr mp))) acc))
                  #f))))))

(define (parse-equiv-proof-v2 form)
  (if (not (and (list? form) (pair? form) (eq? (car form) 'equiv-proof)))
      #f
      (let* ((fields (cdr form))
             (fn-c (%sim-clause fields 'target-fn))
             (pre-c (%sim-clause fields 'precondition))
             (mp-c (%sim-clause fields 'matching-points))
             (lem-c (%sim-clause fields 'lemmas))
             (obs-c (%sim-clause fields 'obs-spec)))
        (if (or (not mp-c) (not obs-c) (not (pair? obs-c)) (not (null? (cdr obs-c))))
            #f
            (let* ((obs-name (car obs-c))
                   (spec (if (symbol? obs-name) (lookup-obs-spec obs-name) obs-name))
                   (mps (%sim-parse-matching-points mp-c))
                   (lemmas (if lem-c
                               (%sim-parse-lemmas (if (and (= (length lem-c) 1) (list? (car lem-c)))
                                                      (car lem-c)
                                                      lem-c))
                               '()))
                   (pre-form (if (and pre-c (pair? pre-c)) (car pre-c) #t))
                   (pre-facts (%sim-extract-non-overlapping pre-form))
                   (target-fn (if (and fn-c (pair? fn-c)) (car fn-c) "anon")))
              (if (or (not (axiom-valid-obs-spec? spec))
                      (not mps)
                      (not lemmas))
                  #f
                  (list '%equiv-proof-v2 target-fn pre-form mps lemmas spec pre-facts)))))))

;;; -----------------------------------------------------------------------
;;; Relational State Initialization & Predicate Checking Between MPs
;;; -----------------------------------------------------------------------

(define (%sim-parse-side-reg sym)
  (if (not (symbol? sym))
      #f
      (let* ((s (symbol->string sym))
             (n (string-length s)))
        (if (< n 3)
            #f
            (let ((p2 (substring s 0 2)))
              (cond
                ((string=? p2 "L.")
                 (cons 'L (string->symbol (substring s 2 n))))
                ((string=? p2 "R.")
                 (cons 'R (string->symbol (substring s 2 n))))
                (else #f)))))))

(define (%sim-conjuncts rel)
  (if (and (pair? rel) (eq? (car rel) 'and))
      (let loop ((xs (cdr rel)) (acc '()))
        (if (null? xs)
            acc
            (loop (cdr xs) (append acc (%sim-conjuncts (car xs))))))
      (list rel)))

(define (%sim-eval-side-expr expr side stL stR)
  (cond
    ((integer? expr) (lir-sem-u64 expr))
    ((symbol? expr)
     (let ((sr (%sim-parse-side-reg expr)))
       (if sr
           (if (eq? (car sr) 'L)
               (%sym-reg-ref stL (cdr sr) #f)
               (%sym-reg-ref stR (cdr sr) #f))
           (let ((target-st (if (eq? side 'L) stL stR)))
             (%sym-reg-ref target-st expr #f)))))
    ((pair? expr)
     (let ((op (car expr)))
       (cond
         ((and (memq op '(load64 sym-load)) (= (length expr) 3))
          (let* ((m-tok (cadr expr))
                 (mem-side (cond
                             ((eq? m-tok 'L.mem) 'L)
                             ((eq? m-tok 'R.mem) 'R)
                             (else side)))
                 (mem-st (if (eq? mem-side 'L) stL stR))
                 (addr-e (caddr expr))
                 (addr (cond
                         ((and (pair? addr-e) (eq? (car addr-e) '%mem))
                          (list 'sym-addr
                                (%sim-eval-side-expr (cadr addr-e) mem-side stL stR)
                                (if (pair? (cddr addr-e)) (caddr addr-e) 0)))
                         ((and (pair? addr-e) (memq (car addr-e) '(+ sym-add)) (= (length addr-e) 3))
                          (list 'sym-addr
                                (%sim-eval-side-expr (cadr addr-e) mem-side stL stR)
                                (if (integer? (caddr addr-e)) (caddr addr-e) 0)))
                         (else
                          (%sym-addr-of addr-e mem-st)))))
            (list 'sym-load (%sym-state-mem mem-st) addr)))
         ((and (eq? op '+) (= (length expr) 3))
          (list 'sym-add
                (%sim-eval-side-expr (cadr expr) side stL stR)
                (%sim-eval-side-expr (caddr expr) side stL stR)))
         ((and (eq? op '-) (= (length expr) 3))
          (list 'sym-sub
                (%sim-eval-side-expr (cadr expr) side stL stR)
                (%sim-eval-side-expr (caddr expr) side stL stR)))
         ((and (eq? op '*) (= (length expr) 3))
          (list 'sym-mul
                (%sim-eval-side-expr (cadr expr) side stL stR)
                (%sim-eval-side-expr (caddr expr) side stL stR)))
         ((and (eq? op 'bit-xor) (= (length expr) 3))
          (list 'sym-xor
                (%sim-eval-side-expr (cadr expr) side stL stR)
                (%sim-eval-side-expr (caddr expr) side stL stR)))
         ((and (eq? op 'bit-and) (= (length expr) 3))
          (list 'sym-and
                (%sim-eval-side-expr (cadr expr) side stL stR)
                (%sim-eval-side-expr (caddr expr) side stL stR)))
         ((and (eq? op 'bit-or) (= (length expr) 3))
          (list 'sym-or
                (%sim-eval-side-expr (cadr expr) side stL stR)
                (%sim-eval-side-expr (caddr expr) side stL stR)))
         ((and (eq? op 'shl) (= (length expr) 3))
          (list 'sym-shl
                (%sim-eval-side-expr (cadr expr) side stL stR)
                (%sim-eval-side-expr (caddr expr) side stL stR)))
         (else expr))))
    (else expr)))

(define (%sim-make-mp-states mp-idx rel orig-slice opt-slice)
  (let* ((cs (%sim-conjuncts rel))
         (same-all? (and (= (length cs) 1)
                         (pair? (car cs))
                         (eq? (caar cs) 'equal-machine-state?)))
         (mem-eq? (or same-all?
                      (let loop ((xs cs))
                        (if (null? xs)
                            #f
                            (if (and (pair? (car xs)) (eq? (caar xs) 'mem-eq-outside-scratch?))
                                #t
                                (loop (cdr xs))))))))
    (if same-all?
        (let ((st (list '() (list 'sym-mem (list 'mp-shared mp-idx)) #f '() '())))
          (cons st st))
        (let* ((memL (if mem-eq? (list 'sym-mem (list 'mp-shared mp-idx)) (list 'sym-mem (list 'mp-L mp-idx))))
               (memR (if mem-eq? (list 'sym-mem (list 'mp-shared mp-idx)) (list 'sym-mem (list 'mp-R mp-idx))))
               (regsL-box (cons '() '()))
               (regsR-box (cons '() '())))
          (let loop ((xs cs))
            (if (pair? xs)
                (let ((c (car xs)))
                  (if (and (pair? c) (eq? (car c) '=) (= (length c) 3))
                      (let* ((lhs (cadr c))
                             (rhs (caddr c))
                             (sl (%sim-parse-side-reg lhs))
                             (sr (%sim-parse-side-reg rhs)))
                        (cond
                          ((and sl sr
                                (not (eq? (car sl) (car sr))))
                           (let* ((canon (list 'sym-in (list 'mp-eq mp-idx (cdr sl))))
                                  (rL (if (eq? (car sl) 'L) (cdr sl) (cdr sr)))
                                  (rR (if (eq? (car sl) 'R) (cdr sl) (cdr sr))))
                             (set-car! regsL-box (%sym-reg-set (car regsL-box) rL canon))
                             (set-car! regsR-box (%sym-reg-set (car regsR-box) rR canon))))
                          ((and sl (not (symbol? rhs)))
                           (let* ((curL (list (car regsL-box) memL #f '() '()))
                                  (curR (list (car regsR-box) memR #f '() '()))
                                  (v (%sim-eval-side-expr rhs (car sl) curL curR)))
                             (if (eq? (car sl) 'L)
                                 (set-car! regsL-box (%sym-reg-set (car regsL-box) (cdr sl) v))
                                 (set-car! regsR-box (%sym-reg-set (car regsR-box) (cdr sl) v)))))
                          ((and sr (not (symbol? lhs)))
                           (let* ((curL (list (car regsL-box) memL #f '() '()))
                                  (curR (list (car regsR-box) memR #f '() '()))
                                  (v (%sim-eval-side-expr lhs (car sr) curL curR)))
                             (if (eq? (car sr) 'L)
                                 (set-car! regsL-box (%sym-reg-set (car regsL-box) (cdr sr) v))
                                 (set-car! regsR-box (%sym-reg-set (car regsR-box) (cdr sr) v))))))))
                  (loop (cdr xs)))))
          (cons (list (car regsL-box) memL #f '() '())
                (list (car regsR-box) memR #f '() '()))))))

(define *sim-volatile-temp-regs* '(%r10 %r11 x9 x10 x11 x12))

(define (%sim-collect-live-check-regs stL stR)
  (let ((acc-box (cons '() '())))
    (let add-keys ((xs (%sym-state-regs stL)))
      (if (pair? xs)
          (begin
            (if (not (memq (caar xs) (car acc-box)))
                (set-car! acc-box (cons (caar xs) (car acc-box))))
            (add-keys (cdr xs)))))
    (let add-r ((xs (%sym-state-regs stR)))
      (if (pair? xs)
          (let ((r (caar xs)))
            (if (and (not (memq r *sim-volatile-temp-regs*))
                     (not (memq r (car acc-box))))
                (set-car! acc-box (cons r (car acc-box))))
            (add-r (cdr xs)))))
    (reverse (car acc-box))))

(define (%sim-check-relation rel stL stR spec frame-bytes assumptions lemmas unary-facts fuel-box)
  (let* ((norm-fn (lambda (e) (equiv-norm-expr e lemmas unary-facts fuel-box)))
         (imp-fn (lambda (a b) (axiom-check-implication assumptions a b lemmas unary-facts fuel-box)))
         (cs (%sim-conjuncts rel)))
    (let loop ((xs cs))
      (if (null? xs)
          (list #t 'ok)
          (let ((c (car xs)))
            (cond
              ((and (pair? c) (eq? (car c) 'equal-machine-state?))
               (let ((obs-res (obs-spec-check-states-with-eq spec stL stR frame-bytes norm-fn imp-fn
                                                             %sym-reg-ref %sym-state-mem %sym-state-trace)))
                 (if (not (car obs-res))
                     obs-res
                     (let rloop ((rs (%sim-collect-live-check-regs stL stR)))
                       (if (null? rs)
                           (loop (cdr xs))
                           (let* ((r (car rs))
                                  (v1 (%sym-reg-ref stL r #f))
                                  (v2 (%sym-reg-ref stR r #f))
                                  (imp (axiom-check-implication assumptions v1 v2 lemmas unary-facts fuel-box)))
                             (if (eq? (car imp) 'valid)
                                 (rloop (cdr rs))
                                 (list #f (list 'state-reg-mismatch r v1 v2 imp)))))))))
              ((and (pair? c) (eq? (car c) 'mem-eq-outside-scratch?))
               (if (mem-eq-outside-scratch? (%sym-state-mem stL)
                                            (%sym-state-mem stR)
                                            (obs-spec-stack-reg spec)
                                            frame-bytes
                                            norm-fn)
                   (loop (cdr xs))
                   (list #f (list 'mem-mismatch (norm-fn (%sym-state-mem stL)) (norm-fn (%sym-state-mem stR))))))
              ((and (pair? c) (eq? (car c) '=) (= (length c) 3))
               (let* ((v1 (%sim-eval-side-expr (cadr c) 'L stL stR))
                      (v2 (%sim-eval-side-expr (caddr c) 'R stL stR))
                      (imp (axiom-check-implication assumptions v1 v2 lemmas unary-facts fuel-box)))
                 (if (eq? (car imp) 'valid)
                     (loop (cdr xs))
                     (list #f (list 'rel-eq-failed (cadr c) (caddr c) v1 v2 imp)))))
              (else
               (list #f (list 'unsupported-relation c)))))))))

;;; -----------------------------------------------------------------------
;;; Matching Point Graph & Inductive Segment Simulation
;;; -----------------------------------------------------------------------

(define (%sim-find-mp mps lblL lblR)
  (let loop ((xs mps))
    (cond
      ((null? xs) #f)
      ((and (eq? (caar xs) lblL) (eq? (cadar xs) lblR)) (car xs))
      (else (loop (cdr xs))))))

(define (%sim-find-mp-by-right mps lblR)
  (let loop ((xs mps))
    (cond
      ((null? xs) #f)
      ((eq? (cadar xs) lblR) (car xs))
      (else (loop (cdr xs))))))

(define (%sim-pc-prefix? pref full)
  (let loop ((p pref) (f full))
    (cond
      ((null? p) #t)
      ((null? f) #f)
      ((equal? (car p) (car f)) (loop (cdr p) (cdr f)))
      (else #f))))

(define (%sim-tag-origins leaves)
  (let loop ((xs leaves) (i 0) (acc '()))
    (if (null? xs)
        (reverse acc)
        (loop (cdr xs) (+ i 1) (cons (list i (car xs)) acc)))))

(define (%sim-expand-left-leaf-once tagged-leaf orig-insts L-stops all-lemmas all-facts fuel-box)
  (let* ((orig-idx (car tagged-leaf))
         (leaf (cadr tagged-leaf))
         (end-lbl (list-ref leaf 1))
         (st-L (list-ref leaf 3)))
    (if (eq? end-lbl '%return)
        '()
        (let ((more (axiom-sym-exec-until-matches orig-insts end-lbl L-stops st-L all-lemmas all-facts fuel-box)))
          (map (lambda (m)
                 (list orig-idx m))
               more)))))

(define (axiom-verify-simulation proof-form orig-insts opt-insts extra-unary-facts)
  (let ((parsed (parse-equiv-proof-v2 proof-form)))
    (cond
      ((or (axiom-forged-ast? opt-insts) (not (proof-scan-for-forged-seal! opt-insts)))
       (list 'rejected 'forged-seal 'PROOF-CWE-807))
      ((not parsed)
       (list 'rejected 'malformed-equiv-proof proof-form))
      ((not (car (axiom-check-precondition-sat (list-ref parsed 2))))
       (list 'rejected 'vacuous-precondition (list-ref parsed 2)))
      (else
       (let* ((mps (list-ref parsed 3))
              (lemmas (list-ref parsed 4))
              (spec (list-ref parsed 5))
              (pre-facts (list-ref parsed 6))
              (all-facts (append extra-unary-facts pre-facts))
              (frame-bytes (obs-spec-scratch-frame-bytes spec))
              (fuel-box (cons *proof-equiv-max-steps* '()))
              (norm-fn (lambda (e) (equiv-norm-expr e lemmas all-facts fuel-box)))
              (L-stops (map (lambda (x) (car x)) mps))
              (R-stops (map (lambda (x) (cadr x)) mps)))
         ;; Every backedge must be cut by declared Matching Points on entry
         (let loop-mps ((cur-mps mps) (idx 0))
           (if (null? cur-mps)
               (let ((sealed (axiom-equiv-seal! *proof-seal-cap* '(:simulation-equiv :equiv-verified) opt-insts)))
                 (list 'proved *proof-seal-cap* 'SimulationEquiv sealed))
               (let* ((mp (car cur-mps))
                      (lbl-L (list-ref mp 0))
                      (lbl-R (list-ref mp 1))
                      (rel (list-ref mp 2))
                      (states-pair (%sim-make-mp-states idx rel orig-insts opt-insts))
                      (st0-L (car states-pair))
                      (st0-R (cdr states-pair))
                      (leaves-L (axiom-sym-exec-until-matches orig-insts lbl-L L-stops st0-L lemmas all-facts fuel-box))
                      (leaves-R (axiom-sym-exec-until-matches opt-insts lbl-R R-stops st0-R lemmas all-facts fuel-box)))
                 (let ((bad-L (let f ((xs leaves-L))
                                (if (null? xs) #f
                                    (if (not (eq? (caar xs) 'reached)) (car xs) (f (cdr xs))))))
                       (bad-R (let f ((xs leaves-R))
                                (if (null? xs) #f
                                    (if (not (eq? (caar xs) 'reached)) (car xs) (f (cdr xs)))))))
                   (cond
                     (bad-L
                      (list 'rejected (car bad-L) (list 'from-mp (list lbl-L lbl-R) 'left bad-L)))
                     (bad-R
                      (list 'rejected (car bad-R) (list 'from-mp (list lbl-L lbl-R) 'right bad-R)))
                     (else
                      ;; Expand each non-%return left leaf once as fallback-passthrough candidates
                      (let* ((tagged-L (%sim-tag-origins leaves-L))
                             (expanded-L
                              (let eloop ((xs tagged-L) (acc tagged-L))
                                (if (null? xs)
                                    acc
                                    (let ((extra (%sim-expand-left-leaf-once (car xs) orig-insts L-stops lemmas all-facts fuel-box)))
                                      (if (let chk ((es extra))
                                            (if (null? es) #f
                                                (or (not (eq? (car (cadr (car es))) 'reached)) (chk (cdr es)))))
                                          acc
                                          (eloop (cdr xs) (append acc extra)))))))
                             (used-origins-box (cons '() '()))
                             (r-res
                              (let rloop ((rs leaves-R))
                                (if (null? rs)
                                    (list #t 'ok)
                                    (let* ((rf (car rs))
                                           (end-R (list-ref rf 1))
                                           (pc-R (list-ref rf 2))
                                           (st-R (list-ref rf 3))
                                           (expected-end-L
                                            (if (eq? end-R '%return)
                                                '%return
                                                (let ((target-mp (%sim-find-mp-by-right mps end-R)))
                                                  (if target-mp (car target-mp) #f)))))
                                      (if (not expected-end-L)
                                          (list #f (list 'unmatched-path (list lbl-L lbl-R) end-R))
                                          (let ((match-entry
                                                 (let mloop ((ls expanded-L) (best #f))
                                                   (if (null? ls)
                                                       best
                                                       (let* ((entry (car ls))
                                                              (lf (cadr entry))
                                                              (end-L (list-ref lf 1))
                                                              (pc-L (list-ref lf 2)))
                                                         (cond
                                                           ((not (eq? end-L expected-end-L))
                                                            (mloop (cdr ls) best))
                                                           ((equal? pc-L pc-R) entry)
                                                           ((or (%sim-pc-prefix? pc-L pc-R) (%sim-pc-prefix? pc-R pc-L))
                                                            (mloop (cdr ls) (or best entry)))
                                                           (else (mloop (cdr ls) best))))))))
                                            (if (not match-entry)
                                                (list #f (list 'unmatched-path (list lbl-L lbl-R) (list expected-end-L end-R)))
                                                (let* ((orig-i (car match-entry))
                                                       (match-L (cadr match-entry))
                                                       (pc-L (list-ref match-L 2))
                                                       (st-L (list-ref match-L 3))
                                                       (assumps (append pc-L pc-R)))
                                                  (set-car! used-origins-box (cons orig-i (car used-origins-box)))
                                                  (if (eq? end-R '%return)
                                                      (let* ((imp-fn (lambda (a b)
                                                                       (axiom-check-implication assumps a b lemmas all-facts fuel-box)))
                                                             (obs-r (obs-spec-check-states-with-eq
                                                                     spec st-L st-R frame-bytes norm-fn imp-fn
                                                                     %sym-reg-ref %sym-state-mem %sym-state-trace)))
                                                        (if (car obs-r)
                                                            (rloop (cdr rs))
                                                            (list #f (list 'obs-mismatch (list lbl-L lbl-R) (cadr obs-r)))))
                                                      (let* ((target-mp (%sim-find-mp mps expected-end-L end-R))
                                                             (target-rel (list-ref target-mp 2))
                                                             (rel-r (%sim-check-relation target-rel st-L st-R spec frame-bytes assumps lemmas all-facts fuel-box)))
                                                        (if (car rel-r)
                                                            (rloop (cdr rs))
                                                            (list #f (list 'relation-failed
                                                                           (list lbl-L lbl-R)
                                                                           (list expected-end-L end-R)
                                                                           (cadr rel-r)))))))))))))))
                        (cond
                          ((not (car r-res))
                           (list 'rejected (car (cadr r-res)) (cadr r-res)))
                          (else
                           (let ((uncovered (let uloop ((i 0))
                                              (if (>= i (length leaves-L))
                                                  #f
                                                  (if (member i (car used-origins-box))
                                                      (uloop (+ i 1))
                                                      (list-ref leaves-L i))))))
                             (if uncovered
                                 (list 'rejected 'uncovered-left-path (list (list lbl-L lbl-R) (list-ref uncovered 1)))
                                 (loop-mps (cdr cur-mps) (+ idx 1))))))))))))))))))
