;;; =======================================================================
;;; ULisp Standard Library: Elementary Integer Math (R7RS Section 6.2.6)
;;; Conforms to DSN-33 Architecture Specification & Issue #558
;;; Traceability: ulisp/docs/r7rs_specification_compliance.md
;;;
;;; Notes:
;;;   - `gcd` / `lcm` calls are desugared by Pass 030 into left-folded
;;;     chains of the binary kernels `gcd-2` / `lcm-2` (variadic support,
;;;     0 args -> 0 / 1, 1 arg -> |n|).
;;;   - `max` / `min` calls are desugared by Pass 030 into left-folded
;;;     chains of `max-2` / `min-2` (variadic support, 1 arg -> x,
;;;     2+ args -> (max-2 ...)). Procedural objects are provided via case-lambda.
;;;   - `abs` is intentionally NOT defined here because compiler/helpers.scm
;;;     already defines it inside build/ulisp_core.scm (duplicate top-level
;;;     definition avoidance). `%math-abs` is used internally instead.
;;; =======================================================================

;; ---------------------------------------------------------------------
;; Internal helper: absolute value
;; ---------------------------------------------------------------------
(define (%math-abs x)
  (if (bignum? x)
      (bignum-demote (bignum-abs x))
      (if (< x 0) (- 0 x) x)))

(define (num-quotient a b)
  (bignum-demote (bignum-quotient (%ensure-bignum a) (%ensure-bignum b))))

(define (num-modulo a b)
  (bignum-demote (bignum-modulo (%ensure-bignum a) (%ensure-bignum b))))

(define (num-bitwise-and a b)
  (bignum-demote (bignum-bitwise-and (%ensure-bignum a) (%ensure-bignum b))))

(define (num-bitwise-ior a b)
  (bignum-demote (bignum-bitwise-ior (%ensure-bignum a) (%ensure-bignum b))))

;; ---------------------------------------------------------------------
;; §6.2.6 square
;; ---------------------------------------------------------------------
(define (square z)
  (* z z))

;; ---------------------------------------------------------------------
;; §6.2.6 remainder (truncated division; result has the sign of n1)
;;   (= n1 (+ (* n2 (quotient n1 n2)) (remainder n1 n2)))
;; Implemented via quotient so that semantics are identical on the host
;; Scheme (ILisp) and on native AOT backends.
;; ---------------------------------------------------------------------
(define (remainder n1 n2)
  (if (or (flonum? n1) (flonum? n2))
      (inexact (remainder (exact n1) (exact n2)))
      (- n1 (* (quotient n1 n2) n2))))

;; ---------------------------------------------------------------------
;; §6.2.6 gcd kernel (Euclidean algorithm, non-negative result)
;; ---------------------------------------------------------------------
(define (gcd-2 a b)
  (if (or (flonum? a) (flonum? b))
      (inexact (gcd-2 (exact a) (exact b)))
      (let loop ((x (%math-abs a)) (y (%math-abs b)))
        (if (= y 0)
            x
            (loop y (remainder x y))))))

;; ---------------------------------------------------------------------
;; §6.2.6 lcm kernel (non-negative result, 0 if any argument is 0)
;; Divide before multiply to reduce fixnum overflow risk.
;; ---------------------------------------------------------------------
(define (lcm-2 a b)
  (if (or (flonum? a) (flonum? b))
      (inexact (lcm-2 (exact a) (exact b)))
      (if (= a 0)
          0
          (if (= b 0)
              0
              (* (quotient (%math-abs a) (gcd-2 a b)) (%math-abs b))))))

