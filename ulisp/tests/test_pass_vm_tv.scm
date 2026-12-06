;;; =======================================================================
;;; Test Suite: Per-Pass VM Translation Validation (--verify-each-pass-vm)
;;; Conforms to DSN-33-42, Issue #997
;;; =======================================================================

(test-begin "Per-Pass VM Translation Validation (--verify-each-pass-vm)")

;;; -----------------------------------------------------------------------
;;; Group 1: Positive Scheme Core LIR & MIR SSA Passes under TV
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: Positive Per-Pass VM TV on Core LIR & MIR SSA ---\n")

(init-default-pass-registry!)
(enable-verify-each-pass-vm! 8)
(assert-equal "1.1 verify-each-pass-vm-vectors enabled to 8"
              8
              (verify-each-pass-vm-vectors))

(let* ((sample-core
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions
           (%lir-function .calc (%arg0 %arg1)
             (frame-size 16)
             (body
              (%mov %ret %arg0)
              (%add %ret %arg1)
              (%imul %ret 2)
              (%cmp %arg0 0)
              (%jump-cond jg .L_pos)
              (%sub %ret 3)
              (%return %ret)
              (%label .L_pos)
              (%add %ret 5)
              (%return %ret))))
          (%lir-main
           (frame-size 0)
           (body
            (%mov %arg0 10)
            (%mov %arg1 4)
            (%direct-call .calc 0)
            (%return %ret)))))
       ;; Run SSA + MIR opt + Mach lowering + Branch Fusion + Peephole fixpoint via pass_manager
       (mir0 (run-single-pass (lookup-pass 'pass-132-mir-ssa) sample-core #f #f))
       (mir1 (run-single-pass (lookup-pass 'pass-132a-mir-sccp) mir0 #f #f))
       (mir2 (run-single-pass (lookup-pass 'pass-132a2-mir-gvn) mir1 #f #f))
       (mir3 (run-single-pass (lookup-pass 'pass-132a4-mir-licm) mir2 #f #f))
       (mir4 (run-single-pass (lookup-pass 'pass-132a3-mir-adce) mir3 #f #f))
       (mach (run-single-pass (lookup-pass 'pass-132b-lower-mir-to-mach) mir4 #f #f))
       (bf   (run-single-pass (lookup-pass 'pass-128-lir-branch-fusion) mach #f #f))
       (opt  (run-single-pass (lookup-pass 'pass-133-lir-peephole) bf #f #f)))
  (assert-true "1.2 Scheme LIR/MIR/Peephole chain completes under --verify-each-pass-vm=8"
               (and (pair? opt) (eq? (car opt) '%lir-program)))
  (assert-equal "1.3 Final TV-verified LIR evaluates identically to 33"
                33
                (eval-lir-program opt)))

;;; -----------------------------------------------------------------------
;;; Group 2: Positive C99 Programs under C99 -O2 Fixpoint Pipeline TV
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: Positive Per-Pass VM TV on C99 -> LIR -O2 Fixpoint ---\n")

(let* ((c-src1
        "int arith_fold(int a, int b) {
           int x = a * 3 + 7;
           int y = x - b;
           if (a > 5) return y + 10;
           return y - 10;
         }
         int main(void) { return arith_fold(6, 4); }")
       (lir1 (c99-compile-string-to-lir c-src1 "tv_c99_1.c"))
       (opt1 (run-c99-o2-fixpoint-pipeline lir1)))
  (assert-true "2.1 C99 arith_fold -O2 fixpoint passes TV without error"
               (and (pair? opt1) (eq? (car opt1) '%lir-program)))
  (assert-equal "2.2 C99 arith_fold evaluates to 31 after TV"
                31
                (eval-lir-program opt1)))

(let* ((c-src2
        "int loop_sum(int n) {
           int s = 0;
           int i = 0;
           if (n > 20) n = 20;
           for (i = 0; i < n; i = i + 1) s = s + i;
           return s;
         }
         int main(void) { return loop_sum(6); }")
       (lir2 (c99-compile-string-to-lir c-src2 "tv_c99_2.c"))
       (opt2 (run-c99-o2-fixpoint-pipeline lir2)))
  (assert-true "2.3 C99 loop_sum -O2 fixpoint passes TV without error"
               (and (pair? opt2) (eq? (car opt2) '%lir-program)))
  (assert-equal "2.4 C99 loop_sum(6) evaluates to 15 after TV"
                15
                (eval-lir-program opt2)))

;;; -----------------------------------------------------------------------
;;; Group 3: Negative Fault Injection Tests (TV Must Catch Miscompilations)
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Fault Injection Catching Miscompilations ---\n")

(let* ((orig-abort (car *compiler-abort-on-error*))
       (orig-suppress (car *compiler-suppress-diagnostics*))
       (orig-hook (car *pass-vm-tv-hook*))
       (last-tv-result (cons #f '()))
       (src-prog1
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions
           (%lir-function .f (%arg0)
             (frame-size 0)
             (body
              (%mov %ret %arg0)
              (%add %ret 1)
              (%return %ret))))
          (%lir-main
           (frame-size 0)
           (body
            (%mov %arg0 41)
            (%direct-call .f 0)
            (%return %ret)))))
       (buggy-const-desc
        (make-pass-descriptor
         'pass-133a-buggy-test
         "Injected Wrong Constant Bug"
         'lir
         2
         (lambda (prog)
           '(%lir-program
             (strings ())
             (stackmaps ())
             (%lir-functions
              (%lir-function .f (%arg0)
                (frame-size 0)
                (body
                 (%mov %ret %arg0)
                 (%add %ret 2)
                 (%return %ret))))
             (%lir-main
              (frame-size 0)
              (body
               (%mov %arg0 41)
               (%direct-call .f 0)
               (%return %ret)))))
         #f 'L_lir_core 'L_lir_core '() #f))
       (src-prog2
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions)
          (%lir-main
           (frame-size 0)
           (body
            (%mov %ret 10)
            (%return %ret)))))
       (buggy-ub-desc
        (make-pass-descriptor
         'pass-132a-buggy-ub
         "Injected New UB Bug"
         'middle
         2
         (lambda (prog)
           '(%lir-program
             (strings ())
             (stackmaps ())
             (%lir-functions)
             (%lir-main
              (frame-size 0)
              (body
               (%mov %ret 10)
               (%mov %tmp2 0)
               (%cqo)
               (%idiv %tmp2)
               (%return %ret)))))
         #f 'L_lir_core 'L_lir_core '() #f)))
  (set-car! *compiler-abort-on-error* #f)
  (set-car! *compiler-suppress-diagnostics* #t)
  (register-pass-vm-tv-hook!
   (lambda (pid s t n)
     (let* ((vecs (lir-vm-generate-tv-vectors n))
            (res (lir-vm-verify-entry-vectors! pid s t '%main vecs 100000)))
       (set-car! last-tv-result res)
       res)))

  (set-car! last-tv-result #f)
  (run-single-pass buggy-const-desc src-prog1 #f #f)
  (let ((err1 (car last-tv-result)))
    (assert-true "3.1 Fault injection return-value mismatch caught by run-single-pass TV"
                 (and (pair? err1) (>= (length err1) 4)))
    (assert-equal "3.2 Fault injection reports culprit pass-133a-buggy-test and return-value-mismatch"
                  '(pass-133a-buggy-test return-value-mismatch)
                  (list (list-ref err1 0) (list-ref err1 3))))

  (set-car! last-tv-result #f)
  (run-single-pass buggy-ub-desc src-prog2 #f #f)
  (let ((err2 (car last-tv-result)))
    (assert-true "3.3 Fault injection new UB caught by run-single-pass TV"
                 (and (pair? err2) (>= (length err2) 4)))
    (assert-equal "3.4 Fault injection reports culprit pass-132a-buggy-ub and new-ub-introduced"
                  '(pass-132a-buggy-ub new-ub-introduced)
                  (list (list-ref err2 0) (list-ref err2 3))))

  (register-pass-vm-tv-hook! orig-hook)
  (set-car! *compiler-abort-on-error* orig-abort)
  (set-car! *compiler-suppress-diagnostics* orig-suppress))

(disable-verify-each-pass-vm!)
(assert-false "3.5 disable-verify-each-pass-vm! clears active state"
              (verify-each-pass-vm-vectors))

(test-end)
(assert-report)
