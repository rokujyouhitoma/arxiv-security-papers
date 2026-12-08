;;; =======================================================================
;;; ULisp Compiler: Nanopass AST Constant Evaluator & CTFE Framework
;;; Conforms to DSN-38 §2, DSN-33 §3.1 & Issue #825
;;; =======================================================================
;;; Provides:
;;; - eval-in-language: Compile-Time Function Execution (CTFE) & AST reduction
;;; - define-evaluator-for-language: DSL for intermediate language evaluators
;;; - Resource-bounded evaluation (Fuel step limit & recursion depth limit)
;;;   to prevent denial-of-service / infinite compilation loops (CWE-400).
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; Resource Budget & Safety Parameters (CWE-400 Guards)
;;; -----------------------------------------------------------------------

(define *ctfe-default-step-limit* 10000)
(define *ctfe-default-depth-limit* 256)
(define *ctfe-elided-hard-limit* 1000000)
(define *ctfe-fuel-elided-active* (cons #f '()))
(define *ctfe-elided-steps* (cons 0 '()))
(define *core-anf-dynamic-eval-mode* (cons #f '()))
(define *core-anf-dynamic-depth-limit* 4096)

(define (with-core-anf-dynamic-eval thunk)
  (let ((prev (car *core-anf-dynamic-eval-mode*)))
    (set-car! *core-anf-dynamic-eval-mode* #t)
    (guard (ex (else
                (set-car! *core-anf-dynamic-eval-mode* prev)
                (raise ex)))
      (let ((res (thunk)))
        (set-car! *core-anf-dynamic-eval-mode* prev)
        res))))

(define (ctfe-fuel-exhausted? fuel)
  (and fuel (<= fuel 0)))

(define (ctfe-step-fuel fuel)
  (if (car *ctfe-fuel-elided-active*)
      (let ((next (+ (car *ctfe-elided-steps*) 1)))
        (set-car! *ctfe-elided-steps* next)
        (if (> next *ctfe-elided-hard-limit*)
            0
            fuel))
      (- fuel 1)))

(define (ctfe-dec-fuel fuel)
  (if fuel
      (ctfe-step-fuel fuel)
      #f))

;;; Sentinel token representing evaluation failure, timeout, or free variable
(define *ctfe-failure* (cons '%ctfe-failure 'unreduced))

(define (ctfe-failure? x)
  (and (pair? x) (eq? (car x) '%ctfe-failure)))

(define (ctfe-success? x)
  (not (ctfe-failure? x)))

;;; -----------------------------------------------------------------------
;;; Environment Operations
;;; -----------------------------------------------------------------------

(define (ctfe-env-empty) '())

(define (ctfe-env-extend env var val)
  (cons (cons var val) env))

(define (ctfe-env-extend* env vars vals)
  (let loop ((vs vars) (es vals) (acc env))
    (cond
      ((and (null? vs) (null? es)) acc)
      ((or (null? vs) (null? es)) acc)
      (else
       (loop (cdr vs) (cdr es) (cons (cons (car vs) (car es)) acc))))))

(define (ctfe-env-lookup env var)
  (let ((entry (assq var env)))
    (if entry (cdr entry) *ctfe-failure*)))

;;; -----------------------------------------------------------------------
;;; Language Evaluator Registry
;;; Uses cons cell (*language-evaluators-cell*) to prevent top-level set! in LIR/AOT
;;; -----------------------------------------------------------------------

(define *language-evaluators-cell* (cons '() '()))

(define (get-language-evaluators)
  (car *language-evaluators-cell*))

(define (set-language-evaluators! lst)
  (set-car! *language-evaluators-cell* lst))

(define (register-language-evaluator! lang-name eval-proc)
  (let ((cur (get-language-evaluators)))
    (set-language-evaluators!
      (cons (cons lang-name eval-proc)
            (let filter-out ((lst cur))
              (cond
                ((null? lst) '())
                ((eq? (caar lst) lang-name) (filter-out (cdr lst)))
                (else (cons (car lst) (filter-out (cdr lst))))))))))

(define (lookup-language-evaluator lang-name)
  (let ((entry (assq lang-name (get-language-evaluators))))
    (if entry (cdr entry) #f)))

;;; -----------------------------------------------------------------------
;;; Portable Bitwise Arithmetic Helpers (Zero External Dependency)
;;; -----------------------------------------------------------------------

(define (ctfe-bitwise-bound a b)
  (let ((ma (if (< a 0) (- 0 a) a))
        (mb (if (< b 0) (- 0 b) b)))
    (let loop ((p 1) (pows '()))
      (if (and (> p ma) (> p mb))
          (cons p pows)
          (loop (+ p p) (cons p pows))))))

(define (ctfe-bitwise-and a b)
  (cond
    ((or (= a 0) (= b 0)) 0)
    ((= a -1) b)
    ((= b -1) a)
    (else
     (let* ((bound (ctfe-bitwise-bound a b))
            (P (car bound))
            (pows (cdr bound))
            (ua (if (< a 0) (+ a P) a))
            (ub (if (< b 0) (+ b P) b)))
       (let loop ((ps pows) (ra ua) (rb ub) (acc 0))
         (if (null? ps)
             (if (and (< a 0) (< b 0)) (- acc P) acc)
             (let* ((bit (car ps))
                    (ha (>= ra bit))
                    (hb (>= rb bit))
                    (ra2 (if ha (- ra bit) ra))
                    (rb2 (if hb (- rb bit) rb))
                    (acc2 (if (and ha hb) (+ acc bit) acc)))
               (loop (cdr ps) ra2 rb2 acc2))))))))

(define (ctfe-bitwise-ior a b)
  (cond
    ((= a 0) b)
    ((= b 0) a)
    ((or (= a -1) (= b -1)) -1)
    (else
     (let* ((bound (ctfe-bitwise-bound a b))
            (P (car bound))
            (pows (cdr bound))
            (ua (if (< a 0) (+ a P) a))
            (ub (if (< b 0) (+ b P) b)))
       (let loop ((ps pows) (ra ua) (rb ub) (acc 0))
         (if (null? ps)
             (if (or (< a 0) (< b 0)) (- acc P) acc)
             (let* ((bit (car ps))
                    (ha (>= ra bit))
                    (hb (>= rb bit))
                    (ra2 (if ha (- ra bit) ra))
                    (rb2 (if hb (- rb bit) rb))
                    (acc2 (if (or ha hb) (+ acc bit) acc)))
               (loop (cdr ps) ra2 rb2 acc2))))))))

(define (ctfe-bitwise-not n)
  (- -1 n))

(define (ctfe-bitwise-xor a b)
  (- (ctfe-bitwise-ior a b) (ctfe-bitwise-and a b)))

(define (ctfe-arithmetic-shift n count)
  (cond
    ((= count 0) n)
    ((> count 0)
     (let loop ((val n) (c count))
       (if (<= c 0) val (loop (* val 2) (- c 1)))))
    (else
     (let loop ((val n) (c (- count)))
       (if (<= c 0)
           val
           (let ((next (if (>= val 0)
                           (quotient val 2)
                           (let ((q (quotient val 2)))
                             (if (= (* q 2) val)
                                 q
                                 (- q 1))))))
             (loop next (- c 1))))))))

;;; -----------------------------------------------------------------------
;;; Primitive Operator Evaluation
;;; -----------------------------------------------------------------------

(define (ctfe-pure-prim? op)
  (or (pure-prim? op)
      (memq op '(min max abs remainder
                 bitwise-and bitwise-ior bitwise-xor bitwise-not arithmetic-shift
                 reverse append string-length string-ref substring string=?
                 char=? char<? char<=? char>? char>=? char->integer integer->char
                 boolean=? symbol=?
                 fx+ fx- fx*))))

(define (ctfe-valid-fixnum? v)
  (and (integer? v)
       (exact? v)
       (let ((q (quotient v 1073741824)))
         (and (<= q 2147483647)
              (>= q -2147483647)))))

(define (%ctfe-num-guard r)
  (if (ctfe-valid-fixnum? r) r *ctfe-failure*))

(define (%ctfe-utf8-cont? b)
  (and (>= b #x80) (<= b #xBF)))

(define (%ctfe-utf8-step str i len)
  (let ((b0 (char->integer (string-ref str i))))
    (cond
      ((< b0 #x80) (cons b0 (+ i 1)))
      ((and (>= b0 #xC2) (<= b0 #xDF) (< (+ i 1) len))
       (let ((b1 (char->integer (string-ref str (+ i 1)))))
         (if (%ctfe-utf8-cont? b1)
             (cons (+ (* (- b0 #xC0) 64) (- b1 #x80)) (+ i 2))
             (cons b0 (+ i 1)))))
      ((and (>= b0 #xE0) (<= b0 #xEF) (< (+ i 2) len))
       (let ((b1 (char->integer (string-ref str (+ i 1))))
             (b2 (char->integer (string-ref str (+ i 2)))))
         (if (and (%ctfe-utf8-cont? b1)
                  (%ctfe-utf8-cont? b2)
                  (not (and (= b0 #xE0) (< b1 #xA0)))
                  (not (and (= b0 #xED) (>= b1 #xA0))))
             (cons (+ (* (- b0 #xE0) 4096) (+ (* (- b1 #x80) 64) (- b2 #x80))) (+ i 3))
             (cons b0 (+ i 1)))))
      ((and (>= b0 #xF0) (<= b0 #xF4) (< (+ i 3) len))
       (let ((b1 (char->integer (string-ref str (+ i 1))))
             (b2 (char->integer (string-ref str (+ i 2))))
             (b3 (char->integer (string-ref str (+ i 3)))))
         (if (and (%ctfe-utf8-cont? b1)
                  (%ctfe-utf8-cont? b2)
                  (%ctfe-utf8-cont? b3)
                  (not (and (= b0 #xF0) (< b1 #x90)))
                  (not (and (= b0 #xF4) (> b1 #x8F))))
             (cons (+ (* (- b0 #xF0) 262144)
                      (+ (* (- b1 #x80) 4096)
                         (+ (* (- b2 #x80) 64) (- b3 #x80))))
                   (+ i 4))
             (cons b0 (+ i 1)))))
      (else (cons b0 (+ i 1))))))

(define (%ctfe-utf8-string-length str)
  (let ((blen (string-length str)))
    (let scan ((i 0) (cp-count 0))
      (if (>= i blen)
          cp-count
          (let ((b0 (char->integer (string-ref str i))))
            (if (< b0 #x80)
                (scan (+ i 1) (+ cp-count 1))
                (let ((step (%ctfe-utf8-step str i blen)))
                  (scan (cdr step) (+ cp-count 1)))))))))

(define (%ctfe-utf8-string-ref str idx)
  (let ((blen (string-length str)))
    (let loop ((i 0) (k 0))
      (if (>= i blen)
          #f
          (let ((b0 (char->integer (string-ref str i))))
            (if (< b0 #x80)
                (if (= k idx)
                    (integer->char b0)
                    (loop (+ i 1) (+ k 1)))
                (let ((step (%ctfe-utf8-step str i blen)))
                  (if (= k idx)
                      (integer->char (car step))
                      (loop (cdr step) (+ k 1))))))))))

(define (ctfe-apply-primitive op args)
  (let ((nargs (length args)))
    (cond
      ;; 0-argument primitives
      ((= nargs 0)
       (case op
         ((+) 0)
         ((*) 1)
         ((list append) '())
         (else *ctfe-failure*)))

      ;; 1-argument primitives
      ((= nargs 1)
       (let ((v (car args)))
         (case op
           ((+) (if (number? v) v *ctfe-failure*))
           ((-) (if (number? v) (let ((r (- 0 v))) (if (ctfe-valid-fixnum? r) r *ctfe-failure*)) *ctfe-failure*))
           ((fxadd1) (if (number? v) (let ((r (+ v 1))) (if (ctfe-valid-fixnum? r) r *ctfe-failure*)) *ctfe-failure*))
           ((fxsub1) (if (number? v) (let ((r (- v 1))) (if (ctfe-valid-fixnum? r) r *ctfe-failure*)) *ctfe-failure*))
           ((abs) (if (number? v) (let ((r (abs v))) (if (ctfe-valid-fixnum? r) r *ctfe-failure*)) *ctfe-failure*))
           ((zero?) (if (number? v) (= v 0) *ctfe-failure*))
           ((not) (if (eq? v #f) #t #f))
           ((null?) (null? v))
           ((pair?) (pair? v))
           ((boolean?) (boolean? v))
           ((number? fixnum? integer? exact? exact-integer? real? rational? complex?)
            (number? v))
           ((char?) (char? v))
           ((symbol?) (symbol? v))
           ((string?) (string? v))
           ((vector?) (vector? v))
           ((list?) (list? v))
           ((list) (list v))
           ((append) v)
           ((car) (if (pair? v) (car v) *ctfe-failure*))
           ((cdr) (if (pair? v) (cdr v) *ctfe-failure*))
           ((caar) (if (and (pair? v) (pair? (car v))) (caar v) *ctfe-failure*))
           ((cadr) (if (and (pair? v) (pair? (cdr v))) (cadr v) *ctfe-failure*))
           ((cdar) (if (and (pair? v) (pair? (car v))) (cdar v) *ctfe-failure*))
           ((cddr) (if (and (pair? v) (pair? (cdr v))) (cddr v) *ctfe-failure*))
           ((caddr) (if (and (pair? v) (pair? (cdr v)) (pair? (cddr v))) (caddr v) *ctfe-failure*))
           ((cdddr) (if (and (pair? v) (pair? (cdr v)) (pair? (cddr v))) (cdddr v) *ctfe-failure*))
           ((cadddr) (if (and (pair? v) (pair? (cdr v)) (pair? (cddr v)) (pair? (cdddr v))) (cadddr v) *ctfe-failure*))
           ((length) (if (list? v) (length v) *ctfe-failure*))
           ((reverse) (if (list? v) (reverse v) *ctfe-failure*))
           ((bitwise-not) (if (number? v) (ctfe-bitwise-not v) *ctfe-failure*))
           ((char->integer) (if (char? v) (char->integer v) *ctfe-failure*))
           ((integer->char) (if (and (number? v) (>= v 0) (<= v #x10ffff)) (integer->char v) *ctfe-failure*))
           ((string-length) (if (string? v) (%ctfe-utf8-string-length v) *ctfe-failure*))
           ((vector-length) (if (vector? v) (vector-length v) *ctfe-failure*))
           ((guest-pack-fixnum) (if (number? v) (guest-pack-fixnum v) *ctfe-failure*))
           ((guest-unpack-fixnum) (if (number? v) (guest-unpack-fixnum v) *ctfe-failure*))
           ((guest-fixnum?) (if (number? v) (guest-fixnum? v) *ctfe-failure*))
           ((guest-tag-of) (if (number? v) (guest-tag-of v) *ctfe-failure*))
           ((guest-pair?) (if (number? v) (guest-pair? v) *ctfe-failure*))
           ((guest-symbol?) (if (number? v) (guest-symbol? v) *ctfe-failure*))
           ((guest-closure?) (if (number? v) (guest-closure? v) *ctfe-failure*))
           ((guest-vector?) (if (number? v) (guest-vector? v) *ctfe-failure*))
           ((guest-instance?) (if (number? v) (guest-instance? v) *ctfe-failure*))
           ((guest-flonum-ptr?) (if (number? v) (guest-flonum-ptr? v) *ctfe-failure*))
           ((guest-pack-special) (if (number? v) (guest-pack-special v) *ctfe-failure*))
           ((guest-unpack-special) (if (number? v) (guest-unpack-special v) *ctfe-failure*))
           ((guest-special?) (if (number? v) (guest-special? v) *ctfe-failure*))
           ((nan-box-int32) (if (number? v) (nan-box-int32 v) *ctfe-failure*))
           ((nan-unbox-int32) (if (number? v) (nan-unbox-int32 v) *ctfe-failure*))
           ((nan-is-int32?) (if (number? v) (nan-is-int32? v) *ctfe-failure*))
           ((nan-box-pointer) (if (number? v) (nan-box-pointer v) *ctfe-failure*))
           ((nan-unbox-pointer) (if (number? v) (nan-unbox-pointer v) *ctfe-failure*))
           ((nan-is-pointer?) (if (number? v) (nan-is-pointer? v) *ctfe-failure*))
           ((nan-box-special) (if (number? v) (nan-box-special v) *ctfe-failure*))
           ((nan-unbox-special) (if (number? v) (nan-unbox-special v) *ctfe-failure*))
           ((nan-is-special?) (if (number? v) (nan-is-special? v) *ctfe-failure*))
           ((nan-box-flonum) (nan-box-flonum v))
           ((nan-unbox-flonum) (nan-unbox-flonum v))
           ((nan-is-flonum?) (nan-is-flonum? v))
           (else *ctfe-failure*))))

      ;; 2-argument primitives
      ((= nargs 2)
       (let ((v1 (car args))
             (v2 (cadr args)))
         (case op
           ((+ fx+) (if (and (number? v1) (number? v2)) (let ((r (+ v1 v2))) (if (ctfe-valid-fixnum? r) r *ctfe-failure*)) *ctfe-failure*))
           ((- fx-) (if (and (number? v1) (number? v2)) (let ((r (- v1 v2))) (if (ctfe-valid-fixnum? r) r *ctfe-failure*)) *ctfe-failure*))
           ((* fx*) (if (and (number? v1) (number? v2)) (let ((r (* v1 v2))) (if (ctfe-valid-fixnum? r) r *ctfe-failure*)) *ctfe-failure*))
           ((quotient)
            (if (and (integer? v1) (integer? v2) (not (= v2 0)))
                (let ((r (quotient v1 v2)))
                  (if (ctfe-valid-fixnum? r) r *ctfe-failure*))
                *ctfe-failure*))
           ((/)
            (if (and (integer? v1) (integer? v2) (not (= v2 0)) (= (modulo v1 v2) 0))
                (let ((r (quotient v1 v2)))
                  (if (ctfe-valid-fixnum? r) r *ctfe-failure*))
                *ctfe-failure*))
           ((modulo)
            (if (and (number? v1) (number? v2) (not (= v2 0)))
                (let ((r (modulo v1 v2)))
                  (if (ctfe-valid-fixnum? r) r *ctfe-failure*))
                *ctfe-failure*))
           ((remainder)
            (if (and (number? v1) (number? v2) (not (= v2 0)))
                (let ((r (remainder v1 v2)))
                  (if (ctfe-valid-fixnum? r) r *ctfe-failure*))
                *ctfe-failure*))
           ((min) (if (and (number? v1) (number? v2)) (min v1 v2) *ctfe-failure*))
           ((max) (if (and (number? v1) (number? v2)) (max v1 v2) *ctfe-failure*))
           ((=) (if (and (number? v1) (number? v2)) (= v1 v2) *ctfe-failure*))
           ((<) (if (and (number? v1) (number? v2)) (< v1 v2) *ctfe-failure*))
           ((<=) (if (and (number? v1) (number? v2)) (<= v1 v2) *ctfe-failure*))
           ((>) (if (and (number? v1) (number? v2)) (> v1 v2) *ctfe-failure*))
           ((>=) (if (and (number? v1) (number? v2)) (>= v1 v2) *ctfe-failure*))
           ((eq? eqv?) (eq? v1 v2))
           ((equal?) (equal? v1 v2))
           ((char=?) (if (and (char? v1) (char? v2)) (char=? v1 v2) *ctfe-failure*))
           ((char<?) (if (and (char? v1) (char? v2)) (char<? v1 v2) *ctfe-failure*))
           ((char<=?) (if (and (char? v1) (char? v2)) (char<=? v1 v2) *ctfe-failure*))
           ((char>?) (if (and (char? v1) (char? v2)) (char>? v1 v2) *ctfe-failure*))
           ((char>=?) (if (and (char? v1) (char? v2)) (char>=? v1 v2) *ctfe-failure*))
           ((string=?) (if (and (string? v1) (string? v2)) (string=? v1 v2) *ctfe-failure*))
           ((string-ref)
            (if (and (string? v1) (number? v2) (>= v2 0))
                (or (%ctfe-utf8-string-ref v1 v2) *ctfe-failure*)
                *ctfe-failure*))
           ((vector-ref)
            (if (and (vector? v1) (number? v2) (>= v2 0) (< v2 (vector-length v1)))
                (vector-ref v1 v2)
                *ctfe-failure*))
           ((boolean=?) (if (and (boolean? v1) (boolean? v2)) (eq? v1 v2) *ctfe-failure*))
           ((symbol=?) (if (and (symbol? v1) (symbol? v2)) (eq? v1 v2) *ctfe-failure*))
           ((cons) (cons v1 v2))
           ((list) (list v1 v2))
           ((list-ref)
            (if (and (list? v1) (number? v2) (>= v2 0))
                (let loop ((l v1) (i v2))
                  (cond
                    ((not (pair? l)) *ctfe-failure*)
                    ((= i 0) (car l))
                    (else (loop (cdr l) (- i 1)))))
                *ctfe-failure*))
           ((append) (if (list? v1) (append v1 v2) *ctfe-failure*))
           ((assq) (if (list? v2) (assq v1 v2) *ctfe-failure*))
           ((memq) (if (list? v2) (memq v1 v2) *ctfe-failure*))
           ((bitwise-and) (if (and (number? v1) (number? v2)) (ctfe-bitwise-and v1 v2) *ctfe-failure*))
           ((bitwise-ior) (if (and (number? v1) (number? v2)) (ctfe-bitwise-ior v1 v2) *ctfe-failure*))
           ((bitwise-xor) (if (and (number? v1) (number? v2)) (ctfe-bitwise-xor v1 v2) *ctfe-failure*))
           ((arithmetic-shift) (if (and (number? v1) (number? v2)) (ctfe-arithmetic-shift v1 v2) *ctfe-failure*))
           ((guest-pack-pointer) (if (and (number? v1) (number? v2)) (guest-pack-pointer v1 v2) *ctfe-failure*))
           ((guest-unpack-pointer) (if (and (number? v1) (number? v2)) (guest-unpack-pointer v1 v2) *ctfe-failure*))
           ((guest-pointer-of-tag?) (if (and (number? v1) (number? v2)) (guest-pointer-of-tag? v1 v2) *ctfe-failure*))
           (else *ctfe-failure*))))

      ;; 3 or more arguments (variadic reduction)
      ((> nargs 2)
       (case op
         ((+)
          (let loop ((rest args) (acc 0))
            (cond
              ((null? rest) acc)
              ((number? (car rest))
               (let ((next (+ acc (car rest))))
                 (if (ctfe-valid-fixnum? next)
                     (loop (cdr rest) next)
                     *ctfe-failure*)))
              (else *ctfe-failure*))))
         ((*)
          (let loop ((rest args) (acc 1))
            (cond
              ((null? rest) acc)
              ((number? (car rest))
               (let ((next (* acc (car rest))))
                 (if (ctfe-valid-fixnum? next)
                     (loop (cdr rest) next)
                     *ctfe-failure*)))
              (else *ctfe-failure*))))
         ((min)
          (let loop ((rest (cdr args)) (acc (car args)))
            (cond
              ((not (number? acc)) *ctfe-failure*)
              ((null? rest) acc)
              ((number? (car rest)) (loop (cdr rest) (min acc (car rest))))
              (else *ctfe-failure*))))
         ((max)
          (let loop ((rest (cdr args)) (acc (car args)))
            (cond
              ((not (number? acc)) *ctfe-failure*)
              ((null? rest) acc)
              ((number? (car rest)) (loop (cdr rest) (max acc (car rest))))
              (else *ctfe-failure*))))
         ((list) args)
         ((substring)
          (if (and (= nargs 3)
                   (string? (car args))
                   (number? (cadr args))
                   (number? (caddr args))
                   (>= (cadr args) 0)
                   (<= (cadr args) (caddr args))
                   (<= (caddr args) (string-length (car args))))
              (substring (car args) (cadr args) (caddr args))
              *ctfe-failure*))
         (else *ctfe-failure*)))

      (else *ctfe-failure*))))

;;; -----------------------------------------------------------------------
;;; Consolidated CTFE Evaluator (Delegates directly to eval-in-stage via Now-Dict)
;;; Conforms to DSN-33-03 §3.6 Single-Source Semantic Oracle & Issue #888
;;; -----------------------------------------------------------------------

(define (ctfe-eval expr env fuel depth)
  (let ((prev-elided (car *ctfe-fuel-elided-active*)))
    (set-car! *ctfe-fuel-elided-active* #f)
    (set-car! *ctfe-elided-steps* 0)
    (let* ((now-d (make-now-dict))
           (res (eval-in-stage now-d env expr fuel depth)))
      (set-car! *ctfe-fuel-elided-active* prev-elided)
      (cond
        ((stage-csp-error? res) *ctfe-failure*)
        ((stage-val? res)
         (let ((payload (stage-val-payload res)))
           (if (and (number? payload) (not (ctfe-valid-fixnum? payload)))
               *ctfe-failure*
               payload)))
        (else *ctfe-failure*)))))

;;; -----------------------------------------------------------------------
;;; Public API: eval-in-language & ctfe-try-reduce
;;; -----------------------------------------------------------------------

;;; Evaluates an expression within a specific Nanopass language context.
;;; Returns the reduced AST node if fully evaluated to a constant, or #f if unreduced.
(define (eval-in-language-opt lang expr env step-limit depth-limit)
  (let* ((fuel (if step-limit step-limit *ctfe-default-step-limit*))
         (depth (if depth-limit depth-limit *ctfe-default-depth-limit*))
         (custom-eval (lookup-language-evaluator lang)))
    (if custom-eval
        (custom-eval expr env fuel depth)
        (let ((result (ctfe-eval expr env fuel depth)))
          (if (ctfe-failure? result)
              #f
              (val->ast-const result))))))

(define (eval-in-language lang expr)
  (eval-in-language-opt lang expr (ctfe-env-empty) *ctfe-default-step-limit* *ctfe-default-depth-limit*))

;;; Helper to safely attempt CTFE reduction on an AST expression.
;;; Returns the reduced constant AST node on success, or #f on failure.
(define (ctfe-try-reduce expr)
  (if (and (pure-expr? expr)
           (null? (free-vars expr '())))
      (eval-in-language 'L_core expr)
      #f))

;;; -----------------------------------------------------------------------
;;; Default Language Evaluator Registrations
;;; -----------------------------------------------------------------------

(register-language-evaluator! 'L_core
  (lambda (expr env fuel depth)
    (let ((res (ctfe-eval expr env fuel depth)))
      (if (ctfe-failure? res)
          #f
          (val->ast-const res)))))

(register-language-evaluator! 'Scheme
  (lambda (expr env fuel depth)
    (let ((res (ctfe-eval expr env fuel depth)))
      (if (ctfe-failure? res)
          #f
          (val->ast-const res)))))

;;; =======================================================================
;;; Stage-Polymorphic Dictionary Framework (DSN-33-03 §3.1, §3.2, §3.3, §3.7)
;;; Conforms to Futamura Projection, No-set! & Fixed-Arity self-hosting rules
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 1. <stage-dict> Record Definition
;;; -----------------------------------------------------------------------

(define-record-type <stage-dict>
  (%make-stage-dict-raw name stage-level apply-prim-1 apply-prim-2 apply-prim-3 apply-prim-4
                        bind-let emit-if emit-call lift-val signal-csp-error)
  stage-dict?
  (name             stage-dict-name)
  (stage-level      stage-dict-stage-level)
  (apply-prim-1     stage-dict-apply-prim-1)
  (apply-prim-2     stage-dict-apply-prim-2)
  (apply-prim-3     stage-dict-apply-prim-3)
  (apply-prim-4     stage-dict-apply-prim-4)
  (bind-let         stage-dict-bind-let)
  (emit-if          stage-dict-emit-if)
  (emit-call        stage-dict-emit-call)
  (lift-val         stage-dict-lift-val)
  (signal-csp-error stage-dict-signal-csp-error))

(define (stage-dict-now? dict)
  (eq? (stage-dict-name dict) 'now))

(define (stage-dict-later? dict)
  (eq? (stage-dict-name dict) 'later))

;;; -----------------------------------------------------------------------
;;; 2. Convenience Invocation Wrappers
;;; -----------------------------------------------------------------------

(define (stage-apply-prim-1 dict op arg1)
  ((stage-dict-apply-prim-1 dict) dict op arg1))

(define (stage-apply-prim-2 dict op arg1 arg2)
  ((stage-dict-apply-prim-2 dict) dict op arg1 arg2))

(define (stage-apply-prim-3 dict op arg1 arg2 arg3)
  ((stage-dict-apply-prim-3 dict) dict op arg1 arg2 arg3))

(define (stage-apply-prim-4 dict op arg1 arg2 arg3 arg4)
  ((stage-dict-apply-prim-4 dict) dict op arg1 arg2 arg3 arg4))

(define (stage-bind-let dict var rhs body-thunk)
  ((stage-dict-bind-let dict) dict var rhs body-thunk))

(define (stage-emit-if dict test-val then-thunk else-thunk)
  ((stage-dict-emit-if dict) dict test-val then-thunk else-thunk))

(define (stage-emit-call dict callee args)
  ((stage-dict-emit-call dict) dict callee args))

(define (stage-lift-val dict val loc)
  ((stage-dict-lift-val dict) dict val loc))

(define (stage-signal-csp-error dict reason loc)
  ((stage-dict-signal-csp-error dict) dict reason loc))

;;; -----------------------------------------------------------------------
;;; 3. Temporary Variable Generator for Later Dictionaries
;;; Uses cons cell counter to satisfy No-set! self-hosting rules
;;; -----------------------------------------------------------------------

(define (make-temp-var-generator prefix)
  (let ((counter (cons 0 '())))
    (lambda ()
      (let ((id (car counter)))
        (set-car! counter (+ id 1))
        (string->symbol (string-append prefix (number->string id)))))))

;;; -----------------------------------------------------------------------
;;; 4. Default CSP Error Reporter & Dual-Span Diagnostic Generator
;;; Conforms to DSN-33-03 §4.2, §4.3 & DSN-33-02 §3.4
;;; -----------------------------------------------------------------------

(define (csp-normalize-span sp)
  (cond
    ;; <source-span> record
    ((source-span? sp)
     (list (cons 'file (span-file sp))
           (cons 'line (span-start-line sp))
           (cons 'column (span-start-col sp))))
    ;; Association list ((file . ...) (line . ...) (column . ...))
    ((and (pair? sp) (pair? (car sp)) (assq 'file sp))
     sp)
    ;; List format (span file line col) or (file line col)
    ((and (pair? sp) (eq? (car sp) 'span) (>= (length sp) 4))
     (list (cons 'file (cadr sp))
           (cons 'line (caddr sp))
           (cons 'column (cadddr sp))))
    ((and (pair? sp) (= (length sp) 3) (string? (car sp)))
     (list (cons 'file (car sp))
           (cons 'line (cadr sp))
           (cons 'column (caddr sp))))
    ;; String format (e.g. "path/to/file")
    ((and (string? sp) (> (string-length sp) 0))
     (list (cons 'file sp)
           (cons 'line 0)
           (cons 'column 0)))
    ;; Fallback
    (else
     '((file . "unknown")
       (line . 0)
       (column . 0)))))

(define (csp-extract-dual-spans loc)
  (let* ((guest-raw
          (cond
            ((stage-val? loc) (stage-val-guest-span loc))
            ((and (pair? loc) (assq 'guest loc)) (cdr (assq 'guest loc)))
            (else #f)))
         (host-raw
          (cond
            ((stage-val? loc) (stage-val-host-span loc))
            ((and (pair? loc) (assq 'host loc)) (cdr (assq 'host loc)))
            ((source-span? loc) loc)
            (else #f))))
    (list (cons 'guest-span (csp-normalize-span guest-raw))
          (cons 'host-span (csp-normalize-span host-raw)))))

(define (csp-resolve-rule-info dict reason loc)
  (case reason
    ((illegal-mutable-lift)
     (list "CSP-001-ILLEGAL-MUTABLE-LIFT"
           "Prohibited cross-stage lift of mutable object to residual code."
           '((variable . #f)
             (source-stage . 1)
             (target-stage . 0)
             (binding-time . dynamic)
             (inferred-type . mutable-cell))
           "Use immutable values or explicit runtime bump-pointer allocation."))

    ((illegal-continuation-lift)
     (list "CSP-002-ILLEGAL-CONTINUATION-LIFT"
           "Prohibited cross-stage lift of host continuation to residual code."
           '((variable . #f)
             (source-stage . 1)
             (target-stage . 0)
             (binding-time . dynamic)
             (inferred-type . continuation))
           "Delimit continuations to current stage or represent as residual closures."))

    ((illegal-procedure-lift)
     (list "CSP-003-OPAQUE-PROCEDURE-LIFT"
           "Prohibited cross-stage lift of opaque host procedure to residual code."
           '((variable . #f)
             (source-stage . 1)
             (target-stage . 0)
             (binding-time . dynamic)
             (inferred-type . opaque-procedure))
           "Define functions as residual lambda expressions or use defmacro."))

    ((now-stage-cannot-evaluate-dynamic)
     (list "CSP-004-NOW-STAGE-CANNOT-EVALUATE-DYNAMIC"
           "Now stage cannot evaluate dynamic or partially-static expressions."
           '((source-stage . 1)
             (target-stage . 1)
             (binding-time . dynamic))
           "Defer evaluation to Later stage or eliminate dynamic dependencies."))

    ((ctfe-fuel-exhausted)
     (list "CSP-005-RESOURCE-BOUND-FUEL-EXHAUSTED"
           "Compile-time evaluation exceeded maximum fuel limit (CWE-400 guard)."
           '((resource . fuel)
             (limit-exceeded . #t))
           "Increase compile-time fuel or restructure recursion into tail-call loops."))

    ((ctfe-depth-overflow)
     (list "CSP-006-RESOURCE-BOUND-DEPTH-OVERFLOW"
           "Compile-time evaluation exceeded maximum stack depth (CWE-400 guard)."
           '((resource . depth)
             (limit-exceeded . #t))
           "Increase recursion depth limit or flatten nested expressions."))

    ((invalid-negative-stage-level)
     (list "CSP-007-INVALID-NEGATIVE-STAGE-LEVEL"
           "Encountered invalid negative stage level transition."
           '((stage-level . invalid))
           "Ensure stage level is non-negative."))

    (else
     (list "CSP-099-GENERAL-STAGE-ERROR"
           "Stage evaluation error."
           (list (cons 'reason reason))
           "Check stage constraints and bindings."))))

(define (make-compiler-diagnostic-sexpr dict reason loc)
  (let* ((rule-info (csp-resolve-rule-info dict reason loc))
         (rule (car rule-info))
         (msg (cadr rule-info))
         (details (caddr rule-info))
         (remediation (cadddr rule-info))
         (spans (csp-extract-dual-spans loc)))
    (list 'compiler-diagnostic
          (list 'version "1.0")
          (list 'severity 'error)
          (list 'phase "bta-csp-guard")
          (list 'rule rule)
          (list 'message msg)
          (list 'details details)
          (list 'provenance spans)
          (list 'remediation remediation))))

(define (default-stage-csp-error-reporter dict reason loc)
  (let ((diag (make-compiler-diagnostic-sexpr dict reason loc)))
    (cons '%stage-csp-error (cons reason (cons loc (cons diag '()))))))

(define (stage-csp-error? x)
  (and (pair? x)
       (or (eq? (car x) '%stage-csp-error)
           (eq? (car x) 'compiler-diagnostic))))

(define (stage-csp-error-reason err)
  (cond
    ((not (stage-csp-error? err)) #f)
    ((eq? (car err) '%stage-csp-error) (cadr err))
    ((eq? (car err) 'compiler-diagnostic)
     (let ((rule-entry (assq 'rule (cdr err))))
       (if rule-entry (cadr rule-entry) 'unknown-csp-error)))
    (else #f)))

(define (stage-csp-error-diagnostic err)
  (cond
    ((not (stage-csp-error? err)) #f)
    ((eq? (car err) 'compiler-diagnostic) err)
    ((and (pair? (cddr err)) (pair? (cdddr err)))
     (cadddr err))
    (else
     (make-compiler-diagnostic-sexpr (make-now-dict) (cadr err) (cddr err)))))

(define (stage-box? x)
  (and (pair? x) (eq? (car x) '%box) (pair? (cdr x))))

(define (stage-continuation? x)
  (and (pair? x) (eq? (car x) '%continuation)))

(define (csp-classify-lift-violation val)
  (cond
    ;; 1. Mutable cell (Box) -> CSP-001
    ((stage-box? val)
     'illegal-mutable-lift)

    ;; 2. Host Continuation -> CSP-002
    ((stage-continuation? val)
     'illegal-continuation-lift)

    ;; 3. Pair / List recursive check (must precede procedure? on shared tag 0x1)
    ((pair? val)
     (let ((car-viol (csp-classify-lift-violation (car val))))
       (if car-viol
           car-viol
           (csp-classify-lift-violation (cdr val)))))

    ;; 4. Opaque Host Procedure / Native Closure -> CSP-003
    ((procedure? val)
     'illegal-procedure-lift)

    ;; 5. Valid lift targets
    (else #f)))

(define (csp-valid-lift-target? val)
  (not (csp-classify-lift-violation val)))

;;; -----------------------------------------------------------------------
;;; 5. Now Dictionary (Immediate Evaluation & Ground Truth Oracle)
;;; -----------------------------------------------------------------------

(define (now-dict-apply-prim-1 dict op a)
  (cond
    ((eq? op 'abs) (if (number? a) (%ctfe-num-guard (if (< a 0) (- 0 a) a)) *ctfe-failure*))
    ((eq? op 'not) (if a #f #t))
    ((eq? op 'null?) (null? a))
    ((eq? op 'pair?) (pair? a))
    ((eq? op 'number?) (number? a))
    ((eq? op 'boolean?) (boolean? a))
    ((eq? op 'symbol?) (symbol? a))
    ((eq? op 'string?) (string? a))
    ((eq? op 'vector?) (vector? a))
    ((eq? op 'list) (list a))
    ((eq? op 'char?) (char? a))
    ((eq? op 'zero?) (if (number? a) (= a 0) *ctfe-failure*))
    ((eq? op 'car) (if (pair? a) (car a) *ctfe-failure*))
    ((eq? op 'cdr) (if (pair? a) (cdr a) *ctfe-failure*))
    ((eq? op 'caar) (if (and (pair? a) (pair? (car a))) (caar a) *ctfe-failure*))
    ((eq? op 'cadr) (if (and (pair? a) (pair? (cdr a))) (cadr a) *ctfe-failure*))
    ((eq? op 'cdar) (if (and (pair? a) (pair? (car a))) (cdar a) *ctfe-failure*))
    ((eq? op 'cddr) (if (and (pair? a) (pair? (cdr a))) (cddr a) *ctfe-failure*))
    ((eq? op 'caddr) (if (and (pair? a) (pair? (cdr a)) (pair? (cddr a))) (caddr a) *ctfe-failure*))
    ((eq? op 'cdddr) (if (and (pair? a) (pair? (cdr a)) (pair? (cddr a))) (cdddr a) *ctfe-failure*))
    ((eq? op 'cadddr) (if (and (pair? a) (pair? (cdr a)) (pair? (cddr a)) (pair? (cdddr a))) (cadddr a) *ctfe-failure*))
    ((eq? op 'length) (if (list? a) (length a) *ctfe-failure*))
    ((eq? op 'reverse) (if (list? a) (reverse a) *ctfe-failure*))
    ((eq? op '-) (if (number? a) (%ctfe-num-guard (- 0 a)) *ctfe-failure*))
    ((eq? op 'string-length) (if (string? a) (%ctfe-utf8-string-length a) *ctfe-failure*))
    ((eq? op 'char->integer) (if (char? a) (char->integer a) *ctfe-failure*))
    ((eq? op 'integer->char) (if (and (number? a) (>= a 0) (<= a #x10ffff)) (integer->char a) *ctfe-failure*))
    ((eq? op 'vector-length) (if (vector? a) (vector-length a) *ctfe-failure*))
    ((eq? op 'bitwise-not) (if (number? a) (ctfe-bitwise-not a) *ctfe-failure*))
    (else *ctfe-failure*)))

(define (now-dict-apply-prim-2 dict op a b)
  (cond
    ((eq? op '+) (if (and (number? a) (number? b)) (%ctfe-num-guard (+ a b)) *ctfe-failure*))
    ((eq? op '-) (if (and (number? a) (number? b)) (%ctfe-num-guard (- a b)) *ctfe-failure*))
    ((eq? op '*) (if (and (number? a) (number? b)) (%ctfe-num-guard (* a b)) *ctfe-failure*))
    ((eq? op 'quotient)
     (if (and (integer? a) (integer? b) (not (= b 0))) (%ctfe-num-guard (quotient a b)) *ctfe-failure*))
    ((eq? op '/)
     (if (and (integer? a) (integer? b) (not (= b 0)) (= (modulo a b) 0))
         (%ctfe-num-guard (quotient a b))
         *ctfe-failure*))
    ((eq? op 'modulo)
     (if (and (number? a) (number? b) (not (= b 0))) (%ctfe-num-guard (modulo a b)) *ctfe-failure*))
    ((eq? op 'remainder)
     (if (and (number? a) (number? b) (not (= b 0))) (%ctfe-num-guard (remainder a b)) *ctfe-failure*))
    ((eq? op 'min) (if (and (number? a) (number? b)) (min a b) *ctfe-failure*))
    ((eq? op 'max) (if (and (number? a) (number? b)) (max a b) *ctfe-failure*))
    ((eq? op '=) (if (and (number? a) (number? b)) (= a b) *ctfe-failure*))
    ((eq? op '<) (if (and (number? a) (number? b)) (< a b) *ctfe-failure*))
    ((eq? op '<=) (if (and (number? a) (number? b)) (<= a b) *ctfe-failure*))
    ((eq? op '>) (if (and (number? a) (number? b)) (> a b) *ctfe-failure*))
    ((eq? op '>=) (if (and (number? a) (number? b)) (>= a b) *ctfe-failure*))
    ((eq? op 'eq?) (eq? a b))
    ((eq? op 'equal?) (equal? a b))
    ((eq? op 'char=?) (if (and (char? a) (char? b)) (char=? a b) *ctfe-failure*))
    ((eq? op 'char<?) (if (and (char? a) (char? b)) (char<? a b) *ctfe-failure*))
    ((eq? op 'char<=?) (if (and (char? a) (char? b)) (char<=? a b) *ctfe-failure*))
    ((eq? op 'char>?) (if (and (char? a) (char? b)) (char>? a b) *ctfe-failure*))
    ((eq? op 'char>=?) (if (and (char? a) (char? b)) (char>=? a b) *ctfe-failure*))
    ((eq? op 'string=?) (if (and (string? a) (string? b)) (string=? a b) *ctfe-failure*))
    ((eq? op 'boolean=?) (if (and (boolean? a) (boolean? b)) (eq? a b) *ctfe-failure*))
    ((eq? op 'symbol=?) (if (and (symbol? a) (symbol? b)) (eq? a b) *ctfe-failure*))
    ((eq? op 'string-ref) (if (and (string? a) (number? b) (>= b 0))
                              (or (%ctfe-utf8-string-ref a b) *ctfe-failure*)
                              *ctfe-failure*))
    ((eq? op 'vector-ref) (if (and (vector? a) (number? b) (>= b 0) (< b (vector-length a)))
                              (vector-ref a b)
                              *ctfe-failure*))
    ((eq? op 'cons) (cons a b))
    ((eq? op 'list) (list a b))
    ((eq? op 'list-ref)
     (if (and (list? a) (number? b) (>= b 0))
         (let loop ((l a) (i b))
           (cond
             ((not (pair? l)) *ctfe-failure*)
             ((= i 0) (car l))
             (else (loop (cdr l) (- i 1)))))
         *ctfe-failure*))
    ((eq? op 'assq) (if (list? b) (assq a b) *ctfe-failure*))
    ((eq? op 'memq) (if (list? b) (memq a b) *ctfe-failure*))
    ((eq? op 'bitwise-and) (ctfe-bitwise-and a b))
    ((eq? op 'bitwise-ior) (ctfe-bitwise-ior a b))
    ((eq? op 'bitwise-xor) (ctfe-bitwise-xor a b))
    ((eq? op 'arithmetic-shift) (ctfe-arithmetic-shift a b))
    (else *ctfe-failure*)))

(define (now-dict-apply-prim-3 dict op a b c)
  (cond
    ((eq? op 'vector-ref) (if (and (vector? a) (number? b) (>= b 0) (< b (vector-length a)))
                              (vector-ref a b)
                              *ctfe-failure*))
    ((eq? op 'string-ref) (if (and (string? a) (number? b) (>= b 0))
                              (or (%ctfe-utf8-string-ref a b) *ctfe-failure*)
                              *ctfe-failure*))
    ((eq? op 'substring) (if (and (string? a) (number? b) (number? c)
                                  (>= b 0) (<= b c) (<= c (string-length a)))
                             (substring a b c)
                             *ctfe-failure*))
    (else *ctfe-failure*)))

(define (now-dict-apply-prim-4 dict op a b c d)
  *ctfe-failure*)

(define (now-dict-bind-let dict var rhs-val body-thunk)
  ;; For Now dict, body-thunk is invoked directly
  (body-thunk))

(define (now-dict-emit-if dict test-val then-thunk else-thunk)
  ;; Immediate condition evaluation: dead-code branch is completely skipped!
  (if (and (boolean? test-val) (not test-val))
      (else-thunk)
      (if test-val
          (then-thunk)
          (else-thunk))))

(define (now-dict-emit-call dict callee-proc arg-vals)
  ;; Immediate closure invocation (check tagged pair before procedure? under tag 0x1)
  (cond
    ((and (pair? callee-proc) (eq? (car callee-proc) '%ctfe-closure))
     (let* ((params (cadr callee-proc))
            (body (caddr callee-proc))
            (cenv (cadddr callee-proc))
            (fn-name (if (pair? (cddddr callee-proc)) (car (cddddr callee-proc)) #f))
            (rec-specs (if (and (pair? (cddddr callee-proc)) (pair? (cdr (cddddr callee-proc))))
                           (cadr (cddddr callee-proc))
                           #f)))
       (if (= (length params) (length arg-vals))
           (let* ((rec-env (if rec-specs
                               (let bind-r ((rs rec-specs) (ce cenv))
                                 (if (null? rs)
                                     ce
                                     (let ((r (car rs)))
                                       (bind-r (cdr rs)
                                               (ctfe-env-extend ce (car r)
                                                                (list '%ctfe-closure (cadr r) (caddr r) cenv (car r) rec-specs))))))
                               (if fn-name (ctfe-env-extend cenv fn-name callee-proc) cenv)))
                  (call-env (ctfe-env-extend* rec-env params arg-vals)))
             (ctfe-eval body call-env *ctfe-default-step-limit* *ctfe-default-depth-limit*))
           *ctfe-failure*)))
    ((procedure? callee-proc)
     (let ((n (length arg-vals)))
       (cond
         ((= n 0) (callee-proc))
         ((= n 1) (callee-proc (car arg-vals)))
         ((= n 2) (callee-proc (car arg-vals) (cadr arg-vals)))
         ((= n 3) (callee-proc (car arg-vals) (cadr arg-vals) (caddr arg-vals)))
         ((= n 4) (callee-proc (car arg-vals) (cadr arg-vals) (caddr arg-vals) (cadddr arg-vals)))
         (else *ctfe-failure*))))
    (else *ctfe-failure*)))

(define (now-dict-lift-val dict val loc)
  ;; In Now stage, lifting is an identity operation
  val)

(define *now-dict-singleton*
  (%make-stage-dict-raw
    'now
    1
    now-dict-apply-prim-1
    now-dict-apply-prim-2
    now-dict-apply-prim-3
    now-dict-apply-prim-4
    now-dict-bind-let
    now-dict-emit-if
    now-dict-emit-call
    now-dict-lift-val
    default-stage-csp-error-reporter))

(define (make-now-dict)
  *now-dict-singleton*)

;;; -----------------------------------------------------------------------
;;; 6. Later Dictionary (Residualization & MIR-ANF Node Emitter)
;;; -----------------------------------------------------------------------

(define (later-dict-apply-prim-1 dict op a)
  (list op a))

(define (later-dict-apply-prim-2 dict op a b)
  (list op a b))

(define (later-dict-apply-prim-3 dict op a b c)
  (list op a b c))

(define (later-dict-apply-prim-4 dict op a b c d)
  (list op a b c d))

(define (later-dict-bind-let dict var rhs-expr body-thunk)
  (let ((body-expr (body-thunk)))
    (list 'let-anf (list (list var rhs-expr)) body-expr)))

(define (later-dict-emit-if dict test-expr then-thunk else-thunk)
  (let ((then-branch (then-thunk))
        (else-branch (else-thunk)))
    (list 'if-anf test-expr then-branch else-branch)))

(define (later-dict-emit-call dict callee-expr arg-exprs)
  (cons 'call-anf (cons callee-expr arg-exprs)))

(define (later-dict-lift-val dict val loc)
  (let ((violation (csp-classify-lift-violation val)))
    (if violation
        (stage-signal-csp-error dict violation (or loc val))
        ;; Lift static value into residual literal
        (cond
          ((or (number? val) (boolean? val) (char? val) (string? val)) val)
          ((symbol? val) (list 'quote val))
          ((null? val) (list 'quote '()))
          ((pair? val) (list 'quote val))
          (else (list 'quote val))))))

(define (make-later-dict)
  (%make-stage-dict-raw
    'later
    0
    later-dict-apply-prim-1
    later-dict-apply-prim-2
    later-dict-apply-prim-3
    later-dict-apply-prim-4
    later-dict-bind-let
    later-dict-emit-if
    later-dict-emit-call
    later-dict-lift-val
    default-stage-csp-error-reporter))

;;; =======================================================================
;;; Partially Static Data Structures (PSDS) & Provenance (DSN-33-03 §3.4)
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 7. <stage-val> Record Definition
;;; -----------------------------------------------------------------------

(define-record-type <stage-val>
  (%make-stage-val-raw tag kind payload host-span guest-span)
  stage-val?
  (tag         stage-val-tag)
  (kind        stage-val-kind)
  (payload     stage-val-payload)
  (host-span   stage-val-host-span)
  (guest-span  stage-val-guest-span))

(define (stage-val-pure-static? sv)
  (and (stage-val? sv) (eq? (stage-val-kind sv) 'pure-static)))

(define (stage-val-partially-static? sv)
  (and (stage-val? sv) (eq? (stage-val-kind sv) 'partially-static)))

(define (stage-val-pure-dynamic? sv)
  (and (stage-val? sv) (eq? (stage-val-kind sv) 'pure-dynamic)))

;; Constructor helpers
(define (make-static-val tag payload host-sp guest-sp)
  (%make-stage-val-raw tag 'pure-static payload host-sp guest-sp))

(define *stage-val-true* (make-static-val 'boolean #t #f #f))
(define *stage-val-false* (make-static-val 'boolean #f #f #f))
(define *stage-val-unspecified* (make-static-val 'unspecified #f #f #f))

(define (make-dynamic-val tag payload host-sp guest-sp)
  (%make-stage-val-raw tag 'pure-dynamic payload host-sp guest-sp))

(define (make-psds-val tag payload host-sp guest-sp)
  (%make-stage-val-raw tag 'partially-static payload host-sp guest-sp))

;; Provenance Stack extraction
(define (stage-val-provenance sv)
  (if (stage-val? sv)
      (list (cons 'guest (stage-val-guest-span sv))
            (cons 'host (stage-val-host-span sv)))
      (list (cons 'guest #f) (cons 'host #f))))

;;; -----------------------------------------------------------------------
;;; 8. PSDS Pair Reduction Operations (Static Spine Elimination)
;;; -----------------------------------------------------------------------

(define (stage-cons car-sv cdr-sv host-sp guest-sp)
  (let ((car-static? (stage-val-pure-static? car-sv))
        (cdr-static? (stage-val-pure-static? cdr-sv)))
    (if (and car-static? cdr-static?)
        ;; Both operands are pure-static -> construct pure-static Scheme pair immediately
        (make-static-val
          'pair
          (cons (stage-val-payload car-sv) (stage-val-payload cdr-sv))
          host-sp
          guest-sp)
        ;; At least one operand is dynamic/PSDS -> construct partially-static meta-pair
        (make-psds-val
          'pair
          (cons car-sv cdr-sv)
          host-sp
          guest-sp))))

(define (stage-car dict sv loc)
  (cond
    ((not (stage-val? sv))
     *ctfe-failure*)
    ((stage-val-pure-static? sv)
     (let ((p (stage-val-payload sv)))
       (if (pair? p)
           (make-static-val 'any (car p) loc (stage-val-guest-span sv))
           *ctfe-failure*)))
    ((stage-val-partially-static? sv)
     ;; Static spine: retrieve component directly at compile time!
     ;; Zero residual 'car' instruction emitted!
     (let ((p (stage-val-payload sv)))
       (if (pair? p)
           (car p)
           *ctfe-failure*)))
    ((stage-val-pure-dynamic? sv)
     ;; Pure dynamic: emit residual car ANF instruction
     (let ((res (stage-apply-prim-1 dict 'car (stage-val-payload sv))))
       (make-dynamic-val 'any res loc (stage-val-guest-span sv))))
    (else *ctfe-failure*)))

(define (stage-cdr dict sv loc)
  (cond
    ((not (stage-val? sv))
     *ctfe-failure*)
    ((stage-val-pure-static? sv)
     (let ((p (stage-val-payload sv)))
       (if (pair? p)
           (make-static-val 'any (cdr p) loc (stage-val-guest-span sv))
           *ctfe-failure*)))
    ((stage-val-partially-static? sv)
     ;; Static spine: retrieve component directly at compile time!
     ;; Zero residual 'cdr' instruction emitted!
     (let ((p (stage-val-payload sv)))
       (if (pair? p)
           (cdr p)
           *ctfe-failure*)))
    ((stage-val-pure-dynamic? sv)
     ;; Pure dynamic: emit residual cdr ANF instruction
     (let ((res (stage-apply-prim-1 dict 'cdr (stage-val-payload sv))))
       (make-dynamic-val 'any res loc (stage-val-guest-span sv))))
    (else *ctfe-failure*)))


;;; =======================================================================
;;; Stage-Polymorphic Evaluator Core Loop (DSN-33-03 §2.6, §3.5, §3.7)
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 9. Environment Utilities & Primitive Predicates
;;; -----------------------------------------------------------------------

(define (stage-env-lookup-entry env sym)
  (assq sym env))

(define (stage-env-lookup env sym)
  (let ((entry (assq sym env)))
    (if entry
        (cdr entry)
        #f)))

(define (stage-env-extend env sym val)
  (cons (cons sym val) env))

(define (stage-constant-type expr)
  (cond
    ((number? expr) 'number)
    ((boolean? expr) 'boolean)
    ((char? expr) 'char)
    ((string? expr) 'string)
    ((null? expr) 'null)
    (else 'constant)))

(define (stage-known-primitive? sym)
  (if (memq sym '(+ - * / quotient modulo remainder abs min max
                  not null? pair? boolean? number? symbol? string? char? vector?
                  zero? list?
                  car cdr caar cadr cdar cddr caddr cdddr cadddr length reverse cons list append list-ref
                  assq memq
                  eq? eqv? equal? char=? char<? char<=? char>? char>=?
                  boolean=? symbol=? string=? = < <= > >=
                  bitwise-and bitwise-ior bitwise-xor bitwise-not arithmetic-shift
                  char->integer integer->char string-length substring vector-length
                  vector-ref vector-set! make-vector string-ref
                  local-slot-ref local-slot-set!
                  guest-pack-fixnum guest-unpack-fixnum guest-fixnum?
                  guest-pack-pointer guest-unpack-pointer guest-tag-of
                  guest-pointer-of-tag? guest-pair? guest-symbol? guest-closure?
                  guest-vector? guest-instance? guest-flonum-ptr?
                  guest-pack-special guest-unpack-special guest-special?
                  nan-box-int32 nan-unbox-int32 nan-is-int32?
                  nan-box-pointer nan-unbox-pointer nan-is-pointer?
                  nan-box-special nan-unbox-special nan-is-special?
                  nan-box-flonum nan-unbox-flonum nan-is-flonum?
                  fx+ fx- fx* fxadd1 fxsub1
                  display write newline))
      #t
      #f))

(define (stage-pure-effect-free? sym)
  (if (memq sym '(+ - * abs not null? pair? boolean? number? symbol? string? char? vector?
                  zero? list? caddr cdddr cadddr length reverse cons list append list-ref
                  assq memq
                  eq? eqv? equal? char=? char<? char<=? char>? char>=?
                  boolean=? symbol=? string=? = < <= > >=
                  bitwise-and bitwise-ior bitwise-xor bitwise-not arithmetic-shift
                  char->integer integer->char string-length string-ref substring vector-length
                  vector-ref make-vector local-slot-ref
                  guest-pack-fixnum guest-unpack-fixnum guest-fixnum?
                  guest-pack-pointer guest-unpack-pointer guest-tag-of
                  guest-pointer-of-tag? guest-pair? guest-symbol? guest-closure?
                  guest-vector? guest-instance? guest-flonum-ptr?
                  guest-pack-special guest-unpack-special guest-special?
                  nan-box-int32 nan-unbox-int32 nan-is-int32?
                  nan-box-pointer nan-unbox-pointer nan-is-pointer?
                  nan-box-special nan-unbox-special nan-is-special?
                  nan-box-flonum nan-unbox-flonum nan-is-flonum?
                  fx+ fx- fx* fxadd1 fxsub1))
      #t
      #f))

(define (stage-potentially-trapping-prim? sym)
  (if (memq sym '(/ quotient modulo remainder car cdr caar cadr cdar cddr caddr cdddr cadddr list-ref vector-ref string-ref local-slot-ref))
      #t
      #f))

(define (stage-impure-primitive? sym)
  (if (memq sym '(display write newline set-car! set-cdr! vector-set! string-set! local-slot-set!))
      #t
      #f))

(define (stage-pure-expression? expr)
  (cond
    ((or (number? expr) (boolean? expr) (char? expr) (string? expr) (null? expr)) #t)
    ((symbol? expr) #t)
    ((not (pair? expr)) #t)
    ((eq? (car expr) 'quote) #t)
    ((eq? (car expr) '%bta-annotated)
     (stage-pure-expression? (caddr expr)))
    ((stage-pure-effect-free? (car expr))
     (let loop ((args (cdr expr)))
       (cond
         ((null? args) #t)
         ((stage-pure-expression? (car args)) (loop (cdr args)))
         (else #f))))
    (else #f)))

;;; -----------------------------------------------------------------------
;;; 10. Primitive & Function Application Dispatch
;;; -----------------------------------------------------------------------

(define (all-pure-static? svs)
  (cond
    ((null? svs) #t)
    ((stage-val-pure-static? (car svs)) (all-pure-static? (cdr svs)))
    (else #f)))

(define (extract-payloads svs)
  (if (null? svs)
      '()
      (cons (stage-val-payload (car svs))
            (extract-payloads (cdr svs)))))

(define (find-first-csp-error lst)
  (cond
    ((null? lst) #f)
    ((stage-csp-error? (car lst)) (car lst))
    (else (find-first-csp-error (cdr lst)))))

(define (stage-sv->residual-expr dict sv)
  (cond
    ((stage-csp-error? sv) sv)
    ((not (stage-val? sv)) sv)
    ((stage-val-pure-static? sv)
     (stage-lift-val dict (stage-val-payload sv) sv))
    ((stage-val-partially-static? sv)
     (let ((p (stage-val-payload sv)))
       (if (pair? p)
           (let ((ca (stage-sv->residual-expr dict (car p)))
                 (cd (stage-sv->residual-expr dict (cdr p))))
             (cond
               ((stage-csp-error? ca) ca)
               ((stage-csp-error? cd) cd)
               (else (list 'cons ca cd))))
           p)))
    (else (stage-val-payload sv))))

(define (extract-lifted-payloads dict svs)
  (if (null? svs)
      '()
      (let* ((sv (car svs))
             (p (stage-sv->residual-expr dict sv)))
        (cons p (extract-lifted-payloads dict (cdr svs))))))

(define (stage-cxr dict steps sv loc)
  (let loop ((st steps) (curr sv))
    (cond
      ((or (ctfe-failure? curr) (stage-csp-error? curr)) curr)
      ((null? st) curr)
      ((eq? (car st) 'car)
       (loop (cdr st) (stage-car dict curr loc)))
      (else
       (loop (cdr st) (stage-cdr dict curr loc))))))

(define (stage-assq-psds key-val env-sv)
  (cond
    ((not (stage-val? env-sv)) #f)
    ((stage-val-pure-static? env-sv)
     (let ((p (stage-val-payload env-sv)))
       (if (list? p)
           (let ((found (assq key-val p)))
             (if found
                 (make-static-val 'pair found #f #f)
                 (make-static-val 'boolean #f #f #f)))
           #f)))
    ((stage-val-partially-static? env-sv)
     (let ((p (stage-val-payload env-sv)))
       (if (pair? p)
           (let ((entry-sv (car p))
                 (rest-sv (cdr p)))
             (cond
               ((and (stage-val? entry-sv)
                     (stage-val-pure-static? entry-sv)
                     (pair? (stage-val-payload entry-sv))
                     (eq? (car (stage-val-payload entry-sv)) key-val))
                entry-sv)
               ((and (stage-val? entry-sv)
                     (stage-val-partially-static? entry-sv)
                     (pair? (stage-val-payload entry-sv))
                     (stage-val? (car (stage-val-payload entry-sv)))
                     (stage-val-pure-static? (car (stage-val-payload entry-sv)))
                     (eq? (stage-val-payload (car (stage-val-payload entry-sv))) key-val))
                entry-sv)
               (else
                (stage-assq-psds key-val rest-sv))))
           #f)))
    (else #f)))

(define *core-anf-trace-hook-cell* (cons #f '()))

(define (register-core-anf-trace-hook! proc)
  (set-car! *core-anf-trace-hook-cell* proc)
  proc)

(define (eval-in-stage-apply-known-prim-2 dict op sv1 sv2 loc)
  (if (and (stage-dict-now? dict)
           (stage-val-pure-static? sv1)
           (stage-val-pure-static? sv2)
           (not (stage-impure-primitive? op)))
      (let* ((v1 (stage-val-payload sv1))
             (v2 (stage-val-payload sv2))
             (raw-res (now-dict-apply-prim-2 dict op v1 v2)))
        (if (ctfe-failure? raw-res)
            (eval-in-stage-apply-known-prim dict op (list sv1 sv2) loc)
            (begin
              (let ((hook (car *core-anf-trace-hook-cell*)))
                (if (procedure? hook)
                    (hook 'prim-op op (list v1 v2) raw-res)))
              (if (and (not loc) (boolean? raw-res))
                  (if raw-res *stage-val-true* *stage-val-false*)
                  (make-static-val (stage-constant-type raw-res) raw-res loc #f)))))
      (eval-in-stage-apply-known-prim dict op (list sv1 sv2) loc)))

(define (eval-in-stage-apply-known-prim dict op args loc)
  (let ((nargs (length args)))
    (cond
      ;; Impure primitive under Later stage -> directly demote to residual code (Speculative Trap / Effect Leak Prevention)
      ((and (stage-impure-primitive? op) (stage-dict-later? dict))
       (let* ((lifted (extract-lifted-payloads dict args))
              (csp-err (find-first-csp-error lifted)))
         (if csp-err
             csp-err
             (let ((res-call (cons op lifted)))
               (make-dynamic-val 'any res-call loc #f)))))

      ;; Impure primitive under Now stage -> not allowed during CTFE / Now stage evaluation!
      ((and (stage-impure-primitive? op) (stage-dict-now? dict))
       (stage-signal-csp-error dict 'impure-primitive-in-now-stage (cons op (extract-payloads args))))

      ;; All arguments are pure-static -> execute CTFE directly via Now dictionary
      ((all-pure-static? args)
       (let* ((raw-args (extract-payloads args))
              (raw-res
               (cond
                 ((= nargs 0) (ctfe-apply-primitive op '()))
                 ((= nargs 1)
                  (let ((res (stage-apply-prim-1 (make-now-dict) op (car raw-args))))
                    (if (ctfe-failure? res)
                        (ctfe-apply-primitive op raw-args)
                        res)))
                 ((= nargs 2)
                  (let ((res (stage-apply-prim-2 (make-now-dict) op (car raw-args) (cadr raw-args))))
                    (if (ctfe-failure? res)
                        (ctfe-apply-primitive op raw-args)
                        res)))
                 ((= nargs 3)
                  (let ((res (stage-apply-prim-3 (make-now-dict) op (car raw-args) (cadr raw-args) (caddr raw-args))))
                    (if (ctfe-failure? res)
                        (ctfe-apply-primitive op raw-args)
                        res)))
                 ((= nargs 4)
                  (let ((res (stage-apply-prim-4 (make-now-dict) op (car raw-args) (cadr raw-args) (caddr raw-args) (cadddr raw-args))))
                    (if (ctfe-failure? res)
                        (ctfe-apply-primitive op raw-args)
                        res)))
                 (else (ctfe-apply-primitive op raw-args)))))
         (if (ctfe-failure? raw-res)
             (if (stage-dict-now? dict)
                 (stage-signal-csp-error dict 'ctfe-primitive-failure (cons op raw-args))
                 ;; Later dict: demote speculative failure to residual call
                 (let* ((lifted (extract-lifted-payloads dict args))
                        (csp-err (find-first-csp-error lifted)))
                   (if csp-err
                       csp-err
                       (let ((res-call (cond
                                         ((= nargs 1) (stage-apply-prim-1 dict op (car lifted)))
                                         ((= nargs 2) (stage-apply-prim-2 dict op (car lifted) (cadr lifted)))
                                         ((= nargs 3) (stage-apply-prim-3 dict op (car lifted) (cadr lifted) (caddr lifted)))
                                         (else (cons op lifted)))))
                         (make-dynamic-val 'any res-call loc #f)))))
             (begin
               (let ((hook (car *core-anf-trace-hook-cell*)))
                 (if (and (stage-dict-now? dict) (procedure? hook))
                     (hook 'prim-op op raw-args raw-res)))
               (make-static-val (stage-constant-type raw-res) raw-res loc #f)))))

      ;; Dynamic or partially-static arguments in Now dict -> CSP error!
      ((stage-dict-now? dict)
       (stage-signal-csp-error dict 'now-stage-cannot-evaluate-dynamic (cons op (extract-payloads args))))

      ;; Dynamic or PSDS in Later dict -> residual code generation
      (else
       (cond
         ;; PSDS cons
         ((and (eq? op 'cons) (= nargs 2))
          (stage-cons (car args) (cadr args) loc #f))

         ;; PSDS car
         ((and (eq? op 'car) (= nargs 1))
          (stage-car dict (car args) loc))

         ;; PSDS cdr
         ((and (eq? op 'cdr) (= nargs 1))
          (stage-cdr dict (car args) loc))

         ;; PSDS compound pair accessors (caar, cadr, cdar, cddr, caddr, cdddr, cadddr)
         ((and (memq op '(caar cadr cdar cddr caddr cdddr cadddr))
               (= nargs 1)
               (or (stage-val-pure-static? (car args))
                   (stage-val-partially-static? (car args))))
          (let ((steps (cond
                         ((eq? op 'caar) '(car car))
                         ((eq? op 'cadr) '(cdr car))
                         ((eq? op 'cdar) '(car cdr))
                         ((eq? op 'cddr) '(cdr cdr))
                         ((eq? op 'caddr) '(cdr cdr car))
                         ((eq? op 'cdddr) '(cdr cdr cdr))
                         (else '(cdr cdr cdr car)))))
            (let ((res (stage-cxr dict steps (car args) loc)))
              (if (or (ctfe-failure? res) (stage-csp-error? res))
                  (let ((lifted (extract-lifted-payloads dict args)))
                    (make-dynamic-val 'any (cons op lifted) loc #f))
                  res))))

         ;; Guest Frame Lowering & PSDS/Dynamic assq (DSN-33-04 §2.2 & Issue #892, #942)
         ((and (eq? op 'assq) (= nargs 2))
          (let ((key-sv (car args))
                (env-sv (cadr args)))
            (cond
              ;; If key is static and a guest frame descriptor is currently active
              ((and (stage-val-pure-static? key-sv)
                    (procedure? get-current-guest-frame-descriptor)
                    (get-current-guest-frame-descriptor))
               (let* ((gfd (get-current-guest-frame-descriptor))
                      (var-name (stage-val-payload key-sv))
                      (slot-idx (gfd-lookup-slot gfd var-name)))
                 (if slot-idx
                     (let* ((esc? (gfd-escapes? gfd slot-idx))
                            (val-expr (if esc?
                                          (list 'vector-ref (stage-val-payload env-sv) slot-idx)
                                          (list 'local-slot-ref slot-idx))))
                       ;; Return a PSDS pair so that (cdr (assq 'var env)) immediately simplifies to val-expr!
                       (stage-cons key-sv (make-dynamic-val 'any val-expr loc #f) loc #f))
                     (let* ((lifted (extract-lifted-payloads dict args)))
                       (make-dynamic-val 'any (cons 'assq lifted) loc #f)))))
              ;; PSDS environment spine lookup
              ((and (stage-val-pure-static? key-sv)
                    (or (stage-val-pure-static? env-sv)
                        (stage-val-partially-static? env-sv)))
               (let ((found (stage-assq-psds (stage-val-payload key-sv) env-sv)))
                 (if found
                     found
                     (let ((lifted (extract-lifted-payloads dict args)))
                       (make-dynamic-val 'any (cons 'assq lifted) loc #f)))))
              ;; Static symbol key lookup in dynamic guest runtime alist: resolve variable reference via PSDS pair
              ((and (stage-val-pure-static? key-sv)
                    (symbol? (stage-val-payload key-sv))
                    (stage-val-pure-dynamic? env-sv))
               (stage-cons key-sv
                           (make-dynamic-val 'any (stage-val-payload key-sv) loc #f)
                           loc #f))
              (else
               (let* ((lifted (extract-lifted-payloads dict args)))
                 (make-dynamic-val 'any (cons 'assq lifted) loc #f))))))

         ;; Tag Stripping: guest-unpack-fixnum (DSN-33-04 §2.3 & Issue #893)
         ((and (eq? op 'guest-unpack-fixnum) (= nargs 1))
          (let* ((arg (car args))
                 (p (stage-val-payload arg)))
            (cond
              ((and (pair? p) (eq? (car p) 'guest-pack-fixnum) (pair? (cdr p)))
               (make-dynamic-val 'integer (cadr p) loc #f))
              (else
               (let ((lifted (extract-lifted-payloads dict args)))
                 (make-dynamic-val 'any (cons op lifted) loc #f))))))

         ;; Tag Stripping: guest-fixnum?
         ((and (eq? op 'guest-fixnum?) (= nargs 1))
          (let* ((arg (car args))
                 (p (stage-val-payload arg)))
            (cond
              ((and (pair? p) (eq? (car p) 'guest-pack-fixnum))
               (make-static-val 'boolean #t loc #f))
              (else
               (let ((lifted (extract-lifted-payloads dict args)))
                 (make-dynamic-val 'any (cons op lifted) loc #f))))))

         ;; Tag Stripping: nan-unbox-int32
         ((and (eq? op 'nan-unbox-int32) (= nargs 1))
          (let* ((arg (car args))
                 (p (stage-val-payload arg)))
            (cond
              ((and (pair? p) (eq? (car p) 'nan-box-int32) (pair? (cdr p)))
               (make-dynamic-val 'integer (cadr p) loc #f))
              (else
               (let ((lifted (extract-lifted-payloads dict args)))
                 (make-dynamic-val 'any (cons op lifted) loc #f))))))

         ;; Tag Stripping: nan-is-int32?
         ((and (eq? op 'nan-is-int32?) (= nargs 1))
          (let* ((arg (car args))
                 (p (stage-val-payload arg)))
            (cond
              ((and (pair? p) (eq? (car p) 'nan-box-int32))
               (make-static-val 'boolean #t loc #f))
              (else
               (let ((lifted (extract-lifted-payloads dict args)))
                 (make-dynamic-val 'any (cons op lifted) loc #f))))))

         ;; Tag Stripping: nan-unbox-pointer
         ((and (eq? op 'nan-unbox-pointer) (= nargs 1))
          (let* ((arg (car args))
                 (p (stage-val-payload arg)))
            (cond
              ((and (pair? p) (eq? (car p) 'nan-box-pointer) (pair? (cdr p)))
               (make-dynamic-val 'pointer (cadr p) loc #f))
              (else
               (let ((lifted (extract-lifted-payloads dict args)))
                 (make-dynamic-val 'any (cons op lifted) loc #f))))))

         ;; Tag Stripping: nan-is-pointer?
         ((and (eq? op 'nan-is-pointer?) (= nargs 1))
          (let* ((arg (car args))
                 (p (stage-val-payload arg)))
            (cond
              ((and (pair? p) (eq? (car p) 'nan-box-pointer))
               (make-static-val 'boolean #t loc #f))
              (else
               (let ((lifted (extract-lifted-payloads dict args)))
                 (make-dynamic-val 'any (cons op lifted) loc #f))))))

         ;; Tag Stripping: nan-unbox-flonum
         ((and (eq? op 'nan-unbox-flonum) (= nargs 1))
          (let* ((arg (car args))
                 (p (stage-val-payload arg)))
            (cond
              ((and (pair? p) (eq? (car p) 'nan-box-flonum) (pair? (cdr p)))
               (make-dynamic-val 'real (cadr p) loc #f))
              (else
               (let ((lifted (extract-lifted-payloads dict args)))
                 (make-dynamic-val 'any (cons op lifted) loc #f))))))

         ;; Tag Stripping: nan-is-flonum?
         ((and (eq? op 'nan-is-flonum?) (= nargs 1))
          (let* ((arg (car args))
                 (p (stage-val-payload arg)))
            (cond
              ((and (pair? p) (eq? (car p) 'nan-box-flonum))
               (make-static-val 'boolean #t loc #f))
              (else
               (let ((lifted (extract-lifted-payloads dict args)))
                 (make-dynamic-val 'any (cons op lifted) loc #f))))))

         ;; Tag Stripping: guest-unpack-pointer
         ((and (eq? op 'guest-unpack-pointer) (= nargs 2))
          (let* ((arg1 (car args))
                 (arg2 (cadr args))
                 (p1 (stage-val-payload arg1))
                 (p2 (stage-val-payload arg2)))
            (cond
              ((and (pair? p1) (eq? (car p1) 'guest-pack-pointer) (pair? (cdr p1)) (pair? (cddr p1))
                    (equal? (caddr p1) p2))
               (make-dynamic-val 'pointer (cadr p1) loc #f))
              (else
               (let ((lifted (extract-lifted-payloads dict args)))
                 (make-dynamic-val 'any (cons op lifted) loc #f))))))

         ;; Tag Stripping: guest-pointer-of-tag?
         ((and (eq? op 'guest-pointer-of-tag?) (= nargs 2))
          (let* ((arg1 (car args))
                 (arg2 (cadr args))
                 (p1 (stage-val-payload arg1))
                 (p2 (stage-val-payload arg2)))
            (cond
              ((and (pair? p1) (eq? (car p1) 'guest-pack-pointer) (pair? (cdr p1)) (pair? (cddr p1))
                    (equal? (caddr p1) p2))
               (make-static-val 'boolean #t loc #f))
              (else
               (let ((lifted (extract-lifted-payloads dict args)))
                 (make-dynamic-val 'any (cons op lifted) loc #f))))))

         ;; General dynamic primitive residualization
         (else
          (let* ((lifted (extract-lifted-payloads dict args))
                 (csp-err (find-first-csp-error lifted)))
            (if csp-err
                csp-err
                (let ((res-call
                       (cond
                         ((= nargs 1) (stage-apply-prim-1 dict op (car lifted)))
                         ((= nargs 2) (stage-apply-prim-2 dict op (car lifted) (cadr lifted)))
                         ((= nargs 3) (stage-apply-prim-3 dict op (car lifted) (cadr lifted) (caddr lifted)))
                         ((= nargs 4) (stage-apply-prim-4 dict op (car lifted) (cadr lifted) (caddr lifted) (cadddr lifted)))
                         (else (cons op lifted)))))
                  (make-dynamic-val 'any res-call loc #f))))))))))

(define *active-spec-memo-cell* (cons #f '()))
(define *last-spec-memo-cell* (cons #f '()))
(define *active-spec-body-cache-cell* (cons '() '()))
(define *active-spec-arg-sizes-cell* (cons '() '()))
(define *active-spec-cyclic-fns-cell* (cons '() '()))
(define *active-max-spec-instances-cell* (cons #f '()))
(define *active-max-spec-depth-cell* (cons #f '()))
(define *active-stage-step-limit-cell* (cons #f '()))
(define *active-stage-depth-limit-cell* (cons #f '()))
(define *stage-poly-lower-counter* (cons 0 '()))

(define (stage-poly-lower-gensym prefix)
  (let ((id (car *stage-poly-lower-counter*)))
    (set-car! *stage-poly-lower-counter* (+ id 1))
    (string->symbol (string-append prefix (number->string id)))))

(define (current-max-spec-instances)
  (let ((v (car *active-max-spec-instances-cell*)))
    (if v v *max-spec-instances*)))

(define (current-max-spec-depth)
  (let ((v (car *active-max-spec-depth-cell*)))
    (if v v *max-spec-depth*)))

(define (current-stage-step-limit)
  (let ((v (car *active-stage-step-limit-cell*)))
    (if v v *ctfe-default-step-limit*)))

(define (current-stage-depth-limit)
  (let ((v (car *active-stage-depth-limit-cell*)))
    (if v v *ctfe-default-depth-limit*)))

(define with-spec-limits
  (case-lambda
    ((max-instances max-depth thunk)
     (with-spec-limits max-instances max-depth *ctfe-default-step-limit* *ctfe-default-depth-limit* thunk))
    ((max-instances max-depth step-limit depth-limit thunk)
     (let ((prev-inst (car *active-max-spec-instances-cell*))
           (prev-depth (car *active-max-spec-depth-cell*))
           (prev-step (car *active-stage-step-limit-cell*))
           (prev-sdepth (car *active-stage-depth-limit-cell*)))
       (set-car! *active-max-spec-instances-cell* max-instances)
       (set-car! *active-max-spec-depth-cell* max-depth)
       (set-car! *active-stage-step-limit-cell* step-limit)
       (set-car! *active-stage-depth-limit-cell* depth-limit)
       (let ((res (thunk)))
         (set-car! *active-max-spec-instances-cell* prev-inst)
         (set-car! *active-max-spec-depth-cell* prev-depth)
         (set-car! *active-stage-step-limit-cell* prev-step)
         (set-car! *active-stage-depth-limit-cell* prev-sdepth)
         res)))))

(define (get-last-spec-memo-table)
  (car *last-spec-memo-cell*))

(define (with-spec-memo-table memo thunk)
  (let ((prev-memo (car *active-spec-memo-cell*))
        (prev-cache (car *active-spec-body-cache-cell*))
        (prev-sizes (car *active-spec-arg-sizes-cell*))
        (prev-cyclic (car *active-spec-cyclic-fns-cell*)))
    (set-car! *active-spec-memo-cell* memo)
    (set-car! *active-spec-body-cache-cell* '())
    (set-car! *active-spec-arg-sizes-cell* '())
    (set-car! *active-spec-cyclic-fns-cell* '())
    (let ((res (thunk)))
      (set-car! *last-spec-memo-cell* memo)
      (set-car! *active-spec-memo-cell* prev-memo)
      (set-car! *active-spec-body-cache-cell* prev-cache)
      (set-car! *active-spec-arg-sizes-cell* prev-sizes)
      (set-car! *active-spec-cyclic-fns-cell* prev-cyclic)
      res)))

(define (stage-mark-cyclic-spec-fn! spec-fn)
  (if (not (memq spec-fn (car *active-spec-cyclic-fns-cell*)))
      (set-car! *active-spec-cyclic-fns-cell*
                (cons spec-fn (car *active-spec-cyclic-fns-cell*)))
      #f))

(define (stage-cyclic-spec-fn? spec-fn)
  (if (memq spec-fn (car *active-spec-cyclic-fns-cell*)) #t #f))

(define (stage-has-non-growing-compound-static? prev-sizes curr-sizes)
  (and prev-sizes
       curr-sizes
       (= (length prev-sizes) (length curr-sizes))
       (let loop ((ps prev-sizes) (cs curr-sizes) (has-compound? #f) (grew? #f))
         (cond
           (grew? #f)
           ((null? ps) has-compound?)
           ((and (number? (car ps)) (number? (car cs)))
            (cond
              ((> (car cs) (car ps)) (loop (cdr ps) (cdr cs) has-compound? #t))
              ((> (car cs) 0) (loop (cdr ps) (cdr cs) #t grew?))
              (else (loop (cdr ps) (cdr cs) has-compound? grew?))))
           ((or (and (not (car ps)) (number? (car cs)))
                (and (number? (car ps)) (not (car cs))))
            (loop (cdr ps) (cdr cs) has-compound? #t))
           (else
            (loop (cdr ps) (cdr cs) has-compound? grew?))))))

(define (stage-parameterize-psds-payload param-sym p ctr-box)
  (cond
    ((stage-val? p)
     (cond
       ((stage-val-pure-static? p)
        (cons p '()))
       ((stage-val-partially-static? p)
        (let ((res (stage-parameterize-psds-payload param-sym (stage-val-payload p) ctr-box)))
          (cons (make-psds-val (stage-val-tag p) (car res) (stage-val-host-span p) (stage-val-guest-span p))
                (cdr res))))
       (else
        (let* ((idx (car ctr-box))
               (pname (string->symbol (string-append (symbol->string param-sym) "$" (number->string idx)))))
          (set-car! ctr-box (+ idx 1))
          (cons (make-dynamic-val (stage-val-tag p) pname (stage-val-host-span p) (stage-val-guest-span p))
                (list pname))))))
    ((pair? p)
     (let* ((left (stage-parameterize-psds-payload param-sym (car p) ctr-box))
            (right (stage-parameterize-psds-payload param-sym (cdr p) ctr-box)))
       (cons (cons (car left) (car right))
             (append (cdr left) (cdr right)))))
    (else
     (cons p '()))))

(define (stage-parameterize-arg-sv param-sym a)
  (cond
    ((stage-val-pure-static? a)
     (cons a '()))
    ((stage-val-partially-static? a)
     (let* ((ctr-box (cons 0 '()))
            (res (stage-parameterize-psds-payload param-sym (stage-val-payload a) ctr-box)))
       (cons (make-psds-val (stage-val-tag a) (car res) (stage-val-host-span a) (stage-val-guest-span a))
             (cdr res))))
    (else
     (cons (make-dynamic-val (stage-val-tag a) param-sym #f #f)
           (list param-sym)))))

(define (stage-parameterize-args params arg-svs env)
  (let loop ((ps params) (as arg-svs) (ce env) (dp '()))
    (if (null? ps)
        (cons ce dp)
        (let* ((p (car ps))
               (a (car as))
               (res (stage-parameterize-arg-sv p a))
               (new-sv (car res))
               (new-dps (cdr res)))
          (loop (cdr ps)
                (cdr as)
                (stage-env-extend ce p new-sv)
                (append dp new-dps))))))

(define (stage-extract-sv-dyn-leaves sv)
  (cond
    ((stage-val-pure-static? sv) '())
    ((stage-val-partially-static? sv)
     (let walk ((p (stage-val-payload sv)))
       (cond
         ((stage-val? p) (stage-extract-sv-dyn-leaves p))
         ((pair? p) (append (walk (car p)) (walk (cdr p))))
         (else '()))))
    (else (list (stage-val-payload sv)))))

(define (stage-extract-args-dyn-leaves arg-svs)
  (let loop ((as arg-svs) (acc '()))
    (if (null? as)
        acc
        (loop (cdr as) (append acc (stage-extract-sv-dyn-leaves (car as)))))))

(define (stage-bind-rec-specs cenv rec-specs)
  (let loop ((rs rec-specs) (ce cenv))
    (if (null? rs)
        ce
        (let* ((r (car rs))
               (rname (car r))
               (rparams (cadr r))
               (rfbody (caddr r)))
          (loop (cdr rs)
                (stage-env-extend ce rname
                                  (make-static-val 'closure
                                                   (list '%ctfe-closure rparams rfbody cenv rname rec-specs)
                                                   #f #f)))))))

(define (stage-any-static-or-psds? svs)
  (cond
    ((null? svs) #f)
    ((or (stage-val-pure-static? (car svs))
         (stage-val-partially-static? (car svs)))
     #t)
    (else (stage-any-static-or-psds? (cdr svs)))))

(define (stage-ast-pair-weight x)
  (if (pair? x)
      (+ 1 (+ (stage-ast-pair-weight (car x)) (stage-ast-pair-weight (cdr x))))
      0))

(define (stage-sv-structural-sizes svs)
  (if (null? svs)
      '()
      (let ((sv (car svs)))
        (cons (if (stage-val-pure-static? sv)
                  (stage-ast-pair-weight (stage-val-payload sv))
                  #f)
              (stage-sv-structural-sizes (cdr svs))))))

(define (stage-structural-descent? prev-sizes curr-sizes)
  (and prev-sizes
       curr-sizes
       (= (length prev-sizes) (length curr-sizes))
       (let loop ((ps prev-sizes) (cs curr-sizes) (shrank? #f) (grew? #f))
         (cond
           (grew? #f)
           ((null? ps) shrank?)
           ((not (car ps))
            (if (car cs)
                (loop (cdr ps) (cdr cs) shrank? #t)
                (loop (cdr ps) (cdr cs) shrank? grew?)))
           ((not (car cs))
            (loop (cdr ps) (cdr cs) shrank? grew?))
           ((< (car cs) (car ps))
            (loop (cdr ps) (cdr cs) #t grew?))
           ((> (car cs) (car ps))
            (loop (cdr ps) (cdr cs) shrank? #t))
           (else
            (loop (cdr ps) (cdr cs) shrank? grew?))))))

(define (stage-subst-params expr subst-alist)
  (cond
    ((symbol? expr)
     (let ((hit (assq expr subst-alist)))
       (if hit (cdr hit) expr)))
    ((not (pair? expr)) expr)
    ((eq? (car expr) 'quote) expr)
    ((and (eq? (car expr) 'let-anf)
          (pair? (cdr expr))
          (pair? (cadr expr))
          (pair? (cddr expr)))
     (let* ((binding (caadr expr))
            (var (car binding))
            (rhs (cadr binding))
            (body (caddr expr))
            (new-rhs (stage-subst-params rhs subst-alist))
            (fresh-var (stage-poly-lower-gensym "let$"))
            (body-subst (cons (cons var fresh-var) subst-alist)))
       (list 'let-anf (list (list fresh-var new-rhs))
             (stage-subst-params body body-subst))))
    ((and (memq (car expr) '(letrec))
          (pair? (cdr expr))
          (pair? (cddr expr)))
     ;; Preserve lambda parameter scopes inside residual letrec if encountered
     (let* ((bs (cadr expr))
            (shadowed (map (lambda (b) (cons (car b) (car b))) bs))
            (inner-subst (append shadowed subst-alist)))
       (cons 'letrec
             (cons (map (lambda (b)
                          (let ((r (cadr b)))
                            (if (and (pair? r) (eq? (car r) 'lambda) (pair? (cdr r)))
                                (let* ((ps (cadr r))
                                       (lam-subst (append (map (lambda (p) (cons p p)) ps) inner-subst)))
                                  (list (car b) (cons 'lambda (cons ps (map (lambda (e) (stage-subst-params e lam-subst)) (cddr r))))))
                                (list (car b) (stage-subst-params r inner-subst)))))
                        bs)
                   (map (lambda (e) (stage-subst-params e inner-subst)) (cddr expr))))))
    (else
     (cons (stage-subst-params (car expr) subst-alist)
           (stage-subst-params (cdr expr) subst-alist)))))

(define (stage-inline-specialized-body dict body-sv dyn-params dyn-args)
  (let* ((payload (stage-sv->residual-expr dict body-sv))
         (tag (stage-val-tag body-sv))
         (let-binds-and-subst
          (let mk ((ps dyn-params) (vs dyn-args) (sa '()) (lbs '()))
            (cond
              ((or (null? ps) (null? vs))
               (cons sa (reverse lbs)))
              (else
               (let ((p (car ps))
                     (v (car vs)))
                 (if (pair? v)
                     (let ((tmp (stage-poly-lower-gensym "arg$")))
                       (mk (cdr ps) (cdr vs)
                           (cons (cons p tmp) sa)
                           (cons (list tmp v) lbs)))
                     (mk (cdr ps) (cdr vs)
                         (if (eq? p v) sa (cons (cons p v) sa))
                         lbs)))))))
         (subst (car let-binds-and-subst))
         (lbs (cdr let-binds-and-subst))
         (inlined-body (stage-subst-params payload subst))
         (wrapped (let wrap ((rem (reverse lbs)) (cur inlined-body))
                    (if (null? rem)
                        cur
                        (wrap (cdr rem)
                              (stage-bind-let dict (caar rem) (cadar rem) (lambda () cur)))))))
    (make-dynamic-val tag wrapped #f #f)))

(define (stage-cache-body-sv! spec-fn body-sv)
  (set-car! *active-spec-body-cache-cell*
            (cons (cons spec-fn body-sv)
                  (car *active-spec-body-cache-cell*))))

(define (stage-lookup-cached-body-sv spec-fn)
  (let ((entry (assq spec-fn (car *active-spec-body-cache-cell*))))
    (if entry (cdr entry) #f)))

(define (stage-expr-captures-closure? expr)
  (cond
    ((not (pair? expr)) #f)
    ((eq? (car expr) 'quote) #f)
    ((memq (car expr) '(lambda case-lambda call/cc call-with-current-continuation %raw-call/cc letrec))
     #t)
    ((and (eq? (car expr) 'define)
          (pair? (cdr expr))
          (pair? (cadr expr)))
     #t)
    (else
     (let loop ((xs expr))
       (cond
         ((null? xs) #f)
         ((pair? xs)
          (if (stage-expr-captures-closure? (car xs))
              #t
              (loop (cdr xs))))
         (else
          (stage-expr-captures-closure? xs)))))))

(define (stage-build-frame-cells params vals tail-env)
  (if (null? params)
      tail-env
      (cons (cons (car params) (car vals))
            (stage-build-frame-cells (cdr params) (cdr vals) tail-env))))

(define (stage-arity-matches? params vals)
  (cond
    ((null? params) (null? vals))
    ((and (pair? params) (pair? vals))
     (stage-arity-matches? (cdr params) (cdr vals)))
    (else #f)))

(define (stage-update-frame! params vals cells)
  (if (not (null? params))
      (begin
        (set-cdr! (car cells) (car vals))
        (stage-update-frame! (cdr params) (cdr vals) (cdr cells)))))

(define (eval-in-stage-eval-args dict env args-exprs fuel depth)
  (let loop ((exprs args-exprs)
             (curr-fuel fuel)
             (acc '()))
    (cond
      ((null? exprs)
       (cons (reverse acc) curr-fuel))
      ((ctfe-fuel-exhausted? curr-fuel)
       (stage-signal-csp-error dict 'ctfe-fuel-exhausted (car exprs)))
      (else
       (let* ((next-fuel (ctfe-dec-fuel curr-fuel))
              (sv (eval-in-stage dict env (car exprs) next-fuel depth)))
         (if (stage-csp-error? sv)
             sv
             (loop (cdr exprs) next-fuel (cons sv acc))))))))

(define (eval-in-stage-apply dict env head args-exprs fuel depth)
  (let ((arg-depth (if (and (car *core-anf-dynamic-eval-mode*)
                            (not (car *ctfe-fuel-elided-active*)))
                       (- depth 1)
                       depth)))
    (let loop ((exprs args-exprs)
               (curr-fuel fuel)
               (acc '()))
      (cond
        ((null? exprs)
         (let ((evaled-args (reverse acc)))
           (if (stage-known-primitive? head)
               (eval-in-stage-apply-known-prim dict head evaled-args #f)
               ;; Variable or lambda application
               (let ((callee-sv (eval-in-stage dict env head curr-fuel arg-depth)))
                 (cond
                   ((stage-csp-error? callee-sv) callee-sv)
                   ((stage-dict-now? dict)
                    (let ((callee (stage-val-payload callee-sv)))
                      (if (and (pair? callee)
                               (or (eq? (car callee) '%ctfe-closure)
                                   (eq? (car callee) '%res-closure))
                               (stage-arity-matches? (cadr callee) evaled-args))
                          (let* ((is-res? (eq? (car callee) '%res-closure))
                                 (params (cadr callee))
                                 (fbody (caddr callee))
                                 (cenv (cadddr callee))
                                 (tail (cddddr callee))
                                 (c-fname (if (and (not is-res?) (pair? tail))
                                              (car tail)
                                              (if (symbol? head) head #f)))
                                 (rec-specs (if is-res?
                                                (if (pair? tail) (car tail) #f)
                                                (if (and (pair? tail) (pair? (cdr tail)))
                                                    (cadr tail)
                                                    #f)))
                                 (rec-env (if rec-specs
                                              (stage-bind-rec-specs cenv rec-specs)
                                              (if c-fname (stage-env-extend cenv c-fname callee-sv) cenv)))
                                 (call-env (stage-build-frame-cells params evaled-args rec-env))
                                 (elide-this? (and (symbol? c-fname) (proof-fn-terminating-sealed? c-fname)))
                                 (prev-elide (car *ctfe-fuel-elided-active*)))
                            (if elide-this?
                                (proof-record-fuel-elided!))
                            (if (eq? prev-elide elide-this?)
                                (eval-in-stage dict call-env fbody curr-fuel depth)
                                (begin
                                  (set-car! *ctfe-fuel-elided-active* elide-this?)
                                  (let ((res (eval-in-stage dict call-env fbody curr-fuel depth)))
                                    (set-car! *ctfe-fuel-elided-active* prev-elide)
                                    res))))
                          (let* ((arg-vals (extract-payloads evaled-args))
                                 (res (stage-emit-call dict callee arg-vals)))
                            (if (ctfe-failure? res)
                                (stage-signal-csp-error dict 'now-call-failed (cons head arg-vals))
                                (make-static-val (stage-constant-type res) res #f #f))))))
                   (else
                    ;; Later dict: if user closure + static/PSDS args + active memo table -> specialize-or-widen
                    (let* ((callee-payload (stage-val-payload callee-sv))
                           (memo (car *active-spec-memo-cell*)))
                      (if (and memo
                               (pair? callee-payload)
                               (eq? (car callee-payload) '%ctfe-closure)
                               (= (length (cadr callee-payload)) (length evaled-args))
                               (stage-any-static-or-psds? evaled-args))
                          (let* ((params (cadr callee-payload))
                                 (fbody (caddr callee-payload))
                                 (cenv (cadddr callee-payload))
                                 (c-fname (if (pair? (cddddr callee-payload))
                                              (car (cddddr callee-payload))
                                              (if (symbol? head) head 'anon$fn)))
                                 (rec-specs (if (and (pair? (cddddr callee-payload)) (pair? (cdr (cddddr callee-payload))))
                                                (cadr (cddddr callee-payload))
                                                #f))
                                 (fn-name (if (symbol? head) head c-fname))
                                 (prev-sizes-map (car *active-spec-arg-sizes-cell*))
                                 (prev-entry (assq fn-name prev-sizes-map))
                                 (prev-sizes (if prev-entry (cdr prev-entry) #f))
                                 (curr-sizes (stage-sv-structural-sizes evaled-args))
                                 (structural-step? (stage-structural-descent? prev-sizes curr-sizes))
                                 (compound-static-step? (stage-has-non-growing-compound-static? prev-sizes curr-sizes))
                                 (cur-depth (spec-memo-current-depth memo))
                                 (call-spec-depth (if (or structural-step? compound-static-step?) 0 cur-depth))
                                 (body-sv-box (cons #f '()))
                                 (builder
                                  (lambda (spec-fn arg-svs)
                                    (let* ((rec-env (if rec-specs
                                                        (stage-bind-rec-specs cenv rec-specs)
                                                        (stage-env-extend cenv fn-name callee-sv)))
                                           (env-and-dyn (stage-parameterize-args params arg-svs rec-env))
                                           (call-env (car env-and-dyn))
                                           (dyn-params (cdr env-and-dyn)))
                                      (set-car! *active-spec-arg-sizes-cell*
                                                (cons (cons fn-name curr-sizes) prev-sizes-map))
                                      (let ((res-sv (eval-in-stage dict call-env fbody curr-fuel arg-depth)))
                                        (set-car! *active-spec-arg-sizes-cell* prev-sizes-map)
                                        (set-car! body-sv-box res-sv)
                                        (let ((res-pay (if (stage-val? res-sv)
                                                           (stage-sv->residual-expr dict res-sv)
                                                           res-sv)))
                                          (list 'define (cons spec-fn dyn-params) res-pay))))))
                                 (spec-res (specialize-or-widen memo fn-name evaled-args call-spec-depth builder))
                                 (status (car spec-res))
                                 (target-fn (cadr spec-res))
                                 (dyn-arg-payloads (stage-extract-args-dyn-leaves evaled-args))
                                 (dyn-params-only (cdr (stage-parameterize-args params evaled-args '()))))
                            (cond
                              ((eq? status 'specialized)
                               (let ((body-sv (car body-sv-box)))
                                 (if (stage-cyclic-spec-fn? target-fn)
                                     (if (stage-csp-error? body-sv)
                                         body-sv
                                         (make-dynamic-val 'any (stage-emit-call dict target-fn dyn-arg-payloads) #f #f))
                                     (begin
                                       (stage-cache-body-sv! target-fn body-sv)
                                       (cond
                                         ((stage-csp-error? body-sv) body-sv)
                                         ((stage-val-pure-static? body-sv)
                                          body-sv)
                                         ((equal? dyn-arg-payloads dyn-params-only)
                                          (if (stage-val-pure-dynamic? body-sv)
                                              (stage-inline-specialized-body dict body-sv dyn-params-only dyn-arg-payloads)
                                              body-sv))
                                         (else
                                          (stage-inline-specialized-body dict body-sv dyn-params-only dyn-arg-payloads)))))))
                              ((eq? status 'cached)
                               (let ((cached-sv (stage-lookup-cached-body-sv target-fn)))
                                 (cond
                                   ((not cached-sv)
                                    ;; Cyclic specialization call: mark target-fn cyclic and emit direct residual call
                                    (stage-mark-cyclic-spec-fn! target-fn)
                                    (make-dynamic-val 'any (stage-emit-call dict target-fn dyn-arg-payloads) #f #f))
                                   ((stage-val-pure-static? cached-sv)
                                    cached-sv)
                                   (else
                                    (stage-inline-specialized-body dict cached-sv dyn-params-only dyn-arg-payloads)))))
                              (else
                               ;; Widened: emit generic residual call with all evaluated arguments lifted
                               (let* ((arg-exprs (extract-lifted-payloads dict evaled-args))
                                      (csp-err (find-first-csp-error arg-exprs)))
                                 (if csp-err
                                     csp-err
                                     (make-dynamic-val 'any (stage-emit-call dict target-fn arg-exprs) #f #f))))))
                          ;; Standard Later dict call residualization
                          (let* ((callee-expr (if (and (pair? callee-payload)
                                                       (eq? (car callee-payload) '%ctfe-closure))
                                                  (if (symbol? head) head (if (pair? (cddddr callee-payload)) (car (cddddr callee-payload)) callee-payload))
                                                  callee-payload))
                                 (arg-exprs (extract-lifted-payloads dict evaled-args))
                                 (csp-err (find-first-csp-error arg-exprs)))
                            (if csp-err
                                csp-err
                                (let ((res (stage-emit-call dict callee-expr arg-exprs)))
                                  (make-dynamic-val 'any res #f #f))))))))))))
        ((ctfe-fuel-exhausted? curr-fuel)
         (stage-signal-csp-error dict 'ctfe-fuel-exhausted head))
        (else
         (let ((sv (eval-in-stage dict env (car exprs) (ctfe-dec-fuel curr-fuel) arg-depth)))
           (if (stage-csp-error? sv)
               sv
               (loop (cdr exprs) (ctfe-dec-fuel curr-fuel) (cons sv acc)))))))))

;;; -----------------------------------------------------------------------
;;; 11. Let Bindings Handler
;;; -----------------------------------------------------------------------

(define (eval-in-stage-let-env dict env bindings fuel depth)
  (let loop ((bs bindings)
             (curr-env env)
             (curr-fuel fuel))
    (cond
      ((null? bs)
       (cons curr-env curr-fuel))
      ((ctfe-fuel-exhausted? curr-fuel)
       (stage-signal-csp-error dict 'ctfe-fuel-exhausted bindings))
      (else
       (let* ((b (car bs))
              (var (car b))
              (val-expr (cadr b))
              (next-fuel (ctfe-dec-fuel curr-fuel))
              (val-sv (eval-in-stage dict curr-env val-expr next-fuel depth)))
         (if (stage-csp-error? val-sv)
             val-sv
             (loop (cdr bs)
                   (stage-env-extend curr-env var val-sv)
                   next-fuel)))))))

(define (eval-in-stage-let dict env bindings body fuel depth)
  (let ((arg-depth (if (and (car *core-anf-dynamic-eval-mode*)
                            (not (car *ctfe-fuel-elided-active*)))
                       (- depth 1)
                       depth)))
    (let loop ((bs bindings)
               (curr-env env)
               (curr-fuel fuel)
               (acc-dyn '()))
      (cond
        ((null? bs)
         ;; All bindings processed, evaluate body (true tail call when acc-dyn is empty)
         (if (null? acc-dyn)
             (eval-in-stage dict curr-env body curr-fuel depth)
             (let ((body-sv (eval-in-stage dict curr-env body curr-fuel depth)))
               (cond
                 ((stage-csp-error? body-sv) body-sv)
                 (else
                  ;; Wrap residual let-anf bindings from acc-dyn (in reverse order)
                  (let wrap ((rem acc-dyn) (curr-payload (stage-val-payload body-sv)))
                    (if (null? rem)
                        (make-dynamic-val 'any curr-payload #f #f)
                        (let* ((binding (car rem))
                               (var (car binding))
                               (rhs (cadr binding))
                               (nested (stage-bind-let dict var rhs (lambda () curr-payload))))
                          (wrap (cdr rem) nested)))))))))
        ((ctfe-fuel-exhausted? curr-fuel)
         (stage-signal-csp-error dict 'ctfe-fuel-exhausted body))
        (else
         (let* ((b (car bs))
                (var (car b))
                (val-expr (cadr b))
                (val-sv (eval-in-stage dict curr-env val-expr (ctfe-dec-fuel curr-fuel) arg-depth)))
           (cond
             ((stage-csp-error? val-sv) val-sv)
             ((stage-dict-now? dict)
              ;; Now dict: always bind value into environment
              (loop (cdr bs)
                    (stage-env-extend curr-env var val-sv)
                    (ctfe-dec-fuel curr-fuel)
                    acc-dyn))
             (else
              ;; Later dict:
              ;; Pure-static or partially-static values are bound directly to env (inlined/projected at compile time!)
              ;; Dynamic values are bound to env as dynamic variable reference, and scheduled for residual let
              (if (or (stage-val-pure-static? val-sv)
                      (stage-val-partially-static? val-sv))
                  (loop (cdr bs)
                        (stage-env-extend curr-env var val-sv)
                        (ctfe-dec-fuel curr-fuel)
                        acc-dyn)
                  (let ((res-var (if (pair? (car *active-spec-arg-sizes-cell*))
                                     (stage-poly-lower-gensym (string-append (symbol->string var) "$"))
                                     var)))
                    (loop (cdr bs)
                          (stage-env-extend curr-env var (make-dynamic-val (stage-val-tag val-sv) res-var #f #f))
                          (ctfe-dec-fuel curr-fuel)
                          (cons (list res-var (stage-val-payload val-sv)) acc-dyn))))))))))))

(define (eval-in-stage-let* dict env bindings body fuel depth)
  (let ((arg-depth (if (and (car *core-anf-dynamic-eval-mode*)
                            (not (car *ctfe-fuel-elided-active*)))
                       (- depth 1)
                       depth)))
    (let loop ((bs bindings)
               (curr-env env)
               (curr-fuel fuel)
               (acc-dyn '()))
      (cond
        ((null? bs)
         ;; All bindings processed, evaluate body (true tail call when acc-dyn is empty)
         (if (null? acc-dyn)
             (eval-in-stage dict curr-env body curr-fuel depth)
             (let ((body-sv (eval-in-stage dict curr-env body curr-fuel depth)))
               (cond
                 ((stage-csp-error? body-sv) body-sv)
                 (else
                  ;; Wrap residual let-anf bindings from acc-dyn (in reverse order)
                  (let wrap ((rem acc-dyn) (curr-payload (stage-val-payload body-sv)))
                    (if (null? rem)
                        (make-dynamic-val 'any curr-payload #f #f)
                        (let* ((binding (car rem))
                               (var (car binding))
                               (rhs (cadr binding))
                               (nested (stage-bind-let dict var rhs (lambda () curr-payload))))
                          (wrap (cdr rem) nested)))))))))
        ((ctfe-fuel-exhausted? curr-fuel)
         (stage-signal-csp-error dict 'ctfe-fuel-exhausted body))
        (else
         (let* ((b (car bs))
                (var (car b))
                (val-expr (cadr b))
                ;; Sequential let*: each binding sees prior bindings in curr-env
                (val-sv (eval-in-stage dict curr-env val-expr (ctfe-dec-fuel curr-fuel) arg-depth)))
           (cond
             ((stage-csp-error? val-sv) val-sv)
             ((stage-dict-now? dict)
              ;; Now dict: always bind value into environment sequentially
              (loop (cdr bs)
                    (stage-env-extend curr-env var val-sv)
                    (ctfe-dec-fuel curr-fuel)
                    acc-dyn))
             (else
              ;; Later dict (let*): keep pure-static and partially-static values in env
              (if (or (stage-val-pure-static? val-sv)
                      (stage-val-partially-static? val-sv))
                  (loop (cdr bs)
                        (stage-env-extend curr-env var val-sv)
                        (ctfe-dec-fuel curr-fuel)
                        acc-dyn)
                  (let ((res-var (if (pair? (car *active-spec-arg-sizes-cell*))
                                     (stage-poly-lower-gensym (string-append (symbol->string var) "$"))
                                     var)))
                    (loop (cdr bs)
                          (stage-env-extend curr-env var (make-dynamic-val (stage-val-tag val-sv) res-var #f #f))
                          (ctfe-dec-fuel curr-fuel)
                          (cons (list res-var (stage-val-payload val-sv)) acc-dyn))))))))))))

;;; -----------------------------------------------------------------------
;;; 12. Main eval-in-stage Core Loop
;;; -----------------------------------------------------------------------

(define (stage-wrap-body exprs)
  (cond
    ((null? exprs) #f)
    ((null? (cdr exprs)) (car exprs))
    (else (cons 'begin exprs))))

(define (stage-desugar-cond clauses)
  (cond
    ((null? clauses) #f)
    ((and (pair? (car clauses)) (eq? (caar clauses) 'else))
     (stage-wrap-body (cdar clauses)))
    ((pair? (car clauses))
     (let ((test (caar clauses))
           (body (cdar clauses)))
       (if (null? body)
           (list 'let (list (list '__cond_tmp test))
                 (list 'if '__cond_tmp '__cond_tmp (stage-desugar-cond (cdr clauses))))
           (list 'if test
                 (stage-wrap-body body)
                 (stage-desugar-cond (cdr clauses))))))
    (else #f)))

(define (stage-desugar-and args)
  (cond
    ((null? args) #t)
    ((null? (cdr args)) (car args))
    (else (list 'if (car args) (stage-desugar-and (cdr args)) #f))))

(define (stage-desugar-or args)
  (cond
    ((null? args) #f)
    ((null? (cdr args)) (car args))
    (else
     (list 'let (list (list '__or_tmp (car args)))
           (list 'if '__or_tmp '__or_tmp (stage-desugar-or (cdr args)))))))

(define (stage-unwrap-bta e)
  (if (and (pair? e) (eq? (car e) '%bta-annotated) (pair? (cdr e)) (pair? (cddr e)))
      (stage-unwrap-bta (caddr e))
      e))

(define (stage-expr-mentions-sym? expr sym)
  (cond
    ((symbol? expr) (eq? expr sym))
    ((not (pair? expr)) #f)
    ((eq? (car expr) 'quote) #f)
    (else
     (or (stage-expr-mentions-sym? (car expr) sym)
         (stage-expr-mentions-sym? (cdr expr) sym)))))

(define (stage-desugar-case-clause key-sym clause)
  (cond
    ((not (pair? clause)) clause)
    ((eq? (car clause) 'else) clause)
    (else
     (let* ((datums (car clause))
            (body-list (cdr clause))
            (tests (if (list? datums)
                       (map (lambda (d) (list 'equal? key-sym (list 'quote d))) datums)
                       (list (list 'equal? key-sym (list 'quote datums)))))
            (test-expr (cond
                         ((null? tests) #f)
                         ((null? (cdr tests)) (car tests))
                         (else (cons 'or tests)))))
       (cons test-expr body-list)))))

(define (stage-desugar-case key-expr clauses)
  (list 'let (list (list '__case_key key-expr))
        (cons 'cond
              (map (lambda (c) (stage-desugar-case-clause '__case_key c)) clauses))))

(define (stage-desugar-named-let loop-name bindings body-exprs)
  (let ((vars (map (lambda (b) (car b)) bindings))
        (inits (map (lambda (b) (cadr b)) bindings)))
    (list 'letrec (list (list loop-name (cons 'lambda (cons vars body-exprs))))
          (cons loop-name inits))))

(define (eval-in-stage-letrec-env dict env bindings fuel depth)
  (let* ((rec-specs
          (let collect ((bs bindings) (acc '()))
            (if (null? bs)
                (reverse acc)
                (let* ((b (car bs))
                       (name (car b))
                       (rhs (stage-unwrap-bta (cadr b))))
                  (if (and (pair? rhs) (eq? (car rhs) 'lambda) (pair? (cdr rhs)) (pair? (cddr rhs)))
                      (collect (cdr bs)
                               (cons (list name (cadr rhs) (stage-wrap-body (cddr rhs))) acc))
                      (collect (cdr bs) acc))))))
         (rec-env (stage-bind-rec-specs env rec-specs)))
    (let bind-non-fn ((bs bindings) (ce rec-env))
      (if (null? bs)
          ce
          (let* ((b (car bs))
                 (name (car b))
                 (rhs (stage-unwrap-bta (cadr b))))
            (if (and (pair? rhs) (eq? (car rhs) 'lambda))
                (bind-non-fn (cdr bs) ce)
                (let ((val-sv (eval-in-stage dict rec-env (cadr b) (ctfe-dec-fuel fuel) depth)))
                  (if (stage-csp-error? val-sv)
                      val-sv
                      (bind-non-fn (cdr bs) (stage-env-extend ce name val-sv))))))))))

(define (eval-in-stage-letrec dict env bindings body fuel depth)
  (let* ((arg-depth (if (and (car *core-anf-dynamic-eval-mode*)
                             (not (car *ctfe-fuel-elided-active*)))
                        (- depth 1)
                        depth))
         (rec-specs
          (let collect ((bs bindings) (acc '()))
            (if (null? bs)
                (reverse acc)
                (let* ((b (car bs))
                       (name (car b))
                       (rhs (stage-unwrap-bta (cadr b))))
                  (if (and (pair? rhs) (eq? (car rhs) 'lambda) (pair? (cdr rhs)) (pair? (cddr rhs)))
                      (collect (cdr bs)
                               (cons (list name (cadr rhs) (stage-wrap-body (cddr rhs))) acc))
                      (collect (cdr bs) acc))))))
         (rec-env (stage-bind-rec-specs env rec-specs))
         (init-env
          (let bind-non-fn ((bs bindings) (ce rec-env) (acc-dyn '()))
            (if (null? bs)
                (cons ce (reverse acc-dyn))
                (let* ((b (car bs))
                       (name (car b))
                       (rhs (stage-unwrap-bta (cadr b))))
                  (if (and (pair? rhs) (eq? (car rhs) 'lambda))
                      (bind-non-fn (cdr bs) ce acc-dyn)
                      (let ((val-sv (eval-in-stage dict rec-env (cadr b) (ctfe-dec-fuel fuel) arg-depth)))
                        (cond
                          ((stage-csp-error? val-sv) (cons val-sv '()))
                          ((or (stage-dict-now? dict)
                               (stage-val-pure-static? val-sv)
                               (stage-val-partially-static? val-sv))
                           (bind-non-fn (cdr bs) (stage-env-extend ce name val-sv) acc-dyn))
                          (else
                           (bind-non-fn (cdr bs)
                                        (stage-env-extend ce name (make-dynamic-val (stage-val-tag val-sv) name #f #f))
                                        (cons (list name (stage-val-payload val-sv)) acc-dyn))))))))))
         (final-env (car init-env))
         (dyn-non-fn (cdr init-env)))
    (cond
      ((stage-csp-error? final-env) final-env)
      ((stage-dict-now? dict)
       (eval-in-stage dict final-env body (ctfe-dec-fuel fuel) depth))
      (else
       (let ((body-sv (eval-in-stage dict final-env body (ctfe-dec-fuel fuel) depth)))
         (if (stage-csp-error? body-sv)
             body-sv
             (let* ((body-pay (stage-sv->residual-expr dict body-sv))
                    (base-pay (let wrap ((rem (reverse dyn-non-fn)) (cur body-pay))
                                (if (null? rem)
                                    cur
                                    (let ((b (car rem)))
                                      (wrap (cdr rem) (stage-bind-let dict (car b) (cadr b) (lambda () cur)))))))
                    (kept-defs
                     (let collect-reach ((seed base-pay) (acc '()))
                       (let find-new ((rs rec-specs))
                         (cond
                           ((null? rs) (reverse acc))
                           ((and (not (assq (caar rs) acc))
                                 (stage-expr-mentions-sym? seed (caar rs)))
                            (let* ((spec (car rs))
                                   (fname (car spec))
                                   (params (cadr spec))
                                   (fbody (caddr spec))
                                   (fn-env (let bind-p ((ps params) (ce rec-env))
                                             (if (null? ps)
                                                 ce
                                                 (bind-p (cdr ps)
                                                         (stage-env-extend ce (car ps) (make-dynamic-val 'any (car ps) #f #f))))))
                                   (lbody-sv (eval-in-stage dict fn-env fbody (ctfe-dec-fuel fuel) depth)))
                              (if (stage-csp-error? lbody-sv)
                                  lbody-sv
                                  (let ((def (list fname (list 'lambda params (stage-sv->residual-expr dict lbody-sv)))))
                                    (collect-reach (list seed def) (cons def acc))))))
                           (else (find-new (cdr rs))))))))
               (cond
                 ((stage-csp-error? kept-defs) kept-defs)
                 ((null? kept-defs)
                  (if (null? dyn-non-fn)
                      body-sv
                      (make-dynamic-val 'any base-pay #f #f)))
                 (else
                  (make-dynamic-val 'any (list 'letrec kept-defs base-pay) #f #f))))))))))

(define (eval-in-stage-program-env dict env defs main-expr fuel depth)
  (let* ((norm-forms
          (let norm ((ds defs) (idx 0) (acc '()))
            (if (null? ds)
                (reverse acc)
                (let ((d (car ds)))
                  (if (and (pair? d) (eq? (car d) 'define) (pair? (cdr d)))
                      (let ((target (cadr d)))
                        (if (pair? target)
                            (norm (cdr ds) (+ idx 1)
                                  (cons (list 'define (car target)
                                              (list 'lambda (cdr target) (stage-wrap-body (cddr d))))
                                        acc))
                            (norm (cdr ds) (+ idx 1)
                                  (cons (list 'define target (stage-unwrap-bta (caddr d))) acc))))
                      (norm (cdr ds) (+ idx 1)
                            (cons (list 'stmt d) acc)))))))
         (cell-entries
          (let collect ((ns norm-forms) (acc '()))
            (if (null? ns)
                (reverse acc)
                (let ((n (car ns)))
                  (if (eq? (car n) 'define)
                      (collect (cdr ns)
                               (cons (cons (cadr n)
                                           (cons '%core-anf-cell *stage-val-unspecified*))
                                     acc))
                      (collect (cdr ns) acc))))))
         (prog-env (let bind-c ((cs cell-entries) (ce env))
                     (if (null? cs)
                         ce
                         (bind-c (cdr cs) (stage-env-extend ce (caar cs) (cdar cs)))))))
    (for-each
     (lambda (n)
       (if (eq? (car n) 'define)
           (let ((var (cadr n))
                 (rhs (caddr n)))
             (if (and (pair? rhs) (eq? (car rhs) 'lambda) (pair? (cdr rhs)) (pair? (cddr rhs)))
                 (let* ((params (cadr rhs))
                        (fbody (stage-wrap-body (cddr rhs)))
                        (c-sv (make-static-val 'closure (list '%ctfe-closure params fbody prog-env var) #f #f))
                        (entry (assq var cell-entries)))
                   (if entry (set-cdr! (cdr entry) c-sv)))))))
     norm-forms)
    (let loop ((ns norm-forms) (cf fuel))
      (cond
        ((null? ns)
         (cons prog-env cf))
        ((ctfe-fuel-exhausted? cf)
         (stage-signal-csp-error dict 'ctfe-fuel-exhausted main-expr))
        (else
         (let ((n (car ns)))
           (if (eq? (car n) 'define)
               (let ((var (cadr n))
                     (rhs (caddr n)))
                 (if (and (pair? rhs) (eq? (car rhs) 'lambda))
                     (loop (cdr ns) (ctfe-dec-fuel cf))
                     (let ((v-sv (eval-in-stage dict prog-env rhs (ctfe-dec-fuel cf) depth)))
                       (if (stage-csp-error? v-sv)
                           v-sv
                           (let ((entry (assq var cell-entries)))
                             (if entry (set-cdr! (cdr entry) v-sv))
                             (loop (cdr ns) (ctfe-dec-fuel cf)))))))
               (let ((s-sv (eval-in-stage dict prog-env (cadr n) (ctfe-dec-fuel cf) depth)))
                 (if (stage-csp-error? s-sv)
                     s-sv
                     (loop (cdr ns) (ctfe-dec-fuel cf)))))))))))

(define (eval-in-stage-program dict env defs main-expr fuel depth)
  (let* ((stmt-depth (if (and (car *core-anf-dynamic-eval-mode*)
                              (not (car *ctfe-fuel-elided-active*)))
                         (- depth 1)
                         depth))
         (norm-forms
          (let norm ((ds defs) (idx 0) (acc '()))
            (if (null? ds)
                (reverse acc)
                (let ((d (car ds)))
                  (if (and (pair? d) (eq? (car d) 'define) (pair? (cdr d)))
                      (let ((target (cadr d)))
                        (if (pair? target)
                            (norm (cdr ds) (+ idx 1)
                                  (cons (list 'define (car target)
                                              (list 'lambda (cdr target) (stage-wrap-body (cddr d))))
                                        acc))
                            (norm (cdr ds) (+ idx 1)
                                  (cons (list 'define target (stage-unwrap-bta (caddr d))) acc))))
                      (norm (cdr ds) (+ idx 1)
                            (cons (list 'stmt d) acc))))))))
    (if (stage-dict-now? dict)
        (let ((res (eval-in-stage-program-env dict env defs main-expr fuel stmt-depth)))
          (if (stage-csp-error? res)
              res
              (eval-in-stage dict (car res) main-expr (cdr res) depth)))
        ;; Later dict: convert definitions to letrec-form and delegate
        (let* ((bindings
                (let build ((ns norm-forms) (k 0) (acc '()))
                  (if (null? ns)
                      (reverse acc)
                      (let ((n (car ns)))
                        (if (eq? (car n) 'define)
                            (build (cdr ns) (+ k 1) (cons (list (cadr n) (caddr n)) acc))
                            (build (cdr ns) (+ k 1)
                                   (cons (list (stage-poly-lower-gensym "prog$") (cadr n)) acc))))))))
          (if (null? bindings)
              (eval-in-stage dict env main-expr fuel depth)
              (eval-in-stage-letrec dict env bindings main-expr fuel depth))))))

(define (eval-in-stage-begin-prep dict env exprs fuel depth)
  (let loop ((es exprs)
             (curr-env env)
             (curr-fuel fuel)
             (last-sv *stage-val-unspecified*))
    (cond
      ((null? es)
       (list '%begin-done last-sv))
      ((ctfe-fuel-exhausted? curr-fuel)
       (stage-signal-csp-error dict 'ctfe-fuel-exhausted exprs))
      (else
       (let ((raw-form (car es)))
         (cond
           ((and (pair? raw-form) (eq? (car raw-form) 'define-theorem))
            (let ((prev-err (proof-error-count)))
              (proof-expand-define-theorem raw-form)
              (if (> (proof-error-count) prev-err)
                  (stage-signal-csp-error dict 'proof-theorem-failed raw-form)
                  (loop (cdr es) curr-env (ctfe-dec-fuel curr-fuel) *stage-val-true*))))
           ((and (pair? raw-form) (memq (car raw-form) '(define define/total)) (pair? (cdr raw-form)))
            (let* ((prev-err (proof-error-count))
                   (form (if (eq? (car raw-form) 'define/total)
                             (proof-expand-define-total raw-form)
                             raw-form)))
              (if (> (proof-error-count) prev-err)
                  (stage-signal-csp-error dict 'proof-totality-failed raw-form)
                  (let* ((target (cadr form))
                         (def-name (if (pair? target) (car target) target))
                         (def-sv (eval-in-stage dict curr-env form (ctfe-dec-fuel curr-fuel) depth)))
                    (if (stage-csp-error? def-sv)
                        def-sv
                        (loop (cdr es)
                              (stage-env-extend curr-env def-name def-sv)
                              (ctfe-dec-fuel curr-fuel)
                              def-sv))))))
           ((null? (cdr es))
            (list '%begin-tail curr-env raw-form (ctfe-dec-fuel curr-fuel)))
           (else
            (let ((sv (eval-in-stage dict curr-env raw-form (ctfe-dec-fuel curr-fuel) depth)))
              (if (stage-csp-error? sv)
                  sv
                  (loop (cdr es) curr-env (ctfe-dec-fuel curr-fuel) sv))))))))))

(define (eval-in-stage-invoke-sv dict sv arg-svs fuel depth)
  (let ((callee (stage-val-payload sv)))
    (if (and (pair? callee)
             (or (eq? (car callee) '%ctfe-closure)
                 (eq? (car callee) '%res-closure))
             (= (length (cadr callee)) (length arg-svs)))
        (let* ((is-res? (eq? (car callee) '%res-closure))
               (params (cadr callee))
               (fbody (caddr callee))
               (cenv (cadddr callee))
               (tail (cddddr callee))
               (c-fname (if (and (not is-res?) (pair? tail)) (car tail) #f))
               (rec-specs (if is-res?
                              (if (pair? tail) (car tail) #f)
                              (if (and (pair? tail) (pair? (cdr tail))) (cadr tail) #f)))
               (rec-env (if rec-specs
                            (stage-bind-rec-specs cenv rec-specs)
                            (if c-fname (stage-env-extend cenv c-fname sv) cenv)))
               (call-env (let bind ((ps params) (vs arg-svs) (ce rec-env))
                           (if (null? ps) ce (bind (cdr ps) (cdr vs) (stage-env-extend ce (car ps) (car vs)))))))
          (eval-in-stage dict call-env fbody fuel depth))
        (let* ((arg-vals (extract-payloads arg-svs))
               (res (stage-emit-call dict callee arg-vals)))
          (if (ctfe-failure? res)
              (stage-signal-csp-error dict 'now-call-failed (cons callee arg-vals))
              (make-static-val (stage-constant-type res) res #f #f))))))

(define (eval-in-stage dict env expr fuel depth)
  (let ((now-d? (stage-dict-now? dict))
        (dyn-m? (car *core-anf-dynamic-eval-mode*)))
    (let step ((env env) (expr expr) (fuel fuel) (depth depth) (tail-target #f))
      ;; 1. Resource bounds check (CWE-400 guard)
      (cond
        ((ctfe-fuel-exhausted? fuel)
         (stage-signal-csp-error dict 'ctfe-fuel-exhausted expr))
        ((<= depth 0)
         (stage-signal-csp-error dict 'ctfe-depth-overflow expr))

        ;; 2. Literals / Constants
        ((boolean? expr)
         (if expr *stage-val-true* *stage-val-false*))
        ((or (number? expr) (char? expr) (string? expr) (null? expr))
         (make-static-val (stage-constant-type expr) expr #f #f))

        ;; 3. Quoted forms
        ((and (pair? expr) (eq? (car expr) 'quote))
         (if (and (pair? (cdr expr)) (null? (cddr expr)))
             (make-static-val 'quoted (cadr expr) #f #f)
             (stage-signal-csp-error dict 'invalid-quote-syntax expr)))

        ;; 4. Symbols (Variable References)
        ((symbol? expr)
         (let ((entry (stage-env-lookup-entry env expr)))
           (if entry
               (let* ((raw-found (cdr entry))
                      (found (if (and (pair? raw-found) (eq? (car raw-found) '%core-anf-cell))
                                 (cdr raw-found)
                                 raw-found)))
                 (cond
                   ((stage-val? found) found)
                   ((and (pair? found)
                         (or (eq? (car found) '%ctfe-closure)
                             (eq? (car found) '%res-closure)))
                    (make-static-val 'closure found #f #f))
                   (else
                    (make-static-val (stage-constant-type found) found #f #f))))
               (if now-d?
                   (stage-signal-csp-error dict 'unbound-variable expr)
                   (make-dynamic-val 'unknown expr #f #f)))))

        ;; 5. Non-pair forms (bytevectors, vectors, etc.)
        ((not (pair? expr))
         (make-static-val 'constant expr #f #f))

        ;; 6. Compound expressions (direct self-tail jumps on tail forms)
        (else
         (let* ((head (car expr))
                (f1 (ctfe-dec-fuel fuel))
                (d1 (if (car *ctfe-fuel-elided-active*) depth (- depth 1)))
                (dtail (if dyn-m? depth d1)))
           (cond
             ;; Top-level program wrapper from R7RS Core ANF frontend: (%program defs main)
             ((eq? head '%program)
              (if (and (pair? (cdr expr)) (pair? (cddr expr)))
                  (if now-d?
                      (let ((prep (eval-in-stage-program-env dict env (cadr expr) (caddr expr) f1 d1)))
                        (if (stage-csp-error? prep)
                            prep
                            (step (car prep) (caddr expr) (cdr prep) dtail tail-target)))
                      (eval-in-stage-program dict env (cadr expr) (caddr expr) f1 d1))
                  (stage-signal-csp-error dict 'invalid-program-syntax expr)))

             ;; Residual ANF wrapper forms (L-Residual-ANF / L_anf)
             ((eq? head 'atom-value)
              (if (pair? (cdr expr))
                  (let ((v (cadr expr)))
                    (if (and (pair? v) (eq? (car v) 'quote))
                        (make-static-val 'quoted (cadr v) #f #f)
                        (step env v f1 dtail tail-target)))
                  (stage-signal-csp-error dict 'invalid-atom-value-syntax expr)))

             ((eq? head '%global-ref)
              (if (pair? (cdr expr))
                  (step env (cadr expr) f1 dtail tail-target)
                  (stage-signal-csp-error dict 'invalid-global-ref-syntax expr)))

             ((eq? head 'local-slot-ref)
              (if (pair? (cdr expr))
                  (let ((idx-sv (eval-in-stage dict env (cadr expr) f1 d1)))
                    (if (stage-csp-error? idx-sv)
                        idx-sv
                        (if (and now-d? (stage-val-pure-static? idx-sv))
                            (let ((b (assq (stage-val-payload idx-sv) env)))
                              (if b
                                  (make-static-val (stage-constant-type (cdr b)) (cdr b) #f #f)
                                  (stage-signal-csp-error dict 'unbound-local-slot (stage-val-payload idx-sv))))
                            (make-dynamic-val 'any (list 'local-slot-ref (stage-sv->residual-expr dict idx-sv)) #f #f))))
                  (stage-signal-csp-error dict 'invalid-local-slot-ref expr)))

             ;; Mutable variable assignment
             ((or (eq? head 'set!) (eq? head '%global-set!))
              (if (and (pair? (cdr expr)) (pair? (cddr expr)))
                  (let* ((var (cadr expr))
                         (val-sv (eval-in-stage dict env (caddr expr) f1 d1)))
                    (cond
                      ((stage-csp-error? val-sv) val-sv)
                      (now-d?
                       (let ((entry (stage-env-lookup-entry env var)))
                         (if (and entry (pair? (cdr entry)) (eq? (car (cdr entry)) '%core-anf-cell))
                             (begin
                               (set-cdr! (cdr entry) val-sv)
                               val-sv)
                             (stage-signal-csp-error dict 'immutable-or-unbound-set! expr))))
                      (else
                       (make-dynamic-val 'any (list 'set! var (stage-sv->residual-expr dict val-sv)) #f #f))))
                  (stage-signal-csp-error dict 'invalid-set-syntax expr)))

             ;; Multiple values (R7RS values / %values)
             ((or (eq? head 'values) (eq? head '%values))
              (let loop ((as (cdr expr)) (cf f1) (acc '()))
                (cond
                  ((null? as)
                   (let ((svs (reverse acc)))
                     (cond
                       ((= (length svs) 1) (car svs))
                       ((and now-d? (all-pure-static? svs))
                        (make-static-val 'values (cons '%core-anf-values (extract-payloads svs)) #f #f))
                       (now-d?
                        (stage-signal-csp-error dict 'now-stage-cannot-evaluate-dynamic expr))
                       (else
                        (let* ((lifted (extract-lifted-payloads dict svs))
                               (csp-err (find-first-csp-error lifted)))
                          (if csp-err
                              csp-err
                              (make-dynamic-val 'any (cons '%values lifted) #f #f)))))))
                  ((ctfe-fuel-exhausted? cf)
                   (stage-signal-csp-error dict 'ctfe-fuel-exhausted expr))
                  (else
                   (let ((sv (eval-in-stage dict env (car as) (ctfe-dec-fuel cf) d1)))
                     (if (stage-csp-error? sv)
                         sv
                         (loop (cdr as) (ctfe-dec-fuel cf) (cons sv acc))))))))

             ;; Multiple-value receiver (call-with-values / %call-with-values)
             ((or (eq? head 'call-with-values) (eq? head '%call-with-values))
              (if (and (pair? (cdr expr)) (pair? (cddr expr)))
                  (let ((prod-sv (eval-in-stage dict env (cadr expr) f1 d1)))
                    (if (stage-csp-error? prod-sv)
                        prod-sv
                        (let ((cons-sv (eval-in-stage dict env (caddr expr) f1 d1)))
                          (if (stage-csp-error? cons-sv)
                              cons-sv
                              (if now-d?
                                  (let ((produced-sv (eval-in-stage-invoke-sv dict prod-sv '() f1 d1)))
                                    (if (stage-csp-error? produced-sv)
                                        produced-sv
                                        (let* ((pay (stage-val-payload produced-sv))
                                               (arg-svs (if (and (pair? pay) (eq? (car pay) '%core-anf-values))
                                                            (map (lambda (v)
                                                                   (make-static-val (stage-constant-type v) v #f #f))
                                                                 (cdr pay))
                                                            (list produced-sv))))
                                          (eval-in-stage-invoke-sv dict cons-sv arg-svs f1 dtail))))
                                  (make-dynamic-val
                                   'any
                                   (list '%call-with-values
                                         (stage-sv->residual-expr dict prod-sv)
                                         (stage-sv->residual-expr dict cons-sv))
                                   #f #f))))))
                  (stage-signal-csp-error dict 'invalid-call-with-values-syntax expr)))

             ;; First-class continuation (call/cc / %raw-call/cc)
             ((or (eq? head 'call/cc) (eq? head 'call-with-current-continuation) (eq? head '%raw-call/cc))
              (if (pair? (cdr expr))
                  (let ((proc-sv (eval-in-stage dict env (cadr expr) f1 d1)))
                    (cond
                      ((stage-csp-error? proc-sv) proc-sv)
                      (now-d?
                       (let ((hook (car *core-anf-trace-hook-cell*)))
                         (if (procedure? hook)
                             (hook 'deopt-callcc expr env #f)))
                       (call-with-current-continuation
                        (lambda (k)
                          (let* ((k-proc (lambda (val) (k (make-static-val (stage-constant-type val) val #f #f))))
                                 (k-sv (make-static-val 'procedure k-proc #f #f)))
                            (eval-in-stage-invoke-sv dict proc-sv (list k-sv) f1 d1)))))
                      (else
                       (make-dynamic-val 'any (list '%raw-call/cc (stage-sv->residual-expr dict proc-sv)) #f #f))))
                  (stage-signal-csp-error dict 'invalid-callcc-syntax expr)))

             ;; Meta-tracing JIT merge point & speculative type guard hooks (Issue #1027)
             ((or (eq? head 'jit-merge-point) (eq? head 'jit-merge-point!))
              (if (and (pair? (cdr expr)) (pair? (cddr expr)))
                  (let ((tag-sv (eval-in-stage dict env (cadr expr) f1 d1)))
                    (if (stage-csp-error? tag-sv)
                        tag-sv
                        (let ((st-sv (eval-in-stage dict env (caddr expr) f1 d1)))
                          (if (stage-csp-error? st-sv)
                              st-sv
                              (if now-d?
                                  (let ((hook (car *core-anf-trace-hook-cell*)))
                                    (if (procedure? hook)
                                        (hook 'merge-point
                                              (stage-val-payload tag-sv)
                                              (stage-val-payload st-sv)
                                              env))
                                    *stage-val-false*)
                                  (make-dynamic-val
                                   'any
                                   (list 'jit-merge-point
                                         (stage-sv->residual-expr dict tag-sv)
                                         (stage-sv->residual-expr dict st-sv))
                                   #f #f))))))
                  (stage-signal-csp-error dict 'invalid-jit-merge-point expr)))

             ((or (eq? head 'jit-guard-type) (eq? head 'jit-guard-type!))
              (if (and (pair? (cdr expr)) (pair? (cddr expr)) (pair? (cdddr expr)))
                  (let ((v-sv (eval-in-stage dict env (cadr expr) f1 d1)))
                    (if (stage-csp-error? v-sv)
                        v-sv
                        (let ((t-sv (eval-in-stage dict env (caddr expr) f1 d1)))
                          (if (stage-csp-error? t-sv)
                              t-sv
                              (let ((f-sv (eval-in-stage dict env (cadddr expr) f1 d1)))
                                (if (stage-csp-error? f-sv)
                                    f-sv
                                    (if now-d?
                                        (let ((hook (car *core-anf-trace-hook-cell*)))
                                          (if (procedure? hook)
                                              (hook 'guard-type
                                                    (stage-val-payload v-sv)
                                                    (stage-val-payload t-sv)
                                                    (stage-val-payload f-sv)))
                                          v-sv)
                                        (make-dynamic-val
                                         'any
                                         (list 'jit-guard-type
                                               (stage-sv->residual-expr dict v-sv)
                                               (stage-sv->residual-expr dict t-sv)
                                               (stage-sv->residual-expr dict f-sv))
                                         #f #f))))))))
                  (stage-signal-csp-error dict 'invalid-jit-guard-type expr)))

             ;; Conditional: (if / if-anf test then [else])
             ((or (eq? head 'if) (eq? head 'if-anf))
              (let ((test-expr (cadr expr))
                    (then-expr (caddr expr))
                    (else-expr (if (null? (cdddr expr)) #f (cadddr expr))))
                (let ((test-sv (eval-in-stage dict env test-expr f1 d1)))
                  (cond
                    ((stage-csp-error? test-sv) test-sv)
                    ((stage-val-pure-static? test-sv)
                     ;; Static branch decision: dead branch is eliminated at compile-time!
                     (if (stage-val-payload test-sv)
                         (step env then-expr f1 depth tail-target)
                         (if else-expr
                             (step env else-expr f1 depth tail-target)
                             *stage-val-false*)))
                    (else
                     ;; Dynamic / PSDS branch: emit residual if-anf
                     (let ((res-expr
                            (stage-emit-if
                             dict
                             (stage-val-payload test-sv)
                             (lambda ()
                               (let ((th-sv (eval-in-stage dict env then-expr f1 d1)))
                                 (if (stage-val? th-sv) (stage-val-payload th-sv) th-sv)))
                             (lambda ()
                               (if else-expr
                                   (let ((el-sv (eval-in-stage dict env else-expr f1 d1)))
                                     (if (stage-val? el-sv) (stage-val-payload el-sv) el-sv))
                                   #f)))))
                       (make-dynamic-val 'any res-expr #f #f)))))))

             ;; Sequential: (begin e ...) with internal define support
             ((eq? head 'begin)
              (let ((prep (eval-in-stage-begin-prep dict env (cdr expr) f1 d1)))
                (cond
                  ((stage-csp-error? prep) prep)
                  ((eq? (car prep) '%begin-tail)
                   (step (cadr prep) (caddr prep) (cadddr prep) dtail tail-target))
                  (else (cadr prep)))))

             ;; Proof forms when evaluated directly
             ((eq? head 'define/total)
              (let* ((prev-err (proof-error-count))
                     (def-form (proof-expand-define-total expr)))
                (if (> (proof-error-count) prev-err)
                    (stage-signal-csp-error dict 'proof-totality-failed expr)
                    (step env def-form f1 depth tail-target))))
             ((eq? head 'define-theorem)
              (let ((prev-err (proof-error-count)))
                (proof-expand-define-theorem expr)
                (if (> (proof-error-count) prev-err)
                    (stage-signal-csp-error dict 'proof-theorem-failed expr)
                    *stage-val-true*)))
             ((eq? head '%proof-seal)
              (if (proof-valid-seal? expr)
                  (step env (proof-seal-inner expr) f1 depth tail-target)
                  (stage-signal-csp-error dict 'proof-forged-seal expr)))

             ;; Function / variable definition: (define (fn params ...) body ...)
             ((eq? head 'define)
              (if (and (pair? (cdr expr)) (pair? (cddr expr)))
                  (let ((target (cadr expr)))
                    (if (pair? target)
                        (let ((fn-name (car target))
                              (params (cdr target))
                              (fbody (stage-wrap-body (cddr expr))))
                          (make-static-val 'closure (list '%ctfe-closure params fbody env fn-name) #f #f))
                        (eval-in-stage dict env (caddr expr) f1 d1)))
                  (stage-signal-csp-error dict 'invalid-define-syntax expr)))

             ;; Derived conditionals & short-circuit logic
             ((eq? head 'cond)
              (step env (stage-desugar-cond (cdr expr)) f1 dtail tail-target))

             ((eq? head 'and)
              (step env (stage-desugar-and (cdr expr)) f1 dtail tail-target))

             ((eq? head 'or)
              (step env (stage-desugar-or (cdr expr)) f1 dtail tail-target))

             ;; Local Bindings: named let or standard let / let-anf / let-call
             ((or (eq? head 'let) (eq? head 'let-anf) (eq? head 'let-call))
              (cond
                ((and (eq? head 'let)
                      (pair? (cdr expr))
                      (symbol? (cadr expr))
                      (pair? (cddr expr))
                      (pair? (cdddr expr)))
                 (step env (stage-desugar-named-let (cadr expr) (caddr expr) (cdddr expr)) f1 dtail tail-target))
                ((and (pair? (cdr expr)) (pair? (cddr expr)))
                 (let ((bindings (cadr expr))
                       (body (stage-wrap-body (cddr expr))))
                   (if now-d?
                       (if (and (pair? bindings) (null? (cdr bindings)))
                           ;; Single-binding Now fast path (typical let-anf / let-call)
                           (let* ((b (car bindings))
                                  (val-sv (eval-in-stage dict env (cadr b) (ctfe-dec-fuel f1) d1)))
                             (if (stage-csp-error? val-sv)
                                 val-sv
                                 (step (stage-env-extend env (car b) val-sv)
                                       body (ctfe-dec-fuel f1) dtail tail-target)))
                           (let ((res (eval-in-stage-let-env dict env bindings f1 d1)))
                             (if (stage-csp-error? res)
                                 res
                                 (step (car res) body (cdr res) dtail tail-target))))
                       (eval-in-stage-let dict env bindings body f1 d1))))
                (else
                 (stage-signal-csp-error dict 'invalid-let-syntax expr))))

             ;; Mutual / Recursive Bindings: (letrec ((var val) ...) body ...)
             ((eq? head 'letrec)
              (if (and (pair? (cdr expr)) (pair? (cddr expr)))
                  (let ((bindings (cadr expr))
                        (body (stage-wrap-body (cddr expr))))
                    (if now-d?
                        (let ((final-env (eval-in-stage-letrec-env dict env bindings f1 d1)))
                          (if (stage-csp-error? final-env)
                              final-env
                              (step final-env body (ctfe-dec-fuel f1) dtail tail-target)))
                        (eval-in-stage-letrec dict env bindings body f1 d1)))
                  (stage-signal-csp-error dict 'invalid-let-syntax expr)))

             ;; Case Dispatch: (case key-expr ((datum ...) body ...) ... [(else body ...)])
             ((eq? head 'case)
              (if (and (pair? (cdr expr)) (pair? (cddr expr)))
                  (step env (stage-desugar-case (cadr expr) (cddr expr)) f1 dtail tail-target)
                  (stage-signal-csp-error dict 'invalid-case-syntax expr)))

             ;; Sequential Bindings: (let* ((var val) ...) body ...)
             ((eq? head 'let*)
              (if (and (pair? (cdr expr)) (pair? (cddr expr)))
                  (let ((bindings (cadr expr))
                        (body (stage-wrap-body (cddr expr))))
                    (if now-d?
                        (let ((res (eval-in-stage-let-env dict env bindings f1 d1)))
                          (if (stage-csp-error? res)
                              res
                              (step (car res) body (cdr res) dtail tail-target)))
                        (eval-in-stage-let* dict env bindings body f1 d1)))
                  (stage-signal-csp-error dict 'invalid-let-syntax expr)))

             ;; Pure Lambda Definition & Local Invocation
             ((eq? head 'lambda)
              (if (and (pair? (cdr expr)) (pair? (cddr expr)))
                  (let ((params (cadr expr))
                        (lbody (stage-wrap-body (cddr expr))))
                    (if now-d?
                        (make-static-val 'closure (list '%ctfe-closure params lbody env) #f #f)
                        (make-dynamic-val 'procedure expr #f #f)))
                  (stage-signal-csp-error dict 'invalid-lambda-syntax expr)))

             ;; Meta-Stage Constructs (DSN-33-03 §6.1)
             ((eq? head 'stage-now)
              (if (pair? (cdr expr))
                  (let* ((now-d (make-now-dict))
                         (sv (eval-in-stage now-d env (cadr expr) f1 d1)))
                    (cond
                      ((stage-csp-error? sv) sv)
                      (now-d? sv)
                      (else
                       (let ((p (stage-val-payload sv)))
                         (make-static-val (stage-val-tag sv) p (stage-val-host-span sv) (stage-val-guest-span sv))))))
                  (stage-signal-csp-error dict 'invalid-stage-syntax expr)))

             ((eq? head 'stage-later)
              (if (pair? (cdr expr))
                  (let ((later-d (make-later-dict)))
                    (eval-in-stage later-d env (cadr expr) f1 d1))
                  (stage-signal-csp-error dict 'invalid-stage-syntax expr)))

             ((eq? head 'stage-lift)
              (if (pair? (cdr expr))
                  (let* ((now-d (make-now-dict))
                         (sv (eval-in-stage now-d env (cadr expr) f1 d1)))
                    (cond
                      ((stage-csp-error? sv) sv)
                      ((stage-val-pure-static? sv)
                       (let* ((later-d (make-later-dict))
                              (lifted (stage-lift-val later-d (stage-val-payload sv) sv)))
                         (if (stage-csp-error? lifted)
                             lifted
                             (make-static-val 'lifted lifted (stage-val-host-span sv) (stage-val-guest-span sv)))))
                      (else
                       (stage-signal-csp-error dict 'now-stage-cannot-evaluate-dynamic expr))))
                  (stage-signal-csp-error dict 'invalid-stage-syntax expr)))

             ((eq? head 'stage-quasiquote)
              (if (pair? (cdr expr))
                  (eval-in-stage dict env (cadr expr) f1 d1)
                  (stage-signal-csp-error dict 'invalid-stage-syntax expr)))

             ;; BTA 4-Valued Lattice Annotated Form (DSN-33-03 §2.5, §4.1 & Issue #891)
             ((eq? head '%bta-annotated)
              (if (and (pair? (cdr expr)) (pair? (cddr expr)))
                  (let ((bt (cadr expr))
                        (inner (caddr expr)))
                    (cond
                      ((and (eq? bt 'static) (stage-pure-expression? inner))
                       (let* ((now-d (make-now-dict))
                              (res-sv (eval-in-stage now-d env inner f1 d1)))
                         (cond
                           ((stage-csp-error? res-sv)
                            (step env inner f1 dtail tail-target))
                           (now-d?
                            res-sv)
                           (else
                            (make-static-val (stage-val-tag res-sv)
                                             (stage-val-payload res-sv)
                                             (stage-val-host-span res-sv)
                                             (stage-val-guest-span res-sv))))))
                      (else
                       (step env inner f1 dtail tail-target))))
                  (stage-signal-csp-error dict 'invalid-bta-syntax expr)))

             ((and (eq? head 'call-anf) (not (pair? (cdr expr))))
              (stage-signal-csp-error dict 'invalid-call-anf-syntax expr))

             ((not now-d?)
              (if (eq? head 'call-anf)
                  (eval-in-stage-apply dict env (cadr expr) (cddr expr) f1 d1)
                  (eval-in-stage-apply dict env head (cdr expr) f1 d1)))

             ;; Unified Now-mode Function / Primitive Application (call-anf & direct application)
             (else
              (let ((app-head (if (eq? head 'call-anf) (cadr expr) head))
                    (app-args (if (eq? head 'call-anf) (cddr expr) (cdr expr))))
                (if (and (stage-known-primitive? app-head)
                         (pair? app-args)
                         (pair? (cdr app-args))
                         (null? (cddr app-args)))
                    (let* ((fa (ctfe-dec-fuel f1))
                           (sv1 (eval-in-stage dict env (car app-args) fa d1)))
                      (if (stage-csp-error? sv1)
                          sv1
                          (let* ((fb (ctfe-dec-fuel fa))
                                 (sv2 (eval-in-stage dict env (cadr app-args) fb d1)))
                            (if (stage-csp-error? sv2)
                                sv2
                                (eval-in-stage-apply-known-prim-2 dict app-head sv1 sv2 #f)))))
                    (let ((args-res (eval-in-stage-eval-args dict env app-args f1 d1)))
                      (if (stage-csp-error? args-res)
                          args-res
                          (let ((evaled-args (car args-res))
                                (curr-fuel (cdr args-res)))
                            (if (stage-known-primitive? app-head)
                                (eval-in-stage-apply-known-prim dict app-head evaled-args #f)
                                (let ((callee-sv (eval-in-stage dict env app-head curr-fuel d1)))
                                  (if (stage-csp-error? callee-sv)
                                      callee-sv
                                      (let ((callee (stage-val-payload callee-sv)))
                                        (if (and (pair? callee)
                                                 (or (eq? (car callee) '%ctfe-closure)
                                                     (eq? (car callee) '%res-closure))
                                                 (stage-arity-matches? (cadr callee) evaled-args))
                                            (let* ((is-res? (eq? (car callee) '%res-closure))
                                                   (params (cadr callee))
                                                   (fbody (caddr callee)))
                                              (if (and tail-target
                                                       (eq? fbody (car tail-target))
                                                       (eq? params (cadr tail-target)))
                                                  (let ((frame-env (caddr tail-target)))
                                                    (stage-update-frame! params evaled-args frame-env)
                                                    (step frame-env fbody curr-fuel dtail tail-target))
                                                  (let* ((cenv (cadddr callee))
                                                         (tail (cddddr callee))
                                                         (c-fname (if (and (not is-res?) (pair? tail))
                                                                      (car tail)
                                                                      (if (symbol? app-head) app-head #f)))
                                                         (rec-specs (if is-res?
                                                                        (if (pair? tail) (car tail) #f)
                                                                        (if (and (pair? tail) (pair? (cdr tail)))
                                                                            (cadr tail)
                                                                            #f)))
                                                         (rec-env (if rec-specs
                                                                      (stage-bind-rec-specs cenv rec-specs)
                                                                      (if c-fname (stage-env-extend cenv c-fname callee-sv) cenv)))
                                                         (frame-env (stage-build-frame-cells params evaled-args rec-env))
                                                         (next-tail (if (and dyn-m?
                                                                             (pair? params)
                                                                             (not (stage-expr-captures-closure? fbody)))
                                                                        (list fbody params frame-env)
                                                                        #f))
                                                         (elide-this? (and (symbol? c-fname) (proof-fn-terminating-sealed? c-fname)))
                                                         (prev-elide (car *ctfe-fuel-elided-active*)))
                                                    (if elide-this?
                                                        (proof-record-fuel-elided!))
                                                    (if (eq? prev-elide elide-this?)
                                                        (step frame-env fbody curr-fuel dtail next-tail)
                                                        (begin
                                                          (set-car! *ctfe-fuel-elided-active* elide-this?)
                                                          (let ((res (eval-in-stage dict frame-env fbody curr-fuel dtail)))
                                                            (set-car! *ctfe-fuel-elided-active* prev-elide)
                                                            res))))))
                                            (let* ((arg-vals (extract-payloads evaled-args))
                                                   (res (stage-emit-call dict callee arg-vals)))
                                              (if (ctfe-failure? res)
                                                  (stage-signal-csp-error dict 'now-call-failed (cons app-head arg-vals))
                                                  (make-static-val (stage-constant-type res) res #f #f)))))))))))))))))))))

;;; -----------------------------------------------------------------------
;;; 13. Relative Stage-Level Transition & High-Level Evaluator Interface
;;; -----------------------------------------------------------------------

(define (stage-eval-level dict-now dict-later env expr fuel depth stage-level)
  (cond
    ((< stage-level 0)
     (stage-signal-csp-error dict-later 'invalid-negative-stage-level expr))
    ((> stage-level 0)
     ;; Higher stage: execute immediately via Now dictionary
     (eval-in-stage dict-now env expr fuel depth))
    (else
     ;; Stage-level 0: transition to Later dictionary (residual code generation)
     (eval-in-stage dict-later env expr fuel depth))))

(define (stage-eval-expr dict env expr)
  (eval-in-stage dict env expr *ctfe-default-step-limit* *ctfe-default-depth-limit*))


;;; -----------------------------------------------------------------------
;;; 14. Single-Source Semantic Oracle Interface (DSN-33-03 §3.6)
;;; -----------------------------------------------------------------------

(define (eval-with-now-oracle-opt expr env fuel depth)
  (let* ((now-d (make-now-dict))
         (res (eval-in-stage now-d env expr fuel depth)))
    (cond
      ((stage-csp-error? res) #f)
      ((stage-val? res)
       (let ((p (stage-val-payload res)))
         (val->ast-const p)))
      (else #f))))

(define (eval-with-now-oracle expr)
  (eval-with-now-oracle-opt expr '() *ctfe-default-step-limit* *ctfe-default-depth-limit*))

(register-language-evaluator! 'L_stage_poly
  (lambda (expr env fuel depth)
    (eval-with-now-oracle-opt expr env fuel depth)))


;;; =======================================================================
;;; Binding-Time Analysis (BTA) Engine (DSN-33-03 §4.1)
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 15. BTA Environment & Inference Rules
;;; -----------------------------------------------------------------------

(define (bta-env-empty) '())

(define (bta-env-lookup env var)
  (let ((entry (assq var env)))
    (if entry
        (cdr entry)
        'dynamic)))

(define (bta-env-extend env var type)
  (cons (cons var type) env))

(define (bta-infer-expr expr env)
  (cond
    ;; 1. Self-evaluating constants & literals
    ((or (number? expr) (boolean? expr) (char? expr) (string? expr) (null? expr))
     'static)

    ;; 2. Quoted datums
    ((and (pair? expr) (eq? (car expr) 'quote))
     'static)

    ;; 3. Variable references
    ((symbol? expr)
     (bta-env-lookup env expr))

    ;; 4. Non-pair forms
    ((not (pair? expr))
     'static)

    ;; 5. Compound forms
    (else
     (let ((head (car expr)))
       (case head
         ;; Conditional: (if test then [else])
         ((if)
          (let ((test-bt (bta-infer-expr (cadr expr) env))
                (then-bt (bta-infer-expr (caddr expr) env))
                (else-bt (if (pair? (cdddr expr))
                             (bta-infer-expr (cadddr expr) env)
                             'static)))
            (if (eq? test-bt 'static)
                (bta-join then-bt else-bt)
                'dynamic)))

         ;; Sequential: (begin e ...)
         ((begin)
          (let loop ((es (cdr expr)) (last-bt 'static))
            (if (null? es)
                last-bt
                (loop (cdr es) (bta-infer-expr (car es) env)))))

         ;; Local Bindings: named let or standard (let ((x e) ...) body)
         ((let)
          (cond
            ((and (pair? (cdr expr))
                  (symbol? (cadr expr))
                  (pair? (cddr expr))
                  (pair? (cdddr expr)))
             (bta-infer-expr (stage-desugar-named-let (cadr expr) (caddr expr) (cdddr expr)) env))
            ((and (pair? (cdr expr)) (pair? (cddr expr)))
             (let ((bindings (cadr expr))
                   (body (stage-wrap-body (cddr expr))))
               (let loop ((bs bindings) (curr-env env))
                 (if (null? bs)
                     (bta-infer-expr body curr-env)
                     (let* ((b (car bs))
                            (var (car b))
                            (rhs (cadr b))
                            (rhs-bt (bta-infer-expr rhs env)))
                       (loop (cdr bs) (bta-env-extend curr-env var rhs-bt)))))))
            (else 'dynamic)))

         ;; Mutual / Recursive Bindings: (letrec ((fn val) ...) body ...)
         ((letrec)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)))
              (let* ((bindings (cadr expr))
                     (body (stage-wrap-body (cddr expr)))
                     (rec-env (let loop ((bs bindings) (ce env))
                                (if (null? bs)
                                    ce
                                    (let* ((b (car bs))
                                           (var (car b))
                                           (rhs (cadr b))
                                           (bt (if (and (pair? rhs) (eq? (car rhs) 'lambda))
                                                   'static
                                                   'dynamic)))
                                      (loop (cdr bs) (bta-env-extend ce var bt)))))))
                (bta-infer-expr body rec-env))
              'dynamic))

         ;; Case Dispatch: (case key-expr ((datum ...) body ...) ... [(else body ...)])
         ((case)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)))
              (let* ((key-bt (bta-infer-expr (cadr expr) env))
                     (clause-bts (map (lambda (c)
                                        (if (and (pair? c) (pair? (cdr c)))
                                            (bta-infer-expr (stage-wrap-body (cdr c)) env)
                                            'static))
                                      (cddr expr))))
                (if (eq? key-bt 'static)
                    (let loop ((bts clause-bts) (acc 'static))
                      (if (null? bts) acc (loop (cdr bts) (bta-join acc (car bts)))))
                    'dynamic))
              'dynamic))

         ;; Pairs & PSDS constructor: (cons a b)
         ((cons)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)))
              (let ((car-bt (bta-infer-expr (cadr expr) env))
                    (cdr-bt (bta-infer-expr (caddr expr) env)))
                (if (and (eq? car-bt 'static) (eq? cdr-bt 'static))
                    'static
                    'psds))
              'dynamic))

         ;; Pair accessors: (car p), (cdr p)
         ((car cdr)
          (if (pair? (cdr expr))
              (let ((arg-bt (bta-infer-expr (cadr expr) env)))
                (cond
                  ((eq? arg-bt 'static) 'static)
                  ((eq? arg-bt 'psds) 'dynamic)
                  (else 'dynamic)))
              'dynamic))

         ;; Known Primitives
         (else
          (if (stage-known-primitive? head)
              (let loop ((args (cdr expr)))
                (cond
                  ((null? args) 'static)
                  ((eq? (bta-infer-expr (car args) env) 'static)
                   (loop (cdr args)))
                  (else 'dynamic)))
              'dynamic)))))))

(define (bta-annotate-ast expr env)
  (let ((bt (bta-infer-expr expr env)))
    (list '%bta-annotated bt expr)))

(define (bta-annotated? x)
  (and (pair? x) (eq? (car x) '%bta-annotated)))

(define (bta-annotation-type x)
  (if (bta-annotated? x) (cadr x) 'dynamic))

(define (bta-annotation-expr x)
  (if (bta-annotated? x) (caddr x) x))

;;; -----------------------------------------------------------------------
;;; Hybrid BTA Static Environment Extraction & Recursive AST Annotation
;;; Conforms to DSN-33-03 §2.5, §4.1 & Issue #891
;;; -----------------------------------------------------------------------

(define (bta-extract-static-env bta-env runtime-env)
  (let loop ((bs (if (list? bta-env) bta-env '())) (acc '()))
    (if (null? bs)
        (reverse acc)
        (let* ((b (car bs))
               (var (car b))
               (bt (cdr b)))
          (if (or (eq? bt 'static) (eq? bt 'psds))
              (let ((entry (assq var runtime-env)))
                (if entry
                    (loop (cdr bs) (cons entry acc))
                    (loop (cdr bs) acc)))
              (loop (cdr bs) acc))))))

(define (bta-annotate-ast-recursive expr env)
  (cond
    ((or (number? expr) (boolean? expr) (char? expr) (string? expr) (null? expr))
     (list '%bta-annotated 'static expr))
    ((symbol? expr)
     (let ((bt (let ((entry (assq expr env)))
                 (if entry (cdr entry) 'dynamic))))
       (list '%bta-annotated bt expr)))
    ((not (pair? expr))
     (list '%bta-annotated 'static expr))
    ((eq? (car expr) 'quote)
     (list '%bta-annotated 'static expr))
    ((eq? (car expr) '%bta-annotated)
     expr)
    (else
     (let ((head (car expr)))
       (case head
         ((if)
          (let* ((test-ann (bta-annotate-ast-recursive (cadr expr) env))
                 (then-ann (bta-annotate-ast-recursive (caddr expr) env))
                 (else-ann (if (pair? (cdddr expr))
                               (bta-annotate-ast-recursive (cadddr expr) env)
                               #f))
                 (test-bt (bta-annotation-type test-ann))
                 (then-bt (bta-annotation-type then-ann))
                 (else-bt (if else-ann (bta-annotation-type else-ann) 'static))
                 (overall-bt (if (eq? test-bt 'static)
                                 (bta-join then-bt else-bt)
                                 'dynamic)))
            (list '%bta-annotated overall-bt
                  (if else-ann
                      (list 'if test-ann then-ann else-ann)
                      (list 'if test-ann then-ann)))))
         ((let let-anf)
          (cond
            ((and (eq? head 'let)
                  (pair? (cdr expr))
                  (symbol? (cadr expr))
                  (pair? (cddr expr))
                  (pair? (cdddr expr)))
             (bta-annotate-ast-recursive
              (stage-desugar-named-let (cadr expr) (caddr expr) (cdddr expr))
              env))
            ((and (pair? (cdr expr)) (pair? (cddr expr)))
             (let* ((bindings (cadr expr))
                    (body (stage-wrap-body (cddr expr)))
                    (new-bs-and-env
                     (let loop ((bs bindings) (curr-env env) (ann-bs '()))
                       (if (null? bs)
                           (cons (reverse ann-bs) curr-env)
                           (let* ((b (car bs))
                                  (var (car b))
                                  (rhs (cadr b))
                                  (rhs-ann (bta-annotate-ast-recursive rhs env))
                                  (rhs-bt (bta-annotation-type rhs-ann)))
                             (loop (cdr bs)
                                   (bta-env-extend curr-env var rhs-bt)
                                   (cons (list var rhs-ann) ann-bs))))))
                    (ann-bindings (car new-bs-and-env))
                    (extended-env (cdr new-bs-and-env))
                    (body-ann (bta-annotate-ast-recursive body extended-env))
                    (overall-bt (bta-annotation-type body-ann)))
               (list '%bta-annotated overall-bt
                     (list head ann-bindings body-ann))))
            (else (list '%bta-annotated 'dynamic expr))))
         ((letrec)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)))
              (let* ((bindings (cadr expr))
                     (body (stage-wrap-body (cddr expr)))
                     (rec-env (let loop ((bs bindings) (ce env))
                                (if (null? bs)
                                    ce
                                    (let* ((b (car bs))
                                           (var (car b))
                                           (rhs (cadr b)))
                                      (loop (cdr bs)
                                            (bta-env-extend ce var
                                                            (if (and (pair? rhs) (eq? (car rhs) 'lambda))
                                                                'static
                                                                'dynamic)))))))
                     (ann-bindings
                      (map (lambda (b)
                             (let ((rhs (cadr b)))
                               (if (and (pair? rhs) (eq? (car rhs) 'lambda) (pair? (cdr rhs)) (pair? (cddr rhs)))
                                   (list (car b)
                                         (list '%bta-annotated 'static
                                               (cons 'lambda
                                                     (cons (cadr rhs)
                                                           (list (bta-annotate-ast-recursive
                                                                  (stage-wrap-body (cddr rhs))
                                                                  (let bind-p ((ps (cadr rhs)) (ce rec-env))
                                                                    (if (null? ps)
                                                                        ce
                                                                        (bind-p (cdr ps) (bta-env-extend ce (car ps) 'dynamic))))))))))
                                   (list (car b) (bta-annotate-ast-recursive rhs rec-env)))))
                           bindings))
                     (body-ann (bta-annotate-ast-recursive body rec-env)))
                (list '%bta-annotated (bta-annotation-type body-ann)
                      (list 'letrec ann-bindings body-ann)))
              (list '%bta-annotated 'dynamic expr)))
         ((case)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)))
              (let* ((key-ann (bta-annotate-ast-recursive (cadr expr) env))
                     (key-bt (bta-annotation-type key-ann))
                     (ann-clauses
                      (map (lambda (c)
                             (if (and (pair? c) (pair? (cdr c)))
                                 (cons (car c)
                                       (map (lambda (e) (bta-annotate-ast-recursive e env)) (cdr c)))
                                 c))
                           (cddr expr)))
                     (overall-bt
                      (if (eq? key-bt 'static)
                          (let loop ((cs ann-clauses) (acc 'static))
                            (if (null? cs)
                                acc
                                (let ((c (car cs)))
                                  (if (and (pair? c) (pair? (cdr c)))
                                      (let ((last-e (car (reverse (cdr c)))))
                                        (loop (cdr cs) (bta-join acc (bta-annotation-type last-e))))
                                      (loop (cdr cs) acc)))))
                          'dynamic)))
                (list '%bta-annotated overall-bt
                      (cons 'case (cons key-ann ann-clauses))))
              (list '%bta-annotated 'dynamic expr)))
         ((cons)
          (if (and (pair? (cdr expr)) (pair? (cddr expr)))
              (let* ((car-ann (bta-annotate-ast-recursive (cadr expr) env))
                     (cdr-ann (bta-annotate-ast-recursive (caddr expr) env))
                     (car-bt (bta-annotation-type car-ann))
                     (cdr-bt (bta-annotation-type cdr-ann))
                     (overall-bt (if (and (eq? car-bt 'static) (eq? cdr-bt 'static))
                                     'static
                                     'psds)))
                (list '%bta-annotated overall-bt
                      (list 'cons car-ann cdr-ann)))
              (list '%bta-annotated 'dynamic expr)))
         ((car cdr)
          (if (pair? (cdr expr))
              (let* ((arg-ann (bta-annotate-ast-recursive (cadr expr) env))
                     (arg-bt (bta-annotation-type arg-ann))
                     (overall-bt (if (eq? arg-bt 'static) 'static 'dynamic)))
                (list '%bta-annotated overall-bt
                      (list head arg-ann)))
              (list '%bta-annotated 'dynamic expr)))
         (else
          (let* ((sub-anns (map (lambda (e) (bta-annotate-ast-recursive e env)) (cdr expr)))
                 (args-static? (let loop ((as sub-anns))
                                 (cond
                                   ((null? as) #t)
                                   ((eq? (bta-annotation-type (car as)) 'static)
                                    (loop (cdr as)))
                                   (else #f))))
                 (overall-bt (if (and (stage-known-primitive? head) args-static?)
                                 'static
                                 'dynamic)))
            (list '%bta-annotated overall-bt
                  (cons head sub-anns)))))))))

(define (bta-hybrid-stage-lower expr runtime-env bta-initial-env)
  (let* ((static-env (bta-extract-static-env bta-initial-env runtime-env))
         (full-bta-env (let loop ((re runtime-env) (be (if (list? bta-initial-env) bta-initial-env '())))
                         (if (null? re)
                             be
                             (let* ((v (caar re))
                                    (existing (assq v be)))
                               (if existing
                                   (loop (cdr re) be)
                                   (loop (cdr re) (bta-env-extend be v 'static)))))))
         (annotated (bta-annotate-ast-recursive expr full-bta-env)))
    (stage-poly-lower annotated static-env)))

;;; =======================================================================
;;; Specialization Engine & Hard Limits & Generalization (DSN-33-03 §5.1-§5.3)
;;; =======================================================================

(define *max-spec-instances* 8)
(define *max-spec-depth* 4)

;;; -----------------------------------------------------------------------
;;; 16. Static Projection Operator Pi_static & Signature Key
;;; -----------------------------------------------------------------------

(define (stage-project-static-key sv)
  (cond
    ((not (stage-val? sv)) sv)
    ((stage-val-pure-static? sv)
     (let ((p (stage-val-payload sv)))
       (if (pair? p)
           (cons (stage-project-static-key (car p))
                 (stage-project-static-key (cdr p)))
           p)))
    ((stage-val-partially-static? sv)
     (let ((p (stage-val-payload sv)))
       (if (pair? p)
           (cons (stage-project-static-key (car p))
                 (stage-project-static-key (cdr p)))
           '*dynamic*)))
    ((stage-val-pure-dynamic? sv)
     '*dynamic*)
    (else '*dynamic*)))

(define (make-spec-signature-key fn-name arg-svs)
  (let loop ((rem arg-svs) (acc '()))
    (if (null? rem)
        (cons fn-name (reverse acc))
        (loop (cdr rem) (cons (stage-project-static-key (car rem)) acc)))))

;;; -----------------------------------------------------------------------
;;; 17. <spec-memo-table> Record Definition
;;; -----------------------------------------------------------------------

(define-record-type <spec-memo-table>
  (%make-spec-memo-table-raw table-box instances-box residual-fns-box depth-box counter-box)
  spec-memo-table?
  (table-box        %spec-memo-table-box)
  (instances-box    %spec-memo-instances-box)
  (residual-fns-box %spec-memo-residual-fns-box)
  (depth-box        %spec-memo-depth-box)
  (counter-box      %spec-memo-counter-box))

(define (make-spec-memo-table)
  (%make-spec-memo-table-raw
    (cons '() '())  ;; table: ((key . spec-name) ...)
    (cons '() '())  ;; instances: ((fn . count) ...)
    (cons '() '())  ;; residual-fns: (fn-def ...)
    (cons 0 '())    ;; current depth
    (cons 0 '())))  ;; unique symbol counter

(define (spec-memo-table-entries memo)
  (car (%spec-memo-table-box memo)))

(define (spec-memo-lookup memo key)
  (let loop ((entries (car (%spec-memo-table-box memo))))
    (cond
      ((null? entries) #f)
      ((equal? (caar entries) key) (cdar entries))
      (else (loop (cdr entries))))))

(define (spec-memo-instance-count memo fn-name)
  (let loop ((entries (car (%spec-memo-instances-box memo))))
    (cond
      ((null? entries) 0)
      ((eq? (caar entries) fn-name) (cdar entries))
      (else (loop (cdr entries))))))

(define (spec-memo-current-depth memo)
  (car (%spec-memo-depth-box memo)))

(define (spec-memo-set-depth! memo d)
  (set-car! (%spec-memo-depth-box memo) d))

(define (spec-memo-can-specialize? memo fn-name key depth)
  (cond
    ((> depth (current-max-spec-depth)) #f)
    ((>= (spec-memo-instance-count memo fn-name) (current-max-spec-instances)) #f)
    (else #t)))

(define (spec-memo-register! memo fn-name key)
  (let* ((ctr-box (%spec-memo-counter-box memo))
         (id (car ctr-box))
         (spec-name (string->symbol
                      (string-append (symbol->string fn-name) "$spec" (number->string id)))))
    (set-car! ctr-box (+ id 1))
    ;; Register in table
    (let ((tbl-box (%spec-memo-table-box memo)))
      (set-car! tbl-box (cons (cons key spec-name) (car tbl-box))))
    ;; Increment instance count
    (let* ((inst-box (%spec-memo-instances-box memo))
           (insts (car inst-box)))
      (let loop ((rem insts) (acc '()) (found #f))
        (cond
          ((null? rem)
           (if found
               (set-car! inst-box (reverse acc))
               (set-car! inst-box (cons (cons fn-name 1) insts))))
          ((eq? (caar rem) fn-name)
           (loop (cdr rem) (cons (cons fn-name (+ (cdar rem) 1)) acc) #t))
          (else
           (loop (cdr rem) (cons (car rem) acc) found)))))
    spec-name))

(define (spec-memo-record-residual-fn! memo fn-def)
  (let ((box (%spec-memo-residual-fns-box memo)))
    (set-car! box (cons fn-def (car box)))))

(define (spec-memo-residual-fns memo)
  (reverse (car (%spec-memo-residual-fns-box memo))))

;;; -----------------------------------------------------------------------
;;; 18. Generalization (Widening) & Argument Demotion
;;; -----------------------------------------------------------------------

(define (spec-widen-arguments arg-svs)
  (let loop ((rem arg-svs) (acc '()))
    (if (null? rem)
        (reverse acc)
        (let* ((sv (car rem))
               (p (if (stage-val? sv) (stage-val-payload sv) sv))
               (w-sv (make-dynamic-val 'widened p #f #f)))
          (loop (cdr rem) (cons w-sv acc))))))

(define (spec-extract-dynamic-payloads arg-svs)
  (let loop ((rem arg-svs) (acc '()))
    (if (null? rem)
        (reverse acc)
        (let ((sv (car rem)))
          (cond
            ((stage-val-pure-dynamic? sv)
             (loop (cdr rem) (cons (stage-val-payload sv) acc)))
            ((stage-val-partially-static? sv)
             (loop (cdr rem) (cons (stage-val-payload sv) acc)))
            (else
             (loop (cdr rem) acc)))))))

(define (specialize-or-widen memo fn-name arg-svs depth spec-builder-proc)
  (let ((key (make-spec-signature-key fn-name arg-svs)))
    ;; 1. Memoization cache lookup
    (let ((cached (spec-memo-lookup memo key)))
      (if cached
          (list 'cached cached (spec-extract-dynamic-payloads arg-svs))
          ;; 2. Hard limits check (Instances & Depth)
          (if (spec-memo-can-specialize? memo fn-name key depth)
              ;; 3. Specialize: allocate name & emit residual function
              (let* ((spec-fn (spec-memo-register! memo fn-name key))
                     (prev-depth (spec-memo-current-depth memo)))
                (spec-memo-set-depth! memo (+ depth 1))
                (let ((fn-def (spec-builder-proc spec-fn arg-svs)))
                  (spec-memo-record-residual-fn! memo fn-def)
                  (spec-memo-set-depth! memo prev-depth)
                  (list 'specialized spec-fn (spec-extract-dynamic-payloads arg-svs))))
              ;; 4. Widening fallback: generalize arguments
              (let ((widened-args (spec-widen-arguments arg-svs)))
                (list 'widened fn-name (let loop ((rem widened-args) (acc '()))
                                         (if (null? rem)
                                             (reverse acc)
                                             (loop (cdr rem) (cons (stage-val-payload (car rem)) acc)))))))))))

;;; -----------------------------------------------------------------------
;;; 19. Stage-Poly Lowering Nanopass (L-StagePoly -> L-Residual-ANF)
;;; Conforms to DSN-33-03 §2.1, §3.3, §6.2 & Issue #879
;;; -----------------------------------------------------------------------

(define (stage-atomic-value? x)
  (or (number? x) (boolean? x) (char? x) (string? x) (symbol? x) (null? x)))

(define (stage-normalize-to-residual-anf expr)
  (cond
    ;; %bta-annotated transparent unwrap
    ((and (pair? expr) (eq? (car expr) '%bta-annotated))
     (stage-normalize-to-residual-anf (caddr expr)))

    ;; Atomic value
    ((stage-atomic-value? expr)
     (list 'atom-value expr))

    ((not (pair? expr))
     (list 'atom-value expr))

    ;; Already normalized Core / Residual ANF forms (idempotency)
    ((eq? (car expr) 'atom-value)
     expr)

    ;; (if-anf / if test then [else]) -> (if test (norm then) (norm else))
    ((or (eq? (car expr) 'if-anf) (eq? (car expr) 'if))
     (let ((test (cadr expr))
           (then (caddr expr))
           (else-e (if (pair? (cdddr expr)) (cadddr expr) #f)))
       (list 'if
             (if (and (pair? test) (memq (car test) '(if if-anf let-anf let-call letrec call-anf)))
                 (stage-normalize-to-residual-anf test)
                 test)
             (stage-normalize-to-residual-anf then)
             (stage-normalize-to-residual-anf else-e))))

    ;; (let-call ((x call-rhs)) body)
    ((eq? (car expr) 'let-call)
     (let* ((bindings (cadr expr))
            (body (caddr expr))
            (b (car bindings)))
       (list 'let-call
             (list (list (car b) (cadr b)))
             (stage-normalize-to-residual-anf body))))

    ;; (let-anf ((x rhs)) body)
    ((eq? (car expr) 'let-anf)
     (let* ((bindings (cadr expr))
            (body (caddr expr))
            (b (car bindings))
            (var (car b))
            (rhs (cadr b)))
       (cond
         ((and (pair? rhs) (eq? (car rhs) 'call-anf))
          (list 'let-call (list (list var (cons (cadr rhs) (cddr rhs))))
                (stage-normalize-to-residual-anf body)))
         ((and (pair? rhs) (memq (car rhs) '(if-anf let-anf letrec)))
          (list 'let-anf (list (list var (stage-normalize-to-residual-anf rhs)))
                (stage-normalize-to-residual-anf body)))
         (else
          (list 'let-anf (list (list var rhs))
                (stage-normalize-to-residual-anf body))))))

    ;; (letrec ((fn (lambda (params ...) body)) ...) main-body ...)
    ((eq? (car expr) 'letrec)
     (let* ((bindings (cadr expr))
            (main-body (stage-wrap-body (cddr expr)))
            (norm-bs (map (lambda (b)
                            (let ((var (car b))
                                  (rhs (cadr b)))
                              (if (and (pair? rhs) (eq? (car rhs) 'lambda) (pair? (cdr rhs)) (pair? (cddr rhs)))
                                  (list var (list 'lambda (cadr rhs)
                                                  (stage-normalize-to-residual-anf (stage-wrap-body (cddr rhs)))))
                                  (list var (stage-normalize-to-residual-anf rhs)))))
                          bindings)))
       (list 'letrec norm-bs (stage-normalize-to-residual-anf main-body))))

    ;; (call-anf fn args ...) -> (let-call ((t (fn args ...))) (atom-value t))
    ((eq? (car expr) 'call-anf)
     (let ((tmp (stage-poly-lower-gensym "call$")))
       (list 'let-call (list (list tmp (cons (cadr expr) (cddr expr))))
             (list 'atom-value tmp))))

    ;; Quoted literal: '(...) -> (atom-value '(..))
    ((eq? (car expr) 'quote)
     (list 'atom-value expr))

    ;; Residual function or primitive application: (op arg ...)
    (else
     (if (stage-known-primitive? (car expr))
         (let ((tmp (stage-poly-lower-gensym "prim$")))
           (list 'let-anf (list (list tmp expr))
                 (list 'atom-value tmp)))
         (let ((tmp (stage-poly-lower-gensym "app$")))
           (list 'let-call (list (list tmp expr))
                 (list 'atom-value tmp)))))))

(define (stage-collect-reachable-residual-defs root-ast residual-fns)
  (let loop ((seed root-ast) (acc '()))
    (let find-next ((defs residual-fns))
      (if (null? defs)
          (let build-bindings ((ds (reverse acc)) (res '()))
            (if (null? ds)
                (reverse res)
                (let* ((d (car ds))
                       (sig (cadr d))
                       (fname (car sig))
                       (params (cdr sig))
                       (body (stage-normalize-to-residual-anf (caddr d))))
                  (build-bindings (cdr ds)
                                  (cons (list fname (list 'lambda params body)) res)))))
          (let* ((d (car defs))
                 (sig (cadr d))
                 (fname (car sig)))
            (if (and (not (let check ((a acc))
                            (cond
                              ((null? a) #f)
                              ((eq? (car (cadr (car a))) fname) #t)
                              (else (check (cdr a))))))
                     (stage-expr-mentions-sym? seed fname))
                (loop (list seed (caddr d)) (cons d acc))
                (find-next (cdr defs))))))))

;;; -----------------------------------------------------------------------
;;; 19b. Core ANF Stage-Polymorphic Evaluator SSOT (Issue #1026)
;;; Single Semantic Source of Truth shared across Case-A, stage-poly-lower,
;;; Direct Cogen (cogen.scm), 1st/2nd/3rd Futamura Projections, and LIR.
;;; -----------------------------------------------------------------------

(define eval-core-anf
  (case-lambda
    ((expr env)
     (eval-core-anf expr env (make-now-dict) *ctfe-default-step-limit* *ctfe-default-depth-limit*))
    ((expr env stage-dict)
     (eval-core-anf expr env stage-dict *ctfe-default-step-limit* *ctfe-default-depth-limit*))
    ((expr env stage-dict fuel depth)
     (let ((dict (if (stage-dict? stage-dict) stage-dict (make-now-dict))))
       (cond
         ((ctfe-fuel-exhausted? fuel)
          (stage-signal-csp-error dict 'ctfe-fuel-exhausted expr))
         ((<= depth 0)
          (stage-signal-csp-error dict 'ctfe-depth-overflow expr))
         ((stage-dict-now? dict)
          (eval-in-stage dict env expr fuel depth))
         (else
          (let* ((existing-memo (car *active-spec-memo-cell*))
                 (memo (if existing-memo existing-memo (make-spec-memo-table)))
                 (res-sv (if existing-memo
                             (eval-in-stage dict env expr fuel depth)
                             (with-spec-memo-table
                              memo
                              (lambda ()
                                (eval-in-stage dict env expr fuel depth))))))
            (if (stage-csp-error? res-sv)
                res-sv
                (let* ((raw-pay (if (stage-val? res-sv)
                                    (stage-sv->residual-expr dict res-sv)
                                    res-sv))
                       (norm-root (stage-normalize-to-residual-anf raw-pay))
                       (reach-defs (if existing-memo
                                       '()
                                       (stage-collect-reachable-residual-defs
                                        norm-root
                                        (spec-memo-residual-fns memo))))
                       (residual (if (null? reach-defs)
                                     norm-root
                                     (list 'letrec reach-defs norm-root))))
                  (if (contains-stage-meta-syntax? residual)
                      (stage-signal-csp-error dict 'residual-meta-syntax-leak residual)
                      residual))))))))))

(define eval-core-anf-value
  (case-lambda
    ((expr env)
     (eval-core-anf-value expr env *ctfe-default-step-limit* *ctfe-default-depth-limit*))
    ((expr env fuel depth)
     (let ((res (eval-core-anf expr env (make-now-dict) fuel depth)))
       (cond
         ((stage-csp-error? res)
          (make-case-a-error (stage-csp-error-reason res) "Core ANF evaluation error" res))
         ((stage-val? res)
          (stage-val-payload res))
         (else res))))))

(define eval-r7rs-via-core-anf
  (case-lambda
    ((forms)
     (eval-r7rs-via-core-anf forms (make-frontend-env 'aot-static) (make-now-dict)))
    ((forms fenv)
     (eval-r7rs-via-core-anf forms fenv (make-now-dict)))
    ((forms fenv stage-dict)
     (let* ((core-anf (r7rs-frontend-compile-to-core-anf forms fenv))
            (res (eval-core-anf core-anf '() stage-dict)))
       (if (and (stage-dict-now? stage-dict) (stage-val? res))
           (stage-val-payload res)
           res)))))

(define stage-poly-lower
  (case-lambda
    ((expr env)
     (eval-core-anf expr env (make-later-dict) (current-stage-step-limit) (current-stage-depth-limit)))
    ((expr env bta-env-or-gfd)
     (if (and (procedure? guest-frame-descriptor?) (guest-frame-descriptor? bta-env-or-gfd))
         (with-guest-frame-descriptor bta-env-or-gfd
           (lambda () (stage-poly-lower expr env)))
         (bta-hybrid-stage-lower expr env bta-env-or-gfd)))
    ((expr env bta-env gfd)
     (if (and (procedure? guest-frame-descriptor?) (guest-frame-descriptor? gfd))
         (with-guest-frame-descriptor gfd
           (lambda () (bta-hybrid-stage-lower expr env bta-env)))
         (bta-hybrid-stage-lower expr env bta-env)))))

;;; -----------------------------------------------------------------------
;;; 8. Triple-Differential Oracle & Metamorphic Evaluation
;;; Conforms to DSN-33-03 §3.6 & §4.4
;;; -----------------------------------------------------------------------

(define (eval-residual-anf-apply-closure fn-val arg-vals fuel depth)
  (if (<= fuel 0)
      (make-case-a-error 'fuel-exhausted "Case-A Tier-2 residual closure fuel exhausted (CWE-400)" fuel)
      (if (<= depth 0)
          (make-case-a-error 'depth-limit-exceeded "Case-A Tier-2 residual closure depth exceeded (CWE-400)" depth)
          (let* ((params (cadr fn-val))
                 (body (caddr fn-val))
                 (cenv (cadddr fn-val))
                 (rec-specs (if (pair? (cddddr fn-val)) (car (cddddr fn-val)) #f))
                 (base-env (if rec-specs
                               (let bind-r ((rs rec-specs) (ce cenv))
                                 (if (null? rs)
                                     ce
                                     (let ((r (car rs)))
                                       (bind-r (cdr rs)
                                               (cons (cons (car r) (list '%res-closure (cadr r) (caddr r) cenv rec-specs)) ce)))))
                               cenv))
                 (call-env (let bind-a ((ps params) (vs arg-vals) (ce base-env))
                             (if (or (null? ps) (null? vs))
                                 ce
                                 (bind-a (cdr ps) (cdr vs) (cons (cons (car ps) (car vs)) ce))))))
            (eval-residual-anf-expr-bounded body call-env (- fuel 1) (- depth 1))))))

(define (make-case-a-error code message detail)
  (list '%case-a-error code message detail))

(define (case-a-error? obj)
  (and (pair? obj) (eq? (car obj) '%case-a-error)))

(define (case-a-error-code err)
  (if (case-a-error? err) (cadr err) #f))

(define (case-a-error-detail err)
  (if (case-a-error? err) (cadddr err) #f))

(define (eval-residual-anf-expr-bounded expr env fuel depth)
  (if (case-a-error? expr)
      expr
      (let ((res (eval-core-anf-value expr env fuel depth)))
        (if (case-a-error? res)
            (let ((code (case-a-error-code res)))
              (cond
                ((eq? code 'ctfe-fuel-exhausted)
                 (make-case-a-error 'fuel-exhausted "Case-A Tier-2 residual ANF fuel exhausted (CWE-400)" fuel))
                ((eq? code 'ctfe-depth-overflow)
                 (make-case-a-error 'depth-limit-exceeded "Case-A Tier-2 residual ANF depth limit exceeded (CWE-400)" depth))
                (else res)))
            res))))

(define (eval-residual-anf-expr expr env)
  (eval-residual-anf-expr-bounded expr env *ctfe-default-step-limit* *ctfe-default-depth-limit*))

(define (run-triple-differential-oracle expr env)
  (let* ((v-now (eval-with-now-oracle-opt expr env *ctfe-default-step-limit* *ctfe-default-depth-limit*))
         (residual-ast (stage-poly-lower expr env))
         (v-residual (eval-residual-anf-expr residual-ast env)))
    (list (equal? v-now v-residual) v-now v-residual residual-ast)))

(define (%run-true-triple-oracle-core expr env residual-ast lir-runner native-runner)
  (let* ((v-now (eval-with-now-oracle-opt expr env *ctfe-default-step-limit* *ctfe-default-depth-limit*))
         (leg1 (list 'ok v-now #f))
         (leg2 (lir-runner residual-ast env))
         (leg3 (native-runner residual-ast env))
         (s2 (car leg2))
         (v2 (cadr leg2))
         (s3 (car leg3))
         (v3 (cadr leg3)))
    (cond
      ((eq? s2 'trap)
       (if (eq? s3 'trap)
           (list #t 'trap-parity leg1 leg2 leg3 residual-ast)
           (list #f 'missing-trap-mismatch leg1 leg2 leg3 residual-ast)))
      ((eq? s2 'ok)
       (cond
         ((not (eq? s3 'ok))
          (list #f 'native-trap-or-crash leg1 leg2 leg3 residual-ast))
         ((not (equal? v-now v2))
          (list #f 'now-vs-lir-mismatch leg1 leg2 leg3 residual-ast))
         ((not (equal? v2 v3))
          (list #f 'lir-vs-native-mismatch leg1 leg2 leg3 residual-ast))
         (else
          (list #t 'exact-triple-match leg1 leg2 leg3 residual-ast))))
      (else
       (list #f 'lir-non-ok-status leg1 leg2 leg3 residual-ast)))))

(define run-true-triple-differential-oracle
  (case-lambda
    ((expr env lir-runner native-runner)
     (%run-true-triple-oracle-core
      expr env (stage-poly-lower expr env) lir-runner native-runner))
    ((expr env b-env lir-runner native-runner)
     (%run-true-triple-oracle-core
      expr env (stage-poly-lower expr env b-env) lir-runner native-runner))))

;;; -----------------------------------------------------------------------
;;; 9. Stage-Poly Lowering Pass Integration (DSN-33-03 §2.6, §8.1 & Issue #887)
;;; -----------------------------------------------------------------------

(define (stage-meta-syntax-tag? sym)
  (and (symbol? sym)
       (or (eq? sym 'stage-now)
           (eq? sym 'stage-later)
           (eq? sym 'stage-lift)
           (eq? sym 'stage-quasiquote)
           (eq? sym 'stage-splice)
           (eq? sym 'stage-run))
       (let ((s (symbol->raw-name sym)))
         (or (string=? s "stage-now")
             (string=? s "stage-later")
             (string=? s "stage-lift")
             (string=? s "stage-quasiquote")
             (string=? s "stage-splice")
             (string=? s "stage-run")))))

(define (contains-stage-meta-syntax? form)
  (cond
    ((not (pair? form)) #f)
    ((eq? (car form) 'quote) #f)
    ((stage-meta-syntax-tag? (car form)) #t)
    (else
     (or (contains-stage-meta-syntax? (car form))
         (contains-stage-meta-syntax? (cdr form))))))

(define (stage-poly-lower-body body)
  (if (null? body)
      '()
      (cons (if (contains-stage-meta-syntax? (car body))
                (stage-poly-lower (car body) '())
                (car body))
            (stage-poly-lower-body (cdr body)))))

(define (stage-poly-lower-form form)
  (cond
    ((not (pair? form)) form)
    ((and (eq? (car form) 'define) (pair? (cdr form)))
     (let ((target (cadr form)))
       (if (symbol? target)
           (if (pair? (cddr form))
               (if (contains-stage-meta-syntax? (caddr form))
                   (list 'define target (stage-poly-lower (caddr form) '()))
                   form)
               form)
           (if (contains-stage-meta-syntax? (cddr form))
               (cons 'define (cons target (stage-poly-lower-body (cddr form))))
               form))))
    ((contains-stage-meta-syntax? form)
     (stage-poly-lower form '()))
    (else form)))

(define (stage-poly-lower-all form-or-forms)
  (cond
    ((null? form-or-forms) '())
    ((not (pair? form-or-forms))
     (stage-poly-lower-form form-or-forms))
    ((eq? (car form-or-forms) '%program)
     (let ((defs (cadr form-or-forms))
           (main (caddr form-or-forms)))
       (list '%program
             (let loop ((ds defs))
               (if (null? ds)
                   '()
                   (cons (stage-poly-lower-form (car ds))
                         (loop (cdr ds)))))
             (stage-poly-lower-form main))))
    ((eq? (car form-or-forms) 'define)
     (stage-poly-lower-form form-or-forms))
    (else
     (let loop ((fs form-or-forms))
       (if (null? fs)
           '()
           (cons (stage-poly-lower-form (car fs))
                 (loop (cdr fs))))))))

;;; =======================================================================
;;; 10. Case-A Compositional Scheme Interpreter, R7RS <environment>,
;;;     & .sbi v2 Warm-Start Integration (DSN-33-43 §3 & Issue #1007)
;;; =======================================================================

(define *case-a-lir-vm-runner-cell* (cons #f '()))
(define *case-a-cogen-spec-cell* (cons #f '()))

(define (register-case-a-lir-vm-runner! runner-proc)
  (set-car! *case-a-lir-vm-runner-cell* runner-proc)
  runner-proc)

(define (case-a-lir-vm-available?)
  (if (procedure? (car *case-a-lir-vm-runner-cell*)) #t #f))

(define (register-case-a-cogen-spec! spec)
  (set-car! *case-a-cogen-spec-cell* spec)
  spec)

;;; -----------------------------------------------------------------------
;;; 10.1 First-Class R7RS <environment> Adapter
;;; Representation: #(ulisp-env-tag <bindings-box> <macros-box> <parent> <mutable?> <name>)
;;; -----------------------------------------------------------------------

(define (case-a-r7rs-env? x)
  (and (vector? x)
       (= (vector-length x) 6)
       (eq? (vector-ref x 0) 'ulisp-env-tag)))

(define case-a-make-r7rs-env
  (case-lambda
    ((bindings mutable? name)
     (case-a-make-r7rs-env bindings '() #f mutable? name))
    ((bindings macros parent mutable? name)
     (let ((vec (make-vector 6 #f))
           (b-box (make-vector 1 bindings))
           (m-box (make-vector 1 macros)))
       (vector-set! vec 0 'ulisp-env-tag)
       (vector-set! vec 1 b-box)
       (vector-set! vec 2 m-box)
       (vector-set! vec 3 parent)
       (vector-set! vec 4 (if mutable? #t #f))
       (vector-set! vec 5 name)
       vec))))

(define (case-a-r7rs-env-bindings env)
  (vector-ref (vector-ref env 1) 0))

(define (case-a-r7rs-env-macros env)
  (vector-ref (vector-ref env 2) 0))

(define (case-a-r7rs-env-parent env)
  (vector-ref env 3))

(define (case-a-r7rs-env-mutable? env)
  (vector-ref env 4))

(define (case-a-r7rs-env-define! env sym val)
  (if (not (case-a-r7rs-env? env))
      (make-case-a-error 'invalid-environment "expected R7RS <environment>" env)
      (if (not (case-a-r7rs-env-mutable? env))
          (make-case-a-error 'immutable-environment "cannot define in immutable environment" sym)
          (let* ((box (vector-ref env 1))
                 (alist (vector-ref box 0))
                 (cell (assq sym alist)))
            (if cell
                (set-cdr! cell val)
                (vector-set! box 0 (cons (cons sym val) alist)))
            val))))

(define (case-a-r7rs-env-set! env sym val)
  (if (not (case-a-r7rs-env? env))
      (make-case-a-error 'invalid-environment "expected R7RS <environment>" env)
      (let loop ((cur env))
        (if (not cur)
            (make-case-a-error 'unbound-variable "set!: unbound variable in environment" sym)
            (let ((cell (assq sym (case-a-r7rs-env-bindings cur))))
              (if cell
                  (if (not (case-a-r7rs-env-mutable? cur))
                      (make-case-a-error 'immutable-environment "cannot set! binding in immutable environment" sym)
                      (begin
                        (set-cdr! cell val)
                        val))
                  (loop (case-a-r7rs-env-parent cur))))))))

(define (case-a-r7rs-env-define-macro! env sym transformer-or-spec)
  (if (not (case-a-r7rs-env? env))
      (make-case-a-error 'invalid-environment "expected R7RS <environment>" env)
      (if (not (case-a-r7rs-env-mutable? env))
          (make-case-a-error 'immutable-environment "cannot define-syntax in immutable environment" sym)
          (let* ((stored (if (and (pair? transformer-or-spec)
                                  (eq? (car transformer-or-spec) 'syntax-rules))
                             (parse-syntax-rules-def (list 'define-syntax sym transformer-or-spec))
                             transformer-or-spec))
                 (box (vector-ref env 2))
                 (alist (vector-ref box 0))
                 (cell (assq sym alist)))
            (if cell
                (set-cdr! cell stored)
                (vector-set! box 0 (cons (cons sym stored) alist)))
            sym))))

(define (case-a-collect-formal-syms formals acc)
  (cond
    ((null? formals) acc)
    ((symbol? formals) (cons formals acc))
    ((pair? formals) (case-a-collect-formal-syms (cdr formals) (cons (car formals) acc)))
    (else acc)))

(define (case-a-validate-mutability-list exprs lex-bound env)
  (let loop ((es exprs))
    (cond
      ((null? es) #t)
      ((pair? es)
       (let ((r (case-a-r7rs-env-validate-mutability! (car es) lex-bound env)))
         (if (case-a-error? r) r (loop (cdr es)))))
      (else
       (case-a-r7rs-env-validate-mutability! es lex-bound env)))))

(define (case-a-r7rs-env-validate-mutability! expr lex-bound env)
  (if (or (not (case-a-r7rs-env? env))
          (case-a-r7rs-env-mutable? env))
      #t
      (if (not (pair? expr))
          #t
          (let ((head (car expr)))
            (cond
              ((eq? head 'quote) #t)
              ((memq head '(define define-values define-syntax))
               (make-case-a-error 'immutable-environment
                                  "cannot define or define-syntax in immutable environment"
                                  (if (pair? (cdr expr)) (cadr expr) expr)))
              ((eq? head 'set!)
               (let ((var (if (pair? (cdr expr)) (cadr expr) #f)))
                 (if (and (symbol? var) (memq var lex-bound))
                     (if (and (pair? (cdr expr)) (pair? (cddr expr)))
                         (case-a-r7rs-env-validate-mutability! (caddr expr) lex-bound env)
                         #t)
                     (make-case-a-error 'immutable-environment
                                        "cannot set! free binding in immutable environment"
                                        var))))
              ((eq? head 'lambda)
               (let ((nb (case-a-collect-formal-syms (cadr expr) lex-bound)))
                 (case-a-validate-mutability-list (cddr expr) nb env)))
              ((eq? head 'let)
               (if (symbol? (cadr expr))
                   (let* ((name (cadr expr))
                          (bs (caddr expr))
                          (vars (map (lambda (b) (car b)) bs))
                          (inits (map (lambda (b) (cadr b)) bs))
                          (nb (cons name (append vars lex-bound)))
                          (r1 (case-a-validate-mutability-list inits lex-bound env)))
                     (if (case-a-error? r1) r1 (case-a-validate-mutability-list (cdddr expr) nb env)))
                   (let* ((bs (cadr expr))
                          (vars (map (lambda (b) (car b)) bs))
                          (inits (map (lambda (b) (cadr b)) bs))
                          (nb (append vars lex-bound))
                          (r1 (case-a-validate-mutability-list inits lex-bound env)))
                     (if (case-a-error? r1) r1 (case-a-validate-mutability-list (cddr expr) nb env)))))
              ((eq? head 'let*)
               (let loop ((bs (cadr expr)) (cur lex-bound))
                 (if (null? bs)
                     (case-a-validate-mutability-list (cddr expr) cur env)
                     (let ((r1 (case-a-r7rs-env-validate-mutability! (cadar bs) cur env)))
                       (if (case-a-error? r1) r1 (loop (cdr bs) (cons (caar bs) cur)))))))
              ((or (eq? head 'letrec) (eq? head 'letrec*))
               (let* ((bs (cadr expr))
                      (vars (map (lambda (b) (car b)) bs))
                      (inits (map (lambda (b) (cadr b)) bs))
                      (nb (append vars lex-bound))
                      (r1 (case-a-validate-mutability-list inits nb env)))
                 (if (case-a-error? r1) r1 (case-a-validate-mutability-list (cddr expr) nb env))))
              (else
               (case-a-validate-mutability-list expr lex-bound env)))))))

(define (case-a-r7rs-env->alist env)
  (if (not (case-a-r7rs-env? env))
      env
      (let loop ((cur env) (acc '()) (seen '()))
        (if (not cur)
            (reverse acc)
            (let bloop ((bs (case-a-r7rs-env-bindings cur)) (cur-acc acc) (cur-seen seen))
              (if (null? bs)
                  (loop (case-a-r7rs-env-parent cur) cur-acc cur-seen)
                  (let* ((entry (car bs))
                         (sym (car entry))
                         (val (cdr entry)))
                    (if (or (memq sym cur-seen) (eq? val 'core-syntax))
                        (bloop (cdr bs) cur-acc cur-seen)
                        (bloop (cdr bs) (cons entry cur-acc) (cons sym cur-seen))))))))))

(define (case-a-r7rs-env-collect-macro-tables env)
  (let loop ((cur env) (sr-acc '()) (proc-acc '()) (seen '()))
    (if (not cur)
        (cons (reverse sr-acc) (reverse proc-acc))
        (let mloop ((ms (case-a-r7rs-env-macros cur))
                    (sr sr-acc)
                    (pr proc-acc)
                    (sn seen))
          (if (null? ms)
              (loop (case-a-r7rs-env-parent cur) sr pr sn)
              (let* ((entry (car ms))
                     (sym (car entry))
                     (val (cdr entry)))
                (if (memq sym sn)
                    (mloop (cdr ms) sr pr sn)
                    (cond
                      ((and (pair? val) (eq? (car val) 'syntax-rules-macro))
                       (mloop (cdr ms) (cons (cons sym val) sr) pr (cons sym sn)))
                      ((and (pair? val) (eq? (car val) 'syntax-rules))
                       (mloop (cdr ms)
                              (cons (cons sym (parse-syntax-rules-def (list 'define-syntax sym val))) sr)
                              pr
                              (cons sym sn)))
                      ((procedure? val)
                       (mloop (cdr ms) sr (cons (cons sym val) pr) (cons sym sn)))
                      (else
                       (mloop (cdr ms) sr pr sn))))))))))

(define (case-a-expand-proc-macros-walk expr proc-table fuel)
  (cond
    ((<= fuel 0)
     (make-case-a-error 'macro-fuel-exhausted "procedural macro expansion fuel exceeded (CWE-400)" expr))
    ((not (pair? expr)) expr)
    ((eq? (car expr) 'quote) expr)
    ((and (symbol? (car expr)) (assq (car expr) proc-table))
     (let* ((trans (cdr (assq (car expr) proc-table)))
            (expanded (trans expr)))
       (case-a-expand-proc-macros-walk expanded proc-table (- fuel 1))))
    (else
     (let loop ((es expr) (acc '()))
       (cond
         ((null? es) (reverse acc))
         ((pair? es)
          (let ((r (case-a-expand-proc-macros-walk (car es) proc-table (- fuel 1))))
            (if (case-a-error? r) r (loop (cdr es) (cons r acc)))))
         (else
          (let ((r (case-a-expand-proc-macros-walk es proc-table (- fuel 1))))
            (if (case-a-error? r) r (append (reverse acc) r)))))))))

(define (case-a-r7rs-env-expand-macros expr env)
  (if (not (case-a-r7rs-env? env))
      expr
      (let* ((tables (case-a-r7rs-env-collect-macro-tables env))
             (sr-table (car tables))
             (proc-table (cdr tables))
             (after-sr (macro-expand-all expr sr-table)))
        (if (null? proc-table)
            after-sr
            (case-a-expand-proc-macros-walk after-sr proc-table 500)))))

(define (case-a-r7rs-env-macro-fingerprint env)
  (if (not (case-a-r7rs-env? env))
      ""
      (let* ((tables (case-a-r7rs-env-collect-macro-tables env))
             (sr-names (map (lambda (e) (car e)) (car tables)))
             (proc-names (map (lambda (e) (car e)) (cdr tables))))
        (sbi-canonical-expr->string (list sr-names proc-names (car tables))))))

;;; -----------------------------------------------------------------------
;;; 10.2 AST Binding Wrapper & Residual-ANF -> Canonical LIR Bridge
;;; -----------------------------------------------------------------------

(define (case-a-literal-const? v)
  (or (number? v) (boolean? v) (char? v) (string? v) (null? v)))

(define (case-a-wrap-env-bindings expr env-alist)
  (if (or (not (list? env-alist)) (null? env-alist))
      expr
      (let loop ((bs env-alist) (const-bs '()) (fn-bs '()))
        (if (null? bs)
            (let* ((with-fns (if (null? fn-bs)
                                 expr
                                 (list 'letrec (reverse fn-bs) expr))))
              (if (null? const-bs)
                  with-fns
                  (list 'let (reverse const-bs) with-fns)))
            (let* ((b (car bs))
                   (sym (car b))
                   (val (cdr b)))
              (cond
                ((and (pair? val) (eq? (car val) '%case-a-lambda))
                 (let ((params (cadr val))
                       (body (caddr val)))
                   (loop (cdr bs)
                         const-bs
                         (cons (list sym (list 'lambda params body)) fn-bs))))
                ((case-a-literal-const? val)
                 (loop (cdr bs)
                       (cons (list sym (if (null? val) (list 'quote '()) val)) const-bs)
                       fn-bs))
                (else
                 (loop (cdr bs) const-bs fn-bs))))))))

(define (case-a-all-lambda-bindings? bs)
  (if (not (list? bs))
      #f
      (let loop ((xs bs))
        (if (null? xs)
            #t
            (let ((b (car xs)))
              (if (and (pair? b)
                       (symbol? (car b))
                       (pair? (cdr b))
                       (pair? (cadr b))
                       (eq? (car (cadr b)) 'lambda)
                       (pair? (cdr (cadr b)))
                       (pair? (cddr (cadr b))))
                  (loop (cdr xs))
                  #f))))))

(define (case-a-strip-call-anf expr)
  (cond
    ((not (pair? expr)) expr)
    ((eq? (car expr) 'quote) expr)
    ((eq? (car expr) 'call-anf)
     (let ((callee (cadr expr))
           (cargs (map case-a-strip-call-anf (cddr expr))))
       (if (symbol? callee)
           (cons '%direct-call (cons callee cargs))
           (cons (case-a-strip-call-anf callee) cargs))))
    (else
     (cons (case-a-strip-call-anf (car expr))
           (case-a-strip-call-anf (cdr expr))))))

(define (case-a-lower-residual-to-lir-program residual-ast)
  (let ((cleaned (case-a-strip-call-anf residual-ast)))
    (if (and (pair? cleaned)
             (eq? (car cleaned) 'letrec)
             (pair? (cdr cleaned))
             (pair? (cddr cleaned))
             (case-a-all-lambda-bindings? (cadr cleaned)))
        (let* ((bs (cadr cleaned))
               (body-forms (cddr cleaned))
               (main-expr (if (= (length body-forms) 1) (car body-forms) (cons 'begin body-forms)))
               (funcs (map (lambda (b)
                             (let* ((fname (car b))
                                    (lam (cadr b))
                                    (params (cadr lam))
                                    (fbody-forms (cddr lam))
                                    (fbody (if (= (length fbody-forms) 1)
                                               (car fbody-forms)
                                               (cons 'begin fbody-forms))))
                               (list '%function fname params fbody)))
                           bs)))
          (lower-residual-anf-to-lir (list '%program funcs main-expr)))
        (lower-residual-anf-to-lir cleaned))))

;;; -----------------------------------------------------------------------
;;; 10.3 Tier-1 / Tier-2 / Tier-3 Dispatch & Unified Entrypoints
;;; -----------------------------------------------------------------------

(define (case-a-eval-tier1 expr env-alist fuel depth)
  (eval-core-anf-value expr env-alist fuel depth))

(define (case-a-eval-tier2-from-residual residual env-alist fuel depth)
  (cond
    ((stage-csp-error? residual)
     (make-case-a-error (stage-csp-error-reason residual) "Case-A Tier-2 lowering CSP error" residual))
    ((case-a-error? residual) residual)
    (else
     (eval-residual-anf-expr-bounded residual env-alist fuel depth))))

(define (case-a-eval-tier3-vm-from-lir prog fuel)
  (let ((runner (car *case-a-lir-vm-runner-cell*)))
    (if (not (procedure? runner))
        (make-case-a-error 'lir-vm-not-registered "Case-A Tier-3 <lir-vm> runner not registered" #f)
        (let ((vm-res (if fuel (runner prog fuel) (runner prog))))
          (cond
            ((and (pair? vm-res) (eq? (car vm-res) 'ok))
             (cadr vm-res))
            ((and (pair? vm-res) (eq? (car vm-res) 'trap))
             (make-case-a-error 'lir-vm-trap (caddr vm-res) vm-res))
            (else
             (make-case-a-error 'lir-vm-error "unexpected LIR VM result" vm-res)))))))

(define (case-a-eval-tier3-slot expr env-alist)
  (let* ((gfd (gfd-empty))
         (rules (if (car *case-a-cogen-spec-cell*) (car *case-a-cogen-spec-cell*) '()))
         (const-alist (let loop ((bs env-alist) (acc '()))
                        (if (null? bs)
                            (reverse acc)
                            (if (case-a-literal-const? (cdar bs))
                                (loop (cdr bs) (cons (car bs) acc))
                                (loop (cdr bs) acc)))))
         (_init (for-each (lambda (b) (gfd-add-slot! gfd (car b) 'any)) const-alist))
         (lir-tree (cogen-lower-ast expr rules gfd 'tagging 0))
         (slot-cnt (max 1 (gfd-slot-count gfd)))
         (frame (make-vector slot-cnt #f)))
    (for-each (lambda (b)
                (let ((idx (gfd-lookup-slot gfd (car b))))
                  (if idx (vector-set! frame idx (cdr b)))))
              const-alist)
    (lir-eval lir-tree frame)))

(define (case-a-alist-has-case-a-lambda? alist)
  (if (not (list? alist))
      #f
      (let loop ((bs alist))
        (if (null? bs)
            #f
            (if (and (pair? (car bs))
                     (pair? (cdar bs))
                     (eq? (car (cdar bs)) '%case-a-lambda))
                #t
                (loop (cdr bs)))))))

(define (case-a-handle-mutable-top-form expr env tier fuel depth)
  (let ((head (car expr)))
    (cond
      ((eq? head 'define-syntax)
       (case-a-r7rs-env-define-macro! env (cadr expr) (caddr expr)))
      ((eq? head 'define)
       (let ((target (cadr expr)))
         (if (pair? target)
             (let* ((fn-name (car target))
                    (params (cdr target))
                    (body-forms (cddr expr))
                    (body (if (= (length body-forms) 1) (car body-forms) (cons 'begin body-forms))))
               (case-a-r7rs-env-define! env fn-name (list '%case-a-lambda params body))
               fn-name)
             (let ((val (case-a-compositional-eval (caddr expr) env tier (list (cons 'fuel fuel) (cons 'depth depth)))))
               (if (case-a-error? val)
                   val
                   (begin
                     (case-a-r7rs-env-define! env target val)
                     target))))))
      ((eq? head 'set!)
       (let ((val (case-a-compositional-eval (caddr expr) env tier (list (cons 'fuel fuel) (cons 'depth depth)))))
         (if (case-a-error? val)
             val
             (case-a-r7rs-env-set! env (cadr expr) val))))
      (else #f))))

(define (case-a-opt-ref opts key default-val)
  (let ((e (if (list? opts) (assq key opts) #f)))
    (if e (cdr e) default-val)))

(define (case-a-dispatch-tier expr env-alist tier fuel depth vm-fuel)
  (cond
    ((or (eq? tier 'tier1) (eq? tier 'now))
     (let ((wrapped (if (case-a-alist-has-case-a-lambda? env-alist)
                        (case-a-wrap-env-bindings expr env-alist)
                        expr)))
       (case-a-eval-tier1 wrapped env-alist fuel depth)))
    ((or (eq? tier 'tier2) (eq? tier 'anf))
     (let* ((wrapped (if (case-a-alist-has-case-a-lambda? env-alist)
                         (case-a-wrap-env-bindings expr env-alist)
                         expr))
            (residual (eval-core-anf wrapped env-alist (make-later-dict) fuel depth)))
       (case-a-eval-tier2-from-residual residual env-alist fuel depth)))
    ((or (eq? tier 'tier3-vm) (eq? tier 'lir-vm))
     (let* ((wrapped (case-a-wrap-env-bindings expr env-alist))
            (residual (stage-poly-lower wrapped '())))
       (if (stage-csp-error? residual)
           (make-case-a-error (stage-csp-error-reason residual) "Case-A Tier-3 lowering CSP error" residual)
           (let ((lir-prog (case-a-lower-residual-to-lir-program residual)))
             (case-a-eval-tier3-vm-from-lir lir-prog vm-fuel)))))
    ((or (eq? tier 'tier3-slot) (eq? tier 'lir-eval))
     (case-a-eval-tier3-slot expr env-alist))
    (else
     (make-case-a-error 'unknown-tier "unknown Case-A execution tier" tier))))

(define case-a-compositional-eval
  (case-lambda
    ((expr env)
     (case-a-compositional-eval expr env 'anf '()))
    ((expr env tier)
     (case-a-compositional-eval expr env tier '()))
    ((expr env tier opts)
     (let ((fuel (case-a-opt-ref opts 'fuel *ctfe-default-step-limit*))
           (depth (case-a-opt-ref opts 'depth *ctfe-default-depth-limit*))
           (vm-fuel (case-a-opt-ref opts 'vm-fuel #f)))
       (if (case-a-r7rs-env? env)
           (let ((mut-check (case-a-r7rs-env-validate-mutability! expr '() env)))
             (if (case-a-error? mut-check)
                 mut-check
                 (if (and (pair? expr)
                          (memq (car expr) '(define define-syntax set!))
                          (case-a-r7rs-env-mutable? env))
                     (case-a-handle-mutable-top-form expr env tier fuel depth)
                     (let ((expanded (case-a-r7rs-env-expand-macros expr env)))
                       (if (case-a-error? expanded)
                           expanded
                           (let ((env-alist (case-a-r7rs-env->alist env)))
                             (case-a-dispatch-tier expanded env-alist tier fuel depth vm-fuel)))))))
           (case-a-dispatch-tier expr env tier fuel depth vm-fuel))))))

(define case-a-compositional-scheme-eval case-a-compositional-eval)

(define (case-a-compositional-eval-cached expr env tier cache)
  (let* ((is-r7rs? (case-a-r7rs-env? env))
         (mut-check (if is-r7rs?
                        (case-a-r7rs-env-validate-mutability! expr '() env)
                        #t)))
    (if (case-a-error? mut-check)
        mut-check
        (let* ((macro-fp (if is-r7rs? (case-a-r7rs-env-macro-fingerprint env) ""))
               (env-alist (if is-r7rs? (case-a-r7rs-env->alist env) env))
               (env-shape (if (list? env-alist)
                              (map (lambda (p)
                                     (if (pair? p)
                                         (cons (car p) (if (procedure? (cdr p)) 'proc (cdr p)))
                                         p))
                                   env-alist)
                              env-alist))
               (ir-kind (if (or (eq? tier 'tier3-vm) (eq? tier 'lir-vm)) 'lir 'mir))
               (cache-key (sbi-compute-expr-digest tier macro-fp env-shape expr))
               (res (sbi-warm-load-or-compile
                      cache
                      cache-key
                      ir-kind
                      '()
                      (lambda ()
                        (let* ((expanded (if is-r7rs? (case-a-r7rs-env-expand-macros expr env) expr))
                               (wrapped (if (or (eq? ir-kind 'lir)
                                                (case-a-alist-has-case-a-lambda? env-alist))
                                            (case-a-wrap-env-bindings expanded env-alist)
                                            expanded))
                               (lower-env (if (eq? ir-kind 'lir) '() env-alist))
                               (residual (stage-poly-lower wrapped lower-env)))
                          (if (eq? ir-kind 'lir)
                              (if (stage-csp-error? residual)
                                  residual
                                  (case-a-lower-residual-to-lir-program residual))
                              residual)))))
               (status (car res))
               (ir (cadr res))
               (val (cond
                      ((stage-csp-error? ir)
                       (make-case-a-error (stage-csp-error-reason ir) "Case-A cached CSP error" ir))
                      ((case-a-error? ir) ir)
                      ((eq? ir-kind 'lir)
                       (case-a-eval-tier3-vm-from-lir ir #f))
                      (else
                       (case-a-eval-tier2-from-residual ir env-alist *ctfe-default-step-limit* *ctfe-default-depth-limit*)))))
          (list status val cache-key)))))

(define (case-a-verify-all-tiers expr env)
  (let* ((v-t1 (case-a-compositional-eval expr env 'tier1))
         (v-t2 (case-a-compositional-eval expr env 'tier2))
         (has-vm? (case-a-lir-vm-available?))
         (v-t3 (if has-vm?
                   (case-a-compositional-eval expr env 'tier3-vm)
                   v-t2))
         (all-eq? (and (not (case-a-error? v-t1))
                       (not (case-a-error? v-t2))
                       (not (case-a-error? v-t3))
                       (equal? v-t1 v-t2)
                       (equal? v-t2 v-t3))))
    (list all-eq? v-t1 v-t2 v-t3)))

;;; -----------------------------------------------------------------------
;;; 10.4 Unified 1st / 2nd / 3rd Futamura Projections & 5-Way Equivalence
;;;     Conforms to DSN-33-43 & Issue #1026
;;; -----------------------------------------------------------------------

(define (futamura-first-projection expr env)
  (eval-core-anf expr env (make-later-dict) (current-stage-step-limit) (current-stage-depth-limit)))

(define futamura-second-projection
  (case-lambda
    ((spec)
     (futamura-second-projection spec 'tagging))
    ((spec runtime-model)
     (let* ((rules (if spec
                       spec
                       (if (car *case-a-cogen-spec-cell*) (car *case-a-cogen-spec-cell*) '())))
            (raw-compiler (derive-cogen-compiler rules runtime-model)))
       (lambda (expr gfd)
         (let ((core-ast (if (contains-stage-meta-syntax? expr)
                             (futamura-first-projection expr '())
                             expr)))
           (if (stage-csp-error? core-ast)
               core-ast
               (raw-compiler core-ast gfd))))))))

(define futamura-third-projection
  (case-lambda
    (()
     (futamura-third-projection 'tagging))
    ((runtime-model)
     (lambda (spec)
       (futamura-second-projection spec runtime-model)))))

(define (%core-anf-lir-evaluable? lir)
  (cond
    ((not (pair? lir))
     (not (memq lir '(depth-limit-exceeded recursion-limit-exceeded))))
    ((eq? (car lir) 'LIR-CALL) #f)
    (else
     (and (%core-anf-lir-evaluable? (car lir))
          (%core-anf-lir-evaluable? (cdr lir))))))

(define (verify-core-anf-five-way-equivalence expr env)
  (let* ((env-alist (if (case-a-r7rs-env? env) (case-a-r7rs-env->alist env) env))
         (v-direct (eval-core-anf-value expr env-alist *ctfe-default-step-limit* *ctfe-default-depth-limit*))
         (residual (futamura-first-projection expr env-alist)))
    (if (stage-csp-error? residual)
        (list #f v-direct residual residual residual residual)
        (let* ((v-proj1 (eval-core-anf-value residual env-alist *ctfe-default-step-limit* *ctfe-default-depth-limit*))
               (spec (car *case-a-cogen-spec-cell*))
               (const-alist
                (if (list? env-alist)
                    (let loop ((bs env-alist) (acc '()))
                      (if (null? bs)
                          (reverse acc)
                          (if (and (pair? (car bs)) (case-a-literal-const? (cdar bs)))
                              (loop (cdr bs) (cons (car bs) acc))
                              (loop (cdr bs) acc))))
                    '()))
               (run-cogen-comp
                (lambda (comp)
                  (let* ((gfd (gfd-empty))
                         (_init (for-each (lambda (b) (gfd-add-slot! gfd (car b) 'any)) const-alist))
                         (lir-tree (comp residual gfd))
                         (slot-cnt (max 1 (gfd-slot-count gfd))))
                    (cons lir-tree
                          (if (%core-anf-lir-evaluable? lir-tree)
                              (let ((frame (make-vector slot-cnt #f)))
                                (for-each (lambda (b)
                                            (let ((idx (gfd-lookup-slot gfd (car b))))
                                              (if idx (vector-set! frame idx (cdr b)))))
                                          const-alist)
                                (lir-eval lir-tree frame))
                              v-proj1)))))
               (comp2 (if spec (futamura-second-projection spec 'tagging) #f))
               (comp3 (if spec ((futamura-third-projection 'tagging) spec) #f))
               (p2-res (if comp2 (run-cogen-comp comp2) (cons #f v-proj1)))
               (p3-res (if comp3 (run-cogen-comp comp3) (cons #f v-proj1)))
               (v-proj2 (cdr p2-res))
               (v-proj3 (cdr p3-res))
               (lir-eq? (equal? (car p2-res) (car p3-res)))
               (v-aot-lir (if (case-a-lir-vm-available?)
                              (let ((lir-prog (case-a-lower-residual-to-lir-program residual)))
                                (case-a-eval-tier3-vm-from-lir lir-prog #f))
                              v-proj1))
               (all-eq? (and (not (case-a-error? v-direct))
                             (not (case-a-error? v-proj1))
                             (not (case-a-error? v-proj2))
                             (not (case-a-error? v-proj3))
                             (not (case-a-error? v-aot-lir))
                             lir-eq?
                             (equal? v-direct v-proj1)
                             (equal? v-proj1 v-proj2)
                             (equal? v-proj2 v-proj3)
                             (equal? v-proj3 v-aot-lir))))
          (list all-eq? v-direct v-proj1 v-proj2 v-proj3 v-aot-lir)))))

;;; -----------------------------------------------------------------------
;;; 10.5 Shared R7RS Eval Backend Factory (#1025 + #1026 SSOT Bridge for #1027)
;;; -----------------------------------------------------------------------

(define (%case-a-expr-has-dynamic-macro? x)
  (cond
    ((not (pair? x)) #f)
    ((eq? (car x) 'quote) #f)
    ((memq (car x) '(define-syntax let-syntax letrec-syntax syntax-rules define-record-type
                      delay delay-force with-exception-handler raise raise-continuable
                      guard rationalize %%make-promise))
     #t)
    ((and (memq (car x) '(let let* letrec letrec*))
          (pair? (cdr x))
          (list? (cadr x))
          (let loop ((bs (cadr x)))
            (and (pair? bs)
                 (or (and (pair? (car bs))
                          (memq (caar bs) '(=> else)))
                     (loop (cdr bs))))))
     #t)
    (else
     (or (%case-a-expr-has-dynamic-macro? (car x))
         (%case-a-expr-has-dynamic-macro? (cdr x))))))

(define (make-r7rs-core-anf-eval-backend fallback-proc)
  (let ((fenvs-box (cons '() '())))
    (lambda (expr env)
      (if (or (not (%r7rs-env-mutable? env))
              (and (pair? expr)
                   (memq (car expr)
                         '(define define-syntax define-values define-record-type
                            set! import define-library include include-ci load
                            lambda case-lambda)))
              (%case-a-expr-has-dynamic-macro? expr))
          (fallback-proc expr env)
          (let ((ssot-res
                 (guard (ex (else (list '%core-anf-fallback)))
                   (let* ((entry (assq env (car fenvs-box)))
                          (fenv (if entry
                                    (cdr entry)
                                    (let ((nf (make-frontend-env 'dynamic-incremental)))
                                      (set-car! fenvs-box (cons (cons env nf) (car fenvs-box)))
                                      nf)))
                          (core-anf (r7rs-frontend-compile-to-core-anf (list expr) fenv))
                          (res (eval-core-anf core-anf '() (make-now-dict))))
                     (if (stage-val? res)
                         (list '%core-anf-ok (stage-val-payload res))
                         (list '%core-anf-fallback))))))
            (if (and (pair? ssot-res) (eq? (car ssot-res) '%core-anf-ok))
                (cadr ssot-res)
                (fallback-proc expr env)))))))

;;; -----------------------------------------------------------------------
;;; 10.6 Futamura Mix Equation Property Harness (Issue #1049 / Phase T2)
;;; -----------------------------------------------------------------------

(define (mix-eval-direct prog static-env dyn-env)
  (let* ((full-env (append static-env dyn-env))
         (res (eval-in-stage (make-now-dict) full-env prog
                             *ctfe-default-step-limit* *ctfe-default-depth-limit*)))
    (stage-val-payload res)))

(define (mix-specialize-and-eval prog static-env dyn-env)
  (let* ((residual (stage-poly-lower prog static-env))
         (conformed? (verify-residual-anf-conformance residual))
         (val (eval-residual-anf-expr residual dyn-env)))
    (list residual conformed? val)))
