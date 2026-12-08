;;; =======================================================================
;;; Axiom Profiler-Driven Verified LIR Patch Pipeline E2E Test Suite
;;; Issue #1043 / Phase F6 / DSN-33-46 §4, §6
;;; Covers:
;;;   1. Hot function LIR extraction (axiom-extract-hot-lir-functions &
;;;      proof-dump-hot-lir-file)
;;;   2. 5-Stage End-to-End Verified Superopt Pipeline:
;;;      Prefilter (F5) -> TCB Kernel (F1-F4) -> *proof-seal-cap* Sealing ->
;;;      Pass 133 (lir-peephole-optimize) Safe Replacement ->
;;;      x86-64 ELF ASM & C99 Backend Transparent Lowering
;;;   3. ICU-style equiv-proof v2 loop patch sealing & application
;;;   4. Fail-Closed Rejections (100% original IR preservation):
;;;      - Mis-optimization rejected at Stage 2 Prefilter
;;;      - Managed opcode / :secret branch rejected at Stage 3 Security Check
;;;      - CWE-807 forged %proof-seal injection blocked
;;;      - CWE-345 original IR mismatch blocked
;;;      - CWE-22 unsafe path traversal / shell metacharacters blocked
;;;      - File bundle --apply-verified-patch round-trip verified
;;; =======================================================================

(test-begin "Axiom Profiler-Driven Verified LIR Patch Superopt Pipeline (#1043)")

