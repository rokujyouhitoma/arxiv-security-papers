;;; =======================================================================
;;; ULisp Standalone Compile-and-Go Binary Driver: bin/ulisp-cng
;;; Conforms to DSN-33-43 §8.1, Issue #1013 & Issue #1023
;;; Pure Scheme. True In-Memory x86-64 W^X mmap/mprotect Execution.
;;; =======================================================================

(define (cng-read-all-from-port p)
  (let loop ((acc '()))
    (let ((form (read p)))
      (if (eof-object? form)
          (reverse acc)
          (loop (cons form acc))))))

(define (cng-flatten-begins forms)
  (let loop ((fs forms) (acc '()))
    (if (null? fs)
        (reverse acc)
        (let ((f (car fs)))
          (if (and (pair? f) (eq? (car f) 'begin))
              (let ((inner (cng-flatten-begins (cdr f))))
                (loop (cdr fs) (append (reverse inner) acc)))
              (loop (cdr fs) (cons f acc)))))))

(define (cng-parse-cli-args args)
  ;; Returns (list mode target quiet?) where mode is 'file | 'expr | 'stdin
  (let loop ((xs (if (pair? args) (cdr args) '()))
             (mode 'stdin)
             (target #f)
             (quiet? #f))
    (if (null? xs)
        (list mode target quiet?)
        (let ((a (car xs)))
          (cond
            ((or (string=? a "-q") (string=? a "--quiet"))
             (loop (cdr xs) mode target #t))
            ((or (string=? a "-e") (string=? a "--eval"))
             (if (pair? (cdr xs))
                 (loop (cddr xs) 'expr (cadr xs) quiet?)
                 (list 'error "ulisp-cng: -e requires an expression argument" quiet?)))
            ((string=? a "-")
             (loop (cdr xs) 'stdin #f quiet?))
            (else
             (loop (cdr xs) 'file a quiet?)))))))

(define *cng-r7rs-core-prelude*
  '((define-syntax newline
      (syntax-rules ()
        ((newline) (port-newline *stdout-port*))
        ((newline p) (port-newline p))))
    (define-syntax display
      (syntax-rules ()
        ((display val) (port-display val *stdout-port*))
        ((display val p) (port-display val p))))
    (define-syntax write
      (syntax-rules ()
        ((write val) (port-write val *stdout-port*))
        ((write val p) (port-write val p))))
    (define-syntax write-char
      (syntax-rules ()
        ((write-char c) (port-write-char c (current-output-port)))
        ((write-char c p) (port-write-char c p))))
    (define-syntax write-u8
      (syntax-rules ()
        ((write-u8 byte) (port-write-u8 byte (current-output-port)))
        ((write-u8 byte p) (port-write-u8 byte p))))
    (define-syntax write-string
      (syntax-rules ()
        ((write-string s) (port-write-string s (current-output-port)))
        ((write-string s p) (port-write-string s p))))
    (define-syntax write-bytevector
      (syntax-rules ()
        ((write-bytevector bv)
         (let ((b bv))
           (port-write-bytevector-range b (current-output-port) 0 (bytevector-length b))))
        ((write-bytevector bv p)
         (let ((b bv))
           (port-write-bytevector-range b p 0 (bytevector-length b))))
        ((write-bytevector bv p start)
         (let ((b bv))
           (port-write-bytevector-range b p start (bytevector-length b))))
        ((write-bytevector bv p start end)
         (port-write-bytevector-range bv p start end))))
    (define-syntax flush-output-port
      (syntax-rules ()
        ((flush-output-port) (port-flush-output (current-output-port)))
        ((flush-output-port p) (port-flush-output p))))
    (define-syntax read
      (syntax-rules ()
        ((read) (port-read *stdin-port*))
        ((read p) (port-read p))))
    (define-syntax read-char
      (syntax-rules ()
        ((read-char) (port-read-char (current-input-port)))
        ((read-char p) (port-read-char p))))
    (define-syntax peek-char
      (syntax-rules ()
        ((peek-char) (port-peek-char (current-input-port)))
        ((peek-char p) (port-peek-char p))))
    (define-syntax read-line
      (syntax-rules ()
        ((read-line) (port-read-line (current-input-port)))
        ((read-line p) (port-read-line p))))
    (define-syntax read-u8
      (syntax-rules ()
        ((read-u8) (port-read-u8 (current-input-port)))
        ((read-u8 p) (port-read-u8 p))))
    (define-syntax peek-u8
      (syntax-rules ()
        ((peek-u8) (port-peek-u8 (current-input-port)))
        ((peek-u8 p) (port-peek-u8 p))))
    (define-syntax char-ready?
      (syntax-rules ()
        ((char-ready?) (port-char-ready? (current-input-port)))
        ((char-ready? p) (port-char-ready? p))))
    (define-syntax u8-ready?
      (syntax-rules ()
        ((u8-ready?) (port-u8-ready? (current-input-port)))
        ((u8-ready? p) (port-u8-ready? p))))
    (define-syntax string->number
      (syntax-rules ()
        ((string->number s) (string->number-core s 10 #f))
        ((string->number s r) (string->number-core s r #t))))
    (define-syntax eqv?
      (syntax-rules ()
        ((_ a b) (%eqv? a b))))
    (define-syntax number?
      (syntax-rules ()
        ((_ x) (%number? x))))
    (define-syntax complex?
      (syntax-rules ()
        ((_ x) (%complex? x))))
    (define-syntax real?
      (syntax-rules ()
        ((_ x) (%real? x))))
    (define-syntax rational?
      (syntax-rules ()
        ((_ x) (%rational? x))))
    (define-syntax integer?
      (syntax-rules ()
        ((_ x) (%integer? x))))
    (define-syntax exact?
      (syntax-rules ()
        ((_ x) (%exact? x))))
    (define-syntax inexact?
      (syntax-rules ()
        ((_ x) (%inexact? x))))
    (define-syntax exact-integer?
      (syntax-rules ()
        ((_ x) (%exact-integer? x))))
    (define (test-begin . o) #t)
    (define (test-end . o) #t)))

(define (%cng-read-cstr ptr)
  (let len-loop ((n 0))
    (if (= (%raw-load-u8 ptr n) 0)
        (let ((s (make-string n)))
          (let cpy ((i 0))
            (if (< i n)
                (begin
                  (string-set! s i (integer->char (%raw-load-u8 ptr i)))
                  (cpy (+ i 1)))
                s)))
        (len-loop (+ n 1)))))

(define (cng-load-host-export-map!)
  (let ((tbl (%get-host-export-table)))
    (if (= tbl 0)
        #f
        (let ((cnt (%to-fixnum (%raw-load tbl 0))))
          (if (<= cnt 0)
              #f
              (let ((m (make-symbol-map 8192)))
                (let loop ((i 0))
                  (if (< i cnt)
                      (let* ((off (+ 8 (* i 16)))
                             (name-ptr (%raw-load tbl off))
                             (addr (%to-fixnum (%raw-load tbl (+ off 8)))))
                        (if (and (not (= name-ptr 0)) (not (= addr 0)))
                            (symbol-map-set! m (%cng-read-cstr name-ptr) addr))
                        (loop (+ i 1)))
                      m))))))))

(define (cng-seed-r7rs-core! sess)
  (let ((env (%cng-session-env sess))
        (fenv (%cng-session-fenv sess)))
    (if fenv
        (frontend-env-seed-macros! fenv *cng-r7rs-core-prelude*))
    (let loop ((fs *cng-r7rs-core-prelude*))
      (if (pair? fs)
          (begin
            (case-a-handle-mutable-top-form
             (car fs) env 'tier3-vm *ctfe-default-step-limit* *ctfe-default-depth-limit*)
            (loop (cdr fs)))))))

(define (cng-main)
  (if (eq? *cng-pc-counter* 'never-prune-stdlib)
      (list (interaction-environment)
            (scheme-report-environment 5)
            port-newline port-display port-write port-write-simple port-write-shared
            port-write-char port-write-u8 port-write-string port-write-string-range
            port-write-bytevector-range port-write-bytevector port-flush-output
            port-read port-read-char port-peek-char port-read-line port-read-string
            port-read-u8 port-peek-u8 port-char-ready? port-u8-ready?
            port-read-bytevector port-read-bytevector! port-open?
            string->number-core %number? %complex? %real? %rational? %integer?
            %exact? %inexact? %exact-integer? %eqv?
            bytevector-copy-range bytevector-copy-range! bytevector-append2
            string-copy-range string-copy-range! string-fill-range!
            vector-copy-range vector-copy-range! make-vector-fill make-bytevector-fill
            string-downcase string-upcase string-foldcase
            string-ci=? string-ci<? string-ci<=? string-ci>? string-ci>=?
            exact-integer-sqrt digit-value nan? infinite? finite?
            make-polar make-rectangular real-part imag-part magnitude angle rationalize square))
  (set-car! *cng-native-exec-enabled* #t)
  (cng-set-host-export-map! (cng-load-host-export-map!))
  (%r7rs-set-eval-backend!
   (make-r7rs-core-anf-eval-backend
    (lambda (e env) (%eval-core e '() env))))
  (let* ((parsed (cng-parse-cli-args (command-line)))
         (mode (car parsed))
         (target (cadr parsed))
         (quiet? (caddr parsed)))
    (if (eq? mode 'error)
        (begin
          (display target)
          (newline)
          (exit 1))
        (let ((forms
               (cond
                 ((eq? mode 'expr)
                  (let* ((p (open-input-string target))
                         (fs (cng-read-all-from-port p)))
                    (close-input-port p)
                    fs))
                 ((eq? mode 'file)
                  (let ((p (open-input-file target)))
                    (if (not p)
                        (begin
                          (display "ulisp-cng: failed to open file: ")
                          (display target)
                          (newline)
                          (exit 1)))
                    (let ((fs (cng-read-all-from-port p)))
                      (close-input-port p)
                      fs)))
                 (else
                  (cng-read-all-from-port (current-input-port))))))
          (if (null? forms)
              (begin
                (if (not quiet?)
                    (display "ulisp-cng: No input expressions provided.\n"))
                0)
              (let* ((flat-forms (cng-flatten-begins forms))
                     (sess (cng-make-session))
                     (_seed (cng-seed-r7rs-core! sess))
                     (res (cng-eval-program! sess flat-forms))
                     (err? (case-a-error? res))
                     (stats (cng-session-stats sess)))
                (if (not quiet?)
                    (begin
                      (display "=> Result: ")
                      (write res)
                      (newline)
                      (display " [CNG Native Stats] hits=")
                      (display (cdr (assq 'cache-hits stats)))
                      (display " misses=")
                      (display (cdr (assq 'cache-misses stats)))
                      (display " code-bytes=")
                      (display (cdr (assq 'total-code-bytes stats)))
                      (newline))
                    (begin
                      (write res)
                      (newline)))
                (flush-output-port)
                (cng-close-session! sess)
                (if err?
                    (exit 1)
                    0)))))))

(cng-main)
