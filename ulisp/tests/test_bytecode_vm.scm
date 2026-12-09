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

;; 8. R7RS §4.2.1 cond-expand (#1065)
(assert-eqv 'cond-expand-basic 'yes
  (cond-expand
    (ulisp 'yes)
    (else 'no)))

(assert-eqv 'cond-expand-else 'fallback
  (cond-expand
    (no-such-scheme-feature 'bad)
    (else 'fallback)))

(assert-eqv 'cond-expand-boolean-logic #t
  (cond-expand
    ((and r7rs exact-closed little-endian (not no-such-feature) (or nope ulisp))
     (cond-expand
       ((and) (not (cond-expand ((or) #t) (else #f))))))
    (else #f)))

(assert-eqv 'cond-expand-library '(#t #f)
  (list
    (cond-expand ((library (scheme base)) #t) (else #f))
    (cond-expand ((library (no such r7rs lib)) #t) (else #f))))

(assert-eqv 'cond-expand-nested-define 45
  (let ()
    (cond-expand
      (r7rs
       (define ce-a 15)
       (cond-expand
         (ulisp (define ce-b 30) (+ ce-a ce-b))
         (else 0)))
      (else -1))))

(cond-expand
  (ulisp (define vm-cond-expand-top 77))
  (else (define vm-cond-expand-top 0)))
(assert-eqv 'cond-expand-top-define 77 vm-cond-expand-top)

(assert-eqv 'cond-expand-empty-body #t
  (begin
    (cond-expand (ulisp))
    #t))

(assert-eqv 'cond-expand-via-eval 'eval-ok
  (eval '(cond-expand
           ((and r7rs ulisp (library (scheme base)))
            (define eval-ce-x 20)
            (if (= (+ eval-ce-x 1) 21) 'eval-ok 'eval-bad))
           (else 'eval-fail))
        (interaction-environment)))

;; CWE-400 depth limit (> 64) & fail-closed validation on malformed/unmatched cond-expand
(let loop ((n 0) (req 'ulisp))
  (if (= n 70)
      (assert-eqv 'cond-expand-cwe400-depth 'caught-depth
        (guard (ex (else 'caught-depth))
          (eval (list 'cond-expand (list req ''bad) '(else 'ok))
                (interaction-environment))))
      (loop (+ n 1) (list 'not req))))

(assert-eqv 'cond-expand-unmatched-error 'caught-unmatched
  (guard (ex (else 'caught-unmatched))
    (eval '(cond-expand (nonexistent-feature-xyz 'bad))
          (interaction-environment))))

(assert-eqv 'cond-expand-malformed-lib-error 'caught-malformed
  (guard (ex (else 'caught-malformed))
    (eval '(cond-expand ((library) 'bad) (else 'ok))
          (interaction-environment))))

(eval '(cond-expand
         (ulisp
          (define eval-ce-top-a 11)
          (define eval-ce-top-b 22))
         (else (define eval-ce-top-a 0) (define eval-ce-top-b 0)))
      (interaction-environment))
(assert-eqv 'cond-expand-via-eval-top-defines 33
  (eval '(+ eval-ce-top-a eval-ce-top-b) (interaction-environment)))

(assert-eqv 'cond-expand-else-not-last-error 'caught-else-pos
  (guard (ex (else 'caught-else-pos))
    (eval '(cond-expand (else 'bad) (ulisp 'ok))
          (interaction-environment))))

(assert-eqv 'cond-expand-malformed-not-error 'caught-not-arity
  (guard (ex (else 'caught-not-arity))
    (eval '(cond-expand ((not r7rs ulisp) 'bad) (else 'ok))
          (interaction-environment))))

;; Lexical slot reclamation & closure-preservation tests (Issue #1076)
(define (vm-slot-reclaim-chain n)
  (let ((acc 0))
    (let ((a1 (+ n 1))) (set! acc (+ acc a1)))
    (let ((a2 (+ n 2))) (set! acc (+ acc a2)))
    (let ((a3 (+ n 3))) (set! acc (+ acc a3)))
    (let ((a4 (+ n 4))) (set! acc (+ acc a4)))
    (let ((a5 (+ n 5))) (set! acc (+ acc a5)))
    (let* ((b1 (+ n 6)) (b2 (+ b1 1))) (set! acc (+ acc (+ b1 b2))))
    (let* ((b3 (+ n 7)) (b4 (+ b3 1))) (set! acc (+ acc (+ b3 b4))))
    (let* ((b5 (+ n 8)) (b6 (+ b5 1))) (set! acc (+ acc (+ b5 b6))))
    (let ((a9 (+ n 9))) (set! acc (+ acc a9)))
    (let ((a10 (+ n 10))) (set! acc (+ acc a10)))
    (let ((a11 (+ n 11))) (set! acc (+ acc a11)))
    (let ((a12 (+ n 12))) (set! acc (+ acc a12)))
    (let ((a13 (+ n 13))) (set! acc (+ acc a13)))
    (let ((a14 (+ n 14))) (set! acc (+ acc a14)))
    (let ((a15 (+ n 15))) (set! acc (+ acc a15)))
    (let ((a16 (+ n 16))) (set! acc (+ acc a16)))
    (let ((a17 (+ n 17))) (set! acc (+ acc a17)))
    (let ((a18 (+ n 18))) (set! acc (+ acc a18)))
    (let ((a19 (+ n 19))) (set! acc (+ acc a19)))
    (let ((a20 (+ n 20))) (set! acc (+ acc a20)))
    (if (<= n 0)
        acc
        (+ acc (vm-slot-reclaim-chain (- n 1))))))

(assert-eqv 'vm-slot-reclaim-chain-5 1749 (vm-slot-reclaim-chain 5))

(assert-eqv 'vm-slot-reclaim-closure-in-init 109
  (let ((f (let ((x 10)) (lambda () x))))
    (let ((y 99))
      (+ (f) y))))

(assert-eqv 'vm-slot-reclaim-closure-in-body 109
  (let ((f #f))
    (let ((x 10))
      (set! f (lambda () x)))
    (let ((y 99))
      (+ (f) y))))

;; Compiler-hot superinstructions (Opcodes 32..55, Issue #1079)
(assert-eqv 'super-list-empty '() (list))
(assert-eqv 'super-list-5 '(1 2 3 4 5) (list 1 2 3 4 5))
(assert-eqv 'super-cxr
  '(2 (3 4) 1 9 3 4)
  (let ((tree (list (list 1 2) 2 3 4)))
    (list (cadr tree) (cddr tree) (caar tree) (cdar (list (cons 'a 9))) (caddr tree) (cadddr tree))))
(assert-eqv 'super-type-preds
  '(#t #f #t #t #t #f)
  (list (symbol? 'abc) (symbol? "abc") (string? "abc") (vector? '#(1 2)) (integer? 42) (integer? 3.5)))
(assert-eqv 'super-memq-assq
  '((b c) (y . 2) #f)
  (list (memq 'b '(a b c)) (assq 'y '((x . 1) (y . 2))) (assq 'z '((x . 1)))))
(assert-eqv 'super-vector-ops
  '#(10 99 30)
  (let ((v (vector 10 20 30)))
    (if (= (vector-ref v 1) 20)
        (vector-set! v 1 99))
    v))
(assert-eqv 'super-set-cxr
  '(100 . 200)
  (let ((p (cons 1 2)))
    (set-car! p 100)
    (set-cdr! p 200)
    p))
(assert-eqv 'super-list-ref 'c (list-ref '(a b c d) 2))
(assert-eqv 'super-string-eq '(#t #f #t) (list (string=? "foo" "foo") (string=? "foo" "bar") (string=? "a" "a" "a")))
(assert-eqv 'super-equal-basic '(#t #f) (list (equal? '(1 (2 3) #(4)) '(1 (2 3) #(4))) (equal? '(1 2) '(1 3))))
(assert-eqv 'super-equal-nested '(#t #f #t)
  (list (equal? (list 1 "ab" '#(2 3) #u8(4 5)) (list 1 "ab" '#(2 3) #u8(4 5)))
        (equal? '(1 . 2) '(1 . 3))
        (equal? 3.0 3.0)))
(assert-eqv 'super-str-append '("" "a" "ab" "abc")
  (list (string-append) (string-append "a") (string-append "a" "b") (string-append "a" "b" "c")))
(assert-eqv 'super-len-rev-append
  '(4 (4 3 2 1) (1 2 . 3) (1 2 3 4 5))
  (list (length '(a b c d))
        (reverse '(1 2 3 4))
        (append '(1 2) 3)
        (append '(1 2) '(3 4) '(5))))

;; Opcodes 56..63 & compiler loop/inlining optimizations (#1079)
(assert-eqv 'super-bitwise-vec-math
  (list 2 7 4 '(2 . b) '(3 4) 3 2 -1 1 15)
  (list (bitwise-and 6 3)
        (bitwise-ior 5 3)
        (vector-length '#(a b c d))
        (assv 2 '((1 . a) (2 . b) (3 . c)))
        (memv 3 '(1 2 3 4))
        (quotient 17 5)
        (modulo 17 5)
        (bitwise-and)
        (bitwise-and 1)
        (bitwise-ior 1 2 4 8)))

(define (vm-nested-loop-test n)
  (let outer ((i 0) (acc 0))
    (if (= i n)
        acc
        (let ((inner-sum
               (let inner ((j 0) (s 0))
                 (if (= j 4)
                     s
                     (inner (+ j 1) (+ s j))))))
          (let step ((k 0) (tot (+ acc inner-sum)))
            (if (= k 2)
                (outer (+ i 1) tot)
                (step (+ k 1) (+ tot 1))))))))

(assert-eqv 'nested-direct-loop 40 (vm-nested-loop-test 5))

(define (vm-cond-arrow-loop xs)
  (let loop ((cur xs) (acc 0))
    (cond
      ((null? cur) acc)
      ((assq (car cur) '((a . 10) (b . 20) (c . 30)))
       => (lambda (hit) (loop (cdr cur) (+ acc (cdr hit)))))
      (else (loop (cdr cur) acc)))))

(assert-eqv 'cond-arrow-in-loop 40 (vm-cond-arrow-loop '(a z b a)))

(assert-eqv 'for-each-map-inline-and-capture
  (list 15 '(2 4 6) '(10 20 30))
  (let ((acc 0))
    (for-each (lambda (x) (set! acc (+ acc x))) '(1 2 3 4 5))
    (let ((doubled (map (lambda (x) (* x 2)) '(1 2 3)))
          (fns (map (lambda (x) (lambda () x)) '(10 20 30))))
      (list acc doubled (list ((car fns)) ((cadr fns)) ((caddr fns)))))))

(assert-eqv 'case-variants-and-beta-lambda
  '(single pair4 memq-hit memv-hit arrow-hit 42)
  (list (case 'x ((x) 'single) (else 'miss))
        (case 'b ((a b) 'pair4) (else 'miss))
        (case 'd ((a b c d e) 'memq-hit) (else 'miss))
        (case #\b ((#\a #\b #\c #\d) 'memv-hit) (else 'miss))
        (case 'k ((j k) => (lambda (v) 'arrow-hit)) (else 'miss))
        ((lambda (a b) (+ a b)) 10 32)))

'PASS
