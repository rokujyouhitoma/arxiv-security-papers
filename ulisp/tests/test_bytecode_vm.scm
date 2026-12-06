;;; =======================================================================
;;; E2E Functional & Security Test Suite for bin/ulisp-vm (#1014)
;;; Executed directly by ./bin/ulisp-vm -q tests/test_bytecode_vm.scm
;;; =======================================================================

(define (assert-eqv name expected actual)
  (if (not (equal? expected actual))
      (error "test_bytecode_vm assertion failed" (list name expected actual))))

;; 1. Arithmetic & Let / Let* / Letrec / Shadowing
(assert-eqv 'arith-let 60
  (let ((x 10) (y 20))
    (let ((x (+ x 5)))
      (+ (* x 2) (+ y 10)))))

(assert-eqv 'letrec-mutual #t
  (letrec ((even? (lambda (n) (if (= n 0) #t (odd? (- n 1)))))
           (odd?  (lambda (n) (if (= n 0) #f (even? (- n 1))))))
    (even? 200)))

;; 2. Recursive & Named-Let Tail Recursion (O(1) call stack)
(define (fact n)
  (if (<= n 1) 1 (* n (fact (- n 1)))))
(assert-eqv 'fact-12 479001600 (fact 12))

(define (fib n)
  (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2)))))
(assert-eqv 'fib-15 610 (fib 15))

(assert-eqv 'tail-20k 199990000
  (let loop ((i 0) (acc 0))
    (if (< i 20000)
        (loop (+ i 1) (+ acc i))
        acc)))

;; 3. Closures & Mutation & Closure-in-Loop Isolation
(let ((fs '()))
  (let loop ((i 0))
    (if (< i 4)
        (begin
          (set! fs (cons (lambda () i) fs))
          (loop (+ i 1)))))
  (assert-eqv 'closure-in-loop '(3 2 1 0) (map (lambda (f) (f)) fs)))

;; 4. Variadic / Dotted Formals & case-lambda
(define f-var
  (lambda (a b . rest) (list a b rest)))
(assert-eqv 'dotted-formals '(1 2 (3 4)) (f-var 1 2 3 4))

(define f-cl
  (case-lambda
    ((x) (* x x))
    ((x y) (+ x y))))
(assert-eqv 'case-lambda-1 25 (f-cl 5))
(assert-eqv 'case-lambda-2 9 (f-cl 4 5))

;; 5. Quasiquote, Cond (=>), Case, Do, Guard, Call/CC
(let ((xs '(2 3)))
  (assert-eqv 'quasiquote '(1 2 3 4) `(1 ,@xs 4)))

(assert-eqv 'cond-arrow 10
  (cond ((assq 'b '((a . 5) (b . 10))) => cdr)
        (else 0)))

(assert-eqv 'do-loop 45
  (do ((i 0 (+ i 1))
       (s 0 (+ s i)))
      ((= i 10) s)))

(assert-eqv 'guard-exn 'caught-42
  (guard (e ((eq? e 'boom) 'caught-42) (else 'other))
    (raise 'boom)))

(assert-eqv 'callcc-escape 78
  (+ 1 (call/cc (lambda (k) (+ 10 (k 77))))))

;; 6. Multiple values, Record type, Syntax-rules
(call-with-values
  (lambda () (values 3 4))
  (lambda (a b) (assert-eqv 'values-7 7 (+ a b))))

(define-record-type <pt>
  (make-pt x y)
  pt?
  (x pt-x)
  (y pt-y pt-set-y!))
(let ((p (make-pt 10 20)))
  (pt-set-y! p 99)
  (assert-eqv 'record-type '(#t 10 99) (list (pt? p) (pt-x p) (pt-y p))))

(define-syntax my-when
  (syntax-rules ()
    ((my-when test body ...)
     (if test (begin body ...)))))
(let ((res 0))
  (my-when #t (set! res 123))
  (assert-eqv 'syntax-rules 123 res))

;; 7. Mixed Escaping / Non-Escaping Frames & Deep Recursion (#1030)
(assert-eqv 'fib-20 6765 (fib 20))

(assert-eqv 'tail-100k 4999950000
  (let loop ((i 0) (acc 0))
    (if (< i 100000)
        (loop (+ i 1) (+ acc i))
        acc)))

(define (make-adder k)
  (let ((double (lambda (x) (+ x x))))
    (lambda (y) (+ k (double y)))))
(assert-eqv 'mixed-escape-non-escape 21 ((make-adder 5) 8))

(let ((mk-nested
       (lambda (base)
         (letrec ((step (lambda (n acc)
                          (if (<= n 0) acc (step (- n 1) (+ acc base n))))))
           (step 5 0)))))
  (assert-eqv 'nested-non-escaping-callee 115 (mk-nested 20)))

'PASS
