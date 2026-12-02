;;; =======================================================================
;;; ULisp Proof Library: Integer Difference Logic & Affine Normalizer
;;; Conforms to DSN-33-11, DSN-33-21 & Issue #994
;;; =======================================================================
;;; Implements:
;;;   1. Safe 62-bit fixnum affine expression normalizer (THREAT-994-2 fail-closed)
;;;   2. Difference Logic (x - y <= c) constraint graph + Bellman-Ford
;;;      negative-cycle solver with hard CWE-400 budgets (*proof-max-vars*,
;;;      *proof-max-edges*)
;;;
;;; Self-hosting constraints:
;;;   - Zero local `set!` (uses cons cells and vectors)
;;;   - Strictly 2-arg arithmetic (+, -, *)
;;;   - No dotted variadic definitions, no Gauche branches
;;; =======================================================================

(define *proof-max-vars* 128)
(define *proof-max-edges* 512)
(define *proof-max-tactic-steps* 2048)
(define *proof-safe-int-bound* 576460752303423487) ; 2^59 - 1 (exact 62-bit fixnum)

(define (proof-safe-int? x)
  (and (integer? x)
       (exact? x)
       (>= x (- 0 *proof-safe-int-bound*))
       (<= x *proof-safe-int-bound*)))

(define (proof-safe-add a b)
  (if (and (proof-safe-int? a) (proof-safe-int? b))
      (let ((s (+ a b)))
        (if (proof-safe-int? s) s #f))
      #f))

(define (proof-safe-sub a b)
  (if (and (proof-safe-int? a) (proof-safe-int? b))
      (let ((d (- a b)))
        (if (proof-safe-int? d) d #f))
      #f))

(define (proof-safe-mul a b)
  (if (and (proof-safe-int? a) (proof-safe-int? b))
      (cond
        ((= a 0) 0)
        ((= b 0) 0)
        ((= a 1) b)
        ((= b 1) a)
        ((and (<= a 1073741824) (>= a -1073741824)
              (<= b 536870911) (>= b -536870911))
         (let ((p (* a b)))
           (if (proof-safe-int? p) p #f)))
        ((and (<= b 1073741824) (>= b -1073741824)
              (<= a 536870911) (>= a -536870911))
         (let ((p (* a b)))
           (if (proof-safe-int? p) p #f)))
        (else #f))
      #f))

;;; -----------------------------------------------------------------------
;;; 1. Synthetic Length Variables & Affine Representation
;;; -----------------------------------------------------------------------

(define (proof-len-sym kind var-sym)
  (string->symbol
    (string-append "$len_" kind "_" (symbol->string var-sym))))

(define (proof-len-sym? sym)
  (and (symbol? sym)
       (let ((s (symbol->string sym)))
         (and (>= (string-length s) 5)
              (string=? (substring s 0 5) "$len_")))))

(define (proof-make-affine const terms)
  (list 'affine const terms))

(define (proof-affine? x)
  (and (pair? x) (eq? (car x) 'affine)))

(define (proof-affine-const a) (cadr a))
(define (proof-affine-terms a) (caddr a))

(define (proof-affine-insert-term terms var coeff)
  (if (= coeff 0)
      terms
      (let ((vstr (symbol->string var)))
        (let loop ((rest terms) (acc '()) (inserted? #f))
          (cond
            ((null? rest)
             (if inserted?
                 (reverse acc)
                 (reverse (cons (cons var coeff) acc))))
            ((eq? (caar rest) var)
             (let ((sum (proof-safe-add (cdar rest) coeff)))
               (if (not sum)
                   #f
                   (if (= sum 0)
                       (let tail ((r (cdr rest)) (a acc))
                         (if (null? r) (reverse a) (tail (cdr r) (cons (car r) a))))
                       (let tail ((r (cdr rest)) (a (cons (cons var sum) acc)))
                         (if (null? r) (reverse a) (tail (cdr r) (cons (car r) a))))))))
            ((and (not inserted?) (string<? vstr (symbol->string (caar rest))))
             (loop (cdr rest)
                   (cons (car rest) (cons (cons var coeff) acc))
                   #t))
            (else
             (loop (cdr rest) (cons (car rest) acc) inserted?)))))))

(define (proof-affine-add a b)
  (if (or (not (proof-affine? a)) (not (proof-affine? b)))
      #f
      (let ((nc (proof-safe-add (proof-affine-const a) (proof-affine-const b))))
        (if (not nc)
            #f
            (let loop ((ts (proof-affine-terms b)) (cur (proof-affine-terms a)))
              (if (null? ts)
                  (proof-make-affine nc cur)
                  (let ((next (proof-affine-insert-term cur (caar ts) (cdar ts))))
                    (if (not next) #f (loop (cdr ts) next)))))))))

(define (proof-affine-scale a k)
  (if (or (not (proof-affine? a)) (not (proof-safe-int? k)))
      #f
      (if (= k 0)
          (proof-make-affine 0 '())
          (let ((nc (proof-safe-mul (proof-affine-const a) k)))
            (if (not nc)
                #f
                (let loop ((ts (proof-affine-terms a)) (acc '()))
                  (if (null? ts)
                      (proof-make-affine nc (reverse acc))
                      (let ((p (proof-safe-mul (cdar ts) k)))
                        (if (not p)
                            #f
                            (loop (cdr ts) (cons (cons (caar ts) p) acc)))))))))))

(define (proof-affine-sub a b)
  (let ((neg-b (proof-affine-scale b -1)))
    (if neg-b (proof-affine-add a neg-b) #f)))

(define (proof-affine-zero? a)
  (and (proof-affine? a)
       (= (proof-affine-const a) 0)
       (null? (proof-affine-terms a))))

(define (proof-affine-equal? a b)
  (let ((d (proof-affine-sub a b)))
    (and d (proof-affine-zero? d))))

(define (proof-normalize-affine expr)
  (cond
    ((proof-safe-int? expr)
     (proof-make-affine expr '()))
    ((symbol? expr)
     (proof-make-affine 0 (list (cons expr 1))))
    ((not (pair? expr)) #f)
    (else
     (let ((op (car expr))
           (args (cdr expr)))
       (cond
         ((or (eq? op '+) (eq? op 'fx+) (eq? op '%raw-add))
          (cond
            ((null? args) (proof-make-affine 0 '()))
            ((null? (cdr args)) (proof-normalize-affine (car args)))
            (else
             (let loop ((cur (proof-normalize-affine (car args))) (rest (cdr args)))
               (cond
                 ((not cur) #f)
                 ((null? rest) cur)
                 (else
                  (let ((rhs (proof-normalize-affine (car rest))))
                    (loop (if rhs (proof-affine-add cur rhs) #f) (cdr rest)))))))))
         ((or (eq? op '-) (eq? op 'fx-) (eq? op '%raw-sub))
          (cond
            ((null? args) #f)
            ((null? (cdr args))
             (let ((a (proof-normalize-affine (car args))))
               (if a (proof-affine-scale a -1) #f)))
            ((null? (cddr args))
             (let ((a (proof-normalize-affine (car args)))
                   (b (proof-normalize-affine (cadr args))))
               (if (and a b) (proof-affine-sub a b) #f)))
            (else #f)))
         ((or (eq? op 'fxadd1))
          (if (and (pair? args) (null? (cdr args)))
              (let ((a (proof-normalize-affine (car args))))
                (if a (proof-affine-add a (proof-make-affine 1 '())) #f))
              #f))
         ((or (eq? op 'fxsub1))
          (if (and (pair? args) (null? (cdr args)))
              (let ((a (proof-normalize-affine (car args))))
                (if a (proof-affine-sub a (proof-make-affine 1 '())) #f))
              #f))
         ((or (eq? op '*) (eq? op 'fx*) (eq? op '%raw-mul))
          (if (and (pair? args) (pair? (cdr args)) (null? (cddr args)))
              (let ((a (proof-normalize-affine (car args)))
                    (b (proof-normalize-affine (cadr args))))
                (cond
                  ((or (not a) (not b)) #f)
                  ((null? (proof-affine-terms a))
                   (proof-affine-scale b (proof-affine-const a)))
                  ((null? (proof-affine-terms b))
                   (proof-affine-scale a (proof-affine-const b)))
                  (else #f)))
              #f))
         ((and (memq op '(vector-length string-length bytevector-length length))
               (pair? args)
               (null? (cdr args))
               (symbol? (car args)))
          (let ((kind (cond
                        ((eq? op 'vector-length) "vector")
                        ((eq? op 'string-length) "string")
                        ((eq? op 'bytevector-length) "bytevector")
                        (else "list"))))
            (proof-make-affine 0 (list (cons (proof-len-sym kind (car args)) 1)))))
         (else #f))))))

;;; -----------------------------------------------------------------------
;;; 2. Difference Logic Graph (u - v <= c) & Bellman-Ford Solver
;;; -----------------------------------------------------------------------

(define (proof-dl-empty)
  (list 'diff-ctx (list '$zero) '()))

(define (proof-dl-ctx? x)
  (and (pair? x) (eq? (car x) 'diff-ctx)))

(define (proof-dl-vars ctx) (cadr ctx))
(define (proof-dl-edges ctx) (caddr ctx))

(define (proof-dl-ensure-var ctx v)
  (cond
    ((eq? ctx 'unsat) 'unsat)
    ((eq? ctx 'budget-exceeded) 'budget-exceeded)
    ((memq v (proof-dl-vars ctx)) ctx)
    ((>= (length (proof-dl-vars ctx)) *proof-max-vars*) 'budget-exceeded)
    (else
     (let ((c1 (list 'diff-ctx (cons v (proof-dl-vars ctx)) (proof-dl-edges ctx))))
       (if (proof-len-sym? v)
           ;; Container length is always non-negative: $zero - v <= 0
           (proof-dl-add-edge c1 '$zero v 0)
           c1)))))

(define (proof-dl-add-edge ctx u v c)
  (cond
    ((eq? ctx 'unsat) 'unsat)
    ((eq? ctx 'budget-exceeded) 'budget-exceeded)
    ((not (proof-safe-int? c)) 'budget-exceeded)
    ((eq? u v)
     (if (< c 0) 'unsat ctx))
    (else
     (let* ((c1 (proof-dl-ensure-var ctx u))
            (c2 (proof-dl-ensure-var c1 v)))
       (cond
         ((or (eq? c2 'unsat) (eq? c2 'budget-exceeded)) c2)
         ((>= (length (proof-dl-edges c2)) *proof-max-edges*) 'budget-exceeded)
         (else
          (list 'diff-ctx
                (proof-dl-vars c2)
                (cons (list u v c) (proof-dl-edges c2)))))))))

;; Converts (<= diff-affine 0) into edge u - v <= c where diff-affine = lhs - rhs.
;; Returns updated ctx, 'unsat, 'budget-exceeded, or 'non-diff.
(define (proof-dl-add-affine-le ctx diff-affine)
  (if (not (proof-affine? diff-affine))
      'non-diff
      (let* ((const (proof-affine-const diff-affine))
             (terms (proof-affine-terms diff-affine))
             (rhs (proof-safe-sub 0 const)))
        (if (not rhs)
            'budget-exceeded
            (cond
              ((null? terms)
               (if (<= const 0) ctx 'unsat))
              ((null? (cdr terms))
               (let ((v (caar terms))
                     (k (cdar terms)))
                 (cond
                   ((= k 1) (proof-dl-add-edge ctx v '$zero rhs))
                   ((= k -1) (proof-dl-add-edge ctx '$zero v rhs))
                   (else 'non-diff))))
              ((null? (cddr terms))
               (let ((v1 (caar terms)) (k1 (cdar terms))
                     (v2 (caadr terms)) (k2 (cdadr terms)))
                 (cond
                   ((and (= k1 1) (= k2 -1)) (proof-dl-add-edge ctx v1 v2 rhs))
                   ((and (= k1 -1) (= k2 1)) (proof-dl-add-edge ctx v2 v1 rhs))
                   (else 'non-diff))))
              (else 'non-diff))))))

(define (proof-dl-add-cmp ctx op a-expr b-expr negated?)
  (let ((aa (proof-normalize-affine a-expr))
        (ab (proof-normalize-affine b-expr)))
    (if (or (not aa) (not ab))
        'non-diff
        (let ((eff-op (if negated?
                          (case op
                            ((<) '>=)
                            ((<=) '>)
                            ((>) '<=)
                            ((>=) '<)
                            ((=) '!=)
                            (else #f))
                          op)))
          (case eff-op
            ((<=)
             (let ((d (proof-affine-sub aa ab)))
               (if d (proof-dl-add-affine-le ctx d) 'non-diff)))
            ((<)
             (let* ((d1 (proof-affine-sub aa ab))
                    (d (if d1 (proof-affine-add d1 (proof-make-affine 1 '())) #f)))
               (if d (proof-dl-add-affine-le ctx d) 'non-diff)))
            ((>=)
             (let ((d (proof-affine-sub ab aa)))
               (if d (proof-dl-add-affine-le ctx d) 'non-diff)))
            ((>)
             (let* ((d1 (proof-affine-sub ab aa))
                    (d (if d1 (proof-affine-add d1 (proof-make-affine 1 '())) #f)))
               (if d (proof-dl-add-affine-le ctx d) 'non-diff)))
            ((=)
             (let* ((d1 (proof-affine-sub aa ab))
                    (d2 (proof-affine-sub ab aa))
                    (c1 (if d1 (proof-dl-add-affine-le ctx d1) 'non-diff)))
               (if (or (eq? c1 'unsat) (eq? c1 'budget-exceeded) (eq? c1 'non-diff))
                   c1
                   (if d2 (proof-dl-add-affine-le c1 d2) 'non-diff))))
            (else 'non-diff))))))

;; Adds formula (or (not formula) if negated?) into ctx.
;; Returns (cons ok-for-goal? new-ctx), where ok-for-goal? is #f if any part is non-diff.
(define (proof-dl-add-formula-impl ctx formula negated?)
  (cond
    ((or (eq? ctx 'unsat) (eq? ctx 'budget-exceeded))
     (cons #t ctx))
    ((eq? formula #t)
     (cons #t (if negated? 'unsat ctx)))
    ((eq? formula #f)
     (cons #t (if negated? ctx 'unsat)))
    ((not (pair? formula))
     (cons #f ctx))
    (else
     (let ((op (car formula))
           (args (cdr formula)))
       (cond
         ((and (eq? op 'not) (pair? args) (null? (cdr args)))
          (proof-dl-add-formula-impl ctx (car args) (not negated?)))
         ((eq? op 'and)
          (if negated?
              ;; !(A && B) is disjunctive; check De Morgan only on single arg
              (if (and (pair? args) (null? (cdr args)))
                  (proof-dl-add-formula-impl ctx (car args) #t)
                  (cons #f ctx))
              (let loop ((xs args) (c ctx) (all-ok? #t))
                (cond
                  ((null? xs) (cons all-ok? c))
                  ((or (eq? c 'unsat) (eq? c 'budget-exceeded)) (cons #t c))
                  (else
                   (let ((r (proof-dl-add-formula-impl c (car xs) #f)))
                     (loop (cdr xs) (cdr r) (and all-ok? (car r)))))))))
         ((eq? op 'or)
          (if negated?
              ;; !(A || B) == (!A && !B)
              (let loop ((xs args) (c ctx) (all-ok? #t))
                (cond
                  ((null? xs) (cons all-ok? c))
                  ((or (eq? c 'unsat) (eq? c 'budget-exceeded)) (cons #t c))
                  (else
                   (let ((r (proof-dl-add-formula-impl c (car xs) #t)))
                     (loop (cdr xs) (cdr r) (and all-ok? (car r)))))))
              (if (and (pair? args) (null? (cdr args)))
                  (proof-dl-add-formula-impl ctx (car args) #f)
                  (cons #f ctx))))
         ((and (eq? op 'zero?) (pair? args) (null? (cdr args)))
          (let ((r (proof-dl-add-cmp ctx '= (car args) 0 negated?)))
            (if (eq? r 'non-diff) (cons #f ctx) (cons #t r))))
         ((and (memq op '(< <= > >= =))
               (pair? args) (pair? (cdr args)) (null? (cddr args)))
          (let ((r (proof-dl-add-cmp ctx op (car args) (cadr args) negated?)))
            (if (eq? r 'non-diff) (cons #f ctx) (cons #t r))))
         (else (cons #f ctx)))))))

(define (proof-dl-add-formula ctx formula negated?)
  (cdr (proof-dl-add-formula-impl ctx formula negated?)))

;; Bellman-Ford negative-cycle check on difference-logic context.
;; Edge (u v c) represents u - v <= c, i.e., v -> u with weight c.
(define (proof-dl-unsat? ctx)
  (cond
    ((eq? ctx 'unsat) #t)
    ((eq? ctx 'budget-exceeded) #f)
    ((not (proof-dl-ctx? ctx)) #f)
    (else
     (let* ((vars (proof-dl-vars ctx))
            (edges (proof-dl-edges ctx))
            (n (length vars)))
       (if (null? edges)
           #f
           (let* ((var-vec (list->vector vars))
                  (dist (make-vector n 0))
                  (var-idx
                   (lambda (sym)
                     (let loop ((i 0))
                       (if (>= i n)
                           0
                           (if (eq? (vector-ref var-vec i) sym)
                               i
                               (loop (+ i 1)))))))
                  (idx-edges
                   (map (lambda (e)
                          (list (var-idx (car e)) (var-idx (cadr e)) (caddr e)))
                        edges)))
             (let pass ((k 0))
               (if (< k (- n 1))
                   (let ((changed-box (cons #f '())))
                     (for-each
                       (lambda (e)
                         (let* ((ui (car e))
                                (vi (cadr e))
                                (w (caddr e))
                                (cand (proof-safe-add (vector-ref dist vi) w)))
                           (if (and cand (< cand (vector-ref dist ui)))
                               (begin
                                 (vector-set! dist ui cand)
                                 (set-car! changed-box #t)))))
                       idx-edges)
                     (if (car changed-box)
                         (pass (+ k 1))
                         #f))
                   ;; n-th pass: any further relaxation implies negative cycle (UNSAT)
                   (let chk ((es idx-edges))
                     (if (null? es)
                         #f
                         (let* ((e (car es))
                                (ui (car e))
                                (vi (cadr e))
                                (w (caddr e))
                                (cand (proof-safe-add (vector-ref dist vi) w)))
                           (if (and cand (< cand (vector-ref dist ui)))
                               #t
                               (chk (cdr es))))))))))))))

(define (proof-dl-build-ctx-from-hyps hyps)
  (let loop ((hs hyps) (ctx (proof-dl-empty)))
    (cond
      ((or (eq? ctx 'unsat) (eq? ctx 'budget-exceeded)) ctx)
      ((null? hs) ctx)
      (else
       (loop (cdr hs) (proof-dl-add-formula ctx (car hs) #f))))))

;; Returns #t if hyps |= goal-formula, 'budget-exceeded on solver cap, or #f (fail-closed).
(define (proof-dl-entails? hyps goal-formula)
  (let ((base-ctx (if (proof-dl-ctx? hyps)
                      hyps
                      (if (or (eq? hyps 'unsat) (eq? hyps 'budget-exceeded))
                          hyps
                          (proof-dl-build-ctx-from-hyps hyps)))))
    (cond
      ((eq? base-ctx 'budget-exceeded) 'budget-exceeded)
      ((or (eq? base-ctx 'unsat) (proof-dl-unsat? base-ctx)) #t)
      ((and (pair? goal-formula) (eq? (car goal-formula) 'and))
       (let loop ((gs (cdr goal-formula)))
         (if (null? gs)
             #t
             (let ((r (proof-dl-entails? base-ctx (car gs))))
               (cond
                 ((eq? r 'budget-exceeded) 'budget-exceeded)
                 ((eq? r #t) (loop (cdr gs)))
                 (else #f))))))
      ((and (pair? goal-formula) (eq? (car goal-formula) 'or))
       ;; First check if negated conjunction !(A || B) => !A && !B is UNSAT,
       ;; or fallback to checking if any disjunct holds individually.
       (let* ((r (proof-dl-add-formula-impl base-ctx goal-formula #t))
              (ok? (car r))
              (next-ctx (cdr r)))
         (cond
           ((eq? next-ctx 'budget-exceeded) 'budget-exceeded)
           ((and ok? (or (eq? next-ctx 'unsat) (proof-dl-unsat? next-ctx))) #t)
           (else
            (let loop ((ds (cdr goal-formula)))
              (if (null? ds)
                  #f
                  (let ((dr (proof-dl-entails? base-ctx (car ds))))
                    (cond
                      ((eq? dr 'budget-exceeded) 'budget-exceeded)
                      ((eq? dr #t) #t)
                      (else (loop (cdr ds)))))))))))
      (else
       (let* ((r (proof-dl-add-formula-impl base-ctx goal-formula #t))
              (ok? (car r))
              (next-ctx (cdr r)))
         (cond
           ((eq? next-ctx 'budget-exceeded) 'budget-exceeded)
           ((not ok?) #f)
           ((eq? next-ctx 'unsat) #t)
           (else (proof-dl-unsat? next-ctx))))))))
