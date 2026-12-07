;;; =======================================================================
;;; ULisp Copy-on-Write Preload+Fork Shard Runner for RUN_SCHEME Suites (#1054)
;;; Usage:
;;;   gosh -r7 scripts/run_scheme_shard.scm --name S1 \
;;;        --prelude f1 f2 ... --tests t1 t2 ...
;;; Preloads prelude files (including ~4.3MB compiler_passes.scm) ONCE in the
;;; parent process, then runs each test file in an isolated `sys-fork`
;;; Copy-on-Write child process:
;;;   - Zero cross-suite global state pollution (100% OS memory isolation)
;;;   - Zero duplicate compiler_passes.scm reload overhead
;;;   - CWE-22 path safety & existence validation
;;;   - Handles both numeric and boxed '(0) counters safely
;;; =======================================================================

(cond-expand
  (gauche
   (define (process-exec argv)
     (let ((p (run-process argv :wait #t)))
       (sys-wait-exit-status (process-exit-status p)))))
  (else))

(define (%shard-safe-path? path)
  (and (string? path)
       (> (string-length path) 0)
       (let ((has-nul-or-meta?
              (let loop ((i 0) (n (string-length path)))
                (if (>= i n)
                    #f
                    (let ((ch (string-ref path i)))
                      (if (or (= (char->integer ch) 0)
                              (char=? ch #\;)
                              (char=? ch #\|)
                              (char=? ch #\&)
                              (char=? ch #\$)
                              (char=? ch #\`))
                          #t
                          (loop (+ i 1) n))))))
             (sub (if (and (>= (string-length path) 9)
                           (string=? (substring path 0 9) "../tests/"))
                      (substring path 9 (string-length path))
                      path)))
         (and (not has-nul-or-meta?)
              (let dotdot ((i 0) (sn (string-length sub)))
                (cond
                  ((> (+ i 2) sn) #t)
                  ((and (char=? (string-ref sub i) #\.)
                        (char=? (string-ref sub (+ i 1)) #\.))
                   #f)
                  (else (dotdot (+ i 1) sn))))))))

(define (%shard-parse-args argv)
  (let loop ((xs argv) (mode #f) (name "shard") (preludes '()) (tests '()))
    (if (null? xs)
        (list name (reverse preludes) (reverse tests))
        (let ((a (car xs)))
          (cond
            ((string=? a "--name")
             (if (pair? (cdr xs))
                 (loop (cddr xs) mode (cadr xs) preludes tests)
                 (loop (cdr xs) mode name preludes tests)))
            ((string=? a "--prelude")
             (loop (cdr xs) 'prelude name preludes tests))
            ((string=? a "--tests")
             (loop (cdr xs) 'tests name preludes tests))
            ((eq? mode 'prelude)
             (loop (cdr xs) mode name (cons a preludes) tests))
            ((eq? mode 'tests)
             (loop (cdr xs) mode name preludes (cons a tests)))
            (else
             (loop (cdr xs) mode name preludes tests)))))))

(define (%shard-counter-zero? v)
  (cond
    ((number? v) (= v 0))
    ((and (pair? v) (number? (car v))) (= (car v) 0))
    (else #t)))

(define (%shard-counters-ok?)
  (let ((sf (guard (ex (else 0)) *suite-tests-failed*))
        (pf (guard (ex (else 0)) *pass-tests-failed*))
        (tf (guard (ex (else 0)) *tests-failed*)))
    (and (%shard-counter-zero? sf)
         (%shard-counter-zero? pf)
         (%shard-counter-zero? tf))))

(define (%shard-run-one tf)
  (if (or (not (%shard-safe-path? tf)) (not (file-exists? tf)))
      (list 'fail (string-append "Unsafe or missing test file (CWE-22): " tf))
      (begin
        (flush-all-ports)
        (let ((pid (sys-fork)))
          (if (= pid 0)
              ;; Copy-on-Write isolated child process
              (begin
                (guard (ex
                        (else
                         (display "  [SHARD EXCEPTION] ")
                         (display tf)
                         (display ": ")
                         (write ex)
                         (newline)
                         (flush-all-ports)
                         (sys-exit 1)))
                  (load tf)
                  (flush-all-ports)
                  (if (%shard-counters-ok?)
                      (sys-exit 0)
                      (sys-exit 1))))
              ;; Parent waits strictly for child completion
              (let-values (((wpid status) (sys-waitpid pid)))
                (if (and (sys-wait-exited? status)
                         (= (sys-wait-exit-status status) 0))
                    'ok
                    (list 'fail (list 'exit-code (sys-wait-exit-status status)
                                      'wait-status status)))))))))

(let* ((parsed (%shard-parse-args (cdr (command-line))))
       (shard-name (list-ref parsed 0))
       (preludes (list-ref parsed 1))
       (tests (list-ref parsed 2)))
  (if (null? tests)
      (begin
        (display "run_scheme_shard: error: no --tests specified\n")
        (sys-exit 1)))
  (for-each
   (lambda (pf)
     (if (or (not (%shard-safe-path? pf)) (not (file-exists? pf)))
         (begin
           (display "run_scheme_shard: error: unsafe or missing prelude: ")
           (display pf)
           (newline)
           (sys-exit 1)))
     (load pf))
   preludes)
  (display "\n=== [Scheme Shard ")
  (display shard-name)
  (display ": running ")
  (display (length tests))
  (display " CoW-isolated suites] ===\n")
  (flush-all-ports)
  (let loop ((xs tests) (passed 0) (failed '()))
    (if (null? xs)
        (let ((nf (length failed)))
          (display "=== [Shard ")
          (display shard-name)
          (display "] Passed: ")
          (display passed)
          (display " / ")
          (display (length tests))
          (display " (Failed: ")
          (display nf)
          (display ") ===\n")
          (flush-all-ports)
          (if (> nf 0)
              (begin
                (for-each
                 (lambda (f)
                   (display "  [SHARD FAIL] ")
                   (display (car f))
                   (display " -> ")
                   (write (cdr f))
                   (newline))
                 (reverse failed))
                (flush-all-ports)
                (sys-exit 1))
              (sys-exit 0)))
        (let* ((tf (car xs))
               (r (%shard-run-one tf)))
          (if (eq? r 'ok)
              (begin
                (display "  [SHARD PASS] ")
                (display tf)
                (newline)
                (flush-all-ports)
                (loop (cdr xs) (+ passed 1) failed))
              (begin
                (display "  [SHARD FAIL] ")
                (display tf)
                (display " -> ")
                (write (cdr r))
                (newline)
                (flush-all-ports)
                (loop (cdr xs) passed (cons (cons tf (cdr r)) failed))))))))
