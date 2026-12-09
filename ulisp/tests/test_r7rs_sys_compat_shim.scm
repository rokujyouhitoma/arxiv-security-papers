;;; =======================================================================
;;; E2E Test Suite: R7RS Compatibility Shims for driver.scm sys-* (#1069)
;;; Executed via ULISP_LOADER_COMPAT=1 ULISP_LOADER_TARGET=tests/test_r7rs_sys_compat_shim.scm
;;; =======================================================================

(define *compat-fails* 0)

(define (compat-check name cond-val)
  (if (not cond-val)
      (begin
        (set! *compat-fails* (+ *compat-fails* 1))
        (display "FAIL: ")
        (display name)
        (newline)
        (error "test_r7rs_sys_compat_shim check failed" name))))

;; 1. sys-getenv delegation to get-environment-variable
(compat-check "sys-getenv-hit"
              (equal? "compat-ok" (sys-getenv "ULISP_COMPAT_TEST_VAR")))
(compat-check "sys-getenv-miss"
              (eq? #f (sys-getenv "ULISP_COMPAT_UNSET_VAR_9999")))

;; 2. file-readable? R7RS fallback logic (as in compiler/driver.scm)
(define (compat-file-readable? path)
  (if (not (string? path))
      #f
      (if (and (procedure? sys-open) (procedure? sys-close))
          (let ((fd (sys-open path 0 0)))
            (if (>= fd 0)
                (begin (sys-close fd) #t)
                #f))
          (guard (ex (else #f))
            (if (and (procedure? file-exists?) (file-exists? path))
                (let ((p (open-input-file path)))
                  (if p
                      (begin (close-input-port p) #t)
                      #f))
                #f)))))

(compat-check "file-readable-existing"
              (compat-file-readable? "tests/test_r7rs_sys_compat_shim.scm"))
(compat-check "file-readable-missing"
              (not (compat-file-readable? "/nonexistent/ulisp_compat_missing.scm")))
(compat-check "file-readable-non-string"
              (not (compat-file-readable? #f)))

;; 3. sys-unlink R7RS delete-file shim & idempotency on missing path
(let ((tmp "build/compat_tmp_unlink.txt"))
  (let ((op (open-output-file tmp)))
    (display "compat\n" op)
    (close-output-port op))
  (compat-check "sys-unlink-created" (file-exists? tmp))
  (sys-unlink tmp)
  (compat-check "sys-unlink-removed" (not (file-exists? tmp)))
  (sys-unlink "build/compat_missing_unlink_9999.txt")
  (compat-check "sys-unlink-missing-noop" #t))

;; 4. sys-open/sys-close/sys-dup2/sys-chmod bound cleanly & -o guard condition
(compat-check "sys-chmod-bound" (not (procedure? sys-chmod)))
(compat-check "sys-redir-guard-detects-non-posix"
              (not (and (procedure? sys-open) (procedure? sys-dup2) (procedure? sys-close))))

;; 5. %make-vector shim used by compiler/frontend macro expander
(let ((v (%make-vector 5)))
  (compat-check "pct-make-vector-len"
                (and (vector? v) (= 5 (vector-length v)))))

;; 6. open-and-redirect-output-file! fail-closed guard on non-POSIX hosts
(define (compat-open-and-redirect cli-out-file abort-fn)
  (if (and cli-out-file (not (string=? cli-out-file "-")))
      (if (not (and (procedure? sys-open) (procedure? sys-dup2) (procedure? sys-close)))
          (abort-fn 1)
          'posix-redirected)
      'stdout-ok))

(compat-check "redirect-non-posix-file-fail-closed"
              (eq? 'aborted-1
                   (compat-open-and-redirect
                    "build/should_not_redirect.s"
                    (lambda (code) (if (= code 1) 'aborted-1 'wrong-code)))))
(compat-check "redirect-stdout-dash-allowed"
              (eq? 'stdout-ok
                   (compat-open-and-redirect "-" (lambda (code) 'unexpected-abort))))
(compat-check "redirect-no-outfile-allowed"
              (eq? 'stdout-ok
                   (compat-open-and-redirect #f (lambda (code) 'unexpected-abort))))

;; 7. compiler-abort-and-cleanup! secondary-exception safety guard
(define (compat-abort-cleanup out-path unlink-fn delete-fn exit-fn)
  (if (string? out-path)
      (cond
        ((and (procedure? unlink-fn) (not (null? unlink-fn)))
         (guard (ex (else #f)) (unlink-fn out-path)))
        ((and (procedure? delete-fn) (not (null? delete-fn))
              (procedure? file-exists?) (file-exists? out-path))
         (guard (ex (else #f)) (delete-fn out-path)))
        (else #f)))
  (exit-fn 1))

(compat-check "cleanup-swallows-secondary-unlink-error"
              (= 1
                 (compat-abort-cleanup
                  "build/nonexistent_abort_tmp.s"
                  (lambda (p) (error "simulated unlink failure" p))
                  #f
                  (lambda (code) code))))

(let ((tmp2 "build/compat_tmp_cleanup_err.txt"))
  (let ((op (open-output-file tmp2)))
    (display "cleanup\n" op)
    (close-output-port op))
  (compat-check "cleanup-swallows-secondary-delete-error"
                (= 1
                   (compat-abort-cleanup
                    tmp2
                    #f
                    (lambda (p) (error "simulated delete failure" p))
                    (lambda (code) code))))
  (if (file-exists? tmp2)
      (delete-file tmp2)))

(if (= *compat-fails* 0)
    'PASS
    'FAIL)
