;;; =======================================================================
;;; Unit Test Suite: ULisp Pass 05b (S-RTyper & Unboxing Lowering)
;;; Conforms to DSN-33 Architecture Specification & Issue #518
;;; =======================================================================




(test-begin "Pass 090 (S-RTyper Lowering)")

;; Test 1: Binary operators lowering on constants
(assert-equal "lower + constants" '(%raw-add 10 20) (rtyper-binop '+ 10 20 '()))
(assert-equal "lower - constants" '(%raw-sub 40 15) (rtyper-binop '- 40 15 '()))
(assert-equal "lower * constants" '(%raw-mul 6 7) (rtyper-binop '* 6 7 '()))

;; Test 2: Binary operators on raw variables
(assert-equal "lower + raw vars" '(%raw-add i sum) (rtyper-binop '+ 'i 'sum '(i sum)))
(assert-equal "lower - raw vars" '(%raw-sub n 1) (rtyper-binop '- 'n 1 '(n)))
(assert-equal "lower * raw vars" '(%raw-mul acc x) (rtyper-binop '* 'acc 'x '(acc x)))

;; Test 3: Preserve non-raw dynamic operations
(assert-equal "preserve dynamic +" '(+ a b) (rtyper-binop '+ 'a 'b '()))
(assert-equal "preserve dynamic -" '(- a b) (rtyper-binop '- 'a 'b '()))
(assert-equal "preserve dynamic *" '(* a b) (rtyper-binop '* 'a 'b '()))

;; Test 4: Boundary boxing
(assert-equal "box raw return variable" '(%box-fixnum res) (box-raw-exit 'res '(res) 'loop))
(assert-equal "leave recursive call unboxed" '(loop 1 2) (box-raw-exit '(loop 1 2) '(res) 'loop))
(assert-equal "leave constant unboxed" 42 (box-raw-exit 42 '(res) 'loop))

;; Test 5: End-to-end unboxed Fibonacci loop
(reset-type-annotations!)
(let* ((orig (desugar-all '(let loop ((i 0) (a 0) (b 1))
                            (if (< i 20)
                                (loop (+ i 1) b (+ a b))
                                a))))
       (anf (anf-all (cp0-optimize orig)))
       (ann (annotate-all anf))
       (typed (rtyper-all ann)))
  (assert-true "fib loop typed is pair" (pair? typed))
  ;; Check that %raw-add is present in the lowered loop
  (assert-true "fib loop uses %raw-add"
               (let rec ((e typed))
                 (cond
                   ((not (pair? e)) #f)
                   ((eq? (car e) '%raw-add) #t)
                   (else (or (rec (car e)) (rec (cdr e)))))))
  ;; Check that %box-fixnum is inserted at exit
  (assert-true "fib loop uses %box-fixnum at exit"
               (let rec ((e typed))
                 (cond
                   ((not (pair? e)) #f)
                   ((eq? (car e) '%box-fixnum) #t)
                   (else (or (rec (car e)) (rec (cdr e))))))))

;; Test 6: End-to-end Factorial loop
(reset-type-annotations!)
(let* ((orig (desugar-all '(let loop ((n 10) (acc 1))
                            (if (<= n 1)
                                acc
                                (loop (- n 1) (* acc n))))))
       (anf (anf-all (cp0-optimize orig)))
       (ann (annotate-all anf))
       (typed (rtyper-all ann)))
  (assert-true "fact loop typed is pair" (pair? typed))
  (assert-true "fact loop uses %raw-sub"
               (let rec ((e typed))
                 (cond
                   ((not (pair? e)) #f)
                   ((eq? (car e) '%raw-sub) #t)
                   (else (or (rec (car e)) (rec (cdr e)))))))
  (assert-true "fact loop uses %raw-mul"
               (let rec ((e typed))
                 (cond
                   ((not (pair? e)) #f)
                   ((eq? (car e) '%raw-mul) #t)
                   (else (or (rec (car e)) (rec (cdr e)))))))
  (assert-true "fact loop uses %box-fixnum at exit"
               (let rec ((e typed))
                 (cond
                   ((not (pair? e)) #f)
                   ((eq? (car e) '%box-fixnum) #t)
                   (else (or (rec (car e)) (rec (cdr e))))))))

;; Test 7: Flow-sensitive narrowing unboxing in conditional branches
(reset-type-annotations!)
(let* ((orig '(if (fixnum? x) (+ x 1) 0))
       (typed (rtyper-expr orig '())))
  (assert-true "narrowing unbox typed is pair" (pair? typed))
  (assert-true "narrowing inserts %unbox-fixnum for x"
               (let rec ((e typed))
                 (cond
                   ((not (pair? e)) #f)
                   ((and (eq? (car e) '%unbox-fixnum) (pair? (cdr e)) (eq? (cadr e) 'x)) #t)
                   (else (or (rec (car e)) (rec (cdr e)))))))
  (assert-true "narrowing lowers + to %raw-add"
               (let rec ((e typed))
                 (cond
                   ((not (pair? e)) #f)
                   ((eq? (car e) '%raw-add) #t)
                   (else (or (rec (car e)) (rec (cdr e)))))))
  (assert-true "narrowing wraps raw add result in %box-fixnum"
               (let rec ((e typed))
                 (cond
                   ((not (pair? e)) #f)
                   ((eq? (car e) '%box-fixnum) #t)
                   (else (or (rec (car e)) (rec (cdr e))))))))

;; Test 8: Path Splitting on join nodes (SELF Chambers & Ungar 1989)
(reset-type-annotations!)
(let* ((orig '(let ((v (if c 10 "str")))
                (if (fixnum? v)
                    (+ v 1)
                    (string-length v))))
       (typed (rtyper-expr orig '())))
  (assert-true "path-split typed is pair" (pair? typed))
  ;; Check that the outer node is now an `if` branching on `c`
  (assert-equal "path-split turns let-if into top if" 'if (car typed))
  ;; Check that the fixnum branch contains %raw-add 10 1
  (assert-true "path-split specialized path uses %raw-add"
               (let rec ((e (caddr typed)))
                 (cond
                   ((not (pair? e)) #f)
                   ((eq? (car e) '%raw-add) #t)
                   (else (or (rec (car e)) (rec (cdr e)))))))
  ;; Check that the redundant dynamic check (fixnum? v) was pruned from then branch
  (assert-true "path-split pruned (fixnum? v) from then path"
               (let rec ((e (caddr typed)))
                 (cond
                   ((not (pair? e)) #t)
                   ((eq? (car e) 'fixnum?) #f)
                   (else (and (rec (car e)) (rec (cdr e)))))))
  ;; Check that else branch calls string-length directly
  (assert-true "path-split specialized path uses string-length"
               (let rec ((e (cadddr typed)))
                 (cond
                   ((not (pair? e)) #f)
                   ((eq? (car e) 'string-length) #t)
                   (else (or (rec (car e)) (rec (cdr e))))))))

;; Test 9: Flonum Type Lattice & Nested f64 Unboxing Cancellation (Issue #975)
(reset-type-annotations!)
(assert-equal "abstract-eval-expr infers flonum for inexact literal"
              'flonum
              (abstract-eval-expr 1.5 '()))
(assert-equal "abstract-eval-prim infers flonum for fl+"
              'flonum
              (abstract-eval-prim 'fl+ '(flonum flonum)))
(assert-equal "abstract-eval-prim infers flonum for mixed + with flonum"
              'flonum
              (abstract-eval-prim '+ '(flonum fixnum)))

(let* ((nested-fl '(fl+ (fl* a b) c))
       (lowered (rtyper-expr nested-fl '())))
  (assert-equal "nested fl+/fl* cancels intermediate %box-flonum/%unbox-flonum"
                '(%box-flonum (%fadd (%fmul (%unbox-flonum a) (%unbox-flonum b)) (%unbox-flonum c)))
                lowered))

(let* ((prog '(%program ((define fl-dot (lambda (x y acc) (fl+ acc (fl* x y)))))
                        (fl-dot 1.5 2.0 0.5)))
       (res (rtyper-all prog)))
  (assert-true "pure flonum function registered in unboxed-flonum-functions"
               (unboxed-flonum-fn? 'fl-dot))
  (assert-true "lowered fl-dot contains %fadd and %fmul"
               (and (occurs-in? '%fadd res)
                    (occurs-in? '%fmul res))))

(test-end "Pass 090 (S-RTyper Lowering)")
