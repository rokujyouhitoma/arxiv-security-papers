;;; =======================================================================
;;; ULisp Test Suite: Self-SAST Fused Attopass & S-expr / SARIF 2.1.0 Gate
;;; Covers Issue #993 (DSN-33-12, DSN-33-13, DSN-33-42)
;;; =======================================================================

(define (%sast-test-str-contains? hay needle)
  (let ((hlen (string-length hay))
        (nlen (string-length needle)))
    (if (= nlen 0)
        #t
        (if (< hlen nlen)
            #f
            (let outer ((i 0))
              (if (> (+ i nlen) hlen)
                  #f
                  (let inner ((j 0))
                    (if (= j nlen)
                        #t
                        (if (char=? (string-ref hay (+ i j)) (string-ref needle j))
                            (inner (+ j 1))
                            (outer (+ i 1)))))))))))

(define (%sast-test-count-sexpr-nodes node)
  (if (pair? node)
      (let loop ((xs node) (acc 1))
        (if (null? xs)
            acc
            (if (pair? xs)
                (loop (cdr xs) (+ acc (%sast-test-count-sexpr-nodes (car xs))))
                acc)))
      0))

(define-attopass atto-fusion-single-probe
  :head-tags (%add)
  (Expr
    ((%add ,a ,b) #t)))

(define-attopass-suite test-single-probe-suite
  (atto-fusion-single-probe))

(test-begin "Self-SAST & Fused Attopass Suite")

;; -----------------------------------------------------------------------
;; 1. Single-Walk O(N) Fusion Verification
;; -----------------------------------------------------------------------
(let* ((sample-ir
        '(%lir-program
          (%lir-functions
           (%lir-function safe-fn ((a) (b))
             (frame-size 32)
             (body
              (%label %L0)
              (%add %ret %tmp2)
              (%fadd %f0 %f1)
              (%stack -16)
              (%safepoint-poll)
              (%return %ret))))
          (%lir-main
           (frame-size 16)
           (body (%mov %ret 0) (%ret)))))
       (expected-nodes (%sast-test-count-sexpr-nodes sample-ir)))
  (attopass-reset-visit-counter!)
  (assert-true "1-rule fused suite passes clean LIR"
               (run-fused-attopass-suite test-single-probe-suite sample-ir))
  (let ((single-visits (attopass-visit-counter)))
    (attopass-reset-visit-counter!)
    (reset-diagnostic-state!)
    (sast-reset-violations!)
    (assert-true "3-rule sast-lir-suite passes clean LIR"
                 (run-fused-attopass-suite sast-lir-suite sample-ir))
    (let ((fused-visits (attopass-visit-counter)))
      (assert-equal "Fused suite visits each AST node once (matches 1-rule suite)"
                    single-visits fused-visits)
      (assert-equal "Fused suite visit count matches exact AST compound node count"
                    expected-nodes fused-visits)
      (assert-equal "Clean LIR yields 0 Self-SAST violations"
                    0 (sast-violation-count)))))

;; -----------------------------------------------------------------------
;; 2. CWE-119 Static Bounds & NULL Dereference Audit
;; -----------------------------------------------------------------------
(let ((bad-lir
       '(%lir-program
         (%lir-functions
          (%lir-function bad-cwe119 ()
            (frame-size 32)
            (body
             (%stack -64)
             (%load %ret 0 0)
             (%alloc %tmp2 -16))))
         (%lir-main))))
  (reset-diagnostic-state!)
  (set-diagnostic-format-mode! 'sarif)
  (sast-reset-violations!)
  (assert-false "CWE-119 flags OOB stack offset, NULL deref, negative %alloc"
                (sast-audit-lir-program bad-lir))
  (assert-true "CWE-119 emitted >= 3 diagnostics"
               (>= (sast-violation-count) 3))
  (assert-true "CWE-119 recorded SAST-CWE-119 diagnostic code"
               (and (pair? (diagnostic-collected-list))
                    (eq? (diagnostic-code (car (diagnostic-collected-list))) 'SAST-CWE-119))))

;; -----------------------------------------------------------------------
;; 3. CWE-843 Register Domain, Call ABI (#988), & LIR Op Arity
;; -----------------------------------------------------------------------
(let ((bad-lir-domain
       '(%lir-program
         (%lir-functions
          (%lir-function bad-cwe843 ()
            (frame-size 32)
            (body
             (%fadd %ret %f1)
             (%add %f0 %tmp2)
             (%c-call puts %ret 9 0)
             (%c-call puts %ret 0 999)
             (%mov %ret))))
         (%lir-main))))
  (reset-diagnostic-state!)
  (set-diagnostic-format-mode! 'sarif)
  (sast-reset-violations!)
  (assert-false "CWE-843 flags GPR/XMM mix, invalid %al, corrupted abi_info, bad LIR arity"
                (sast-audit-lir-program bad-lir-domain))
  (assert-true "CWE-843 emitted multiple diagnostics (>= 4)"
               (>= (sast-violation-count) 4)))

;; Verify valid C99 / SysV ABI LIR passes CWE-843 cleanly
(let ((good-lir-abi
       '(%lir-program
         (%lir-functions
          (%lir-function good-abi ()
            (frame-size 32)
            (body
             (%fadd %f0 %f1)
             (%add %ret %tmp2)
             (%c-call printf %ret 2 67)
             (%mov %ret %tmp2)
             (%ret))))
         (%lir-main))))
  (reset-diagnostic-state!)
  (set-diagnostic-format-mode! 'sarif)
  (sast-reset-violations!)
  (assert-true "Valid LIR ABI & register domains pass sast-audit-lir-program"
               (sast-audit-lir-program good-lir-abi))
  (assert-equal "Valid LIR produces 0 violations" 0 (sast-violation-count)))

;; -----------------------------------------------------------------------
;; 4. CWE-400 Frame Size & Managed Unsafepointed Tight Loop Audit
;; -----------------------------------------------------------------------
(let ((bad-lir-cwe400
       '(%lir-program
         (%lir-functions
          (%lir-function bad-frame ()
            (frame-size 2097152)
            (body
             (%label %loop)
             (%add %ret 1)
             (%jump %loop))))
         (%lir-main))))
  (reset-diagnostic-state!)
  (set-diagnostic-format-mode! 'sarif)
  (sast-reset-violations!)
  (set-car! *sast-managed-mode* #t)
  (assert-false "CWE-400 flags huge frame-size and unsafepointed loop in managed mode"
                (sast-audit-lir-program bad-lir-cwe400))
  (assert-equal "CWE-400 emitted 2 violations (frame-size + tight loop)"
                2 (sast-violation-count)))

;; Unmanaged C99 loop without GC safepoint should NOT false-positive
(let ((c99-loop-lir
       '(%lir-program
         (%lir-functions
          (%lir-function c99-loop ()
            (frame-size 64)
            (body
             (%label %L1)
             (%add %ret 1)
             (%jump %L1))))
         (%lir-main))))
  (reset-diagnostic-state!)
  (set-diagnostic-format-mode! 'sarif)
  (sast-reset-violations!)
  (set-car! *sast-managed-mode* #f)
  (assert-true "Unmanaged/C99 mode does not false-positive on tight loops"
               (sast-audit-lir-program c99-loop-lir))
  (assert-equal "Unmanaged tight loop yields 0 violations" 0 (sast-violation-count))
  (set-car! *sast-managed-mode* #t))

;; -----------------------------------------------------------------------
;; 5. Scheme Self-Hosting Subset (SAST-SELFHOST-001..006) & CSP (SAST-CSP-001)
;; -----------------------------------------------------------------------
(let ((bad-forms
       '((define (variadic . rest) rest)
         (case-lambda ((a b c d e f g) a))
         (+ 1 2 3)
         (make-string 10 #\a)
         (map car xs)
         (begin (set! x 1) x)
         (cond ((procedure? x) 1) ((pair? x) 2) (else 3))
         (stage-lift (lambda (z) z))
         (stage-lift (cons '%box 1)))))
  (reset-diagnostic-state!)
  (set-diagnostic-format-mode! 'sarif)
  (sast-reset-violations!)
  (assert-false "Self-host + CSP bad forms trigger SAST gate failure"
                (sast-audit-scheme-forms bad-forms "tests/fault_injection.scm"))
  (assert-equal "All 9 self-host + CSP fault injections detected"
                9 (sast-violation-count)))

(let ((clean-forms
       '((define (safe-helper x y)
           (cond
             ((pair? x) (car x))
             ((procedure? x) (x y))
             (else (+ x y))))
         (define (boxed-state init)
           (let ((b (cons init '())))
             (set-car! b (+ (car b) 1))
             (car b))))))
  (reset-diagnostic-state!)
  (set-diagnostic-format-mode! 'sarif)
  (sast-reset-violations!)
  (assert-true "Clean self-host Scheme forms pass sast-audit-scheme-forms"
               (sast-audit-scheme-forms clean-forms "tests/clean_subset.scm"))
  (assert-equal "Clean self-host Scheme forms yield 0 violations"
                0 (sast-violation-count)))

;; -----------------------------------------------------------------------
;; 6. S-Expression Round-Trip & SARIF 2.1.0 JSON + Path Traversal Gate
;; -----------------------------------------------------------------------
(reset-diagnostic-state!)
(set-diagnostic-format-mode! 'sarif)
(let* ((sp (make-source-span "compiler/foo\"bar\\baz.scm" 42 7 42 20 "msg" 1))
       (d (make-diagnostic 'error 'SAST-CWE-843 sp "Quoted \"err\"\nline\\two")))
  (diagnostic-add-note! d "note-1")
  (diagnostic-add-help! d "help-1")
  (report-diagnostic d)
  ;; S-expression read-back round-trip (1-line compact & multi-line pretty)
  (let* ((sexpr-txt (format-diagnostic-sexpr d))
         (pretty-txt (format-diagnostic-sexpr-pretty d))
         (parsed (read (open-input-string sexpr-txt)))
         (parsed-pretty (read (open-input-string pretty-txt))))
    (assert-true "S-expr round-trip parses as (diagnostic ...)"
                 (and (pair? parsed) (eq? (car parsed) 'diagnostic)))
    (assert-false "Compact S-expr keeps single-line layout without field indent"
                  (%sast-test-str-contains? sexpr-txt "\n  (code"))
    (assert-true "Pretty S-expr formats indented fields and round-trips equal?"
                 (and (%sast-test-str-contains? pretty-txt "\n  (code SAST-CWE-843)")
                      (%sast-test-str-contains? pretty-txt "\n  (cwe \"CWE-843\")")
                      (equal? parsed parsed-pretty)))
    (assert-equal "S-expr round-trip preserves code SAST-CWE-843"
                  'SAST-CWE-843 (cadr (assq 'code (cdr parsed))))
    (assert-equal "S-expr round-trip enriches CWE-843"
                  "CWE-843" (cadr (assq 'cwe (cdr parsed)))))
  ;; Format mode allowlist (human | sexpr | sexpr-pretty | sarif)
  (set-diagnostic-format-mode! 'sexpr-pretty)
  (assert-equal "diagnostic-format-mode accepts 'sexpr-pretty"
                'sexpr-pretty (diagnostic-format-mode))
  (set-diagnostic-format-mode! 'invalid-unknown-format)
  (assert-equal "Unknown diagnostic format safely falls back to 'human"
                'human (diagnostic-format-mode))
  (set-diagnostic-format-mode! 'sarif)
  ;; SARIF 2.1.0 JSON schema & escaping checks
  (let ((sarif (format-diagnostics-sarif-json))
        (esc-sample (sarif-json-escape-string "foo\"bar\\baz\nqux")))
    (assert-true "SARIF contains schema and version 2.1.0"
                 (and (%sast-test-str-contains? sarif "\"version\":\"2.1.0\"")
                      (%sast-test-str-contains? sarif "\"$schema\"")))
    (assert-true "SARIF escapes quotes, backslashes, and newlines in message and strings"
                 (and (%sast-test-str-contains? sarif "\\\"err\\\"\\nline\\\\two")
                      (string=? esc-sample "\"foo\\\"bar\\\\baz\\nqux\"")))))

;; THREAT-993-1 Path Traversal & NUL Validation
(assert-false "Rejects '../evil.sarif' path traversal"
              (diagnostic-safe-output-path? "../evil.sarif"))
(assert-false "Rejects embedded '/tmp/../etc/passwd' traversal"
              (diagnostic-safe-output-path? "/tmp/../etc/passwd"))
(assert-false "Rejects empty SARIF path"
              (diagnostic-safe-output-path? ""))
(assert-false "Rejects embedded NUL byte in SARIF path"
              (diagnostic-safe-output-path? (string #\a (integer->char 0) #\b)))
(assert-true "Accepts normal output path 'build/self_sast.sarif'"
             (diagnostic-safe-output-path? "build/self_sast.sarif"))
(set-diagnostic-sarif-out! "build/self_sast.sarif")
(assert-equal "set-diagnostic-sarif-out! stores safe path"
              "build/self_sast.sarif" (diagnostic-sarif-out))
(set-diagnostic-sarif-out! #f)
(assert-false "set-diagnostic-sarif-out! #f clears path"
              (diagnostic-sarif-out))

;; -----------------------------------------------------------------------
;; 7. Compile-Time Overhead Benchmark (< 1% Target)
;; -----------------------------------------------------------------------
(let* ((bench-prog
        '(%lir-program
          (%lir-functions
           (%lir-function bench-fn ((x))
             (frame-size 32)
             (body
              (%label %B0)
              (%mov %ret x)
              (%add %ret 1)
              (%sub %ret 1)
              (%imul %ret 2)
              (%safepoint-poll)
              (%return %ret))))
          (%lir-main
           (frame-size 16)
           (body (%mov %ret 42) (%ret)))))
       (t-sast-0 (current-jiffy))
       (_ (let loop ((i 0))
            (if (< i 200)
                (begin
                  (sast-audit-lir-program bench-prog)
                  (loop (+ i 1))))))
       (t-sast-1 (current-jiffy))
       (t-compile-0 (current-jiffy))
       (_2 (let loop ((i 0))
             (if (< i 200)
                 (begin
                   (run-pass-pipeline '((define (f x) (+ x 1)) (f 41)) #f #f)
                   (loop (+ i 1))))))
       (t-compile-1 (current-jiffy))
       (sast-dt (- t-sast-1 t-sast-0))
       (comp-dt (max 1 (- t-compile-1 t-compile-0))))
  (display "Self-SAST 200x LIR audit jiffies: ") (display sast-dt)
  (display ", 200x pipeline compile jiffies: ") (display comp-dt) (newline)
  (assert-true "Self-SAST LIR audit takes < 1% of full compile time"
               (< (* sast-dt 100) comp-dt)))

(test-end)
(assert-report)
