;;; =======================================================================
;;; ULisp Compiler Pass 3b: Extended Local Value Numbering (LVN) Nanopass
;;; Conforms to DSN-33 Architecture Specification (Section 8.2) & Issue #521
;;;
;;; Features:
;;; 1. Local Value Numbering (LVN) & Scoped Dominance (DVN) environment
;;; 2. Unified Constant Folding, Copy Propagation & Common Subexpression Elimination (CSE)
;;; 3. Immutable Pair Accessor Memoization (car/cdr deduplication & cons reduction)
;;; 4. Type Predicate Folding (fixnum?, pair?, null?, etc. in dominance scopes)
;;; 5. Algebraic Equivalence & Identity Normalization (+, -, *, =, eq?, char=?)
;;; 6. Sound Pair Mutation Invalidation (set-car!, set-cdr!)
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 1. LVN Environment Data Structure & Accessors
;;; -----------------------------------------------------------------------
;;; Environment layout: (list var-env tuple-env vn-env next-id)
;;;   var-env:   ((var . vn) ...)
;;;   tuple-env: ((canonical-tuple . vn) ...)
;;;   vn-env:    ((vn . (canonical-expr . info)) ...)
;;;   next-id:   integer (1, 2, 3...)

(define (make-lvn-env)
  (list '() '() '() 1 #f))

(define (lvn-env-vars env) (car env))
(define (lvn-env-tuples env) (cadr env))
(define (lvn-env-vns env) (caddr env))
(define (lvn-env-next-id env) (cadddr env))
(define (lvn-env-has-pairs? env) (car (cddddr env)))

(define (lvn-set-vars env vars)
  (list vars (cadr env) (caddr env) (cadddr env) (car (cddddr env))))
(define (lvn-set-tuples env tuples)
  (list (car env) tuples (caddr env) (cadddr env) (car (cddddr env))))
(define (lvn-set-vns env vns)
  (list (car env) (cadr env) vns (cadddr env) (car (cddddr env))))
(define (lvn-set-has-pairs env flag)
  (list (car env) (cadr env) (caddr env) (cadddr env) flag))

(define (lvn-alloc-vn env canon-expr info)
  (let* ((id (lvn-env-next-id env))
         (new-vns (cons (cons id (cons canon-expr info)) (lvn-env-vns env)))
         (has-p? (or (car (cddddr env))
                     (and (pair? info) (eq? (car info) 'pair))))
         (new-env (list (lvn-env-vars env)
                        (lvn-env-tuples env)
                        new-vns
                        (+ id 1)
                        has-p?)))
    (cons id new-env)))

(define (lvn-alloc-vn-id env)
  (let* ((id (lvn-env-next-id env))
         (new-env (list (lvn-env-vars env)
                        (lvn-env-tuples env)
                        (lvn-env-vns env)
                        (+ id 1)
                        (lvn-env-has-pairs? env))))
    (cons id new-env)))

(define (tree-contains? tree sym)
  (cond
    ((eq? tree sym) #t)
    ((pair? tree)
     (or (tree-contains? (car tree) sym)
         (tree-contains? (cdr tree) sym)))
    (else #f)))

(define (lvn-bind-var env var vn)
  (if (or (not vn) (<= vn 0))
      env
      (let* ((vars (cons (cons var vn) (lvn-env-vars env)))
         (env1 (lvn-set-vars env vars))
         (vn-entry (assq vn (lvn-env-vns env1))))
    ;; If this VN does not have a canonical variable yet (or has a compound/out-of-scope expr),
    ;; set its canonical representation to var
    (if (and vn-entry
             (or (not (symbol? (cadr vn-entry)))
                 (not (assq (cadr vn-entry) (lvn-env-vars env)))))
        (let ((new-vns (cons (cons vn (cons var (cddr vn-entry)))
                             (lvn-env-vns env1))))
          (lvn-set-vns env1 new-vns))
        env1))))

(define (lvn-record-tuple env tuple vn)
  (let ((has-p? (or (lvn-env-has-pairs? env)
                    (and (pair? tuple) (or (eq? (car tuple) 'car) (eq? (car tuple) 'cdr))))))
    (list (car env) (cons (cons tuple vn) (lvn-env-tuples env)) (caddr env) (cadddr env) has-p?)))

(define (lvn-lookup-tuple env tuple)
  (let ((entry (assoc tuple (lvn-env-tuples env))))
    (if entry (cdr entry) #f)))

(define (lvn-vn-entry env vn)
  (assq vn (lvn-env-vns env)))

(define (lvn-vn-canon-expr env vn)
  (let ((e (lvn-vn-entry env vn)))
    (if e (cadr e) #f)))

(define (lvn-vn-info env vn)
  (let ((e (lvn-vn-entry env vn)))
    (if e (cddr e) '())))

(define (lvn-vn-is-const? env vn)
  (let ((info (lvn-vn-info env vn)))
    (and (pair? info) (eq? (car info) 'const))))

(define (lvn-vn-const-val env vn)
  (let ((info (lvn-vn-info env vn)))
    (if (and (pair? info) (eq? (car info) 'const))
        (cadr info)
        #f)))

(define (lvn-vn-is-pair? env vn)
  (let ((info (lvn-vn-info env vn)))
    (and (pair? info) (eq? (car info) 'pair))))

(define (lvn-vn-pair-car-vn env vn)
  (let ((info (lvn-vn-info env vn)))
    (if (and (pair? info) (eq? (car info) 'pair))
        (cadr info)
        #f)))

(define (lvn-vn-pair-cdr-vn env vn)
  (let ((info (lvn-vn-info env vn)))
    (if (and (pair? info) (eq? (car info) 'pair))
        (caddr info)
        #f)))

(define (lvn-invalidate-pairs env)
  (if (not (lvn-env-has-pairs? env))
      env
      (let* ((tuples (lvn-env-tuples env))
             (vns (lvn-env-vns env))
             (new-tuples
              (filter (lambda (entry)
                        (let ((key (car entry)))
                          (not (and (pair? key) (or (eq? (car key) 'car) (eq? (car key) 'cdr))))))
                      tuples))
             (new-vns
              (map (lambda (entry)
                     (let* ((vn (car entry))
                            (canon (cadr entry))
                            (info (cddr entry)))
                       (if (and (pair? info) (eq? (car info) 'pair))
                           (cons vn (cons canon '(type pair)))
                           entry)))
                   vns)))
        (list (car env) new-tuples new-vns (cadddr env) #f))))

(define (lvn-invalidate-var env var)
  (let* ((env1 (lvn-invalidate-pairs env))
         (new-vars (filter (lambda (entry) (not (eq? (car entry) var)))
                           (lvn-env-vars env1)))
         (new-vns (map (lambda (entry)
                         (let ((vn (car entry))
                               (canon (cadr entry))
                               (info (cddr entry)))
                           (if (eq? canon var)
                               (cons vn (cons (list '%mutated var) '()))
                               entry)))
                       (lvn-env-vns env1))))
    (lvn-set-vns (lvn-set-vars env1 new-vars) new-vns)))

(define (lvn-body-mutates-var? expr var)
  (cond
    ((not (pair? expr)) #f)
    ((or (eq? (car expr) 'quote) (eq? (car expr) 'declare)) #f)
    ((and (eq? (car expr) 'set!) (pair? (cdr expr)))
     (or (eq? (cadr expr) var)
         (and (pair? (cddr expr)) (lvn-body-mutates-var? (caddr expr) var))))
    (else
     (or (lvn-body-mutates-var? (car expr) var)
         (lvn-body-mutates-var? (cdr expr) var)))))

;;; -----------------------------------------------------------------------
;;; 2. Literal & Variable Value Evaluation
;;; -----------------------------------------------------------------------

(define (lvn-eval-const c env)
  (let* ((v (extract-const-val c))
         (key (list 'const v))
         (existing-vn (lvn-lookup-tuple env key))
         (res-c (if (const? c) c (val->ast-const v))))
    (if existing-vn
        (list res-c existing-vn env)
        (let* ((alloc-res (lvn-alloc-vn env res-c (list 'const v)))
               (vn (car alloc-res))
               (env1 (cdr alloc-res))
               (env2 (lvn-record-tuple env1 key vn)))
          (list res-c vn env2)))))

(define (lvn-eval-var var env)
  (let ((entry (assq var (lvn-env-vars env))))
    (if entry
        (let* ((vn (cdr entry))
               (is-c (lvn-vn-is-const? env vn)))
          (if is-c
              ;; Constant propagation
              (list (val->ast-const (lvn-vn-const-val env vn)) vn env)
              (let ((canon-var (lvn-vn-canon-expr env vn)))
                ;; Copy propagation if canonical variable is currently in scope
                (if (and (symbol? canon-var)
                         (assq canon-var (lvn-env-vars env)))
                    (list canon-var vn env)
                    (list var vn env)))))
        ;; Unbound parameter / free variable entering scope
        (let* ((alloc-res (lvn-alloc-vn env var '()))
               (vn (car alloc-res))
               (env1 (cdr alloc-res))
               (env2 (lvn-bind-var env1 var vn)))
          (list var vn env2)))))

;;; -----------------------------------------------------------------------
;;; 3. Algebraic Simplification & Identity Normalization
;;; -----------------------------------------------------------------------

(define (lvn-try-algebraic-simplification op opt-args vn-args env)
  (case op
    ((+ * - = eq? eqv? char=?)
     (if (and (pair? opt-args) (pair? (cdr opt-args)) (null? (cddr opt-args)))
         (let* ((a1 (car opt-args))
                (a2 (cadr opt-args))
                (vn1 (car vn-args))
                (vn2 (cadr vn-args))
                (is-c1 (lvn-vn-is-const? env vn1))
                (c1 (if is-c1 (lvn-vn-const-val env vn1) #f))
                (is-c2 (lvn-vn-is-const? env vn2))
                (c2 (if is-c2 (lvn-vn-const-val env vn2) #f)))
           (case op
             ((+)
              (cond
                ((and is-c2 (equal? c2 0)) (list a1 vn1 env))
                ((and is-c1 (equal? c1 0)) (list a2 vn2 env))
                (else #f)))
             ((*)
              (cond
                ((and is-c2 (equal? c2 1)) (list a1 vn1 env))
                ((and is-c1 (equal? c1 1)) (list a2 vn2 env))
                ((and is-c2 (equal? c2 0)) (lvn-eval-const 0 env))
                ((and is-c1 (equal? c1 0)) (lvn-eval-const 0 env))
                (else #f)))
             ((-)
              (cond
                ((and is-c2 (equal? c2 0)) (list a1 vn1 env))
                ((and (> vn1 0) (= vn1 vn2)) (lvn-eval-const 0 env))
                (else #f)))
             ((= eq? eqv? char=?)
              (if (and (> vn1 0) (> vn2 0) (= vn1 vn2))
                  (lvn-eval-const #t env)
                  #f))
             (else #f)))
         #f))
    (else #f)))

;;; -----------------------------------------------------------------------
;;; 4. Immutable Pair Accessor Memoization
;;; -----------------------------------------------------------------------

(define (lvn-try-accessor-memoization op opt-args vn-args env orig-expr)
  (if (and (pure-accessor-op? op) (pair? opt-args) (null? (cdr opt-args)))
      (let* ((arg (car opt-args))
             (vn-p (car vn-args)))
        (if (and vn-p (> vn-p 0))
            (cond
              ((lvn-vn-is-pair? env vn-p)
               (let* ((target-vn (if (eq? op 'car)
                                     (lvn-vn-pair-car-vn env vn-p)
                                     (lvn-vn-pair-cdr-vn env vn-p)))
                      (canon (lvn-vn-canon-expr env target-vn))
                      (call-node (if (and (pair? orig-expr)
                                          (eq? (car orig-expr) op)
                                          (pair? (cdr orig-expr))
                                          (eq? (cadr orig-expr) arg)
                                          (null? (cddr orig-expr)))
                                     orig-expr
                                     (list op arg))))
                 (if (and (symbol? canon) (assq canon (lvn-env-vars env)))
                     (list canon target-vn env)
                     (if (lvn-vn-is-const? env target-vn)
                         (list (val->ast-const (lvn-vn-const-val env target-vn)) target-vn env)
                         (list call-node target-vn env)))))
              (else
               (let* ((tuple-key (list op vn-p))
                      (existing-vn (lvn-lookup-tuple env tuple-key))
                      (call-node (if (and (pair? orig-expr)
                                          (eq? (car orig-expr) op)
                                          (pair? (cdr orig-expr))
                                          (eq? (cadr orig-expr) arg)
                                          (null? (cddr orig-expr)))
                                     orig-expr
                                     (list op arg))))
                 (if existing-vn
                     (let ((canon (lvn-vn-canon-expr env existing-vn)))
                       (if (and (symbol? canon) (assq canon (lvn-env-vars env)))
                           (list canon existing-vn env)
                           (if (lvn-vn-is-const? env existing-vn)
                               (list (val->ast-const (lvn-vn-const-val env existing-vn)) existing-vn env)
                               (list call-node existing-vn env))))
                     (let* ((alloc-res (lvn-alloc-vn env call-node '()))
                            (new-vn (car alloc-res))
                            (env1 (cdr alloc-res))
                            (env2 (lvn-record-tuple env1 tuple-key new-vn)))
                       (list call-node new-vn env2))))))
            #f))
      #f))

;;; -----------------------------------------------------------------------
;;; 5. Type Predicate Folding
;;; -----------------------------------------------------------------------

(define (lvn-try-predicate-folding op opt-args vn-args env)
  (if (and (type-predicate-op? op) (pair? opt-args) (null? (cdr opt-args)))
      (let* ((vn-x (car vn-args))
             (tuple-key (list op vn-x))
             (existing-vn (lvn-lookup-tuple env tuple-key)))
        (cond
          ((and existing-vn (equal? (lvn-vn-const-val env existing-vn) #t))
           (lvn-eval-const #t env))
          ((lvn-vn-is-const? env vn-x)
           (let* ((v (lvn-vn-const-val env vn-x))
                  (ans (case op
                         ((fixnum? integer? number? exact? exact-integer? real? rational? complex?) (number? v))
                         ((inexact?) #f)
                         ((pair?) (pair? v))
                         ((null?) (null? v))
                         ((list?) (list? v))
                         ((boolean?) (boolean? v))
                         ((char?) (char? v))
                         ((symbol?) (symbol? v))
                         ((string?) (string? v))
                         ((zero?) (and (number? v) (= v 0)))
                         (else 'unknown))))
             (if (eq? ans 'unknown) #f (lvn-eval-const ans env))))
          ((lvn-vn-is-pair? env vn-x)
           (case op
             ((pair?) (lvn-eval-const #t env))
             ((null? fixnum? integer? number? boolean? char? symbol?) (lvn-eval-const #f env))
             (else #f)))
          ((let ((info (lvn-vn-info env vn-x)))
             (and (pair? info) (eq? (car info) 'type) (eq? (cadr info) 'fixnum)))
           (case op
             ((fixnum? integer? number?) (lvn-eval-const #t env))
             ((pair? null? boolean? char? symbol?) (lvn-eval-const #f env))
             (else #f)))
          ((let ((info (lvn-vn-info env vn-x)))
             (and (pair? info) (eq? (car info) 'type) (eq? (cadr info) 'number)))
           (case op
             ((number?) (lvn-eval-const #t env))
             ((pair? null? boolean? char? symbol?) (lvn-eval-const #f env))
             (else #f)))
          (else #f)))
      #f))

;;; -----------------------------------------------------------------------
;;; 6. Call & Common Subexpression Elimination (CSE)
;;; -----------------------------------------------------------------------

(define (lvn-eval-call-with-orig op opt-args vn-args env orig-expr)
  ;; 1. Check if all args are constants -> Constant Folding via fold-const-op-boxed
  (let ((folded (if (let loop ((as opt-args))
                      (if (null? as) #t
                          (and (const? (car as)) (loop (cdr as)))))
                    (fold-const-op-boxed op opt-args)
                    #f)))
    (if folded
        (lvn-eval-const (car folded) env)
        ;; 2. Try algebraic identities
        (or (lvn-try-algebraic-simplification op opt-args vn-args env)
            ;; 3. Try accessor memoization
            (lvn-try-accessor-memoization op opt-args vn-args env orig-expr)
            ;; 4. Try type predicate folding
            (lvn-try-predicate-folding op opt-args vn-args env)
            ;; 5. General CSE for pure primitives (and allocation info for cons)
            (if (or (pure-prim? op) (eq? op 'cons))
                (let* ((swap? (and (commutative-op? op)
                                   (pair? vn-args) (pair? (cdr vn-args)) (null? (cddr vn-args))
                                   (> (car vn-args) (cadr vn-args))))
                       (sorted-vns (if swap? (list (cadr vn-args) (car vn-args)) vn-args))
                       (sorted-args (if swap? (list (cadr opt-args) (car opt-args)) opt-args))
                       (call-node (if (and (not swap?)
                                           (pair? orig-expr)
                                           (eq? (car orig-expr) op)
                                           (eq? (cdr orig-expr) opt-args))
                                      orig-expr
                                      (cons op sorted-args)))
                       (tuple-key (cons op sorted-vns))
                       (existing-vn (lvn-lookup-tuple env tuple-key)))
                  (if existing-vn
                      (let ((canon (lvn-vn-canon-expr env existing-vn)))
                        (if (and (symbol? canon) (assq canon (lvn-env-vars env)))
                            (list canon existing-vn env)
                            (if (lvn-vn-is-const? env existing-vn)
                                (list (val->ast-const (lvn-vn-const-val env existing-vn)) existing-vn env)
                                (list call-node existing-vn env))))
                      (let* ((ret-info
                              (cond
                                ((eq? op 'cons)
                                 (list 'pair (car sorted-vns) (cadr sorted-vns)))
                                ((memq op '(fxadd1 fxsub1))
                                 '(type fixnum))
                                ((memq op '(+ - * modulo quotient))
                                 '(type number))
                                (else '())))
                             (alloc-res (lvn-alloc-vn env call-node ret-info))
                             (new-vn (car alloc-res))
                             (env1 (cdr alloc-res))
                             (env2 (if (eq? op 'cons)
                                       env1
                                       (lvn-record-tuple env1 tuple-key new-vn))))
                        (list call-node new-vn env2))))
                ;; Non-pure or side-effecting call: skip vns alist growth, bump VN id only
                (let* ((env1 (if (or (memq op '(set-car! set-cdr!))
                                     (not (pure-prim? op)))
                                 (lvn-invalidate-pairs env)
                                 env))
                       (call-node (if (and (pair? orig-expr)
                                           (eq? (car orig-expr) op)
                                           (eq? (cdr orig-expr) opt-args))
                                      orig-expr
                                      (cons op opt-args)))
                       (alloc-res (lvn-alloc-vn-id env1)))
                  (list call-node (car alloc-res) (cdr alloc-res))))))))

(define (lvn-eval-call op opt-args vn-args env)
  (lvn-eval-call-with-orig op opt-args vn-args env #f))

;;; -----------------------------------------------------------------------
;;; 7. Core Recursive Evaluator (lvn-eval)
;;; -----------------------------------------------------------------------
;;; Returns (list optimized-ast vn updated-env)

(define (lvn-eval expr env)
  (cond
    ((const? expr)
     (lvn-eval-const expr env))
    ((symbol? expr)
     (lvn-eval-var expr env))
    ((pair? expr)
     (let ((op (car expr)))
       (case op
         ((quote)
          (lvn-eval-const expr env))
         ((declare)
          (list expr 0 env))
         ((%proof-seal)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
              (let* ((inner-res (lvn-eval (cadddr expr) env))
                     (opt-inner (car inner-res))
                     (vn (cadr inner-res))
                     (nenv (caddr inner-res)))
                (list (if (eq? opt-inner (cadddr expr))
                          expr
                          (list '%proof-seal (cadr expr) (caddr expr) opt-inner))
                      vn nenv))
              (list expr 0 env)))
         ((set!)
          (let* ((var (cadr expr))
                 (val-expr (caddr expr))
                 (val-res (lvn-eval val-expr env))
                 (opt-val (car val-res))
                 (env1 (lvn-invalidate-var (caddr val-res) var)))
            (list (if (and (eq? opt-val val-expr) (null? (cdddr expr)))
                      expr
                      (list 'set! var opt-val))
                  0
                  env1)))
         ((if)
          (let* ((test-res (lvn-eval (cadr expr) env))
                 (opt-test (car test-res))
                 (vn-test (cadr test-res))
                 (env-test (caddr test-res)))
            (cond
              ((const? opt-test)
               (if (eq? (extract-const-val opt-test) #f)
                   (if (null? (cdddr expr))
                       (list #f vn-test env-test)
                       (lvn-eval (cadddr expr) env-test))
                   (lvn-eval (caddr expr) env-test)))
              (else
               (let* ((then-env
                       (if (and (pair? opt-test) (type-predicate-op? (car opt-test)) (pair? (cdr opt-test)))
                           (let ((arg-entry (assq (cadr opt-test) (lvn-env-vars env-test))))
                             (if arg-entry
                                 (let* ((t-vn (cadr (lvn-eval-const #t env-test)))
                                        (e1 (lvn-record-tuple env-test (list (car opt-test) (cdr arg-entry)) t-vn)))
                                   (if (eq? (car opt-test) 'fixnum?)
                                       (let ((vns (cons (cons (cdr arg-entry) (cons (cadr opt-test) '(type fixnum)))
                                                        (filter (lambda (e) (not (eq? (car e) (cdr arg-entry))))
                                                                (lvn-env-vns e1)))))
                                         (lvn-set-vns e1 vns))
                                       e1))
                                 env-test))
                           env-test))
                      (then-expr (caddr expr))
                      (then-res (lvn-eval then-expr then-env))
                      (opt-then (car then-res))
                      (has-else? (pair? (cdddr expr)))
                      (else-expr (if has-else? (cadddr expr) #f))
                      (else-res (if has-else?
                                    (lvn-eval else-expr env-test)
                                    (list #f (cadr then-res) env-test)))
                      (opt-else (car else-res))
                      (alloc-res (lvn-alloc-vn-id (lvn-invalidate-pairs env-test)))
                      (res-if (if (and has-else?
                                       (eq? opt-test (cadr expr))
                                       (eq? opt-then then-expr)
                                       (eq? opt-else else-expr)
                                       (null? (cddddr expr)))
                                  expr
                                  (list 'if opt-test opt-then opt-else))))
                 (list res-if (car alloc-res) (cdr alloc-res)))))))
         ((let)
          (let ((bindings (cadr expr))
                (body (caddr expr)))
            (cond
              ((null? bindings)
               (lvn-eval body env))
              ((null? (cdr bindings))
               (let* ((b (car bindings))
                      (var (car b))
                      (val (cadr b))
                      (val-res (lvn-eval val env))
                      (opt-val (car val-res))
                      (vn-val (cadr val-res))
                      (env-val (caddr val-res))
                      (mutated? (lvn-body-mutates-var? body var))
                      (env-body (if mutated?
                                    (lvn-invalidate-var env-val var)
                                    (lvn-bind-var env-val var vn-val)))
                      (body-res (lvn-eval body env-body))
                      (opt-body (car body-res))
                      (vn-body (cadr body-res))
                      (orig-vars (lvn-env-vars env-val))
                      (dead? (and (not mutated?)
                                  (atomic-expr? opt-val)
                                  (not (tree-contains? opt-body var)))))
                 (if dead?
                     (list opt-body vn-body (lvn-set-vars (caddr body-res) orig-vars))
                     (list (if (and (eq? opt-val val)
                                    (eq? opt-body body)
                                    (null? (cddr b))
                                    (null? (cdddr expr)))
                               expr
                               (list 'let (list (list var opt-val)) opt-body))
                           vn-body
                           (lvn-set-vars (caddr body-res) orig-vars)))))
              (else
               (let ((nested-let
                      (let loop ((bs bindings))
                        (if (null? bs)
                            body
                            (list 'let (list (car bs)) (loop (cdr bs)))))))
                 (lvn-eval nested-let env))))))
         ((letrec)
          (let* ((bindings (cadr expr))
                 (body (caddr expr))
                 (opt-bindings
                  (let loop ((bs bindings) (rev '()) (changed? #f))
                    (if (null? bs)
                        (if changed? (reverse rev) bindings)
                        (let* ((b (car bs))
                               (nb (let ((nv (lvn-expr (cadr b) (make-lvn-env))))
                                     (if (and (eq? nv (cadr b)) (null? (cddr b)))
                                         b
                                         (list (car b) nv)))))
                          (loop (cdr bs) (cons nb rev) (or changed? (not (eq? nb b))))))))
                 (opt-body (lvn-expr body (make-lvn-env)))
                 (alloc-res (lvn-alloc-vn-id (lvn-invalidate-pairs env)))
                 (res-lr (if (and (eq? opt-bindings bindings)
                                  (eq? opt-body body)
                                  (null? (cdddr expr)))
                             expr
                             (list 'letrec opt-bindings opt-body))))
            (list res-lr (car alloc-res) (cdr alloc-res))))
         ((lambda)
          (let* ((params (cadr expr))
                 (body (caddr expr))
                 (child-env (let loop ((ps params) (cur-env (make-lvn-env)))
                              (cond
                                ((null? ps) cur-env)
                                ((symbol? ps)
                                 (let* ((alloc (lvn-alloc-vn-id cur-env))
                                        (vn (car alloc))
                                        (e1 (cdr alloc)))
                                   (lvn-bind-var e1 ps vn)))
                                (else
                                 (let* ((p (car ps))
                                        (alloc (lvn-alloc-vn-id cur-env))
                                        (vn (car alloc))
                                        (e1 (cdr alloc))
                                        (e2 (lvn-bind-var e1 p vn)))
                                   (loop (cdr ps) e2))))))
                 (body-res (lvn-eval body child-env))
                 (opt-body (car body-res))
                 (alloc-lam (lvn-alloc-vn-id env))
                 (res-lam (if (and (eq? opt-body body) (null? (cdddr expr)))
                              expr
                              (list 'lambda params opt-body))))
            (list res-lam (car alloc-lam) (cdr alloc-lam))))
         ((begin)
          (let ((es (cdr expr)))
            (cond
              ((null? es) (list #f 0 env))
              ((null? (cdr es)) (lvn-eval (car es) env))
              (else
               (let loop ((cur es) (cur-env env) (rev '()) (changed? #f))
                 (if (null? cur)
                     (list (if changed? (cons 'begin (reverse rev)) expr)
                           0
                           cur-env)
                     (let* ((e (car cur))
                            (res (lvn-eval e cur-env))
                            (opt-e (car res))
                            (next-env (caddr res)))
                       (loop (cdr cur)
                             next-env
                             (cons opt-e rev)
                             (or changed? (not (eq? opt-e e)))))))))))
         ((%make-closure %make-closure-env)
          (let* ((label (cadr expr))
                 (env-args (cddr expr))
                 (evaluated-args
                  (let loop ((as env-args) (cur-env env) (opt-acc '()) (changed? #f))
                    (if (null? as)
                        (cons (if changed? (reverse opt-acc) env-args) cur-env)
                        (let* ((a (car as))
                               (res (lvn-eval a cur-env))
                               (oa (car res)))
                          (loop (cdr as)
                                (caddr res)
                                (cons oa opt-acc)
                                (or changed? (not (eq? oa a))))))))
                 (opt-env-args (car evaluated-args))
                 (res-env (cdr evaluated-args))
                 (alloc-res (lvn-alloc-vn-id res-env))
                 (res-clo (if (eq? opt-env-args env-args)
                              expr
                              (cons (car expr) (cons label opt-env-args)))))
            (list res-clo (car alloc-res) (cdr alloc-res))))
         (else
          ;; Primitive or function application: (op arg1 arg2 ...)
          (let* ((opt-op (if (symbol? op) op (car (lvn-eval op env))))
                 (args (cdr expr))
                 (evaluated-args
                  (let loop ((as args) (cur-env env) (opt-acc '()) (vn-acc '()) (changed? #f))
                    (if (null? as)
                        (list (if changed? (reverse opt-acc) args)
                              (reverse vn-acc)
                              cur-env)
                        (let* ((a (car as))
                               (res (lvn-eval a cur-env))
                               (oa (car res)))
                          (loop (cdr as)
                                (caddr res)
                                (cons oa opt-acc)
                                (cons (cadr res) vn-acc)
                                (or changed? (not (eq? oa a))))))))
                 (opt-args (car evaluated-args))
                 (vn-args (cadr evaluated-args))
                 (cur-env (caddr evaluated-args)))
            (if (symbol? opt-op)
                (lvn-eval-call-with-orig opt-op opt-args vn-args cur-env expr)
                (let* ((call-expr (if (and (eq? opt-op op) (eq? opt-args args))
                                      expr
                                      (cons opt-op opt-args)))
                       (alloc-res (lvn-alloc-vn-id (lvn-invalidate-pairs cur-env))))
                  (list call-expr (car alloc-res) (cdr alloc-res)))))))))
    (else
     (list expr 0 env))))

(define (lvn-expr expr env)
  (car (lvn-eval expr env)))

;;; -----------------------------------------------------------------------
;;; 8. Top-level Pass Entrypoint: lvn-all
;;; -----------------------------------------------------------------------

(define (lvn-all form)
  (cond
    ((not (pair? form)) form)
    ((eq? (car form) '%program)
     (let* ((defs (cadr form))
            (main (caddr form))
            (mask-pair (frontend-dirty-mask))
            (mask-vec (and (pair? mask-pair) (car mask-pair)))
            (main-dirty? (if (pair? mask-pair) (cdr mask-pair) #t))
            (use-mask? (and (vector? mask-vec) (= (vector-length mask-vec) (length defs))))
            (new-defs
             (let loop ((ds defs) (idx 0) (rev '()) (changed? #f))
               (if (null? ds)
                   (if changed? (reverse rev) defs)
                   (let* ((d (car ds))
                          (dirty? (if use-mask? (vector-ref mask-vec idx) #t))
                          (nd (if (not dirty?)
                                  d
                                  (if (and (pair? d) (eq? (car d) 'define))
                                      (let* ((body (caddr d))
                                             (nv (lvn-expr body (make-lvn-env))))
                                        (if (or (eq? nv body) (equal? nv body))
                                            d
                                            (list 'define (cadr d) nv)))
                                      (let ((nv (lvn-expr d (make-lvn-env))))
                                        (if (or (eq? nv d) (equal? nv d)) d nv))))))
                     (loop (cdr ds) (+ idx 1) (cons nd rev) (or changed? (not (eq? nd d))))))))
            (new-main-cand (if main-dirty? (lvn-expr main (make-lvn-env)) main))
            (new-main (if (or (eq? new-main-cand main) (equal? new-main-cand main)) main new-main-cand)))
       (if (and (eq? new-defs defs) (eq? new-main main))
           form
           (list '%program new-defs new-main))))
    ((eq? (car form) 'define)
     (let ((nv (lvn-expr (caddr form) (make-lvn-env))))
       (if (or (eq? nv (caddr form)) (equal? nv (caddr form)))
           form
           (list 'define (cadr form) nv))))
    (else
     (let ((nv (lvn-expr form (make-lvn-env))))
       (if (or (eq? nv form) (equal? nv form)) form nv)))))
