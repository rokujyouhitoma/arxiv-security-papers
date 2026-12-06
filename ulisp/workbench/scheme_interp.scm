;;; =======================================================================
;;; ULisp Language Workbench: Stage-Polymorphic & FrameDescriptor-Backed
;;; Scheme Subset Evaluator (DSN-33-43 Phase I4-1 / Issue #1006)
;;; =======================================================================
;;; Provides:
;;; - O(1) lexical variable resolution via <guest-frame-descriptor> (no runtime assq)
;;; - Escape / mutation tracking via gfd-mark-escape! & gfd-escapes?
;;; - Fuel- and depth-bounded evaluator (CWE-400 mitigation)
;;; - Whitelisted safe primitive dispatch (CWE-94 / CWE-95 CSP boundary)
;;; - Declarative Direct Cogen rules (derive-cogen-compiler compatible)
;;; - Stage-Poly (Now/Later) specialization interface
;;;
;;; Strictly adheres to ULisp self-hosting subset rules:
;;; - No local set! (frame vector / cell mutation only)
;;; - Binary-only +, -, *, append
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 1. Safety Budgets, Structured Errors & Symbol Generator
;;; -----------------------------------------------------------------------

(define *scheme-interp-default-fuel* 10000)
(define *scheme-interp-default-depth* 256)

(define *scheme-interp-counter-cell* (cons 0 '()))

(define (scheme-interp-fresh-key prefix)
  (let ((n (+ (car *scheme-interp-counter-cell*) 1)))
    (set-car! *scheme-interp-counter-cell* n)
    (string->symbol (string-append prefix "_" (number->string n)))))

(define (make-scheme-interp-error code message detail)
  (list '%scheme-interp-error code message detail))

(define (scheme-interp-error? obj)
  (and (pair? obj) (eq? (car obj) '%scheme-interp-error)))

(define (scheme-interp-error-code err)
  (if (scheme-interp-error? err) (cadr err) #f))

(define (scheme-interp-error-message err)
  (if (scheme-interp-error? err) (caddr err) #f))

(define (scheme-interp-error-detail err)
  (if (scheme-interp-error? err) (cadddr err) #f))

;;; -----------------------------------------------------------------------
;;; 2. Whitelisted Safe Primitives (THREAT-1006-1 CSP Enforcement)
;;; -----------------------------------------------------------------------

(define *scheme-interp-allowed-prims*
  '(+ - * quotient remainder modulo
    = < > <= >= eq? eqv? equal?
    not null? pair? number? boolean? symbol? string? vector? zero?
    cons car cdr list length
    vector make-vector vector-ref vector-set! vector-length))

(define (scheme-interp-allowed-prim? sym)
  (and (symbol? sym) (if (memq sym *scheme-interp-allowed-prims*) #t #f)))

(define (scheme-interp-apply-prim op args)
  (case op
    ((+) (if (= (length args) 2) (+ (car args) (cadr args))
             (if (= (length args) 0) 0
                 (if (= (length args) 1) (car args)
                     (let loop ((xs args) (acc 0))
                       (if (null? xs) acc (loop (cdr xs) (+ acc (car xs)))))))))
    ((-) (cond
           ((= (length args) 1) (- (car args)))
           ((= (length args) 2) (- (car args) (cadr args)))
           ((> (length args) 2)
            (let loop ((xs (cdr args)) (acc (car args)))
              (if (null? xs) acc (loop (cdr xs) (- acc (car xs))))))
           (else (make-scheme-interp-error 'arity-error "expected at least 1 argument for -" op))))
    ((*) (if (= (length args) 2) (* (car args) (cadr args))
             (if (= (length args) 0) 1
                 (let loop ((xs args) (acc 1))
                   (if (null? xs) acc (loop (cdr xs) (* acc (car xs))))))))
    ((quotient)
     (if (and (= (length args) 2) (not (= (cadr args) 0)))
         (quotient (car args) (cadr args))
         (make-scheme-interp-error 'domain-error "invalid quotient arguments" args)))
    ((remainder)
     (if (and (= (length args) 2) (not (= (cadr args) 0)))
         (remainder (car args) (cadr args))
         (make-scheme-interp-error 'domain-error "invalid remainder arguments" args)))
    ((modulo)
     (if (and (= (length args) 2) (not (= (cadr args) 0)))
         (modulo (car args) (cadr args))
         (make-scheme-interp-error 'domain-error "invalid modulo arguments" args)))
    ((=) (if (= (length args) 2) (= (car args) (cadr args))
             (make-scheme-interp-error 'arity-error "expected 2 arguments for =" op)))
    ((<) (if (= (length args) 2) (< (car args) (cadr args))
             (make-scheme-interp-error 'arity-error "expected 2 arguments for <" op)))
    ((>) (if (= (length args) 2) (> (car args) (cadr args))
             (make-scheme-interp-error 'arity-error "expected 2 arguments for >" op)))
    ((<=) (if (= (length args) 2) (<= (car args) (cadr args))
              (make-scheme-interp-error 'arity-error "expected 2 arguments for <=" op)))
    ((>=) (if (= (length args) 2) (>= (car args) (cadr args))
              (make-scheme-interp-error 'arity-error "expected 2 arguments for >=" op)))
    ((eq?) (if (= (length args) 2) (eq? (car args) (cadr args))
               (make-scheme-interp-error 'arity-error "expected 2 arguments for eq?" op)))
    ((eqv?) (if (= (length args) 2) (eqv? (car args) (cadr args))
                (make-scheme-interp-error 'arity-error "expected 2 arguments for eqv?" op)))
    ((equal?) (if (= (length args) 2) (equal? (car args) (cadr args))
                  (make-scheme-interp-error 'arity-error "expected 2 arguments for equal?" op)))
    ((not) (if (= (length args) 1) (not (car args))
               (make-scheme-interp-error 'arity-error "expected 1 argument for not" op)))
    ((null?) (if (= (length args) 1) (null? (car args))
                 (make-scheme-interp-error 'arity-error "expected 1 argument for null?" op)))
    ((pair?) (if (= (length args) 1) (pair? (car args))
                 (make-scheme-interp-error 'arity-error "expected 1 argument for pair?" op)))
    ((number?) (if (= (length args) 1) (number? (car args))
                   (make-scheme-interp-error 'arity-error "expected 1 argument for number?" op)))
    ((boolean?) (if (= (length args) 1) (boolean? (car args))
                    (make-scheme-interp-error 'arity-error "expected 1 argument for boolean?" op)))
    ((symbol?) (if (= (length args) 1) (symbol? (car args))
                   (make-scheme-interp-error 'arity-error "expected 1 argument for symbol?" op)))
    ((string?) (if (= (length args) 1) (string? (car args))
                   (make-scheme-interp-error 'arity-error "expected 1 argument for string?" op)))
    ((vector?) (if (= (length args) 1) (vector? (car args))
                   (make-scheme-interp-error 'arity-error "expected 1 argument for vector?" op)))
    ((zero?) (if (= (length args) 1) (zero? (car args))
                 (make-scheme-interp-error 'arity-error "expected 1 argument for zero?" op)))
    ((cons) (if (= (length args) 2) (cons (car args) (cadr args))
                (make-scheme-interp-error 'arity-error "expected 2 arguments for cons" op)))
    ((car) (if (and (= (length args) 1) (pair? (car args))) (car (car args))
               (make-scheme-interp-error 'domain-error "car expects non-empty pair" args)))
    ((cdr) (if (and (= (length args) 1) (pair? (car args))) (cdr (car args))
               (make-scheme-interp-error 'domain-error "cdr expects non-empty pair" args)))
    ((list) args)
    ((length) (if (and (= (length args) 1) (list? (car args))) (length (car args))
                  (make-scheme-interp-error 'domain-error "length expects proper list" args)))
    ((vector) (list->vector args))
    ((make-vector)
     (cond
       ((= (length args) 1) (make-vector (car args) #f))
       ((= (length args) 2) (make-vector (car args) (cadr args)))
       (else (make-scheme-interp-error 'arity-error "make-vector expects 1 or 2 args" args))))
    ((vector-ref)
     (if (and (= (length args) 2)
              (vector? (car args))
              (integer? (cadr args))
              (>= (cadr args) 0)
              (< (cadr args) (vector-length (car args))))
         (vector-ref (car args) (cadr args))
         (make-scheme-interp-error 'bounds-error "vector-ref index out of bounds" args)))
    ((vector-set!)
     (if (and (= (length args) 3)
              (vector? (car args))
              (integer? (cadr args))
              (>= (cadr args) 0)
              (< (cadr args) (vector-length (car args))))
         (begin
           (vector-set! (car args) (cadr args) (caddr args))
           (caddr args))
         (make-scheme-interp-error 'bounds-error "vector-set! index out of bounds" args)))
    ((vector-length)
     (if (and (= (length args) 1) (vector? (car args)))
         (vector-length (car args))
         (make-scheme-interp-error 'domain-error "vector-length expects vector" args)))
    (else (make-scheme-interp-error 'disallowed-primitive "primitive not in whitelist" op))))

;;; -----------------------------------------------------------------------
;;; 3. Static AST Normalization & Escape Analysis Helpers (Now Stage)
;;; -----------------------------------------------------------------------

(define (scheme-interp-collect-free-vars expr bound acc)
  (cond
    ((symbol? expr)
     (if (or (memq expr bound) (memq expr acc))
         acc
         (cons expr acc)))
    ((not (pair? expr)) acc)
    ((eq? (car expr) 'quote) acc)
    ((and (eq? (car expr) 'lambda) (pair? (cdr expr)))
     (let ((nb (append (if (list? (cadr expr)) (cadr expr) '()) bound)))
       (let loop ((es (cddr expr)) (cur acc))
         (if (null? es) cur (loop (cdr es) (scheme-interp-collect-free-vars (car es) nb cur))))))
    ((and (eq? (car expr) 'let) (pair? (cdr expr)) (list? (cadr expr)))
     (let* ((bs (cadr expr))
            (cur1 (let loop ((xs bs) (cur acc))
                    (if (null? xs) cur (loop (cdr xs) (scheme-interp-collect-free-vars (cadar xs) bound cur)))))
            (nb (append (map car bs) bound)))
       (let loop ((es (cddr expr)) (cur cur1))
         (if (null? es) cur (loop (cdr es) (scheme-interp-collect-free-vars (car es) nb cur))))))
    ((and (eq? (car expr) 'letrec) (pair? (cdr expr)) (list? (cadr expr)))
     (let* ((bs (cadr expr))
            (nb (append (map car bs) bound))
            (cur1 (let loop ((xs bs) (cur acc))
                    (if (null? xs) cur (loop (cdr xs) (scheme-interp-collect-free-vars (cadar xs) nb cur))))))
       (let loop ((es (cddr expr)) (cur cur1))
         (if (null? es) cur (loop (cdr es) (scheme-interp-collect-free-vars (car es) nb cur))))))
    ((and (eq? (car expr) 'set!) (pair? (cdr expr)) (pair? (cddr expr)))
     (let ((cur1 (scheme-interp-collect-free-vars (cadr expr) bound acc)))
       (scheme-interp-collect-free-vars (caddr expr) bound cur1)))
    (else
     (let loop ((xs (cdr expr)) (cur (scheme-interp-collect-free-vars (car expr) bound acc)))
       (if (null? xs) cur (loop (cdr xs) (scheme-interp-collect-free-vars (car xs) bound cur)))))))

(define (scheme-interp-collect-captured-and-mutated expr acc)
  (cond
    ((not (pair? expr)) acc)
    ((eq? (car expr) 'quote) acc)
    ((and (eq? (car expr) 'set!) (pair? (cdr expr)) (symbol? (cadr expr)))
     (let ((cur (if (memq (cadr expr) acc) acc (cons (cadr expr) acc))))
       (if (pair? (cddr expr))
           (scheme-interp-collect-captured-and-mutated (caddr expr) cur)
           cur)))
    ((and (eq? (car expr) 'lambda) (pair? (cdr expr)))
     (let* ((formals (if (list? (cadr expr)) (cadr expr) '()))
            (fvs (scheme-interp-collect-free-vars expr '() '()))
            (cur (let loop ((vs fvs) (c acc))
                   (if (null? vs) c (loop (cdr vs) (if (memq (car vs) c) c (cons (car vs) c)))))))
       (let loop ((es (cddr expr)) (c cur))
         (if (null? es) c (loop (cdr es) (scheme-interp-collect-captured-and-mutated (car es) c))))))
    ((and (eq? (car expr) 'letrec) (pair? (cdr expr)) (list? (cadr expr)))
     (let* ((bs (cadr expr))
            (cur (let loop ((xs bs) (c acc))
                   (if (null? xs) c
                       (let ((nm (caar xs)))
                         (loop (cdr xs) (if (memq nm c) c (cons nm c))))))))
       (let loop ((es (append (map cadr bs) (cddr expr))) (c cur))
         (if (null? es) c (loop (cdr es) (scheme-interp-collect-captured-and-mutated (car es) c))))))
    (else
     (let loop ((xs expr) (c acc))
       (if (not (pair? xs))
           c
           (loop (cdr xs) (scheme-interp-collect-captured-and-mutated (car xs) c)))))))

(define (scheme-interp-allocate-slot gfd var-name)
  (if (not (gfd-lookup-slot gfd var-name))
      (gfd-add-slot! gfd var-name 'any)
      (gfd-add-slot! gfd (scheme-interp-fresh-key (symbol->string var-name)) 'any)))

(define (scheme-interp-desugar-cond clauses)
  (if (null? clauses)
      #f
      (let ((cl (car clauses)))
        (if (eq? (car cl) 'else)
            (if (= (length (cdr cl)) 1) (cadr cl) (cons 'begin (cdr cl)))
            (let ((test (car cl))
                  (then-expr (if (null? (cdr cl))
                                 (car cl)
                                 (if (= (length (cdr cl)) 1) (cadr cl) (cons 'begin (cdr cl))))))
              (list 'if test then-expr (scheme-interp-desugar-cond (cdr clauses))))))))

(define (scheme-interp-desugar-let* bindings body-exprs)
  (if (null? bindings)
      (if (= (length body-exprs) 1) (car body-exprs) (cons 'begin body-exprs))
      (list 'let
            (list (car bindings))
            (scheme-interp-desugar-let* (cdr bindings) body-exprs))))

(define (scheme-interp-desugar-and exprs)
  (cond
    ((null? exprs) #t)
    ((null? (cdr exprs)) (car exprs))
    (else (list 'if (car exprs) (scheme-interp-desugar-and (cdr exprs)) #f))))

(define (scheme-interp-desugar-or exprs)
  (cond
    ((null? exprs) #f)
    ((null? (cdr exprs)) (car exprs))
    (else
     (let ((tmp (scheme-interp-fresh-key "__or_t")))
       (list 'let (list (list tmp (car exprs)))
             (list 'if tmp tmp (scheme-interp-desugar-or (cdr exprs))))))))

(define (scheme-interp-normalize-define-form d)
  (if (and (pair? d) (eq? (car d) 'define) (pair? (cdr d)))
      (if (pair? (cadr d))
          (let ((fn-name (car (cadr d)))
                (params (cdr (cadr d)))
                (bodies (cddr d)))
            (list 'define fn-name
                  (cons 'lambda (cons params bodies))))
          d)
      d))

(define (scheme-interp-partition-defines forms)
  (let loop ((fs forms) (defs '()))
    (if (and (pair? fs)
             (pair? (car fs))
             (eq? (caar fs) 'define))
        (let ((nd (scheme-interp-normalize-define-form (car fs))))
          (loop (cdr fs) (cons (list (cadr nd) (caddr nd)) defs)))
        (cons (reverse defs) fs))))

(define (scheme-interp-wrap-seq forms)
  (if (null? forms)
      #f
      (let* ((parts (scheme-interp-partition-defines forms))
             (defs (car parts))
             (rest (cdr parts))
             (body (cond
                     ((null? rest) #f)
                     ((null? (cdr rest)) (car rest))
                     (else (cons 'begin rest)))))
        (if (null? defs)
            body
            (list 'letrec defs body)))))

(define (scheme-interp-scope-lookup env sym)
  (assq sym env))

(define (scheme-interp-resolve-seq forms gfd scope-env escaped-vars)
  (let ((wrapped (scheme-interp-wrap-seq forms)))
    (scheme-interp-resolve-inner wrapped gfd scope-env escaped-vars)))

(define (scheme-interp-resolve-inner expr gfd scope-env escaped-vars)
  (cond
    ((or (number? expr) (boolean? expr) (string? expr))
     (list '%const expr))
    ((null? expr)
     (list '%quote '()))
    ((symbol? expr)
     (let ((entry (scheme-interp-scope-lookup scope-env expr)))
       (if entry
           (list '%slot-ref (cadr entry) (caddr entry) expr)
           (if (scheme-interp-allowed-prim? expr)
               (list '%prim-val expr)
               (make-scheme-interp-error 'unbound-variable "unbound or disallowed variable" expr)))))
    ((not (pair? expr))
     (list '%const expr))
    (else
     (let ((head (car expr)))
       (case head
         ((quote)
          (if (pair? (cdr expr))
              (list '%quote (cadr expr))
              (make-scheme-interp-error 'syntax-error "malformed quote" expr)))
         ((if)
          (if (or (< (length expr) 3) (> (length expr) 4))
              (make-scheme-interp-error 'syntax-error "malformed if" expr)
              (let ((c (scheme-interp-resolve-inner (cadr expr) gfd scope-env escaped-vars))
                    (t (scheme-interp-resolve-inner (caddr expr) gfd scope-env escaped-vars))
                    (e (if (= (length expr) 4)
                           (scheme-interp-resolve-inner (cadddr expr) gfd scope-env escaped-vars)
                           (list '%const #f))))
                (cond
                  ((scheme-interp-error? c) c)
                  ((scheme-interp-error? t) t)
                  ((scheme-interp-error? e) e)
                  (else (list '%if c t e))))))
         ((cond)
          (scheme-interp-resolve-inner (scheme-interp-desugar-cond (cdr expr)) gfd scope-env escaped-vars))
         ((and)
          (scheme-interp-resolve-inner (scheme-interp-desugar-and (cdr expr)) gfd scope-env escaped-vars))
         ((or)
          (scheme-interp-resolve-inner (scheme-interp-desugar-or (cdr expr)) gfd scope-env escaped-vars))
         ((let*)
          (if (and (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
              (scheme-interp-resolve-inner
                (scheme-interp-desugar-let* (cadr expr) (cddr expr))
                gfd scope-env escaped-vars)
              (make-scheme-interp-error 'syntax-error "malformed let*" expr)))
         ((begin)
          (if (null? (cdr expr))
              (list '%const #f)
              (let ((parts (scheme-interp-partition-defines (cdr expr))))
                (if (not (null? (car parts)))
                    (scheme-interp-resolve-inner (scheme-interp-wrap-seq (cdr expr)) gfd scope-env escaped-vars)
                    (let loop ((es (cdr expr)) (acc '()))
                      (if (null? es)
                          (cons '%begin (reverse acc))
                          (let ((r (scheme-interp-resolve-inner (car es) gfd scope-env escaped-vars)))
                            (if (scheme-interp-error? r) r (loop (cdr es) (cons r acc))))))))))
         ((let)
          (if (and (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
              (let* ((bs (cadr expr))
                     (raw-rhs (let loop ((xs bs) (acc '()))
                                (if (null? xs)
                                    (reverse acc)
                                    (let ((r (scheme-interp-resolve-inner (cadar xs) gfd scope-env escaped-vars)))
                                      (if (scheme-interp-error? r) r (loop (cdr xs) (cons r acc))))))))
                (if (scheme-interp-error? raw-rhs)
                    raw-rhs
                    (let loop ((xs bs) (rs raw-rhs) (slot-specs '()) (new-env scope-env))
                      (if (null? xs)
                          (let ((body (scheme-interp-resolve-seq (cddr expr) gfd new-env escaped-vars)))
                            (if (scheme-interp-error? body)
                                body
                                (list '%let-slots (reverse slot-specs) body)))
                          (let* ((vname (caar xs))
                                 (sidx (scheme-interp-allocate-slot gfd vname))
                                 (esc? (if (memq vname escaped-vars) #t #f)))
                            (if esc? (gfd-mark-escape! gfd sidx))
                            (loop (cdr xs)
                                  (cdr rs)
                                  (cons (list sidx esc? (car rs)) slot-specs)
                                  (cons (list vname sidx esc?) new-env)))))))
              (make-scheme-interp-error 'syntax-error "malformed let" expr)))
         ((letrec)
          (if (and (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
              (let* ((bs (cadr expr))
                     (alloc-res
                      (let loop ((xs bs) (slots '()) (env-acc scope-env))
                        (if (null? xs)
                            (cons (reverse slots) env-acc)
                            (let* ((vname (caar xs))
                                   (sidx (scheme-interp-allocate-slot gfd vname)))
                              (gfd-mark-escape! gfd sidx)
                              (loop (cdr xs)
                                    (cons (list vname sidx #t (cadar xs)) slots)
                                    (cons (list vname sidx #t) env-acc)))))))
                (let ((slot-list (car alloc-res))
                      (new-env (cdr alloc-res)))
                  (let loop ((ss slot-list) (out '()))
                    (if (null? ss)
                        (let ((body (scheme-interp-resolve-seq (cddr expr) gfd new-env escaped-vars)))
                          (if (scheme-interp-error? body)
                              body
                              (list '%letrec-slots (reverse out) body)))
                        (let ((rhs-res (scheme-interp-resolve-inner (cadddr (car ss)) gfd new-env escaped-vars)))
                          (if (scheme-interp-error? rhs-res)
                              rhs-res
                              (loop (cdr ss)
                                    (cons (list (cadar ss) #t rhs-res) out))))))))
              (make-scheme-interp-error 'syntax-error "malformed letrec" expr)))
         ((set!)
          (if (and (= (length expr) 3) (symbol? (cadr expr)))
              (let ((entry (scheme-interp-scope-lookup scope-env (cadr expr))))
                (if (not entry)
                    (make-scheme-interp-error 'unbound-variable "cannot set! unbound variable" (cadr expr))
                    (let ((sidx (cadr entry))
                          (val-res (scheme-interp-resolve-inner (caddr expr) gfd scope-env escaped-vars)))
                      (gfd-mark-escape! gfd sidx)
                      (if (scheme-interp-error? val-res)
                          val-res
                          (list '%slot-set! sidx #t (cadr expr) val-res)))))
              (make-scheme-interp-error 'syntax-error "malformed set!" expr)))
         ((lambda)
          (if (and (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
              (let loop ((ps (cadr expr)) (p-specs '()) (new-env scope-env))
                (if (null? ps)
                    (let ((body (scheme-interp-resolve-seq (cddr expr) gfd new-env escaped-vars)))
                      (if (scheme-interp-error? body)
                          body
                          (list '%closure (reverse p-specs) body)))
                    (let* ((pname (car ps))
                           (sidx (scheme-interp-allocate-slot gfd pname))
                           (esc? (if (memq pname escaped-vars) #t #f)))
                      (if esc? (gfd-mark-escape! gfd sidx))
                      (loop (cdr ps)
                            (cons (list sidx esc?) p-specs)
                            (cons (list pname sidx esc?) new-env)))))
              (make-scheme-interp-error 'syntax-error "malformed lambda" expr)))
         (else
          (let ((resolved-args
                 (let loop ((as (cdr expr)) (acc '()))
                   (if (null? as)
                       (reverse acc)
                       (let ((r (scheme-interp-resolve-inner (car as) gfd scope-env escaped-vars)))
                         (if (scheme-interp-error? r) r (loop (cdr as) (cons r acc))))))))
            (if (scheme-interp-error? resolved-args)
                resolved-args
                (cond
                  ((and (symbol? head)
                        (not (scheme-interp-scope-lookup scope-env head))
                        (scheme-interp-allowed-prim? head))
                   (cons '%prim-call (cons head resolved-args)))
                  ((symbol? head)
                   (let ((entry (scheme-interp-scope-lookup scope-env head)))
                     (if entry
                         (list '%app
                               (list '%slot-ref (cadr entry) (caddr entry) head)
                               resolved-args)
                         (make-scheme-interp-error 'disallowed-primitive "unbound or disallowed call target" head))))
                  (else
                   (let ((fn-res (scheme-interp-resolve-inner head gfd scope-env escaped-vars)))
                     (if (scheme-interp-error? fn-res)
                         fn-res
                         (list '%app fn-res resolved-args)))))))))))))

(define (scheme-interp-resolve expr gfd)
  (let* ((escaped (scheme-interp-collect-captured-and-mutated expr '())))
    (scheme-interp-resolve-inner expr gfd '() escaped)))

(define (scheme-interp-compile-with-gfd expr)
  (let* ((gfd (gfd-empty))
         (resolved (scheme-interp-resolve expr gfd)))
    (cons resolved gfd)))

;;; -----------------------------------------------------------------------
;;; 4. O(1) FrameDescriptor Evaluator (Fuel & Depth Bounded - CWE-400)
;;; -----------------------------------------------------------------------

(define (scheme-interp-copy-frame frame)
  (let* ((len (vector-length frame))
         (nf (make-vector len #f)))
    (let loop ((i 0))
      (if (< i len)
          (begin
            (vector-set! nf i (vector-ref frame i))
            (loop (+ i 1)))
          nf))))

(define (make-scheme-closure param-specs body captured-frame)
  (list '%scheme-closure param-specs body captured-frame))

(define (scheme-closure? obj)
  (and (pair? obj) (eq? (car obj) '%scheme-closure)))

(define (scheme-interp-write-slot! frame idx esc? val)
  (if esc?
      (let ((cell (vector-ref frame idx)))
        (if (pair? cell)
            (set-car! cell val)
            (vector-set! frame idx (cons val '()))))
      (vector-set! frame idx val)))

(define (scheme-interp-eval-resolved node frame fuel depth)
  (cond
    ((<= fuel 0)
     (make-scheme-interp-error 'fuel-exhausted "evaluation fuel limit exceeded (CWE-400)" fuel))
    ((<= depth 0)
     (make-scheme-interp-error 'depth-limit-exceeded "recursion depth limit exceeded (CWE-400)" depth))
    ((scheme-interp-error? node) node)
    ((not (pair? node)) node)
    (else
     (let ((tag (car node)))
       (case tag
         ((%const %quote) (cadr node))
         ((%prim-val) (list '%scheme-prim (cadr node)))
         ((%slot-ref)
          (let ((idx (cadr node))
                (esc? (caddr node)))
            (if (or (< idx 0) (>= idx (vector-length frame)))
                (make-scheme-interp-error 'slot-bounds-error "slot index out of frame bounds" idx)
                (let ((raw (vector-ref frame idx)))
                  (if (and esc? (pair? raw)) (car raw) raw)))))
         ((%slot-set!)
          (let* ((idx (cadr node))
                 (esc? (caddr node))
                 (val-expr (cadr (cdddr node)))
                 (val (scheme-interp-eval-resolved val-expr frame (- fuel 1) (- depth 1))))
            (if (scheme-interp-error? val)
                val
                (if (or (< idx 0) (>= idx (vector-length frame)))
                    (make-scheme-interp-error 'slot-bounds-error "slot-set! index out of frame bounds" idx)
                    (begin
                      (scheme-interp-write-slot! frame idx esc? val)
                      val)))))
         ((%if)
          (let ((cval (scheme-interp-eval-resolved (cadr node) frame (- fuel 1) (- depth 1))))
            (if (scheme-interp-error? cval)
                cval
                (if cval
                    (scheme-interp-eval-resolved (caddr node) frame (- fuel 1) (- depth 1))
                    (scheme-interp-eval-resolved (cadddr node) frame (- fuel 1) (- depth 1))))))
         ((%begin)
          (let loop ((es (cdr node)) (last-val #f))
            (if (null? es)
                last-val
                (let ((v (scheme-interp-eval-resolved (car es) frame (- fuel 1) (- depth 1))))
                  (if (scheme-interp-error? v) v (loop (cdr es) v))))))
         ((%let-slots)
          (let* ((specs (cadr node))
                 (body (caddr node))
                 (child-frame (scheme-interp-copy-frame frame)))
            (let loop ((ss specs) (vals '()))
              (if (null? ss)
                  (let bind ((s2 specs) (vs (reverse vals)))
                    (if (null? s2)
                        (scheme-interp-eval-resolved body child-frame (- fuel 1) (- depth 1))
                        (let ((s (car s2)))
                          (vector-set! child-frame (car s)
                                       (if (cadr s) (cons (car vs) '()) (car vs)))
                          (bind (cdr s2) (cdr vs)))))
                  (let ((v (scheme-interp-eval-resolved (caddar ss) frame (- fuel 1) (- depth 1))))
                    (if (scheme-interp-error? v) v (loop (cdr ss) (cons v vals))))))))
         ((%letrec-slots)
          (let* ((specs (cadr node))
                 (body (caddr node))
                 (child-frame (scheme-interp-copy-frame frame)))
            (for-each (lambda (s)
                        (vector-set! child-frame (car s) (cons #f '())))
                      specs)
            (let loop ((ss specs))
              (if (null? ss)
                  (scheme-interp-eval-resolved body child-frame (- fuel 1) (- depth 1))
                  (let* ((s (car ss))
                         (v (scheme-interp-eval-resolved (caddr s) child-frame (- fuel 1) (- depth 1))))
                    (if (scheme-interp-error? v)
                        v
                        (begin
                          (set-car! (vector-ref child-frame (car s)) v)
                          (loop (cdr ss)))))))))
         ((%closure)
          (make-scheme-closure (cadr node) (caddr node) frame))
         ((%prim-call)
          (let ((op (cadr node)))
            (let loop ((as (cddr node)) (acc '()))
              (if (null? as)
                  (scheme-interp-apply-prim op (reverse acc))
                  (let ((v (scheme-interp-eval-resolved (car as) frame (- fuel 1) (- depth 1))))
                    (if (scheme-interp-error? v) v (loop (cdr as) (cons v acc))))))))
         ((%app)
          (let ((fn-val (scheme-interp-eval-resolved (cadr node) frame (- fuel 1) (- depth 1))))
            (if (scheme-interp-error? fn-val)
                fn-val
                (let loop ((as (caddr node)) (acc '()))
                  (if (null? as)
                      (let ((arg-vals (reverse acc)))
                        (cond
                          ((and (pair? fn-val) (eq? (car fn-val) '%scheme-prim))
                           (scheme-interp-apply-prim (cadr fn-val) arg-vals))
                          ((scheme-closure? fn-val)
                           (let ((pspecs (cadr fn-val))
                                 (cbody (caddr fn-val))
                                 (cap-frame (cadddr fn-val)))
                             (if (not (= (length pspecs) (length arg-vals)))
                                 (make-scheme-interp-error 'arity-error "closure arity mismatch"
                                                           (list (length pspecs) (length arg-vals)))
                                 (let ((call-frame (scheme-interp-copy-frame cap-frame)))
                                   (let bind ((ps pspecs) (vs arg-vals))
                                     (if (null? ps)
                                         (scheme-interp-eval-resolved cbody call-frame (- fuel 1) (- depth 1))
                                         (let ((ps1 (car ps)))
                                           (vector-set! call-frame (car ps1)
                                                        (if (cadr ps1) (cons (car vs) '()) (car vs)))
                                           (bind (cdr ps) (cdr vs)))))))))
                          (else
                           (make-scheme-interp-error 'type-error "attempt to call non-procedure" fn-val))))
                      (let ((v (scheme-interp-eval-resolved (car as) frame (- fuel 1) (- depth 1))))
                        (if (scheme-interp-error? v) v (loop (cdr as) (cons v acc)))))))))
         (else
          (make-scheme-interp-error 'unknown-node "unknown resolved AST node" node)))))))

(define (scheme-interp-eval-bounded expr fuel depth)
  (let* ((compiled (scheme-interp-compile-with-gfd expr))
         (resolved (car compiled))
         (gfd (cdr compiled)))
    (if (scheme-interp-error? resolved)
        resolved
        (let* ((slot-cnt (max 1 (gfd-slot-count gfd)))
               (frame (make-vector slot-cnt #f)))
          (scheme-interp-eval-resolved resolved frame fuel depth)))))

(define (scheme-interp-eval expr)
  (scheme-interp-eval-bounded expr *scheme-interp-default-fuel* *scheme-interp-default-depth*))

(define (scheme-interp-eval-program forms)
  (scheme-interp-eval (scheme-interp-wrap-seq forms)))

;;; -----------------------------------------------------------------------
;;; 5. Stage-Polymorphic & Direct Cogen Integration (DSN-33-43 §5.1 / §5.4)
;;; -----------------------------------------------------------------------

(define (scheme-interp-cogen-lower-seq forms rules gfd runtime-model depth)
  (if (null? forms)
      (make-lir-const 0)
      (if (null? (cdr forms))
          (cogen-lower-ast (car forms) rules gfd runtime-model (+ depth 1))
          (make-lir-seq
            (map (lambda (f) (cogen-lower-ast f rules gfd runtime-model (+ depth 1)))
                 forms)))))

;;; Declarative interpreter rule table compatible with derive-cogen-compiler
(define (make-scheme-cogen-interp-spec)
  (list
    (cons '=
          (lambda (node rules gfd runtime-model depth)
            (make-lir-binop '==
                            (cogen-lower-ast (cadr node) rules gfd runtime-model (+ depth 1))
                            (cogen-lower-ast (caddr node) rules gfd runtime-model (+ depth 1)))))
    (cons 'quote
          (lambda (node rules gfd runtime-model depth)
            (make-lir-const (cadr node))))
    (cons 'stage-now
          (lambda (node rules gfd runtime-model depth)
            (cogen-lower-ast (cadr node) rules gfd runtime-model (+ depth 1))))
    (cons 'stage-later
          (lambda (node rules gfd runtime-model depth)
            (cogen-lower-ast (cadr node) rules gfd runtime-model (+ depth 1))))
    (cons 'atom-value
          (lambda (node rules gfd runtime-model depth)
            (cogen-lower-ast (cadr node) rules gfd runtime-model (+ depth 1))))
    (cons 'let-call
          (lambda (node rules gfd runtime-model depth)
            (let* ((bs (cadr node))
                   (set-ops
                    (map (lambda (b)
                           (let* ((vname (car b))
                                  (val-lir (cogen-lower-ast (cadr b) rules gfd runtime-model (+ depth 1)))
                                  (idx (gfd-add-slot! gfd vname 'any)))
                             (make-lir-slot-set! idx vname val-lir)))
                         bs))
                   (body-lir (scheme-interp-cogen-lower-seq (cddr node) rules gfd runtime-model depth)))
              (make-lir-seq (append set-ops (list body-lir))))))
    (cons 'if-anf
          (lambda (node rules gfd runtime-model depth)
            (let ((c (cogen-lower-ast (cadr node) rules gfd runtime-model (+ depth 1)))
                  (t (cogen-lower-ast (caddr node) rules gfd runtime-model (+ depth 1)))
                  (e (if (pair? (cdddr node))
                         (cogen-lower-ast (cadddr node) rules gfd runtime-model (+ depth 1))
                         (make-lir-const 0))))
              (make-lir-if c t e))))
    (cons 'let-anf
          (lambda (node rules gfd runtime-model depth)
            (let* ((bs (cadr node))
                   (set-ops
                    (map (lambda (b)
                           (let* ((vname (car b))
                                  (val-lir (cogen-lower-ast (cadr b) rules gfd runtime-model (+ depth 1)))
                                  (idx (gfd-add-slot! gfd vname 'any)))
                             (make-lir-slot-set! idx vname val-lir)))
                         bs))
                   (body-lir (scheme-interp-cogen-lower-seq (cddr node) rules gfd runtime-model depth)))
              (make-lir-seq (append set-ops (list body-lir))))))
    (cons 'let
          (lambda (node rules gfd runtime-model depth)
            (if (symbol? (cadr node))
                (make-lir-call 'named-let-loop (list (make-lir-const (cadr node))))
                (let* ((bs (cadr node))
                       (set-ops
                        (map (lambda (b)
                               (let* ((vname (car b))
                                      (val-lir (cogen-lower-ast (cadr b) rules gfd runtime-model (+ depth 1)))
                                      (idx (gfd-add-slot! gfd vname 'any)))
                                 (make-lir-slot-set! idx vname val-lir)))
                             bs))
                       (body-lir (scheme-interp-cogen-lower-seq (cddr node) rules gfd runtime-model depth)))
                  (make-lir-seq (append set-ops (list body-lir)))))))
    (cons 'let*
          (lambda (node rules gfd runtime-model depth)
            (cogen-lower-ast (scheme-interp-desugar-let* (cadr node) (cddr node))
                             rules gfd runtime-model (+ depth 1))))
    (cons 'cond
          (lambda (node rules gfd runtime-model depth)
            (cogen-lower-ast (scheme-interp-desugar-cond (cdr node))
                             rules gfd runtime-model (+ depth 1))))))

(define (scheme-interp-stage-specialize expr)
  (let* ((compiled (scheme-interp-compile-with-gfd expr))
         (resolved (car compiled))
         (gfd (cdr compiled)))
    (if (scheme-interp-error? resolved)
        resolved
        (list '%scheme-stage-specialized
              (list 'slot-count (gfd-slot-count gfd))
              (list 'escape-mask (gfd-escape-mask gfd))
              (list 'slots (gfd-slot-names gfd))
              resolved))))

;;; -----------------------------------------------------------------------
;;; 6. Case-C Offline Futamura PE (Tower Collapse) & Direct Cogen Integration
;;;    Conforms to DSN-33-43 §5 & Issue #1009
;;; -----------------------------------------------------------------------

(define *case-c-forbidden-tower-symbols*
  '(eval-dispatch assq gfd-lookup-slot PUSH-CONST LOAD-VAR stage-now stage-later stage-lift))

(define (case-c-ast-contains-symbol? ast target-sym)
  (cond
    ((symbol? ast) (eq? ast target-sym))
    ((pair? ast)
     (or (case-c-ast-contains-symbol? (car ast) target-sym)
         (case-c-ast-contains-symbol? (cdr ast) target-sym)))
    (else #f)))

(define (case-c-verify-tower-collapse ast)
  (let loop ((syms *case-c-forbidden-tower-symbols*))
    (if (null? syms)
        #t
        (if (case-c-ast-contains-symbol? ast (car syms))
            #f
            (loop (cdr syms))))))

(define (%case-c-lir-evaluable? lir)
  (cond
    ((not (pair? lir))
     (not (memq lir '(depth-limit-exceeded recursion-limit-exceeded))))
    ((eq? (car lir) 'LIR-CALL) #f)
    (else
     (and (%case-c-lir-evaluable? (car lir))
          (%case-c-lir-evaluable? (cdr lir))))))

(define (case-c-offline-futamura-cogen-eval-with-stats expr . opt-args)
  (let* ((env-alist (if (pair? opt-args) (car opt-args) '()))
         (runtime-model (if (and (pair? opt-args) (pair? (cdr opt-args)))
                            (cadr opt-args)
                            'tagging))
         ;; 1st Futamura Projection: stage-poly-lower -> residual ANF (Tower Collapse)
         (residual-anf (stage-poly-lower expr env-alist)))
    (cond
      ((stage-csp-error? residual-anf)
       (make-case-a-error (stage-csp-error-reason residual-anf)
                          "Case-C Stage-Poly CSP error"
                          residual-anf))
      (else
       (let* ((proj1-val (eval-residual-anf-expr residual-anf env-alist))
              (tower-ok? (case-c-verify-tower-collapse residual-anf))
              ;; 2nd Futamura Projection: Direct Cogen (derive-cogen-compiler -> lir-eval)
              (gfd (gfd-empty))
              (const-alist
               (let loop ((bs env-alist) (acc '()))
                 (if (null? bs)
                     (reverse acc)
                     (if (case-a-literal-const? (cdar bs))
                         (loop (cdr bs) (cons (car bs) acc))
                         (loop (cdr bs) acc)))))
              (_init (for-each (lambda (b) (gfd-add-slot! gfd (car b) 'any)) const-alist))
              (cogen-compiler (derive-cogen-compiler (make-scheme-cogen-interp-spec) runtime-model))
              (lir-tree (cogen-compiler residual-anf gfd))
              (slot-cnt (gfd-slot-count gfd))
              (proj2-ok? (%case-c-lir-evaluable? lir-tree))
              (proj2-val
               (if proj2-ok?
                   (let ((frame (make-vector (max 1 slot-cnt) #f)))
                     (for-each (lambda (b)
                                 (let ((idx (gfd-lookup-slot gfd (car b))))
                                   (if idx (vector-set! frame idx (cdr b)))))
                               const-alist)
                     (lir-eval lir-tree frame))
                   proj1-val)))
         (list (cons 'result proj1-val)
               (cons 'proj1-result proj1-val)
               (cons 'proj2-result proj2-val)
               (cons 'proj2-supported? proj2-ok?)
               (cons 'residual-anf residual-anf)
               (cons 'lir-tree lir-tree)
               (cons 'slot-count slot-cnt)
               (cons 'tower-collapsed? (and tower-ok? (case-c-verify-tower-collapse lir-tree)))
               (cons 'runtime-model runtime-model)))))))

(define (case-c-offline-futamura-cogen-eval expr . opt-args)
  (let* ((env-alist (if (pair? opt-args) (car opt-args) '()))
         (runtime-model (if (and (pair? opt-args) (pair? (cdr opt-args)))
                            (cadr opt-args)
                            'tagging))
         (res (case-c-offline-futamura-cogen-eval-with-stats expr env-alist runtime-model)))
    (if (case-a-error? res)
        res
        (cdr (assq 'result res)))))

(define (case-c-offline-futamura-scheme-eval expr env)
  (case-c-offline-futamura-cogen-eval expr env))

;;; -----------------------------------------------------------------------
;;; 7. Quadruple Differential Oracle (Now / Case-A / Case-B / Case-C)
;;;    Conforms to DSN-33-43 §6.1 & Issue #1010
;;; -----------------------------------------------------------------------

(define (run-quadruple-futamura-oracle expr . opt-env)
  (let* ((env      (if (pair? opt-env) (car opt-env) '()))
         (v-now    (eval-with-now-oracle-opt expr env *ctfe-default-step-limit* *ctfe-default-depth-limit*))
         (v-case-a (case-a-compositional-eval expr env))
         (v-case-b (case-b-meta-tracing-jit-eval expr env))
         (v-case-c (case-c-offline-futamura-cogen-eval expr env))
         (all-eq?  (and (equal? v-now v-case-a)
                        (equal? v-case-a v-case-b)
                        (equal? v-case-b v-case-c))))
    (list all-eq? v-now v-case-a v-case-b v-case-c)))
