;;; =======================================================================
;;; ULisp Standalone AOT Fast Bytecode VM Driver: bin/ulisp-vm
;;; Conforms to DSN-33-43 §9.3, Phase I5-2 & Issue #1014
;;; Pure ULisp R7RS Scheme (No JIT/Compiler-Pass Payload -> Tiny Fast CLI)
;;; =======================================================================

(define *vm-no-print-result* (cons #f '()))

(define (%vm-read-all-from-port p)
  (let loop ((acc '()))
    (let ((form (read p)))
      (if (eof-object? form)
          (reverse acc)
          (loop (cons form acc))))))

(define (%vm-flatten-top-begins forms)
  (let loop ((fs forms) (acc '()))
    (if (null? fs)
        (reverse acc)
        (let ((f (car fs)))
          (if (and (pair? f) (eq? (car f) 'begin))
              (loop (append (cdr f) (cdr fs)) acc)
              (loop (cdr fs) (cons f acc)))))))

(define (%vm-uses-dynamic-macro? x glob-env)
  (cond
    ((not (pair? x)) #f)
    ((eq? (car x) 'quote) #f)
    ((memq (car x) '(define-syntax let-syntax letrec-syntax syntax-rules define-record-type call/cc call-with-current-continuation))
     #t)
    ((and (symbol? (car x)) glob-env (%r7rs-env-find-macro glob-env (car x)))
     #t)
    ((and (memq (car x) '(let let* letrec letrec*))
          (pair? (cdr x))
          (list? (cadr x))
          (let loop ((bs (cadr x)))
            (and (pair? bs)
                 (or (and (pair? (car bs))
                          (memq (caar bs) '(=> else)))
                     (loop (cdr bs))))))
     #t)
    (else
     (or (%vm-uses-dynamic-macro? (car x) glob-env)
         (%vm-uses-dynamic-macro? (cdr x) glob-env)))))

(define (%vm-eval-forms-incremental forms glob-env fuel verify-only?)
  (let ((flat (%vm-flatten-top-begins forms)))
    (if (not verify-only?)
        (%eval-set-foreign-apply-hook!
         (lambda (proc args)
           (if (vm-closure? proc)
               (vm-apply-closure proc args glob-env (cons fuel '()))
               (error "ulisp-vm: not a procedure" proc)))))
    (let ((res
           (guard (ex (else
                       (%eval-set-foreign-apply-hook! #f)
                       (raise ex)))
             (let loop ((fs flat) (last-res (if #f #f)))
               (if (null? fs)
                   last-res
                   (let ((f (car fs)))
                     (if (and (pair? f) (eq? (car f) 'begin))
                         (let ((sub (%vm-flatten-top-begins (cdr f))))
                           (loop (append sub (cdr fs)) last-res))
                         (if verify-only?
                             (let ((proto (vm-compile-form f glob-env)))
                               (loop (cdr fs) 'VERIFIED))
                             (if (%vm-uses-dynamic-macro? f glob-env)
                                 (loop (cdr fs) (eval f glob-env))
                                 (let ((compiled (guard (ex (else (list '%vm-compile-fallback ex)))
                                                   (list '%vm-compiled (vm-compile-form f glob-env)))))
                                   (let ((v (if (eq? (car compiled) '%vm-compiled)
                                                (vm-run (cadr compiled) glob-env fuel)
                                                (eval f glob-env))))
                                     (loop (cdr fs) v))))))))))))
      (%eval-set-foreign-apply-hook! #f)
      res)))

(define (vm-main)
  (let* ((parsed (cli-parse-interpreter-args (command-line) 'vm 'vm))
         (mode (cli-opts-input-mode parsed))
         (target (cli-opts-target parsed))
         (quiet? (cli-opts-quiet? parsed))
         (no-print? (cli-opts-no-print? parsed))
         (fuel-opt (cli-opts-fuel-limit parsed))
         (fuel (if (eq? fuel-opt 'default) *vm-default-fuel* fuel-opt))
         (verify-only? (cli-opts-verify-only? parsed))
         (max-stack (cli-opts-max-stack parsed)))
    (set-car! *vm-no-print-result* no-print?)
    (cond
      ((eq? mode 'help)
       (cli-print-vm-help))
      ((eq? mode 'version)
       (cli-print-version "ULisp Bytecode VM 2.0 (x86-64)"))
      ((eq? mode 'error)
       (cli-stderr-line target)
       (exit 1))
      (else
       (if max-stack
           (vm-set-max-stack-size! max-stack))
       (cli-apply-runtime-env! parsed)
       (let* ((action-forms
               (cli-collect-action-forms (cli-opts-actions parsed) %vm-read-all-from-port "ulisp-vm"))
              (main-forms
               (cond
                 ((eq? mode 'actions) '())
                 ((eq? mode 'file)
                  (let ((p (open-input-file target)))
                    (if (not p)
                        (begin
                          (cli-stderr-line (string-append "ulisp-vm: failed to open file: " target))
                          (exit 1)))
                    (let ((fs (%vm-read-all-from-port p)))
                      (close-input-port p)
                      fs)))
                 (else
                  (%vm-read-all-from-port (current-input-port)))))
              (forms (append action-forms main-forms)))
         (if (null? forms)
             (begin
               (if (not quiet?)
                   (display "ulisp-vm: No input expressions provided.\n"))
               0)
             (let* ((glob-env (%vm-make-global-env))
                    (res (%vm-eval-forms-incremental forms glob-env fuel verify-only?)))
               (if (not quiet?)
                   (begin
                     (display "=> Result: ")
                     (write res)
                     (newline))
                   (if (not (car *vm-no-print-result*))
                       (begin
                         (write res)
                         (newline))))
               (flush-output-port)
               0)))))))

(vm-main)