(define (%so-lines-contain? lines substr)
  (let ((nlen (string-length substr)))
    (let loop ((ls lines))
      (if (null? ls)
          #f
          (let* ((s (car ls))
                 (slen (string-length s)))
            (if (let scan ((i 0))
                  (cond
                    ((> (+ i nlen) slen) #f)
                    ((string=? (substring s i (+ i nlen)) substr) #t)
                    (else (scan (+ i 1)))))
                #t
                (loop (cdr ls))))))))

(define (%so-capture-x86 prog)
  (let ((box (vector '())))
    (with-emit-line-sink
      (lambda (line) (vector-set! box 0 (cons line (vector-ref box 0))))
      (lambda () (emit-x86-64 prog 'none)))
    (reverse (vector-ref box 0))))

(define (%so-capture-c prog)
  (let ((box (vector '())))
    (with-emit-line-sink
      (lambda (line) (vector-set! box 0 (cons line (vector-ref box 0))))
      (lambda () (emit-c prog 'none)))
    (reverse (vector-ref box 0))))

;;; -----------------------------------------------------------------------
;;; Group 1: Hot Function Extraction & CWE-22 Safe Dump Path Checks
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: Hot Function L_lir_core Extraction & CWE-22 Checks ---\n")

(let* ((orig-body '((%mov %rax %rdi) (%add %rax %rdi) (%return)))
       (cold-body '((%mov %rax 42) (%return)))
       (prog (list '%lir-program
                   '(strings ())
                   '(stackmaps ())
                   (list '%lir-functions
                         (list '%lir-function 'hot_mul2 '(params (%rdi)) '(frame-size 0) (cons 'body orig-body))
                         (list '%lir-function 'cold_helper '(params ()) '(frame-size 0) (cons 'body cold-body)))
                   '(%lir-main (frame-size 0) (body (%mov %rax 0) (%return)))))
       (one-fn (axiom-extract-hot-lir-functions prog 'hot_mul2))
       (all-fns (axiom-extract-hot-lir-functions prog #f)))
  (assert-equal "1.1a extracted single hot function count=1" 1 (length one-fn))
  (assert-equal "1.1b extracted hot fn name is hot_mul2" 'hot_mul2 (cadr (assq 'name (cdr (car one-fn)))))
  (assert-equal "1.1c extracted hot body matches orig-body" orig-body (cadr (assq 'insts (cdr (car one-fn)))))
  (assert-equal "1.2 extracted all functions count=2" 2 (length all-fns))
  (assert-false "1.3a CWE-22 traversal rejected on --dump-hot-lir"
                (proof-dump-hot-lir-file prog "../evil.lir" 'hot_mul2))
  (assert-false "1.3b shell metacharacter rejected on --apply-verified-patch"
                (proof-apply-verified-patch-file "build/patch;rm.scm"))
  (assert-false "1.3c CWE-22 traversal rejected on --apply-verified-patch"
                (proof-apply-verified-patch-file "../../etc/passwd")))

;;; -----------------------------------------------------------------------
;;; Group 2: 5-Stage E2E Superopt Pipeline -> Pass 133 -> x86-64 / C99 Backends
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: 5-Stage Verified Superopt E2E -> Pass 133 -> Backends ---\n")

(axiom-reset-verified-patches!)
(axiom-register-patch-prefilter! axiom-vm-prefilter)

(let* ((orig-body '((%mov %rax %rdi) (%add %rax %rdi) (%return)))
       (opt-body  '((%mov %rax %rdi) (%shl %rax 1) (%return)))
       (bundle `(verified-lir-patch
                  (fn hot_mul2)
                  (obs-spec sysv-amd64-obs)
                  (orig ,orig-body)
                  (opt ,opt-body)
                  (cert #f)
                  (frame-bytes 0)))
       (seal-res (axiom-verify-and-seal-patch-bundle bundle))
       (prog (list '%lir-program
                   '(strings ())
                   '(stackmaps ())
                   (list '%lir-functions
                         (list '%lir-function 'hot_mul2 '(params (%rdi)) '(frame-size 0) (cons 'body orig-body)))
                   '(%lir-main (frame-size 0) (body (%mov %rax 0) (%return))))))
  (assert-equal "2.1a 5-stage verification returns 'sealed" 'sealed (car seal-res))
  (assert-true  "2.1b minted seal carries *proof-seal-cap* & :equiv-verified"
                (and (proof-valid-seal? (caddr seal-res))
                     (proof-seal-has-attr? (caddr seal-res) ':equiv-verified)))
  (let* ((after-p133 (lir-peephole-optimize prog))
         (fns-clause (assq '%lir-functions (cdr after-p133)))
         (patched-fn (cadr fns-clause))
         (patched-body (cdr (assq 'body (cddr patched-fn))))
         (x86-lines (%so-capture-x86 after-p133))
         (c-lines   (%so-capture-c after-p133)))
    (assert-equal "2.2 Pass 133 applied verified opt-body to hot_mul2" opt-body patched-body)
    (assert-true  "2.3a x86-64 backend emitted hot_mul2 assembly cleanly"
                  (and (pair? x86-lines) (%so-lines-contain? x86-lines "hot_mul2")))
    (assert-true  "2.3b x86-64 assembly reflects shift optimization (shl)"
                  (%so-lines-contain? x86-lines "shl"))
    (assert-true  "2.4 C99 backend lowered patched IR cleanly"
                  (and (pair? c-lines) (%so-lines-contain? c-lines "hot_mul2")))))

;; 2.5 ICU-style equiv-proof v2 loop patch sealing & application
(axiom-reset-verified-patches!)
(let* ((orig-loop
        '((%label L_entry)
          (%mov %rax 0)
          (%label L_loop_head)
          (%cmp %rcx 0)
          (%jump-cond je L_exit)
          (%label L_reload_point)
          (%load %r8 %rsp -8)
          (%add %rax %r8)
          (%sub %rcx 1)
          (%jump L_loop_head)
          (%label L_exit)
          (%ret)))
       (opt-loop
        '((%label R_entry)
          (%mov %rax 0)
          (%load %r8 %rsp -8)
          (%label R_loop_head)
          (%cmp %rcx 0)
          (%jump-cond je R_exit)
          (%load %r10 %rsp -8)
          (%cmp %r8 %r10)
          (%jump-cond jne R_fallback)
          (%add %rax %r8)
          (%sub %rcx 1)
          (%jump R_loop_head)
          (%label R_fallback)
          (%load %r8 %rsp -8)
          (%add %rax %r8)
          (%sub %rcx 1)
          (%jump R_loop_head)
          (%label R_exit)
          (%ret)))
       (proof-v2
        '(equiv-proof
           (target-fn "icu_hot_loop")
           (matching-points
             ((L_entry R_entry) (relation (equal-machine-state? L R)))
             ((L_loop_head R_loop_head)
              (relation (and (= L.%rax R.%rax)
                             (= L.%rcx R.%rcx)
                             (= R.%r8 (load64 L.mem (%mem %rsp -8)))
                             (mem-eq-outside-scratch? L.mem R.mem))))
             ((L_reload_point R_fallback)
              (relation (and (= L.%rax R.%rax)
                             (= L.%rcx R.%rcx)
                             (mem-eq-outside-scratch? L.mem R.mem))))
             ((L_exit R_exit)
              (relation (and (= L.%rax R.%rax)
                             (mem-eq-outside-scratch? L.mem R.mem)))))
           (obs-spec sysv-amd64-obs)))
       (bundle `(verified-lir-patch
                  (fn icu_hot_loop)
                  (obs-spec sysv-amd64-obs)
                  (orig ,orig-loop)
                  (opt ,opt-loop)
                  (cert ,proof-v2)
                  (frame-bytes 64)))
       (seal-res (axiom-verify-and-seal-patch-bundle bundle))
       (prog (list '%lir-program
                   (list '%lir-functions
                         (list '%lir-function 'icu_hot_loop '(params ()) '(frame-size 64) (cons 'body orig-loop)))
                   '(%lir-main (frame-size 0) (body (%return)))))
       (applied (axiom-apply-verified-patches prog))
       (new-body (cdr (assq 'body (cddr (cadr (assq '%lir-functions (cdr applied))))))))
  (assert-equal "2.5a ICU equiv-proof v2 bundle sealed cleanly" 'sealed (car seal-res))
  (assert-equal "2.5b applied patched loop body matches opt-loop" opt-loop new-body))

;;; -----------------------------------------------------------------------
;;; Group 3: Fail-Closed Security & Integrity Rejections
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Fail-Closed Security, Forged Seal & IR Mismatch Defenses ---\n")

(axiom-reset-verified-patches!)
(reset-diagnostic-state!)
(set-diagnostic-format-mode! 'sexpr)

;; 3.1 Mis-optimization caught fast by Reference VM Prefilter
(let* ((bad-bundle '(verified-lir-patch
                      (fn bad_arith)
                      (obs-spec sysv-amd64-obs)
                      (orig ((%mov %rax %rdi) (%add %rax 1) (%return)))
                      (opt  ((%mov %rax %rdi) (%or  %rax 1) (%return)))
                      (cert #f)
                      (frame-bytes 0)))
       (res (axiom-verify-and-seal-patch-bundle bad-bundle)))
  (assert-equal "3.1a buggy patch rejected at Stage 2 Prefilter" 'rejected (car res))
  (assert-equal "3.1b rejection reason is prefilter-rejected" 'prefilter-rejected (cadr res))
  (assert-equal "3.1c registry remains empty" '() (axiom-verified-patches-list)))

;; 3.2 Managed opcode & :secret branch caught by Phase F4 security check
(let* ((gc-bundle '(verified-lir-patch
                     (fn bad_gc)
                     (obs-spec sysv-amd64-obs)
                     (orig ((%mov %rax %rdi) (%return)))
                     (opt  ((%managed-safepoint-poll) (%mov %rax %rdi) (%return)))
                     (cert #f)
                     (frame-bytes 0)))
       (sec-bundle '(verified-lir-patch
                      (fn bad_ct)
                      (obs-spec sysv-amd64-obs)
                      (orig ((%cmp %rdi %rsi) (%jump-cond jne L1) (%mov %rax 0) (%return)
                             (%label L1) (%mov %rax 1) (%return)))
                      (opt  ((%cmp %rdi %rsi) (%jump-cond je L2) (%mov %rax 1) (%return)
                             (%label L2) (%mov %rax 0) (%return)))
                      (cert #f)
                      (secret-regs (%rdi %rsi))
                      (frame-bytes 0)))
       (r-gc  (axiom-verify-and-seal-patch-bundle gc-bundle))
       (r-sec (axiom-verify-and-seal-patch-bundle sec-bundle)))
  (assert-equal "3.2a managed opcode rejected" 'rejected (car r-gc))
  (assert-equal "3.2b reason is security-violation" 'security-violation (cadr r-gc))
  (assert-equal "3.2c secret-branch rejected despite equivalence" 'rejected (car r-sec))
  (assert-equal "3.2d reason is security-violation" 'security-violation (cadr r-sec))
  (assert-equal "3.2e registry remains empty" '() (axiom-verified-patches-list)))

;; 3.3 CWE-807 forged %proof-seal injection blocked at apply stage -> original IR untouched
(let* ((orig-body '((%mov %rax %rdi) (%add %rax 1) (%return)))
       (opt-body  '((%mov %rax 999) (%return)))
       (fake-cap  (make-vector 1 '%proof-seal-cap))
       (fake-seal (list '%proof-seal fake-cap '(:equiv-verified :total-equiv) opt-body))
       (prog (list '%lir-program
                   (list '%lir-functions
                         (list '%lir-function 'target_fn '(params (%rdi)) '(frame-size 0) (cons 'body orig-body)))
                   '(%lir-main (frame-size 0) (body (%return)))))
       (res (axiom-apply-patch-list-checked prog (list (list 'target_fn orig-body opt-body fake-seal)))))
  (assert-equal "3.3a forged seal blocked at apply stage (CWE-807)" 'rejected (car res))
  (assert-equal "3.3b reason is forged-seal" 'forged-seal (cadr res))
  (assert-equal "3.3c original IR completely preserved" prog (list-ref res 3)))

;; 3.4 CWE-345 original IR mismatch blocked -> original IR untouched
(axiom-reset-verified-patches!)
(let* ((orig-expected '((%mov %rax %rdi) (%add %rax %rdi) (%return)))
       (opt-body      '((%mov %rax %rdi) (%shl %rax 1) (%return)))
       (seal-res (axiom-verify-and-seal-patch-bundle
                  `(verified-lir-patch (fn target_fn) (obs-spec sysv-amd64-obs)
                                       (orig ,orig-expected) (opt ,opt-body) (cert #f) (frame-bytes 0))))
       (different-prog
        (list '%lir-program
              (list '%lir-functions
                    (list '%lir-function 'target_fn '(params (%rdi)) '(frame-size 0)
                          (cons 'body '((%mov %rax %rdi) (%add %rax 3) (%return)))))
              '(%lir-main (frame-size 0) (body (%return)))))
       (chk (axiom-apply-patch-list-checked different-prog (axiom-verified-patches-list))))
  (assert-equal "3.4a legitimate seal obtained" 'sealed (car seal-res))
  (assert-equal "3.4b IR mismatch rejected (CWE-345)" 'rejected (car chk))
  (assert-equal "3.4c reason is orig-ir-mismatch" 'orig-ir-mismatch (cadr chk))
  (assert-equal "3.4d mismatched program untouched by axiom-apply-verified-patches"
                different-prog (axiom-apply-verified-patches different-prog)))

;;; -----------------------------------------------------------------------
;;; Group 4: File-Based Bundle Round-Trip (--dump-hot-lir / --apply-verified-patch)
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: File Bundle --dump-hot-lir & --apply-verified-patch Round-Trip ---\n")

(axiom-reset-verified-patches!)
(let* ((patch-path "build/test_1043_verified_patch.scm")
       (dump-path  "build/test_1043_hot_lir.scm")
       (orig-body '((%mov %rax %rdi) (%add %rax %rdi) (%return)))
       (opt-body  '((%mov %rax %rdi) (%shl %rax 1) (%return)))
       (prog (list '%lir-program
                   (list '%lir-functions
                         (list '%lir-function 'file_hot_fn '(params (%rdi)) '(frame-size 0) (cons 'body orig-body)))
                   '(%lir-main (frame-size 0) (body (%return))))))
  (let ((out-p (open-output-file patch-path)))
    (write `(verified-lir-patch
              (fn file_hot_fn)
              (obs-spec sysv-amd64-obs)
              (orig ,orig-body)
              (opt ,opt-body)
              (cert #f)
              (frame-bytes 0))
           out-p)
    (newline out-p)
    (close-output-port out-p))
  (assert-true "4.1a proof-dump-hot-lir-file succeeds cleanly"
               (proof-dump-hot-lir-file prog dump-path 'file_hot_fn))
  (assert-true "4.1b proof-apply-verified-patch-file verifies & seals bundle"
               (proof-apply-verified-patch-file patch-path))
  (let* ((patched (axiom-apply-verified-patches prog))
         (p-body (cdr (assq 'body (cddr (cadr (assq '%lir-functions (cdr patched))))))))
    (assert-equal "4.2 file bundle patch applied identically" opt-body p-body))
  (assert-true "4.3 AXIOM-PATCH-FAIL SAST rule registered"
               (and (lookup-sast-rule 'AXIOM-PATCH-FAIL) #t)))

(axiom-reset-verified-patches!)
(axiom-register-patch-prefilter! #f)

;;; -----------------------------------------------------------------------
;;; Group 5: Stage 5b Statistical Hardware Benchmark Significance Gate (#1062)
;;; -----------------------------------------------------------------------
(display "\n--- Group 5: Stage 5b Hardware Benchmark Significance Gate (#1062) ---\n")

(let ((orig-body '((%mov %rax %rdi) (%add %rax %rdi) (%return)))
      (opt-body  '((%mov %rax %rdi) (%shl %rax 1) (%return)))
      (prog (list '%lir-program
                  (list '%lir-functions
                        (list '%lir-function 'bench_hot_fn '(params (%rdi)) '(frame-size 0)
                              (cons 'body '((%mov %rax %rdi) (%add %rax %rdi) (%return)))))
                  '(%lir-main (frame-size 0) (body (%return))))))
  ;; 5.1 Statistically significant speedup (>= 5 samples, >= 2% speedup, t >= 2) -> accepted & applied
  (axiom-reset-verified-patches!)
  (axiom-reset-benchmark-gate!)
  (axiom-register-benchmark-gate!
   '(benchmark-gate
      (min-samples 5)
      (min-speedup-pct 5)
      (min-t-stat 2)
      (samples ((bench_hot_fn (1000 1005 998 1002 1001) (800 804 796 801 799))))))
  (let ((res-ok (axiom-verify-and-seal-patch-bundle
                 (list 'verified-lir-patch
                       (list 'fn 'bench_hot_fn)
                       (list 'obs-spec 'sysv-amd64-obs)
                       (list 'orig orig-body)
                       (list 'opt opt-body)
                       (list 'cert #f)
                       (list 'frame-bytes 0)))))
    (assert-equal "5.1a significant benchmark speedup seals patch" 'sealed (car res-ok))
    (assert-equal "5.1b sealed patch applied to IR"
                  opt-body
                  (cdr (assq 'body (cddr (cadr (assq '%lir-functions (cdr (axiom-apply-verified-patches prog)))))))))

  ;; 5.2 High variance / within measurement noise (equiv-verified passes, Stage 5b rejects!)
  (axiom-reset-verified-patches!)
  (axiom-register-benchmark-gate!
   '(benchmark-gate
      (min-samples 5)
      (min-speedup-pct 2)
      (min-t-stat 2)
      (samples ((bench_hot_fn (900 1100 950 1050 1000) (880 1090 930 1040 960))))))
  (let ((res-noisy (axiom-verify-and-seal-patch-bundle
                    (list 'verified-lir-patch
                          (list 'fn 'bench_hot_fn)
                          (list 'obs-spec 'sysv-amd64-obs)
                          (list 'orig orig-body)
                          (list 'opt opt-body)
                          (list 'cert #f)
                          (list 'frame-bytes 0)))))
    (assert-equal "5.2a noisy within-margin patch rejected despite :equiv-verified" 'rejected (car res-noisy))
    (assert-equal "5.2b reason is benchmark-gate-failed" 'benchmark-gate-failed (cadr res-noisy))
    (assert-equal "5.2c detail is benchmark-not-significant" 'benchmark-not-significant (cadr (list-ref res-noisy 3)))
    (assert-true  "5.2d noisy patch NOT added to verified patch registry" (null? (axiom-verified-patches-list))))

  ;; 5.3 Performance regression rejected
  (axiom-reset-verified-patches!)
  (let ((reg-res (axiom-evaluate-benchmark-gate
                  'bench_hot_fn '(500 502 498 501 499) '(560 562 558 561 559) 5 2 2)))
    (assert-equal "5.3a performance regression rejected" 'rejected (car reg-res))
    (assert-equal "5.3b reason is benchmark-regression" 'benchmark-regression (cadr reg-res)))

  ;; 5.4 Insufficient sample count (< 5) rejected
  (let ((insuf-res (axiom-evaluate-benchmark-gate
                    'bench_hot_fn '(1000 1001 999) '(800 801 799) 5 2 2)))
    (assert-equal "5.4a insufficient sample count rejected" 'rejected (car insuf-res))
    (assert-equal "5.4b reason is benchmark-insufficient-samples" 'benchmark-insufficient-samples (cadr insuf-res)))

  ;; 5.5 Monotonic clock measurement smoke test + file loader + CWE-22 path defense
  (let* ((gate-path "build/test_1062_bench_gate.scm")
         (out-p (open-output-file gate-path)))
    (write '(benchmark-gate
              (min-samples 5)
              (min-speedup-pct 5)
              (min-t-stat 2)
              (samples ((bench_hot_fn (1200 1205 1195 1202 1198) (900 905 895 902 898)))))
           out-p)
    (newline out-p)
    (close-output-port out-p)
    (axiom-reset-benchmark-gate!)
    (axiom-reset-verified-patches!)
    (let* ((t0 (current-jiffy))
           (ld-res (axiom-load-benchmark-gate-file! gate-path))
           (t1 (current-jiffy))
           (bad-path (axiom-load-benchmark-gate-file! "../../etc/passwd"))
           (bad-ch (axiom-load-benchmark-gate-file! "build/gate;id.scm")))
      (assert-equal "5.5a safe --benchmark-gate file loads cleanly" 'loaded (car ld-res))
      (assert-true  "5.5b monotonic jiffy timer works without negative delta" (>= (- t1 t0) 0))
      (assert-equal "5.5c CWE-22 path traversal rejected" 'AXIOM-BENCH-PATH (cadr bad-path))
      (assert-equal "5.5d shell metacharacter path rejected" 'AXIOM-BENCH-PATH (cadr bad-ch)))))

(axiom-reset-benchmark-gate!)
(axiom-reset-verified-patches!)
(axiom-register-patch-prefilter! #f)

(test-end)
