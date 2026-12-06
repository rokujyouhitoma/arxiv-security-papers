;;; =======================================================================
;;; ULisp Compiler Pass 3: CP0 Source-Level Optimization Nanopass
;;; Conforms to DSN-33 Architecture Specification
;;; Note: Performs Constant Folding, Dead Branch Pruning, and Dead Let
;;;       Elimination on Canonical Core AST.
;;; =======================================================================

;;; Note: extract-const-val, val->ast-const, pure-expr?, and fold-const-op
;;;       are provided canonically by passes/00_helpers.scm.

;;; Top-level & nested letrec Dead Code Elimination (DCE) based on Reachability Call Graph
(define (dce-letrec bindings body)
  (let* ((rec-vars (map car* bindings))
         (rec-filter (lambda (vars)
                       (filter (lambda (v) (memq v rec-vars)) vars)))
         ;; Map each binding var to its immediate dependencies within rec-vars
         (dep-alist (map (lambda (b)
                           (cons (car b) (rec-filter (free-vars (cadr b) '()))))
                         bindings))
         ;; Root variables:
         ;; 1. Variables in rec-vars that appear free in the body
         (body-roots (rec-filter (free-vars body '())))
         ;; 2. Variables in rec-vars whose initialization is impure (has side effects)
         (impure-roots (let loop ((bs bindings) (acc '()))
                         (cond
                           ((null? bs) acc)
                           ((not (pure-expr? (cadar bs)))
                            (loop (cdr bs) (cons (caar bs) acc)))
                           (else
                            (loop (cdr bs) acc)))))
         (initial-roots (set-union body-roots impure-roots)))
    ;; Transitive closure via worklist
    (let ((reachable
           (let loop ((worklist initial-roots) (visited '()))
             (if (null? worklist)
                 visited
                 (let ((v (car worklist))
                       (rest (cdr worklist)))
                   (if (memq v visited)
                       (loop rest visited)
                       (let* ((v-deps (let ((entry (assq v dep-alist)))
                                        (if entry (cdr entry) '())))
                              (new-worklist (append v-deps rest)))
                         (loop new-worklist (cons v visited)))))))))
      ;; Retain only bindings in reachable set
      (let ((kept-bindings (filter (lambda (b) (memq (car b) reachable)) bindings)))
        (if (null? kept-bindings)
            body
            (list 'letrec kept-bindings body))))))

;;; -----------------------------------------------------------------------
;;; Top-level helpers for CP0 optimization
;;; -----------------------------------------------------------------------
(define (cp0-flatten-begin-list es)
  (let loop ((rest es) (acc '()))
    (cond
      ((null? rest) (reverse acc))
      ((and (pair? (car rest)) (eq? (caar rest) 'begin))
       (loop (append (cdar rest) (cdr rest)) acc))
      (else (loop (cdr rest) (cons (car rest) acc))))))

(define (cp0-zip-bindings xs es)
  (let loop ((x xs) (e es) (acc '()))
    (if (or (null? x) (null? e))
        (reverse acc)
        (loop (cdr x) (cdr e) (cons (list (car x) (car e)) acc)))))

;;; -----------------------------------------------------------------------
;;; Guard predicates for CP0 Picopass rules (preserving eq? sharing)
;;; -----------------------------------------------------------------------
(define (cp0-can-flatten-begin? es)
  (and (pair? es)
       (or (null? (cdr es))
           (let loop ((rest es))
             (and (pair? rest)
                  (or (and (pair? (car rest)) (eq? (caar rest) 'begin))
                      (loop (cdr rest))))))))

(define (cp0-has-dead-let-binding? x* e* body)
  (or (null? x*)
      (and (let has-pure? ((es e*))
             (and (pair? es)
                  (or (pure-expr? (car es))
                      (has-pure? (cdr es)))))
           (let ((body-frees (free-vars body '())))
             (let loop ((xs x*) (es e*))
               (and (pair? xs) (pair? es)
                    (or (and (pure-expr? (car es))
                             (not (memq (car xs) body-frees)))
                        (loop (cdr xs) (cdr es)))))))))

(define (cp0-has-dead-letrec-binding? x* e* body)
  (if (and (pair? x*)
           (null? (cdr x*))
           (pair? body)
           (eq? (car body) (car x*)))
      #f
      (let* ((bindings (cp0-zip-bindings x* e*))
             (reduced (dce-letrec bindings body)))
        (not (and (pair? reduced)
                  (eq? (car reduced) 'letrec)
                  (eq? (caddr reduced) body)
                  (= (length (cadr reduced)) (length bindings)))))))

(define (cp0-inlineable-unary-lambda? fn)
  (and (pair? fn)
       (eq? (car fn) 'lambda)
       (pair? (cdr fn))
       (pair? (cadr fn))
       (symbol? (caadr fn))
       (null? (cdadr fn))
       (pair? (cddr fn))
       (null? (cdddr fn))))

(define (cp0-call-values-reducible? p c)
  (or (and (pair? p) (eq? (car p) 'lambda) (null? (cadr p))
           (pair? (caddr p)) (memq (car (caddr p)) '(%values values))
           (pair? c) (eq? (car c) 'lambda) (list? (cadr c))
           (= (length (cdr (caddr p))) (length (cadr c))))
      (and (pair? p) (eq? (car p) 'lambda) (null? (cadr p))
           (not (and (pair? (caddr p)) (memq (car (caddr p)) '(%values values))))
           (pair? c) (eq? (car c) 'lambda) (list? (cadr c))
           (= (length (cadr c)) 1))))

;;; -----------------------------------------------------------------------
;;; First-Class Picopass Rules for CP0 Optimization (DSN-33-01 T5.2)
;;; -----------------------------------------------------------------------

(define-picopass rule-cp0-prune-if-3
  :reads '(if) :writes '(if)
  (Expr
    ((if ,test ,then ,else-val) (guard (const? test))
     (let ((v (extract-const-val test)))
       (if (eq? v #f) else-val then)))))

(define-picopass rule-cp0-prune-if-2
  :reads '(if) :writes '(if)
  (Expr
    ((if ,test ,then)
     (if (const? test)
         (let ((v (extract-const-val test)))
           (if (eq? v #f) #f then))
         (list 'if test then #f)))))

(define (cp0-eq-testable-const-list? lst)
  (let loop ((xs lst) (n 0))
    (cond
      ((null? xs) #t)
      ((> n 256) #f)
      ((not (pair? xs)) #f)
      (else
       (let ((k (car xs)))
         (and (or (symbol? k) (boolean? k) (null? k))
              (loop (cdr xs) (+ n 1))))))))

(define (cp0-build-eq-chain var lst)
  (let loop ((xs lst))
    (cond
      ((null? xs) #f)
      ((null? (cdr xs))
       (list 'eq? var (val->ast-const (car xs))))
      (else
       (list 'if
             (list 'eq? var (val->ast-const (car xs)))
             #t
             (loop (cdr xs)))))))

(define (cp0-lower-memq-bool expr lst then-expr else-expr)
  (cond
    ((const? expr)
     (if (memq (extract-const-val expr) lst)
         then-expr
         else-expr))
    ((null? lst)
     (if (pure-expr? expr)
         else-expr
         (list 'begin expr else-expr)))
    ((symbol? expr)
     (if (and (eq? then-expr #t) (eq? else-expr #f))
         (cp0-build-eq-chain expr lst)
         (list 'if (cp0-build-eq-chain expr lst) then-expr else-expr)))
    (else
     (let ((tmp (unique-symbol "__cp0_mq_")))
       (list 'let (list (list tmp expr))
             (if (and (eq? then-expr #t) (eq? else-expr #f))
                 (cp0-build-eq-chain tmp lst)
                 (list 'if (cp0-build-eq-chain tmp lst) then-expr else-expr)))))))

(define-picopass rule-cp0-memq-quoted-bool
  :reads '(if not memq) :writes '(if let begin eq?)
  (Expr
    ((if (memq ,expr (quote ,lst)) ,then ,else-val)
     (guard (cp0-eq-testable-const-list? lst))
     (cp0-lower-memq-bool expr lst then else-val))
    ((if (memq ,expr (quote ,lst)) ,then)
     (guard (cp0-eq-testable-const-list? lst))
     (cp0-lower-memq-bool expr lst then #f))
    ((not (memq ,expr (quote ,lst)))
     (guard (cp0-eq-testable-const-list? lst))
     (cp0-lower-memq-bool expr lst #f #t))))

(define-picopass rule-cp0-flatten-begin
  :reads '(begin) :writes '(begin)
  (Expr
    ((begin ,es ...) (guard (cp0-can-flatten-begin? es))
     (let ((flat (cp0-flatten-begin-list es)))
       (cond
         ((null? flat) '(begin))
         ((null? (cdr flat)) (car flat))
         (else (cons 'begin flat)))))))

(define-picopass rule-cp0-dead-let
  :reads '(let) :writes '(let)
  (Expr
    ((let ((,x* ,e*) ...) ,body) (guard (cp0-has-dead-let-binding? x* e* body))
     (let* ((bindings (cp0-zip-bindings x* e*))
            (body-frees (free-vars body '()))
            (kept (filter (lambda (b)
                            (or (not (pure-expr? (cadr b)))
                                (memq (car b) body-frees)))
                          bindings)))
       (if (null? kept)
           body
           (list 'let kept body))))))

(define-picopass rule-cp0-dead-letrec
  :reads '(letrec) :writes '(letrec)
  (Expr
    ((letrec ((,x* ,e*) ...) ,body) (guard (cp0-has-dead-letrec-binding? x* e* body))
     (let ((bindings (cp0-zip-bindings x* e*)))
       (dce-letrec bindings body)))))

(define-picopass rule-cp0-call-values
  :reads '(%call-with-values) :writes '(let)
  (Expr
    ((%call-with-values ,producer ,consumer) (guard (cp0-call-values-reducible? producer consumer))
     (let ((p producer) (c consumer))
       (if (and (pair? (caddr p)) (memq (car (caddr p)) '(%values values)))
           (let* ((vals (cdr (caddr p)))
                  (vars (cadr c))
                  (cbody (caddr c))
                  (bindings (cp0-zip-bindings vars vals)))
             (list 'let bindings cbody))
           (let ((val (caddr p))
                 (var (car (cadr c)))
                 (cbody (caddr c)))
             (list 'let (list (list var val)) cbody)))))))

(define (cp0-all-const-args? args)
  (let loop ((as args))
    (if (null? as)
        #t
        (and (const? (car as)) (loop (cdr as))))))

(define (cp0-fold-expr-boxed op args)
  (let ((boxed (fold-const-op-boxed op args)))
    (if boxed
        boxed
        (if (and (symbol? op) (cp0-all-const-args? args) (ctfe-pure-prim? op))
            (let ((r (eval-in-language 'L_core (cons op args))))
              (if r (list r) #f))
            #f))))

(define (cp0-fold-expr op args)
  (let ((boxed (cp0-fold-expr-boxed op args)))
    (if boxed (car boxed) #f)))

(define-picopass rule-cp0-const-fold
  :reads '() :writes '()
  (Expr
    ((,op ,args ...) (guard (and (symbol? op) (cp0-fold-expr-boxed op args)))
     (car (cp0-fold-expr-boxed op args)))))

(define-picopass rule-cp0-inline-map-for-each
  :reads '(map for-each lambda) :writes '(letrec lambda if let begin)
  (Expr
    ((map ,fn ,ls) (guard (cp0-inlineable-unary-lambda? fn))
     (let ((param (caadr fn))
           (fbody (caddr fn))
           (loop-sym (unique-symbol "__cp0_map_loop_"))
           (cur-sym (unique-symbol "__cp0_map_cur_"))
           (acc-sym (unique-symbol "__cp0_map_acc_"))
           (val-sym (unique-symbol "__cp0_map_val_")))
       (list 'letrec
             (list (list loop-sym
                         (list 'lambda (list cur-sym acc-sym)
                               (list 'if (list 'pair? cur-sym)
                                     (list 'let (list (list val-sym (list 'let (list (list param (list 'car cur-sym))) fbody)))
                                           (list loop-sym (list 'cdr cur-sym) (list 'cons val-sym acc-sym)))
                                     (list 'reverse acc-sym)))))
             (list loop-sym ls ''()))))
    ((for-each ,fn ,ls) (guard (cp0-inlineable-unary-lambda? fn))
     (let ((param (caadr fn))
           (fbody (caddr fn))
           (loop-sym (unique-symbol "__cp0_fe_loop_"))
           (cur-sym (unique-symbol "__cp0_fe_cur_")))
       (list 'letrec
             (list (list loop-sym
                         (list 'lambda (list cur-sym)
                               (list 'if (list 'pair? cur-sym)
                                     (list 'begin
                                           (list 'let (list (list param (list 'car cur-sym))) fbody)
                                           (list loop-sym (list 'cdr cur-sym)))
                                     #f))))
             (list loop-sym ls))))))

;;; -----------------------------------------------------------------------
;;; Zero-Allocation Bottom-Up CP0 Driver: cp0-opt (Issue #998)
;;; Replaces nanopass-match-clause generic wildcard dispatch with direct
;;; tag-switched Copy-on-Change traversal while keeping rule-cp0-* intact.
;;; -----------------------------------------------------------------------

(define (cp0-sym-in-formals? var formals)
  (let loop ((f formals))
    (cond
      ((null? f) #f)
      ((symbol? f) (eq? f var))
      ((pair? f) (or (eq? (car f) var) (loop (cdr f))))
      (else #f))))

(define (cp0-sym-in-binding-cars? var bindings)
  (let loop ((bs bindings))
    (and (pair? bs)
         (or (and (pair? (car bs)) (eq? (caar bs) var))
             (loop (cdr bs))))))

(define (cp0-var-free-in? var expr)
  (cond
    ((symbol? expr) (eq? expr var))
    ((not (pair? expr)) #f)
    (else
     (case (car expr)
       ((quote declare) #f)
       ((lambda)
        (if (and (pair? (cdr expr)) (cp0-sym-in-formals? var (cadr expr)))
            #f
            (and (pair? (cdr expr))
                 (let loop ((es (cddr expr)))
                   (and (pair? es)
                        (or (cp0-var-free-in? var (car es))
                            (loop (cdr es))))))))
       ((let)
        (and (pair? (cdr expr))
             (list? (cadr expr))
             (or (let bloop ((bs (cadr expr)))
                   (and (pair? bs)
                        (or (and (pair? (car bs)) (pair? (cdar bs))
                                 (cp0-var-free-in? var (cadar bs)))
                            (bloop (cdr bs)))))
                 (and (not (cp0-sym-in-binding-cars? var (cadr expr)))
                      (let eloop ((es (cddr expr)))
                        (and (pair? es)
                             (or (cp0-var-free-in? var (car es))
                                 (eloop (cdr es)))))))))
       ((letrec)
        (and (pair? (cdr expr))
             (list? (cadr expr))
             (not (cp0-sym-in-binding-cars? var (cadr expr)))
             (or (let bloop ((bs (cadr expr)))
                   (and (pair? bs)
                        (or (and (pair? (car bs)) (pair? (cdar bs))
                                 (cp0-var-free-in? var (cadar bs)))
                            (bloop (cdr bs)))))
                 (let eloop ((es (cddr expr)))
                   (and (pair? es)
                        (or (cp0-var-free-in? var (car es))
                            (eloop (cdr es))))))))
       ((%cont-fun)
        (and (>= (length expr) 5)
             (or (and (not (cp0-sym-in-formals? var (caddr expr)))
                      (cp0-var-free-in? var (cadddr expr)))
                 (cp0-var-free-in? var (car (cddddr expr))))))
       (else
        (or (cp0-var-free-in? var (car expr))
            (let loop ((es (cdr expr)))
              (cond
                ((null? es) #f)
                ((pair? es)
                 (or (cp0-var-free-in? var (car es))
                     (loop (cdr es))))
                (else (cp0-var-free-in? var es))))))))))

(define (cp0-memq-const-call? expr)
  (and (pair? expr)
       (eq? (car expr) 'memq)
       (pair? (cdr expr))
       (pair? (cddr expr))
       (null? (cdddr expr))
       (let ((q (caddr expr)))
         (and (pair? q)
              (eq? (car q) 'quote)
              (pair? (cdr q))
              (null? (cddr q))
              (cp0-eq-testable-const-list? (cadr q))))))

(define (cp0-opt-walk-let bindings body orig-expr orig-bindings orig-body)
  (cond
    ((null? bindings) body)
    ((and (list? bindings)
          (let loop ((bs bindings))
            (or (null? bs)
                (and (pair? (car bs)) (symbol? (caar bs))
                     (pair? (cdar bs)) (null? (cddar bs))
                     (loop (cdr bs))))))
     (let ((has-dead?
            (let check ((bs bindings))
              (and (pair? bs)
                   (or (and (pure-expr? (cadar bs))
                            (not (cp0-var-free-in? (caar bs) body)))
                       (check (cdr bs)))))))
       (if (not has-dead?)
           (if (and (eq? bindings orig-bindings) (eq? body orig-body)
                    (pair? orig-expr) (eq? (car orig-expr) 'let)
                    (pair? (cdr orig-expr)) (pair? (cddr orig-expr)) (null? (cdddr orig-expr)))
               orig-expr
               (list 'let bindings body))
           (let ((kept (let flt ((bs bindings) (acc '()))
                         (if (null? bs)
                             (reverse acc)
                             (let ((b (car bs)))
                               (if (or (not (pure-expr? (cadr b)))
                                       (cp0-var-free-in? (car b) body))
                                   (flt (cdr bs) (cons b acc))
                                   (flt (cdr bs) acc)))))))
             (if (null? kept)
                 body
                 (list 'let kept body))))))
    (else
     (if (and (eq? bindings orig-bindings) (eq? body orig-body))
         orig-expr
         (list 'let bindings body)))))

(define (cp0-opt-walk expr)
  (cond
    ((not (pair? expr)) expr)
    ((const? expr) expr)
    (else
     (let ((head (car expr)))
       (case head
         ((quote declare) expr)
         ((%proof-seal)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
              (let* ((inner (cadddr expr))
                     (ninner (cp0-opt-walk inner)))
                (if (eq? ninner inner)
                    expr
                    (list '%proof-seal (cadr expr) (caddr expr) ninner)))
              expr))
         ((%program)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)) (null? (cdddr expr)))
              (let* ((defs (cadr expr))
                     (main (caddr expr))
                     (mask-pair (frontend-dirty-mask))
                     (mask-vec (and (pair? mask-pair) (car mask-pair)))
                     (main-dirty? (if (pair? mask-pair) (cdr mask-pair) #t))
                     (ndefs
                      (if (and (vector? mask-vec) (= (vector-length mask-vec) (length defs)))
                          (let dloop ((ds defs) (i 0) (rev '()) (changed? #f))
                            (if (null? ds)
                                (if changed? (reverse rev) defs)
                                (let* ((d (car ds))
                                       (nd (if (vector-ref mask-vec i) (cp0-opt-walk d) d)))
                                  (dloop (cdr ds) (+ i 1) (cons nd rev) (or changed? (not (eq? nd d)))))))
                          (cp0-map-preserve-eq cp0-opt-walk defs)))
                     (nmain (if main-dirty? (cp0-opt-walk main) main)))
                (if (and (eq? ndefs defs) (eq? nmain main))
                    expr
                    (list '%program ndefs nmain)))
              expr))
         ((define)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)) (null? (cdddr expr)))
              (let* ((rhs (caddr expr))
                     (nrhs (cp0-opt-walk rhs)))
                (if (eq? nrhs rhs)
                    expr
                    (list 'define (cadr expr) nrhs)))
              (let ((nrest (cp0-map-preserve-eq cp0-opt-walk (cdr expr))))
                (if (eq? nrest (cdr expr)) expr (cons 'define nrest)))))
         ((lambda)
          (if (pair? (cdr expr))
              (let* ((bodies (cddr expr))
                     (nbodies (cp0-map-preserve-eq cp0-opt-walk bodies)))
                (if (eq? nbodies bodies)
                    expr
                    (cons 'lambda (cons (cadr expr) nbodies))))
              expr))
         ((set!)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)) (null? (cdddr expr)))
              (let* ((val (caddr expr))
                     (nval (cp0-opt-walk val)))
                (if (eq? nval val)
                    expr
                    (list 'set! (cadr expr) nval)))
              expr))
         ((if)
          (cond
            ((and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)) (null? (cddddr expr)))
             (let* ((test (cadr expr))
                    (then (caddr expr))
                    (else-val (cadddr expr))
                    (ntest (cp0-opt-walk test))
                    (nthen (cp0-opt-walk then))
                    (nelse (cp0-opt-walk else-val)))
               (cond
                 ((const? ntest)
                  (if (eq? (extract-const-val ntest) #f) nelse nthen))
                 ((cp0-memq-const-call? ntest)
                  (cp0-lower-memq-bool (cadr ntest) (cadr (caddr ntest)) nthen nelse))
                 ((and (eq? ntest test) (eq? nthen then) (eq? nelse else-val))
                  expr)
                 (else
                  (list 'if ntest nthen nelse)))))
            ((and (pair? (cdr expr)) (pair? (cddr expr)) (null? (cdddr expr)))
             (let* ((ntest (cp0-opt-walk (cadr expr)))
                    (nthen (cp0-opt-walk (caddr expr))))
               (cond
                 ((const? ntest)
                  (if (eq? (extract-const-val ntest) #f) #f nthen))
                 ((cp0-memq-const-call? ntest)
                  (cp0-lower-memq-bool (cadr ntest) (cadr (caddr ntest)) nthen #f))
                 (else
                  (list 'if ntest nthen #f)))))
            (else expr)))
         ((begin)
          (let* ((es (cdr expr))
                 (nes (cp0-map-preserve-eq cp0-opt-walk es)))
            (if (cp0-can-flatten-begin? nes)
                (let ((flat (cp0-flatten-begin-list nes)))
                  (cond
                    ((null? flat) '(begin))
                    ((null? (cdr flat)) (car flat))
                    (else (cons 'begin flat))))
                (if (eq? nes es)
                    expr
                    (cons 'begin nes)))))
         ((let)
          (if (and (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)) (null? (cdddr expr)))
              (let* ((bindings (cadr expr))
                     (body (caddr expr))
                     (nbs (cp0-map-preserve-eq
                           (lambda (b)
                             (if (and (pair? b) (pair? (cdr b)) (null? (cddr b)))
                                 (let* ((v (cadr b))
                                        (nv (cp0-opt-walk v)))
                                   (if (eq? nv v) b (list (car b) nv)))
                                 b))
                           bindings))
                     (nbody (cp0-opt-walk body)))
                (cp0-opt-walk-let nbs nbody expr bindings body))
              (let ((nrest (cp0-map-preserve-eq cp0-opt-walk (cdr expr))))
                (if (eq? nrest (cdr expr)) expr (cons 'let nrest)))))
         ((letrec)
          (if (and (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)) (null? (cdddr expr)))
              (let* ((bindings (cadr expr))
                     (body (caddr expr))
                     (nbs (cp0-map-preserve-eq
                           (lambda (b)
                             (if (and (pair? b) (pair? (cdr b)) (null? (cddr b)))
                                 (let* ((v (cadr b))
                                        (nv (cp0-opt-walk v)))
                                   (if (eq? nv v) b (list (car b) nv)))
                                 b))
                           bindings))
                     (nbody (cp0-opt-walk body)))
                (if (and (pair? nbs)
                         (null? (cdr nbs))
                         (pair? (car nbs))
                         (pair? nbody)
                         (eq? (car nbody) (caar nbs)))
                    (if (and (eq? nbs bindings) (eq? nbody body))
                        expr
                        (list 'letrec nbs nbody))
                    (let ((reduced (dce-letrec nbs nbody)))
                      (if (and (pair? reduced)
                               (eq? (car reduced) 'letrec)
                               (eq? (caddr reduced) nbody)
                               (= (length (cadr reduced)) (length nbs)))
                          (if (and (eq? nbs bindings) (eq? nbody body))
                              expr
                              (list 'letrec nbs nbody))
                          reduced))))
              (let ((nrest (cp0-map-preserve-eq cp0-opt-walk (cdr expr))))
                (if (eq? nrest (cdr expr)) expr (cons 'letrec nrest)))))
         ((%call-with-values)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)) (null? (cdddr expr)))
              (let* ((prod (cadr expr))
                     (cons-fn (caddr expr))
                     (nprod (cp0-opt-walk prod))
                     (ncons (cp0-opt-walk cons-fn)))
                (if (cp0-call-values-reducible? nprod ncons)
                    (let ((reduced
                           (if (and (pair? (caddr nprod)) (memq (car (caddr nprod)) '(%values values)))
                               (let* ((vals (cdr (caddr nprod)))
                                      (vars (cadr ncons))
                                      (cbody (caddr ncons))
                                      (bindings (cp0-zip-bindings vars vals)))
                                 (list 'let bindings cbody))
                               (let ((val (caddr nprod))
                                     (var (car (cadr ncons)))
                                     (cbody (caddr ncons)))
                                 (list 'let (list (list var val)) cbody)))))
                      (cp0-opt-walk reduced))
                    (if (and (eq? nprod prod) (eq? ncons cons-fn))
                        expr
                        (list '%call-with-values nprod ncons))))
              expr))
         ((not)
          (if (and (pair? (cdr expr)) (null? (cddr expr)))
              (let* ((arg (cadr expr))
                     (narg (cp0-opt-walk arg)))
                (cond
                  ((cp0-memq-const-call? narg)
                   (cp0-lower-memq-bool (cadr narg) (cadr (caddr narg)) #f #t))
                  ((const? narg)
                   (let ((boxed (cp0-fold-expr-boxed 'not (list narg))))
                     (if boxed
                         (car boxed)
                         (if (eq? narg arg) expr (list 'not narg)))))
                  ((eq? narg arg) expr)
                  (else (list 'not narg))))
              expr))
         ((map for-each)
          (let* ((nop head)
                 (args (cdr expr))
                 (nargs (cp0-map-preserve-eq cp0-opt-walk args)))
            (if (and (pair? nargs) (pair? (cdr nargs)) (null? (cddr nargs))
                     (cp0-inlineable-unary-lambda? (car nargs)))
                (let* ((fn (car nargs))
                       (ls (cadr nargs))
                       (param (caadr fn))
                       (fbody (caddr fn)))
                  (if (eq? nop 'map)
                      (let ((loop-sym (unique-symbol "__cp0_map_loop_"))
                            (cur-sym (unique-symbol "__cp0_map_cur_"))
                            (acc-sym (unique-symbol "__cp0_map_acc_"))
                            (val-sym (unique-symbol "__cp0_map_val_")))
                        (cp0-opt-walk
                         (list 'letrec
                               (list (list loop-sym
                                           (list 'lambda (list cur-sym acc-sym)
                                                 (list 'if (list 'pair? cur-sym)
                                                       (list 'let (list (list val-sym (list 'let (list (list param (list 'car cur-sym))) fbody)))
                                                             (list loop-sym (list 'cdr cur-sym) (list 'cons val-sym acc-sym)))
                                                       (list 'reverse acc-sym)))))
                               (list loop-sym ls ''()))))
                      (let ((loop-sym (unique-symbol "__cp0_fe_loop_"))
                            (cur-sym (unique-symbol "__cp0_fe_cur_")))
                        (cp0-opt-walk
                         (list 'letrec
                               (list (list loop-sym
                                           (list 'lambda (list cur-sym)
                                                 (list 'if (list 'pair? cur-sym)
                                                       (list 'begin
                                                             (list 'let (list (list param (list 'car cur-sym))) fbody)
                                                             (list loop-sym (list 'cdr cur-sym)))
                                                       #f))))
                               (list loop-sym ls))))))
                (if (eq? nargs args)
                    expr
                    (cons nop nargs)))))
         (else
          (let* ((nop (if (symbol? head) head (cp0-opt-walk head)))
                 (args (cdr expr))
                 (nargs (if (pair? args) (cp0-map-preserve-eq cp0-opt-walk args) args)))
            (if (and (symbol? nop) (cp0-all-const-args? nargs))
                (let ((boxed (cp0-fold-expr-boxed nop nargs)))
                  (if boxed
                      (car boxed)
                      (if (and (eq? nop head) (eq? nargs args))
                          expr
                          (cons nop nargs))))
                (if (and (eq? nop head) (eq? nargs args))
                    expr
                    (cons nop nargs))))))))))

(define (cp0-opt ir)
  (cp0-opt-walk ir))

;;; -----------------------------------------------------------------------
;;; Small Accessor & Leaf Primitive Inlining (Issue #958)
;;; -----------------------------------------------------------------------

(define (cp0-collect-set!-vars expr acc)
  (cond
    ((not (pair? expr)) acc)
    ((eq? (car expr) 'quote) acc)
    ((and (eq? (car expr) 'set!) (pair? (cdr expr)) (symbol? (cadr expr)))
     (let ((acc1 (if (memq (cadr expr) acc) acc (cons (cadr expr) acc))))
       (if (pair? (cddr expr))
           (cp0-collect-set!-vars (caddr expr) acc1)
           acc1)))
    (else
     (cp0-collect-set!-vars (cdr expr) (cp0-collect-set!-vars (car expr) acc)))))

(define (cp0-collect-duplicate-defs defs)
  (cp0-collect-dup-defs-ht defs))

(define (cp0-declare-form? e)
  (and (pair? e) (eq? (car e) 'declare)))

(define (cp0-unwrap-accessor-body expr)
  (cond
    ((and (pair? expr) (eq? (car expr) 'begin) (pair? (cdr expr)))
     (let loop ((es (cdr expr)))
       (cond
         ((null? es) '(begin))
         ((cp0-declare-form? (car es)) (loop (cdr es)))
         ((null? (cdr es)) (cp0-unwrap-accessor-body (car es)))
         (else expr))))
    (else expr)))

(define (cp0-safe-accessor-prim? op)
  (case op
    ((car cdr caar cadr cdar cddr
      vector-ref vector-length string-length bytevector-length bytevector-u8-ref
      eq? eqv? pair? null? symbol? number? integer? fixnum? boolean?
      string? vector? bytevector? procedure? char? eof-object?
      not zero?)
     #t)
    (else #f)))

(define (cp0-proper-param-list? params)
  (and (list? params)
       (let ((n (length params)))
         (and (>= n 1) (<= n 2)))
       (let loop ((ps params))
         (or (null? ps)
             (and (symbol? (car ps))
                  (loop (cdr ps)))))))

(define (cp0-accessor-cost expr params self-name)
  (cond
    ((const? expr) 0)
    ((symbol? expr)
     (if (memq expr params) 0 #f))
    ((and (pair? expr) (list? expr))
     (let ((op (car expr)))
       (if (and (symbol? op)
                (not (eq? op self-name))
                (not (memq op params))
                (cp0-safe-accessor-prim? op))
           (let loop ((args (cdr expr)) (total 1))
             (cond
               ((> total 2) #f)
               ((null? args) total)
               (else
                (let ((c (cp0-accessor-cost (car args) params self-name)))
                  (if (or (not c) (> (+ total c) 2))
                      #f
                      (loop (cdr args) (+ total c)))))))
           #f)))
    (else #f)))

(define (cp0-collect-expr-ops expr acc)
  (cond
    ((const? expr) acc)
    ((symbol? expr) acc)
    ((pair? expr)
     (let ((op (car expr)))
       (let loop ((args (cdr expr))
                  (cur (if (and (symbol? op) (not (memq op acc)))
                           (cons op acc)
                           acc)))
         (if (null? args)
             cur
             (loop (cdr args) (cp0-collect-expr-ops (car args) cur))))))
    (else acc)))

(define (cp0-str-has-substr? str sub)
  (let ((slen (string-length str))
        (sublen (string-length sub)))
    (if (> sublen slen)
        #f
        (let loop ((i 0))
          (if (> (+ i sublen) slen)
              #f
              (let cmp ((j 0))
                (cond
                  ((= j sublen) #t)
                  ((char=? (string-ref str (+ i j)) (string-ref sub j)) (cmp (+ j 1)))
                  (else (loop (+ i 1))))))))))

(define (cp0-asm-or-runtime-stub-name? sym)
  (if (not (symbol? sym))
      #f
      (or (memq sym '(sys-clock-gettime-monotonic gc-current-heap-bytes gc-reclaim-if-over! sys-getenv current-jiffy jiffies-per-second))
          (let ((s (symbol->string sym)))
            (or (cp0-str-has-substr? s "%asm-")
                (cp0-str-has-substr? s "%sys-")
                (cp0-str-has-substr? s "%init-worker-tls")
                (cp0-str-has-substr? s "%synapse-safepoint-poll!")
                (cp0-str-has-substr? s "%safepoint-poll!"))))))

(define (cp0-inlineable-lambda? name rhs mutated-vars dup-defs)
  (and (symbol? name)
       (not (cp0-asm-or-runtime-stub-name? name))
       (not (memq name mutated-vars))
       (not (memq name dup-defs))
       (pair? rhs)
       (eq? (car rhs) 'lambda)
       (pair? (cdr rhs))
       (cp0-proper-param-list? (cadr rhs))
       (pair? (cddr rhs))
       (let* ((params (cadr rhs))
              (raw-body (cddr rhs))
              (clean-list (let strip ((es raw-body))
                            (if (and (pair? es) (cp0-declare-form? (car es)))
                                (strip (cdr es))
                                es)))
              (single-body (if (and (pair? clean-list) (null? (cdr clean-list)))
                               (cp0-unwrap-accessor-body (car clean-list))
                               #f))
              (cost (and single-body
                         (pair? single-body)
                         (cp0-accessor-cost single-body params name))))
         (and cost
              (<= cost 2)
              (list name params single-body (cp0-collect-expr-ops single-body '()))))))

(define (cp0-any-memq? needles haystack)
  (let loop ((ns needles))
    (and (pair? ns)
         (or (memq (car ns) haystack)
             (loop (cdr ns))))))

(define (cp0-filter-shadowed-env env names)
  (cond
    ((null? env) '())
    ((null? names) env)
    (else
     (let loop ((es env) (acc '()) (changed? #f))
       (cond
         ((null? es) (if changed? (reverse acc) env))
         ((memq (caar es) names) (loop (cdr es) acc #t))
         (else (loop (cdr es) (cons (car es) acc) changed?)))))))

(define (cp0-lambda-formal-syms formals)
  (let loop ((f formals) (acc '()))
    (cond
      ((null? f) acc)
      ((symbol? f) (cons f acc))
      ((pair? f)
       (if (symbol? (car f))
           (loop (cdr f) (cons (car f) acc))
           (loop (cdr f) acc)))
      (else acc))))

(define (cp0-subst-params expr subst)
  (cond
    ((const? expr) expr)
    ((symbol? expr)
     (let ((entry (assq expr subst)))
       (if entry (cdr entry) expr)))
    ((pair? expr)
     (cons (car expr)
           (map (lambda (a) (cp0-subst-params a subst)) (cdr expr))))
    (else expr)))

(define (cp0-all-atomic-exprs? args)
  (let loop ((as args))
    (or (null? as)
        (and (atomic-expr? (car as))
             (loop (cdr as))))))

(define (cp0-expand-accessor-call entry args shadowed)
  (let ((params (cadr entry))
        (body (caddr entry))
        (ops (cadddr entry)))
    (if (and (= (length args) (length params))
             (not (cp0-any-memq? ops shadowed)))
        (if (cp0-all-atomic-exprs? args)
            (cp0-subst-params body (let loop ((ps params) (as args) (acc '()))
                                     (if (null? ps)
                                         (reverse acc)
                                         (loop (cdr ps) (cdr as) (cons (cons (car ps) (car as)) acc)))))
            (let loop ((ps params) (as args) (bindings '()) (subst '()))
              (if (null? ps)
                  (let ((body-sub (cp0-subst-params body subst)))
                    (if (null? bindings)
                        body-sub
                        (list 'let (reverse bindings) body-sub)))
                  (let ((p (car ps))
                        (a (car as)))
                    (if (const? a)
                        (loop (cdr ps) (cdr as) bindings (cons (cons p a) subst))
                        (let ((tmp (unique-symbol "__cp0_inl_")))
                          (loop (cdr ps) (cdr as)
                                (cons (list tmp a) bindings)
                                (cons (cons p tmp) subst))))))))
        #f)))

(define (cp0-inline-walk-list es inline-env shadowed)
  (let loop ((rem es) (rev '()) (changed? #f))
    (if (null? rem)
        (if changed? (reverse rev) es)
        (let* ((e (car rem))
               (ne (cp0-inline-walk e inline-env shadowed)))
          (loop (cdr rem) (cons ne rev) (or changed? (not (eq? ne e))))))))

(define (cp0-harvest-defs defs base-env mutated-vars dup-defs shadowed)
  (let round-loop ((round 0) (cur-env base-env))
    (if (>= round 2)
        cur-env
        (let def-loop ((ds defs) (acc cur-env) (added? #f))
          (if (null? ds)
              (if added?
                  (round-loop (+ round 1) acc)
                  acc)
              (let ((d (car ds)))
                (if (and (pair? d) (eq? (car d) 'define) (pair? (cdr d)) (pair? (cddr d)) (symbol? (cadr d)))
                    (let ((name (cadr d))
                          (rhs (caddr d)))
                      (if (or (assq name acc)
                              (cp0-asm-or-runtime-stub-name? name)
                              (memq name mutated-vars)
                              (memq name dup-defs)
                              (not (and (pair? rhs)
                                        (eq? (car rhs) 'lambda)
                                        (pair? (cdr rhs))
                                        (cp0-proper-param-list? (cadr rhs)))))
                          (def-loop (cdr ds) acc added?)
                          (let* ((opt-rhs (cp0-inline-walk rhs acc shadowed))
                                 (info (cp0-inlineable-lambda? name opt-rhs mutated-vars dup-defs)))
                            (if info
                                (def-loop (cdr ds) (cons info acc) #t)
                                (def-loop (cdr ds) acc added?)))))
                    (def-loop (cdr ds) acc added?))))))))

(define (cp0-harvest-letrec-defs bindings base-env mutated-vars shadowed)
  (let loop ((bs bindings) (acc base-env))
    (if (null? bs)
        acc
        (let* ((b (car bs))
               (name (car b))
               (rhs (cadr b)))
          (if (or (memq name mutated-vars) (assq name acc))
              (loop (cdr bs) acc)
              (let* ((opt-rhs (cp0-inline-walk rhs acc shadowed))
                     (info (cp0-inlineable-lambda? name opt-rhs mutated-vars '())))
                (if info
                    (loop (cdr bs) (cons info acc))
                    (loop (cdr bs) acc))))))))

(define (cp0-inline-walk expr inline-env shadowed)
  (cond
    ((not (pair? expr)) expr)
    ((const? expr) expr)
    (else
     (let ((head (car expr)))
       (cond
         ((or (eq? head 'quote) (eq? head 'declare))
          expr)
         ((and (eq? head '%program) (pair? (cdr expr)) (pair? (cddr expr)))
          (let* ((defs (cadr expr))
                 (main-body (caddr expr))
                 (mutated (cp0-collect-set!-vars main-body (cp0-collect-set!-vars defs '())))
                 (dups (cp0-collect-duplicate-defs defs))
                 (prog-env (cp0-harvest-defs defs inline-env mutated dups shadowed))
                 (mask-pair (frontend-dirty-mask))
                 (mask-vec (and (pair? mask-pair) (car mask-pair)))
                 (main-dirty? (if (pair? mask-pair) (cdr mask-pair) #t))
                 (use-mask? (and (vector? mask-vec) (= (vector-length mask-vec) (length defs))))
                 (new-defs
                  (let dloop ((ds defs) (i 0) (rev '()) (changed? #f))
                    (if (null? ds)
                        (if changed? (reverse rev) defs)
                        (let ((d (car ds)))
                          (if (and use-mask? (not (vector-ref mask-vec i)))
                              (dloop (cdr ds) (+ i 1) (cons d rev) changed?)
                              (if (and (pair? d) (eq? (car d) 'define) (pair? (cdr d)) (pair? (cddr d)))
                                  (let* ((name (cadr d))
                                         (rhs (caddr d))
                                         (nrhs (cp0-inline-walk rhs prog-env shadowed))
                                         (nd (if (eq? nrhs rhs) d (list 'define name nrhs))))
                                    (dloop (cdr ds) (+ i 1) (cons nd rev) (or changed? (not (eq? nd d)))))
                                  (let ((nd (cp0-inline-walk d prog-env shadowed)))
                                    (dloop (cdr ds) (+ i 1) (cons nd rev) (or changed? (not (eq? nd d)))))))))))
                 (new-main (if main-dirty? (cp0-inline-walk main-body prog-env shadowed) main-body)))
            (if (and (eq? new-defs defs) (eq? new-main main-body))
                expr
                (list '%program new-defs new-main))))
         ((and (eq? head 'lambda) (pair? (cdr expr)))
          (let* ((formals (cadr expr))
                 (bodies (cddr expr))
                 (f-syms (cp0-lambda-formal-syms formals))
                 (inner-env (cp0-filter-shadowed-env inline-env f-syms))
                 (inner-shadow (append f-syms shadowed))
                 (new-bodies (cp0-inline-walk-list bodies inner-env inner-shadow)))
            (if (eq? new-bodies bodies)
                expr
                (cons 'lambda (cons formals new-bodies)))))
         ((and (eq? head 'let) (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
          (let* ((bindings (cadr expr))
                 (bodies (cddr expr))
                 (new-bindings
                  (let bloop ((bs bindings) (rev '()) (changed? #f))
                    (if (null? bs)
                        (if changed? (reverse rev) bindings)
                        (let* ((b (car bs))
                               (nrhs (cp0-inline-walk (cadr b) inline-env shadowed))
                               (nb (if (eq? nrhs (cadr b)) b (list (car b) nrhs))))
                          (bloop (cdr bs) (cons nb rev) (or changed? (not (eq? nb b))))))))
                 (bound-vars (map car* bindings))
                 (inner-env (cp0-filter-shadowed-env inline-env bound-vars))
                 (inner-shadow (append bound-vars shadowed))
                 (new-bodies (cp0-inline-walk-list bodies inner-env inner-shadow)))
            (if (and (eq? new-bindings bindings) (eq? new-bodies bodies))
                expr
                (cons 'let (cons new-bindings new-bodies)))))
         ((and (eq? head 'letrec) (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
          (let* ((bindings (cadr expr))
                 (bodies (cddr expr))
                 (bound-vars (map car* bindings))
                 (mutated (cp0-collect-set!-vars bodies (cp0-collect-set!-vars bindings '())))
                 (base-env (cp0-filter-shadowed-env inline-env bound-vars))
                 (inner-shadow (append bound-vars shadowed))
                 (rec-env (cp0-harvest-letrec-defs bindings base-env mutated inner-shadow))
                 (new-bindings
                  (let bloop ((bs bindings) (rev '()) (changed? #f))
                    (if (null? bs)
                        (if changed? (reverse rev) bindings)
                        (let* ((b (car bs))
                               (nrhs (cp0-inline-walk (cadr b) rec-env inner-shadow))
                               (nb (if (eq? nrhs (cadr b)) b (list (car b) nrhs))))
                          (bloop (cdr bs) (cons nb rev) (or changed? (not (eq? nb b))))))))
                 (new-bodies (cp0-inline-walk-list bodies rec-env inner-shadow)))
            (if (and (eq? new-bindings bindings) (eq? new-bodies bodies))
                expr
                (cons 'letrec (cons new-bindings new-bodies)))))
         ((and (eq? head 'set!) (pair? (cdr expr)) (pair? (cddr expr)))
          (let ((nval (cp0-inline-walk (caddr expr) inline-env shadowed)))
            (if (eq? nval (caddr expr))
                expr
                (list 'set! (cadr expr) nval))))
         ((memq head '(if begin))
          (let ((new-rest (cp0-inline-walk-list (cdr expr) inline-env shadowed)))
            (if (eq? new-rest (cdr expr))
                expr
                (cons head new-rest))))
         (else
          (let* ((new-op (if (symbol? head) head (cp0-inline-walk head inline-env shadowed)))
                 (new-args (cp0-inline-walk-list (cdr expr) inline-env shadowed))
                 (entry (and (symbol? head)
                             (assq head inline-env)))
                 (expanded (and entry (cp0-expand-accessor-call entry new-args shadowed))))
            (cond
              (expanded expanded)
              ((and (eq? new-op head) (eq? new-args (cdr expr))) expr)
              (else (cons new-op new-args))))))))))

(define (cp0-inline-accessors form)
  (cp0-inline-walk form '() '()))

(define (cp0-expr expr)
  (cp0-opt (cp0-inline-accessors expr)))

;;; Top-level entrypoint for CP0 optimization
(define (cp0-optimize form)
  (cp0-opt (cp0-inline-accessors form)))

;;; -----------------------------------------------------------------------
;;; General Cost/Use-Count Inliner & Hygienic Beta-Reduction (Issue #971)
;;; -----------------------------------------------------------------------

(define *cp0-inline-forced-max-cost* 4)
(define *cp0-inline-max-cost* 12)
(define *cp0-inline-single-use-max-cost* 36)
(define *cp0-inline-max-total-growth* 24)
(define *cp0-inline-unroll-max-cost* 16)

(define (cp0-proper-formal-list? params)
  (and (list? params)
       (<= (length params) 8)
       (let loop ((ps params) (seen '()))
         (cond
           ((null? ps) #t)
           ((and (symbol? (car ps)) (not (memq (car ps) seen)))
            (loop (cdr ps) (cons (car ps) seen)))
           (else #f)))))

(define (cp0-has-unsafe-inline-op? expr)
  (cond
    ((symbol? expr)
     (or (eq? expr '%num-args)
         (eq? expr '%get-rsp)
         (eq? expr '%get-rbp)
         (cp0-asm-or-runtime-stub-name? expr)))
    ((not (pair? expr)) #f)
    ((or (eq? (car expr) 'quote) (eq? (car expr) 'declare)) #f)
    ((eq? (car expr) '%proof-seal)
     (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
         (cp0-has-unsafe-inline-op? (cadddr expr))
         #f))
    ((memq (car expr)
           '(set! %num-args %get-rsp %get-rbp gc-collect! gc-minor-collect!
             call/cc %raw-call/cc dynamic-wind %with-handler
             with-exception-handler guard %cont-fun %cont-call
             %make-closure %make-closure-env %inline-asm error raise))
     #t)
    ((and (symbol? (car expr)) (cp0-asm-or-runtime-stub-name? (car expr)))
     #t)
    (else
     (or (cp0-has-unsafe-inline-op? (car expr))
         (cp0-has-unsafe-inline-op? (cdr expr))))))

(define (cp0-expr-cost-acc expr acc max-budget)
  (cond
    ((not acc) #f)
    ((> acc max-budget) #f)
    ((symbol? expr) acc)
    ((not (pair? expr)) acc)
    ((eq? (car expr) 'declare) acc)
    ((eq? (car expr) '%proof-seal)
     (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
         (cp0-expr-cost-acc (cadddr expr) acc max-budget)
         acc))
    ((eq? (car expr) 'quote)
     (if (and (pair? (cdr expr))
              (or (null? (cadr expr))
                  (symbol? (cadr expr))
                  (boolean? (cadr expr))
                  (number? (cadr expr))
                  (char? (cadr expr))))
         acc
         (let ((na (+ acc 1)))
           (if (> na max-budget) #f na))))
    ((eq? (car expr) 'if)
     (let ((c1 (cp0-expr-cost-acc (cadr expr) (+ acc 1) max-budget)))
       (if (not c1)
           #f
           (let ((c2 (cp0-expr-cost-acc (caddr expr) c1 max-budget)))
             (if (not c2)
                 #f
                 (if (null? (cdddr expr))
                     c2
                     (cp0-expr-cost-acc (cadddr expr) c2 max-budget)))))))
    ((eq? (car expr) 'begin)
     (let loop ((es (cdr expr)) (cur acc))
       (cond
         ((not cur) #f)
         ((null? es) cur)
         (else (loop (cdr es) (cp0-expr-cost-acc (car es) cur max-budget))))))
    ((memq (car expr) '(let letrec))
     (if (and (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
         (let* ((bs (cadr expr))
                (base (+ acc (length bs))))
           (if (> base max-budget)
               #f
               (let loop ((rem bs) (cur base))
                 (cond
                   ((not cur) #f)
                   ((null? rem)
                    (cp0-expr-cost-acc (caddr expr) cur max-budget))
                   (else
                    (loop (cdr rem)
                          (cp0-expr-cost-acc (cadar rem) cur max-budget)))))))
         #f))
    ((eq? (car expr) 'lambda)
     (if (and (pair? (cdr expr)) (pair? (cddr expr)))
         (let ((base (+ acc 4)))
           (if (> base max-budget)
               #f
               (cp0-expr-cost-acc (caddr expr) base max-budget)))
         #f))
    (else
     (let loop ((xs expr) (cur (+ acc 1)))
       (cond
         ((not cur) #f)
         ((> cur max-budget) #f)
         ((null? xs) cur)
         ((pair? xs)
          (loop (cdr xs) (cp0-expr-cost-acc (car xs) cur max-budget)))
         (else cur))))))

(define (cp0-expr-cost expr max-budget)
  (cp0-expr-cost-acc expr 0 max-budget))

(define (cp0-make-hash-table)
  (make-vector 512 '()))

(define (cp0-ht-idx sym)
  (modulo (symbol->hash-idx sym) 512))

(define (cp0-ht-ref ht sym)
  (let ((entry (assq sym (vector-ref ht (cp0-ht-idx sym)))))
    (if entry (cdr entry) #f)))

(define (cp0-ht-set! ht sym val)
  (let* ((idx (cp0-ht-idx sym))
         (bucket (vector-ref ht idx))
         (entry (assq sym bucket)))
    (if entry
        (set-cdr! entry val)
        (vector-set! ht idx (cons (cons sym val) bucket)))))

(define (cp0-ht-inc-stat! ht sym call-pos?)
  (let* ((idx (cp0-ht-idx sym))
         (bucket (vector-ref ht idx))
         (entry (assq sym bucket)))
    (if entry
        (let ((pair-val (cdr entry)))
          (set-car! pair-val (+ (car pair-val) 1))
          (if call-pos?
              (set-cdr! pair-val (+ (cdr pair-val) 1))))
        (vector-set! ht idx (cons (cons sym (cons 1 (if call-pos? 1 0))) bucket)))))

(define (cp0-collect-use-stats-walk expr ht call-pos?)
  (cond
    ((symbol? expr)
     (cp0-ht-inc-stat! ht expr call-pos?))
    ((not (pair? expr)) #f)
    ((or (eq? (car expr) 'quote) (eq? (car expr) 'declare)) #f)
    ((eq? (car expr) '%proof-seal)
     (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
         (cp0-collect-use-stats-walk (cadddr expr) ht call-pos?)
         #f))
    ((and (eq? (car expr) '%program) (pair? (cdr expr)) (pair? (cddr expr)))
     (for-each
       (lambda (d)
         (if (and (pair? d) (eq? (car d) 'define) (pair? (cdr d)) (pair? (cddr d)))
             (cp0-collect-use-stats-walk (caddr d) ht #f)
             (cp0-collect-use-stats-walk d ht #f)))
       (cadr expr))
     (cp0-collect-use-stats-walk (caddr expr) ht #f))
    ((and (eq? (car expr) 'lambda) (pair? (cdr expr)))
     (for-each (lambda (e) (cp0-collect-use-stats-walk e ht #f)) (cddr expr)))
    ((and (memq (car expr) '(let letrec)) (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
     (for-each (lambda (b) (cp0-collect-use-stats-walk (cadr b) ht #f)) (cadr expr))
     (for-each (lambda (e) (cp0-collect-use-stats-walk e ht #f)) (cddr expr)))
    ((and (eq? (car expr) 'set!) (pair? (cdr expr)) (pair? (cddr expr)))
     (cp0-ht-inc-stat! ht (cadr expr) #f)
     (cp0-collect-use-stats-walk (caddr expr) ht #f))
    ((memq (car expr) '(if begin))
     (for-each (lambda (e) (cp0-collect-use-stats-walk e ht #f)) (cdr expr)))
    (else
     (if (symbol? (car expr))
         (cp0-ht-inc-stat! ht (car expr) #t)
         (cp0-collect-use-stats-walk (car expr) ht #f))
     (for-each (lambda (e) (cp0-collect-use-stats-walk e ht #f)) (cdr expr)))))

(define (cp0-collect-use-counts expr)
  (let ((ht (cp0-make-hash-table)))
    (cp0-collect-use-stats-walk expr ht #f)
    ht))

(define (cp0-use-stat-total ht sym)
  (let ((p (cp0-ht-ref ht sym)))
    (if p (car p) 0)))

(define (cp0-use-stat-calls ht sym)
  (let ((p (cp0-ht-ref ht sym)))
    (if p (cdr p) 0)))

(define (cp0-collect-dup-defs-ht defs)
  (let ((seen (cp0-make-hash-table)))
    (let loop ((ds defs) (dups '()))
      (if (null? ds)
          dups
          (let ((d (car ds)))
            (if (and (pair? d) (eq? (car d) 'define) (pair? (cdr d)) (symbol? (cadr d)))
                (let ((name (cadr d)))
                  (if (cp0-ht-ref seen name)
                      (loop (cdr ds) (if (memq name dups) dups (cons name dups)))
                      (begin
                        (cp0-ht-set! seen name #t)
                        (loop (cdr ds) dups))))
                (loop (cdr ds) dups)))))))

(define (cp0-count-var-occurrences var expr)
  (cond
    ((symbol? expr) (if (eq? expr var) 1 0))
    ((not (pair? expr)) 0)
    ((or (eq? (car expr) 'quote) (eq? (car expr) 'declare)) 0)
    ((eq? (car expr) '%proof-seal)
     (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
         (cp0-count-var-occurrences var (cadddr expr))
         0))
    (else
     (+ (cp0-count-var-occurrences var (car expr))
        (cp0-count-var-occurrences var (cdr expr))))))

(define (cp0-collect-free-syms expr bound acc)
  (cond
    ((symbol? expr)
     (if (or (memq expr bound) (memq expr acc))
         acc
         (cons expr acc)))
    ((not (pair? expr)) acc)
    ((or (eq? (car expr) 'quote) (eq? (car expr) 'declare)) acc)
    ((eq? (car expr) '%proof-seal)
     (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
         (cp0-collect-free-syms (cadddr expr) bound acc)
         acc))
    ((and (eq? (car expr) 'lambda) (pair? (cdr expr)))
     (let ((nb (append (cp0-lambda-formal-syms (cadr expr)) bound)))
       (let loop ((es (cddr expr)) (cur acc))
         (if (null? es)
             cur
             (loop (cdr es) (cp0-collect-free-syms (car es) nb cur))))))
    ((and (eq? (car expr) 'let) (pair? (cdr expr)) (list? (cadr expr)))
     (let* ((bs (cadr expr))
            (cur1 (let loop ((xs bs) (cur acc))
                    (if (null? xs)
                        cur
                        (loop (cdr xs) (cp0-collect-free-syms (cadar xs) bound cur)))))
            (nb (append (map car* bs) bound)))
       (let loop ((es (cddr expr)) (cur cur1))
         (if (null? es)
             cur
             (loop (cdr es) (cp0-collect-free-syms (car es) nb cur))))))
    ((and (eq? (car expr) 'letrec) (pair? (cdr expr)) (list? (cadr expr)))
     (let* ((bs (cadr expr))
            (nb (append (map car* bs) bound))
            (cur1 (let loop ((xs bs) (cur acc))
                    (if (null? xs)
                        cur
                        (loop (cdr xs) (cp0-collect-free-syms (cadar xs) nb cur))))))
       (let loop ((es (cddr expr)) (cur cur1))
         (if (null? es)
             cur
             (loop (cdr es) (cp0-collect-free-syms (car es) nb cur))))))
    (else
     (let loop ((xs expr) (cur acc))
       (cond
         ((null? xs) cur)
         ((pair? xs)
          (loop (cdr xs) (cp0-collect-free-syms (car xs) bound cur)))
         (else
          (cp0-collect-free-syms xs bound cur)))))))

(define (cp0-fresh-inl-sym orig)
  (unique-symbol "__inl_v_"))

(define (cp0-alpha-rename-expr expr env)
  (cond
    ((symbol? expr)
     (let ((e (assq expr env)))
       (if e (cdr e) expr)))
    ((not (pair? expr)) expr)
    ((or (eq? (car expr) 'quote) (eq? (car expr) 'declare)) expr)
    ((eq? (car expr) '%proof-seal)
     (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
         (list '%proof-seal (cadr expr) (caddr expr) (cp0-alpha-rename-expr (cadddr expr) env))
         expr))
    ((and (eq? (car expr) 'lambda) (pair? (cdr expr)))
     (let* ((formals (cadr expr))
            (bodies (cddr expr))
            (ext-cell (cons env '()))
            (new-formals
             (let walk-f ((f formals))
               (cond
                 ((null? f) '())
                 ((symbol? f)
                  (let ((nf (cp0-fresh-inl-sym f)))
                    (set-car! ext-cell (cons (cons f nf) (car ext-cell)))
                    nf))
                 ((pair? f)
                  (let* ((p (car f))
                         (np (if (symbol? p) (cp0-fresh-inl-sym p) p)))
                    (if (symbol? p)
                        (set-car! ext-cell (cons (cons p np) (car ext-cell))))
                    (cons np (walk-f (cdr f)))))
                 (else f))))
            (nenv (car ext-cell))
            (new-bodies (map (lambda (e) (cp0-alpha-rename-expr e nenv)) bodies)))
       (cons 'lambda (cons new-formals new-bodies))))
    ((and (eq? (car expr) 'let) (pair? (cdr expr)) (list? (cadr expr)))
     (let* ((bindings (cadr expr))
            (bodies (cddr expr))
            (renamed-rhs (map (lambda (b) (cp0-alpha-rename-expr (cadr b) env)) bindings))
            (new-pairs (map (lambda (b) (cons (car b) (cp0-fresh-inl-sym (car b)))) bindings))
            (nenv (append new-pairs env))
            (new-bs (let bzip ((ps new-pairs) (rs renamed-rhs) (acc '()))
                      (if (null? ps)
                          (reverse acc)
                          (bzip (cdr ps) (cdr rs)
                                (cons (list (cdar ps) (car rs)) acc)))))
            (new-bodies (map (lambda (e) (cp0-alpha-rename-expr e nenv)) bodies)))
       (cons 'let (cons new-bs new-bodies))))
    ((and (eq? (car expr) 'letrec) (pair? (cdr expr)) (list? (cadr expr)))
     (let* ((bindings (cadr expr))
            (bodies (cddr expr))
            (new-pairs (map (lambda (b) (cons (car b) (cp0-fresh-inl-sym (car b)))) bindings))
            (nenv (append new-pairs env))
            (new-bs (let bzip ((ps new-pairs) (bs bindings) (acc '()))
                      (if (null? ps)
                          (reverse acc)
                          (bzip (cdr ps) (cdr bs)
                                (cons (list (cdar ps) (cp0-alpha-rename-expr (cadar bs) nenv)) acc)))))
            (new-bodies (map (lambda (e) (cp0-alpha-rename-expr e nenv)) bodies)))
       (cons 'letrec (cons new-bs new-bodies))))
    ((and (eq? (car expr) 'set!) (pair? (cdr expr)) (pair? (cddr expr)))
     (let* ((v (cadr expr))
            (e (assq v env))
            (nv (if e (cdr e) v)))
       (list 'set! nv (cp0-alpha-rename-expr (caddr expr) env))))
    (else
     (cons (cp0-alpha-rename-expr (car expr) env)
           (cp0-alpha-rename-expr (cdr expr) env)))))

(define (cp0-subst-expr expr subst)
  (if (null? subst)
      expr
      (cond
        ((symbol? expr)
         (let ((e (assq expr subst)))
           (if e (cdr e) expr)))
        ((not (pair? expr)) expr)
        ((or (eq? (car expr) 'quote) (eq? (car expr) 'declare)) expr)
        ((eq? (car expr) '%proof-seal)
         (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
             (list '%proof-seal (cadr expr) (caddr expr) (cp0-subst-expr (cadddr expr) subst))
             expr))
        (else
         (cons (cp0-subst-expr (car expr) subst)
               (cp0-subst-expr (cdr expr) subst))))))

(define (cp0-expand-beta-call params body args)
  (if (or (not (cp0-proper-formal-list? params))
          (not (= (length params) (length args)))
          (cp0-has-unsafe-inline-op? body))
      #f
      (let* ((param-map (map (lambda (p) (cons p (cp0-fresh-inl-sym p))) params))
             (renamed-body (cp0-alpha-rename-expr body param-map))
             (atomic-all? (cp0-all-atomic-exprs? args)))
        (let loop ((pm param-map) (as args) (subst '()) (bindings '()))
          (if (null? pm)
              (let ((body-sub (cp0-subst-expr renamed-body subst)))
                (if (null? bindings)
                    body-sub
                    (list 'let (reverse bindings) body-sub)))
              (let ((fp (cdar pm))
                    (arg (car as)))
                (cond
                  ((const? arg)
                   (loop (cdr pm) (cdr as) (cons (cons fp arg) subst) bindings))
                  ((and atomic-all?
                        (symbol? arg)
                        (<= (cp0-count-var-occurrences fp renamed-body) 1))
                   (loop (cdr pm) (cdr as) (cons (cons fp arg) subst) bindings))
                  (else
                   (loop (cdr pm) (cdr as) subst (cons (list fp arg) bindings))))))))))

(define (cp0-beta-reduce-walk expr)
  (cond
    ((not (pair? expr)) expr)
    ((or (eq? (car expr) 'quote) (eq? (car expr) 'declare)) expr)
    ((eq? (car expr) '%proof-seal)
     (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
         (let* ((inner (cadddr expr))
                (ninner (cp0-beta-reduce-walk inner)))
           (if (eq? ninner inner)
               expr
               (list '%proof-seal (cadr expr) (caddr expr) ninner)))
         expr))
    ((and (eq? (car expr) 'lambda) (pair? (cdr expr)))
     (let* ((formals (cadr expr))
            (bodies (cddr expr))
            (nbodies (cp0-map-preserve-eq cp0-beta-reduce-walk bodies)))
       (if (eq? nbodies bodies)
           expr
           (cons 'lambda (cons formals nbodies)))))
    ((and (memq (car expr) '(let letrec)) (pair? (cdr expr)) (list? (cadr expr)))
     (let* ((tag (car expr))
            (bs (cadr expr))
            (bodies (cddr expr))
            (nbs (cp0-map-preserve-eq
                   (lambda (b)
                     (let ((nv (cp0-beta-reduce-walk (cadr b))))
                       (if (eq? nv (cadr b)) b (list (car b) nv))))
                   bs))
            (nbodies (cp0-map-preserve-eq cp0-beta-reduce-walk bodies)))
       (if (and (eq? nbs bs) (eq? nbodies bodies))
           expr
           (cons tag (cons nbs nbodies)))))
    ((and (eq? (car expr) 'define) (pair? (cdr expr)) (pair? (cddr expr)))
     (let ((nv (cp0-beta-reduce-walk (caddr expr))))
       (if (eq? nv (caddr expr))
           expr
           (list 'define (cadr expr) nv))))
    ((and (eq? (car expr) '%program) (pair? (cdr expr)) (pair? (cddr expr)))
     (let* ((defs (cadr expr))
            (main (caddr expr))
            (ndefs (cp0-map-preserve-eq cp0-beta-reduce-walk defs))
            (nmain (cp0-beta-reduce-walk main)))
       (if (and (eq? ndefs defs) (eq? nmain main))
           expr
           (list '%program ndefs nmain))))
    (else
     (let* ((nop (cp0-beta-reduce-walk (car expr)))
            (nargs (cp0-map-preserve-eq cp0-beta-reduce-walk (cdr expr))))
       (if (and (pair? nop)
                (eq? (car nop) 'lambda)
                (pair? (cdr nop))
                (cp0-proper-formal-list? (cadr nop))
                (pair? (cddr nop))
                (null? (cdddr nop)))
           (let ((reduced (cp0-expand-beta-call (cadr nop) (caddr nop) nargs)))
             (if reduced
                 (cp0-beta-reduce-walk reduced)
                 (if (and (eq? nop (car expr)) (eq? nargs (cdr expr)))
                     expr
                     (cons nop nargs))))
           (if (and (eq? nop (car expr)) (eq? nargs (cdr expr)))
               expr
               (cons nop nargs)))))))

(define (cp0-map-preserve-eq fn lst)
  (let loop ((rem lst) (rev '()) (changed? #f))
    (if (null? rem)
        (if changed? (reverse rev) lst)
        (let* ((item (car rem))
               (nitem (fn item)))
          (loop (cdr rem) (cons nitem rev) (or changed? (not (eq? nitem item))))))))

(define (cp0-beta-reduce form)
  (cp0-beta-reduce-walk form))

(define (cp0-strip-body-declares raw-body)
  (let strip ((es raw-body))
    (if (and (pair? es) (cp0-declare-form? (car es)))
        (strip (cdr es))
        es)))

(define (cp0-self-tail-only-loop? fn-name params expr)
  (let ((body-expr (if (and (pair? expr) (null? (cdr expr))) (car expr) expr)))
    (and (occurs-in? fn-name expr)
         (let loop-check ((e expr) (tail? #t))
           (cond
             ((symbol? e) (not (eq? e fn-name)))
             ((not (pair? e)) #t)
             ((or (eq? (car e) 'quote) (eq? (car e) 'declare)) #t)
             ((eq? (car e) 'if)
              (and (loop-check (cadr e) #f)
                   (loop-check (caddr e) tail?)
                   (if (null? (cdddr e)) #t (loop-check (cadddr e) tail?))))
             ((eq? (car e) 'begin)
              (let bl ((es (cdr e)))
                (cond
                  ((null? es) #t)
                  ((null? (cdr es)) (loop-check (car es) tail?))
                  (else (and (loop-check (car es) #f) (bl (cdr es)))))))
             ((eq? (car e) 'let)
              (and (let bl ((bs (cadr e)))
                     (or (null? bs)
                         (and (loop-check (cadar bs) #f) (bl (cdr bs)))))
                   (if (memq fn-name (map car* (cadr e)))
                       #t
                       (loop-check (caddr e) tail?))))
             ((eq? (car e) 'lambda)
              (if (memq fn-name (cp0-lambda-formal-syms (cadr e)))
                  #t
                  (not (occurs-in? fn-name (cddr e)))))
             ((eq? (car e) fn-name)
              (and tail?
                   (let al ((as (cdr e)))
                     (or (null? as)
                         (and (loop-check (car as) #f) (al (cdr as)))))))
             (else
              (and (loop-check (car e) #f)
                   (let al ((as (cdr e)))
                     (or (null? as)
                         (and (loop-check (car as) #f) (al (cdr as))))))))))))

(define (cp0-general-inline-candidate name rhs mutated-vars dup-defs use-table local-scope?)
  (and (symbol? name)
       (not (cp0-asm-or-runtime-stub-name? name))
       (not (memq name mutated-vars))
       (not (memq name dup-defs))
       (pair? rhs)
       (eq? (car rhs) 'lambda)
       (pair? (cdr rhs))
       (cp0-proper-formal-list? (cadr rhs))
       (pair? (cddr rhs))
       (let* ((params (cadr rhs))
              (clean-list (cp0-strip-body-declares (cddr rhs)))
              (single-body (if (and (pair? clean-list) (null? (cdr clean-list)))
                               (cp0-unwrap-accessor-body (car clean-list))
                               #f)))
         (and single-body
              ;; Avoid inlining bare constant/identity placeholder stubs at top-level
              (or local-scope? (pair? single-body))
              (not (cp0-has-unsafe-inline-op? single-body))
              (let ((cost (cp0-expr-cost single-body *cp0-inline-single-use-max-cost*)))
                (and cost
                     (let* ((self-rec? (occurs-in? name single-body))
                            (u-total (cp0-use-stat-total use-table name))
                            (u-calls (cp0-use-stat-calls use-table name))
                            (frees (cp0-collect-free-syms single-body
                                                         (if self-rec? (cons name params) params)
                                                         '())))
                       (cond
                         (self-rec?
                          (and (<= cost *cp0-inline-unroll-max-cost*)
                               (not (and local-scope? (cp0-self-tail-only-loop? name params single-body)))
                               (list name params single-body frees 'recursive-1step cost)))
                         ((or (<= cost *cp0-inline-forced-max-cost*)
                              (and (= u-total 1) (= u-calls 1)
                                   (<= cost *cp0-inline-single-use-max-cost*))
                              (and (= u-calls 1) (not local-scope?)
                                   (<= cost *cp0-inline-single-use-max-cost*))
                              (and (>= u-calls 1)
                                   (<= u-calls 4)
                                   (<= cost *cp0-inline-max-cost*)
                                   (<= (* (- u-calls 1) cost) *cp0-inline-max-total-growth*)))
                          (list name params single-body frees 'normal cost))
                         (else #f)))))))))

(define (cp0-harvest-general-top-env defs mutated-vars dup-defs use-table)
  (let ((ht (cp0-make-hash-table)))
    (for-each
      (lambda (d)
        (if (and (pair? d) (eq? (car d) 'define) (pair? (cdr d)) (pair? (cddr d)) (symbol? (cadr d)))
            (let ((info (cp0-general-inline-candidate (cadr d) (caddr d) mutated-vars dup-defs use-table #f)))
              (if info
                  (cp0-ht-set! ht (cadr d) info)))))
      defs)
    ht))

(define (cp0-has-any-const-arg? args)
  (let loop ((as args))
    (and (pair? as)
         (or (const? (car as))
             (loop (cdr as))))))

(define (cp0-try-expand-general-entry entry args shadowed expanding-stack)
  (let ((name (car entry))
        (params (cadr entry))
        (body (caddr entry))
        (frees (cadddr entry))
        (mode (car (cddddr entry))))
    (cond
      ((memq name expanding-stack) #f)
      ((cp0-any-memq? frees shadowed) #f)
      ((eq? mode 'normal)
       (cp0-expand-beta-call params body args))
      ((and (eq? mode 'recursive-1step)
            (cp0-has-any-const-arg? args))
       (let ((trial (cp0-expand-beta-call params body args)))
         (if trial
             (let* ((simplified (cp0-opt trial))
                    (rec-count (cp0-count-var-occurrences name simplified)))
               (cond
                 ((= rec-count 0) simplified)
                 ((and (= rec-count 1) (cp0-all-const-args? args)) simplified)
                 (else #f)))
             #f)))
      (else #f))))

(define (cp0-general-lookup name local-env prog-ht shadowed)
  (and (symbol? name)
       (or (let ((loc (assq name local-env)))
             (and loc (cdr loc)))
           (and (not (memq name shadowed))
                prog-ht
                (cp0-ht-ref prog-ht name)))))

(define (cp0-general-inline-walk-list es local-env prog-ht shadowed use-table expanding)
  (cp0-map-preserve-eq
    (lambda (e) (cp0-general-inline-walk e local-env prog-ht shadowed use-table expanding))
    es))

(define (cp0-general-inline-walk expr local-env prog-ht shadowed use-table expanding)
  (cond
    ((not (pair? expr)) expr)
    ((const? expr) expr)
    (else
     (let ((head (car expr)))
       (cond
         ((or (eq? head 'quote) (eq? head 'declare)) expr)
         ((eq? head '%proof-seal)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
              (let* ((inner (cadddr expr))
                     (ninner (cp0-general-inline-walk inner local-env prog-ht shadowed use-table expanding)))
                (if (eq? ninner inner)
                    expr
                    (list '%proof-seal (cadr expr) (caddr expr) ninner)))
              expr))
         ((and (eq? head '%program) (pair? (cdr expr)) (pair? (cddr expr)))
          (let* ((defs (cadr expr))
                 (main-body (caddr expr))
                 (mutated (cp0-collect-set!-vars main-body (cp0-collect-set!-vars defs '())))
                 (dups (cp0-collect-dup-defs-ht defs))
                 (cur-use-table (cp0-collect-use-counts expr))
                 (cur-prog-ht (cp0-harvest-general-top-env defs mutated dups cur-use-table))
                 (new-defs
                  (cp0-map-preserve-eq
                    (lambda (d)
                      (if (and (pair? d) (eq? (car d) 'define) (pair? (cdr d)) (pair? (cddr d)))
                          (let* ((name (cadr d))
                                 (rhs (caddr d))
                                 ;; Conservative stack-root GC boundaries (%get-rsp) rely on callee stack frame deallocation
                                 (rhs-prog-ht (if (occurs-in? '%get-rsp rhs) #f cur-prog-ht))
                                 (rhs-loc-env (if (occurs-in? '%get-rsp rhs) '() local-env))
                                 (nrhs (cp0-general-inline-walk rhs rhs-loc-env rhs-prog-ht shadowed cur-use-table (list name))))
                            (if (eq? nrhs rhs) d (list 'define name nrhs)))
                          (cp0-general-inline-walk d local-env cur-prog-ht shadowed cur-use-table expanding)))
                    defs))
                 (new-main (cp0-general-inline-walk main-body local-env cur-prog-ht shadowed cur-use-table expanding)))
            (if (and (eq? new-defs defs) (eq? new-main main-body))
                expr
                (list '%program new-defs new-main))))
         ((and (eq? head 'lambda) (pair? (cdr expr)))
          (let* ((formals (cadr expr))
                 (bodies (cddr expr))
                 (f-syms (cp0-lambda-formal-syms formals))
                 (inner-loc-env (cp0-filter-shadowed-env local-env f-syms))
                 (inner-shadow (append f-syms shadowed))
                 (new-bodies (cp0-general-inline-walk-list bodies inner-loc-env prog-ht inner-shadow use-table expanding)))
            (if (eq? new-bodies bodies)
                expr
                (cons 'lambda (cons formals new-bodies)))))
         ((and (eq? head 'let) (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
          (let* ((bindings (cadr expr))
                 (bodies (cddr expr))
                 (new-bindings
                  (cp0-map-preserve-eq
                    (lambda (b)
                      (let ((nrhs (cp0-general-inline-walk (cadr b) local-env prog-ht shadowed use-table expanding)))
                        (if (eq? nrhs (cadr b)) b (list (car b) nrhs))))
                    bindings))
                 (bound-vars (map car* bindings))
                 (inner-shadow (append bound-vars shadowed))
                 (mutated (cp0-collect-set!-vars bodies '()))
                 (loc-use-table (if use-table use-table (cp0-collect-use-counts expr)))
                 (new-loc-entries
                  (let loop ((bs new-bindings) (acc '()))
                    (if (null? bs)
                        acc
                        (let* ((b (car bs))
                               (info (cp0-general-inline-candidate (car b) (cadr b) mutated '() loc-use-table #t)))
                          (if info
                              (loop (cdr bs) (cons (cons (car b) info) acc))
                              (loop (cdr bs) acc))))))
                 (inner-loc-env (append new-loc-entries (cp0-filter-shadowed-env local-env bound-vars)))
                 (new-bodies (cp0-general-inline-walk-list bodies inner-loc-env prog-ht inner-shadow loc-use-table expanding)))
            (if (and (eq? new-bindings bindings) (eq? new-bodies bodies))
                expr
                (cons 'let (cons new-bindings new-bodies)))))
         ((and (eq? head 'letrec) (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
          (let* ((bindings (cadr expr))
                 (bodies (cddr expr))
                 (bound-vars (map car* bindings))
                 (inner-shadow (append bound-vars shadowed))
                 (mutated (cp0-collect-set!-vars bodies (cp0-collect-set!-vars bindings '())))
                 (loc-use-table (if use-table use-table (cp0-collect-use-counts expr)))
                 (new-loc-entries
                  (let loop ((bs bindings) (acc '()))
                    (if (null? bs)
                        acc
                        (let* ((b (car bs))
                               (info (cp0-general-inline-candidate (car b) (cadr b) mutated '() loc-use-table #t)))
                          (if info
                              (loop (cdr bs) (cons (cons (car b) info) acc))
                              (loop (cdr bs) acc))))))
                 (inner-loc-env (append new-loc-entries (cp0-filter-shadowed-env local-env bound-vars)))
                 (new-bindings
                  (cp0-map-preserve-eq
                    (lambda (b)
                      (let* ((bname (car b))
                             (nrhs (cp0-general-inline-walk (cadr b) inner-loc-env prog-ht inner-shadow loc-use-table (cons bname expanding))))
                        (if (eq? nrhs (cadr b)) b (list bname nrhs))))
                    bindings))
                 (new-bodies (cp0-general-inline-walk-list bodies inner-loc-env prog-ht inner-shadow loc-use-table expanding)))
            (if (and (eq? new-bindings bindings) (eq? new-bodies bodies))
                expr
                (cons 'letrec (cons new-bindings new-bodies)))))
         ((and (eq? head 'set!) (pair? (cdr expr)) (pair? (cddr expr)))
          (let ((nval (cp0-general-inline-walk (caddr expr) local-env prog-ht shadowed use-table expanding)))
            (if (eq? nval (caddr expr))
                expr
                (list 'set! (cadr expr) nval))))
         ((memq head '(if begin))
          (let ((new-rest (cp0-general-inline-walk-list (cdr expr) local-env prog-ht shadowed use-table expanding)))
            (if (eq? new-rest (cdr expr))
                expr
                (cons head new-rest))))
         (else
          (let* ((new-op (if (symbol? head) head (cp0-general-inline-walk head local-env prog-ht shadowed use-table expanding)))
                 (new-args (cp0-general-inline-walk-list (cdr expr) local-env prog-ht shadowed use-table expanding)))
            (cond
              ;; Direct lambda beta-reduction: ((lambda (p ...) body) arg ...)
              ((and (pair? new-op)
                    (eq? (car new-op) 'lambda)
                    (pair? (cdr new-op))
                    (cp0-proper-formal-list? (cadr new-op))
                    (pair? (cddr new-op))
                    (null? (cdddr new-op)))
               (let ((reduced (cp0-expand-beta-call (cadr new-op) (caddr new-op) new-args)))
                 (if reduced
                     (cp0-general-inline-walk reduced local-env prog-ht shadowed use-table expanding)
                     (if (and (eq? new-op head) (eq? new-args (cdr expr)))
                         expr
                         (cons new-op new-args)))))
              ;; Named procedure inlining / 1-step constant recursion unroll
              ((symbol? head)
               (let* ((entry (cp0-general-lookup head local-env prog-ht shadowed))
                      (expanded (and entry (cp0-try-expand-general-entry entry new-args shadowed expanding))))
                 (cond
                   (expanded
                    (cp0-general-inline-walk expanded local-env prog-ht shadowed use-table (cons head expanding)))
                   ((and (eq? new-op head) (eq? new-args (cdr expr))) expr)
                   (else (cons new-op new-args)))))
              ((and (eq? new-op head) (eq? new-args (cdr expr))) expr)
              (else (cons new-op new-args))))))))))

(define (frontend-inline-pass form)
  (if (or (not (pair? form)) (const? form))
      form
      (let ((use-table (if (eq? (car form) '%program) #f (cp0-collect-use-counts form))))
        (cp0-general-inline-walk form '() #f '() use-table '()))))

;;; -----------------------------------------------------------------------
;;; List & Stream Loop Fusion / Deforestation Pass (Issue #978 / pass-049)
;;; -----------------------------------------------------------------------

(define *fusion-combinator-names*
  '(map filter fold fold-right for-each iota unfold
    stream-map stream-filter stream-fold stream-unfold
    stream-null? stream-car stream-cdr))

(define *fusion-pure-unary-prims*
  '(car cdr not null? pair? number? integer? fixnum? flonum?
    symbol? boolean? string? vector? zero? positive? negative?
    even? odd? abs string-length vector-length))

(define *fusion-pure-binary-prims*
  '(+ - * cons max min = < > <= >= eq? eqv?))

(define *fusion-side-effect-ops*
  '(set! set-car! set-cdr! vector-set! bytevector-u8-set!
    bytevector-u16-set! bytevector-u32-set! bytevector-u64-set!
    string-set! hashtable-set! hashtable-delete! hashtable-clear!
    hashtable-update! display write newline write-char write-string
    read read-char read-line open-input-file open-output-file
    close-input-port close-output-port delete-file exit
    error raise call/cc %raw-call/cc call-with-current-continuation
    dynamic-wind %with-handler with-exception-handler guard eval load
    gc-collect! gc-minor-collect!))

(define (fusion-unshadowed? sym shadowed)
  (and (symbol? sym) (not (memq sym shadowed))))

(define (fusion-has-side-effect? expr)
  (cond
    ((cp0-has-unsafe-inline-op? expr) #t)
    ((not (pair? expr)) #f)
    ((or (eq? (car expr) 'quote) (eq? (car expr) 'declare)) #f)
    ((eq? (car expr) '%proof-seal)
     (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
         (fusion-has-side-effect? (cadddr expr))
         #f))
    ((and (symbol? (car expr)) (memq (car expr) *fusion-side-effect-ops*)) #t)
    (else
     (or (fusion-has-side-effect? (car expr))
         (fusion-has-side-effect? (cdr expr))))))

(define (fusion-unary-lambda? expr)
  (and (pair? expr)
       (eq? (car expr) 'lambda)
       (pair? (cdr expr))
       (list? (cadr expr))
       (= (length (cadr expr)) 1)
       (symbol? (caadr expr))
       (pair? (cddr expr))
       (null? (cdddr expr))))

(define (fusion-binary-lambda? expr)
  (and (pair? expr)
       (eq? (car expr) 'lambda)
       (pair? (cdr expr))
       (list? (cadr expr))
       (= (length (cadr expr)) 2)
       (symbol? (caadr expr))
       (symbol? (cadadr expr))
       (not (eq? (caadr expr) (cadadr expr)))
       (pair? (cddr expr))
       (null? (cdddr expr))))

(define (fusion-pure-unary? fn shadowed)
  (cond
    ((symbol? fn)
     (and (not (memq fn shadowed))
          (if (memq fn *fusion-pure-unary-prims*) #t #f)))
    ((fusion-unary-lambda? fn)
     (not (fusion-has-side-effect? (caddr fn))))
    (else #f)))

(define (fusion-pure-binary? fn shadowed)
  (cond
    ((symbol? fn)
     (and (not (memq fn shadowed))
          (if (memq fn *fusion-pure-binary-prims*) #t #f)))
    ((fusion-binary-lambda? fn)
     (not (fusion-has-side-effect? (caddr fn))))
    (else #f)))

(define (fusion-apply-unary fn arg)
  (if (fusion-unary-lambda? fn)
      (let ((param (caadr fn))
            (body (caddr fn)))
        (if (symbol? arg)
            (cp0-alpha-rename-expr body (list (cons param arg)))
            (let ((tmp (cp0-fresh-inl-sym 'arg)))
              (list 'let
                    (list (list tmp arg))
                    (cp0-alpha-rename-expr body (list (cons param tmp)))))))
      (list fn arg)))

(define (fusion-apply-binary fn a b)
  (if (fusion-binary-lambda? fn)
      (let ((p1 (caadr fn))
            (p2 (cadadr fn))
            (body (caddr fn)))
        (cond
          ((and (symbol? a) (symbol? b))
           (cp0-alpha-rename-expr body (list (cons p1 a) (cons p2 b))))
          ((symbol? a)
           (let ((t2 (cp0-fresh-inl-sym 'arg2)))
             (list 'let
                   (list (list t2 b))
                   (cp0-alpha-rename-expr body (list (cons p1 a) (cons p2 t2))))))
          ((symbol? b)
           (let ((t1 (cp0-fresh-inl-sym 'arg1)))
             (list 'let
                   (list (list t1 a))
                   (cp0-alpha-rename-expr body (list (cons p1 t1) (cons p2 b))))))
          (else
           (let ((t1 (cp0-fresh-inl-sym 'arg1))
                 (t2 (cp0-fresh-inl-sym 'arg2)))
             (list 'let
                   (list (list t1 a) (list t2 b))
                   (cp0-alpha-rename-expr body (list (cons p1 t1) (cons p2 t2))))))))
      (list fn a b)))

(define (fusion-var-in-closure? var expr)
  (cond
    ((not (pair? expr)) #f)
    ((or (eq? (car expr) 'quote) (eq? (car expr) 'declare)) #f)
    ((eq? (car expr) '%proof-seal)
     (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
         (fusion-var-in-closure? var (cadddr expr))
         #f))
    ((eq? (car expr) 'lambda)
     (if (cp0-var-free-in? var expr) #t #f))
    ((and (eq? (car expr) 'letrec) (pair? (cdr expr)))
     (if (or (cp0-var-free-in? var (cadr expr))
             (fusion-var-in-closure? var (cddr expr)))
         #t
         #f))
    (else
     (or (fusion-var-in-closure? var (car expr))
         (fusion-var-in-closure? var (cdr expr))))))

(define (fusion-call-match? expr name argc shadowed)
  (and (pair? expr)
       (eq? (car expr) name)
       (fusion-unshadowed? name shadowed)
       (list? expr)
       (= (length expr) (+ argc 1))))

(define (fusion-fusible-producer? expr shadowed)
  (or (fusion-call-match? expr 'map 2 shadowed)
      (fusion-call-match? expr 'filter 2 shadowed)
      (fusion-call-match? expr 'iota 1 shadowed)
      (fusion-call-match? expr 'stream-map 2 shadowed)
      (fusion-call-match? expr 'stream-filter 2 shadowed)))

(define (fusion-stream-ops-unshadowed? shadowed)
  (and (fusion-unshadowed? 'stream-null? shadowed)
       (fusion-unshadowed? 'stream-car shadowed)
       (fusion-unshadowed? 'stream-cdr shadowed)))

(define (fusion-list-ops-unshadowed? shadowed)
  (and (fusion-unshadowed? 'null? shadowed)
       (fusion-unshadowed? 'car shadowed)
       (fusion-unshadowed? 'cdr shadowed)))

(define (fusion-try-rewrite-call expr shadowed)
  (cond
    ;; 1. (map f (map g xs)) -> (map (lambda (x) (f (g x))) xs)
    ((and (fusion-call-match? expr 'map 2 shadowed)
          (fusion-call-match? (caddr expr) 'map 2 shadowed))
     (let ((f (cadr expr))
           (inner (caddr expr)))
       (let ((g (cadr inner))
             (xs (caddr inner)))
         (if (and (fusion-pure-unary? f shadowed)
                  (fusion-pure-unary? g shadowed))
             (let ((x (cp0-fresh-inl-sym 'x)))
               (list 'map
                     (list 'lambda (list x) (fusion-apply-unary f (fusion-apply-unary g x)))
                     xs))
             #f))))
    ;; 2. (filter p (filter q xs)) -> (filter (lambda (x) (if (q x) (p x) #f)) xs)
    ((and (fusion-call-match? expr 'filter 2 shadowed)
          (fusion-call-match? (caddr expr) 'filter 2 shadowed))
     (let ((p (cadr expr))
           (inner (caddr expr)))
       (let ((q (cadr inner))
             (xs (caddr inner)))
         (if (and (fusion-pure-unary? p shadowed)
                  (fusion-pure-unary? q shadowed))
             (let ((x (cp0-fresh-inl-sym 'x)))
               (list 'filter
                     (list 'lambda (list x)
                           (list 'if (fusion-apply-unary q x) (fusion-apply-unary p x) #f))
                     xs))
             #f))))
    ;; 3a0. (fold k z (filter p (map f xs))) -> single zero-alloc tail loop
    ((and (fusion-call-match? expr 'fold 3 shadowed)
          (fusion-list-ops-unshadowed? shadowed)
          (fusion-call-match? (cadddr expr) 'filter 2 shadowed)
          (fusion-call-match? (caddr (cadddr expr)) 'map 2 shadowed))
     (let ((k (cadr expr))
           (z (caddr expr))
           (flt (cadddr expr)))
       (let ((p (cadr flt))
             (mp (caddr flt)))
         (let ((f (cadr mp))
               (xs (caddr mp)))
           (if (and (fusion-pure-binary? k shadowed)
                    (fusion-pure-unary? p shadowed)
                    (fusion-pure-unary? f shadowed))
               (let ((loop-id (cp0-fresh-inl-sym 'floop))
                     (xs-id (cp0-fresh-inl-sym 'xs))
                     (acc-id (cp0-fresh-inl-sym 'acc))
                     (mapped-id (cp0-fresh-inl-sym 'mv)))
                 (list 'letrec
                       (list
                         (list loop-id
                               (list 'lambda (list xs-id acc-id)
                                     (list 'if (list 'null? xs-id)
                                           acc-id
                                           (list 'let (list (list mapped-id (fusion-apply-unary f (list 'car xs-id))))
                                                 (list loop-id
                                                       (list 'cdr xs-id)
                                                       (list 'if (fusion-apply-unary p mapped-id)
                                                             (fusion-apply-binary k mapped-id acc-id)
                                                             acc-id)))))))
                       (list loop-id xs z)))
               #f)))))
    ;; 3a1. (fold k z (map f (iota n))) -> zero-alloc counter loop
    ((and (fusion-call-match? expr 'fold 3 shadowed)
          (fusion-unshadowed? '< shadowed)
          (fusion-unshadowed? '+ shadowed)
          (fusion-call-match? (cadddr expr) 'map 2 shadowed)
          (fusion-call-match? (caddr (cadddr expr)) 'iota 1 shadowed))
     (let ((k (cadr expr))
           (z (caddr expr))
           (mp (cadddr expr)))
       (let ((f (cadr mp))
             (n-expr (cadr (caddr mp))))
         (if (and (fusion-pure-binary? k shadowed)
                  (fusion-pure-unary? f shadowed))
             (let ((n-id (cp0-fresh-inl-sym 'n))
                   (loop-id (cp0-fresh-inl-sym 'iloop))
                   (i-id (cp0-fresh-inl-sym 'i))
                   (acc-id (cp0-fresh-inl-sym 'acc)))
               (list 'let (list (list n-id n-expr))
                     (list 'letrec
                           (list
                             (list loop-id
                                   (list 'lambda (list i-id acc-id)
                                         (list 'if (list '< i-id n-id)
                                               (list loop-id
                                                     (list '+ i-id 1)
                                                     (fusion-apply-binary k (fusion-apply-unary f i-id) acc-id))
                                               acc-id))))
                           (list loop-id 0 z))))
             #f))))
    ;; 3a2. (fold k z (filter p (iota n))) -> zero-alloc counter loop
    ((and (fusion-call-match? expr 'fold 3 shadowed)
          (fusion-unshadowed? '< shadowed)
          (fusion-unshadowed? '+ shadowed)
          (fusion-call-match? (cadddr expr) 'filter 2 shadowed)
          (fusion-call-match? (caddr (cadddr expr)) 'iota 1 shadowed))
     (let ((k (cadr expr))
           (z (caddr expr))
           (flt (cadddr expr)))
       (let ((p (cadr flt))
             (n-expr (cadr (caddr flt))))
         (if (and (fusion-pure-binary? k shadowed)
                  (fusion-pure-unary? p shadowed))
             (let ((n-id (cp0-fresh-inl-sym 'n))
                   (loop-id (cp0-fresh-inl-sym 'iloop))
                   (i-id (cp0-fresh-inl-sym 'i))
                   (acc-id (cp0-fresh-inl-sym 'acc)))
               (list 'let (list (list n-id n-expr))
                     (list 'letrec
                           (list
                             (list loop-id
                                   (list 'lambda (list i-id acc-id)
                                         (list 'if (list '< i-id n-id)
                                               (list loop-id
                                                     (list '+ i-id 1)
                                                     (list 'if (fusion-apply-unary p i-id)
                                                           (fusion-apply-binary k i-id acc-id)
                                                           acc-id))
                                               acc-id))))
                           (list loop-id 0 z))))
             #f))))
    ;; 3a. (fold k z (map f xs)) -> single tail-recursive letrec loop
    ((and (fusion-call-match? expr 'fold 3 shadowed)
          (fusion-list-ops-unshadowed? shadowed)
          (fusion-call-match? (cadddr expr) 'map 2 shadowed))
     (let ((k (cadr expr))
           (z (caddr expr))
           (prod (cadddr expr)))
       (let ((f (cadr prod))
             (xs (caddr prod)))
         (if (and (fusion-pure-binary? k shadowed)
                  (fusion-pure-unary? f shadowed))
             (let ((loop-id (cp0-fresh-inl-sym 'floop))
                   (xs-id (cp0-fresh-inl-sym 'xs))
                   (acc-id (cp0-fresh-inl-sym 'acc)))
               (list 'letrec
                     (list
                       (list loop-id
                             (list 'lambda (list xs-id acc-id)
                                   (list 'if (list 'null? xs-id)
                                         acc-id
                                         (list loop-id
                                               (list 'cdr xs-id)
                                               (fusion-apply-binary
                                                 k
                                                 (fusion-apply-unary f (list 'car xs-id))
                                                 acc-id))))))
                     (list loop-id xs z)))
             #f))))
    ;; 3b. (fold k z (filter p xs)) -> single tail-recursive letrec loop
    ((and (fusion-call-match? expr 'fold 3 shadowed)
          (fusion-list-ops-unshadowed? shadowed)
          (fusion-call-match? (cadddr expr) 'filter 2 shadowed))
     (let ((k (cadr expr))
           (z (caddr expr))
           (prod (cadddr expr)))
       (let ((p (cadr prod))
             (xs (caddr prod)))
         (if (and (fusion-pure-binary? k shadowed)
                  (fusion-pure-unary? p shadowed))
             (let ((loop-id (cp0-fresh-inl-sym 'floop))
                   (xs-id (cp0-fresh-inl-sym 'xs))
                   (acc-id (cp0-fresh-inl-sym 'acc))
                   (elem-id (cp0-fresh-inl-sym 'el)))
               (list 'letrec
                     (list
                       (list loop-id
                             (list 'lambda (list xs-id acc-id)
                                   (list 'if (list 'null? xs-id)
                                         acc-id
                                         (list 'let (list (list elem-id (list 'car xs-id)))
                                               (list loop-id
                                                     (list 'cdr xs-id)
                                                     (list 'if (fusion-apply-unary p elem-id)
                                                           (fusion-apply-binary k elem-id acc-id)
                                                           acc-id)))))))
                     (list loop-id xs z)))
             #f))))
    ;; 3c. (fold k z (iota n)) -> zero-alloc integer counter loop
    ((and (fusion-call-match? expr 'fold 3 shadowed)
          (fusion-unshadowed? '< shadowed)
          (fusion-unshadowed? '+ shadowed)
          (fusion-call-match? (cadddr expr) 'iota 1 shadowed))
     (let ((k (cadr expr))
           (z (caddr expr))
           (prod (cadddr expr)))
       (let ((n-expr (cadr prod)))
         (if (fusion-pure-binary? k shadowed)
             (let ((n-id (cp0-fresh-inl-sym 'n))
                   (loop-id (cp0-fresh-inl-sym 'iloop))
                   (i-id (cp0-fresh-inl-sym 'i))
                   (acc-id (cp0-fresh-inl-sym 'acc)))
               (list 'let (list (list n-id n-expr))
                     (list 'letrec
                           (list
                             (list loop-id
                                   (list 'lambda (list i-id acc-id)
                                         (list 'if (list '< i-id n-id)
                                               (list loop-id
                                                     (list '+ i-id 1)
                                                     (fusion-apply-binary k i-id acc-id))
                                               acc-id))))
                           (list loop-id 0 z))))
             #f))))
    ;; 4a0. (for-each f (filter p (map g xs))) -> direct loop (g & p pure, f arbitrary)
    ((and (fusion-call-match? expr 'for-each 2 shadowed)
          (fusion-list-ops-unshadowed? shadowed)
          (fusion-call-match? (caddr expr) 'filter 2 shadowed)
          (fusion-call-match? (caddr (caddr expr)) 'map 2 shadowed))
     (let ((f (cadr expr))
           (flt (caddr expr)))
       (let ((p (cadr flt))
             (mp (caddr flt)))
         (let ((g (cadr mp))
               (xs (caddr mp)))
           (if (and (fusion-pure-unary? p shadowed)
                    (fusion-pure-unary? g shadowed))
               (let ((loop-id (cp0-fresh-inl-sym 'feloop))
                     (xs-id (cp0-fresh-inl-sym 'xs))
                     (mapped-id (cp0-fresh-inl-sym 'mv))
                     (fn-expr (if (or (symbol? f) (fusion-unary-lambda? f))
                                  f
                                  #f)))
                 (if fn-expr
                     (list 'letrec
                           (list
                             (list loop-id
                                   (list 'lambda (list xs-id)
                                         (list 'if (list 'null? xs-id)
                                               (list 'if #f #f)
                                               (list 'let (list (list mapped-id (fusion-apply-unary g (list 'car xs-id))))
                                                     (list 'begin
                                                           (list 'if (fusion-apply-unary p mapped-id)
                                                                 (fusion-apply-unary fn-expr mapped-id)
                                                                 (list 'if #f #f))
                                                           (list loop-id (list 'cdr xs-id))))))))
                           (list loop-id xs))
                     (let ((fn-id (cp0-fresh-inl-sym 'fn)))
                       (list 'let (list (list fn-id f))
                             (list 'letrec
                                   (list
                                     (list loop-id
                                           (list 'lambda (list xs-id)
                                                 (list 'if (list 'null? xs-id)
                                                       (list 'if #f #f)
                                                       (list 'let (list (list mapped-id (fusion-apply-unary g (list 'car xs-id))))
                                                             (list 'begin
                                                                   (list 'if (fusion-apply-unary p mapped-id)
                                                                         (list fn-id mapped-id)
                                                                         (list 'if #f #f))
                                                                   (list loop-id (list 'cdr xs-id))))))))
                                   (list loop-id xs))))))
               #f)))))
    ;; 4a. (for-each f (map g xs)) -> direct loop (g pure, f arbitrary)
    ((and (fusion-call-match? expr 'for-each 2 shadowed)
          (fusion-list-ops-unshadowed? shadowed)
          (fusion-call-match? (caddr expr) 'map 2 shadowed))
     (let ((f (cadr expr))
           (prod (caddr expr)))
       (let ((g (cadr prod))
             (xs (caddr prod)))
         (if (fusion-pure-unary? g shadowed)
             (let ((loop-id (cp0-fresh-inl-sym 'feloop))
                   (xs-id (cp0-fresh-inl-sym 'xs))
                   (fn-expr (if (or (symbol? f) (fusion-unary-lambda? f))
                                f
                                #f)))
               (if fn-expr
                   (list 'letrec
                         (list
                           (list loop-id
                                 (list 'lambda (list xs-id)
                                       (list 'if (list 'null? xs-id)
                                             (list 'if #f #f)
                                             (list 'begin
                                                   (fusion-apply-unary fn-expr (fusion-apply-unary g (list 'car xs-id)))
                                                   (list loop-id (list 'cdr xs-id)))))))
                         (list loop-id xs))
                   (let ((fn-id (cp0-fresh-inl-sym 'fn)))
                     (list 'let (list (list fn-id f))
                           (list 'letrec
                                 (list
                                   (list loop-id
                                         (list 'lambda (list xs-id)
                                               (list 'if (list 'null? xs-id)
                                                     (list 'if #f #f)
                                                     (list 'begin
                                                           (list fn-id (fusion-apply-unary g (list 'car xs-id)))
                                                           (list loop-id (list 'cdr xs-id)))))))
                                 (list loop-id xs))))))
             #f))))
    ;; 4b. (for-each f (filter p xs)) -> direct loop (p pure, f arbitrary)
    ((and (fusion-call-match? expr 'for-each 2 shadowed)
          (fusion-list-ops-unshadowed? shadowed)
          (fusion-call-match? (caddr expr) 'filter 2 shadowed))
     (let ((f (cadr expr))
           (prod (caddr expr)))
       (let ((p (cadr prod))
             (xs (caddr prod)))
         (if (fusion-pure-unary? p shadowed)
             (let ((loop-id (cp0-fresh-inl-sym 'feloop))
                   (xs-id (cp0-fresh-inl-sym 'xs))
                   (elem-id (cp0-fresh-inl-sym 'el))
                   (fn-expr (if (or (symbol? f) (fusion-unary-lambda? f))
                                f
                                #f)))
               (if fn-expr
                   (list 'letrec
                         (list
                           (list loop-id
                                 (list 'lambda (list xs-id)
                                       (list 'if (list 'null? xs-id)
                                             (list 'if #f #f)
                                             (list 'let (list (list elem-id (list 'car xs-id)))
                                                   (list 'begin
                                                         (list 'if (fusion-apply-unary p elem-id)
                                                               (fusion-apply-unary fn-expr elem-id)
                                                               (list 'if #f #f))
                                                         (list loop-id (list 'cdr xs-id))))))))
                         (list loop-id xs))
                   (let ((fn-id (cp0-fresh-inl-sym 'fn)))
                     (list 'let (list (list fn-id f))
                           (list 'letrec
                                 (list
                                   (list loop-id
                                         (list 'lambda (list xs-id)
                                               (list 'if (list 'null? xs-id)
                                                     (list 'if #f #f)
                                                     (list 'let (list (list elem-id (list 'car xs-id)))
                                                           (list 'begin
                                                                 (list 'if (fusion-apply-unary p elem-id)
                                                                       (list fn-id elem-id)
                                                                       (list 'if #f #f))
                                                                 (list loop-id (list 'cdr xs-id))))))))
                                 (list loop-id xs))))))
             #f))))
    ;; 5a. (stream-map f (stream-map g s)) -> (stream-map (lambda (x) (f (g x))) s)
    ((and (fusion-call-match? expr 'stream-map 2 shadowed)
          (fusion-call-match? (caddr expr) 'stream-map 2 shadowed))
     (let ((f (cadr expr))
           (inner (caddr expr)))
       (let ((g (cadr inner))
             (s (caddr inner)))
         (if (and (fusion-pure-unary? f shadowed)
                  (fusion-pure-unary? g shadowed))
             (let ((x (cp0-fresh-inl-sym 'sx)))
               (list 'stream-map
                     (list 'lambda (list x) (fusion-apply-unary f (fusion-apply-unary g x)))
                     s))
             #f))))
    ;; 5b. (stream-filter p (stream-filter q s)) -> (stream-filter (lambda (x) (if (q x) (p x) #f)) s)
    ((and (fusion-call-match? expr 'stream-filter 2 shadowed)
          (fusion-call-match? (caddr expr) 'stream-filter 2 shadowed))
     (let ((p (cadr expr))
           (inner (caddr expr)))
       (let ((q (cadr inner))
             (s (caddr inner)))
         (if (and (fusion-pure-unary? p shadowed)
                  (fusion-pure-unary? q shadowed))
             (let ((x (cp0-fresh-inl-sym 'sx)))
               (list 'stream-filter
                     (list 'lambda (list x)
                           (list 'if (fusion-apply-unary q x) (fusion-apply-unary p x) #f))
                     s))
             #f))))
    ;; 5c0. (stream-fold k base (stream-filter p (stream-map f s))) -> demand-driven pull loop
    ((and (fusion-call-match? expr 'stream-fold 3 shadowed)
          (fusion-stream-ops-unshadowed? shadowed)
          (fusion-call-match? (cadddr expr) 'stream-filter 2 shadowed)
          (fusion-call-match? (caddr (cadddr expr)) 'stream-map 2 shadowed))
     (let ((k (cadr expr))
           (base (caddr expr))
           (flt (cadddr expr)))
       (let ((p (cadr flt))
             (mp (caddr flt)))
         (let ((f (cadr mp))
               (s (caddr mp)))
           (if (and (fusion-pure-binary? k shadowed)
                    (fusion-pure-unary? p shadowed)
                    (fusion-pure-unary? f shadowed))
               (let ((loop-id (cp0-fresh-inl-sym 'sloop))
                     (s-id (cp0-fresh-inl-sym 's))
                     (acc-id (cp0-fresh-inl-sym 'acc))
                     (mapped-id (cp0-fresh-inl-sym 'mv)))
                 (list 'letrec
                       (list
                         (list loop-id
                               (list 'lambda (list s-id acc-id)
                                     (list 'if (list 'stream-null? s-id)
                                           acc-id
                                           (list 'let (list (list mapped-id (fusion-apply-unary f (list 'stream-car s-id))))
                                                 (list loop-id
                                                       (list 'stream-cdr s-id)
                                                       (list 'if (fusion-apply-unary p mapped-id)
                                                             (fusion-apply-binary k acc-id mapped-id)
                                                             acc-id)))))))
                       (list loop-id s base)))
               #f)))))
    ;; 5c. (stream-fold k base (stream-map f s)) -> pull loop calling (k acc (f (stream-car s)))
    ((and (fusion-call-match? expr 'stream-fold 3 shadowed)
          (fusion-stream-ops-unshadowed? shadowed)
          (fusion-call-match? (cadddr expr) 'stream-map 2 shadowed))
     (let ((k (cadr expr))
           (base (caddr expr))
           (prod (cadddr expr)))
       (let ((f (cadr prod))
             (s (caddr prod)))
         (if (and (fusion-pure-binary? k shadowed)
                  (fusion-pure-unary? f shadowed))
             (let ((loop-id (cp0-fresh-inl-sym 'sloop))
                   (s-id (cp0-fresh-inl-sym 's))
                   (acc-id (cp0-fresh-inl-sym 'acc)))
               (list 'letrec
                     (list
                       (list loop-id
                             (list 'lambda (list s-id acc-id)
                                   (list 'if (list 'stream-null? s-id)
                                         acc-id
                                         (list loop-id
                                               (list 'stream-cdr s-id)
                                               (fusion-apply-binary
                                                 k
                                                 acc-id
                                                 (fusion-apply-unary f (list 'stream-car s-id))))))))
                     (list loop-id s base)))
             #f))))
    ;; 5d. (stream-fold k base (stream-filter p s)) -> pull loop calling (k acc el) when (p el)
    ((and (fusion-call-match? expr 'stream-fold 3 shadowed)
          (fusion-stream-ops-unshadowed? shadowed)
          (fusion-call-match? (cadddr expr) 'stream-filter 2 shadowed))
     (let ((k (cadr expr))
           (base (caddr expr))
           (prod (cadddr expr)))
       (let ((p (cadr prod))
             (s (caddr prod)))
         (if (and (fusion-pure-binary? k shadowed)
                  (fusion-pure-unary? p shadowed))
             (let ((loop-id (cp0-fresh-inl-sym 'sloop))
                   (s-id (cp0-fresh-inl-sym 's))
                   (acc-id (cp0-fresh-inl-sym 'acc))
                   (elem-id (cp0-fresh-inl-sym 'el)))
               (list 'letrec
                     (list
                       (list loop-id
                             (list 'lambda (list s-id acc-id)
                                   (list 'if (list 'stream-null? s-id)
                                         acc-id
                                         (list 'let (list (list elem-id (list 'stream-car s-id)))
                                               (list loop-id
                                                     (list 'stream-cdr s-id)
                                                     (list 'if (fusion-apply-unary p elem-id)
                                                           (fusion-apply-binary k acc-id elem-id)
                                                           acc-id)))))))
                     (list loop-id s base)))
             #f))))
    (else #f)))

(define (fusion-rewrite-bounded expr shadowed depth)
  (if (<= depth 0)
      expr
      (let ((next (fusion-try-rewrite-call expr shadowed)))
        (if next
            (fusion-rewrite-bounded next shadowed (- depth 1))
            expr))))

(define (fusion-count-combinators expr)
  (cond
    ((not (pair? expr)) 0)
    ((or (eq? (car expr) 'quote) (eq? (car expr) 'declare)) 0)
    ((and (symbol? (car expr))
          (memq (car expr) '(map filter fold fold-right for-each iota unfold stream-map stream-filter stream-fold stream-unfold)))
     (+ 1 (+ (fusion-count-combinators (car expr))
             (fusion-count-combinators (cdr expr)))))
    (else
     (+ (fusion-count-combinators (car expr))
        (fusion-count-combinators (cdr expr))))))

(define (fusion-walk-list es shadowed)
  (cp0-map-preserve-eq (lambda (e) (fusion-walk-expr e shadowed)) es))

(define (fusion-collect-program-shadows defs body)
  (let ((mutated (cp0-collect-set!-vars body (cp0-collect-set!-vars defs '()))))
    (let loop ((ds defs) (acc mutated))
      (if (null? ds)
          acc
          (let ((d (car ds)))
            (if (and (pair? d) (eq? (car d) 'define) (pair? (cdr d)) (symbol? (cadr d)))
                (let ((name (cadr d)))
                  (loop (cdr ds) (if (memq name acc) acc (cons name acc))))
                (loop (cdr ds) acc)))))))

(define (fusion-walk-expr expr shadowed)
  (if (or (not (pair? expr)) (const? expr))
      expr
      (let ((head (car expr)))
        (cond
          ((or (eq? head 'quote) (eq? head 'declare)) expr)
          ((eq? head '%proof-seal)
           (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
               (let* ((inner (cadddr expr))
                      (ninner (fusion-walk-expr inner shadowed)))
                 (if (eq? ninner inner)
                     expr
                     (list '%proof-seal (cadr expr) (caddr expr) ninner)))
               expr))
          ((and (eq? head '%program) (pair? (cdr expr)) (pair? (cddr expr)))
           (let* ((defs (cadr expr))
                  (main-body (caddr expr))
                  (top-shadow (append (fusion-collect-program-shadows defs main-body) shadowed))
                  (new-defs
                   (cp0-map-preserve-eq
                     (lambda (d)
                       (if (and (pair? d) (eq? (car d) 'define) (pair? (cdr d)) (pair? (cddr d)))
                           (let* ((rhs (caddr d))
                                  (nrhs (fusion-walk-expr rhs top-shadow)))
                             (if (eq? nrhs rhs) d (list 'define (cadr d) nrhs)))
                           (fusion-walk-expr d top-shadow)))
                     defs))
                  (new-main (fusion-walk-expr main-body top-shadow)))
             (if (and (eq? new-defs defs) (eq? new-main main-body))
                 expr
                 (list '%program new-defs new-main))))
          ((and (eq? head 'lambda) (pair? (cdr expr)))
           (let* ((formals (cadr expr))
                  (bodies (cddr expr))
                  (inner-shadow (append (cp0-lambda-formal-syms formals) shadowed))
                  (new-bodies (fusion-walk-list bodies inner-shadow)))
             (if (eq? new-bodies bodies)
                 expr
                 (cons 'lambda (cons formals new-bodies)))))
          ((and (eq? head 'let) (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
           (let* ((bindings (cadr expr))
                  (bodies (cddr expr))
                  (new-bindings
                   (cp0-map-preserve-eq
                     (lambda (b)
                       (let ((nrhs (fusion-walk-expr (cadr b) shadowed)))
                         (if (eq? nrhs (cadr b)) b (list (car b) nrhs))))
                     bindings))
                  (bound-vars (map car* bindings))
                  (inner-shadow (append bound-vars shadowed))
                  (new-bodies (fusion-walk-list bodies inner-shadow)))
             ;; Linear let-bound producer fusion (single binding & single body, linear non-escaping use)
             ;; Check against raw body (alpha-renamed) so multi-stage nested let pipelines fuse end-to-end
             ;; ONLY when inlining strictly reduces combinator count.
             (let ((fused-let
                    (if (and (= (length new-bindings) 1)
                             (= (length bodies) 1)
                             (symbol? (caar new-bindings)))
                        (let* ((bvar (caar new-bindings))
                               (brhs (cadar new-bindings))
                               (raw-body (car bodies))
                               (already-body (car new-bodies)))
                          (if (and (fusion-fusible-producer? brhs shadowed)
                                   (= (cp0-count-var-occurrences bvar raw-body) 1)
                                   (not (memq bvar (cp0-collect-set!-vars raw-body '())))
                                   (not (fusion-var-in-closure? bvar raw-body)))
                              (let* ((renamed-body (cp0-alpha-rename-expr raw-body '()))
                                     (inlined (cp0-subst-expr renamed-body (list (cons bvar brhs))))
                                     (rewritten (fusion-walk-expr inlined shadowed))
                                     (before-cnt (+ (fusion-count-combinators brhs)
                                                    (fusion-count-combinators already-body)))
                                     (after-cnt (fusion-count-combinators rewritten)))
                                (if (< after-cnt before-cnt)
                                    rewritten
                                    #f))
                              #f))
                        #f)))
               (cond
                 (fused-let fused-let)
                 ((and (eq? new-bindings bindings) (eq? new-bodies bodies)) expr)
                 (else (cons 'let (cons new-bindings new-bodies)))))))
          ((and (eq? head 'letrec) (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
           (let* ((bindings (cadr expr))
                  (bodies (cddr expr))
                  (bound-vars (map car* bindings))
                  (inner-shadow (append bound-vars shadowed))
                  (new-bindings
                   (cp0-map-preserve-eq
                     (lambda (b)
                       (let ((nrhs (fusion-walk-expr (cadr b) inner-shadow)))
                         (if (eq? nrhs (cadr b)) b (list (car b) nrhs))))
                     bindings))
                  (new-bodies (fusion-walk-list bodies inner-shadow)))
             (if (and (eq? new-bindings bindings) (eq? new-bodies bodies))
                 expr
                 (cons 'letrec (cons new-bindings new-bodies)))))
          ((and (eq? head 'set!) (pair? (cdr expr)) (pair? (cddr expr)))
           (let ((nval (fusion-walk-expr (caddr expr) shadowed)))
             (if (eq? nval (caddr expr))
                 expr
                 (list 'set! (cadr expr) nval))))
          ((memq head '(if begin))
           (let ((new-rest (fusion-walk-list (cdr expr) shadowed)))
             (if (eq? new-rest (cdr expr))
                 expr
                 (cons head new-rest))))
          (else
           (let* ((new-op (if (symbol? head) head (fusion-walk-expr head shadowed)))
                  (new-args (fusion-walk-list (cdr expr) shadowed))
                  (rebuilt (if (and (eq? new-op head) (eq? new-args (cdr expr)))
                               expr
                               (cons new-op new-args))))
             (fusion-rewrite-bounded rebuilt shadowed 4)))))))

(define (loop-fusion-optimize form)
  (if (or (not (pair? form)) (const? form))
      form
      (fusion-walk-expr form '())))
