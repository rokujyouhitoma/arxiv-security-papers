;;; =======================================================================
;;; ULisp Compiler: Lean-Style Proof Contract Verifier & Seal Registry
;;; Conforms to DSN-33-11, DSN-33-21 & Issue #994
;;; =======================================================================
;;; Provides:
;;;   - Unforgeable %proof-seal capability token (*proof-seal-cap*)
;;;   - CWE-807 raw seal / attribute forgery rejection (PROOF-CWE-807)
;;;   - define/total termination verifier (structural + :measure DL)
;;;   - define-theorem tactic verifier + 0-byte runtime erasure
;;;   - Checked indexing BCE proof sealing (:bounds-checked)
;;;   - CTFE :terminating attestation for safe Fuel elision
;;;
;;; Self-hosting constraints:
;;;   - Zero local set!, 2-arg arithmetic, no dotted variadics, no Gauche
;;; =======================================================================

(register-sast-rule! 'PROOF-CWE-807        "CWE-807" "Untrusted or Forged %proof-seal Attribute" "")
(register-sast-rule! 'PROOF-TOTALITY-FAIL  "CWE-835" "Failed to Prove Function Totality / Termination" "")
(register-sast-rule! 'PROOF-THEOREM-FAIL   "CWE-754" "Failed to Verify Compile-Time Theorem" "")
(register-sast-rule! 'PROOF-BUDGET-EXCEEDED "CWE-400" "Proof Solver or Tactic Budget Exceeded (Fail-Closed)" "")
(register-sast-rule! 'PROOF-EQUIV-FAIL     "CWE-345" "Relational Equivalence Check Failed (Unsound Rewrite)" "")
(register-sast-rule! 'PROOF-EQUIV-BUDGET   "CWE-400" "Symbolic Equivalence DAG/Step Budget Exhausted" "")
(register-sast-rule! 'PROOF-CUTPOINT-FAIL  "CWE-345" "Loop Cut Point or Relational Invariant Verification Failed" "")

;;; Unforgeable capability object: identity verified strictly via eq? pointer equality.
(define *proof-seal-cap* (make-vector 1 '%proof-seal-cap))

(define *proof-verify-enabled* (cons #f '()))
(define *proof-stats-enabled* (cons #f '()))
(define *proof-error-count* (cons 0 '()))
(define *proof-verified-table* (make-vector 256 '()))
(define *proof-fn-defs* (cons '() '()))
(define *proof-theorem-env* (cons '() '()))
(define *proof-equiv-max-nodes* 2048)
(define *proof-equiv-max-steps* 4096)
(define *proof-rewrite-lemmas* (cons '() '()))

;; Stats: #(total-proved theorem-proved theorem-erased scheme-bce c99-bce fuel-elided)
(define *proof-stats* (vector 0 0 0 0 0 0))

(define (enable-proof-verification!)
  (set-car! *proof-verify-enabled* #t))

(define (disable-proof-verification!)
  (set-car! *proof-verify-enabled* #f))

(define (proof-verification-enabled?)
  (car *proof-verify-enabled*))

(define (enable-proof-stats!)
  (set-car! *proof-stats-enabled* #t))

(define (proof-stats-enabled?)
  (car *proof-stats-enabled*))

(define (proof-error-count)
  (car *proof-error-count*))

(define (proof-stat-inc! idx)
  (vector-set! *proof-stats* idx (+ (vector-ref *proof-stats* idx) 1)))

(define (proof-stats-summary)
  (list (cons 'total-proved (vector-ref *proof-stats* 0))
        (cons 'theorem-proved (vector-ref *proof-stats* 1))
        (cons 'theorem-erased (vector-ref *proof-stats* 2))
        (cons 'scheme-bce (vector-ref *proof-stats* 3))
        (cons 'c99-bce (vector-ref *proof-stats* 4))
        (cons 'fuel-elided (vector-ref *proof-stats* 5))))

(define (reset-proof-state!)
  (set-car! *proof-error-count* 0)
  (set-car! *proof-fn-defs* '())
  (set-car! *proof-theorem-env* '())
  (set-car! *proof-rewrite-lemmas* '())
  (let loop ((i 0))
    (if (< i 256)
        (begin
          (vector-set! *proof-verified-table* i '())
          (loop (+ i 1)))))
  (let sloop ((i 0))
    (if (< i 6)
        (begin
          (vector-set! *proof-stats* i 0)
          (sloop (+ i 1))))))

(define (print-proof-stats-report)
  (let ((s (proof-stats-summary)))
    (display-stderr
     (string-append "[proof-stats] total-proved=" (number->string (cdr (assq 'total-proved s)))
                    " theorem-proved=" (number->string (cdr (assq 'theorem-proved s)))
                    " theorem-erased=" (number->string (cdr (assq 'theorem-erased s)))
                    " scheme-bce=" (number->string (cdr (assq 'scheme-bce s)))
                    " c99-bce=" (number->string (cdr (assq 'c99-bce s)))
                    " fuel-elided=" (number->string (cdr (assq 'fuel-elided s)))
                    "\n"))))

;;; -----------------------------------------------------------------------
;;; 1. Diagnostics & Unforgeable Capability Helpers
;;; -----------------------------------------------------------------------

(define (%proof-make-span form)
  (let ((sp (ast-source-span form)))
    (cond
      ((source-span? sp) sp)
      ((dual-source-span? sp) (dual-source-span->source-span sp))
      (else
       (make-source-span (current-source-file) 1 1 1 1 #f 0)))))

(define (proof-report-error! code form message help-str)
  (set-car! *proof-error-count* (+ (car *proof-error-count*) 1))
  (set-car! *compiler-in-error* #t)
  (let* ((sp (%proof-make-span form))
         (diag (make-diagnostic 'error code sp message)))
    (if (and (string? help-str) (> (string-length help-str) 0))
        (diagnostic-add-help! diag help-str))
    (report-diagnostic diag)
    #f))

(define (proof-make-seal attrs expr)
  (list '%proof-seal *proof-seal-cap* attrs expr))

(define (proof-valid-seal? form)
  (and (pair? form)
       (eq? (car form) '%proof-seal)
       (pair? (cdr form))
       (eq? (cadr form) *proof-seal-cap*)
       (pair? (cddr form))
       (pair? (cdddr form))
       (null? (cdr (cdddr form)))))

(define (proof-seal-has-attr? form attr)
  (and (proof-valid-seal? form)
       (list? (caddr form))
       (memq attr (caddr form))
       #t))

(define (proof-seal-inner form)
  (if (and (pair? form) (pair? (cdr form)) (pair? (cddr form)) (pair? (cdddr form)))
      (cadddr form)
      form))

(define (proof-report-forged-seal! form)
  (proof-report-error!
   'PROOF-CWE-807 form
   "Untrusted or forged %proof-seal / proof attribute detected in input AST (CWE-807)."
   "Remove raw %proof-seal or manual :terminating/:bounds-checked attributes; use define/total or define-theorem."))

(define (proof-record-verified-fn! fn-name attrs measure)
  (if (symbol? fn-name)
      (let* ((idx (modulo (symbol->hash-idx fn-name) 256))
             (entry (list fn-name *proof-seal-cap* attrs measure)))
        (vector-set! *proof-verified-table* idx
                     (cons entry (vector-ref *proof-verified-table* idx)))
        entry)
      #f))

(define (proof-fn-terminating-sealed? fn-name)
  (if (symbol? fn-name)
      (let* ((idx (modulo (symbol->hash-idx fn-name) 256))
             (hit (assq fn-name (vector-ref *proof-verified-table* idx))))
        (and hit
             (pair? (cdr hit))
             (eq? (cadr hit) *proof-seal-cap*)
             (pair? (cddr hit))
             (list? (caddr hit))
             (memq ':terminating (caddr hit))
             #t))
      #f))

(define (proof-mint-c99-bce-seal!)
  (proof-stat-inc! 4)
  *proof-seal-cap*)

(define (proof-record-scheme-bce!)
  (proof-stat-inc! 3))

(define (proof-record-fuel-elided!)
  (proof-stat-inc! 5))

;;; -----------------------------------------------------------------------
;;; 2. CWE-807 Input Boundary Scanner (Reject Forged Seals & Attributes)
;;; -----------------------------------------------------------------------

(define (proof-forged-declare-item? item)
  (let ((stripped (ast-strip-span item)))
    (cond
      ((symbol? stripped)
       (memq stripped '(%proof-seal :terminating :bounds-checked terminating bounds-checked)))
      ((pair? stripped)
       (or (proof-forged-declare-item? (car stripped))
           (proof-forged-declare-item? (cdr stripped))))
      (else #f))))

(define *proof-scan-skip-forms*
  '(quote define-syntax syntax-rules define-syntax-rule syntax-case
    define-language define-pass trace-define-pass define-picopass define-femtopass
    define-attopass define-attopass-suite define-parser define-unparser
    define-pipeline define-value-repr define-mem-check define-record-type
    define-lir-op %declare-extern-identifiers import export))

(define (proof-scan-for-forged-seal! forms)
  (let ((ok-box (cons #t '())))
    (let walk ((raw-node forms))
      (let ((node (if (or (ast-has-span? raw-node) (source-loc? raw-node))
                      (ast-strip-span raw-node)
                      raw-node)))
        (if (pair? node)
            (let ((head (ast-strip-span (car node))))
              (cond
                ((memq head *proof-scan-skip-forms*) #t)
                ((eq? head 'case)
                 (if (pair? (cdr node))
                     (begin
                       (walk (cadr node))
                       (let walk-clauses ((clauses (cddr node)))
                         (if (pair? clauses)
                             (let ((cl (ast-strip-span (car clauses))))
                               (if (pair? cl)
                                   (walk (cdr cl)))
                               (walk-clauses (cdr clauses))))))))
                ((eq? head '%proof-seal)
                 (let ((plain (ast-strip-span-all node)))
                   (if (not (proof-valid-seal? plain))
                       (begin
                         (set-car! ok-box #f)
                         (proof-report-forged-seal! plain))
                       (walk (proof-seal-inner plain)))))
                ((eq? head 'declare)
                 (if (proof-forged-declare-item? (cdr node))
                     (begin
                       (set-car! ok-box #f)
                       (proof-report-forged-seal! node))))
                (else
                 (walk (car node))
                 (walk (cdr node))))))))
    (car ok-box)))

;;; -----------------------------------------------------------------------
;;; 3. Control-Flow Hypotheses, Mutation Check & Structural Analysis
;;; -----------------------------------------------------------------------

(define (proof-collect-set-vars expr)
  (let ((vars-box (cons '() '())))
    (let walk ((e expr))
      (cond
        ((not (pair? e)) #t)
        ((eq? (car e) 'quote) #t)
        ((and (eq? (car e) 'set!) (pair? (cdr e)) (symbol? (cadr e)))
         (let ((v (cadr e)))
           (if (not (memq v (car vars-box)))
               (set-car! vars-box (cons v (car vars-box)))))
         (if (pair? (cddr e)) (walk (caddr e))))
        (else
         (walk (car e))
         (walk (cdr e)))))
    (car vars-box)))

(define (proof-checked-prim-spec op)
  (case op
    ((vector-ref/checked) (list 'vector 'vector-length 2))
    ((vector-set!/checked) (list 'vector 'vector-length 3))
    ((string-ref/checked) (list 'string 'string-length 2))
    ((bytevector-u8-ref/checked) (list 'bytevector 'bytevector-length 2))
    (else #f)))

(define (proof-negate-formula f)
  (cond
    ((and (pair? f) (eq? (car f) 'not) (pair? (cdr f)) (null? (cddr f)))
     (cadr f))
    (else (list 'not f))))

(define (proof-branch-hyps-true cond-expr)
  (cond
    ((not (pair? cond-expr)) (list cond-expr))
    ((eq? (car cond-expr) 'and)
     (let loop ((xs (cdr cond-expr)) (acc '()))
       (if (null? xs)
           acc
           (loop (cdr xs) (append (proof-branch-hyps-true (car xs)) acc)))))
    ((and (eq? (car cond-expr) 'not) (pair? (cdr cond-expr)) (null? (cddr cond-expr)))
     (proof-branch-hyps-false (cadr cond-expr)))
    (else (list cond-expr))))

(define (proof-branch-hyps-false cond-expr)
  (cond
    ((not (pair? cond-expr)) (list (proof-negate-formula cond-expr)))
    ((eq? (car cond-expr) 'or)
     (let loop ((xs (cdr cond-expr)) (acc '()))
       (if (null? xs)
           acc
           (loop (cdr xs) (append (proof-branch-hyps-false (car xs)) acc)))))
    ((and (eq? (car cond-expr) 'not) (pair? (cdr cond-expr)) (null? (cddr cond-expr)))
     (proof-branch-hyps-true (cadr cond-expr)))
    (else (list (proof-negate-formula cond-expr)))))

(define (proof-hyps-have-pair? hyps var)
  (let loop ((hs hyps))
    (if (null? hs)
        #f
        (let ((h (car hs)))
          (cond
            ((and (pair? h) (eq? (car h) 'pair?) (pair? (cdr h)) (eq? (cadr h) var))
             #t)
            ((and (pair? h) (eq? (car h) 'not) (pair? (cdr h))
                  (pair? (cadr h)) (eq? (caadr h) 'null?)
                  (pair? (cdr (cadr h))) (eq? (cadr (cadr h)) var))
             #t)
            (else (loop (cdr hs))))))))

(define (proof-structural-cdr-of? arg-expr param list-hyps)
  (and (symbol? param)
       (proof-hyps-have-pair? list-hyps param)
       (and (pair? arg-expr) (eq? (car arg-expr) 'cdr)
            (pair? (cdr arg-expr)) (eq? (cadr arg-expr) param))))

;;; -----------------------------------------------------------------------
;;; 4. Checked Indexing Verification & AST Seal Wrapping
;;; -----------------------------------------------------------------------

(define (proof-form-has-checked-prim? node)
  (let walk ((x node))
    (cond
      ((ast-has-span? x) (walk (ast-strip-span x)))
      ((source-loc? x) (walk (source-loc-form x)))
      ((symbol? x) (if (proof-checked-prim-spec x) #t #f))
      ((not (pair? x)) #f)
      ((memq (ast-strip-span (car x)) *proof-scan-skip-forms*) #f)
      (else (or (walk (car x)) (walk (cdr x)))))))

(define (proof-try-seal-checked-access form hyps mutated-vars)
  (let* ((plain (ast-strip-span-all form))
         (spec (and (pair? plain) (proof-checked-prim-spec (car plain)))))
    (if (not spec)
        form
        (let ((len-op (cadr spec))
              (arity (caddr spec))
              (args (cdr plain)))
          (if (not (= (length args) arity))
              form
              (let ((coll (car args))
                    (idx (cadr args)))
                (if (not (symbol? coll))
                    form
                    (if (and (symbol? idx) (memq idx mutated-vars))
                        form
                        (let* ((len-expr (list len-op coll))
                               (goal (list 'and (list '<= 0 idx) (list '< idx len-expr)))
                               (ent (proof-dl-entails? hyps goal)))
                          (if (eq? ent #t)
                              (proof-make-seal '(:bounds-checked) plain)
                              form))))))))))

;;; -----------------------------------------------------------------------
;;; 5. define/total Parser, Recursor Walk & Measure Checker
;;; -----------------------------------------------------------------------

(define (proof-parse-define-total raw-form)
  ;; (define/total (fn p1 ...) [:requires r] [:measure m] body ...)
  (let ((form (ast-strip-span-all raw-form)))
    (if (or (not (pair? (cdr form)))
            (not (pair? (cadr form)))
            (not (symbol? (caadr form))))
        #f
        (let* ((sig (cadr form))
               (fn-name (car sig))
               (params (cdr sig))
               (rest (cddr form)))
          (let loop ((xs rest) (reqs '()) (measure #f))
            (cond
              ((null? xs) #f)
              ((and (eq? (car xs) ':requires) (pair? (cdr xs)))
               (loop (cddr xs) (append reqs (proof-branch-hyps-true (cadr xs))) measure))
              ((and (eq? (car xs) ':measure) (pair? (cdr xs)))
               (loop (cddr xs) reqs (cadr xs)))
              (else
               (let ((body (if (null? (cdr xs)) (car xs) (cons 'begin xs))))
                 (list fn-name params reqs measure body)))))))))

(define (proof-verify-call-measure fn-name params args-exprs measure hyps mutated-vars call-form)
  ;; Case A: Explicit measure (single expr or lexicographic tuple (m1 m2 ...))
  (cond
    (measure
     (let* ((sub-env (let bind ((ps params) (as args-exprs) (acc '()))
                       (cond
                         ((or (null? ps) (null? as)) acc)
                         (else (bind (cdr ps) (cdr as) (cons (cons (car ps) (car as)) acc))))))
            (m-list (if (and (pair? measure)
                             (not (memq (car measure) '(+ - * fx+ fx- fx* fxadd1 fxsub1 vector-length string-length bytevector-length length))))
                        measure
                        (list measure))))
       (if (not (= (length params) (length args-exprs)))
           (begin
             (proof-report-error! 'PROOF-TOTALITY-FAIL call-form
                                  "Arity mismatch in recursive call inside define/total." "")
             #f)
           (let lex-loop ((ms m-list) (prefix-eq '()))
             (if (null? ms)
                 (begin
                   (proof-report-error! 'PROOF-TOTALITY-FAIL call-form
                                        (string-append "Could not prove :measure decrease in recursive call to "
                                                       (symbol->string fn-name) ".")
                                        "Add a branch guard ensuring 0 <= measure and measure(next) <= measure(curr) - 1.")
                   #f)
                 (let* ((m-cur (car ms))
                        (m-next (proof-subst-expr m-cur sub-env))
                        (cur-hyps (append prefix-eq hyps))
                        (ge0-res (proof-dl-entails? cur-hyps (list '>= m-cur 0)))
                        (next-ge0 (proof-dl-entails? cur-hyps (list '>= m-next 0)))
                        (dec-res (proof-dl-entails? cur-hyps (list '<= m-next (list '- m-cur 1)))))
                   (cond
                     ((or (eq? ge0-res 'budget-exceeded)
                          (eq? next-ge0 'budget-exceeded)
                          (eq? dec-res 'budget-exceeded))
                      (proof-report-error! 'PROOF-BUDGET-EXCEEDED call-form
                                           "Difference-logic solver budget exceeded during totality check." "")
                      #f)
                     ((and (eq? ge0-res #t) (eq? dec-res #t))
                      #t)
                     ((null? (cdr ms))
                      (proof-report-error! 'PROOF-TOTALITY-FAIL call-form
                                           (string-append "Failed to prove measure non-negativity/strict decrease for "
                                                          (symbol->string fn-name) ".")
                                           "Ensure dominating guards imply measure >= 0 and measure(next) < measure(current).")
                      #f)
                     (else
                      ;; Lexicographic fallback: either m-cur == m-next and remaining components decrease
                      (let ((eq-res (proof-dl-entails? cur-hyps (list '= m-cur m-next))))
                        (if (eq? eq-res #t)
                            (lex-loop (cdr ms) (cons (list '= m-cur m-next) prefix-eq))
                            (begin
                              (proof-report-error! 'PROOF-TOTALITY-FAIL call-form
                                                   (string-append "Lexicographic measure neither strictly decreased nor stayed equal in call to "
                                                                  (symbol->string fn-name) ".")
                                                   "")
                              #f)))))))))))
    ;; Case B: Structural list or implicit natural integer descent
    (else
     (if (not (= (length params) (length args-exprs)))
         (begin
           (proof-report-error! 'PROOF-TOTALITY-FAIL call-form
                                "Arity mismatch in recursive call inside define/total." "")
           #f)
         (let loop ((ps params) (as args-exprs))
           (if (null? ps)
               (begin
                 (proof-report-error! 'PROOF-TOTALITY-FAIL call-form
                                      (string-append "Failed structural/natural termination check for recursive call to "
                                                     (symbol->string fn-name) ".")
                                      "Pass (cdr param), prove param decreases cleanly above 0, or supply explicit :measure.")
                 #f)
               (let ((p (car ps)) (a (car as)))
                 (cond
                   ((and (not (memq p mutated-vars))
                         (proof-structural-cdr-of? a p hyps))
                    #t)
                   ((and (not (memq p mutated-vars))
                         (eq? (proof-dl-entails? hyps (list '>= p 1)) #t)
                         (eq? (proof-dl-entails? hyps (list '>= a 0)) #t)
                         (eq? (proof-dl-entails? hyps (list '<= a (list '- p 1))) #t))
                    #t)
                   (else (loop (cdr ps) (cdr as)))))))))))

(define (proof-seal-binding-pairs bs fn-name params measure hyps mutated-vars ok-box)
  (map (lambda (b0)
         (let ((b (ast-strip-span b0)))
           (if (and (pair? b) (pair? (cdr b)))
               (list (ast-strip-span (car b))
                     (proof-verify-and-seal-expr (cadr b) fn-name params measure hyps mutated-vars ok-box))
               b0)))
       bs))

(define (proof-verify-and-seal-expr expr fn-name params measure hyps mutated-vars ok-box)
  (cond
    ((ast-has-span? expr)
     (let* ((inner (ast-strip-span expr))
            (res (proof-verify-and-seal-expr inner fn-name params measure hyps mutated-vars ok-box)))
       (if (equal? res inner)
           expr
           (ast-with-span res (ast-source-span expr)))))
    ((source-loc? expr)
     (let* ((inner (source-loc-form expr))
            (res (proof-verify-and-seal-expr inner fn-name params measure hyps mutated-vars ok-box)))
       (if (equal? res inner)
           expr
           (list '%source-loc (cadr expr) (caddr expr) (cadddr expr) res))))
    ((not (pair? expr)) expr)
    (else
     (let ((head (ast-strip-span (car expr))))
       (cond
         ((or (memq head *proof-scan-skip-forms*) (eq? head 'quasiquote)) expr)
         ((eq? head '%proof-seal)
          (let ((plain (ast-strip-span-all expr)))
            (if (proof-valid-seal? plain)
                expr
                (begin
                  (set-car! ok-box #f)
                  (proof-report-forged-seal! plain)
                  expr))))
         ((and (eq? head 'case) (pair? (cdr expr)))
          (let* ((key-new (proof-verify-and-seal-expr (cadr expr) fn-name params measure hyps mutated-vars ok-box))
                 (cls-new (map (lambda (cl0)
                                 (let ((cl (ast-strip-span cl0)))
                                   (if (and (pair? cl) (list? (cdr cl)))
                                       (cons (car cl)
                                             (map (lambda (e) (proof-verify-and-seal-expr e fn-name params measure hyps mutated-vars ok-box))
                                                  (cdr cl)))
                                       cl0)))
                               (cddr expr))))
            (cons 'case (cons key-new cls-new))))
         ((and (eq? head 'if) (pair? (cdr expr)) (pair? (cddr expr)))
          (let* ((c-expr (cadr expr))
                 (c-plain (ast-strip-span-all c-expr))
                 (c-new (proof-verify-and-seal-expr c-expr fn-name params measure hyps mutated-vars ok-box))
                 (t-hyps (append (proof-branch-hyps-true c-plain) hyps))
                 (e-hyps (append (proof-branch-hyps-false c-plain) hyps))
                 (t-new (proof-verify-and-seal-expr (caddr expr) fn-name params measure t-hyps mutated-vars ok-box)))
            (if (pair? (cdddr expr))
                (let ((e-new (proof-verify-and-seal-expr (cadddr expr) fn-name params measure e-hyps mutated-vars ok-box)))
                  (list 'if c-new t-new e-new))
                (list 'if c-new t-new))))
         ((and (eq? head 'cond) (pair? (cdr expr)))
          (let loop ((clauses (cdr expr)) (cur-hyps hyps) (acc '()))
            (if (null? clauses)
                (cons 'cond (reverse acc))
                (let ((cl (ast-strip-span (car clauses))))
                  (cond
                    ((or (not (pair? cl)) (not (list? (cdr cl))))
                     (loop (cdr clauses) cur-hyps (cons (car clauses) acc)))
                    ((eq? (ast-strip-span (car cl)) 'else)
                     (let ((ebody (map (lambda (e) (proof-verify-and-seal-expr e fn-name params measure cur-hyps mutated-vars ok-box))
                                       (cdr cl))))
                       (loop (cdr clauses) cur-hyps (cons (cons 'else ebody) acc))))
                    (else
                     (let* ((test-e (car cl))
                            (test-plain (ast-strip-span-all test-e))
                            (test-new (proof-verify-and-seal-expr test-e fn-name params measure cur-hyps mutated-vars ok-box))
                            (then-hyps (append (proof-branch-hyps-true test-plain) cur-hyps))
                            (next-hyps (append (proof-branch-hyps-false test-plain) cur-hyps))
                            (cbody (map (lambda (e) (proof-verify-and-seal-expr e fn-name params measure then-hyps mutated-vars ok-box))
                                        (cdr cl))))
                       (loop (cdr clauses) next-hyps (cons (cons test-new cbody) acc)))))))))
         ((and (memq head '(when unless)) (pair? (cdr expr)) (list? (cddr expr)))
          (let* ((c-expr (cadr expr))
                 (c-plain (ast-strip-span-all c-expr))
                 (c-new (proof-verify-and-seal-expr c-expr fn-name params measure hyps mutated-vars ok-box))
                 (b-hyps (if (eq? head 'when)
                             (append (proof-branch-hyps-true c-plain) hyps)
                             (append (proof-branch-hyps-false c-plain) hyps)))
                 (bs-new (map (lambda (e) (proof-verify-and-seal-expr e fn-name params measure b-hyps mutated-vars ok-box))
                              (cddr expr))))
            (cons head (cons c-new bs-new))))
         ((and (eq? head 'let) (pair? (cdr expr)) (symbol? (ast-strip-span (cadr expr)))
               (pair? (cddr expr)) (list? (caddr expr)) (list? (cdddr expr)))
          (let* ((loop-name (ast-strip-span (cadr expr)))
                 (new-bs (proof-seal-binding-pairs (caddr expr) fn-name params measure hyps mutated-vars ok-box))
                 (body-new (map (lambda (e) (proof-verify-and-seal-expr e fn-name params measure hyps mutated-vars ok-box))
                                (cdddr expr))))
            (cons 'let (cons loop-name (cons new-bs body-new)))))
         ((and (eq? head 'let) (pair? (cdr expr)) (list? (cadr expr)) (list? (cddr expr)))
          (let* ((bs (cadr expr))
                 (new-bs (proof-seal-binding-pairs bs fn-name params measure hyps mutated-vars ok-box))
                 (bind-hyps
                  (let loop ((xs bs) (acc hyps))
                    (if (null? xs)
                        acc
                        (let ((b (ast-strip-span (car xs))))
                          (if (and (pair? b) (pair? (cdr b)))
                              (let ((v (ast-strip-span (car b)))
                                    (rhs (ast-strip-span-all (cadr b))))
                                (if (or (not (symbol? v)) (memq v mutated-vars))
                                    (loop (cdr xs) acc)
                                    (loop (cdr xs) (cons (list '= v rhs) acc))))
                              (loop (cdr xs) acc))))))
                 (body-new (map (lambda (e) (proof-verify-and-seal-expr e fn-name params measure bind-hyps mutated-vars ok-box))
                                (cddr expr))))
            (cons 'let (cons new-bs body-new))))
         ((and (eq? head 'let*) (pair? (cdr expr)) (list? (cadr expr)) (list? (cddr expr)))
          (let loop ((xs (cadr expr)) (cur-hyps hyps) (bacc '()))
            (if (null? xs)
                (cons 'let*
                      (cons (reverse bacc)
                            (map (lambda (e) (proof-verify-and-seal-expr e fn-name params measure cur-hyps mutated-vars ok-box))
                                 (cddr expr))))
                (let ((b (ast-strip-span (car xs))))
                  (if (and (pair? b) (pair? (cdr b)))
                      (let* ((v (ast-strip-span (car b)))
                             (rhs-plain (ast-strip-span-all (cadr b)))
                             (rhs (proof-verify-and-seal-expr (cadr b) fn-name params measure cur-hyps mutated-vars ok-box))
                             (next-hyps (if (or (not (symbol? v)) (memq v mutated-vars))
                                            cur-hyps
                                            (cons (list '= v rhs-plain) cur-hyps))))
                        (loop (cdr xs) next-hyps (cons (list v rhs) bacc)))
                      (loop (cdr xs) cur-hyps (cons (car xs) bacc)))))))
         ((and (memq head '(letrec letrec*)) (pair? (cdr expr)) (list? (cadr expr)) (list? (cddr expr)))
          (let* ((new-bs (proof-seal-binding-pairs (cadr expr) fn-name params measure hyps mutated-vars ok-box))
                 (body-new (map (lambda (e) (proof-verify-and-seal-expr e fn-name params measure hyps mutated-vars ok-box))
                                (cddr expr))))
            (cons head (cons new-bs body-new))))
         ((eq? head 'lambda)
          ;; Nested lambda body: do not assume outer fn totality hyps blindly, still inspect checked indexing
          (if (and (pair? (cdr expr)) (pair? (cddr expr)) (list? (cddr expr)))
              (cons 'lambda
                    (cons (cadr expr)
                          (map (lambda (e) (proof-verify-and-seal-expr e #f '() #f '() mutated-vars ok-box))
                               (cddr expr))))
              expr))
         ((and (eq? head 'and) (pair? (cdr expr)) (list? (cdr expr)))
          (let loop ((xs (cdr expr)) (cur-hyps hyps) (acc '()))
            (if (null? xs)
                (cons 'and (reverse acc))
                (let* ((e1 (proof-verify-and-seal-expr (car xs) fn-name params measure cur-hyps mutated-vars ok-box))
                       (next-hyps (append (proof-branch-hyps-true (ast-strip-span-all (car xs))) cur-hyps)))
                  (loop (cdr xs) next-hyps (cons e1 acc))))))
         ((and (eq? head 'or) (pair? (cdr expr)) (list? (cdr expr)))
          (let loop ((xs (cdr expr)) (cur-hyps hyps) (acc '()))
            (if (null? xs)
                (cons 'or (reverse acc))
                (let* ((e1 (proof-verify-and-seal-expr (car xs) fn-name params measure cur-hyps mutated-vars ok-box))
                       (next-hyps (append (proof-branch-hyps-false (ast-strip-span-all (car xs))) cur-hyps)))
                  (loop (cdr xs) next-hyps (cons e1 acc))))))
         (else
          (if (not (list? (cdr expr)))
              expr
              (let* ((sealed-args (map (lambda (a) (proof-verify-and-seal-expr a fn-name params measure hyps mutated-vars ok-box))
                                       (cdr expr)))
                     (head-sealed (if (pair? (car expr))
                                      (proof-verify-and-seal-expr (car expr) fn-name params measure hyps mutated-vars ok-box)
                                      (car expr)))
                     (rebuilt (cons head-sealed sealed-args)))
                (if (and fn-name (eq? head fn-name))
                    (let ((plain-args (map (lambda (a) (ast-strip-span-all a)) (cdr expr))))
                      (if (not (proof-verify-call-measure fn-name params plain-args measure hyps mutated-vars (ast-strip-span-all expr)))
                          (set-car! ok-box #f))))
                (if (proof-checked-prim-spec head)
                    (proof-try-seal-checked-access rebuilt hyps mutated-vars)
                    rebuilt)))))))))

(define (proof-expand-define-total form)
  (let ((parsed (proof-parse-define-total form)))
    (if (not parsed)
        (begin
          (proof-report-error! 'PROOF-TOTALITY-FAIL form
                               "Malformed define/total syntax."
                               "Expected (define/total (fn arg ...) [:requires r] [:measure m] body ...)")
          form)
        (let* ((fn-name (list-ref parsed 0))
               (params (list-ref parsed 1))
               (reqs (list-ref parsed 2))
               (measure (list-ref parsed 3))
               (body (list-ref parsed 4))
               (mutated-vars (proof-collect-set-vars body))
               (ok-box (cons #t '()))
               (sealed-body (proof-verify-and-seal-expr body fn-name params measure reqs mutated-vars ok-box)))
          (set-car! *proof-fn-defs*
                    (cons (list fn-name params body) (car *proof-fn-defs*)))
          (if (car ok-box)
              (begin
                (proof-record-verified-fn! fn-name '(:terminating) measure)
                (proof-stat-inc! 0)))
          (list 'define (cons fn-name params) sealed-body)))))

;;; -----------------------------------------------------------------------
;;; 6. define-theorem Parser, Solver Dispatch & 0-Byte Erasure
;;; -----------------------------------------------------------------------

(define (proof-parse-forall-preds binders)
  (let loop ((bs binders) (qvars '()) (hyps '()))
    (if (null? bs)
        (cons (reverse qvars) (reverse hyps))
        (let ((b (car bs)))
          (cond
            ((symbol? b)
             (loop (cdr bs) (cons b qvars) hyps))
            ((and (pair? b) (symbol? (car b)) (pair? (cdr b)))
             (let ((v (car b)) (pred (cadr b)))
               (cond
                 ((memq pred '(nat? natural? nonneg?))
                  (loop (cdr bs) (cons v qvars) (cons (list '>= v 0) hyps)))
                 ((and (pair? pred) (eq? (car pred) '>=) (= (length pred) 2))
                  (loop (cdr bs) (cons v qvars) (cons (list '>= v (cadr pred)) hyps)))
                 (else
                  (loop (cdr bs) (cons v qvars) hyps)))))
            (else (loop (cdr bs) qvars hyps)))))))

(define (proof-parse-define-theorem raw-form)
  ;; (define-theorem name [(forall ((x pred) ...) goal) | goal] :proof (tac ...))
  (let ((form (ast-strip-span-all raw-form)))
    (if (< (length form) 5)
        #f
        (let* ((thm-name (cadr form))
               (stmt (caddr form))
               (kw (cadddr form))
               (tacs (car (cddddr form))))
          (if (or (not (symbol? thm-name)) (not (eq? kw ':proof)) (not (list? tacs)))
              #f
              (if (and (pair? stmt) (eq? (car stmt) 'forall) (= (length stmt) 3) (list? (cadr stmt)))
                  (let ((qh (proof-parse-forall-preds (cadr stmt))))
                    (list thm-name (car qh) (cdr qh) (caddr stmt) tacs))
                  (list thm-name '() '() stmt tacs)))))))

(define (proof-expand-define-theorem form)
  (let ((parsed (proof-parse-define-theorem form)))
    (if (not parsed)
        (begin
          (proof-report-error! 'PROOF-THEOREM-FAIL form
                               "Malformed define-theorem syntax."
                               "Expected (define-theorem name (forall (...) goal) :proof (tactic ...))")
          '())
        (let* ((thm-name (list-ref parsed 0))
               (qvars (list-ref parsed 1))
               (hyps (list-ref parsed 2))
               (goal (list-ref parsed 3))
               (tacs (list-ref parsed 4))
               (res (proof-run-tactics hyps goal tacs (car *proof-fn-defs*) (car *proof-theorem-env*))))
          (cond
            ((eq? res 'proved)
             (if (and (pair? goal) (eq? (car goal) '=) (= (length goal) 3))
                 (set-car! *proof-theorem-env*
                           (cons (cons thm-name (list 'thm-eq qvars (cadr goal) (caddr goal)))
                                 (car *proof-theorem-env*))))
             (proof-stat-inc! 1)
             (proof-stat-inc! 2)
             ;; Theorem vanishes completely at compile time: 0 bytes emitted!
             '())
            ((and (pair? res) (eq? (car res) 'budget-exceeded))
             (proof-report-error! 'PROOF-BUDGET-EXCEEDED form (cadr res)
                                  "Simplify proof obligations or reduce tactic branching.")
             '())
            (else
             (proof-report-error! 'PROOF-THEOREM-FAIL form
                                  (string-append "Theorem " (symbol->string thm-name) " failed to verify.")
                                  "Check arithmetic invariants or add intermediate unfold/split-if/rewrite/induct-list tactics.")
             '()))))))

(define (proof-record-and-seal-form form)
  (cond
    ((and (pair? form) (eq? (car form) 'define) (pair? (cdr form)) (pair? (cddr form)))
     (let ((head (cadr form)))
       (cond
         ((and (pair? head) (symbol? (car head)))
          (let* ((fn-name (car head))
                 (params (cdr head))
                 (raw-body (if (null? (cdddr form)) (caddr form) (cons 'begin (cddr form)))))
            (set-car! *proof-fn-defs*
                      (cons (list (ast-strip-span fn-name) (ast-strip-span-all params) (ast-strip-span-all raw-body))
                            (car *proof-fn-defs*)))
            (if (not (proof-form-has-checked-prim? raw-body))
                form
                (let* ((mutated (proof-collect-set-vars raw-body))
                       (ok-box (cons #t '()))
                       (sealed-body (proof-verify-and-seal-expr raw-body #f '() #f '() mutated ok-box)))
                  (if (equal? sealed-body raw-body)
                      form
                      (list 'define head sealed-body))))))
         ((and (symbol? head) (pair? (caddr form)) (eq? (car (caddr form)) 'lambda)
               (pair? (cdr (caddr form))) (pair? (cddr (caddr form))))
          (let* ((lam (caddr form))
                 (params (cadr lam))
                 (raw-body (if (null? (cdddr lam)) (caddr lam) (cons 'begin (cddr lam)))))
            (set-car! *proof-fn-defs*
                      (cons (list (ast-strip-span head) (ast-strip-span-all params) (ast-strip-span-all raw-body))
                            (car *proof-fn-defs*)))
            (if (not (proof-form-has-checked-prim? raw-body))
                form
                (let* ((mutated (proof-collect-set-vars raw-body))
                       (ok-box (cons #t '()))
                       (sealed-body (proof-verify-and-seal-expr raw-body #f '() #f '() mutated ok-box)))
                  (if (equal? sealed-body raw-body)
                      form
                      (list 'define head (list 'lambda params sealed-body)))))))
         (else form))))
    ((and (pair? form) (proof-form-has-checked-prim? form))
     (let* ((mutated (proof-collect-set-vars form))
            (ok-box (cons #t '()))
            (sealed (proof-verify-and-seal-expr form #f '() #f '() mutated ok-box)))
       sealed))
    (else form)))

;;; =======================================================================
;;; 6. Embedded Proof Verifier v2: Symbolic Execution, mod 2^64 Hash-Consed
;;;    Normalization DAG, Loop Certificates & AI Superoptimization Gate
;;;    Conforms to DSN-33-46 & Issue #1016 (Small TCB Kernel)
;;; =======================================================================

(define (%equiv-fuel-tick! fuel-box)
  (let ((n (car fuel-box)))
    (if (<= n 0)
        #f
        (begin
          (set-car! fuel-box (- n 1))
          #t))))

(define (%equiv-report-counterexample! code form message help-str ast-path fix-hint)
  (set-car! *proof-error-count* (+ (car *proof-error-count*) 1))
  (let* ((sp (%proof-make-span form))
         (diag (make-diagnostic 'error code sp message)))
    (if (and (string? help-str) (> (string-length help-str) 0))
        (diagnostic-add-help! diag help-str))
    (if ast-path
        (diagnostic-set-ast-path! diag ast-path))
    (if fix-hint
        (diagnostic-set-fix-hint! diag fix-hint))
    (report-diagnostic diag)
    #f))

;; -----------------------------------------------------------------------
;; 6.1 Rewrite Lemmas & Hash-Consed mod 2^64 Normalization DAG
;; -----------------------------------------------------------------------

(define (proof-register-rewrite-lemma! name lhs rhs)
  (let* ((cur (car *proof-rewrite-lemmas*))
         (filtered (let loop ((xs cur) (acc '()))
                     (if (null? xs)
                         (reverse acc)
                         (if (eq? (caar xs) name)
                             (loop (cdr xs) acc)
                             (loop (cdr xs) (cons (car xs) acc))))))
         (entry (list name lhs rhs)))
    (set-car! *proof-rewrite-lemmas* (cons entry filtered))
    entry))

(define (%equiv-pow2-u64 k)
  (if (or (not (integer? k)) (< k 0) (>= k 64))
      #f
      (let loop ((i 0) (acc 1))
        (if (= i k)
            (lir-sem-u64 acc)
            (loop (+ i 1) (* acc 2))))))

(define (%equiv-sexpr->key e)
  (let ((p (open-output-string)))
    (write e p)
    (get-output-string p)))

(define (%equiv-expr<? a b)
  (cond
    ((and (integer? a) (not (integer? b))) #t)
    ((and (not (integer? a)) (integer? b)) #f)
    ((and (integer? a) (integer? b)) (< a b))
    ((and (symbol? a) (symbol? b))
     (string<? (symbol->string a) (symbol->string b)))
    ((and (symbol? a) (not (symbol? b))) #t)
    ((and (not (symbol? a)) (symbol? b)) #f)
    (else (string<? (%equiv-sexpr->key a) (%equiv-sexpr->key b)))))

(define (%equiv-intern dag-box expr)
  (let* ((k (%equiv-sexpr->key expr))
         (tbl (car dag-box))
         (hit (assoc k tbl)))
    (if hit
        (cdr hit)
        (if (>= (length tbl) *proof-equiv-max-nodes*)
            expr
            (begin
              (set-car! dag-box (cons (cons k expr) tbl))
              expr)))))

(define (%equiv-mem-non-alias? a1 a2 unary-facts)
  (cond
    ((equal? a1 a2) #f)
    ((and (pair? a1) (pair? a2)
          (eq? (car a1) 'sym-addr) (eq? (car a2) 'sym-addr)
          (= (length a1) 3) (= (length a2) 3)
          (equal? (cadr a1) (cadr a2))
          (integer? (caddr a1)) (integer? (caddr a2))
          (not (= (caddr a1) (caddr a2))))
     #t)
    ((and (pair? a1) (pair? a2)
          (eq? (car a1) 'sym-addr) (eq? (car a2) 'sym-addr)
          (= (length a1) 3) (= (length a2) 3))
     (let ((b1 (cadr a1)) (o1 (caddr a1))
           (b2 (cadr a2)) (o2 (caddr a2)))
       (let loop ((fs unary-facts))
         (if (null? fs)
             #f
             (let ((f (car fs)))
               (if (and (pair? f) (eq? (car f) 'non-alias) (= (length f) 5)
                        (or (and (equal? (list-ref f 1) b1) (equal? (list-ref f 2) o1)
                                 (equal? (list-ref f 3) b2) (equal? (list-ref f 4) o2))
                            (and (equal? (list-ref f 1) b2) (equal? (list-ref f 2) o2)
                                 (equal? (list-ref f 3) b1) (equal? (list-ref f 4) o1))))
                   #t
                   (loop (cdr fs))))))))
    (else #f)))

(define (%equiv-match-pattern pat expr env)
  (cond
    ((and (symbol? pat)
          (let ((s (symbol->string pat)))
            (and (> (string-length s) 1) (char=? (string-ref s 0) #\?))))
     (let ((hit (assq pat env)))
       (if hit
           (if (equal? (cdr hit) expr) env #f)
           (cons (cons pat expr) env))))
    ((pair? pat)
     (if (pair? expr)
         (let ((e1 (%equiv-match-pattern (car pat) (car expr) env)))
           (if e1
               (%equiv-match-pattern (cdr pat) (cdr expr) e1)
               #f))
         #f))
    (else
     (if (equal? pat expr) env #f))))

(define (%equiv-subst-pattern tmpl env)
  (cond
    ((symbol? tmpl)
     (let ((hit (assq tmpl env)))
       (if hit (cdr hit) tmpl)))
    ((pair? tmpl)
     (cons (%equiv-subst-pattern (car tmpl) env)
           (%equiv-subst-pattern (cdr tmpl) env)))
    (else tmpl)))

(define (%equiv-apply-lemmas expr lemmas)
  (let loop ((ls lemmas))
    (if (null? ls)
        expr
        (let* ((lem (car ls))
               (lhs (cadr lem))
               (rhs (caddr lem))
               (m (%equiv-match-pattern lhs expr '())))
          (if m
              (%equiv-subst-pattern rhs m)
              (loop (cdr ls)))))))

(define (%equiv-norm-core expr dag-box lemmas unary-facts fuel-box)
  (if (not (%equiv-fuel-tick! fuel-box))
      (list 'sym-budget-exceeded expr)
      (cond
        ((integer? expr)
         (lir-sem-u64 expr))
        ((not (pair? expr))
         expr)
        (else
         (let* ((op (car expr))
                (raw-args (cdr expr))
                (args (map (lambda (a) (%equiv-norm-core a dag-box lemmas unary-facts fuel-box)) raw-args))
                (reduced
                 (cond
                   ((and (eq? op 'sym-add) (= (length args) 2))
                    (let ((a (car args)) (b (cadr args)))
                      (cond
                        ((and (integer? a) (integer? b)) (lir-sem-u64 (+ a b)))
                        ((equal? a 0) b)
                        ((equal? b 0) a)
                        ((equal? a b) (%equiv-norm-core (list 'sym-mul a 2) dag-box lemmas unary-facts fuel-box))
                        ;; (sym-add (sym-mul x c1) (sym-mul x c2)) => (sym-mul x (u64 (+ c1 c2)))
                        ((and (pair? a) (eq? (car a) 'sym-mul) (= (length a) 3)
                              (pair? b) (eq? (car b) 'sym-mul) (= (length b) 3)
                              (equal? (cadr a) (cadr b))
                              (integer? (caddr a)) (integer? (caddr b)))
                         (%equiv-norm-core (list 'sym-mul (cadr a) (lir-sem-u64 (+ (caddr a) (caddr b))))
                                           dag-box lemmas unary-facts fuel-box))
                        ;; (sym-add (sym-add x c1) c2) & canonical (sym-add c2 (sym-add c1 x)) => (sym-add (+ c1 c2) x)
                        ((and (integer? a) (pair? b) (eq? (car b) 'sym-add) (= (length b) 3) (integer? (cadr b)))
                         (%equiv-norm-core (list 'sym-add (lir-sem-u64 (+ a (cadr b))) (caddr b))
                                           dag-box lemmas unary-facts fuel-box))
                        ((and (pair? a) (eq? (car a) 'sym-add) (= (length a) 3)
                              (integer? (caddr a)) (integer? b))
                         (%equiv-norm-core (list 'sym-add (cadr a) (lir-sem-u64 (+ (caddr a) b)))
                                           dag-box lemmas unary-facts fuel-box))
                        ((%equiv-expr<? b a) (list 'sym-add b a))
                        (else (list 'sym-add a b)))))

                   ((and (eq? op 'sym-sub) (= (length args) 2))
                    (let ((a (car args)) (b (cadr args)))
                      (cond
                        ((and (integer? a) (integer? b)) (lir-sem-u64 (- a b)))
                        ((equal? b 0) a)
                        ((equal? a b) 0)
                        (else (list 'sym-sub a b)))))

                   ((and (eq? op 'sym-mul) (= (length args) 2))
                    (let ((a (car args)) (b (cadr args)))
                      (cond
                        ((and (integer? a) (integer? b)) (lir-sem-u64 (* a b)))
                        ((or (equal? a 0) (equal? b 0)) 0)
                        ((equal? a 1) b)
                        ((equal? b 1) a)
                        ((and (integer? a) (pair? b) (eq? (car b) 'sym-mul) (= (length b) 3) (integer? (cadr b)))
                         (%equiv-norm-core (list 'sym-mul (lir-sem-u64 (* a (cadr b))) (caddr b))
                                           dag-box lemmas unary-facts fuel-box))
                        ((and (pair? a) (eq? (car a) 'sym-mul) (= (length a) 3)
                              (integer? (caddr a)) (integer? b))
                         (%equiv-norm-core (list 'sym-mul (cadr a) (lir-sem-u64 (* (caddr a) b)))
                                           dag-box lemmas unary-facts fuel-box))
                        ((%equiv-expr<? b a) (list 'sym-mul b a))
                        (else (list 'sym-mul a b)))))

                   ((and (eq? op 'sym-shl) (= (length args) 2))
                    (let ((a (car args)) (k (cadr args)))
                      (let ((p2 (%equiv-pow2-u64 k)))
                        (if p2
                            (%equiv-norm-core (list 'sym-mul a p2) dag-box lemmas unary-facts fuel-box)
                            (list 'sym-shl a k)))))

                   ((and (eq? op 'sym-xor) (= (length args) 2))
                    (let ((a (car args)) (b (cadr args)))
                      (cond
                        ((equal? a b) 0)
                        ((equal? a 0) b)
                        ((equal? b 0) a)
                        ((%equiv-expr<? b a) (list 'sym-xor b a))
                        (else (list 'sym-xor a b)))))

                   ((and (eq? op 'sym-and) (= (length args) 2))
                    (let ((a (car args)) (b (cadr args)))
                      (cond
                        ((or (equal? a 0) (equal? b 0)) 0)
                        ((equal? a b) a)
                        ((%equiv-expr<? b a) (list 'sym-and b a))
                        (else (list 'sym-and a b)))))

                   ((and (eq? op 'sym-or) (= (length args) 2))
                    (let ((a (car args)) (b (cadr args)))
                      (cond
                        ((equal? a 0) b)
                        ((equal? b 0) a)
                        ((equal? a b) a)
                        ((%equiv-expr<? b a) (list 'sym-or b a))
                        (else (list 'sym-or a b)))))

                   ((and (eq? op 'sym-neg) (= (length args) 1))
                    (let ((a (car args)))
                      (cond
                        ((integer? a) (lir-sem-u64 (- 0 a)))
                        ((and (pair? a) (eq? (car a) 'sym-neg) (= (length a) 2)) (cadr a))
                        (else (list 'sym-neg a)))))

                   ((and (eq? op 'sym-not) (= (length args) 1))
                    (let ((a (car args)))
                      (cond
                        ((integer? a) (lir-sem-u64 (- (- 0 a) 1)))
                        ((and (pair? a) (eq? (car a) 'sym-not) (= (length a) 2)) (cadr a))
                        (else (list 'sym-not a)))))

                   ((and (eq? op 'sym-load) (= (length args) 2))
                    (let ((m (car args)) (addr (cadr args)))
                      (let loop ((cur-m m))
                        (if (and (pair? cur-m) (eq? (car cur-m) 'sym-store) (= (length cur-m) 4))
                            (let ((prev-m (cadr cur-m))
                                  (s-addr (caddr cur-m))
                                  (s-val (cadddr cur-m)))
                              (cond
                                ((equal? addr s-addr) s-val)
                                ((%equiv-mem-non-alias? addr s-addr unary-facts)
                                 (loop prev-m))
                                (else (list 'sym-load cur-m addr))))
                            (list 'sym-load cur-m addr)))))

                   ;; Reorder independent stores canonically when provably non-aliasing
                   ((and (eq? op 'sym-store) (= (length args) 3))
                    (let ((prev-m (car args)) (a2 (cadr args)) (v2 (caddr args)))
                      (if (and (pair? prev-m) (eq? (car prev-m) 'sym-store) (= (length prev-m) 4)
                               (%equiv-mem-non-alias? (caddr prev-m) a2 unary-facts)
                               (%equiv-expr<? a2 (caddr prev-m)))
                          (%equiv-norm-core
                           (list 'sym-store
                                 (list 'sym-store (cadr prev-m) a2 v2)
                                 (caddr prev-m)
                                 (cadddr prev-m))
                           dag-box lemmas unary-facts fuel-box)
                          (list 'sym-store prev-m a2 v2))))

                   (else (cons op args))))
                (rewritten (%equiv-apply-lemmas reduced lemmas)))
           (let ((final (if (equal? rewritten reduced)
                            reduced
                            (%equiv-norm-core rewritten dag-box lemmas unary-facts fuel-box))))
             (%equiv-intern dag-box final)))))))

(define (equiv-norm-expr expr lemmas unary-facts fuel-box)
  (let ((dag-box (cons '() '()))
        (all-lemmas (append lemmas (car *proof-rewrite-lemmas*))))
    (%equiv-norm-core expr dag-box all-lemmas unary-facts fuel-box)))

;; -----------------------------------------------------------------------
;; 6.2 Symbolic Machine State & Single-Step Execution (`sym-step`)
;; -----------------------------------------------------------------------

(define (proof-sym-init-state)
  ;; (list regs-alist mem-expr flags-expr path-conds)
  (list '() '(sym-mem init) #f '()))

(define (%sym-state-regs st)      (list-ref st 0))
(define (%sym-state-mem st)       (list-ref st 1))
(define (%sym-state-flags st)     (list-ref st 2))
(define (%sym-state-path-cond st) (list-ref st 3))

(define (%sym-reg-ref st opnd mem-fn)
  (cond
    ((integer? opnd) (lir-sem-u64 opnd))
    ((and (pair? opnd) (eq? (car opnd) '%mem))
     (list 'sym-load (%sym-state-mem st)
           (list 'sym-addr (%sym-reg-ref st (cadr opnd) mem-fn)
                 (if (pair? (cddr opnd)) (caddr opnd) 0))))
    ((and (pair? opnd) (eq? (car opnd) '%stack))
     (list 'sym-load (%sym-state-mem st) (list 'sym-addr '%stack (cadr opnd))))
    (else
     (let ((hit (assoc opnd (%sym-state-regs st))))
       (if hit (cdr hit) (list 'sym-in opnd))))))

(define (%sym-addr-of opnd st)
  (cond
    ((and (pair? opnd) (eq? (car opnd) '%mem))
     (list 'sym-addr (%sym-reg-ref st (cadr opnd) #f)
           (if (pair? (cddr opnd)) (caddr opnd) 0)))
    ((and (pair? opnd) (eq? (car opnd) '%stack))
     (list 'sym-addr '%stack (cadr opnd)))
    (else (list 'sym-addr opnd 0))))

(define (%sym-reg-set regs reg val)
  (let loop ((xs regs) (acc '()) (found? #f))
    (if (null? xs)
        (if found? (reverse acc) (reverse (cons (cons reg val) acc)))
        (if (equal? (caar xs) reg)
            (loop (cdr xs) (cons (cons reg val) acc) #t)
            (loop (cdr xs) (cons (car xs) acc) found?)))))

(define (proof-sym-step state inst lemmas unary-facts fuel-box)
  (if (or (not (pair? inst)) (not (%equiv-fuel-tick! fuel-box)))
      state
      (let* ((op (car inst))
             (kind (lir-sem-op-sym-kind op))
             (regs (%sym-state-regs state))
             (mem (%sym-state-mem state))
             (flags (%sym-state-flags state))
             (pcond (%sym-state-path-cond state))
             (argc (- (length inst) 1)))
        (cond
          ((or (eq? kind 'nop) (eq? kind 'label) (eq? kind 'ret))
           state)
          ((and (eq? kind 'copy) (>= argc 2))
           (let ((dst (cadr inst))
                 (src (equiv-norm-expr (%sym-reg-ref state (caddr inst) #f) lemmas unary-facts fuel-box)))
             (if (and (pair? dst) (memq (car dst) '(%mem %stack)))
                 (list regs (equiv-norm-expr (list 'sym-store mem (%sym-addr-of dst state) src)
                                             lemmas unary-facts fuel-box)
                       flags pcond)
                 (list (%sym-reg-set regs dst src) mem flags pcond))))
          ((and (memq kind '(add64 sub64 mul64 shl64 shr64 sar64 and64 or64 xor64)) (>= argc 2))
           (let* ((sym-op (cond
                            ((eq? kind 'add64) 'sym-add)
                            ((eq? kind 'sub64) 'sym-sub)
                            ((eq? kind 'mul64) 'sym-mul)
                            ((eq? kind 'shl64) 'sym-shl)
                            ((eq? kind 'shr64) 'sym-shr)
                            ((eq? kind 'sar64) 'sym-sar)
                            ((eq? kind 'and64) 'sym-and)
                            ((eq? kind 'or64)  'sym-or)
                            (else 'sym-xor)))
                  (dst (cadr inst))
                  (lhs (if (>= argc 3) (caddr inst) dst))
                  (rhs (if (>= argc 3) (cadddr inst) (caddr inst)))
                  (val (equiv-norm-expr (list sym-op
                                              (%sym-reg-ref state lhs #f)
                                              (%sym-reg-ref state rhs #f))
                                        lemmas unary-facts fuel-box)))
             (list (%sym-reg-set regs dst val) mem flags pcond)))
          ((and (memq kind '(neg64 not64)) (>= argc 1))
           (let* ((dst (cadr inst))
                  (src (if (>= argc 2) (caddr inst) dst))
                  (sym-op (if (eq? kind 'neg64) 'sym-neg 'sym-not))
                  (val (equiv-norm-expr (list sym-op (%sym-reg-ref state src #f))
                                        lemmas unary-facts fuel-box)))
             (list (%sym-reg-set regs dst val) mem flags pcond)))
          ((and (eq? kind 'cmp) (>= argc 2))
           (let ((a (equiv-norm-expr (%sym-reg-ref state (cadr inst) #f) lemmas unary-facts fuel-box))
                 (b (equiv-norm-expr (%sym-reg-ref state (caddr inst) #f) lemmas unary-facts fuel-box)))
             (list regs mem (list 'sym-cmp a b) pcond)))
          ((and (eq? kind 'load) (>= argc 2))
           (let* ((dst (cadr inst))
                  (addr (%sym-addr-of (caddr inst) state))
                  (val (equiv-norm-expr (list 'sym-load mem addr) lemmas unary-facts fuel-box)))
             (list (%sym-reg-set regs dst val) mem flags pcond)))
          ((and (eq? kind 'store) (>= argc 2))
           (let* ((addr (%sym-addr-of (cadr inst) state))
                  (val (equiv-norm-expr (%sym-reg-ref state (caddr inst) #f) lemmas unary-facts fuel-box))
                  (new-mem (equiv-norm-expr (list 'sym-store mem addr val) lemmas unary-facts fuel-box)))
             (list regs new-mem flags pcond)))
          (else
           (let ((dst (if (pair? (cdr inst)) (cadr inst) #f)))
             (if (and dst (not (pair? dst)))
                 (list (%sym-reg-set regs dst (list 'sym-opaque op (cdr inst))) mem flags pcond)
                 state)))))))

(define (proof-sym-exec-block insts init-state lemmas unary-facts fuel-box)
  (let loop ((xs insts) (st init-state))
    (if (null? xs)
        st
        (loop (cdr xs) (proof-sym-step st (car xs) lemmas unary-facts fuel-box)))))

(define (%cfg-find-label-tail all-insts lbl)
  (let loop ((xs all-insts))
    (cond
      ((null? xs) '())
      ((and (pair? (car xs)) (eq? (caar xs) '%label) (equal? (cadar xs) lbl))
       (cdr xs))
      (else (loop (cdr xs))))))

(define (proof-sym-exec-cfg insts init-state lemmas unary-facts fuel-box)
  (let exec ((xs insts) (st init-state) (depth 0))
    (cond
      ((or (null? xs) (<= (car fuel-box) 0) (>= depth 32))
       (list (list (%sym-state-path-cond st) st)))
      (else
       (let* ((inst (car xs))
              (kind (if (pair? inst) (lir-sem-op-sym-kind (car inst)) 'nop)))
         (cond
           ((eq? kind 'jump)
            (let ((tgt (%cfg-find-label-tail insts (cadr inst))))
              (if (null? tgt)
                  (list (list (%sym-state-path-cond st) st))
                  (exec tgt st (+ depth 1)))))
           ((eq? kind 'branch)
            (let* ((op (car inst))
                   (cond-sym (if (eq? op '%jump-cond) (cadr inst) op))
                   (lbl (if (eq? op '%jump-cond) (caddr inst) (if (pair? (cddr inst)) (caddr inst) (cadr inst))))
                   (guard-e (if (%sym-state-flags st)
                                (list 'pred cond-sym (%sym-state-flags st))
                                (list 'pred cond-sym (equiv-norm-expr (%sym-reg-ref st (cadr inst) #f) lemmas unary-facts fuel-box))))
                   (st-t (list (%sym-state-regs st) (%sym-state-mem st) (%sym-state-flags st)
                               (cons (list 'true guard-e) (%sym-state-path-cond st))))
                   (st-f (list (%sym-state-regs st) (%sym-state-mem st) (%sym-state-flags st)
                               (cons (list 'false guard-e) (%sym-state-path-cond st))))
                   (tgt (%cfg-find-label-tail insts lbl)))
              (append (if (null? tgt)
                          (list (list (%sym-state-path-cond st-t) st-t))
                          (exec tgt st-t (+ depth 1)))
                      (exec (cdr xs) st-f (+ depth 1)))))
           ((eq? kind 'ret)
            (list (list (%sym-state-path-cond st) st)))
           (else
            (exec (cdr xs) (proof-sym-step st inst lemmas unary-facts fuel-box) depth))))))))

;; -----------------------------------------------------------------------
;; 6.3 ObsEq & PartialEquiv Checker
;; -----------------------------------------------------------------------

(define (%equiv-states-obseq? st1 st2 obs-regs lemmas unary-facts fuel-box)
  (let rloop ((rs obs-regs))
    (if (null? rs)
        (let ((m1 (equiv-norm-expr (%sym-state-mem st1) lemmas unary-facts fuel-box))
              (m2 (equiv-norm-expr (%sym-state-mem st2) lemmas unary-facts fuel-box)))
          (if (equal? m1 m2)
              (list #t 'ok)
              (list #f (list 'mem-mismatch m1 m2))))
        (let* ((r (car rs))
               (v1 (equiv-norm-expr (%sym-reg-ref st1 r #f) lemmas unary-facts fuel-box))
               (v2 (equiv-norm-expr (%sym-reg-ref st2 r #f) lemmas unary-facts fuel-box)))
          (if (equal? v1 v2)
              (rloop (cdr rs))
              (list #f (list 'reg-mismatch r v1 v2)))))))

(define (proof-verify-partial-equiv orig-insts opt-insts obs-regs unary-facts)
  (if (not (proof-scan-for-forged-seal! opt-insts))
      (list 'rejected 'forged-seal 'PROOF-CWE-807)
      (let* ((fuel-box (cons *proof-equiv-max-steps* '()))
             (init-st (proof-sym-init-state))
             (leaves1 (proof-sym-exec-cfg orig-insts init-st '() unary-facts fuel-box))
             (leaves2 (proof-sym-exec-cfg opt-insts init-st '() unary-facts fuel-box)))
        (cond
          ((<= (car fuel-box) 0)
           (%equiv-report-counterexample!
            'PROOF-EQUIV-BUDGET orig-insts
            "Symbolic PartialEquiv verification budget exhausted (fail-closed)"
            "Simplify CFG or register rewrite lemmas."
            '(partial-equiv) '(patch reject-unsafe-opt))
           (list 'rejected 'budget-exceeded '()))
          ((not (= (length leaves1) (length leaves2)))
           (let ((ce (list 'path-count-mismatch (length leaves1) (length leaves2))))
             (%equiv-report-counterexample!
              'PROOF-EQUIV-FAIL opt-insts
              "Path count mismatch between original and optimized LIR"
              "Ensure branch structure is preserved or supply matching certificates."
              '(partial-equiv paths) ce)
             (list 'rejected 'path-mismatch ce)))
          (else
           (let ploop ((l1 leaves1) (l2 leaves2))
             (if (null? l1)
                 (begin
                   (proof-stat-inc! 0)
                   (list 'proved *proof-seal-cap* 'PartialEquiv))
                 (let* ((pc1 (caar l1)) (st1 (cadar l1))
                        (pc2 (caar l2)) (st2 (cadar l2)))
                   (if (not (equal? pc1 pc2))
                       (let ((ce (list 'path-cond-mismatch pc1 pc2)))
                         (%equiv-report-counterexample!
                          'PROOF-EQUIV-FAIL opt-insts
                          "Path condition mismatch during PartialEquiv verification"
                          "Check branch condition equivalence."
                          '(partial-equiv path-cond) ce)
                         (list 'rejected 'path-cond-mismatch ce))
                       (let ((eqr (%equiv-states-obseq? st1 st2 obs-regs '() unary-facts fuel-box)))
                         (if (car eqr)
                             (ploop (cdr l1) (cdr l2))
                             (begin
                               (%equiv-report-counterexample!
                                'PROOF-EQUIV-FAIL opt-insts
                                "Observable state mismatch: candidate rewrite is NOT equivalent"
                                "Inspect counterexample values and fix rewrite rule."
                                '(partial-equiv obs-eq) (cadr eqr))
                               (list 'rejected 'obs-mismatch (cadr eqr))))))))))))))

;; -----------------------------------------------------------------------
;; 6.4 Loop S-Expr Certificates, TotalEquiv & AI Superoptimization Gate
;; -----------------------------------------------------------------------

(define (%equiv-split-at-cutpoint insts cut-lbl)
  ;; Returns (list found? entry-insts body-insts exit-insts)
  (let loop ((xs insts) (entry '()))
    (cond
      ((null? xs) (list #f (reverse entry) '() '()))
      ((and (pair? (car xs)) (eq? (caar xs) '%label) (equal? (cadar xs) cut-lbl))
       ;; Collect body up to backedge jump -> cut-lbl
       (let bloop ((ys (cdr xs)) (body '()))
         (cond
           ((null? ys) (list #t (reverse entry) (reverse body) '()))
           ((and (pair? (car ys))
                 (memq (lir-sem-op-sym-kind (caar ys)) '(jump branch))
                 (pair? (cdar ys))
                 (equal? (if (eq? (caar ys) '%jump-cond) (caddar ys) (cadar ys)) cut-lbl))
            (list #t (reverse entry) (reverse body) (cdr ys)))
           (else
            (bloop (cdr ys) (cons (car ys) body))))))
      (else
       (loop (cdr xs) (cons (car xs) entry))))))

(define (%equiv-make-symbolic-cut-state-pairs inv-pairs side)
  ;; side = 'orig uses (car p), side = 'opt uses (cdr p), both mapped to shared (sym-in (cut (car p)))
  (let loop ((ps inv-pairs) (acc '()))
    (if (null? ps)
        (list (reverse acc) '(sym-mem cut) #f '())
        (let* ((p (car ps))
               (reg (if (eq? side 'orig) (car p) (cdr p)))
               (canon (list 'sym-in (list 'cut (car p)))))
          (loop (cdr ps) (cons (cons reg canon) acc))))))

(define (proof-verify-equiv-certificate cert orig-insts opt-insts unary-facts)
  ;; cert shape: (define-equiv-certificate name (:cut-point lbl) (:invariant ((r1 . r2) ...)) (:obs-regs (...)) [:lemmas (...)])
  (if (not (proof-scan-for-forged-seal! opt-insts))
      (list 'rejected 'forged-seal 'PROOF-CWE-807)
      (if (not (and (pair? cert) (eq? (car cert) 'define-equiv-certificate) (pair? (cddr cert))))
          (list 'rejected 'malformed-cert cert)
          (let* ((fields (cddr cert))
                 (cut-f (assq ':cut-point fields))
                 (inv-f (assq ':invariant fields))
                 (obs-f (assq ':obs-regs fields))
                 (lem-f (assq ':lemmas fields))
                 (cut-lbl (if (and cut-f (pair? (cdr cut-f))) (cadr cut-f) #f))
                 (inv-pairs (if (and inv-f (pair? (cdr inv-f))) (cadr inv-f) '()))
                 (obs-regs (if (and obs-f (pair? (cdr obs-f))) (cadr obs-f) '()))
                 (local-lemmas (if (and lem-f (pair? (cdr lem-f)))
                                   (let loop ((ls (cadr lem-f)) (acc '()))
                                     (if (null? ls) (reverse acc)
                                         (if (and (pair? (car ls)) (>= (length (car ls)) 3))
                                             (loop (cdr ls) (cons (car ls) acc))
                                             (loop (cdr ls) acc))))
                                   '()))
                 (sp1 (%equiv-split-at-cutpoint orig-insts cut-lbl))
                 (sp2 (%equiv-split-at-cutpoint opt-insts cut-lbl))
                 (fuel-box (cons *proof-equiv-max-steps* '())))
            (if (or (not cut-lbl) (not (car sp1)) (not (car sp2)))
                (begin
                  (%equiv-report-counterexample!
                   'PROOF-CUTPOINT-FAIL cert
                   "Missing cut-point label in original or optimized LIR"
                   "Specify an existing (%label <cut>) present in both orig and opt LIR."
                   '(loop-cert cut-point) cut-lbl)
                  (list 'rejected 'missing-cutpoint cut-lbl))
                (let* ((e1 (proof-sym-exec-block (list-ref sp1 1) (proof-sym-init-state) local-lemmas unary-facts fuel-box))
                       (e2 (proof-sym-exec-block (list-ref sp2 1) (proof-sym-init-state) local-lemmas unary-facts fuel-box))
                       ;; 1. Base obligation: entry preserves invariant pairs
                       (base-ok?
                        (let bl ((ps inv-pairs))
                          (if (null? ps)
                              #t
                              (let* ((v1 (equiv-norm-expr (%sym-reg-ref e1 (caar ps) #f) local-lemmas unary-facts fuel-box))
                                     (v2 (equiv-norm-expr (%sym-reg-ref e2 (cdar ps) #f) local-lemmas unary-facts fuel-box)))
                                (if (equal? v1 v2)
                                    (bl (cdr ps))
                                    #f)))))
                       ;; 2. Step obligation: loop body preserves invariant relation
                       (cut-st1 (%equiv-make-symbolic-cut-state-pairs inv-pairs 'orig))
                       (cut-st2 (%equiv-make-symbolic-cut-state-pairs inv-pairs 'opt))
                       (b1 (proof-sym-exec-block (list-ref sp1 2) cut-st1 local-lemmas unary-facts fuel-box))
                       (b2 (proof-sym-exec-block (list-ref sp2 2) cut-st2 local-lemmas unary-facts fuel-box))
                       (step-ok?
                        (let sl ((ps inv-pairs))
                          (if (null? ps)
                              #t
                              (let* ((v1 (equiv-norm-expr (%sym-reg-ref b1 (caar ps) #f) local-lemmas unary-facts fuel-box))
                                     (v2 (equiv-norm-expr (%sym-reg-ref b2 (cdar ps) #f) local-lemmas unary-facts fuel-box)))
                                (if (equal? v1 v2)
                                    (sl (cdr ps))
                                    #f)))))
                       ;; 3. Exit obligation: exit segments produce ObsEq on obs-regs
                       (ex1 (proof-sym-exec-block (list-ref sp1 3) cut-st1 local-lemmas unary-facts fuel-box))
                       (ex2 (proof-sym-exec-block (list-ref sp2 3) cut-st2 local-lemmas unary-facts fuel-box))
                       (exit-chk (%equiv-states-obseq? ex1 ex2 obs-regs local-lemmas unary-facts fuel-box)))
                  (cond
                    ((not base-ok?)
                     (%equiv-report-counterexample!
                      'PROOF-CUTPOINT-FAIL cert
                      "Loop certificate base-case invariant failed at cut-point entry"
                      "Ensure loop initialization produces identical cut-point state."
                      '(loop-cert base-case) inv-pairs)
                     (list 'rejected 'base-case-failed inv-pairs))
                    ((not step-ok?)
                     (%equiv-report-counterexample!
                      'PROOF-CUTPOINT-FAIL cert
                      "Loop certificate inductive step failed across loop body"
                      "Verify carry/induction variable arithmetic in loop body."
                      '(loop-cert inductive-step) inv-pairs)
                     (list 'rejected 'step-failed inv-pairs))
                    ((not (car exit-chk))
                     (%equiv-report-counterexample!
                      'PROOF-CUTPOINT-FAIL cert
                      "Loop exit observable equivalence failed"
                      "Verify post-loop exit values match obs-regs."
                      '(loop-cert exit) (cadr exit-chk))
                     (list 'rejected 'exit-failed (cadr exit-chk)))
                    (else
                     (proof-stat-inc! 0)
                     (list 'proved *proof-seal-cap* 'LoopEquiv
                           (proof-make-seal '(:loop-equiv) opt-insts))))))))))

(define (%equiv-has-backedge? insts)
  (let loop ((xs insts) (seen-labels '()))
    (if (null? xs)
        #f
        (let ((inst (car xs)))
          (cond
            ((not (pair? inst)) (loop (cdr xs) seen-labels))
            ((eq? (car inst) '%label)
             (loop (cdr xs) (cons (cadr inst) seen-labels)))
            ((memq (lir-sem-op-sym-kind (car inst)) '(jump branch))
             (let ((tgt (if (eq? (car inst) '%jump-cond) (caddr inst) (cadr inst))))
               (if (member tgt seen-labels)
                   #t
                   (loop (cdr xs) seen-labels))))
            (else (loop (cdr xs) seen-labels)))))))

(define (proof-verify-total-equiv fn-name orig-insts opt-insts obs-regs cert unary-facts)
  ;; equiv-of-meets: Termination && Memory/Opcode Safety && Relational Equivalence
  (if (not (proof-scan-for-forged-seal! opt-insts))
      (list 'rejected 'forged-seal 'PROOF-CWE-807)
      (let* ((safe-ops?
              (let chk ((xs opt-insts))
                (if (null? xs)
                    #t
                    (let ((inst (car xs)))
                      (if (pair? inst)
                          (let ((op (car inst)))
                            (if (or (eq? op '%proof-seal)
                                    (not (lookup-lir-op op))
                                    (lir-op-arity-ok? inst))
                                (chk (cdr xs))
                                #f))
                          (chk (cdr xs)))))))
             (has-loop? (or (%equiv-has-backedge? orig-insts)
                            (%equiv-has-backedge? opt-insts)))
             (term-ok? (or (not has-loop?)
                           (proof-fn-terminating-sealed? fn-name)
                           (and (pair? cert) (eq? (car cert) 'define-equiv-certificate)))))
        (cond
          ((not safe-ops?)
           (%equiv-report-counterexample!
            'PROOF-EQUIV-FAIL opt-insts
            "Optimized LIR violates define-lir-op opcode/arity safety invariant"
            "Fix instruction arity before equivalence certification."
            '(total-equiv safety) opt-insts)
           (list 'rejected 'unsafe-lir-arity opt-insts))
          ((not term-ok?)
           (%equiv-report-counterexample!
            'PROOF-TOTALITY-FAIL opt-insts
            "Cannot certify TotalEquiv on loop without define/total seal or loop certificate"
            "Provide a define-equiv-certificate or define/total termination witness."
            '(total-equiv termination) fn-name)
           (list 'rejected 'unproved-termination fn-name))
          (else
           (let ((eq-res (if (and (pair? cert) (eq? (car cert) 'define-equiv-certificate))
                             (proof-verify-equiv-certificate cert orig-insts opt-insts unary-facts)
                             (proof-verify-partial-equiv orig-insts opt-insts obs-regs unary-facts))))
             (if (and (pair? eq-res) (eq? (car eq-res) 'proved) (eq? (cadr eq-res) *proof-seal-cap*))
                 (list 'proved *proof-seal-cap* 'TotalEquiv
                       (proof-make-seal '(:total-equiv) opt-insts))
                 eq-res)))))))

(define (proof-verify-superopt-candidate fn-name orig-insts opt-insts obs-regs cert unary-facts)
  (let ((res (proof-verify-total-equiv fn-name orig-insts opt-insts obs-regs cert unary-facts)))
    (if (and (pair? res)
             (eq? (car res) 'proved)
             (pair? (cdr res))
             (eq? (cadr res) *proof-seal-cap*))
        (list 'accepted (list-ref res 3))
        res)))

;; -----------------------------------------------------------------------
;; 6.5 Optional Lean 4 Exporter & CLI File Verification
;; -----------------------------------------------------------------------

(define (%equiv-expr->lean4 e)
  (cond
    ((integer? e) (string-append "(BitVec.ofNat 64 " (number->string (lir-sem-u64 e)) ")"))
    ((and (pair? e) (eq? (car e) 'sym-in))
     (let ((s (cadr e)))
       (if (symbol? s)
           (let* ((raw (symbol->string s))
                  (clean (if (and (> (string-length raw) 0) (char=? (string-ref raw 0) #\%))
                             (substring raw 1 (string-length raw))
                             raw)))
             (string-append "in_" clean))
           "v_in")))
    ((and (pair? e) (eq? (car e) 'sym-add) (= (length e) 3))
     (string-append "(" (%equiv-expr->lean4 (cadr e)) " + " (%equiv-expr->lean4 (caddr e)) ")"))
    ((and (pair? e) (eq? (car e) 'sym-sub) (= (length e) 3))
     (string-append "(" (%equiv-expr->lean4 (cadr e)) " - " (%equiv-expr->lean4 (caddr e)) ")"))
    ((and (pair? e) (eq? (car e) 'sym-mul) (= (length e) 3))
     (string-append "(" (%equiv-expr->lean4 (cadr e)) " * " (%equiv-expr->lean4 (caddr e)) ")"))
    ((and (pair? e) (eq? (car e) 'sym-shl) (= (length e) 3))
     (string-append "(" (%equiv-expr->lean4 (cadr e)) " <<< " (%equiv-expr->lean4 (caddr e)) ")"))
    ((and (pair? e) (eq? (car e) 'sym-xor) (= (length e) 3))
     (string-append "(" (%equiv-expr->lean4 (cadr e)) " ^^^ " (%equiv-expr->lean4 (caddr e)) ")"))
    ((and (pair? e) (eq? (car e) 'sym-and) (= (length e) 3))
     (string-append "(" (%equiv-expr->lean4 (cadr e)) " &&& " (%equiv-expr->lean4 (caddr e)) ")"))
    ((and (pair? e) (eq? (car e) 'sym-or) (= (length e) 3))
     (string-append "(" (%equiv-expr->lean4 (cadr e)) " ||| " (%equiv-expr->lean4 (caddr e)) ")"))
    (else "sorry")))

(define (proof-export-lean4-obligation thm-name orig-insts opt-insts obs-regs)
  (let* ((fuel1 (cons *proof-equiv-max-steps* '()))
         (fuel2 (cons *proof-equiv-max-steps* '()))
         (st1 (proof-sym-exec-block orig-insts (proof-sym-init-state) '() '() fuel1))
         (st2 (proof-sym-exec-block opt-insts (proof-sym-init-state) '() '() fuel2))
         (r0 (if (pair? obs-regs) (car obs-regs) '%ret))
         (e1 (%equiv-expr->lean4 (%sym-reg-ref st1 r0 #f)))
         (e2 (%equiv-expr->lean4 (%sym-reg-ref st2 r0 #f)))
         (nm (if (symbol? thm-name) (symbol->string thm-name) "ulisp_equiv")))
    (string-append "theorem " nm " (in_rdi in_rsi in_rax : BitVec 64) : "
                   e1 " = " e2 " := by decide_or_bv_decide\n")))

(define (proof-verify-equiv-file path export-lean4?)
  (if (not (diagnostic-safe-output-path? path))
      (begin
        (display-stderr (string-append "ulisp: unsafe --verify-equiv path rejected (CWE-22): " path "\n"))
        #f)
      (let ((p (open-input-file path)))
        (if (not p)
            (begin
              (display-stderr (string-append "ulisp: cannot open --verify-equiv file: " path "\n"))
              #f)
            (let ((bundle (read p)))
              (close-input-port p)
              (if (not (and (pair? bundle) (eq? (car bundle) 'equiv-bundle)))
                  (begin
                    (display-stderr "ulisp: expected (equiv-bundle (:fn ...) (:orig ...) (:opt ...) ...)\n")
                    #f)
                  (let* ((fields (cdr bundle))
                         (fn-f (assq ':fn fields))
                         (orig-f (assq ':orig fields))
                         (opt-f (assq ':opt fields))
                         (obs-f (assq ':obs-regs fields))
                         (cert-f (assq ':cert fields))
                         (facts-f (assq ':unary-facts fields))
                         (fn-name (if fn-f (cadr fn-f) 'anon))
                         (orig (if orig-f (cadr orig-f) '()))
                         (opt (if opt-f (cadr opt-f) '()))
                         (obs (if obs-f (cadr obs-f) '(%ret)))
                         (cert (if cert-f (cadr cert-f) #f))
                         (facts (if facts-f (cadr facts-f) '())))
                    (if export-lean4?
                        (begin
                          (display (proof-export-lean4-obligation fn-name orig opt obs))
                          #t)
                        (let ((res (proof-verify-superopt-candidate fn-name orig opt obs cert facts)))
                          (if (and (pair? res) (eq? (car res) 'accepted))
                              (begin
                                (display "VERIFIED TotalEquiv: candidate sealed\n")
                                #t)
                              (begin
                                (display "REJECTED TotalEquiv: ")
                                (write res)
                                (newline)
                                #f)))))))))))
