;;; =======================================================================
;;; ULisp Fast Bytecode VM: R7RS Scheme -> Verified Bytecode Compiler
;;; Conforms to DSN-33-43 §9.3, Phase I5-2 & Issue #1014
;;; Pure ULisp R7RS Scheme (Zero Gauche Dependencies)
;;; =======================================================================

;; Compiler state for one lambda / top-level proto:
;; #(name code-vec-box pc-box consts-rev-box next-const-box arity rest? next-slot-box max-slot-box)
(define (%vm-make-cstate name arity rest? init-slots)
  (let ((v (make-vector 9 #f)))
    (vector-set! v 0 name)
    (vector-set! v 1 (cons (make-vector 64 0) '()))
    (vector-set! v 2 (cons 0 '()))
    (vector-set! v 3 (cons '() '()))
    (vector-set! v 4 (cons 0 '()))
    (vector-set! v 5 arity)
    (vector-set! v 6 (if rest? #t #f))
    (vector-set! v 7 (cons init-slots '()))
    (vector-set! v 8 (cons init-slots '()))
    v))

(define (%vm-cstate-emit! cs val)
  (let* ((vec-box (vector-ref cs 1))
         (pc-box (vector-ref cs 2))
         (vec (car vec-box))
         (pc (car pc-box))
         (cap (vector-length vec))
         (target-vec
          (if (< pc cap)
              vec
              (let* ((new-cap (* cap 2))
                     (new-vec (make-vector new-cap 0)))
                (let loop ((i 0))
                  (if (< i cap)
                      (begin
                        (vector-set! new-vec i (vector-ref vec i))
                        (loop (+ i 1)))))
                (set-car! vec-box new-vec)
                new-vec))))
    (vector-set! target-vec pc val)
    (set-car! pc-box (+ pc 1))
    pc))

(define (%vm-cstate-pc cs)
  (car (vector-ref cs 2)))

(define (%vm-cstate-patch! cs idx val)
  (vector-set! (car (vector-ref cs 1)) idx val))

(define (%vm-cstate-add-const! cs val)
  (let* ((rev-box (vector-ref cs 3))
         (cnt-box (vector-ref cs 4))
         (idx (car cnt-box)))
    (set-car! rev-box (cons val (car rev-box)))
    (set-car! cnt-box (+ idx 1))
    idx))

(define (%vm-cstate-alloc-slot! cs)
  (let* ((sbox (vector-ref cs 7))
         (mbox (vector-ref cs 8))
         (s (car sbox))
         (next (+ s 1)))
    (set-car! sbox next)
    (if (> next (car mbox))
        (set-car! mbox next))
    s))

(define (%vm-cstate-slot-mark cs)
  (car (vector-ref cs 7)))

(define (%vm-cstate-restore-slot! cs mark)
  (set-car! (vector-ref cs 7) mark))

(define (%vm-cstate-finish proto-name cs)
  (let* ((raw-vec (car (vector-ref cs 1)))
         (pc (car (vector-ref cs 2)))
         (code-vec (make-vector (if (> pc 0) pc 1) *vm-op-halt*))
         (consts-list (reverse (car (vector-ref cs 3))))
         (consts-vec (list->vector consts-list))
         (arity (vector-ref cs 5))
         (rest? (vector-ref cs 6))
         (num-locals (car (vector-ref cs 8))))
    (let loop ((i 0))
      (if (< i pc)
          (begin
            (vector-set! code-vec i (vector-ref raw-vec i))
            (loop (+ i 1)))))
    (vm-make-proto proto-name code-vec consts-vec arity rest? num-locals 64)))

;; Lexical lookup: lex is list of frame-alists ((sym . slot) ...)
;; Returns (depth . slot) or #f
(define (%vm-lex-lookup sym lex)
  (let loop ((frames lex) (depth 0))
    (if (null? frames)
        #f
        (let ((cell (assq sym (car frames))))
          (if cell
              (cons depth (cdr cell))
              (loop (cdr frames) (+ depth 1)))))))

(define (%vm-emit-lref! cs depth slot)
  (if (= depth 0)
      (begin
        (%vm-cstate-emit! cs *vm-op-lref0*)
        (%vm-cstate-emit! cs slot))
      (begin
        (%vm-cstate-emit! cs *vm-op-lref*)
        (%vm-cstate-emit! cs depth)
        (%vm-cstate-emit! cs slot))))

(define (%vm-emit-lset! cs depth slot)
  (if (= depth 0)
      (begin
        (%vm-cstate-emit! cs *vm-op-lset0*)
        (%vm-cstate-emit! cs slot))
      (begin
        (%vm-cstate-emit! cs *vm-op-lset*)
        (%vm-cstate-emit! cs depth)
        (%vm-cstate-emit! cs slot))))

(define (%vm-emit-const! cs val)
  (let ((ci (%vm-cstate-add-const! cs val)))
    (%vm-cstate-emit! cs *vm-op-const*)
    (%vm-cstate-emit! cs ci)))

(define %vm-gensym-box (cons 0 '()))
(define (%vm-gensym prefix)
  (let ((n (car %vm-gensym-box)))
    (set-car! %vm-gensym-box (+ n 1))
    (string->symbol (string-append prefix (number->string n)))))

;; -----------------------------------------------------------------------
;; Formal Parameter Parsing & Body Internal-Define Normalization
;; -----------------------------------------------------------------------
(define (%vm-parse-formals formals)
  ;; Returns (list fixed-list rest-sym-or-#f)
  (let loop ((fs formals) (acc '()))
    (cond
      ((null? fs) (list (reverse acc) #f))
      ((symbol? fs) (list (reverse acc) fs))
      ((pair? fs) (loop (cdr fs) (cons (car fs) acc)))
      (else (error "ulisp-vm: invalid lambda formals" formals)))))

(define (%vm-flatten-leading-begins exprs)
  (let loop ((xs exprs) (acc '()))
    (if (null? xs)
        (reverse acc)
        (let ((e (car xs)))
          (if (and (pair? e) (eq? (car e) 'begin))
              (loop (append (cdr e) (cdr xs)) acc)
              (loop (cdr xs) (cons e acc)))))))

(define (%vm-normalize-body exprs glob-env)
  ;; Expand leading macros if needed & convert leading define forms into letrec*
  (let loop ((xs (%vm-flatten-leading-begins exprs)) (defs '()))
    (if (null? xs)
        (if (null? defs)
            (list '(if #f #f))
            (list (list 'letrec* (reverse defs) '(if #f #f))))
        (let ((head-form (car xs)))
          (cond
            ((and (pair? head-form) (eq? (car head-form) 'cond-expand))
             (let ((matched (%eval-expand-cond-expand (cdr head-form))))
               (loop (append (%vm-flatten-leading-begins matched) (cdr xs)) defs)))
            ((and (pair? head-form) (eq? (car head-form) 'define))
             (let ((tgt (cadr head-form)))
               (cond
                 ((symbol? tgt)
                  (loop (cdr xs) (cons (list tgt (caddr head-form)) defs)))
                 ((pair? tgt)
                  (let ((fname (car tgt))
                        (fformals (cdr tgt))
                        (fbody (cddr head-form)))
                    (loop (cdr xs)
                          (cons (list fname (cons 'lambda (cons fformals fbody))) defs))))
                 (else
                  (error "ulisp-vm: malformed internal define" head-form)))))
            ((and (pair? head-form)
                  (symbol? (car head-form))
                  glob-env
                  (%r7rs-env-find-macro glob-env (car head-form)))
             (let* ((tr (%r7rs-env-find-macro glob-env (car head-form)))
                    (expanded (tr head-form)))
               (loop (cons expanded (cdr xs)) defs)))
            (else
             (if (null? defs)
                 xs
                 (list (cons 'letrec* (cons (reverse defs) xs))))))))))

;; -----------------------------------------------------------------------
;; Quasiquote / Derived Syntax Desugaring Helpers
;; -----------------------------------------------------------------------
(define (%vm-desugar-qq expr depth)
  (cond
    ((pair? expr)
     (let ((h (car expr)))
       (cond
         ((and (= depth 0) (eq? h 'unquote) (pair? (cdr expr)) (null? (cddr expr)))
          (cadr expr))
         ((and (eq? h 'unquote) (pair? (cdr expr)) (null? (cddr expr)))
          (list 'list (list 'quote 'unquote) (%vm-desugar-qq (cadr expr) (- depth 1))))
         ((and (eq? h 'quasiquote) (pair? (cdr expr)) (null? (cddr expr)))
          (list 'list (list 'quote 'quasiquote) (%vm-desugar-qq (cadr expr) (+ depth 1))))
         ((and (= depth 0)
               (pair? h)
               (eq? (car h) 'unquote-splicing)
               (pair? (cdr h))
               (null? (cddr h)))
          (list 'append (cadr h) (%vm-desugar-qq (cdr expr) depth)))
         (else
          (list 'cons (%vm-desugar-qq h depth) (%vm-desugar-qq (cdr expr) depth))))))
    ((vector? expr)
     (list 'list->vector (%vm-desugar-qq (vector->list expr) depth)))
    (else
     (list 'quote expr))))

(define (%vm-desugar-cond clauses)
  (if (null? clauses)
      '(if #f #f)
      (let* ((c (car clauses))
             (rest (cdr clauses))
             (test (car c)))
        (cond
          ((eq? test 'else)
           (if (null? (cdr c)) '(if #f #f) (cons 'begin (cdr c))))
          ((null? (cdr c))
           (list 'or test (%vm-desugar-cond rest)))
          ((and (pair? (cdr c)) (eq? (cadr c) '=>) (pair? (cddr c)))
           (let ((tmp (%vm-gensym "%cond")))
             (list 'let (list (list tmp test))
                   (list 'if tmp (list (caddr c) tmp) (%vm-desugar-cond rest)))))
          (else
           (list 'if test (cons 'begin (cdr c)) (%vm-desugar-cond rest)))))))

(define (%vm-desugar-case key-expr clauses)
  (let ((kvar (%vm-gensym "%case")))
    (define (build cs)
      (if (null? cs)
          '(if #f #f)
          (let* ((c (car cs))
                 (rest (cdr cs))
                 (datums (car c))
                 (body (cdr c)))
            (cond
              ((eq? datums 'else)
               (if (and (pair? body) (eq? (car body) '=>) (pair? (cdr body)))
                   (list (cadr body) kvar)
                   (cons 'begin body)))
              (else
               (let ((test-expr (list 'memv kvar (list 'quote datums))))
                 (if (and (pair? body) (eq? (car body) '=>) (pair? (cdr body)))
                     (let ((hit (%vm-gensym "%casehit")))
                       (list 'let (list (list hit test-expr))
                             (list 'if hit (list (cadr body) kvar) (build rest))))
                     (list 'if test-expr (cons 'begin body) (build rest)))))))))
    (list 'let (list (list kvar key-expr)) (build clauses))))

(define (%vm-desugar-do specs test-clause cmds)
  (let* ((loop-var (%vm-gensym "%do"))
         (vars (map (lambda (s) (car s)) specs))
         (inits (map (lambda (s) (cadr s)) specs))
         (steps (map (lambda (s) (if (null? (cddr s)) (car s) (caddr s))) specs))
         (stop-test (car test-clause))
         (stop-exprs (cdr test-clause))
         (done-form (if (null? stop-exprs) '(if #f #f) (cons 'begin stop-exprs)))
         (next-call (cons loop-var steps))
         (step-form (if (null? cmds) next-call (cons 'begin (append cmds (list next-call)))))
         (bindings (let loop ((vs vars) (is inits) (acc '()))
                     (if (null? vs) (reverse acc)
                         (loop (cdr vs) (cdr is) (cons (list (car vs) (car is)) acc))))))
    (list 'let loop-var bindings (list 'if stop-test done-form step-form))))

(define (%vm-desugar-guard spec body)
  (let ((var (car spec))
        (clauses (cdr spec))
        (kvar (%vm-gensym "%guardk"))
        (exnvar (%vm-gensym "%guarde")))
    (list 'call-with-current-continuation
          (list 'lambda (list kvar)
                (list 'with-exception-handler
                      (list 'lambda (list exnvar)
                            (list kvar
                                  (list 'let (list (list var exnvar))
                                        (cons 'cond
                                              (let ((has-else? (let chk ((cs clauses))
                                                                 (and (pair? cs)
                                                                      (or (eq? (caar cs) 'else)
                                                                          (chk (cdr cs)))))))
                                                (if has-else?
                                                    clauses
                                                    (append clauses
                                                            (list (list 'else (list 'raise-continuable exnvar))))))))))
                      (cons 'lambda (cons '() body)))))))

(define (%vm-desugar-parameterize bindings body)
  (let loop ((bs bindings) (pvars '()) (pexprs '()) (newexprs '()) (oldvars '()))
    (if (pair? bs)
        (let ((b (car bs))
              (pv (%vm-gensym "%param"))
              (ov (%vm-gensym "%oldv")))
          (loop (cdr bs)
                (cons pv pvars)
                (cons (car b) pexprs)
                (cons (cadr b) newexprs)
                (cons ov oldvars)))
        (let* ((rpvars (reverse pvars))
               (rpexprs (reverse pexprs))
               (rnew (reverse newexprs))
               (rold (reverse oldvars))
               (param-binds (let mk ((ps rpvars) (es rpexprs) (acc '()))
                              (if (null? ps) (reverse acc)
                                  (mk (cdr ps) (cdr es) (cons (list (car ps) (car es)) acc)))))
               (old-binds (let mk ((os rold) (ps rpvars) (acc '()))
                            (if (null? os) (reverse acc)
                                (mk (cdr os) (cdr ps) (cons (list (car os) (list (car ps))) acc)))))
               (set-new (let mk ((ps rpvars) (ns rnew) (acc '()))
                          (if (null? ps) (reverse acc)
                              (mk (cdr ps) (cdr ns) (cons (list (car ps) (car ns)) acc)))))
               (restore-old (let mk ((ps rpvars) (os rold) (acc '()))
                              (if (null? ps) (reverse acc)
                                  (mk (cdr ps) (cdr os) (cons (list (car ps) (car os)) acc))))))
          (list 'let param-binds
                (list 'let old-binds
                      (list 'dynamic-wind
                            (cons 'lambda (cons '() (if (null? set-new) '((if #f #f)) set-new)))
                            (cons 'lambda (cons '() body))
                            (cons 'lambda (cons '() (if (null? restore-old) '((if #f #f)) restore-old))))))))))

(define (%vm-desugar-record-type form)
  ;; (define-record-type <type> (<ctor> args...) <pred> (<field> <acc> [<mut>]) ...)
  (let* ((type-name (cadr form))
         (ctor-spec (caddr form))
         (ctor-name (car ctor-spec))
         (ctor-args (cdr ctor-spec))
         (pred-name (cadddr form))
         (field-specs (cddddr form))
         (rtd-var (%vm-gensym "%rtd"))
         (rtd-def (list 'define rtd-var (list 'cons ''%ulisp-record-rtd (list 'quote type-name))))
         (num-fields (length field-specs))
         ;; Build constructor body
         (vec-var (%vm-gensym "%rvec"))
         (ctor-sets
           (let loop ((fs field-specs) (idx 1) (acc '()))
             (if (null? fs)
                 (reverse acc)
                 (let* ((fname (caar fs))
                        (present? (memq fname ctor-args))
                        (val-expr (if present? fname '(if #f #f))))
                   (loop (cdr fs)
                         (+ idx 1)
                         (cons (list 'vector-set! vec-var idx val-expr) acc))))))
         (ctor-def
           (list 'define (cons ctor-name ctor-args)
                 (list 'let (list (list vec-var (list 'make-vector (+ num-fields 1) '(if #f #f))))
                       (cons 'begin
                             (cons (list 'vector-set! vec-var 0 rtd-var)
                                   (append ctor-sets (list vec-var)))))))
         (pred-var (%vm-gensym "%obj"))
         (pred-def
           (list 'define (list pred-name pred-var)
                 (list 'and
                       (list 'vector? pred-var)
                       (list '= (list 'vector-length pred-var) (+ num-fields 1))
                       (list 'eq? (list 'vector-ref pred-var 0) rtd-var))))
         (field-defs
           (let loop ((fs field-specs) (idx 1) (acc '()))
             (if (null? fs)
                 (reverse acc)
                 (let* ((spec (car fs))
                        (acc-name (cadr spec))
                        (mut-name (if (pair? (cddr spec)) (caddr spec) #f))
                        (rv (%vm-gensym "%r"))
                        (vv (%vm-gensym "%v"))
                        (acc-def (list 'define (list acc-name rv)
                                       (list 'if
                                             (list 'and
                                                   (list 'vector? rv)
                                                   (list '= (list 'vector-length rv) (+ num-fields 1))
                                                   (list 'eq? (list 'vector-ref rv 0) rtd-var))
                                             (list 'vector-ref rv idx)
                                             (list 'error "record-accessor: expected record instance of type (CWE-843)"
                                                   (list 'quote type-name)))))
                        (acc2 (cons acc-def acc)))
                   (loop (cdr fs)
                         (+ idx 1)
                         (if mut-name
                             (cons (list 'define (list mut-name rv vv)
                                         (list 'if
                                               (list 'and
                                                     (list 'vector? rv)
                                                     (list '= (list 'vector-length rv) (+ num-fields 1))
                                                     (list 'eq? (list 'vector-ref rv 0) rtd-var))
                                               (list 'vector-set! rv idx vv)
                                               (list 'error "record-modifier: expected record instance of type (CWE-843)"
                                                     (list 'quote type-name))))
                                   acc2)
                             acc2)))))))
    (cons 'begin (cons rtd-def (cons ctor-def (cons pred-def field-defs))))))

(define (%vm-desugar-case-lambda clauses)
  (let ((args-var (%vm-gensym "%clargs"))
        (argc-var (%vm-gensym "%cln")))
    (define (clause-match-expr formals)
      (let* ((parsed (%vm-parse-formals formals))
             (fixed (car parsed))
             (rest (cadr parsed))
             (n (length fixed)))
        (if rest
            (list '>= argc-var n)
            (list '= argc-var n))))
    (define (clause-body-expr formals body)
      (list 'apply (cons 'lambda (cons formals body)) args-var))
    (define (build-cond cs)
      (if (null? cs)
          (list 'error "case-lambda: no matching clause" args-var)
          (let* ((c (car cs))
                 (formals (car c))
                 (body (cdr c)))
            (list 'if (clause-match-expr formals)
                  (clause-body-expr formals body)
                  (build-cond (cdr cs))))))
    (list 'lambda args-var
          (list 'let (list (list argc-var (list 'length args-var)))
                (build-cond clauses)))))

;; -----------------------------------------------------------------------
;; Expression Bytecode Emission
;; -----------------------------------------------------------------------
(define (%vm-compile-seq cs exprs lex tail? glob-env)
  (if (null? exprs)
      (%vm-emit-const! cs (if #f #f))
      (let loop ((es exprs))
        (if (null? (cdr es))
            (%vm-compile-expr cs (car es) lex tail? glob-env)
            (begin
              (%vm-compile-expr cs (car es) lex #f glob-env)
              (%vm-cstate-emit! cs *vm-op-pop*)
              (loop (cdr es)))))))

(define (%vm-specialized-op sym argc lex glob-env)
  (if (or (%vm-lex-lookup sym lex)
          (and glob-env (%r7rs-env-find-macro glob-env sym)))
      #f
      (cond
        ((= argc 1)
         (cond
           ((eq? sym 'car) *vm-op-car*)
           ((eq? sym 'cdr) *vm-op-cdr*)
           ((eq? sym 'null?) *vm-op-nullp*)
           ((eq? sym 'pair?) *vm-op-pairp*)
           ((eq? sym 'not) *vm-op-not*)
           (else #f)))
        ((= argc 2)
         (cond
           ((eq? sym '+) *vm-op-add2*)
           ((eq? sym '-) *vm-op-sub2*)
           ((eq? sym '*) *vm-op-mul2*)
           ((eq? sym '<) *vm-op-lt2*)
           ((eq? sym '<=) *vm-op-le2*)
           ((eq? sym '>) *vm-op-gt2*)
           ((eq? sym '>=) *vm-op-ge2*)
           ((eq? sym '=) *vm-op-num-eq2*)
           ((eq? sym 'cons) *vm-op-cons*)
           ((eq? sym 'eq?) *vm-op-eqp*)
           (else #f)))
        (else #f))))

(define *vm-tier1-safe-prims*
  '(+ - * / quotient modulo remainder abs min max
    = < <= > >= zero? not null? pair? number? integer? exact? exact-integer?
    boolean? char? string? symbol? vector?
    car cdr caar cadr cdar cddr
    eq? eqv? equal?
    vector-ref vector-length string-ref string-length
    char->integer integer->char
    bitwise-and bitwise-ior bitwise-xor bitwise-not arithmetic-shift
    fx+ fx- fx*))

(define (%vm-tier1-expr-list? exprs bound-vars self-name)
  (let loop ((es exprs))
    (cond
      ((null? es) #t)
      ((not (pair? es)) #f)
      ((%vm-tier1-self-contained-expr? (car es) bound-vars self-name)
       (loop (cdr es)))
      (else #f))))

(define (%vm-tier1-self-contained-expr? expr bound-vars self-name)
  (cond
    ((or (number? expr) (boolean? expr) (char? expr) (string? expr) (null? expr))
     #t)
    ((symbol? expr)
     (if (memq expr bound-vars) #t #f))
    ((not (pair? expr))
     #f)
    (else
     (let ((head (car expr)))
       (cond
         ((eq? head 'quote)
          (and (pair? (cdr expr)) (null? (cddr expr))))
         ((eq? head 'if)
          (and (pair? (cdr expr))
               (pair? (cddr expr))
               (%vm-tier1-self-contained-expr? (cadr expr) bound-vars self-name)
               (%vm-tier1-self-contained-expr? (caddr expr) bound-vars self-name)
               (or (null? (cdddr expr))
                   (and (pair? (cdddr expr))
                        (null? (cddddr expr))
                        (%vm-tier1-self-contained-expr? (cadddr expr) bound-vars self-name)))))
         ((memq head '(begin and or))
          (%vm-tier1-expr-list? (cdr expr) bound-vars self-name))
         ((memq head '(when unless))
          (and (pair? (cdr expr))
               (%vm-tier1-self-contained-expr? (cadr expr) bound-vars self-name)
               (%vm-tier1-expr-list? (cddr expr) bound-vars self-name)))
         ((eq? head 'cond)
          (let loop ((cs (cdr expr)))
            (cond
              ((null? cs) #t)
              ((not (pair? cs)) #f)
              (else
               (let ((cl (car cs)))
                 (cond
                   ((not (pair? cl)) #f)
                   ((and (pair? (cdr cl)) (eq? (cadr cl) '=>)) #f)
                   ((eq? (car cl) 'else)
                    (and (null? (cdr cs))
                         (%vm-tier1-expr-list? (cdr cl) bound-vars self-name)))
                   (else
                    (and (%vm-tier1-self-contained-expr? (car cl) bound-vars self-name)
                         (%vm-tier1-expr-list? (cdr cl) bound-vars self-name)
                         (loop (cdr cs))))))))))
         ((eq? head 'case)
          (and (pair? (cdr expr))
               (%vm-tier1-self-contained-expr? (cadr expr) bound-vars self-name)
               (let loop ((cs (cddr expr)))
                 (cond
                   ((null? cs) #t)
                   ((not (pair? cs)) #f)
                   (else
                    (let ((cl (car cs)))
                      (cond
                        ((not (pair? cl)) #f)
                        ((and (pair? (cdr cl)) (eq? (cadr cl) '=>)) #f)
                        ((eq? (car cl) 'else)
                         (and (null? (cdr cs))
                              (%vm-tier1-expr-list? (cdr cl) bound-vars self-name)))
                        (else
                         (and (%vm-tier1-expr-list? (cdr cl) bound-vars self-name)
                              (loop (cdr cs)))))))))))
         ((eq? head 'let)
          (if (and (pair? (cdr expr))
                   (list? (cadr expr))
                   (pair? (cddr expr)))
              (let loop ((bs (cadr expr)) (bvars bound-vars))
                (if (null? bs)
                    (%vm-tier1-expr-list? (cddr expr) bvars self-name)
                    (let ((b (car bs)))
                      (if (and (pair? b)
                               (symbol? (car b))
                               (pair? (cdr b))
                               (null? (cddr b))
                               (%vm-tier1-self-contained-expr? (cadr b) bound-vars self-name))
                          (loop (cdr bs) (cons (car b) bvars))
                          #f))))
              #f))
         ((eq? head 'let*)
          (if (and (pair? (cdr expr))
                   (list? (cadr expr))
                   (pair? (cddr expr)))
              (let loop ((bs (cadr expr)) (bvars bound-vars))
                (if (null? bs)
                    (%vm-tier1-expr-list? (cddr expr) bvars self-name)
                    (let ((b (car bs)))
                      (if (and (pair? b)
                               (symbol? (car b))
                               (pair? (cdr b))
                               (null? (cddr b))
                               (%vm-tier1-self-contained-expr? (cadr b) bvars self-name))
                          (loop (cdr bs) (cons (car b) bvars))
                          #f))))
              #f))
         ((memq head '(set! define lambda case-lambda letrec letrec* let-values let*-values
                       define-values do call/cc call-with-current-continuation
                       dynamic-wind guard raise with-exception-handler delay force
                       values call-with-values eval apply))
          #f)
         ((and (symbol? head)
               (not (memq head bound-vars))
               (or (eq? head self-name) (memq head *vm-tier1-safe-prims*)))
          (%vm-tier1-expr-list? (cdr expr) bound-vars self-name))
         (else #f))))))

(define *vm-active-loops* (cons '() '()))

(define (%vm-expr-mentions? sym expr)
  (cond
    ((eq? expr sym) #t)
    ((pair? expr)
     (if (eq? (car expr) 'quote)
         #f
         (or (%vm-expr-mentions? sym (car expr))
             (%vm-expr-mentions? sym (cdr expr)))))
    (else #f)))

(define (%vm-expr-list-mentions? sym lst)
  (if (null? lst)
      #f
      (or (%vm-expr-mentions? sym (car lst))
          (%vm-expr-list-mentions? sym (cdr lst)))))

(define (%vm-expr-has-closure-form? expr)
  (if (pair? expr)
      (let ((h (car expr)))
        (cond
          ((eq? h 'quote) #f)
          ((memq h '(lambda case-lambda letrec letrec* delay delay-force
                     guard parameterize do define define-values
                     let-values let*-values call/cc call-with-current-continuation))
           #t)
          ((and (eq? h 'let) (pair? (cdr expr)) (symbol? (cadr expr)))
           #t)
          (else
           (or (%vm-expr-has-closure-form? h)
               (%vm-expr-has-closure-form? (cdr expr))))))
      #f))

(define (%vm-expr-list-has-closure-form? lst)
  (if (null? lst)
      #f
      (or (%vm-expr-has-closure-form? (car lst))
          (%vm-expr-list-has-closure-form? (cdr lst)))))

(define (%vm-expr-has-closure-or-macro? expr glob-env)
  (if (pair? expr)
      (let ((h (car expr)))
        (cond
          ((eq? h 'quote) #f)
          ((memq h '(lambda case-lambda letrec letrec* delay delay-force
                     guard parameterize do define define-values
                     let-values let*-values cond-expand
                     call/cc call-with-current-continuation))
           #t)
          ((and (eq? h 'let) (pair? (cdr expr)) (symbol? (cadr expr)))
           #t)
          ((and (symbol? h) glob-env (%r7rs-env-find-macro glob-env h))
           #t)
          (else
           (or (%vm-expr-has-closure-or-macro? h glob-env)
               (%vm-expr-has-closure-or-macro? (cdr expr) glob-env)))))
      #f))

(define (%vm-expr-list-has-closure-or-macro? lst glob-env)
  (if (null? lst)
      #f
      (or (%vm-expr-has-closure-or-macro? (car lst) glob-env)
          (%vm-expr-list-has-closure-or-macro? (cdr lst) glob-env))))

(define (%vm-named-let-tail-seq? lname exprs arity)
  (cond
    ((null? exprs) #t)
    ((null? (cdr exprs))
     (%vm-named-let-tail-expr? lname (car exprs) arity))
    (else
     (and (not (%vm-expr-mentions? lname (car exprs)))
          (%vm-named-let-tail-seq? lname (cdr exprs) arity)))))

(define (%vm-named-let-cond-clauses? lname clauses arity)
  (if (null? clauses)
      #t
      (let ((cl (car clauses)))
        (and (pair? cl)
             (let ((test (car cl))
                   (body (cdr cl)))
               (cond
                 ((null? body)
                  (and (not (%vm-expr-mentions? lname test))
                       (%vm-named-let-cond-clauses? lname (cdr clauses) arity)))
                 ((and (pair? body) (eq? (car body) '=>))
                  (and (not (%vm-expr-mentions? lname cl))
                       (%vm-named-let-cond-clauses? lname (cdr clauses) arity)))
                 (else
                  (and (or (eq? test 'else)
                           (not (%vm-expr-mentions? lname test)))
                       (%vm-named-let-tail-seq? lname body arity)
                       (%vm-named-let-cond-clauses? lname (cdr clauses) arity)))))))))

(define (%vm-named-let-tail-expr? lname expr arity)
  (cond
    ((not (pair? expr))
     (not (eq? expr lname)))
    ((eq? (car expr) 'quote) #t)
    ((eq? (car expr) lname)
     (and (= (length (cdr expr)) arity)
          (not (%vm-expr-list-mentions? lname (cdr expr)))))
    ((eq? (car expr) 'begin)
     (%vm-named-let-tail-seq? lname (cdr expr) arity))
    ((eq? (car expr) 'if)
     (and (pair? (cdr expr))
          (pair? (cddr expr))
          (not (%vm-expr-mentions? lname (cadr expr)))
          (%vm-named-let-tail-expr? lname (caddr expr) arity)
          (if (pair? (cdddr expr))
              (%vm-named-let-tail-expr? lname (cadddr expr) arity)
              #t)))
    ((or (eq? (car expr) 'when) (eq? (car expr) 'unless))
     (and (pair? (cdr expr))
          (not (%vm-expr-mentions? lname (cadr expr)))
          (%vm-named-let-tail-seq? lname (cddr expr) arity)))
    ((eq? (car expr) 'cond)
     (%vm-named-let-cond-clauses? lname (cdr expr) arity))
    ((or (eq? (car expr) 'and) (eq? (car expr) 'or))
     (%vm-named-let-tail-seq? lname (cdr expr) arity))
    ((and (eq? (car expr) 'let)
          (pair? (cdr expr))
          (not (symbol? (cadr expr))))
     (let loop ((bs (cadr expr)))
       (if (null? bs)
           (%vm-named-let-tail-seq? lname (cddr expr) arity)
           (let ((b (car bs)))
             (and (pair? b)
                  (pair? (cdr b))
                  (not (eq? (car b) lname))
                  (not (%vm-expr-mentions? lname (cadr b)))
                  (loop (cdr bs)))))))
    ((and (eq? (car expr) 'let*)
          (pair? (cdr expr)))
     (let loop ((bs (cadr expr)))
       (if (null? bs)
           (%vm-named-let-tail-seq? lname (cddr expr) arity)
           (let ((b (car bs)))
             (and (pair? b)
                  (pair? (cdr b))
                  (not (eq? (car b) lname))
                  (not (%vm-expr-mentions? lname (cadr b)))
                  (loop (cdr bs)))))))
    (else
     (not (%vm-expr-mentions? lname expr)))))

(define (%vm-named-let-tail-only? lname exprs arity)
  (%vm-named-let-tail-seq? lname exprs arity))

(define (%vm-compile-lambda formals body lex glob-env name)
  (let* ((parsed (%vm-parse-formals formals))
         (fixed (car parsed))
         (rest-sym (cadr parsed))
         (all-params (if rest-sym (append fixed (list rest-sym)) fixed))
         (arity (length fixed))
         (n-params (length all-params))
         (child-cs (%vm-make-cstate name arity rest-sym n-params))
         (init-scope
           (let loop ((ps all-params) (i 0) (acc '()))
             (if (null? ps) acc
                 (loop (cdr ps) (+ i 1) (cons (cons (car ps) i) acc)))))
         (child-lex (cons init-scope lex))
         (norm-body (%vm-normalize-body body glob-env))
         (saved-loops (car *vm-active-loops*)))
    (set-car! *vm-active-loops* '())
    (%vm-compile-seq child-cs norm-body child-lex #t glob-env)
    (set-car! *vm-active-loops* saved-loops)
    (%vm-cstate-emit! child-cs *vm-op-ret*)
    (let ((proto (%vm-cstate-finish name child-cs)))
      (if (and (not rest-sym)
               (not (vm-proto-escapes? proto))
               (<= arity 8)
               (symbol? name)
               (not (eq? name 'lambda)))
          (let ((body-expr (if (= (length norm-body) 1)
                               (car norm-body)
                               (cons 'begin norm-body))))
            (if (%vm-tier1-self-contained-expr? body-expr fixed name)
                (vm-proto-set-tier1-meta! proto (list name fixed body-expr)))))
      proto)))

(define (%vm-compile-expr cs expr lex tail? glob-env)
  (cond
    ;; Self-evaluating literals
    ((or (number? expr) (boolean? expr) (char? expr) (string? expr)
         (vector? expr) (bytevector? expr) (null? expr))
     (%vm-emit-const! cs expr))

    ;; Variable reference
    ((symbol? expr)
     (let ((loc (%vm-lex-lookup expr lex)))
       (if loc
           (%vm-emit-lref! cs (car loc) (cdr loc))
           (let ((ci (%vm-cstate-add-const! cs expr)))
             (%vm-cstate-emit! cs *vm-op-gref*)
             (%vm-cstate-emit! cs ci)))))

    ;; Special forms & Applications
    ((pair? expr)
     (let ((head (car expr)))
       (cond
         ;; (quote datum)
         ((eq? head 'quote)
          (%vm-emit-const! cs (cadr expr)))

         ;; (quasiquote template)
         ((eq? head 'quasiquote)
          (%vm-compile-expr cs (%vm-desugar-qq (cadr expr) 0) lex tail? glob-env))

         ;; (if test then [else])
         ((eq? head 'if)
          (let ((test (cadr expr))
                (then-e (caddr expr))
                (has-else? (pair? (cdddr expr))))
            (%vm-compile-expr cs test lex #f glob-env)
            (%vm-cstate-emit! cs *vm-op-jmpf*)
            (let ((jmpf-patch (%vm-cstate-emit! cs 0)))
              (%vm-compile-expr cs then-e lex tail? glob-env)
              (%vm-cstate-emit! cs *vm-op-jmp*)
              (let ((jmp-end-patch (%vm-cstate-emit! cs 0)))
                (%vm-cstate-patch! cs jmpf-patch (%vm-cstate-pc cs))
                (if has-else?
                    (%vm-compile-expr cs (cadddr expr) lex tail? glob-env)
                    (%vm-emit-const! cs (if #f #f)))
                (%vm-cstate-patch! cs jmp-end-patch (%vm-cstate-pc cs))))))

         ;; (begin e ...)
         ((eq? head 'begin)
          (%vm-compile-seq cs (cdr expr) lex tail? glob-env))

         ;; (set! var val)
         ((eq? head 'set!)
          (let ((var (cadr expr))
                (val-e (caddr expr)))
            (%vm-compile-expr cs val-e lex #f glob-env)
            (let ((loc (%vm-lex-lookup var lex)))
              (if loc
                  (%vm-emit-lset! cs (car loc) (cdr loc))
                  (let ((ci (%vm-cstate-add-const! cs var)))
                    (%vm-cstate-emit! cs *vm-op-gset*)
                    (%vm-cstate-emit! cs ci))))))

         ;; (define ...)
         ((eq? head 'define)
          (let ((tgt (cadr expr)))
            (cond
              ((symbol? tgt)
               (%vm-compile-expr cs (caddr expr) lex #f glob-env)
               (let ((ci (%vm-cstate-add-const! cs tgt)))
                 (%vm-cstate-emit! cs *vm-op-gdef*)
                 (%vm-cstate-emit! cs ci)))
              ((pair? tgt)
               (let* ((fname (car tgt))
                      (fformals (cdr tgt))
                      (fbody (cddr expr))
                      (proto (%vm-compile-lambda fformals fbody lex glob-env fname))
                      (pci (%vm-cstate-add-const! cs proto))
                      (sci (%vm-cstate-add-const! cs fname)))
                 (%vm-cstate-emit! cs *vm-op-closure*)
                 (%vm-cstate-emit! cs pci)
                 (%vm-cstate-emit! cs *vm-op-gdef*)
                 (%vm-cstate-emit! cs sci)))
              (else
               (error "ulisp-vm: malformed define" expr)))))

         ;; (lambda formals body ...)
         ((eq? head 'lambda)
          (let* ((proto (%vm-compile-lambda (cadr expr) (cddr expr) lex glob-env 'lambda))
                 (ci (%vm-cstate-add-const! cs proto)))
            (%vm-cstate-emit! cs *vm-op-closure*)
            (%vm-cstate-emit! cs ci)))

         ;; (case-lambda (formals body ...) ...)
         ((eq? head 'case-lambda)
          (%vm-compile-expr cs (%vm-desugar-case-lambda (cdr expr)) lex tail? glob-env))

         ;; (let ...) & named (let name ((v init) ...) body ...)
         ((eq? head 'let)
          (if (symbol? (cadr expr))
              (let* ((lname (cadr expr))
                     (bindings (caddr expr))
                     (body (cdddr expr))
                     (vars (map (lambda (b) (car b)) bindings))
                     (inits (map (lambda (b) (cadr b)) bindings))
                     (norm-body (%vm-normalize-body body glob-env)))
                (if (and (not (memq lname vars))
                         (not (%vm-expr-list-has-closure-form? norm-body))
                         (%vm-named-let-tail-only? lname norm-body (length vars)))
                    (begin
                      (let ev-loop ((es inits))
                        (if (pair? es)
                            (begin
                              (%vm-compile-expr cs (car es) lex #f glob-env)
                              (ev-loop (cdr es)))))
                      (let* ((slot-mark (%vm-cstate-slot-mark cs))
                             (slots
                               (let loop ((bs bindings) (acc '()))
                                 (if (null? bs) (reverse acc)
                                     (loop (cdr bs) (cons (%vm-cstate-alloc-slot! cs) acc))))))
                        (let st-loop ((rs (reverse slots)))
                          (if (pair? rs)
                              (begin
                                (%vm-emit-lset! cs 0 (car rs))
                                (%vm-cstate-emit! cs *vm-op-pop*)
                                (st-loop (cdr rs)))))
                        (let* ((loop-pc (%vm-cstate-pc cs))
                               (new-pairs
                                 (let mk ((vs vars) (ss slots) (acc '()))
                                   (if (null? vs) acc
                                       (mk (cdr vs) (cdr ss) (cons (cons (car vs) (car ss)) acc)))))
                               (new-top (if (null? lex) new-pairs (append new-pairs (car lex))))
                               (new-lex (cons new-top (if (null? lex) '() (cdr lex))))
                               (saved-loops (car *vm-active-loops*)))
                          (set-car! *vm-active-loops* (cons (cons lname (cons loop-pc slots)) saved-loops))
                          (%vm-compile-seq cs norm-body new-lex tail? glob-env)
                          (set-car! *vm-active-loops* saved-loops)
                          (if (not (%vm-expr-list-has-closure-or-macro? norm-body glob-env))
                              (%vm-cstate-restore-slot! cs slot-mark)))))
                    (let ((l-form (list 'letrec
                                        (list (list lname (cons 'lambda (cons vars body))))
                                        (cons lname inits))))
                      (%vm-compile-expr cs l-form lex tail? glob-env))))
              ;; Standard let: evaluate inits in outer lex, bind in new slots
              (let* ((bindings (cadr expr))
                     (body (cddr expr)))
                (let ev-loop ((bs bindings))
                  (if (pair? bs)
                      (begin
                        (%vm-compile-expr cs (cadar bs) lex #f glob-env)
                        (ev-loop (cdr bs)))))
                (let* ((slot-mark (%vm-cstate-slot-mark cs))
                       (slots
                         (let loop ((bs bindings) (acc '()))
                           (if (null? bs) (reverse acc)
                               (loop (cdr bs) (cons (%vm-cstate-alloc-slot! cs) acc))))))
                  ;; Pop evaluated inits in reverse into slots
                  (let st-loop ((rs (reverse slots)))
                    (if (pair? rs)
                        (begin
                          (%vm-emit-lset! cs 0 (car rs))
                          (%vm-cstate-emit! cs *vm-op-pop*)
                          (st-loop (cdr rs)))))
                  (let* ((new-pairs
                           (let mk ((bs bindings) (ss slots) (acc '()))
                             (if (null? bs) acc
                                 (mk (cdr bs) (cdr ss) (cons (cons (caar bs) (car ss)) acc)))))
                         (new-top (if (null? lex) new-pairs (append new-pairs (car lex))))
                         (new-lex (cons new-top (if (null? lex) '() (cdr lex))))
                         (norm-body (%vm-normalize-body body glob-env)))
                    (%vm-compile-seq cs norm-body new-lex tail? glob-env)
                    (if (not (%vm-expr-list-has-closure-or-macro? norm-body glob-env))
                        (%vm-cstate-restore-slot! cs slot-mark)))))))

         ;; (let* ((v e) ...) body ...)
         ((eq? head 'let*)
          (let* ((bindings (cadr expr))
                 (body (cddr expr))
                 (norm-body (%vm-normalize-body body glob-env))
                 (init-exprs (map (lambda (b) (cadr b)) bindings))
                 (can-reclaim?
                  (and (not (%vm-expr-list-has-closure-or-macro? norm-body glob-env))
                       (not (%vm-expr-list-has-closure-or-macro? init-exprs glob-env))))
                 (slot-mark (%vm-cstate-slot-mark cs)))
            (let loop ((bs bindings) (cur-lex lex))
              (if (null? bs)
                  (begin
                    (%vm-compile-seq cs norm-body cur-lex tail? glob-env)
                    (if can-reclaim?
                        (%vm-cstate-restore-slot! cs slot-mark)))
                  (let* ((b (car bs))
                         (var (car b))
                         (slot (%vm-cstate-alloc-slot! cs))
                         (cur-top (if (null? cur-lex) '() (car cur-lex)))
                         (cur-rest (if (null? cur-lex) '() (cdr cur-lex))))
                    (%vm-compile-expr cs (cadr b) cur-lex #f glob-env)
                    (%vm-emit-lset! cs 0 slot)
                    (%vm-cstate-emit! cs *vm-op-pop*)
                    (loop (cdr bs) (cons (cons (cons var slot) cur-top) cur-rest)))))))

         ;; (letrec ((v e) ...) body ...) / (letrec* ...)
         ((or (eq? head 'letrec) (eq? head 'letrec*))
          (let* ((bindings (cadr expr))
                 (body (cddr expr))
                 (slots
                   (let loop ((bs bindings) (acc '()))
                     (if (null? bs) (reverse acc)
                         (loop (cdr bs) (cons (%vm-cstate-alloc-slot! cs) acc)))))
                 (new-pairs
                   (let mk ((bs bindings) (ss slots) (acc '()))
                     (if (null? bs) acc
                         (mk (cdr bs) (cdr ss) (cons (cons (caar bs) (car ss)) acc)))))
                 (new-top (if (null? lex) new-pairs (append new-pairs (car lex))))
                 (new-lex (cons new-top (if (null? lex) '() (cdr lex)))))
            (let ev-loop ((bs bindings) (ss slots))
              (if (pair? bs)
                  (let* ((b (car bs))
                         (bname (car b))
                         (rhs (cadr b)))
                    (if (and (pair? rhs)
                             (eq? (car rhs) 'lambda)
                             (pair? (cdr rhs))
                             (pair? (cddr rhs)))
                        (let* ((proto (%vm-compile-lambda (cadr rhs) (cddr rhs) new-lex glob-env bname))
                               (pci (%vm-cstate-add-const! cs proto)))
                          (%vm-cstate-emit! cs *vm-op-closure*)
                          (%vm-cstate-emit! cs pci))
                        (%vm-compile-expr cs rhs new-lex #f glob-env))
                    (%vm-emit-lset! cs 0 (car ss))
                    (%vm-cstate-emit! cs *vm-op-pop*)
                    (ev-loop (cdr bs) (cdr ss)))))
            (%vm-compile-seq cs (%vm-normalize-body body glob-env) new-lex tail? glob-env)))

         ;; Derived syntax
         ((eq? head 'cond)
          (%vm-compile-expr cs (%vm-desugar-cond (cdr expr)) lex tail? glob-env))

         ((eq? head 'case)
          (%vm-compile-expr cs (%vm-desugar-case (cadr expr) (cddr expr)) lex tail? glob-env))

         ((eq? head 'and)
          (let ((es (cdr expr)))
            (cond
              ((null? es) (%vm-emit-const! cs #t))
              ((null? (cdr es)) (%vm-compile-expr cs (car es) lex tail? glob-env))
              (else
               (%vm-compile-expr cs (list 'if (car es) (cons 'and (cdr es)) #f) lex tail? glob-env)))))

         ((eq? head 'or)
          (let ((es (cdr expr)))
            (cond
              ((null? es) (%vm-emit-const! cs #f))
              ((null? (cdr es)) (%vm-compile-expr cs (car es) lex tail? glob-env))
              (else
               (let ((tmp (%vm-gensym "%or")))
                 (%vm-compile-expr cs
                                   (list 'let (list (list tmp (car es)))
                                         (list 'if tmp tmp (cons 'or (cdr es))))
                                   lex tail? glob-env))))))

         ((eq? head 'when)
          (%vm-compile-expr cs (list 'if (cadr expr) (cons 'begin (cddr expr)) '(if #f #f)) lex tail? glob-env))

         ((eq? head 'unless)
          (%vm-compile-expr cs (list 'if (list 'not (cadr expr)) (cons 'begin (cddr expr)) '(if #f #f)) lex tail? glob-env))

         ((eq? head 'do)
          (%vm-compile-expr cs (%vm-desugar-do (cadr expr) (caddr expr) (cdddr expr)) lex tail? glob-env))

         ((eq? head 'delay)
          (%vm-compile-expr cs
                            (list '%%make-promise (list 'quote 'lazy)
                                  (list 'lambda '() (list 'make-promise (cadr expr))))
                            lex tail? glob-env))

         ((eq? head 'delay-force)
          (%vm-compile-expr cs
                            (list '%%make-promise (list 'quote 'lazy)
                                  (list 'lambda '() (cadr expr)))
                            lex tail? glob-env))

         ((eq? head 'guard)
          (%vm-compile-expr cs (%vm-desugar-guard (cadr expr) (cddr expr)) lex tail? glob-env))

         ((eq? head 'parameterize)
          (%vm-compile-expr cs (%vm-desugar-parameterize (cadr expr) (cddr expr)) lex tail? glob-env))

         ((eq? head 'define-record-type)
          (%vm-compile-expr cs (%vm-desugar-record-type expr) lex tail? glob-env))

         ((eq? head 'define-values)
          (let* ((formals (cadr expr))
                 (prod (caddr expr))
                 (parsed (%vm-parse-formals formals))
                 (fixed (car parsed))
                 (rest-sym (cadr parsed))
                 (all-vars (if rest-sym (append fixed (list rest-sym)) fixed))
                 (pre-defs (map (lambda (v) (list 'define v '(if #f #f))) all-vars))
                 (tmp-args (%vm-gensym "%dv"))
                 (set-forms
                   (let loop ((vs all-vars) (idx 0) (acc '()))
                     (if (null? vs) (reverse acc)
                         (if (and rest-sym (null? (cdr vs)))
                             (reverse (cons (list 'set! (car vs) (list 'list-tail tmp-args idx)) acc))
                             (loop (cdr vs) (+ idx 1)
                                   (cons (list 'set! (car vs) (list 'list-ref tmp-args idx)) acc)))))))
            (%vm-compile-expr cs
                              (cons 'begin
                                    (append pre-defs
                                            (list (list 'call-with-values
                                                        (list 'lambda '() prod)
                                                        (list 'lambda tmp-args (cons 'begin set-forms))))))
                              lex tail? glob-env)))

         ((or (eq? head 'let-values) (eq? head 'let*-values))
          (let ((clauses (cadr expr))
                (body (cddr expr)))
            (if (null? clauses)
                (%vm-compile-expr cs (cons 'let (cons '() body)) lex tail? glob-env)
                (let* ((c0 (car clauses))
                       (formals (car c0))
                       (prod (cadr c0))
                       (rest-clauses (cdr clauses))
                       (cont-body
                         (if (null? rest-clauses)
                             body
                             (list (cons head (cons rest-clauses body))))))
                  (%vm-compile-expr cs
                                    (list 'call-with-values
                                          (list 'lambda '() prod)
                                          (cons 'lambda (cons formals cont-body)))
                                    lex tail? glob-env)))))

         ((eq? head 'cond-expand)
          (%vm-compile-seq cs (%eval-expand-cond-expand (cdr expr)) lex tail? glob-env))

         ((eq? head 'import)
          (%vm-emit-const! cs (if #f #f)))

         ((eq? head 'define-syntax)
          ;; Top-level syntax-rules compiles & registers immediately into glob-env
          (if (and glob-env (%r7rs-env-mutable? glob-env))
              (let* ((name (cadr expr))
                     (spec (caddr expr))
                     (trans (if (and (pair? spec) (eq? (car spec) 'syntax-rules))
                                (%eval-compile-syntax-rules spec)
                                (eval spec glob-env))))
                (%r7rs-env-define-macro! glob-env name trans)))
          (%vm-emit-const! cs (if #f #f)))

         ;; Check active direct-loop tail call, user/stdlib macro, or general call
         (else
          (let ((loop-entry (if (symbol? head)
                                (assq head (car *vm-active-loops*))
                                #f)))
            (if loop-entry
                (let ((loop-pc (cadr loop-entry))
                      (slots (cddr loop-entry))
                      (args (cdr expr)))
                  (let ev-loop ((as args))
                    (if (pair? as)
                        (begin
                          (%vm-compile-expr cs (car as) lex #f glob-env)
                          (ev-loop (cdr as)))))
                  (let st-loop ((rs (reverse slots)))
                    (if (pair? rs)
                        (begin
                          (%vm-emit-lset! cs 0 (car rs))
                          (%vm-cstate-emit! cs *vm-op-pop*)
                          (st-loop (cdr rs)))))
                  (%vm-cstate-emit! cs *vm-op-jmp*)
                  (%vm-cstate-emit! cs loop-pc))
                (let ((macro-trans (if (and (symbol? head) glob-env (not (%vm-lex-lookup head lex)))
                                       (%r7rs-env-find-macro glob-env head)
                                       #f)))
                  (if macro-trans
                      (%eval-with-macro-depth
                       head
                       (lambda ()
                         (%vm-compile-expr cs (macro-trans expr) lex tail? glob-env)))
                      (let* ((args (cdr expr))
                             (argc (length args))
                             (spec-op (if (symbol? head)
                                          (%vm-specialized-op head argc lex glob-env)
                                          #f)))
                        (if spec-op
                            (begin
                              (let loop ((as args))
                                (if (pair? as)
                                    (begin
                                      (%vm-compile-expr cs (car as) lex #f glob-env)
                                      (loop (cdr as)))))
                              (%vm-cstate-emit! cs spec-op))
                            (let ((prim-id (if (and (symbol? head)
                                                    (not (%vm-lex-lookup head lex))
                                                    (<= argc 4))
                                               (vm-lookup-prim-id head)
                                               #f)))
                              (if prim-id
                                  (begin
                                    (let loop ((as args))
                                      (if (pair? as)
                                          (begin
                                            (%vm-compile-expr cs (car as) lex #f glob-env)
                                            (loop (cdr as)))))
                                    (%vm-cstate-emit! cs *vm-op-prim*)
                                    (%vm-cstate-emit! cs prim-id)
                                    (%vm-cstate-emit! cs argc))
                                  (begin
                                    (%vm-compile-expr cs head lex #f glob-env)
                                    (let loop ((as args))
                                      (if (pair? as)
                                          (begin
                                            (%vm-compile-expr cs (car as) lex #f glob-env)
                                            (loop (cdr as)))))
                                    (%vm-cstate-emit! cs (if tail? *vm-op-tailcall* *vm-op-call*))
                                    (%vm-cstate-emit! cs argc))))))))))))))
    (else
     (error "ulisp-vm: unsupported expression" expr))))

(define (vm-compile-form form glob-env)
  (let ((cs (%vm-make-cstate 'top 0 #f 0)))
    (%vm-compile-expr cs form '() #t glob-env)
    (%vm-cstate-emit! cs *vm-op-halt*)
    (let* ((proto (%vm-cstate-finish 'top cs))
           (vchk (verify-bytecode-proto proto)))
      (if (not (car vchk))
          (error (cadr vchk) form))
      proto)))

(define (vm-compile-program forms glob-env)
  (let ((cs (%vm-make-cstate 'program 0 #f 0)))
    (%vm-compile-seq cs forms '() #t glob-env)
    (%vm-cstate-emit! cs *vm-op-halt*)
    (let* ((proto (%vm-cstate-finish 'program cs))
           (vchk (verify-bytecode-proto proto)))
      (if (not (car vchk))
          (error (cadr vchk) 'program))
      proto)))
