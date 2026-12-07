;;; =======================================================================
;;; Self-DAST Integration Test Suite (Issue #996)
;;; Covers:
;;;   1. PEG Grammar Inversion & 15-Grammar Fuzzing (valid/boundary/chaos)
;;;   2. True Triple Differential Oracle (Now Ref x LIR Shadow VM x Native ELF)
;;;      for both Scheme (Stage-Poly + Metamorphic) and C99 Programs
;;;   3. Fault Injection #1: Silent Peephole Bug + Structure-Aware Shrinking
;;;   4. Fault Injection #2: C99 OOB Memory Access Missing-Trap Mismatch
;;; Conforms to DSN-33-03, Issue #996, and Zero Local `set!` (ULisp AOT Safe).
;;; =======================================================================

(enable-verifier!)
(set-verifier-level! 3)
(set-verifier-strict! #t)

(test-begin "Self-DAST: PEG Inversion Fuzzer, True Triple Oracle & Shrinker (Issue #996)")

(define *dast-deep-mode?*
  (let ((v (get-environment-variable "ULISP_DAST_DEEP")))
    (and v (string=? v "1"))))

(define *dast-tmp-dir*
  (cond-expand
    (gauche (string-append "build/dast_tmp_" (number->string (sys-getpid))))
    (else "build/dast_tmp")))

;; CWE-22 / THREAT-996-2 sandbox path guard
(define (%dast-safe-leaf-name? name)
  (and (string? name)
       (> (string-length name) 0)
       (let ((n (string-length name)))
         (let loop ((i 0))
           (if (>= i n)
               #t
               (let ((ch (string-ref name i)))
                 (if (or (char=? ch #\/)
                         (char=? ch #\\)
                         (= (char->integer ch) 0)
                         (and (char=? ch #\.)
                              (< (+ i 1) n)
                              (char=? (string-ref name (+ i 1)) #\.)))
                     #f
                     (loop (+ i 1)))))))))

(define (dast-tmp-path leaf)
  (if (not (%dast-safe-leaf-name? leaf))
      (error "Unsafe DAST temp filename rejected (THREAT-996-2)" leaf)
      (string-append *dast-tmp-dir* "/" leaf)))

(define (dast-ensure-tmp!)
  (process-exec (list "mkdir" "-p" *dast-tmp-dir*)))

(define (dast-cleanup-tmp!)
  (process-exec (list "rm" "-rf" *dast-tmp-dir*)))

(dast-ensure-tmp!)

(define (dast-run-elf-status bin-path arg-list)
  (cond-expand
    (gauche
     (let* ((p (run-process (cons bin-path arg-list) :wait #t))
            (st (process-exit-status p)))
       (if (sys-wait-signaled? st)
           (list 'trap #f (list 'signal (sys-wait-termsig st)))
           (let ((code (bitwise-and (sys-wait-exit-status st) 255)))
             (if (>= code 128)
                 (list 'trap #f (list 'exit-trap code))
                 (list 'ok code #f))))))
    (else
     (let ((code (bitwise-and (process-exec (cons bin-path arg-list)) 255)))
       (if (>= code 128)
           (list 'trap #f (list 'exit-trap code))
           (list 'ok code #f))))))

(define (dast-run-scheme-elf-value bin-path out-path)
  (cond-expand
    (gauche
     (let* ((p (run-process (list "env" "ULISP_PRINT_RESULT=1" bin-path)
                            :output out-path
                            :wait #t))
            (st (process-exit-status p)))
       (if (sys-wait-signaled? st)
           (list 'trap #f (list 'signal (sys-wait-termsig st)))
           (let ((code (sys-wait-exit-status st)))
             (if (not (= code 0))
                 (list 'trap #f (list 'exit-code code))
                 (let ((val (call-with-input-file out-path
                              (lambda (in) (read in)))))
                   (if (eof-object? val)
                       (list 'trap #f 'eof-output)
                       (list 'ok val #f))))))))
    (else
     (list 'trap #f 'unsupported-host))))

(define (dast-write-bytevector-file path bv)
  (call-with-output-file path
    (lambda (port)
      (if (binary-port? port)
          (write-bytevector bv port)
          (let ((len (bytevector-length bv)))
            (let loop ((i 0))
              (if (< i len)
                  (begin
                    (write-char (integer->char (bytevector-u8-ref bv i)) port)
                    (loop (+ i 1))))))))
    :if-exists :supersede))

;;; -----------------------------------------------------------------------
;;; Residual ANF -> Scheme Converter (for LIR & Native ELF Lowering)
;;; -----------------------------------------------------------------------
(define (dast-anf->scheme expr)
  (cond
    ((not (pair? expr)) expr)
    ((eq? (car expr) 'atom-value)
     (let ((v (cadr expr)))
       (if (and (pair? v) (eq? (car v) 'quote))
           v
           (dast-anf->scheme v))))
    ((eq? (car expr) 'quote) expr)
    ((or (eq? (car expr) 'let-anf)
         (eq? (car expr) 'let-call))
     (let* ((bindings (cadr expr))
            (body (caddr expr))
            (b (car bindings)))
       (list 'let
             (list (list (car b) (dast-anf->scheme (cadr b))))
             (dast-anf->scheme body))))
    ((eq? (car expr) 'if-anf)
     (list 'if
           (dast-anf->scheme (cadr expr))
           (dast-anf->scheme (caddr expr))
           (dast-anf->scheme (cadddr expr))))
    ((eq? (car expr) 'let)
     (let ((bindings (cadr expr))
           (body (cddr expr)))
       (cons 'let
             (cons (map (lambda (b)
                          (list (car b) (dast-anf->scheme (cadr b))))
                        bindings)
                   (map dast-anf->scheme body)))))
    (else
     (map dast-anf->scheme expr))))

(define (dast-wrap-env expr env)
  (let loop ((rest env) (acc '()))
    (if (null? rest)
        (if (null? acc)
            expr
            (list 'let (reverse acc) expr))
        (let ((entry (car rest)))
          (if (and (pair? entry) (symbol? (car entry)))
              (loop (cdr rest)
                    (cons (list (car entry) (cdr entry)) acc))
              (loop (cdr rest) acc))))))

;;; -----------------------------------------------------------------------
;;; Scheme True Triple Oracle Runners (Leg ② LIR VM + Leg ③ Native ELF)
;;; -----------------------------------------------------------------------
(define *dast-bin-seq* (cons 0 '()))

(define (dast-next-seq!)
  (let ((n (+ (car *dast-bin-seq*) 1)))
    (set-car! *dast-bin-seq* n)
    n))

(define (dast-write-lines-file path lines)
  (call-with-output-file path
    (lambda (port)
      (for-each (lambda (line)
                  (display line port)
                  (newline port))
                lines))
    :if-exists :supersede))

(define (dast-scheme-lir-runner residual-ast env)
  (let* ((scm-form (dast-wrap-env (dast-anf->scheme residual-ast) env))
         (lir (guard (ex (else #f))
                (run-pass-pipeline (list scm-form) #f #f))))
    (if (not lir)
        (list 'trap #f 'run-pass-pipeline-error)
        (let* ((res (eval-lir-dast-oracle lir 200000))
               (st (car res)))
          (if (eq? st 'ok)
              (let ((raw-s64 (lir-vm-s64 (cadr res))))
                ;; ULisp Scheme fixnums have 2-bit zero tag (val * 4)
                (list 'ok (quotient raw-s64 4) #f))
              (list st #f (caddr res)))))))

(define (dast-scheme-native-runner residual-ast env)
  (let* ((scm-form (dast-wrap-env (dast-anf->scheme residual-ast) env))
         (seq (dast-next-seq!))
         (s-path (dast-tmp-path (string-append "scm_" (number->string seq) ".s")))
         (o-path (dast-tmp-path (string-append "scm_" (number->string seq) ".o")))
         (bin-path (dast-tmp-path (string-append "scm_" (number->string seq) ".bin")))
         (out-path (dast-tmp-path (string-append "scm_" (number->string seq) ".out")))
         (lir (guard (ex (else #f))
                (run-pass-pipeline (list scm-form) #f #f))))
    (if (not lir)
        (list 'trap #f 'run-pass-pipeline-error)
        (let ((lines-box (cons '() '())))
          (with-emit-line-sink
           (lambda (line)
             (set-car! lines-box (cons line (car lines-box))))
           (lambda ()
             (emit-x86-64 lir 'none)))
          (dast-write-lines-file s-path (reverse (car lines-box)))
          (let ((as-rc (process-exec (list "as" "--64" s-path "-o" o-path))))
            (if (not (= as-rc 0))
                (list 'trap #f 'native-as-ld-error)
                (let ((ld-rc (process-exec (list "ld" "-m" "elf_x86_64" "-static" o-path "-o" bin-path))))
                  (if (not (= ld-rc 0))
                      (list 'trap #f 'native-as-ld-error)
                      (dast-run-scheme-elf-value bin-path out-path)))))))))

;;; -----------------------------------------------------------------------
;;; Group 1: All 15 PEG Grammars Inversion Fuzzing (valid/boundary/chaos)
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: 15-Grammar PEG Inversion Fuzzing (valid/boundary/chaos) ---\n")

(define *all-15-grammars*
  '("../tools/grammars/calc.peg"
    "../tools/grammars/search_query.peg"
    "../tools/grammars/graph_query.peg"
    "../tools/grammars/yaml_frontmatter.peg"
    "../tools/grammars/sql_expr.peg"
    "../tools/grammars/sql_dql.peg"
    "../tools/grammars/sql_dml.peg"
    "../tools/grammars/sql_ddl.peg"
    "../tools/grammars/sql_admin.peg"
    "../tools/grammars/bibtex.peg"
    "../tools/grammars/pdf_cmap.peg"
    "../tools/grammars/turtle.peg"
    "../tools/grammars/peg_meta.peg"
    "../tools/grammars/c99.peg"
    "workbench/examples/cti_ql.peg"))

(define (dast-augment-cti-ql-ast raw-ast)
  (let* ((raw-rules (peg-grammar-def-rules raw-ast))
         (token-rules
          (list
           (make-peg-rule-def
            'ws
            (make-peg-repeat-expr (make-peg-char-class-expr " \t" #f) 0 #f)
            #f #f)
           (make-peg-rule-def
            'NEWLINE
            (make-peg-choice-expr
             (list (make-peg-lit-expr "\r\n")
                   (make-peg-lit-expr "\n")
                   (make-peg-lit-expr "\r")))
            #f #f)
           (make-peg-rule-def
            'ENDMARKER
            (make-peg-pred-expr (make-peg-any-char-expr) #f)
            #f #f)
           (make-peg-rule-def
            'STRING
            (make-peg-seq-expr
             (list (make-peg-lit-expr "\"")
                   (make-peg-repeat-expr (make-peg-char-class-expr "\"\r\n" #t) 0 #f)
                   (make-peg-lit-expr "\"")))
            #t #f)
           (make-peg-rule-def
            'NUMBER
            (make-peg-seq-expr
             (list (make-peg-repeat-expr (make-peg-char-class-expr "0-9" #f) 1 #f)
                   (make-peg-opt-expr
                    (make-peg-seq-expr
                     (list (make-peg-lit-expr ".")
                           (make-peg-repeat-expr (make-peg-char-class-expr "0-9" #f) 1 #f))))))
            #t #f))))
    (make-peg-grammar-def
     (peg-grammar-def-name raw-ast)
     (append raw-rules token-rules)
     (peg-grammar-def-directives raw-ast))))

(define (dast-load-grammar-ast gpath)
  (let* ((text (read-all-file-text gpath))
         (ast (parse-peg-grammar text)))
    (if (and (>= (string-length gpath) 10)
             (string=? (substring gpath (- (string-length gpath) 10) (string-length gpath))
                       "cti_ql.peg"))
        (dast-augment-cti-ql-ast ast)
        ast)))

(define (dast-try-parse parser txt)
  (guard (ex (else 'handled-error))
    (peg-parse-partial parser txt)))

(let* ((rng (make-peg-rng 996001))
       (n-valid (if *dast-deep-mode?* 12 3))
       (n-bound (if *dast-deep-mode?* 8 2))
       (n-chaos (if *dast-deep-mode?* 15 3))
       (total-cases (cons 0 '()))
       (crashes (cons 0 '()))
       (grammars-ok (cons 0 '())))
  (for-each
   (lambda (gpath)
     (let* ((ast (dast-load-grammar-ast gpath))
            (rules (peg-grammar-def-rules ast))
            (entry-sym (peg-rule-def-name (car rules)))
            (min-h (peg-compute-grammar-min-heights ast))
            (parser (compile-peg-grammar ast))
            (entry-min (let ((p (assq entry-sym min-h)))
                         (if p (cdr p) 9999)))
            (valid-ok-count (cons 0 '())))
       (assert-true (string-append "Grammar finite min-height: " gpath)
                    (< entry-min 9999))
       ;; valid strategy
       (let loop ((i 0))
         (if (< i n-valid)
             (let* ((sample (peg-fuzz-generate ast entry-sym rng 'valid 6 300))
                    (res (dast-try-parse parser sample)))
               (set-car! total-cases (+ (car total-cases) 1))
               (if (eq? res 'handled-error)
                   (set-car! crashes (+ (car crashes) 1)))
               (if (pair? res)
                   (set-car! valid-ok-count (+ (car valid-ok-count) 1)))
               (loop (+ i 1)))))
       ;; boundary strategy
       (let loop ((i 0))
         (if (< i n-bound)
             (let* ((sample (peg-fuzz-generate ast entry-sym rng 'boundary 8 300))
                    (res (dast-try-parse parser sample)))
               (set-car! total-cases (+ (car total-cases) 1))
               (if (eq? res 'handled-error)
                   (set-car! crashes (+ (car crashes) 1)))
               (loop (+ i 1)))))
       ;; chaos strategy
       (let loop ((i 0))
         (if (< i n-chaos)
             (let* ((base (peg-fuzz-generate ast entry-sym rng 'valid 4 150))
                    (chaos (peg-fuzz-mutate-chaos base rng))
                    (res (dast-try-parse parser chaos)))
               (set-car! total-cases (+ (car total-cases) 1))
               (if (eq? res 'handled-error)
                   (set-car! crashes (+ (car crashes) 1)))
               (loop (+ i 1)))))
       (set-car! grammars-ok (+ (car grammars-ok) 1))
       (display (string-append "  [GRAMMAR] " gpath
                               " (entry=" (symbol->string entry-sym)
                               ", min-h=" (number->string entry-min)
                               ", valid-accepted=" (number->string (car valid-ok-count))
                               "/" (number->string n-valid) ")\n"))))
   *all-15-grammars*)
  (assert-equal "1.1 All 15 .peg grammars completed min-height & fuzzing"
                15
                (car grammars-ok))
  (assert-equal "1.2 Zero parser crashes/exceptions across valid/boundary/chaos"
                0
                (car crashes))
  (display (string-append "  Total PEG fuzz inputs executed safely: "
                          (number->string (car total-cases)) "\n")))

;;; -----------------------------------------------------------------------
;;; Group 2: True Triple Differential Oracle (Scheme & C99 + Metamorphic)
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: True Triple Differential Oracle (Scheme + C99 + Metamorphic) ---\n")

(define *scheme-oracle-seeds*
  (list
   (cons '(+ 10 32) '())
   (cons '(- (* 7 8) 14) '())
   (cons '(let ((a 5) (b 9)) (+ (* a b) (- b a))) '())
   (cons '(let ((x 11)) (if (= x 11) (+ x 100) (* x 3))) '())
   (cons '(let ((k 4)) (let ((m (* k 5))) (- (+ m k) 2))) '())
   (cons '(if (< 3 9) (+ (* 6 7) 1) 0) '())))

(let* ((rng (make-peg-rng 996002))
       (meta-rounds (if *dast-deep-mode?* 3 1))
       (checked (cons 0 '())))
  (for-each
   (lambda (seed-pair)
     (let ((expr (car seed-pair))
           (env (cdr seed-pair)))
       (let ((res0 (run-true-triple-differential-oracle
                    expr env dast-scheme-lir-runner dast-scheme-native-runner)))
         (assert-equal (string-append "2.1 Scheme Triple Parity base: "
                                      (number->string (cadr (list-ref res0 2))))
                       (list #t 'exact-triple-match)
                       (list (car res0) (cadr res0)))
         (set-car! checked (+ (car checked) 1)))
       ;; Metamorphic equivalents
       (let loop ((r 0))
         (if (< r meta-rounds)
             (let* ((mexpr (peg-fuzz-metamorphic-scheme expr rng))
                    (resm (run-true-triple-differential-oracle
                           mexpr env dast-scheme-lir-runner dast-scheme-native-runner)))
               (assert-equal "2.2 Scheme Metamorphic Triple Parity (Now == LIR == Native ELF)"
                             (list #t 'exact-triple-match)
                             (list (car resm) (cadr resm)))
               (set-car! checked (+ (car checked) 1))
               (loop (+ r 1)))))))
   *scheme-oracle-seeds*)
  (display (string-append "  Scheme triple differential checks passed: "
                          (number->string (car checked)) "\n")))

;; C99 Triple Differential Oracle helper:
;; Leg 1: host cc -O0
;; Leg 2: ULisp C99 -> LIR Shadow VM (eval-lir-dast-oracle with sanitize-bounds?)
;; Leg 3: ULisp Native x86-64 ELF (c-driver-main -O2)
(define (dast-check-c99-triple label c-src sanitize-bounds?)
  (let* ((seq (dast-next-seq!))
         (c-path (dast-tmp-path (string-append "c99_" (number->string seq) ".c")))
         (ref-bin (dast-tmp-path (string-append "c99_" (number->string seq) "_ref.bin")))
         (nat-bin (dast-tmp-path (string-append "c99_" (number->string seq) "_nat.bin"))))
    (call-with-output-file c-path (lambda (p) (display c-src p)) :if-exists :supersede)
    ;; Leg 1: Reference host C (-O0)
    (let ((cc-rc (process-exec (list "cc" "-O0" c-path "-o" ref-bin))))
      (assert-equal (string-append label " [cc -O0 ref compile]") 0 cc-rc))
    (let* ((leg1 (dast-run-elf-status ref-bin '()))
           ;; Leg 2: Checked LIR Shadow VM (#962/#964/#997)
           (lir (c99-compile-string-to-lir c-src c-path (list (cons 'sanitize-bounds? sanitize-bounds?))))
           (vm-res (eval-lir-dast-oracle lir 200000))
           (leg2 (if (eq? (car vm-res) 'ok)
                     (list 'ok (bitwise-and (lir-vm-s64 (cadr vm-res)) 255) #f)
                     (list (car vm-res) #f (caddr vm-res))))
           ;; Leg 3: ULisp Native x86-64 ELF via c-driver-main
           (drv-args (append (if sanitize-bounds? '("--sanitize-bounds") '())
                             (list "-O2" c-path "-o" nat-bin)))
           (_ (c-driver-main drv-args))
           (leg3 (dast-run-elf-status nat-bin '())))
      (assert-equal (string-append label " [Leg1 == Leg2]") (list (car leg1) (cadr leg1)) (list (car leg2) (cadr leg2)))
      (assert-equal (string-append label " [Leg2 == Leg3]") (list (car leg2) (cadr leg2)) (list (car leg3) (cadr leg3))))))

(let ((rng (make-peg-rng 996003))
      (c99-cases
       (list
        (cons "2.3 C99 arith & loop"
              (cons "int a = 7; int b = 5; int s = 0; for (int i = 0; i < 4; i++) { s = s + a + i; }"
                    "(s * b) & 127"))
        (cons "2.4 C99 local array sum"
              (cons "int arr[4] = {10, 20, 30, 40}; int sum = 0; for (int i = 0; i < 4; i++) { sum += arr[i]; }"
                    "sum - 25"))
        (cons "2.5 C99 branch & ternary"
              (cons "int x = 19; int y = (x > 10) ? (x * 2 - 5) : (x + 3);"
                    "y + 4")))))
  (for-each
   (lambda (entry)
     (let* ((label (car entry))
            (body (cadr entry))
            (ret (cddr entry))
            (base-src (string-append "int main(void) {\n" body "\n  return " ret ";\n}\n"))
            (meta-src (string-append "int main(void) {\n"
                                     (peg-fuzz-metamorphic-c99 body ret rng)
                                     "}\n")))
       (dast-check-c99-triple (string-append label " (base)") base-src #f)
       (dast-check-c99-triple (string-append label " (metamorphic)") meta-src #t)))
   c99-cases))

;;; -----------------------------------------------------------------------
;;; Group 3: Fault Injection #1 (Silent Miscompilation Bug + AST Shrinking)
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Fault Injection #1 (Silent Codegen Bug & Shrinking) ---\n")

(define (dast-inject-mul2->mul3 expr)
  (cond
    ((not (pair? expr)) expr)
    ((and (eq? (car expr) '*)
          (= (length expr) 3)
          (equal? (caddr expr) 2))
     (list '* (dast-inject-mul2->mul3 (cadr expr)) 3))
    (else
     (cons (dast-inject-mul2->mul3 (car expr))
           (dast-inject-mul2->mul3 (cdr expr))))))

(define (dast-buggy-scheme-native-runner residual-ast env)
  (let* ((corrupted (dast-inject-mul2->mul3 (dast-anf->scheme residual-ast))))
    (dast-scheme-native-runner corrupted env)))

(define (dast-expr-valid-scheme? e)
  (and (pair? e)
       (memq (car e) '(+ - * let if))
       (>= (shrink-sexpr-size e) 3)))

(define (dast-silent-bug-fails? expr)
  (let ((res (run-true-triple-differential-oracle
              expr
              '((x . 14))
              '((x . dynamic))
              dast-scheme-lir-runner
              dast-buggy-scheme-native-runner)))
    (and (not (car res))
         (eq? (cadr res) 'lir-vs-native-mismatch))))

(let* ((bloated-failing-expr
        '(let ((unused1 100)
               (unused2 (+ 20 30)))
           (if (< 1 5)
               (+ (* x 2) (+ 1 2))
               (* unused1 unused2))))
       (oracle-res (run-true-triple-differential-oracle
                    bloated-failing-expr
                    '((x . 14))
                    '((x . dynamic))
                    dast-scheme-lir-runner
                    dast-buggy-scheme-native-runner)))
  (assert-equal "3.1 Triple Oracle detects injected silent native bug"
                #f
                (car oracle-res))
  (assert-equal "3.2 Diagnostic classifies LIR VM vs Native ELF mismatch"
                'lir-vs-native-mismatch
                (cadr oracle-res))
  (let* ((shrunk (shrink-failing-case
                  bloated-failing-expr
                  dast-silent-bug-fails?
                  dast-expr-valid-scheme?
                  120))
         (min-expr (car shrunk))
         (orig-sz (cadr shrunk))
         (new-sz (caddr shrunk))
         (steps-used (cadddr shrunk)))
    (display (string-append "  Shrunk failing expr: size "
                            (number->string orig-sz) " -> "
                            (number->string new-sz) " in "
                            (number->string steps-used) " steps => "))
    (write min-expr)
    (newline)
    (assert-true "3.3 Shrinker monotonically reduced AST size" (< new-sz orig-sz))
    (assert-true "3.4 Minimized AST still triggers exact triple mismatch"
                 (dast-silent-bug-fails? min-expr))))

;;; -----------------------------------------------------------------------
;;; Group 4: Fault Injection #2 (C99 OOB Array Access Missing-Trap Mismatch)
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: Fault Injection #2 (C99 OOB Missing-Trap Mismatch) ---\n")

(let* ((oob-c-src
        (string-append
         "int main(void) {\n"
         "  int arr[4] = {10, 20, 30, 40};\n"
         "  volatile int idx = 6;\n"
         "  return arr[idx] & 127;\n"
         "}\n"))
       (seq (dast-next-seq!))
       (c-path (dast-tmp-path (string-append "c99_oob_" (number->string seq) ".c")))
       (unprot-bin (dast-tmp-path (string-append "c99_oob_unprot_" (number->string seq) ".bin")))
       (prot-bin (dast-tmp-path (string-append "c99_oob_prot_" (number->string seq) ".bin"))))
  (call-with-output-file c-path (lambda (p) (display oob-c-src p)) :if-exists :supersede)
  ;; Leg 2: LIR Shadow VM with sanitize-bounds? = #t MUST trap on OOB!
  (let* ((lir-checked (c99-compile-string-to-lir oob-c-src c-path '((sanitize-bounds? . #t))))
         (vm-res (eval-lir-dast-oracle lir-checked 200000))
         (leg2-trap (list (car vm-res) #f (caddr vm-res))))
    (assert-equal "4.1 Shadow LIR VM trapped C99 OOB access" 'trap (car leg2-trap))
    ;; Leg 3 (faulty): native ELF compiled WITHOUT --sanitize-bounds silently reads stack memory
    (c-driver-main (list "-O2" c-path "-o" unprot-bin))
    (let* ((leg3-unprot (dast-run-elf-status unprot-bin '()))
           (oracle-oob
            (run-true-triple-differential-oracle
             0 '()
             (lambda (_res _env) leg2-trap)
             (lambda (_res _env) leg3-unprot))))
      (assert-equal "4.2 Unprotected native OOB vs Checked Shadow VM yields #f"
                    #f
                    (car oracle-oob))
      (assert-equal "4.3 Oracle classifies C99 stripped bounds check as 'missing-trap-mismatch"
                    'missing-trap-mismatch
                    (cadr oracle-oob)))
    ;; Positive parity control: Native ELF compiled WITH --sanitize-bounds also traps (SIGILL ud2)
    (c-driver-main (list "--sanitize-bounds" "-O2" c-path "-o" prot-bin))
    (let* ((leg3-prot (dast-run-elf-status prot-bin '()))
           (oracle-parity
            (run-true-triple-differential-oracle
             0 '()
             (lambda (_res _env) leg2-trap)
             (lambda (_res _env) leg3-prot))))
      (assert-equal "4.4 Native --sanitize-bounds vs Checked Shadow VM reaches 'trap-parity"
                    (list #t 'trap-parity)
                    (list (car oracle-parity) (cadr oracle-parity))))))

(dast-cleanup-tmp!)
(assert-report)
