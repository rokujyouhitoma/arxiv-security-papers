;;; =======================================================================
;;; ULisp Compiler Pass 6b: TBAA & Escape Analysis Nanopass
;;; Conforms to DSN-33 Section 8.5 & Issue #525
;;; Based on Cornell CS 6120 (Lesson 10 Alias Analysis) & Bacon's Unified Theory
;;;
;;; Features:
;;; 1. Type-Based Alias Analysis (TBAA): Proves non-interference between
;;;    disjoint Scheme type heaps (Pair, Closure, Vector, Raw memory).
;;;    Enables Redundant Load Elimination (RLE) across stores of disjoint types.
;;; 2. Flow-Sensitive Escape Analysis: Identifies local non-escaping `cons`
;;;    and `%make-closure` instances and promotes them to stack-allocated objects
;;;    (`%stack-cons`, `%make-stack-closure`), completely bypassing heap bump allocation.
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; Part 1: Type-Based Alias Analysis (TBAA) & Redundant Load Elimination
;;; -----------------------------------------------------------------------

;;; Returns the TBAA type class of a memory expression
;;; Returns 'pair, 'closure, 'vector, 'raw, or 'unknown
(define (tbaa-type-class expr)
  (if (not (pair? expr))
      'unknown
      (case (car expr)
        ((annotate) (tbaa-type-class (caddr expr)))
        ((car cdr set-car! set-cdr!) 'pair)
        ((%closure-ref %closure-set!) 'closure)
        ((vector-ref vector-set! %atomic-cas!) 'vector)
        ((bytevector-u8-ref bytevector-u8-set!) 'bytevector)
        ((%raw-load %raw-load-u8 %raw-store!) 'raw)
        (else 'unknown))))

;;; Predicate: Are two memory operations provably disjoint by type?
(define (tbaa-disjoint? t1 t2)
  (cond
    ((or (eq? t1 'unknown) (eq? t2 'unknown)) #f)
    ((eq? t1 t2) #f)
    (else #t)))

;;; Invalidate cached loads affected by a store expression
;;; If store is of type 'T, all cached loads of type 'T (or unknown) are invalidated,
;;; but cached loads of disjoint types are PRESERVED!
(define (tbaa-invalidate-loads store-expr avail-loads)
  (let ((st-type (tbaa-type-class store-expr)))
    (if (eq? st-type 'unknown)
        ;; Unknown store (e.g. arbitrary function call): conservative purge
        '()
        ;; Disjoint type store: retain all loads whose type class is disjoint
        (let loop ((loads avail-loads) (acc '()))
          (if (null? loads)
              (reverse acc)
              (let* ((entry (car loads))
                     (load-type (cadr entry)))
                (if (tbaa-disjoint? st-type load-type)
                    (loop (cdr loads) (cons entry acc))
                    (loop (cdr loads) acc))))))))

;;; Search for an available load matching (op target index/offset)
;;; Entry format: (load-expr type-class var-name)
(define (tbaa-find-load op-expr avail-loads)
  (let loop ((loads avail-loads))
    (if (null? loads)
        #f
        (let ((entry (car loads)))
          (if (equal? (car entry) op-expr)
              (caddr entry)
              (loop (cdr loads)))))))

;;; -----------------------------------------------------------------------
;;; Part 2: Flow-Sensitive Escape Analysis (Monotone Framework)
;;; -----------------------------------------------------------------------

(define *stack-alloc-attr* (string->symbol ":stack-alloc"))

;;; Lattice for escape analysis: Powerset of escaped variable symbols
(define *escape-lattice* (make-powerset-lattice 'escape-analysis #f))
(define (escape-lattice) *escape-lattice*)

(define (ae-unwrap-quote x)
  (if (and (pair? x) (eq? (car x) 'quote) (pair? (cdr x)) (null? (cddr x)))
      (cadr x)
      x))

(define (ae-list-ref lst idx)
  (let loop ((xs lst) (i idx))
    (cond
      ((null? xs) #f)
      ((<= i 0) (car xs))
      (else (loop (cdr xs) (- i 1))))))

(define (ae-proper-params-list? ps)
  (cond
    ((null? ps) #t)
    ((pair? ps) (and (symbol? (car ps)) (ae-proper-params-list? (cdr ps))))
    (else #f)))

;;; Collect all variables that escape a given expression context, consulting
;;; optional interprocedural callee parameter escape summary `summary-alist`.
;;; An object escapes if:
;;; - It is returned from the function (in tail position)
;;; - It is passed as an argument to an external call or an escaping callee parameter
;;; - It is stored into another escaping data structure or global
;;; Employs the Monotone Framework Lattice Join to ensure set deduplication and monotonicity.
(define (collect-escaped-vars-with-summary expr is-tail tco-context? summary-alist)
  (let ((lat (escape-lattice)))
    (cond
      ((symbol? expr)
       (if is-tail (list expr) (lattice-bottom lat)))
      ((not (pair? expr))
       (lattice-bottom lat))
      (else
       (let ((op (car expr)))
         (case op
           ((quote) (lattice-bottom lat))
           ((annotate)
            (collect-escaped-vars-with-summary (caddr expr) is-tail tco-context? summary-alist))
           ((if)
            (let ((test-esc (collect-escaped-vars-with-summary (cadr expr) #f tco-context? summary-alist))
                  (then-esc (collect-escaped-vars-with-summary (caddr expr) is-tail tco-context? summary-alist))
                  (else-esc (if (null? (cdddr expr))
                                (lattice-bottom lat)
                                (collect-escaped-vars-with-summary (cadddr expr) is-tail tco-context? summary-alist))))
              (lattice-join lat test-esc (lattice-join lat then-esc else-esc))))
           ((begin)
            (let loop ((es (cdr expr)) (acc (lattice-bottom lat)))
              (if (null? es)
                  acc
                  (let ((tail? (and is-tail (null? (cdr es)))))
                    (loop (cdr es)
                          (lattice-join lat acc
                                        (collect-escaped-vars-with-summary (car es) tail? tco-context? summary-alist)))))))
         ((let)
          (let* ((bindings (cadr expr))
                 (body (caddr expr))
                 (body-escs (collect-escaped-vars-with-summary body is-tail tco-context? summary-alist))
                 (b-escs
                  (let loop ((bs bindings) (acc (lattice-bottom lat)))
                    (if (null? bs) acc
                        (let* ((b (car bs))
                               (bvar (car b))
                               (brhs (cadr b))
                               (direct-alloc?
                                (and (pair? brhs)
                                     (memq (car brhs)
                                           '(quote annotate car cdr %closure-ref %global-ref
                                             cons %make-closure %make-closure-env))))
                               (rhs-escapes? (or (memq bvar body-escs) (not direct-alloc?))))
                          (loop (cdr bs)
                                (lattice-join lat acc
                                              (collect-escaped-vars-with-summary brhs rhs-escapes? tco-context? summary-alist))))))))
            (lattice-join lat b-escs body-escs)))
         ;; Safe local destructors: car, cdr, %closure-ref, null?, pair? do NOT cause target to escape
         ((car cdr null? pair? not zero? fixnum? integer? string? boolean?)
          (collect-escaped-vars-with-summary (cadr expr) #f tco-context? summary-alist))
         ((%closure-ref %global-ref)
          (lattice-bottom lat))
         ((%direct-call)
          (let* ((callee-sym (ae-unwrap-quote (cadr expr)))
                 (entry (if (and (symbol? callee-sym) (pair? summary-alist))
                            (assq callee-sym summary-alist)
                            #f))
                 (param-flags (if entry (cdr entry) #f))
                 (nflags (if (list? param-flags) (length param-flags) 0)))
            (let loop ((args (cddr expr)) (idx 0) (acc (lattice-bottom lat)))
              (if (null? args) acc
                  (let* ((arg (car args))
                         (arg-escapes?
                          (if (not entry)
                              #t
                              (if (< idx nflags)
                                  (ae-list-ref param-flags idx)
                                  #t)))
                         (arg-esc
                          (if arg-escapes?
                              (if (symbol? arg)
                                  (list arg)
                                  (collect-escaped-vars-with-summary arg #t tco-context? summary-alist))
                              (if (symbol? arg)
                                  (lattice-bottom lat)
                                  (collect-escaped-vars-with-summary arg #f tco-context? summary-alist)))))
                    (loop (cdr args) (+ idx 1) (lattice-join lat arg-esc acc)))))))
         ((%global-set!)
          (let ((stored-val (caddr expr)))
            (if (symbol? stored-val)
                (list stored-val)
                (collect-escaped-vars-with-summary stored-val #t tco-context? summary-alist))))
         ;; Mutations: both target (mutated container needs heap GC write barrier & survives call/cc rewind)
         ;; and stored value escape.
         ((set-car! set-cdr!)
          (let* ((target (cadr expr))
                 (stored-val (caddr expr))
                 (target-esc (if (symbol? target)
                                 (list target)
                                 (collect-escaped-vars-with-summary target #t tco-context? summary-alist)))
                 (val-esc (if (symbol? stored-val)
                              (list stored-val)
                              (collect-escaped-vars-with-summary stored-val #t tco-context? summary-alist))))
            (lattice-join lat target-esc val-esc)))
         ((vector-set!)
          (let ((stored-val (cadddr expr)))
            (if (symbol? stored-val)
                (lattice-join lat (list stored-val)
                              (lattice-join lat (collect-escaped-vars-with-summary (cadr expr) #t tco-context? summary-alist)
                                            (collect-escaped-vars-with-summary (caddr expr) #t tco-context? summary-alist)))
                (lattice-join lat (collect-escaped-vars-with-summary (cadr expr) #t tco-context? summary-alist)
                              (lattice-join lat (collect-escaped-vars-with-summary (caddr expr) #t tco-context? summary-alist)
                                            (collect-escaped-vars-with-summary stored-val #t tco-context? summary-alist))))))
         ((%cont-fun)
          (lattice-join lat
                        (collect-escaped-vars-with-summary (cadddr expr) #t tco-context? summary-alist)
                        (collect-escaped-vars-with-summary (cadr (cdddr expr)) is-tail tco-context? summary-alist)))
         ;; Standard function call or primitive: all arguments escape unless known safe
         (else
          (let ((args-esc
                 (let loop ((args (cdr expr)) (acc (lattice-bottom lat)))
                   (if (null? args) acc
                       (let ((arg (car args)))
                         (loop (cdr args)
                               (if (symbol? arg)
                                   (lattice-join lat (list arg) acc)
                                   (lattice-join lat (collect-escaped-vars-with-summary arg #t tco-context? summary-alist) acc))))))))
            (if (symbol? op)
                (if (and is-tail tco-context?)
                    (lattice-join lat (list op) args-esc)
                    args-esc)
                (lattice-join lat (collect-escaped-vars-with-summary op #t tco-context? summary-alist) args-esc))))))))))

(define (collect-escaped-vars-in expr is-tail tco-context?)
  (collect-escaped-vars-with-summary expr is-tail tco-context? '()))

(define (collect-escaped-vars expr is-tail)
  (collect-escaped-vars-with-summary expr is-tail #f '()))

;;; Compute interprocedural callee parameter escape summary over (%program functions main-expr).
;;; Returns alist: ((fn-label . (esc-param-0? esc-param-1? ...)) ...)
(define (compute-interprocedural-escape-summary program)
  (if (not (and (pair? program) (eq? (car program) '%program) (pair? (cdr program))))
      '()
      (let* ((functions (cadr program))
             (init-summary
              (let loop ((fs functions) (acc '()))
                (if (null? fs)
                    (reverse acc)
                    (let* ((fn-def (car fs))
                           (lbl (if (and (pair? fn-def) (pair? (cdr fn-def))) (cadr fn-def) #f))
                           (params (if (and (pair? fn-def) (pair? (cdr fn-def)) (pair? (cddr fn-def))) (caddr fn-def) '())))
                      (if (and lbl (ae-proper-params-list? params))
                          (loop (cdr fs) (cons (cons lbl (map (lambda (_p) #f) params)) acc))
                          (loop (cdr fs) acc)))))))
        (if (null? init-summary)
            '()
            (let iter-loop ((iter 0) (cur-summary init-summary))
              (if (>= iter 8)
                  cur-summary
                  (let* ((next-summary
                          (let loop ((fs functions) (acc '()))
                            (if (null? fs)
                                (reverse acc)
                                (let* ((fn-def (car fs))
                                       (lbl (cadr fn-def))
                                       (params (caddr fn-def))
                                       (body (cadddr fn-def)))
                                  (if (and lbl (ae-proper-params-list? params))
                                      (let* ((esc (collect-escaped-vars-with-summary body #t #t cur-summary))
                                             (flags (map (lambda (p) (if (memq p esc) #t #f)) params)))
                                        (loop (cdr fs) (cons (cons lbl flags) acc)))
                                      (loop (cdr fs) acc)))))))
                    (if (equal? next-summary cur-summary)
                        next-summary
                        (iter-loop (+ iter 1) next-summary)))))))))

;;; -----------------------------------------------------------------------
;;; Part 3: AST Transformation (Stack Promotion & Redundant Load Elimination)
;;; -----------------------------------------------------------------------

(define (alias-escape-transform-expr-in expr escaped-set avail-loads tco-context?)
  (cond
    ((not (pair? expr)) expr)
    (else
     (let ((op (car expr)))
       (case op
         ((quote) expr)
         ((annotate)
          (list 'annotate (cadr expr)
                (alias-escape-transform-expr-in (caddr expr) escaped-set avail-loads tco-context?)))

         ;; TBAA Load: (car p), (cdr p), (%closure-ref c i)
         ((car cdr %closure-ref)
          (let ((cached-var (tbaa-find-load expr avail-loads)))
            (if cached-var
                cached-var
                (cons op (map (lambda (e) (alias-escape-transform-expr-in e escaped-set avail-loads tco-context?))
                              (cdr expr))))))

         ;; TBAA Store: invalidates only non-disjoint types
         ((set-car! set-cdr! %closure-set! vector-set! bytevector-u8-set! %raw-store! %atomic-cas! %memory-fence)
          (cons op (map (lambda (e) (alias-escape-transform-expr-in e escaped-set avail-loads tco-context?))
                        (cdr expr))))

         ((%direct-call)
          (cons '%direct-call
                (cons (cadr expr)
                      (map (lambda (e) (alias-escape-transform-expr-in e escaped-set avail-loads tco-context?))
                           (cddr expr)))))

         ((%global-ref)
          expr)

         ((%global-set!)
          (list '%global-set! (cadr expr)
                (alias-escape-transform-expr-in (caddr expr) escaped-set avail-loads tco-context?)))

         ((if)
          (let* ((test (alias-escape-transform-expr-in (cadr expr) escaped-set avail-loads tco-context?))
                 (then (alias-escape-transform-expr-in (caddr expr) escaped-set avail-loads tco-context?))
                 (else-part (if (null? (cdddr expr))
                                #f
                                (alias-escape-transform-expr-in (cadddr expr) escaped-set avail-loads tco-context?))))
            (list 'if test then else-part)))

         ((begin)
          (let loop ((es (cdr expr)) (cur-loads avail-loads) (acc '()))
            (if (null? es)
                (cons 'begin (reverse acc))
                (let* ((e (car es))
                       (transformed (alias-escape-transform-expr-in e escaped-set cur-loads tco-context?))
                       (next-loads
                        (if (and (pair? e) (memq (car e) '(set-car! set-cdr! %closure-set! vector-set! bytevector-u8-set! %raw-store! %atomic-cas! %memory-fence)))
                            (tbaa-invalidate-loads e cur-loads)
                            cur-loads)))
                  (loop (cdr es) next-loads (cons transformed acc))))))

         ((let)
          (let* ((bindings (cadr expr))
                 (body (caddr expr))
                 ;; Process bindings and detect Stack Allocations
                 (trans-bindings
                  (map
                   (lambda (b)
                     (let* ((var (car b))
                            (val (cadr b))
                            (escapes? (memq var escaped-set)))
                       (cond
                         ;; Non-escaping pair: promote to %stack-cons
                         ((and (not escapes?) (pair? val) (eq? (car val) 'cons))
                          (list var (cons '%stack-cons
                                          (map (lambda (e) (alias-escape-transform-expr-in e escaped-set avail-loads tco-context?))
                                               (cdr val)))))
                         ;; Non-escaping %make-closure-env: promote to (annotate #:stack-alloc (%make-closure-env ...))
                         ((and (not escapes?) (pair? val) (eq? (car val) '%make-closure-env))
                          (list var (list 'annotate *stack-alloc-attr*
                                          (cons '%make-closure-env
                                                (map (lambda (e) (alias-escape-transform-expr-in e escaped-set avail-loads tco-context?))
                                                     (cdr val))))))
                         ;; Non-escaping closure: promote to %make-stack-closure
                         ((and (not escapes?) (pair? val) (eq? (car val) '%make-closure))
                          (list var (cons '%make-stack-closure
                                          (map (lambda (e) (alias-escape-transform-expr-in e escaped-set avail-loads tco-context?))
                                               (cdr val)))))
                         (else
                          (list var (alias-escape-transform-expr-in val escaped-set avail-loads tco-context?))))))
                   bindings))
                 ;; Record available loads from bindings
                 (new-avail-loads
                  (let loop ((bs trans-bindings) (cur-loads avail-loads))
                    (if (null? bs) cur-loads
                        (let* ((b (car bs))
                               (v (car b))
                               (raw-rhs (cadr b))
                               (rhs (if (and (pair? raw-rhs) (eq? (car raw-rhs) 'annotate))
                                        (caddr raw-rhs)
                                        raw-rhs)))
                          (if (and (pair? rhs) (memq (car rhs) '(car cdr %closure-ref)))
                              (let ((tc (tbaa-type-class rhs)))
                                (loop (cdr bs) (cons (list rhs tc v) cur-loads)))
                              (loop (cdr bs) cur-loads))))))
                 (new-body (alias-escape-transform-expr-in body escaped-set new-avail-loads tco-context?)))
            (list 'let trans-bindings new-body)))

         ((%cont-fun)
          (let* ((f-name (cadr expr))
                 (params (caddr expr))
                 (f-body (cadddr expr))
                 (in-body (cadr (cdddr expr)))
                 (f-esc (collect-escaped-vars-in f-body #t tco-context?))
                 (new-f-body (alias-escape-transform-expr-in f-body f-esc avail-loads tco-context?))
                 (new-in-body (alias-escape-transform-expr-in in-body escaped-set avail-loads tco-context?)))
            (list '%cont-fun f-name params new-f-body new-in-body)))

         (else
          (cons (alias-escape-transform-expr-in op escaped-set avail-loads tco-context?)
                (map (lambda (e) (alias-escape-transform-expr-in e escaped-set avail-loads tco-context?))
                     (cdr expr)))))))))

(define (alias-escape-transform-expr expr escaped-set avail-loads)
  (alias-escape-transform-expr-in expr escaped-set avail-loads #f))

;;; Optimize a single procedure or top-level expression
(define (alias-escape-optimize-function-with-summary fn-def summary-alist)
  (let* ((label (cadr fn-def))
         (params (caddr fn-def))
         (body (cadddr fn-def))
         (escaped-set (collect-escaped-vars-with-summary body #t #t summary-alist))
         (optimized-body (alias-escape-transform-expr-in body escaped-set '() #t)))
    (list '%function label params optimized-body)))

(define (alias-escape-optimize-function fn-def)
  (alias-escape-optimize-function-with-summary fn-def '()))

;;; Pass 6b Main Entrypoint
;;; Input: (%program functions main-expr)
;;; Output: (%program optimized-functions optimized-main-expr)
(define (alias-escape-all program)
  (if (and (pair? program) (eq? (car program) '%program))
      (let* ((functions (cadr program))
             (main-expr (caddr program))
             (summary-alist
              (if (analysis-valid? 'escape-summary program)
                  (get-cached-analysis 'escape-summary)
                  (compute-interprocedural-escape-summary program)))
             (opt-functions (map (lambda (fn) (alias-escape-optimize-function-with-summary fn summary-alist))
                                 functions))
             (main-esc (collect-escaped-vars-with-summary main-expr #t #f summary-alist))
             (opt-main (alias-escape-transform-expr main-expr main-esc '())))
        (list '%program opt-functions opt-main))
      ;; Fallback if single expression
      (let ((esc (collect-escaped-vars program #t)))
        (alias-escape-transform-expr program esc '()))))

;;; -----------------------------------------------------------------------
;;; Part 4: Scalar Replacement of Aggregates (SRA / Pass 121 - Issue #974)
;;; -----------------------------------------------------------------------

(define (sra-atomic-pure? expr)
  (or (symbol? expr)
      (number? expr)
      (boolean? expr)
      (char? expr)
      (string? expr)
      (null? expr)
      (and (pair? expr) (eq? (car expr) 'quote))))

(define (sra-collect-mutated-vars expr)
  (cond
    ((not (pair? expr)) '())
    ((eq? (car expr) 'quote) '())
    ((and (memq (car expr) '(set! %global-set!))
          (pair? (cdr expr))
          (symbol? (cadr expr)))
     (let ((rhs-muts (if (pair? (cddr expr)) (sra-collect-mutated-vars (caddr expr)) '())))
       (cons (cadr expr) rhs-muts)))
    (else
     (let loop ((xs expr) (acc '()))
       (if (null? xs)
           acc
           (let ((m (sra-collect-mutated-vars (car xs))))
             (loop (cdr xs)
                   (if (null? m) acc (append m acc)))))))))

(define (sra-operands-unmutated? opnds mutated-vars)
  (let loop ((xs opnds))
    (if (null? xs)
        #t
        (let ((v (car xs)))
          (if (and (symbol? v) (memq v mutated-vars))
              #f
              (loop (cdr xs)))))))

(define (sra-binding-names bs)
  (let loop ((xs bs) (acc '()))
    (if (null? xs)
        acc
        (let ((b (car xs)))
          (loop (cdr xs)
                (if (and (pair? b) (symbol? (car b)))
                    (cons (car b) acc)
                    acc))))))

(define (sra-pair-uses-only? var expr)
  (cond
    ((eq? expr var) #f)
    ((not (pair? expr)) #t)
    ((eq? (car expr) 'quote) #t)
    ((and (memq (car expr) '(car cdr))
          (pair? (cdr expr))
          (null? (cddr expr))
          (eq? (cadr expr) var))
     #t)
    ((and (eq? (car expr) 'let)
          (pair? (cdr expr))
          (list? (cadr expr))
          (pair? (cddr expr)))
     (let ((bs (cadr expr))
           (body (caddr expr)))
       (and (let loop ((xs bs))
              (or (null? xs)
                  (and (sra-pair-uses-only? var (cadr (car xs)))
                       (loop (cdr xs)))))
            (if (memq var (sra-binding-names bs))
                #t
                (sra-pair-uses-only? var body)))))
    ((and (eq? (car expr) '%cont-fun)
          (pair? (cdr expr))
          (pair? (cddr expr))
          (pair? (cdddr expr))
          (pair? (cddddr expr)))
     (let ((params (caddr expr))
           (f-body (cadddr expr))
           (in-body (cadr (cdddr expr))))
       (and (if (and (list? params) (memq var params))
                #t
                (sra-pair-uses-only? var f-body))
            (sra-pair-uses-only? var in-body))))
    (else
     (and (sra-pair-uses-only? var (car expr))
          (let loop ((xs (cdr expr)))
            (or (null? xs)
                (and (sra-pair-uses-only? var (car xs))
                     (loop (cdr xs)))))))))

(define (sra-closure-uses-only? var expr max-idx)
  (cond
    ((eq? expr var) #f)
    ((not (pair? expr)) #t)
    ((eq? (car expr) 'quote) #t)
    ((and (eq? (car expr) '%closure-ref)
          (pair? (cdr expr))
          (pair? (cddr expr))
          (null? (cdddr expr))
          (eq? (cadr expr) var)
          (integer? (caddr expr))
          (>= (caddr expr) 1)
          (<= (caddr expr) max-idx))
     #t)
    ((and (eq? (car expr) 'let)
          (pair? (cdr expr))
          (list? (cadr expr))
          (pair? (cddr expr)))
     (let ((bs (cadr expr))
           (body (caddr expr)))
       (and (let loop ((xs bs))
              (or (null? xs)
                  (and (sra-closure-uses-only? var (cadr (car xs)) max-idx)
                       (loop (cdr xs)))))
            (if (memq var (sra-binding-names bs))
                #t
                (sra-closure-uses-only? var body max-idx)))))
    ((and (eq? (car expr) '%cont-fun)
          (pair? (cdr expr))
          (pair? (cddr expr))
          (pair? (cdddr expr))
          (pair? (cddddr expr)))
     (let ((params (caddr expr))
           (f-body (cadddr expr))
           (in-body (cadr (cdddr expr))))
       (and (if (and (list? params) (memq var params))
                #t
                (sra-closure-uses-only? var f-body max-idx))
            (sra-closure-uses-only? var in-body max-idx))))
    (else
     (and (sra-closure-uses-only? var (car expr) max-idx)
          (let loop ((xs (cdr expr)))
            (or (null? xs)
                (and (sra-closure-uses-only? var (car xs) max-idx)
                     (loop (cdr xs)))))))))

(define (sra-unwrap-alloc-rhs rhs)
  (if (and (pair? rhs)
           (eq? (car rhs) 'annotate)
           (pair? (cdr rhs))
           (pair? (cddr rhs)))
      (caddr rhs)
      rhs))

(define (sra-env-remove-keys env keys)
  (let loop ((es env) (acc '()))
    (if (null? es)
        (reverse acc)
        (if (memq (caar es) keys)
            (loop (cdr es) acc)
            (loop (cdr es) (cons (car es) acc))))))

(define (sra-transform-expr expr escaped-set sra-env tco-context?)
  (cond
    ((not (pair? expr)) expr)
    (else
     (let ((op (car expr)))
       (case op
         ((quote) expr)
         ((annotate)
          (list 'annotate (cadr expr)
                (sra-transform-expr (caddr expr) escaped-set sra-env tco-context?)))
         ((car)
          (let ((arg (cadr expr)))
            (let ((entry (if (symbol? arg) (assq arg sra-env) #f)))
              (if (and entry (eq? (cadr entry) 'pair))
                  (caddr entry)
                  (list 'car (sra-transform-expr arg escaped-set sra-env tco-context?))))))
         ((cdr)
          (let ((arg (cadr expr)))
            (let ((entry (if (symbol? arg) (assq arg sra-env) #f)))
              (if (and entry (eq? (cadr entry) 'pair))
                  (cadddr entry)
                  (list 'cdr (sra-transform-expr arg escaped-set sra-env tco-context?))))))
         ((%closure-ref)
          (let ((arg (cadr expr))
                (idx (caddr expr)))
            (let ((entry (if (and (symbol? arg) (integer? idx)) (assq arg sra-env) #f)))
              (if (and entry (eq? (cadr entry) 'closure))
                  (ae-list-ref (cddr entry) (- idx 1))
                  (list '%closure-ref
                        (sra-transform-expr arg escaped-set sra-env tco-context?)
                        idx)))))
         ((if)
          (let ((test (sra-transform-expr (cadr expr) escaped-set sra-env tco-context?))
                (then (sra-transform-expr (caddr expr) escaped-set sra-env tco-context?)))
            (if (null? (cdddr expr))
                (list 'if test then)
                (list 'if test then
                      (sra-transform-expr (cadddr expr) escaped-set sra-env tco-context?)))))
         ((begin)
          (cons 'begin
                (map (lambda (e) (sra-transform-expr e escaped-set sra-env tco-context?))
                     (cdr expr))))
         ((let)
          (let* ((bindings (cadr expr))
                 (body (caddr expr))
                 (mutated-vars (sra-collect-mutated-vars body))
                 (b-names (sra-binding-names bindings))
                 (base-env (sra-env-remove-keys sra-env b-names))
                 (trans-bindings
                  (map (lambda (b)
                         (list (car b)
                               (sra-transform-expr (cadr b) escaped-set sra-env tco-context?)))
                       bindings)))
            (let loop ((bs trans-bindings)
                       (kept-rev '())
                       (cur-env base-env))
              (if (null? bs)
                  (let* ((kept (reverse kept-rev))
                         (new-body (sra-transform-expr body escaped-set cur-env tco-context?)))
                    (if (null? kept)
                        new-body
                        (list 'let kept new-body)))
                  (let* ((b (car bs))
                         (var (car b))
                         (rhs (cadr b))
                         (inner (sra-unwrap-alloc-rhs rhs))
                         (can-replace? (and (symbol? var)
                                            (not (memq var escaped-set))
                                            (not (memq var mutated-vars)))))
                    (cond
                      ((and can-replace?
                            (pair? inner)
                            (memq (car inner) '(cons %stack-cons))
                            (pair? (cdr inner))
                            (pair? (cddr inner))
                            (null? (cdddr inner))
                            (sra-atomic-pure? (cadr inner))
                            (sra-atomic-pure? (caddr inner))
                            (sra-operands-unmutated? (cdr inner) mutated-vars)
                            (sra-pair-uses-only? var body))
                       (loop (cdr bs)
                             kept-rev
                             (cons (list var 'pair (cadr inner) (caddr inner)) cur-env)))
                      ((and can-replace?
                            (pair? inner)
                            (memq (car inner) '(%make-closure %make-stack-closure %make-closure-env))
                            (pair? (cdr inner))
                            (let ((captured (cddr inner)))
                              (and (let check ((xs captured))
                                     (or (null? xs)
                                         (and (sra-atomic-pure? (car xs))
                                              (check (cdr xs)))))
                                   (sra-operands-unmutated? captured mutated-vars)
                                   (sra-closure-uses-only? var body (length captured)))))
                       (loop (cdr bs)
                             kept-rev
                             (cons (cons var (cons 'closure (cddr inner))) cur-env)))
                      (else
                       (loop (cdr bs) (cons b kept-rev) cur-env))))))))
         ((%cont-fun)
          (let* ((f-name (cadr expr))
                 (params (caddr expr))
                 (f-body (cadddr expr))
                 (in-body (cadr (cdddr expr)))
                 (f-esc (collect-escaped-vars-in f-body #t tco-context?))
                 (param-names (if (list? params) params '()))
                 (f-env (sra-env-remove-keys sra-env param-names))
                 (new-f-body (sra-transform-expr f-body f-esc f-env tco-context?))
                 (new-in-body (sra-transform-expr in-body escaped-set sra-env tco-context?)))
            (list '%cont-fun f-name params new-f-body new-in-body)))
         (else
          (cons (sra-transform-expr op escaped-set sra-env tco-context?)
                (map (lambda (e) (sra-transform-expr e escaped-set sra-env tco-context?))
                     (cdr expr)))))))))

(define (sra-optimize-function fn-def summary-alist)
  (let* ((label (cadr fn-def))
         (params (caddr fn-def))
         (body (cadddr fn-def))
         (escaped-set (collect-escaped-vars-with-summary body #t #t summary-alist))
         (opt-body (sra-transform-expr body escaped-set '() #t)))
    (list '%function label params opt-body)))

(define (sra-all program)
  (if (and (pair? program) (eq? (car program) '%program))
      (let* ((functions (cadr program))
             (main-expr (caddr program))
             (summary-alist
              (if (analysis-valid? 'escape-summary program)
                  (get-cached-analysis 'escape-summary)
                  (compute-interprocedural-escape-summary program)))
             (opt-functions (map (lambda (fn) (sra-optimize-function fn summary-alist))
                                 functions))
             (main-esc (collect-escaped-vars-with-summary main-expr #t #f summary-alist))
             (opt-main (sra-transform-expr main-expr main-esc '() #f)))
        (list '%program opt-functions opt-main))
      (let ((esc (collect-escaped-vars program #t)))
        (sra-transform-expr program esc '() #f))))

;;; -----------------------------------------------------------------------
;;; Phase N1 Borrow Hint Export (Issue #1044)
;;; -----------------------------------------------------------------------

(define (alias-export-borrow-hints fn-def)
  (if (not (and (pair? fn-def) (>= (length fn-def) 4) (eq? (car fn-def) '%function)))
      '()
      (let* ((params (caddr fn-def))
             (body (cadddr fn-def))
             (escaped (collect-escaped-vars-in body #t #t)))
        (let loop ((ps (if (list? params) params '())) (acc '()))
          (if (null? ps)
              (reverse acc)
              (let ((p (car ps)))
                (if (and (symbol? p) (not (memq p escaped)))
                    (loop (cdr ps) (cons (list p 'non-escaped-unique) acc))
                    (loop (cdr ps) acc))))))))
