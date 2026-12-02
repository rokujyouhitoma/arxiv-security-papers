;;; =======================================================================
;;; ULisp Test Suite: Proof DSL, Totality, Theorems, CWE-807, BCE & Fuel
;;; Covers Issue #994 (DSN-33-11, DSN-33-21)
;;; =======================================================================

(define (%proof-test-has-code? code)
  (let loop ((ds (diagnostic-collected-list)))
    (if (null? ds)
        #f
        (if (eq? (diagnostic-code (car ds)) code)
            #t
            (loop (cdr ds))))))

(define (%proof-test-clear-errors!)
  (reset-diagnostic-state!)
  (reset-proof-state!)
  (set-car! *compiler-in-error* #f))

(test-begin "ULisp Proof DSL, Diff-Logic, CWE-807, BCE & Fuel Elision Suite")

;; -----------------------------------------------------------------------
;; 1. Difference Logic & Affine Normalizer (THREAT-994-2 / THREAT-994-3)
;; -----------------------------------------------------------------------
(assert-true "DL entails transitivity i < n & n <= 16 => 0 <= i < 16"
             (eq? (proof-dl-entails?
                    '((<= 0 i) (< i n) (<= n 16))
                    '(and (<= 0 i) (< i 16)))
                  #t))

(assert-true "DL rejects non-entailed upper bound i <= n =/> i < n"
             (not (eq? (proof-dl-entails? '((<= 0 i) (<= i n)) '(< i n)) #t)))

(assert-true "DL handles affine shift (< (+ i 1) n) when (<= (+ i 2) n)"
             (eq? (proof-dl-entails? '((<= (+ i 2) n)) '(< (+ i 1) n)) #t))

(assert-true "DL rejects non-linear term (fail-closed THREAT-994-2)"
             (not (eq? (proof-dl-entails? '((<= 0 x)) '(< (* x x) 100)) #t)))

(assert-true "DL rejects near-overflow 62-bit integer constants (THREAT-994-2)"
             (not (proof-safe-add *proof-safe-int-bound* 1)))

(let ((ctx-over
       (let loop ((i 0) (c (proof-dl-empty)))
         (if (or (eq? c 'budget-exceeded) (> i 140))
             c
             (let ((v (string->symbol (string-append "v_" (number->string i)))))
               (loop (+ i 1) (proof-dl-add-edge c v '$zero i)))))))
  (assert-true "DL enforces *proof-max-vars* CWE-400 budget (THREAT-994-3)"
               (eq? ctx-over 'budget-exceeded)))

;; -----------------------------------------------------------------------
;; 2. define/total Verification (Positive & Negative)
;; -----------------------------------------------------------------------
(%proof-test-clear-errors!)
(let* ((expanded
        (expand-dsl-forms
         '((define/total (sum-to n acc) :measure n
             (if (<= n 0) acc (sum-to (- n 1) (+ acc n))))
           (define/total (list-len xs)
             (if (null? xs) 0 (+ 1 (list-len (cdr xs)))))
           (define/total (vec-sum v i acc) :measure (- (vector-length v) i)
             (if (or (< i 0) (>= i (vector-length v)))
                 acc
                 (vec-sum v (+ i 1) (+ acc (vector-ref/checked v i)))))
           (define/total (lex-dec m n) :measure (m n)
             (cond
               ((<= m 0) n)
               ((<= n 0) (lex-dec (- m 1) 1))
               (else (lex-dec (- m 1) (+ n 1)))))))))
  (assert-equal "4 valid define/total functions verified with 0 errors"
                0 (proof-error-count))
  (assert-true "sum-to recorded with terminating seal"
               (proof-fn-terminating-sealed? 'sum-to))
  (assert-true "vec-sum checked indexing got %proof-seal :bounds-checked"
               (occurs-in? '%proof-seal expanded)))

;; Negative totality cases
(set-diagnostic-format-mode! 'sarif)
(%proof-test-clear-errors!)
(expand-dsl-forms
 '((define/total (bad-loop n) :measure n
     (if (<= n 0) 0 (bad-loop n)))))
(assert-true "Non-decreasing recursive call triggers PROOF-TOTALITY-FAIL"
             (and (> (proof-error-count) 0)
                  (%proof-test-has-code? 'PROOF-TOTALITY-FAIL)))

(%proof-test-clear-errors!)
(expand-dsl-forms
 '((define/total (bad-grow n) :measure n
     (if (<= n 0) 0 (bad-grow (+ n 1))))))
(assert-true "Increasing recursive call triggers PROOF-TOTALITY-FAIL"
             (and (> (proof-error-count) 0)
                  (%proof-test-has-code? 'PROOF-TOTALITY-FAIL)))

(%proof-test-clear-errors!)
(expand-dsl-forms
 '((define/total (bad-structural xs)
     (bad-structural (cdr xs)))))
(assert-true "Unguarded (cdr xs) without null/pair guard triggers PROOF-TOTALITY-FAIL"
             (and (> (proof-error-count) 0)
                  (%proof-test-has-code? 'PROOF-TOTALITY-FAIL)))
(set-diagnostic-format-mode! 'human)

;; -----------------------------------------------------------------------
;; 3. define-theorem Tactics & 0-Byte Erasure
;; -----------------------------------------------------------------------
(%proof-test-clear-errors!)
(let* ((prog-forms
        '((define (inc1 x) (+ x 1))
          (define-theorem thm_inc1_pos
            (forall ((x (>= 0))) (> (inc1 x) 0))
            :proof ((unfold inc1) simp-arithmetic))
          (define (my-abs x) (if (< x 0) (- 0 x) x))
          (define-theorem thm_my_abs_nonneg
            (forall (x) (>= (my-abs x) 0))
            :proof ((unfold my-abs) split-if simp-arithmetic simp-arithmetic))
          (define-theorem thm_append_len
            (forall ((xs list?) (ys list?))
              (= (length (append xs ys)) (+ (length xs) (length ys))))
            :proof ((induct-list xs) simp-arithmetic rewrite simp-arithmetic))
          (inc1 41)))
       (expanded (expand-dsl-forms prog-forms)))
  (assert-equal "All 3 theorems verified with 0 errors" 0 (proof-error-count))
  (assert-equal "define-theorem erased to 0 bytes (0 residual forms)"
                3 (cdr (assq 'theorem-erased (proof-stats-summary))))
  (assert-true "Erased theorem symbols absent from expanded AST"
               (and (not (occurs-in? 'thm_inc1_pos expanded))
                    (not (occurs-in? 'thm_my_abs_nonneg expanded))
                    (not (occurs-in? 'thm_append_len expanded)))))

;; Negative theorem & tactic budget cases
(set-diagnostic-format-mode! 'sarif)
(%proof-test-clear-errors!)
(expand-dsl-forms
 '((define-theorem thm_false
     (forall (x) (= (+ x 1) x))
     :proof (simp-arithmetic))))
(assert-true "False theorem triggers PROOF-THEOREM-FAIL"
             (and (> (proof-error-count) 0)
                  (%proof-test-has-code? 'PROOF-THEOREM-FAIL)))

(let ((huge-tacs (let loop ((i 0) (acc '()))
                   (if (> i (+ *proof-max-tactic-steps* 10))
                       acc
                       (loop (+ i 1) (cons 'simp-arithmetic acc))))))
  (%proof-test-clear-errors!)
  (proof-run-tactics '() '(= (+ x 1) x) huge-tacs '() '())
  (assert-true "Tactic engine stops on *proof-max-tactic-steps* budget (THREAT-994-3)"
               (let ((res (proof-run-tactics '() '(= (+ x 1) x) huge-tacs '() '())))
                 (and (pair? res) (eq? (car res) 'budget-exceeded)))))
(set-diagnostic-format-mode! 'human)

;; -----------------------------------------------------------------------
;; 4. CWE-807 Seal Forgery Rejection (Input AST + SAST + rtyper)
;; -----------------------------------------------------------------------
(set-diagnostic-format-mode! 'sarif)
(%proof-test-clear-errors!)
(expand-dsl-forms
 '((define (forged v i)
     (%proof-seal forged-token (:bounds-checked) (vector-ref/checked v i)))))
(assert-true "Raw %proof-seal in L_cst triggers PROOF-CWE-807"
             (and (> (proof-error-count) 0)
                  (%proof-test-has-code? 'PROOF-CWE-807)))

(%proof-test-clear-errors!)
(sast-reset-violations!)
(assert-true "Self-SAST flags forged %proof-seal in Scheme source"
             (and (not (sast-audit-scheme-expr '(%proof-seal fake-cap (:bounds-checked) (vector-ref/checked v i))))
                  (> (sast-violation-count) 0)))

(%proof-test-clear-errors!)
(let* ((fake-cap (make-vector 1 '%proof-seal-cap))
       (forged-anf (list '%proof-seal fake-cap '(:bounds-checked) '(vector-ref/checked v i)))
       (res (rtyper-expr forged-anf '())))
  (assert-true "rtyper rejects forged cons-cell seal with PROOF-CWE-807"
               (and (> (proof-error-count) 0)
                    (%proof-test-has-code? 'PROOF-CWE-807)))
  (assert-true "rtyper keeps explicit bounds-error check on forged seal (Fail-Closed)"
               (occurs-in? 'bounds-error res)))
(set-diagnostic-format-mode! 'human)

;; -----------------------------------------------------------------------
;; 5. Scheme Proof-Sealed BCE vs Unsealed Checked Lowering
;; -----------------------------------------------------------------------
(%proof-test-clear-errors!)
(let ((sealed-lir
       (run-pass-pipeline
        '((define/total (safe-sum v i acc) :measure (- (vector-length v) i)
            (if (or (< i 0) (>= i (vector-length v)))
                acc
                (safe-sum v (+ i 1) (+ acc (vector-ref/checked v i)))))
          (safe-sum (vector 10 10 10 10) 0 0))
        #f #f)))
  (assert-true "Guarded vector-ref/checked inside define/total lowers with 0 bounds-error traps"
               (and (not (occurs-in? 'bounds-error sealed-lir))
                    (not (occurs-in? '%raise sealed-lir))
                    (> (cdr (assq 'scheme-bce (proof-stats-summary))) 0))))

(%proof-test-clear-errors!)
(let ((unsealed-lir
       (run-pass-pipeline
        '((define (unsafe-get v i) (vector-ref/checked v i))
          (unsafe-get (vector 10 10 10 10) 2))
        #f #f)))
  (assert-true "Unproved vector-ref/checked retains runtime bounds check in LIR"
               (or (occurs-in? '%raise unsealed-lir)
                   (occurs-in? 'bounds-error unsealed-lir)
                   (occurs-in? 'ulisp_raise unsealed-lir))))

;; -----------------------------------------------------------------------
;; 6. C99 --sanitize-bounds BCE Verification
;; -----------------------------------------------------------------------
(%proof-test-clear-errors!)
(let ((safe-c-src
       "int sum16(void) {
          int a[16];
          int s = 0;
          for (int i = 0; i < 16; i++) {
            a[i] = i;
            s += a[i];
          }
          return s;
        }
        int main(void) { return sum16(); }"))
  (let ((mir (c99-compile-string-to-mir-ssa safe-c-src "safe_bce.c" '((sanitize-bounds? . #t)))))
    (assert-true "C99 --sanitize-bounds elides bounds traps inside proved 0 <= i < 16 loop"
                 (and (> (cdr (assq 'c99-bce (proof-stats-summary))) 0)
                      (not (occurs-in? '__ulisp_san_trap mir))))))

(%proof-test-clear-errors!)
(let ((unsafe-c-src
       "int bad16(int k) {
          int a[16];
          int s = 0;
          for (int i = 0; i <= 16; i++) {
            s += a[i];
          }
          return s + a[k];
        }
        int main(void) { return bad16(0); }"))
  (let ((mir (c99-compile-string-to-mir-ssa unsafe-c-src "unsafe_bce.c" '((sanitize-bounds? . #t)))))
    (assert-true "C99 --sanitize-bounds preserves __ulisp_san_trap on i <= 16 / unproved a[k]"
                 (occurs-in? '__ulisp_san_trap mir))))

;; -----------------------------------------------------------------------
;; 7. CTFE Fuel Elision Verification (eval_in_language.scm)
;; -----------------------------------------------------------------------
(%proof-test-clear-errors!)
(let ((sealed-ctfe-res
       (ctfe-eval
        '(begin
           (define/total (ctfe-sum-total n acc) :measure n
             (if (<= n 0)
                 acc
                 (ctfe-sum-total (- n 1) (+ acc n))))
           (ctfe-sum-total 25000 0))
        (ctfe-env-empty)
        *ctfe-default-step-limit*
        *ctfe-default-depth-limit*)))
  (assert-equal "Sealed define/total completes 25,000 CTFE steps (> 10,000 fuel limit)"
                312512500 sealed-ctfe-res)
  (assert-true "CTFE recorded fuel-elided invocation"
               (> (cdr (assq 'fuel-elided (proof-stats-summary))) 0)))

(%proof-test-clear-errors!)
(let ((unsealed-ctfe-res
       (ctfe-eval
        '(begin
           (define (ctfe-sum-plain n acc)
             (if (<= n 0)
                 acc
                 (ctfe-sum-plain (- n 1) (+ acc n))))
           (ctfe-sum-plain 25000 0))
        (ctfe-env-empty)
        *ctfe-default-step-limit*
        *ctfe-default-depth-limit*)))
  (assert-true "Unsealed function still halts with ctfe-fuel-exhausted at step limit 10,000"
               (ctfe-failure? unsealed-ctfe-res)))

(%proof-test-clear-errors!)
(test-end)
(assert-report)
