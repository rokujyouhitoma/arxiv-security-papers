;;; =======================================================================
;;; Regression Test Suite: Issue #1063 R7RS Interpreter Conformance Fixes
;;; Covers: ulisp-jit, ulisp-jit --no-jit, ulisp-cng, ulisp-vm (all 4 modes)
;;;   - #67   make-parameter / parameterize (with 1 & 2 args, nested)
;;;   - #495  char-numeric? Unicode Nd (#\x0E50) unshadowed
;;;   - #716  (equal? (bytevector-append #u8()) #u8()) symmetry
;;;   - #840  write vs write-shared cycle-only datum labels (DAG vs cyclic)
;;;   - #298-#344 exp, log, tan, atan (incl. -0.0), angle accuracy
;;;   - #911  UTF-8 "\x03BB;" string-length & string-ref codepoint indexing
;;;   - #732  procedure? on closures
;;;   - #59   lazy stream-filter with delay-force
;;;   - #751  circular list for-each + >64-opcode VM bytecode growth
;;;   - #759  dynamic-wind + call/cc re-entry
;;; =======================================================================

(define *reg-fail-count* 0)

(define (reg-check name cond-val)
  (if (not cond-val)
      (begin
        (set! *reg-fail-count* (+ *reg-fail-count* 1))
        (display "FAIL: ")
        (display name)
        (newline)
        (error "Issue #1063 regression check failed" name))))

;; 1. #67: make-parameter 1-arg / 2-arg converter + parameterize
(define reg-radix
  (make-parameter
   10
   (lambda (x)
     (if (and (integer? x) (<= 2 x 16))
         x
         (error "invalid radix" x)))))
(define (reg-fmt n) (number->string n (reg-radix)))
(reg-check "#67 baseline parameter" (equal? "12" (reg-fmt 12)))
(reg-check "#67 parameterize radix=2"
           (equal? "1100" (parameterize ((reg-radix 2)) (reg-fmt 12))))
(reg-check "#67 parameterize restored" (equal? "12" (reg-fmt 12)))

