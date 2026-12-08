;;; =======================================================================
;;; Test Suite: Trace Prefix Simulation, Interpreter Refinement & JIT Deopt
;;; Conforms to DSN-33-46 §3.1, §3.4, §4.1 & Issue #1061 (Phase V4-4)
;;; =======================================================================

(test-begin "Axiom Trace Prefix Simulation, Interpreter Refinement & JIT Deopt (#1061)")

;;; -----------------------------------------------------------------------
;;; Group 1: Non-Terminating TracePrefixSimulation & reactive-actor-obs
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: TracePrefixSimulation & reactive-actor-obs ---\n")

(let ((spec (lookup-obs-spec 'reactive-actor-obs)))
  (assert-true "1.1a reactive-actor-obs template registered"
               (axiom-valid-obs-spec? spec))
  (assert-true "1.1b trace-ops contains channel & yield primitives"
               (and (memq '%channel-send (obs-spec-trace-ops spec))
                    (memq '%channel-recv (obs-spec-trace-ops spec))
                    (memq '%yield (obs-spec-trace-ops spec))
                    #t)))

(let ((tp-ok (obs-spec-check-trace-prefix
              'reactive-actor-obs
              '((%channel-recv (10) (10)) (%channel-send (20) (20)))
              '((%channel-recv (10) (10)) (%channel-send (20) (20)))
              (lambda (x) x)))
      (tp-drop (obs-spec-check-trace-prefix
                'reactive-actor-obs
                '((%channel-recv (10) (10)) (%channel-send (20) (20)))
                '((%channel-recv (10) (10)))
                (lambda (x) x)))
      (tp-diff (obs-spec-check-trace-prefix
                'reactive-actor-obs
                '((%channel-recv (10) (10)) (%channel-send (20) (20)))
                '((%channel-recv (10) (10)) (%channel-send (21) (21)))
                (lambda (x) x))))
  (assert-true "1.2a matching reactive event trace prefix accepted" (car tp-ok))
  (assert-false "1.2b dropped event trace prefix rejected" (car tp-drop))
  (assert-false "1.2c modified event payload rejected" (car tp-diff)))

;; 1.3 Equivalent non-terminating actor event loop passes TracePrefixSimulation + TotalEquiv
(let* ((orig-actor
        '((%label L_loop)
          (%channel-recv %arg0)
          (%mov %rax %rdi)
          (%add %rax 1)
          (%add %rax 2)
          (%mov %rdi %rax)
          (%channel-send %arg0)
          (%yield)
          (%jump L_loop)))
       (opt-actor
        '((%label R_loop)
          (%channel-recv %arg0)
          (%mov %rax %rdi)
          (%add %rax 3)
          (%mov %rdi %rax)
          (%channel-send %arg0)
          (%yield)
          (%jump R_loop)))
       (proof-tp
        '(equiv-proof
           (target-fn "actor_dispatch_loop")
           (mode trace-prefix)
           (max-silent-steps 16)
           (matching-points
             ((L_loop R_loop)
              (relation (and (= L.%arg0 R.%arg0)
                             (= L.%rdi R.%rdi)
                             (mem-eq-outside-scratch? L.mem R.mem)))))
           (obs-spec reactive-actor-obs)))
       (sim-res (axiom-verify-trace-prefix-simulation proof-tp orig-actor opt-actor '()))
       (tot-res (axiom-equiv-verify-total 'actor_dispatch_loop orig-actor opt-actor 'reactive-actor-obs 256 proof-tp '())))
  (assert-equal "1.3a TracePrefixSimulation proved for non-terminating actor loop" 'proved (car sim-res))
  (assert-equal "1.3b proof tag is TracePrefixSimulation" 'TracePrefixSimulation (caddr sim-res))
  (assert-true  "1.3c seal carries :trace-sim-verified"
                (and (proof-valid-seal? (cadddr sim-res))
                     (proof-seal-has-attr? (cadddr sim-res) ':trace-sim-verified)
                     (proof-seal-has-attr? (cadddr sim-res) ':equiv-verified)))
  (assert-equal "1.3d axiom-equiv-verify-total dispatches trace-prefix mode without halting proof"
                'proved (car tot-res)))

;; 1.4 Dropped channel-send in candidate rejected (AXIOM-TRACE-001)
(let* ((orig-drop
        '((%label L_loop) (%channel-recv %arg0) (%channel-send %arg0) (%yield) (%jump L_loop)))
       (opt-drop
        '((%label R_loop) (%channel-recv %arg0) (%yield) (%jump R_loop)))
       (proof-drop
        '(equiv-proof
           (mode trace-prefix)
           (matching-points ((L_loop R_loop) (relation (equal-machine-state? L R))))
           (obs-spec reactive-actor-obs)))
       (res (axiom-verify-trace-prefix-simulation proof-drop orig-drop opt-drop '())))
  (assert-equal "1.4a dropped event rejected" 'rejected (car res))
  (assert-equal "1.4b reason is AXIOM-TRACE-001" 'AXIOM-TRACE-001 (cadr res)))

;; 1.5 Silent infinite loop / excessive silent spin rejected (AXIOM-TRACE-001)
(let* ((orig-live
        '((%label L_loop) (%channel-send %arg0) (%jump L_loop)))
       (opt-spin
        '((%label R_loop) (%label R_spin) (%add %rax 1) (%jump R_spin)))
       (proof-spin
        '(equiv-proof
           (mode trace-prefix)
           (max-silent-steps 4)
           (matching-points ((L_loop R_loop) (relation (equal-machine-state? L R))))
           (obs-spec reactive-actor-obs)))
       (res (axiom-verify-trace-prefix-simulation proof-spin orig-live opt-spin '())))
  (assert-equal "1.5a silent spin rejected" 'rejected (car res))
  (assert-equal "1.5b reason is AXIOM-TRACE-001" 'AXIOM-TRACE-001 (cadr res)))

;;; -----------------------------------------------------------------------
;;; Group 2: JIT Speculative Guard Deopt Equivalence Verification
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: JIT Deopt Snapshot Projection & Equivalence ---\n")

(reset-deopt-runtime!)

(let* ((snap (make-deopt-snapshot
              'jit_hot_loop
              '((%rax . %r8) (%rdi . %rdi) (v_pair . v0))
              '((v0 pair %r9 42))))
       (rel (deopt-snapshot->equiv-relation snap)))
  (assert-true "2.1a deopt-snapshot->equiv-relation generates relation predicate"
               (and (pair? rel) (eq? (car rel) 'and)))
  ;; Runtime bailout consistency check
  (register-deopt-snapshot! 'bail_lbl snap)
  (let ((res-rt (trigger-guard-deopt! 'jit_hot_loop 'bail_lbl
                                      '((%r8 . 77) (%rdi . 10) (%r9 . 5))
                                      #f)))
    (assert-equal "2.1b runtime deopt restores concrete virtual object"
                  '(5 . 42)
                  (cdr (assq 'v_pair (cdr (assq 'frame (cdr res-rt)))))))
  ;; Static symbolic equivalence from bailout resumption to return
  (let* ((snap-reg (make-deopt-snapshot
                    'jit_hot_loop
                    '((%rax . %r8) (%rdi . %rdi))
                    '()))
         (orig-interp
          '((%label L_interp_resume)
            (%add %rax %rdi)
            (%ret)))
         (jit-deopt
          '((%label R_deopt_bailout)
            (%mov %rax %r8)
            (%add %rax %rdi)
            (%ret)))
         (deopt-ok
          (axiom-verify-jit-deopt-equivalence
           'jit_deopt_ok orig-interp jit-deopt
           'L_interp_resume 'R_deopt_bailout snap-reg 'sysv-amd64-obs))
         ;; Corrupt restore (%mov %rax 0 instead of %mov %rax %r8)
         (jit-bad
          '((%label R_deopt_bailout)
            (%mov %rax 0)
            (%add %rax %rdi)
            (%ret)))
         (deopt-bad
          (axiom-verify-jit-deopt-equivalence
           'jit_deopt_bad orig-interp jit-bad
           'L_interp_resume 'R_deopt_bailout snap-reg 'sysv-amd64-obs)))
    (assert-equal "2.2a valid deopt snapshot restoration proved" 'proved (car deopt-ok))
    (assert-equal "2.2b proof tag is DeoptEquiv" 'DeoptEquiv (caddr deopt-ok))
    (assert-true  "2.2c seal carries :deopt-verified"
                  (and (proof-valid-seal? (cadddr deopt-ok))
                       (proof-seal-has-attr? (cadddr deopt-ok) ':deopt-verified)))
    (assert-equal "2.3a corrupted deopt register restoration rejected" 'rejected (car deopt-bad))
    (assert-equal "2.3b reason is AXIOM-DEOPT-001" 'AXIOM-DEOPT-001 (cadr deopt-bad))))

;; 2.4 Cyclic virtual object exceeds *max-rematerialize-depth* -> #f / AXIOM-DEOPT-001
(let* ((cyc-snap (make-deopt-snapshot 'cyc '((v . v0)) '((v0 pair v0 1))))
       (cyc-rel (deopt-snapshot->equiv-relation cyc-snap))
       (res (axiom-verify-jit-deopt-equivalence
             'jit_cyc
             '((%label L0) (%ret))
             '((%label R0) (%ret))
             'L0 'R0 cyc-snap 'sysv-amd64-obs)))
  (assert-false "2.4a cyclic virtual object rejected by deopt-snapshot->equiv-relation (CWE-400)" cyc-rel)
  (assert-equal "2.4b cyclic snapshot rejected by axiom-verify-jit-deopt-equivalence" 'rejected (car res))
  (assert-equal "2.4c reason is AXIOM-DEOPT-001" 'AXIOM-DEOPT-001 (cadr res)))

;;; -----------------------------------------------------------------------
;;; Group 3: High-Level Interpreter <-> LIR/ELF Refinement Verification
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Interpreter Specification <-> LIR Refinement ---\n")

(let* ((expr '(let ((x 10) (y 32)) (if (< x y) (+ x y) (- x y))))
       (ref-tr (scheme-interp-eval-with-trace expr 1000 64))
       (lir-prog '(%lir-program
                    (strings ())
                    (stackmaps ())
                    (%lir-functions)
                    (%lir-main
                      (frame-size 64)
                      (body
                        (%mov %rax 10)
                        (%mov %rbx 32)
                        (%add %rax %rbx)
                        (%return %rax)))))
       (vm-val (eval-lir-program-with-fuel lir-prog 1000))
       (ref-ok (axiom-verify-interpreter-refinement ref-tr vm-val 64)))
  (assert-equal "3.1a scheme-interp-eval-with-trace status is ok"
                'ok (cdr (assq 'status (cdr ref-tr))))
  (assert-equal "3.1b scheme-interp-eval-with-trace result is 42"
                42 (cdr (assq 'value (cdr ref-tr))))
  (assert-true  "3.1c trace records non-empty observable prim/branch events"
                (>= (length (cdr (assq 'events (cdr ref-tr)))) 3))
  (assert-equal "3.1d interpreter <-> LIR VM refinement succeeds"
                'refined (car ref-ok)))

;; 3.2 Signed 32-bit wraparound truncation detected (Basis Research pattern)
(let* ((ref-big (scheme-interp-eval-with-trace '(+ 2147483647 1) 1000 64))
       ;; 32-bit LIR truncates 2147483648 -> -2147483648
       (ref-trunc (axiom-verify-interpreter-refinement ref-big -2147483648 32)))
  (assert-equal "3.2a 32-bit signed wraparound truncation rejected" 'rejected (car ref-trunc))
  (assert-equal "3.2b reason is AXIOM-REFINE-001" 'AXIOM-REFINE-001 (cadr ref-trunc)))

;; 3.3 Error propagation divergence & event sequence divergence detected
(let* ((ref-ok (scheme-interp-eval-with-trace '(if (< 1 2) 7 9) 1000 64))
       (ref-err (scheme-interp-eval-with-trace '(car 123) 1000 64))
       (res-err-div (axiom-verify-interpreter-refinement
                     ref-err
                     '(impl-trace (status . ok) (value . 0))
                     64))
       (res-ev-div (axiom-verify-interpreter-refinement
                    ref-ok
                    '(impl-trace (status . ok) (value . 7) (events . ((prim < (2 1) #f))))
                    64)))
  (assert-equal "3.3a interpreter error vs impl ok rejected" 'rejected (car res-err-div))
  (assert-equal "3.3b reason is AXIOM-REFINE-001" 'AXIOM-REFINE-001 (cadr res-err-div))
  (assert-equal "3.3c trace event divergence rejected" 'rejected (car res-ev-div))
  (assert-equal "3.3d reason is AXIOM-REFINE-001" 'AXIOM-REFINE-001 (cadr res-ev-div)))

(test-end "Axiom Trace Prefix Simulation, Interpreter Refinement & JIT Deopt (#1061)")
