;;; =======================================================================
;;; E2E Security Test Suite: Futamura Triad Multi-Layer Defenses
;;; (CWE-94 / 95 / 78 / 22 / 400 / 119 / 787 / 617)
;;; Conforms to DSN-33-43 §7, §8.2 & Issue #1011
;;; =======================================================================

(test-begin "Futamura Triad Multi-Layer Security E2E (DSN-33-43 Phase I4-6 / #1011)")

(case-a-install-lir-vm-runner!)
(register-case-a-cogen-spec! (make-scheme-cogen-interp-spec))

;;; -----------------------------------------------------------------------
;;; Group 1: Privilege Separation, CSP Boundary & Path Safety
;;;          (CWE-94 / CWE-95 / CWE-78 / CWE-22)
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: Privilege Separation, CSP & Path Safety (CWE-94/95/78/22) ---\n")

;; 1.1 Immutable R7RS <environment> rejection (CWE-94 / CWE-95)
(let ((immut-env (case-a-make-r7rs-env '((x . 10) (y . 20)) #f 'triad-immutable)))
  (let ((err-def (case-a-compositional-eval '(define evil 1) immut-env 'tier2))
        (err-set (case-a-compositional-eval '(set! x 99) immut-env 'tier2))
        (err-syn (case-a-compositional-eval '(define-syntax m (syntax-rules () ((_ a) a))) immut-env 'tier2)))
    (assert-true "1.1a immutable <environment> blocks define"
                 (and (case-a-error? err-def)
                      (eq? (case-a-error-code err-def) 'immutable-environment)))
    (assert-true "1.1b immutable <environment> blocks set!"
                 (and (case-a-error? err-set)
                      (eq? (case-a-error-code err-set) 'immutable-environment)))
    (assert-true "1.1c immutable <environment> blocks define-syntax"
                 (and (case-a-error? err-syn)
                      (eq? (case-a-error-code err-syn) 'immutable-environment)))))

;; 1.2 stage-csp-valid? cross-stage closure rejection across Case-A & Case-C (CWE-94/95)
(let* ((bad-env (list (cons 'host-proc (lambda (x) (+ x 1)))))
       (err-a (case-a-compositional-eval '(stage-lift host-proc) bad-env 'tier2))
       (err-c (case-c-offline-futamura-cogen-eval '(stage-lift host-proc) bad-env)))
  (assert-true "1.2a Case-A rejects raw host closure crossing Later boundary (stage-csp-error)"
               (case-a-error? err-a))
  (assert-true "1.2b Case-C rejects raw host closure crossing Later boundary (stage-csp-error)"
               (case-a-error? err-c))
  (assert-true "1.2c csp-valid-lift-target? returns #f for host procedure and #t for integer"
               (and (not (csp-valid-lift-target? (lambda (x) x)))
                    (csp-valid-lift-target? 42))))

;; 1.3 Zero Shell Invocation & path traversal rejection (CWE-78 / CWE-22)
(let ((orig-abort (car *compiler-abort-on-error*))
      (orig-suppress (car *compiler-suppress-diagnostics*)))
  (set-car! *compiler-abort-on-error* #f)
  (set-car! *compiler-suppress-diagnostics* #t)
  (assert-equal "1.3a cogen-validate-path rejects ';' shell metachar (CWE-78)"
                'unsafe-path-char
                (cogen-validate-path "bad;rm -rf /"))
  (assert-equal "1.3b cogen-validate-path rejects '|' pipe metachar (CWE-78)"
                'unsafe-path-char
                (cogen-validate-path "bad|cat"))
  (assert-equal "1.3c cogen-validate-path rejects '$' expansion metachar (CWE-78)"
                'unsafe-path-char
                (cogen-validate-path "bad$HOME"))
  (assert-true "1.3d cogen-validate-output-path rejects '..' traversal (CWE-22)"
               (memq (cogen-validate-output-path "../etc/passwd")
                     '(suspicious-path-sequence path-traversal-attempt)))
  (set-car! *compiler-abort-on-error* orig-abort)
  (set-car! *compiler-suppress-diagnostics* orig-suppress))

(assert-true "1.3e sbi-make-warm-cache rejects '..' traversal (CWE-22)"
             (guard (ex (else #t))
               (sbi-make-warm-cache "../evil_sbi_dir")
               #f))

;;; -----------------------------------------------------------------------
;;; Group 2: 4-Layer Resource Exhaustion Bounds (CWE-400)
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: 4-Layer Resource Bounds (CWE-400) ---\n")

;; 2.1 Stage-Poly / CTFE & LIR VM bounds (Case-A)
(let ((inf-expr '(letrec ((spin (lambda (n) (spin (+ n 1)))))
                   (spin (stage-later 0)))))
  (let ((t1 (case-a-compositional-eval inf-expr '() 'tier1 '((fuel . 40) (depth . 24))))
        (t2 (case-a-compositional-eval inf-expr '() 'tier2 '((fuel . 40) (depth . 24))))
        (t3 (case-a-compositional-eval inf-expr '() 'tier3-vm '((vm-fuel . 150)))))
    (assert-true "2.1a Case-A Tier-1 stops infinite recursion on CTFE fuel/depth bound"
                 (and (case-a-error? t1)
                      (memq (case-a-error-code t1) '(ctfe-fuel-exhausted ctfe-depth-overflow))))
    (assert-true "2.1b Case-A Tier-2 stops infinite recursion on residual fuel/depth bound"
                 (and (case-a-error? t2)
                      (memq (case-a-error-code t2) '(fuel-exhausted depth-limit-exceeded))))
    (assert-true "2.1c Case-A Tier-3 <lir-vm> traps infinite recursion on vm-fuel bound"
                 (and (case-a-error? t3)
                      (eq? (case-a-error-code t3) 'lir-vm-trap)))))

;; 2.2 Direct Cogen depth bound (Case-C)
(let ((orig-abort (car *compiler-abort-on-error*))
      (orig-suppress (car *compiler-suppress-diagnostics*))
      (deep-ast (let loop ((n 0) (acc 1))
                  (if (>= n (+ *cogen-max-recursion-depth* 5))
                      acc
                      (loop (+ n 1) (list '+ 1 acc)))))
      (gfd (gfd-empty)))
  (set-car! *compiler-abort-on-error* #f)
  (set-car! *compiler-suppress-diagnostics* #t)
  (assert-equal "2.2 Case-C cogen-lower-ast stops at *cogen-max-recursion-depth*"
                'depth-limit-exceeded
                (cogen-lower-ast deep-ast (make-scheme-cogen-interp-spec) gfd 'tagging 0))
  (set-car! *compiler-abort-on-error* orig-abort)
  (set-car! *compiler-suppress-diagnostics* orig-suppress))

;; 2.3 Meta-Tracing JIT trace length & guard count bounds (Case-B)
(begin
  (case-b-reset!)
  (start-recording! 'pc_triad_len)
  (let loop ((i 0))
    (when (< i (+ *jit-max-trace-length* 4))
      (trace-record! '%add 'r0 'r0 1)
      (loop (+ i 1))))
  (%jit-merge-point-runtime 'pc_triad_len '())
  (assert-true "2.3a Case-B aborts runaway trace exceeding *jit-max-trace-length*"
               (not (jit-recording?)))

  (case-b-reset!)
  (start-recording! 'pc_triad_guard)
  (let loop ((i 0))
    (when (< i (+ *jit-max-guard-count* 2))
      (%jit-guard-type-runtime 7 'fixnum 'bail_triad)
      (loop (+ i 1))))
  (assert-true "2.3b Case-B aborts trace exceeding *jit-max-guard-count*"
               (not (jit-recording?))))

;;; -----------------------------------------------------------------------
;;; Group 3: Memory Safety, W^X Protection & Lossless Deopt
;;;          (CWE-119 / CWE-787 / CWE-617)
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Memory Safety, W^X & Lossless Deopt (CWE-119/787/617) ---\n")

;; 3.1 <lir-vm> NULL page memory safety trap (CWE-119)
(let* ((null-prog
        (list '%lir-program
              '(strings ())
              '(stackmaps ())
              '(%lir-functions)
              (list '%lir-main
                    '(frame-size 32)
                    '(body (%mov %tmp2 0)
                           (%load %ret %tmp2 0)
                           (%return)))))
       (vm-res (eval-lir-program-scheme-checked null-prog)))
  (assert-true "3.1 <lir-vm> traps NULL page load (CWE-119)"
               (and (pair? vm-res) (eq? (car vm-res) 'trap))))

;; 3.2 JIT buffer W^X enforcement & size bound (CWE-119 / CWE-787)
(let* ((trace '(%trace-loop
                (%pc pc_triad_wx)
                (%body ((%trace-loop-entry pc_triad_wx)
                        (%add r0 2 3)
                        (%trace-loop-jump pc_triad_wx)))))
       (lir-prog (trace->lir-program trace))
       (mcode-bv (trace->x86-machine-code trace))
       (buf (make-jit-buffer 'pc_triad_wx lir-prog mcode-bv)))
  (assert-true "3.2a JIT native buffer bounded by *max-jit-buffer-size*"
               (and (bytevector? mcode-bv)
                    (> (bytevector-length mcode-bv) 0)
                    (<= (bytevector-length mcode-bv) *max-jit-buffer-size*)))
  (assert-equal "3.2b JIT buffer initially WRITABLE (never W+X)"
                *JIT-BUFFER-STATUS-WRITABLE*
                (jit-buffer-status buf))
  (jit-buffer-make-executable! buf)
  (assert-equal "3.2c JIT buffer transitions to EXECUTABLE (W^X)"
                *JIT-BUFFER-STATUS-EXECUTABLE*
                (jit-buffer-status buf))
  (jit-buffer-invalidate! buf)
  (assert-equal "3.2d JIT buffer transitions cleanly to INVALIDATED"
                *JIT-BUFFER-STATUS-INVALIDATED*
                (jit-buffer-status buf)))

;; 3.3 Lossless Deopt recovery & thrash blacklisting (CWE-617)
(let* ((poly-expr '(let loop ((i 0) (acc 0))
                     (if (< i 8)
                         (loop (+ i 1) (if (= i 5) (+ acc 0.5) (+ acc 1)))
                         acc)))
       (stats (case-b-meta-tracing-jit-eval-with-stats poly-expr)))
  (assert-true "3.3a speculative fixnum->flonum mismatch triggers Deopt"
               (>= (cdr (assq 'deopt-count stats)) 1))
  (assert-equal "3.3b lossless Deopt fallback preserves exact value = 7.5"
                7.5
                (cdr (assq 'result stats))))

(begin
  (reset-deopt-runtime!)
  (let* ((v-defs (list (cons 'vp (make-virtual-pair 'r0 'r1))))
         (snap (make-deopt-snapshot 'pc_triad_deopt '((v . vp)) v-defs))
         (_ (register-deopt-snapshot! 'lbl_triad_0 snap))
         (mstate '((r0 . 11) (r1 . 22)))
         (res (trigger-guard-deopt! 'pc_triad_deopt 'lbl_triad_0 mstate
                                    (lambda (pc lbl frame blk?) frame))))
    (assert-equal "3.3c Deopt rematerializes virtual pair (11 . 22)"
                  (cons 11 22)
                  (cdr (assq 'v res)))
    (trigger-guard-deopt! 'pc_triad_deopt 'lbl_triad_0 mstate #f)
    (trigger-guard-deopt! 'pc_triad_deopt 'lbl_triad_0 mstate #f)
    (assert-true "3.3d Deopt thrash counter blacklists unstable trace PC"
                 (deopt-blacklisted? 'pc_triad_deopt))))

(assert-report)
