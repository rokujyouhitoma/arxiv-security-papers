;;; =======================================================================
;;; ULisp Native AOT Contract Verification & 0-Byte Theorem Erasure Test
;;; Compiled directly by native bin/ulisp-boot with --verify-proofs --proof-stats
;;; Covers Issue #994 DoD
;;; =======================================================================

(define (add-zero x) (+ x 0))

(define/total (sum-total n acc) :measure n
  (if (<= n 0)
      acc
      (sum-total (- n 1) (+ acc n))))

(define/total (vec-fill-iota! v i) :measure (- (vector-length v) i)
  (if (or (< i 0) (>= i (vector-length v)))
      v
      (begin
        (vector-set!/checked v i (+ i 1))
        (vec-fill-iota! v (+ i 1)))))

(define/total (vec-sum-total v i acc) :measure (- (vector-length v) i)
  (if (or (< i 0) (>= i (vector-length v)))
      acc
      (vec-sum-total v (+ i 1) (+ acc (vector-ref/checked v i)))))

(define/total (str-sum-bytes s i acc) :measure (- (string-length s) i)
  (if (or (< i 0) (>= i (string-length s)))
      acc
      (str-sum-bytes s (+ i 1) (+ acc (char->integer (string-ref/checked s i))))))

(define/total (list-len-total xs)
  (if (null? xs)
      0
      (+ 1 (list-len-total (cdr xs)))))

(define-theorem thm_sum_add_zero
  (forall (x) (= (add-zero x) x))
  :proof ((unfold add-zero) simp-arithmetic))

(define-theorem thm_abs_nonneg
  (forall (x) (>= (if (< x 0) (- 0 x) x) 0))
  :proof (split-if simp-arithmetic simp-arithmetic))

(define-theorem thm_list_append_len
  (forall ((xs list?) (ys list?))
    (= (length (append xs ys)) (+ (length xs) (length ys))))
  :proof ((induct-list xs) simp-arithmetic rewrite simp-arithmetic))

(define-theorem thm_arith_id
  (forall (a b) (= (+ (- a b) b) a))
  :proof (simp-arithmetic))

(define (unproved-oob-ref v idx)
  (guard (ex (else ex))
    (vector-ref/checked v idx)))

(let* ((v (make-vector 5 0))
       (_ (vec-fill-iota! v 0))
       (vsum (vec-sum-total v 0 0))
       (csum (str-sum-bytes "ABC" 0 0))
       (llen (list-len-total '(10 20 30 40)))
       (tot (sum-total 10 0))
       (oob (unproved-oob-ref v 9)))
  (if (and (= vsum 15)
           (= csum 198)
           (= llen 4)
           (= tot 55)
           (eq? oob 'bounds-error))
      (begin
        (display "PROOF_CONTRACTS_OK")
        (newline))
      (begin
        (display "PROOF_CONTRACTS_FAIL")
        (newline)
        (exit 1))))
