;;; =======================================================================
;;; Regression Test Suite: Issue #1064 Pure-AOT R7RS Compiler Conformance
;;; Executed via: ./bin/ulisp-cng --pure-aot -q tests/test_r7rs_aot_regressions.scm
;;; =======================================================================

(define *aot-fail-count* 0)

(define (aot-check name cond-val)
  (if (not cond-val)
      (begin
        (set! *aot-fail-count* (+ *aot-fail-count* 1))
        (display "FAIL: ")
        (display name)
        (newline))))

;; 1. MIR SSA GVN memory aliasing across branches & set-car! boxed vector growth
(aot-check "gvn set-car! cross-branch vec-box growth"
           (equal? 99
                   (let ((vec-box (list (vector 1 2))))
                     (if (= 1 1)
                         (let ((old-v (car vec-box))
                               (new-v (make-vector 4 0)))
                           (vector-set! new-v 0 (vector-ref old-v 0))
                           (vector-set! new-v 3 99)
                           (set-car! vec-box new-v)
                           #t)
                         #f)
                     (vector-ref (car vec-box) 3))))

(aot-check "gvn set-cdr! loop merge epoch"
           (equal? 6
                   (let ((cell (cons 0 0)))
                     (let loop ((i 1))
                       (if (<= i 3)
                           (begin
                             (set-cdr! cell (+ (cdr cell) i))
                             (loop (+ i 1)))
                           (cdr cell))))))

;; 2. Cross-slab .bss .quad allocation & host heap continuity across closures
(define (make-aot-adder k)
  (lambda (x) (+ x k)))
(define aot-add-10 (make-aot-adder 10))
(define aot-add-20 (make-aot-adder 20))
(aot-check "cross-slab closure invocation"
           (= 42 (+ (aot-add-10 2) (aot-add-20 10))))

;; 3. Numbers: exact /, zero?, inexact?, flonum predicates & precision
(aot-check "exact rational division" (equal? 3/2 (/ 6 4)))
(aot-check "zero? fixnum" (and (zero? 0) (not (zero? 1))))
(aot-check "zero? flonum & compnum"
           (and (zero? 0.0) (zero? -0.0) (zero? 0+0i) (not (zero? 0.5))))
(aot-check "inexact? vs exact?"
           (and (not (inexact? 1)) (inexact? 1.0) (not (positive? 0.0)) (rational? 3.0)))

;; 4. Local set! boxing & top-level set! mutation
(define aot-top-counter 100)
(set! aot-top-counter (+ aot-top-counter 23))
(aot-check "top-level set! mutation" (= 123 aot-top-counter))
(aot-check "local set! boxing in closures"
           (equal? '(1 2 3)
                   (let ((n 0))
                     (let ((inc (lambda () (set! n (+ n 1)) n)))
                       (let ((a (inc)) (b (inc)) (c (inc)))
                         (list a b c))))))

;; 5. UTF-8 multi-byte string indexing (2-byte / 4-byte) and bytevector slice / zero-byte conversions
(let ((u (read (open-input-string "\"a\\x03BB;b\"")))
      (e (read (open-input-string "\"\\x1F700;\""))))
  (aot-check "utf8 string-length" (= 3 (string-length u)))
  (aot-check "utf8 string-ref" (= #x03BB (char->integer (string-ref u 1))))
  (aot-check "utf8 4-byte codepoint"
             (and (= 1 (string-length e))
                  (= #x1F700 (char->integer (string-ref e 0))))))
(aot-check "bytevector zero bytes"
           (equal? #u8(97 0 98) (bytevector 97 0 98)))
(aot-check "utf8->string with start/end"
           (equal? "bc" (utf8->string #u8(97 98 99 100) 1 3)))
(aot-check "string->utf8 with start/end"
           (equal? #u8(98 99) (string->utf8 "abcd" 1 3)))

;; 6. Bare vector literal with nested datum list
(aot-check "bare nested vector literal"
           (equal? '#(0 (2 2 2 2) "Anna") #(0 (2 2 2 2) "Anna")))

;; 7. Multi-arg mapping & 3-arg member/assoc
(aot-check "multi-arg map"
           (equal? '(5 7 9) (map + '(1 2 3) '(4 5 6))))
(aot-check "multi-arg vector-map"
           (equal? '#(10 20) (vector-map * #(2 4) #(5 5))))
(aot-check "multi-arg string-map"
           (equal? "ACE" (string-map (lambda (c1 c2) c1) "ACE" "bdf")))
(aot-check "3-arg assoc with custom ="
           (equal? '(2 4) (assoc 2.0 '((1 1) (2 4) (3 9)) =)))
(aot-check "3-arg member with custom ="
           (equal? '(2 3) (member 2.0 '(1 2 3) =)))

;; 8. Exceptions & file-error?
(aot-check "raise-continuable with-exception-handler"
           (= 65
              (with-exception-handler
                (lambda (con) (+ con 23))
                (lambda () (raise-continuable 42)))))
(aot-check "file-error? on missing input file"
           (guard (ex ((file-error? ex) #t) (else #f))
             (open-input-file "/nonexistent/ulisp_aot_missing_file.txt")
             #f))

;; 9. R7RS hygienic macros & syntax-rules edge cases
(aot-check "let-syntax when with shadowed if"
           (eq? 'now
                (let-syntax ((when (syntax-rules ()
                                     ((when test stmt1 stmt2 ...)
                                      (if test (begin stmt1 stmt2 ...))))))
                  (let ((if #t))
                    (when if (set! if 'now))
                    if))))

(aot-check "let-syntax lexical capture hygiene"
           (eq? 'outer
                (let ((x 'outer))
                  (let-syntax ((m (syntax-rules () ((m) x))))
                    (let ((x 'inner))
                      (m))))))

(aot-check "letrec-syntax my-or shadowing let & if"
           (= 7
              (letrec-syntax ((my-or (syntax-rules ()
                                       ((my-or) #f)
                                       ((my-or e) e)
                                       ((my-or e1 e2 ...)
                                        (let ((temp e1))
                                          (if temp temp (my-or e2 ...)))))))
                (let ((x #f) (y 7) (temp 8) (let odd?) (if even?))
                  (my-or x (let temp) (if y) y)))))

(define-syntax aot-custom-dots
  (syntax-rules dots ()
    ((_ e dots) (+ e dots))))
(aot-check "custom ellipsis in syntax-rules" (= 10 (aot-custom-dots 1 2 3 4)))

(define-syntax aot-part-2x
  (syntax-rules ()
    ((_ (a b (m n) ... x y . rest))
     (vector (list a b) (list m ...) (list n ...) (list x y) (cons "rest:" 'rest)))
    ((_ . rest) 'error)))
(aot-check "improper list ellipsis middle pattern"
           (equal? '#((1 2) (3 5) (4 6) (7 8) ("rest:" . "tail"))
                   (aot-part-2x (1 2 (3 4) (5 6) 7 8 . "tail"))))

(define-syntax aot-count-underscore-lit
  (syntax-rules (_)
    ((_) 0)
    ((_ _) 1)
    ((_ _ _) 2)
    ((x . y) 'fail)))
(aot-check "_ in syntax-rules literals"
           (equal? '(2 0 fail)
                   (list (aot-count-underscore-lit _ _)
                         (aot-count-underscore-lit)
                         (aot-count-underscore-lit a b))))

(aot-check "shadowed => in cond"
           (eq? 'ok (let ((=> #f)) (cond (#t => 'ok)))))

(aot-check "internal define-syntax in let body"
           (equal? '(2 1)
                   (let ((x 1) (y 2))
                     (define-syntax swap!
                       (syntax-rules ()
                         ((swap! a b)
                          (let ((tmp a))
                            (set! a b)
                            (set! b tmp)))))
                     (swap! x y)
                     (list x y))))

(define-syntax aot-jabberwocky
  (syntax-rules ()
    ((_ hatter)
     (begin
       (define aot-march-hare 42)
       (define-syntax hatter
         (syntax-rules ()
           ((_) aot-march-hare)))))))
(aot-jabberwocky aot-mad-hatter)
(aot-check "jabberwocky macro-generated define + define-syntax"
           (= 42 (aot-mad-hatter)))

;; 10. #1065: R7RS cond-expand pure-AOT parity checks
(aot-check "#1065 cond-expand basic & boolean reqs"
           (eq? 'ok
                (cond-expand
                  ((and r7rs ulisp exact-closed (not nonexistent) (or bad ulisp)) 'ok)
                  (else 'fail))))
(aot-check "#1065 cond-expand library clause"
           (equal? '(#t #f)
                   (list (cond-expand ((library (scheme base)) #t) (else #f))
                         (cond-expand ((library (nonexistent scheme lib)) #t) (else #f)))))
(aot-check "#1065 cond-expand nested with internal define"
           (= 42
              (let ()
                (cond-expand
                  (ulisp (define a 19) (define b 23) (+ a b))
                  (else 0)))))

(if (= *aot-fail-count* 0)
    'PASS
    'FAIL)
