;;; =======================================================================
;;; ULisp Compiler Pass 0b: Hygienic syntax-rules Macro Expander
;;; Conforms to DSN-33 Architecture Specification & Issue #533 (R7RS 4.3)
;;;
;;; Provides self-contained compile-time hygienic macro expansion
;;; without relying on host runtime eval. Fully operational in both host
;;; Scheme (ILisp) and self-hosted native AOT binaries (Stage 1/2/3).
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 1. Hygiene & Unique Identifier Generation
;;; -----------------------------------------------------------------------

(define *hygiene-counter* (cons 0 '()))

(define (reset-hygiene-counter!)
  (set-car! *hygiene-counter* 0))

(define (hygiene-gensym sym)
  (let ((cnt (car *hygiene-counter*)))
    (set-car! *hygiene-counter* (+ cnt 1))
    (string->symbol (string-append "__hyg_" (symbol->string sym) "_" (number->string cnt)))))

;;; Built-in core keywords and primitives that must NOT be renamed during hygienic expansion
(define (core-form-or-primitive? sym)
  (case sym
    ((if begin lambda let let* letrec letrec* quote set! define define-values define-syntax syntax-rules syntax-error define-record-type
      let-syntax letrec-syntax cond-expand include include-ci assume assert
      cond case and or when unless delay delay-force do case-lambda
      receive rec and-let* cut cute <> <...>
      cons car cdr pair? null? list append not eq? eqv? equal?
      list-copy make-list
      vector vector-ref vector-set! vector-length make-vector vector-copy vector-copy! vector-append vector-fill! vector-map vector-for-each vector->list list->vector vector->string vector->string-range
      string string-ref string-set! string-length make-string string-append string-copy string-copy! string-fill! string-map string-for-each substring string=? string<? string>? string<=? string>=? string->symbol symbol->string string->list string->list-range list->string string->vector string->vector-range
      bytevector bytevector-u8-ref bytevector-u8-set! bytevector-length make-bytevector bytevector-copy bytevector-copy! bytevector-append bytevector=?
      + - * = < > <= >= modulo quotient / square remainder gcd gcd-2 lcm lcm-2 expt %math-abs
      zero? fixnum? integer? number? exact? exact-integer? inexact? real? rational? complex?
      boolean? char? symbol? string? list? vector? bytevector?
      write-char %write-char write-string %write-string read-char %read-char peek-char %peek-char eof-object?
      values call-with-values dynamic-wind call/cc call-with-current-continuation
      guard raise %raw-call/cc %with-handler
      %memory-fence %atomic-cas!
      define/total define-theorem %proof-seal
      vector-ref/checked vector-set!/checked string-ref/checked bytevector-u8-ref/checked)
     #t)
    (else #f)))

;;; -----------------------------------------------------------------------
;;; 2. Pattern Matching Utilities
;;; -----------------------------------------------------------------------

(define (ellipsis? x)
  (and (symbol? x) (eq? x '...)))

(define (%mac-ellipsis? x ell)
  (and ell (symbol? x) (eq? x ell)))

(define (underscore? x)
  (and (symbol? x) (eq? x '_)))

(define (literal? sym literals)
  (and (symbol? sym) (memq sym literals)))

(define (%mac-pair-spine-len x)
  (let loop ((cur x) (n 0))
    (if (pair? cur)
        (loop (cdr cur) (+ n 1))
        n)))

;;; Extract all pattern variables from a pattern
(define (extract-pattern-vars-ell pat literals ell)
  (cond
    ((null? pat) '())
    ((symbol? pat)
     (if (or (literal? pat literals) (underscore? pat) (%mac-ellipsis? pat ell))
         '()
         (list pat)))
    ((pair? pat)
     (append (extract-pattern-vars-ell (car pat) literals ell)
             (extract-pattern-vars-ell (cdr pat) literals ell)))
    ((vector? pat)
     (extract-pattern-vars-ell (vector->list pat) literals ell))
    (else '())))

(define (extract-pattern-vars pat literals)
  (extract-pattern-vars-ell pat literals '...))

;;; Compute length of a proper or dotted list
(define (pattern-length p)
  (let loop ((cur p) (len 0))
    (cond
      ((null? cur) len)
      ((pair? cur) (loop (cdr cur) (+ len 1)))
      (else (+ len 1)))))

;;; Match a single element pattern against input
(define (match-element-ell pat input literals env ell)
  (cond
    ((literal? pat literals)
     (if (and (symbol? input) (eq? pat input))
         (cons #t env)
         (cons #f '())))
    ((underscore? pat)
     (cons #t env))
    ((symbol? pat)
     (cons #t (cons (cons pat input) env)))
    ((pair? pat)
     (if (pair? input)
         (match-pattern-sequence-ell pat input literals env ell)
         (cons #f '())))
    ((vector? pat)
     (if (vector? input)
         (match-pattern-sequence-ell (vector->list pat) (vector->list input) literals env ell)
         (cons #f '())))
    (else
     (if (equal? pat input)
         (cons #t env)
         (cons #f '())))))

(define (match-element pat input literals env)
  (match-element-ell pat input literals env '...))

;;; Match a sequence of pattern elements against input list
(define (match-pattern-sequence-ell pat input literals env ell)
  (cond
    ((and (null? pat) (null? input))
     (cons #t env))
    ((null? pat)
     (cons #f '()))
    ((not (pair? pat))
     ;; Dotted tail match
     (match-element-ell pat input literals env ell))
    ;; Ellipsis pattern: (elem ell . rest-pat)
    ((and (pair? (cdr pat)) (%mac-ellipsis? (cadr pat) ell))
     (let* ((elem-pat (car pat))
            (rest-pat (cddr pat))
            (elem-vars (extract-pattern-vars-ell elem-pat literals ell))
            (min-rest-len (%mac-pair-spine-len rest-pat))
            (input-len (%mac-pair-spine-len input)))
       (if (< input-len min-rest-len)
           (cons #f '())
           (let* ((num-ellipsis (- input-len min-rest-len))
                  ;; Split input into ellipsis items and rest items
                  (ellipsis-items (let take ((n num-ellipsis) (cur input))
                                    (if (<= n 0) '()
                                        (cons (car cur) (take (- n 1) (cdr cur))))))
                  (rest-items (let drop ((n num-ellipsis) (cur input))
                                (if (<= n 0) cur
                                    (drop (- n 1) (cdr cur))))))
             ;; Match each ellipsis item against elem-pat
             (let loop ((items ellipsis-items) (matched-envs '()))
               (if (null? items)
                   ;; Aggregate matched variables into lists
                   (let* ((agg-bindings
                           (map (lambda (var)
                                  (cons var
                                        (map (lambda (sub-env)
                                               (let ((p (assq var sub-env)))
                                                 (if p (cdr p) #f)))
                                             (reverse matched-envs))))
                                elem-vars))
                          (env-with-ellipsis (append agg-bindings env)))
                     ;; Match rest of pattern
                     (match-pattern-sequence-ell rest-pat rest-items literals env-with-ellipsis ell))
                   (let ((sub-match (match-element-ell elem-pat (car items) literals '() ell)))
                     (if (car sub-match)
                         (loop (cdr items) (cons (cdr sub-match) matched-envs))
                         (cons #f '())))))))))
    ;; Normal element
    ((pair? input)
     (let ((head-match (match-element-ell (car pat) (car input) literals env ell)))
       (if (car head-match)
           (match-pattern-sequence-ell (cdr pat) (cdr input) literals (cdr head-match) ell)
           (cons #f '()))))
    (else
     (cons #f '()))))

(define (match-pattern-sequence pat input literals env)
  (match-pattern-sequence-ell pat input literals env '...))

;;; Match an entire macro pattern against input form
;;; Pattern starts with keyword or underscore: (_ a b ...)
(define (match-macro-pattern-ell pat input literals ell)
  (if (and (pair? pat) (pair? input))
      (match-pattern-sequence-ell (cdr pat) (cdr input) literals '() ell)
      (cons #f '())))

(define (match-macro-pattern pat input literals)
  (match-macro-pattern-ell pat input literals '...))

;;; -----------------------------------------------------------------------
;;; 3. Template Expansion and Hygienic Renaming
;;; -----------------------------------------------------------------------

(define (extract-formals formals pat-vars)
  (cond
    ((null? formals) '())
    ((symbol? formals)
     (if (memq formals pat-vars) '() (list formals)))
    ((pair? formals)
     (append (extract-formals (car formals) pat-vars)
             (extract-formals (cdr formals) pat-vars)))
    (else '())))

(define (extract-binding-vars bindings pat-vars)
  (cond
    ((null? bindings) '())
    ((pair? bindings)
     (let ((b (car bindings)))
       (append (if (and (pair? b) (symbol? (car b)) (not (memq (car b) pat-vars)))
                   (list (car b))
                   '())
               (extract-binding-vars (cdr bindings) pat-vars))))
    (else '())))

;;; Collect all variables introduced by binding forms in a template that need renaming (macro-introduced local identifiers)
(define (collect-template-binders tmpl pat-vars literals)
  (cond
    ((not (pair? tmpl)) '())
    ((eq? (car tmpl) 'quote) '())
    ;; (lambda <formals> <body> ...)
    ((and (eq? (car tmpl) 'lambda) (pair? (cdr tmpl)))
     (let ((formals (cadr tmpl))
           (body (cddr tmpl)))
       (append (extract-formals formals pat-vars)
               (collect-template-binders body pat-vars literals))))
    ;; (let ((<var> <init>) ...) <body> ...)
    ;; or named let: (let <name> ((<var> <init>) ...) <body> ...)
    ((and (memq (car tmpl) '(let let* letrec letrec*)) (pair? (cdr tmpl)))
     (cond
       ;; named let: (let <name> ((<var> <init>) ...) ...)
       ((and (eq? (car tmpl) 'let) (symbol? (cadr tmpl)) (pair? (cddr tmpl)))
        (let ((name (cadr tmpl))
              (bindings (caddr tmpl))
              (body (cdddr tmpl)))
          (append (if (memq name pat-vars) '() (list name))
                  (append (extract-binding-vars bindings pat-vars)
                          (append (collect-template-binders bindings pat-vars literals)
                                  (collect-template-binders body pat-vars literals))))))
       ;; normal let / let* / letrec: (let ((<var> <init>) ...) ...)
       ((pair? (cdr tmpl))
        (let ((bindings (cadr tmpl))
              (body (cddr tmpl)))
          (append (extract-binding-vars bindings pat-vars)
                  (append (collect-template-binders bindings pat-vars literals)
                          (collect-template-binders body pat-vars literals)))))
       (else '())))
    (else
     (append (collect-template-binders (car tmpl) pat-vars literals)
             (collect-template-binders (cdr tmpl) pat-vars literals)))))

(define (remove-duplicates ls)
  (let loop ((cur ls) (res '()))
    (cond
      ((null? cur) (reverse res))
      ((memq (car cur) res) (loop (cdr cur) res))
      (else (loop (cdr cur) (cons (car cur) res))))))

;;; Expand a template with given pattern environment, ellipsis, and renaming map
(define (expand-template-ell tmpl env ell literals rename-map)
  (cond
    ((null? tmpl) '())
    ((symbol? tmpl)
     (let ((p (assq tmpl env)))
       (if p
           (cdr p)
           (let ((r (assq tmpl rename-map)))
             (if r
                 (cdr r)
                 tmpl)))))
    ((pair? tmpl)
     (cond
       ;; Escaped ellipsis template: (ell sub-tmpl) -> expand sub-tmpl with ellipsis disabled
       ((and ell (eq? (car tmpl) ell) (pair? (cdr tmpl)) (null? (cddr tmpl)))
        (expand-template-ell (cadr tmpl) env #f literals rename-map))
       ;; Quote preserves literal symbols without hygienic renaming, but expands pattern variables
       ((eq? (car tmpl) 'quote)
        (cons 'quote
              (map (lambda (x) (expand-template-ell x env ell literals '()))
                   (cdr tmpl))))
       ;; Ellipsis repetition in template: (elem ell . rest)
       ((and (pair? (cdr tmpl)) (%mac-ellipsis? (cadr tmpl) ell))
        (let* ((elem-tmpl (car tmpl))
               (rest-tmpl (cddr tmpl))
               ;; Find variables used in elem-tmpl that are lists in env
               (vars-in-elem (remove-duplicates (extract-pattern-vars-ell elem-tmpl literals ell)))
               (ellipsis-vars (filter (lambda (v)
                                        (let ((p (assq v env)))
                                          (and p (list? (cdr p)))))
                                      vars-in-elem)))
          (if (null? ellipsis-vars)
              ;; Zero repetitions or non-ellipsis variable
              (expand-template-ell rest-tmpl env ell literals rename-map)
              (let* ((first-v (car ellipsis-vars))
                     (repeat-count (length (cdr (assq first-v env))))
                     (repeated-elements
                      (let loop ((i 0) (acc '()))
                        (if (>= i repeat-count)
                            (reverse acc)
                            (let* ((sub-env
                                    (map (lambda (v)
                                           (cons v (list-ref (cdr (assq v env)) i)))
                                         ellipsis-vars))
                                   (merged-env (append sub-env env))
                                   (expanded-elem (expand-template-ell elem-tmpl merged-env ell literals rename-map)))
                              (loop (+ i 1) (cons expanded-elem acc)))))))
                (append repeated-elements (expand-template-ell rest-tmpl env ell literals rename-map))))))
       (else
        (cons (expand-template-ell (car tmpl) env ell literals rename-map)
              (expand-template-ell (cdr tmpl) env ell literals rename-map)))))
    ((vector? tmpl)
     (list->vector (expand-template-ell (vector->list tmpl) env ell literals rename-map)))
    (else tmpl)))

(define (expand-template tmpl env literals rename-map)
  (expand-template-ell tmpl env '... literals rename-map))

;;; -----------------------------------------------------------------------
;;; 4. syntax-rules Macro Transformer
;;; -----------------------------------------------------------------------

;;; Representation: ('syntax-rules-macro name literals rules [ellipsis])
;;; rule: (pattern template)
(define (syntax-rules-macro? obj)
  (and (pair? obj) (eq? (car obj) 'syntax-rules-macro)))

(define (macro-name m) (cadr m))
(define (macro-literals m) (caddr m))
(define (macro-rules m) (cadddr m))
(define (macro-ellipsis m)
  (if (and (pair? m) (pair? (cdr m)) (pair? (cddr m)) (pair? (cdddr m)) (pair? (cddddr m)))
      (car (cddddr m))
      '...))

(define (apply-syntax-rules-macro m input)
  (let ((literals (macro-literals m))
        (rules (macro-rules m))
        (ell (macro-ellipsis m)))
    (let loop ((rls rules))
      (if (null? rls)
          (error "apply-syntax-rules-macro [R7RS §4.3.2]: no matching syntax-rules pattern for" input)
          (let* ((rule (car rls))
                 (pat (car rule))
                 (tmpl (cadr rule))
                 (match-res (match-macro-pattern-ell pat input literals ell)))
            (if (car match-res)
                (let* ((env (cdr match-res))
                       (pat-vars (extract-pattern-vars-ell pat literals ell))
                       (binders-to-rename (remove-duplicates (collect-template-binders tmpl pat-vars literals)))
                       (rename-map (map (lambda (s) (cons s (hygiene-gensym s))) binders-to-rename)))
                  (expand-template-ell tmpl env ell literals rename-map))
                (loop (cdr rls))))))))

;;; -----------------------------------------------------------------------
;;; 5. Macro Definition Parsing and Top-level Expansion Pass
;;; -----------------------------------------------------------------------

(define (macro-def? form)
  (and (pair? form)
       (eq? (car form) 'define-syntax)))

(define (%parse-syntax-rules-spec name sr-spec)
  (let* ((has-custom? (and (pair? (cdr sr-spec)) (symbol? (cadr sr-spec)) (pair? (cddr sr-spec))))
         (raw-ell (if has-custom? (cadr sr-spec) '...))
         (raw-lits (if has-custom? (caddr sr-spec) (cadr sr-spec)))
         (literals (if (list? raw-lits) raw-lits '()))
         (rules (if has-custom? (cdddr sr-spec) (cddr sr-spec)))
         (ell (if (memq raw-ell literals) #f raw-ell)))
    (list 'syntax-rules-macro name literals rules ell)))

(define (parse-syntax-rules-def form)
  ;; (define-syntax <name> (syntax-rules [<ellipsis>] (<literal> ...) (<pattern> <template>) ...))
  (if (and (pair? (cdr form))
           (symbol? (cadr form))
           (pair? (cddr form))
           (pair? (caddr form))
           (eq? (car (caddr form)) 'syntax-rules)
           (pair? (cdr (caddr form))))
      (%parse-syntax-rules-spec (cadr form) (caddr form))
      (error "parse-syntax-rules-def [R7RS §5.4]: invalid define-syntax syntax" form)))

(define (rename-symbol-in-tree tree old-sym new-sym)
  (cond
    ((null? tree) '())
    ((eq? tree old-sym) new-sym)
    ((pair? tree)
     (cons (rename-symbol-in-tree (car tree) old-sym new-sym)
           (rename-symbol-in-tree (cdr tree) old-sym new-sym)))
    ((vector? tree)
     (let* ((len (vector-length tree))
            (new-v (%make-vector len)))
       (let loop ((i 0))
         (if (< i len)
             (begin
               (vector-set! new-v i (rename-symbol-in-tree (vector-ref tree i) old-sym new-sym))
               (loop (+ i 1)))
             new-v))))
    (else tree)))

(define (apply-rename-map tree rename-map)
  (let loop ((cur rename-map) (res tree))
    (if (null? cur)
        res
        (let* ((entry (car cur))
               (old-sym (car entry))
               (new-sym (cdr entry)))
          (loop (cdr cur) (rename-symbol-in-tree res old-sym new-sym))))))

(define (parse-macro-binding b)
  ;; b is (<name> (syntax-rules [<ellipsis>] (<literal> ...) (<pattern> <template>) ...))
  (if (and (pair? b)
           (symbol? (car b))
           (pair? (cdr b))
           (pair? (cadr b))
           (eq? (car (cadr b)) 'syntax-rules)
           (pair? (cdr (cadr b))))
      (let ((desc (%parse-syntax-rules-spec (car b) (cadr b))))
        (cons (car b) desc))
      (error "syntax-error [R7RS §4.3.1]: invalid macro binding syntax" b)))

(define (expand-let-syntax-lex expr macro-table is-rec lex-env)
  (if (and (pair? (cdr expr))
           (list? (cadr expr))
           (pair? (cddr expr)))
      (let* ((raw-bindings (cadr expr))
             (body (cddr expr)))
        (if is-rec
            ;; letrec-syntax: transformers and body share the new-macro-table
            (let* ((local-entries (map parse-macro-binding raw-bindings))
                   (new-macro-table (append local-entries macro-table))
                   (exp-list (safe-macro-expand-body body new-macro-table lex-env)))
              (if (and (pair? exp-list) (null? (cdr exp-list)))
                  (car exp-list)
                  (cons 'begin exp-list)))
            ;; let-syntax: transformers are in outer scope, body is in new scope
            (let loop ((bs raw-bindings)
                       (local-entries '())
                       (extra-outer '())
                       (restore-map '()))
              (if (null? bs)
                  (let* ((new-macro-table (append local-entries (append extra-outer macro-table)))
                         (exp-list (safe-macro-expand-body body new-macro-table lex-env))
                         (expanded-body
                          (if (and (pair? exp-list) (null? (cdr exp-list)))
                              (car exp-list)
                              (cons 'begin exp-list))))
                    (apply-rename-map expanded-body restore-map))
                  (let* ((b (car bs))
                         (parsed (parse-macro-binding b))
                         (name (car parsed))
                         (macro-desc (cdr parsed))
                         (literals (macro-literals macro-desc))
                         (rules (macro-rules macro-desc))
                         (ell (macro-ellipsis macro-desc))
                         (outer-entry (assq name macro-table)))
                    (if outer-entry
                        ;; Outer macro exists: rename name in template to alias pointing to outer macro
                        (let* ((alias (hygiene-gensym name))
                               (renamed-rules
                                (map (lambda (r)
                                       (list (car r)
                                             (rename-symbol-in-tree (cadr r) name alias)))
                                     rules))
                               (new-desc (list 'syntax-rules-macro name literals renamed-rules ell)))
                          (loop (cdr bs)
                                (cons (cons name new-desc) local-entries)
                                (cons (cons alias (cdr outer-entry)) extra-outer)
                                restore-map))
                        ;; No outer macro: rename name in template to restore-alias so it is not re-expanded locally
                        (let* ((restore-alias (hygiene-gensym name))
                               (renamed-rules
                                (map (lambda (r)
                                       (list (car r)
                                             (rename-symbol-in-tree (cadr r) name restore-alias)))
                                     rules))
                               (new-desc (list 'syntax-rules-macro name literals renamed-rules ell)))
                          (loop (cdr bs)
                                (cons (cons name new-desc) local-entries)
                                extra-outer
                                (cons (cons restore-alias name) restore-map)))))))))
      (error "syntax-error [R7RS §4.3.1]: invalid let-syntax/letrec-syntax syntax" expr)))

(define (expand-let-syntax expr macro-table is-rec)
  (expand-let-syntax-lex expr macro-table is-rec '()))

(define (macro-expand-1 expr macro-table)
  (let* ((has-span? (or (ast-has-span? expr) (source-loc? expr)))
         (span (if has-span? (ast-source-span expr) #f))
         (clean-expr (if has-span? (ast-strip-span expr) expr)))
    (if (and (pair? clean-expr) (symbol? (car clean-expr)))
        (let ((entry (assq (car clean-expr) macro-table)))
          (if entry
              (let* ((macro-desc (cdr entry))
                     (expanded (apply-syntax-rules-macro macro-desc clean-expr)))
                (if span
                    (let ((new-span (make-source-span (span-file span)
                                                      (span-start-line span)
                                                      (span-start-col span)
                                                      (span-end-line span)
                                                      (span-end-col span)
                                                      span
                                                      (next-source-span-id!))))
                      (cons #t (ast-with-span expanded new-span)))
                    (cons #t expanded)))
              (cons #f expr)))
        (cons #f expr))))

(define (macro-expand-top-expr expr macro-table)
  (let ((res (macro-expand-1 expr macro-table)))
    (if (car res)
        (macro-expand-top-expr (cdr res) macro-table)
        (cdr res))))

(define (%mac-hygiene-sensitive-sym? sym)
  (if (memq sym '(if begin lambda let let* letrec letrec* set! quote quasiquote
                  cond case and or when unless do => else define define-syntax
                  let-syntax letrec-syntax define-values define-record-type))
      #t
      #f))

(define (%mac-collect-formals formals)
  (cond
    ((null? formals) '())
    ((symbol? formals) (list formals))
    ((pair? formals)
     (append (%mac-collect-formals (car formals))
             (%mac-collect-formals (cdr formals))))
    (else '())))

(define (%mac-rename-formals-tree formals rmap)
  (cond
    ((null? formals) '())
    ((symbol? formals)
     (let ((p (assq formals rmap)))
       (if p (cdr p) formals)))
    ((pair? formals)
     (cons (%mac-rename-formals-tree (car formals) rmap)
           (%mac-rename-formals-tree (cdr formals) rmap)))
    (else formals)))

(define (%mac-filter-rmap rmap vars)
  (let loop ((cur rmap) (acc '()))
    (cond
      ((null? cur) (reverse acc))
      ((memq (caar cur) vars) (loop (cdr cur) acc))
      (else (loop (cdr cur) (cons (car cur) acc))))))

(define (%mac-strip-macro-table macro-table vars)
  (if (null? vars)
      macro-table
      (let loop ((cur macro-table) (acc '()))
        (cond
          ((null? cur) (reverse acc))
          ((memq (caar cur) vars) (loop (cdr cur) acc))
          (else (loop (cdr cur) (cons (car cur) acc)))))))

(define (%mac-build-bind-rmap vars macro-table lex-env)
  (let loop ((vs vars) (acc '()))
    (if (null? vs)
        (reverse acc)
        (let ((v (car vs)))
          (if (or (%mac-hygiene-sensitive-sym? v)
                  (memq v lex-env)
                  (assq v macro-table))
              (loop (cdr vs) (cons (cons v (hygiene-gensym v)) acc))
              (loop (cdr vs) acc))))))

(define (%mac-extend-lex-env vars rmap lex-env)
  (let loop ((vs vars) (acc lex-env))
    (if (null? vs)
        acc
        (let* ((v (car vs))
               (p (assq v rmap))
               (acc1 (if (memq v acc) acc (cons v acc)))
               (acc2 (if (and p (not (memq (cdr p) acc1)))
                         (cons (cdr p) acc1)
                         acc1)))
          (loop (cdr vs) acc2)))))

(define (%mac-alpha-rename-qq datum rmap depth)
  (cond
    ((pair? datum)
     (let ((head (car datum)))
       (cond
         ((and (eq? head 'unquote) (pair? (cdr datum)) (null? (cddr datum)))
          (if (= depth 0)
              (list 'unquote (%mac-alpha-rename (cadr datum) rmap))
              (list 'unquote (%mac-alpha-rename-qq (cadr datum) rmap (- depth 1)))))
         ((and (pair? head) (eq? (car head) 'unquote-splicing) (pair? (cdr head)) (null? (cddr head)))
          (let ((nh (if (= depth 0)
                        (list 'unquote-splicing (%mac-alpha-rename (cadr head) rmap))
                        (list 'unquote-splicing (%mac-alpha-rename-qq (cadr head) rmap (- depth 1))))))
            (cons nh (%mac-alpha-rename-qq (cdr datum) rmap depth))))
         ((and (eq? head 'quasiquote) (pair? (cdr datum)) (null? (cddr datum)))
          (list 'quasiquote (%mac-alpha-rename-qq (cadr datum) rmap (+ depth 1))))
         (else
          (cons (%mac-alpha-rename-qq head rmap depth)
                (%mac-alpha-rename-qq (cdr datum) rmap depth))))))
    ((vector? datum)
     (list->vector (%mac-alpha-rename-qq (vector->list datum) rmap depth)))
    (else datum)))

(define (%mac-alpha-rename-syntax-rules expr rmap)
  (if (or (null? rmap) (not (pair? expr)) (not (pair? (cdr expr))))
      expr
      (let* ((has-custom? (and (symbol? (cadr expr)) (pair? (cddr expr))))
             (raw-ell (if has-custom? (cadr expr) '...))
             (lits (let ((ls (if has-custom? (caddr expr) (cadr expr))))
                     (if (list? ls) ls '())))
             (clauses (if has-custom? (cdddr expr) (cddr expr)))
             (ell (if (memq raw-ell lits) #f raw-ell))
             (new-clauses
              (map (lambda (cl)
                     (if (and (pair? cl) (pair? (cdr cl)))
                         (let* ((pat (car cl))
                                (tmpl (cadr cl))
                                (pvars (extract-pattern-vars-ell pat lits ell))
                                (excl (append pvars (if ell (cons ell lits) lits)))
                                (trmap (%mac-filter-rmap rmap excl)))
                           (list pat (%mac-alpha-rename tmpl trmap)))
                         cl))
                   clauses)))
        (if has-custom?
            (cons 'syntax-rules (cons raw-ell (cons lits new-clauses)))
            (cons 'syntax-rules (cons lits new-clauses))))))

(define (%mac-alpha-rename-list ls rmap)
  (let loop ((cur ls) (acc '()))
    (cond
      ((null? cur) (reverse acc))
      ((not (pair? cur)) (append (reverse acc) (%mac-alpha-rename cur rmap)))
      (else (loop (cdr cur) (cons (%mac-alpha-rename (car cur) rmap) acc))))))

(define (%mac-alpha-rename expr rmap)
  (cond
    ((null? rmap) expr)
    ((symbol? expr)
     (let ((p (assq expr rmap)))
       (if p (cdr p) expr)))
    ((not (pair? expr)) expr)
    (else
     (let ((head (car expr)))
       (cond
         ;; Bound operator (e.g. (let temp), (if y) when let/if are locally shadowed):
         ((and (symbol? head) (assq head rmap))
          (cons (cdr (assq head rmap))
                (%mac-alpha-rename-list (cdr expr) rmap)))
         ((eq? head 'quote)
          expr)
         ((and (eq? head 'quasiquote) (pair? (cdr expr)) (null? (cddr expr)))
          (list 'quasiquote (%mac-alpha-rename-qq (cadr expr) rmap 0)))
         ((and (eq? head 'case) (pair? (cdr expr)) (pair? (cddr expr)))
          (cons 'case
                (cons (%mac-alpha-rename (cadr expr) rmap)
                      (map (lambda (cl)
                             (if (pair? cl)
                                 (cons (car cl) (%mac-alpha-rename-list (cdr cl) rmap))
                                 cl))
                           (cddr expr)))))
         ((and (eq? head 'lambda) (pair? (cdr expr)))
          (let* ((formals (cadr expr))
                 (fvars (%mac-collect-formals formals))
                 (inner-rmap (%mac-filter-rmap rmap fvars)))
            (cons 'lambda
                  (cons formals (%mac-alpha-rename-list (cddr expr) inner-rmap)))))
         ((eq? head 'case-lambda)
          (cons 'case-lambda
                (map (lambda (cl)
                       (if (pair? cl)
                           (let ((inner-rmap (%mac-filter-rmap rmap (%mac-collect-formals (car cl)))))
                             (cons (car cl) (%mac-alpha-rename-list (cdr cl) inner-rmap)))
                           cl))
                     (cdr expr))))
         ((and (eq? head 'syntax-rules) (pair? (cdr expr)))
          (%mac-alpha-rename-syntax-rules expr rmap))
         ((and (eq? head 'define-syntax) (pair? (cdr expr)) (pair? (cddr expr)))
          (list 'define-syntax
                (cadr expr)
                (%mac-alpha-rename-syntax-rules (caddr expr) rmap)))
         ((and (memq head '(let-syntax letrec-syntax)) (pair? (cdr expr)) (list? (cadr expr)))
          (let* ((bs (cadr expr))
                 (mnames (map (lambda (b) (if (pair? b) (car b) b)) bs))
                 (body-rmap (%mac-filter-rmap rmap mnames))
                 (spec-rmap (if (eq? head 'letrec-syntax) body-rmap rmap))
                 (new-bs (map (lambda (b)
                                (if (and (pair? b) (pair? (cdr b)))
                                    (list (car b) (%mac-alpha-rename-syntax-rules (cadr b) spec-rmap))
                                    b))
                              bs)))
            (cons head (cons new-bs (%mac-alpha-rename-list (cddr expr) body-rmap)))))
         ((and (memq head '(let let* letrec letrec*)) (pair? (cdr expr)))
          (cond
            ((and (eq? head 'let) (symbol? (cadr expr)) (pair? (cddr expr)) (list? (caddr expr)))
             (let* ((loop-name (cadr expr))
                    (bs (caddr expr))
                    (bvars (map (lambda (b) (if (pair? b) (car b) b)) bs))
                    (inner-rmap (%mac-filter-rmap rmap (cons loop-name bvars)))
                    (new-bs (map (lambda (b)
                                   (if (pair? b)
                                       (cons (car b) (%mac-alpha-rename-list (cdr b) rmap))
                                       b))
                                 bs)))
               (cons 'let (cons loop-name (cons new-bs (%mac-alpha-rename-list (cdddr expr) inner-rmap))))))
            ((and (eq? head 'let) (list? (cadr expr)))
             (let* ((bs (cadr expr))
                    (bvars (map (lambda (b) (if (pair? b) (car b) b)) bs))
                    (inner-rmap (%mac-filter-rmap rmap bvars))
                    (new-bs (map (lambda (b)
                                   (if (pair? b)
                                       (cons (car b) (%mac-alpha-rename-list (cdr b) rmap))
                                       b))
                                 bs)))
               (cons 'let (cons new-bs (%mac-alpha-rename-list (cddr expr) inner-rmap)))))
            ((and (eq? head 'let*) (list? (cadr expr)))
             (let loop ((bs (cadr expr)) (cur-rmap rmap) (acc '()))
               (if (null? bs)
                   (cons 'let* (cons (reverse acc) (%mac-alpha-rename-list (cddr expr) cur-rmap)))
                   (let ((b (car bs)))
                     (if (pair? b)
                         (let ((nb (cons (car b) (%mac-alpha-rename-list (cdr b) cur-rmap))))
                           (loop (cdr bs) (%mac-filter-rmap cur-rmap (list (car b))) (cons nb acc)))
                         (loop (cdr bs) cur-rmap (cons b acc)))))))
            ((list? (cadr expr))
             (let* ((bs (cadr expr))
                    (bvars (map (lambda (b) (if (pair? b) (car b) b)) bs))
                    (inner-rmap (%mac-filter-rmap rmap bvars))
                    (new-bs (map (lambda (b)
                                   (if (pair? b)
                                       (cons (car b) (%mac-alpha-rename-list (cdr b) inner-rmap))
                                       b))
                                 bs)))
               (cons head (cons new-bs (%mac-alpha-rename-list (cddr expr) inner-rmap)))))
            (else
             (cons head (%mac-alpha-rename-list (cdr expr) rmap)))))
         (else
          (cons (%mac-alpha-rename head rmap)
                (%mac-alpha-rename-list (cdr expr) rmap))))))))

(define (%mac-contains-define-syntax? forms)
  (and (pair? forms)
       (or (and (pair? (car forms))
                (or (eq? (caar forms) 'define-syntax)
                    (and (eq? (caar forms) 'begin)
                         (%mac-contains-define-syntax? (cdar forms)))))
           (%mac-contains-define-syntax? (cdr forms)))))

(define (safe-macro-expand-body forms macro-table lex-env)
  (let loop ((cur forms) (cur-mt macro-table) (acc '()))
    (cond
      ((null? cur) (reverse acc))
      ((not (pair? cur))
       (append (reverse acc) (macro-expand-all-lex cur cur-mt lex-env)))
      (else
       (let ((head-exp (macro-expand-top-expr (car cur) cur-mt)))
         (cond
           ((and (pair? head-exp) (eq? (car head-exp) 'define-syntax))
            (let* ((macro-desc (parse-syntax-rules-def head-exp))
                   (name (macro-name macro-desc)))
              (loop (cdr cur) (cons (cons name macro-desc) cur-mt) acc)))
           ((and (pair? head-exp)
                 (eq? (car head-exp) 'begin)
                 (pair? (cdr head-exp))
                 (%mac-contains-define-syntax? (cdr head-exp)))
            (loop (append (cdr head-exp) (cdr cur)) cur-mt acc))
           (else
            (loop (cdr cur)
                  cur-mt
                  (cons (macro-expand-all-lex head-exp cur-mt lex-env) acc)))))))))

(define (safe-macro-expand-list-lex ls macro-table lex-env)
  (let loop ((cur ls) (acc (quote ())))
    (cond
      ((null? cur) (reverse acc))
      ((not (pair? cur)) (append (reverse acc) (macro-expand-all-lex cur macro-table lex-env)))
      (else
       (loop (cdr cur) (cons (macro-expand-all-lex (car cur) macro-table lex-env) acc))))))

(define (safe-macro-expand-list ls macro-table)
  (safe-macro-expand-list-lex ls macro-table '()))

;;; Expand case clauses: datum lists (and `else`) are preserved verbatim,
;;; only clause bodies are macro-expanded.
(define (safe-macro-expand-case-clauses-lex clauses macro-table lex-env)
  (let loop ((cur clauses) (acc (quote ())))
    (cond
      ((null? cur) (reverse acc))
      ((not (pair? cur)) (append (reverse acc) cur))
      ((pair? (car cur))
       (let ((clause (car cur)))
         (loop (cdr cur)
               (cons (cons (car clause)
                           (safe-macro-expand-list-lex (cdr clause) macro-table lex-env))
                     acc))))
      (else
       (loop (cdr cur) (cons (car cur) acc))))))

(define (safe-macro-expand-case-clauses clauses macro-table)
  (safe-macro-expand-case-clauses-lex clauses macro-table '()))

(define (safe-macro-expand-bindings-lex bs macro-table lex-env)
  (let loop ((cur bs) (acc (quote ())))
    (cond
      ((null? cur) (reverse acc))
      ((not (pair? cur)) (append (reverse acc) cur))
      ((pair? (car cur))
       (let* ((b (car cur))
              (var (car b))
              (val-exprs (safe-macro-expand-list-lex (cdr b) macro-table lex-env)))
         (loop (cdr cur) (cons (cons var val-exprs) acc))))
      (else
       (loop (cdr cur) (cons (car cur) acc))))))

(define (safe-macro-expand-bindings bs macro-table)
  (safe-macro-expand-bindings-lex bs macro-table '()))

(define (%macro-expand-quasiquote-datum-lex datum macro-table depth lex-env)
  (cond
    ((pair? datum)
     (let ((head (car datum)))
       (cond
         ((and (eq? head (quote unquote)) (pair? (cdr datum)) (null? (cddr datum)))
          (if (= depth 0)
              (list (quote unquote) (macro-expand-all-lex (cadr datum) macro-table lex-env))
              (list (quote unquote) (%macro-expand-quasiquote-datum-lex (cadr datum) macro-table (- depth 1) lex-env))))
         ((and (pair? head) (eq? (car head) (quote unquote-splicing)) (pair? (cdr head)) (null? (cddr head)))
          (let ((new-head
                 (if (= depth 0)
                     (list (quote unquote-splicing) (macro-expand-all-lex (cadr head) macro-table lex-env))
                     (list (quote unquote-splicing) (%macro-expand-quasiquote-datum-lex (cadr head) macro-table (- depth 1) lex-env)))))
            (cons new-head (%macro-expand-quasiquote-datum-lex (cdr datum) macro-table depth lex-env))))
         ((and (eq? head (quote quasiquote)) (pair? (cdr datum)) (null? (cddr datum)))
          (list (quote quasiquote) (%macro-expand-quasiquote-datum-lex (cadr datum) macro-table (+ depth 1) lex-env)))
         (else
          (cons (%macro-expand-quasiquote-datum-lex head macro-table depth lex-env)
                (%macro-expand-quasiquote-datum-lex (cdr datum) macro-table depth lex-env))))))
    ((vector? datum)
     (let* ((elems (vector->list datum))
            (new-elems (%macro-expand-quasiquote-datum-lex elems macro-table depth lex-env))
            (n (length new-elems))
            (v (%make-vector n)))
       (let loop ((xs new-elems) (i 0))
         (if (null? xs)
             v
             (begin
               (vector-set! v i (car xs))
               (loop (cdr xs) (+ i 1)))))))
    (else datum)))

(define (%macro-expand-quasiquote-datum datum macro-table depth)
  (%macro-expand-quasiquote-datum-lex datum macro-table depth '()))

(define (macro-expand-all-lex expr macro-table lex-env)
  (let ((expanded (macro-expand-top-expr expr macro-table)))
    (cond
      ((not (pair? expanded))
       (if (vector? expanded)
           (cons (quote vector)
                 (map (lambda (x)
                        (cond
                          ((or (symbol? x) (pair? x) (null? x))
                           (list (quote quote) x))
                          ((vector? x)
                           (macro-expand-all-lex x macro-table lex-env))
                          (else x)))
                      (vector->list expanded)))
           expanded))
      ((eq? (car expanded) (quote quote))
       expanded)
      ((or (eq? (car expanded) (quote syntax-rules))
           (eq? (car expanded) (quote define-syntax)))
       expanded)
      ((and (eq? (car expanded) (quote quasiquote)) (pair? (cdr expanded)) (null? (cddr expanded)))
       (list (quote quasiquote)
             (%macro-expand-quasiquote-datum-lex (cadr expanded) macro-table 0 lex-env)))
      ((eq? (car expanded) (quote %proof-seal))
       (if (and (pair? (cdr expanded)) (pair? (cddr expanded)) (pair? (cdddr expanded)))
           (list (quote %proof-seal) (cadr expanded) (caddr expanded)
                 (macro-expand-all-lex (cadddr expanded) macro-table lex-env))
           expanded))
      ((eq? (car expanded) (quote syntax-error))
       (let ((msg (if (and (pair? (cdr expanded)) (string? (cadr expanded)))
                      (cadr expanded)
                      "invalid syntax"))
             (irritants (if (and (pair? (cdr expanded)) (string? (cadr expanded)))
                            (cddr expanded)
                            (cdr expanded))))
         (error (string-append "syntax-error [R7RS §4.3.1]: " msg) irritants)))
      ((eq? (car expanded) (quote case))
       (if (and (pair? (cdr expanded)) (pair? (cddr expanded)))
           (cons (quote case)
                 (cons (macro-expand-all-lex (cadr expanded) macro-table lex-env)
                       (safe-macro-expand-case-clauses-lex (cddr expanded) macro-table lex-env)))
           expanded))
      ((eq? (car expanded) (quote case-lambda))
       (cons (quote case-lambda)
             (map (lambda (clause)
                    (if (pair? clause)
                        (let* ((formals (car clause))
                               (fvars (%mac-collect-formals formals))
                               (rmap (%mac-build-bind-rmap fvars macro-table lex-env))
                               (new-formals (if (null? rmap) formals (%mac-rename-formals-tree formals rmap)))
                               (body-mt (%mac-strip-macro-table macro-table fvars))
                               (body-lex (%mac-extend-lex-env fvars rmap lex-env))
                               (renamed-body (if (null? rmap) (cdr clause) (%mac-alpha-rename-list (cdr clause) rmap))))
                          (cons new-formals
                                (safe-macro-expand-body renamed-body body-mt body-lex)))
                        clause))
                  (cdr expanded))))
      ((eq? (car expanded) (quote lambda))
       (if (and (pair? (cdr expanded)) (pair? (cddr expanded)))
           (let* ((formals (cadr expanded))
                  (fvars (%mac-collect-formals formals))
                  (rmap (%mac-build-bind-rmap fvars macro-table lex-env))
                  (new-formals (if (null? rmap) formals (%mac-rename-formals-tree formals rmap)))
                  (body-mt (%mac-strip-macro-table macro-table fvars))
                  (body-lex (%mac-extend-lex-env fvars rmap lex-env))
                  (renamed-body (if (null? rmap) (cddr expanded) (%mac-alpha-rename-list (cddr expanded) rmap))))
             (cons (quote lambda)
                   (cons new-formals
                         (safe-macro-expand-body renamed-body body-mt body-lex))))
           expanded))
      ((eq? (car expanded) (quote define))
       (if (and (pair? (cdr expanded)) (pair? (cddr expanded)))
           (cond
             ((vector? (cadr expanded))
              (quote #t))
             ((pair? (cadr expanded))
              (let* ((sig (cadr expanded))
                     (fn-name (car sig))
                     (formals (cdr sig))
                     (fvars (%mac-collect-formals formals))
                     (base-lex (if (memq fn-name lex-env) lex-env (cons fn-name lex-env)))
                     (rmap (%mac-build-bind-rmap fvars macro-table base-lex))
                     (new-formals (if (null? rmap) formals (%mac-rename-formals-tree formals rmap)))
                     (body-mt (%mac-strip-macro-table macro-table (cons fn-name fvars)))
                     (body-lex (%mac-extend-lex-env fvars rmap base-lex))
                     (renamed-body (if (null? rmap) (cddr expanded) (%mac-alpha-rename-list (cddr expanded) rmap))))
                (cons (quote define)
                      (cons (cons fn-name new-formals)
                            (safe-macro-expand-body renamed-body body-mt body-lex)))))
             (else
              (cons (quote define)
                    (cons (cadr expanded)
                          (safe-macro-expand-list-lex (cddr expanded) macro-table lex-env)))))
           expanded))
      ((eq? (car expanded) (quote define-record-type))
       expanded)
      ((eq? (car expanded) (quote let-syntax))
       (expand-let-syntax-lex expanded macro-table #f lex-env))
      ((eq? (car expanded) (quote letrec-syntax))
       (expand-let-syntax-lex expanded macro-table #t lex-env))
      ((eq? (car expanded) (quote cond-expand))
       (macro-expand-all-lex (desugar-cond-expand (cdr expanded)) macro-table lex-env))
      ((or (eq? (car expanded) (quote let))
           (eq? (car expanded) (quote let*))
           (eq? (car expanded) (quote letrec))
           (eq? (car expanded) (quote letrec*)))
       (cond
         ;; Named let: (let name ((v init) ...) body ...)
         ((and (eq? (car expanded) (quote let))
               (pair? (cdr expanded))
               (symbol? (cadr expanded))
               (pair? (cddr expanded))
               (list? (caddr expanded))
               (pair? (cdddr expanded)))
          (let* ((loop-name (cadr expanded))
                 (raw-bs (caddr expanded))
                 (exp-bs (safe-macro-expand-bindings-lex raw-bs macro-table lex-env))
                 (bvars (map (lambda (b) (if (pair? b) (car b) b)) exp-bs))
                 (all-vars (cons loop-name bvars))
                 (rmap (%mac-build-bind-rmap all-vars macro-table lex-env))
                 (new-loop (let ((p (assq loop-name rmap))) (if p (cdr p) loop-name)))
                 (new-bs (if (null? rmap)
                             exp-bs
                             (map (lambda (b)
                                    (if (pair? b)
                                        (let ((p (assq (car b) rmap)))
                                          (cons (if p (cdr p) (car b)) (cdr b)))
                                        b))
                                  exp-bs)))
                 (body-mt (%mac-strip-macro-table macro-table all-vars))
                 (body-lex (%mac-extend-lex-env all-vars rmap lex-env))
                 (renamed-body (if (null? rmap) (cdddr expanded) (%mac-alpha-rename-list (cdddr expanded) rmap))))
            (cons (quote let)
                  (cons new-loop
                        (cons new-bs
                              (safe-macro-expand-body renamed-body body-mt body-lex))))))
         ;; Standard let: (let ((v init) ...) body ...)
         ((and (eq? (car expanded) (quote let))
               (pair? (cdr expanded))
               (list? (cadr expanded))
               (pair? (cddr expanded)))
          (let* ((exp-bs (safe-macro-expand-bindings-lex (cadr expanded) macro-table lex-env))
                 (bvars (map (lambda (b) (if (pair? b) (car b) b)) exp-bs))
                 (rmap (%mac-build-bind-rmap bvars macro-table lex-env))
                 (new-bs (if (null? rmap)
                             exp-bs
                             (map (lambda (b)
                                    (if (pair? b)
                                        (let ((p (assq (car b) rmap)))
                                          (cons (if p (cdr p) (car b)) (cdr b)))
                                        b))
                                  exp-bs)))
                 (body-mt (%mac-strip-macro-table macro-table bvars))
                 (body-lex (%mac-extend-lex-env bvars rmap lex-env))
                 (renamed-body (if (null? rmap) (cddr expanded) (%mac-alpha-rename-list (cddr expanded) rmap))))
            (cons (quote let)
                  (cons new-bs
                        (safe-macro-expand-body renamed-body body-mt body-lex)))))
         ;; Sequential let*: (let* ((v init) ...) body ...)
         ((and (eq? (car expanded) (quote let*))
               (pair? (cdr expanded))
               (list? (cadr expanded))
               (pair? (cddr expanded)))
          (let loop ((bs (cadr expanded))
                     (cur-mt macro-table)
                     (cur-lex lex-env)
                     (cur-rmap '())
                     (acc '()))
            (if (null? bs)
                (let ((renamed-body (if (null? cur-rmap) (cddr expanded) (%mac-alpha-rename-list (cddr expanded) cur-rmap))))
                  (cons (quote let*)
                        (cons (reverse acc)
                              (safe-macro-expand-body renamed-body cur-mt cur-lex))))
                (let ((b (car bs)))
                  (if (pair? b)
                      (let* ((v (car b))
                             (renamed-inits (if (null? cur-rmap) (cdr b) (%mac-alpha-rename-list (cdr b) cur-rmap)))
                             (exp-inits (safe-macro-expand-list-lex renamed-inits cur-mt cur-lex))
                             (v-rmap (%mac-build-bind-rmap (list v) cur-mt cur-lex))
                             (v-new (if (null? v-rmap) v (cdar v-rmap)))
                             (next-rmap (let ((stripped (%mac-filter-rmap cur-rmap (list v))))
                                          (if (null? v-rmap) stripped (cons (car v-rmap) stripped))))
                             (next-mt (%mac-strip-macro-table cur-mt (list v)))
                             (next-lex (%mac-extend-lex-env (list v) v-rmap cur-lex)))
                        (loop (cdr bs) next-mt next-lex next-rmap (cons (cons v-new exp-inits) acc)))
                      (loop (cdr bs) cur-mt cur-lex cur-rmap (cons b acc)))))))
         ;; Recursive letrec / letrec*:
         ((and (pair? (cdr expanded)) (list? (cadr expanded)) (pair? (cddr expanded)))
          (let* ((bs (cadr expanded))
                 (bvars (map (lambda (b) (if (pair? b) (car b) b)) bs))
                 (rmap (%mac-build-bind-rmap bvars macro-table lex-env))
                 (body-mt (%mac-strip-macro-table macro-table bvars))
                 (body-lex (%mac-extend-lex-env bvars rmap lex-env))
                 (new-bs (map (lambda (b)
                                (if (pair? b)
                                    (let* ((p (assq (car b) rmap))
                                           (nv (if p (cdr p) (car b)))
                                           (ri (if (null? rmap) (cdr b) (%mac-alpha-rename-list (cdr b) rmap))))
                                      (cons nv (safe-macro-expand-list-lex ri body-mt body-lex)))
                                    b))
                              bs))
                 (renamed-body (if (null? rmap) (cddr expanded) (%mac-alpha-rename-list (cddr expanded) rmap))))
            (cons (car expanded)
                  (cons new-bs
                        (safe-macro-expand-body renamed-body body-mt body-lex)))))
         (else expanded)))
      (else
       (safe-macro-expand-list-lex expanded macro-table lex-env)))))

(define (macro-expand-all expr macro-table)
  (macro-expand-all-lex expr macro-table '()))


(define (expand-macros-in-forms-with-env forms init-macro-table)
  (let loop ((fs forms) (macro-table (if (pair? init-macro-table) init-macro-table '())) (res '()))
    (if (null? fs)
        (cons (reverse res) macro-table)
        (let ((f (car fs)))
          (cond
            ((ast-has-span? f)
             (let* ((span (ast-source-span f))
                    (inner (ast-strip-span f)))
               (if (macro-def? inner)
                   (let* ((macro-desc (parse-syntax-rules-def inner))
                          (name (macro-name macro-desc)))
                     (loop (cdr fs) (cons (cons name macro-desc) macro-table) res))
                   (let ((exp-f (macro-expand-all inner macro-table)))
                     (loop (cdr fs) macro-table (cons (ast-with-span exp-f span) res))))))
            ((source-loc? f)
             (let* ((file (source-loc-file f))
                    (line (source-loc-line f))
                    (col (source-loc-col f))
                    (inner (source-loc-form f)))
               (if (macro-def? inner)
                   (let* ((macro-desc (parse-syntax-rules-def inner))
                          (name (macro-name macro-desc)))
                     (loop (cdr fs) (cons (cons name macro-desc) macro-table) res))
                   (let ((exp-f (macro-expand-all inner macro-table)))
                     (loop (cdr fs) macro-table (cons (list '%source-loc file line col exp-f) res))))))
            ((macro-def? f)
             (let* ((macro-desc (parse-syntax-rules-def f))
                    (name (macro-name macro-desc)))
               (loop (cdr fs) (cons (cons name macro-desc) macro-table) res)))
            (else
             (let ((exp-f (macro-expand-all f macro-table)))
               (loop (cdr fs) macro-table (cons exp-f res)))))))))

(define (expand-macros-in-forms forms)
  (car (expand-macros-in-forms-with-env forms '())))

