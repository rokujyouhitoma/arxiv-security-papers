;;; =======================================================================
;;; ULisp Proof Library: Pure Functional Tactic Engine
;;; Conforms to DSN-33-11, DSN-33-21 & Issue #994
;;; =======================================================================
;;; Supports:
;;;   - unfold / (unfold fn)
;;;   - simp-arithmetic / omega-diff / assumption / reflexivity
;;;   - split-if
;;;   - rewrite / (rewrite thm) / (rewrite <- thm)
;;;   - (induct-list var)
;;; Enforces *proof-max-tactic-steps* (CWE-400 Fail-Closed).
;;; Zero local set!, strictly 2-arg arithmetic, no Gauche branches.
;;; =======================================================================

(define *proof-tactic-gensym-counter* (cons 0 '()))

(define (proof-tactic-gensym prefix)
  (let ((n (car *proof-tactic-gensym-counter*)))
    (set-car! *proof-tactic-gensym-counter* (+ n 1))
    (string->symbol (string-append prefix (number->string n)))))

(define (proof-make-goal hyps target)
  (list 'goal hyps target))

(define (proof-goal-hyps g) (cadr g))
(define (proof-goal-target g) (caddr g))

(define (proof-make-state goals fn-defs thm-env)
  (list 'proof-state goals fn-defs thm-env (cons 0 '())))

(define (proof-state-goals s) (cadr s))
(define (proof-state-fn-defs s) (caddr s))
(define (proof-state-thm-env s) (cadddr s))
(define (proof-state-step-box s) (car (cddddr s)))

(define (proof-state-with-goals s new-goals)
  (list 'proof-state
        new-goals
        (proof-state-fn-defs s)
        (proof-state-thm-env s)
        (proof-state-step-box s)))

(define (proof-tactic-tick! state)
  (let* ((box (proof-state-step-box state))
         (next (+ (car box) 1)))
    (set-car! box next)
    (<= next *proof-max-tactic-steps*)))

;;; -----------------------------------------------------------------------
;;; 1. Capture-Avoiding Substitution & Structural Matching
;;; -----------------------------------------------------------------------

(define (proof-subst-expr expr env)
  (cond
    ((symbol? expr)
     (let ((p (assq expr env)))
       (if p (cdr p) expr)))
    ((not (pair? expr)) expr)
    ((eq? (car expr) 'quote) expr)
    ((and (eq? (car expr) 'let) (pair? (cdr expr)) (list? (cadr expr)))
     (let* ((bs (cadr expr))
            (new-bs (map (lambda (b)
                           (list (car b) (proof-subst-expr (cadr b) env)))
                         bs))
            (shadow-env (let loop ((xs bs) (e env))
                          (if (null? xs)
                              e
                              (loop (cdr xs)
                                    (let filter-v ((rest e) (acc '()))
                                      (if (null? rest)
                                          (reverse acc)
                                          (if (eq? (caar rest) (caar xs))
                                              (filter-v (cdr rest) acc)
                                              (filter-v (cdr rest) (cons (car rest) acc))))))))))
       (cons 'let
             (cons new-bs
                   (map (lambda (e) (proof-subst-expr e shadow-env)) (cddr expr))))))
    ((and (eq? (car expr) 'lambda) (pair? (cdr expr)) (list? (cadr expr)))
     (let* ((params (cadr expr))
            (shadow-env (let filter-v ((rest env) (acc '()))
                          (if (null? rest)
                              (reverse acc)
                              (if (memq (caar rest) params)
                                  (filter-v (cdr rest) acc)
                                  (filter-v (cdr rest) (cons (car rest) acc)))))))
       (cons 'lambda
             (cons params
                   (map (lambda (e) (proof-subst-expr e shadow-env)) (cddr expr))))))
    (else
     (cons (proof-subst-expr (car expr) env)
           (proof-subst-expr (cdr expr) env)))))

(define (proof-match-pattern pat expr qvars env)
  (cond
    ((and (symbol? pat) (memq pat qvars))
     (let ((bound (assq pat env)))
       (if bound
           (if (equal? (cdr bound) expr) (cons #t env) (cons #f '()))
           (cons #t (cons (cons pat expr) env)))))
    ((equal? pat expr) (cons #t env))
    ((and (pair? pat) (pair? expr) (not (eq? (car pat) 'quote)))
     (let ((h (proof-match-pattern (car pat) (car expr) qvars env)))
       (if (car h)
           (proof-match-pattern (cdr pat) (cdr expr) qvars (cdr h))
           (cons #f '()))))
    (else (cons #f '()))))

(define (proof-rewrite-first-pure expr lhs rhs qvars)
  (let ((m (proof-match-pattern lhs expr qvars '())))
    (if (car m)
        (cons #t (proof-subst-expr rhs (cdr m)))
        (if (or (not (pair? expr)) (eq? (car expr) 'quote))
            (cons #f expr)
            (let ((ra (proof-rewrite-first-pure (car expr) lhs rhs qvars)))
              (if (car ra)
                  (cons #t (cons (cdr ra) (cdr expr)))
                  (let ((rd (proof-rewrite-first-pure (cdr expr) lhs rhs qvars)))
                    (if (car rd)
                        (cons #t (cons (car expr) (cdr rd)))
                        (cons #f expr)))))))))

(define (proof-rewrite-first expr lhs rhs qvars changed-box)
  (let ((res (proof-rewrite-first-pure expr lhs rhs qvars)))
    (if (car res)
        (set-car! changed-box #t))
    (cdr res)))

;;; -----------------------------------------------------------------------
;;; 2. Simplifier & Unfold
;;; -----------------------------------------------------------------------

(define (proof-unfold-expr expr fn-name fn-defs once?)
  (let ((done-box (cons #f '())))
    (let walk ((e expr))
      (cond
        ((not (pair? e)) e)
        ((eq? (car e) 'quote) e)
        (else
         (let* ((walked-args (map walk (cdr e)))
                (head (car e))
                (target? (if fn-name
                             (eq? head fn-name)
                             (and (symbol? head) (assq head fn-defs) #t)))
                (def (if (and target? (or (not once?) (not (car done-box))))
                         (assq head fn-defs)
                         #f)))
           (if (and def
                    (pair? (cdr def))
                    (list? (cadr def))
                    (= (length (cadr def)) (length walked-args)))
               (let* ((params (cadr def))
                      (body (caddr def))
                      (sub (let bind ((ps params) (as walked-args) (acc '()))
                             (if (null? ps)
                                 acc
                                 (bind (cdr ps) (cdr as) (cons (cons (car ps) (car as)) acc))))))
                 (set-car! done-box #t)
                 (proof-subst-expr body sub))
               (cons (if (pair? head) (walk head) head) walked-args))))))))

(define (proof-simp-expr expr)
  (cond
    ((not (pair? expr)) expr)
    ((eq? (car expr) 'quote) expr)
    (else
     (let ((op (car expr))
           (args (map proof-simp-expr (cdr expr))))
       (cond
         ((and (eq? op 'if) (>= (length args) 2))
          (let ((c (car args))
                (t (cadr args))
                (e (if (pair? (cddr args)) (caddr args) #f)))
            (cond
              ((eq? c #t) t)
              ((eq? c #f) e)
              ((and (eq? t #t) (eq? e #f)) c)
              ((and (eq? t #f) (eq? e #t)) (proof-simp-expr (list 'not c)))
              ((equal? t e) t)
              (else (cons 'if args)))))
         ((and (eq? op 'not) (= (length args) 1))
          (let ((x (car args)))
            (cond
              ((eq? x #t) #f)
              ((eq? x #f) #t)
              ((and (pair? x) (eq? (car x) 'not) (pair? (cdr x))) (cadr x))
              (else (list 'not x)))))
         ((eq? op 'and)
          (let loop ((xs args) (acc '()))
            (cond
              ((null? xs)
               (let ((r (reverse acc)))
                 (cond ((null? r) #t)
                       ((null? (cdr r)) (car r))
                       (else (cons 'and r)))))
              ((eq? (car xs) #f) #f)
              ((eq? (car xs) #t) (loop (cdr xs) acc))
              (else (loop (cdr xs) (cons (car xs) acc))))))
         ((eq? op 'or)
          (let loop ((xs args) (acc '()))
            (cond
              ((null? xs)
               (let ((r (reverse acc)))
                 (cond ((null? r) #f)
                       ((null? (cdr r)) (car r))
                       (else (cons 'or r)))))
              ((eq? (car xs) #t) #t)
              ((eq? (car xs) #f) (loop (cdr xs) acc))
              (else (loop (cdr xs) (cons (car xs) acc))))))
         ((and (memq op '(+ fx+ %raw-add)) (= (length args) 2))
          (let ((a (car args)) (b (cadr args)))
            (cond
              ((and (proof-safe-int? a) (proof-safe-int? b))
               (let ((s (proof-safe-add a b))) (if s s (cons op args))))
              ((eqv? a 0) b)
              ((eqv? b 0) a)
              (else (cons op args)))))
         ((and (memq op '(- fx- %raw-sub)) (= (length args) 1))
          (let ((a (car args)))
            (if (proof-safe-int? a)
                (let ((d (proof-safe-sub 0 a))) (if d d (cons op args)))
                (cons op args))))
         ((and (memq op '(- fx- %raw-sub)) (= (length args) 2))
          (let ((a (car args)) (b (cadr args)))
            (cond
              ((and (proof-safe-int? a) (proof-safe-int? b))
               (let ((d (proof-safe-sub a b))) (if d d (cons op args))))
              ((eqv? b 0) a)
              ((equal? a b) 0)
              (else (cons op args)))))
         ((and (memq op '(* fx* %raw-mul)) (= (length args) 2))
          (let ((a (car args)) (b (cadr args)))
            (cond
              ((and (proof-safe-int? a) (proof-safe-int? b))
               (let ((p (proof-safe-mul a b))) (if p p (cons op args))))
              ((or (eqv? a 0) (eqv? b 0)) 0)
              ((eqv? a 1) b)
              ((eqv? b 1) a)
              (else (cons op args)))))
         ((and (eq? op 'fxadd1) (= (length args) 1))
          (if (proof-safe-int? (car args))
              (let ((s (proof-safe-add (car args) 1))) (if s s (list '+ (car args) 1)))
              (list '+ (car args) 1)))
         ((and (eq? op 'fxsub1) (= (length args) 1))
          (if (proof-safe-int? (car args))
              (let ((d (proof-safe-sub (car args) 1))) (if d d (list '- (car args) 1)))
              (list '- (car args) 1)))
         ((and (eq? op 'car) (= (length args) 1)
               (pair? (car args)) (eq? (caar args) 'cons) (= (length (car args)) 3))
          (cadr (car args)))
         ((and (eq? op 'cdr) (= (length args) 1)
               (pair? (car args)) (eq? (caar args) 'cons) (= (length (car args)) 3))
          (caddr (car args)))
         ((and (eq? op 'null?) (= (length args) 1))
          (let ((x (car args)))
            (cond
              ((equal? x '(quote ())) #t)
              ((null? x) #t)
              ((and (pair? x) (eq? (car x) 'cons)) #f)
              (else (cons op args)))))
         ((and (eq? op 'pair?) (= (length args) 1))
          (let ((x (car args)))
            (cond
              ((equal? x '(quote ())) #f)
              ((null? x) #f)
              ((and (pair? x) (eq? (car x) 'cons)) #t)
              (else (cons op args)))))
         ((and (eq? op 'length) (= (length args) 1))
          (let ((x (car args)))
            (cond
              ((or (equal? x '(quote ())) (null? x)) 0)
              ((and (pair? x) (eq? (car x) 'cons) (= (length x) 3))
               (proof-simp-expr (list '+ 1 (list 'length (caddr x)))))
              (else (cons op args)))))
         ((and (eq? op 'append) (= (length args) 2))
          (let ((xs (car args)) (ys (cadr args)))
            (cond
              ((or (equal? xs '(quote ())) (null? xs)) ys)
              ((and (pair? xs) (eq? (car xs) 'cons) (= (length xs) 3))
               (list 'cons (cadr xs) (proof-simp-expr (list 'append (caddr xs) ys))))
              (else (cons op args)))))
         ((and (eq? op 'zero?) (= (length args) 1))
          (let ((x (car args)))
            (if (proof-safe-int? x) (= x 0) (cons op args))))
         ((and (memq op '(= < <= > >=)) (= (length args) 2))
          (let ((a (car args)) (b (cadr args)))
            (cond
              ((and (proof-safe-int? a) (proof-safe-int? b))
               (case op
                 ((=) (= a b))
                 ((<) (< a b))
                 ((<=) (<= a b))
                 ((>) (> a b))
                 ((>=) (>= a b))
                 (else #f)))
              ((and (eq? op '=) (equal? a b)) #t)
              ((eq? op '=)
               (let ((aa (proof-normalize-affine a))
                     (ab (proof-normalize-affine b)))
                 (if (and aa ab (proof-affine-equal? aa ab))
                     #t
                     (list '= a b))))
              (else (cons op args)))))
         ((and (eq? op 'equal?) (= (length args) 2) (equal? (car args) (cadr args)))
          #t)
         ((and (eq? op 'eq?) (= (length args) 2) (equal? (car args) (cadr args)))
          #t)
         ((and (eq? op 'let) (>= (length args) 2) (list? (car args)) (null? (cddr args)))
          ;; Single-pass inline of small pure let bindings in proof terms
          (let* ((bs (car args))
                 (body (cadr args))
                 (env (map (lambda (b) (cons (car b) (cadr b))) bs)))
            (proof-simp-expr (proof-subst-expr body env))))
         (else (cons op args)))))))

;;; -----------------------------------------------------------------------
;;; 3. split-if Context Lifting
;;; -----------------------------------------------------------------------

(define (proof-find-first-if expr)
  (cond
    ((not (pair? expr)) #f)
    ((eq? (car expr) 'quote) #f)
    ((and (eq? (car expr) 'if) (>= (length expr) 3)) expr)
    (else
     (let ((left (proof-find-first-if (car expr))))
       (if left left (proof-find-first-if (cdr expr)))))))

(define (proof-replace-exact-node-pure expr old-node new-node)
  (cond
    ((eq? expr old-node) (cons #t new-node))
    ((or (not (pair? expr)) (eq? (car expr) 'quote)) (cons #f expr))
    (else
     (let ((ra (proof-replace-exact-node-pure (car expr) old-node new-node)))
       (if (car ra)
           (cons #t (cons (cdr ra) (cdr expr)))
           (let ((rd (proof-replace-exact-node-pure (cdr expr) old-node new-node)))
             (if (car rd)
                 (cons #t (cons (car expr) (cdr rd)))
                 (cons #f expr))))))))

(define (proof-replace-exact-node expr old-node new-node replaced-box)
  (if (car replaced-box)
      expr
      (let ((res (proof-replace-exact-node-pure expr old-node new-node)))
        (if (car res)
            (set-car! replaced-box #t))
        (cdr res))))

;;; -----------------------------------------------------------------------
;;; 4. Goal Discharging & Tactic Execution
;;; -----------------------------------------------------------------------

(define (proof-goal-discharged? goal)
  (let* ((hyps (proof-goal-hyps goal))
         (tgt (proof-simp-expr (proof-goal-target goal))))
    (cond
      ((eq? tgt #t) #t)
      ((let hloop ((hs hyps))
         (cond
           ((null? hs) #f)
           ((equal? (proof-simp-expr (car hs)) tgt) #t)
           (else (hloop (cdr hs)))))
       #t)
      (else
       (proof-dl-entails? hyps tgt)))))

(define (proof-apply-tactic-to-goal state goal tactic)
  (if (not (proof-tactic-tick! state))
      (list 'budget-exceeded "Proof tactic step budget (*proof-max-tactic-steps*) exceeded.")
      (let* ((hyps (proof-goal-hyps goal))
             (tgt (proof-goal-target goal))
             (fn-defs (proof-state-fn-defs state))
             (thm-env (proof-state-thm-env state))
             (tname (if (pair? tactic) (car tactic) tactic))
             (targs (if (pair? tactic) (cdr tactic) '())))
        (case tname
          ((unfold)
           (let* ((fn-sym (if (pair? targs) (car targs) #f))
                  (new-tgt (proof-simp-expr (proof-unfold-expr tgt fn-sym fn-defs #f))))
             (let ((new-goal (proof-make-goal hyps new-tgt)))
               (let ((d (proof-goal-discharged? new-goal)))
                 (cond
                   ((eq? d 'budget-exceeded)
                    (list 'budget-exceeded "Difference-logic budget exceeded during unfold."))
                   ((eq? d #t) (list 'goals '()))
                   (else (list 'goals (list new-goal))))))))
          ((simp-arithmetic omega-diff assumption reflexivity)
           (let* ((simped (proof-simp-expr tgt))
                  (g1 (proof-make-goal hyps simped))
                  (d (proof-goal-discharged? g1)))
             (cond
               ((eq? d 'budget-exceeded)
                (list 'budget-exceeded "Difference-logic budget exceeded during simp-arithmetic."))
               ((eq? d #t) (list 'goals '()))
               (else (list 'goals (list g1))))))
          ((split-if)
           (let ((if-node (proof-find-first-if tgt)))
             (if (not if-node)
                 (list 'goals (list goal))
                 (let* ((c (cadr if-node))
                        (then-e (caddr if-node))
                        (else-e (if (pair? (cdddr if-node)) (cadddr if-node) #f))
                        (t-tgt (proof-simp-expr (cdr (proof-replace-exact-node-pure tgt if-node then-e))))
                        (e-tgt (proof-simp-expr (cdr (proof-replace-exact-node-pure tgt if-node else-e))))
                        (g-then (proof-make-goal (cons c hyps) t-tgt))
                        (g-else (proof-make-goal (cons (list 'not c) hyps) e-tgt))
                        (out-goals
                         (let filter-gs ((xs (list g-then g-else)) (acc '()))
                           (if (null? xs)
                               (reverse acc)
                               (let ((d (proof-goal-discharged? (car xs))))
                                 (if (eq? d #t)
                                     (filter-gs (cdr xs) acc)
                                     (filter-gs (cdr xs) (cons (car xs) acc))))))))
                   (list 'goals out-goals)))))
          ((rewrite)
           (let* ((rev? (and (pair? targs) (eq? (car targs) '<-)))
                  (rule-name (cond
                               ((and rev? (pair? (cdr targs))) (cadr targs))
                               ((pair? targs) (car targs))
                               (else #f)))
                  (cands
                   (cond
                     (rule-name
                      (let ((th (assq rule-name thm-env)))
                        (if th (list (cdr th)) '())))
                     (else
                      (let ((h-eqs (let loop ((hs hyps) (acc '()))
                                     (if (null? hs)
                                         (reverse acc)
                                         (if (and (pair? (car hs)) (eq? (caar hs) '=) (= (length (car hs)) 3))
                                             (loop (cdr hs) (cons (list 'thm-eq '() (cadr (car hs)) (caddr (car hs))) acc))
                                             (loop (cdr hs) acc))))))
                        (append h-eqs (map (lambda (x) (cdr x)) thm-env))))))
                  (new-tgt
                   (let cloop ((cs cands) (cur tgt))
                     (if (null? cs)
                         cur
                         (let* ((entry (car cs))
                                (qvars (cadr entry))
                                (eq-lhs (if rev? (cadddr entry) (caddr entry)))
                                (eq-rhs (if rev? (caddr entry) (cadddr entry)))
                                (rew (proof-rewrite-first-pure cur eq-lhs eq-rhs qvars)))
                           (if (car rew)
                               (cdr rew)
                               (cloop (cdr cs) cur))))))
                  (g1 (proof-make-goal hyps (proof-simp-expr new-tgt)))
                  (d (proof-goal-discharged? g1)))
             (cond
               ((eq? d 'budget-exceeded)
                (list 'budget-exceeded "Difference-logic budget exceeded during rewrite."))
               ((eq? d #t) (list 'goals '()))
               (else (list 'goals (list g1))))))
          ((induct-list)
           (if (or (null? targs) (not (symbol? (car targs))))
               (list 'failed "induct-list requires a variable symbol")
               (let* ((v (car targs))
                      (hd (proof-tactic-gensym "__ind_hd_"))
                      (tl (proof-tactic-gensym "__ind_tl_"))
                      (base-tgt (proof-simp-expr (proof-subst-expr tgt (list (cons v '(quote ()))))))
                      (ih-formula (proof-simp-expr (proof-subst-expr tgt (list (cons v tl)))))
                      (step-tgt (proof-simp-expr (proof-subst-expr tgt (list (cons v (list 'cons hd tl))))))
                      (g-base (proof-make-goal hyps base-tgt))
                      (g-step (proof-make-goal (cons ih-formula hyps) step-tgt)))
                 (list 'goals (list g-base g-step)))))
          (else
           (list 'failed (string-append "Unknown proof tactic: "
                                        (if (symbol? tname) (symbol->string tname) "?"))))))))

(define (proof-run-tactics hyps target tactics fn-defs thm-env)
  (let* ((init-goal (proof-make-goal hyps target))
         (init-state (proof-make-state (list init-goal) fn-defs thm-env)))
    (let loop ((ts tactics) (st init-state))
      (let ((gs (proof-state-goals st)))
        (cond
          ((null? gs) 'proved)
          ((null? ts)
           (let ((rem (let check-rem ((xs gs) (acc '()))
                        (if (null? xs)
                            (reverse acc)
                            (let ((d (proof-goal-discharged? (car xs))))
                              (cond
                                ((eq? d 'budget-exceeded) 'budget-exceeded)
                                ((eq? d #t) (check-rem (cdr xs) acc))
                                (else (check-rem (cdr xs) (cons (car xs) acc)))))))))
             (cond
               ((eq? rem 'budget-exceeded)
                (list 'budget-exceeded "Difference-logic budget exceeded."))
               ((null? rem) 'proved)
               (else (list 'failed rem)))))
          (else
           (let ((tac (car ts))
                 (cur-goal (car gs))
                 (rest-goals (cdr gs)))
             (let ((res (proof-apply-tactic-to-goal st cur-goal tac)))
               (cond
                 ((eq? (car res) 'budget-exceeded) res)
                 ((eq? (car res) 'failed) res)
                 (else
                  (let ((new-goals (append (cadr res) rest-goals)))
                    (loop (cdr ts) (proof-state-with-goals st new-goals)))))))))))))
