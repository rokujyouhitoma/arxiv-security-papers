;;; =======================================================================
;;; ULisp Compiler Primitives & Predicate Categorization
;;; =======================================================================

;;; Primitive procedure categorization predicates
(define (zero-arg-prim? op)
  (case op
    ((read-char %read-char peek-char %peek-char eof-object flush-output-port ulisp-flush %get-rsp %get-heap-ptr %get-heap-limit-ptr %get-gc-state-ptr %get-safepoint-flag-ptr %get-environ-ptr %get-symtab-bounds %get-host-export-table %get-stackmap-table %get-initial-heap-ptr %get-initial-heap sys-initial-heap %num-args %memory-fence %synapse-safepoint-poll! %safepoint-poll! synapse-safepoint-poll!)
     #t)
    (else #f)))

(define (unary-prim? op)
  (case op
    ((fxadd1 fxsub1 fixnum->char char->fixnum integer->char char->integer
      integer->symbol symbol->integer
      zero? fixnum? integer? number? exact? exact-integer? inexact? real? rational? complex?
      boolean? char? null? not symbol?
      car cdr pair? procedure? string?
      write-char %write-char write-byte write-u8 write-string %write-string flush-output-port ulisp-flush eof-object?
      make-string string-length
      bytevector? bytevector-length make-bytevector %make-bytevector
      vector? vector-length make-vector %make-vector
      raise %raise
      %set-heap-ptr! %ptr-tag %ptr-untag
      %to-raw %to-fixnum
      %box-fixnum %unbox-fixnum
      %box-flonum %unbox-flonum %sitofp %fptosi
      %udiv %urem %setb %setbe %seta %setae)
     #t)
    (else #f)))

(define (binop-prim? op)
  (case op
    ((+ - * = < <= > >= modulo quotient / string-ref cons set-car! set-cdr! eq? eqv? char=? boolean=? symbol=?
      bytevector-u8-ref vector-ref
      vector-ref/checked string-ref/checked bytevector-u8-ref/checked
      %raw-load %raw-load-u8 %ptr-add %ptr-tag-add %jit-call-raw1 bitwise-and bitwise-ior bitwise-arithmetic-shift
      %raw-add %raw-sub %raw-mul %raw-cmp
      %fadd %fsub %fmul %fdiv %fcmp %fmov
      %udiv %urem %shr)
     #t)
    (else #f)))

(define (triop-prim? op)
  (case op
    ((string-set! bytevector-u8-set! vector-set! vector-set!/checked %raw-store! %raw-store-u8! %atomic-cas!
      %udiv %urem %shr %setb %setbe %seta %setae)
     #t)
    (else #f)))

(define (quadrop-prim? op)
  (case op
    ((%add-overflow %sub-overflow %mul-overflow) #t)
    (else #f)))

(define (septop-prim? op)
  (eq? op '%raw-syscall))

(define (closure-prim? op)
  (case op
    ((%make-closure %make-closure-env %closure-ref %closure-set!) #t)
    (else #f)))

(define (lir-primitive? op)
  (or (zero-arg-prim? op)
      (unary-prim? op)
      (binop-prim? op)
      (triop-prim? op)
      (quadrop-prim? op)
      (septop-prim? op)
      (closure-prim? op)))

(define (pure-prim? op)
  (case op
    ((fxadd1 fxsub1 fixnum->char char->fixnum integer->char char->integer
      integer->symbol symbol->integer
      zero? fixnum? integer? number? exact? exact-integer? inexact? real? rational? complex?
      boolean? char? null? not symbol? list?
      car cdr pair? procedure? string? string-length %ptr-add %ptr-tag %ptr-untag %ptr-tag-add
      bytevector? bytevector-length vector? vector-length %num-args
      %to-raw %to-fixnum %box-fixnum %unbox-fixnum
      %box-flonum %unbox-flonum %sitofp %fptosi
      + - * = < <= > >= modulo quotient / eq? eqv? char=? boolean=? symbol=? %closure-ref
      %raw-load-u8 %raw-add %raw-sub %raw-mul %raw-cmp
      %fadd %fsub %fmul %fdiv %fcmp %fmov
      %udiv %urem %shr %setb %setbe %seta %setae
      %add-overflow %sub-overflow %mul-overflow)
     #t)
    (else #f)))

(define (const? x)
  (or (number? x)
      (boolean? x)
      (char? x)
      (null? x)
      (and (pair? x) (eq? (car x) 'quote) (pair? (cdr x)) (null? (cddr x)))))

(define (atomic-expr? expr)
  (or (symbol? expr)
      (const? expr)))

(define (extract-const-val c)
  (if (and (pair? c) (eq? (car c) 'quote) (pair? (cdr c)) (null? (cddr c)))
      (cadr c)
      c))

(define (val->ast-const v)
  (cond
    ((number? v) v)
    ((boolean? v) v)
    ((char? v) v)
    ((null? v) '(quote ()))
    (else (list 'quote v))))

(define (commutative-op? op)
  (case op
    ((+ * = eq? eqv? char=? boolean=? symbol=?) #t)
    (else #f)))

(define (type-predicate-op? op)
  (case op
    ((fixnum? integer? number? exact? exact-integer? inexact? real? rational? complex?
      pair? null? boolean? char? symbol? list? zero? procedure? string?)
     #t)
    (else #f)))

(define (pure-accessor-op? op)
  (or (eq? op 'car) (eq? op 'cdr)))

(define (pure-expr? expr)
  (cond
    ((atomic-expr? expr) #t)
    ((pair? expr)
     (let ((op (car expr)))
       (case op
         ((quote) #t)
         ((lambda) #t)
         ((if) (and (pure-expr? (cadr expr))
                    (pure-expr? (caddr expr))
                    (if (null? (cdddr expr)) #t (pure-expr? (cadddr expr)))))
         ((begin)
          (let loop ((es (cdr expr)))
            (if (null? es) #t
                (and (pure-expr? (car es)) (loop (cdr es))))))
         ((let)
          (let ((bindings (cadr expr))
                (body (caddr expr)))
            (and (let loop ((bs bindings))
                   (if (null? bs) #t
                       (and (pure-expr? (cadar bs)) (loop (cdr bs)))))
                 (pure-expr? body))))
         ((letrec)
          (let ((bindings (cadr expr))
                (body (caddr expr)))
            (and (let loop ((bs bindings))
                   (if (null? bs) #t
                       (and (pure-expr? (cadar bs)) (loop (cdr bs)))))
                 (pure-expr? body))))
         (else
          (and (pure-prim? op)
               (let loop ((args (cdr expr)))
                 (if (null? args) #t
                     (and (pure-expr? (car args)) (loop (cdr args))))))))))
    (else #f)))

;;; Fold primitive OP applied to AST constant ARGS, returning (list ast-const) on
;;; success so boolean #f results remain distinct from #f (fold failure).
(define (fold-const-op-boxed op args)
  (let ((nargs (length args)))
    (cond
      ;; Unary arithmetic / predicates
      ((and (= nargs 1) (const? (car args)))
       (let ((v (extract-const-val (car args))))
         (case op
           ((fxadd1) (if (number? v) (list (val->ast-const (+ v 1))) #f))
           ((fxsub1) (if (number? v) (list (val->ast-const (- v 1))) #f))
           ((zero?) (if (integer? v) (list (val->ast-const (= v 0))) #f))
           ((not) (list (val->ast-const (if (eq? v #f) #t #f))))
           ((null?) (list (val->ast-const (null? v))))
           ((pair?) (list (val->ast-const (pair? v))))
           ((number? fixnum? integer? exact? exact-integer? real? rational? complex?)
            (list (val->ast-const (number? v))))
           ((inexact?) (if (integer? v) (list (val->ast-const #f)) #f))
           ((boolean?) (list (val->ast-const (boolean? v))))
           ((char?) (list (val->ast-const (char? v))))
           ((symbol?) (list (val->ast-const (symbol? v))))
           ((list?) (list (val->ast-const (list? v))))
           ((car) (if (pair? v) (list (val->ast-const (car v))) #f))
           ((cdr) (if (pair? v) (list (val->ast-const (cdr v))) #f))
           (else #f))))
      ;; Binary arithmetic / predicates
      ((and (= nargs 2) (const? (car args)) (const? (cadr args)))
       (let ((v1 (extract-const-val (car args)))
             (v2 (extract-const-val (cadr args))))
         (case op
           ((+)
            (if (and (number? v1) (number? v2)
                     (<= v1 536870911) (>= v1 -536870911)
                     (<= v2 536870911) (>= v2 -536870911))
                (list (val->ast-const (+ v1 v2)))
                #f))
           ((-)
            (if (and (number? v1) (number? v2)
                     (<= v1 536870911) (>= v1 -536870911)
                     (<= v2 536870911) (>= v2 -536870911))
                (list (val->ast-const (- v1 v2)))
                #f))
           ((*)
            (if (and (number? v1) (number? v2)
                     (<= v1 30000000) (>= v1 -30000000)
                     (<= v2 30000000) (>= v2 -30000000))
                (list (val->ast-const (* v1 v2)))
                #f))
           ((quotient)
            (if (and (number? v1) (number? v2) (not (= v2 0))
                     (<= v1 536870911) (>= v1 -536870911)
                     (<= v2 536870911) (>= v2 -536870911))
                (list (val->ast-const (quotient v1 v2)))
                #f))
           ((/)
            (if (and (integer? v1) (integer? v2) (not (= v2 0))
                     (= (modulo v1 v2) 0)
                     (<= v1 536870911) (>= v1 -536870911)
                     (<= v2 536870911) (>= v2 -536870911))
                (list (val->ast-const (quotient v1 v2)))
                #f))
           ((modulo)
            (if (and (number? v1) (number? v2) (not (= v2 0))
                     (<= v1 536870911) (>= v1 -536870911)
                     (<= v2 536870911) (>= v2 -536870911))
                (list (val->ast-const (modulo v1 v2)))
                #f))
           ((=) (if (and (number? v1) (number? v2)) (list (val->ast-const (= v1 v2))) #f))
           ((<) (if (and (number? v1) (number? v2)) (list (val->ast-const (< v1 v2))) #f))
           ((<=) (if (and (number? v1) (number? v2)) (list (val->ast-const (<= v1 v2))) #f))
           ((>) (if (and (number? v1) (number? v2)) (list (val->ast-const (> v1 v2))) #f))
           ((>=) (if (and (number? v1) (number? v2)) (list (val->ast-const (>= v1 v2))) #f))
           ((eq? eqv?) (list (val->ast-const (eq? v1 v2))))
           ((char=?) (if (and (char? v1) (char? v2)) (list (val->ast-const (char=? v1 v2))) #f))
           ((boolean=?) (list (val->ast-const (if (and (boolean? v1) (boolean? v2)) (eq? v1 v2) #f))))
           ((symbol=?) (list (val->ast-const (if (and (symbol? v1) (symbol? v2)) (eq? v1 v2) #f))))
           (else #f))))
      (else #f))))

(define (fold-const-op op args)
  (let ((boxed (fold-const-op-boxed op args)))
    (if boxed (car boxed) #f)))

;;; -----------------------------------------------------------------------
;;; Builtin & Primitive Arity Signatures (Issue #629)
;;; -----------------------------------------------------------------------

(define (builtin-fixed-arity op)
  (cond
    ((case op ((write-char write-u8 write-string flush-output-port read-char peek-char) #t) (else #f)) #f)
    ((eq? op '-) #f)
    ((zero-arg-prim? op) 0)
    ((eq? op 'open-output-string) 0)
    ((unary-prim? op) 1)
    ((binop-prim? op) 2)
    ((triop-prim? op) 3)
    ((septop-prim? op) 7)
    ((case op
       ((caar cadr cdar cddr caaar caadr cadar caddr cdaar cdadr cddar cdddr
         cadddr cddddr caaaar caaadr caadar caaddr cadaar cadadr caddar cadddr
         cdaaar cdaadr cdadar cdaddr cddaar cddadr cdddar cddddr
         reverse length
         string->list list->string string->vector vector->string
         close-port close-input-port close-output-port get-output-string
         open-input-string force promise?
         abs exact-integer-sqrt
         char-alphabetic? char-numeric? char-whitespace?
         char-upper-case? char-lower-case? digit-value
         char-upcase char-downcase char-foldcase
         string-upcase string-downcase string-foldcase)
        #t)
       (else #f))
     1)
    ((case op
       ((append equal? memq assq memv assv string=?
         string-append2 bytevector-append2 list-ref list-tail
         modulo floor/ floor-quotient floor-remainder
         truncate/ truncate-quotient truncate-remainder)
        #t)
       (else #f))
     2)
    (else #f)))

(define (builtin-min-arity op)
  (cond
    ((case op ((list vector string-append string) #t) (else #f)) 0)
    ((case op
       ((string<=? string>=? string<? string>?
         string-ci=? string-ci<? string-ci>? string-ci<=? string-ci>=?
         char-ci=? char-ci<? char-ci>? char-ci<=? char-ci>=?)
        #t)
       (else #f))
     1)
    ((case op ((%with-handler map for-each apply) #t) (else #f)) 2)
    (else #f)))
