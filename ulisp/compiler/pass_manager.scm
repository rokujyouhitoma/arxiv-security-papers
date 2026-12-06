;;; =======================================================================
;;; ULisp Compiler: Unified Pass Manager & Optimization Pipeline Scheduler
;;; Conforms to DSN-33 Architecture Specification & Issue #598
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 1. Pass Descriptor Record & Accessors
;;; -----------------------------------------------------------------------
;;; Each pass is represented as a structured 10-element tuple:
;;;   (list 'pass-descriptor id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory?)
;;; Optional trailing contract args (:requires ... :preserves ... :invalidates ...
;;; or positional (requires preserves invalidates)) register pass analysis contracts.

(define (parse-pass-descriptor-contract-opts opts)
  (cond
    ((null? opts) (list #f '() #f '()))
    ((and (list? (car opts))
          (pair? (car opts))
          (pair? (caar opts))
          (memq (caaar opts) '(requires preserves invalidates :requires :preserves :invalidates)))
     ;; Alist form: '((requires . (...)) (preserves . (...)) (invalidates . (...)))
     (let loop ((xs (car opts)) (reqs '()) (pres #f) (invs '()))
       (if (null? xs)
           (list #t reqs pres invs)
           (let ((k (caar xs)) (v (cdar xs)))
             (cond
               ((memq k '(requires :requires)) (loop (cdr xs) (normalize-analysis-spec-list v) pres invs))
               ((memq k '(preserves :preserves)) (loop (cdr xs) reqs (normalize-analysis-spec-list v) invs))
               ((memq k '(invalidates :invalidates)) (loop (cdr xs) reqs pres (normalize-analysis-spec-list v)))
               (else (loop (cdr xs) reqs pres invs)))))))
    ((memq (car opts) '(:requires :preserves :invalidates requires preserves invalidates))
     (let loop ((rem opts) (reqs '()) (pres #f) (invs '()))
       (if (or (null? rem) (null? (cdr rem)))
           (list #t reqs pres invs)
           (let ((k (car rem)) (v (normalize-analysis-spec-list (cadr rem))))
             (cond
               ((memq k '(:requires requires)) (loop (cddr rem) (append reqs v) pres invs))
               ((memq k '(:preserves preserves)) (loop (cddr rem) reqs (append (if pres pres '()) v) invs))
               ((memq k '(:invalidates invalidates)) (loop (cddr rem) reqs pres (append invs v)))
               (else (loop (cdr rem) reqs pres invs)))))))
    (else
     ;; Positional form: (reqs [pres [invs]])
     (let* ((reqs (normalize-analysis-spec-list (car opts)))
            (pres (if (pair? (cdr opts)) (normalize-analysis-spec-list (cadr opts)) #f))
            (invs (if (and (pair? (cdr opts)) (pair? (cddr opts)))
                      (normalize-analysis-spec-list (caddr opts))
                      '())))
       (list #t reqs pres invs)))))

(define (make-pass-descriptor-with-opts id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory? contract-opts)
  (let ((parsed (parse-pass-descriptor-contract-opts contract-opts)))
    (if (car parsed)
        (register-pass-proc-analysis-contract! pass-fn id (cadr parsed) (caddr parsed) (cadddr parsed))))
  (list 'pass-descriptor id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory?))

(cond-expand
  (ulisp
   (define (make-pass-descriptor id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory?)
     (make-pass-descriptor-with-opts id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory? '())))
  (else
   (define make-pass-descriptor
     (case-lambda
       ((id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory?)
        (make-pass-descriptor-with-opts id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory? '()))
       ((id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory? o1)
        (make-pass-descriptor-with-opts id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory? (list o1)))
       ((id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory? o1 o2)
        (make-pass-descriptor-with-opts id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory? (list o1 o2)))
       ((id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory? o1 o2 o3)
        (make-pass-descriptor-with-opts id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory? (list o1 o2 o3)))
       ((id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory? o1 o2 o3 o4)
        (make-pass-descriptor-with-opts id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory? (list o1 o2 o3 o4)))
       ((id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory? o1 o2 o3 o4 o5)
        (make-pass-descriptor-with-opts id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory? (list o1 o2 o3 o4 o5)))
       ((id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory? o1 o2 o3 o4 o5 o6)
        (make-pass-descriptor-with-opts id name category opt-level pass-fn verifier-phase in-lang out-lang prerequisites mandatory? (list o1 o2 o3 o4 o5 o6)))))))

(define (pass-descriptor? obj)
  (and (pair? obj) (eq? (car obj) 'pass-descriptor)))

(define (pass-id p) (cadr p))
(define (pass-name p) (caddr p))
(define (pass-category p) (cadddr p))
(define (pass-opt-level p) (car (cddddr p)))
(define (pass-fn p) (cadr (cddddr p)))
(define (pass-verifier-phase p) (caddr (cddddr p)))
(define (pass-in-lang p) (cadddr (cddddr p)))
(define (pass-out-lang p) (car (cddddr (cddddr p))))
(define (pass-prerequisites p) (cadr (cddddr (cddddr p))))
(define (pass-mandatory? p) (caddr (cddddr (cddddr p))))

(define (set-pass-analysis-contract! pass-or-id requires preserves invalidates)
  (cond
    ((pass-descriptor? pass-or-id)
     (register-pass-proc-analysis-contract! (pass-fn pass-or-id) (pass-id pass-or-id) requires preserves invalidates))
    ((procedure? pass-or-id)
     (let ((existing (lookup-pass-analysis-contract pass-or-id)))
       (register-pass-proc-analysis-contract! pass-or-id
                                              (if existing (car existing) pass-or-id)
                                              requires preserves invalidates)))
    (else
     (register-pass-analysis-contract! pass-or-id requires preserves invalidates))))

(define (pass-analysis-contract pass-or-id)
  (cond
    ((pass-descriptor? pass-or-id)
     (or (lookup-pass-analysis-contract (pass-id pass-or-id))
         (lookup-pass-analysis-contract (pass-fn pass-or-id))))
    ((symbol? pass-or-id)
     (let ((direct (lookup-pass-analysis-contract pass-or-id)))
       (if direct
           direct
           (if (pass-registered? pass-or-id)
               (lookup-pass-analysis-contract (pass-fn (lookup-pass pass-or-id)))
               #f))))
    ((procedure? pass-or-id)
     (lookup-pass-analysis-contract pass-or-id))
    (else #f)))

(define (pass-requires-analyses pass-or-id)
  (let ((c (pass-analysis-contract pass-or-id)))
    (if c (cadr c) '())))

(define (pass-preserves-analyses pass-or-id)
  (let ((c (pass-analysis-contract pass-or-id)))
    (if c (caddr c) #f)))

(define (pass-invalidates-analyses pass-or-id)
  (let ((c (pass-analysis-contract pass-or-id)))
    (if c (cadddr c) '())))

;;; -----------------------------------------------------------------------
;;; 1.1 Pipeline Descriptor Record & Accessors (DSN-33-01 T6.1 / Issue #768)
;;; -----------------------------------------------------------------------
;;; A pipeline descriptor represents a named, end-to-end transformation flow:
;;;   (list 'pipeline-descriptor name doc passes target-ir options)

(define (make-pipeline-descriptor name doc passes target-ir options)
  (list 'pipeline-descriptor name doc passes target-ir options))

(define (pipeline-descriptor? obj)
  (and (pair? obj) (eq? (car obj) 'pipeline-descriptor)))

(define (pipeline-desc-name p) (cadr p))
(define (pipeline-desc-doc p) (caddr p))
(define (pipeline-desc-passes p) (cadddr p))
(define (pipeline-desc-target-ir p) (car (cddddr p)))
(define (pipeline-desc-options p) (cadr (cddddr p)))

;;; -----------------------------------------------------------------------
;;; 1.2 Analysis Property Registry & Cache Invalidation Engine (Issue #840)
;;; -----------------------------------------------------------------------
;;; Analysis descriptor record:
;;;   (list 'analysis-descriptor name compute-fn depends-on doc)

(define (make-analysis-descriptor name compute-fn depends-on doc)
  (list 'analysis-descriptor name compute-fn depends-on doc))

(define (analysis-descriptor? obj)
  (and (pair? obj) (eq? (car obj) 'analysis-descriptor)))

(define (analysis-desc-name d) (cadr d))
(define (analysis-desc-compute-fn d) (caddr d))
(define (analysis-desc-depends-on d) (cadddr d))
(define (analysis-desc-doc d) (car (cddddr d)))

(define *analysis-property-registry* (cons '() '()))
(define *analysis-property-cache* (cons '() '()))
;; Stats vector: #(hits misses recomputations invalidations preserved)
(define *analysis-cache-stats* (vector 0 0 0 0 0))
(define *current-analysis-ast* (cons #f '()))
(define *analysis-visiting-stack* (cons '() '()))
(define *pass-fixpoint-max-iterations* (cons 32 '()))

(define (pass-fixpoint-max-iterations) (car *pass-fixpoint-max-iterations*))
(define (set-pass-fixpoint-max-iterations! n) (set-car! *pass-fixpoint-max-iterations* n))

(define (pm-stats-inc! idx)
  (vector-set! *analysis-cache-stats* idx (+ (vector-ref *analysis-cache-stats* idx) 1)))

(define (reset-analysis-cache!)
  (set-car! *analysis-property-cache* '())
  (vector-set! *analysis-cache-stats* 0 0)
  (vector-set! *analysis-cache-stats* 1 0)
  (vector-set! *analysis-cache-stats* 2 0)
  (vector-set! *analysis-cache-stats* 3 0)
  (vector-set! *analysis-cache-stats* 4 0)
  (set-car! *current-analysis-ast* #f)
  (set-car! *analysis-visiting-stack* '())
  #t)

(define (analysis-cache-stats)
  (list (cons 'hits (vector-ref *analysis-cache-stats* 0))
        (cons 'misses (vector-ref *analysis-cache-stats* 1))
        (cons 'recomputations (vector-ref *analysis-cache-stats* 2))
        (cons 'invalidations (vector-ref *analysis-cache-stats* 3))
        (cons 'preserved (vector-ref *analysis-cache-stats* 4))))

(define (reset-analysis-properties!)
  (set-car! *analysis-property-registry* '())
  (reset-analysis-cache!))

(define (lookup-analysis-property-opt name)
  (let ((e (assq name (car *analysis-property-registry*))))
    (if e (cdr e) #f)))

(define (analysis-property-registered? name)
  (if (lookup-analysis-property-opt name) #t #f))

(define (lookup-analysis-property name)
  (let ((desc (lookup-analysis-property-opt name)))
    (if desc
        desc
        (error "lookup-analysis-property: unregistered analysis property" name))))

(define (list-analysis-properties)
  (map car* (car *analysis-property-registry*)))

(define (analysis-dep-creates-cycle? target-name start-deps)
  (let walk ((queue start-deps) (visited '()))
    (cond
      ((null? queue) #f)
      ((eq? (car queue) target-name) #t)
      ((memq (car queue) visited) (walk (cdr queue) visited))
      (else
       (let* ((cur (car queue))
              (desc (lookup-analysis-property-opt cur))
              (next-deps (if desc (analysis-desc-depends-on desc) '())))
         (walk (append next-deps (cdr queue)) (cons cur visited)))))))

(define (parse-register-analysis-opts opts)
  (let loop ((rem opts) (deps '()) (doc ""))
    (cond
      ((null? rem) (cons deps doc))
      ((and (memq (car rem) '(:depends-on depends-on)) (pair? (cdr rem)))
       (loop (cddr rem) (normalize-analysis-spec-list (cadr rem)) doc))
      ((and (memq (car rem) '(:doc doc)) (pair? (cdr rem)))
       (loop (cddr rem) deps (cadr rem)))
      ((list? (car rem))
       (loop (cdr rem) (normalize-analysis-spec-list (car rem)) doc))
      ((string? (car rem))
       (loop (cdr rem) deps (car rem)))
      (else
       (loop (cdr rem) deps doc)))))

(define (register-analysis-property-opts! name compute-fn opts)
  (let* ((parsed (parse-register-analysis-opts opts))
         (deps (car parsed))
         (doc (cdr parsed)))
    (if (analysis-dep-creates-cycle? name deps)
        (raise (list 'analysis-cycle-error name deps)))
    (let ((desc (make-analysis-descriptor name compute-fn deps doc)))
      (set-car! *analysis-property-registry*
                (alist-upsert-eq (car *analysis-property-registry*) name desc))
      name)))

(define register-analysis-property!
  (case-lambda
    ((name compute-fn)
     (register-analysis-property-opts! name compute-fn '()))
    ((name compute-fn o1)
     (register-analysis-property-opts! name compute-fn (list o1)))
    ((name compute-fn o1 o2)
     (register-analysis-property-opts! name compute-fn (list o1 o2)))
    ((name compute-fn o1 o2 o3)
     (register-analysis-property-opts! name compute-fn (list o1 o2 o3)))
    ((name compute-fn o1 o2 o3 o4)
     (register-analysis-property-opts! name compute-fn (list o1 o2 o3 o4)))))

;; Cache entry vector: #(name valid? value ast compute-count hit-count invalidation-count)
(define (lookup-analysis-cache-entry name)
  (let ((e (assq name (car *analysis-property-cache*))))
    (if e (cdr e) #f)))

(define analysis-valid?
  (case-lambda
    ((name)
     (let ((entry (lookup-analysis-cache-entry name)))
       (if (and entry (vector-ref entry 1)) #t #f)))
    ((name ast)
     (let ((entry (lookup-analysis-cache-entry name)))
       (if (and entry (vector-ref entry 1) (eq? (vector-ref entry 3) ast)) #t #f)))))

(define (get-cached-analysis name)
  (let ((entry (lookup-analysis-cache-entry name)))
    (if (and entry (vector-ref entry 1))
        (vector-ref entry 2)
        #f)))

(define (analysis-compute-count name)
  (let ((entry (lookup-analysis-cache-entry name)))
    (if entry (vector-ref entry 4) 0)))

(define (analysis-hit-count name)
  (let ((entry (lookup-analysis-cache-entry name)))
    (if entry (vector-ref entry 5) 0)))

(define (analysis-invalidation-count name)
  (let ((entry (lookup-analysis-cache-entry name)))
    (if entry (vector-ref entry 6) 0)))

(define (require-analysis-impl name explicit-ast? maybe-ast-val)
  (if (null? (car *analysis-property-registry*))
      (init-default-analysis-properties!))
  (if (memq name (car *analysis-visiting-stack*))
      (raise (list 'analysis-cycle-error name (reverse (cons name (car *analysis-visiting-stack*))))))
  (let ((ast (if explicit-ast? maybe-ast-val (car *current-analysis-ast*))))
    (if explicit-ast?
        (set-car! *current-analysis-ast* ast))
    (let ((entry (lookup-analysis-cache-entry name)))
      (if (and entry
               (vector-ref entry 1)
               (or (not explicit-ast?)
                   (eq? (vector-ref entry 3) ast)))
          (begin
            (pm-stats-inc! 0)
            (vector-set! entry 5 (+ (vector-ref entry 5) 1))
            (vector-ref entry 2))
          (let* ((desc (lookup-analysis-property name))
                 (deps (analysis-desc-depends-on desc))
                 (saved-stack (car *analysis-visiting-stack*)))
            (set-car! *analysis-visiting-stack* (cons name saved-stack))
            (let ((val (guard (ex (else
                                    (set-car! *analysis-visiting-stack* saved-stack)
                                    (raise ex)))
                         (for-each (lambda (d) (require-analysis-impl d #t ast)) deps)
                         ((analysis-desc-compute-fn desc) ast))))
              (set-car! *analysis-visiting-stack* saved-stack)
              (let ((cur-entry (lookup-analysis-cache-entry name)))
                (if cur-entry
                    (begin
                      (vector-set! cur-entry 1 #t)
                      (vector-set! cur-entry 2 val)
                      (vector-set! cur-entry 3 ast)
                      (vector-set! cur-entry 4 (+ (vector-ref cur-entry 4) 1)))
                    (let ((new-entry (vector name #t val ast 1 0 0)))
                      (set-car! *analysis-property-cache*
                                (alist-upsert-eq (car *analysis-property-cache*) name new-entry)))))
              (pm-stats-inc! 1)
              (pm-stats-inc! 2)
              val))))))

(define require-analysis
  (case-lambda
    ((name) (require-analysis-impl name #f #f))
    ((name ast) (require-analysis-impl name #t ast))))

(define (analysis-direct-dependents prop-name)
  (let loop ((reg (car *analysis-property-registry*)) (acc '()))
    (if (null? reg)
        (reverse acc)
        (let* ((desc (cdar reg))
               (dname (analysis-desc-name desc))
               (deps (analysis-desc-depends-on desc)))
          (if (memq prop-name deps)
              (loop (cdr reg) (cons dname acc))
              (loop (cdr reg) acc))))))

(define (mark-single-analysis-invalid! entry)
  (if (and entry (vector-ref entry 1))
      (begin
        (vector-set! entry 1 #f)
        (vector-set! entry 6 (+ (vector-ref entry 6) 1))
        (pm-stats-inc! 3)
        #t)
      #f))

(define (invalidate-analysis! root-name)
  (if (eq? root-name 'all)
      (invalidate-all-analyses!)
      (let loop ((queue (list root-name)) (visited '()))
        (if (pair? queue)
            (let ((cur (car queue))
                  (rest (cdr queue)))
              (if (memq cur visited)
                  (loop rest visited)
                  (let ((entry (lookup-analysis-cache-entry cur))
                        (dependents (analysis-direct-dependents cur)))
                    (mark-single-analysis-invalid! entry)
                    (if (eq? cur 'femto-attrs)
                        (femto-cache-reset!))
                    (loop (append dependents rest) (cons cur visited)))))))))

(define (invalidate-all-analyses!)
  (for-each (lambda (cell) (mark-single-analysis-invalid! (cdr cell)))
            (car *analysis-property-cache*))
  (femto-cache-reset!)
  #t)

(define (ensure-pass-required-analyses! pass-or-id input-ast)
  (set-car! *current-analysis-ast* input-ast)
  (let ((reqs (pass-requires-analyses pass-or-id)))
    (if (pair? reqs)
        (for-each (lambda (p) (require-analysis p input-ast)) reqs))))

(define (apply-pass-analysis-invalidation! pass-or-id input-ast output-ast)
  (set-car! *current-analysis-ast* output-ast)
  (let ((pres (pass-preserves-analyses pass-or-id))
        (invs (pass-invalidates-analyses pass-or-id))
        (unchanged? (eq? input-ast output-ast)))
    (if (memq 'all invs)
        (invalidate-all-analyses!)
        (for-each invalidate-analysis! invs))
    (for-each
      (lambda (cell)
        (let ((name (car cell))
              (entry (cdr cell)))
          (if (vector-ref entry 1)
              (cond
                (unchanged?
                 (pm-stats-inc! 4))
                ((and pres (or (memq 'all pres) (memq name pres)))
                 (vector-set! entry 3 output-ast)
                 (pm-stats-inc! 4))
                (else
                 (mark-single-analysis-invalid! entry))))))
      (car *analysis-property-cache*))))

;;; Built-in AST/CFG Default Analysis Implementations (Issue #840)

(define (pm-list-add-unique sym lst)
  (if (memq sym lst) lst (cons sym lst)))

(define (pm-list-union a b)
  (let loop ((xs a) (acc b))
    (if (null? xs) acc
        (loop (cdr xs) (pm-list-add-unique (car xs) acc)))))

(define (pm-list-diff a b)
  (let loop ((xs a) (acc '()))
    (if (null? xs) (reverse acc)
        (loop (cdr xs) (if (memq (car xs) b) acc (cons (car xs) acc))))))

(define (pm-ast-collect-free-vars expr bound)
  (cond
    ((symbol? expr) (if (memq expr bound) '() (list expr)))
    ((not (pair? expr)) '())
    ((eq? (car expr) 'quote) '())
    ((and (eq? (car expr) 'let) (pair? (cdr expr)) (list? (cadr expr)))
     (let ((bs (cadr expr))
           (body (cddr expr)))
       (let* ((vars (map car* bs))
              (rhs-fvs (let loop ((xs bs) (acc '()))
                         (if (null? xs) acc
                             (loop (cdr xs)
                                   (pm-list-union (pm-ast-collect-free-vars (cadr (car xs)) bound) acc)))))
              (body-fvs (let loop ((es body) (nb (pm-list-union vars bound)) (acc '()))
                          (if (null? es) acc
                              (loop (cdr es) nb (pm-list-union (pm-ast-collect-free-vars (car es) nb) acc))))))
         (pm-list-union rhs-fvs body-fvs))))
    ((and (eq? (car expr) 'letrec) (pair? (cdr expr)) (list? (cadr expr)))
     (let* ((bs (cadr expr))
            (vars (map car* bs))
            (nb (pm-list-union vars bound))
            (rhs-fvs (let loop ((xs bs) (acc '()))
                       (if (null? xs) acc
                           (loop (cdr xs)
                                 (pm-list-union (pm-ast-collect-free-vars (cadr (car xs)) nb) acc)))))
            (body-fvs (let loop ((es (cddr expr)) (acc '()))
                        (if (null? es) acc
                            (loop (cdr es) (pm-list-union (pm-ast-collect-free-vars (car es) nb) acc))))))
       (pm-list-union rhs-fvs body-fvs)))
    ((and (eq? (car expr) 'lambda) (pair? (cdr expr)) (list? (cadr expr)))
     (let ((nb (pm-list-union (cadr expr) bound)))
       (let loop ((es (cddr expr)) (acc '()))
         (if (null? es) acc
             (loop (cdr es) (pm-list-union (pm-ast-collect-free-vars (car es) nb) acc))))))
    (else
     (let loop ((xs (cdr expr)) (acc '()))
       (if (null? xs) acc
           (loop (cdr xs) (pm-list-union (pm-ast-collect-free-vars (car xs) bound) acc)))))))

(define (pm-ast-use-counts ast)
  (let ((counts-cell (cons '() '())))
    (letrec ((visit
              (lambda (x)
                (cond
                  ((symbol? x)
                   (let ((e (assq x (car counts-cell))))
                     (if e
                         (set-cdr! e (+ (cdr e) 1))
                         (set-car! counts-cell (cons (cons x 1) (car counts-cell))))))
                  ((not (pair? x)) #f)
                  ((eq? (car x) 'quote) #f)
                  ((and (memq (car x) '(let let*)) (pair? (cdr x)) (list? (cadr x)))
                   (for-each (lambda (b) (visit (cadr b))) (cadr x))
                   (for-each visit (cddr x)))
                  ((and (eq? (car x) 'letrec) (pair? (cdr x)) (list? (cadr x)))
                   (for-each (lambda (b) (visit (cadr b))) (cadr x))
                   (for-each visit (cddr x)))
                  ((and (eq? (car x) 'lambda) (pair? (cdr x)))
                   (for-each visit (cddr x)))
                  (else
                   (for-each visit (cdr x)))))))
      (visit ast)
      (reverse (car counts-cell)))))

(define (pm-extract-cfg-blocks ast)
  (cond
    ((and (pair? ast) (eq? (car ast) '%cfg) (pair? (cdr ast)))
     (cdr ast))
    ((and (pair? ast) (eq? (car ast) '%lir-program))
     (let* ((fns-clause (assq '%lir-functions (cdr ast)))
            (fns (if fns-clause (cdr fns-clause) '())))
       (let loop ((fs fns) (acc '((entry () ()))))
         (if (null? fs)
             (reverse acc)
             (loop (cdr fs) (cons (list (cadar fs) '() '()) acc))))))
    (else
     (list (list 'entry (pm-ast-collect-free-vars ast '()) '())))))

(define (pm-compute-cfg-dominators ast)
  (let ((blocks (pm-extract-cfg-blocks ast)))
    (let loop ((bs blocks) (doms '()) (seen '(entry)))
      (if (null? bs)
          (reverse doms)
          (let* ((b (car bs))
                 (lbl (if (pair? b) (car b) 'entry))
                 (bdoms (pm-list-add-unique lbl seen)))
            (loop (cdr bs) (cons (cons lbl bdoms) doms) bdoms))))))

(define (pm-compute-variable-liveness ast)
  (cond
    ((and (pair? ast) (eq? (car ast) '%cfg))
     (let loop ((bs (cdr ast)) (res '()))
       (if (null? bs)
           (reverse res)
           (let* ((b (car bs))
                  (lbl (car b))
                  (live (pm-ast-collect-free-vars (cdr b) '())))
             (loop (cdr bs) (cons (cons lbl live) res))))))
    ((and (pair? ast) (eq? (car ast) '%lir-program))
     (let* ((fns-clause (assq '%lir-functions (cdr ast)))
            (fns (if fns-clause (cdr fns-clause) '())))
       (list (cons 'lir-functions (length fns)))))
    (else
     (list (cons 'live-in (pm-ast-collect-free-vars ast '()))
           (cons 'use-counts (pm-ast-use-counts ast))))))

(define (pm-compute-reaching-defs ast)
  (if (and (pair? ast) (eq? (car ast) '%lir-program))
      (let* ((fns-clause (assq '%lir-functions (cdr ast)))
             (fns (if fns-clause (cdr fns-clause) '())))
        (map (lambda (fn) (cons (cadr fn) 'lir-fn)) fns))
      (let ((defs-cell (cons '() '())))
        (letrec ((walk
                  (lambda (x)
                    (cond
                      ((not (pair? x)) #f)
                      ((eq? (car x) 'quote) #f)
                      ((and (memq (car x) '(let let* letrec)) (pair? (cdr x)) (list? (cadr x)))
                       (for-each (lambda (b)
                                   (set-car! defs-cell (cons (cons (car b) (cadr b)) (car defs-cell)))
                                   (walk (cadr b)))
                                 (cadr x))
                       (for-each walk (cddr x)))
                      ((and (eq? (car x) 'define) (pair? (cdr x)))
                       (let ((nm (if (pair? (cadr x)) (car (cadr x)) (cadr x))))
                         (set-car! defs-cell (cons (cons nm (cddr x)) (car defs-cell))))
                       (for-each walk (cddr x)))
                      (else
                       (if (pair? (cdr x)) (for-each walk (cdr x))))))))
          (walk ast)
          (reverse (car defs-cell))))))

(define (pm-compute-alias-sets ast)
  (let ((rdefs (get-cached-analysis 'reaching-defs)))
    (map (lambda (d)
           (let ((var (car d)) (rhs (cdr d)))
             (cons var (cond
                         ((symbol? rhs) (list 'alias rhs))
                         ((and (pair? rhs) (memq (car rhs) '(cons vector %make-closure)))
                          (list 'fresh (car rhs)))
                         (else '(scalar))))))
         (if rdefs rdefs '()))))

(define (pm-compute-free-vars ast)
  (pm-ast-collect-free-vars ast '()))

(define (pm-compute-term-hash-consing ast)
  (list (cons 'femto (femto-cache-stats))
        (cons 'hash-cons-entries (length (car *nanopass-hash-cons-table*)))))

(define (pm-compute-tbaa-alias ast)
  (list (cons 'tbaa-classes '(pair closure vector bytevector raw))
        (cons 'ast-tag (if (pair? ast) (car ast) 'atom))))

(define (pm-compute-escape-summary ast)
  (if (and (pair? ast) (eq? (car ast) '%program))
      (compute-interprocedural-escape-summary ast)
      '()))

(define (init-default-analysis-properties!)
  (register-analysis-property! 'cfg-dominators pm-compute-cfg-dominators '()
                               "Control-flow graph dominator sets")
  (register-analysis-property! 'loop-info pm-compute-loop-info '(cfg-dominators)
                               "Natural loop nesting tree, headers, latches, exits, and preheaders")
  (register-analysis-property! 'variable-liveness pm-compute-variable-liveness '()
                               "Variable liveness sets across blocks and expressions")
  (register-analysis-property! 'reaching-defs pm-compute-reaching-defs '()
                               "Reaching variable definitions across AST/CFG bindings")
  (register-analysis-property! 'alias-sets pm-compute-alias-sets '(reaching-defs)
                               "Pointer/alias sets derived from reaching definitions")
  (register-analysis-property! 'tbaa-alias pm-compute-tbaa-alias '()
                               "Type-based alias non-interference classes (Issue #974)")
  (register-analysis-property! 'escape-summary pm-compute-escape-summary '()
                               "Interprocedural callee parameter escape summary (Issue #974)")
  (register-analysis-property! 'free-vars pm-compute-free-vars '()
                               "Lexical free variables in AST")
  (register-analysis-property! 'use-counts pm-ast-use-counts '()
                               "Symbol occurrence counts in AST")
  (register-analysis-property! 'femto-attrs (lambda (_ast) (femto-cache-stats)) '()
                               "Femtopass memoized AST attribute cache")
  (register-analysis-property! 'term-hash-consing pm-compute-term-hash-consing '()
                               "Nanopass hash-consing DAG snapshot")
  #t)

;; Connect nanopass.scm standalone pass hooks to pass_manager analysis tracker
(set-car! *nanopass-pre-pass-analysis-hook* ensure-pass-required-analyses!)
(set-car! *nanopass-post-pass-analysis-hook* apply-pass-analysis-invalidation!)

;;; -----------------------------------------------------------------------
;;; 2. Global Pass Registry
;;; -----------------------------------------------------------------------

(define *pass-registry* (cons '() '()))

(define (pass-registry)
  (car *pass-registry*))

(define (reset-pass-registry!)
  (set-car! *pass-registry* '()))

;;; -----------------------------------------------------------------------
;;; Pass Registry Initialization Hooks (Pluggable Extensions Integration)
;;; -----------------------------------------------------------------------
(define *pass-registry-init-hooks* (cons '() '()))

(define (pass-registry-init-hooks)
  (car *pass-registry-init-hooks*))

(define (register-pass-registry-init-hook! hook-fn)
  (let ((hooks (car *pass-registry-init-hooks*)))
    (if (not (memq hook-fn hooks))
        (set-car! *pass-registry-init-hooks* (append hooks (list hook-fn))))))

(define (unregister-pass-registry-init-hook! hook-fn)
  (let loop ((hooks (car *pass-registry-init-hooks*)) (acc '()))
    (cond
      ((null? hooks)
       (set-car! *pass-registry-init-hooks* (reverse acc)))
      ((eq? (car hooks) hook-fn)
       (loop (cdr hooks) acc))
      (else
       (loop (cdr hooks) (cons (car hooks) acc))))))

(define (reset-pass-registry-init-hooks!)
  (set-car! *pass-registry-init-hooks* '()))

(define (register-pass! descriptor)
  (let* ((id (pass-id descriptor))
         (current (car *pass-registry*))
         (filtered (let loop ((ps current))
                     (cond
                       ((null? ps) '())
                       ((eq? (pass-id (car ps)) id) (loop (cdr ps)))
                       (else (cons (car ps) (loop (cdr ps))))))))
    (set-car! *pass-registry* (append filtered (list descriptor)))
    id))

(define (lookup-pass id)
  (let loop ((ps (car *pass-registry*)))
    (cond
      ((null? ps)
       (error "lookup-pass: unknown compiler pass" id))
      ((eq? (pass-id (car ps)) id)
       (car ps))
      (else
       (loop (cdr ps))))))

(define (pass-registered? id)
  (let loop ((ps (car *pass-registry*)))
    (cond
      ((null? ps) #f)
      ((eq? (pass-id (car ps)) id) #t)
      (else (loop (cdr ps))))))

(define (inject-pass-after! target-id descriptor)
  (let* ((id (pass-id descriptor))
         (current (car *pass-registry*))
         ;; First, filter out any existing entry with the same id to avoid duplicates
         (cleaned (let filter-loop ((ps current))
                    (cond
                      ((null? ps) '())
                      ((eq? (pass-id (car ps)) id) (filter-loop (cdr ps)))
                      (else (cons (car ps) (filter-loop (cdr ps))))))))
    (let insert-loop ((ps cleaned) (acc '()) (found? #f))
      (cond
        ((null? ps)
         (if found?
             (begin
               (set-car! *pass-registry* (reverse acc))
               id)
             (error "inject-pass-after!: target pass not found in registry" target-id)))
        ((eq? (pass-id (car ps)) target-id)
         (insert-loop (cdr ps)
                      (cons descriptor (cons (car ps) acc))
                      #t))
        (else
         (insert-loop (cdr ps) (cons (car ps) acc) found?))))))

(define (inject-pass-before! target-id descriptor)
  (let* ((id (pass-id descriptor))
         (current (car *pass-registry*))
         (cleaned (let filter-loop ((ps current))
                    (cond
                      ((null? ps) '())
                      ((eq? (pass-id (car ps)) id) (filter-loop (cdr ps)))
                      (else (cons (car ps) (filter-loop (cdr ps))))))))
    (let insert-loop ((ps cleaned) (acc '()) (found? #f))
      (cond
        ((null? ps)
         (if found?
             (begin
               (set-car! *pass-registry* (reverse acc))
               id)
             (error "inject-pass-before!: target pass not found in registry" target-id)))
        ((eq? (pass-id (car ps)) target-id)
         (insert-loop (cdr ps)
                      (cons (car ps) (cons descriptor acc))
                      #t))
        (else
         (insert-loop (cdr ps) (cons (car ps) acc) found?))))))

(define (remove-injected-pass! id)
  (let* ((current (car *pass-registry*))
         (filtered (let loop ((ps current))
                     (cond
                       ((null? ps) '())
                       ((eq? (pass-id (car ps)) id) (loop (cdr ps)))
                       (else (cons (car ps) (loop (cdr ps))))))))
    (set-car! *pass-registry* filtered)
    id))

;;; -----------------------------------------------------------------------
;;; 2.1 Named Pipeline Registry (DSN-33-01 T6.1 / Issue #768)
;;; -----------------------------------------------------------------------

(define *pipeline-registry* (cons '() '()))

(define (pipeline-registry)
  (car *pipeline-registry*))

(define (reset-pipeline-registry!)
  (set-car! *pipeline-registry* '()))

(define (register-pipeline! descriptor)
  (let* ((name (pipeline-desc-name descriptor))
         (passes (pipeline-desc-passes descriptor))
         (current (car *pipeline-registry*))
         (filtered (let loop ((ps current))
                     (cond
                       ((null? ps) '())
                       ((eq? (pipeline-desc-name (car ps)) name) (loop (cdr ps)))
                       (else (cons (car ps) (loop (cdr ps))))))))
    ;; Validate prerequisites and language schema continuity
    (validate-pipeline-prerequisites-by-ids passes)
    (validate-pipeline-continuity-by-ids passes)
    (set-car! *pipeline-registry* (append filtered (list descriptor)))
    name))

(define (lookup-pipeline name)
  (let loop ((ps (car *pipeline-registry*)))
    (cond
      ((null? ps)
       (error "lookup-pipeline: unknown pipeline" name))
      ((eq? (pipeline-desc-name (car ps)) name)
       (car ps))
      (else
       (loop (cdr ps))))))

(define (pipeline-registered? name)
  (let loop ((ps (car *pipeline-registry*)))
    (cond
      ((null? ps) #f)
      ((eq? (pipeline-desc-name (car ps)) name) #t)
      (else (loop (cdr ps))))))

(define (list-pipelines)
  (map pipeline-desc-name (car *pipeline-registry*)))

;;; -----------------------------------------------------------------------
;;; 3. Pipeline Configuration & Tuning Options
;;; -----------------------------------------------------------------------

(define *pipeline-opt-level* (cons 2 '()))
(define (pipeline-opt-level) (car *pipeline-opt-level*))
(define (set-pipeline-opt-level! lvl) (set-car! *pipeline-opt-level* lvl))

(define *pipeline-time-passes* (cons #f '()))
(define (pipeline-time-passes?) (car *pipeline-time-passes*))
(define (enable-pipeline-time-passes!) (set-car! *pipeline-time-passes* #t))
(define (disable-pipeline-time-passes!) (set-car! *pipeline-time-passes* #f))

(define *pipeline-dump-ir* (cons #f '()))
(define (pipeline-dump-ir) (car *pipeline-dump-ir*))
(define (set-pipeline-dump-ir! target) (set-car! *pipeline-dump-ir* target))

(define *pipeline-dump-fn* (cons #f '()))
(define (pipeline-dump-fn) (car *pipeline-dump-fn*))
(define (set-pipeline-dump-fn! fn-sym) (set-car! *pipeline-dump-fn* fn-sym))

(define *pipeline-print-after-all* (cons #f '()))
(define (pipeline-print-after-all?) (car *pipeline-print-after-all*))
(define (enable-pipeline-print-after-all!) (set-car! *pipeline-print-after-all* #t))
(define (disable-pipeline-print-after-all!) (set-car! *pipeline-print-after-all* #f))

(define *pipeline-disabled-passes* (cons '() '()))
(define (pipeline-disabled-passes) (car *pipeline-disabled-passes*))

(define (disable-pass! id)
  (if (not (memq id (car *pipeline-disabled-passes*)))
      (set-car! *pipeline-disabled-passes* (cons id (car *pipeline-disabled-passes*)))))

(define (enable-pass! id)
  (set-car! *pipeline-disabled-passes*
            (let loop ((ps (car *pipeline-disabled-passes*)))
              (cond
                ((null? ps) '())
                ((eq? (car ps) id) (loop (cdr ps)))
                (else (cons (car ps) (loop (cdr ps))))))))

(define (pipeline-valid-ident-char? ch)
  (or (and (char>=? ch #\a) (char<=? ch #\z))
      (and (char>=? ch #\A) (char<=? ch #\Z))
      (and (char>=? ch #\0) (char<=? ch #\9))
      (char=? ch #\_)
      (char=? ch #\-)
      (char=? ch #\.)))

(define (pipeline-valid-ident-str? str)
  (and (string? str)
       (> (string-length str) 0)
       (let ((len (string-length str)))
         (let loop ((i 0))
           (cond
             ((>= i len) #t)
             ((pipeline-valid-ident-char? (string-ref str i)) (loop (+ i 1)))
             (else #f))))))

(define (pipeline-split-csv str)
  (if (not (string? str))
      '()
      (let ((len (string-length str)))
        (let loop ((i 0) (start 0) (acc '()))
          (cond
            ((>= i len)
             (reverse (cons (substring str start len) acc)))
            ((char=? (string-ref str i) #\,)
             (loop (+ i 1) (+ i 1) (cons (substring str start i) acc)))
            (else
             (loop (+ i 1) start acc)))))))

(define (pipeline-disable-passes-csv! str)
  (for-each
   (lambda (tok)
     (if (> (string-length tok) 0)
         (disable-pass! (string->symbol tok))))
   (pipeline-split-csv str)))

(define (%pipeline-fn-match? entry target-name)
  (and (pair? entry)
       (pair? (cdr entry))
       (symbol? (cadr entry))
       (let ((s (symbol->string (cadr entry))))
         (or (string=? s target-name)
             (string=? s (string-append "ulisp_fn_" target-name))
             (string=? s (string-append ".L_c99_static_fn_" target-name))))))

(define (%pipeline-scheme-def-match? form target-name)
  (and (pair? form)
       (eq? (car form) 'define)
       (pair? (cdr form))
       (let ((hdr (cadr form)))
         (cond
           ((symbol? hdr) (string=? (symbol->string hdr) target-name))
           ((and (pair? hdr) (symbol? (car hdr)))
            (string=? (symbol->string (car hdr)) target-name))
           (else #f)))))

(define (pipeline-filter-ir-by-fn ir fn-sym)
  (if (not fn-sym)
      ir
      (let ((target-name (if (symbol? fn-sym)
                             (symbol->string fn-sym)
                             (if (string? fn-sym) fn-sym ""))))
        (cond
          ((not (pair? ir)) ir)
          ((or (eq? (car ir) '%lir-program) (eq? (car ir) '%asm-program))
           (let ((fn-tag (if (eq? (car ir) '%lir-program) '%lir-functions '%asm-functions))
                 (main-tag (if (eq? (car ir) '%lir-program) '%lir-main '%asm-main))
                 (keep-main? (or (string=? target-name "main")
                                 (string=? target-name "__main"))))
             (cons (car ir)
                   (let loop ((cs (cdr ir)) (acc '()))
                     (if (null? cs)
                         (reverse acc)
                         (let ((c (car cs)))
                           (cond
                             ((and (pair? c) (eq? (car c) fn-tag))
                              (let ((matched
                                     (let fl ((fs (cdr c)) (facc '()))
                                       (if (null? fs)
                                           (reverse facc)
                                           (fl (cdr fs)
                                               (if (%pipeline-fn-match? (car fs) target-name)
                                                   (cons (car fs) facc)
                                                   facc))))))
                                (loop (cdr cs) (cons (cons fn-tag matched) acc))))
                             ((and (pair? c) (eq? (car c) main-tag))
                              (loop (cdr cs) (if keep-main? (cons c acc) acc)))
                             (else
                              (loop (cdr cs) (cons c acc))))))))))
          ((list? ir)
           (let ((matched
                  (let loop ((fs ir) (acc '()))
                    (if (null? fs)
                        (reverse acc)
                        (loop (cdr fs)
                              (if (%pipeline-scheme-def-match? (car fs) target-name)
                                  (cons (car fs) acc)
                                  acc))))))
             (if (null? matched) ir matched)))
          (else ir)))))

(define (reset-pipeline-options!)
  (set-car! *pipeline-opt-level* 2)
  (set-car! *pipeline-time-passes* #f)
  (set-car! *pipeline-dump-ir* #f)
  (set-car! *pipeline-dump-fn* #f)
  (set-car! *pipeline-print-after-all* #f)
  (set-car! *pipeline-disabled-passes* '())
  (reset-analysis-cache!)
  (reset-disabled-picopasses!)
  (reset-picopass-provenance!)
  (disable-picopass-provenance!))

;;; -----------------------------------------------------------------------
;;; 4. Dynamic Pipeline Scheduling & Invariant Validation
;;; -----------------------------------------------------------------------

(define (pass-enabled? desc opt-level disabled-list)
  (let ((id (pass-id desc))
        (pass-opt (pass-opt-level desc))
        (mandatory (pass-mandatory? desc)))
    (if mandatory
        (not (memq id disabled-list))
        (and (<= pass-opt opt-level)
             (not (memq id disabled-list))))))

(define (build-pipeline opt-level disabled-list)
  (let ((all (car *pass-registry*)))
    (let loop ((ps all) (res '()))
      (if (null? ps)
          (reverse res)
          (let ((p (car ps)))
            (if (and (not (memq (pass-category p) '(c99-opt c99-fe lir-subpass)))
                     (pass-enabled? p opt-level disabled-list))
                (loop (cdr ps) (cons p res))
                (loop (cdr ps) res)))))))

(define (validate-pipeline-prerequisites pass-list)
  (let loop ((ps pass-list) (seen '()))
    (if (null? ps)
        #t
        (let* ((p (car ps))
               (id (pass-id p))
               (prereqs (pass-prerequisites p)))
          (let check-prereqs ((reqs prereqs))
            (if (null? reqs)
                (loop (cdr ps) (cons id seen))
                (let ((req (car reqs)))
                  (if (not (memq req seen))
                      (error "validate-pipeline-prerequisites: missing required prerequisite pass"
                             (list 'pass id 'requires req))
                      (check-prereqs (cdr reqs))))))))))

;;; -----------------------------------------------------------------------
;;; 4.1 Pipeline Validation Engine (Prerequisites & Continuity)
;;; -----------------------------------------------------------------------

(define (check-pipeline-prerequisites-by-ids pass-ids)
  (let loop ((ids pass-ids) (seen '()))
    (if (null? ids)
        #t
        (let* ((pid (car ids))
               (p (if (pass-registered? pid) (lookup-pass pid) #f)))
          (if (not p)
              #f
              (let* ((prereqs (pass-prerequisites p)))
                (let check-prereqs ((reqs prereqs))
                  (if (null? reqs)
                      (loop (cdr ids) (cons pid seen))
                      (let ((req (car reqs)))
                        (if (not (memq req seen))
                            #f
                            (check-prereqs (cdr reqs))))))))))))

(define (validate-pipeline-prerequisites-by-ids pass-ids)
  (let loop ((ids pass-ids) (seen '()))
    (if (null? ids)
        #t
        (let* ((pid (car ids))
               (p (lookup-pass pid))
               (prereqs (pass-prerequisites p)))
          (let check-prereqs ((reqs prereqs))
            (if (null? reqs)
                (loop (cdr ids) (cons pid seen))
                (let ((req (car reqs)))
                  (if (not (memq req seen))
                      (error "validate-pipeline-prerequisites-by-ids: missing prerequisite pass"
                             (list 'pass pid 'requires req))
                      (check-prereqs (cdr reqs))))))))))

(define (nanopass-language-compatible? out-lang in-lang)
  (cond
    ((or (not out-lang) (not in-lang)) #t)
    ((or (eq? out-lang 'any) (eq? in-lang 'any)) #t)
    ((eq? out-lang in-lang) #t)
    ;; Stage-Polymorphic Partial Evaluation directional transitions (Pass 070 -> Pass 075 -> Pass 080/130)
    ((and (eq? out-lang 'L_anf) (eq? in-lang 'L-StagePoly)) #t)
    ((and (eq? out-lang 'L-Residual-ANF) (eq? in-lang 'L_anf)) #t)
    ((and (eq? out-lang 'L-Residual-ANF) (eq? in-lang 'L_lir_managed)) #t)
    ;; Physical-register Machine LIR (L_lir_mach) is a strict physical-register subset of L_lir_core
    ((and (eq? out-lang 'L_lir_mach) (eq? in-lang 'L_lir_core))
     #t)
    (else #f)))

(define (check-pipeline-continuity-by-ids pass-ids)
  (let loop ((ids pass-ids) (prev-desc #f))
    (if (null? ids)
        #t
        (let* ((pid (car ids))
               (desc (if (pass-registered? pid) (lookup-pass pid) #f)))
          (if (not desc)
              #f
              (if (and prev-desc
                       (not (nanopass-language-compatible?
                              (pass-out-lang prev-desc)
                              (pass-in-lang desc))))
                  #f
                  (loop (cdr ids) desc)))))))

(define (validate-pipeline-continuity-by-ids pass-ids)
  (let loop ((ids pass-ids) (prev-desc #f))
    (if (null? ids)
        #t
        (let* ((pid (car ids))
               (desc (lookup-pass pid)))
          (if prev-desc
              (let ((out-lang (pass-out-lang prev-desc))
                    (in-lang (pass-in-lang desc)))
                (if (not (nanopass-language-compatible? out-lang in-lang))
                    (error "validate-pipeline-continuity: language schema mismatch between passes"
                           (list 'from (pass-id prev-desc) 'out-lang out-lang
                                 'to pid 'in-lang in-lang)))))
          (loop (cdr ids) desc)))))

;;; -----------------------------------------------------------------------
;;; 5. Pass Timing & Profiling Statistics
;;; -----------------------------------------------------------------------

(define *pass-manager-timer-ticks* (cons 0 '()))

(define (current-time-monotonic-us)
  (let ((p (sys-clock-gettime-monotonic)))
    (if (and (pair? p) (or (> (car p) 0) (> (cdr p) 0)))
        (+ (* (car p) 1000000) (quotient (cdr p) 1000))
        (begin
          (set-car! *pass-manager-timer-ticks* (+ (car *pass-manager-timer-ticks*) 1000))
          (car *pass-manager-timer-ticks*)))))

(define (current-time-monotonic-ms)
  (quotient (current-time-monotonic-us) 1000))

(define (current-heap-alloc-bytes)
  (gc-current-heap-bytes))

;; Formatters
(define (pad-right str width)
  (let ((len (string-length str)))
    (if (>= len width)
        str
        (let ((res (make-string width)))
          (let loop ((i 0))
            (if (< i len)
                (begin
                  (string-set! res i (string-ref str i))
                  (loop (+ i 1)))
                (let fill ((j len))
                  (if (< j width)
                      (begin
                        (string-set! res j #\space)
                        (fill (+ j 1)))
                      res))))))))

(define (pad-left str width)
  (let ((len (string-length str)))
    (if (>= len width)
        str
        (let* ((pad (- width len))
               (res (make-string width)))
          (let fill ((j 0))
            (if (< j pad)
                (begin
                  (string-set! res j #\space)
                  (fill (+ j 1)))
                (let loop ((i 0))
                  (if (< i len)
                      (begin
                        (string-set! res (+ pad i) (string-ref str i))
                        (loop (+ i 1)))
                      res))))))))

(define (format-fixed-2-ms us)
  (let* ((total-cs (quotient (+ us 5) 10))
         (whole (quotient total-cs 100))
         (frac (modulo total-cs 100))
         (whole-str (number->string whole))
         (frac-str (if (< frac 10)
                       (string-append "0" (number->string frac))
                       (number->string frac))))
    (string-append whole-str "." frac-str " ms")))

(define (format-fixed-1-pct part total)
  (if (<= total 0)
      " 0.0%"
      (let* ((scaled (quotient (* part 1000) total))
             (whole (quotient scaled 10))
             (frac (modulo scaled 10))
             (whole-str (number->string whole))
             (frac-str (number->string frac)))
        (string-append whole-str "." frac-str "%"))))

(define (format-alloc-kb bytes)
  (if (<= bytes 0)
      "0 KB"
      (let ((kb (quotient (+ bytes 1023) 1024)))
        (string-append (number->string kb) " KB"))))

;; Timing Record
(define (make-pass-timing-entry id name elapsed-us alloc-bytes)
  (list id name elapsed-us alloc-bytes))

(define (pass-timing-id e) (car e))
(define (pass-timing-name e) (cadr e))
(define (pass-timing-elapsed-us e) (caddr e))
(define (pass-timing-alloc-bytes e) (cadddr e))

(define *pass-timings* (cons '() '()))

(define (reset-pass-timings!)
  (set-car! *pass-timings* '()))

(define (record-pass-timing! pass-id pass-name elapsed-us alloc-bytes)
  (set-car! *pass-timings*
            (append (car *pass-timings*)
                    (list (make-pass-timing-entry pass-id pass-name elapsed-us alloc-bytes)))))

(define (get-pass-timings)
  (car *pass-timings*))

(define *pass-id-names*
  '((pass-010-library . "pass-010-library")
    (pass-015-dsl-expander . "pass-015-dsl-expander")
    (pass-020-macro-expander . "pass-020-macro-expander")
    (pass-025-top-level . "pass-025-top-level")
    (pass-030-desugar . "pass-030-desugar")
    (pass-035-scope-resolve . "pass-035-scope-resolve")
    (pass-048-inline . "pass-048-inline")
    (pass-049-loop-fusion . "pass-049-loop-fusion")
    (pass-050-cp0 . "pass-050-cp0")
    (pass-060-lvn . "pass-060-lvn")
    (pass-070-anf . "pass-070-anf")
    (pass-075-stage-poly-lower . "pass-075-stage-poly-lower")
    (pass-080-annotator . "pass-080-annotator")
    (pass-090-rtyper . "pass-090-rtyper")
    (pass-100-contify . "pass-100-contify")
    (pass-110-closure-convert . "pass-110-closure-convert")
    (pass-120-alias-escape . "pass-120-alias-escape")
    (pass-121-sra . "pass-121-sra")
    (pass-130-lir . "pass-130-lir")
    (pass-132a5-mir-loop-unswitch-bce . "pass-132a5-mir-loop-unswitch-bce")
    (pass-128-lir-branch-fusion . "pass-128-lir-branch-fusion")
    (pass-133-lir-peephole . "pass-133-lir-peephole")
    (pass-140-backend-x86-64 . "pass-140-backend-x86-64")
    (pass-144-backend-x86-elf . "pass-144-backend-x86-elf")
    (pass-150-backend-aarch64 . "pass-150-backend-aarch64")
    (pass-160-backend-c . "pass-160-backend-c")))

(define (pass-id->string pid)
  (if (string? pid)
      pid
      (let ((entry (assq pid *pass-id-names*)))
        (if entry
            (cdr entry)
            (if (symbol? pid)
                (let ((s (symbol->string pid)))
                  (if (string=? s "?")
                      "pass"
                      s))
                "pass")))))

;; Stderr print wrappers
(define (display-stderr msg)
  (display msg (get-compiler-error-port)))

(define (newline-stderr)
  (newline (get-compiler-error-port)))

(define (print-pass-timing-report)
  (let* ((timings (car *pass-timings*))
         (total-us (let loop ((ts timings) (acc 0))
                     (if (null? ts)
                         acc
                         (loop (cdr ts) (+ acc (pass-timing-elapsed-us (car ts)))))))
         (total-bytes (let loop ((ts timings) (acc 0))
                        (if (null? ts)
                            acc
                            (loop (cdr ts) (+ acc (pass-timing-alloc-bytes (car ts))))))))
    (display-stderr "\n========================================================================================\n")
    (display-stderr "ULisp Nanopass Execution Profile (--time-passes)\n")
    (display-stderr "========================================================================================\n")
    (display-stderr "Pass ID                  Pass Name                         Time (ms)  Share (%)   Heap (KB)\n")
    (display-stderr "----------------------------------------------------------------------------------------\n")
    (let loop ((ts timings))
      (if (pair? ts)
          (let* ((entry (car ts))
                 (pid (pass-timing-id entry))
                 (pname (pass-timing-name entry))
                 (us (pass-timing-elapsed-us entry))
                 (bytes (pass-timing-alloc-bytes entry))
                 (id-str (pass-id->string pid))
                 (name-str (if (string? pname) pname (if (symbol? pname) (symbol->string pname) id-str)))
                 (time-str (format-fixed-2-ms us))
                 (share-str (format-fixed-1-pct us total-us))
                 (heap-str (format-alloc-kb bytes)))
            (display-stderr (pad-right id-str 24))
            (display-stderr " ")
            (display-stderr (pad-right name-str 32))
            (display-stderr " ")
            (display-stderr (pad-left time-str 11))
            (display-stderr " ")
            (display-stderr (pad-left share-str 10))
            (display-stderr " ")
            (display-stderr (pad-left heap-str 10))
            (newline-stderr)
            (loop (cdr ts)))))
    (display-stderr "----------------------------------------------------------------------------------------\n")
    (display-stderr "Total Compilation Time : ")
    (display-stderr (format-fixed-2-ms total-us))
    (newline-stderr)
    (display-stderr "Total Heap Allocation  : ")
    (display-stderr (format-alloc-kb total-bytes))
    (newline-stderr)
    (display-stderr "========================================================================================\n\n")))


;;; -----------------------------------------------------------------------
;;; 6. IR Dump & Observability
;;; -----------------------------------------------------------------------

(define (dump-pass-ir pass-id stage ast)
  (let* ((err (get-compiler-error-port))
         (fn-filter (pipeline-dump-fn))
         (payload (if fn-filter
                      (pipeline-filter-ir-by-fn ast fn-filter)
                      (truncate-expr-for-diagnostics ast))))
    (display "\n----------------------------------------------------------------------\n" err)
    (display "[PASS MANAGER IR DUMP] " err)
    (display pass-id err)
    (display " (" err)
    (display stage err)
    (if fn-filter
        (begin
          (display ", fn=" err)
          (display fn-filter err)))
    (display ")\n" err)
    (display "----------------------------------------------------------------------\n" err)
    (write payload err)
    (newline err)
    (display "======================================================================\n\n" err)))

;;; -----------------------------------------------------------------------
;;; 6b. Per-Pass VM Translation Validation Control (Issue #997)
;;; -----------------------------------------------------------------------

(define *verify-each-pass-vm* (cons #f '()))

(define (verify-each-pass-vm-vectors)
  (car *verify-each-pass-vm*))

(define (enable-verify-each-pass-vm! n)
  (let ((cnt (if (and (integer? n) (> n 0))
                 (if (> n 64) 64 n)
                 8)))
    (set-car! *verify-each-pass-vm* cnt)
    cnt))

(define (disable-verify-each-pass-vm!)
  (set-car! *verify-each-pass-vm* #f)
  #f)

(define (lir-tv-eligible-lang? lang)
  (if (memq lang '(L_mir_ssa L_lir_core L_lir_mach L_lir_canonical)) #t #f))

(define (pass-vm-tv-verify-step! pass-id src-ir tgt-ir)
  (let ((n (verify-each-pass-vm-vectors)))
    (if (and n
             (not (eq? src-ir tgt-ir))
             (pair? src-ir) (eq? (car src-ir) '%lir-program)
             (pair? tgt-ir) (eq? (car tgt-ir) '%lir-program))
        (let ((hook (current-pass-vm-tv-hook)))
          (if (not hook)
              (error "--verify-each-pass-vm requires vm/lir_interpreter.scm to be loaded" pass-id)
              (hook pass-id src-ir tgt-ir n)))
        #t)))

;;; -----------------------------------------------------------------------
;;; 7. Pipeline Execution Engine
;;; -----------------------------------------------------------------------

(define (run-single-pass pass-desc input-ast verify-mode trace-mode)
  (let* ((id (pass-id pass-desc))
         (pname (pass-name pass-desc))
         (fn (pass-fn pass-desc))
         (vphase (pass-verifier-phase pass-desc))
         (invoke-pass-fn
          (lambda ()
            (let* ((pres-list (pass-preserves-analyses pass-desc))
                   (inv-list (pass-invalidates-analyses pass-desc))
                   (inv-femto? (and inv-list
                                    (or (memq 'all inv-list)
                                        (memq 'femto-attrs inv-list))))
                   (pres-femto? (and pres-list
                                     (or (memq 'all pres-list)
                                         (memq 'femto-attrs pres-list))))
                   (prev-in-runner (nanopass-in-pipeline-runner?)))
              (set-nanopass-in-pipeline-runner! #t)
              (let ((res (guard (ex (else
                                     (set-nanopass-in-pipeline-runner! prev-in-runner)
                                     (if inv-femto?
                                         (femto-cache-reset!)
                                         (if (not pres-femto?)
                                             (femto-cache-reset!)))
                                     (raise ex)))
                           (ensure-pass-required-analyses! pass-desc input-ast)
                           (with-nanopass-term-memo
                             (lambda ()
                               (fn input-ast))))))
                (set-nanopass-in-pipeline-runner! prev-in-runner)
                (if (not (and (not inv-femto?)
                              (or pres-femto?
                                  (eq? res input-ast))))
                    (femto-cache-reset!))
                (apply-pass-analysis-invalidation! pass-desc input-ast res)
                res)))))
    (set-current-pass! id)
    (if (or trace-mode (nanopass-trace-enabled?) (picopass-provenance-enabled?))
        (reset-picopass-provenance!))
    (with-call-frame id input-ast
      (lambda ()
        (if (pipeline-time-passes?)
            (let* ((t0 (current-time-monotonic-us))
                   (m0 (current-heap-alloc-bytes))
                   (output-ast (invoke-pass-fn))
                   (t1 (current-time-monotonic-us))
                   (m1 (current-heap-alloc-bytes))
                   (elapsed-us (let ((d (- t1 t0))) (if (< d 0) 0 d)))
                   (alloc-bytes (let ((d (- m1 m0))) (if (< d 0) 0 d))))
              (record-pass-timing! id pname elapsed-us alloc-bytes)
              (if (or trace-mode (nanopass-trace-enabled?) (picopass-provenance-enabled?))
                  (nanopass-display-ast-diff id input-ast output-ast))
              (if (or (pipeline-print-after-all?)
                      (eq? (pipeline-dump-ir) id)
                      (eq? (pipeline-dump-ir) 'all))
                  (dump-pass-ir id 'output output-ast))
              (if (and verify-mode vphase)
                  (if (not (verify-pass-output vphase output-ast))
                      (error "IR Verifier Invariant Violation in pass" id)))
              (if (and (self-sast-enabled?)
                       (lir-tv-eligible-lang? (pass-out-lang pass-desc))
                       (pair? output-ast)
                       (eq? (car output-ast) '%lir-program))
                  (sast-audit-lir-program output-ast))
              (if (and (verify-each-pass-vm-vectors)
                       (lir-tv-eligible-lang? (pass-in-lang pass-desc))
                       (lir-tv-eligible-lang? (pass-out-lang pass-desc)))
                  (pass-vm-tv-verify-step! id input-ast output-ast))
              (if (or (eq? (pass-out-lang pass-desc) 'L-Residual-ANF)
                      (eq? vphase 'residual-anf)
                      (eq? vphase 'stage-poly-lower))
                  (if (not (verify-residual-anf-conformance output-ast))
                      (error "Grammar Conformance Violation: residual AST contains meta-syntax in pass" id)
                      output-ast)
                  output-ast))
            (let ((output-ast (invoke-pass-fn)))
              (if (or trace-mode (nanopass-trace-enabled?) (picopass-provenance-enabled?))
                  (nanopass-display-ast-diff id input-ast output-ast))
              (if (or (pipeline-print-after-all?)
                      (eq? (pipeline-dump-ir) id)
                      (eq? (pipeline-dump-ir) 'all))
                  (dump-pass-ir id 'output output-ast))
              (if (and verify-mode vphase)
                  (if (not (verify-pass-output vphase output-ast))
                      (error "IR Verifier Invariant Violation in pass" id)))
              (if (and (self-sast-enabled?)
                       (lir-tv-eligible-lang? (pass-out-lang pass-desc))
                       (pair? output-ast)
                       (eq? (car output-ast) '%lir-program))
                  (sast-audit-lir-program output-ast))
              (if (and (verify-each-pass-vm-vectors)
                       (lir-tv-eligible-lang? (pass-in-lang pass-desc))
                       (lir-tv-eligible-lang? (pass-out-lang pass-desc)))
                  (pass-vm-tv-verify-step! id input-ast output-ast))
              (if (or (eq? (pass-out-lang pass-desc) 'L-Residual-ANF)
                      (eq? vphase 'residual-anf)
                      (eq? vphase 'stage-poly-lower))
                  (if (not (verify-residual-anf-conformance output-ast))
                      (error "Grammar Conformance Violation: residual AST contains meta-syntax in pass" id)
                      output-ast)
                  output-ast)))))))

(define (pm-post-pass-cleanup! pid)
  (cond
    ((eq? pid 'pass-040-analysis)
     (reset-last-resolved-scope-tree!))
    ((eq? pid 'pass-100-contify)
     (femto-cache-reset!))
    ((eq? pid 'pass-110-closure-convert)
     (reset-cfa-state!)))
  (gc-reclaim-if-over! 128))

(define (run-pass-pipeline forms verify-mode trace-mode)
  (if (null? (car *pass-registry*))
      (init-default-pass-registry!))
  (reset-nanopass-verification-cache!)
  (reset-analysis-cache!)
  (femto-cache-reset!)
  (nanopass-term-memo-reset!)
  (nanopass-hash-cons-reset!)
  (reset-proof-state!)
  (if verify-mode
      (begin
        (enable-verifier!)
        (if (eq? verify-mode 'strict)
            (set-verifier-strict! #t))))
  (let ((prev-trace (nanopass-trace-enabled?)))
    (if trace-mode
        (enable-nanopass-trace!))
    (let* ((opt-level (pipeline-opt-level))
           (disabled (pipeline-disabled-passes))
           (pipeline (build-pipeline opt-level disabled))
           (final-lir-phase
            (if (let has-131? ((xs pipeline))
                  (and (pair? xs)
                       (or (eq? (pass-id (car xs)) 'pass-131-lower-managed-dialect)
                           (has-131? (cdr xs)))))
                'core-lir
                'lir)))
      (validate-pipeline-prerequisites pipeline)
      (reset-pass-timings!)
      (let loop ((ps pipeline) (current-ast forms))
        (if (null? ps)
            (begin
              (if (not prev-trace)
                  (disable-nanopass-trace!))
              (if verify-mode
                  (if (not (verify-pass-output final-lir-phase current-ast))
                      (error "IR Verifier Invariant Violation in final LIR" current-ast)))
              current-ast)
            (cond
              ((frontend-fixpoint-pass-id? (pass-id (car ps)))
               (let collect ((rem ps) (cluster '()))
                 (if (and (pair? rem) (frontend-fixpoint-pass-id? (pass-id (car rem))))
                     (collect (cdr rem) (cons (car rem) cluster))
                     (let* ((ordered (reverse cluster))
                            (next-ast
                             (if (pair? (cdr ordered))
                                 (run-pass-fixpoint-opts ordered current-ast
                                                         (list ':max-iterations (frontend-fixpoint-max-iterations)
                                                               ':equiv? *pm-default-equiv*
                                                               ':verify verify-mode
                                                               ':trace trace-mode))
                                 (run-single-pass (car ordered) current-ast verify-mode trace-mode))))
                       (pm-post-pass-cleanup! 'frontend-fixpoint)
                       (loop rem next-ast)))))
              ((and (>= opt-level 2) (lir-core-fixpoint-pass-id? (pass-id (car ps))))
               (let collect ((rem ps) (cluster '()))
                 (if (and (pair? rem) (lir-core-fixpoint-pass-id? (pass-id (car rem))))
                     (collect (cdr rem) (cons (car rem) cluster))
                     (let* ((ordered (reverse cluster))
                            (next-ast
                             (if (pair? (cdr ordered))
                                 (run-pass-fixpoint-opts ordered current-ast
                                                         (list ':max-iterations (lir-core-fixpoint-max-iterations)
                                                               ':equiv? *pm-default-equiv*
                                                               ':verify verify-mode
                                                               ':trace trace-mode))
                                 (run-single-pass (car ordered) current-ast verify-mode trace-mode))))
                       (pm-post-pass-cleanup! 'lir-core-fixpoint)
                       (loop rem next-ast)))))
              (else
               (let* ((desc (car ps))
                      (next-ast (run-single-pass desc current-ast verify-mode trace-mode)))
                 (pm-post-pass-cleanup! (pass-id desc))
                 (loop (cdr ps) next-ast)))))))))

;;; -----------------------------------------------------------------------
;;; 7.1 Named Pipeline Execution Engine (DSN-33-01 T6.1 / Issue #768)
;;; -----------------------------------------------------------------------

(define *current-pipeline-name* (cons 'aot-native-pipeline '()))

(define (current-pipeline-name)
  (car *current-pipeline-name*))

(define (select-pipeline! name)
  (if (null? (car *pipeline-registry*))
      (init-default-pipeline-registry!))
  (if (not (pipeline-registered? name))
      (error "select-pipeline!: pipeline not registered" name))
  (set-car! *current-pipeline-name* name)
  name)

(define (run-named-pipeline name forms verify-mode trace-mode)
  (if (null? (car *pass-registry*))
      (init-default-pass-registry!))
  (if (null? (car *pipeline-registry*))
      (init-default-pipeline-registry!))
  (if (not (pipeline-registered? name))
      (error "run-named-pipeline: pipeline not found in registry" name))
  (let* ((pdesc (lookup-pipeline name))
         (pass-ids (pipeline-desc-passes pdesc))
         (target-ir (pipeline-desc-target-ir pdesc)))
    (reset-nanopass-verification-cache!)
    (reset-analysis-cache!)
    (femto-cache-reset!)
    (nanopass-term-memo-reset!)
    (nanopass-hash-cons-reset!)
    (if verify-mode
        (begin
          (enable-verifier!)
          (if (eq? verify-mode 'strict)
              (set-verifier-strict! #t))))
    (let ((prev-trace (nanopass-trace-enabled?))
          (opt-level (pipeline-opt-level))
          (final-lir-phase (if (memq 'pass-131-lower-managed-dialect pass-ids) 'core-lir 'lir)))
      (if trace-mode
          (enable-nanopass-trace!))
      (reset-pass-timings!)
      (let loop ((ids pass-ids) (current-ast forms))
        (if (null? ids)
            (begin
              (if (not prev-trace)
                  (disable-nanopass-trace!))
              (if (and verify-mode (eq? target-ir 'lir))
                  (if (not (verify-pass-output final-lir-phase current-ast))
                      (error "IR Verifier Invariant Violation in final LIR" current-ast)))
              current-ast)
            (cond
              ((and (> opt-level 0) (frontend-fixpoint-pass-id? (car ids)))
               (let collect ((rem ids) (cluster '()))
                 (if (and (pair? rem) (frontend-fixpoint-pass-id? (car rem)))
                     (collect (cdr rem) (cons (lookup-pass (car rem)) cluster))
                     (let* ((ordered (reverse cluster))
                            (next-ast
                             (if (pair? (cdr ordered))
                                 (run-pass-fixpoint-opts ordered current-ast
                                                         (list ':max-iterations (frontend-fixpoint-max-iterations)
                                                               ':equiv? *pm-default-equiv*
                                                               ':verify verify-mode
                                                               ':trace trace-mode))
                                  (run-single-pass (car ordered) current-ast verify-mode trace-mode))))
                       (pm-post-pass-cleanup! 'frontend-fixpoint)
                       (loop rem next-ast)))))
              ((and (>= opt-level 2) (lir-core-fixpoint-pass-id? (car ids)))
               (let collect ((rem ids) (cluster '()))
                 (if (and (pair? rem) (lir-core-fixpoint-pass-id? (car rem)))
                     (collect (cdr rem) (cons (lookup-pass (car rem)) cluster))
                     (let* ((ordered (reverse cluster))
                            (next-ast
                             (if (pair? (cdr ordered))
                                 (run-pass-fixpoint-opts ordered current-ast
                                                         (list ':max-iterations (lir-core-fixpoint-max-iterations)
                                                               ':equiv? *pm-default-equiv*
                                                               ':verify verify-mode
                                                               ':trace trace-mode))
                                 (run-single-pass (car ordered) current-ast verify-mode trace-mode))))
                       (pm-post-pass-cleanup! 'lir-core-fixpoint)
                       (loop rem next-ast)))))
              (else
               (let* ((desc (lookup-pass (car ids)))
                      (next-ast (run-single-pass desc current-ast verify-mode trace-mode)))
                 (pm-post-pass-cleanup! (pass-id desc))
                 (loop (cdr ids) next-ast)))))))))

(define (run-current-pipeline forms verify-mode trace-mode)
  (run-named-pipeline (current-pipeline-name) forms verify-mode trace-mode))

;;; -----------------------------------------------------------------------
;;; 7.2 Bounded Iterative Fixpoint Optimization Driver (Issue #840)
;;; -----------------------------------------------------------------------

(define *default-fixpoint-max-iterations* 32)
(define *pm-default-equiv* 'pm-default-equal?)
(define *last-fixpoint-iterations* (cons 0 '()))
(define *last-fixpoint-converged?* (cons #t '()))
(define *frontend-dirty-mask* (cons #f '()))

(define (last-fixpoint-iterations) (car *last-fixpoint-iterations*))
(define (last-fixpoint-converged?) (car *last-fixpoint-converged?*))
(define (frontend-dirty-mask) (car *frontend-dirty-mask*))
(define (set-frontend-dirty-mask! v) (set-car! *frontend-dirty-mask* v))

(define (pm-list-replace-clause clauses key new-clause)
  (let loop ((cs clauses) (acc '()))
    (if (null? cs)
        (reverse acc)
        (let ((c (car cs)))
          (if (and (pair? c) (eq? (car c) key))
              (loop (cdr cs) (cons new-clause acc))
              (loop (cdr cs) (cons c acc)))))))

(define (pm-lir-core-dirty-fixpoint? descs initial-ast equiv-fn verify-mode trace-mode)
  (and (pair? descs)
       (let loop ((ds descs))
         (or (null? ds)
             (and (let ((id (pass-id (car ds))))
                    (or (eq? id 'pass-128-lir-branch-fusion)
                        (eq? id 'pass-133-lir-peephole)))
                  (loop (cdr ds)))))
       (pair? initial-ast)
       (eq? (car initial-ast) '%lir-program)
       (assq '%lir-functions (cdr initial-ast))
       (not verify-mode)
       (not trace-mode)
       (not (verify-each-pass-vm-vectors))
       (not (self-sast-enabled?))
       (not (pipeline-print-after-all?))
       (not (pipeline-dump-ir))
       (or (eq? equiv-fn *pm-default-equiv*) (not equiv-fn) (eq? equiv-fn equal?))))

(define (pm-run-lir-core-dirty-fixpoint descs initial-ast max-iters verify-mode trace-mode on-limit)
  (let* ((fns-c (assq '%lir-functions (cdr initial-ast)))
         (orig-fns (cdr fns-c))
         (nf (length orig-fns))
         (fn-vec (list->vector orig-fns))
         (dirty-vec (make-vector nf #t))
         (main-box (cons (assq '%lir-main (cdr initial-ast)) '()))
         (main-dirty-box (cons (if (car main-box) #t #f) '()))
         (sp-box (cons (assq 'stackmaps (cdr initial-ast)) '())))
    (let iter-loop ((iter 0) (cur-ast initial-ast))
      (if (>= iter max-iters)
          (begin
            (set-car! *last-fixpoint-iterations* iter)
            (set-car! *last-fixpoint-converged?* #f)
            (if (eq? on-limit 'error)
                (raise (list 'fixpoint-max-iterations-error iter))
                cur-ast))
          (if (= iter 0)
              (let pass-loop ((ps descs) (s-ast cur-ast))
                (if (null? ps)
                    (let ((next-iter (+ iter 1)))
                      (if (eq? s-ast cur-ast)
                          (begin
                            (set-car! *last-fixpoint-iterations* next-iter)
                            (set-car! *last-fixpoint-converged?* #t)
                            s-ast)
                          (let* ((nfns-c (assq '%lir-functions (cdr s-ast)))
                                 (nfns (if nfns-c (cdr nfns-c) '()))
                                 (nmain-c (assq '%lir-main (cdr s-ast)))
                                 (nsp-c (assq 'stackmaps (cdr s-ast)))
                                 (any-fn-dirty-box (cons #f '())))
                            (if (= (length nfns) nf)
                                (let cmp-loop ((xs nfns) (i 0))
                                  (if (pair? xs)
                                      (let ((new-f (car xs))
                                            (old-f (vector-ref fn-vec i)))
                                        (if (eq? new-f old-f)
                                            (vector-set! dirty-vec i #f)
                                            (begin
                                              (vector-set! fn-vec i new-f)
                                              (vector-set! dirty-vec i #t)
                                              (set-car! any-fn-dirty-box #t)))
                                        (cmp-loop (cdr xs) (+ i 1)))))
                                (set-car! any-fn-dirty-box #t))
                            (if (and nmain-c (not (eq? nmain-c (car main-box))))
                                (begin
                                  (set-car! main-box nmain-c)
                                  (set-car! main-dirty-box #t))
                                (set-car! main-dirty-box #f))
                            (if nsp-c (set-car! sp-box nsp-c))
                            (if (and (= (length nfns) nf)
                                     (not (car any-fn-dirty-box))
                                     (not (car main-dirty-box)))
                                (begin
                                  (set-car! *last-fixpoint-iterations* next-iter)
                                  (set-car! *last-fixpoint-converged?* #t)
                                  s-ast)
                                (if (= (length nfns) nf)
                                    (begin
                                      (gc-reclaim-if-over! 128)
                                      (iter-loop next-iter s-ast))
                                    (run-pass-fixpoint-opts descs s-ast
                                                            (list ':max-iterations (- max-iters next-iter)
                                                                  ':equiv? *pm-default-equiv*
                                                                  ':verify verify-mode
                                                                  ':trace trace-mode
                                                                  ':on-limit on-limit)))))))
                    (pass-loop (cdr ps)
                               (run-single-pass (car ps) s-ast verify-mode trace-mode))))
              (let* ((dirty-pair
                      (let collect ((i (- nf 1)) (fns '()) (idxs '()))
                        (if (< i 0)
                            (cons fns idxs)
                            (if (vector-ref dirty-vec i)
                                (collect (- i 1) (cons (vector-ref fn-vec i) fns) (cons i idxs))
                                (collect (- i 1) fns idxs)))))
                     (dirty-fns (car dirty-pair))
                     (dirty-idxs (cdr dirty-pair))
                     (sub-main (if (car main-dirty-box) (car main-box) '(%lir-main (frame-size 0) (body))))
                     (sub-sp (if (car sp-box) (car sp-box) '(stackmaps ())))
                     (sub-fns (cons '%lir-functions dirty-fns))
                     (sub-ast (list '%lir-program '(strings ()) sub-sp sub-fns sub-main)))
                (let pass-loop ((ps descs) (s-ast sub-ast))
                  (if (null? ps)
                      (let ((next-iter (+ iter 1)))
                        (if (eq? s-ast sub-ast)
                            (begin
                              (set-car! *last-fixpoint-iterations* next-iter)
                              (set-car! *last-fixpoint-converged?* #t)
                              cur-ast)
                            (let* ((sub-fns-c (assq '%lir-functions (cdr s-ast)))
                                   (sub-fns (if sub-fns-c (cdr sub-fns-c) '()))
                                   (sub-main-c (assq '%lir-main (cdr s-ast)))
                                   (sub-sp-c (assq 'stackmaps (cdr s-ast)))
                                   (any-fn-dirty-box (cons #f '())))
                              (let clr ((i 0))
                                (if (< i nf)
                                    (begin (vector-set! dirty-vec i #f) (clr (+ i 1)))))
                              (let splice ((fs sub-fns) (is dirty-idxs))
                                (if (and (pair? fs) (pair? is))
                                    (let ((idx (car is))
                                          (nf-item (car fs)))
                                      (if (not (eq? nf-item (vector-ref fn-vec idx)))
                                          (begin
                                            (vector-set! fn-vec idx nf-item)
                                            (vector-set! dirty-vec idx #t)
                                            (set-car! any-fn-dirty-box #t)))
                                      (splice (cdr fs) (cdr is)))))
                              (if (and (car main-dirty-box) sub-main-c (not (eq? sub-main-c (car main-box))))
                                  (set-car! main-box sub-main-c)
                                  (set-car! main-dirty-box #f))
                              (let* ((sp-changed? (and (car sp-box) sub-sp-c (not (eq? sub-sp-c (car sp-box)))))
                                     (_upd-sp (if sp-changed? (set-car! sp-box sub-sp-c)))
                                     (c0 (cdr cur-ast))
                                     (c1 (if (car any-fn-dirty-box)
                                             (pm-list-replace-clause c0 '%lir-functions (cons '%lir-functions (vector->list fn-vec)))
                                             c0))
                                     (c2 (if (car main-dirty-box)
                                             (pm-list-replace-clause c1 '%lir-main (car main-box))
                                             c1))
                                     (c3 (if sp-changed?
                                             (pm-list-replace-clause c2 'stackmaps (car sp-box))
                                             c2))
                                     (next-ast (if (eq? c3 c0) cur-ast (cons '%lir-program c3))))
                                (if (and (not (car any-fn-dirty-box))
                                         (not (car main-dirty-box)))
                                    (begin
                                      (set-car! *last-fixpoint-iterations* next-iter)
                                      (set-car! *last-fixpoint-converged?* #t)
                                      next-ast)
                                    (begin
                                      (gc-reclaim-if-over! 128)
                                      (iter-loop next-iter next-ast)))))))
                      (pass-loop (cdr ps)
                                 (run-single-pass (car ps) s-ast verify-mode trace-mode))))))))))

(define (pm-frontend-dirty-fixpoint? descs initial-ast equiv-fn verify-mode trace-mode)
  (and (pair? descs)
       (let loop ((ds descs))
         (or (null? ds)
             (and (frontend-fixpoint-pass-id? (pass-id (car ds)))
                  (loop (cdr ds)))))
       (pair? initial-ast)
       (eq? (car initial-ast) '%program)
       (pair? (cdr initial-ast))
       (list? (cadr initial-ast))
       (pair? (cddr initial-ast))
       (not verify-mode)
       (not trace-mode)
       (not (pipeline-print-after-all?))
       (not (pipeline-dump-ir))
       (or (eq? equiv-fn *pm-default-equiv*) (not equiv-fn) (eq? equiv-fn equal?))))

(define (pm-mark-dirty-defs! dirty-vec nd old-defs new-defs)
  (let ((any-box (cons #f '())))
    (if (= (length new-defs) nd)
        (let loop ((os old-defs) (ns new-defs) (i 0))
          (if (pair? os)
              (begin
                (if (not (eq? (car ns) (car os)))
                    (begin
                      (vector-set! dirty-vec i #t)
                      (set-car! any-box #t)))
                (loop (cdr os) (cdr ns) (+ i 1)))))
        (let fill ((i 0))
          (if (< i nd)
              (begin (vector-set! dirty-vec i #t) (fill (+ i 1)))
              (set-car! any-box #t))))
    (car any-box)))

(define (pm-run-frontend-dirty-fixpoint descs initial-ast max-iters verify-mode trace-mode on-limit)
  (let* ((orig-defs (cadr initial-ast))
         (nd (length orig-defs))
         (dirty-vec (make-vector nd #t))
         (main-dirty-box (cons #t '())))
    (let iter-loop ((iter 0) (cur-ast initial-ast))
      (if (>= iter max-iters)
          (begin
            (set-car! *last-fixpoint-iterations* iter)
            (set-car! *last-fixpoint-converged?* #f)
            (if (eq? on-limit 'error)
                (raise (list 'fixpoint-max-iterations-error iter))
                cur-ast))
          (let* ((start-defs (if (and (pair? cur-ast) (eq? (car cur-ast) '%program)) (cadr cur-ast) '()))
                 (start-main (if (and (pair? cur-ast) (eq? (car cur-ast) '%program)) (caddr cur-ast) #f))
                 (step-dirty (if (= iter 0) #f (make-vector nd #f)))
                 (step-main-dirty-box (cons (= iter 0) '())))
            (if (and (> iter 0) (= (length start-defs) nd))
                (let cp ((i 0))
                  (if (< i nd)
                      (begin
                        (vector-set! step-dirty i (vector-ref dirty-vec i))
                        (cp (+ i 1)))))
                (if (> iter 0)
                    (let fl ((i 0))
                      (if (< i nd)
                          (begin (vector-set! step-dirty i #t) (fl (+ i 1)))))))
            (if (> iter 0)
                (set-car! step-main-dirty-box (car main-dirty-box)))
            (let pass-loop ((ps descs) (s-ast cur-ast))
              (if (null? ps)
                  (let ((next-iter (+ iter 1)))
                    (if (eq? s-ast cur-ast)
                        (begin
                          (set-car! *last-fixpoint-iterations* next-iter)
                          (set-car! *last-fixpoint-converged?* #t)
                          cur-ast)
                        (let* ((end-defs (if (and (pair? s-ast) (eq? (car s-ast) '%program)) (cadr s-ast) '()))
                               (end-main (if (and (pair? s-ast) (eq? (car s-ast) '%program)) (caddr s-ast) #f))
                               (len-ok? (and (= (length start-defs) nd) (= (length end-defs) nd))))
                          (if (not len-ok?)
                              (run-pass-fixpoint-opts descs s-ast
                                                      (list ':max-iterations (- max-iters next-iter)
                                                            ':equiv? *pm-default-equiv*
                                                            ':verify verify-mode
                                                            ':trace trace-mode
                                                            ':on-limit on-limit))
                              (begin
                                (let clr ((i 0))
                                  (if (< i nd)
                                      (begin (vector-set! dirty-vec i #f) (clr (+ i 1)))))
                                (let ((any-d? (pm-mark-dirty-defs! dirty-vec nd start-defs end-defs))
                                      (m-d? (not (eq? end-main start-main))))
                                  (set-car! main-dirty-box m-d?)
                                  (if (and (not any-d?) (not m-d?))
                                      (begin
                                        (set-car! *last-fixpoint-iterations* next-iter)
                                        (set-car! *last-fixpoint-converged?* #t)
                                        s-ast)
                                      (begin
                                        (gc-reclaim-if-over! 128)
                                        (iter-loop next-iter s-ast)))))))))
                  (let* ((pdesc (car ps))
                         (pid (pass-id pdesc))
                         (use-mask? (and (> iter 0)
                                         (or (eq? pid 'pass-050-cp0)
                                             (eq? pid 'pass-060-lvn))))
                         (next-s-ast
                          (if use-mask?
                              (begin
                                (set-frontend-dirty-mask! (cons step-dirty (car step-main-dirty-box)))
                                (guard (ex (else (set-frontend-dirty-mask! #f) (raise ex)))
                                  (let ((r (run-single-pass pdesc s-ast verify-mode trace-mode)))
                                    (set-frontend-dirty-mask! #f)
                                    r)))
                              (begin
                                (set-frontend-dirty-mask! #f)
                                (run-single-pass pdesc s-ast verify-mode trace-mode)))))
                    (if (and (> iter 0)
                             (not (eq? next-s-ast s-ast))
                             (pair? s-ast) (eq? (car s-ast) '%program)
                             (pair? next-s-ast) (eq? (car next-s-ast) '%program))
                        (begin
                          (pm-mark-dirty-defs! step-dirty nd (cadr s-ast) (cadr next-s-ast))
                          (if (not (eq? (caddr next-s-ast) (caddr s-ast)))
                              (set-car! step-main-dirty-box #t))))
                    (pass-loop (cdr ps) next-s-ast)))))))))

(define (resolve-fixpoint-pass-descriptor spec)
  (cond
   ((pass-descriptor? spec) spec)
   ((symbol? spec)
    (let ((desc (lookup-pass spec)))
      (if (not desc)
          (error "run-pass-fixpoint: pass not found in registry" spec)
          desc)))
   ((procedure? spec)
    (make-pass-descriptor 'fixpoint-anon-pass "Fixpoint Pass" 'frontend 0
      spec #f 'L_any 'L_any '() #f))
   (else
    (error "run-pass-fixpoint: invalid pass spec" spec))))

(define (parse-fixpoint-opts opts)
  (let loop ((rem opts)
             (max-iters *default-fixpoint-max-iterations*)
             (equiv-fn *pm-default-equiv*)
             (verify-mode #f)
             (trace-mode #f)
             (on-limit 'return)
             (pos 0))
    (if (null? rem)
        (list max-iters equiv-fn verify-mode trace-mode on-limit)
        (let ((k (car rem)))
          (cond
           ((or (eq? k ':max-iterations) (eq? k 'max-iterations))
            (if (null? (cdr rem))
                (error "run-pass-fixpoint: missing value for :max-iterations")
                (loop (cddr rem) (cadr rem) equiv-fn verify-mode trace-mode on-limit pos)))
           ((or (eq? k ':equiv?) (eq? k 'equiv?))
            (if (null? (cdr rem))
                (error "run-pass-fixpoint: missing value for :equiv?")
                (loop (cddr rem) max-iters (cadr rem) verify-mode trace-mode on-limit pos)))
           ((or (eq? k ':verify) (eq? k 'verify) (eq? k ':verify-mode) (eq? k 'verify-mode))
            (if (null? (cdr rem))
                (error "run-pass-fixpoint: missing value for :verify")
                (loop (cddr rem) max-iters equiv-fn (cadr rem) trace-mode on-limit pos)))
           ((or (eq? k ':trace) (eq? k 'trace) (eq? k ':trace-mode) (eq? k 'trace-mode))
            (if (null? (cdr rem))
                (error "run-pass-fixpoint: missing value for :trace")
                (loop (cddr rem) max-iters equiv-fn verify-mode (cadr rem) on-limit pos)))
           ((or (eq? k ':on-limit) (eq? k 'on-limit))
            (if (null? (cdr rem))
                (error "run-pass-fixpoint: missing value for :on-limit")
                (loop (cddr rem) max-iters equiv-fn verify-mode trace-mode (cadr rem) pos)))
           ((and (= pos 0) (integer? k))
            (loop (cdr rem) k equiv-fn verify-mode trace-mode on-limit (+ pos 1)))
           ((and (= pos 1) (procedure? k))
            (loop (cdr rem) max-iters k verify-mode trace-mode on-limit (+ pos 1)))
           (else
            (error "run-pass-fixpoint: unexpected option" k)))))))

(define (run-pass-fixpoint-opts pass-specs initial-ast opts)
  (let* ((parsed (parse-fixpoint-opts opts))
         (max-iters (car parsed))
         (equiv-fn (cadr parsed))
         (verify-mode (caddr parsed))
         (trace-mode (cadddr parsed))
         (on-limit (car (cddddr parsed)))
         (descs (map resolve-fixpoint-pass-descriptor pass-specs)))
    (if (< max-iters 0)
        (error "run-pass-fixpoint: max-iterations must be non-negative" max-iters))
    (cond
      ((and (> max-iters 0)
            (pm-lir-core-dirty-fixpoint? descs initial-ast equiv-fn verify-mode trace-mode))
       (pm-run-lir-core-dirty-fixpoint descs initial-ast max-iters verify-mode trace-mode on-limit))
      ((and (> max-iters 0)
            (pm-frontend-dirty-fixpoint? descs initial-ast equiv-fn verify-mode trace-mode))
       (pm-run-frontend-dirty-fixpoint descs initial-ast max-iters verify-mode trace-mode on-limit))
      (else
       (let iter-loop ((iter 0) (ast initial-ast))
         (if (>= iter max-iters)
             (begin
               (set-car! *last-fixpoint-iterations* iter)
               (set-car! *last-fixpoint-converged?* #f)
               (if (eq? on-limit 'error)
                   (raise (list 'fixpoint-max-iterations-error iter))
                   ast))
             (let pass-loop ((ps descs) (cur-ast ast))
               (if (null? ps)
                   (let ((next-iter (+ iter 1)))
                     (if (if (or (eq? equiv-fn *pm-default-equiv*) (not equiv-fn))
                             (equal? cur-ast ast)
                             (equiv-fn cur-ast ast))
                         (begin
                           (set-car! *last-fixpoint-iterations* next-iter)
                           (set-car! *last-fixpoint-converged?* #t)
                           cur-ast)
                         (begin
                           (gc-reclaim-if-over! 128)
                           (iter-loop next-iter cur-ast))))
                   (pass-loop (cdr ps)
                              (run-single-pass (car ps) cur-ast verify-mode trace-mode))))))))))

(define run-pass-fixpoint
  (case-lambda
    ((pass-specs initial-ast)
     (run-pass-fixpoint-opts pass-specs initial-ast '()))
    ((pass-specs initial-ast o1)
     (run-pass-fixpoint-opts pass-specs initial-ast (list o1)))
    ((pass-specs initial-ast o1 o2)
     (run-pass-fixpoint-opts pass-specs initial-ast (list o1 o2)))
    ((pass-specs initial-ast o1 o2 o3)
     (run-pass-fixpoint-opts pass-specs initial-ast (list o1 o2 o3)))
    ((pass-specs initial-ast o1 o2 o3 o4)
     (run-pass-fixpoint-opts pass-specs initial-ast (list o1 o2 o3 o4)))))

(define *frontend-fixpoint-max-iterations* (cons 4 '()))
(define (frontend-fixpoint-max-iterations) (car *frontend-fixpoint-max-iterations*))
(define (set-frontend-fixpoint-max-iterations! n) (set-car! *frontend-fixpoint-max-iterations* n))

(define (frontend-fixpoint-pass-id? id)
  (or (eq? id 'pass-048-inline)
      (eq? id 'pass-049-loop-fusion)
      (eq? id 'pass-050-cp0)
      (eq? id 'pass-060-lvn)))

(define run-frontend-fixpoint
  (case-lambda
    ((forms)
     (run-frontend-fixpoint forms (frontend-fixpoint-max-iterations)))
    ((forms max-iters)
     (if (null? (car *pass-registry*))
         (init-default-pass-registry!))
     (if (null? (car *analysis-property-registry*))
         (init-default-analysis-properties!))
     (let* ((opt (pipeline-opt-level))
            (disabled (pipeline-disabled-passes))
            (cand-ids (cond
                        ((<= opt 0) '())
                        ((= opt 1) '(pass-048-inline pass-050-cp0))
                        (else '(pass-048-inline pass-049-loop-fusion pass-050-cp0 pass-060-lvn))))
            (active-ids (filter (lambda (id)
                                  (and (pass-registered? id)
                                       (not (memq id disabled))))
                                cand-ids)))
       (if (null? active-ids)
           forms
           (run-pass-fixpoint active-ids forms
                              ':max-iterations max-iters
                              ':equiv? *pm-default-equiv*))))))

(define *lir-core-fixpoint-max-iterations* (cons 4 '()))
(define (lir-core-fixpoint-max-iterations) (car *lir-core-fixpoint-max-iterations*))
(define (set-lir-core-fixpoint-max-iterations! n) (set-car! *lir-core-fixpoint-max-iterations* n))

(define (lir-core-fixpoint-pass-id? id)
  (or (eq? id 'pass-132-c99-mem2reg)
      (eq? id 'pass-128-lir-branch-fusion)
      (eq? id 'pass-133-lir-peephole)))

(define run-lir-core-fixpoint-pipeline
  (case-lambda
    ((lir)
     (run-lir-core-fixpoint-pipeline lir #f (lir-core-fixpoint-max-iterations)))
    ((lir mode)
     (run-lir-core-fixpoint-pipeline lir mode (lir-core-fixpoint-max-iterations)))
    ((lir mode max-iters)
     (if (null? (car *pass-registry*))
         (init-default-pass-registry!))
     (if (null? (car *analysis-property-registry*))
         (init-default-analysis-properties!))
     (reset-analysis-cache!)
     (let* ((disabled (pipeline-disabled-passes))
            (cand-ids (cond
                        ((pair? mode) mode)
                        (mode '(pass-132-c99-mem2reg pass-128-lir-branch-fusion pass-133-lir-peephole))
                        (else '(pass-128-lir-branch-fusion pass-133-lir-peephole))))
            (active-ids (filter (lambda (id)
                                  (and (pass-registered? id)
                                       (not (memq id disabled))))
                                cand-ids)))
       (if (null? active-ids)
           lir
           (run-pass-fixpoint active-ids lir
                              ':max-iterations max-iters
                              ':equiv? *pm-default-equiv*))))))

;;; -----------------------------------------------------------------------
;;; 8. Default Pass Registry Initialization
;;; -----------------------------------------------------------------------

(define *aot-native-pipeline-passes*
  '(pass-010-library
    pass-015-dsl-expander
    pass-020-macro-expander
    pass-025-top-level
    pass-030-desugar
    pass-035-scope-resolve
    pass-040-analysis
    pass-048-inline
    pass-049-loop-fusion
    pass-050-cp0
    pass-060-lvn
    pass-070-anf
    pass-075-stage-poly-lower
    pass-080-annotator
    pass-090-rtyper
    pass-100-contify
    pass-110-closure-convert
    pass-120-alias-escape
    pass-121-sra
    pass-130-lir
    pass-131-lower-managed-dialect
    pass-132-mir-ssa
    pass-132a-mir-sccp
    pass-132a2-mir-gvn
    pass-132a4-mir-licm
    pass-132a5-mir-loop-unswitch-bce
    pass-132a3-mir-adce
    pass-132b-lower-mir-to-mach
    pass-128-lir-branch-fusion
    pass-133-lir-peephole))

(define *repl-fast-pipeline-passes*
  '(pass-010-library
    pass-015-dsl-expander
    pass-020-macro-expander
    pass-025-top-level
    pass-030-desugar
    pass-035-scope-resolve
    pass-070-anf
    pass-110-closure-convert
    pass-130-lir
    pass-131-lower-managed-dialect
    pass-132-mir-ssa
    pass-132a-mir-sccp
    pass-132a2-mir-gvn
    pass-132a4-mir-licm
    pass-132a5-mir-loop-unswitch-bce
    pass-132a3-mir-adce
    pass-132b-lower-mir-to-mach))

(define *static-check-pipeline-passes*
  '(pass-010-library
    pass-015-dsl-expander
    pass-020-macro-expander
    pass-025-top-level
    pass-030-desugar
    pass-035-scope-resolve
    pass-040-analysis))

(define (init-default-pipeline-registry!)
  (reset-pipeline-registry!)
  (register-pipeline!
    (make-pipeline-descriptor
      'aot-native-pipeline
      "Full AOT compilation pipeline with complete optimization and LIR generation"
      *aot-native-pipeline-passes*
      'lir
      '()))
  (register-pipeline!
    (make-pipeline-descriptor
      'repl-fast-pipeline
      "Ultra-low-latency REPL evaluation pipeline skipping middle-end optimizations"
      *repl-fast-pipeline-passes*
      'lir
      '()))
  (register-pipeline!
    (make-pipeline-descriptor
      'static-check-pipeline
      "Static verification pipeline for diagnostics and LSP without code emission"
      *static-check-pipeline-passes*
      'ast
      '()))
  (set-car! *current-pipeline-name* 'aot-native-pipeline)
  #t)

(define *c99-lower-mir-hook* (cons (lambda (ir) (lir-to-mir-ssa ir)) '()))
(define *c99-lower-abi-hook* (cons (lambda (ir) ir) '()))
(define *c99-lower-inline-asm-hook* (cons (lambda (ir) ir) '()))

(define (c99-lower-mir-pass-run ir)
  ((car *c99-lower-mir-hook*) ir))

(define (c99-lower-abi-pass-run ir)
  ((car *c99-lower-abi-hook*) ir))

(define (c99-lower-inline-asm-pass-run ir)
  ((car *c99-lower-inline-asm-hook*) ir))

(define (init-default-pass-registry!)
  (reset-pass-registry!)
  (if (null? (car *analysis-property-registry*))
      (init-default-analysis-properties!))
  ;; Frontend Passes (Opt 0 = Mandatory, Opt 1/2 = Optimization)
  (register-pass!
    (make-pass-descriptor 'pass-010-library "Desugar Libraries and Imports" 'frontend 0
      (lambda (forms) (desugar-libraries-and-imports forms)) #f 'L_cst 'L_cst '() #t))
  (register-pass!
    (make-pass-descriptor 'pass-015-dsl-expander "DSL Expander" 'frontend 0
      (lambda (forms) (expand-dsl-forms forms)) #f 'L_cst 'L_cst '(pass-010-library) #t))
  (register-pass!
    (make-pass-descriptor 'pass-020-macro-expander "Hygienic Macro Expander" 'frontend 0
      (lambda (forms) (expand-macros-in-forms forms)) #f 'L_cst 'L_src '(pass-015-dsl-expander) #t))
  (register-pass!
    (make-pass-descriptor 'pass-025-top-level "Rewrite Top-Level" 'frontend 0
      (lambda (forms) (rewrite-top-level forms)) #f 'L_src 'L_src '(pass-020-macro-expander) #t))
  (register-pass!
    (make-pass-descriptor 'pass-030-desugar "Core Desugar All" 'frontend 0
      (lambda (forms) (desugar-all forms)) 'desugar 'L_src 'L_core '(pass-025-top-level) #t))
  (register-pass!
    (make-pass-descriptor 'pass-035-scope-resolve "Lexical Scope Resolution and Alpha-Conversion" 'frontend 0
      (lambda (forms) (scope-resolve-all forms)) #f 'L_core 'L_core '(pass-030-desugar) #t))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-040-analysis "Static Arity & Scope Analysis" 'frontend 0
      (lambda (forms) (check-arity-all forms)) #f 'L_core 'L_core '(pass-030-desugar) #t
      (list ':preserves '(all))))
  (register-pass!
    (make-pass-descriptor 'pass-048-inline "General Inliner and Beta-Reduction" 'frontend 1
      (lambda (forms) (frontend-inline-pass forms)) #f 'L_core 'L_core '(pass-030-desugar) #f))
  (register-pass!
    (make-pass-descriptor 'pass-049-loop-fusion "List and Stream Loop Fusion / Deforestation" 'frontend 2
      (lambda (forms) (loop-fusion-optimize forms)) #f 'L_core 'L_core '(pass-030-desugar) #f))
  (register-pass!
    (make-pass-descriptor 'pass-050-cp0 "CP0 Source Optimization" 'frontend 1
      (lambda (forms) (cp0-optimize forms)) #f 'L_core 'L_core '(pass-030-desugar) #f))
  (register-pass!
    (make-pass-descriptor 'pass-060-lvn "Local Value Numbering" 'frontend 2
      (lambda (forms) (lvn-all forms)) #f 'L_core 'L_core '(pass-030-desugar) #f))
  (register-pass!
    (make-pass-descriptor 'pass-070-anf "A-Normal Form Conversion" 'frontend 0
      (lambda (forms) (anf-all forms)) 'anf 'L_core 'L_anf '(pass-030-desugar) #t))
  (register-pass!
    (make-pass-descriptor 'pass-075-stage-poly-lower "Stage-Polymorphic Partial Evaluator" 'frontend 1
      (lambda (forms)
        (if (contains-stage-meta-syntax? forms)
            (stage-poly-lower-all forms)
            forms))
      'stage-poly-lower 'L-StagePoly 'L-Residual-ANF '(pass-070-anf) #f))
  (register-pass!
    (make-pass-descriptor 'pass-080-annotator "Abstract Interpretation Annotator" 'frontend 2
      (lambda (forms) (annotate-all forms)) #f 'L_anf 'L_anf '(pass-070-anf) #f))
  (register-pass!
    (make-pass-descriptor 'pass-090-rtyper "Representation Typer & Unboxing" 'frontend 2
      (lambda (forms) (rtyper-all forms)) #f 'L_anf 'L_anf '(pass-070-anf) #f))
  (register-pass!
    (make-pass-descriptor 'pass-100-contify "Contification" 'frontend 2
      (lambda (forms) (contify-all forms)) #f 'L_anf 'L_anf '(pass-070-anf) #f))
  (register-pass!
    (make-pass-descriptor 'pass-110-closure-convert "Closure Conversion" 'frontend 0
      (lambda (forms) (closure-convert forms)) 'closure 'L_anf 'L_lifted '(pass-070-anf) #t))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-120-alias-escape "TBAA and Escape Analysis" 'frontend 2
      (lambda (forms) (alias-escape-all forms)) #f 'L_lifted 'L_lifted '(pass-110-closure-convert) #f
      (list ':requires '(escape-summary tbaa-alias)
            ':preserves '(escape-summary tbaa-alias)
            ':invalidates '(variable-liveness alias-sets))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-121-sra "Scalar Replacement of Aggregates (SRA)" 'frontend 2
      (lambda (forms) (sra-all forms)) #f 'L_lifted 'L_lifted '(pass-120-alias-escape) #f
      (list ':requires '(escape-summary)
            ':invalidates '(variable-liveness alias-sets))))
  ;; Middle-End / LIR Passes
  (register-pass!
    (make-pass-descriptor 'pass-130-lir "LIR Lowering and Generation" 'middle 0
      (lambda (forms) (generate-lir forms)) #f 'L_lifted 'L_lir_managed '(pass-110-closure-convert) #t))
  (register-pass!
    (make-pass-descriptor 'pass-131-lower-managed-dialect "Lower Managed Runtime Dialect" 'middle 0
      (lambda (lir) (lower-managed-dialect lir)) 'core-lir 'L_lir_managed 'L_lir_core '(pass-130-lir) #t))
  (register-pass!
    (make-pass-descriptor 'pass-132-mir-ssa "Construct Virtual-Register Braun MIR SSA" 'middle 0
      (lambda (lir) (lir-to-mir-ssa lir)) 'mir-ssa 'L_lir_core 'L_mir_ssa '(pass-130-lir pass-131-lower-managed-dialect) #t))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-132a-mir-sccp "MIR SSA Sparse Conditional Constant Propagation" 'middle 2
      (lambda (mir) (mir-ssa-sccp-optimize mir)) 'mir-ssa 'L_mir_ssa 'L_mir_ssa '(pass-132-mir-ssa) #f
      (list ':requires '(cfg-dominators)
            ':invalidates '(cfg-dominators loop-info variable-liveness reaching-defs alias-sets))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-132a2-mir-gvn "MIR SSA Dominator-Scoped Global Value Numbering" 'middle 2
      (lambda (mir) (mir-ssa-gvn-optimize mir)) 'mir-ssa 'L_mir_ssa 'L_mir_ssa '(pass-132-mir-ssa) #f
      (list ':requires '(cfg-dominators)
            ':preserves '(cfg-dominators loop-info)
            ':invalidates '(variable-liveness reaching-defs alias-sets))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-132a4-mir-licm "MIR SSA Natural Loop Invariant Code Motion" 'middle 2
      (lambda (mir) (mir-ssa-licm-optimize mir)) 'mir-ssa 'L_mir_ssa 'L_mir_ssa '(pass-132-mir-ssa) #f
      (list ':requires '(cfg-dominators loop-info)
            ':preserves '(cfg-dominators)
            ':invalidates '(loop-info variable-liveness reaching-defs alias-sets))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-132a5-mir-loop-unswitch-bce "MIR SSA Loop Unswitching and Bounds Check Elimination" 'middle 2
      (lambda (mir) (mir-ssa-loop-unswitch-bce-optimize mir)) 'mir-ssa 'L_mir_ssa 'L_mir_ssa '(pass-132-mir-ssa) #f
      (list ':requires '(cfg-dominators loop-info)
            ':invalidates '(cfg-dominators loop-info variable-liveness))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-132a3-mir-adce "MIR SSA Aggressive Dead Code Elimination" 'middle 2
      (lambda (mir) (mir-ssa-adce-optimize mir)) 'mir-ssa 'L_mir_ssa 'L_mir_ssa '(pass-132-mir-ssa) #f
      (list ':preserves '(cfg-dominators loop-info)
            ':invalidates '(variable-liveness reaching-defs alias-sets))))
  (register-pass!
    (make-pass-descriptor 'pass-132b-lower-mir-to-mach "Lower MIR SSA to Physical Machine LIR" 'middle 0
      (lambda (mir) (lower-mir-ssa-to-mach-lir mir)) 'mach-lir 'L_mir_ssa 'L_lir_mach '(pass-132-mir-ssa) #t))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-132-c99-mem2reg "C99 LIR mem2reg Scalar Promotion" 'c99-opt 2
      (lambda (lir) (c99-lir-mem2reg-optimize lir)) #f 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':requires '(cfg-dominators alias-sets)
            ':preserves '(cfg-dominators)
            ':invalidates '(variable-liveness alias-sets))))
  ;; C99 Frontend Modular Lowering Passes (Issue #967)
  (register-pass!
    (make-pass-descriptor 'pass-c99-lower-mir "C99 MIR Control-Flow & Scalar/Lvalue Lowering" 'c99-fe 0
      (lambda (ir) (c99-lower-mir-pass-run ir)) 'mir-ssa 'L_lir_core 'L_mir_ssa '() #f))
  (register-pass!
    (make-pass-descriptor 'pass-c99-lower-abi "C99 System V AMD64 Aggregate & Variadic ABI Lowering" 'c99-fe 0
      (lambda (ir) (c99-lower-abi-pass-run ir)) 'core-lir 'L_mir_ssa 'L_lir_core '(pass-c99-lower-mir) #f))
  (register-pass!
    (make-pass-descriptor 'pass-c99-lower-inline-asm "C99 AT&T to Intel Inline Asm Normalization" 'c99-fe 0
      (lambda (ir) (c99-lower-inline-asm-pass-run ir)) 'core-lir 'L_lir_core 'L_lir_core '(pass-c99-lower-abi) #f))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-128-lir-branch-fusion "LIR Branch Fusion" 'middle 2
      (lambda (lir) (lir-fuse-branches lir)) #f 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':requires '(variable-liveness)
            ':invalidates '(cfg-dominators variable-liveness))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-133-lir-peephole "LIR Peephole Optimization" 'middle 1
      (lambda (lir) (lir-peephole-optimize lir)) 'core-lir 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':preserves '(cfg-dominators)
            ':invalidates '(variable-liveness alias-sets))))
  ;; Decomposed Single-Responsibility Sub-Passes of Pass 133 (Issue #973)
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-133a-lir-const-fold "LIR Constant Folding and Strength Reduction" 'lir-subpass 1
      (lambda (lir) (lir-pass-133a-const-fold lir)) 'core-lir 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':preserves '(cfg-dominators loop-info)
            ':invalidates '(variable-liveness alias-sets))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-133b-lir-window-peephole "LIR Peephole Instruction Window Optimization" 'lir-subpass 1
      (lambda (lir) (lir-pass-133b-window-peephole lir)) 'core-lir 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':preserves '(cfg-dominators loop-info)
            ':invalidates '(variable-liveness))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-133c-lir-ext-fold "LIR Redundant Extension Elimination" 'lir-subpass 1
      (lambda (lir) (lir-pass-133c-ext-fold lir)) 'core-lir 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':preserves '(cfg-dominators loop-info)
            ':invalidates '(variable-liveness))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-133d-lir-stack-forward "LIR Intra-Block Stack Load-Store Forwarding" 'lir-subpass 1
      (lambda (lir) (lir-pass-133d-stack-forward lir)) 'core-lir 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':requires '(alias-sets)
            ':preserves '(cfg-dominators loop-info)
            ':invalidates '(variable-liveness))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-133e-lir-dse "LIR CFG-Wide Dead Stack Store Elimination and Compaction" 'lir-subpass 1
      (lambda (lir) (lir-pass-133e-dse lir)) 'core-lir 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':requires '(variable-liveness alias-sets)
            ':preserves '(cfg-dominators loop-info)
            ':invalidates '(variable-liveness alias-sets))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-133f-lir-linear-scan "LIR Linear-Scan Stack-Slot Register Allocator" 'lir-subpass 2
      (lambda (lir) (lir-pass-133f-linear-scan lir)) 'core-lir 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':requires '(variable-liveness)
            ':preserves '(cfg-dominators loop-info)
            ':invalidates '(variable-liveness))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-133g-lir-reg-coalesce "LIR Register Copy Propagation and Slot Compaction" 'lir-subpass 2
      (lambda (lir) (lir-pass-133g-reg-coalesce lir)) 'core-lir 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':preserves '(cfg-dominators loop-info)
            ':invalidates '(variable-liveness))))
  ;; C99 -O2 Post-Inline / EBB / Stack-Slot Optimization Passes (Issue #1020)
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-133h-c99-local-addr-fold "C99 LIR Local Stack Address Deref Folding" 'c99-opt 2
      (lambda (lir) (lir-fold-local-stack-addr-derefs lir)) 'core-lir 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':invalidates '(variable-liveness alias-sets))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-133i-c99-static-inline "C99 LIR Intra-TU Static Function Inlining" 'c99-opt 2
      (lambda (lir) (lir-inline-static-c99-functions lir)) 'core-lir 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':invalidates '(cfg-dominators loop-info variable-liveness reaching-defs alias-sets))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-133j-c99-diamond-slot-joins "C99 LIR Diamond Stack-Slot Join Elimination" 'c99-opt 2
      (lambda (lir) (lir-elim-diamond-slot-joins lir)) 'core-lir 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':requires '(cfg-dominators)
            ':invalidates '(cfg-dominators loop-info variable-liveness reaching-defs alias-sets))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-133k-c99-ebb-heap-cse "C99 LIR EBB Heap Load CSE" 'c99-opt 2
      (lambda (lir) (lir-ebb-heap-cse lir)) 'core-lir 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':requires '(alias-sets)
            ':preserves '(cfg-dominators)
            ':invalidates '(variable-liveness))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-133l-c99-stack-slot-coloring "C99 LIR Global Stack-Slot Coloring" 'c99-opt 2
      (lambda (lir) (lir-color-stack-slots-in-ir lir)) 'core-lir 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':requires '(variable-liveness)
            ':preserves '(cfg-dominators)
            ':invalidates '(variable-liveness alias-sets))))
  (register-pass!
    (make-pass-descriptor-with-opts 'pass-133m-c99-stack-slot-forward "C99 LIR Post-Coloring Stack-Slot Forwarding" 'c99-opt 2
      (lambda (lir) (lir-forward-stack-slots-in-ir lir)) 'core-lir 'L_lir_core 'L_lir_core '(pass-130-lir) #f
      (list ':preserves '(cfg-dominators)
            ':invalidates '(variable-liveness alias-sets))))
  ;; Execute external pluggable pass initialization hooks (e.g. Synapse Reduction Safepoints)
  (let loop ((hooks (car *pass-registry-init-hooks*)))
    (if (not (null? hooks))
        (begin
          ((car hooks))
          (loop (cdr hooks)))))
  (init-default-pipeline-registry!)
  #t)

(define (run-registered-pass id ast)
  (if (null? (car *pass-registry*))
      (init-default-pass-registry!))
  (if (null? (car *analysis-property-registry*))
      (init-default-analysis-properties!))
  (if (memq id (pipeline-disabled-passes))
      ast
      (let ((desc (lookup-pass id)))
        (if (not desc)
            (error "run-registered-pass: unknown pass id" id)
            (run-single-pass desc ast #f #f)))))

(define (run-c99-o2-fixpoint-pipeline lir)
  (let* ((post-ebb-cleanup
          (lambda (cur base)
            (if (eq? cur base)
                base
                (let* ((c1 (run-registered-pass 'pass-133c-lir-ext-fold cur))
                       (c2 (run-registered-pass 'pass-133g-lir-reg-coalesce c1)))
                  (if (memq 'pass-133e-lir-dse (pipeline-disabled-passes))
                      c2
                      (lir-eliminate-dead-stack-stores-in-ir c2))))))
         (pre-fold (run-registered-pass 'pass-133h-c99-local-addr-fold lir))
         (inlined-raw (run-registered-pass 'pass-133i-c99-static-inline pre-fold))
         (inlined (run-registered-pass 'pass-133h-c99-local-addr-fold inlined-raw))
         (opt0 (run-lir-core-fixpoint-pipeline inlined #t))
         (opt-diam (run-registered-pass 'pass-133j-c99-diamond-slot-joins opt0))
         (opt-ebb (run-registered-pass 'pass-133k-c99-ebb-heap-cse opt-diam))
         (opt-lir (post-ebb-cleanup opt-ebb opt0))
         (colored (run-registered-pass 'pass-133l-c99-stack-slot-coloring opt-lir))
         (fwd (run-registered-pass 'pass-133m-c99-stack-slot-forward colored))
         (post-diam (run-registered-pass 'pass-133j-c99-diamond-slot-joins fwd))
         (post1 (run-registered-pass 'pass-133k-c99-ebb-heap-cse post-diam)))
    (post-ebb-cleanup post1 colored)))

;;; -----------------------------------------------------------------------
;;; 10. Rule-level Auto-Bisect (Delta Debugging) Engine (DSN-33-01 T6.2)
;;; -----------------------------------------------------------------------

(define (picopass-split-list lst k)
  (let loop ((rem lst) (i k) (acc '()))
    (if (or (null? rem) (<= i 0))
        (cons (reverse acc) rem)
        (loop (cdr rem) (- i 1) (cons (car rem) acc)))))

(define (auto-bisect-picopasses candidate-rules test-fn)
  (let* ((rule-ids (map (lambda (r) (if (rule-descriptor? r) (rule-name r) r)) candidate-rules))
         (saved-disabled (disabled-picopasses)))
    (dynamic-wind
      (lambda () (reset-disabled-picopasses!))
      (lambda ()
        ;; Step 1: Does the bug reproduce when all candidate rules are enabled?
        (if (test-fn)
            #f ; Bug is not reproduced (test-fn passed)
            ;; Step 2: Does the bug disappear when ALL candidate rules are disabled?
            (let ((passes-when-all-disabled?
                   (with-disabled-picopasses rule-ids test-fn)))
              (if (not passes-when-all-disabled?)
                  'cannot-isolate-all-disabled-still-fails
                  ;; Step 3: Delta debugging recursive bisection
                  (let bisect ((rules rule-ids))
                    (cond
                      ((null? rules) #f)
                      ((= (length rules) 1)
                       (car rules)) ; Isolated single culprit rule!
                      (else
                       (let* ((mid (quotient (length rules) 2))
                              (split (picopass-split-list rules mid))
                              (r1 (car split))
                              (r2 (cdr split)))
                         ;; Test if failure persists without r1
                         (let ((fails-without-r1?
                                (not (with-disabled-picopasses r1 test-fn))))
                           (if fails-without-r1?
                               (bisect r2)
                               ;; Otherwise test if failure persists without r2
                               (let ((fails-without-r2?
                                      (not (with-disabled-picopasses r2 test-fn))))
                                 (if fails-without-r2?
                                     (bisect r1)
                                     ;; Both subsets needed -> interaction bug
                                     (list 'interaction r1 r2)))))))))))))
      (lambda ()
        (set-car! *disabled-picopasses* saved-disabled)))))
