;;; =======================================================================
;;; ULisp Compiler Pass 132: Braun et al. (2013) SSA & Block Arguments Engine
;;; =======================================================================

;;; Conforms to DSN-33 Section 8.1, DSN-33-02 Section 6.1 & Issue #827
;;; =======================================================================

(define (make-braun-cfg)
  (list (cons 'blocks '())            ; (label . (insts ...))
        (cons 'order '())             ; (lbl1 lbl2 ...)
        (cons 'preds '())             ; (label . (pred1 pred2 ...))
        (cons 'succs '())             ; (label . (succ1 succ2 ...))
        (cons 'sealed '())            ; (lbl1 lbl2 ...)
        (cons 'params '())            ; (label . (p1 p2 ...))
        (cons 'defs '())              ; ((var . lbl) . val)
        (cons 'incomplete '())        ; (label . ((param . var) ...))
        (cons 'incoming '())          ; ((param . pred) . val)
        (cons 'replacements '())      ; (param . canonical-val)
        (cons 'terminators '())       ; (label . terminator-inst)
        (cons 'rep-types '())         ; (val/param . rep-type)
        (cons 'phi-users '())         ; (val . ((user-param . user-block-lbl) ...))
        (cons 'param-vars '())        ; (param . var)
        (cons 'current-block #f)))

;;; -----------------------------------------------------------------------
;;; Representation Type Lattice (Issue #618: bot <= raw-i64 <= top)
;;; -----------------------------------------------------------------------
(define (braun-rep-bot) 'bot)
(define (braun-rep-raw-i64) 'raw-i64)
(define (braun-rep-tagged-fixnum) 'tagged-fixnum)
(define (braun-rep-top) 'top)

(define (braun-rep-lub r1 r2)
  (cond
    ((eq? r1 'bot) r2)
    ((eq? r2 'bot) r1)
    ((eq? r1 r2) r1)
    (else 'top)))

(define (braun-set-rep-type! cfg val rep)
  (let* ((reps (braun-cfg-ref cfg 'rep-types))
         (entry (assoc val reps)))
    (if entry
        (set-cdr! entry rep)
        (braun-cfg-set! cfg 'rep-types (cons (cons val rep) reps)))))

(define (braun-get-rep-type cfg val)
  (let* ((reps (braun-cfg-ref cfg 'rep-types))
         (entry (assoc val reps)))
    (if entry (cdr entry) 'bot)))

(define (braun-infer-block-params-rep! cfg)
  (let ((order (braun-cfg-ref cfg 'order)))
    (for-each
     (lambda (block-lbl)
       (let ((params (braun-get-params cfg block-lbl))
             (preds (braun-get-preds cfg block-lbl)))
         (for-each
          (lambda (param)
            (let ((inferred-rep
                   (let loop ((ps preds) (acc 'bot))
                     (if (null? ps) acc
                         (let* ((pred (car ps))
                                (inc (braun-resolve-val cfg (braun-get-incoming cfg param pred)))
                                (inc-rep (braun-get-rep-type cfg inc)))
                           (loop (cdr ps) (braun-rep-lub acc inc-rep)))))))
              (if (not (eq? inferred-rep 'bot))
                  (braun-set-rep-type! cfg param inferred-rep))))
          params)))
     order)
    cfg))

(define (braun-get-raw-params cfg)
  (let* ((reps (braun-cfg-ref cfg 'rep-types)))
    (let loop ((rs reps) (acc '()))
      (if (null? rs) (reverse acc)
          (if (eq? (cdar rs) 'raw-i64)
              (loop (cdr rs) (cons (caar rs) acc))
              (loop (cdr rs) acc))))))

(define (braun-cfg-ref cfg key)
  (let ((entry (assq key cfg)))
    (if entry (cdr entry) '())))

(define (braun-cfg-set! cfg key val)
  (let ((entry (assq key cfg)))
    (if entry
        (set-cdr! entry val)
        (error "Unknown Braun CFG key:" key))))

(define (braun-new-block! cfg label)
  (let ((order (braun-cfg-ref cfg 'order))
        (blocks (braun-cfg-ref cfg 'blocks))
        (preds (braun-cfg-ref cfg 'preds))
        (succs (braun-cfg-ref cfg 'succs))
        (params (braun-cfg-ref cfg 'params))
        (incomplete (braun-cfg-ref cfg 'incomplete))
        (terms (braun-cfg-ref cfg 'terminators)))
    (braun-cfg-set! cfg 'order (append order (list label)))
    (braun-cfg-set! cfg 'blocks (cons (cons label '()) blocks))
    (braun-cfg-set! cfg 'preds (cons (cons label '()) preds))
    (braun-cfg-set! cfg 'succs (cons (cons label '()) succs))
    (braun-cfg-set! cfg 'params (cons (cons label '()) params))
    (braun-cfg-set! cfg 'incomplete (cons (cons label '()) incomplete))
    (braun-cfg-set! cfg 'terminators (cons (cons label #f) terms))
    (braun-cfg-set! cfg 'current-block label)
    label))

(define (braun-update-sealed-block-edge! cfg from-lbl to-lbl)
  (let ((params (braun-get-params cfg to-lbl)))
    (for-each
     (lambda (param)
       (let ((var (braun-get-param-var cfg param)))
         (if var
             (let ((val (braun-read-variable cfg var from-lbl)))
               (braun-set-incoming! cfg param from-lbl val)
               (braun-try-remove-trivial! cfg to-lbl param '())))))
     params)))

(define (braun-add-edge! cfg from-lbl to-lbl)
  (let* ((preds (braun-cfg-ref cfg 'preds))
         (p-entry (assq to-lbl preds))
         (succs (braun-cfg-ref cfg 'succs))
         (s-entry (assq from-lbl succs)))
    ;; Update preds
    (if p-entry
        (if (not (memq from-lbl (cdr p-entry)))
            (set-cdr! p-entry (append (cdr p-entry) (list from-lbl))))
        (braun-cfg-set! cfg 'preds (cons (list to-lbl from-lbl) preds)))
    ;; Update succs
    (if s-entry
        (if (not (memq to-lbl (cdr s-entry)))
            (set-cdr! s-entry (append (cdr s-entry) (list to-lbl))))
        (braun-cfg-set! cfg 'succs (cons (list from-lbl to-lbl) succs)))
    ;; If to-lbl is already sealed, dynamically update its block arguments
    (if (memq to-lbl (braun-cfg-ref cfg 'sealed))
        (braun-update-sealed-block-edge! cfg from-lbl to-lbl))))

(define (braun-get-preds cfg block-lbl)
  (let ((entry (assq block-lbl (braun-cfg-ref cfg 'preds))))
    (if entry (cdr entry) '())))

(define (braun-get-succs cfg block-lbl)
  (let ((entry (assq block-lbl (braun-cfg-ref cfg 'succs))))
    (if entry (cdr entry) '())))

(define (braun-get-params cfg block-lbl)
  (let ((entry (assq block-lbl (braun-cfg-ref cfg 'params))))
    (if entry (cdr entry) '())))

(define (braun-add-param! cfg block-lbl param)
  (let* ((params (braun-cfg-ref cfg 'params))
         (entry (assq block-lbl params)))
    (if entry
        (if (not (memq param (cdr entry)))
            (set-cdr! entry (append (cdr entry) (list param))))
        (braun-cfg-set! cfg 'params (cons (list block-lbl param) params)))))

(define (braun-set-param-var! cfg param var)
  (let* ((pvars (braun-cfg-ref cfg 'param-vars))
         (entry (assq param pvars)))
    (if entry
        (set-cdr! entry var)
        (braun-cfg-set! cfg 'param-vars (cons (cons param var) pvars)))))

(define (braun-get-param-var cfg param)
  (let ((entry (assq param (braun-cfg-ref cfg 'param-vars))))
    (if entry (cdr entry) #f)))

(define (braun-write-variable! cfg var block-lbl val)
  (let* ((defs (braun-cfg-ref cfg 'defs))
         (key (cons var block-lbl))
         (entry (assoc key defs)))
    (if entry
        (set-cdr! entry val)
        (braun-cfg-set! cfg 'defs (cons (cons key val) defs)))))

(define (braun-resolve-val cfg val)
  (let loop ((v val) (visited '()))
    (if (or (not (symbol? v)) (memq v visited))
        v
        (let* ((reps (braun-cfg-ref cfg 'replacements))
               (entry (assq v reps)))
          (if entry
              (loop (cdr entry) (cons v visited))
              v)))))

(define (braun-member? x lst)
  (let loop ((xs lst))
    (cond
      ((null? xs) #f)
      ((equal? (car xs) x) #t)
      (else (loop (cdr xs))))))

(define (braun-add-phi-user! cfg val param block-lbl)
  (if (symbol? val)
      (let* ((users-map (braun-cfg-ref cfg 'phi-users))
             (entry (assq val users-map))
             (item (cons param block-lbl)))
        (if entry
            (if (not (braun-member? item (cdr entry)))
                (set-cdr! entry (cons item (cdr entry))))
            (braun-cfg-set! cfg 'phi-users (cons (list val item) users-map))))))

(define (braun-get-phi-users cfg val)
  (let ((entry (assq val (braun-cfg-ref cfg 'phi-users))))
    (if entry (cdr entry) '())))

(define (braun-find-block-of-param cfg param)
  (let loop ((blocks (braun-cfg-ref cfg 'params)))
    (if (null? blocks) #f
        (if (memq param (cdar blocks))
            (caar blocks)
            (loop (cdr blocks))))))

(define (braun-set-incoming! cfg param pred val)
  (let* ((inc (braun-cfg-ref cfg 'incoming))
         (key (cons param pred))
         (entry (assoc key inc)))
    (if entry
        (set-cdr! entry val)
        (braun-cfg-set! cfg 'incoming (cons (cons key val) inc))))
  (let ((b-lbl (braun-find-block-of-param cfg param)))
    (if b-lbl (braun-add-phi-user! cfg val param b-lbl))))

(define (braun-get-incoming cfg param pred)
  (let* ((inc (braun-cfg-ref cfg 'incoming))
         (key (cons param pred))
         (entry (assoc key inc)))
    (if entry (cdr entry) #f)))

;;; Braun et al. (2013) Section 3.2: Recursive Trivial Phi Elimination
(define (braun-try-remove-trivial! cfg block-lbl param visited)
  (if (memq param visited)
        param ;; Cycle detected: break recursion safely (CWE-400 defense)
        (let* ((preds (braun-get-preds cfg block-lbl)))
          (let loop ((ps preds) (same #f) (trivial? #t))
            (if (null? ps)
                (if trivial?
                    (let ((replacement (if same same param)))
                      (if (not (equal? replacement param))
                          (begin
                            ;; 1. Register canonical replacement
                            (let ((reps (braun-cfg-ref cfg 'replacements)))
                              (braun-cfg-set! cfg 'replacements (cons (cons param replacement) reps)))
                            ;; 2. Remove param from block's parameter list
                            (let* ((params (braun-cfg-ref cfg 'params))
                                   (p-entry (assq block-lbl params)))
                              (if p-entry
                                  (set-cdr! p-entry (filter (lambda (p) (not (eq? p param))) (cdr p-entry)))))
                            ;; 3. Braun 2013: Recursively check all users of this phi
                            (let ((users (braun-get-phi-users cfg param))
                                  (new-visited (cons param visited)))
                              (for-each
                               (lambda (u-pair)
                                 (let ((user-param (car u-pair))
                                       (user-block (cdr u-pair)))
                                   (if (and user-block (memq user-param (braun-get-params cfg user-block)))
                                       (braun-try-remove-trivial! cfg user-block user-param new-visited))))
                               users))
                            replacement)
                          param))
                    param)
                (let* ((pred (car ps))
                       (raw-op (braun-get-incoming cfg param pred))
                       (op (if raw-op (braun-resolve-val cfg raw-op) param)))
                  (cond
                    ((or (equal? op param) (equal? op same))
                     ;; Unique value so far or self-reference: ignore
                     (loop (cdr ps) same trivial?))
                    ((eq? same #f)
                     ;; First non-self operand encountered
                     (loop (cdr ps) op trivial?))
                    (else
                     ;; Multiple distinct operands: non-trivial phi!
                     (loop '() same #f))))))))) 

(define (braun-add-arguments! cfg block-lbl param var)
  (let ((preds (braun-get-preds cfg block-lbl)))
    (for-each
     (lambda (pred)
       (let ((val (braun-read-variable cfg var pred)))
         (braun-set-incoming! cfg param pred val)))
     preds)
    (braun-try-remove-trivial! cfg block-lbl param '())))

(define (braun-read-variable-recursive cfg var block-lbl)
  (let* ((sealed (braun-cfg-ref cfg 'sealed))
         (is-sealed? (memq block-lbl sealed)))
    (if (not is-sealed?)
        ;; Incomplete CFG: block not sealed yet
        (let ((param (unique-label-sym (string-append "ba_" (symbol->string var) "_"))))
          (braun-add-param! cfg block-lbl param)
          (braun-set-param-var! cfg param var)
          (let* ((incomp (braun-cfg-ref cfg 'incomplete))
                 (entry (assq block-lbl incomp)))
            (if entry
                (set-cdr! entry (cons (cons param var) (cdr entry)))
                (braun-cfg-set! cfg 'incomplete (cons (list block-lbl (cons param var)) incomp))))
          (braun-write-variable! cfg var block-lbl param)
          param)
        ;; Sealed block
        (let ((preds (braun-get-preds cfg block-lbl)))
          (cond
            ((null? preds)
             var)
            ((and (null? (cdr preds)) (not (eq? (car preds) block-lbl)))
             ;; Single predecessor optimization: no block argument needed!
             (let ((val (braun-read-variable cfg var (car preds))))
               (braun-write-variable! cfg var block-lbl val)
               val))
            (else
             ;; Multiple predecessors: create block argument
             (let ((param (unique-label-sym (string-append "ba_" (symbol->string var) "_"))))
               (braun-add-param! cfg block-lbl param)
               (braun-set-param-var! cfg param var)
               (braun-write-variable! cfg var block-lbl param)
               (let ((resolved (braun-add-arguments! cfg block-lbl param var)))
                 (braun-write-variable! cfg var block-lbl resolved)
                 resolved))))))))

(define (braun-read-variable cfg var block-lbl)
  (let* ((defs (braun-cfg-ref cfg 'defs))
         (key (cons var block-lbl))
         (entry (assoc key defs)))
    (if entry
        (braun-resolve-val cfg (cdr entry))
        (braun-read-variable-recursive cfg var block-lbl))))

(define (braun-seal-block! cfg block-lbl)
  (let ((sealed (braun-cfg-ref cfg 'sealed)))
    (if (not (memq block-lbl sealed))
        (begin
          (braun-cfg-set! cfg 'sealed (cons block-lbl sealed))
          (let* ((incomp-entry (assq block-lbl (braun-cfg-ref cfg 'incomplete)))
                 (incomps (if incomp-entry (cdr incomp-entry) '())))
            (if incomp-entry (set-cdr! incomp-entry '()))
            (for-each
             (lambda (pair)
               (let ((param (car pair))
                     (var (cdr pair)))
                 (braun-add-arguments! cfg block-lbl param var)))
             (reverse incomps)))))))

(define (braun-seal-all-blocks! cfg)
  (let ((order (braun-cfg-ref cfg 'order)))
    (for-each (lambda (b) (braun-seal-block! cfg b)) order)
    cfg))

(define (braun-emit-inst! cfg block-lbl inst)
  (let* ((blocks (braun-cfg-ref cfg 'blocks))
         (entry (assq block-lbl blocks)))
    (if entry
        (set-cdr! entry (append (cdr entry) (list inst)))
        (braun-cfg-set! cfg 'blocks (cons (list block-lbl inst) blocks)))))

(define (braun-get-insts cfg block-lbl)
  (let ((entry (assq block-lbl (braun-cfg-ref cfg 'blocks))))
    (if entry (cdr entry) '())))

(define (braun-set-terminator! cfg block-lbl term)
  (let* ((terms (braun-cfg-ref cfg 'terminators))
         (entry (assq block-lbl terms)))
    (if entry
        (set-cdr! entry term)
        (braun-cfg-set! cfg 'terminators (cons (cons block-lbl term) terms)))))

(define (braun-get-terminator cfg block-lbl)
  (let ((entry (assq block-lbl (braun-cfg-ref cfg 'terminators))))
    (if entry (cdr entry) #f)))

(define (braun-auto-add-terminator-edges! cfg block-lbl term)
  (if (pair? term)
      (case (car term)
        ((%jump %direct-jump)
         (braun-add-edge! cfg block-lbl (cadr term)))
        ((%jump-if)
         (braun-add-edge! cfg block-lbl (caddr term))
         (let ((else-lbl (if (= (length term) 4) (cadddr term) (car (cddddr term)))))
           (braun-add-edge! cfg block-lbl else-lbl)))
        ((%jump-if-false %jump-cond)
         (braun-add-edge! cfg block-lbl (caddr term)))
        ((%jump-if-zero)
         (braun-add-edge! cfg block-lbl (cadr term)))
        ((%switch)
         (let* ((def-lbl (caddr term))
                (cases (cond ((= (length term) 5) (car (cddddr term)))
                             ((pair? (cdddr term)) (cadddr term))
                             (else '()))))
           (braun-add-edge! cfg block-lbl def-lbl)
           (for-each
            (lambda (c)
              (let ((c-lbl (if (pair? (cdr c)) (cadr c) (cdr c))))
                (braun-add-edge! cfg block-lbl c-lbl)))
            cases)))
        (else #f))))

;;; Path Splitting & Join Block Bypass for Braun SSA CFG (Chambers & Ungar 1989)
(define (braun-cfg-path-split! cfg)
  (let ((order (braun-cfg-ref cfg 'order)))
    (for-each
     (lambda (join-lbl)
       (let ((term (braun-get-terminator cfg join-lbl)))
         (if (and term (or (eq? (car term) '%jump-if) (eq? (car term) '%jump-if-false)))
             (let* ((cond-var (cadr term))
                    (then-target (if (eq? (car term) '%jump-if) (caddr term) #f))
                    (else-target (if (eq? (car term) '%jump-if) (cadddr term) (caddr term)))
                    (preds (braun-get-preds cfg join-lbl)))
               (for-each
                (lambda (pred-lbl)
                  (let* ((inc-val (braun-resolve-val cfg (braun-get-incoming cfg cond-var pred-lbl)))
                         (pred-term (braun-get-terminator cfg pred-lbl)))
                    (if (and inc-val pred-term (eq? (car pred-term) '%jump) (eq? (cadr pred-term) join-lbl))
                        ;; Check if incoming condition value is statically truthy or falsy
                        (let ((is-false? (or (eq? inc-val #f) (equal? inc-val 47))))
                          (cond
                            ((and is-false? else-target)
                             ;; Bypass join-lbl directly to else-target from pred-lbl
                             (let ((join-insts (braun-get-insts cfg join-lbl)))
                               (for-each (lambda (inst) (braun-emit-inst! cfg pred-lbl inst)) join-insts)
                               (braun-set-terminator! cfg pred-lbl (list '%jump else-target))
                               (braun-add-edge! cfg pred-lbl else-target)))
                            ((and (not is-false?) then-target)
                             ;; Bypass join-lbl directly to then-target from pred-lbl
                             (let ((join-insts (braun-get-insts cfg join-lbl)))
                               (for-each (lambda (inst) (braun-emit-inst! cfg pred-lbl inst)) join-insts)
                               (braun-set-terminator! cfg pred-lbl (list '%jump then-target))
                               (braun-add-edge! cfg pred-lbl then-target))))))))
                preds)))))
     order)
    cfg))

;;; Converts a Braun CFG into structured Block Arguments LIR
(define (braun-cfg->lir cfg)
  (let ((order (braun-cfg-ref cfg 'order)))
    (map
     (lambda (lbl)
       (let* ((params (braun-get-params cfg lbl))
              (raw-insts (braun-get-insts cfg lbl))
              ;; Resolve any variables in instructions
              (insts
               (map (lambda (inst)
                      (if (and (pair? inst) (eq? (car inst) '%inline-asm))
                          (let resolve-clause ((cs (cdr inst)))
                            (if (null? cs)
                                '()
                                (cons
                                 (let ((el (car cs)))
                                   (cond
                                     ((and (pair? el) (memq (car el) '(:inputs :outputs)))
                                      (list (car el)
                                            (map (lambda (entry)
                                                   (map (lambda (sub) (braun-resolve-val cfg sub)) entry))
                                                 (cadr el))))
                                     (else (braun-resolve-val cfg el))))
                                 (resolve-clause (cdr cs)))))
                          (map (lambda (elem) (braun-resolve-val cfg elem)) inst)))
                    raw-insts))
              (term (braun-get-terminator cfg lbl))
              (term-inst
               (cond
                 ((not term) '())
                 ((eq? (car term) '%jump)
                  (let* ((target (cadr term))
                         (target-params (braun-get-params cfg target))
                         (args (map (lambda (p)
                                      (braun-resolve-val cfg (braun-get-incoming cfg p lbl)))
                                    target-params)))
                    (list (list '%jump target args))))
                 ((eq? (car term) '%direct-jump)
                  (let* ((target (cadr term))
                         (target-params (braun-get-params cfg target))
                         (args (map (lambda (p)
                                      (braun-resolve-val cfg (braun-get-incoming cfg p lbl)))
                                    target-params)))
                    (if (null? args)
                        (list (list '%direct-jump target))
                        (list (list '%jump target args)))))
                 ((eq? (car term) '%jump-if-false)
                  (let* ((cond-var (braun-resolve-val cfg (cadr term)))
                         (else-lbl (caddr term))
                         (else-params (braun-get-params cfg else-lbl))
                         (else-args (map (lambda (p)
                                           (braun-resolve-val cfg (braun-get-incoming cfg p lbl)))
                                         else-params)))
                    (list (list '%jump-if-false cond-var else-lbl else-args))))
                 ((eq? (car term) '%jump-if)
                  (let* ((cond-var (braun-resolve-val cfg (cadr term)))
                         (then-lbl (caddr term))
                         (else-lbl (if (= (length term) 4) (cadddr term) (car (cddddr term))))
                         (then-params (braun-get-params cfg then-lbl))
                         (then-args (map (lambda (p)
                                           (braun-resolve-val cfg (braun-get-incoming cfg p lbl)))
                                         then-params))
                         (else-params (braun-get-params cfg else-lbl))
                         (else-args (map (lambda (p)
                                           (braun-resolve-val cfg (braun-get-incoming cfg p lbl)))
                                         else-params)))
                    (list (list '%jump-if cond-var then-lbl then-args else-lbl else-args))))
                 ((eq? (car term) '%switch)
                  (let* ((cond-var (braun-resolve-val cfg (cadr term)))
                         (def-lbl (caddr term))
                         (cases (cond ((= (length term) 5) (car (cddddr term)))
                                      ((pair? (cdddr term)) (cadddr term))
                                      (else '())))
                         (def-params (braun-get-params cfg def-lbl))
                         (def-args (map (lambda (p)
                                          (braun-resolve-val cfg (braun-get-incoming cfg p lbl)))
                                        def-params))
                         (lowered-cases
                          (map (lambda (c)
                                 (let* ((c-val (car c))
                                        (c-lbl (if (pair? (cdr c)) (cadr c) (cdr c)))
                                        (c-params (braun-get-params cfg c-lbl))
                                        (c-args (map (lambda (p)
                                                       (braun-resolve-val cfg (braun-get-incoming cfg p lbl)))
                                                     c-params)))
                                   (list c-val c-lbl c-args)))
                               cases)))
                    (list (list '%switch cond-var def-lbl def-args lowered-cases))))
                 ((eq? (car term) '%return)
                  (let ((val (if (pair? (cdr term))
                                 (braun-resolve-val cfg (cadr term))
                                 '%rax)))
                    (list (list '%return val))))
                 (else
                  (list (map (lambda (elem) (braun-resolve-val cfg elem)) term)))))
              (block-body (append insts term-inst)))
         (cons '%block (cons lbl (cons params block-body)))))
     order)))

;;; -----------------------------------------------------------------------
;;; Dominator Tree & Dominance Frontiers (Cooper et al. 2001)
;;; -----------------------------------------------------------------------
(define (braun-block-rpo-index order b)
  (let loop ((os order) (idx 0))
    (cond
      ((null? os) 999999)
      ((eq? (car os) b) idx)
      (else (loop (cdr os) (+ idx 1))))))

(define (braun-intersect-doms order idom b1 b2)
  (let loop ((finger1 b1) (finger2 b2))
    (cond
      ((eq? finger1 finger2) finger1)
      ((> (braun-block-rpo-index order finger1) (braun-block-rpo-index order finger2))
       (let ((p1 (assq finger1 idom)))
         (if (and p1 (not (eq? (cdr p1) finger1)))
             (loop (cdr p1) finger2)
             finger2)))
      (else
       (let ((p2 (assq finger2 idom)))
         (if (and p2 (not (eq? (cdr p2) finger2)))
             (loop finger1 (cdr p2))
             finger1))))))

(define (braun-compute-dominators cfg)
  (let* ((order (braun-cfg-ref cfg 'order)))
    (if (null? order) '()
        (let* ((entry (car order))
               (idom (map (lambda (b) (cons b (if (eq? b entry) entry #f))) order)))
          (let outer-loop ((changed? #t))
            (if (not changed?)
                (filter (lambda (entry) (cdr entry)) idom)
                (let inner-loop ((bs (cdr order)) (any-change? #f))
                  (if (null? bs)
                      (outer-loop any-change?)
                      (let* ((b (car bs))
                             (preds (braun-get-preds cfg b))
                             (processed-preds (filter (lambda (p)
                                                        (let ((cell (assq p idom)))
                                                          (and cell (cdr cell))))
                                                      preds)))
                        (if (null? processed-preds)
                            (inner-loop (cdr bs) any-change?)
                            (let* ((new-idom
                                    (let fold-p ((ps (cdr processed-preds))
                                                 (acc (car processed-preds)))
                                      (if (null? ps) acc
                                          (fold-p (cdr ps)
                                                  (braun-intersect-doms order idom (car ps) acc)))))
                                   (cur (assq b idom)))
                              (if (not (eq? (cdr cur) new-idom))
                                  (begin
                                    (set-cdr! cur new-idom)
                                    (inner-loop (cdr bs) #t))
                                  (inner-loop (cdr bs) any-change?)))))))))))))

(define (braun-compute-dominance-frontiers cfg idom-map)
  (let* ((order (braun-cfg-ref cfg 'order))
         (df-map (map (lambda (b) (cons b '())) order)))
    (for-each
     (lambda (b)
       (let ((preds (braun-get-preds cfg b)))
         (if (and (pair? preds) (pair? (cdr preds)))
             (let ((b-idom-entry (assq b idom-map)))
               (if b-idom-entry
                   (let ((b-idom (cdr b-idom-entry)))
                     (for-each
                      (lambda (p)
                        (let runner-loop ((runner p))
                          (if (and (not (eq? runner b-idom))
                                   (assq runner idom-map))
                              (begin
                                (let ((df-entry (assq runner df-map)))
                                  (if (and df-entry (not (memq b (cdr df-entry))))
                                      (set-cdr! df-entry (cons b (cdr df-entry)))))
                                (let ((r-idom-entry (assq runner idom-map)))
                                  (if (and r-idom-entry (not (eq? (cdr r-idom-entry) runner)))
                                      (runner-loop (cdr r-idom-entry))))))))
                      preds)))))))
     order)
    df-map))

;;; -----------------------------------------------------------------------
;;; CFG Verification (Integrity & Invariant Check)
;;; -----------------------------------------------------------------------
(define (braun-verify-cfg cfg)
  (let ((order (braun-cfg-ref cfg 'order))
        (sealed (braun-cfg-ref cfg 'sealed))
        (incomplete (braun-cfg-ref cfg 'incomplete)))
    ;; 1. All blocks must be sealed
    (for-each
     (lambda (b)
       (if (not (memq b sealed))
           (error "Braun CFG verification failure: block not sealed:" b)))
     order)
    ;; 2. Incomplete entries must be empty
    (for-each
     (lambda (inc-pair)
       (if (and (pair? (cdr inc-pair)) (not (null? (cdr inc-pair))))
           (error "Braun CFG verification failure: unresolved incomplete variables in block:" (car inc-pair))))
     incomplete)
    ;; 3. Check every block parameter has incoming values from all predecessors
    (for-each
     (lambda (b)
       (let ((params (braun-get-params cfg b))
             (preds (braun-get-preds cfg b)))
         (for-each
          (lambda (param)
            (for-each
             (lambda (pred)
               (let ((inc (braun-get-incoming cfg param pred)))
                 (if (not inc)
                     (error "Braun CFG verification failure: missing incoming value for param:" param "from pred:" pred "in block:" b))))
             preds))
          params)))
     order)
    ;; 4. Check terminator targets exist in CFG
    (for-each
     (lambda (b)
       (let ((term (braun-get-terminator cfg b)))
         (if term
             (case (car term)
               ((%jump %direct-jump)
                (if (not (memq (cadr term) order))
                    (error "Braun CFG verification failure: unknown jump target in block:" b (cadr term))))
               ((%jump-if)
                (if (not (memq (caddr term) order))
                    (error "Braun CFG verification failure: unknown then-target in block:" b (caddr term)))
                (let ((else-lbl (if (= (length term) 4) (cadddr term) (car (cddddr term)))))
                  (if (not (memq else-lbl order))
                      (error "Braun CFG verification failure: unknown else-target in block:" b else-lbl))))
               ((%jump-if-false %jump-cond)
                (if (not (memq (caddr term) order))
                    (error "Braun CFG verification failure: unknown else-target in block:" b (caddr term))))
               ((%jump-if-zero)
                (if (not (memq (cadr term) order))
                    (error "Braun CFG verification failure: unknown zero-target in block:" b (cadr term))))
               ((%switch)
                (let ((def-lbl (caddr term))
                      (cases (cond ((= (length term) 5) (car (cddddr term)))
                                   ((pair? (cdddr term)) (cadddr term))
                                   (else '()))))
                  (if (not (memq def-lbl order))
                      (error "Braun CFG verification failure: unknown switch default target:" def-lbl))
                  (for-each
                   (lambda (c)
                     (let ((c-lbl (if (pair? (cdr c)) (cadr c) (cdr c))))
                       (if (not (memq c-lbl order))
                           (error "Braun CFG verification failure: unknown switch case target:" c-lbl))))
                   cases)))
               (else #t)))))
     order)
    #t))

;;; -----------------------------------------------------------------------
;;; mem2reg Stack Variable Promotion (DSN-38 Section 2 D1, Issue #922)
;;; -----------------------------------------------------------------------
(define (braun-inst-returns-twice? inst)
  (and (pair? inst)
       (pair? (cdr inst))
       (case (car inst)
         ((%direct-call)
          (if (memq (cadr inst) '(__ulisp_setjmp setjmp _setjmp sigsetjmp)) #t #f))
         ((%c-call %call-foreign)
          (let ((fn (cadr inst)))
            (cond
              ((symbol? fn)
               (if (memq fn '(__ulisp_setjmp setjmp _setjmp sigsetjmp)) #t #f))
              ((string? fn)
               (if (or (string=? fn "__ulisp_setjmp")
                       (string=? fn "setjmp")
                       (string=? fn "_setjmp")
                       (string=? fn "sigsetjmp"))
                   #t
                   #f))
              (else #f))))
         (else #f))))

(define (braun-cfg-has-returns-twice? cfg)
  (let loop-blocks ((bs (braun-cfg-ref cfg 'blocks)))
    (if (null? bs)
        #f
        (let loop-insts ((is (cdar bs)))
          (cond
            ((null? is) (loop-blocks (cdr bs)))
            ((braun-inst-returns-twice? (car is)) #t)
            (else (loop-insts (cdr is))))))))

(define (braun-promote-alloca-to-ssa cfg candidate-offsets)
  (if (braun-cfg-has-returns-twice? cfg)
      #f
      (let ((order (braun-cfg-ref cfg 'order)))
        (for-each
         (lambda (b)
           (let* ((insts (braun-get-insts cfg b))
                  (new-insts
                   (let loop ((is insts) (acc '()))
                     (if (null? is) (reverse acc)
                         (let ((inst (car is)))
                           (cond
                             ;; (%store %rsp offset val)
                             ((and (pair? inst) (eq? (car inst) '%store)
                                   (eq? (cadr inst) '%rsp)
                                   (braun-member? (caddr inst) candidate-offsets))
                              (let* ((offset (caddr inst))
                                     (val (cadddr inst))
                                     (var (string->symbol (string-append "stk_" (number->string offset)))))
                                (braun-write-variable! cfg var b (braun-resolve-val cfg val))
                                (loop (cdr is) acc)))
                             ;; (%load dst %rsp offset)
                             ((and (pair? inst) (eq? (car inst) '%load)
                                   (eq? (caddr inst) '%rsp)
                                   (braun-member? (cadddr inst) candidate-offsets))
                              (let* ((dst (cadr inst))
                                     (offset (cadddr inst))
                                     (var (string->symbol (string-append "stk_" (number->string offset))))
                                     (val (braun-read-variable cfg var b)))
                                (loop (cdr is) (cons (list '%mov dst (braun-resolve-val cfg val)) acc))))
                             (else
                              (loop (cdr is) (cons inst acc)))))))))
             ;; Update block instructions
             (let ((blocks (braun-cfg-ref cfg 'blocks)))
               (let ((entry (assq b blocks)))
                 (if entry (set-cdr! entry new-insts))))))
         order)
        #t)))

;;; -----------------------------------------------------------------------
;;; Register-Safe & ABI-Safe C99 LIR mem2reg & Intra-Block Promotion (Issue #927)
;;; -----------------------------------------------------------------------

(define (%c99-m2r-reg? x)
  (case x
    ((%rax %rbx %rcx %rdx %rsi %rdi %rbp %rsp
      %r8 %r9 %r10 %r11 %r12 %r13 %r14 %r15 %al %cl)
     #t)
    (else #f)))

(define (%c99-m2r-caller-saved? x)
  (case x
    ((%rax %rcx %rdx %rsi %rdi %r8 %r9 %r10 %r11 %al %cl
      %xmm0 %xmm1 %xmm2 %xmm3 %xmm4 %xmm5 %xmm6 %xmm7
      %xmm8 %xmm9 %xmm10 %xmm11 %xmm12 %xmm13 %xmm14 %xmm15)
     #t)
    (else #f)))

(define (%c99-m2r-tree-has? tree sym)
  (cond
    ((eq? tree sym) #t)
    ((pair? tree)
     (or (%c99-m2r-tree-has? (car tree) sym)
         (%c99-m2r-tree-has? (cdr tree) sym)))
    (else #f)))

(define (%c99-m2r-type-width ty)
  (case ty
    ((bool i8 u8) 1)
    ((i16 u16) 2)
    ((i32 u32 f32) 4)
    ((i64 u64 f64 ptr raw-bits) 8)
    (else #f)))

(define (%c99-m2r-canon-int-kind ty)
  (case ty
    ((bool u8) 'u8)
    ((i8)      'i8)
    ((u16)     'u16)
    ((i16)     'i16)
    ((u32)     'u32)
    ((i32)     'i32)
    ((i64 u64 ptr raw-bits) 'i64)
    (else #f)))

(define (%c99-m2r-norm-int kind v)
  (case kind
    ((u8)  (modulo v 256))
    ((u16) (modulo v 65536))
    ((u32) (modulo v 4294967296))
    ((i8)  (let ((m (modulo v 256))) (if (>= m 128) (- m 256) m)))
    ((i16) (let ((m (modulo v 65536))) (if (>= m 32768) (- m 65536) m)))
    ((i32) (let ((m (modulo v 4294967296))) (if (>= m 2147483648) (- m 4294967296) m)))
    (else v)))

(define (%c99-m2r-managed-or-unsafe-body? insts)
  (let loop ((xs insts))
    (if (null? xs)
        #f
        (let ((inst (car xs)))
          (if (or (not (pair? inst))
                  (memq (car inst)
                        '(%block %alloc %alloc-stack %managed-alloc %managed-alloc-stack
                          %managed-safepoint-poll %safepoint-poll %managed-write-barrier
                          %managed-box %managed-unbox %capture-cc %push-handler %pop-handler
                          %raise %set-values-count %store-values-buf %call-closure
                          %dispatch-consumer %inline-asm %atomic-cas! %push %pop))
                  (%c99-m2r-tree-has? inst '%stack)
                  (%c99-m2r-tree-has? inst '%disp)
                  (%c99-m2r-tree-has? inst '%mem))
              #t
              (loop (cdr xs)))))))

(define (%c99-m2r-call-inst? inst)
  (and (pair? inst)
       (memq (car inst) '(%c-call %direct-call %call-indirect %call-foreign %syscall))))

(define (%c99-m2r-rsp-escape-inst? inst)
  (if (not (pair? inst))
      #t
      (let ((op (car inst)))
        (cond
          ((and (eq? op '%mov) (>= (length inst) 3))
           (or (eq? (cadr inst) '%rsp) (eq? (caddr inst) '%rsp)))
          ((and (memq op '(%store %store-byte)) (>= (length inst) 4))
           (or (not (eq? (cadr inst) '%rsp))
               (not (integer? (caddr inst)))
               (eq? (cadddr inst) '%rsp)))
          ((and (eq? op '%store-typed) (>= (length inst) 5))
           (or (not (eq? (caddr inst) '%rsp))
               (not (integer? (cadddr inst)))
               (eq? (car (cddddr inst)) '%rsp)))
          ((and (memq op '(%load %load-byte-zx)) (>= (length inst) 4))
           (or (eq? (cadr inst) '%rsp)
               (and (eq? (caddr inst) '%rsp) (not (integer? (cadddr inst))))))
          ((and (eq? op '%load-typed) (>= (length inst) 5))
           (or (eq? (caddr inst) '%rsp)
               (and (eq? (cadddr inst) '%rsp) (not (integer? (car (cddddr inst)))))))
          (else
           (%c99-m2r-tree-has? inst '%rsp))))))

(define (%c99-m2r-match-rsp-load inst)
  ;; Returns (dst off width kind) or #f
  (if (not (pair? inst))
      #f
      (let ((op (car inst)))
        (cond
          ((and (eq? op '%load) (= (length inst) 4)
                (eq? (caddr inst) '%rsp) (integer? (cadddr inst)))
           (list (cadr inst) (cadddr inst) 8 'i64))
          ((and (eq? op '%load-byte-zx) (= (length inst) 4)
                (eq? (caddr inst) '%rsp) (integer? (cadddr inst)))
           (list (cadr inst) (cadddr inst) 1 'u8))
          ((and (eq? op '%load-typed) (= (length inst) 5)
                (eq? (cadddr inst) '%rsp) (integer? (car (cddddr inst))))
           (let* ((mty (cadr inst))
                  (w (%c99-m2r-type-width mty)))
             (if w
                 (list (caddr inst) (car (cddddr inst)) w mty)
                 #f)))
          (else #f)))))

(define (%c99-m2r-match-rsp-store inst)
  ;; Returns (off width kind src) or #f
  (if (not (pair? inst))
      #f
      (let ((op (car inst)))
        (cond
          ((and (eq? op '%store) (= (length inst) 4)
                (eq? (cadr inst) '%rsp) (integer? (caddr inst)))
           (list (caddr inst) 8 'i64 (cadddr inst)))
          ((and (eq? op '%store-byte) (= (length inst) 4)
                (eq? (cadr inst) '%rsp) (integer? (caddr inst)))
           (list (caddr inst) 1 'u8 (cadddr inst)))
          ((and (eq? op '%store-typed) (= (length inst) 5)
                (eq? (caddr inst) '%rsp) (integer? (cadddr inst)))
           (let* ((mty (cadr inst))
                  (w (%c99-m2r-type-width mty)))
             (if w
                 (list (cadddr inst) w mty (car (cddddr inst)))
                 #f)))
          (else #f)))))

(define (%c99-m2r-all-gprs)
  '(%rax %rbx %rcx %rdx %rsi %rdi %rbp %rsp
    %r8 %r9 %r10 %r11 %r12 %r13 %r14 %r15 %al %cl))

(define (%c99-m2r-all-kill-regs)
  '(%rax %rbx %rcx %rdx %rsi %rdi %rbp %rsp
    %r8 %r9 %r10 %r11 %r12 %r13 %r14 %r15 %al %cl
    %xmm0 %xmm1 %xmm2 %xmm3 %xmm4 %xmm5 %xmm6 %xmm7
    %xmm8 %xmm9 %xmm10 %xmm11 %xmm12 %xmm13 %xmm14 %xmm15))

(define (%c99-m2r-collect-used-gprs insts)
  (let ((regs-box (cons '() '())))
    (for-each
     (lambda (inst)
       (for-each
        (lambda (r)
          (if (and (not (memq r (car regs-box)))
                   (or (%c99-m2r-tree-has? inst r)
                       (lir-inst-defines-reg? inst r)))
              (set-car! regs-box (cons r (car regs-box)))))
        (%c99-m2r-all-gprs)))
     insts)
    (car regs-box)))

(define (%c99-m2r-free-scratch-pool insts)
  (let* ((used (%c99-m2r-collect-used-gprs insts))
         (has-switch?
          (let loop ((xs insts))
            (and (pair? xs)
                 (or (and (pair? (car xs)) (eq? (caar xs) '%switch))
                     (loop (cdr xs))))))
         (p0 '())
         (p1 (if (memq '%r8 used) p0 (cons '%r8 p0)))
         (p2 (if (memq '%r9 used) p1 (cons '%r9 p1)))
         (p3 (if (or has-switch? (memq '%r10 used)) p2 (cons '%r10 p2)))
         (p4 (if (or has-switch? (memq '%r11 used)) p3 (cons '%r11 p3))))
    (reverse p4)))

(define (%c99-m2r-free-callee-pool insts)
  (let ((used (%c99-m2r-collect-used-gprs insts)))
    (if (not (car *lir-c99-mode*))
        '()
        (%c99-m2r-free-callee-pool-scan used))))

(define (%c99-m2r-free-callee-pool-scan used)
  (let loop ((rs (if (car *lir-c99-mode*)
                     '(%rbx %r12 %rbp %r13 %r14 %r15)
                     '(%rbx %rbp %r13 %r14 %r15)))
             (acc '()))
    (if (null? rs)
        (reverse acc)
        (loop (cdr rs) (if (memq (car rs) used) acc (cons (car rs) acc))))))

(define (%c99-m2r-intervals-overlap? lo1 hi1 lo2 hi2)
  (and (< lo1 hi2) (< lo2 hi1)))

(define (%c99-m2r-insert-sort-candidates xs)
  (let loop ((rem xs) (sorted '()))
    (if (null? rem)
        sorted
        (let ((cur (car rem)))
          (let ins ((ss sorted) (acc '()))
            (if (null? ss)
                (loop (cdr rem) (reverse (cons cur acc)))
                (if (>= (cdr cur) (cdr (car ss)))
                    (loop (cdr rem) (append (reverse acc) (cons cur ss)))
                    (ins (cdr ss) (cons (car ss) acc)))))))))

(define (%c99-m2r-rsp-lea-offset inst next-inst)
  ;; Matches (%mov r %rsp) immediately followed by (%add/%raw-add r k) with integer k < 0; returns k or #f
  (and (pair? inst) (eq? (car inst) '%mov) (= (length inst) 3)
       (%c99-m2r-reg? (cadr inst)) (eq? (caddr inst) '%rsp)
       (pair? next-inst) (memq (car next-inst) '(%add %raw-add)) (= (length next-inst) 3)
       (eq? (cadr next-inst) (cadr inst))
       (integer? (caddr next-inst))
       (< (caddr next-inst) 0)
       (caddr next-inst)))

(define (%c99-m2r-call-returns-without-reading? ivec n lbl-idx call-k off)
  (let loop ((k (+ call-k 1)) (steps 0) (visited '()))
    (if (or (>= k n) (>= steps 16))
        #f
        (let ((inst (vector-ref ivec k)))
          (cond
            ((not (pair? inst)) #f)
            ((eq? (car inst) '%loc)
             (loop (+ k 1) steps visited))
            ((lir-label-inst? inst)
             (loop (+ k 1) (+ steps 1) visited))
            ((%c99-m2r-tree-has? inst '%stack) #f)
            (else
             (let ((ld (%c99-m2r-match-rsp-load inst))
                   (st (%c99-m2r-match-rsp-store inst))
                   (op (car inst)))
               (cond
                 ((and ld (%c99-m2r-intervals-overlap? (cadr ld) (+ (cadr ld) (caddr ld)) off (+ off 8)))
                  #f)
                 ((memq op '(%return %ret %raise))
                  #t)
                 ((%c99-m2r-call-inst? inst)
                  #f)
                 ((memq op '(%jump %direct-jump))
                  (let ((hit (and (pair? (cdr inst)) (assq (cadr inst) lbl-idx))))
                    (if (and hit (not (memv (cdr hit) visited)))
                        (loop (cdr hit) (+ steps 1) (cons (cdr hit) visited))
                        #f)))
                 ((lir-inst-terminates-block? inst)
                  #f)
                 ((and (not ld) (not st) (%c99-m2r-tree-has? inst '%rsp))
                  #f)
                 (else
                  (loop (+ k 1) (+ steps 1) visited))))))))))

(define (%c99-m2r-slot-spans-live-call? ivec n lbl-idx call-idxs fst lst off)
  (let loop ((cs call-idxs))
    (and (pair? cs)
         (let ((ck (car cs)))
           (or (and (< fst ck)
                    (< ck lst)
                    (not (%c99-m2r-call-returns-without-reading? ivec n lbl-idx ck off)))
               (loop (cdr cs)))))))

(define (%c99-m2r-find-leaf-slot-map insts scratch-pool callee-pool has-call?)
  ;; Scans all negative %rsp accesses; returns list of (off preg canon-kind callee-saved?)
  (let* ((n (length insts))
         (ivec (make-vector n '()))
         (lbl-idx-box (cons '() '()))
         (call-idxs-box (cons '() '()))
         (stats-box (cons '() '()))
         (escaped-offs-box (cons '() '()))
         (bad-box (cons #f '())))
    (define (record-acc! off width kind is-load? idx)
      (let ((cur (assv off (car stats-box))))
        (if cur
            (let ((rec (cdr cur)))
              ;; rec = (width loads stores kinds-list-l kinds-list-s fst-box lst-box)
              (if (or (not (= (list-ref rec 0) width))
                      (memq kind '(f32 f64)))
                  (set-car! rec -1))
              (let ((fbox (list-ref rec 5))
                    (lbox (list-ref rec 6)))
                (if (< idx (car fbox)) (set-car! fbox idx))
                (if (> idx (car lbox)) (set-car! lbox idx)))
              (if is-load?
                  (let ((ld-box (list-ref rec 1)))
                    (set-car! ld-box (+ (car ld-box) 1))
                    (let ((ks (list-ref rec 3)))
                      (if (not (memq kind (car ks)))
                          (set-car! ks (cons kind (car ks))))))
                  (let ((st-box (list-ref rec 2)))
                    (set-car! st-box (+ (car st-box) 1))
                    (let ((ks (list-ref rec 4)))
                      (if (not (memq kind (car ks)))
                          (set-car! ks (cons kind (car ks))))))))
            (let ((init-w (if (memq kind '(f32 f64)) -1 width)))
              (set-car! stats-box
                        (cons (cons off
                                    (list init-w
                                          (cons (if is-load? 1 0) '())
                                          (cons (if is-load? 0 1) '())
                                          (cons (if is-load? (list kind) '()) '())
                                          (cons (if is-load? '() (list kind)) '())
                                          (cons idx '())
                                          (cons idx '())))
                              (car stats-box)))))))
    (let init ((xs insts) (idx 0))
      (if (pair? xs)
          (let ((inst (car xs)))
            (vector-set! ivec idx inst)
            (if (and (lir-label-inst? inst) (pair? (cdr inst)))
                (set-car! lbl-idx-box (cons (cons (cadr inst) idx) (car lbl-idx-box))))
            (if (%c99-m2r-call-inst? inst)
                (set-car! call-idxs-box (cons idx (car call-idxs-box))))
            (init (cdr xs) (+ idx 1)))))
    (let scan-xs ((xs insts) (idx 0))
      (if (and (pair? xs) (not (car bad-box)))
          (let ((inst (car xs))
                (nxt (and (pair? (cdr xs)) (cadr xs))))
            (if (%c99-m2r-tree-has? inst '%stack)
                (begin (set-car! bad-box #t) (scan-xs (cdr xs) (+ idx 1)))
                (let ((lea-off (%c99-m2r-rsp-lea-offset inst nxt)))
                  (if lea-off
                      (begin
                        (if (not (memv lea-off (car escaped-offs-box)))
                            (set-car! escaped-offs-box (cons lea-off (car escaped-offs-box))))
                        (scan-xs (cddr xs) (+ idx 2)))
                      (let ((ld (%c99-m2r-match-rsp-load inst))
                            (st (%c99-m2r-match-rsp-store inst)))
                        (cond
                          (ld
                           (if (< (cadr ld) 0)
                               (record-acc! (cadr ld) (caddr ld) (cadddr ld) #t idx)
                               (set-car! bad-box #t)))
                          (st
                           (if (< (car st) 0)
                               (record-acc! (car st) (cadr st) (caddr st) #f idx)
                               (set-car! bad-box #t)))
                          ((%c99-m2r-tree-has? inst '%rsp)
                           (set-car! bad-box #t)))
                        (scan-xs (cdr xs) (+ idx 1)))))))))
    (if (car bad-box)
        '()
        (let* ((stats (car stats-box))
               (lbl-idx (car lbl-idx-box))
               (call-idxs (reverse (car call-idxs-box)))
               (escaped-offs (car escaped-offs-box))
               ;; Outgoing stack-argument slots: for each call with frame-shift S, the contiguous run
               ;; of stored slots starting at -S (within the straight-line window before the call)
               ;; is read implicitly by the callee and must never be promoted to a register.
               (unsafe-offs
                (let scan-calls ((xs insts) (window '()) (acc '()))
                  (if (null? xs)
                      acc
                      (let ((inst (car xs)))
                        (cond
                          ((%c99-m2r-call-inst? inst)
                           (let* ((shift (and (pair? (cdr inst)) (pair? (cddr inst)) (integer? (caddr inst)) (caddr inst)))
                                  (run
                                   (if (and shift (> shift 0))
                                       (let run-loop ((off (- 0 shift)) (r '()))
                                         (if (and (< off 0) (memv off window))
                                             (run-loop (+ off 8) (cons off r))
                                             r))
                                       '())))
                             (scan-calls (cdr xs) '() (append run acc))))
                          ((or (not (pair? inst)) (lir-label-inst? inst) (lir-inst-terminates-block? inst))
                           (scan-calls (cdr xs) '() acc))
                          (else
                           (let ((st (%c99-m2r-match-rsp-store inst)))
                             (scan-calls (cdr xs)
                                         (if (and st (< (car st) 0))
                                             (cons (* 8 (quotient (car st) 8)) window)
                                             window)
                                         acc))))))))
               (esc-min
                (and (pair? escaped-offs)
                     (let mloop ((es (cdr escaped-offs)) (m (car escaped-offs)))
                       (if (null? es) m (mloop (cdr es) (min m (car es)))))))
               (eligible
                (let loop ((xs stats) (acc '()))
                  (if (null? xs)
                      acc
                      (let* ((off (caar xs))
                             (rec (cdar xs))
                             (w (list-ref rec 0))
                             (lds (car (list-ref rec 1)))
                             (sts (car (list-ref rec 2)))
                             (l-kinds (car (list-ref rec 3)))
                             (s-kinds (car (list-ref rec 4)))
                             (fst (car (list-ref rec 5)))
                             (lst (car (list-ref rec 6)))
                             (hi (+ off w))
                             (escaped?
                              (and esc-min
                                   (or (> hi esc-min)
                                       (memv off escaped-offs)
                                       (let chk-e ((es escaped-offs))
                                         (and (pair? es)
                                              (or (%c99-m2r-intervals-overlap? off hi (car es) (+ (car es) 8))
                                                  (chk-e (cdr es))))))))
                             (overlaps?
                              (let chk ((ys stats))
                                (if (null? ys)
                                    #f
                                    (let* ((o2 (caar ys))
                                           (r2 (cdar ys))
                                           (w2 (let ((raw-w (list-ref r2 0)))
                                                 (if (> raw-w 0) raw-w 8))))
                                      (if (and (not (= o2 off))
                                               (%c99-m2r-intervals-overlap? off hi o2 (+ o2 w2)))
                                          #t
                                          (chk (cdr ys))))))))
                        (if (and (> w 0)
                                 (not (memv off unsafe-offs))
                                 (not escaped?)
                                 (not overlaps?)
                                 (> lds 0)
                                 (> sts 0)
                                 (= (length l-kinds) 1)
                                 (>= w 1))
                            (let ((lk (%c99-m2r-canon-int-kind (car l-kinds)))
                                  (all-compat-stores?
                                   (let cl ((sks s-kinds))
                                     (or (null? sks)
                                         (and (%c99-m2r-canon-int-kind (car sks))
                                              (= (%c99-m2r-type-width (car sks)) w)
                                              (cl (cdr sks)))))))
                              (if (and lk all-compat-stores?)
                                  (loop (cdr xs) (cons (cons (list off lk fst lst) (+ lds sts)) acc))
                                  (loop (cdr xs) acc)))
                            (loop (cdr xs) acc))))))
               (min-call-sh
                (let mloop ((xs insts) (m #f))
                  (if (null? xs)
                      m
                      (let ((inst (car xs)))
                        (if (and (pair? inst)
                                 (memq (car inst) '(%direct-call %c-call %call-foreign %call-indirect))
                                 (pair? (cddr inst))
                                 (integer? (caddr inst))
                                 (> (caddr inst) 0))
                            (let ((sh (caddr inst)))
                              (mloop (cdr xs) (if m (min m sh) sh)))
                            (mloop (cdr xs) m))))))
               (ranked (%c99-m2r-insert-sort-candidates eligible)))
          (let assign ((cs ranked) (sps scratch-pool) (cps callee-pool) (res '()))
            (if (null? cs)
                (reverse res)
                (let* ((off (caaar cs))
                       (kind (cadar (car cs)))
                       (fst (caddar (car cs)))
                       (lst (car (cdddar (car cs))))
                       (cnt (cdar cs)))
                  (cond
                    ((pair? sps)
                     (assign (cdr cs) (cdr sps) cps
                             (cons (list off (car sps) kind #f) res)))
                    ((and (pair? cps)
                          (>= cnt (if has-call? 3 4))
                          (or (not min-call-sh) (> off (- 0 min-call-sh)))
                          (and has-call?
                               (%c99-m2r-slot-spans-live-call? ivec n lbl-idx call-idxs fst lst off)))
                     (assign (cdr cs) sps (cdr cps)
                             (cons (list off (car cps) kind #t) res)))
                    (else
                     (assign (cdr cs) sps cps res))))))))))

(define (%c99-m2r-promote-leaf-slots insts)
  (let* ((has-call?
          (let loop ((xs insts))
            (and (pair? xs) (or (%c99-m2r-call-inst? (car xs)) (loop (cdr xs))))))
         (has-raw-or-rt?
          (or (braun-cfg-has-returns-twice? (list (cons 'blocks (list (cons 'entry insts)))))
              (let loop ((xs insts))
                (and (pair? xs)
                     (or (and (pair? (car xs)) (eq? (caar xs) '%raw-asm))
                         (loop (cdr xs))))))))
    (if (or has-raw-or-rt? (not (car *lir-c99-m2r-first-iter*)))
        insts
        (let* ((scratch-pool (if has-call? '() (%c99-m2r-free-scratch-pool insts)))
               (callee-pool (%c99-m2r-free-callee-pool insts)))
          (if (and (null? scratch-pool) (null? callee-pool))
              insts
              (let ((slot-map (%c99-m2r-find-leaf-slot-map insts scratch-pool callee-pool has-call?)))
                (if (null? slot-map)
                    insts
                    (let* ((callee-saves
                            (let collect ((sm slot-map) (acc '()))
                              (if (null? sm)
                                  (reverse acc)
                                  (if (list-ref (car sm) 3)
                                      (collect (cdr sm) (cons (list '%store '%rsp (caar sm) (cadar sm)) acc))
                                      (collect (cdr sm) acc)))))
                           (callee-restores
                            (let collect ((sm slot-map) (acc '()))
                              (if (null? sm)
                                  acc
                                  (if (list-ref (car sm) 3)
                                      (collect (cdr sm) (cons (list '%load (cadar sm) '%rsp (caar sm)) acc))
                                      (collect (cdr sm) acc)))))
                           (rewritten
                            (let loop ((xs insts) (acc '()))
                              (if (null? xs)
                                  (reverse acc)
                                  (let* ((inst (car xs))
                                         (ld (%c99-m2r-match-rsp-load inst))
                                         (st (%c99-m2r-match-rsp-store inst)))
                                    (cond
                                      ((and (pair? inst) (memq (car inst) '(%return %ret))
                                            (pair? callee-restores))
                                       (loop (cdr xs)
                                             (cons inst (append callee-restores acc))))
                                      ((and ld (assv (cadr ld) slot-map))
                                       => (lambda (slot)
                                            (let ((dst (car ld))
                                                  (preg (cadr slot)))
                                              (loop (cdr xs)
                                                    (if (eq? dst preg)
                                                        acc
                                                        (cons (list '%mov dst preg) acc))))))
                                      ((and st (assv (car st) slot-map))
                                       => (lambda (slot)
                                            (let* ((preg (cadr slot))
                                                   (kind (caddr slot))
                                                   (src (cadddr st))
                                                   (new-inst
                                                    (cond
                                                      ((integer? src)
                                                       (list '%mov preg (%c99-m2r-norm-int kind src)))
                                                      ((eq? kind 'i64)
                                                       (if (eq? preg src) #f (list '%mov preg src)))
                                                      ((memq kind '(i8 i16 i32))
                                                       (list '%sext kind preg src))
                                                      (else
                                                       (list '%zext kind preg src)))))
                                              (loop (cdr xs)
                                                    (if new-inst (cons new-inst acc) acc)))))
                                      (else
                                       (loop (cdr xs) (cons inst acc)))))))))
                      (if (null? callee-saves)
                          rewritten
                          (append callee-saves rewritten))))))))))

(define (%c99-m2r-inst-reads-any-reg? inst regs)
  ;; Over-approximation: check if any symbol in regs appears in rhs operands or implicit uses
  (if (not (pair? inst))
      #f
      (let ((op (car inst)))
        (or (and (memq op '(%cqo %idiv %udiv %urem))
                 (or (memq '%rax regs) (memq '%rdx regs)))
            (and (memq op '(%shl %shr %sar))
                 (= (length inst) 3)
                 (not (integer? (caddr inst)))
                 (memq '%rcx regs))
            (and (memq op '(%return))
                 (memq '%rax regs))
            (let loop ((rs regs))
              (if (null? rs)
                  #f
                  (if (%c99-m2r-tree-has? inst (car rs))
                      #t
                      (loop (cdr rs)))))))))

(define (%c99-m2r-slot-env-kill-overlap env off w)
  (let ((hi (+ off w)))
    (let loop ((xs env) (acc '()))
      (if (null? xs)
          (reverse acc)
          (let* ((e (car xs))
                 (eo (list-ref e 0))
                 (ew (list-ref e 1)))
            (if (%c99-m2r-intervals-overlap? off hi eo (+ eo ew))
                (loop (cdr xs) acc)
                (loop (cdr xs) (cons e acc))))))))

(define (%c99-m2r-slot-env-kill-reg env reg)
  (let loop ((xs env) (acc '()))
    (if (null? xs)
        (reverse acc)
        (let* ((e (car xs))
               (val (list-ref e 3)))
          (if (and (memq (car val) '(reg loaded-reg freg))
                   (lir-reg-aliases? (cdr val) reg))
              (loop (cdr xs) acc)
              (loop (cdr xs) (cons e acc)))))))

(define (%c99-m2r-slot-env-kill-caller-regs env keep-consts?)
  (let loop ((xs env) (acc '()))
    (if (null? xs)
        (reverse acc)
        (let* ((e (car xs))
               (val (list-ref e 3)))
          (cond
            ((eq? (car val) 'const)
             (if keep-consts?
                 (loop (cdr xs) (cons e acc))
                 (loop (cdr xs) acc)))
            ((and (memq (car val) '(reg loaded-reg)) (not (%c99-m2r-caller-saved? (cdr val))))
             (loop (cdr xs) (cons e acc)))
            (else
             (loop (cdr xs) acc)))))))

(define (%c99-m2r-reg-env-kill env inst)
  (let loop ((xs env) (acc '()))
    (if (null? xs)
        (reverse acc)
        (let* ((r (caar xs))
               (val (cdar xs)))
          (if (or (lir-inst-defines-reg? inst r)
                  (and (eq? (car val) 'reg) (lir-inst-defines-reg? inst (cdr val))))
              (loop (cdr xs) acc)
              (loop (cdr xs) (cons (car xs) acc)))))))

(define (%c99-m2r-compute-escape-floor insts)
  ;; Returns 'all if returns-twice or unanalyzable %rsp escape exists;
  ;; otherwise returns min_escaped_off <= 0 (0 if no negative %rsp leas exist).
  (if (braun-cfg-has-returns-twice? (list (cons 'blocks (list (cons 'entry insts)))))
      'all
      (let loop ((xs insts) (min-off 0))
        (if (null? xs)
            min-off
            (let ((inst (car xs))
                  (nxt (and (pair? (cdr xs)) (cadr xs))))
              (if (not (%c99-m2r-rsp-escape-inst? inst))
                  (loop (cdr xs) min-off)
                  (let ((lea-off (%c99-m2r-rsp-lea-offset inst nxt)))
                    (if lea-off
                        (loop (cddr xs) (min min-off lea-off))
                        'all))))))))

(define (%c99-m2r-slot-escaped? off width esc-floor)
  (cond
    ((eq? esc-floor 'all) #t)
    ((>= esc-floor 0) #f)
    (else (> (+ off width) esc-floor))))

(define (%c99-m2r-slot-env-drop-escaped env esc-floor)
  (cond
    ((eq? esc-floor 'all) '())
    ((>= esc-floor 0) env)
    (else
     (let loop ((xs env) (acc '()))
       (if (null? xs)
           (reverse acc)
           (let ((e (car xs)))
             (if (%c99-m2r-slot-escaped? (list-ref e 0) (list-ref e 1) esc-floor)
                 (loop (cdr xs) acc)
                 (loop (cdr xs) (cons e acc)))))))))

(define (%c99-m2r-forward-blocks insts)
  (let* ((esc-floor (%c99-m2r-compute-escape-floor insts))
         (has-rt? (braun-cfg-has-returns-twice? (list (cons 'blocks (list (cons 'entry insts)))))))
    (let loop ((xs insts) (slot-env '()) (reg-env '()) (acc '()))
      (if (null? xs)
          (reverse acc)
          (let ((inst (car xs)))
            (if (not (pair? inst))
                (loop (cdr xs) '() '() (cons inst acc))
                (let ((op (car inst))
                      (ld (%c99-m2r-match-rsp-load inst))
                      (st (%c99-m2r-match-rsp-store inst)))
                  (cond
                    ;; 1. Block terminators / labels reset intrablock state
                    ((or (lir-label-inst? inst)
                         (lir-inst-terminates-block? inst))
                     (loop (cdr xs) '() '() (cons inst acc)))

                    ;; 2. Calls preserve non-escaped constant/callee-saved stack slots when no setjmp
                    ((%c99-m2r-call-inst? inst)
                     (loop (cdr xs)
                           (if has-rt?
                               '()
                               (%c99-m2r-slot-env-drop-escaped
                                (%c99-m2r-slot-env-kill-caller-regs slot-env #t)
                                esc-floor))
                           '()
                           (cons inst acc)))

                    ;; 3. Other memory barriers reset everything
                    ((lir-inst-memory-barrier? inst)
                     (loop (cdr xs) '() '() (cons inst acc)))

                    ;; 4. Store to negative %rsp slot
                    ((and st (< (car st) 0))
                     (let* ((off (car st))
                            (w (cadr st))
                            (skind (caddr st))
                            (src (cadddr st))
                            (s-env0 (%c99-m2r-slot-env-kill-overlap slot-env off w))
                            (s-val (cond
                                     ((integer? src)
                                      (if (memq skind '(f32 f64))
                                          #f
                                          (let ((c-k (%c99-m2r-canon-int-kind skind)))
                                            (cons 'const (if c-k (%c99-m2r-norm-int c-k src) src)))))
                                     ((%c99-m2r-reg? src)
                                      (let ((r-hit (assq src reg-env)))
                                        (if (and r-hit (eq? (car (cdr r-hit)) 'const))
                                            (let ((c-k (%c99-m2r-canon-int-kind skind)))
                                              (cons 'const (if c-k
                                                               (%c99-m2r-norm-int c-k (cdr (cdr r-hit)))
                                                               (cdr (cdr r-hit)))))
                                            (if r-hit (cdr r-hit) (cons 'reg src)))))
                                     ((and (memq skind '(f32 f64)) (lir-float-register? src))
                                      (cons 'freg src))
                                     (else #f)))
                            (s-env1 (if s-val
                                        (cons (list off w skind s-val) s-env0)
                                        s-env0)))
                       (loop (cdr xs) s-env1 reg-env (cons inst acc))))

                    ;; 5. Store to non-%rsp memory only aliases slots in [esc-floor, 0)
                    ((memq op '(%store %store-byte %store-typed))
                     (loop (cdr xs)
                           (%c99-m2r-slot-env-drop-escaped slot-env esc-floor)
                           reg-env
                           (cons inst acc)))

                    ;; 6. Load from negative %rsp slot
                    ((and ld (< (cadr ld) 0))
                     (let* ((dst (car ld))
                            (off (cadr ld))
                            (w (caddr ld))
                            (lkind (cadddr ld))
                            (l-c-kind (%c99-m2r-canon-int-kind lkind))
                            (hit (assv off slot-env))
                            (forwarded-inst
                             (if (and hit (= (list-ref hit 1) w))
                                 (let ((skind (list-ref hit 2))
                                       (vdesc (list-ref hit 3)))
                                   (cond
                                     ((and l-c-kind (not (memq skind '(f32 f64))) (eq? (car vdesc) 'const))
                                      (list '%mov dst (%c99-m2r-norm-int l-c-kind (cdr vdesc))))
                                     ((and l-c-kind (not (memq skind '(f32 f64))) (memq (car vdesc) '(reg loaded-reg)))
                                      (let ((sreg (cdr vdesc))
                                            (s-c-kind (%c99-m2r-canon-int-kind skind))
                                            (already-ext? (eq? (car vdesc) 'loaded-reg)))
                                        (cond
                                          ((or (= w 8)
                                               (and already-ext? (eq? s-c-kind l-c-kind)))
                                           (list '%mov dst sreg))
                                          ((memq l-c-kind '(i8 i16 i32))
                                           (list '%sext l-c-kind dst sreg))
                                          ((memq l-c-kind '(u8 u16 u32))
                                           (list '%zext l-c-kind dst sreg))
                                          (else #f))))
                                     ((and (memq lkind '(f32 f64)) (eq? lkind skind) (eq? (car vdesc) 'freg))
                                      (list '%fmov dst (cdr vdesc)))
                                     (else #f)))
                                 #f))
                            (emit-i (or forwarded-inst inst))
                            (r-env1 (%c99-m2r-reg-env-kill reg-env emit-i))
                            (s-env1
                             (let loop-kill ((rs (%c99-m2r-all-kill-regs)) (se slot-env))
                               (if (null? rs)
                                   se
                                   (loop-kill (cdr rs)
                                              (if (lir-inst-defines-reg? emit-i (car rs))
                                                  (%c99-m2r-slot-env-kill-reg se (car rs))
                                                  se)))))
                            (r-env2 (cond
                                      ((and (pair? emit-i) (eq? (car emit-i) '%mov) (= (length emit-i) 3)
                                            (%c99-m2r-reg? (cadr emit-i)) (integer? (caddr emit-i)))
                                       (cons (cons (cadr emit-i) (cons 'const (caddr emit-i))) r-env1))
                                      ((and (pair? emit-i) (eq? (car emit-i) '%mov) (= (length emit-i) 3)
                                            (%c99-m2r-reg? (cadr emit-i)) (%c99-m2r-reg? (caddr emit-i)))
                                       (let ((rh (assq (caddr emit-i) r-env1)))
                                         (if (and rh (eq? (car (cdr rh)) 'const))
                                             (cons (cons (cadr emit-i) (cdr rh)) r-env1)
                                             r-env1)))
                                      (else r-env1)))
                            (s-env2 (cond
                                      ((and (not forwarded-inst) l-c-kind (%c99-m2r-reg? dst))
                                       (cons (list off w lkind (cons 'loaded-reg dst))
                                             (%c99-m2r-slot-env-kill-overlap s-env1 off w)))
                                      ((and (not forwarded-inst) (memq lkind '(f32 f64)) (lir-float-register? dst))
                                       (cons (list off w lkind (cons 'freg dst))
                                             (%c99-m2r-slot-env-kill-overlap s-env1 off w)))
                                      (else s-env1))))
                       (loop (cdr xs)
                             s-env2
                             r-env2
                             (if (and (memq (car emit-i) '(%mov %fmov)) (eq? (cadr emit-i) (caddr emit-i)))
                                 acc
                                 (cons emit-i acc)))))

                    ;; 7. Any other instruction: propagate reg-env & kill overwritten regs
                    (else
                     (let* ((r-env1 (%c99-m2r-reg-env-kill reg-env inst))
                            (s-env1
                             (let loop-kill ((rs (%c99-m2r-all-kill-regs)) (se slot-env))
                               (if (null? rs)
                                   se
                                   (loop-kill (cdr rs)
                                              (if (lir-inst-defines-reg? inst (car rs))
                                                  (%c99-m2r-slot-env-kill-reg se (car rs))
                                                  se)))))
                            (r-env2
                             (cond
                               ((and (eq? op '%mov) (= (length inst) 3)
                                     (%c99-m2r-reg? (cadr inst)) (integer? (caddr inst)))
                                (cons (cons (cadr inst) (cons 'const (caddr inst))) r-env1))
                               ((and (eq? op '%mov) (= (length inst) 3)
                                     (%c99-m2r-reg? (cadr inst)) (%c99-m2r-reg? (caddr inst)))
                                (let ((rh (assq (caddr inst) reg-env)))
                                  (if (and rh (not (eq? (cadr inst) (caddr inst))))
                                      (if (eq? (car (cdr rh)) 'const)
                                          (cons (cons (cadr inst) (cdr rh)) r-env1)
                                          r-env1)
                                      r-env1)))
                               (else r-env1)))
                            ;; If %mov reg1 reg2 where reg2 holds a constant in reg-env, replace with (%mov reg1 imm)!
                            (final-inst
                             (if (and (eq? op '%mov) (= (length inst) 3)
                                      (%c99-m2r-reg? (cadr inst)) (%c99-m2r-reg? (caddr inst)))
                                 (let ((rh (assq (caddr inst) reg-env)))
                                   (if (and rh (eq? (car (cdr rh)) 'const))
                                       (list '%mov (cadr inst) (cdr (cdr rh)))
                                       inst))
                                 inst)))
                       (loop (cdr xs) s-env1 r-env2 (cons final-inst acc))))))))))
    ))

(define (%c99-m2r-elim-dead-stores-intra-block insts)
  (let* ((esc-floor (%c99-m2r-compute-escape-floor insts)))
    (let loop ((xs (reverse insts)) (dead-ivs '()) (acc '()))
      (if (null? xs)
          acc
          (let* ((inst (car xs))
                 (ld (%c99-m2r-match-rsp-load inst))
                 (st (%c99-m2r-match-rsp-store inst)))
            (cond
              ((or (not (pair? inst))
                   (lir-label-inst? inst)
                   (lir-inst-terminates-block? inst))
               (loop (cdr xs) '() (cons inst acc)))
              ((%c99-m2r-call-inst? inst)
               ;; Outside the outgoing call frame, stores overwritten later in subsequent blocks
               ;; aren't tracked in intra-block DSE; reset dead-ivs at calls conservatively.
               (loop (cdr xs) '() (cons inst acc)))
              ((lir-inst-memory-barrier? inst)
               (loop (cdr xs) '() (cons inst acc)))
              ((and st (< (car st) 0) (<= (+ (car st) (cadr st)) 0))
               (let* ((off (car st))
                      (w (cadr st))
                      (hi (+ off w))
                      (subsumed? (lir-iv-subsumed? dead-ivs off hi)))
                 (if subsumed?
                     (loop (cdr xs) dead-ivs acc)
                     (loop (cdr xs) (lir-iv-insert dead-ivs off hi) (cons inst acc)))))
              ((and ld (< (cadr ld) 0))
               (let ((off (cadr ld))
                     (w (caddr ld)))
                 (loop (cdr xs) (lir-iv-remove dead-ivs off (+ off w)) (cons inst acc))))
              ((or (%c99-m2r-tree-has? inst '%load)
                   (and (pair? inst) (memq (car inst) '(%load-typed %load-byte-zx))))
               (let ((next-dead
                      (cond
                        ((eq? esc-floor 'all) '())
                        ((< esc-floor 0) (lir-iv-remove dead-ivs esc-floor 0))
                        (else dead-ivs))))
                 (loop (cdr xs) next-dead (cons inst acc))))
              (else
               (loop (cdr xs) dead-ivs (cons inst acc)))))))))

(define (c99-lir-mem2reg-function-body body)
  (if (or (null? body) (%c99-m2r-managed-or-unsafe-body? body))
      body
      (let* ((b1 (%c99-m2r-promote-leaf-slots body))
             (b2 (%c99-m2r-forward-blocks b1))
             (b3 (%c99-m2r-elim-dead-stores-intra-block b2)))
        (if (equal? b3 body) body b3))))

(define (%c99-m2r-transform-clause form)
  (if (not (pair? form))
      form
      (case (car form)
        ((%lir-function)
         (let ((new-clauses
                (map (lambda (sub)
                       (if (and (pair? sub) (eq? (car sub) 'body))
                           (let* ((old-b (cdr sub))
                                  (new-b (c99-lir-mem2reg-function-body old-b)))
                             (if (eq? new-b old-b) sub (cons 'body new-b)))
                           sub))
                     (cdr form))))
           (if (equal? new-clauses (cdr form))
               form
               (cons '%lir-function new-clauses))))
        ((%lir-main)
         (let ((new-clauses
                (map (lambda (sub)
                       (if (and (pair? sub) (eq? (car sub) 'body))
                           (let* ((old-b (cdr sub))
                                  (new-b (c99-lir-mem2reg-function-body old-b)))
                             (if (eq? new-b old-b) sub (cons 'body new-b)))
                           sub))
                     (cdr form))))
           (if (equal? new-clauses (cdr form))
               form
               (cons '%lir-main new-clauses))))
        ((%lir-functions)
         (let ((new-fns (map %c99-m2r-transform-clause (cdr form))))
           (if (equal? new-fns (cdr form))
               form
               (cons '%lir-functions new-fns))))
        (else form))))

(define (c99-lir-mem2reg-optimize ir)
  (let ((res
         (cond
           ((null? ir) '())
           ((and (pair? ir) (eq? (car ir) '%lir-program))
            (let ((new-body (map %c99-m2r-transform-clause (cdr ir))))
              (if (equal? new-body (cdr ir))
                  ir
                  (cons '%lir-program new-body))))
           ((pair? ir)
            (if (memq (car ir) '(%lir-function %lir-main))
                (%c99-m2r-transform-clause ir)
                (c99-lir-mem2reg-function-body ir)))
           (else ir))))
    (set-car! *lir-c99-m2r-first-iter* #f)
    res))

;;; -----------------------------------------------------------------------
;;; Unified L_mir_ssa <-> L_lir_mach Transformations (Issue #966)
;;; -----------------------------------------------------------------------

(define (%mir-body-has-managed-opcodes? insts)
  (let loop ((is insts))
    (if (null? is)
        #f
        (let ((inst (car is)))
          (cond
            ((not (pair? inst)) (loop (cdr is)))
            ((eq? (car inst) '%block)
             (or (%mir-body-has-managed-opcodes? (cdddr inst))
                 (loop (cdr is))))
            ((managed-dialect-opcode? (car inst)) #t)
            (else (loop (cdr is))))))))

(define (%mir-program-has-managed-opcodes? ir)
  (cond
    ((not (pair? ir)) #f)
    ((eq? (car ir) '%lir-program)
     (let ((fns (assq '%lir-functions (cdr ir)))
           (main (assq '%lir-main (cdr ir))))
       (or (and fns
                (let fl ((fs (cdr fns)))
                  (and (pair? fs)
                       (or (%mir-program-has-managed-opcodes? (car fs))
                           (fl (cdr fs))))))
           (and main (%mir-program-has-managed-opcodes? main)))))
    ((memq (car ir) '(%lir-function %lir-main))
     (let ((b (assq 'body (cdr ir))))
       (and b (%mir-body-has-managed-opcodes? (cdr b)))))
    (else (%mir-body-has-managed-opcodes? ir))))

(define (lir-to-mir-ssa ir)
  (let ((unmanaged (if (%mir-program-has-managed-opcodes? ir)
                       (lower-managed-dialect ir)
                       ir)))
    (c99-lir-mem2reg-optimize unmanaged)))

(define (braun-ssa-transform-program ir)
  (lir-to-mir-ssa ir))

(define (%mir-body-needs-mach-lowering? insts)
  (let walk-list ((xs insts))
    (if (null? xs)
        #f
        (let ((inst (car xs)))
          (if (not (pair? inst))
              (walk-list (cdr xs))
              (or (let walk-tree ((t inst))
                    (cond
                      ((not (pair? t)) #f)
                      ((lir-virtual-register? t) #t)
                      (else (or (walk-tree (car t)) (walk-tree (cdr t))))))
                  (and (eq? (car inst) '%block)
                       (pair? (cdr inst))
                       (pair? (cddr inst))
                       (list? (caddr inst))
                       (let pchk ((ps (caddr inst)))
                         (and (pair? ps)
                              (or (not (lir-block-param-physical? (car ps)))
                                  (pchk (cdr ps))))))
                  (walk-list (cdr xs))))))))

(define (%mir-unwrap-phys-wrapper x)
  (cond
    ((and (pair? x) (eq? (car x) '%reg) (pair? (cdr x)))
     (let ((inner (if (pair? (cddr x)) (caddr x) (cadr x))))
       (if (lir-physical-register-sym? inner) inner #f)))
    ((and (pair? x) (eq? (car x) '%freg) (pair? (cdr x)))
     (let ((inner (cadr x)))
       (if (memq inner *canonical-lir-float-registers*) inner #f)))
    (else #f)))

(define (%mir-vreg-kind-and-sym x)
  (cond
    ((%mir-unwrap-phys-wrapper x) #f)
    ((and (pair? x) (eq? (car x) '%reg) (pair? (cdr x)))
     (if (pair? (cddr x))
         (let ((mty (cadr x))
               (sym (caddr x)))
           (if (symbol? sym)
               (cons sym (if (memq mty '(f32 f64)) 'fpr 'gpr))
               #f))
         (if (symbol? (cadr x))
             (cons (cadr x) 'gpr)
             #f)))
    ((and (pair? x) (eq? (car x) '%freg) (pair? (cdr x)) (symbol? (cadr x)))
     (cons (cadr x) 'fpr))
    (else #f)))

(define (%mir-analyze-body insts orig-frame-size)
  (let ((used-box (cons '() '()))
        (calls-box (cons #f '()))
        (min-off-box (cons (if (> orig-frame-size 0) (- 0 orig-frame-size) 0) '()))
        (vregs-box (cons '() '()))
        (block-params-box (cons '() '())))
    (define add-used!
      (lambda (r)
        (if (and (symbol? r) (lir-physical-register-sym? r) (not (memq r (car used-box))))
            (set-car! used-box (cons r (car used-box))))))
    (define note-off!
      (lambda (off)
        (if (and (integer? off) (< off (car min-off-box)))
            (set-car! min-off-box off))))
    (define add-vreg!
      (lambda (sym kind)
        (if (symbol? sym)
            (let ((hit (assq sym (car vregs-box))))
              (if hit
                  (if (and (eq? kind 'fpr) (not (eq? (cdr hit) 'fpr)))
                      (set-cdr! hit 'fpr))
                  (set-car! vregs-box (cons (cons sym kind) (car vregs-box))))))))
    (let walk-insts ((is insts))
      (if (not (null? is))
          (let ((inst (car is)))
            (if (pair? inst)
                (let ((op (car inst)))
                  (if (memq op '(%direct-call %c-call %call-foreign %call-indirect %call-closure %syscall %dispatch-consumer))
                      (set-car! calls-box #t))
                  (if (and (eq? op '%block) (pair? (cdr inst)) (pair? (cddr inst)) (list? (caddr inst)))
                      (let ((lbl (cadr inst))
                            (ps (caddr inst))
                            (sub (cdddr inst)))
                        (let ((has-virt?
                               (let chk ((xs ps))
                                 (and (pair? xs)
                                      (or (not (lir-block-param-physical? (car xs)))
                                          (chk (cdr xs)))))))
                          (if has-virt?
                              (begin
                                (set-car! block-params-box (cons (cons lbl ps) (car block-params-box)))
                                (for-each (lambda (p)
                                            (cond
                                              ((%mir-vreg-kind-and-sym p) => (lambda (kv) (add-vreg! (car kv) (cdr kv))))
                                              ((%mir-unwrap-phys-wrapper p) => add-used!)
                                              ((symbol? p)
                                               (if (lir-physical-register-sym? p)
                                                   (add-used! p)
                                                   (add-vreg! p 'gpr)))))
                                          ps)))
                          (walk-insts sub))))
                  (let walk-tree ((t inst))
                    (cond
                      ((symbol? t)
                       (if (lir-physical-register-sym? t) (add-used! t)))
                      ((pair? t)
                       (let ((phys (%mir-unwrap-phys-wrapper t))
                             (vk (%mir-vreg-kind-and-sym t)))
                         (cond
                           (phys (add-used! phys))
                           (vk (add-vreg! (car vk) (cdr vk)))
                           ((and (eq? (car t) '%stack) (pair? (cdr t)) (integer? (cadr t)))
                            (note-off! (cadr t)))
                           ((and (memq (car t) '(%load %load-byte-zx)) (>= (length t) 4)
                                 (eq? (caddr t) '%rsp) (integer? (cadddr t)))
                            (add-used! '%rsp)
                            (note-off! (cadddr t))
                            (walk-tree (cadr t)))
                           ((and (memq (car t) '(%store %store-byte)) (>= (length t) 4)
                                 (eq? (cadr t) '%rsp) (integer? (caddr t)))
                            (add-used! '%rsp)
                            (note-off! (caddr t))
                            (walk-tree (cadddr t)))
                           ((and (eq? (car t) '%load-typed) (>= (length t) 5)
                                 (eq? (cadddr t) '%rsp) (integer? (car (cddddr t))))
                            (add-used! '%rsp)
                            (note-off! (car (cddddr t)))
                            (walk-tree (caddr t)))
                           ((and (eq? (car t) '%store-typed) (>= (length t) 5)
                                 (eq? (caddr t) '%rsp) (integer? (cadddr t)))
                            (add-used! '%rsp)
                            (note-off! (cadddr t))
                            (walk-tree (car (cddddr t))))
                           (else
                            (walk-tree (car t))
                            (walk-tree (cdr t))))))))))
            (walk-insts (cdr is)))))
    (list (car used-box)
          (car calls-box)
          (car min-off-box)
          (reverse (car vregs-box))
          (reverse (car block-params-box)))))

(define (%mir-assign-vreg-locations analysis)
  (let* ((used-phys (list-ref analysis 0))
         (has-calls? (list-ref analysis 1))
         (start-off (list-ref analysis 2))
         (vregs (list-ref analysis 3))
         (free-gprs (if has-calls?
                        '()
                        (filter (lambda (r) (not (memq r used-phys)))
                                '(%r8 %r9 %rsi %rdi %rdx %rcx))))
         (free-fprs (if has-calls?
                        '()
                        (filter (lambda (r) (not (memq r used-phys)))
                                '(%xmm1 %xmm2 %xmm3 %xmm4 %xmm5 %xmm6 %xmm7 %xmm8 %xmm9 %xmm10 %xmm11 %xmm12 %xmm13)))))
    (let loop ((vs vregs) (gprs free-gprs) (fprs free-fprs) (cur-off start-off) (acc '()))
      (if (null? vs)
          (let* ((raw-fs (if (< cur-off 0) (- 0 cur-off) 0))
                 (aligned-fs (* (quotient (+ raw-fs 7) 8) 8)))
            (cons (reverse acc) aligned-fs))
          (let* ((entry (car vs))
                 (sym (car entry))
                 (kind (cdr entry)))
            (cond
              ((and (eq? kind 'gpr) (pair? gprs))
               (loop (cdr vs) (cdr gprs) fprs cur-off (cons (cons sym (car gprs)) acc)))
              ((and (eq? kind 'fpr) (pair? fprs))
               (loop (cdr vs) gprs (cdr fprs) cur-off (cons (cons sym (car fprs)) acc)))
              (else
               (let ((next-off (- cur-off 8)))
                 (loop (cdr vs) gprs fprs next-off
                       (cons (cons sym (list '%stack next-off)) acc))))))))))

(define (%mir-stack-opnd? x)
  (and (pair? x) (eq? (car x) '%stack) (pair? (cdr x)) (integer? (cadr x))))

(define (%mir-emit-move dst src)
  (lir-emit-single-move dst src '%r10))

(define (%mir-emit-parallel-moves dsts srcs)
  (lir-emit-parallel-moves dsts srcs *lir-pmov-gpr-scratch-pool* *lir-pmov-fpr-scratch-pool* #f))

(define (%mir-resolve-opnd x vreg-map)
  (let ((phys (%mir-unwrap-phys-wrapper x))
        (vk (%mir-vreg-kind-and-sym x)))
    (cond
      (phys phys)
      (vk
       (let ((hit (assq (car vk) vreg-map)))
         (if hit (cdr hit) (car vk))))
      ((symbol? x)
       (let ((hit (assq x vreg-map)))
         (if hit (cdr hit) x)))
      (else x))))

(define (%mir-tree-subst-vregs node vreg-map)
  (let ((phys (%mir-unwrap-phys-wrapper node))
        (vk (%mir-vreg-kind-and-sym node)))
    (cond
      (phys phys)
      (vk (let ((hit (assq (car vk) vreg-map)))
            (if hit (cdr hit) (car vk))))
      ((pair? node)
       (cons (%mir-tree-subst-vregs (car node) vreg-map)
             (%mir-tree-subst-vregs (cdr node) vreg-map)))
      ((symbol? node)
       (let ((hit (assq node vreg-map)))
         (if hit (cdr hit) node)))
      (else node))))

(define (%mir-spill-write-only-dst-indices op len)
  (cond
    ((memq op '(%mov %load %load-byte-zx %code-ref %str-ref %global-ref %global-addr %pop
                %not %set-boolean %fmov %sitofp %uitofp %fptosi %fptoui %alloc %alloc-stack
                %managed-alloc %managed-alloc-stack %box-fixnum %unbox-fixnum %box-flonum %unbox-flonum))
     '(1))
    ((memq op '(%load-typed %fneg %fpext %fptrunc %trunc %zext %sext %managed-box %managed-unbox))
     '(2))
    ((memq op '(%add-overflow %sub-overflow %mul-overflow))
     '(1 2))
    ((and (memq op '(%udiv %urem %shr %setb %setbe %seta %setae %fcmp-oeq %fcmp-une %fcmp-olt %fcmp-ole %fcmp-ogt %fcmp-oge))
          (>= len 4))
     '(1))
    (else '())))

(define (%mir-spill-read-write-dst-indices op len)
  (cond
    ((and (memq op '(%add %raw-add %sub %raw-sub %imul %raw-mul %bit-and %bit-or %bit-xor
                     %shl %sar %fadd %fsub %fmul %fdiv %set-boolean))
          (= len 3))
     '(1))
    ((and (memq op '(%shr)) (= len 3)) '(1))
    ((and (memq op '(%neg %inc)) (= len 2)) '(1))
    ((and (eq? op '%atomic-cas!) (= len 4)) '(1))
    (else '())))

(define (%mir-subst-vregs-with-spills inst vreg-map orig-inst)
  ;; Rewrites inst cleanly into valid L_lir_mach instructions (never leaving %reg/%freg or %stack in Register pos)
  (let* ((mapped (%mir-tree-subst-vregs inst vreg-map))
         (op (if (pair? mapped) (car mapped) #f)))
    (if (not op)
        (list mapped)
        (let* ((orig-has-vreg-pos?
                (let collect ((xs (cdr orig-inst)) (idx 1) (acc '()))
                  (if (null? xs)
                      acc
                      (let ((o (car xs))
                            (m (list-ref mapped idx)))
                        (if (and (%mir-stack-opnd? m)
                                 (or (lir-virtual-register? o)
                                     (and (symbol? o) (assq o vreg-map))))
                            (collect (cdr xs) (+ idx 1) (cons (list idx o m) acc))
                            (collect (cdr xs) (+ idx 1) acc))))))
               (gpr-scratch '(%r10 %r11))
               (fpr-scratch '(%xmm14 %xmm15)))
          (cond
            ;; Fast path: 0 spilled vregs in top-level operand positions
            ((null? orig-has-vreg-pos?)
             (list mapped))
            ;; Special clean lowering for (%mov dst src)
            ((and (eq? op '%mov) (= (length mapped) 3))
             (%mir-emit-move (cadr mapped) (caddr mapped)))
            (else
             (let* ((len (length mapped))
                    (wo-idxs (%mir-spill-write-only-dst-indices op len))
                    (rw-idxs (%mir-spill-read-write-dst-indices op len))
                    (slot-scratch-box (cons '() '()))
                    (pre-box (cons '() '()))
                    (post-box (cons '() '()))
                    (new-args
                     (let build ((xs (cdr mapped)) (idx 1) (gpool gpr-scratch) (fpool fpr-scratch) (acc '()))
                       (if (null? xs)
                           (reverse acc)
                           (let* ((cur (car xs))
                                  (orig-o (list-ref orig-inst idx))
                                  (is-spilled-vreg?
                                   (and (%mir-stack-opnd? cur)
                                        (or (lir-virtual-register? orig-o)
                                            (and (symbol? orig-o) (assq orig-o vreg-map))))))
                             (if (not is-spilled-vreg?)
                                 (build (cdr xs) (+ idx 1) gpool fpool (cons cur acc))
                                 (let* ((off (cadr cur))
                                        (is-fpr? (or (and (pair? orig-o) (eq? (car orig-o) '%freg))
                                                     (and (pair? orig-o) (eq? (car orig-o) '%reg)
                                                          (pair? (cddr orig-o)) (memq (cadr orig-o) '(f32 f64)))))
                                        (existing (assv off (car slot-scratch-box)))
                                        (scratch (if existing
                                                     (cdr existing)
                                                     (if is-fpr?
                                                         (if (pair? fpool) (car fpool) '%xmm15)
                                                         (if (pair? gpool) (car gpool) '%r11))))
                                        (next-g (if (and (not existing) (not is-fpr?) (pair? gpool)) (cdr gpool) gpool))
                                        (next-f (if (and (not existing) is-fpr? (pair? fpool)) (cdr fpool) fpool))
                                        (wo? (memv idx wo-idxs))
                                        (rw? (memv idx rw-idxs)))
                                   (if (not existing)
                                       (begin
                                         (set-car! slot-scratch-box (cons (cons off scratch) (car slot-scratch-box)))
                                         (if (not wo?)
                                             (set-car! pre-box
                                                       (cons (if is-fpr?
                                                                 (list '%load-typed 'f64 scratch '%rsp off)
                                                                 (list '%load scratch '%rsp off))
                                                             (car pre-box))))))
                                   (if (or wo? rw?)
                                       (set-car! post-box
                                                 (cons (if is-fpr?
                                                           (list '%store-typed 'f64 '%rsp off scratch)
                                                           (list '%store '%rsp off scratch))
                                                       (car post-box))))
                                   (build (cdr xs) (+ idx 1) next-g next-f (cons scratch acc)))))))))
               (append (reverse (car pre-box))
                       (cons (cons op new-args)
                             (reverse (car post-box)))))))))))

(define (%mir-lower-edge-args tgt-lbl args block-param-locs vreg-map fallback-slot used-fb-box)
  (let ((entry (assq tgt-lbl block-param-locs)))
    (if (not entry)
        (cons #f (map (lambda (a) (%mir-resolve-opnd a vreg-map)) args))
        (let* ((param-locs (cdr entry))
               (resolved-args (map (lambda (a) (%mir-resolve-opnd a vreg-map)) args))
               (res (lir-emit-parallel-moves-with-usage
                     param-locs resolved-args
                     *lir-pmov-gpr-scratch-pool* *lir-pmov-fpr-scratch-pool* fallback-slot)))
          (if (cdr res)
              (set-car! used-fb-box #t))
          (cons #t (car res))))))

(define (%mir-make-trampoline-target lbl edge tramps-box)
  (cond
    ((and (car edge) (pair? (cdr edge)))
     (let ((tr (unique-label-sym "mir_tramp_")))
       (set-car! tramps-box
                 (cons (cons '%block (cons tr (cons '() (append (cdr edge) (list (list '%jump lbl))))))
                       (car tramps-box)))
       (cons tr '())))
    ((car edge) (cons lbl '()))
    (else (cons lbl (cdr edge)))))

(define (%mir-lower-inst inst block-param-locs vreg-map tramps-box fallback-slot used-fb-box)
  (if (not (pair? inst))
      (list inst)
      (let ((op (car inst)))
        (cond
          ((eq? op '%block)
           (let* ((lbl (cadr inst))
                  (orig-params (caddr inst))
                  (body (cdddr inst))
                  (lowered-body
                   (let bloop ((bs body) (acc '()))
                     (if (null? bs)
                         (reverse acc)
                         (let ((ls (%mir-lower-inst (car bs) block-param-locs vreg-map tramps-box fallback-slot used-fb-box)))
                           (bloop (cdr bs) (append (reverse ls) acc))))))
                  (new-params (if (assq lbl block-param-locs)
                                  '()
                                  (map (lambda (p) (%mir-resolve-opnd p vreg-map)) orig-params))))
             (list (cons '%block (cons lbl (cons new-params lowered-body))))))
          ((eq? op '%jump)
           (let* ((tgt (cadr inst))
                  (args (if (pair? (cddr inst)) (caddr inst) '()))
                  (edge (%mir-lower-edge-args tgt args block-param-locs vreg-map fallback-slot used-fb-box)))
             (if (car edge)
                 (append (cdr edge) (list (list '%jump tgt)))
                 (if (pair? (cddr inst))
                     (list (list '%jump tgt (cdr edge)))
                     (list inst)))))
          ((eq? op '%jump-if-false)
           (let* ((raw-cond (cadr inst))
                  (cond-loc (%mir-resolve-opnd raw-cond vreg-map))
                  (pre-cond (if (%mir-stack-opnd? cond-loc)
                                (list (list '%load '%r10 '%rsp (cadr cond-loc)))
                                '()))
                  (cond-reg (if (%mir-stack-opnd? cond-loc) '%r10 cond-loc))
                  (tgt (caddr inst))
                  (args (if (pair? (cdddr inst)) (cadddr inst) '()))
                  (edge (%mir-lower-edge-args tgt args block-param-locs vreg-map fallback-slot used-fb-box)))
             (cond
               ((not (car edge))
                (append pre-cond
                        (list (if (pair? (cdddr inst))
                                  (list '%jump-if-false cond-reg tgt (cdr edge))
                                  (list '%jump-if-false cond-reg tgt)))))
               ((null? (cdr edge))
                (append pre-cond (list (list '%jump-if-false cond-reg tgt))))
               (else
                (let ((tr (car (%mir-make-trampoline-target tgt edge tramps-box))))
                  (append pre-cond (list (list '%jump-if-false cond-reg tr))))))))
          ((eq? op '%jump-if)
           (let* ((raw-cond (cadr inst))
                  (cond-loc (%mir-resolve-opnd raw-cond vreg-map))
                  (pre-cond (if (%mir-stack-opnd? cond-loc)
                                (list (list '%load '%r10 '%rsp (cadr cond-loc)))
                                '()))
                  (cond-reg (if (%mir-stack-opnd? cond-loc) '%r10 cond-loc))
                  (t-lbl (caddr inst))
                  (t-args (cadddr inst))
                  (e-lbl (car (cddddr inst)))
                  (e-args (cadr (cddddr inst)))
                  (t-edge (%mir-lower-edge-args t-lbl t-args block-param-locs vreg-map fallback-slot used-fb-box))
                  (e-edge (%mir-lower-edge-args e-lbl e-args block-param-locs vreg-map fallback-slot used-fb-box))
                  (new-t (%mir-make-trampoline-target t-lbl t-edge tramps-box))
                  (new-e (%mir-make-trampoline-target e-lbl e-edge tramps-box)))
             (append pre-cond
                     (list (list '%jump-if cond-reg (car new-t) (cdr new-t) (car new-e) (cdr new-e))))))
          ((eq? op '%switch)
           (let* ((raw-val (cadr inst))
                  (val-loc (%mir-resolve-opnd raw-val vreg-map))
                  (pre-val (if (%mir-stack-opnd? val-loc)
                               (list (list '%load '%r10 '%rsp (cadr val-loc)))
                               '()))
                  (val-opnd (if (%mir-stack-opnd? val-loc) '%r10 val-loc))
                  (def-lbl (caddr inst))
                  (has-def-args? (= (length inst) 5))
                  (def-args (if (and has-def-args? (list? (cadddr inst))) (cadddr inst) '()))
                  (raw-cases (cond (has-def-args? (car (cddddr inst)))
                                   ((pair? (cdddr inst)) (cadddr inst))
                                   (else '())))
                  (def-edge (%mir-lower-edge-args def-lbl def-args block-param-locs vreg-map fallback-slot used-fb-box))
                  (new-def (%mir-make-trampoline-target def-lbl def-edge tramps-box))
                  (new-cases
                   (map (lambda (c)
                          (let* ((c-val (car c))
                                 (c-lbl (cadr c))
                                 (c-args (if (and (pair? (cddr c)) (list? (caddr c))) (caddr c) '()))
                                 (c-edge (%mir-lower-edge-args c-lbl c-args block-param-locs vreg-map fallback-slot used-fb-box))
                                 (nt (%mir-make-trampoline-target c-lbl c-edge tramps-box)))
                            (list c-val (car nt) (cdr nt))))
                        raw-cases))
                  (all-empty-args?
                   (and (null? (cdr new-def))
                        (let chk ((cs new-cases))
                          (or (null? cs)
                              (and (null? (caddr (car cs)))
                                   (chk (cdr cs))))))))
             (append pre-val
                     (list (if all-empty-args?
                               (list '%switch val-opnd (car new-def)
                                     (map (lambda (nc) (list (car nc) (cadr nc))) new-cases))
                               (list '%switch val-opnd (car new-def) (cdr new-def) new-cases))))))
          (else
           (%mir-subst-vregs-with-spills inst vreg-map inst))))))

(define (%mir-lower-body-to-mach body orig-frame-size)
  (if (not (%mir-body-needs-mach-lowering? body))
      (cons body orig-frame-size)
      (let* ((analysis (%mir-analyze-body body orig-frame-size))
             (assigned (%mir-assign-vreg-locations analysis))
             (vreg-map (car assigned))
             (new-frame-size (cdr assigned))
             (fallback-slot (list '%stack (- 0 (+ new-frame-size 8))))
             (used-fb-box (cons #f '()))
             (raw-block-params (list-ref analysis 4))
             (block-param-locs
              (map (lambda (bp)
                     (cons (car bp)
                           (map (lambda (p) (%mir-resolve-opnd p vreg-map)) (cdr bp))))
                   raw-block-params))
             (tramps-box (cons '() '()))
             (lowered-insts
              (let loop ((is body) (acc '()))
                (if (null? is)
                    (reverse acc)
                    (let ((ls (%mir-lower-inst (car is) block-param-locs vreg-map tramps-box fallback-slot used-fb-box)))
                      (loop (cdr is) (append (reverse ls) acc))))))
             (all-tramps (reverse (car tramps-box)))
             (final-body (if (null? all-tramps) lowered-insts (append lowered-insts all-tramps)))
             (final-fs (if (car used-fb-box) (+ new-frame-size 8) new-frame-size)))
        (cons final-body final-fs))))

(define (%mir-lower-fn-or-main form)
  (if (not (pair? form))
      form
      (case (car form)
        ((%lir-function)
         (let* ((lbl (cadr form))
                (params-clause (assq 'params (cddr form)))
                (frame-clause (assq 'frame-size (cddr form)))
                (body-clause (assq 'body (cddr form)))
                (orig-fs (if (and frame-clause (pair? (cdr frame-clause))) (cadr frame-clause) 0))
                (orig-body (if body-clause (cdr body-clause) '())))
           (if (not (%mir-body-needs-mach-lowering? orig-body))
               form
               (let ((res (%mir-lower-body-to-mach orig-body orig-fs)))
                 (list '%lir-function
                       lbl
                       (if params-clause params-clause '(params ()))
                       (list 'frame-size (cdr res))
                       (cons 'body (car res)))))))
        ((%lir-main)
         (let* ((frame-clause (assq 'frame-size (cdr form)))
                (body-clause (assq 'body (cdr form)))
                (orig-fs (if (and frame-clause (pair? (cdr frame-clause))) (cadr frame-clause) 0))
                (orig-body (if body-clause (cdr body-clause) '())))
           (if (not (%mir-body-needs-mach-lowering? orig-body))
               form
               (let ((res (%mir-lower-body-to-mach orig-body orig-fs)))
                 (list '%lir-main
                       (list 'frame-size (cdr res))
                       (cons 'body (car res)))))))
        (else form))))

(define (lower-mir-ssa-to-mach-lir ir)
  (cond
    ((null? ir) '())
    ((and (pair? ir) (eq? (car ir) '%lir-program))
     (let ((new-clauses
            (map (lambda (clause)
                   (if (not (pair? clause))
                       clause
                       (case (car clause)
                         ((%lir-functions)
                          (cons '%lir-functions (map %mir-lower-fn-or-main (cdr clause))))
                         ((%lir-main)
                          (%mir-lower-fn-or-main clause))
                         (else clause))))
                 (cdr ir))))
       (if (equal? new-clauses (cdr ir))
           ir
           (cons '%lir-program new-clauses))))
    ((and (pair? ir) (memq (car ir) '(%lir-function %lir-main)))
     (%mir-lower-fn-or-main ir))
    ((pair? ir)
     (car (%mir-lower-body-to-mach ir 0)))
    (else ir)))

;;; =======================================================================
;;; Step 3 / Issues #976 & #973:
;;; L_mir_ssa Loop Analysis, Preheader Normalization, LICM, SCCP, GVN, ADCE
;;; =======================================================================

(define (%mir-block-list? xs)
  (and (pair? xs)
       (pair? (car xs))
       (eq? (caar xs) '%block)
       (pair? (cdar xs))
       (pair? (cddar xs))))

(define (%mir-transform-fn-blocks ir blocks-fn)
  (letrec ((tx-fn
            (lambda (form)
              (if (not (pair? form))
                  form
                  (case (car form)
                    ((%lir-function %lir-main)
                     (let ((new-rest
                            (map (lambda (sub)
                                   (if (and (pair? sub) (eq? (car sub) 'body) (%mir-block-list? (cdr sub)))
                                       (let* ((ob (cdr sub))
                                              (nb (blocks-fn ob)))
                                         (if (eq? nb ob) sub (cons 'body nb)))
                                       sub))
                                 (cdr form))))
                       (if (equal? new-rest (cdr form))
                           form
                           (cons (car form) new-rest))))
                    ((%lir-functions)
                     (let ((nfs (map tx-fn (cdr form))))
                       (if (equal? nfs (cdr form)) form (cons '%lir-functions nfs))))
                    (else form))))))
    (cond
      ((null? ir) '())
      ((%mir-block-list? ir) (blocks-fn ir))
      ((and (pair? ir) (eq? (car ir) '%lir-program))
       (let ((nc (map tx-fn (cdr ir))))
         (if (equal? nc (cdr ir)) ir (cons '%lir-program nc))))
      ((and (pair? ir) (memq (car ir) '(%lir-function %lir-main)))
       (tx-fn ir))
      (else ir))))

(define (%mir-vreg-id x)
  (cond
    ((pair? x)
     (cond
       ((and (eq? (car x) '%reg) (pair? (cdr x)))
        (let ((sym (if (pair? (cddr x)) (caddr x) (cadr x))))
          (if (and (symbol? sym) (not (lir-physical-register-sym? sym))) sym #f)))
       ((and (eq? (car x) '%freg) (pair? (cdr x)))
        (let ((sym (cadr x)))
          (if (and (symbol? sym) (not (memq sym *canonical-lir-float-registers*))) sym #f)))
       (else #f)))
    ((symbol? x)
     (if (or (lir-physical-register-sym? x)
             (memq x *canonical-lir-float-registers*)
             (eq? x '%al))
         #f
         x))
    (else #f)))

(define (%mir-block-last-inst insts)
  (if (null? insts)
      #f
      (let loop ((xs insts))
        (if (null? (cdr xs)) (car xs) (loop (cdr xs))))))

(define (%mir-block-drop-last insts)
  (if (or (null? insts) (null? (cdr insts)))
      '()
      (cons (car insts) (%mir-block-drop-last (cdr insts)))))

(define (%mir-term-opcode? op)
  (memq op '(%jump %direct-jump %jump-if %jump-if-false %jump-cond %jump-if-zero %switch %return %ret %raise %tail-call-closure)))

(define (%mir-term-succs term next-lbl valid-lbls)
  (if (not (pair? term))
      (if next-lbl (list next-lbl) '())
      (let ((op (car term)))
        (case op
          ((%jump %direct-jump)
           (let ((t (and (pair? (cdr term)) (cadr term))))
             (if (and t (memq t valid-lbls)) (list t) '())))
          ((%jump-if)
           (let* ((t1 (and (>= (length term) 3) (caddr term)))
                  (t2 (cond ((= (length term) 4) (cadddr term))
                            ((>= (length term) 5) (list-ref term 4))
                            (else #f)))
                  (s0 (if (and t1 (memq t1 valid-lbls)) (list t1) '())))
             (if (and t2 (memq t2 valid-lbls) (not (memq t2 s0)))
                 (append s0 (list t2))
                 s0)))
          ((%jump-if-false %jump-cond)
           (let* ((t1 (and (>= (length term) 3) (caddr term)))
                  (s0 (if (and t1 (memq t1 valid-lbls)) (list t1) '())))
             (if (and next-lbl (not (memq next-lbl s0)))
                 (append s0 (list next-lbl))
                 s0)))
          ((%jump-if-zero)
           (let* ((t1 (and (pair? (cdr term)) (cadr term)))
                  (s0 (if (and t1 (memq t1 valid-lbls)) (list t1) '())))
             (if (and next-lbl (not (memq next-lbl s0)))
                 (append s0 (list next-lbl))
                 s0)))
          ((%switch)
           (let* ((def-lbl (and (>= (length term) 3) (caddr term)))
                  (raw-cases (cond ((= (length term) 5) (list-ref term 4))
                                   ((>= (length term) 4) (list-ref term 3))
                                   (else '())))
                  (s0 (if (and def-lbl (memq def-lbl valid-lbls)) (list def-lbl) '())))
             (let loop ((cs (if (list? raw-cases) raw-cases '())) (acc s0))
               (if (null? cs)
                   acc
                   (let* ((c (car cs))
                          (clbl (if (pair? c) (if (pair? (cdr c)) (cadr c) (cdr c)) #f)))
                     (loop (cdr cs)
                           (if (and clbl (memq clbl valid-lbls) (not (memq clbl acc)))
                               (append acc (list clbl))
                               acc)))))))
          ((%return %ret %raise %tail-call-closure)
           '())
          (else
           (if next-lbl (list next-lbl) '()))))))

(define (%mir-build-cfg-graph blocks)
  ;; Returns (order preds succs idoms) from a list of %block forms.
  (let* ((order (map cadr blocks))
         (succs-box (cons '() '()))
         (preds-box (cons (map (lambda (l) (cons l '())) order) '())))
    (let loop ((bs blocks))
      (if (pair? bs)
          (let* ((b (car bs))
                 (lbl (cadr b))
                 (insts (cdddr b))
                 (last-i (%mir-block-last-inst insts))
                 (nxt (and (pair? (cdr bs)) (cadadr bs)))
                 (bsuccs (%mir-term-succs last-i nxt order)))
            (set-car! succs-box (cons (cons lbl bsuccs) (car succs-box)))
            (for-each
             (lambda (s)
               (let ((pe (assq s (car preds-box))))
                 (if (and pe (not (memq lbl (cdr pe))))
                     (set-cdr! pe (append (cdr pe) (list lbl))))))
             bsuccs)
            (loop (cdr bs)))))
    ;; Reverse postorder ordering from entry for Cooper-Harvey-Kennedy dominators
    (let* ((succs (reverse (car succs-box)))
           (preds (car preds-box))
           (visited-box (cons '() '()))
           (post-box (cons '() '())))
      (letrec ((dfs
                (lambda (u)
                  (if (not (memq u (car visited-box)))
                      (begin
                        (set-car! visited-box (cons u (car visited-box)))
                        (let ((se (assq u succs)))
                          (if se (for-each dfs (cdr se))))
                        (set-car! post-box (cons u (car post-box))))))))
        (if (pair? order) (dfs (car order)))
        (let* ((rpo (car post-box))
               (idom (map (lambda (b) (cons b (if (and (pair? rpo) (eq? b (car rpo))) b #f))) rpo)))
          (let outer ((changed? #t))
            (if changed?
                (let inner ((bs (if (pair? rpo) (cdr rpo) '())) (any? #f))
                  (if (null? bs)
                      (outer any?)
                      (let* ((b (car bs))
                             (ps (let ((pe (assq b preds))) (if pe (cdr pe) '())))
                             (pps (filter (lambda (p) (let ((c (assq p idom))) (and c (cdr c)))) ps)))
                        (if (null? pps)
                            (inner (cdr bs) any?)
                            (let* ((new-id
                                    (let foldp ((xs (cdr pps)) (acc (car pps)))
                                      (if (null? xs) acc
                                          (foldp (cdr xs) (braun-intersect-doms rpo idom (car xs) acc)))))
                                   (cur (assq b idom)))
                              (if (not (eq? (cdr cur) new-id))
                                  (begin (set-cdr! cur new-id) (inner (cdr bs) #t))
                                  (inner (cdr bs) any?)))))))
                (list order preds succs (filter (lambda (e) (cdr e)) idom) rpo))))))))

(define (braun-dominates? idoms a b)
  (if (eq? a b)
      #t
      (let ((limit (+ 1 (length idoms))))
        (let loop ((cur b) (steps 0))
          (cond
            ((eq? cur a) #t)
            ((>= steps limit) #f)
            (else
             (let ((e (assq cur idoms)))
               (if (or (not e) (not (cdr e)) (eq? (cdr e) cur))
                   #f
                   (loop (cdr e) (+ steps 1))))))))))

(define (braun-detect-natural-loops cfg-or-blocks)
  (let ((graph
         (cond
           ((%mir-block-list? cfg-or-blocks)
            (%mir-build-cfg-graph cfg-or-blocks))
           ((and (pair? cfg-or-blocks) (assq 'order cfg-or-blocks) (assq 'preds cfg-or-blocks))
            (let ((order (braun-cfg-ref cfg-or-blocks 'order))
                  (preds (braun-cfg-ref cfg-or-blocks 'preds))
                  (succs (braun-cfg-ref cfg-or-blocks 'succs))
                  (idoms (braun-compute-dominators cfg-or-blocks)))
              (list order preds succs idoms order)))
           (else #f))))
    (if (not graph)
        '()
        (let* ((order (list-ref graph 0))
               (preds (list-ref graph 1))
               (succs (list-ref graph 2))
               (idoms (list-ref graph 3))
               (back-edges-box (cons '() '())))
          ;; 1. Collect all back-edges grouped by header
          (for-each
           (lambda (tail)
             (let ((se (assq tail succs)))
               (if se
                   (for-each
                    (lambda (hdr)
                      (if (and (assq hdr idoms) (assq tail idoms)
                               (braun-dominates? idoms hdr tail))
                          (let ((he (assq hdr (car back-edges-box))))
                            (if he
                                (if (not (memq tail (cdr he)))
                                    (set-cdr! he (append (cdr he) (list tail))))
                                (set-car! back-edges-box (cons (list hdr tail) (car back-edges-box)))))))
                    (cdr se)))))
           order)
          ;; 2. Build natural loop body for each header
          (let* ((raw-loops
                  (map
                   (lambda (he)
                     (let* ((hdr (car he))
                            (latches (cdr he))
                            (body
                             (let bfs ((wl (filter (lambda (t) (not (eq? t hdr))) latches))
                                       (bset (list hdr)))
                               (if (null? wl)
                                   (filter (lambda (lbl) (memq lbl bset)) order)
                                   (let ((u (car wl)))
                                     (if (memq u bset)
                                         (bfs (cdr wl) bset)
                                         (let* ((ps (let ((pe (assq u preds))) (if pe (cdr pe) '())))
                                                (new-wl (append ps (cdr wl))))
                                           (bfs new-wl (cons u bset))))))))
                            (reducible?
                             (let chk ((bs body))
                               (or (null? bs)
                                   (let ((b (car bs)))
                                     (and (or (eq? b hdr)
                                              (let ((ps (let ((pe (assq b preds))) (if pe (cdr pe) '()))))
                                                (let pchk ((xs ps))
                                                  (or (null? xs)
                                                      (and (memq (car xs) body) (pchk (cdr xs)))))))
                                          (chk (cdr bs)))))))
                            (outside-preds
                             (filter (lambda (p) (not (memq p body)))
                                     (let ((pe (assq hdr preds))) (if pe (cdr pe) '()))))
                            (exits
                             (let eloop ((bs body) (acc '()))
                               (if (null? bs)
                                   (reverse acc)
                                   (let* ((b (car bs))
                                          (se (assq b succs))
                                          (bsuccs (if se (cdr se) '())))
                                     (eloop (cdr bs)
                                            (let sloop ((ss bsuccs) (a2 acc))
                                              (if (null? ss)
                                                  a2
                                                  (if (memq (car ss) body)
                                                      (sloop (cdr ss) a2)
                                                      (sloop (cdr ss) (cons (cons b (car ss)) a2))))))))))
                            (preheader
                             (if (and (= (length outside-preds) 1)
                                      (let* ((op (car outside-preds))
                                             (ose (assq op succs)))
                                        (and ose (= (length (cdr ose)) 1)
                                             (eq? (cadr ose) hdr))))
                                 (car outside-preds)
                                 #f)))
                       (list (cons 'header hdr)
                             (cons 'latches latches)
                             (cons 'body body)
                             (cons 'outside-preds outside-preds)
                             (cons 'exits exits)
                             (cons 'reducible? reducible?)
                             (cons 'preheader preheader))))
                   (reverse (car back-edges-box))))
                 ;; 3. Compute nesting depth (number of strict enclosing loops + 1)
                 (with-depth
                  (map
                   (lambda (lp)
                     (let* ((hdr (cdr (assq 'header lp)))
                            (bset (cdr (assq 'body lp)))
                            (depth
                             (+ 1
                                (let dloop ((others raw-loops) (d 0))
                                  (if (null? others)
                                      d
                                      (let* ((o (car others))
                                             (oh (cdr (assq 'header o)))
                                             (ob (cdr (assq 'body o))))
                                        (dloop (cdr others)
                                               (if (and (not (eq? oh hdr))
                                                        (memq hdr ob)
                                                        (<= (length bset) (length ob)))
                                                   (+ d 1)
                                                   d))))))))
                       (cons (cons 'depth depth) lp)))
                   raw-loops)))
            ;; 4. Sort innermost-first (descending depth, then reverse order index)
            (let sloop ((xs with-depth) (sorted '()))
              (if (null? xs)
                  sorted
                  (let* ((cur (car xs))
                         (cd (cdr (assq 'depth cur)))
                         (ch (braun-block-rpo-index order (cdr (assq 'header cur)))))
                    (let ins ((ys sorted) (hd '()))
                      (if (null? ys)
                          (sloop (cdr xs) (reverse (cons cur hd)))
                          (let* ((yd (cdr (assq 'depth (car ys))))
                                 (yh (braun-block-rpo-index order (cdr (assq 'header (car ys))))))
                            (if (or (> cd yd) (and (= cd yd) (> ch yh)))
                                (sloop (cdr xs) (append (reverse hd) (cons cur ys)))
                                (ins (cdr ys) (cons (car ys) hd))))))))))))))

(define (pm-compute-loop-info ast)
  (cond
    ((%mir-block-list? ast) (braun-detect-natural-loops ast))
    ((and (pair? ast) (assq 'order ast) (assq 'preds ast))
     (braun-detect-natural-loops ast))
    ((and (pair? ast) (eq? (car ast) '%lir-program))
     (let ((fns-c (assq '%lir-functions (cdr ast)))
           (main-c (assq '%lir-main (cdr ast))))
       (let ((acc-box (cons '() '())))
         (if fns-c
             (for-each
              (lambda (fn)
                (let ((bc (assq 'body (cddr fn))))
                  (if (and bc (%mir-block-list? (cdr bc)))
                      (set-car! acc-box (cons (cons (cadr fn) (braun-detect-natural-loops (cdr bc))) (car acc-box))))))
              (cdr fns-c)))
         (if (and main-c (assq 'body (cdr main-c)) (%mir-block-list? (cdr (assq 'body (cdr main-c)))))
             (set-car! acc-box (cons (cons 'main (braun-detect-natural-loops (cdr (assq 'body (cdr main-c))))) (car acc-box))))
         (reverse (car acc-box)))))
    ((and (pair? ast) (memq (car ast) '(%lir-function %lir-main)))
     (let ((bc (assq 'body (cdr ast))))
       (if (and bc (%mir-block-list? (cdr bc)))
           (braun-detect-natural-loops (cdr bc))
           '())))
    (else '())))

;;; -----------------------------------------------------------------------
;;; L_mir_ssa Structural Def/Use Inspector & Rewriter
;;; -----------------------------------------------------------------------

(define (%mir-inst-def-and-uses inst)
  ;; Returns (def-id use-ids write-only? pure-non-trap? is-load? is-side-effect?)
  (if (not (pair? inst))
      (list #f '() #f #f #f #t)
      (let ((op (car inst))
            (len (length inst)))
        (case op
          ((%mov %set-boolean %fmov %sitofp %uitofp %fptosi %fptoui)
           (let ((d (and (>= len 2) (%mir-vreg-id (list-ref inst 1))))
                 (u (and (>= len 3) (%mir-vreg-id (list-ref inst 2)))))
             (list d (if u (list u) '()) #t #t #f (not d))))
          ((%global-addr %global-ref %code-ref %str-ref)
           (let ((d (and (>= len 2) (%mir-vreg-id (list-ref inst 1)))))
             (list d '() #t #t #f (not d))))
          ((%trunc %zext %sext %fneg %fpext %fptrunc)
           (let ((d (and (>= len 3) (%mir-vreg-id (list-ref inst 2))))
                 (u (and (>= len 4) (%mir-vreg-id (list-ref inst 3)))))
             (list d (if u (list u) '()) #t #t #f (not d))))
          ((%load %load-byte-zx)
           (let ((d (and (>= len 2) (%mir-vreg-id (list-ref inst 1))))
                 (b (and (>= len 3) (%mir-vreg-id (list-ref inst 2)))))
             (list d (if b (list b) '()) #t #f #t (not d))))
          ((%load-typed)
           (let ((d (and (>= len 3) (%mir-vreg-id (list-ref inst 2))))
                 (b (and (>= len 4) (%mir-vreg-id (list-ref inst 3)))))
             (list d (if b (list b) '()) #t #f #t (not d))))
          ((%add %raw-add %sub %raw-sub %imul %raw-mul %bit-and %bit-or %bit-xor %shl %sar %fadd %fsub %fmul)
           (let ((d (and (>= len 2) (%mir-vreg-id (list-ref inst 1))))
                 (u (and (>= len 3) (%mir-vreg-id (list-ref inst 2)))))
             (let ((uses (append (if d (list d) '()) (if u (list u) '()))))
               (list d uses #f #t #f (not d)))))
          ((%shr)
           (if (>= len 4)
               (let ((d (%mir-vreg-id (list-ref inst 1)))
                     (u1 (%mir-vreg-id (list-ref inst 2)))
                     (u2 (%mir-vreg-id (list-ref inst 3))))
                 (list d (append (if u1 (list u1) '()) (if u2 (list u2) '())) #t #t #f (not d)))
               (let ((d (and (>= len 2) (%mir-vreg-id (list-ref inst 1))))
                     (u (and (>= len 3) (%mir-vreg-id (list-ref inst 2)))))
                 (list d (append (if d (list d) '()) (if u (list u) '())) #f #t #f (not d)))))
          ((%fdiv)
           (let ((d (and (>= len 2) (%mir-vreg-id (list-ref inst 1))))
                 (u (and (>= len 3) (%mir-vreg-id (list-ref inst 2)))))
             (list d (append (if d (list d) '()) (if u (list u) '())) #f #f #f (not d))))
          ((%neg %inc %not)
           (let ((d (and (>= len 2) (%mir-vreg-id (list-ref inst 1)))))
             (list d (if d (list d) '()) #f #t #f (not d))))
          ((%setb %setbe %seta %setae %fcmp-oeq %fcmp-une %fcmp-olt %fcmp-ole %fcmp-ogt %fcmp-oge)
           (let ((d (and (>= len 2) (%mir-vreg-id (list-ref inst 1))))
                 (us (let loop ((xs (if (>= len 3) (cddr inst) '())) (acc '()))
                       (if (null? xs) (reverse acc)
                           (let ((v (%mir-vreg-id (car xs))))
                             (loop (cdr xs) (if v (cons v acc) acc)))))))
             (list d us #t #t #f #t))) ;; reads condition flags unless paired; keep critical
          ((%jump %direct-jump)
           (list #f '() #f #f #f #t))
          ((%jump-if %jump-if-false)
           (let ((u (and (>= len 2) (%mir-vreg-id (list-ref inst 1)))))
             (list #f (if u (list u) '()) #f #f #f #t)))
          ((%switch)
           (let ((u (and (>= len 2) (%mir-vreg-id (list-ref inst 1)))))
             (list #f (if u (list u) '()) #f #f #f #t)))
          ((%return)
           (let ((u (and (>= len 2) (%mir-vreg-id (list-ref inst 1)))))
             (list #f (if u (list u) '()) #f #f #f #t)))
          (else
           (let ((us-box (cons '() '())))
             (letrec ((scan (lambda (t)
                              (cond
                                ((%mir-vreg-id t)
                                 => (lambda (v)
                                      (if (not (memq v (car us-box)))
                                          (set-car! us-box (cons v (car us-box))))))
                                ((pair? t)
                                 (if (not (memq (car t) '(%label %global-addr %code-ref %str-ref)))
                                     (begin
                                       (scan (car t))
                                       (scan (cdr t)))))))))
               (scan (cdr inst))
               (list #f (reverse (car us-box)) #f #f #f #t))))))))

(define (%mir-block-param-ids b)
  (let loop ((ps (caddr b)) (acc '()))
    (if (null? ps) (reverse acc)
        (let ((v (%mir-vreg-id (car ps))))
          (loop (cdr ps) (if v (cons v acc) acc))))))

(define (%mir-rewrite-term-edge term from-old-lbl new-lbl)
  ;; Rewrites terminator target edge matching from-old-lbl -> new-lbl (preserving args).
  (if (not (pair? term))
      term
      (case (car term)
        ((%jump %direct-jump)
         (if (eq? (cadr term) from-old-lbl)
             (cons (car term) (cons new-lbl (cddr term)))
             term))
        ((%jump-if)
         (let ((t-lbl (caddr term))
               (e-lbl (if (= (length term) 4) (cadddr term) (list-ref term 4))))
           (if (= (length term) 4)
               (list '%jump-if (cadr term)
                     (if (eq? t-lbl from-old-lbl) new-lbl t-lbl)
                     (if (eq? e-lbl from-old-lbl) new-lbl e-lbl))
               (list '%jump-if (cadr term)
                     (if (eq? t-lbl from-old-lbl) new-lbl t-lbl) (list-ref term 3)
                     (if (eq? e-lbl from-old-lbl) new-lbl e-lbl) (list-ref term 5)))))
        ((%jump-if-false %jump-cond)
         (if (eq? (caddr term) from-old-lbl)
             (cons (car term) (cons (cadr term) (cons new-lbl (cdddr term))))
             term))
        ((%jump-if-zero)
         (if (eq? (cadr term) from-old-lbl)
             (cons '%jump-if-zero (cons new-lbl (cddr term)))
             term))
        ((%switch)
         (let* ((def-lbl (caddr term))
                (new-def (if (eq? def-lbl from-old-lbl) new-lbl def-lbl))
                (has-dargs? (= (length term) 5))
                (raw-cases (if has-dargs? (list-ref term 4) (list-ref term 3)))
                (new-cases
                 (map (lambda (c)
                        (cond
                          ((not (pair? c)) c)
                          ((pair? (cdr c))
                           (if (eq? (cadr c) from-old-lbl)
                               (cons (car c) (cons new-lbl (cddr c)))
                               c))
                          (else
                           (if (eq? (cdr c) from-old-lbl)
                               (cons (car c) new-lbl)
                               c))))
                      raw-cases)))
           (if has-dargs?
               (list '%switch (cadr term) new-def (list-ref term 3) new-cases)
               (list '%switch (cadr term) new-def new-cases))))
        (else term))))

(define (%mir-term-args-to-target term target)
  (if (not (pair? term))
      '()
      (case (car term)
        ((%jump %direct-jump)
         (if (and (eq? (cadr term) target) (pair? (cddr term))) (caddr term) '()))
        ((%jump-if)
         (cond
           ((= (length term) 4) '())
           ((eq? (caddr term) target) (list-ref term 3))
           ((eq? (list-ref term 4) target) (list-ref term 5))
           (else '())))
        ((%jump-if-false)
         (if (and (eq? (caddr term) target) (pair? (cdddr term))) (cadddr term) '()))
        ((%switch)
         (let* ((has-dargs? (= (length term) 5))
                (def-lbl (caddr term)))
           (if (eq? def-lbl target)
               (if has-dargs? (list-ref term 3) '())
               (let loop ((cs (if has-dargs? (list-ref term 4) (list-ref term 3))))
                 (if (null? cs)
                     '()
                     (let ((c (car cs)))
                       (if (and (pair? c) (pair? (cdr c)) (eq? (cadr c) target) (pair? (cddr c)))
                           (caddr c)
                           (loop (cdr cs)))))))))
        (else '()))))

(define (%mir-extract-term-edges term next-lbl)
  ;; Returns list of (target-lbl . args-list)
  (if (not (pair? term))
      (if next-lbl (list (cons next-lbl '())) '())
      (case (car term)
        ((%jump %direct-jump)
         (list (cons (cadr term) (if (pair? (cddr term)) (caddr term) '()))))
        ((%jump-if)
         (if (= (length term) 4)
             (list (cons (caddr term) '()) (cons (cadddr term) '()))
             (list (cons (caddr term) (list-ref term 3))
                   (cons (list-ref term 4) (list-ref term 5)))))
        ((%jump-if-false)
         (let ((e (cons (caddr term) (if (pair? (cdddr term)) (cadddr term) '()))))
           (if next-lbl (list (cons next-lbl '()) e) (list e))))
        ((%jump-cond)
         (let ((e (cons (caddr term) '())))
           (if next-lbl (list (cons next-lbl '()) e) (list e))))
        ((%jump-if-zero)
         (let ((e (cons (cadr term) '())))
           (if next-lbl (list (cons next-lbl '()) e) (list e))))
        ((%switch)
         (let* ((has-dargs? (= (length term) 5))
                (d-edge (cons (caddr term) (if has-dargs? (list-ref term 3) '())))
                (cs (if has-dargs? (list-ref term 4) (list-ref term 3))))
           (cons d-edge
                 (map (lambda (c)
                        (cons (if (pair? (cdr c)) (cadr c) (cdr c))
                              (if (and (pair? (cdr c)) (pair? (cddr c))) (caddr c) '())))
                      cs))))
        ((%return %ret %raise %tail-call-closure) '())
        (else (if next-lbl (list (cons next-lbl '())) '())))))

;;; -----------------------------------------------------------------------
;;; Preheader Creation & Loop-Invariant Code Motion (LICM - Issue #976)
;;; -----------------------------------------------------------------------

(define (%mir-strip-edge-args-to-target term target)
  (if (not (pair? term))
      term
      (case (car term)
        ((%jump)
         (if (and (eq? (cadr term) target) (pair? (cddr term)))
             (list '%jump target '())
             term))
        ((%jump-if)
         (if (and (> (length term) 4) (or (eq? (caddr term) target) (eq? (list-ref term 4) target)))
             (list '%jump-if (cadr term)
                   (caddr term) (if (eq? (caddr term) target) '() (list-ref term 3))
                   (list-ref term 4) (if (eq? (list-ref term 4) target) '() (list-ref term 5)))
             term))
        ((%jump-if-false)
         (if (and (eq? (caddr term) target) (pair? (cdddr term)))
             (list '%jump-if-false (cadr term) target '())
             term))
        (else term))))

(define (braun-ensure-loop-preheader blocks loop-desc)
  ;; Ensures loop-desc has a dedicated preheader block in `blocks`.
  ;; Returns (preheader-lbl . new-blocks).
  (let* ((hdr (cdr (assq 'header loop-desc)))
         (existing-ph (cdr (assq 'preheader loop-desc)))
         (outside-preds (cdr (assq 'outside-preds loop-desc))))
    (cond
      ((or existing-ph (null? outside-preds))
       (cons existing-ph blocks))
      (else
       (let* ((ph-lbl (unique-label-sym (string-append ".L_pre_" (symbol->string hdr) "_")))
              (hdr-blk (let loop ((bs blocks)) (if (eq? (cadar bs) hdr) (car bs) (loop (cdr bs)))))
              (hdr-params (caddr hdr-blk))
              (multi-out? (pair? (cdr outside-preds))))
         (if (not multi-out?)
             ;; Single outside pred (e.g. conditional branch into header): forward its args through preheader
             (let* ((op-lbl (car outside-preds))
                    (op-blk (let loop ((bs blocks)) (if (eq? (cadar bs) op-lbl) (car bs) (loop (cdr bs)))))
                    (op-last (%mir-block-last-inst (cdddr op-blk)))
                    (out-args (%mir-term-args-to-target op-last hdr))
                    (ph-block (list '%block ph-lbl '()
                                    (if (and (null? hdr-params) (null? out-args))
                                        (list '%jump hdr '())
                                        (list '%jump hdr out-args))))
                    (rewritten
                     (let rloop ((bs blocks) (acc '()))
                       (if (null? bs)
                           (reverse acc)
                           (let ((b (car bs)))
                             (cond
                               ((eq? (cadr b) hdr)
                                (rloop (cdr bs) (cons b (cons ph-block acc))))
                               ((eq? (cadr b) op-lbl)
                                (let* ((insts (cdddr b))
                                       (last-i (%mir-block-last-inst insts)))
                                  (if (and (pair? last-i) (%mir-term-opcode? (car last-i)))
                                      (let* ((rew1 (%mir-strip-edge-args-to-target last-i hdr))
                                             (rew2 (%mir-rewrite-term-edge rew1 hdr ph-lbl))
                                             (new-insts (append (%mir-block-drop-last insts) (list rew2))))
                                        (rloop (cdr bs) (cons (cons '%block (cons (cadr b) (cons (caddr b) new-insts))) acc)))
                                      ;; Implicit fallthrough to header -> append %jump ph-lbl?
                                      ;; Note: since ph-block is placed RIGHT BEFORE hdr, fallthrough automatically lands in ph-block!
                                      (rloop (cdr bs) (cons b acc)))))
                               (else
                                (rloop (cdr bs) (cons b acc)))))))))
               (cons ph-lbl rewritten))
             ;; Multiple outside preds: create fresh preheader params forwarding to header, keeping outside edges routed to ph-lbl
             (let* ((ph-params (map (lambda (p) (let ((v (%mir-vreg-id p))) (if v (unique-label-sym "ph_") p))) hdr-params))
                    (ph-args (map (lambda (p) (let ((v (%mir-vreg-id p))) (if v (list '%reg v) p))) ph-params))
                    (ph-block (list '%block ph-lbl ph-params
                                    (if (null? hdr-params)
                                        (list '%jump hdr '())
                                        (list '%jump hdr ph-args))))
                    (rewritten
                     (let rloop ((bs blocks) (acc '()))
                       (if (null? bs)
                           (reverse acc)
                           (let ((b (car bs)))
                             (cond
                               ((eq? (cadr b) hdr)
                                (rloop (cdr bs) (cons b (cons ph-block acc))))
                               ((memq (cadr b) outside-preds)
                                (let* ((insts (cdddr b))
                                       (last-i (%mir-block-last-inst insts)))
                                  (if (and (pair? last-i) (%mir-term-opcode? (car last-i)))
                                      (let* ((rew (%mir-rewrite-term-edge last-i hdr ph-lbl))
                                             (new-insts (append (%mir-block-drop-last insts) (list rew))))
                                        (rloop (cdr bs) (cons (cons '%block (cons (cadr b) (cons (caddr b) new-insts))) acc)))
                                      ;; Implicit fallthrough into ph-block inserted immediately before hdr
                                      (rloop (cdr bs) (cons b acc)))))
                               (else
                                (rloop (cdr bs) (cons b acc)))))))))
               (cons ph-lbl rewritten))))))))

(define (%mir-licm-append-to-block blocks lbl hoisted-insts)
  (if (null? hoisted-insts)
      blocks
      (map (lambda (b)
             (if (not (eq? (cadr b) lbl))
                 b
                 (let* ((insts (cdddr b))
                        (last-i (%mir-block-last-inst insts)))
                   (if (and (pair? last-i) (%mir-term-opcode? (car last-i)))
                       (cons '%block (cons (cadr b) (cons (caddr b)
                                                          (append (%mir-block-drop-last insts)
                                                                  (append hoisted-insts (list last-i))))))
                       (cons '%block (cons (cadr b) (cons (caddr b)
                                                          (append insts hoisted-insts))))))))
           blocks)))

(define (%mir-licm-hoist-loop blocks loop-desc)
  (let* ((hdr (cdr (assq 'header loop-desc)))
         (body (cdr (assq 'body loop-desc)))
         (reducible? (cdr (assq 'reducible? loop-desc)))
         (outside-preds (cdr (assq 'outside-preds loop-desc))))
    (if (or (not reducible?) (null? outside-preds))
        blocks
        (let* ((ph-res (braun-ensure-loop-preheader blocks loop-desc))
               (ph-lbl (car ph-res))
               (blks1 (cdr ph-res)))
          (if (not ph-lbl)
              blocks
              ;; Collect def-counts and mod-ref info inside `body`
              (let* ((def-counts-box (cons '() '()))
                     (use-before-def-box (cons '() '()))
                     (seen-def-box (cons '() '()))
                     (has-mem-writes-box (cons #f '())))
                (for-each
                 (lambda (lbl)
                   (let* ((b (assq lbl (map (lambda (x) (cons (cadr x) x)) blks1)))
                          (bnode (cdr b)))
                     (for-each
                      (lambda (pid)
                        (let ((e (assq pid (car def-counts-box))))
                          (if e (set-cdr! e (+ (cdr e) 1))
                              (set-car! def-counts-box (cons (cons pid 1) (car def-counts-box)))))
                        (if (not (memq pid (car seen-def-box)))
                            (set-car! seen-def-box (cons pid (car seen-def-box)))))
                      (%mir-block-param-ids bnode))
                     (for-each
                      (lambda (inst)
                        (let* ((rw (%mir-inst-def-and-uses inst))
                               (d (list-ref rw 0))
                               (us (list-ref rw 1))
                               (wo? (list-ref rw 2)))
                          (if (and (pair? inst)
                                   (memq (car inst)
                                         '(%store %store-byte %store-typed %global-set!
                                           %direct-call %c-call %call-foreign %call-indirect %call-closure
                                           %syscall %atomic-cas! %inline-asm %alloc %managed-alloc
                                           %alloc-stack %managed-alloc-stack %store-values-buf
                                           %dispatch-consumer %push %pop)))
                              (set-car! has-mem-writes-box #t))
                          (for-each
                           (lambda (u)
                             (if (and (not (memq u (car seen-def-box)))
                                      (not (memq u (car use-before-def-box))))
                                 (set-car! use-before-def-box (cons u (car use-before-def-box)))))
                           us)
                          (if d
                              (begin
                                (let ((e (assq d (car def-counts-box))))
                                  (if e (set-cdr! e (+ (cdr e) 1))
                                      (set-car! def-counts-box (cons (cons d 1) (car def-counts-box)))))
                                (if (not (memq d (car seen-def-box)))
                                    (set-car! seen-def-box (cons d (car seen-def-box))))))))
                      (cdddr bnode))))
                 body)
                ;; Iterate fixed-point picking invariant hoistable instructions in `body`
                (let* ((def-counts (car def-counts-box))
                       (use-before-def (car use-before-def-box))
                       (has-writes? (car has-mem-writes-box))
                       ;; Track variables originally defined in the loop that remain unhoisted
                       (remaining-defs-box
                        (cons (map (lambda (e) (car e)) def-counts) '()))
                       (hoisted-insts-box (cons '() '()))
                       (removed-tags-box (cons '() '())))
                  (let fix ()
                    (let ((any-new-box (cons #f '())))
                      (for-each
                       (lambda (lbl)
                         (let* ((bnode (let loop ((bs blks1)) (if (eq? (cadar bs) lbl) (car bs) (loop (cdr bs))))))
                           (let iloop ((is (cdddr bnode)) (idx 0))
                             (if (pair? is)
                                 (let* ((inst (car is))
                                        (tag (cons lbl idx)))
                                   (if (not (member tag (car removed-tags-box)))
                                       (let* ((rw (%mir-inst-def-and-uses inst))
                                              (d (list-ref rw 0))
                                              (us (list-ref rw 1))
                                              (wo? (list-ref rw 2))
                                              (pure? (list-ref rw 3))
                                              (is-ld? (list-ref rw 4))
                                              (side? (list-ref rw 5))
                                              (dc (if d (let ((e (assq d def-counts))) (if e (cdr e) 0)) 0)))
                                         (if (and d
                                                  (= dc 1)
                                                  wo?
                                                  (not side?)
                                                  (not (memq d use-before-def))
                                                  (or pure?
                                                      ;; Guarantee-to-execute load in header with zero loop stores/calls (THREAT-976-1 & -2)
                                                      (and is-ld? (not has-writes?) (eq? lbl hdr)))
                                                  (let uchk ((xs us))
                                                    (or (null? xs)
                                                        (and (not (memq (car xs) (car remaining-defs-box)))
                                                             (uchk (cdr xs))))))
                                             (begin
                                               (set-car! removed-tags-box (cons tag (car removed-tags-box)))
                                               (set-car! hoisted-insts-box (cons inst (car hoisted-insts-box)))
                                               (set-car! remaining-defs-box
                                                         (filter (lambda (x) (not (eq? x d))) (car remaining-defs-box)))
                                               (set-car! any-new-box #t)))))
                                   (iloop (cdr is) (+ idx 1)))))))
                       body)
                      (if (car any-new-box) (fix))))
                  (let ((hoisted (reverse (car hoisted-insts-box)))
                        (rem-tags (car removed-tags-box)))
                    (if (null? hoisted)
                        blocks
                        (let* ((stripped
                                (map (lambda (b)
                                       (if (not (memq (cadr b) body))
                                           b
                                           (let* ((lbl (cadr b))
                                                  (new-insts
                                                   (let flt ((xs (cdddr b)) (idx 0) (acc '()))
                                                     (if (null? xs)
                                                         (reverse acc)
                                                         (flt (cdr xs) (+ idx 1)
                                                              (if (member (cons lbl idx) rem-tags)
                                                                  acc
                                                                  (cons (car xs) acc)))))))
                                             (cons '%block (cons lbl (cons (caddr b) new-insts))))))
                                     blks1)))
                          (%mir-licm-append-to-block stripped ph-lbl hoisted)))))))))))

(define (braun-ssa-licm-blocks blocks)
  (if (not (%mir-block-list? blocks))
      blocks
      (let loop ((cur blocks) (iter 0))
        (if (>= iter 8)
            cur
            (let ((loops (braun-detect-natural-loops cur)))
              (if (null? loops)
                  cur
                  (let apply-ls ((ls loops) (b cur) (changed? #f))
                    (if (null? ls)
                        cur
                        (let ((nxt (%mir-licm-hoist-loop b (car ls))))
                          (if (not (eq? nxt b))
                              ;; Recompute loop tree after structural preheader insertion / hoisting
                              (loop nxt (+ iter 1))
                              (apply-ls (cdr ls) b changed?)))))))))))

(define (mir-ssa-licm-optimize ir)
  (%mir-transform-fn-blocks ir braun-ssa-licm-blocks))

(define (braun-ssa-licm ir)
  (mir-ssa-licm-optimize ir))

;;; -----------------------------------------------------------------------
;;; Sparse Conditional Constant Propagation (SCCP - Issue #973)
;;; -----------------------------------------------------------------------

(define (%mir-s64-norm n)
  (let ((m (modulo n 18446744073709551616)))
    (if (>= m 9223372036854775808)
        (- m 18446744073709551616)
        m)))

(define (%mir-lat-join a b)
  (cond
    ((eq? a 'top) b)
    ((eq? b 'top) a)
    ((eq? a 'bottom) 'bottom)
    ((eq? b 'bottom) 'bottom)
    ((and (pair? a) (pair? b) (eq? (car a) 'const) (eq? (car b) 'const))
     (if (= (cdr a) (cdr b)) a 'bottom))
    (else 'bottom)))

(define (%mir-lat-eval-opnd opnd env)
  (cond
    ((integer? opnd) (cons 'const opnd))
    ((eq? opnd #f) (cons 'const 47))
    ((%mir-vreg-id opnd)
     => (lambda (v)
          (let ((e (assq v env)))
            (if e (cdr e) 'top))))
    (else 'bottom)))

(define (%mir-sccp-eval-inst inst env)
  ;; Returns (def-id . new-lat) or #f
  (if (not (pair? inst))
      #f
      (let ((op (car inst))
            (len (length inst)))
        (case op
          ((%mov)
           (let ((d (and (>= len 2) (%mir-vreg-id (list-ref inst 1)))))
             (and d (cons d (%mir-lat-eval-opnd (list-ref inst 2) env)))))
          ((%neg %inc %not)
           (let* ((d (and (>= len 2) (%mir-vreg-id (list-ref inst 1))))
                  (l (and d (%mir-lat-eval-opnd (list-ref inst 1) env))))
             (and d
                  (cons d
                        (cond
                          ((and (pair? l) (eq? (car l) 'const))
                           (let ((ev (lir-semantics-eval-pure op (list (cdr l)) #t)))
                             (if (and ev (lir-concrete-val? ev))
                                 (cons 'const ev)
                                 'bottom)))
                          ((eq? l 'top) 'top)
                          (else 'bottom))))))
          ((%add %raw-add %sub %raw-sub %imul %raw-mul %bit-and %bit-or %bit-xor %shl %shr %sar)
           (if (and (eq? op '%shr) (= len 4))
               (let* ((d (%mir-vreg-id (list-ref inst 1)))
                      (l1 (and d (%mir-lat-eval-opnd (list-ref inst 2) env)))
                      (l2 (and d (%mir-lat-eval-opnd (list-ref inst 3) env))))
                 (and d
                      (cons d
                            (cond
                              ((or (eq? l1 'bottom) (eq? l2 'bottom)) 'bottom)
                              ((or (eq? l1 'top) (eq? l2 'top)) 'top)
                              (else
                               (let ((ev (lir-semantics-eval-pure op (list (cdr l1) (cdr l2)) #t)))
                                 (if (and ev (lir-concrete-val? ev))
                                     (cons 'const ev)
                                     'bottom)))))))
               (let* ((d (and (>= len 3) (%mir-vreg-id (list-ref inst 1))))
                      (l1 (and d (%mir-lat-eval-opnd (list-ref inst 1) env)))
                      (l2 (and d (%mir-lat-eval-opnd (list-ref inst 2) env))))
                 (and d
                      (cons d
                            (cond
                              ((or (eq? l1 'bottom) (eq? l2 'bottom)) 'bottom)
                              ((or (eq? l1 'top) (eq? l2 'top)) 'top)
                              (else
                               (let ((ev (lir-semantics-eval-pure op (list (cdr l1) (cdr l2)) #t)))
                                 (if (and ev (lir-concrete-val? ev))
                                     (cons 'const ev)
                                     'bottom)))))))))
          ((%sext %zext %trunc)
           (let* ((d (and (>= len 4) (%mir-vreg-id (list-ref inst 2))))
                  (mty (and d (list-ref inst 1)))
                  (l (and d (%mir-lat-eval-opnd (list-ref inst 3) env))))
             (and d
                  (cons d
                        (if (and (pair? l) (eq? (car l) 'const))
                            (let ((ev (lir-semantics-eval-pure op (list mty (cdr l)) #t)))
                              (if (and ev (lir-concrete-val? ev))
                                  (cons 'const ev)
                                  'bottom))
                            (if (eq? l 'top) 'top 'bottom))))))
          ((%idiv %udiv %urem)
           ;; THREAT-973-1: Never speculate on division by 0 or INT64_MIN / -1
           (let ((d (and (>= len 2) (%mir-vreg-id (list-ref inst 1)))))
             (and d (cons d 'bottom))))
          (else
           (let* ((rw (%mir-inst-def-and-uses inst))
                  (d (car rw)))
             (and d (cons d 'bottom))))))))

(define (braun-ssa-sccp-blocks blocks)
  (if (or (not (%mir-block-list? blocks)) (null? blocks))
      blocks
      (let* ((entry-lbl (cadar blocks))
             ;; Count defs of each vreg across whole function to know single-def globals
             (order (map cadr blocks))
             (exec-blks-box (cons (list entry-lbl) '()))
             ;; Per-block incoming lattice map: ((lbl . ((param . lat) ...)) ...)
             (param-lat-box
              (cons (map (lambda (b)
                           (let ((lbl (cadr b))
                                 (ps (%mir-block-param-ids b)))
                             (cons lbl
                                   (map (lambda (p) (cons p (if (eq? lbl entry-lbl) 'bottom 'top))) ps))))
                         blocks)
                    '()))
             ;; Outgoing environment snapshot per block (for rewrite)
             (blk-env-box (cons '() '()))
             (term-const-box (cons '() '())))
        ;; Fixed-point iteration over reachable blocks (bounded)
        (let fix ((iter 0))
          (if (< iter 32)
              (let ((chg-box (cons #f '())))
                (let bloop ((bs blocks))
                  (if (pair? bs)
                      (let* ((bnode (car bs))
                             (nxt-node (and (pair? (cdr bs)) (cadr bs)))
                             (lbl (cadr bnode))
                             (nxt-lbl (and nxt-node (cadr nxt-node))))
                        (if (memq lbl (car exec-blks-box))
                            (let* ((pin (let ((e (assq lbl (car param-lat-box)))) (if e (cdr e) '())))
                                   (env0 (map (lambda (x) (cons (car x) (cdr x))) pin))
                                   (env-out
                                    (let iloop ((is (cdddr bnode)) (env env0))
                                      (if (null? is)
                                          env
                                          (let* ((inst (car is))
                                                 (ev (%mir-sccp-eval-inst inst env)))
                                            (if ev
                                                (let ((k (assq (car ev) env)))
                                                  (iloop (cdr is)
                                                         (if k
                                                             (map (lambda (p)
                                                                    (if (eq? (car p) (car ev)) ev p))
                                                                  env)
                                                             (cons ev env))))
                                                (iloop (cdr is) env))))))
                                   (last-i (%mir-block-last-inst (cdddr bnode))))
                              (let ((be (assq lbl (car blk-env-box))))
                                (if be (set-cdr! be env-out)
                                    (set-car! blk-env-box (cons (cons lbl env-out) (car blk-env-box)))))
                              (let* ((raw-edges (%mir-extract-term-edges last-i nxt-lbl))
                                     (edges
                                      (cond
                                        ((and (pair? last-i) (memq (car last-i) '(%jump-if %jump-if-false)))
                                         (let ((clat (%mir-lat-eval-opnd (cadr last-i) env-out)))
                                           (cond
                                             ((and (pair? clat) (eq? (car clat) 'const))
                                              (let* ((is-false? (= (cdr clat) 47))
                                                     (chosen
                                                      (cond
                                                        ((eq? (car last-i) '%jump-if)
                                                         (if is-false? (list (cadr raw-edges)) (list (car raw-edges))))
                                                        ((eq? (car last-i) '%jump-if-false)
                                                         (if is-false?
                                                             (let ((hit (assq (caddr last-i) raw-edges)))
                                                               (list (or hit (cons (caddr last-i) '()))))
                                                             (if nxt-lbl (list (cons nxt-lbl '())) '())))
                                                        (else raw-edges))))
                                                (if (pair? chosen)
                                                    (let ((te (assq lbl (car term-const-box))))
                                                      (if te (set-cdr! te (cons is-false? (caar chosen)))
                                                          (set-car! term-const-box (cons (cons lbl (cons is-false? (caar chosen))) (car term-const-box))))))
                                                chosen))
                                             ((eq? clat 'top) '())
                                             (else raw-edges))))
                                        ((and (pair? last-i) (eq? (car last-i) '%switch))
                                         (let ((vlat (%mir-lat-eval-opnd (cadr last-i) env-out)))
                                           (cond
                                             ((and (pair? vlat) (eq? (car vlat) 'const))
                                              (let* ((v (cdr vlat))
                                                     (has-da? (= (length last-i) 5))
                                                     (cs (if has-da? (list-ref last-i 4) (list-ref last-i 3)))
                                                     (hit (let cloop ((xs cs))
                                                            (and (pair? xs)
                                                                 (if (eqv? (caar xs) v) (car xs) (cloop (cdr xs))))))
                                                     (tgt (if hit
                                                              (if (pair? (cdar hit)) (cadar hit) (cdar hit))
                                                              (caddr last-i)))
                                                     (e (let eloop ((es raw-edges))
                                                          (if (null? es) (cons tgt '())
                                                              (if (eq? (caar es) tgt) (car es) (eloop (cdr es)))))))
                                                (let ((te (assq lbl (car term-const-box))))
                                                  (if te (set-cdr! te (cons 'switch e))
                                                      (set-car! term-const-box (cons (cons lbl (cons 'switch e)) (car term-const-box)))))
                                                (list e)))
                                             ((eq? vlat 'top) '())
                                             (else raw-edges))))
                                        (else raw-edges))))
                                (for-each
                                 (lambda (edge)
                                   (let ((tgt (car edge))
                                         (args (cdr edge)))
                                     (if (memq tgt order)
                                         (begin
                                           (if (not (memq tgt (car exec-blks-box)))
                                               (begin
                                                 (set-car! exec-blks-box (cons tgt (car exec-blks-box)))
                                                 (set-car! chg-box #t)))
                                           (let ((pe (assq tgt (car param-lat-box))))
                                             (if pe
                                                 (let ploop ((ps (cdr pe)) (as args))
                                                   (if (and (pair? ps) (pair? as))
                                                       (let* ((pcell (car ps))
                                                              (alat (%mir-lat-eval-opnd (car as) env-out))
                                                              (joined (%mir-lat-join (cdr pcell) alat)))
                                                         (if (not (equal? joined (cdr pcell)))
                                                             (begin
                                                               (set-cdr! pcell joined)
                                                               (set-car! chg-box #t)))
                                                         (ploop (cdr ps) (cdr as)))))))))))
                                 edges))))
                        (bloop (cdr bs)))))
                (if (car chg-box) (fix (+ iter 1))))))
        ;; Rewrite blocks: filter dead unreachable blocks, fold constant defs & folded branches
        (let* ((exec-blks (car exec-blks-box))
               (new-blocks
                (let rloop ((bs blocks) (acc '()))
                  (if (null? bs)
                      (reverse acc)
                      (let* ((bnode (car bs))
                             (lbl (cadr bnode)))
                        (if (not (memq lbl exec-blks))
                            (rloop (cdr bs) acc)
                            (let* ((pin (let ((e (assq lbl (car param-lat-box)))) (if e (cdr e) '())))
                                   (init-env (map (lambda (x) (cons (car x) (cdr x))) pin))
                                   (last-i (%mir-block-last-inst (cdddr bnode)))
                                   (tce (assq lbl (car term-const-box)))
                                   (rewritten-insts
                                    (let rw-loop ((is (cdddr bnode)) (cenv init-env) (iacc '()))
                                      (if (null? is)
                                          (reverse iacc)
                                          (let* ((inst (car is))
                                                 (op (and (pair? inst) (car inst))))
                                            (cond
                                              ((and (memq op '(%jump-if %jump-if-false %switch))
                                                    (eq? inst last-i)
                                                    tce)
                                               (let ((folded
                                                      (cond
                                                        ((eq? (cadr tce) 'switch)
                                                         (let ((edge (cddr tce)))
                                                           (list '%jump (car edge) (cdr edge))))
                                                        ((eq? op '%jump-if)
                                                         (let* ((is-f? (cadr tce))
                                                                (tgt (if is-f?
                                                                         (if (= (length inst) 4) (cadddr inst) (list-ref inst 4))
                                                                         (caddr inst)))
                                                                (args (%mir-term-args-to-target inst tgt)))
                                                           (list '%jump tgt args)))
                                                        ((eq? op '%jump-if-false)
                                                         (let ((is-f? (cadr tce)))
                                                           (if is-f?
                                                               (list '%jump (caddr inst) (if (pair? (cdddr inst)) (cadddr inst) '()))
                                                               (let ((nxt-b (let nloop ((xs (cdr bs)))
                                                                              (and (pair? xs)
                                                                                   (if (memq (cadar xs) exec-blks)
                                                                                       (cadar xs)
                                                                                       (nloop (cdr xs)))))))
                                                                 (if nxt-b (list '%jump nxt-b '()) inst)))))
                                                        (else inst))))
                                                 (rw-loop (cdr is) cenv (cons folded iacc))))
                                              (else
                                               (let* ((ev (%mir-sccp-eval-inst inst cenv))
                                                      (next-env
                                                       (if ev
                                                           (if (assq (car ev) cenv)
                                                               (map (lambda (p) (if (eq? (car p) (car ev)) ev p)) cenv)
                                                               (cons ev cenv))
                                                           cenv))
                                                      (new-inst
                                                       (if (and ev
                                                                (not (eq? op '%mov))
                                                                (pair? (cdr ev))
                                                                (eq? (car (cdr ev)) 'const))
                                                           (let* ((rw (%mir-inst-def-and-uses inst))
                                                                  (dst-opnd (if (memq op '(%trunc %zext %sext %fneg %fpext %fptrunc %load-typed))
                                                                                (list-ref inst 2)
                                                                                (list-ref inst 1))))
                                                             (if (and (not (list-ref rw 4)) (not (list-ref rw 5)))
                                                                 (list '%mov dst-opnd (cdr (cdr ev)))
                                                                 inst))
                                                           inst)))
                                                 (rw-loop (cdr is) next-env (cons new-inst iacc))))))))))
                              (rloop (cdr bs)
                                     (cons (cons '%block (cons lbl (cons (caddr bnode) rewritten-insts))) acc)))))))))
          (if (equal? new-blocks blocks) blocks new-blocks)))))

(define (mir-ssa-sccp-optimize ir)
  (%mir-transform-fn-blocks ir braun-ssa-sccp-blocks))

(define (braun-ssa-sccp ir)
  (mir-ssa-sccp-optimize ir))

;;; -----------------------------------------------------------------------
;;; Dominator-Scoped SSA Global Value Numbering (GVN - Issue #973)
;;; -----------------------------------------------------------------------

(define (%mir-opnd-key-str x)
  (cond
    ((symbol? x) (symbol->string x))
    ((number? x) (number->string x))
    ((pair? x) (string-append "(" (%mir-opnd-key-str (car x)) " " (%mir-opnd-key-str (cdr x)) ")"))
    ((null? x) "()")
    (else "?")))

(define (%mir-gvn-norm-commutative op a1 a2)
  (if (and (memq op '(%add %raw-add %imul %raw-mul %bit-and %bit-or %bit-xor))
           (string>? (%mir-opnd-key-str a1) (%mir-opnd-key-str a2)))
      (cons a2 a1)
      (cons a1 a2)))

(define (%mir-gvn-resolve-leader opnd leaders)
  (let ((v (%mir-vreg-id opnd)))
    (if v
        (let ((hit (assq v leaders)))
          (if hit (cdr hit) opnd))
        opnd)))

(define (%mir-gvn-count-defs blocks)
  (let ((counts-box (cons '() '())))
    (define (bump! v)
      (if v
          (let ((e (assq v (car counts-box))))
            (if e (set-cdr! e (+ (cdr e) 1))
                (set-car! counts-box (cons (cons v 1) (car counts-box)))))))
    (for-each
     (lambda (b)
       (for-each bump! (%mir-block-param-ids b))
       (for-each (lambda (inst) (bump! (car (%mir-inst-def-and-uses inst))))
                 (cdddr b)))
     blocks)
    (car counts-box)))

(define (%mir-gvn-is-single-def? v def-counts)
  (let ((e (and v (assq v def-counts))))
    (and e (= (cdr e) 1))))

(define (braun-ssa-gvn-blocks blocks)
  (if (or (not (%mir-block-list? blocks)) (null? blocks))
      blocks
      (let* ((graph (%mir-build-cfg-graph blocks))
             (order (list-ref graph 0))
             (idoms (list-ref graph 3))
             (def-counts (%mir-gvn-count-defs blocks))
             ;; Build dominator tree children list: ((parent child1 child2 ...) ...)
             (dom-children
              (let ((tbl (map (lambda (b) (cons b '())) order)))
                (for-each
                 (lambda (e)
                   (let ((child (car e)) (parent (cdr e)))
                     (if (and parent (not (eq? child parent)))
                         (let ((pe (assq parent tbl)))
                           (if pe (set-cdr! pe (append (cdr pe) (list child))))))))
                 idoms)
                tbl))
             (out-blocks-box (cons '() '()))
             (changed-box (cons #f '())))
        ;; Dominator-tree DFS preserving lexically scoped expr-table and leader-map
        (let dfs ((lbl (car order)) (expr-tbl '()) (leaders '()) (epoch 0))
          (let* ((bnode (let loop ((bs blocks)) (if (eq? (cadar bs) lbl) (car bs) (loop (cdr bs)))))
                 (new-insts-box (cons '() '())))
            (let iloop ((is (cdddr bnode)) (et expr-tbl) (ld leaders) (ep epoch) (acc '()))
              (if (null? is)
                  (begin
                    (set-car! out-blocks-box
                              (cons (cons lbl (cons '%block (cons lbl (cons (caddr bnode) (reverse acc)))))
                                    (car out-blocks-box)))
                    (let ((ce (assq lbl dom-children)))
                      (if ce
                          (for-each (lambda (child) (dfs child et ld ep)) (cdr ce)))))
                  (let* ((inst (car is))
                         (op (and (pair? inst) (car inst)))
                         (len (if (pair? inst) (length inst) 0)))
                    (cond
                      ;; Memory barriers, calls, stores advance memory epoch
                      ((and (pair? inst)
                            (memq op '(%store %store-byte %store-typed %global-set!
                                       %direct-call %c-call %call-foreign %call-indirect %call-closure
                                       %syscall %atomic-cas! %inline-asm %alloc %managed-alloc
                                       %store-values-buf %dispatch-consumer)))
                       (iloop (cdr is) et ld (+ ep 1) (cons inst acc)))
                      ;; Copy propagation (%mov dst src) for single-def dst -> leader
                      ((and (eq? op '%mov) (= len 3)
                            (%mir-vreg-id (list-ref inst 1))
                            (%mir-gvn-is-single-def? (%mir-vreg-id (list-ref inst 1)) def-counts))
                       (let* ((dv (%mir-vreg-id (list-ref inst 1)))
                              (src (list-ref inst 2))
                              (sv (%mir-vreg-id src))
                              (canon-src (if (and sv (assq sv ld)) (cdr (assq sv ld)) src))
                              (new-inst (if (equal? canon-src src) inst (list '%mov (list-ref inst 1) canon-src)))
                              (can-alias-src? (or (and (%mir-vreg-id canon-src) (%mir-gvn-is-single-def? (%mir-vreg-id canon-src) def-counts))
                                                  (integer? canon-src))))
                         (if (not (equal? new-inst inst)) (set-car! changed-box #t))
                         (iloop (cdr is) et
                                (if (and can-alias-src? (%mir-vreg-id canon-src))
                                    (cons (cons dv canon-src) ld)
                                    ld)
                                ep
                                (cons new-inst acc))))
                      ;; Pure 2-operand unary/cast/global-addr with single-def vreg destination
                      ((and (memq op '(%trunc %zext %sext %fneg %fpext %fptrunc %sitofp %uitofp %fptosi %fptoui %global-addr %code-ref %str-ref))
                            (let ((rw (%mir-inst-def-and-uses inst)))
                              (and (car rw) (%mir-gvn-is-single-def? (car rw) def-counts))))
                       (let* ((dv (car (%mir-inst-def-and-uses inst)))
                              (dst-opnd (if (memq op '(%trunc %zext %sext %fneg %fpext %fptrunc)) (list-ref inst 2) (list-ref inst 1)))
                              (key (cond
                                     ((memq op '(%global-addr %code-ref %str-ref))
                                      (list op (list-ref inst 2)))
                                     ((memq op '(%trunc %zext %sext %fneg %fpext %fptrunc))
                                      (list op (list-ref inst 1) (%mir-gvn-resolve-leader (list-ref inst 3) ld)))
                                     (else
                                      (list op (%mir-gvn-resolve-leader (list-ref inst 2) ld)))))
                              (hit (assoc key et)))
                         (if hit
                             (begin
                               (set-car! changed-box #t)
                               (iloop (cdr is) et (cons (cons dv (cdr hit)) ld) ep
                                      (cons (list '%mov dst-opnd (cdr hit)) acc)))
                             (iloop (cdr is) (cons (cons key dst-opnd) et) ld ep (cons inst acc)))))
                      ;; Pure same-epoch memory load (%load / %load-byte-zx / %load-typed) (THREAT-973-2)
                      ((and (memq op '(%load %load-byte-zx %load-typed))
                            (let ((rw (%mir-inst-def-and-uses inst)))
                              (and (car rw) (%mir-gvn-is-single-def? (car rw) def-counts))))
                       (let* ((rw (%mir-inst-def-and-uses inst))
                              (dv (car rw))
                              (dst-opnd (if (eq? op '%load-typed) (list-ref inst 2) (list-ref inst 1)))
                              (base (if (eq? op '%load-typed) (list-ref inst 3) (list-ref inst 2)))
                              (off  (if (eq? op '%load-typed) (list-ref inst 4) (list-ref inst 3)))
                              (cbase (%mir-gvn-resolve-leader base ld))
                              (key (list op (if (eq? op '%load-typed) (list-ref inst 1) 'i64) cbase off ep))
                              (hit (and (not (eq? cbase '%rsp)) (assoc key et))))
                         (if hit
                             (begin
                               (set-car! changed-box #t)
                               (iloop (cdr is) et (cons (cons dv (cdr hit)) ld) ep
                                      (cons (list '%mov dst-opnd (cdr hit)) acc)))
                             (iloop (cdr is)
                                    (if (eq? cbase '%rsp) et (cons (cons key dst-opnd) et))
                                    ld ep (cons inst acc)))))
                      ;; Binary 3/4-arg %shr (write-only dst)
                      ((and (eq? op '%shr) (= len 4)
                            (%mir-vreg-id (list-ref inst 1))
                            (%mir-gvn-is-single-def? (%mir-vreg-id (list-ref inst 1)) def-counts))
                       (let* ((dst-opnd (list-ref inst 1))
                              (dv (%mir-vreg-id dst-opnd))
                              (a1 (%mir-gvn-resolve-leader (list-ref inst 2) ld))
                              (a2 (%mir-gvn-resolve-leader (list-ref inst 3) ld))
                              (key (list '%shr a1 a2))
                              (hit (assoc key et)))
                         (if hit
                             (begin
                               (set-car! changed-box #t)
                               (iloop (cdr is) et (cons (cons dv (cdr hit)) ld) ep
                                      (cons (list '%mov dst-opnd (cdr hit)) acc)))
                             (iloop (cdr is) (cons (cons key dst-opnd) et) ld ep (cons inst acc)))))
                      ;; 2-address (%mov dst s1) followed immediately by (op dst s2) where def-count(dst) == 2
                      ((and (memq op '(%add %raw-add %sub %raw-sub %imul %raw-mul %bit-and %bit-or %bit-xor %shl %sar))
                            (= len 3)
                            (%mir-vreg-id (list-ref inst 1))
                            (let ((e (assq (%mir-vreg-id (list-ref inst 1)) def-counts)))
                              (and e (= (cdr e) 2)))
                            (pair? acc)
                            (pair? (car acc))
                            (eq? (caar acc) '%mov)
                            (= (length (car acc)) 3)
                            (eq? (%mir-vreg-id (cadar acc)) (%mir-vreg-id (list-ref inst 1))))
                       (let* ((dst-opnd (list-ref inst 1))
                              (s1 (%mir-gvn-resolve-leader (caddar acc) ld))
                              (s2 (%mir-gvn-resolve-leader (list-ref inst 2) ld))
                              (np (%mir-gvn-norm-commutative op s1 s2))
                              (key (list op (car np) (cdr np)))
                              (hit (assoc key et)))
                         (if hit
                             (begin
                               (set-car! changed-box #t)
                               (iloop (cdr is) et ld ep
                                      (cons (list '%mov dst-opnd (cdr hit)) acc)))
                             (iloop (cdr is) (cons (cons key dst-opnd) et) ld ep (cons inst acc)))))
                      (else
                       (iloop (cdr is) et ld ep (cons inst acc)))))))))
        (if (not (car changed-box))
            blocks
            (map (lambda (b)
                   (let ((hit (assq (cadr b) (car out-blocks-box))))
                     (if hit (cdr hit) b)))
                 blocks)))))

(define (mir-ssa-gvn-optimize ir)
  (%mir-transform-fn-blocks ir braun-ssa-gvn-blocks))

(define (braun-ssa-gvn ir)
  (mir-ssa-gvn-optimize ir))

;;; -----------------------------------------------------------------------
;;; Aggressive Dead Code Elimination (ADCE - Issue #973)
;;; -----------------------------------------------------------------------

(define (braun-ssa-adce-blocks blocks)
  (if (or (not (%mir-block-list? blocks)) (null? blocks))
      blocks
      (let* ((entry-lbl (cadar blocks))
             (num-blks (length blocks))
             ;; Collect defs of every vreg id: (vreg-id -> list of (blk-lbl . inst-idx))
             (def-sites-box (cons '() '()))
             ;; Collect block params: (blk-lbl -> (p_0 p_1 ...))
             (blk-params-map (map (lambda (b) (cons (cadr b) (caddr b))) blocks))
             (param-origin-box (cons '() '())) ;; (vreg-id -> (blk-lbl . param-idx))
             ;; Critical instruction tags: (blk-lbl . inst-idx)
             (live-insts-box (cons '() '()))
             (live-params-box (cons '() '())) ;; (blk-lbl . param-idx)
             (wl-vregs-box (cons '() '()))
             (seen-vregs-box (cons '() '())))
        (define (enqueue-vreg! v)
          (if (and v (not (memq v (car seen-vregs-box))))
              (begin
                (set-car! seen-vregs-box (cons v (car seen-vregs-box)))
                (set-car! wl-vregs-box (cons v (car wl-vregs-box))))))
        ;; 1. Index defs & seed critical instructions (THREAT-973-3)
        (for-each
         (lambda (bnode)
           (let ((lbl (cadr bnode))
                 (params (caddr bnode)))
             (let ploop ((ps params) (pi 0))
               (if (pair? ps)
                   (let ((pv (%mir-vreg-id (car ps))))
                     (if pv
                         (begin
                           (set-car! param-origin-box (cons (cons pv (cons lbl pi)) (car param-origin-box)))
                           (if (eq? lbl entry-lbl)
                               (begin
                                 (set-car! live-params-box (cons (cons lbl pi) (car live-params-box)))
                                 (enqueue-vreg! pv)))))
                     (ploop (cdr ps) (+ pi 1)))))
             (let iloop ((is (cdddr bnode)) (idx 0))
               (if (pair? is)
                   (let* ((inst (car is))
                          (rw (%mir-inst-def-and-uses inst))
                          (d (list-ref rw 0))
                          (us (list-ref rw 1))
                          (side? (list-ref rw 5))
                          (tag (cons lbl idx)))
                     (if d
                         (let ((de (assq d (car def-sites-box))))
                           (if de
                               (set-cdr! de (cons tag (cdr de)))
                               (set-car! def-sites-box (cons (list d tag) (car def-sites-box))))))
                     (if side?
                         (begin
                           (set-car! live-insts-box (cons tag (car live-insts-box)))
                           (for-each enqueue-vreg! us)))
                     (iloop (cdr is) (+ idx 1)))))))
         blocks)
        ;; Also seed operands of conditional branches / switch / return / jump args to entry or live params
        ;; Note: terminators have side? = #t EXCEPT (%jump ...) args are only needed if receiver param is live!
        ;; Re-scan terminators accurately: only enqueue terminator cond/val directly, not dead %jump args.
        ;; Because generic else clause in %mir-inst-def-and-uses scanned all vregs in terminators,
        ;; refine worklist by tracking only cond/val of terminators + lazy param-arg edges!
        (let* ((inst-map
                (let ml ((bs blocks) (acc '()))
                  (if (null? bs) acc
                      (let ((lbl (cadar bs)))
                        (ml (cdr bs)
                            (let il ((is (cdddar bs)) (idx 0) (a2 acc))
                              (if (null? is) a2
                                  (il (cdr is) (+ idx 1) (cons (cons (cons lbl idx) (car is)) a2)))))))))
               ;; Incoming edges list: (target-lbl . (args1 args2 ...))
               (in-edges-box (cons '() '())))
          (for-each
           (lambda (bnode)
             (let ((last-i (%mir-block-last-inst (cdddr bnode))))
               (for-each
                (lambda (e)
                  (let ((tlbl (car e)) (args (cdr e)))
                    (if (pair? args)
                        (let ((ee (assq tlbl (car in-edges-box))))
                          (if ee
                              (set-cdr! ee (cons args (cdr ee)))
                              (set-car! in-edges-box (cons (list tlbl args) (car in-edges-box))))))))
                (%mir-extract-term-edges last-i #f))))
           blocks)
          ;; Worklist closure over def-use & live block params
          (let wl-loop ()
            (if (pair? (car wl-vregs-box))
                (let ((v (caar wl-vregs-box)))
                  (set-car! wl-vregs-box (cdar wl-vregs-box))
                  ;; 1. Mark all defs of v live
                  (let ((de (assq v (car def-sites-box))))
                    (if de
                        (for-each
                         (lambda (tag)
                           (if (not (member tag (car live-insts-box)))
                               (let* ((inst (cdr (assoc tag inst-map)))
                                      (us (list-ref (%mir-inst-def-and-uses inst) 1)))
                                 (set-car! live-insts-box (cons tag (car live-insts-box)))
                                 (for-each enqueue-vreg! us))))
                         (cdr de))))
                  ;; 2. If v is a block parameter (lbl . pi), mark corresponding incoming jump args live
                  (let ((po (assq v (car param-origin-box))))
                    (if po
                        (let ((pblk (cadr po))
                              (pidx (cddr po)))
                          (if (not (member (cdr po) (car live-params-box)))
                              (set-car! live-params-box (cons (cdr po) (car live-params-box))))
                          (let ((ie (assq pblk (car in-edges-box))))
                            (if ie
                                (for-each
                                 (lambda (args)
                                   (if (< pidx (length args))
                                       (enqueue-vreg! (%mir-vreg-id (list-ref args pidx)))))
                                 (cdr ie)))))))
                  (wl-loop))))
          ;; Sweep: keep only live instructions, and prune dead non-entry block params & matching edge args
          (let* ((live-tags (car live-insts-box))
                 (live-ps (car live-params-box))
                 (filter-by-live-params
                  (lambda (target-lbl vals)
                    (let* ((pe (assq target-lbl blk-params-map))
                           (ps (if pe (cdr pe) '())))
                      (if (or (eq? target-lbl entry-lbl) (not (= (length ps) (length vals))))
                          vals
                          (let loop ((xs vals) (pi 0) (acc '()))
                            (if (null? xs)
                                (reverse acc)
                                (loop (cdr xs) (+ pi 1)
                                      (if (member (cons target-lbl pi) live-ps)
                                          (cons (car xs) acc)
                                          acc))))))))
                 (prune-term-args
                  (lambda (term)
                    (if (not (pair? term))
                        term
                        (case (car term)
                          ((%jump)
                           (if (pair? (cddr term))
                               (list '%jump (cadr term) (filter-by-live-params (cadr term) (caddr term)))
                               term))
                          ((%jump-if)
                           (if (> (length term) 4)
                               (list '%jump-if (cadr term)
                                     (caddr term) (filter-by-live-params (caddr term) (list-ref term 3))
                                     (list-ref term 4) (filter-by-live-params (list-ref term 4) (list-ref term 5)))
                               term))
                          ((%jump-if-false)
                           (if (pair? (cdddr term))
                               (list '%jump-if-false (cadr term) (caddr term)
                                     (filter-by-live-params (caddr term) (cadddr term)))
                               term))
                          ((%switch)
                           (let ((has-da? (= (length term) 5)))
                             (if has-da?
                                 (list '%switch (cadr term) (caddr term)
                                       (filter-by-live-params (caddr term) (list-ref term 3))
                                       (map (lambda (c)
                                              (if (and (pair? c) (pair? (cdr c)) (pair? (cddr c)))
                                                  (list (car c) (cadr c) (filter-by-live-params (cadr c) (caddr c)))
                                                  c))
                                            (list-ref term 4)))
                                 term)))
                          (else term)))))
                 (swept
                  (map (lambda (bnode)
                         (let* ((lbl (cadr bnode))
                                (new-params (filter-by-live-params lbl (caddr bnode)))
                                (new-insts
                                 (let flt ((xs (cdddr bnode)) (idx 0) (acc '()))
                                   (if (null? xs)
                                       (reverse acc)
                                       (let ((inst (car xs)))
                                         (flt (cdr xs) (+ idx 1)
                                              (if (member (cons lbl idx) live-tags)
                                                  (cons (prune-term-args inst) acc)
                                                  acc)))))))
                           (cons '%block (cons lbl (cons new-params new-insts)))))
                       blocks)))
            (if (equal? swept blocks) blocks swept))))))

(define (mir-ssa-adce-optimize ir)
  (%mir-transform-fn-blocks ir braun-ssa-adce-blocks))

(define (braun-ssa-adce ir)
  (mir-ssa-adce-optimize ir))

;;; -----------------------------------------------------------------------
;;; Speculative Loop Unswitching & Induction-Variable BCE (Issue #977)
;;; -----------------------------------------------------------------------

(define (%mir-loop-find-block blocks lbl)
  (let loop ((bs blocks))
    (cond
      ((null? bs) #f)
      ((eq? (cadr (car bs)) lbl) (car bs))
      (else (loop (cdr bs))))))

(define (%mir-loop-collect-defs blocks body-lbls)
  (let loop ((ls body-lbls) (acc '()))
    (if (null? ls)
        acc
        (let ((b (%mir-loop-find-block blocks (car ls))))
          (if (not b)
              (loop (cdr ls) acc)
              (let* ((ps (%mir-block-param-ids b))
                     (insts (cdddr b))
                     (idefs
                      (let iloop ((is insts) (iacc '()))
                        (if (null? is)
                            iacc
                            (let ((d (car (%mir-inst-def-and-uses (car is)))))
                              (iloop (cdr is) (if d (cons d iacc) iacc)))))))
                (loop (cdr ls) (append ps (append idefs acc)))))))))

(define (%mir-loop-inst-count blocks body-lbls)
  (let loop ((ls body-lbls) (cnt 0))
    (if (null? ls)
        cnt
        (let ((b (%mir-loop-find-block blocks (car ls))))
          (loop (cdr ls)
                (if b (+ cnt (length (cdddr b))) cnt))))))

(define (%mir-rename-vreg-opnd opnd vreg-map)
  (cond
    ((symbol? opnd)
     (let ((e (assq opnd vreg-map)))
       (if e (cdr e) opnd)))
    ((and (pair? opnd) (eq? (car opnd) '%reg))
     (cond
       ((= (length opnd) 2)
        (let ((e (assq (cadr opnd) vreg-map)))
          (if e (list '%reg (cdr e)) opnd)))
       ((= (length opnd) 3)
        (let ((e (assq (caddr opnd) vreg-map)))
          (if e (list '%reg (cadr opnd) (cdr e)) opnd)))
       (else opnd)))
    ((and (pair? opnd) (eq? (car opnd) '%freg) (= (length opnd) 2))
     (let ((e (assq (cadr opnd) vreg-map)))
       (if e (list '%freg (cdr e)) opnd)))
    (else opnd)))

(define (%mir-rename-vregs-in-node node vreg-map)
  (cond
    ((null? vreg-map) node)
    ((symbol? node)
     (let ((e (assq node vreg-map)))
       (if e (cdr e) node)))
    ((not (pair? node)) node)
    ((or (eq? (car node) '%reg) (eq? (car node) '%freg))
     (%mir-rename-vreg-opnd node vreg-map))
    (else
     (cons (%mir-rename-vregs-in-node (car node) vreg-map)
           (%mir-rename-vregs-in-node (cdr node) vreg-map)))))

(define (%mir-rewrite-term-edges-by-map term lbl-map)
  (let loop ((ms lbl-map) (cur term))
    (if (null? ms)
        cur
        (loop (cdr ms) (%mir-rewrite-term-edge cur (caar ms) (cdar ms))))))

(define (%mir-make-jump-if-collapse term take-then?)
  (if (= (length term) 4)
      (list '%jump (if take-then? (caddr term) (cadddr term)))
      (list '%jump
            (if take-then? (caddr term) (list-ref term 4))
            (if take-then? (list-ref term 3) (list-ref term 5)))))

(define (%mir-find-unswitch-candidate blocks body-lbls loop-defs)
  ;; Returns (blk-lbl . cond-opnd) or #f
  (let loop ((ls body-lbls))
    (if (null? ls)
        #f
        (let* ((lbl (car ls))
               (b (%mir-loop-find-block blocks lbl)))
          (if (not b)
              (loop (cdr ls))
              (let ((last-i (%mir-block-last-inst (cdddr b))))
                (if (and (pair? last-i)
                         (eq? (car last-i) '%jump-if)
                         (or (= (length last-i) 4) (= (length last-i) 6)))
                    (let* ((cond-opnd (cadr last-i))
                           (cond-id (%mir-vreg-id cond-opnd))
                           (t-lbl (caddr last-i))
                           (e-lbl (if (= (length last-i) 4) (cadddr last-i) (list-ref last-i 4))))
                      (if (and cond-id
                               (not (memq cond-id loop-defs))
                               (not (eq? t-lbl e-lbl)))
                          (cons lbl cond-opnd)
                          (loop (cdr ls))))
                    (loop (cdr ls)))))))))

(define (%mir-clone-unswitched-loop blocks body-lbls branch-lbl take-then? lbl-map vreg-map)
  (let loop ((ls body-lbls) (acc '()))
    (if (null? ls)
        (reverse acc)
        (let* ((orig-lbl (car ls))
               (b (%mir-loop-find-block blocks orig-lbl))
               (new-lbl (cdr (assq orig-lbl lbl-map)))
               (new-params (map (lambda (p) (%mir-rename-vreg-opnd p vreg-map)) (caddr b)))
               (insts (cdddr b))
               (last-i (%mir-block-last-inst insts))
               (new-insts
                (if (and (eq? orig-lbl branch-lbl)
                         (pair? last-i)
                         (eq? (car last-i) '%jump-if))
                    (let* ((collapsed (%mir-make-jump-if-collapse last-i take-then?))
                           (rew-term (%mir-rewrite-term-edges-by-map collapsed lbl-map))
                           (prefix (map (lambda (i) (%mir-rename-vregs-in-node i vreg-map))
                                        (%mir-block-drop-last insts))))
                      (append prefix (list rew-term)))
                    (map (lambda (i)
                           (let ((ri (%mir-rename-vregs-in-node i vreg-map)))
                             (if (and (pair? ri) (%mir-term-opcode? (car ri)))
                                 (%mir-rewrite-term-edges-by-map ri lbl-map)
                                 ri)))
                         insts))))
          (loop (cdr ls)
                (cons (cons '%block (cons new-lbl (cons new-params new-insts))) acc))))))

(define (%mir-unswitch-single-loop blocks lp)
  (let* ((hdr (cdr (assq 'header lp)))
         (body-lbls (cdr (assq 'body lp)))
         (reducible? (cdr (assq 'reducible? lp)))
         (outside-preds (cdr (assq 'outside-preds lp))))
    (if (or (not reducible?)
            (null? outside-preds)
            (> (%mir-loop-inst-count blocks body-lbls) 32))
        #f
        (let* ((loop-defs (%mir-loop-collect-defs blocks body-lbls))
               (cand (%mir-find-unswitch-candidate blocks body-lbls loop-defs)))
          (if (not cand)
              #f
              (let* ((branch-lbl (car cand))
                     (cond-opnd (cdr cand))
                     (ph-res (braun-ensure-loop-preheader blocks lp))
                     (ph-lbl (car ph-res))
                     (blks1 (cdr ph-res))
                     (ph-blk (and ph-lbl (%mir-loop-find-block blks1 ph-lbl)))
                     (ph-last (and ph-blk (%mir-block-last-inst (cdddr ph-blk)))))
                (if (not (and ph-blk (pair? ph-last) (eq? (car ph-last) '%jump) (eq? (cadr ph-last) hdr)))
                    #f
                    (let* ((t-lbl-map (map (lambda (l) (cons l (unique-label-sym (string-append ".L_ut_" (symbol->string l) "_"))))
                                           body-lbls))
                           (f-lbl-map (map (lambda (l) (cons l (unique-label-sym (string-append ".L_uf_" (symbol->string l) "_"))))
                                           body-lbls))
                           (t-vmap (map (lambda (v) (cons v (unique-label-sym (string-append (symbol->string v) "_ut"))))
                                        loop-defs))
                           (f-vmap (map (lambda (v) (cons v (unique-label-sym (string-append (symbol->string v) "_uf"))))
                                        loop-defs))
                           (t-clones (%mir-clone-unswitched-loop blks1 body-lbls branch-lbl #t t-lbl-map t-vmap))
                           (f-clones (%mir-clone-unswitched-loop blks1 body-lbls branch-lbl #f f-lbl-map f-vmap))
                           (hdr-t (cdr (assq hdr t-lbl-map)))
                           (hdr-f (cdr (assq hdr f-lbl-map)))
                           (ph-args (if (pair? (cddr ph-last)) (caddr ph-last) '()))
                           (new-ph-term (list '%jump-if cond-opnd hdr-t ph-args hdr-f ph-args))
                           (new-ph-blk (cons '%block
                                             (cons ph-lbl
                                                   (cons (caddr ph-blk)
                                                         (append (%mir-block-drop-last (cdddr ph-blk))
                                                                 (list new-ph-term)))))))
                      (let rebuild ((bs blks1) (acc '()))
                        (cond
                          ((null? bs) (reverse acc))
                          ((eq? (cadr (car bs)) ph-lbl)
                           (rebuild (cdr bs) (cons new-ph-blk acc)))
                          ((eq? (cadr (car bs)) hdr)
                           (rebuild (cdr bs) (append (reverse f-clones) (append (reverse t-clones) acc))))
                          ((memq (cadr (car bs)) body-lbls)
                           (rebuild (cdr bs) acc))
                          (else
                           (rebuild (cdr bs) (cons (car bs) acc)))))))))))))

(define (%mir-loop-unswitch-blocks blocks)
  (let loop ((iter 0) (cur blocks))
    (if (>= iter 4)
        cur
        (let ((loops (braun-detect-natural-loops cur)))
          (let find-next ((ls loops))
            (if (null? ls)
                cur
                (let ((next-blocks (%mir-unswitch-single-loop cur (car ls))))
                  (if next-blocks
                      (loop (+ iter 1) next-blocks)
                      (find-next (cdr ls))))))))))

;;; Induction-Variable Range Analysis & Bounds Check Elimination (BCE)

(define (%mir-bce-find-add1-src-map insts)
  ;; Maps dst-vreg -> src-vreg for (%add/%raw-add dst src 1) or (%mov t src)(%add t 1)
  (let loop ((is insts) (mov-map '()) (add1-map '()))
    (if (null? is)
        add1-map
        (let ((inst (car is)))
          (cond
            ((not (pair? inst)) (loop (cdr is) mov-map add1-map))
            ((and (eq? (car inst) '%mov) (= (length inst) 3))
             (let ((d (%mir-vreg-id (cadr inst)))
                   (s (%mir-vreg-id (caddr inst))))
               (if (and d s)
                   (loop (cdr is) (cons (cons d s) mov-map) add1-map)
                   (loop (cdr is) mov-map add1-map))))
            ((and (memq (car inst) '(%add %raw-add)) (= (length inst) 4) (eqv? (cadddr inst) 1))
             (let ((d (%mir-vreg-id (cadr inst)))
                   (s (%mir-vreg-id (caddr inst))))
               (if (and d s)
                   (loop (cdr is) mov-map (cons (cons d s) add1-map))
                   (loop (cdr is) mov-map add1-map))))
            ((and (memq (car inst) '(%add %raw-add)) (= (length inst) 3) (eqv? (caddr inst) 1))
             (let* ((d (%mir-vreg-id (cadr inst)))
                    (orig (and d (assq d mov-map))))
               (if (and d orig)
                   (loop (cdr is) mov-map (cons (cons d (cdr orig)) add1-map))
                   (loop (cdr is) mov-map add1-map))))
            (else
             (loop (cdr is) mov-map add1-map)))))))

(define (%mir-bce-find-cmp-map insts)
  ;; Maps cmp-vreg -> (op lhs rhs) for (%cmp a b) + (%set-boolean v cond) / (%setb v a b) / (%setae v a b)
  (let loop ((is insts) (last-cmp #f) (acc '()))
    (if (null? is)
        acc
        (let ((inst (car is)))
          (cond
            ((not (pair? inst)) (loop (cdr is) last-cmp acc))
            ((and (memq (car inst) '(%cmp %raw-cmp)) (= (length inst) 3))
             (loop (cdr is) (list (cadr inst) (caddr inst)) acc))
            ((and (eq? (car inst) '%set-boolean) (= (length inst) 3) last-cmp)
             (let ((dst (%mir-vreg-id (cadr inst)))
                   (cc (caddr inst)))
               (if dst
                   (loop (cdr is) last-cmp (cons (list dst cc (car last-cmp) (cadr last-cmp)) acc))
                   (loop (cdr is) last-cmp acc))))
            ((and (memq (car inst) '(%setb %setae)) (= (length inst) 4))
             (let ((dst (%mir-vreg-id (cadr inst)))
                   (cc (if (eq? (car inst) '%setb) '< '>=)))
               (if dst
                   (loop (cdr is) last-cmp (cons (list dst cc (caddr inst) (cadddr inst)) acc))
                   (loop (cdr is) last-cmp acc))))
            (else
             (loop (cdr is) #f acc)))))))

(define (%mir-bce-lt-cc? cc)
  (memq cc '(< jl jb lt)))

(define (%mir-bce-ge-cc? cc)
  (memq cc '(>= jge jae ge)))

(define (%mir-bce-same-opnd? a b)
  (let ((va (%mir-vreg-id a))
        (vb (%mir-vreg-id b)))
    (if (and va vb)
        (eq? va vb)
        (equal? a b))))

(define (%mir-bce-check-iv-in-loop blocks lp loop-defs)
  ;; Returns (iv-sym limit-opnd ok-entry-lbl) or #f
  (let* ((hdr (cdr (assq 'header lp)))
         (hdr-blk (%mir-loop-find-block blocks hdr))
         (hdr-params (if hdr-blk (caddr hdr-blk) '()))
         (outside-preds (cdr (assq 'outside-preds lp)))
         (latches (cdr (assq 'latches lp))))
    (if (or (null? hdr-params) (not (= (length outside-preds) 1)) (not (= (length latches) 1)))
        #f
        (let* ((op-blk (%mir-loop-find-block blocks (car outside-preds)))
               (op-term (and op-blk (%mir-block-last-inst (cdddr op-blk))))
               (op-args (and op-term (%mir-term-args-to-target op-term hdr)))
               (lt-blk (%mir-loop-find-block blocks (car latches)))
               (lt-term (and lt-blk (%mir-block-last-inst (cdddr lt-blk))))
               (lt-args (and lt-term (%mir-term-args-to-target lt-term hdr)))
               (add1-map (if lt-blk (%mir-bce-find-add1-src-map (cdddr lt-blk)) '()))
               (hdr-insts (cdddr hdr-blk))
               (hdr-last (%mir-block-last-inst hdr-insts))
               (hdr-cmps (%mir-bce-find-cmp-map hdr-insts)))
          (if (not (and op-args lt-args
                        (= (length op-args) (length hdr-params))
                        (= (length lt-args) (length hdr-params))
                        (pair? hdr-last) (eq? (car hdr-last) '%jump-if)))
              #f
              (let* ((cond-id (%mir-vreg-id (cadr hdr-last)))
                     (cmp-entry (and cond-id (assq cond-id hdr-cmps)))
                     (t-lbl (caddr hdr-last)))
                (if (not (and cmp-entry (%mir-bce-lt-cc? (cadr cmp-entry))))
                    #f
                    (let* ((lhs (caddr cmp-entry))
                           (rhs (cadddr cmp-entry))
                           (lhs-id (%mir-vreg-id lhs))
                           (rhs-id (%mir-vreg-id rhs)))
                      (let find-iv ((ps hdr-params) (ois op-args) (lis lt-args))
                        (if (null? ps)
                            #f
                            (let* ((pv (%mir-vreg-id (car ps)))
                                   (init-v (car ois))
                                   (next-id (%mir-vreg-id (car lis)))
                                   (step-src (and next-id (assq next-id add1-map))))
                              (if (and pv
                                       (eq? pv lhs-id)
                                       (integer? init-v) (>= init-v 0)
                                       step-src (eq? (cdr step-src) pv)
                                       (or (integer? rhs)
                                           (and rhs-id (not (memq rhs-id loop-defs)))))
                                  (list pv rhs t-lbl)
                                  (find-iv (cdr ps) (cdr ois) (cdr lis))))))))))))))

(define (%mir-bce-elide-in-block b iv-sym limit-opnd)
  (let* ((insts (cdddr b))
         (last-i (%mir-block-last-inst insts))
         (cmps (%mir-bce-find-cmp-map insts)))
    (if (not (and (pair? last-i)
                  (eq? (car last-i) '%jump-if)
                  (or (= (length last-i) 4) (= (length last-i) 6))))
        b
        (let* ((cond-id (%mir-vreg-id (cadr last-i)))
               (cmp-entry (and cond-id (assq cond-id cmps))))
          (if (not cmp-entry)
              b
              (let ((cc (cadr cmp-entry))
                    (lhs (caddr cmp-entry))
                    (rhs (cadddr cmp-entry)))
                (cond
                  ;; Lower bound: iv < 0 -> always false
                  ((and (%mir-bce-lt-cc? cc)
                        (eq? (%mir-vreg-id lhs) iv-sym)
                        (eqv? rhs 0))
                   (cons '%block
                         (cons (cadr b)
                               (cons (caddr b)
                                     (append (%mir-block-drop-last insts)
                                             (list (%mir-make-jump-if-collapse last-i #f)))))))
                  ;; Upper bound: iv < limit -> always true
                  ((and (%mir-bce-lt-cc? cc)
                        (eq? (%mir-vreg-id lhs) iv-sym)
                        (%mir-bce-same-opnd? rhs limit-opnd))
                   (cons '%block
                         (cons (cadr b)
                               (cons (caddr b)
                                     (append (%mir-block-drop-last insts)
                                             (list (%mir-make-jump-if-collapse last-i #t)))))))
                  ;; Upper bound: iv >= limit -> always false
                  ((and (%mir-bce-ge-cc? cc)
                        (eq? (%mir-vreg-id lhs) iv-sym)
                        (%mir-bce-same-opnd? rhs limit-opnd))
                   (cons '%block
                         (cons (cadr b)
                               (cons (caddr b)
                                     (append (%mir-block-drop-last insts)
                                             (list (%mir-make-jump-if-collapse last-i #f)))))))
                  (else b))))))))

(define (%mir-loop-bce-blocks blocks)
  (let ((loops (braun-detect-natural-loops blocks)))
    (let loop ((ls loops) (cur blocks))
      (if (null? ls)
          cur
          (let* ((lp (car ls))
                 (hdr (cdr (assq 'header lp)))
                 (body-lbls (cdr (assq 'body lp)))
                 (loop-defs (%mir-loop-collect-defs cur body-lbls))
                 (iv-info (%mir-bce-check-iv-in-loop cur lp loop-defs)))
            (if (not iv-info)
                (loop (cdr ls) cur)
                (let ((iv-sym (car iv-info))
                      (limit-opnd (cadr iv-info)))
                  (loop (cdr ls)
                        (map (lambda (b)
                               (if (and (memq (cadr b) body-lbls)
                                        (not (eq? (cadr b) hdr)))
                                   (%mir-bce-elide-in-block b iv-sym limit-opnd)
                                   b))
                             cur)))))))))

(define (mir-ssa-loop-unswitch-bce-optimize ir)
  (%mir-transform-fn-blocks
    (%mir-transform-fn-blocks ir %mir-loop-unswitch-blocks)
    %mir-loop-bce-blocks))