;; ---------------------------------------------------------------------
;; §6.2.6 Exact Rationals (<ratnum>), numerator, denominator (Issue #711)
;;   Canonical invariants:
;;   - Denominator d > 0
;;   - gcd(|n|, d) = 1
;;   - If d = 1, automatically demotes to immediate Fixnum n.
;;   - Otherwise boxed as #(ulisp-ratnum-tag n d)
;; ---------------------------------------------------------------------
(define (make-rational n d)
  (if (= d 0)
      (error "make-rational: division by zero" n d)
      (let* ((num0 (if (< d 0) (- 0 n) n))
             (den0 (if (< d 0) (- 0 d) d))
             (g (gcd-2 num0 den0))
             (num (quotient num0 g))
             (den (quotient den0 g)))
        (if (= den 1)
            num
            (vector 'ulisp-ratnum-tag num den)))))

(define (numerator q)
  (cond
    ((%exact-integer? q) q)
    ((ratnum? q) (vector-ref q 1))
    ((flonum? q)
     (let ((v (vector-ref q 1)))
       (cond
         ((eq? v 'neg-zero) (make-flonum-micros 'neg-zero))
         ((or (fixnum? v) (bignum? v))
          (let ((r (make-rational v 1000000)))
            (vector 'ulisp-flonum-tag
                    (* (if (or (fixnum? r) (bignum? r)) r (vector-ref r 1)) 1000000))))
         (else (error "numerator: non-rational flonum" q)))))
    (else (error "numerator: expected rational number" q))))

(define (denominator q)
  (cond
    ((%exact-integer? q) 1)
    ((ratnum? q) (vector-ref q 2))
    ((flonum? q)
     (let ((v (vector-ref q 1)))
       (cond
         ((eq? v 'neg-zero) (make-flonum-micros 1000000))
         ((or (fixnum? v) (bignum? v))
          (let ((r (make-rational v 1000000)))
            (vector 'ulisp-flonum-tag
                    (* (if (or (fixnum? r) (bignum? r)) 1 (vector-ref r 2)) 1000000))))
         (else (error "denominator: non-rational flonum" q)))))
    (else (error "denominator: expected rational number" q))))

(define (%exact-rat-num x)
  (cond
    ((%exact-integer? x) x)
    ((ratnum? x) (vector-ref x 1))
    ((and (flonum? x) (eq? (vector-ref x 1) 'neg-zero)) 0)
    ((and (flonum? x) (or (fixnum? (vector-ref x 1)) (bignum? (vector-ref x 1))))
     (let ((r (make-rational (vector-ref x 1) 1000000)))
       (if (or (fixnum? r) (bignum? r)) r (vector-ref r 1))))
    (else (error "rational operation: expected rational number" x))))

(define (%exact-rat-den x)
  (cond
    ((%exact-integer? x) 1)
    ((ratnum? x) (vector-ref x 2))
    ((and (flonum? x) (eq? (vector-ref x 1) 'neg-zero)) 1)
    ((and (flonum? x) (or (fixnum? (vector-ref x 1)) (bignum? (vector-ref x 1))))
     (let ((r (make-rational (vector-ref x 1) 1000000)))
       (if (or (fixnum? r) (bignum? r)) 1 (vector-ref r 2))))
    (else (error "rational operation: expected rational number" x))))

(define (rat+ a b)
  (let ((na (%exact-rat-num a))
        (da (%exact-rat-den a))
        (nb (%exact-rat-num b))
        (db (%exact-rat-den b)))
    (make-rational (+ (* na db) (* nb da)) (* da db))))

(define rat-
  (case-lambda
    ((a)
     (make-rational (- 0 (%exact-rat-num a)) (%exact-rat-den a)))
    ((a b)
     (let ((na (%exact-rat-num a))
           (da (%exact-rat-den a))
           (nb (%exact-rat-num b))
           (db (%exact-rat-den b)))
       (make-rational (- (* na db) (* nb da)) (* da db))))))

(define (rat* a b)
  (let ((na (%exact-rat-num a))
        (da (%exact-rat-den a))
        (nb (%exact-rat-num b))
        (db (%exact-rat-den b)))
    (make-rational (* na nb) (* da db))))

(define rat/
  (case-lambda
    ((a)
     (make-rational (%exact-rat-den a) (%exact-rat-num a)))
    ((a b)
     (let ((na (%exact-rat-num a))
           (da (%exact-rat-den a))
           (nb (%exact-rat-num b))
           (db (%exact-rat-den b)))
       (make-rational (* na db) (* da nb))))))

(define (rat= a b)
  (and (= (%exact-rat-num a) (%exact-rat-num b))
       (= (%exact-rat-den a) (%exact-rat-den b))))

(define (rat< a b)
  (< (* (%exact-rat-num a) (%exact-rat-den b))
     (* (%exact-rat-num b) (%exact-rat-den a))))

(define (rat<= a b)
  (<= (* (%exact-rat-num a) (%exact-rat-den b))
      (* (%exact-rat-num b) (%exact-rat-den a))))

(define (rat> a b)
  (> (* (%exact-rat-num a) (%exact-rat-den b))
     (* (%exact-rat-num b) (%exact-rat-den a))))

(define (rat>= a b)
  (>= (* (%exact-rat-num a) (%exact-rat-den b))
      (* (%exact-rat-num b) (%exact-rat-den a))))

(define (%int-expt base exp)
  (let loop ((b base) (e exp) (acc 1))
    (if (= e 0)
        acc
        (loop (* b b)
              (quotient e 2)
              (if (= (remainder e 2) 0) acc (* acc b))))))

;; ---------------------------------------------------------------------
;; §6.2.6 expt (exact integer/rational exponentiation, O(log n))
;;   z2 = 0  -> 1 (including 0^0 = 1 per R7RS)
;;   z2 < 0  -> exact rational 1 / z1^|z2|; 0^(-k) raises an error.
;; ---------------------------------------------------------------------
(define (expt z1 z2)
  (cond
    ((or (inexact? z1) (inexact? z2))
     (cond
       ((= z2 0) (inexact 1))
       ((and (= z1 0) (> z2 0)) (inexact 0))
       ((%integer? z2)
        (let ((ex-e (exact z2)))
          (if (or (%exact-integer? z1) (ratnum? z1))
              (inexact (expt z1 ex-e))
              (exp (* z2 (log z1))))))
       (else
        (exp (* z2 (log z1))))))
    ((= z2 0) 1)
    ((ratnum? z1)
     (let ((n (vector-ref z1 1))
           (d (vector-ref z1 2)))
       (if (< z2 0)
           (let ((pos-e (- 0 z2)))
             (make-rational (%int-expt d pos-e) (%int-expt n pos-e)))
           (make-rational (%int-expt n z2) (%int-expt d z2)))))
    ((< z2 0)
     (if (= z1 0)
         (error "expt: zero base with negative exponent" z2)
         (make-rational 1 (%int-expt z1 (- 0 z2)))))
    (else
     (%int-expt z1 z2))))

;; ---------------------------------------------------------------------
;; §6.2.6 Truncated & Floored Integer Division (SRFI 141)
;; ---------------------------------------------------------------------
(define (truncate-quotient n1 n2)
  (quotient n1 n2))

(define (truncate-remainder n1 n2)
  (remainder n1 n2))

(define (truncate/ n1 n2)
  (let ((q (quotient n1 n2)))
    (values q (- n1 (* q n2)))))

(define (floor-quotient n1 n2)
  (let* ((q (quotient n1 n2))
         (r (- n1 (* q n2))))
    (if (or (= r 0)
            (if (< n1 0)
                (< n2 0)
                (>= n2 0)))
        q
        (- q 1))))

(define (floor-remainder n1 n2)
  (let ((r (remainder n1 n2)))
    (if (or (= r 0)
            (if (< n1 0)
                (< n2 0)
                (>= n2 0)))
        r
        (+ r n2))))

(define (floor/ n1 n2)
  (let* ((q (quotient n1 n2))
         (r (- n1 (* q n2))))
    (if (or (= r 0)
            (if (< n1 0)
                (< n2 0)
                (>= n2 0)))
        (values q r)
        (values (- q 1) (+ r n2)))))

;; §6.2.6 Ceiling Integer Division (SRFI 141)
(define (ceiling/ n1 n2)
  (let* ((q (quotient n1 n2))
         (r (- n1 (* q n2))))
    (if (or (= r 0)
            (if (> n1 0)
                (<= n2 0)
                (>= n2 0)))
        (values q r)
        (values (+ q 1) (- r n2)))))

(define (ceiling-quotient n1 n2)
  (call-with-values (lambda () (ceiling/ n1 n2)) (lambda (q r) q)))

(define (ceiling-remainder n1 n2)
  (call-with-values (lambda () (ceiling/ n1 n2)) (lambda (q r) r)))

;; §6.2.6 Round Integer Division (SRFI 141)
(define (round/ n1 n2)
  (let* ((q-t (quotient n1 n2))
         (r-t (- n1 (* q-t n2)))
         (r-abs (if (< r-t 0) (- 0 r-t) r-t))
         (d-abs (if (< n2 0) (- 0 n2) n2))
         (same-sign? (or (and (> n1 0) (> n2 0)) (and (< n1 0) (< n2 0)))))
    (cond
      ((= r-t 0)
       (values q-t 0))
      ((< (* 2 r-abs) d-abs)
       (values q-t r-t))
      ((> (* 2 r-abs) d-abs)
       (if same-sign?
           (values (+ q-t 1) (- r-t n2))
           (values (- q-t 1) (+ r-t n2))))
      (else
       ;; Half-way tie: round to nearest even quotient
       (if (= (modulo q-t 2) 0)
           (values q-t r-t)
           (if same-sign?
               (values (+ q-t 1) (- r-t n2))
               (values (- q-t 1) (+ r-t n2))))))))

(define (round-quotient n1 n2)
  (call-with-values (lambda () (round/ n1 n2)) (lambda (q r) q)))

(define (round-remainder n1 n2)
  (call-with-values (lambda () (round/ n1 n2)) (lambda (q r) r)))

;; §6.2.6 Euclidean Integer Division (SRFI 141)
(define (euclidean/ n1 n2)
  (if (> n2 0)
      (floor/ n1 n2)
      (ceiling/ n1 n2)))

(define (euclidean-quotient n1 n2)
  (call-with-values (lambda () (euclidean/ n1 n2)) (lambda (q r) q)))

(define (euclidean-remainder n1 n2)
  (call-with-values (lambda () (euclidean/ n1 n2)) (lambda (q r) r)))

;; §6.2.6 Centered Integer Division (SRFI 141)
(define (centered/ n1 n2)
  (call-with-values (lambda () (euclidean/ n1 n2))
    (lambda (q r)
      (let ((d-abs (if (< n2 0) (- 0 n2) n2)))
        (if (>= (* 2 r) d-abs)
            (if (> n2 0)
                (values (+ q 1) (- r d-abs))
                (values (- q 1) (+ r d-abs)))
            (values q r))))))

(define (centered-quotient n1 n2)
  (call-with-values (lambda () (centered/ n1 n2)) (lambda (q r) q)))

(define (centered-remainder n1 n2)
  (call-with-values (lambda () (centered/ n1 n2)) (lambda (q r) r)))

;; ---------------------------------------------------------------------
;; §6.2.6 exact-integer-sqrt (R7RS Section 6.2.6)
;; ---------------------------------------------------------------------
(define (%bignum-isqrt k)
  (let* ((n-limbs (bignum-num-limbs k))
         (init-shift (* n-limbs 15))
         (x0 (bignum-shift-left (bignum-one) (if (> init-shift 0) init-shift 1))))
    (let loop ((x (quotient (+ x0 (quotient k x0)) 2)))
      (let ((x1 (quotient (+ x (quotient k x)) 2)))
        (if (>= x1 x)
            (values x (- k (* x x)))
            (loop x1))))))

(define (exact-integer-sqrt k)
  (if (< k 0)
      (error "exact-integer-sqrt: argument must be non-negative" k)
      (if (bignum? k)
          (%bignum-isqrt k)
          (if (<= k 1)
              (values k 0)
              (let loop ((low 1)
                         (high (if (< k 1518500250) k 1518500250))
                         (ans 1))
                (if (<= low high)
                    (let ((mid (quotient (+ low high) 2)))
                      (if (<= mid (quotient k mid))
                          (loop (+ mid 1) high mid)
                          (loop low (- mid 1) ans)))
                    (values ans (- k (* ans ans)))))))))

;; ---------------------------------------------------------------------
;; §6.2.6 max and min (variadic support, Issue #653, CWE-681 inexact contagion)
;; ---------------------------------------------------------------------
(define (max-2 a b)
  (let ((res (if (> a b) a b)))
    (if (or (%inexact? a) (%inexact? b))
        (inexact res)
        res)))

(define (min-2 a b)
  (let ((res (if (< a b) a b)))
    (if (or (%inexact? a) (%inexact? b))
        (inexact res)
        res)))

(define max
  (case-lambda
    ((a) a)
    ((a b) (max-2 a b))
    ((a b c) (max-2 (max-2 a b) c))
    ((a b c d) (max-2 (max-2 (max-2 a b) c) d))
    ((a b c d . rest)
     (let loop ((m (max-2 (max-2 (max-2 a b) c) d)) (r rest))
       (if (null? r)
           m
           (loop (max-2 m (car r)) (cdr r)))))))

(define min
  (case-lambda
    ((a) a)
    ((a b) (min-2 a b))
    ((a b c) (min-2 (min-2 a b) c))
    ((a b c d) (min-2 (min-2 (min-2 a b) c) d))
    ((a b c d . rest)
     (let loop ((m (min-2 (min-2 (min-2 a b) c) d)) (r rest))
       (if (null? r)
           m
           (loop (min-2 m (car r)) (cdr r)))))))

;; ---------------------------------------------------------------------
;; §6.2.6 Rounding & Simplest Rational (floor, ceiling, truncate, round, rationalize)
;;   Conforms to R7RS §6.2.6 & Issue #711
;; ---------------------------------------------------------------------

(define (floor x)
  (cond
    ((fixnum? x) x)
    ((bignum? x) x)
    ((ratnum? x)
     (floor-quotient (vector-ref x 1) (vector-ref x 2)))
    ((flonum? x)
     (let ((v (vector-ref x 1)))
       (if (fixnum? v)
           (vector 'ulisp-flonum-tag (* (floor-quotient v 1000000) 1000000))
           x)))
    (else (error "floor: expected real number" x))))

(define (ceiling x)
  (cond
    ((fixnum? x) x)
    ((bignum? x) x)
    ((ratnum? x)
     (ceiling-quotient (vector-ref x 1) (vector-ref x 2)))
    ((flonum? x)
     (let ((v (vector-ref x 1)))
       (if (fixnum? v)
           (vector 'ulisp-flonum-tag (* (ceiling-quotient v 1000000) 1000000))
           x)))
    (else (error "ceiling: expected real number" x))))

(define (truncate x)
  (cond
    ((fixnum? x) x)
    ((bignum? x) x)
    ((ratnum? x)
     (truncate-quotient (vector-ref x 1) (vector-ref x 2)))
    ((flonum? x)
     (let ((v (vector-ref x 1)))
       (if (fixnum? v)
           (vector 'ulisp-flonum-tag (* (truncate-quotient v 1000000) 1000000))
           x)))
    (else (error "truncate: expected real number" x))))

(define (round x)
  (cond
    ((fixnum? x) x)
    ((bignum? x) x)
    ((ratnum? x)
     (round-quotient (vector-ref x 1) (vector-ref x 2)))
    ((flonum? x)
     (let ((v (vector-ref x 1)))
       (if (fixnum? v)
           (vector 'ulisp-flonum-tag (* (round-quotient v 1000000) 1000000))
           x)))
    (else (error "round: expected real number" x))))

;; Continued-fraction / Stern-Brocot simplest rational in [n1/d1, n2/d2]
;; Preconditions: 0 < n1/d1 <= n2/d2, d1 > 0, d2 > 0
(define (%simplest-pos-rational n1 d1 n2 d2)
  (let ((q1 (quotient n1 d1))
        (r1 (remainder n1 d1))
        (q2 (quotient n2 d2))
        (r2 (remainder n2 d2)))
    (cond
      ((= r1 0)
       (cons q1 1))
      ((< q1 q2)
       (cons (+ q1 1) 1))
      (else
       (let ((sub (%simplest-pos-rational d2 r2 d1 r1)))
         (cons (+ (* q1 (car sub)) (cdr sub))
               (car sub)))))))

(define (rationalize x y)
  (let* ((inex? (or (flonum? x) (flonum? y)))
         (nx (%exact-rat-num x))
         (dx (%exact-rat-den x))
         (ny0 (%exact-rat-num y))
         (dy (%exact-rat-den y))
         (ny (if (< ny0 0) (- 0 ny0) ny0))
         (lo (rat- (make-rational nx dx) (make-rational ny dy)))
         (hi (rat+ (make-rational nx dx) (make-rational ny dy)))
         (n1 (%exact-rat-num lo))
         (d1 (%exact-rat-den lo))
         (n2 (%exact-rat-num hi))
         (d2 (%exact-rat-den hi))
         (exact-res
          (cond
            ((and (<= n1 0) (>= n2 0))
             0)
            ((< n2 0)
             (let ((pq (%simplest-pos-rational (- 0 n2) d2 (- 0 n1) d1)))
               (make-rational (- 0 (car pq)) (cdr pq))))
            (else
             (let ((pq (%simplest-pos-rational n1 d1 n2 d2)))
               (make-rational (car pq) (cdr pq)))))))
    (if inex?
        (let ((rn (%exact-rat-num exact-res))
              (rd (%exact-rat-den exact-res)))
          (vector 'ulisp-flonum-tag (round-quotient (* rn 1000000) rd)))
        exact-res)))

;; ---------------------------------------------------------------------
;; §6.2.6 Inexact Reals (<flonum>), IEEE Special Values, and Exactness
;;   Conforms to R7RS §6.2.2, §6.2.6 & Issue #712
;; ---------------------------------------------------------------------

(define (make-flonum-micros micros-or-sym)
  (vector 'ulisp-flonum-tag micros-or-sym))

(define (make-flonum int-part micro-frac)
  (vector 'ulisp-flonum-tag (+ (* int-part 1000000) micro-frac)))

(define +inf.0 (vector 'ulisp-flonum-tag 'pos-inf))
(define -inf.0 (vector 'ulisp-flonum-tag 'neg-inf))
(define +nan.0 (vector 'ulisp-flonum-tag 'nan))
(define -nan.0 +nan.0)

(define (inexact z)
  (cond
    ((or (fixnum? z) (bignum? z))
     (vector 'ulisp-flonum-tag
             (bignum-demote (bignum-mul (%ensure-bignum z) (fixnum->bignum 1000000)))))
    ((ratnum? z)
     (vector 'ulisp-flonum-tag
             (round-quotient (* (vector-ref z 1) 1000000) (vector-ref z 2))))
    ((flonum? z)
     z)
    ((compnum? z)
     (vector 'ulisp-complex-tag
             (inexact (vector-ref z 1))
             (inexact (vector-ref z 2))))
    (else
     (error "inexact: expected number" z))))

(define (exact z)
  (cond
    ((fixnum? z) z)
    ((bignum? z) z)
    ((ratnum? z) z)
    ((flonum? z)
     (let ((v (vector-ref z 1)))
       (cond
         ((eq? v 'neg-zero) 0)
         ((or (fixnum? v) (bignum? v))
          (make-rational v 1000000))
         (else
          (error "exact: cannot convert non-finite flonum to exact" z)))))
    ((compnum? z)
     (let ((re (exact (vector-ref z 1)))
           (im (exact (vector-ref z 2))))
       (if (and (fixnum? im) (= im 0))
           re
           (vector 'ulisp-complex-tag re im))))
    (else
     (error "exact: expected number" z))))

(define (exact->inexact z) (inexact z))
(define (inexact->exact z) (exact z))

(define (%flonum-neg-zero? x)
  (and (flonum? x) (eq? (vector-ref x 1) 'neg-zero)))

(define (%to-flonum-val x)
  (cond
    ((flonum? x)
     (let ((v (vector-ref x 1)))
       (if (eq? v 'neg-zero) 0 v)))
    ((or (fixnum? x) (bignum? x))
     (bignum-demote (bignum-mul (%ensure-bignum x) (fixnum->bignum 1000000))))
    ((ratnum? x)
     (round-quotient (* (vector-ref x 1) 1000000) (vector-ref x 2)))
    (else (error "flonum operation: expected real number" x))))

(define (flo+ a b)
  (let ((va (%to-flonum-val a))
        (vb (%to-flonum-val b)))
    (cond
      ((or (eq? va 'nan) (eq? vb 'nan)) +nan.0)
      ((and (eq? va 'pos-inf) (eq? vb 'neg-inf)) +nan.0)
      ((and (eq? va 'neg-inf) (eq? vb 'pos-inf)) +nan.0)
      ((or (eq? va 'pos-inf) (eq? vb 'pos-inf)) +inf.0)
      ((or (eq? va 'neg-inf) (eq? vb 'neg-inf)) -inf.0)
      (else (make-flonum-micros (+ va vb))))))

(define flo-
  (case-lambda
    ((a)
     (let ((va (%to-flonum-val a)))
       (cond
         ((eq? va 'nan) +nan.0)
         ((eq? va 'pos-inf) -inf.0)
         ((eq? va 'neg-inf) +inf.0)
         ((%flonum-neg-zero? a) (make-flonum-micros 0))
         ((and (flonum? a) (fixnum? va) (= va 0)) (make-flonum-micros 'neg-zero))
         (else (make-flonum-micros (- 0 va))))))
    ((a b)
     (flo+ a (flo- b)))))

(define (flo* a b)
  (let ((va (%to-flonum-val a))
        (vb (%to-flonum-val b)))
    (cond
      ((or (eq? va 'nan) (eq? vb 'nan)) +nan.0)
      ((or (and (or (eq? va 'pos-inf) (eq? va 'neg-inf)) (and (fixnum? vb) (= vb 0)))
           (and (or (eq? vb 'pos-inf) (eq? vb 'neg-inf)) (and (fixnum? va) (= va 0))))
       +nan.0)
      ((or (eq? va 'pos-inf) (eq? vb 'pos-inf))
       (let ((neg? (or (and (eq? va 'pos-inf) (or (eq? vb 'neg-inf) (and (fixnum? vb) (< vb 0))))
                       (and (eq? vb 'pos-inf) (or (eq? va 'neg-inf) (and (fixnum? va) (< va 0)))))))
         (if neg? -inf.0 +inf.0)))
      ((or (eq? va 'neg-inf) (eq? vb 'neg-inf))
       (let ((pos? (or (and (eq? va 'neg-inf) (or (eq? vb 'neg-inf) (and (fixnum? vb) (< vb 0))))
                       (and (eq? vb 'neg-inf) (or (eq? va 'neg-inf) (and (fixnum? va) (< va 0)))))))
         (if pos? +inf.0 -inf.0)))
      (else
       (make-flonum-micros (round-quotient (* va vb) 1000000))))))

(define flo/
  (case-lambda
    ((a)
     (flo/ (make-flonum-micros 1000000) a))
    ((a b)
     (let ((va (%to-flonum-val a))
           (vb (%to-flonum-val b)))
       (cond
         ((or (eq? va 'nan) (eq? vb 'nan)) +nan.0)
         ((and (or (eq? va 'pos-inf) (eq? va 'neg-inf))
               (or (eq? vb 'pos-inf) (eq? vb 'neg-inf)))
          +nan.0)
         ((or (eq? vb 'pos-inf) (eq? vb 'neg-inf))
          (make-flonum-micros 0))
         ((and (fixnum? vb) (= vb 0))
          (cond
            ((and (fixnum? va) (= va 0)) +nan.0)
            ((or (eq? va 'pos-inf) (and (fixnum? va) (> va 0))) +inf.0)
            (else -inf.0)))
         ((eq? va 'pos-inf)
          (if (< vb 0) -inf.0 +inf.0))
         ((eq? va 'neg-inf)
          (if (< vb 0) +inf.0 -inf.0))
         (else
          (make-flonum-micros (round-quotient (* va 1000000) vb))))))))

(define (flo= a b)
  (let ((va (%to-flonum-val a))
        (vb (%to-flonum-val b)))
    (cond
      ((or (eq? va 'nan) (eq? vb 'nan)) #f)
      ((or (symbol? va) (symbol? vb)) (eq? va vb))
      ((and (fixnum? va) (fixnum? vb)) (= va vb))
      (else (bignum=? (%ensure-bignum va) (%ensure-bignum vb))))))

(define (flo< a b)
  (let ((va (%to-flonum-val a))
        (vb (%to-flonum-val b)))
    (cond
      ((or (eq? va 'nan) (eq? vb 'nan)) #f)
      ((and (symbol? va) (eq? va vb)) #f)
      ((eq? va 'neg-inf) #t)
      ((eq? vb 'pos-inf) #t)
      ((or (eq? va 'pos-inf) (eq? vb 'neg-inf)) #f)
      ((and (fixnum? va) (fixnum? vb)) (< va vb))
      (else (bignum<? (%ensure-bignum va) (%ensure-bignum vb))))))

(define (flo<= a b)
  (or (flo= a b) (flo< a b)))

(define (flo> a b)
  (flo< b a))

(define (flo>= a b)
  (or (flo= a b) (flo< b a)))

;; Mixed-exactness real & complex arithmetic with R7RS Inexactness Contagion
;; Note: %real-num+, %real-num-, and %real-num* serve as the LIR overflow
;; fallback targets (`ulisp_fn_num_plus`, `ulisp_fn_num_`, `ulisp_fn_num_star`),
;; so they MUST NOT invoke generic +/-/* directly on two fixnums.
(define (%real-num+ a b)
  (cond
    ((and (%exact-integer? a) (%exact-integer? b))
     (bignum-demote (bignum-add (%ensure-bignum a) (%ensure-bignum b))))
    ((or (inexact? a) (inexact? b)) (flo+ a b))
    (else (rat+ a b))))

(define %real-num-
  (case-lambda
    ((a)
     (cond
       ((%exact-integer? a)
        (bignum-demote (bignum-negate (%ensure-bignum a))))
       ((inexact? a) (flo- a))
       (else (rat- a))))
    ((a b)
     (cond
       ((and (%exact-integer? a) (%exact-integer? b))
        (bignum-demote (bignum-sub (%ensure-bignum a) (%ensure-bignum b))))
       ((or (inexact? a) (inexact? b)) (flo- a b))
       (else (rat- a b))))))

(define (%real-num* a b)
  (cond
    ((and (%exact-integer? a) (%exact-integer? b))
     (bignum-demote (bignum-mul (%ensure-bignum a) (%ensure-bignum b))))
    ((or (inexact? a) (inexact? b)) (flo* a b))
    (else (rat* a b))))

(define %real-num/
  (case-lambda
    ((a)
     (if (inexact? a) (flo/ a) (rat/ a)))
    ((a b)
     (if (or (inexact? a) (inexact? b))
         (flo/ a b)
         (rat/ a b)))))

(define (%real-num= a b)
  (cond
    ((and (fixnum? a) (fixnum? b)) (= a b))
    ((and (%exact-integer? a) (%exact-integer? b))
     (bignum=? (%ensure-bignum a) (%ensure-bignum b)))
    ((or (inexact? a) (inexact? b)) (flo= a b))
    ((or (ratnum? a) (ratnum? b))
     (and (%rational? a) (%rational? b) (rat= a b)))
    (else #f)))

;; ---------------------------------------------------------------------
;; §6.2.6 Complex Numbers ((scheme complex), Issue #714)
;;   make-rectangular, make-polar, real-part, imag-part, magnitude, angle
;; ---------------------------------------------------------------------

(define (make-rectangular x1 x2)
  (if (and (fixnum? x2) (= x2 0))
      x1
      (vector 'ulisp-complex-tag x1 x2)))

(define (real-part z)
  (cond
    ((compnum? z) (vector-ref z 1))
    ((%real? z) z)
    (else (error "real-part: expected complex number" z))))

(define (imag-part z)
  (cond
    ((compnum? z) (vector-ref z 2))
    ((%real? z) 0)
    (else (error "imag-part: expected complex number" z))))

(define (comp+ z1 z2)
  (make-rectangular (%real-num+ (real-part z1) (real-part z2))
                    (%real-num+ (imag-part z1) (imag-part z2))))

(define comp-
  (case-lambda
    ((z1)
     (make-rectangular (%real-num- (real-part z1))
                       (%real-num- (imag-part z1))))
    ((z1 z2)
     (make-rectangular (%real-num- (real-part z1) (real-part z2))
                       (%real-num- (imag-part z1) (imag-part z2))))))

(define (comp* z1 z2)
  (let ((a (real-part z1))
        (b (imag-part z1))
        (c (real-part z2))
        (d (imag-part z2)))
    (make-rectangular (%real-num- (%real-num* a c) (%real-num* b d))
                      (%real-num+ (%real-num* a d) (%real-num* b c)))))

(define comp/
  (case-lambda
    ((z1)
     (comp/ 1 z1))
    ((z1 z2)
     (let* ((a (real-part z1))
            (b (imag-part z1))
            (c (real-part z2))
            (d (imag-part z2))
            (denom (%real-num+ (%real-num* c c) (%real-num* d d))))
       (make-rectangular (%real-num/ (%real-num+ (%real-num* a c) (%real-num* b d)) denom)
                         (%real-num/ (%real-num- (%real-num* b c) (%real-num* a d)) denom))))))

(define (comp= z1 z2)
  (and (%real-num= (real-part z1) (real-part z2))
       (%real-num= (imag-part z1) (imag-part z2))))

(define (num+ a b)
  (if (or (compnum? a) (compnum? b))
      (comp+ a b)
      (%real-num+ a b)))

(define num-
  (case-lambda
    ((a)
     (if (compnum? a) (comp- a) (%real-num- a)))
    ((a b)
     (if (or (compnum? a) (compnum? b))
         (comp- a b)
         (%real-num- a b)))))

(define (num* a b)
  (if (or (compnum? a) (compnum? b))
      (comp* a b)
      (%real-num* a b)))

(define num/
  (case-lambda
    ((a)
     (if (compnum? a) (comp/ a) (%real-num/ a)))
    ((a b)
     (if (or (compnum? a) (compnum? b))
         (comp/ a b)
         (%real-num/ a b)))))

(define (num= a b)
  (if (or (compnum? a) (compnum? b))
      (comp= a b)
      (%real-num= a b)))

(define (num< a b)
  (cond
    ((and (fixnum? a) (fixnum? b)) (< a b))
    ((and (%exact-integer? a) (%exact-integer? b))
     (bignum<? (%ensure-bignum a) (%ensure-bignum b)))
    ((or (inexact? a) (inexact? b)) (flo< a b))
    (else (rat< a b))))

(define (num<= a b)
  (cond
    ((and (fixnum? a) (fixnum? b)) (<= a b))
    ((and (%exact-integer? a) (%exact-integer? b))
     (bignum<=? (%ensure-bignum a) (%ensure-bignum b)))
    ((or (inexact? a) (inexact? b)) (flo<= a b))
    (else (rat<= a b))))

(define (num> a b)
  (cond
    ((and (fixnum? a) (fixnum? b)) (> a b))
    ((and (%exact-integer? a) (%exact-integer? b))
     (bignum>? (%ensure-bignum a) (%ensure-bignum b)))
    ((or (inexact? a) (inexact? b)) (flo> a b))
    (else (rat> a b))))

(define (num>= a b)
  (cond
    ((and (fixnum? a) (fixnum? b)) (>= a b))
    ((and (%exact-integer? a) (%exact-integer? b))
     (bignum>=? (%ensure-bignum a) (%ensure-bignum b)))
    ((or (inexact? a) (inexact? b)) (flo>= a b))
    (else (rat>= a b))))

;; ---------------------------------------------------------------------
;; §6.2.6 Transcendental Functions & Square Root ((scheme inexact), Issue #713)
;;   Pure Scheme fixed-point micro-unit (10^6) algorithms:
;;   sqrt, exp, log, sin, cos, tan, asin, acos, atan
;; ---------------------------------------------------------------------

(define (%micro-isqrt n)
  (if (<= n 0)
      0
      (call-with-values
        (lambda () (exact-integer-sqrt n))
        (lambda (s r)
          (if (> r s) (+ s 1) s)))))

(define (sqrt z)
  (cond
    ((fixnum? z)
     (if (< z 0)
         (let ((im (sqrt (- 0 z))))
           (vector 'ulisp-complex-tag 0 im))
         (call-with-values
           (lambda () (exact-integer-sqrt z))
           (lambda (s r)
             (if (= r 0)
                 s
                 (make-flonum-micros (%micro-isqrt (* z 1000000000000))))))))
    ((ratnum? z)
     (let ((n (vector-ref z 1))
           (d (vector-ref z 2)))
       (if (< n 0)
           (vector 'ulisp-complex-tag 0 (sqrt (make-rational (- 0 n) d)))
           (call-with-values
             (lambda () (exact-integer-sqrt n))
             (lambda (sn rn)
               (call-with-values
                 (lambda () (exact-integer-sqrt d))
                 (lambda (sd rd)
                   (if (and (= rn 0) (= rd 0))
                       (make-rational sn sd)
                       (let ((v (round-quotient (* n 1000000) d)))
                         (make-flonum-micros (%micro-isqrt (* v 1000000))))))))))))
    ((flonum? z)
     (let ((v (vector-ref z 1)))
       (cond
         ((eq? v 'nan) +nan.0)
         ((eq? v 'pos-inf) +inf.0)
         ((eq? v 'neg-inf) (vector 'ulisp-complex-tag (make-flonum-micros 0) +inf.0))
         ((eq? v 'neg-zero) z)
         ((< v 0)
          (vector 'ulisp-complex-tag
                  (make-flonum-micros 0)
                  (make-flonum-micros (%micro-isqrt (* (- 0 v) 1000000)))))
         (else
          (make-flonum-micros (%micro-isqrt (* v 1000000)))))))
    ((compnum? z)
     (let* ((a (vector-ref z 1))
            (b (vector-ref z 2))
            (r (sqrt (%real-num+ (%real-num* a a) (%real-num* b b))))
            (re (sqrt (%real-num/ (%real-num+ r a) 2)))
            (im-mag (sqrt (%real-num/ (%real-num- r a) 2)))
            (im (if (num< b 0) (num- im-mag) im-mag)))
       (make-rectangular (inexact re) (inexact im))))
    (else
     (error "sqrt: expected number" z))))

(define *s12* 1000000000000)
(define *s12-sq* 1000000000000000000000000)
(define *ln2-12* 693147180560)
(define *pi-12* 3141592653590)
(define *half-pi-12* 1570796326795)
(define *quarter-pi-12* 785398163397)
(define *two-pi-12* 6283185307180)
(define *inv-sqrt2-12* 707106781187)
(define *sqrt2-12* 1414213562373)

(define (exp z)
  (let ((v (%to-flonum-val z)))
    (cond
      ((eq? v 'nan) +nan.0)
      ((eq? v 'pos-inf) +inf.0)
      ((eq? v 'neg-inf) (make-flonum-micros 0))
      ((= v 0) (if (exact? z) 1 (make-flonum-micros 1000000)))
      (else
       (let* ((v12 (* v 1000000))
              (k (round-quotient v12 *ln2-12*))
              (r (- v12 (* k *ln2-12*))))
         (cond
           ((> k 1024) +inf.0)
           ((< k -30) (make-flonum-micros 0))
           (else
            (let loop ((n 1) (t *s12*) (er *s12*))
              (if (<= n 14)
                  (let ((nt (round-quotient (* t r) (* n *s12*))))
                    (loop (+ n 1) nt (+ er nt)))
                  (let ((res12 (cond
                                 ((= k 0) er)
                                 ((> k 0) (* er (%int-expt 2 k)))
                                 (else (round-quotient er (%int-expt 2 (- 0 k)))))))
                    (make-flonum-micros (round-quotient res12 1000000))))))))))))

(define (%log-natural z)
  (let ((v (%to-flonum-val z)))
    (cond
      ((eq? v 'nan) +nan.0)
      ((eq? v 'pos-inf) +inf.0)
      ((eq? v 'neg-inf) +nan.0)
      ((= v 0) (error "log: undefined for zero" z))
      ((< v 0)
       (vector 'ulisp-complex-tag
               (%log-natural (make-flonum-micros (- 0 v)))
               (make-flonum-micros (round-quotient *pi-12* 1000000))))
      ((= v 1000000)
       (if (exact? z) 0 (make-flonum-micros 0)))
      (else
       (let loop ((m (* v 1000000)) (k 0))
         (cond
           ((< m *inv-sqrt2-12*)
            (loop (* m 2) (- k 1)))
           ((> m *sqrt2-12*)
            (loop (round-quotient m 2) (+ k 1)))
           (else
            (let* ((u (round-quotient (* (- m *s12*) *s12*) (+ m *s12*)))
                   (u2 (round-quotient (* u u) *s12*))
                   (u3 (round-quotient (* u u2) *s12*))
                   (u5 (round-quotient (* u3 u2) *s12*))
                   (u7 (round-quotient (* u5 u2) *s12*))
                   (u9 (round-quotient (* u7 u2) *s12*))
                   (u11 (round-quotient (* u9 u2) *s12*))
                   (u13 (round-quotient (* u11 u2) *s12*))
                   (u15 (round-quotient (* u13 u2) *s12*))
                   (ln-m (* 2 (+ u
                                 (+ (round-quotient u3 3)
                                    (+ (round-quotient u5 5)
                                       (+ (round-quotient u7 7)
                                          (+ (round-quotient u9 9)
                                             (+ (round-quotient u11 11)
                                                (+ (round-quotient u13 13)
                                                   (round-quotient u15 15))))))))))
                   (res12 (+ (* k *ln2-12*) ln-m)))
              (make-flonum-micros (round-quotient res12 1000000))))))))))

(define log
  (case-lambda
    ((z) (%log-natural z))
    ((z base)
     (let ((exact-pow
            (and (%integer? z)
                 (%integer? base)
                 (> base 1)
                 (>= z 1)
                 (let ((ez (exact z))
                       (eb (exact base)))
                   (let loop ((p 1) (k 0))
                     (cond
                       ((= p ez) (inexact k))
                       ((< p ez) (loop (* p eb) (+ k 1)))
                       (else #f)))))))
       (or exact-pow
           (flo/ (%log-natural z) (%log-natural base)))))))

(define (%sin-quarter-12 r)
  (let* ((r2 (round-quotient (* r r) *s12*))
         (t3 (round-quotient (* r r2) *s12*))
         (t5 (round-quotient (* t3 r2) *s12*))
         (t7 (round-quotient (* t5 r2) *s12*))
         (t9 (round-quotient (* t7 r2) *s12*))
         (t11 (round-quotient (* t9 r2) *s12*)))
    (- (+ (- (+ (- r (round-quotient t3 6))
                (round-quotient t5 120))
             (round-quotient t7 5040))
          (round-quotient t9 362880))
       (round-quotient t11 39916800))))

(define (%cos-quarter-12 r)
  (let* ((r2 (round-quotient (* r r) *s12*))
         (t4 (round-quotient (* r2 r2) *s12*))
         (t6 (round-quotient (* t4 r2) *s12*))
         (t8 (round-quotient (* t6 r2) *s12*))
         (t10 (round-quotient (* t8 r2) *s12*))
         (t12 (round-quotient (* t10 r2) *s12*)))
    (+ (- (+ (- (+ (- *s12* (round-quotient r2 2))
                   (round-quotient t4 24))
                (round-quotient t6 720))
             (round-quotient t8 40320))
          (round-quotient t10 3628800))
       (round-quotient t12 479001600))))

(define (%sin-half-pi-12 r)
  (cond
    ((< r 0) (- 0 (%sin-half-pi-12 (- 0 r))))
    ((> r *quarter-pi-12*) (%cos-quarter-12 (- *half-pi-12* r)))
    (else (%sin-quarter-12 r))))

(define (%cos-half-pi-12 r)
  (let ((ar (if (< r 0) (- 0 r) r)))
    (if (> ar *quarter-pi-12*)
        (%sin-quarter-12 (- *half-pi-12* ar))
        (%cos-quarter-12 ar))))

(define (%reduce-angle-12 v)
  (let* ((v12 (* v 1000000))
         (k (round-quotient v12 *two-pi-12*)))
    (- v12 (* k *two-pi-12*))))

(define (%sin-12 v)
  (let* ((r (%reduce-angle-12 v))
         (adj (cond
                ((> r *half-pi-12*) (- *pi-12* r))
                ((< r (- 0 *half-pi-12*)) (- (- 0 *pi-12*) r))
                (else r))))
    (%sin-half-pi-12 adj)))

(define (%cos-12 v)
  (let* ((r-raw (%reduce-angle-12 v))
         (r (if (< r-raw 0) (- 0 r-raw) r-raw)))
    (if (> r *half-pi-12*)
        (- 0 (%cos-half-pi-12 (- *pi-12* r)))
        (%cos-half-pi-12 r))))

(define (sin z)
  (let ((v (%to-flonum-val z)))
    (cond
      ((or (eq? v 'nan) (eq? v 'pos-inf) (eq? v 'neg-inf)) +nan.0)
      ((= v 0) (if (exact? z) 0 (if (%flonum-neg-zero? z) z (make-flonum-micros 0))))
      (else (make-flonum-micros (round-quotient (%sin-12 v) 1000000))))))

(define (cos z)
  (let ((v (%to-flonum-val z)))
    (cond
      ((or (eq? v 'nan) (eq? v 'pos-inf) (eq? v 'neg-inf)) +nan.0)
      ((= v 0) (if (exact? z) 1 (make-flonum-micros 1000000)))
      (else (make-flonum-micros (round-quotient (%cos-12 v) 1000000))))))

(define (tan z)
  (let ((v (%to-flonum-val z)))
    (cond
      ((or (eq? v 'nan) (eq? v 'pos-inf) (eq? v 'neg-inf)) +nan.0)
      ((= v 0) (if (exact? z) 0 (if (%flonum-neg-zero? z) z (make-flonum-micros 0))))
      (else
       (let ((s12 (%sin-12 v))
             (c12 (%cos-12 v)))
         (cond
           ((= c12 0) (if (>= s12 0) +inf.0 -inf.0))
           (else (make-flonum-micros (round-quotient (* s12 1000000) c12)))))))))

(define (%atan-unit-12 u)
  ;; u in [0, 10^12]; apply half-angle reduction twice so u2 <= 0.198912e12
  (let* ((s1 (%micro-isqrt (+ *s12-sq* (* u u))))
         (u1 (round-quotient (* u *s12*) (+ *s12* s1)))
         (s2 (%micro-isqrt (+ *s12-sq* (* u1 u1))))
         (u2 (round-quotient (* u1 *s12*) (+ *s12* s2)))
         (u2-sq (round-quotient (* u2 u2) *s12*))
         (u2-3 (round-quotient (* u2 u2-sq) *s12*))
         (u2-5 (round-quotient (* u2-3 u2-sq) *s12*))
         (u2-7 (round-quotient (* u2-5 u2-sq) *s12*))
         (u2-9 (round-quotient (* u2-7 u2-sq) *s12*))
         (u2-11 (round-quotient (* u2-9 u2-sq) *s12*))
         (at2 (+ (- u2 (round-quotient u2-3 3))
                 (- (round-quotient u2-5 5)
                    (- (round-quotient u2-7 7)
                       (- (round-quotient u2-9 9)
                          (round-quotient u2-11 11)))))))
    (* 4 at2)))

(define (%atan-12 v12)
  (cond
    ((= v12 0) 0)
    ((< v12 0) (- 0 (%atan-12 (- 0 v12))))
    ((= v12 *s12*) *quarter-pi-12*)
    ((> v12 *s12*)
     (- *half-pi-12* (%atan-unit-12 (round-quotient *s12-sq* v12))))
    (else
     (%atan-unit-12 v12))))

(define atan
  (case-lambda
    ((z)
     (let ((v (%to-flonum-val z)))
       (cond
         ((eq? v 'nan) +nan.0)
         ((eq? v 'pos-inf) (make-flonum-micros (round-quotient *half-pi-12* 1000000)))
         ((eq? v 'neg-inf) (make-flonum-micros (round-quotient (- 0 *half-pi-12*) 1000000)))
         ((and (= v 0) (exact? z)) 0)
         ((and (= v 0) (%flonum-neg-zero? z)) z)
         (else (make-flonum-micros (round-quotient (%atan-12 (* v 1000000)) 1000000))))))
    ((y x)
     (let ((vy (%to-flonum-val y))
           (vx (%to-flonum-val x)))
       (cond
         ((or (eq? vy 'nan) (eq? vx 'nan)) +nan.0)
         ((= vx 0)
          (cond
            ((> vy 0) (make-flonum-micros (round-quotient *half-pi-12* 1000000)))
            ((< vy 0) (make-flonum-micros (round-quotient (- 0 *half-pi-12*) 1000000)))
            ((%flonum-neg-zero? x)
             (if (%flonum-neg-zero? y)
                 (make-flonum-micros (round-quotient (- 0 *pi-12*) 1000000))
                 (make-flonum-micros (round-quotient *pi-12* 1000000))))
            ((%flonum-neg-zero? y) (make-flonum-micros 'neg-zero))
            (else (make-flonum-micros 0))))
         ((> vx 0)
          (if (and (= vy 0) (%flonum-neg-zero? y))
              (make-flonum-micros 'neg-zero)
              (make-flonum-micros
               (round-quotient (%atan-12 (round-quotient (* vy *s12*) vx)) 1000000))))
         ((= vy 0)
          (if (%flonum-neg-zero? y)
              (make-flonum-micros (round-quotient (- 0 *pi-12*) 1000000))
              (make-flonum-micros (round-quotient *pi-12* 1000000))))
         ((> vy 0)
          (make-flonum-micros
           (round-quotient (+ (%atan-12 (round-quotient (* vy *s12*) vx)) *pi-12*) 1000000)))
         (else
          (make-flonum-micros
           (round-quotient (- (%atan-12 (round-quotient (* vy *s12*) vx)) *pi-12*) 1000000))))))))

(define (asin z)
  (let ((v (%to-flonum-val z)))
    (cond
      ((eq? v 'nan) +nan.0)
      ((and (= v 0) (exact? z)) 0)
      ((and (= v 0) (%flonum-neg-zero? z)) z)
      ((or (> v 1000000) (< v -1000000)) +nan.0)
      (else
       (let* ((v12 (* v 1000000))
              (c12 (%micro-isqrt (- *s12-sq* (* v12 v12)))))
         (if (= c12 0)
             (make-flonum-micros (round-quotient (if (> v 0) *half-pi-12* (- 0 *half-pi-12*)) 1000000))
             (make-flonum-micros (round-quotient (%atan-12 (round-quotient (* v12 *s12*) c12)) 1000000))))))))

(define (acos z)
  (let ((v (%to-flonum-val z)))
    (cond
      ((eq? v 'nan) +nan.0)
      ((and (= v 1000000) (exact? z)) 0)
      ((or (> v 1000000) (< v -1000000)) +nan.0)
      (else
       (let* ((v12 (* v 1000000))
              (c12 (%micro-isqrt (- *s12-sq* (* v12 v12)))))
         (cond
           ((= v12 0) (make-flonum-micros (round-quotient *half-pi-12* 1000000)))
           ((> v12 0)
            (make-flonum-micros (round-quotient (%atan-12 (round-quotient (* c12 *s12*) v12)) 1000000)))
           (else
            (make-flonum-micros
             (round-quotient (+ (%atan-12 (round-quotient (* c12 *s12*) v12)) *pi-12*) 1000000)))))))))

;; §6.2.6 make-polar, magnitude, angle ((scheme complex), Issue #714)

(define (make-polar r theta)
  (cond
    ((and (fixnum? theta) (= theta 0)) r)
    ((and (fixnum? r) (= r 0)) 0)
    (else
     (make-rectangular (%real-num* r (cos theta))
                       (%real-num* r (sin theta))))))

(define (magnitude z)
  (cond
    ((fixnum? z) (if (< z 0) (- 0 z) z))
    ((bignum? z) (bignum-demote (bignum-abs z)))
    ((ratnum? z)
     (let ((n (vector-ref z 1))
           (d (vector-ref z 2)))
       (make-rational (if (< n 0) (- 0 n) n) d)))
    ((flonum? z)
     (let ((v (vector-ref z 1)))
       (cond
         ((eq? v 'nan) +nan.0)
         ((or (eq? v 'pos-inf) (eq? v 'neg-inf)) +inf.0)
         ((eq? v 'neg-zero) (make-flonum-micros 0))
         ((< v 0) (make-flonum-micros (- 0 v)))
         (else z))))
    ((compnum? z)
     (let ((re (vector-ref z 1))
           (im (vector-ref z 2)))
       (cond
         ((or (infinite? re) (infinite? im)) +inf.0)
         ((or (nan? re) (nan? im)) +nan.0)
         (else
          (sqrt (%real-num+ (%real-num* re re) (%real-num* im im)))))))
    (else
     (error "magnitude: expected complex number" z))))

(define (angle z)
  (let ((re (real-part z))
        (im (imag-part z)))
    (if (and (%real-num= re 0) (%real-num= im 0))
        (error "angle: undefined for zero" z)
        (atan im re))))
