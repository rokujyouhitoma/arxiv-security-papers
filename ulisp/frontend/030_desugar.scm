;;; =======================================================================
;;; ULisp Compiler Pass 030: Core Syntax Desugaring & Normalization Pass
;;; Conforms to DSN-33 Architecture Specification & Nanopass Framework Standard
;;; Implements derived expression lowering per [R7RS §4.2] and [R7RS §7.3].
;;; Migrated to Declarative Pass Fusion (fuse-rules) per Issue #763 (DSN-33-01 T4.2).
;;; Automatically combines all 31 Picopasses/Attopasses from Passes 026-029 into
;;; a single O(1) Head-Tag dispatch traversal with local re-dispatch.
;;; =======================================================================

(define-pass %desugar-all-rules : L_src (ir) -> L_core ()
  (Program : Program (ir) -> Program ()
    ((%program (,d ...) ,e)
     (let ((map-def (lambda (def)
                      (if (and (pair? def) (eq? (car def) 'define))
                          (list 'define (cadr def) (Expr (caddr def)))
                          (Expr def)))))
       (list '%program (map map-def d) (Expr e))))
    (,e (Expr e)))
  (Expr : Expr (ir) -> Expr ()
    (fuse-rules
      ;; --- Pass 026: Composite Literals & Constructors ---
      rule-desugar-list
      rule-desugar-vector
      rule-desugar-bytevector
      rule-desugar-string-ops
      rule-desugar-vector-ops
      rule-desugar-bytevector-ops
      rule-desugar-math-variadic
      rule-desugar-format
      rule-desugar-cxr
      rule-desugar-quasiquote

      ;; --- Pass 027: Conditionals & Comparisons ---
      rule-desugar-cond-expand
      rule-desugar-cond
      rule-desugar-case
      rule-desugar-and
      rule-desugar-or
      rule-desugar-chain-cmp
      rule-desugar-when-unless
      rule-desugar-and-let*

      ;; --- Pass 028: Bindings & Internal Definitions ---
      rule-desugar-case-lambda
      rule-desugar-rest-lambda
      rule-desugar-let*
      rule-desugar-letrec*
      rule-desugar-named-let
      rule-desugar-multi-body
      rule-desugar-do
      rule-desugar-internal-define
      rule-desugar-rec
      rule-desugar-cut
      rule-desugar-cute

      ;; --- Pass 029: Dynamic Environment & Values ---
      rule-desugar-let-values
      rule-desugar-define-values
      rule-desugar-guard
      rule-desugar-parameterize
      rule-desugar-delay
      rule-desugar-parameter-ops
      rule-desugar-values
      rule-desugar-error-assume
      rule-desugar-receive
      atto-no-unexpanded-let-syntax)))

;;; -----------------------------------------------------------------------
;;; Value-Position Primitive Eta-Expansion (Issue #1064)
;;; Ensures compiler-intrinsic operators (+, *, -, /, car, procedure?, etc.)
;;; work seamlessly in first-class value position (apply, map, call-with-values)
;;; without sacrificing zero-overhead direct call inlining.
;;; -----------------------------------------------------------------------

(define (%desugar-formals->syms ps)
  (cond
    ((null? ps) '())
    ((symbol? ps) (list ps))
    ((pair? ps) (cons (car ps) (%desugar-formals->syms (cdr ps))))
    (else '())))

(define (%desugar-eta-variadic-fold op id-val)
  (%desugar-all-rules
   `(lambda %eta-args
      (let loop ((xs %eta-args) (acc ,id-val))
        (if (null? xs)
            acc
            (loop (cdr xs) (,op acc (car xs))))))))

(define (%desugar-eta-variadic-sub-div op)
  (%desugar-all-rules
   `(lambda %eta-args
      (if (null? (cdr %eta-args))
          (,op (car %eta-args))
          (let loop ((xs (cdr %eta-args)) (acc (car %eta-args)))
            (if (null? xs)
                acc
                (loop (cdr xs) (,op acc (car xs)))))))))

(define (%desugar-eta-variadic-cmp op)
  (%desugar-all-rules
   `(lambda %eta-args
      (if (or (null? %eta-args) (null? (cdr %eta-args)))
          #t
          (let loop ((prev (car %eta-args)) (xs (cdr %eta-args)))
            (if (null? xs)
                #t
                (if (,op prev (car xs))
                    (loop (car xs) (cdr xs))
                    #f)))))))

(define (%desugar-eta-unary-or-binary sym)
  (cond
    ((memq sym '(zero? not null? pair? boolean? number? fixnum? integer? exact? inexact?
                 exact-integer? real? rational? complex? char? symbol? string? vector?
                 bytevector? procedure? car cdr string-length vector-length bytevector-length
                 char->integer integer->char))
     `(lambda (%ea) (,sym %ea)))
    ((memq sym '(cons eq? eqv? quotient modulo remainder string-ref vector-ref bytevector-u8-ref
                 char=? char<?))
     `(lambda (%ea %eb) (,sym %ea %eb)))
    ((eq? sym '+) (%desugar-eta-variadic-fold '+ 0))
    ((eq? sym '*) (%desugar-eta-variadic-fold '* 1))
    ((eq? sym '-) (%desugar-eta-variadic-sub-div '-))
    ((eq? sym '/) (%desugar-eta-variadic-sub-div '/))
    ((eq? sym 'list) (%desugar-all-rules '(lambda %eta-args %eta-args)))
    ((memq sym '(= < > <= >=)) (%desugar-eta-variadic-cmp sym))
    (else #f)))

(define (%desugar-eta-walk expr env)
  (cond
    ((symbol? expr)
     (if (memq expr env)
         expr
         (or (%desugar-eta-unary-or-binary expr) expr)))
    ((not (pair? expr)) expr)
    (else
     (let ((op (car expr)))
       (cond
         ((memq op '(quote declare define-c-struct %raw-asm %global-ref))
          expr)
         ((eq? op 'annotate)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)))
              (list 'annotate (cadr expr) (%desugar-eta-walk (caddr expr) env))
              expr))
         ((eq? op '%proof-seal)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
              (list '%proof-seal (cadr expr) (caddr expr) (%desugar-eta-walk (cadddr expr) env))
              expr))
         ((eq? op 'if)
          (if (null? (cdddr expr))
              (list 'if (%desugar-eta-walk (cadr expr) env)
                    (%desugar-eta-walk (caddr expr) env))
              (list 'if (%desugar-eta-walk (cadr expr) env)
                    (%desugar-eta-walk (caddr expr) env)
                    (%desugar-eta-walk (cadddr expr) env))))
         ((eq? op 'begin)
          (cons 'begin (map (lambda (e) (%desugar-eta-walk e env)) (cdr expr))))
         ((eq? op 'set!)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)))
              (list 'set! (cadr expr) (%desugar-eta-walk (caddr expr) env))
              expr))
         ((eq? op '%global-set!)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)))
              (list '%global-set! (cadr expr) (%desugar-eta-walk (caddr expr) env))
              expr))
         ((eq? op 'lambda)
          (let* ((ps (cadr expr))
                 (env2 (append (%desugar-formals->syms ps) env)))
            (cons 'lambda (cons ps (map (lambda (e) (%desugar-eta-walk e env2)) (cddr expr))))))
         ((eq? op 'let)
          (let* ((bs (cadr expr))
                 (bvars (map car* bs))
                 (new-bs (map (lambda (b) (list (car b) (%desugar-eta-walk (cadr b) env))) bs))
                 (env2 (append bvars env)))
            (cons 'let (cons new-bs (map (lambda (e) (%desugar-eta-walk e env2)) (cddr expr))))))
         ((eq? op 'letrec)
          (let* ((bs (cadr expr))
                 (bvars (map car* bs))
                 (env2 (append bvars env))
                 (new-bs (map (lambda (b) (list (car b) (%desugar-eta-walk (cadr b) env2))) bs)))
            (cons 'letrec (cons new-bs (map (lambda (e) (%desugar-eta-walk e env2)) (cddr expr))))))
         ((eq? op 'define)
          (let ((target (cadr expr)))
            (if (pair? target)
                (let ((env2 (append (%desugar-formals->syms (cdr target)) env)))
                  (cons 'define (cons target (map (lambda (e) (%desugar-eta-walk e env2)) (cddr expr)))))
                (list 'define target (%desugar-eta-walk (caddr expr) env)))))
         ((pair? op)
          (cons (%desugar-eta-walk op env)
                (map (lambda (a) (%desugar-eta-walk a env)) (cdr expr))))
         (else
          (cons op (map (lambda (a) (%desugar-eta-walk a env)) (cdr expr)))))))))

(define (desugar-eta-expand-value-prims ast)
  (if (and (pair? ast) (eq? (car ast) '%program) (pair? (cdr ast)) (pair? (cddr ast)))
      (let* ((defs (cadr ast))
             (top-env
              (let loop ((ds defs) (acc '()))
                (if (null? ds)
                    acc
                    (let ((d (car ds)))
                      (if (and (pair? d) (eq? (car d) 'define) (pair? (cdr d)))
                          (let ((t (cadr d)))
                            (cond
                              ((symbol? t) (loop (cdr ds) (cons t acc)))
                              ((pair? t) (loop (cdr ds) (cons (car t) acc)))
                              (else (loop (cdr ds) acc))))
                          (loop (cdr ds) acc))))))
             (new-defs (map (lambda (d) (%desugar-eta-walk d top-env)) defs))
             (new-main (%desugar-eta-walk (caddr ast) top-env)))
        (list '%program new-defs new-main))
      (%desugar-eta-walk ast '())))

;;; -----------------------------------------------------------------------
;;; Local set! Assignment Conversion (Mutated Variable Boxing, Issue #1064)
;;; Transforms local set! targets into single-element pair cells (cons v '()),
;;; (car v), and (set-car! v rhs) before scope-resolve/CP0/ANF.
;;; -----------------------------------------------------------------------

(define (%desugar-sym-diff xs ys)
  (let loop ((cur xs) (acc '()))
    (if (null? cur)
        (reverse acc)
        (loop (cdr cur)
              (if (memq (car cur) ys) acc (cons (car cur) acc))))))

(define (%desugar-collect-set-targets expr)
  (cond
    ((not (pair? expr)) '())
    ((memq (car expr) '(quote declare define-c-struct %raw-asm %global-ref)) '())
    ((eq? (car expr) 'set!)
     (let ((rhs-t (if (pair? (cddr expr)) (%desugar-collect-set-targets (caddr expr)) '())))
       (if (and (pair? (cdr expr)) (symbol? (cadr expr)) (not (memq (cadr expr) rhs-t)))
           (cons (cadr expr) rhs-t)
           rhs-t)))
    ((eq? (car expr) 'lambda)
     (let ((ps (%desugar-formals->syms (cadr expr))))
       (%desugar-sym-diff (%desugar-collect-set-targets (cddr expr)) ps)))
    ((eq? (car expr) 'let)
     (let* ((bs (cadr expr))
            (bvars (map car* bs))
            (rhs-ts (let loop ((cur bs) (acc '()))
                      (if (null? cur) acc
                          (loop (cdr cur) (append (%desugar-collect-set-targets (cadar cur)) acc)))))
            (body-ts (%desugar-sym-diff (%desugar-collect-set-targets (cddr expr)) bvars)))
       (append rhs-ts body-ts)))
    ((eq? (car expr) 'letrec)
     (let* ((bs (cadr expr))
            (bvars (map car* bs))
            (all-ts (append
                     (let loop ((cur bs) (acc '()))
                       (if (null? cur) acc
                           (loop (cdr cur) (append (%desugar-collect-set-targets (cadar cur)) acc))))
                     (%desugar-collect-set-targets (cddr expr)))))
       (%desugar-sym-diff all-ts bvars)))
    (else
     (append (%desugar-collect-set-targets (car expr))
             (%desugar-collect-set-targets (cdr expr))))))

(define (%desugar-box-walk expr boxed)
  (cond
    ((symbol? expr)
     (if (memq expr boxed)
         (list 'car expr)
         expr))
    ((not (pair? expr)) expr)
    (else
     (let ((op (car expr)))
       (cond
         ((memq op '(quote declare define-c-struct %raw-asm %global-ref))
          expr)
         ((eq? op 'annotate)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)))
              (list 'annotate (cadr expr) (%desugar-box-walk (caddr expr) boxed))
              expr))
         ((eq? op '%proof-seal)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
              (list '%proof-seal (cadr expr) (caddr expr) (%desugar-box-walk (cadddr expr) boxed))
              expr))
         ((eq? op 'set!)
          (let ((v (cadr expr))
                (new-rhs (%desugar-box-walk (caddr expr) boxed)))
            (if (memq v boxed)
                (list 'set-car! v new-rhs)
                (list 'set! v new-rhs))))
         ((eq? op 'lambda)
          (let* ((ps (cadr expr))
                 (p-syms (%desugar-formals->syms ps))
                 (body-ts (%desugar-collect-set-targets (cddr expr)))
                 (muts (let loop ((cur p-syms) (acc '()))
                         (if (null? cur) (reverse acc)
                             (loop (cdr cur)
                                   (if (memq (car cur) body-ts) (cons (car cur) acc) acc)))))
                 (outer-unshadowed (%desugar-sym-diff boxed p-syms))
                 (boxed2 (append muts outer-unshadowed))
                 (new-bodies (map (lambda (e) (%desugar-box-walk e boxed2)) (cddr expr)))
                 (wrapped-bodies
                  (if (null? muts)
                      new-bodies
                      (let ((box-bs (map (lambda (m) (list m (list 'cons m ''()))) muts)))
                        (list (cons 'let (cons box-bs new-bodies)))))))
            (cons 'lambda (cons ps wrapped-bodies))))
         ((eq? op 'let)
          (let* ((bs (cadr expr))
                 (bvars (map car* bs))
                 (body-ts (%desugar-collect-set-targets (cddr expr)))
                 (muts (let loop ((cur bvars) (acc '()))
                         (if (null? cur) (reverse acc)
                             (loop (cdr cur)
                                   (if (memq (car cur) body-ts) (cons (car cur) acc) acc)))))
                 (new-bs (map (lambda (b)
                                (let* ((v (car b))
                                       (nv (%desugar-box-walk (cadr b) boxed)))
                                  (list v (if (memq v muts) (list 'cons nv ''()) nv))))
                              bs))
                 (boxed2 (append muts (%desugar-sym-diff boxed bvars)))
                 (new-bodies (map (lambda (e) (%desugar-box-walk e boxed2)) (cddr expr))))
            (cons 'let (cons new-bs new-bodies))))
         ((eq? op 'letrec)
          (let* ((bs (cadr expr))
                 (bvars (map car* bs))
                 (lr-ts (append
                         (let loop ((cur bs) (acc '()))
                           (if (null? cur) acc
                               (loop (cdr cur) (append (%desugar-collect-set-targets (cadar cur)) acc))))
                         (%desugar-collect-set-targets (cddr expr))))
                 (muts (let loop ((cur bvars) (acc '()))
                         (if (null? cur) (reverse acc)
                             (loop (cdr cur)
                                   (if (memq (car cur) lr-ts) (cons (car cur) acc) acc)))))
                 (boxed2 (append muts (%desugar-sym-diff boxed bvars))))
            (if (null? muts)
                (let ((new-bs (map (lambda (b) (list (car b) (%desugar-box-walk (cadr b) boxed2))) bs))
                      (new-bodies (map (lambda (e) (%desugar-box-walk e boxed2)) (cddr expr))))
                  (cons 'letrec (cons new-bs new-bodies)))
                (let* ((box-bs (map (lambda (m) (list m (list 'cons #f ''()))) muts))
                       (unmut-bs (let loop ((cur bs) (acc '()))
                                   (if (null? cur) (reverse acc)
                                       (if (memq (caar cur) muts)
                                           (loop (cdr cur) acc)
                                           (loop (cdr cur) (cons (list (caar cur) (%desugar-box-walk (cadar cur) boxed2)) acc))))))
                       (init-sets (let loop ((cur bs) (acc '()))
                                    (if (null? cur) (reverse acc)
                                        (if (memq (caar cur) muts)
                                            (loop (cdr cur) (cons (list 'set-car! (caar cur) (%desugar-box-walk (cadar cur) boxed2)) acc))
                                            (loop (cdr cur) acc)))))
                       (new-bodies (map (lambda (e) (%desugar-box-walk e boxed2)) (cddr expr)))
                       (inner-seq (cons 'begin (append init-sets new-bodies)))
                       (mid-expr (if (null? unmut-bs) inner-seq (list 'letrec unmut-bs inner-seq))))
                  (list 'let box-bs mid-expr)))))
         ((eq? op '%program)
          (list '%program
                (map (lambda (d) (%desugar-box-walk d '())) (cadr expr))
                (%desugar-box-walk (caddr expr) '())))
         ((eq? op 'define)
          (if (pair? (cadr expr))
              (cons 'define (cons (cadr expr) (map (lambda (e) (%desugar-box-walk e '())) (cddr expr))))
              (list 'define (cadr expr) (%desugar-box-walk (caddr expr) '()))))
         (else
          (map (lambda (e) (%desugar-box-walk e boxed)) expr)))))))

(define (desugar-box-mutated-locals ast)
  (if (not (occurs-in? 'set! ast))
      ast
      (%desugar-box-walk ast '())))

(define (desugar-all ir)
  (desugar-box-mutated-locals
   (desugar-eta-expand-value-prims
    (%desugar-all-rules ir))))
