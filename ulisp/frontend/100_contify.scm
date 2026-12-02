;;; =======================================================================
;;; ULisp Compiler Pass 4c: Contification & Local Closure Elimination Nanopass
;;; Conforms to DSN-33 Architecture Specification & Issue #522
;;; Note: Identifies local functions whose call sites are dominated by a
;;;       common continuation context and transforms them into local control
;;;       flow (%cont-fun / %cont-call), eliminating flat closure allocation
;;;       and indirect calls completely.
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; Direct Zero-Alloc Copy-on-Change Substitution: contify-subst
;;; Substitutes call sites of `var` into `(%cont-call var . args)` within `expr`.
;;; -----------------------------------------------------------------------
(define (contify-subst-list lst var)
  (let loop ((xs lst) (rev '()) (changed? #f))
    (if (null? xs)
        (if changed? (reverse rev) lst)
        (let* ((x (car xs))
               (nx (contify-subst-walk x var)))
          (loop (cdr xs) (cons nx rev) (or changed? (not (eq? nx x))))))))

(define (contify-subst-bindings bs var)
  (let loop ((cur bs) (rev '()) (changed? #f))
    (if (null? cur)
        (if changed? (reverse rev) bs)
        (let* ((b (car cur))
               (rhs (cadr b))
               (nrhs (contify-subst-walk rhs var))
               (nb (if (eq? nrhs rhs) b (list (car b) nrhs))))
          (loop (cdr cur) (cons nb rev) (or changed? (not (eq? nb b))))))))

(define (contify-bindings-shadow? bs var)
  (let loop ((cur bs))
    (cond
      ((null? cur) #f)
      ((eq? (caar cur) var) #t)
      (else (loop (cdr cur))))))

(define (contify-subst-walk ir var)
  (cond
    ((not (pair? ir)) ir)
    ((or (eq? (car ir) 'quote) (eq? (car ir) 'declare)) ir)
    ((eq? (car ir) 'lambda) ir)
    ((eq? (car ir) 'let)
     (let* ((bs (cadr ir))
            (body (caddr ir))
            (nbs (contify-subst-bindings bs var))
            (nbody (if (contify-bindings-shadow? bs var)
                       body
                       (contify-subst-walk body var))))
       (if (and (eq? nbs bs) (eq? nbody body))
           ir
           (list 'let nbs nbody))))
    ((eq? (car ir) 'letrec)
     (let ((bs (cadr ir)))
       (if (contify-bindings-shadow? bs var)
           ir
           (let* ((body (caddr ir))
                  (nbs (contify-subst-bindings bs var))
                  (nbody (contify-subst-walk body var)))
             (if (and (eq? nbs bs) (eq? nbody body))
                 ir
                 (list 'letrec nbs nbody))))))
    ((eq? (car ir) '%cont-fun)
     (let ((f-name (cadr ir)))
       (if (eq? f-name var)
           ir
           (let* ((params (caddr ir))
                  (f-body (cadddr ir))
                  (in-body (cadddr (cdr ir)))
                  (nf-body (contify-subst-walk f-body var))
                  (nin-body (contify-subst-walk in-body var)))
             (if (and (eq? nf-body f-body) (eq? nin-body in-body))
                 ir
                 (list '%cont-fun f-name params nf-body nin-body))))))
    ((eq? (car ir) '%cont-call)
     (let* ((target (cadr ir))
            (es (cddr ir))
            (nes (contify-subst-list es var)))
       (if (eq? nes es)
           ir
           (cons '%cont-call (cons target nes)))))
    (else
     (let* ((op (car ir))
            (args (cdr ir))
            (nargs (contify-subst-list args var)))
       (if (eq? op var)
           (cons '%cont-call (cons var nargs))
           (let ((nop (contify-subst-walk op var)))
             (if (and (eq? nop op) (eq? nargs args))
                 ir
                 (cons nop nargs))))))))

(define (contify-subst ir var)
  (if (not (occurs-in? var ir))
      ir
      (contify-subst-walk ir var)))

(define (contify-calls var expr)
  (contify-subst expr var))

(define (occurs-in-other-bindings? var bindings)
  (let loop ((bs bindings))
    (if (null? bs)
        #f
        (let ((b (car bs)))
          (if (eq? (car b) var)
              (loop (cdr bs))
              (if (occurs-in? var (cadr b))
                  #t
                  (loop (cdr bs))))))))

(define (has-call? var expr)
  (cond
    ((not (pair? expr)) #f)
    (else
     (if (eq? (car expr) var)
         #t
         (let loop ((es expr))
           (and (pair? es)
                (or (has-call? var (car es))
                    (loop (cdr es)))))))))

;;; -----------------------------------------------------------------------
;;; First-Class Femtopass & Picopass Rules for Contification (DSN-33-01 T5.2)
;;; -----------------------------------------------------------------------

(define-femtopass femto-contifiable?
  :reads '(lambda)
  (Expr
    ((letrec ((,x* ,e*) ...) ,body)
     (let loop ((xs x*) (es e*) (acc '()))
       (if (null? xs)
           (reverse acc)
           (let ((v (car xs))
                 (val (car es)))
             (if (contifiable-binding? v val body)
                 (loop (cdr xs) (cdr es) (cons v acc))
                 (loop (cdr xs) (cdr es) acc))))))))

(define (contify-letrec-reducible? ir x* body)
  (and (= (length x*) 1)
       (has-call? (car x*) body)
       (pair? (femto-contifiable? ir))))

(define (contify-prefix-make-begin es)
  (cond
    ((null? es) '(begin))
    ((null? (cdr es)) (car es))
    (else (cons 'begin es))))

(define (contify-prefix-rewrite var params lbody expr)
  (cond
    ((not (pair? expr)) #f)
    ((and (eq? (car expr) var)
          (not (occurs-in? var (cdr expr))))
     (list '%cont-fun var params (contify-calls var lbody)
           (cons '%cont-call (cons var (cdr expr)))))
    ((and (eq? (car expr) 'begin) (pair? (cdr expr)))
     (let ((e1 (cadr expr))
           (rest (cddr expr)))
       (cond
         ((null? rest)
          (contify-prefix-rewrite var params lbody e1))
         ((not (occurs-in? var rest))
          (let ((rw1 (contify-prefix-rewrite var params lbody e1)))
            (if rw1 (cons 'begin (cons rw1 rest)) #f)))
         ((not (occurs-in? var e1))
          (let ((rw-rest (contify-prefix-rewrite var params lbody (contify-prefix-make-begin rest))))
            (if rw-rest (list 'begin e1 rw-rest) #f)))
         (else #f))))
    ((and (eq? (car expr) 'let)
          (= (length (cadr expr)) 1)
          (pair? (cddr expr)))
     (let* ((b (car (cadr expr)))
            (bvar (car b))
            (rhs (cadr b))
            (let-body (caddr expr)))
       (if (eq? bvar var)
           #f
           (cond
             ((and (occurs-in? var rhs) (not (occurs-in? var let-body)))
              (let ((rw-rhs (contify-prefix-rewrite var params lbody rhs)))
                (if rw-rhs
                    (list 'let (list (list bvar rw-rhs)) let-body)
                    #f)))
             ((and (not (occurs-in? var rhs)) (occurs-in? var let-body))
              (let ((rw-body (contify-prefix-rewrite var params lbody let-body)))
                (if rw-body
                    (list 'let (list b) rw-body)
                    #f)))
             (else #f)))))
    ((and (eq? (car expr) '%cont-fun) (>= (length expr) 5))
     (let ((inner-f (cadr expr))
           (inner-ps (caddr expr))
           (inner-fb (cadddr expr))
           (inner-in (cadr (cdddr expr))))
       (if (and (not (eq? inner-f var))
                (not (memq var inner-ps))
                (not (occurs-in? var inner-fb)))
           (let ((rw-in (contify-prefix-rewrite var params lbody inner-in)))
             (if rw-in
                 (list '%cont-fun inner-f inner-ps inner-fb rw-in)
                 #f))
           #f)))
    (else #f)))

(define (contify-letrec-prefix-candidate ir x* e* body)
  (and (= (length x*) 1)
       (has-call? (car x*) body)
       (let ((var (car x*))
             (val (car e*)))
         (and (pair? val)
              (eq? (car val) 'lambda)
              (pair? (cdr val))
              (pair? (cddr val))
              (not (occurs-in? 'cons (caddr val)))
              (not (escapes? var body))
              (not (escapes? var (caddr val)))
              (tail-calls-only? var (caddr val))
              (contify-prefix-rewrite var (cadr val) (caddr val) body)))))

(define (contify-find-peelable-binding bindings)
  (let ((all-vars (map car* bindings)))
    (let loop ((bs bindings))
      (if (null? bs)
          #f
          (let* ((b (car bs))
                 (var (car b))
                 (val (cadr b))
                 (other-vars (let fl ((vs all-vars) (acc '()))
                               (if (null? vs) (reverse acc)
                                   (fl (cdr vs) (if (eq? (car vs) var) acc (cons (car vs) acc)))))))
            (if (and (pair? val)
                     (eq? (car val) 'lambda)
                     (pair? (cdr val))
                     (pair? (cddr val))
                     (not (occurs-in? 'cons (caddr val)))
                     (not (occurs-in? 'car (caddr val)))
                     (not (occurs-in? 'cdr (caddr val)))
                     (not (occurs-in-other-bindings? var bindings))
                     (not (let uloop ((vs other-vars))
                            (and (pair? vs)
                                 (or (occurs-in? (car vs) val)
                                     (uloop (cdr vs)))))))
                b
                (loop (cdr bs))))))))

(define-picopass rule-contify-letrec
  :reads '(letrec) :writes '(%cont-fun)
  (Expr
    ((letrec ((,x* ,e*) ...) ,body) (guard (and (>= (length x*) 2)
                                                 (contify-find-peelable-binding
                                                  (let zloop ((xs x*) (es e*) (acc '()))
                                                    (if (or (null? xs) (null? es))
                                                        (reverse acc)
                                                        (zloop (cdr xs) (cdr es) (cons (list (car xs) (car es)) acc)))))))
     (let* ((bindings (let zloop ((xs x*) (es e*) (acc '()))
                        (if (or (null? xs) (null? es))
                            (reverse acc)
                            (zloop (cdr xs) (cdr es) (cons (list (car xs) (car es)) acc)))))
            (peel (contify-find-peelable-binding bindings))
            (peel-var (car peel))
            (rest-bindings (let rloop ((bs bindings) (acc '()))
                             (if (null? bs) (reverse acc)
                                 (rloop (cdr bs) (if (eq? (caar bs) peel-var) acc (cons (car bs) acc))))))
            (rest-expr (if (null? rest-bindings) body (list 'letrec rest-bindings body)))
            (opt-rest (if (null? rest-bindings) body (contify-opt rest-expr)))
            (peel-val (cadr peel)))
       (or (and (pair? peel-val)
                (eq? (car peel-val) 'lambda)
                (pair? (cdr peel-val))
                (pair? (cddr peel-val))
                (contifiable-binding? peel-var peel-val opt-rest)
                (list '%cont-fun peel-var (cadr peel-val)
                      (contify-calls peel-var (caddr peel-val))
                      (contify-calls peel-var opt-rest)))
           (and (pair? peel-val)
                (eq? (car peel-val) 'lambda)
                (pair? (cdr peel-val))
                (pair? (cddr peel-val))
                (not (escapes? peel-var opt-rest))
                (not (escapes? peel-var (caddr peel-val)))
                (tail-calls-only? peel-var (caddr peel-val))
                (contify-prefix-rewrite peel-var (cadr peel-val) (caddr peel-val) opt-rest))
           (list 'letrec (list peel) opt-rest))))
    ((letrec ((,x* ,e*) ...) ,body) (guard (contify-letrec-reducible? ir x* body))
     (let* ((contifiable-vars (femto-contifiable? ir))
            (var (car contifiable-vars))
            (val (car e*))
            (params (cadr val))
            (lbody (caddr val))
            (opt-lbody (contify-calls var lbody))
            (opt-body (contify-calls var body)))
       (list '%cont-fun var params opt-lbody opt-body)))
    ((letrec ((,x* ,e*) ...) ,body) (guard (contify-letrec-prefix-candidate ir x* e* body))
     (contify-letrec-prefix-candidate ir x* e* body))))

;;; -----------------------------------------------------------------------
;;; Nanopass DSL Pass: contify-opt
;;; Bottom-up Contification using fused Picopass + Femtopass cache (DSN-33-01)
;;; -----------------------------------------------------------------------
(define (contify-opt-map-copy fn lst)
  (let loop ((cur lst) (rev '()) (changed? #f))
    (if (null? cur)
        (if changed? (reverse rev) lst)
        (let* ((x (car cur))
               (nx (fn x)))
          (loop (cdr cur) (cons nx rev) (or changed? (not (eq? nx x))))))))

(define (contify-opt-walk-bindings bs)
  (contify-opt-map-copy
    (lambda (b)
      (if (and (pair? b) (pair? (cdr b)))
          (let* ((rhs (cadr b))
                 (nrhs (contify-opt-walk rhs)))
            (if (eq? nrhs rhs)
                b
                (if (null? (cddr b))
                    (list (car b) nrhs)
                    (cons (car b) (cons nrhs (cddr b))))))
          b))
    bs))

(define (contify-opt-walk ir)
  (cond
    ((not (pair? ir)) ir)
    ((or (eq? (car ir) 'quote) (eq? (car ir) 'declare)) ir)
    ((eq? (car ir) 'letrec)
     (if (and (pair? (cdr ir)) (list? (cadr ir)) (pair? (cddr ir)) (null? (cdddr ir)))
         (let* ((bs (cadr ir))
                (body (caddr ir))
                (nbs (contify-opt-walk-bindings bs))
                (nbody (contify-opt-walk body))
                (lr1 (if (and (eq? nbs bs) (eq? nbody body))
                         ir
                         (list 'letrec nbs nbody)))
                (res (rule-contify-letrec lr1)))
           (if res
               (begin
                 (record-picopass-firing! 'rule-contify-letrec lr1 res)
                 res)
               lr1))
         (contify-opt-map-copy contify-opt-walk ir)))
    ((eq? (car ir) 'let)
     (let* ((bs (cadr ir))
            (body (caddr ir))
            (nbs (contify-opt-walk-bindings bs))
            (nbody (contify-opt-walk body)))
       (if (and (eq? nbs bs) (eq? nbody body) (null? (cdddr ir)))
           ir
           (cons 'let (cons nbs (cons nbody (cdddr ir)))))))
    ((eq? (car ir) 'lambda)
     (let* ((params (cadr ir))
            (bodies (cddr ir))
            (nbodies (contify-opt-map-copy contify-opt-walk bodies)))
       (if (eq? nbodies bodies)
           ir
           (cons 'lambda (cons params nbodies)))))
    ((eq? (car ir) 'define)
     (let* ((name (cadr ir))
            (rest (cddr ir))
            (nrest (contify-opt-map-copy contify-opt-walk rest)))
       (if (eq? nrest rest)
           ir
           (cons 'define (cons name nrest)))))
    (else
     (let ((res (contify-opt-map-copy contify-opt-walk ir)))
       res))))

(define (contify-opt form)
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
                          (nd (if dirty? (contify-opt-walk d) d)))
                     (loop (cdr ds) (+ idx 1) (cons nd rev) (or changed? (not (eq? nd d))))))))
            (new-main (if main-dirty? (contify-opt-walk main) main)))
       (if (and (eq? new-defs defs) (eq? new-main main))
           form
           (list '%program new-defs new-main))))
    (else
     (contify-opt-walk form))))

(define (contify-expr expr)
  (contify-opt expr))

;;; Pass 4c Entrypoint: Contification & local closure elimination across all expressions.
(define (contify-all form)
  (contify-opt form))
