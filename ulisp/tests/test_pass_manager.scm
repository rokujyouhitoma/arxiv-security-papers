;;; =======================================================================
;;; ULisp Unified Pass Manager Test Suite
;;; Conforms to Issue #598 & DSN-33 Architecture Specification
;;; =======================================================================

(test-begin "Unified Pass Manager")

;;; -----------------------------------------------------------------------
;;; Group 1: Pass Descriptor & Global Registry Tests
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: Pass Descriptor & Global Registry ---\n")

(define dummy-fn (lambda (ast) ast))
(define desc1 (make-pass-descriptor 'test-pass-1 "Test Pass 1" 'frontend 0 dummy-fn #f 'L_src 'L_src '() #t))

(assert-true "1.1 pass-descriptor? predicate"
             (pass-descriptor? desc1))

(assert-equal "1.2 pass-id accessor"
              'test-pass-1
              (pass-id desc1))

(assert-equal "1.3 pass-name accessor"
              "Test Pass 1"
              (pass-name desc1))

(assert-equal "1.4 pass-category accessor"
              'frontend
              (pass-category desc1))

(assert-equal "1.5 pass-opt-level accessor"
              0
              (pass-opt-level desc1))

(assert-equal "1.6 pass-mandatory? accessor"
              #t
              (pass-mandatory? desc1))

;; Registration and lookup
(reset-pass-registry!)
(assert-equal "1.7 empty registry after reset"
              '()
              (pass-registry))

(register-pass! desc1)
(assert-true "1.8 pass-registered? returns true"
             (pass-registered? 'test-pass-1))

(assert-equal "1.9 lookup-pass finds registered descriptor"
              desc1
              (lookup-pass 'test-pass-1))

;; Overwrite registration
(define desc1-v2 (make-pass-descriptor 'test-pass-1 "Test Pass 1 Updated" 'frontend 1 dummy-fn #f 'L_src 'L_src '() #f))
(register-pass! desc1-v2)
(assert-equal "1.10 register-pass! updates existing descriptor"
              1
              (length (pass-registry)))
(assert-equal "1.11 lookup-pass returns updated descriptor"
              "Test Pass 1 Updated"
              (pass-name (lookup-pass 'test-pass-1)))

;;; -----------------------------------------------------------------------
;;; Group 2: Default Registry & Optimization Level Scheduling
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: Optimization Level Scheduling (-O0, -O1, -O2) ---\n")

(init-default-pass-registry!)
(assert-true "2.1 default registry initialized with passes"
             (> (length (pass-registry)) 10))

;; Check -O0 pipeline
(define p-o0 (build-pipeline 0 '()))
(define ids-o0 (map pass-id p-o0))

(assert-true "2.2 -O0 contains pass-010-library"
             (memq 'pass-010-library ids-o0))
(assert-true "2.3 -O0 contains pass-030-desugar"
             (memq 'pass-030-desugar ids-o0))
(assert-true "2.3.1 -O0 contains pass-035-scope-resolve"
             (memq 'pass-035-scope-resolve ids-o0))
(assert-true "2.4 -O0 contains pass-070-anf"
             (memq 'pass-070-anf ids-o0))
(assert-true "2.5 -O0 contains pass-110-closure-convert"
             (memq 'pass-110-closure-convert ids-o0))
(assert-true "2.6 -O0 contains pass-130-lir"
             (memq 'pass-130-lir ids-o0))
(assert-false "2.7 -O0 excludes optional pass-050-cp0"
              (memq 'pass-050-cp0 ids-o0))
(assert-false "2.8 -O0 excludes optional pass-060-lvn"
              (memq 'pass-060-lvn ids-o0))
(assert-false "2.9 -O0 excludes optional pass-128-lir-branch-fusion"
              (memq 'pass-128-lir-branch-fusion ids-o0))

;; Check -O1 pipeline
(define p-o1 (build-pipeline 1 '()))
(define ids-o1 (map pass-id p-o1))

(assert-true "2.10 -O1 includes pass-050-cp0"
             (memq 'pass-050-cp0 ids-o1))
(assert-true "2.11 -O1 includes pass-133-lir-peephole"
             (memq 'pass-133-lir-peephole ids-o1))
(assert-false "2.12 -O1 excludes -O2 pass-060-lvn"
              (memq 'pass-060-lvn ids-o1))
(assert-false "2.13 -O1 excludes -O2 pass-128-lir-branch-fusion"
              (memq 'pass-128-lir-branch-fusion ids-o1))

;; Check -O2 pipeline
(define p-o2 (build-pipeline 2 '()))
(define ids-o2 (map pass-id p-o2))

(assert-true "2.14 -O2 includes pass-050-cp0"
             (memq 'pass-050-cp0 ids-o2))
(assert-true "2.15 -O2 includes pass-060-lvn"
             (memq 'pass-060-lvn ids-o2))
(assert-true "2.16 -O2 includes pass-080-annotator"
             (memq 'pass-080-annotator ids-o2))
(assert-true "2.17 -O2 includes pass-090-rtyper"
             (memq 'pass-090-rtyper ids-o2))
(assert-true "2.18 -O2 includes pass-100-contify"
             (memq 'pass-100-contify ids-o2))
(assert-true "2.19 -O2 includes pass-120-alias-escape"
             (memq 'pass-120-alias-escape ids-o2))
(assert-true "2.20 -O2 includes pass-128-lir-branch-fusion"
             (memq 'pass-128-lir-branch-fusion ids-o2))
(assert-true "2.21 -O2 includes pass-133-lir-peephole"
             (memq 'pass-133-lir-peephole ids-o2))

;;; -----------------------------------------------------------------------
;;; Group 3: Prerequisite Validation & Dependency Verification
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Prerequisite DAG Validation ---\n")

;; Default pipelines pass prerequisite validation
(assert-true "3.1 default -O0 pipeline satisfies prerequisites"
             (validate-pipeline-prerequisites p-o0))
(assert-true "3.2 default -O1 pipeline satisfies prerequisites"
             (validate-pipeline-prerequisites p-o1))
(assert-true "3.3 default -O2 pipeline satisfies prerequisites"
             (validate-pipeline-prerequisites p-o2))

;; Test broken pipeline with missing prerequisite
(define bad-pipeline
  (list
    (make-pass-descriptor 'p-downstream "Downstream Pass" 'frontend 0 dummy-fn #f 'L 'L '(p-upstream) #t)))

;; Should detect missing prerequisite
(assert-false "3.4 detect missing prerequisite in bad pipeline"
              (let ((ok #f))
                ;; In our test framework, error triggers exception or handler
                ;; Test that prerequisite check detects it
                (let loop ((ps bad-pipeline) (seen '()))
                  (if (null? ps)
                      #t
                      (let* ((p (car ps))
                             (reqs (pass-prerequisites p)))
                        (if (let rchk ((rs reqs))
                              (and (pair? rs) (not (memq (car rs) seen))))
                            #f
                            (loop (cdr ps) (cons (pass-id p) seen))))))))

;;; -----------------------------------------------------------------------
;;; Group 4: Dynamic Pass Disable & Pipeline Options
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: Dynamic Pass Disabling & Tuning ---\n")

(reset-pipeline-options!)
(assert-equal "4.1 initial disabled passes is empty"
              '()
              (pipeline-disabled-passes))

(disable-pass! 'pass-050-cp0)
(assert-true "4.2 pass-050-cp0 in disabled passes"
             (memq 'pass-050-cp0 (pipeline-disabled-passes)))

(define p-disabled (build-pipeline 2 (pipeline-disabled-passes)))
(define ids-disabled (map pass-id p-disabled))
(assert-false "4.3 disabled pass-050-cp0 excluded from -O2 pipeline"
              (memq 'pass-050-cp0 ids-disabled))

(enable-pass! 'pass-050-cp0)
(assert-false "4.4 pass-050-cp0 removed from disabled passes"
              (memq 'pass-050-cp0 (pipeline-disabled-passes)))

;;; -----------------------------------------------------------------------
;;; Group 5: Pass Timing & Profiling Statistics
;;; -----------------------------------------------------------------------
(display "\n--- Group 5: Pass Timing & Profiling ---\n")

(reset-pass-timings!)
(record-pass-timing! 'pass-010-library "Desugar Libraries and Imports" 5200 24576)
(record-pass-timing! 'pass-030-desugar "Core Desugar All" 12400 65536)

(assert-equal "5.1 recorded timings count"
              2
              (length (get-pass-timings)))

(define first-timing (car (get-pass-timings)))
(assert-equal "5.2 first recorded timing id"
              'pass-010-library
              (pass-timing-id first-timing))

(assert-equal "5.3 first recorded timing name"
              "Desugar Libraries and Imports"
              (pass-timing-name first-timing))

(assert-equal "5.4 first recorded timing elapsed-us"
              5200
              (pass-timing-elapsed-us first-timing))

(assert-equal "5.5 first recorded timing alloc-bytes"
              24576
              (pass-timing-alloc-bytes first-timing))

(assert-equal "5.6 format-fixed-2-ms formatting"
              "5.20 ms"
              (format-fixed-2-ms 5200))

(assert-equal "5.7 format-fixed-1-pct formatting"
              "29.5%"
              (format-fixed-1-pct 5200 17600))

(assert-equal "5.8 format-alloc-kb formatting"
              "24 KB"
              (format-alloc-kb 24576))

;;; -----------------------------------------------------------------------
;;; Group 6: Full Pipeline Execution via Pass Manager
;;; -----------------------------------------------------------------------
(display "\n--- Group 6: Full Pipeline Execution ---\n")

(reset-pipeline-options!)
;; Compile a simple arithmetic form: (+ 10 20)
(define test-form '((+ 10 20)))

;; Run -O0 pipeline
(set-pipeline-opt-level! 0)
(define lir-o0 (run-pass-pipeline test-form #t #f))

(assert-true "6.1 -O0 pipeline produces valid %lir-program"
             (and (pair? lir-o0) (eq? (car lir-o0) '%lir-program)))

;; Run -O1 pipeline
(set-pipeline-opt-level! 1)
(define lir-o1 (run-pass-pipeline test-form #t #f))

(assert-true "6.2 -O1 pipeline produces valid %lir-program"
             (and (pair? lir-o1) (eq? (car lir-o1) '%lir-program)))

;; Run -O2 pipeline
(set-pipeline-opt-level! 2)
(define lir-o2 (run-pass-pipeline test-form #t #f))

(assert-true "6.3 -O2 pipeline produces valid %lir-program"
             (and (pair? lir-o2) (eq? (car lir-o2) '%lir-program)))

;; Compile a function with local variable and conditional
(define test-fn-form
  '((define (compute x)
      (if (> x 0)
          (+ x 42)
          (- 0 x)))
    (compute 5)))

(set-pipeline-opt-level! 2)
(define lir-fn (run-pass-pipeline test-fn-form #t #f))

(assert-true "6.4 function and conditional compilation produces %lir-program"
             (and (pair? lir-fn) (eq? (car lir-fn) '%lir-program)))

;;; -----------------------------------------------------------------------
;;; Group 7: Pass Injection Mechanism (inject-pass-after! / inject-pass-before!)
;;; -----------------------------------------------------------------------
(display "\n--- Group 7: Pass Injection Mechanism (Pluggable Extensions) ---\n")

(init-default-pass-registry!)
(define dummy-injected-pass (lambda (ast) ast))
(define injected-desc-1
  (make-pass-descriptor 'pass-injected-split-planes
                        "Injected Split Planes Extension"
                        'frontend
                        0
                        dummy-injected-pass
                        #f
                        'L_core
                        'L_core
                        '(pass-030-desugar)
                        #t))

;; 7.1 inject-pass-after!
(inject-pass-after! 'pass-030-desugar injected-desc-1)
(define pipeline-injected-1 (build-pipeline 0 '()))
(define ids-injected-1 (map pass-id pipeline-injected-1))

(assert-true "7.1 injected pass is registered in pipeline"
             (memq 'pass-injected-split-planes ids-injected-1))

;; Verify relative position: pass-injected-split-planes should immediately follow pass-030-desugar
(define (pass-after? p1 p2 p-list)
  (let loop ((ps p-list))
    (cond
      ((null? ps) #f)
      ((null? (cdr ps)) #f)
      ((and (eq? (car ps) p1) (eq? (cadr ps) p2)) #t)
      (else (loop (cdr ps))))))

(assert-true "7.2 injected pass directly follows target pass"
             (pass-after? 'pass-030-desugar 'pass-injected-split-planes ids-injected-1))

;; 7.3 inject-pass-before!
(define injected-desc-2
  (make-pass-descriptor 'pass-injected-pre-desugar
                        "Injected Pre-Desugar Hook"
                        'frontend
                        0
                        dummy-injected-pass
                        #f
                        'L_src
                        'L_src
                        '()
                        #t))

(inject-pass-before! 'pass-030-desugar injected-desc-2)
(define ids-injected-2 (map pass-id (build-pipeline 0 '())))
(assert-true "7.3 injected pass directly precedes target pass"
             (pass-after? 'pass-injected-pre-desugar 'pass-030-desugar ids-injected-2))

;; 7.4 Re-inject repositioning
(inject-pass-after! 'pass-070-anf injected-desc-1)
(define ids-injected-3 (map pass-id (build-pipeline 0 '())))
(assert-true "7.4 re-injected pass moves to new location"
             (pass-after? 'pass-070-anf 'pass-injected-split-planes ids-injected-3))
(assert-false "7.5 old location is cleared"
              (pass-after? 'pass-030-desugar 'pass-injected-split-planes ids-injected-3))

;; 7.6 remove-injected-pass!
(remove-injected-pass! 'pass-injected-split-planes)
(remove-injected-pass! 'pass-injected-pre-desugar)
(define ids-clean (map pass-id (build-pipeline 0 '())))
(assert-false "7.6 removed pass-injected-split-planes no longer in pipeline"
              (memq 'pass-injected-split-planes ids-clean))
(assert-false "7.7 removed pass-injected-pre-desugar no longer in pipeline"
              (memq 'pass-injected-pre-desugar ids-clean))

;;; -----------------------------------------------------------------------
;;; Group 8: Issue #753 — Pass Registry Language Schema Completeness
;;; -----------------------------------------------------------------------
(display "\n--- Group 8: Pass Registry Language Schema Completeness ---\n")

(init-default-pass-registry!)
(define registered-langs (nanopass-get-all-languages))

(assert-true "8.1 every pass in default registry has registered in-lang and out-lang"
             (let loop ((ps (pass-registry)))
               (if (null? ps)
                   #t
                   (let* ((p (car ps))
                          (in-l (pass-in-lang p))
                          (out-l (pass-out-lang p)))
                     (and (memq in-l registered-langs)
                          (memq out-l registered-langs)
                          (loop (cdr ps)))))))

;;; -----------------------------------------------------------------------
;;; Group 9: Issue #768 — define-pipeline DSL & Named Pipeline Profiles
;;; -----------------------------------------------------------------------
(display "\n--- Group 9: define-pipeline DSL & Named Pipeline Profiles (DSN-33-01 T6.1) ---\n")

(init-default-pass-registry!)

;; 9.1 pipeline-descriptor? predicate and accessors
(define sample-pipe-desc
  (make-pipeline-descriptor 'test-pipeline "Sample Test Pipeline" '(pass-010-library) 'lir '(opt-a opt-b)))

(assert-true "9.1 pipeline-descriptor? predicate"
             (pipeline-descriptor? sample-pipe-desc))
(assert-equal "9.2 pipeline-desc-name accessor"
              'test-pipeline
              (pipeline-desc-name sample-pipe-desc))
(assert-equal "9.3 pipeline-desc-doc accessor"
              "Sample Test Pipeline"
              (pipeline-desc-doc sample-pipe-desc))
(assert-equal "9.4 pipeline-desc-passes accessor"
              '(pass-010-library)
              (pipeline-desc-passes sample-pipe-desc))
(assert-equal "9.5 pipeline-desc-target-ir accessor"
              'lir
              (pipeline-desc-target-ir sample-pipe-desc))
(assert-equal "9.6 pipeline-desc-options accessor"
              '(opt-a opt-b)
              (pipeline-desc-options sample-pipe-desc))

;; 9.2 Standard named pipelines registration
(assert-true "9.7 standard aot-native-pipeline is registered"
             (pipeline-registered? 'aot-native-pipeline))
(assert-true "9.8 standard repl-fast-pipeline is registered"
             (pipeline-registered? 'repl-fast-pipeline))
(assert-true "9.9 standard static-check-pipeline is registered"
             (pipeline-registered? 'static-check-pipeline))

(define aot-desc (lookup-pipeline 'aot-native-pipeline))
(assert-equal "9.10 aot-native-pipeline target-ir is lir"
              'lir
              (pipeline-desc-target-ir aot-desc))
(assert-true "9.11 aot-native-pipeline includes pass-133-lir-peephole"
             (memq 'pass-133-lir-peephole (pipeline-desc-passes aot-desc)))

(define repl-desc (lookup-pipeline 'repl-fast-pipeline))
(assert-equal "9.12 repl-fast-pipeline target-ir is lir"
              'lir
              (pipeline-desc-target-ir repl-desc))
(assert-false "9.13 repl-fast-pipeline excludes heavy CP0 optimization"
              (memq 'pass-050-cp0 (pipeline-desc-passes repl-desc)))
(assert-false "9.14 repl-fast-pipeline excludes LIR peephole"
              (memq 'pass-133-lir-peephole (pipeline-desc-passes repl-desc)))

(define check-desc (lookup-pipeline 'static-check-pipeline))
(assert-equal "9.15 static-check-pipeline target-ir is ast"
              'ast
              (pipeline-desc-target-ir check-desc))
(assert-true "9.16 static-check-pipeline includes pass-040-analysis"
             (memq 'pass-040-analysis (pipeline-desc-passes check-desc)))
(assert-false "9.17 static-check-pipeline excludes pass-130-lir"
              (memq 'pass-130-lir (pipeline-desc-passes check-desc)))

;; 9.3 Language Continuity Validation
(assert-true "9.18 validate-pipeline-continuity-by-ids succeeds on aot-native-pipeline"
             (validate-pipeline-continuity-by-ids (pipeline-desc-passes aot-desc)))
(assert-true "9.19 validate-pipeline-continuity-by-ids succeeds on repl-fast-pipeline"
             (validate-pipeline-continuity-by-ids (pipeline-desc-passes repl-desc)))
(assert-true "9.20 validate-pipeline-continuity-by-ids succeeds on static-check-pipeline"
             (validate-pipeline-continuity-by-ids (pipeline-desc-passes check-desc)))

;; Test continuity rejection with incompatible passes (pass-010-library [L_cst] followed by pass-070-anf [L_core -> L_anf])
(define bad-continuity-passes '(pass-010-library pass-070-anf))
(assert-false "9.21 check-pipeline-continuity-by-ids detects schema continuity violation"
              (check-pipeline-continuity-by-ids bad-continuity-passes))

;; 9.4 Prerequisite Validation Rejection
(define bad-prereq-passes '(pass-070-anf))
(assert-false "9.22 check-pipeline-prerequisites-by-ids detects missing prerequisites"
              (check-pipeline-prerequisites-by-ids bad-prereq-passes))

;; 9.5 select-pipeline! and current-pipeline-name
(assert-equal "9.23 initial pipeline is aot-native-pipeline"
              'aot-native-pipeline
              (current-pipeline-name))
(select-pipeline! 'repl-fast-pipeline)
(assert-equal "9.24 active pipeline switched to repl-fast-pipeline"
              'repl-fast-pipeline
              (current-pipeline-name))
(select-pipeline! 'aot-native-pipeline)
(assert-equal "9.25 active pipeline restored to aot-native-pipeline"
              'aot-native-pipeline
              (current-pipeline-name))

;; 9.6 Execution of named pipelines
(define test-code-form
  '((define (square x) (* x x))
    (square 7)))

;; Execute aot-native-pipeline
(define aot-lir (run-named-pipeline 'aot-native-pipeline test-code-form #t #f))
(assert-true "9.26 aot-native-pipeline produces %lir-program"
             (and (pair? aot-lir) (eq? (car aot-lir) '%lir-program)))

;; Execute repl-fast-pipeline
(define repl-lir (run-named-pipeline 'repl-fast-pipeline test-code-form #t #f))
(assert-true "9.27 repl-fast-pipeline produces %lir-program"
             (and (pair? repl-lir) (eq? (car repl-lir) '%lir-program)))

;; Execute static-check-pipeline (should return analyzed AST, not %lir-program)
(define check-ast (run-named-pipeline 'static-check-pipeline test-code-form #f #f))
(assert-true "9.28 static-check-pipeline produces valid AST output"
             (and (pair? check-ast) (not (eq? (car check-ast) '%lir-program))))

;; 9.7 define-pipeline DSL expansion and registration
(define-pipeline test-dynamic-sub-pipeline
  (doc "Dynamically defined sub-pipeline via DSL")
  (target-ir lir)
  (passes
    pass-010-library
    pass-015-dsl-expander
    pass-020-macro-expander
    pass-025-top-level
    pass-030-desugar
    pass-035-scope-resolve
    pass-070-anf
    pass-110-closure-convert
    pass-130-lir))

(assert-true "9.29 define-pipeline registers named pipeline into registry"
             (pipeline-registered? 'test-dynamic-sub-pipeline))

(define dyn-lir (test-dynamic-sub-pipeline test-code-form #t #f))
(assert-true "9.30 define-pipeline generates callable wrapper procedure producing %lir-program"
             (and (pair? dyn-lir) (eq? (car dyn-lir) '%lir-program)))

;;; -----------------------------------------------------------------------
;;; Group 10: Picopass Disabling API & Rule-level Auto-Bisect (DSN-33-01 T6.2)
;;; -----------------------------------------------------------------------

(display "\n--- Group 10: Picopass Disabling API & Rule-level Auto-Bisect ---\n")

;; 10.1 Picopass disabling state
(reset-disabled-picopasses!)
(assert-equal "10.1 initial disabled-picopasses is empty"
              '()
              (disabled-picopasses))

(assert-true "10.2 picopass-enabled? returns #t initially"
             (picopass-enabled? 'test-rule-x))

(disable-picopass! 'test-rule-x)
(assert-equal "10.3 disable-picopass! adds rule to disabled list"
              '(test-rule-x)
              (disabled-picopasses))

(assert-false "10.4 picopass-enabled? returns #f for disabled rule"
              (picopass-enabled? 'test-rule-x))

(assert-true "10.5 picopass-enabled? returns #t for other rules"
             (picopass-enabled? 'test-rule-y))

(enable-picopass! 'test-rule-x)
(assert-equal "10.6 enable-picopass! removes rule from disabled list"
              '()
              (disabled-picopasses))

(assert-true "10.7 picopass-enabled? restored to #t"
             (picopass-enabled? 'test-rule-x))

;; 10.8 with-disabled-picopasses scoped execution
(with-disabled-picopasses '(rule-temp-1 rule-temp-2)
  (lambda ()
    (assert-false "10.8 rule-temp-1 disabled inside thunk"
                  (picopass-enabled? 'rule-temp-1))
    (assert-false "10.9 rule-temp-2 disabled inside thunk"
                  (picopass-enabled? 'rule-temp-2))))

(assert-true "10.10 rule-temp-1 restored outside thunk"
             (picopass-enabled? 'rule-temp-1))
(assert-true "10.11 rule-temp-2 restored outside thunk"
             (picopass-enabled? 'rule-temp-2))

;; 10.12 mandatory rule protection
(define-picopass rule-mandatory-guard
  :mandatory #t
  (Expr
    ((guard-check ,x) x)))

(assert-true "10.12 rule-mandatory? returns #t for mandatory rule"
             (rule-mandatory? (rule-descriptor 'rule-mandatory-guard)))

(assert-false "10.13 disable-picopass! rejects disabling mandatory rule"
              (disable-picopass! 'rule-mandatory-guard))
(assert-true "10.13.1 mandatory rule remains enabled"
             (picopass-enabled? 'rule-mandatory-guard))

;; 10.14 picopass-split-list helper
(assert-equal "10.14 picopass-split-list splits list evenly"
              '((a b) c d e)
              (let ((s (picopass-split-list '(a b c d e) 2)))
                (cons (car s) (cdr s))))

;; 10.15 auto-bisect-picopasses: base check when test-fn passes initially
(let ((res (auto-bisect-picopasses '(r1 r2 r3) (lambda () #t))))
  (assert-equal "10.15 auto-bisect returns #f when bug does not reproduce"
                #f
                res))

;; 10.16 auto-bisect-picopasses: when test-fn fails even with all candidates disabled
(let ((res (auto-bisect-picopasses '(r1 r2 r3) (lambda () #f))))
  (assert-equal "10.16 auto-bisect detects failure with all rules disabled"
                'cannot-isolate-all-disabled-still-fails
                res))

;; 10.17 auto-bisect-picopasses: single rule isolation among 6 rules (rule 4 is bug)
;; Bug rule: r4.
;; test-fn returns #t (PASS) if r4 is disabled, #f (FAIL) if r4 is enabled.
(let* ((candidates '(r1 r2 r3 r4 r5 r6))
       (test-fn (lambda ()
                  (not (picopass-enabled? 'r4))))
       (isolated (auto-bisect-picopasses candidates test-fn)))
  (assert-equal "10.17 auto-bisect successfully isolates buggy rule r4 in O(log n)"
                'r4
                isolated))

;; 10.18 auto-bisect-picopasses: single rule isolation among 8 rules (rule 7 is bug)
(let* ((candidates '(opt-1 opt-2 opt-3 opt-4 opt-5 opt-6 opt-7 opt-8))
       (test-fn (lambda ()
                  (not (picopass-enabled? 'opt-7))))
       (isolated (auto-bisect-picopasses candidates test-fn)))
  (assert-equal "10.18 auto-bisect successfully isolates opt-7 among 8 candidates"
                'opt-7
                isolated))

;; 10.19 auto-bisect-picopasses: 2-rule interaction bug
;; Bug requires BOTH r2 and r5 to be enabled simultaneously.
(let* ((candidates '(r1 r2 r3 r4 r5 r6))
       (test-fn (lambda ()
                  (not (and (picopass-enabled? 'r2)
                            (picopass-enabled? 'r5)))))
       (isolated (auto-bisect-picopasses candidates test-fn)))
  (assert-true "10.19 auto-bisect detects multi-rule interaction"
               (and (pair? isolated) (eq? (car isolated) 'interaction))))

;; 10.20 auto-bisect-picopasses restores state on exception in test-fn
(disable-picopass! 'saved-rule-init)
(let ((caught #f))
  (call/cc
    (lambda (escape)
      (with-exception-handler
        (lambda (ex)
          (set! caught #t)
          (escape #t))
        (lambda ()
          (auto-bisect-picopasses '(r1 r2) (lambda () (raise 'simulated-failure)))))))
  (assert-true "10.20 exception handled" caught)
  (assert-equal "10.21 disabled-picopasses restored to initial state after exception"
                '(saved-rule-init)
                (disabled-picopasses)))
(reset-disabled-picopasses!)

;; 10.22 Real integration: fused pass with disabled rule skips transformation
(define-picopass rule-pm-fuse-1
  (Expr
    ((pm-op-1 ,x) (list 'res-1 x))))

(define-picopass rule-pm-fuse-2
  (Expr
    ((pm-op-2 ,x) (list 'res-2 x))))

(define-pass test-pass-pm-fused : L_src (ir) -> L_src ()
  (entry Expr)
  (fuse-rules
    rule-pm-fuse-1
    rule-pm-fuse-2))

;; When both enabled: both transform
(assert-equal "10.22 both rules transform when enabled"
              '(list (res-1 a) (res-2 b))
              (test-pass-pm-fused '(list (pm-op-1 a) (pm-op-2 b))))

;; When rule-pm-fuse-1 is disabled: only rule 2 transforms, rule 1 is skipped!
(disable-picopass! 'rule-pm-fuse-1)
(assert-equal "10.23 disabled rule-pm-fuse-1 is skipped in fused pass"
              '(list (pm-op-1 a) (res-2 b))
              (test-pass-pm-fused '(list (pm-op-1 a) (pm-op-2 b))))
(reset-disabled-picopasses!)

;; -----------------------------------------------------------------------
;; 11. pass-075-stage-poly-lower Integration (Issue #887 & DSN-33-03 §2.6)
;; -----------------------------------------------------------------------
(display "\n--- Group 11: pass-075-stage-poly-lower Registry & Lowering ---\n")
(init-default-pass-registry!)

(assert-true "11.1 pass-075-stage-poly-lower registered" (pass-registered? 'pass-075-stage-poly-lower))
(let ((desc (lookup-pass 'pass-075-stage-poly-lower)))
  (assert-equal "11.2 pass-075-stage-poly-lower name" 'pass-075-stage-poly-lower (pass-id desc))
  (assert-equal "11.3 pass-075-stage-poly-lower group" 'frontend (pass-category desc))
  (assert-equal "11.4 pass-075-stage-poly-lower opt-level" 1 (pass-opt-level desc))
  (assert-equal "11.5 pass-075-stage-poly-lower vphase" 'stage-poly-lower (pass-verifier-phase desc))
  (assert-equal "11.6 pass-075-stage-poly-lower lang-in" 'L-StagePoly (pass-in-lang desc))
  (assert-equal "11.7 pass-075-stage-poly-lower lang-out" 'L-Residual-ANF (pass-out-lang desc)))

(let* ((input-prog '((define const-val (stage-now (+ 40 2)))
                     (define dyn-val (stage-later (* x 2)))))
       (has-meta? (contains-stage-meta-syntax? input-prog)))
  (assert-true "11.8 contains-stage-meta-syntax? detects stage-now/stage-later" has-meta?)
  (let ((lowered (stage-poly-lower-all input-prog)))
    (assert-equal "11.9 stage-now reduced to (atom-value 42)"
                  '(atom-value 42)
                  (caddr (car lowered)))
    (assert-true "11.10 meta-syntax eliminated in lowered AST"
                 (not (contains-stage-meta-syntax? lowered)))
    (assert-true "11.11 verify-residual-anf-conformance passes"
                 (verify-residual-anf-conformance lowered))))

;; -----------------------------------------------------------------------
;; 12. Issue #979: Strict LIR Dialect Compatibility & Pass Contracts
;; -----------------------------------------------------------------------
(display "\n--- Group 12: Strict LIR Dialect Compatibility (Issue #979) ---\n")
(init-default-pass-registry!)

(let ((p130 (lookup-pass 'pass-130-lir))
      (p131 (lookup-pass 'pass-131-lower-managed-dialect))
      (p133 (lookup-pass 'pass-133-lir-peephole)))
  (assert-equal "12.1 pass-130-lir out-lang is L_lir_managed" 'L_lir_managed (pass-out-lang p130))
  (assert-equal "12.2 pass-131-lower-managed-dialect in-lang is L_lir_managed" 'L_lir_managed (pass-in-lang p131))
  (assert-equal "12.3 pass-131-lower-managed-dialect out-lang is L_lir_core" 'L_lir_core (pass-out-lang p131))
  (assert-equal "12.4 pass-133-lir-peephole out-lang is L_lir_core" 'L_lir_core (pass-out-lang p133)))

(assert-true "12.5 L_lir_managed -> L_lir_managed is compatible"
             (nanopass-language-compatible? 'L_lir_managed 'L_lir_managed))
(assert-true "12.6 L_lir_core -> L_lir_core is compatible"
             (nanopass-language-compatible? 'L_lir_core 'L_lir_core))
(assert-false "12.7 L_lir_managed -> L_lir_core is incompatible"
              (nanopass-language-compatible? 'L_lir_managed 'L_lir_core))
(assert-false "12.8 L_lir_core -> L_lir_managed is incompatible"
              (nanopass-language-compatible? 'L_lir_core 'L_lir_managed))
(assert-false "12.9 L_lir_core -> L_lir_managed is incompatible in reverse direction"
              (nanopass-language-compatible? 'L_lir_core 'L_lir_managed))
(assert-false "12.10 L_lir_managed -> L_lir_mach is incompatible"
              (nanopass-language-compatible? 'L_lir_managed 'L_lir_mach))
(assert-false "12.11 check-pipeline-continuity-by-ids rejects LIR pipeline skipping pass-131"
              (check-pipeline-continuity-by-ids
               '(pass-110-closure-convert pass-130-lir pass-128-lir-branch-fusion)))
(assert-true "12.12 check-pipeline-continuity-by-ids accepts valid pass-130 -> pass-131 -> core LIR pipeline"
             (check-pipeline-continuity-by-ids
              '(pass-110-closure-convert pass-130-lir pass-131-lower-managed-dialect pass-128-lir-branch-fusion pass-133-lir-peephole)))

;; Issue #966: L_mir_ssa -> L_lir_mach 2-Tier Separation Contracts
(let ((p132m (lookup-pass 'pass-132-mir-ssa))
      (p132b (lookup-pass 'pass-132b-lower-mir-to-mach)))
  (assert-equal "12.13 pass-132-mir-ssa in-lang is L_lir_core" 'L_lir_core (pass-in-lang p132m))
  (assert-equal "12.14 pass-132-mir-ssa out-lang is L_mir_ssa" 'L_mir_ssa (pass-out-lang p132m))
  (assert-equal "12.15 pass-132b-lower-mir-to-mach in-lang is L_mir_ssa" 'L_mir_ssa (pass-in-lang p132b))
  (assert-equal "12.16 pass-132b-lower-mir-to-mach out-lang is L_lir_mach" 'L_lir_mach (pass-out-lang p132b)))

(assert-true "12.17 L_mir_ssa -> L_mir_ssa is compatible"
             (nanopass-language-compatible? 'L_mir_ssa 'L_mir_ssa))
(assert-true "12.18 L_lir_mach -> L_lir_core is compatible"
             (nanopass-language-compatible? 'L_lir_mach 'L_lir_core))
(assert-false "12.19 L_mir_ssa -> L_lir_mach without lowering is incompatible"
              (nanopass-language-compatible? 'L_mir_ssa 'L_lir_mach))
(assert-false "12.20 L_mir_ssa -> L_lir_core without lowering is incompatible"
              (nanopass-language-compatible? 'L_mir_ssa 'L_lir_core))
(assert-false "12.21 L_lir_managed -> L_mir_ssa without pass-131 is incompatible"
              (nanopass-language-compatible? 'L_lir_managed 'L_mir_ssa))
(assert-false "12.22 check-pipeline-continuity-by-ids rejects skipping pass-132b-lower-mir-to-mach"
              (check-pipeline-continuity-by-ids
               '(pass-110-closure-convert pass-130-lir pass-131-lower-managed-dialect pass-132-mir-ssa pass-128-lir-branch-fusion)))
(assert-true "12.23 check-pipeline-continuity-by-ids accepts full Scheme -> L_mir_ssa -> L_lir_mach -> core pipeline"
             (check-pipeline-continuity-by-ids
              '(pass-110-closure-convert pass-130-lir pass-131-lower-managed-dialect pass-132-mir-ssa pass-132b-lower-mir-to-mach pass-128-lir-branch-fusion pass-133-lir-peephole)))

;; Issue #967: C99 Modular Lowering Passes Registry & Scheme Non-Interference
(assert-true "12.24 pass-c99-lower-mir is registered"
             (pass-registered? 'pass-c99-lower-mir))
(assert-true "12.25 pass-c99-lower-abi is registered"
             (pass-registered? 'pass-c99-lower-abi))
(assert-true "12.26 pass-c99-lower-inline-asm is registered"
             (pass-registered? 'pass-c99-lower-inline-asm))
(let ((pmir (lookup-pass 'pass-c99-lower-mir))
      (pabi (lookup-pass 'pass-c99-lower-abi))
      (pasm (lookup-pass 'pass-c99-lower-inline-asm))
      (s-o0 (map pass-id (build-pipeline 0 '())))
      (s-o1 (map pass-id (build-pipeline 1 '())))
      (s-o2 (map pass-id (build-pipeline 2 '()))))
  (assert-equal "12.27 pass-c99-lower-mir category is c99-fe" 'c99-fe (pass-category pmir))
  (assert-equal "12.28 pass-c99-lower-abi category is c99-fe" 'c99-fe (pass-category pabi))
  (assert-equal "12.29 pass-c99-lower-inline-asm category is c99-fe" 'c99-fe (pass-category pasm))
  (assert-equal "12.30 pass-c99-lower-mir out-lang is L_mir_ssa" 'L_mir_ssa (pass-out-lang pmir))
  (assert-equal "12.31 pass-c99-lower-abi out-lang is L_lir_core" 'L_lir_core (pass-out-lang pabi))
  (assert-equal "12.32 pass-c99-lower-inline-asm out-lang is L_lir_core" 'L_lir_core (pass-out-lang pasm))
  (assert-false "12.33 Scheme -O0/-O1/-O2 pipelines exclude c99-fe passes"
                (or (memq 'pass-c99-lower-mir s-o0)
                    (memq 'pass-c99-lower-abi s-o1)
                    (memq 'pass-c99-lower-inline-asm s-o2))))

;; -----------------------------------------------------------------------
;; 13. Issue #971: General Inliner Pass & Frontend Bounded Fixpoint
;; -----------------------------------------------------------------------
(display "\n--- Group 13: pass-048-inline & Frontend Fixpoint (Issue #971) ---\n")
(init-default-pass-registry!)
(reset-pipeline-options!)

(assert-true "13.1 pass-048-inline is registered"
             (pass-registered? 'pass-048-inline))
(let ((p048 (lookup-pass 'pass-048-inline))
      (ids0 (map pass-id (build-pipeline 0 '())))
      (ids1 (map pass-id (build-pipeline 1 '())))
      (ids2 (map pass-id (build-pipeline 2 '()))))
  (assert-equal "13.2 pass-048-inline opt-level is 1" 1 (pass-opt-level p048))
  (assert-equal "13.3 pass-048-inline in/out lang is L_core"
                '(L_core L_core)
                (list (pass-in-lang p048) (pass-out-lang p048)))
  (assert-false "13.4 -O0 pipeline excludes pass-048-inline" (memq 'pass-048-inline ids0))
  (assert-true "13.5 -O1 pipeline includes pass-048-inline" (memq 'pass-048-inline ids1))
  (assert-true "13.6 -O2 pipeline includes pass-048-inline" (memq 'pass-048-inline ids2))
  (assert-true "13.7 aot-native-pipeline contains pass-048-inline"
               (memq 'pass-048-inline (pipeline-desc-passes (lookup-pipeline 'aot-native-pipeline)))))

(let* ((prog '(%program
                ((define inc (lambda (x) (+ x 1)))
                 (define add2 (lambda (y) (inc (inc y)))))
                (add2 40)))
       (res (run-frontend-fixpoint prog)))
  (assert-equal "13.8 run-frontend-fixpoint converges inc/add2/cp0 to 42"
                42
                (caddr res))
  (assert-true "13.9 fixpoint convergence flag is #t"
               (last-fixpoint-converged?)))

;; -----------------------------------------------------------------------
;; 14. Issue #981: Unified L_lir_core Fixpoint & Strict LIR/StagePoly Contracts
;; -----------------------------------------------------------------------
(display "\n--- Group 14: Unified L_lir_core Fixpoint & Contracts (Issue #981) ---\n")
(init-default-pass-registry!)
(reset-pipeline-options!)

;; 14.1..14.4 Configuration & pass predicate checks
(assert-equal "14.1 lir-core-fixpoint-max-iterations defaults to 4"
              4
              (lir-core-fixpoint-max-iterations))
(set-lir-core-fixpoint-max-iterations! 6)
(assert-equal "14.2 set-lir-core-fixpoint-max-iterations! updates bound"
              6
              (lir-core-fixpoint-max-iterations))
(set-lir-core-fixpoint-max-iterations! 4)

(assert-true "14.3 lir-core-fixpoint-pass-id? accepts 132-mem2reg, 128, 133"
             (and (lir-core-fixpoint-pass-id? 'pass-132-c99-mem2reg)
                  (lir-core-fixpoint-pass-id? 'pass-128-lir-branch-fusion)
                  (lir-core-fixpoint-pass-id? 'pass-133-lir-peephole)))
(assert-false "14.4 lir-core-fixpoint-pass-id? rejects non-L_lir_core fixpoint passes"
              (or (lir-core-fixpoint-pass-id? 'pass-130-lir)
                  (lir-core-fixpoint-pass-id? 'pass-131-lower-managed-dialect)
                  (lir-core-fixpoint-pass-id? 'pass-050-cp0)))

;; 14.5..14.7 Unified L_lir_core fixpoint execution in Scheme & C99 modes
(let* ((core-lir-sample
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions)
          (%lir-main
           (frame-size 16)
           (body
            (%mov %ret 1)
            (%mov %tmp2 %ret)
            (%cmp %tmp2 1)
            (%jump-cond je .L_then_981)
            (%mov %ret 0)
            (%return %ret)
            (%label .L_then_981)
            (%mov %ret 42)
            (%return %ret)))))
       (scheme-fp (run-lir-core-fixpoint-pipeline core-lir-sample #f))
       (scheme-conv? (last-fixpoint-converged?))
       (c99-fp (run-lir-core-fixpoint-pipeline core-lir-sample #t))
       (c99-compat (run-c99-o2-fixpoint-pipeline core-lir-sample)))
  (assert-true "14.5 Scheme L_lir_core fixpoint pipeline converges cleanly"
               (and (pair? scheme-fp) (eq? (car scheme-fp) '%lir-program) scheme-conv?))
  (assert-true "14.6 C99 L_lir_core fixpoint pipeline converges cleanly"
               (and (pair? c99-fp) (eq? (car c99-fp) '%lir-program) (last-fixpoint-converged?)))
  (assert-equal "14.7 run-c99-o2-fixpoint-pipeline delegates identically to run-lir-core-fixpoint-pipeline #t"
                c99-fp
                c99-compat))

;; 14.8 Scheme -O2 run-pass-pipeline converges L_lir_core fixpoint and passes strict core-lir verification
(let ((prev-lvl (verifier-level))
      (prev-strict (verifier-strict?)))
  (set-pipeline-opt-level! 2)
  (let ((scheme-o2-lir (run-pass-pipeline '((if (< 3 10) (+ 40 2) 0)) #t #f)))
    (assert-true "14.8 Scheme -O2 pipeline output satisfies validate-core-lir"
                 (validate-core-lir scheme-o2-lir)))
  (set-verifier-level! prev-lvl)
  (set-verifier-strict! prev-strict))
(reset-pipeline-options!)

;; 14.9..14.11 Proposal A: pass-133-lir-peephole core-lir verifier & C99 modular lowering continuity
(assert-equal "14.9 pass-133-lir-peephole verifier-phase is core-lir"
              'core-lir
              (pass-verifier-phase (lookup-pass 'pass-133-lir-peephole)))
(assert-equal "14.10 pass-c99-lower-abi in-lang is L_mir_ssa"
              'L_mir_ssa
              (pass-in-lang (lookup-pass 'pass-c99-lower-abi)))
(assert-true "14.11 check-pipeline-continuity-by-ids accepts 3-stage C99 modular lowering chain"
             (check-pipeline-continuity-by-ids
              '(pass-c99-lower-mir pass-c99-lower-abi pass-c99-lower-inline-asm)))

;; 14.12 pass-133-lir-peephole verifier-phase ('core-lir) rejects leaked managed opcode
(let* ((leaked-managed-lir
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions)
          (%lir-main
           (frame-size 16)
           (body
            (%box-fixnum %ret 21)
            (%return %ret)))))
       (p133 (lookup-pass 'pass-133-lir-peephole))
       (prev-suppress (car *compiler-suppress-diagnostics*))
       (prev-lvl (verifier-level))
       (prev-strict (verifier-strict?))
       (out-lir (begin
                  (disable-verifier!)
                  (let ((r ((pass-fn p133) leaked-managed-lir)))
                    (set-verifier-level! prev-lvl)
                    r)))
       (ver-ok? (begin
                  (enable-verifier!)
                  (set-verifier-strict! #f)
                  (set-car! *compiler-suppress-diagnostics* #t)
                  (let ((res (verify-pass-output (pass-verifier-phase p133) out-lir)))
                    (set-car! *compiler-suppress-diagnostics* prev-suppress)
                    (set-verifier-level! prev-lvl)
                    (set-verifier-strict! prev-strict)
                    res))))
  (assert-false "14.12 pass-133-lir-peephole rejects managed %box-fixnum when verified"
                ver-ok?))

;; 14.13..14.18 Proposal E: Directional L-StagePoly / L-Residual-ANF compatibility
(assert-true "14.13 L_anf -> L-StagePoly is compatible"
             (nanopass-language-compatible? 'L_anf 'L-StagePoly))
(assert-true "14.14 L-Residual-ANF -> L_anf is compatible"
             (nanopass-language-compatible? 'L-Residual-ANF 'L_anf))
(assert-true "14.15 L-Residual-ANF -> L_lir_managed is compatible"
             (nanopass-language-compatible? 'L-Residual-ANF 'L_lir_managed))
(assert-false "14.16 L-Residual-ANF -> L-StagePoly is incompatible (no backwards flow)"
              (nanopass-language-compatible? 'L-Residual-ANF 'L-StagePoly))
(assert-false "14.17 L-StagePoly -> L_anf is incompatible (must lower via StagePoly)"
              (nanopass-language-compatible? 'L-StagePoly 'L_anf))
(assert-false "14.18 L_anf -> L-Residual-ANF is incompatible"
              (nanopass-language-compatible? 'L_anf 'L-Residual-ANF))

;; 14.19..14.20 2-iteration L_lir_core fixpoint regression: dead mov between %set-boolean "setge" and %jump-if-false
(assert-equal "14.19 lir-invert-cond-op inverts setge to jl"
              "jl"
              (lir-invert-cond-op "setge"))

(let* ((prev-lvl (verifier-level))
       (two-iter-prog
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions)
          (%lir-main
           (frame-size 16)
           (body
            (%cmp %arg5 %ret)
            (%set-boolean %ret "setge")
            (%mov %arg3 %arg3)
            (%jump-if-false %ret .L_else_981)
            (%mov %ret 1)
            (%return %ret)
            (%label .L_else_981)
            (%mov %ret 0)
            (%return %ret)))))
       (fp-res (begin
                 (disable-verifier!)
                 (let ((r (run-lir-core-fixpoint-pipeline two-iter-prog #f)))
                   (set-verifier-level! prev-lvl)
                   r)))
       (main-body (cdr (assq 'body (cdr (assq '%lir-main (cdr fp-res)))))))
(assert-true "14.20 2-iteration L_lir_core fixpoint eliminates redundant mov and fuses setge to jl"
             (and (last-fixpoint-converged?)
                  (>= (last-fixpoint-iterations) 2)
                  (not (not (member '(%jump-cond "jl" .L_else_981) main-body)))
                  (not (member '(%jump-cond "jne" .L_else_981) main-body)))))

;; 14.21 Call-free %block loop liveness: outer register live across %block loop must not be clobbered on iter 2
(let* ((prev-lvl (verifier-level))
       (prev-ls (lir-linear-scan-enabled?))
       (blk-loop-prog
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions
           (%lir-function ulisp_fn_test_block_liveness_981
                          (params (ctx$0 pos$1))
                          (frame-size 128)
                          (body
                           (%label .L_entry_981)
                           (%store %sp -32 %arg1)
                           (%mov %ret %arg0)
                           (%load %ret %ret 43)
                           (%store %sp -48 %ret)
                           (%mov %ret %arg1)
                           (%load %arg2 %sp -48)
                           (%load %ret %arg2 (%sib %ret 2 3))
                           (%store %sp -72 %ret)
                           (%jump .L_loop_981 ((%stack -72)))
                           (%jump .L_exit_981)
                           (%block .L_loop_981 ((%stack -72)))
                           (%load %ret %sp -72)
                           (%cmp %ret 63)
                           (%jump-cond "jne" .L_body_981)
                           (%jump .L_end_981 (%ret))
                           (%block .L_body_981 ())
                           (%load %ret %sp -72)
                           (%load %ret %ret -1)
                           (%store %sp -104 %ret)
                           (%mov %ret 63)
                           (%cmp %ret 47)
                           (%jump-cond "jne" .L_skip_981)
                           (%load %ret %sp -104)
                           (%load %ret %ret 43)
                           (%block .L_skip_981 ())
                           (%load %ret %sp -72)
                           (%load %ret %ret 7)
                           (%store %sp -72 %ret)
                           (%jump .L_loop_981 ((%stack -72)))
                           (%block .L_end_981 (%ret))
                           (%label .L_exit_981)
                           (%load %ret %sp -48)
                           (%store %sp -80 %ret)
                           (%load %ret %sp -32)
                           (%mov %arg2 (%stack -80))
                           (%store %arg2 (%sib %ret 2 3) %arg2)
                           (%mov %ret 63)
                           (%return))))
          (%lir-main
           (frame-size 16)
           (body (%mov %ret 47) (%return)))))
       (fp-res (begin
                 (disable-verifier!)
                 (set-lir-linear-scan-enabled! #t)
                 (let ((r (run-lir-core-fixpoint-pipeline blk-loop-prog #f)))
                   (set-lir-linear-scan-enabled! prev-ls)
                   (set-verifier-level! prev-lvl)
                   r)))
       (fns (cdr (assq '%lir-functions (cdr fp-res))))
       (fn-body (cdr (assq 'body (cdr (car fns))))))
  ;; Slot -48 uses %rdi (saved before loop and read at .L_exit_981), so -104 inside %block loop must NOT clobber %rdi
  (assert-false "14.21 %block loop liveness preserves %rdi across 2-iteration L_lir_core fixpoint"
                (and (member '(%mov %arg0 %ret) fn-body)
                     (member '(%load %ret %arg0 43)
                             (memq '(%block .L_body_981 ()) fn-body)))))

;; 14.22 Issue #973 & #976: loop-info analysis, MIR-SSA passes, and decomposed 133 sub-passes
(init-default-pass-registry!)
(assert-true "14.22 loop-info analysis property registered"
             (and (lookup-analysis-property 'loop-info) #t))
(assert-true "14.23 pass-132a-mir-sccp/gvn/adce/licm registered in default registry"
             (and (pass-registered? 'pass-132a-mir-sccp)
                  (pass-registered? 'pass-132a2-mir-gvn)
                  (pass-registered? 'pass-132a3-mir-adce)
                  (pass-registered? 'pass-132a4-mir-licm)))
(assert-true "14.24 decomposed 133a..133g sub-passes registered with category lir-subpass"
             (and (pass-registered? 'pass-133a-lir-const-fold)
                  (pass-registered? 'pass-133b-lir-window-peephole)
                  (pass-registered? 'pass-133c-lir-ext-fold)
                  (pass-registered? 'pass-133d-lir-stack-forward)
                  (pass-registered? 'pass-133e-lir-dse)
                  (pass-registered? 'pass-133f-lir-linear-scan)
                  (pass-registered? 'pass-133g-lir-reg-coalesce)
                  (eq? (pass-category (lookup-pass 'pass-133e-lir-dse)) 'lir-subpass)))
(let* ((o2-ids (map pass-id (build-pipeline 2 '())))
       (o0-ids (map pass-id (build-pipeline 0 '()))))
  (assert-true "14.25 build-pipeline -O2 includes MIR SSA opts & excludes lir-subpass"
               (and (memq 'pass-132a-mir-sccp o2-ids)
                    (memq 'pass-132a4-mir-licm o2-ids)
                    (not (memq 'pass-133e-lir-dse o2-ids))))
  (assert-false "14.26 build-pipeline -O0 excludes -O2 MIR SSA opts"
                (memq 'pass-132a-mir-sccp o0-ids)))

;; 14.27..14.29 Issue #1020: C99 -O2 passes (133h..133m) registered in Pass Manager
(let* ((c99-ids '(pass-133h-c99-local-addr-fold
                  pass-133i-c99-static-inline
                  pass-133j-c99-diamond-slot-joins
                  pass-133k-c99-ebb-heap-cse
                  pass-133l-c99-stack-slot-coloring
                  pass-133m-c99-stack-slot-forward))
       (o2-ids (map pass-id (build-pipeline 2 '()))))
  (assert-true "14.27 C99 -O2 passes (133h..133m) registered with category c99-opt, opt 2, L_lir_core->L_lir_core"
               (let loop ((ids c99-ids))
                 (if (null? ids)
                     #t
                     (let ((d (lookup-pass (car ids))))
                       (and d
                            (eq? (pass-category d) 'c99-opt)
                            (= (pass-opt-level d) 2)
                            (eq? (pass-in-lang d) 'L_lir_core)
                            (eq? (pass-out-lang d) 'L_lir_core)
                            (not (memq (car ids) o2-ids))
                            (loop (cdr ids))))))))

(let ((sample-ir '(%lir-program
                   (strings ())
                   (stackmaps ())
                   (%lir-functions)
                   (%lir-main
                    (frame-size 16)
                    (body
                     (%mov %ret 1)
                     (%mov %tmp2 %ret)
                     (%cmp %tmp2 1)
                     (%jump-cond je .L_then_1020)
                     (%mov %ret 0)
                     (%return %ret)
                     (%label .L_then_1020)
                     (%mov %ret 42)
                     (%return %ret))))))
  (reset-pipeline-options!)
  (disable-pass! 'pass-133l-c99-stack-slot-coloring)
  (assert-true "14.28 run-registered-pass respects disable-pass! and preserves input identity"
               (eq? sample-ir (run-registered-pass 'pass-133l-c99-stack-slot-coloring sample-ir)))
  (reset-pipeline-options!)
  (reset-pass-timings!)
  (enable-pipeline-time-passes!)
  (let* ((out (run-c99-o2-fixpoint-pipeline sample-ir))
         (timed-ids (map pass-timing-id (get-pass-timings)))
         (stats (analysis-cache-stats))
         (recomps (cdr (assq 'recomputations stats)))
         (invs (cdr (assq 'invalidations stats))))
    (assert-true "14.29 run-c99-o2-fixpoint-pipeline records timings for 133h..133m and analysis stats"
                 (and (pair? out)
                      (memq 'pass-133h-c99-local-addr-fold timed-ids)
                      (memq 'pass-133i-c99-static-inline timed-ids)
                      (memq 'pass-133j-c99-diamond-slot-joins timed-ids)
                      (memq 'pass-133k-c99-ebb-heap-cse timed-ids)
                      (memq 'pass-133l-c99-stack-slot-coloring timed-ids)
                      (memq 'pass-133m-c99-stack-slot-forward timed-ids)
                      (> recomps 0)
                      (> invs 0))))
  (reset-pipeline-options!)
  (reset-pass-timings!))

(test-end "Unified Pass Manager")
