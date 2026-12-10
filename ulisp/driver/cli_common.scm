;;; =======================================================================
;;; ULisp Shared Interpreter CLI Parser & Validators (#1073, #1074)
;;; Used by: driver/vm_main.scm (bin/ulisp-vm) & driver/jit.scm (bin/ulisp-jit, bin/ulisp-cng)
;;; Pure R7RS/ULisp Scheme - compiles cleanly under ulisp AOT compiler.
;;; =======================================================================

(define *cli-max-load-paths* 64)
(define *cli-max-actions* 256)
(define *cli-max-feature-ops* 64)

(define (cli-str-starts-with? s prefix)
  (let ((ls (string-length s))
        (lp (string-length prefix)))
    (and (>= ls lp)
         (string=? (substring s 0 lp) prefix))))

(define (cli-str-ends-with? s suffix)
  (let ((ls (string-length s))
        (lx (string-length suffix)))
    (and (>= ls lx)
         (string=? (substring s (- ls lx) ls) suffix))))

(define (cli-stderr-line msg)
  (let ((ep (current-error-port)))
    (display msg ep)
    (newline ep)
    (flush-output-port ep)))

(define (cli-default-unified-mode args)
  (if (and (pair? args)
           (string? (car args))
           (cli-str-ends-with? (car args) "ulisp-cng"))
      'cng
      'trace))

(define (cli-parse-pos-int-str s)
  (let ((n (string->number s)))
    (if (and n (integer? n) (exact? n) (> n 0))
        n
        #f)))

(define (cli-parse-fuel-str s)
  (if (string=? s "unlimited")
      (cons 'ok #f)
      (let ((n (string->number s)))
        (if (and n (integer? n) (exact? n) (>= n 0))
            (cons 'ok (if (= n 0) #f n))
            #f))))

(define (cli-parse-max-stack-str s)
  (let ((n (string->number s)))
    (if (and n (integer? n) (exact? n) (>= n 512) (<= n *vm-hard-max-stack-size*))
        n
        #f)))

(define (cli-parse-mode-str m)
  (cond
    ((string=? m "cng") 'cng)
    ((string=? m "trace") 'trace)
    ((string=? m "eval") 'eval)
    ((string=? m "tiered") 'tiered)
    (else #f)))

(define (cli-safe-path-str? s)
  (and (string? s)
       (let ((len (string-length s)))
         (and (> len 0)
              (let loop ((i 0))
                (if (= i len)
                    #t
                    (if (= (char->integer (string-ref s i)) 0)
                        #f
                        (loop (+ i 1)))))))))

(define (cli-valid-feature-name? s)
  (and (string? s)
       (let ((len (string-length s)))
         (and (> len 0)
              (let loop ((i 0))
                (if (= i len)
                    #t
                    (let ((code (char->integer (string-ref s i))))
                      (if (and (> code 32) (< code 127))
                          (loop (+ i 1))
                          #f))))))))

(define (cli-parse-feature-spec s)
  (if (or (not (string? s)) (= (string-length s) 0))
      #f
      (if (char=? (string-ref s 0) #\-)
          (let ((rest (substring s 1 (string-length s))))
            (if (cli-valid-feature-name? rest)
                (cons 'remove (string->symbol rest))
                #f))
          (if (cli-valid-feature-name? s)
              (cons 'add (string->symbol s))
              #f))))

(define (cli-parse-cng-jobs-str s)
  (let ((n (string->number s)))
    (if (and n (integer? n) (exact? n) (>= n 1) (<= n 16))
        n
        #f)))

(define (cli-make-opts input-mode target quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? actions prepend-paths append-paths feature-ops effective-argv print-result? show-stats?)
  (vector input-mode target quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? actions prepend-paths append-paths feature-ops effective-argv print-result? show-stats? #f #f #f #f 2))

(define (cli-opts-input-mode o) (vector-ref o 0))
(define (cli-opts-target o) (vector-ref o 1))
(define (cli-opts-quiet? o) (vector-ref o 2))
(define (cli-opts-no-print? o) (vector-ref o 3))
(define (cli-opts-exec-mode o) (vector-ref o 4))
(define (cli-opts-fuel-limit o) (vector-ref o 5))
(define (cli-opts-tier1-threshold o) (vector-ref o 6))
(define (cli-opts-max-stack o) (vector-ref o 7))
(define (cli-opts-verify-only? o) (vector-ref o 8))
(define (cli-opts-actions o) (vector-ref o 9))
(define (cli-opts-prepend-paths o) (vector-ref o 10))
(define (cli-opts-append-paths o) (vector-ref o 11))
(define (cli-opts-feature-ops o) (vector-ref o 12))
(define (cli-opts-effective-argv o) (vector-ref o 13))
(define (cli-opts-print-result? o) (vector-ref o 14))
(define (cli-opts-show-stats? o) (vector-ref o 15))
(define (cli-opts-emit-ubc o) (vector-ref o 16))
(define (cli-opts-load-ubc o) (vector-ref o 17))
(define (cli-opts-cng-whole-module? o) (vector-ref o 18))
(define (cli-opts-cng-batch o) (vector-ref o 19))
(define (cli-opts-cng-jobs o) (vector-ref o 20))

(define (cli-opts-set-ubc! o emit-path load-path)
  (vector-set! o 16 emit-path)
  (vector-set! o 17 load-path)
  o)

(define (cli-opts-set-extras! o ubc-box cng-box)
  (vector-set! o 16 (vector-ref ubc-box 0))
  (vector-set! o 17 (vector-ref ubc-box 1))
  (vector-set! o 18 (vector-ref cng-box 0))
  (vector-set! o 19 (vector-ref cng-box 1))
  (vector-set! o 20 (vector-ref cng-box 2))
  o)

(define (cli-parse-interpreter-args args kind default-exec-mode)
  ;; kind: 'vm | 'unified
  ;; input-mode: 'stdin | 'file | 'actions | 'help | 'version | 'error
  (let* ((prog (if (eq? kind 'vm) "ulisp-vm" "ulisp-jit"))
         (env-fuel-str (get-environment-variable "ULISP_VM_FUEL"))
         (env-fuel-parsed
          (if (and (string? env-fuel-str) (> (string-length env-fuel-str) 0))
              (cli-parse-fuel-str env-fuel-str)
              (cons 'ok 'default)))
         (env-stack-str (get-environment-variable "ULISP_VM_MAX_STACK"))
         (env-stack-ok?
          (or (not (and (string? env-stack-str) (> (string-length env-stack-str) 0)))
              (cli-parse-max-stack-str env-stack-str)))
         (init-fuel (if env-fuel-parsed (cdr env-fuel-parsed) 'default))
         (init-stack (if (and (string? env-stack-str) (> (string-length env-stack-str) 0) env-stack-ok?)
                         env-stack-ok?
                         #f))
         (ubc-box (vector #f #f))
         (cng-box (vector #f #f 2))
         (mk-err
          (lambda (msg quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?)
            (cli-make-opts 'error msg quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                           '() '() '() '() #f print-result? show-stats?))))
    (cond
      ((not env-fuel-parsed)
       (mk-err (string-append prog ": invalid ULISP_VM_FUEL: " env-fuel-str)
               #f #f default-exec-mode 'default 32 #f #f #f #f))
      ((not env-stack-ok?)
       (mk-err (string-append prog ": invalid ULISP_VM_MAX_STACK (expected 512..1048576): " env-stack-str)
               #f #f default-exec-mode 'default 32 #f #f #f #f))
      (else
       (let loop ((xs (if (pair? args) (cdr args) '()))
                  (quiet? #f)
                  (no-print? #f)
                  (exec-mode default-exec-mode)
                  (fuel-limit init-fuel)
                  (tier1-threshold 32)
                  (max-stack init-stack)
                  (verify-only? #f)
                  (rev-actions '())
                  (action-count 0)
                  (rev-prepends '())
                  (rev-appends '())
                  (path-count 0)
                  (rev-fops '())
                  (fop-count 0)
                  (print-result? #f)
                  (show-stats? #f))
         (if (null? xs)
             (let ((has-actions? (pair? rev-actions)))
               (cli-opts-set-extras!
                (cli-make-opts (if has-actions? 'actions 'stdin)
                               #f
                               quiet?
                               no-print?
                               exec-mode
                               fuel-limit
                               tier1-threshold
                               max-stack
                               verify-only?
                               (reverse rev-actions)
                               (reverse rev-prepends)
                               (reverse rev-appends)
                               (reverse rev-fops)
                               (if has-actions? '("-e") '("-"))
                               print-result?
                               show-stats?)
                ubc-box
                cng-box))
             (let ((a (car xs)))
               (cond
                 ((or (string=? a "-h") (string=? a "--help"))
                  (cli-make-opts 'help #f quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                                 '() '() '() '() #f print-result? show-stats?))
                 ((or (string=? a "-V") (string=? a "--version"))
                  (cli-make-opts 'version #f quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                                 '() '() '() '() #f print-result? show-stats?))
                 ((or (string=? a "-q") (string=? a "--quiet"))
                  (loop (cdr xs) #t no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                        rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?))
                 ((or (string=? a "-p") (string=? a "--print-result"))
                  (loop (cdr xs) quiet? #f exec-mode fuel-limit tier1-threshold max-stack verify-only?
                        rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count #t show-stats?))
                 ((or (string=? a "--stats") (string=? a "-v"))
                  (loop (cdr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                        rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? #t))
                 ((or (string=? a "--script") (string=? a "--no-print-result"))
                  (loop (cdr xs) #t #t exec-mode fuel-limit tier1-threshold max-stack verify-only?
                        rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count #f show-stats?))
                 ((cli-str-starts-with? a "--fuel=")
                  (let* ((val-str (substring a 7 (string-length a)))
                         (parsed (cli-parse-fuel-str val-str)))
                    (if parsed
                        (loop (cdr xs) quiet? no-print? exec-mode (cdr parsed) tier1-threshold max-stack verify-only?
                              rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?)
                        (mk-err (string-append prog ": invalid --fuel value: " val-str)
                                quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))))
                 ((string=? a "--fuel")
                  (if (pair? (cdr xs))
                      (let ((parsed (cli-parse-fuel-str (cadr xs))))
                        (if parsed
                            (loop (cddr xs) quiet? no-print? exec-mode (cdr parsed) tier1-threshold max-stack verify-only?
                                  rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?)
                            (mk-err (string-append prog ": invalid --fuel value (expected non-negative integer or unlimited): " (cadr xs))
                                    quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?)))
                      (mk-err (string-append prog ": --fuel requires an integer or unlimited argument")
                              quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?)))
                 ((cli-str-starts-with? a "--max-stack=")
                  (let* ((val-str (substring a 12 (string-length a)))
                         (sv (cli-parse-max-stack-str val-str)))
                    (if sv
                        (loop (cdr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold sv verify-only?
                              rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?)
                        (mk-err (string-append prog ": invalid --max-stack value (expected 512..1048576): " val-str)
                                quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))))
                 ((string=? a "--max-stack")
                  (if (pair? (cdr xs))
                      (let ((sv (cli-parse-max-stack-str (cadr xs))))
                        (if sv
                            (loop (cddr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold sv verify-only?
                                  rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?)
                            (mk-err (string-append prog ": invalid --max-stack value (expected 512..1048576): " (cadr xs))
                                    quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?)))
                      (mk-err (string-append prog ": --max-stack requires an integer argument")
                              quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?)))
                 ((or (string=? a "-e") (string=? a "--eval"))
                  (cond
                    ((not (pair? (cdr xs)))
                     (mk-err (string-append prog ": -e requires an expression argument")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    ((>= action-count *cli-max-actions*)
                     (mk-err (string-append prog ": too many -l/-e actions (CWE-400 limit exceeded)")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    (else
                     (loop (cddr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                           (cons (cons 'eval (cadr xs)) rev-actions) (+ action-count 1)
                           rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?))))
                 ((or (string=? a "-l") (string=? a "--load"))
                  (cond
                    ((not (pair? (cdr xs)))
                     (mk-err (string-append prog ": -l requires a file path argument")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    ((not (cli-safe-path-str? (cadr xs)))
                     (mk-err (string-append prog ": invalid -l file path")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    ((>= action-count *cli-max-actions*)
                     (mk-err (string-append prog ": too many -l/-e actions (CWE-400 limit exceeded)")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    (else
                     (loop (cddr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                           (cons (cons 'load (cadr xs)) rev-actions) (+ action-count 1)
                           rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?))))
                 ((string=? a "-I")
                  (cond
                    ((not (pair? (cdr xs)))
                     (mk-err (string-append prog ": -I requires a directory path argument")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    ((not (cli-safe-path-str? (cadr xs)))
                     (mk-err (string-append prog ": invalid -I directory path")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    ((>= path-count *cli-max-load-paths*)
                     (mk-err (string-append prog ": too many -I/-A load paths (CWE-400 limit exceeded)")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    (else
                     (loop (cddr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                           rev-actions action-count
                           (cons (cadr xs) rev-prepends) rev-appends (+ path-count 1)
                           rev-fops fop-count print-result? show-stats?))))
                 ((string=? a "-A")
                  (cond
                    ((not (pair? (cdr xs)))
                     (mk-err (string-append prog ": -A requires a directory path argument")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    ((not (cli-safe-path-str? (cadr xs)))
                     (mk-err (string-append prog ": invalid -A directory path")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    ((>= path-count *cli-max-load-paths*)
                     (mk-err (string-append prog ": too many -I/-A load paths (CWE-400 limit exceeded)")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    (else
                     (loop (cddr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                           rev-actions action-count
                           rev-prepends (cons (cadr xs) rev-appends) (+ path-count 1)
                           rev-fops fop-count print-result? show-stats?))))
                 ((string=? a "-F")
                  (cond
                    ((not (pair? (cdr xs)))
                     (mk-err (string-append prog ": -F requires a feature identifier argument")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    ((>= fop-count *cli-max-feature-ops*)
                     (mk-err (string-append prog ": too many -F feature options (CWE-400 limit exceeded)")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    (else
                     (let ((fspec (cli-parse-feature-spec (cadr xs))))
                       (if fspec
                           (loop (cddr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                                 rev-actions action-count rev-prepends rev-appends path-count
                                 (cons fspec rev-fops) (+ fop-count 1) print-result? show-stats?)
                           (mk-err (string-append prog ": invalid -F feature identifier: " (cadr xs))
                                   quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))))))
                 ((and (eq? kind 'vm) (string=? a "--verify-only"))
                  (loop (cdr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack #t
                        rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?))
                 ((and (memq kind '(vm unified)) (cli-str-starts-with? a "--emit-ubc="))
                  (let ((p (substring a 11 (string-length a))))
                    (cond
                      ((vector-ref ubc-box 1)
                       (mk-err (string-append prog ": --emit-ubc and --load-ubc are mutually exclusive")
                               quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                      ((not (cli-safe-path-str? p))
                       (mk-err (string-append prog ": invalid --emit-ubc path")
                               quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                      (else
                       (vector-set! ubc-box 0 p)
                       (loop (cdr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                             rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?)))))
                 ((and (memq kind '(vm unified)) (string=? a "--emit-ubc"))
                  (cond
                    ((not (pair? (cdr xs)))
                     (mk-err (string-append prog ": --emit-ubc requires a file path argument")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    ((vector-ref ubc-box 1)
                     (mk-err (string-append prog ": --emit-ubc and --load-ubc are mutually exclusive")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    ((not (cli-safe-path-str? (cadr xs)))
                     (mk-err (string-append prog ": invalid --emit-ubc path")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    (else
                     (vector-set! ubc-box 0 (cadr xs))
                     (loop (cddr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                           rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?))))
                 ((and (memq kind '(vm unified)) (cli-str-starts-with? a "--load-ubc="))
                  (let ((p (substring a 11 (string-length a))))
                    (cond
                      ((vector-ref ubc-box 0)
                       (mk-err (string-append prog ": --emit-ubc and --load-ubc are mutually exclusive")
                               quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                      ((not (cli-safe-path-str? p))
                       (mk-err (string-append prog ": invalid --load-ubc path")
                               quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                      (else
                       (vector-set! ubc-box 1 p)
                       (loop (cdr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                             rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?)))))
                 ((and (memq kind '(vm unified)) (string=? a "--load-ubc"))
                  (cond
                    ((not (pair? (cdr xs)))
                     (mk-err (string-append prog ": --load-ubc requires a file path argument")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    ((vector-ref ubc-box 0)
                     (mk-err (string-append prog ": --emit-ubc and --load-ubc are mutually exclusive")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    ((not (cli-safe-path-str? (cadr xs)))
                     (mk-err (string-append prog ": invalid --load-ubc path")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    (else
                     (vector-set! ubc-box 1 (cadr xs))
                     (loop (cddr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                           rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?))))
                 ((and (eq? kind 'unified) (or (string=? a "--jit") (string=? a "--jit=on")))
                  (loop (cdr xs) quiet? no-print?
                        (if (eq? exec-mode 'eval) default-exec-mode exec-mode)
                        fuel-limit tier1-threshold max-stack verify-only?
                        rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?))
                 ((and (eq? kind 'unified) (or (string=? a "--no-jit") (string=? a "--jit=off")))
                  (loop (cdr xs) quiet? no-print? 'eval fuel-limit tier1-threshold max-stack verify-only?
                        rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?))
                 ((and (eq? kind 'unified) (or (string=? a "--pure-aot") (string=? a "--no-fallback")))
                  (loop (cdr xs) quiet? no-print? 'cng-pure fuel-limit tier1-threshold max-stack verify-only?
                        rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?))
                 ((and (eq? kind 'unified) (cli-str-starts-with? a "--mode="))
                  (let* ((val-str (substring a 7 (string-length a)))
                         (m (cli-parse-mode-str val-str)))
                    (if m
                        (loop (cdr xs) quiet? no-print? m fuel-limit tier1-threshold max-stack verify-only?
                              rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?)
                        (mk-err (string-append prog ": unknown --mode value: " val-str)
                                quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))))
                 ((and (eq? kind 'unified) (string=? a "--mode"))
                  (if (pair? (cdr xs))
                      (let ((m (cli-parse-mode-str (cadr xs))))
                        (if m
                            (loop (cddr xs) quiet? no-print? m fuel-limit tier1-threshold max-stack verify-only?
                                  rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?)
                            (mk-err (string-append prog ": unknown --mode value: " (cadr xs))
                                    quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?)))
                      (mk-err (string-append prog ": --mode requires an argument (cng|trace|eval|tiered)")
                              quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?)))
                 ((and (eq? kind 'unified) (cli-str-starts-with? a "--tier1-threshold="))
                  (let* ((val-str (substring a 18 (string-length a)))
                         (tv (cli-parse-pos-int-str val-str)))
                    (if tv
                        (loop (cdr xs) quiet? no-print? exec-mode fuel-limit tv max-stack verify-only?
                              rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?)
                        (mk-err (string-append prog ": invalid --tier1-threshold integer: " val-str)
                                quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))))
                 ((and (eq? kind 'unified) (string=? a "--tier1-threshold"))
                  (if (pair? (cdr xs))
                      (let ((tv (cli-parse-pos-int-str (cadr xs))))
                        (if tv
                            (loop (cddr xs) quiet? no-print? exec-mode fuel-limit tv max-stack verify-only?
                                  rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?)
                            (mk-err (string-append prog ": invalid --tier1-threshold integer: " (cadr xs))
                                    quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?)))
                      (mk-err (string-append prog ": --tier1-threshold requires a positive integer argument")
                              quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?)))
                 ((and (eq? kind 'unified) (string=? a "--cng-whole-module"))
                  (vector-set! cng-box 0 #t)
                  (loop (cdr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                        rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?))
                 ((and (eq? kind 'unified) (cli-str-starts-with? a "--cng-batch="))
                  (let ((p (substring a 12 (string-length a))))
                    (if (cli-safe-path-str? p)
                        (begin
                          (vector-set! cng-box 0 #t)
                          (vector-set! cng-box 1 p)
                          (loop (cdr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                                rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?))
                        (mk-err (string-append prog ": invalid --cng-batch path")
                                quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))))
                 ((and (eq? kind 'unified) (string=? a "--cng-batch"))
                  (cond
                    ((not (pair? (cdr xs)))
                     (mk-err (string-append prog ": --cng-batch requires a manifest path argument")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    ((not (cli-safe-path-str? (cadr xs)))
                     (mk-err (string-append prog ": invalid --cng-batch path")
                             quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                    (else
                     (vector-set! cng-box 0 #t)
                     (vector-set! cng-box 1 (cadr xs))
                     (loop (cddr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                           rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?))))
                 ((and (eq? kind 'unified) (cli-str-starts-with? a "--cng-jobs="))
                  (let* ((val-str (substring a 11 (string-length a)))
                         (jv (cli-parse-cng-jobs-str val-str)))
                    (if jv
                        (begin
                          (vector-set! cng-box 2 jv)
                          (loop (cdr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                                rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?))
                        (mk-err (string-append prog ": invalid --cng-jobs integer (expected 1..16): " val-str)
                                quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))))
                 ((and (eq? kind 'unified) (string=? a "--cng-jobs"))
                  (if (pair? (cdr xs))
                      (let ((jv (cli-parse-cng-jobs-str (cadr xs))))
                        (if jv
                            (begin
                              (vector-set! cng-box 2 jv)
                              (loop (cddr xs) quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                                    rev-actions action-count rev-prepends rev-appends path-count rev-fops fop-count print-result? show-stats?))
                            (mk-err (string-append prog ": invalid --cng-jobs integer (expected 1..16): " (cadr xs))
                                    quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?)))
                      (mk-err (string-append prog ": --cng-jobs requires an integer argument (1..16)")
                              quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?)))
                 ((string=? a "--")
                  (if (pair? (cdr xs))
                      (let ((next (cadr xs))
                            (rest (cddr xs)))
                        (cli-opts-set-extras!
                         (if (string=? next "-")
                             (cli-make-opts 'stdin #f quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                                            (reverse rev-actions) (reverse rev-prepends) (reverse rev-appends) (reverse rev-fops)
                                            (cons "-" rest) print-result? show-stats?)
                             (cli-make-opts 'file next quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                                            (reverse rev-actions) (reverse rev-prepends) (reverse rev-appends) (reverse rev-fops)
                                            (cons next rest) print-result? show-stats?))
                         ubc-box
                         cng-box))
                      (let ((has-actions? (pair? rev-actions)))
                        (cli-opts-set-extras!
                         (cli-make-opts (if has-actions? 'actions 'stdin) #f quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                                        (reverse rev-actions) (reverse rev-prepends) (reverse rev-appends) (reverse rev-fops)
                                        (if has-actions? '("-e") '("-")) print-result? show-stats?)
                         ubc-box
                         cng-box))))
                 ((string=? a "-")
                  (cli-opts-set-extras!
                   (cli-make-opts 'stdin #f quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                                  (reverse rev-actions) (reverse rev-prepends) (reverse rev-appends) (reverse rev-fops)
                                  (cons "-" (cdr xs)) print-result? show-stats?)
                   ubc-box
                   cng-box))
                 ((and (> (string-length a) 1)
                       (char=? (string-ref a 0) #\-))
                  (mk-err (string-append prog ": unknown option: " a)
                          quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only? print-result? show-stats?))
                 (else
                  (cli-opts-set-extras!
                   (cli-make-opts 'file a quiet? no-print? exec-mode fuel-limit tier1-threshold max-stack verify-only?
                                  (reverse rev-actions) (reverse rev-prepends) (reverse rev-appends) (reverse rev-fops)
                                  (cons a (cdr xs)) print-result? show-stats?)
                   ubc-box
                   cng-box))))))))))

(define (cli-apply-runtime-env! parsed)
  (ulisp-set-load-paths-prepend! (cli-opts-prepend-paths parsed))
  (ulisp-set-load-paths-append! (cli-opts-append-paths parsed))
  (let loop ((ops (cli-opts-feature-ops parsed)))
    (if (pair? ops)
        (let ((op (car ops)))
          (if (eq? (car op) 'add)
              (ulisp-add-feature! (cdr op))
              (ulisp-remove-feature! (cdr op)))
          (loop (cdr ops)))))
  (let ((eff (cli-opts-effective-argv parsed)))
    (if (pair? eff)
        (command-line eff))))

(define (cli-collect-action-forms actions read-all-fn prog)
  (let loop ((xs actions) (rev-chunks '()))
    (if (null? xs)
        (let join ((cs (reverse rev-chunks)) (out '()))
          (if (null? cs)
              out
              (append (car cs) (join (cdr cs) out))))
        (let* ((act (car xs))
               (kind (car act))
               (arg (cdr act)))
          (cond
            ((eq? kind 'eval)
             (let* ((p (open-input-string arg))
                    (fs (read-all-fn p)))
               (close-input-port p)
               (loop (cdr xs) (cons fs rev-chunks))))
            ((eq? kind 'load)
             (let* ((resolved (ulisp-resolve-load-path arg))
                    (p (open-input-file resolved)))
               (if (not p)
                   (begin
                     (cli-stderr-line (string-append prog ": failed to open -l file: " arg))
                     (exit 1)))
               (let ((fs (read-all-fn p)))
                 (close-input-port p)
                 (loop (cdr xs) (cons fs rev-chunks)))))
            (else
             (loop (cdr xs) rev-chunks)))))))

(define (cli-print-vm-help)
  (display "Usage: ulisp-vm [OPTIONS] [file | -] [script-args...]\n\n")
  (display "Options:\n")
  (display "  --verify-only              Verify bytecode compilation without executing\n")
  (display "  --emit-ubc <path>          Compile input to verified .ubc bytecode cache and exit\n")
  (display "  --load-ubc <path>          Verify and execute precompiled .ubc bytecode cache\n")
  (display "  --fuel <N|0|unlimited>     Limit evaluation steps (0 or unlimited disables fuel limit)\n")
  (display "  --max-stack <N>            Set VM operand stack size limit (512..1048576, default 16384)\n")
  (display "  -I <path>                  Prepend directory to load/include search path\n")
  (display "  -A <path>                  Append directory to load/include search path\n")
  (display "  -F <feat> | -F -<feat>     Add or remove cond-expand feature identifier\n")
  (display "  -l, --load <file>          Load Scheme file prior to script/-e execution (repeatable)\n")
  (display "  -e, --eval <expr>          Evaluate Scheme expression string (repeatable in CLI order)\n")
  (display "  -p, --print-result         Print final expression result to stdout\n")
  (display "  --stats, -v                Print execution statistics to stderr\n")
  (display "  -q, --quiet                Ignore user init file (Gauche compat no-op)\n")
  (display "  --script, --no-print-result Silent script mode alias (default behavior)\n")
  (display "  --                         End of host options; remaining args are forwarded to script\n")
  (display "  -V, --version              Show version information and exit\n")
  (display "  -h, --help                 Show this help message and exit\n")
  (flush-output-port)
  0)

(define (cli-print-unified-help)
  (display "Usage: ulisp-jit [OPTIONS] [file | -] [script-args...]\n")
  (display "       ulisp-cng [OPTIONS] [file | -] [script-args...]   (alias defaulting to --mode=cng)\n\n")
  (display "Options:\n")
  (display "  --jit, --jit=on            Enable JIT (default for ulisp-jit: trace, ulisp-cng: cng)\n")
  (display "  --no-jit, --jit=off        Disable JIT completely (pure Core ANF interpreter, mmap=0)\n")
  (display "  --pure-aot, --no-fallback  Disable SSOT fallback in CNG (pure AOT compilation only)\n")
  (display "  --mode=cng|trace|eval|tiered Select execution engine explicitly\n")
  (display "  --cng-whole-module         Compile entire input program into a single W^X CNG slab\n")
  (display "  --cng-batch <manifest>     Compile once and execute batch (in out) jobs in CoW workers\n")
  (display "  --cng-jobs <N>             Parallel CoW worker limit for --cng-batch (1..16, default 2)\n")
  (display "  --emit-ubc <path>          Compile input to verified .ubc bytecode cache and exit\n")
  (display "  --load-ubc <path>          Verify and execute precompiled .ubc bytecode cache\n")
  (display "  --tier1-threshold <N>      Set Tier-0 VM -> Tier-1 CNG promotion threshold (default 32)\n")
  (display "  --fuel <N|0|unlimited>     Limit evaluation steps (0 or unlimited disables fuel limit)\n")
  (display "  --max-stack <N>            Set VM operand stack size limit (512..1048576, default 16384)\n")
  (display "  -I <path>                  Prepend directory to load/include search path\n")
  (display "  -A <path>                  Append directory to load/include search path\n")
  (display "  -F <feat> | -F -<feat>     Add or remove cond-expand feature identifier\n")
  (display "  -l, --load <file>          Load Scheme file prior to script/-e execution (repeatable)\n")
  (display "  -e, --eval <expr>          Evaluate Scheme expression string (repeatable in CLI order)\n")
  (display "  -p, --print-result         Print final expression result to stdout\n")
  (display "  --stats, -v                Print banners and JIT/CNG statistics to stderr\n")
  (display "  -q, --quiet                Ignore user init file (Gauche compat no-op)\n")
  (display "  --script, --no-print-result Silent script mode alias (default behavior)\n")
  (display "  --                         End of host options; remaining args are forwarded to script\n")
  (display "  -V, --version              Show version information and exit\n")
  (display "  -h, --help                 Show this help message and exit\n")
  (flush-output-port)
  0)

(define (cli-print-version runtime-name)
  (display runtime-name)
  (newline)
  (flush-output-port)
  0)
