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

(define *axiom-max-regions* 128)

(define (region-name r)           (list-ref r 1))
(define (region-entry-L r)        (list-ref r 2))
(define (region-entry-R r)        (list-ref r 3))
(define (region-exits r)          (list-ref r 4))
(define (region-preserved-regs r) (list-ref r 5))
(define (region-preserved-mem r)  (list-ref r 6))

(define (%sim-all-syms? xs)
  (and (list? xs)
       (let loop ((cur xs))
         (if (null? cur)
             #t
             (and (symbol? (car cur)) (loop (cdr cur)))))))

(define (%sim-parse-region-frame frame-c)
  (if (not (list? frame-c))
      #f
      (let loop ((xs frame-c) (pregs '()) (pmem '()) (seen-regs? #f) (seen-mem? #f))
        (if (null? xs)
            (cons pregs pmem)
            (let ((item (car xs)))
              (cond
                ((and (list? item) (= (length item) 2)
                      (eq? (car item) 'preserved-regs)
                      (not seen-regs?)
                      (%sim-all-syms? (cadr item)))
                 (loop (cdr xs) (cadr item) pmem #t seen-mem?))
                ((and (list? item) (= (length item) 2)
                      (eq? (car item) 'preserved-mem)
                      (not seen-mem?)
                      (%sim-all-syms? (cadr item)))
                 (loop (cdr xs) pregs (cadr item) seen-regs? #t))
                (else #f)))))))

(define (%sim-parse-region-exits exits-raw)
  (if (or (not (list? exits-raw)) (null? exits-raw))
      #f
      (let loop ((xs exits-raw) (acc '()))
        (if (null? xs)
            (reverse acc)
            (let ((pair (car xs)))
              (if (and (list? pair) (= (length pair) 2)
                       (symbol? (car pair)) (symbol? (cadr pair)))
                  (loop (cdr xs) (cons pair acc))
                  #f))))))

(define (%sim-parse-single-region reg)
  (if (not (and (list? reg) (>= (length reg) 4)
                (eq? (car reg) 'region) (symbol? (cadr reg))))
      #f
      (let loop ((xs (cddr reg)) (entry #f) (exits #f) (frame (cons '() '())) (seen-frame? #f))
        (if (null? xs)
            (if (and entry exits)
                (list '%region (cadr reg) (car entry) (cadr entry) exits (car frame) (cdr frame))
                #f)
            (let ((cl (car xs)))
              (cond
                ((and (list? cl) (= (length cl) 2) (eq? (car cl) 'entry) (not entry)
                      (list? (cadr cl)) (= (length (cadr cl)) 2)
                      (symbol? (caadr cl)) (symbol? (cadadr cl)))
                 (loop (cdr xs) (cadr cl) exits frame seen-frame?))
                ((and (list? cl) (= (length cl) 2) (eq? (car cl) 'exits) (not exits))
                 (let ((pe (%sim-parse-region-exits (cadr cl))))
                   (if pe (loop (cdr xs) entry pe frame seen-frame?) #f)))
                ((and (list? cl) (pair? cl) (eq? (car cl) 'frame) (not seen-frame?))
                 (let ((pf (%sim-parse-region-frame (cdr cl))))
                   (if pf (loop (cdr xs) entry exits pf #t) #f)))
                (else #f)))))))

(define (%sim-parse-regions raw-regions)
  (let ((regs (if (and (pair? raw-regions)
                       (= (length raw-regions) 1)
                       (list? (car raw-regions))
                       (pair? (car raw-regions))
                       (pair? (caar raw-regions))
                       (eq? (car (caar raw-regions)) 'region))
                  (car raw-regions)
                  raw-regions)))
    (if (or (not (list? regs)) (null? regs) (> (length regs) *axiom-max-regions*))
        #f
        (let loop ((xs regs) (seen-names '()) (acc '()))
          (if (null? xs)
              (reverse acc)
              (let ((pr (%sim-parse-single-region (car xs))))
                (if (or (not pr) (memq (region-name pr) seen-names))
                    #f
                    (loop (cdr xs)
                          (cons (region-name pr) seen-names)
                          (cons pr acc)))))))))

(define (parse-equiv-proof-v2 form)
  (if (not (and (list? form) (pair? form) (eq? (car form) 'equiv-proof)))
      #f
      (let* ((fields (cdr form))
             (fn-c (%sim-clause fields 'target-fn))
             (pre-c (%sim-clause fields 'precondition))
             (mp-c (%sim-clause fields 'matching-points))
             (lem-c (%sim-clause fields 'lemmas))
             (obs-c (%sim-clause fields 'obs-spec))
             (reg-c (%sim-clause fields 'regions))
             (mode-c (%sim-clause fields 'mode))
             (silent-c (%sim-clause fields 'max-silent-steps)))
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
                   (regions (if reg-c (%sim-parse-regions reg-c) '()))
                   (mode (if mode-c
                             (if (and (= (length mode-c) 1) (memq (car mode-c) '(default trace-prefix)))
                                 (car mode-c)
                                 #f)
                             'default))
                   (max-silent (if silent-c
                                   (if (and (= (length silent-c) 1) (integer? (car silent-c)) (> (car silent-c) 0))
                                       (car silent-c)
                                       #f)
                                   64))
                   (pre-form (if (and pre-c (pair? pre-c)) (car pre-c) #t))
                   (pre-facts (%sim-extract-non-overlapping pre-form))
                   (target-fn (if (and fn-c (pair? fn-c)) (car fn-c) "anon")))
              (if (or (not (axiom-valid-obs-spec? spec))
                      (not mps)
                      (not lemmas)
                      (not regions)
                      (not mode)
                      (not max-silent))
                  #f
                  (list '%equiv-proof-v2 target-fn pre-form mps lemmas spec pre-facts regions mode max-silent)))))))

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

(define (%sim-find-mp-index mps lblL lblR)
  (let loop ((xs mps) (i 0))
    (cond
      ((null? xs) #f)
      ((and (eq? (caar xs) lblL) (eq? (cadar xs) lblR)) i)
      (else (loop (cdr xs) (+ i 1))))))

(define (%sim-has-cfg-lbl? insts lbl)
  (or (eq? lbl '%entry)
      (axiom-cfg-has-label? insts lbl)))

(define (%sim-find-region-by-entry regions lblL lblR)
  (let loop ((xs regions))
    (cond
      ((null? xs) #f)
      ((and (eq? (region-entry-L (car xs)) lblL)
            (eq? (region-entry-R (car xs)) lblR))
       (car xs))
      (else (loop (cdr xs))))))

(define (axiom-verify-region-coverage regions mps orig-insts opt-insts)
  (if (or (not (pair? regions)) (not (pair? mps)))
      (list #f (list 'AXIOM-REGION-001 'empty-regions-or-mps))
      ;; Check C1-C3: MP membership, CFG label presence, and unique region entries
      (let chk-regs ((rs regions) (seen-pairs '()) (seen-L '()) (seen-R '()))
        (if (pair? rs)
            (let* ((reg (car rs))
                   (rname (region-name reg))
                   (eL (region-entry-L reg))
                   (eR (region-entry-R reg))
                   (pair-key (list eL eR)))
              (cond
                ((or (member pair-key seen-pairs) (memq eL seen-L) (memq eR seen-R))
                 (list #f (list 'AXIOM-REGION-001 'duplicate-region-entry rname pair-key)))
                ((not (%sim-find-mp mps eL eR))
                 (list #f (list 'AXIOM-REGION-001 'region-entry-not-in-mps rname pair-key)))
                ((not (%sim-has-cfg-lbl? orig-insts eL))
                 (list #f (list 'AXIOM-REGION-001 'missing-cfg-label (list rname 'left eL))))
                ((not (%sim-has-cfg-lbl? opt-insts eR))
                 (list #f (list 'AXIOM-REGION-001 'missing-cfg-label (list rname 'right eR))))
                (else
                 ;; Check every declared exit
                 (let chk-ex ((es (region-exits reg)))
                   (if (null? es)
                       (chk-regs (cdr rs) (cons pair-key seen-pairs) (cons eL seen-L) (cons eR seen-R))
                       (let* ((ex (car es))
                              (xL (car ex))
                              (xR (cadr ex)))
                         (cond
                           ((and (eq? xL '%return) (eq? xR '%return))
                            (chk-ex (cdr es)))
                           ((or (eq? xL '%return) (eq? xR '%return))
                            (list #f (list 'AXIOM-REGION-001 'asymmetric-return-exit (list rname ex))))
                           ((not (%sim-find-mp mps xL xR))
                            (list #f (list 'AXIOM-REGION-001 'region-exit-not-in-mps (list rname ex))))
                           ((not (%sim-has-cfg-lbl? orig-insts xL))
                            (list #f (list 'AXIOM-REGION-001 'missing-cfg-label (list rname 'left xL))))
                           ((not (%sim-has-cfg-lbl? opt-insts xR))
                            (list #f (list 'AXIOM-REGION-001 'missing-cfg-label (list rname 'right xR))))
                           ((not (%sim-find-region-by-entry regions xL xR))
                            (list #f (list 'AXIOM-REGION-001 'uncovered-region-exit (list rname ex))))
                           (else (chk-ex (cdr es))))))))))
            ;; Check C4: Function entry MP must have a region
            (let* ((root-key (list (caar mps) (cadar mps)))
                   (root-reg (%sim-find-region-by-entry regions (car root-key) (cadr root-key))))
              (if (not root-reg)
                  (list #f (list 'AXIOM-REGION-001 'missing-entry-region root-key))
                  ;; C5-C6: BFS reachability & full MP/region coverage + %return reachability
                  (let bfs ((queue (list root-key)) (visited '()) (has-ret? #f))
                    (if (null? queue)
                        (cond
                          ((not has-ret?)
                           (list #f (list 'AXIOM-REGION-001 'no-return-region root-key)))
                          (else
                           (let ((unreach-reg
                                  (let ur ((xs regions))
                                    (if (null? xs)
                                        #f
                                        (let ((k (list (region-entry-L (car xs)) (region-entry-R (car xs)))))
                                          (if (member k visited) (ur (cdr xs)) (car xs)))))))
                             (if unreach-reg
                                 (list #f (list 'AXIOM-REGION-001 'unreachable-region (region-name unreach-reg)))
                                 (let ((uncov-mp
                                        (let um ((ms mps))
                                          (if (null? ms)
                                              #f
                                              (let ((k (list (caar ms) (cadar ms))))
                                                (if (member k visited) (um (cdr ms)) k))))))
                                   (if uncov-mp
                                       (list #f (list 'AXIOM-REGION-001 'uncovered-matching-point uncov-mp))
                                       (list #t 'ok)))))))
                        (let ((cur (car queue))
                              (rest (cdr queue)))
                          (if (member cur visited)
                              (bfs rest visited has-ret?)
                              (let* ((reg (%sim-find-region-by-entry regions (car cur) (cadr cur)))
                                     (exits (region-exits reg)))
                                (let add-ex ((es exits) (q rest) (ret? has-ret?))
                                  (if (null? es)
                                      (bfs q (cons cur visited) ret?)
                                      (let ((ex (car es)))
                                        (if (and (eq? (car ex) '%return) (eq? (cadr ex) '%return))
                                            (add-ex (cdr es) q #t)
                                            (if (member ex visited)
                                                (add-ex (cdr es) q ret?)
                                                (add-ex (cdr es) (append q (list ex)) ret?)))))))))))))))))

(define (%sim-unwrap-mp-reg x)
  (cond
    ((and (pair? x) (eq? (car x) 'sym-in) (pair? (cdr x)))
     (%sim-unwrap-mp-reg (cadr x)))
    ((and (pair? x) (eq? (car x) 'mp-eq) (= (length x) 3))
     (caddr x))
    (else x)))

(define (%sim-addr-disjoint-from-base? w-addr base unary-facts)
  (let* ((w-root (%equiv-addr-root-base w-addr))
         (w-sym (%sim-unwrap-mp-reg w-root))
         (b-sym (%sim-unwrap-mp-reg base))
         (w-off (if (and (pair? w-addr) (eq? (car w-addr) 'sym-addr) (= (length w-addr) 3))
                    (caddr w-addr)
                    0)))
    (cond
      ((or (%equiv-base-matches? w-root base)
           (equal? w-sym b-sym))
       #f)
      ((and (memq w-root '(%stack %rsp %sp))
            (not (memq b-sym '(%stack %rsp %sp))))
       #t)
      (else
       (let loop ((fs unary-facts))
         (if (null? fs)
             #f
             (let ((f (car fs)))
               (cond
                 ((and (pair? f) (eq? (car f) 'disjoint-base) (= (length f) 3))
                  (let ((f1 (%sim-unwrap-mp-reg (cadr f)))
                        (f2 (%sim-unwrap-mp-reg (caddr f))))
                    (if (or (and (equal? w-sym f1) (equal? b-sym f2))
                            (and (equal? w-sym f2) (equal? b-sym f1)))
                        #t
                        (loop (cdr fs)))))
                 ((and (pair? f) (eq? (car f) 'disjoint-range) (= (length f) 7)
                       (integer? w-off))
                  (let ((f1 (%sim-unwrap-mp-reg (list-ref f 1)))
                        (lo1 (list-ref f 2)) (hi1 (list-ref f 3))
                        (f2 (%sim-unwrap-mp-reg (list-ref f 4)))
                        (lo2 (list-ref f 5)) (hi2 (list-ref f 6)))
                    (if (or (and (equal? w-sym f1) (>= w-off lo1) (< w-off hi1) (equal? b-sym f2))
                            (and (equal? w-sym f2) (>= w-off lo2) (< w-off hi2) (equal? b-sym f1)))
                        #t
                        (loop (cdr fs)))))
                 (else (loop (cdr fs)))))))))))

(define (axiom-verify-region-frame region init-stL final-stL init-stR final-stR assumptions lemmas unary-facts fuel-box)
  (let ((rname (region-name region))
        (pregs (region-preserved-regs region))
        (pmem (region-preserved-mem region)))
    (let chk-regs ((rs pregs))
      (if (null? rs)
          (let ((addrs-L (axiom-region-written-addrs (%sym-state-mem final-stL) (%sym-state-mem init-stL)))
                (addrs-R (axiom-region-written-addrs (%sym-state-mem final-stR) (%sym-state-mem init-stR))))
            (let chk-mem ((bases pmem))
              (if (null? bases)
                  (list #t 'ok)
                  (let* ((base (car bases))
                         (bad-L (let loop ((as addrs-L))
                                  (if (null? as) #f
                                      (if (%sim-addr-disjoint-from-base? (car as) base unary-facts)
                                          (loop (cdr as))
                                          (car as)))))
                         (bad-R (let loop ((as addrs-R))
                                  (if (null? as) #f
                                      (if (%sim-addr-disjoint-from-base? (car as) base unary-facts)
                                          (loop (cdr as))
                                          (car as))))))
                    (cond
                      (bad-L (list #f (list 'AXIOM-REGION-002 'frame-mem-clobbered (list rname 'left base bad-L))))
                      (bad-R (list #f (list 'AXIOM-REGION-002 'frame-mem-clobbered (list rname 'right base bad-R))))
                      (else (chk-mem (cdr bases))))))))
          (let* ((r (car rs))
                 (iL (%sym-reg-ref init-stL r #f))
                 (fL (%sym-reg-ref final-stL r #f))
                 (imp-L (axiom-check-implication assumptions iL fL lemmas unary-facts fuel-box)))
            (if (not (eq? (car imp-L) 'valid))
                (list #f (list 'AXIOM-REGION-002 'frame-reg-clobbered (list rname 'left r iL fL)))
                (let* ((iR (%sym-reg-ref init-stR r #f))
                       (fR (%sym-reg-ref final-stR r #f))
                       (imp-R (axiom-check-implication assumptions iR fR lemmas unary-facts fuel-box)))
                  (if (not (eq? (car imp-R) 'valid))
                      (list #f (list 'AXIOM-REGION-002 'frame-reg-clobbered (list rname 'right r iR fR)))
                      (chk-regs (cdr rs))))))))))

(define (axiom-verify-compositional-regions proof-form orig-insts opt-insts extra-unary-facts)
  (let ((parsed (parse-equiv-proof-v2 proof-form)))
    (cond
      ((or (axiom-forged-ast? opt-insts) (not (proof-scan-for-forged-seal! opt-insts)))
       (list 'rejected 'forged-seal 'PROOF-CWE-807))
      ((not parsed)
       (list 'rejected 'malformed-equiv-proof proof-form))
      ((null? (list-ref parsed 7))
       (list 'rejected 'missing-regions proof-form))
      ((not (car (axiom-check-precondition-sat (list-ref parsed 2))))
       (list 'rejected 'vacuous-precondition (list-ref parsed 2)))
      (else
       (let* ((mps (list-ref parsed 3))
              (lemmas (list-ref parsed 4))
              (spec (list-ref parsed 5))
              (pre-facts (list-ref parsed 6))
              (regions (list-ref parsed 7))
              (all-facts (append extra-unary-facts pre-facts))
              (frame-bytes (obs-spec-scratch-frame-bytes spec))
              (cov-res (axiom-verify-region-coverage regions mps orig-insts opt-insts)))
         (if (not (car cov-res))
             (list 'rejected 'region-coverage-failed (cadr cov-res))
             (let loop-regs ((cur-regs regions))
               (if (null? cur-regs)
                   (let ((sealed (axiom-equiv-seal! *proof-seal-cap*
                                                    '(:simulation-equiv :compositional-regions :equiv-verified)
                                                    opt-insts)))
                     (list 'proved *proof-seal-cap* 'CompositionalRegionEquiv sealed))
                   (let* ((reg (car cur-regs))
                          (rname (region-name reg))
                          (entry-L (region-entry-L reg))
                          (entry-R (region-entry-R reg))
                          (exits (region-exits reg))
                          (L-stops (map (lambda (x) (car x)) exits))
                          (R-stops (map (lambda (x) (cadr x)) exits))
                          (entry-mp (%sim-find-mp mps entry-L entry-R))
                          (entry-idx (%sim-find-mp-index mps entry-L entry-R))
                          (entry-rel (list-ref entry-mp 2))
                          ;; Bounded per-region DAG budget (avoids whole-function term explosion)
                          (region-fuel (cons *proof-equiv-max-steps* '()))
                          (norm-fn (lambda (e) (equiv-norm-expr e lemmas all-facts region-fuel)))
                          (states-pair (%sim-make-mp-states entry-idx entry-rel orig-insts opt-insts))
                          (st0-L (car states-pair))
                          (st0-R (cdr states-pair))
                          (leaves-L (axiom-sym-exec-region orig-insts entry-L L-stops st0-L lemmas all-facts region-fuel))
                          (leaves-R (axiom-sym-exec-region opt-insts entry-R R-stops st0-R lemmas all-facts region-fuel)))
                     (let ((bad-L (let f ((xs leaves-L))
                                    (if (null? xs) #f
                                        (cond
                                          ((not (eq? (caar xs) 'reached)) (car xs))
                                          ((not (memq (cadr (car xs)) L-stops))
                                           (list 'undeclared-exit (cadr (car xs))))
                                          (else (f (cdr xs)))))))
                           (bad-R (let f ((xs leaves-R))
                                    (if (null? xs) #f
                                        (cond
                                          ((not (eq? (caar xs) 'reached)) (car xs))
                                          ((not (memq (cadr (car xs)) R-stops))
                                           (list 'undeclared-exit (cadr (car xs))))
                                          (else (f (cdr xs))))))))
                       (cond
                         ((and bad-L (eq? (car bad-L) 'undeclared-exit))
                          (list 'rejected 'region-coverage-failed
                                (list 'AXIOM-REGION-001 'undeclared-region-exit rname 'left (cadr bad-L))))
                         ((and bad-R (eq? (car bad-R) 'undeclared-exit))
                          (list 'rejected 'region-coverage-failed
                                (list 'AXIOM-REGION-001 'undeclared-region-exit rname 'right (cadr bad-R))))
                         (bad-L
                          (list 'rejected (car bad-L) (list 'from-region rname 'left bad-L)))
                         (bad-R
                          (list 'rejected (car bad-R) (list 'from-region rname 'right bad-R)))
                         (else
                          (let* ((tagged-L (%sim-tag-origins leaves-L))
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
                                                (let find-ex ((es exits))
                                                  (cond
                                                    ((null? es) #f)
                                                    ((eq? (cadar es) end-R) (caar es))
                                                    (else (find-ex (cdr es)))))))
                                          (if (not expected-end-L)
                                              (list #f (list 'region-coverage-failed
                                                             (list 'AXIOM-REGION-001 'undeclared-region-exit rname 'right end-R)))
                                              (let ((match-entry
                                                     (let mloop ((ls tagged-L) (best #f))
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
                                                    (list #f (list 'unmatched-path (list rname entry-L entry-R) (list expected-end-L end-R)))
                                                    (let* ((orig-i (car match-entry))
                                                           (match-L (cadr match-entry))
                                                           (pc-L (list-ref match-L 2))
                                                           (st-L (list-ref match-L 3))
                                                           (assumps (append pc-L pc-R))
                                                           (fr-res (axiom-verify-region-frame
                                                                    reg st0-L st-L st0-R st-R
                                                                    assumps lemmas all-facts region-fuel)))
                                                      (set-car! used-origins-box (cons orig-i (car used-origins-box)))
                                                      (if (not (car fr-res))
                                                          (list #f (list 'region-frame-violated (cadr fr-res)))
                                                          (if (eq? end-R '%return)
                                                              (let* ((imp-fn (lambda (a b)
                                                                               (axiom-check-implication assumps a b lemmas all-facts region-fuel)))
                                                                     (obs-r (obs-spec-check-states-with-eq
                                                                             spec st-L st-R frame-bytes norm-fn imp-fn
                                                                             %sym-reg-ref %sym-state-mem %sym-state-trace)))
                                                                (if (car obs-r)
                                                                    (rloop (cdr rs))
                                                                    (list #f (list 'obs-mismatch (list rname entry-L entry-R) (cadr obs-r)))))
                                                              (let* ((target-mp (%sim-find-mp mps expected-end-L end-R))
                                                                     (target-rel (list-ref target-mp 2))
                                                                     (rel-r (%sim-check-relation target-rel st-L st-R spec frame-bytes assumps lemmas all-facts region-fuel)))
                                                                (if (car rel-r)
                                                                    (rloop (cdr rs))
                                                                    (list #f (list 'relation-failed
                                                                                   (list rname entry-L entry-R)
                                                                                   (list expected-end-L end-R)
                                                                                   (cadr rel-r))))))))))))))))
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
                                     (list 'rejected 'uncovered-left-path (list rname (list entry-L entry-R) (list-ref uncovered 1)))
                                     (loop-regs (cdr cur-regs)))))))))))))))))))

(define (axiom-verify-simulation proof-form orig-insts opt-insts extra-unary-facts)
  (let ((parsed (parse-equiv-proof-v2 proof-form)))
    (cond
      ((or (axiom-forged-ast? opt-insts) (not (proof-scan-for-forged-seal! opt-insts)))
       (list 'rejected 'forged-seal 'PROOF-CWE-807))
      ((not parsed)
       (list 'rejected 'malformed-equiv-proof proof-form))
      ((not (car (axiom-check-precondition-sat (list-ref parsed 2))))
       (list 'rejected 'vacuous-precondition (list-ref parsed 2)))
      ((pair? (list-ref parsed 7))
       (axiom-verify-compositional-regions proof-form orig-insts opt-insts extra-unary-facts))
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

;;; -----------------------------------------------------------------------
;;; Non-Terminating TracePrefixSimulation Verifier (Phase V4-4 / #1061)
;;; -----------------------------------------------------------------------

(define (axiom-verify-trace-prefix-simulation proof-form orig-insts opt-insts extra-unary-facts)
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
              (max-silent (list-ref parsed 9))
              (all-facts (append extra-unary-facts pre-facts))
              (frame-bytes (obs-spec-scratch-frame-bytes spec))
              (fuel-box (cons *proof-equiv-max-steps* '()))
              (norm-fn (lambda (e) (equiv-norm-expr e lemmas all-facts fuel-box)))
              (L-stops (map (lambda (x) (car x)) mps))
              (R-stops (map (lambda (x) (cadr x)) mps)))
         (let loop-mps ((cur-mps mps) (idx 0))
           (if (null? cur-mps)
               (let ((sealed (axiom-equiv-seal! *proof-seal-cap*
                                                '(:trace-sim-verified :simulation-equiv :equiv-verified)
                                                opt-insts)))
                 (list 'proved *proof-seal-cap* 'TracePrefixSimulation sealed))
               (let* ((mp (car cur-mps))
                      (lbl-L (list-ref mp 0))
                      (lbl-R (list-ref mp 1))
                      (rel (list-ref mp 2))
                      (states-pair (%sim-make-mp-states idx rel orig-insts opt-insts))
                      (st0-L (car states-pair))
                      (st0-R (cdr states-pair))
                      (leaves-L (axiom-sym-exec-trace-bounded orig-insts lbl-L L-stops st0-L lemmas all-facts fuel-box max-silent))
                      (leaves-R (axiom-sym-exec-trace-bounded opt-insts lbl-R R-stops st0-R lemmas all-facts fuel-box max-silent))
                      (bad-L (let f ((xs leaves-L))
                               (if (null? xs) #f
                                   (if (not (eq? (caar xs) 'reached)) (car xs) (f (cdr xs))))))
                      (bad-R (let f ((xs leaves-R))
                               (if (null? xs) #f
                                   (if (not (eq? (caar xs) 'reached)) (car xs) (f (cdr xs)))))))
                 (cond
                   ((and bad-L (memq (car bad-L) '(silent-spin-exceeded uncut-cycle)))
                    (list 'rejected 'AXIOM-TRACE-001 (list 'silent-infinite-loop 'left (list lbl-L lbl-R) bad-L)))
                   ((and bad-R (memq (car bad-R) '(silent-spin-exceeded uncut-cycle)))
                    (list 'rejected 'AXIOM-TRACE-001 (list 'silent-infinite-loop 'right (list lbl-L lbl-R) bad-R)))
                   (bad-L
                    (list 'rejected (car bad-L) (list 'from-mp (list lbl-L lbl-R) 'left bad-L)))
                   (bad-R
                    (list 'rejected (car bad-R) (list 'from-mp (list lbl-L lbl-R) 'right bad-R)))
                   (else
                    (let* ((tagged-L (%sim-tag-origins leaves-L))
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
                                               (let mloop ((ls tagged-L) (best #f))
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
                                                     (assumps (append pc-L pc-R))
                                                     (tp-chk (obs-spec-check-trace-prefix
                                                              spec
                                                              (%sym-state-trace st-L)
                                                              (%sym-state-trace st-R)
                                                              norm-fn)))
                                                (set-car! used-origins-box (cons orig-i (car used-origins-box)))
                                                (if (not (car tp-chk))
                                                    (list #f (list 'trace-prefix-mismatch (list lbl-L lbl-R) (cadr tp-chk)))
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
                                                                             (cadr rel-r))))))))))))))))
                      (if (not (car r-res))
                          (let ((tag (car (cadr r-res))))
                            (if (memq tag '(trace-prefix-mismatch unmatched-path))
                                (list 'rejected 'AXIOM-TRACE-001 (cadr r-res))
                                (list 'rejected tag (cadr r-res))))
                          (let ((uncovered (let uloop ((i 0))
                                             (if (>= i (length leaves-L))
                                                 #f
                                                 (if (member i (car used-origins-box))
                                                     (uloop (+ i 1))
                                                     (list-ref leaves-L i))))))
                            (if uncovered
                                (list 'rejected 'AXIOM-TRACE-001 (list 'uncovered-left-trace (list lbl-L lbl-R) (list-ref uncovered 1)))
                                (loop-mps (cdr cur-mps) (+ idx 1))))))))))))))))

;;; -----------------------------------------------------------------------
;;; JIT Speculative Guard Deopt Equivalence Verifier (Phase V4-4 / #1061)
;;; -----------------------------------------------------------------------

(define *jit-deopt-max-virtual-depth* 32)

(define (%sim-snapshot-field snap tag)
  (let ((hit (assq tag (cdr snap))))
    (if hit (cadr hit) #f)))

(define (%sim-snapshot-vobj-conjs v-name fields v-defs acc depth)
  (if (> depth *jit-deopt-max-virtual-depth*)
      #f
      (let loop ((fs fields) (idx 0) (cur acc))
        (if (null? fs)
            cur
            (let* ((f-expr (car fs))
                   (sub (if (symbol? f-expr) (assq f-expr v-defs) #f)))
              (if sub
                  (let ((sr (%sim-snapshot-vobj-conjs f-expr (cddr sub) v-defs cur (+ depth 1))))
                    (if (not sr) #f (loop (cdr fs) (+ idx 1) sr)))
                  (let ((l-sym (string->symbol
                                (string-append "L." (symbol->string v-name) "." (number->string idx))))
                        (r-term (if (integer? f-expr)
                                    f-expr
                                    (if (symbol? f-expr)
                                        (string->symbol (string-append "R." (symbol->string f-expr)))
                                        #f))))
                    (if (not r-term)
                        #f
                        (loop (cdr fs) (+ idx 1) (cons (list '= l-sym r-term) cur))))))))))

(define (%sim-project-snapshot-rel snap)
  (if (not (and (list? snap) (pair? snap) (eq? (car snap) '%deopt-snapshot)))
      #f
      (let ((fvars (%sim-snapshot-field snap '%frame-vars))
            (vobjs (%sim-snapshot-field snap '%virtual-objects)))
        (if (or (not (list? fvars)) (not (list? vobjs)))
            #f
            (let loop ((xs fvars) (acc '()))
              (if (null? xs)
                  (let ((ordered (reverse (cons '(mem-eq-outside-scratch? L.mem R.mem) acc))))
                    (if (null? (cdr ordered))
                        (car ordered)
                        (cons 'and ordered)))
                  (let ((b (car xs)))
                    (if (not (and (pair? b) (symbol? (car b))))
                        #f
                        (let* ((vsym (car b))
                               (loc (cdr b))
                               (vhit (if (symbol? loc) (assq loc vobjs) #f)))
                          (if vhit
                              (let ((vc (%sim-snapshot-vobj-conjs loc (cddr vhit) vobjs acc 0)))
                                (if (not vc) #f (loop (cdr xs) vc)))
                              (let ((r-term (if (integer? loc)
                                                loc
                                                (if (symbol? loc)
                                                    (string->symbol (string-append "R." (symbol->string loc)))
                                                    #f))))
                                (if (not r-term)
                                    #f
                                    (loop (cdr xs)
                                          (cons (list '= (string->symbol (string-append "L." (symbol->string vsym))) r-term)
                                                acc))))))))))))))

(define (axiom-verify-jit-deopt-equivalence fn-name orig-insts opt-insts bailout-L bailout-R snap-or-rel obs-spec)
  (cond
    ((or (axiom-forged-ast? opt-insts) (not (proof-scan-for-forged-seal! opt-insts)))
     (list 'rejected 'forged-seal 'PROOF-CWE-807))
    ((not (and (axiom-cfg-has-label? orig-insts bailout-L)
               (axiom-cfg-has-label? opt-insts bailout-R)))
     (list 'rejected 'AXIOM-DEOPT-001 (list 'missing-bailout-label bailout-L bailout-R)))
    (else
     (let ((rel (if (and (pair? snap-or-rel) (eq? (car snap-or-rel) '%deopt-snapshot))
                    (%sim-project-snapshot-rel snap-or-rel)
                    (if (pair? snap-or-rel) snap-or-rel #f))))
       (if (not rel)
           (list 'rejected 'AXIOM-DEOPT-001 (list 'invalid-deopt-snapshot snap-or-rel))
           (let* ((proof-form
                   (list 'equiv-proof
                         (list 'target-fn (if (symbol? fn-name) (symbol->string fn-name) fn-name))
                         (list 'matching-points
                               (list (list bailout-L bailout-R) (list 'relation rel)))
                         (list 'obs-spec obs-spec)))
                  (sim-res (axiom-verify-simulation proof-form orig-insts opt-insts '())))
             (if (and (pair? sim-res) (eq? (car sim-res) 'proved) (axiom-seal-cap-valid? (cadr sim-res)))
                 (list 'proved
                       *proof-seal-cap*
                       'DeoptEquiv
                       (axiom-equiv-seal! *proof-seal-cap*
                                          '(:deopt-verified :simulation-equiv :equiv-verified)
                                          opt-insts))
                 (list 'rejected 'AXIOM-DEOPT-001 sim-res))))))))
