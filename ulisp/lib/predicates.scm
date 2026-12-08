;;; =======================================================================
;;; ULisp Standard Library: Standard Type Predicates (R7RS Section 6.2, 6.4)
;;; Conforms to DSN-33 Architecture Specification, Issue #532 & Issue #711
;;; =======================================================================

;; ---------------------------------------------------------------------
;; §6.2 Boxed Numeric Tower Type Predicates (<ratnum>, <flonum>, <complex>)
;; ---------------------------------------------------------------------

(define (ratnum? x)
  (and (vector? x)
       (= (vector-length x) 3)
       (eq? (vector-ref x 0) 'ulisp-ratnum-tag)))

(define (flonum? x)
  (and (vector? x)
       (= (vector-length x) 2)
       (eq? (vector-ref x 0) 'ulisp-flonum-tag)))

(define (compnum? x)
  (and (vector? x)
       (= (vector-length x) 3)
       (eq? (vector-ref x 0) 'ulisp-complex-tag)))

(define (bignum? x)
  (and (vector? x)
       (= (vector-length x) 3)
       (eq? (vector-ref x 0) 'bignum)))

;; ---------------------------------------------------------------------
;; §6.2.6 Numbers: Numerical Tower Predicates
;; ---------------------------------------------------------------------

(define (%number? x)
  (or (fixnum? x)
      (bignum? x)
      (ratnum? x)
      (flonum? x)
      (compnum? x)))

(define (%complex? x)
  (%number? x))

(define (%real? x)
  (cond
    ((fixnum? x) #t)
    ((bignum? x) #t)
    ((ratnum? x) #t)
    ((flonum? x) #t)
    ((compnum? x)
     (let ((im (vector-ref x 2)))
       (and (fixnum? im) (= im 0))))
    (else #f)))

(define (%rational? x)
  (cond
    ((fixnum? x) #t)
    ((bignum? x) #t)
    ((ratnum? x) #t)
    ((flonum? x)
     (let ((v (vector-ref x 1)))
       (or (fixnum? v) (bignum? v) (eq? v 'neg-zero))))
    ((compnum? x)
     (let ((im (vector-ref x 2)))
       (and (fixnum? im) (= im 0)
            (%rational? (vector-ref x 1)))))
    (else #f)))

(define (%integer? x)
  (cond
    ((fixnum? x) #t)
    ((bignum? x) #t)
    ((flonum? x)
     (let ((v (vector-ref x 1)))
       (or (eq? v 'neg-zero)
           (and (or (fixnum? v) (bignum? v))
                (= (modulo v 1000000) 0)))))
    ((compnum? x)
     (let ((im (vector-ref x 2)))
       (and (fixnum? im) (= im 0)
            (%integer? (vector-ref x 1)))))
    (else #f)))

(define (%exact? x)
  (cond
    ((fixnum? x) #t)
    ((bignum? x) #t)
    ((ratnum? x) #t)
    ((compnum? x)
     (and (%exact? (vector-ref x 1))
          (%exact? (vector-ref x 2))))
    (else #f)))

(define (%inexact? x)
  (cond
    ((fixnum? x) #f)
    ((bignum? x) #f)
    ((flonum? x) #t)
    ((compnum? x)
     (or (%inexact? (vector-ref x 1))
         (%inexact? (vector-ref x 2))))
    (else #f)))

(define (%exact-integer? x)
  (or (fixnum? x) (bignum? x)))

(define (exact-integer? x)
  (%exact-integer? x))

(define (number? x) (%number? x))
(define (complex? x) (%complex? x))
(define (real? x) (%real? x))
(define (rational? x) (%rational? x))
(define (integer? x) (%integer? x))
(define (exact? x) (%exact? x))
(define (inexact? x) (%inexact? x))

(define-syntax number?
  (syntax-rules ()
    ((_ x) (%number? x))))

(define-syntax complex?
  (syntax-rules ()
    ((_ x) (%complex? x))))

(define-syntax real?
  (syntax-rules ()
    ((_ x) (%real? x))))

(define-syntax rational?
  (syntax-rules ()
    ((_ x) (%rational? x))))

(define-syntax integer?
  (syntax-rules ()
    ((_ x) (%integer? x))))

(define-syntax exact?
  (syntax-rules ()
    ((_ x) (%exact? x))))

(define-syntax inexact?
  (syntax-rules ()
    ((_ x) (%inexact? x))))

(define-syntax exact-integer?
  (syntax-rules ()
    ((_ x) (%exact-integer? x))))

;; ---------------------------------------------------------------------
;; §6.2.6 IEEE 754 Special Value Predicates (finite?, infinite?, nan?)
;;   Conforms to R7RS §6.2.6 & Issue #712
;; ---------------------------------------------------------------------

(define (nan? z)
  (cond
    ((fixnum? z) #f)
    ((bignum? z) #f)
    ((ratnum? z) #f)
    ((flonum? z) (eq? (vector-ref z 1) 'nan))
    ((compnum? z)
     (or (nan? (vector-ref z 1))
         (nan? (vector-ref z 2))))
    (else (error "nan?: expected number" z))))

(define (infinite? z)
  (cond
    ((fixnum? z) #f)
    ((bignum? z) #f)
    ((ratnum? z) #f)
    ((flonum? z)
     (let ((v (vector-ref z 1)))
       (or (eq? v 'pos-inf) (eq? v 'neg-inf))))
    ((compnum? z)
     (or (infinite? (vector-ref z 1))
         (infinite? (vector-ref z 2))))
    (else (error "infinite?: expected number" z))))

(define (finite? z)
  (cond
    ((fixnum? z) #t)
    ((bignum? z) #t)
    ((ratnum? z) #t)
    ((flonum? z)
     (let ((v (vector-ref z 1)))
       (or (fixnum? v) (bignum? v) (eq? v 'neg-zero))))
    ((compnum? z)
     (and (finite? (vector-ref z 1))
          (finite? (vector-ref z 2))))
    (else (error "finite?: expected number" z))))

(define (positive? x) (> x 0))
(define (negative? x) (< x 0))
(define (even? x) (= (modulo x 2) 0))
(define (odd? x) (not (= (modulo x 2) 0)))

;; §6.4 Pairs and lists: list? (Floyd cycle detection, CWE-835)
(define (list? x)
  (let loop ((slow x) (fast x))
    (cond
      ((null? fast) #t)
      ((not (pair? fast)) #f)
      (else
       (let ((f1 (cdr fast)))
         (cond
           ((null? f1) #t)
           ((not (pair? f1)) #f)
           (else
            (let ((f2 (cdr f1))
                  (s1 (cdr slow)))
              (if (eq? s1 f2)
                  #f
                  (loop s1 f2))))))))))
