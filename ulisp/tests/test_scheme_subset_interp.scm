;;; =======================================================================
;;; ULisp Test Suite: Stage-Polymorphic & FrameDescriptor Scheme Subset
;;; Interpreter + S-Expression PEG Grammar (DSN-33-43 Phase I4-1 / Issue #1006)
;;; =======================================================================

(test-begin "Scheme Subset Interpreter & S-Expr PEG Grammar (#1006)")

(define (tssi-count-sym sym tree)
  (cond
    ((symbol? tree) (if (eq? tree sym) 1 0))
    ((not (pair? tree)) 0)
    ((eq? (car tree) '%quote) 0)
    (else (+ (tssi-count-sym sym (car tree))
             (tssi-count-sym sym (cdr tree))))))

(define (tssi-read-file path)
  (call-with-input-file path
    (lambda (port)
      (let loop ((acc '()))
        (let ((ch (read-char port)))
          (if (eof-object? ch)
              (list->string (reverse acc))
              (loop (cons ch acc))))))))

(define (tssi-str-contains? hay needle)
  (let ((hlen (string-length hay))
        (nlen (string-length needle)))
    (if (= nlen 0)
        #t
        (let loop ((i 0))
          (cond
            ((> (+ i nlen) hlen) #f)
            ((string=? (substring hay i (+ i nlen)) needle) #t)
            (else (loop (+ i 1))))))))

;;; -----------------------------------------------------------------------
;;; Group 1: S-Expression PEG Grammar (tools/grammars/scheme_s_expr.peg)
;;; -----------------------------------------------------------------------

(let* ((peg-path "../tools/grammars/scheme_s_expr.peg")
       (valid-path (cogen-validate-path "tools/grammars/scheme_s_expr.peg"))
       (peg-text (tssi-read-file peg-path)))
  (assert-equal "1.1 cogen-validate-path accepts tools/grammars/scheme_s_expr.peg"
                "tools/grammars/scheme_s_expr.peg" valid-path)
  (assert-true "1.2 scheme_s_expr.peg is non-empty" (> (string-length peg-text) 200))
  (assert-true "1.3 scheme_s_expr.peg defines grammar SchemeSExpr"
               (tssi-str-contains? peg-text "grammar SchemeSExpr"))
  (for-each
    (lambda (rule-hdr)
      (assert-true (string-append "1.4 scheme_s_expr.peg contains rule " rule-hdr)
                   (tssi-str-contains? peg-text rule-hdr)))
    '("program:" "datum:" "abbrev:" "list:" "vector:" "boolean:" "number:" "string:" "symbol:" "ws:"))
  (let ((parsed-peg (parse-peg-grammar peg-text)))
    (assert-true "1.5a parse-peg-grammar returns <peg-grammar-def>" (peg-grammar-def? parsed-peg))
    (assert-true "1.5b grammar contains >= 10 rules" (>= (length (peg-grammar-def-rules parsed-peg)) 10))
    (let ((emitted-scm (emit-peg-grammar->scheme parsed-peg '((prefix . "g_sexpr-") (entry . program))))
          (cps-parser (compile-peg-grammar parsed-peg 'program)))
      (assert-true "1.5c emit-peg-grammar->scheme generates Scheme parser code"
                   (and (string? emitted-scm) (tssi-str-contains? emitted-scm "g_sexpr-")))
      (assert-true "1.5d accepts valid S-expr program with comments/vectors/dotted-pair"
                   (guard (ex (else #f))
                     (peg-parse cps-parser "(define (f x) (+ x 1)) ; comment\n'(1 . 2) #(1 #t \"hi\")")
                     #t))
      (assert-false "1.5e rejects malformed unclosed paren/string deterministically"
                    (let ((bad1 (peg-parse-partial cps-parser "(let ((x 1)) (+ x 2)"))
                          (bad2 (peg-parse-partial cps-parser "\"unclosed")))
                      (or bad1 bad2))))))

;;; -----------------------------------------------------------------------
;;; Group 2: O(1) FrameDescriptor Slot Resolution & Semantic Accuracy
;;; -----------------------------------------------------------------------

;; 2.1 Zero assq in resolved AST + deterministic %slot-ref
(let* ((prog '(let ((a 10) (b 20))
                (+ (* a 2) b)))
       (compiled (scheme-interp-compile-with-gfd prog))
       (resolved (car compiled))
       (gfd (cdr compiled)))
  (assert-true "2.1a compiled result uses %let-slots" (eq? (car resolved) '%let-slots))
  (assert-true "2.1b resolved AST uses %slot-ref" (>= (tssi-count-sym '%slot-ref resolved) 2))
  (assert-equal "2.1c resolved AST contains zero assq lookups" 0 (tssi-count-sym 'assq resolved))
  (assert-equal "2.1d gfd slot-count == 2" 2 (gfd-slot-count gfd))
  (assert-equal "2.1e gfd resolves 'a -> 0, 'b -> 1" '(0 1)
                (list (gfd-lookup-slot gfd 'a) (gfd-lookup-slot gfd 'b)))
  (assert-equal "2.1f (let ((a 10) (b 20)) (+ (* a 2) b)) == 40" 40 (scheme-interp-eval prog)))

;; 2.2 Lexical shadowing isolation & closure capture (gfd-mark-escape!)
(let* ((prog '(let ((x 10))
                (let ((f (lambda (y) (+ x y))))
                  (let ((x 99))
                    (+ (f 5) x)))))
       (compiled (scheme-interp-compile-with-gfd prog))
       (gfd (cdr compiled)))
  (assert-true "2.2a outer captured 'x slot 0 marked escaping" (gfd-escapes? gfd 0))
  (assert-equal "2.2b lexical shadowing isolates outer x=10 vs inner x=99 (result 114)"
                114 (scheme-interp-eval prog)))

;; 2.3 cond / let* / and / or / begin normalization & evaluation
(let ((prog '(let* ((a 3)
                    (b (* a 4)))
               (cond
                 ((< b 10) 0)
                 ((and (> b 10) (or #f (= b 12))) (+ a b))
                 (else -1)))))
  (assert-equal "2.3 cond/let*/and/or evaluates to 15" 15 (scheme-interp-eval prog)))

;; 2.4 letrec recursion (fact & fib) without slot clobbering across calls
(let ((fact-prog '(letrec ((fact (lambda (n)
                                   (if (<= n 1) 1 (* n (fact (- n 1)))))))
                    (fact 5)))
      (fib-prog '(letrec ((fib (lambda (n)
                                 (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2)))))))
                   (fib 8))))
  (assert-equal "2.4a recursive fact(5) == 120" 120 (scheme-interp-eval fact-prog))
  (assert-equal "2.4b recursive fib(8) == 21" 21 (scheme-interp-eval fib-prog)))

;; 2.5 Mutable set! state across independent closures (make-counter)
(let ((counter-prog '(let ((make-counter
                            (lambda (init)
                              (let ((c init))
                                (lambda ()
                                  (set! c (+ c 1))
                                  c)))))
                       (let ((c1 (make-counter 0))
                             (c2 (make-counter 10)))
                         (c1)
                         (c1)
                         (list (c1) (c2))))))
  (assert-equal "2.5 independent closure mutable cells return (3 11)"
                '(3 11) (scheme-interp-eval counter-prog)))

;; 2.6 List & vector primitives + top-level define program
(let ((forms '((define (sum-vec v)
                 (letrec ((loop (lambda (i acc)
                                  (if (< i (vector-length v))
                                      (loop (+ i 1) (+ acc (vector-ref v i)))
                                      acc))))
                   (loop 0 0)))
               (let ((v (vector 1 2 3 4 5)))
                 (vector-set! v 2 30)
                 (sum-vec v)))))
  (assert-equal "2.6 top-level define & vector loop returns 42"
                42 (scheme-interp-eval-program forms)))

;;; -----------------------------------------------------------------------
;;; Group 3: Direct Cogen & Stage-Poly Integration (DSN-33-43 §5.1 / §5.4)
;;; -----------------------------------------------------------------------

(let* ((spec (make-scheme-cogen-interp-spec))
       (compiler (derive-cogen-compiler spec 'tagging))
       (exprs '((let ((x 10) (y 20)) (+ x (* y 3)))
                (let* ((a 4) (b (+ a 6))) (if (= b 10) (* a b) 0))
                (cond ((< 5 3) 100) ((= 7 7) (+ 19 23)) (else 0)))))
  (for-each
    (lambda (ast)
      (let* ((gfd (gfd-empty))
             (lir (compiler ast gfd))
             (frame (make-vector (max 1 (gfd-slot-count gfd)) #f))
             (lir-res (lir-eval lir frame))
             (interp-res (scheme-interp-eval ast)))
        (assert-true "3.x Direct Cogen emits valid LIR tree" (lir-node? lir))
        (assert-equal "3.x Direct Cogen LIR execution == scheme-interp-eval" interp-res lir-res)))
    exprs))

(let ((spec-out (scheme-interp-stage-specialize '(let ((x 5)) (+ x 10)))))
  (assert-true "3.4 scheme-interp-stage-specialize emits %scheme-stage-specialized"
               (and (pair? spec-out) (eq? (car spec-out) '%scheme-stage-specialized))))

;;; -----------------------------------------------------------------------
;;; Group 4: Security & Threat Model Negative Guards (THREAT-1006-1..4)
;;; -----------------------------------------------------------------------

;; 4.1 THREAT-1006-2: Infinite recursion terminates cleanly on fuel/depth budget
(let* ((loop-prog '(letrec ((spin (lambda (x) (spin (+ x 1)))))
                     (spin 0)))
       (res-fuel (scheme-interp-eval-bounded loop-prog 50 500))
       (res-depth (scheme-interp-eval-bounded loop-prog 50000 10)))
  (assert-equal "4.1a bounded fuel catches infinite recursion"
                'fuel-exhausted (scheme-interp-error-code res-fuel))
  (assert-equal "4.1b bounded depth catches deep recursion"
                'depth-limit-exceeded (scheme-interp-error-code res-depth)))

;; 4.2 THREAT-1006-1: Disallowed host primitives (eval, delete-file, system) rejected
(for-each
  (lambda (bad-expr)
    (let ((res (scheme-interp-eval bad-expr)))
      (assert-true "4.2 disallowed host call returns structured error"
                   (scheme-interp-error? res))
      (assert-equal "4.2 disallowed host call code == disallowed-primitive"
                    'disallowed-primitive (scheme-interp-error-code res))))
  '((eval '(+ 1 2))
    (delete-file "/tmp/should_never_run")
    (open-output-file "bad.txt")))

;; 4.3 THREAT-1006-4: Unbound variable & out-of-bounds vector/slot checks
(let ((unbound-res (scheme-interp-eval '(+ no-such-var 1)))
      (oob-res (scheme-interp-eval '(vector-ref (vector 1 2) 5))))
  (assert-equal "4.3a unbound variable returns 'unbound-variable"
                'unbound-variable (scheme-interp-error-code unbound-res))
  (assert-equal "4.3b vector-ref OOB returns 'bounds-error"
                'bounds-error (scheme-interp-error-code oob-res)))

;; 4.4 THREAT-1006-3: Path traversal / shell metachar rejected by cogen-validate-output-path / cogen-validate-path
(let ((orig-abort (car *compiler-abort-on-error*))
      (orig-suppress (car *compiler-suppress-diagnostics*)))
  (set-car! *compiler-abort-on-error* #f)
  (set-car! *compiler-suppress-diagnostics* #t)
  (assert-true "4.4a path traversal .../ rejected by cogen-validate-output-path"
               (if (memq (cogen-validate-output-path "build/.../evil.peg")
                         '(suspicious-path-sequence path-traversal-attempt))
                   #t #f))
  (assert-equal "4.4b shell injection ;rm rejected by cogen-validate-path"
                'unsafe-path-char
                (cogen-validate-path "a.peg;rm"))
  (set-car! *compiler-abort-on-error* orig-abort)
  (set-car! *compiler-suppress-diagnostics* orig-suppress))

(test-end "Scheme Subset Interpreter & S-Expr PEG Grammar (#1006)")