;; 2. #495: Unicode char-numeric?
(reg-check "#495 char-numeric? #\\x0E50" (char-numeric? #\x0E50))
(reg-check "#495 char-numeric? #\\9" (char-numeric? #\9))
(reg-check "#495 char-numeric? #\\a is #f" (not (char-numeric? #\a)))

;; 3. #716: bytevector-append & equal? symmetry
(reg-check "#716 (equal? (bytevector-append #u8()) #u8())"
           (equal? (bytevector-append #u8()) #u8()))
(reg-check "#716 (equal? #u8() (bytevector-append #u8()))"
           (equal? #u8() (bytevector-append #u8())))
(reg-check "#716 bytevector-append non-empty"
           (equal? #u8(1 2 3) (bytevector-append #u8(1) #u8(2 3))))

;; 4. #840: write (cycles only) vs write-shared (all shared DAGs)
(reg-check "#840 write non-cyclic DAG without #n="
           (equal? "((1 2 3) (1 2 3))"
                   (let ((out (open-output-string))
                         (x (list 1 2 3)))
                     (write (list x x) out)
                     (get-output-string out))))
(reg-check "#840 write-shared emits #1= on shared DAG"
           (equal? "(#1=(1 2 3) #1#)"
                   (let ((out (open-output-string))
                         (x (list 1 2 3)))
                     (write-shared (list x x) out)
                     (get-output-string out))))
(reg-check "#840 write terminates with #1= on cyclic list"
           (equal? "#1=(1 2 . #1#)"
                   (let ((out (open-output-string))
                         (x (list 1 2)))
                     (set-cdr! (cdr x) x)
                     (write x out)
                     (get-output-string out))))

;; 5. #298-#344: 10^12 transcendental math accuracy & -0.0 support
(reg-check "#298 (exp 3)" (equal? 20.0855369231877 (exp 3)))
(reg-check "#300 (log (exp 1))" (equal? 1.0 (log (exp 1))))
(reg-check "#309 (tan 1)" (equal? 1.5574077246549 (tan 1)))
(reg-check "#318 (atan 1.0 -1.0)" (equal? 2.35619449019234 (atan 1.0 -1.0)))
(reg-check "#320 (atan -0.0 -1.0)" (equal? -3.14159265358979 (atan -0.0 -1.0)))
(reg-check "#320b (atan -0.0 1.0)" (equal? -0.0 (atan -0.0 1.0)))
(reg-check "#321 (atan -1.0 -1.0)" (equal? -2.35619449019234 (atan -1.0 -1.0)))
(reg-check "#344 (angle 1+2i)" (equal? 1.10714871779409 (angle 1+2i)))

;; 6. #911: UTF-8 codepoint string-length & string-ref
(let ((s (read (open-input-string "\"\\x03BB;\""))))
  (reg-check "#911 string-length UTF-8" (= 1 (string-length s)))
  (reg-check "#911 string-ref UTF-8" (= #x03BB (char->integer (string-ref s 0)))))

;; 7. #732: procedure? on closure
(reg-check "#732 procedure? lambda" (procedure? (lambda (x) (* x x))))

;; 8. #59: lazy stream-filter
(define (reg-head s) (car (force s)))
(define (reg-tail s) (cdr (force s)))
(define reg-integers
  (let next ((n 0))
    (delay (cons n (next (+ n 1))))))
(define (reg-stream-filter p? s)
  (delay-force
    (if (null? (force s))
        (delay '())
        (let ((h (car (force s)))
              (t (cdr (force s))))
          (if (p? h)
              (delay (cons h (reg-stream-filter p? t)))
              (reg-stream-filter p? t))))))
(reg-check "#59 stream-filter"
           (equal? 5 (reg-head (reg-tail (reg-tail (reg-stream-filter odd? reg-integers))))))

;; 9. #751: circular list for-each + >64-opcode VM bytecode
(reg-check "#751 circular for-each"
           (equal? 9750
                   (let ((ls1 (list 10 100 1000))
                         (ls2 (list 1 2 3 4 5 6))
                         (count 0))
                     (set-cdr! (cddr ls1) ls1)
                     (for-each (lambda (x y) (set! count (+ count (* x y)))) ls2 ls1)
                     count)))

;; 10. #759: dynamic-wind + call/cc re-entry
(reg-check "#759 dynamic-wind call/cc"
           (equal? '(connect talk1 disconnect connect talk2 disconnect)
                   (let ((path '())
                         (c #f))
                     (let ((add (lambda (s) (set! path (cons s path)))))
                       (dynamic-wind
                         (lambda () (add 'connect))
                         (lambda ()
                           (add (call-with-current-continuation
                                  (lambda (c0)
                                    (set! c c0)
                                    'talk1))))
                         (lambda () (add 'disconnect)))
                       (if (< (length path) 4)
                           (c 'talk2)
                           (reverse path))))))

;; 11. #1065: R7RS cond-expand across all 4 interpreter modes (incl. ulisp-vm)
(reg-check "#1065 cond-expand basic & boolean reqs"
           (eq? 'ok
                (cond-expand
                  ((and r7rs ulisp exact-closed (not nonexistent) (or bad ulisp)) 'ok)
                  (else 'fail))))
(reg-check "#1065 cond-expand library clause"
           (equal? '(#t #f)
                   (list (cond-expand ((library (scheme base)) #t) (else #f))
                         (cond-expand ((library (nonexistent scheme lib)) #t) (else #f)))))
(reg-check "#1065 cond-expand nested with internal define"
           (= 42
              (let ()
                (cond-expand
                  (ulisp (define a 19) (define b 23) (+ a b))
                  (else 0)))))
(reg-check "#1065 cond-expand via eval"
           (eq? 'eval-ok
                (eval '(cond-expand
                         ((and r7rs (library (scheme base))) 'eval-ok)
                         (else 'eval-bad))
                      (interaction-environment))))

(if (= *reg-fail-count* 0)
    'PASS
    'FAIL)
