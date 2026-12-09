;;; =======================================================================
;;; E2E Functional & Security Test Suite for R7RS `define-macro` Loader
;;; Executed via ULISP_LOADER_TARGET=tests/test_r7rs_define_macro_loader.scm
;;;              ./bin/ulisp-{vm,jit,cng} -q tools/r7rs_define_macro_loader.scm
;;; =======================================================================

(define *dm-test-fails* 0)

(define (dm-check name cond-val)
  (if (not cond-val)
      (begin
        (set! *dm-test-fails* (+ *dm-test-fails* 1))
        (display "FAIL: ")
        (display name)
        (newline)
        (error "test_r7rs_define_macro_loader check failed" name))))

;; 1. Helper function defined prior to define-macro & identifier synthesis
(define (dm-sym-append a b)
  (string->symbol
    (string-append (if (symbol? a) (symbol->string a) a)
                   (if (symbol? b) (symbol->string b) b))))

(define-macro (dm-def-box-pair name)
  (let ((mk (dm-sym-append 'make- (symbol->string name)))
        (g1 (dm-sym-append name '-first))
        (g2 (dm-sym-append name '-second)))
    `(begin
       (define (,mk a b) (cons a b))
       (define (,g1 p) (car p))
       (define (,g2 p) (cdr p)))))

(dm-def-box-pair pairbox)
(let ((bx (make-pairbox 10 32)))
  (dm-check "identifier-synthesis-spliced-begin"
            (= 42 (+ (pairbox-first bx) (pairbox-second bx)))))

;; 2. Dotted rest arguments & nested expansion
(define-macro (dm-when test . body)
  `(if ,test (begin ,@body) #f))

(define-macro (dm-unless test . body)
  `(dm-when (not ,test) ,@body))

(let ((res 0))
  (dm-when #t (set! res (+ res 10)) (set! res (+ res 5)))
  (dm-unless #f (set! res (+ res 27)))
  (dm-check "dotted-rest-and-nested-macro" (= 42 res)))

;; 3. Non-shorthand (define-macro name expr)
(define-macro dm-swap-pair
  (lambda (p-expr)
    `(let ((__tmp ,p-expr))
       (cons (cdr __tmp) (car __tmp)))))
(dm-check "non-shorthand-define-macro"
          (equal? '(2 . 1) (dm-swap-pair (cons 1 2))))

;; 4. Macro generating another define + define-macro at top-level (begin splicing)
(define-macro (dm-gen-counter cname val)
  `(begin
     (define ,(dm-sym-append cname '-val) ,val)
     (define-macro (,cname) ',(dm-sym-append cname '-val))))

(dm-gen-counter my-magic 99)
(dm-check "macro-generating-define-macro" (= 99 (my-magic)))

;; 5. Protection of quote, quasiquote (nested & depth-0), and case datum lists
(dm-check "quote-protection"
          (equal? '(dm-when #t 1) '(dm-when #t 1)))

(dm-check "case-datum-protection"
          (eq? 'matched-datum
               (case 'dm-when
                 ((dm-when dm-unless) 'matched-datum)
                 (else 'wrong))))

(dm-check "quasiquote-depth-protection"
          (equal? '(dm-when 42 (quasiquote (dm-when #t (unquote (dm-when #t 7)))))
                  `(dm-when ,(dm-when #t 42) `(dm-when #t ,(dm-when #t 7)))))

;; 6. Local lexical shadowing protection (let / let* / lambda / named let / letrec)
(dm-check "let-shadowing-macro-name"
          (= 100
             (let ((dm-when (lambda (a b) (+ a b))))
               (dm-when 30 70))))

(dm-check "lambda-shadowing-macro-name"
          (= 55
             ((lambda (dm-unless) (dm-unless 50 5))
              (lambda (x y) (+ x y)))))

(dm-check "letstar-sequential-shadowing"
          (equal? '(15 25)
                  (let* ((a (dm-when #t 15))
                         (dm-when (lambda (x y) (+ x y)))
                         (b (dm-when 20 5)))
                    (list a b))))

;; 7. Interop with R7RS syntax-rules & cond-expand inside expanded code
(define-syntax dm-add1
  (syntax-rules ()
    ((_ e) (+ e 1))))
(dm-check "interop-syntax-rules-and-cond-expand"
          (= 12 (cond-expand
                  (ulisp (dm-when #t (dm-add1 11)))
                  (else 0))))

;; 8. Semantic protection for cond-expand, define-values, let-values, let*-values, guard, let-syntax
(define-macro (dm-feat-collide . xs) 42)
(dm-check "cond-expand-feature-req-protection"
          (eq? 'ok
               (cond-expand
                 ((library (dm-feat-collide foo)) 'bad)
                 ((and r7rs (not dm-feat-collide)) 'ok)
                 (else 'fail))))

(define-macro (dm-dv-collide x) ''bad)
(define-values (dm-dv-collide dm-dv-ok) (values 10 32))
(dm-check "define-values-formals-protection"
          (= 42 (+ dm-dv-collide dm-dv-ok)))

(dm-check "let-values-shadowing"
          (= 42
             (let-values (((dm-when y) (values (lambda (a b) (+ a b)) 5)))
               (dm-when 37 y))))

(dm-check "letstar-values-sequential-shadowing"
          (= 42
             (let*-values (((a) (dm-when #t 12))
                           ((dm-when) (values (lambda (x) (* x 2))))
                           ((b) (dm-when 15)))
               (+ a b))))

(dm-check "guard-exception-var-shadowing"
          (= 42
             (guard (dm-when
                      ((procedure? dm-when) (dm-when 40 2))
                      (else 0))
               (raise (lambda (a b) (+ a b))))))

(dm-check "let-syntax-shadowing"
          (= 42
             (let-syntax ((dm-when (syntax-rules () ((_ x) (+ x 1)))))
               (dm-when 41))))

(if (= *dm-test-fails* 0)
    'PASS
    'FAIL)
