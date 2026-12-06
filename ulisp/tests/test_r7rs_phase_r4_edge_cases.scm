;;; R7RS Phase R4 Edge Cases & Security Verification Suite (Issue #1037)
;;; Covers:
;;;   - CWE-835: Cyclic list? infinite loop prevention (Floyd cycle detection)
;;;   - CWE-681: Numeric tower predicates, exact/inexact contagion, large float rationality, exact-integer-sqrt
;;;   - CWE-755: Exceptions (with-exception-handler, raise, raise-continuable, guard, file-error?, read-error?)
;;;   - Promises: delay, force, delay-force, promise?, single evaluation memoization
;;;   - System: current-second inexactness

(define (assert-eq label expected actual)
  (if (not (equal? expected actual))
      (error (string-append "Phase R4 test failed: " label) (list 'expected expected 'actual actual))))

;; 1. CWE-835: Cyclic, improper, and proper list?
(assert-eq "list-proper" #t (list? '(a b c)))
(assert-eq "list-empty" #t (list? '()))
(assert-eq "list-dotted" #f (list? '(a . b)))

(let ((x (list 'a)))
  (set-cdr! x x)
  (assert-eq "list-cyclic-1" #f (list? x)))

(let ((x (list 'a 'b 'c)))
  (set-cdr! (cddr x) (cdr x))
  (assert-eq "list-cyclic-3" #f (list? x)))

;; 2. CWE-681: Number tower predicates, precision, contagion, and bounds
(assert-eq "real-complex-zero-imag" #t (real? -2.5+0i))
(assert-eq "real-complex-inexact-zero-imag" #f (real? -2.5+0.0i))
(assert-eq "rationalize-exact-dot3" 1/3 (rationalize (exact .3) 1/10))
(assert-eq "rationalize-inexact-dot3" #i1/3 (rationalize .3 1/10))
(assert-eq "rational-2^53-minus-1" #t (rational? 9007199254740991.0))
(assert-eq "rational-2^53" #t (rational? 9007199254740992.0))
(assert-eq "rational-dbl-max" #t (rational? 1.7976931348623157e308))
(assert-eq "eq-inexact-2^53-vs-exact" #f (= 9007199254740992.0 9007199254740993))

(assert-eq "max-contagion-val" 4.0 (max 3.9 4))
(assert-eq "max-contagion-inexact" #t (inexact? (max 3.9 4)))
(assert-eq "min-contagion-inexact" #t (inexact? (min 4.0 5)))

(assert-eq "remainder-inexact" -1.0 (remainder -13 -4.0))
(assert-eq "remainder-inexact-flag" #t (inexact? (remainder -13 -4.0)))
(assert-eq "lcm-inexact" 288.0 (lcm 32.0 -36))
(assert-eq "lcm-inexact-flag" #t (inexact? (lcm 32.0 -36)))

(assert-eq "expt-0.0-0" 1.0 (expt 0.0 0))
(assert-eq "expt-0-1.0" 0.0 (expt 0 1.0))

(assert-eq "exact-integer-sqrt-2^60"
           '(1073741824 0)
           (call-with-values (lambda () (exact-integer-sqrt (expt 2 60))) list))

;; 3. CWE-755: Exceptions (continuable, non-continuable, nested guard, file-error?, read-error?)
(assert-eq "raise-continuable-resume"
           65
           (with-exception-handler
            (lambda (con) 42)
            (lambda ()
              (+ (raise-continuable 'resume-me) 23))))

(assert-eq "raise-non-continuable-secondary"
           'secondary-caught
           (guard (outer (else 'secondary-caught))
             (with-exception-handler
              (lambda (con) 'should-not-resume)
              (lambda () (raise 'boom)))))

(assert-eq "guard-nested-reraise"
           'caught-by-outer
           (guard (outer ((eq? outer 'for-outer) 'caught-by-outer)
                         (else 'wrong))
             (guard (inner ((eq? inner 'for-inner) 'wrong))
               (raise 'for-outer))))

(assert-eq "file-error-open-input-file"
           #t
           (guard (e (else (file-error? e)))
             (open-input-file "/tmp/ulisp_nonexistent_phase_r4_input_xyz.tmp")
             #f))

(assert-eq "file-error-delete-file"
           #t
           (guard (e (else (file-error? e)))
             (delete-file "/tmp/ulisp_nonexistent_phase_r4_test_file_xyz.tmp")
             #f))

(assert-eq "read-error-unexpected-rparen"
           #t
           (guard (e (else (read-error? e)))
             (read (open-input-string ")"))
             #f))

(assert-eq "read-error-unterminated-string"
           #t
           (guard (e (else (read-error? e)))
             (read (open-input-string "\"unterminated"))
             #f))

;; 4. Promises: delay, force, delay-force, promise?, memoization
(let ((counter 0))
  (let ((p (delay (begin (set! counter (+ counter 1)) (+ 40 2)))))
    (assert-eq "promise-predicate-delay" #t (promise? p))
    (assert-eq "promise-force-1" 42 (force p))
    (assert-eq "promise-force-2" 42 (force p))
    (assert-eq "promise-memoized-once" 1 counter)))

(define (stream-count-to n)
  (delay (if (= n 0)
             'done
             (force (delay-force (stream-count-to (- n 1)))))))

(assert-eq "promise-delay-force-loop" 'done (force (stream-count-to 500)))

;; 5. System: current-second
(assert-eq "current-second-inexact" #t (inexact? (current-second)))
(assert-eq "current-second-positive" #t (> (current-second) 1000000000.0))

(display 'PHASE-R4-EDGE-CASES-PASS)
(newline)
