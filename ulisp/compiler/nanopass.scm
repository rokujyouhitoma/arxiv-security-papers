;;; =======================================================================
;;; ULisp Compiler: Nanopass Framework Core DSL (define-language / define-pass)
;;; Conforms to DSN-33 Architecture Specification & Keep & Dybvig (2013)
;;; =======================================================================

;;; Helper to parse header of define-pass
;;; (define-pass pass-name : L_in (ir extra_in ...) -> L_out (extra_out ...) body ...)
;;; or (define-pass pass-name : L_in (ir extra_in ...) -> * (extra_out ...) body ...)
;;; or (define-pass pass-name (ir extra_in ...) body ...)
;;; Also supports declarative analysis contracts (:requires ...), (:preserves ...), (:invalidates ...).
(define (nanopass-analysis-contract-clause? c)
  (and (pair? c)
       (memq (car c) '(:requires requires :preserves preserves :invalidates invalidates))))

(define (nanopass-analysis-contract-keyword? x)
  (and (symbol? x)
       (memq x '(:requires :preserves :invalidates))))

(define (nanopass-extract-analysis-contracts clauses)
  (let loop ((rem clauses)
             (clean-rev '())
             (has-contract? #f)
             (reqs '())
             (pres #f)
             (invs '()))
    (if (null? rem)
        (list (reverse clean-rev) has-contract? reqs pres invs)
        (let ((c (car rem)))
          (cond
            ((nanopass-analysis-contract-clause? c)
             (let ((tag (car c))
                   (vals (normalize-analysis-spec-list (cdr c))))
               (cond
                 ((memq tag '(:requires requires))
                  (loop (cdr rem) clean-rev #t (append reqs vals) pres invs))
                 ((memq tag '(:preserves preserves))
                  (let ((cur-pres (if pres pres '())))
                    (loop (cdr rem) clean-rev #t reqs (append cur-pres vals) invs)))
                 (else
                  (loop (cdr rem) clean-rev #t reqs pres (append invs vals))))))
            ((and (nanopass-analysis-contract-keyword? c) (pair? (cdr rem)))
             (let ((vals (normalize-analysis-spec-list (cadr rem))))
               (cond
                 ((eq? c ':requires)
                  (loop (cddr rem) clean-rev #t (append reqs vals) pres invs))
                 ((eq? c ':preserves)
                  (let ((cur-pres (if pres pres '())))
                    (loop (cddr rem) clean-rev #t reqs (append cur-pres vals) invs)))
                 (else
                  (loop (cddr rem) clean-rev #t reqs pres (append invs vals))))))
            (else
             (loop (cdr rem) (cons c clean-rev) has-contract? reqs pres invs)))))))

(define (nanopass-split-leading-contracts forms)
  (let loop ((rem forms) (c-rev '()))
    (cond
      ((null? rem) (cons (reverse c-rev) '()))
      ((nanopass-analysis-contract-clause? (car rem))
       (loop (cdr rem) (cons (car rem) c-rev)))
      ((and (nanopass-analysis-contract-keyword? (car rem)) (pair? (cdr rem)))
       (loop (cddr rem) (cons (list (car rem) (cadr rem)) c-rev)))
      (else (cons (reverse c-rev) rem)))))

(define (nanopass-parse-pass-header form)
  (let* ((name (cadr form))
         (rest (cddr form))
         (split (nanopass-split-leading-contracts rest))
         (leading-contracts (car split))
         (rest-after (cdr split)))
    (cond
      ((and (pair? rest-after) (eq? (car rest-after) ':))
       (let* ((l-in (cadr rest-after))
              (in-args (caddr rest-after))
              (in-arg-list (if (pair? in-args) in-args (list in-args)))
              (after-arrow (cddddr rest-after))
              (l-out (car after-arrow))
              (has-extra-out? (and (pair? (cdr after-arrow)) (list? (cadr after-arrow))))
              (extra-out (if has-extra-out? (cadr after-arrow) '()))
              (clauses (if has-extra-out? (cddr after-arrow) (cdr after-arrow))))
         (list name l-in in-arg-list l-out extra-out (append leading-contracts clauses))))
      ((and (pair? rest-after)
            (pair? (car rest-after))
            (not (nanopass-analysis-contract-clause? (car rest-after)))
            (not (memq (caar rest-after)
                       '(definitions entry fuse-rules fuse-tree-rules fuse-post-rules fuse-window-rules
                         Expr Stmt Program TopLevel Instruction InstructionList))))
       (let* ((in-args (car rest-after))
              (in-arg-list (if (pair? in-args) in-args (list in-args)))
              (clauses (cdr rest-after)))
         (list name 'L_src in-arg-list 'L_core '() (append leading-contracts clauses))))
      (else
       (list name 'L_src '(ir) 'L_core '() (append leading-contracts rest-after))))))

;;; Linearize pattern to handle duplicate variables (e.g. ((%mov ,r ,r) . ,rest))
(define (nanopass-linearize-pattern pat)
  (letrec ((walk
            (lambda (p seen extra-guards)
              (cond
                ((pair? p)
                 (if (eq? (car p) 'unquote)
                     (let ((sub (cadr p)))
                       (cond
                         ((symbol? sub)
                          (if (memq sub seen)
                              (let ((fresh (unique-symbol (string-append (symbol->raw-name sub) "_dup_"))))
                                (list (list 'unquote fresh)
                                      seen
                                      (cons (list 'equal? sub fresh) extra-guards)))
                              (list p (cons sub seen) extra-guards)))
                         (else (list p seen extra-guards))))
                     (let* ((car-res (walk (car p) seen extra-guards))
                            (new-car (car car-res))
                            (seen-car (cadr car-res))
                            (guards-car (caddr car-res))
                            (cdr-res (walk (cdr p) seen-car guards-car))
                            (new-cdr (car cdr-res))
                            (seen-cdr (cadr cdr-res))
                            (guards-cdr (caddr cdr-res)))
                       (list (cons new-car new-cdr) seen-cdr guards-cdr))))
                (else
                 (list p seen extra-guards))))))
    (let ((res (walk pat '() '())))
      (list (car res) (reverse (caddr res))))))

;;; Expand a single rule in a nonterminal transformer
(define (nanopass-expand-rule rule nt-name rule-name)
  (let* ((orig-pat (car rule))
         (rest (cdr rule))
         (has-guard? (and (pair? rest)
                          (pair? (car rest))
                          (eq? (car (car rest)) 'guard)))
         (orig-guard (if has-guard? (cadr (car rest)) #t))
         (raw-body (if has-guard?
                       (if (null? (cddr rest)) (cadr rest) (cons 'begin (cdr rest)))
                       (if (null? (cdr rest)) (car rest) (cons 'begin rest))))
         (lin (nanopass-linearize-pattern orig-pat))
         (pat (car lin))
         (extra-guards (cadr lin))
         (guard-expr
          (if (null? extra-guards)
              orig-guard
              (if (eq? orig-guard #t)
                  (if (= (length extra-guards) 1)
                      (car extra-guards)
                      (cons 'and extra-guards))
                  (cons 'and (append extra-guards (list orig-guard))))))
         (vars (nanopass-extract-pattern-vars pat))
         (body-expr (nanopass-expand-template raw-body vars)))
    (if rule-name
        (list pat vars guard-expr body-expr rule-name)
        (list pat vars guard-expr body-expr))))

;;; Bind matched pattern variables from list `m-var` without allocating a closure
(define (nanopass-var-ref-expr m-var idx)
  (cond
    ((= idx 0) (list 'car m-var))
    ((= idx 1) (list 'cadr m-var))
    ((= idx 2) (list 'caddr m-var))
    ((= idx 3) (list 'cadddr m-var))
    (else (list 'list-ref m-var idx))))

(define (nanopass-bind-matched-vars vars m-var body-expr)
  (if (null? vars)
      body-expr
      (list 'let
            (let loop ((vs vars) (i 0) (acc '()))
              (if (null? vs)
                  (reverse acc)
                  (loop (cdr vs) (+ i 1)
                        (cons (list (car vs) (nanopass-var-ref-expr m-var i)) acc))))
            body-expr)))

;;; Build cascaded if-expression for nonterminal transformer rules
(define (nanopass-rule-head-symbol pat)
  (cond
    ((not (pair? pat)) #f)
    ((eq? (car pat) 'unquote) #f)
    ((eq? (car pat) '_) #f)
    ((eq? (car pat) '...) #f)
    ((symbol? (car pat)) (car pat))
    (else #f)))

;;; Check if pattern can potentially match a pair
(define (nanopass-rule-can-match-pair? pat)
  (or (pair? pat) (eq? pat '_)))

;;; Check if pattern can potentially match an atom
(define (nanopass-rule-can-match-atom? pat)
  (or (not (pair? pat)) (eq? (car pat) 'unquote)))

;;; Append a rule into the appropriate tag bucket preserving tag & rule order
(define (nanopass-add-rule-to-bucket tag rule buckets)
  (let loop ((rem buckets) (acc '()))
    (cond
      ((null? rem)
       (append buckets (list (list tag rule))))
      ((eq? (caar rem) tag)
       (append (reverse acc)
               (cons (append (car rem) (list rule))
                     (cdr rem))))
      (else
       (loop (cdr rem) (cons (car rem) acc))))))

;;; Partition a list of expanded rules into:
;;; (list buckets pair-fallbacks atom-rules)
;;; where buckets is ((tag r1 r2 ...) ...)
(define (nanopass-partition-rules rules)
  (let loop ((rem rules)
             (buckets '())
             (pair-fallbacks '())
             (atom-rules '()))
    (if (null? rem)
        (list buckets (reverse pair-fallbacks) (reverse atom-rules))
        (let* ((r (car rem))
               (pat (car r))
               (tag (nanopass-rule-head-symbol pat)))
          (if tag
              (loop (cdr rem)
                    (nanopass-add-rule-to-bucket tag r buckets)
                    pair-fallbacks
                    atom-rules)
              (loop (cdr rem)
                    buckets
                    (if (nanopass-rule-can-match-pair? pat)
                        (cons r pair-fallbacks)
                        pair-fallbacks)
                    (if (nanopass-rule-can-match-atom? pat)
                        (cons r atom-rules)
                        atom-rules)))))))

;;; Compile a single expanded rule into an if-check with fallback.
;;; When loop-var and fuel-var are non-#f, performs Local Re-dispatch on rewritten nodes (DSN-33-01 T3.2).
(define (nanopass-unquote-var? pat)
  (and (pair? pat)
       (eq? (car pat) 'unquote)
       (pair? (cdr pat))
       (symbol? (cadr pat))
       (null? (cddr pat))))

(define (nanopass-direct-matchable-pattern? pat)
  (cond
    ((eq? pat '_) #t)
    ((symbol? pat) (not (eq? pat '...)))
    ((null? pat) #t)
    ((pair? pat)
     (cond
       ((eq? (car pat) 'unquote)
        (nanopass-unquote-var? pat))
       ((eq? (car pat) 'unquote-splicing) #f)
       ((and (pair? (cdr pat)) (eq? (cadr pat) '...)) #f)
       (else
        (and (nanopass-direct-matchable-pattern? (car pat))
             (nanopass-direct-matchable-pattern? (cdr pat))))))
    (else #t)))

(define (nanopass-compile-direct-pattern pat target-expr success-thunk)
  (let ((root-var (unique-symbol "__dpr_")))
    (letrec ((emit
              (lambda (p cur bound k)
                (cond
                  ((eq? p '_)
                   (k bound))
                  ((nanopass-unquote-var? p)
                   (let ((v (cadr p)))
                     (if (memq v bound)
                         (list 'if (list (string->symbol "equal?") cur v)
                               (k bound)
                               #f)
                         (list 'let (list (list v cur))
                               (k (cons v bound))))))
                  ((symbol? p)
                   (list 'if (list 'eq? cur (list 'quote p))
                         (k bound)
                         #f))
                  ((null? p)
                   (list 'if (list 'null? cur)
                         (k bound)
                         #f))
                  ((not (pair? p))
                   (list 'if (list (string->symbol "equal?") cur (list 'quote p))
                         (k bound)
                         #f))
                  (else
                   (let ((a-var (unique-symbol "__dpa_"))
                         (d-var (unique-symbol "__dpd_")))
                     (list 'if (list 'pair? cur)
                           (list 'let (list (list a-var (list 'car cur))
                                            (list d-var (list 'cdr cur)))
                                 (emit (car p) a-var bound
                                       (lambda (bound2)
                                         (emit (cdr p) d-var bound2 k))))
                           #f)))))))
      (list 'let (list (list root-var target-expr))
            (emit pat root-var '() (lambda (_bound) (success-thunk)))))))

(define (nanopass-compile-single-rule-cascade r ir-var nt-name fallback-expr loop-var fuel-var)
  (let* ((pat (car r))
         (vars (cadr r))
         (guard-expr (caddr r))
         (body-expr (cadddr r))
         (rule-name (if (pair? (cddddr r)) (car (cddddr r)) #f))
         (m-var (unique-symbol "__m_"))
         (direct? (nanopass-direct-matchable-pattern? pat))
         (body-with-firing
          (if rule-name
              (let ((res-val (unique-symbol "__rres_")))
                (list 'let (list (list res-val body-expr))
                      (list (string->symbol "record-picopass-firing!")
                            (list 'quote rule-name)
                            ir-var
                            res-val)
                      res-val))
              body-expr))
         (wrap-loop-result
          (lambda (val-expr)
            (if (and loop-var fuel-var)
                (let ((res-var (unique-symbol "__rw_")))
                  (list 'let (list (list res-var val-expr))
                        (list 'if (list 'or
                                        (list 'eq? res-var ir-var)
                                        (list (string->symbol "equal?") res-var ir-var))
                              res-var
                              (list loop-var res-var (list '- fuel-var 1)))))
                val-expr)))
         (cascade-core
          (cond
            (direct?
             (let* ((c-var (unique-symbol "__dc_"))
                    (match-expr
                     (nanopass-compile-direct-pattern
                      pat ir-var
                      (lambda ()
                        (if (eq? guard-expr #t)
                            (list 'cons #t body-with-firing)
                            (list 'if guard-expr
                                  (list 'cons #t body-with-firing)
                                  #f))))))
               (list 'let (list (list c-var match-expr))
                     (list 'if c-var
                           (wrap-loop-result (list 'cdr c-var))
                           fallback-expr))))
            ((eq? guard-expr #t)
             (list 'let (list (list m-var
                                    (list (string->symbol "nanopass-match-clause")
                                          (list 'quote pat)
                                          ir-var
                                          (list 'quote vars)
                                          nt-name)))
                   (list 'if m-var
                         (nanopass-bind-matched-vars vars m-var (wrap-loop-result body-with-firing))
                         fallback-expr)))
            (else
             (let ((c-var (unique-symbol "__c_")))
               (list 'let (list (list c-var
                                      (list 'let (list (list m-var
                                                             (list (string->symbol "nanopass-match-clause")
                                                                   (list 'quote pat)
                                                                   ir-var
                                                                   (list 'quote vars)
                                                                   nt-name)))
                                            (list 'if m-var
                                                  (nanopass-bind-matched-vars
                                                   vars m-var
                                                   (list 'if guard-expr
                                                         (list 'cons #t body-with-firing)
                                                         #f))
                                                  #f))))
                     (list 'if c-var
                           (wrap-loop-result (list 'cdr c-var))
                           fallback-expr)))))))
    (if rule-name
        (list 'if (list (string->symbol "picopass-enabled?") (list 'quote rule-name))
              cascade-core
              fallback-expr)
        cascade-core)))

;;; Compile a list of expanded rules sequentially with fallback-expr at the tail
(define (nanopass-compile-rule-list rs ir-var nt-name fallback-expr loop-var fuel-var)
  (let loop ((rem rs))
    (if (null? rem)
        fallback-expr
        (nanopass-compile-single-rule-cascade (car rem) ir-var nt-name (loop (cdr rem)) loop-var fuel-var))))

;;; Make catamorphism recursive call
(define (nanopass-make-catamorphism-call l-in l-out nt-name ir-var in-arg-list extra-out)
  (let ((extra-in (cdr in-arg-list)))
    (if (null? extra-in)
        (list (string->symbol "nanopass-catamorphism-step")
              (list 'quote l-in)
              (list 'quote l-out)
              (list 'quote nt-name)
              ir-var
              nt-name
              ''()
              (list 'quote extra-out))
        (list (string->symbol "nanopass-catamorphism-step")
              (list 'quote l-in)
              (list 'quote l-out)
              (list 'quote nt-name)
              ir-var
              nt-name
              (cons 'list extra-in)
              (list 'quote extra-out)))))

;;; Parse optional :order keyword from fuse-rules specification list.
;;; Returns (cons order-sym clean-specs) where order-sym is 'pre or 'post.
(define (nanopass-parse-fuse-rules-specs specs)
  (let ((flat (if (and (= (length specs) 1) (list? (car specs)))
                  (car specs)
                  specs)))
    (if (and (pair? flat)
             (pair? (cdr flat))
             (memq (car flat) '(:order order)))
        (let ((ord (cadr flat))
              (rest (cddr flat)))
          (if (or (eq? ord 'post) (eq? ord ':post) (equal? ord ''post))
              (cons 'post rest)
              (cons 'pre rest)))
        (cons 'pre flat))))

;;; Extract expanded clauses from a list of rule names or descriptors
(define (nanopass-extract-fused-clauses specs nt-name)
  (let ((flat-specs (cdr (nanopass-parse-fuse-rules-specs specs))))
    (let loop ((rem flat-specs) (acc '()))
      (if (null? rem)
          (reverse acc)
          (let* ((spec (car rem))
                 (desc (nanopass-lookup-rule spec))
                 (r-name (if desc (rule-name desc) (if (symbol? spec) spec #f)))
                 (clauses (if desc (rule-clauses desc) '())))
            (let ((tagged-clauses
                   (map (lambda (c)
                          (if (and r-name (null? (cddddr c)))
                              (append c (list r-name))
                              c))
                        clauses)))
              (loop (cdr rem) (append (reverse tagged-clauses) acc))))))))

;;; Extract head opcode from a window pattern, e.g. ((%mov ...) . ,rest) -> '%mov
(define (nanopass-window-rule-head-symbol pat)
  (cond
    ((not (pair? pat)) #f)
    ((pair? (car pat))
     (let ((first-inst (car pat)))
       (cond
         ((not (pair? first-inst)) #f)
         ((eq? (car first-inst) 'unquote) #f)
         ((eq? (car first-inst) '_) #f)
         ((symbol? (car first-inst)) (car first-inst))
         (else #f))))
    (else #f)))

;;; Extract expanded clauses for window rules from specs
(define (nanopass-extract-fused-window-rules specs)
  (let ((flat-specs (if (and (= (length specs) 1) (list? (car specs)))
                        (car specs)
                        specs)))
    (let loop ((rem flat-specs) (acc '()))
      (if (null? rem)
          (reverse acc)
          (let ((spec (car rem)))
            (cond
              ((symbol? spec)
               (let* ((desc (nanopass-lookup-rule spec))
                      (r-name (if desc (rule-name desc) spec))
                      (cls (if desc (rule-clauses desc) '())))
                 (let ((tagged-cls
                        (map (lambda (c)
                               (if (and r-name (null? (cddddr c)))
                                   (append c (list r-name))
                                   c))
                             cls)))
                   (loop (cdr rem) (append (reverse tagged-cls) acc)))))
              ((pair? spec)
               (let ((expanded (nanopass-expand-rule spec 'InstWindow #f)))
                 (loop (cdr rem) (cons expanded acc))))
              (else
               (loop (cdr rem) acc))))))))

;;; Partition window rules by head opcode symbol
(define (nanopass-partition-window-rules rules)
  (let loop ((rem rules)
             (buckets '())
             (fallbacks '()))
    (if (null? rem)
        (list buckets (reverse fallbacks))
        (let* ((r (car rem))
               (pat (car r))
               (tag (nanopass-window-rule-head-symbol pat)))
          (if tag
              (loop (cdr rem)
                    (nanopass-add-rule-to-bucket tag r buckets)
                    fallbacks)
              (loop (cdr rem)
                    buckets
                    (cons r fallbacks)))))))

;;; Compile a list of window rules into an if-check chain returning (cons #t new-insts) or fallback
(define (nanopass-compile-window-rule-chain rules insts-var fallback-expr)
  (if (null? rules)
      fallback-expr
      (let* ((r (car rules))
             (pat (car r))
             (vars (cadr r))
             (guard-expr (caddr r))
             (body-expr (cadddr r))
             (rule-name (if (pair? (cddddr r)) (car (cddddr r)) #f))
             (rest-chain (nanopass-compile-window-rule-chain (cdr rules) insts-var fallback-expr))
             (m-var (unique-symbol "__wm_"))
             (body-with-firing
              (if rule-name
                  (let ((rres (unique-symbol "__wr_")))
                    (list 'let (list (list rres body-expr))
                          (list (string->symbol "record-picopass-firing!")
                                (list 'quote rule-name)
                                insts-var
                                rres)
                          rres))
                  body-expr))
             (rule-core
              (if (nanopass-direct-matchable-pattern? pat)
                  (let ((wres-var (unique-symbol "__wres_"))
                        (success-expr
                         (if (eq? guard-expr #t)
                             (list 'cons #t body-with-firing)
                             (list 'if guard-expr
                                   (list 'cons #t body-with-firing)
                                   #f))))
                    (list 'let (list (list wres-var
                                           (nanopass-compile-direct-pattern
                                            pat insts-var (lambda () success-expr))))
                          (list 'if wres-var wres-var rest-chain)))
                  (if (eq? guard-expr #t)
                      (list 'let (list (list m-var
                                             (list (string->symbol "nanopass-match-clause")
                                                   (list 'quote pat)
                                                   insts-var
                                                   (list 'quote vars)
                                                   '(lambda (x) x))))
                            (list 'if m-var
                                  (nanopass-bind-matched-vars vars m-var (list 'cons #t body-with-firing))
                                  rest-chain))
                      (list 'let (list (list m-var
                                             (list (string->symbol "nanopass-match-clause")
                                                   (list 'quote pat)
                                                   insts-var
                                                   (list 'quote vars)
                                                   '(lambda (x) x))))
                            (list 'if m-var
                                  (nanopass-bind-matched-vars
                                   vars m-var
                                   (list 'if guard-expr
                                         (list 'cons #t body-with-firing)
                                         rest-chain))
                                  rest-chain))))))
        (if rule-name
            (list 'if (list (string->symbol "picopass-enabled?") (list 'quote rule-name))
                  rule-core
                  rest-chain)
            rule-core))))

;;; Build cascaded dispatch expression for window rules
(define (nanopass-build-window-rules-cascade rules insts-var)
  (let* ((partitioned (nanopass-partition-window-rules rules))
         (buckets (car partitioned))
         (fallbacks (cadr partitioned))
         (fallback-expr (nanopass-compile-window-rule-chain fallbacks insts-var #f)))
    (if (null? buckets)
        fallback-expr
        (let* ((first-inst-var (unique-symbol "__w_first_"))
               (op-var (unique-symbol "__w_op_"))
               (case-expr
                (cons 'case
                      (cons op-var
                            (append (map (lambda (b)
                                           (list (list (car b))
                                                 (nanopass-compile-window-rule-chain (cdr b) insts-var fallback-expr)))
                                         buckets)
                                    (list (list 'else fallback-expr)))))))
          (list 'if (list 'pair? insts-var)
                (list 'let (list (list first-inst-var (list 'car insts-var)))
                      (list 'if (list 'pair? first-inst-var)
                            (list 'let (list (list op-var (list 'car first-inst-var)))
                                  (list 'if (list 'symbol? op-var)
                                        case-expr
                                        fallback-expr))
                            fallback-expr))
                #f)))))

;;; Build procedure binding for window pass (InstructionList / Program transformer)
(define (nanopass-build-window-pass-binding specs entry-name in-arg-list)
  (let* ((rules (nanopass-extract-fused-window-rules specs))
         (ir-var (car in-arg-list))
         (insts-var (unique-symbol "__insts_"))
         (try-match-body (nanopass-build-window-rules-cascade rules insts-var))
         (try-match-proc (list 'lambda (list insts-var) try-match-body))
         (fixpoint-call (list (string->symbol "nanopass-sliding-window-fixpoint")
                              try-match-proc
                              insts-var))
         (opt-core-proc (list 'lambda (list insts-var) fixpoint-call))
         (body-expr (list (string->symbol "nanopass-wrap-window-rules-input")
                          opt-core-proc
                          ir-var)))
    (list entry-name (list 'lambda in-arg-list body-expr))))

;;; Flatten NT rules: inline (fuse-rules ...), (fuse-tree-rules ...), and (fuse-post-rules ...),
;;; and expand regular rules
(define (nanopass-flatten-nt-rules raw-rules nt-name)
  (let loop ((rem raw-rules) (acc '()))
    (cond
      ((null? rem)
       (reverse acc))
      ((and (pair? (car rem)) (memq (caar rem) '(fuse-rules fuse-tree-rules fuse-post-rules)))
       (let* ((specs (cdar rem))
              (fused-clauses (nanopass-extract-fused-clauses specs nt-name)))
         (loop (cdr rem) (append (reverse fused-clauses) acc))))
      ((and (pair? (car rem)) (eq? (caar rem) 'fuse-window-rules))
       (let* ((specs (cdar rem))
              (fused-clauses (nanopass-extract-fused-window-rules specs)))
         (loop (cdr rem) (append (reverse fused-clauses) acc))))
      ((and (pair? (car rem)) (memq (caar rem) '(redispatch :redispatch :order order)))
       (loop (cdr rem) acc))
      (else
       (let ((expanded (nanopass-expand-rule (car rem) nt-name #f)))
         (loop (cdr rem) (cons expanded acc)))))))

;;; Detect rule application order ('pre or 'post) from NT rules
(define (nanopass-nt-rules-detect-order raw-rules)
  (let loop ((rem raw-rules))
    (cond
      ((null? rem) 'pre)
      ((and (pair? (car rem)) (eq? (caar rem) 'fuse-post-rules))
       'post)
      ((and (pair? (car rem)) (memq (caar rem) '(fuse-rules fuse-tree-rules)))
       (let ((parsed (nanopass-parse-fuse-rules-specs (cdar rem))))
         (if (eq? (car parsed) 'post)
             'post
             (loop (cdr rem)))))
      ((and (pair? (car rem)) (memq (caar rem) '(:order order)) (pair? (cdar rem)))
       (let ((ord (cadar rem)))
         (if (or (eq? ord 'post) (eq? ord ':post) (equal? ord ''post))
             'post
             (loop (cdr rem)))))
      (else
       (loop (cdr rem))))))

;;; Group rule descriptors by target NT name for top-level fuse-rules
(define (nanopass-group-rules-by-nt specs default-nt)
  (let loop ((rem specs) (groups '()))
    (if (null? rem)
        (reverse (map (lambda (g) (cons (car g) (reverse (cdr g)))) groups))
        (let* ((spec (car rem))
               (desc (nanopass-lookup-rule spec))
               (nt (if (rule-nt-name desc) (rule-nt-name desc) default-nt))
               (cls (rule-clauses desc)))
          (let add-to-groups ((gs groups) (acc '()))
            (cond
              ((null? gs)
               (loop (cdr rem) (cons (cons nt (reverse cls)) groups)))
              ((eq? (caar gs) nt)
               (loop (cdr rem)
                     (append (reverse acc)
                             (cons (cons nt (append (reverse cls) (cdar gs)))
                                   (cdr gs)))))
              (else
               (add-to-groups (cdr gs) (cons (car gs) acc)))))))))

;;; Build cascaded dispatch expression for nonterminal transformer rules
;;; Incorporates O(1) Head-Tag bucketing (case dispatch), pair fallback, atom fast-path,
;;; Local Re-dispatch with bounded fuel counter (Fuel Guard, DSN-33-01 T3.2),
;;; and traversal order ('pre top-down vs 'post bottom-up).
(define (nanopass-build-rules-cascade-with-order rules l-in l-out nt-name in-arg-list extra-out enable-redispatch? order)
  (let* ((ir-var (car in-arg-list))
         (post? (eq? order 'post))
         (cata-call (nanopass-make-catamorphism-call l-in l-out nt-name ir-var in-arg-list extra-out))
         (leaf-fallback (if post? ir-var cata-call))
         (cascade-res
          (if (or (null? rules) (eq? l-out '*) (not enable-redispatch?))
              (let* ((partitioned (nanopass-partition-rules rules))
                     (buckets (car partitioned))
                     (pair-fallbacks (cadr partitioned))
                     (atom-rules (caddr partitioned))
                     (pair-fallback-expr (nanopass-compile-rule-list pair-fallbacks ir-var nt-name leaf-fallback #f #f))
                     (atom-fallback-expr (nanopass-compile-rule-list atom-rules ir-var nt-name leaf-fallback #f #f))
                     (core-expr
                      (if (null? buckets)
                          (if (and (null? pair-fallbacks) (null? atom-rules))
                              leaf-fallback
                              (if (equal? pair-fallbacks atom-rules)
                                  pair-fallback-expr
                                  (list 'if (list 'pair? ir-var)
                                        pair-fallback-expr
                                        atom-fallback-expr)))
                          (let ((case-expr
                                 (cons 'case
                                       (cons (list 'car ir-var)
                                             (append (map (lambda (b)
                                                            (list (list (car b))
                                                                  (nanopass-compile-rule-list (cdr b) ir-var nt-name pair-fallback-expr #f #f)))
                                                          buckets)
                                                     (list (list 'else pair-fallback-expr)))))))
                            (list 'if (list 'pair? ir-var)
                                  (list 'if (list 'symbol? (list 'car ir-var))
                                        case-expr
                                        pair-fallback-expr)
                                  atom-fallback-expr)))))
                (if post?
                    (list 'let (list (list ir-var cata-call)) core-expr)
                    core-expr))
              (let* ((loop-var (unique-symbol "__redispatch_loop_"))
                     (fuel-var (unique-symbol "__fuel_"))
                     (partitioned (nanopass-partition-rules rules))
                     (buckets (car partitioned))
                     (pair-fallbacks (cadr partitioned))
                     (atom-rules (caddr partitioned))
                     (pair-fallback-expr (nanopass-compile-rule-list pair-fallbacks ir-var nt-name leaf-fallback loop-var fuel-var))
                     (atom-fallback-expr (nanopass-compile-rule-list atom-rules ir-var nt-name leaf-fallback loop-var fuel-var))
                     (cascade-body
                      (if (null? buckets)
                          (if (and (null? pair-fallbacks) (null? atom-rules))
                              leaf-fallback
                              (if (equal? pair-fallbacks atom-rules)
                                  pair-fallback-expr
                                  (list 'if (list 'pair? ir-var)
                                        pair-fallback-expr
                                        atom-fallback-expr)))
                          (let ((case-expr
                                 (cons 'case
                                       (cons (list 'car ir-var)
                                             (append (map (lambda (b)
                                                            (list (list (car b))
                                                                  (nanopass-compile-rule-list (cdr b) ir-var nt-name pair-fallback-expr loop-var fuel-var)))
                                                          buckets)
                                                     (list (list 'else pair-fallback-expr)))))))
                            (list 'if (list 'pair? ir-var)
                                  (list 'if (list 'symbol? (list 'car ir-var))
                                        case-expr
                                        pair-fallback-expr)
                                  atom-fallback-expr))))
                     (redispatch-expr
                      (list 'letrec
                            (list (list loop-var
                                        (list 'lambda (list ir-var fuel-var)
                                              (list 'if (list '<= fuel-var 0)
                                                    (list (string->symbol "picopass-fail")
                                                          "nanopass: local re-dispatch fuel exhausted on node"
                                                          ir-var)
                                                    cascade-body))))
                            (list loop-var ir-var (string->symbol "*nanopass-redispatch-limit*")))))
                (if post?
                    (list 'let (list (list ir-var cata-call)) redispatch-expr)
                    redispatch-expr)))))
    (if (eq? l-out '*)
        cascade-res
        (let ((s-var (unique-symbol "__span_"))
              (inner-var (unique-symbol "__inner_"))
              (res-var (unique-symbol "__res_")))
          (list 'if (list 'or
                          (list (string->symbol "ast-has-span?") ir-var)
                          (list (string->symbol "source-loc?") ir-var))
                (list 'let (list (list s-var (list (string->symbol "ast-source-span") ir-var))
                                 (list inner-var (list (string->symbol "ast-strip-span") ir-var)))
                      (list 'let (list (list ir-var inner-var))
                            (list 'let (list (list res-var cascade-res))
                                  (list 'if (list (string->symbol "ast-has-span?") res-var)
                                        res-var
                                        (list (string->symbol "ast-with-span") res-var s-var)))))
                cascade-res)))))

(define (nanopass-build-rules-cascade rules l-in l-out nt-name in-arg-list extra-out enable-redispatch?)
  (nanopass-build-rules-cascade-with-order rules l-in l-out nt-name in-arg-list extra-out enable-redispatch? 'pre))

;;; Normalize rules whether passed as list of rules or single wrapped list
(define (nanopass-normalize-rules raw-rules)
  (if (and (= (length raw-rules) 1)
           (pair? (car raw-rules))
           (> (length (car raw-rules)) 1)
           (pair? (caar raw-rules))
           (pair? (cadar raw-rules))
           (pair? (cddar raw-rules))
           (not (eq? (caar raw-rules) 'unquote))
           (not (and (pair? (cadar raw-rules)) (eq? (caadar raw-rules) 'guard))))
      (car raw-rules)
      raw-rules))

;;; Parse a nonterminal clause in define-pass
(define (nanopass-parse-nt-clause clause)
  (let ((nt-name (car clause))
        (rest (cdr clause)))
    (if (and (pair? rest) (eq? (car rest) ':))
        ;; (NT : NT_in (ir extra1 ...) -> NT_out (extra_out ...) rules ...)
        ;; or (NT : NT_in (ir extra1 ...) -> * (extra_out ...) rules ...)
        (let* ((nt-in (cadr rest))
               (in-args (caddr rest))
               (in-arg-list (if (pair? in-args) in-args (list in-args)))
               (after-arrow (cddddr rest))
               (nt-out (car after-arrow))
               (has-extra-out? (and (pair? (cdr after-arrow)) (list? (cadr after-arrow))))
               (extra-out (if has-extra-out? (cadr after-arrow) '()))
               (raw-rules (if has-extra-out? (cddr after-arrow) (cdr after-arrow)))
               (rules (nanopass-normalize-rules raw-rules)))
          (list nt-name in-arg-list nt-out extra-out rules))
        ;; Shorthand: (NT (ir extra1 ...) rules ...)
        (let* ((in-args (car rest))
               (in-arg-list (if (pair? in-args) in-args (list in-args)))
               (rules (nanopass-normalize-rules (cdr rest))))
          (list nt-name in-arg-list nt-name '() rules)))))

;;; Extract all fused rule specifications from pass clauses
(define (nanopass-extract-all-pass-rule-specs clauses)
  (let loop ((rem clauses) (acc '()))
    (if (null? rem)
        (reverse acc)
        (let ((c (car rem)))
          (cond
            ((and (pair? c) (memq (car c) '(fuse-rules fuse-tree-rules fuse-post-rules)))
             (let ((flat (cdr (nanopass-parse-fuse-rules-specs (cdr c)))))
               (loop (cdr rem) (append (reverse flat) acc))))
            ((and (pair? c) (eq? (car c) 'fuse-window-rules))
             (let* ((specs (cdr c))
                    (flat (if (and (= (length specs) 1) (list? (car specs))) (car specs) specs)))
               (loop (cdr rem) (append (reverse flat) acc))))
            ((and (pair? c) (symbol? (car c)))
             (let* ((parsed (nanopass-parse-nt-clause c))
                    (raw-rules (car (cddddr parsed))))
               (let in-loop ((rs raw-rules) (in-acc acc))
                 (cond
                   ((null? rs) (loop (cdr rem) in-acc))
                   ((and (pair? (car rs)) (memq (caar rs) '(fuse-rules fuse-tree-rules fuse-post-rules)))
                    (let ((fl (cdr (nanopass-parse-fuse-rules-specs (cdar rs)))))
                      (in-loop (cdr rs) (append (reverse fl) in-acc))))
                   ((and (pair? (car rs)) (eq? (caar rs) 'fuse-window-rules))
                    (let* ((sp (cdar rs))
                           (fl (if (and (= (length sp) 1) (list? (car sp))) (car sp) sp)))
                      (in-loop (cdr rs) (append (reverse fl) in-acc))))
                   (else (in-loop (cdr rs) in-acc))))))
            (else
             (loop (cdr rem) acc)))))))

;;; Expand define-pass AST
(define (nanopass-expand-define-pass-with-trace form force-trace?)
  (let* ((parsed (nanopass-parse-pass-header form))
         (name (car parsed))
         (l-in (cadr parsed))
         (in-arg-list (caddr parsed))
         (l-out (cadddr parsed))
         (extra-out (car (cddddr parsed)))
         (raw-clauses (cadr (cddddr parsed)))
         (contract-info (nanopass-extract-analysis-contracts raw-clauses))
         (clauses (car contract-info))
         (has-contract? (cadr contract-info))
         (req-list (caddr contract-info))
         (pres-list (cadddr contract-info))
         (inv-list (car (cddddr contract-info)))
         (all-fused-specs (nanopass-extract-all-pass-rule-specs clauses)))
    (if has-contract?
        (register-pass-analysis-contract! name req-list pres-list inv-list))
    ;; Validate schema coverage between l-in and l-out against eliminated rules (DSN-33-01 T3.2)
    (if (and (pair? all-fused-specs)
             (symbol? l-in) (symbol? l-out)
             (not (eq? l-out '*)))
        (let ((missing (nanopass-verify-fusion-coverage l-in l-out all-fused-specs)))
          (if (pair? missing)
              (let* ((port (cond
                             ((and (procedure? current-error-port) (not (null? (current-error-port))))
                              (current-error-port))
                             (else (current-output-port))))
                     (formatted-missing (let loop ((rem missing) (acc "("))
                                          (if (null? rem)
                                              (string-append acc ")")
                                              (let* ((s (if (symbol? (car rem)) (symbol->string (car rem)) "?"))
                                                     (next-acc (if (string=? acc "(")
                                                                   (string-append acc s)
                                                                   (string-append acc " " s))))
                                                (loop (cdr rem) next-acc))))))
                (display (string-append "[WARN] define-pass "
                                        (if (symbol? name) (symbol->string name) "?")
                                        ": missing desugar rules for eliminated forms: "
                                        formatted-missing
                                        "\n")
                         port)))))
    (let loop ((rest clauses)
               (defs '())
               (nt-procs '())
               (entry-nt #f))
      (if (null? rest)
          (let* ((final-entry (if entry-nt entry-nt 'Expr))
                 (ir-var (car in-arg-list))
                 (res-var (unique-symbol "__res_"))
                 (body-call (cons final-entry in-arg-list))
                 (trace-tail
                  (if force-trace?
                      (list 'begin
                            (list 'if (list 'not (list (string->symbol "nanopass-in-pipeline-runner?")))
                                  (list (string->symbol "nanopass-display-ast-diff") (list 'quote name) ir-var res-var)
                                  #f)
                            res-var)
                      (list 'begin
                            (list 'if (list 'and (list (string->symbol "nanopass-trace-enabled?"))
                                                 (list 'not (list (string->symbol "nanopass-in-pipeline-runner?"))))
                                  (list (string->symbol "nanopass-display-ast-diff") (list 'quote name) ir-var res-var)
                                  #f)
                            res-var)))
                 (inner-let
                  (list 'let (list (list res-var body-call))
                        (list 'begin
                              (if has-contract?
                                  (list (string->symbol "nanopass-invoke-post-pass-analysis!") (list 'quote name) ir-var res-var)
                                  #f)
                              (list 'if (list (string->symbol "nanopass-verifier-enabled?"))
                                    (list (string->symbol "nanopass-verify-ast") (list 'quote name) (list 'quote l-out) res-var ''exit)
                                    #f)
                              trace-tail)))
                 (frame-thunk
                  (if has-contract?
                      (list 'lambda '()
                            (list 'begin
                                  (list (string->symbol "nanopass-invoke-pre-pass-analysis!") (list 'quote name) ir-var)
                                  inner-let))
                      (list 'lambda '() inner-let)))
                 (def-form
                  (list 'define (cons name in-arg-list)
                        (list 'letrec
                              (append (reverse defs) (reverse nt-procs))
                              (list 'begin
                                    (list (string->symbol "set-current-pass!") (list 'quote name))
                                    (list 'if (list (string->symbol "nanopass-verifier-enabled?"))
                                          (list (string->symbol "nanopass-verify-ast") (list 'quote name) (list 'quote l-in) ir-var ''entry)
                                          #f)
                                    (list (string->symbol "with-call-frame") (list 'quote name) ir-var frame-thunk))))))
            (if has-contract?
                (list 'begin
                      def-form
                      (list (string->symbol "register-pass-proc-analysis-contract!")
                            name
                            (list 'quote name)
                            (list 'quote req-list)
                            (list 'quote pres-list)
                            (list 'quote inv-list)))
                def-form))
          (let ((c (car rest)))
            (cond
              ;; (definitions def1 def2 ...)
              ((and (pair? c) (eq? (car c) 'definitions))
               (let ((norm-defs
                      (map (lambda (d)
                             (if (and (pair? d) (eq? (car d) 'define))
                                 (let ((spec (cadr d)))
                                   (if (pair? spec)
                                       (list (car spec) (cons 'lambda (cons (cdr spec) (cddr d))))
                                       (list spec (caddr d))))
                                 d))
                           (cdr c))))
                 (loop (cdr rest) (append (reverse norm-defs) defs) nt-procs entry-nt)))
              ;; (entry EntryNT)
              ((and (pair? c) (eq? (car c) 'entry))
               (loop (cdr rest) defs nt-procs (cadr c)))
              ;; (fuse-rules [:order post] r1 r2 ...), (fuse-tree-rules ...), or (fuse-post-rules ...) at top-level
              ((and (pair? c) (memq (car c) '(fuse-rules fuse-tree-rules fuse-post-rules)))
               (let* ((parsed-specs (nanopass-parse-fuse-rules-specs (cdr c)))
                      (order (if (eq? (car c) 'fuse-post-rules) 'post (car parsed-specs)))
                      (flat-specs (cdr parsed-specs))
                      (groups (nanopass-group-rules-by-nt flat-specs (if entry-nt entry-nt 'Expr))))
                 (let group-loop ((gs groups) (cur-procs nt-procs) (cur-entry entry-nt))
                   (if (null? gs)
                       (loop (cdr rest) defs cur-procs cur-entry)
                       (let* ((g (car gs))
                              (g-nt (car g))
                              (g-clauses (cdr g))
                              (body-expr (nanopass-build-rules-cascade-with-order g-clauses l-in l-out g-nt in-arg-list extra-out #t order))
                              (proc-binding (list g-nt (list 'lambda in-arg-list body-expr))))
                         (group-loop (cdr gs)
                                     (cons proc-binding cur-procs)
                                     (if cur-entry cur-entry g-nt)))))))
              ;; (fuse-window-rules r1 r2 ...) at top-level
              ((and (pair? c) (eq? (car c) 'fuse-window-rules))
               (let* ((specs (cdr c))
                      (flat-specs (if (and (= (length specs) 1) (list? (car specs))) (car specs) specs))
                      (entry-name (if entry-nt entry-nt 'InstructionList))
                      (proc-binding (nanopass-build-window-pass-binding flat-specs entry-name in-arg-list)))
                 (loop (cdr rest) defs (cons proc-binding nt-procs) (if entry-nt entry-nt entry-name))))
              ;; (NT : NT_in (ir extra ...) -> NT_out (extra_out ...) rules ...)
              ;; or (NT (ir extra ...) rules ...)
              ((and (pair? c) (symbol? (car c)))
               (let* ((parsed-nt (nanopass-parse-nt-clause c))
                      (nt-name (car parsed-nt))
                      (nt-in-args (cadr parsed-nt))
                      (nt-out (caddr parsed-nt))
                      (nt-extra-out (cadddr parsed-nt))
                      (raw-rules (car (cddddr parsed-nt)))
                      (has-window-fused?
                       (let check ((rs raw-rules))
                         (and (pair? rs)
                              (or (and (pair? (car rs)) (eq? (caar rs) 'fuse-window-rules))
                                  (check (cdr rs)))))))
                 (if has-window-fused?
                     (let* ((window-specs
                             (let extract ((rs raw-rules) (wacc '()))
                               (cond
                                 ((null? rs) (reverse wacc))
                                 ((and (pair? (car rs)) (eq? (caar rs) 'fuse-window-rules))
                                  (let ((sp (cdar rs)))
                                    (extract (cdr rs) (append (reverse (if (and (= (length sp) 1) (list? (car sp))) (car sp) sp)) wacc))))
                                 (else (extract (cdr rs) (cons (car rs) wacc))))))
                            (proc-binding (nanopass-build-window-pass-binding window-specs nt-name nt-in-args)))
                       (loop (cdr rest)
                             defs
                             (cons proc-binding nt-procs)
                             (if entry-nt entry-nt nt-name)))
                     (let* ((has-fused?
                             (let check ((rs raw-rules))
                               (and (pair? rs)
                                    (or (and (pair? (car rs)) (memq (caar rs) '(fuse-rules fuse-tree-rules fuse-post-rules redispatch :redispatch)))
                                        (check (cdr rs))))))
                            (nt-order (nanopass-nt-rules-detect-order raw-rules))
                            (expanded-rules (nanopass-flatten-nt-rules raw-rules nt-name))
                            (body-expr (nanopass-build-rules-cascade-with-order expanded-rules l-in nt-out nt-name nt-in-args (if (pair? nt-extra-out) nt-extra-out extra-out) has-fused? nt-order))
                            (proc-binding (list nt-name (list 'lambda nt-in-args body-expr))))
                       (loop (cdr rest)
                             defs
                             (cons proc-binding nt-procs)
                             (if entry-nt entry-nt nt-name))))))
              (else
               (loop (cdr rest) defs nt-procs entry-nt))))))))

(define (nanopass-expand-define-pass form)
  (nanopass-expand-define-pass-with-trace form #f))

(define (nanopass-expand-trace-define-pass form)
  (let ((pass-form (cons 'define-pass (cdr form))))
    (nanopass-expand-define-pass-with-trace pass-form #t)))

(define (%nanopass-collect-spec-sym-names tree)
  (let ((acc
         (let loop ((node tree) (seen '()))
           (cond
             ((symbol? node)
              (let ((nm (symbol->raw-name node)))
                (if (and (string? nm)
                         (> (string-length nm) 0)
                         (not (string=? nm "?"))
                         (not (member nm seen)))
                    (cons nm seen)
                    seen)))
             ((pair? node)
              (loop (cdr node) (loop (car node) seen)))
             (else seen)))))
    (reverse acc)))

;;; Expand define-language AST
(define (nanopass-expand-define-language form)
  (let* ((name (cadr form))
         (clauses (cddr form))
         (sym-names (%nanopass-collect-spec-sym-names (cons name clauses))))
    (list 'begin
          (list 'define (string->symbol (string-append "__lang_" (symbol->raw-name name)))
                (list 'begin
                      (list 'for-each
                            (list 'lambda (list 's) (list 'string->symbol 's))
                            (list 'quote sym-names))
                      (list (string->symbol "nanopass-register-language!")
                            (list (string->symbol "nanopass-parse-language-spec")
                                  (list 'quote name)
                                  (list 'quote clauses)))))
          (list 'define (string->symbol (string-append "parse-" (symbol->raw-name name)))
                (list 'lambda (list 'expr)
                      (list (string->symbol "nanopass-parse") (list 'quote name) 'expr)))
          (list 'define (string->symbol (string-append "unparse-" (symbol->raw-name name)))
                (list 'lambda (list 'ir)
                      (list (string->symbol "nanopass-unparse") (list 'quote name) 'ir)))
          (list 'define (string->symbol (string-append (symbol->raw-name name) "?"))
                (list 'lambda (list 'expr)
                      (list (string->symbol "nanopass-ast-valid?") (list 'quote name) 'expr))))))

;;; Expand define-parser AST
(define (nanopass-expand-define-parser form)
  (let ((proc-name (cadr form))
        (lang-name (caddr form)))
    (list 'define (list proc-name 'expr)
          (list (string->symbol "nanopass-parse") (list 'quote lang-name) 'expr))))

;;; Expand define-unparser AST
(define (nanopass-expand-define-unparser form)
  (let ((proc-name (cadr form))
        (lang-name (caddr form)))
    (list 'define (list proc-name 'ir)
          (list (string->symbol "nanopass-unparse") (list 'quote lang-name) 'ir))))

;;; =======================================================================
;;; Picopass / Femtopass / Attopass DSL Expanders (DSN-33-01 T2.1)
;;; =======================================================================

(define (nanopass-keyword-symbol? s)
  (if (not (symbol? s))
      #f
      (let ((str (symbol->raw-name s)))
        (and (> (string-length str) 1)
             (char=? (string-ref str 0) #\:)))))

(define (nanopass-parse-rule-spec form default-kind)
  (let ((name (cadr form))
        (rest (cddr form)))
    (let loop ((rem rest)
               (opts '())
               (nt-name 'Expr)
               (in-attrs '())
               (out-attrs '())
               (clauses '()))
      (cond
        ((null? rem)
         (list name default-kind nt-name in-attrs out-attrs clauses opts))
        ;; Keyword options: :reads, :writes, :eliminates, :head-tags, :nt
        ((and (nanopass-keyword-symbol? (car rem)) (pair? (cdr rem)))
         (loop (cddr rem) (cons (cons (car rem) (cadr rem)) opts) nt-name in-attrs out-attrs clauses))
        ((and (pair? (car rem)) (nanopass-keyword-symbol? (caar rem)))
         (loop (cdr rem) (cons (car rem) opts) nt-name in-attrs out-attrs clauses))
        ;; NT clause: (Expr ...) or (Expr : (in) -> (out) ...)
        ((pair? (car rem))
         (let ((spec (car rem)))
           (cond
             ((and (pair? spec) (symbol? (car spec)) (pair? (cdr spec)) (eq? (cadr spec) ':))
              ;; (NT : (in-attrs ...) -> (out-attrs ...) clauses ...)
              (let* ((parsed-nt (car spec))
                     (after-colon (cddr spec))
                     (ins (if (pair? after-colon) (car after-colon) '()))
                     (after-arrow (if (and (pair? after-colon) (pair? (cdr after-colon)))
                                      (cddr after-colon)
                                      '()))
                     (outs (if (and (pair? after-arrow) (eq? (car after-arrow) '->) (pair? (cdr after-arrow)))
                               (cadr after-arrow)
                               '()))
                     (cs (if (and (pair? after-arrow) (eq? (car after-arrow) '->) (pair? (cdr after-arrow)))
                             (cddr after-arrow)
                             (if (pair? after-arrow) (cdr after-arrow) '()))))
                (loop (cdr rem) opts parsed-nt ins outs cs)))
             ((and (pair? spec) (symbol? (car spec)))
              ;; (NT clauses ...)
              (loop (cdr rem) opts (car spec) in-attrs out-attrs (cdr spec)))
             (else
              ;; List of clauses directly
              (loop (cdr rem) opts nt-name in-attrs out-attrs spec)))))
        ((symbol? (car rem))
         ;; (define-picopass name NT clauses ...)
         (loop (cddr rem) opts (car rem) in-attrs out-attrs (cadr rem)))
        (else
         (loop (cdr rem) opts nt-name in-attrs out-attrs clauses))))))

(define (nanopass-build-rule-cascade rules kind nt-name ir-var)
  (let loop ((rs rules))
    (if (null? rs)
        (cond
          ((eq? kind 'pico) #f)
          ((eq? kind 'femto) #f)
          ((eq? kind 'atto) #t)
          (else #f))
        (let* ((r (car rs))
               (pat (car r))
               (vars (cadr r))
               (guard-expr (caddr r))
               (body-expr (cadddr r)))
          (if (nanopass-direct-matchable-pattern? pat)
              (let ((c-var (unique-symbol "__dc_"))
                    (tail-expr (loop (cdr rs))))
                (list 'let (list (list c-var
                                       (nanopass-compile-direct-pattern
                                        pat ir-var
                                        (lambda ()
                                          (if (eq? guard-expr #t)
                                              (list 'cons #t body-expr)
                                              (list 'if guard-expr
                                                    (list 'cons #t body-expr)
                                                    #f))))))
                      (list 'if c-var (list 'cdr c-var) tail-expr)))
              (let ((m-var (unique-symbol "__m_")))
                (list 'let (list (list m-var
                                       (list (string->symbol "nanopass-match-clause")
                                             (list 'quote pat)
                                             ir-var
                                             (list 'quote vars)
                                             (list 'quote nt-name))))
                      (list 'if m-var
                            (if (eq? guard-expr #t)
                                (nanopass-bind-matched-vars vars m-var body-expr)
                                (nanopass-bind-matched-vars vars m-var
                                                            (list 'if guard-expr
                                                                  body-expr
                                                                  (loop (cdr rs)))))
                            (loop (cdr rs))))))))))

(define (nanopass-expand-rule-dsl form default-kind)
  (let* ((parsed (nanopass-parse-rule-spec form default-kind))
         (name (car parsed))
         (rule-kind (cadr parsed))
         (nt-name (caddr parsed))
         (in-attrs (cadddr parsed))
         (raw-clauses (car (cddddr (cdr parsed))))
         (opts (cadr (cddddr (cdr parsed))))
         (expanded-rules (map (lambda (r) (nanopass-expand-rule r nt-name name)) raw-clauses))
         (opt-head-tags (let ((e (assq ':head-tags opts))) (if e (cdr e) #f)))
         (opt-reads (let ((e (assq ':reads opts))) (if e (cdr e) #f)))
         (opt-writes (let ((e (assq ':writes opts))) (if e (cdr e) #f)))
         (opt-eliminates (let ((e (assq ':eliminates opts))) (if e (cdr e) #f)))
         (opt-mandatory (let ((e (or (assq ':mandatory opts) (assq ':mandatory? opts)))) (if e (cdr e) #f)))
         (head-tags (if opt-head-tags opt-head-tags (nanopass-extract-head-tags expanded-rules)))
         (reads (if opt-reads opt-reads (nanopass-extract-pattern-reads expanded-rules)))
         (writes (if opt-writes opt-writes (nanopass-extract-template-writes expanded-rules)))
         (eliminates (if opt-eliminates opt-eliminates (nanopass-infer-eliminates head-tags writes)))
         (desc-var (unique-symbol (string-append "__desc_" (symbol->raw-name name))))
         (cascade (nanopass-build-rule-cascade expanded-rules rule-kind nt-name 'ir))
         (proc-body
          (cond
            ((eq? rule-kind 'femto)
             (let* ((recurse-params (cons 'sub-node in-attrs))
                    (recurse-binding
                     (list 'femto-recurse
                           (list 'lambda recurse-params
                                 (cons name recurse-params))))
                    (inner-body (list 'letrec (list recurse-binding) cascade)))
               (if (null? in-attrs)
                   (list (string->symbol "femto-get-cached-attr")
                         (list 'quote name)
                         'ir
                         (list 'lambda '() inner-body))
                   inner-body)))
            ((eq? rule-kind 'pico)
             (let ((s-var (unique-symbol "__pico_span_"))
                   (inner-var (unique-symbol "__pico_inner_"))
                   (res-var (unique-symbol "__pico_res_")))
               (list 'if (list 'or
                               (list (string->symbol "ast-has-span?") 'ir)
                               (list (string->symbol "source-loc?") 'ir))
                     (list 'let (list (list s-var (list (string->symbol "ast-source-span") 'ir))
                                      (list inner-var (list (string->symbol "ast-strip-span") 'ir)))
                           (list 'let (list (list 'ir inner-var))
                                 (list 'let (list (list res-var cascade))
                                       (list 'if (list 'and res-var (list 'not (list (string->symbol "ast-has-span?") res-var)))
                                             (list (string->symbol "ast-with-span") res-var s-var)
                                             res-var))))
                     cascade)))
            (else cascade))))
    ;; Register rule descriptor at compile-time for downstream pass fusion (e.g. fuse-rules)
    (if opt-mandatory
        (register-mandatory-picopass! name))
    (if (and (eq? rule-kind 'femto) (pair? reads))
        (femto-register-attr-dependencies! name reads))
    (nanopass-register-rule!
      (nanopass-make-rule-descriptor name rule-kind nt-name head-tags reads writes eliminates expanded-rules #f))
    (let ((reg-var (unique-symbol (string-append "__reg_" (symbol->raw-name name)))))
      (list 'begin
            (list 'define desc-var
                  (list (string->symbol "nanopass-make-rule-descriptor")
                        (list 'quote name)
                        (list 'quote rule-kind)
                        (list 'quote nt-name)
                        (list 'quote head-tags)
                        (list 'quote reads)
                        (list 'quote writes)
                        (list 'quote eliminates)
                        (list 'quote expanded-rules)
                        #f))
            (list 'define (cons name (if (null? in-attrs) '(ir) (cons 'ir in-attrs)))
                  proc-body)
            (list 'define reg-var
                  (cons 'begin
                        (append
                          (list (list (string->symbol "nanopass-rule-set-proc!") desc-var name)
                                (list (string->symbol "nanopass-register-rule!") desc-var))
                          (append
                            (if (and (eq? rule-kind 'femto) (pair? reads))
                                (list (list (string->symbol "femto-register-attr-dependencies!")
                                            (list 'quote name)
                                            (list 'quote reads)))
                                '())
                            (append
                              (if opt-mandatory
                                  (list (list (string->symbol "register-mandatory-picopass!") (list 'quote name)))
                                  '())
                              (list #t))))))
            (list 'quote name)))))

(define (nanopass-expand-define-picopass form)
  (nanopass-expand-rule-dsl form 'pico))

(define (nanopass-expand-define-femtopass form)
  (nanopass-expand-rule-dsl form 'femto))

(define (nanopass-expand-define-attopass form)
  (nanopass-expand-rule-dsl form 'atto))

(define (nanopass-expand-define-attopass-suite form)
  (if (or (not (pair? form))
          (not (pair? (cdr form)))
          (not (pair? (cddr form)))
          (not (symbol? (cadr form)))
          (not (list? (caddr form))))
      (error "define-attopass-suite: expected (define-attopass-suite name (rule ...))" form)
      (let ((suite-name (cadr form))
            (rule-names (caddr form)))
        (list 'define suite-name
              (list (string->symbol "make-fused-attopass-suite")
                    (list 'quote suite-name)
                    (list 'quote rule-names))))))

;;; -----------------------------------------------------------------------
;;; define-pipeline DSL Expander (DSN-33-01 T6.1 / Issue #768)
;;; -----------------------------------------------------------------------
(define (nanopass-parse-pipeline-clauses clauses)
  (let loop ((rest clauses)
             (doc "No documentation provided")
             (target-ir 'lir)
             (passes '())
             (options '()))
    (if (null? rest)
        (list doc target-ir passes options)
        (let ((clause (car rest)))
          (cond
            ((and (pair? clause) (or (eq? (car clause) 'doc) (eq? (car clause) 'docstring)))
             (loop (cdr rest) (cadr clause) target-ir passes options))
            ((and (pair? clause) (eq? (car clause) 'target-ir))
             (loop (cdr rest) doc (cadr clause) passes options))
            ((and (pair? clause) (eq? (car clause) 'options))
             (loop (cdr rest) doc target-ir passes (cdr clause)))
            ((and (pair? clause) (eq? (car clause) 'passes))
             (loop (cdr rest) doc target-ir (cdr clause) options))
            (else
             (loop (cdr rest) doc target-ir passes options)))))))

(define (nanopass-expand-define-pipeline form)
  (let* ((name (cadr form))
         (clauses (cddr form))
         (parsed (nanopass-parse-pipeline-clauses clauses))
         (doc (car parsed))
         (target-ir (cadr parsed))
         (passes (caddr parsed))
         (options (cadddr parsed)))
    (list 'begin
          (list 'register-pipeline!
                (list 'make-pipeline-descriptor
                      (list 'quote name)
                      doc
                      (list 'quote passes)
                      (list 'quote target-ir)
                      (list 'quote options)))
          (list 'define (list name 'forms 'verify-mode 'trace-mode)
                (list 'run-named-pipeline (list 'quote name) 'forms 'verify-mode 'trace-mode)))))

;;; -----------------------------------------------------------------------
;;; Host / Interpreter Macros (for ilisp and interactive environments)
;;; -----------------------------------------------------------------------
(define-macro (define-language . args)
  (nanopass-expand-define-language (cons 'define-language args)))

(define-macro (define-pass . args)
  (nanopass-expand-define-pass (cons 'define-pass args)))

(define-macro (trace-define-pass . args)
  (nanopass-expand-trace-define-pass (cons 'trace-define-pass args)))

(define-macro (define-parser . args)
  (nanopass-expand-define-parser (cons 'define-parser args)))

(define-macro (define-unparser . args)
  (nanopass-expand-define-unparser (cons 'define-unparser args)))

(define-macro (define-picopass . args)
  (nanopass-expand-define-picopass (cons 'define-picopass args)))

(define-macro (define-femtopass . args)
  (nanopass-expand-define-femtopass (cons 'define-femtopass args)))

(define-macro (define-attopass . args)
  (nanopass-expand-define-attopass (cons 'define-attopass args)))

(define-macro (define-attopass-suite . args)
  (nanopass-expand-define-attopass-suite (cons 'define-attopass-suite args)))

(define-macro (define-pipeline . args)
  (nanopass-expand-define-pipeline (cons 'define-pipeline args)))

(define-macro (in-context . args)
  (if (= (length args) 2)
      (list (car args) (cadr args))
      (list (string->symbol "nanopass-parse-nt") (list 'quote (car args)) (caddr args) (list 'quote (cadr args)))))

(define-macro (nanopass-template . args)
  (nanopass-expand-template (car args) '()))

(define-macro (picopass-seq* . rules)
  (if (null? rules)
      '(lambda (ir) #f)
      (if (null? (cdr rules))
          (car rules)
          (let loop ((rem (cdr rules)) (acc (car rules)))
            (if (null? rem)
                acc
                (loop (cdr rem) (list 'picopass-seq acc (car rem))))))))

(define-macro (picopass-choice* . rules)
  (if (null? rules)
      '(lambda (ir) #f)
      (if (null? (cdr rules))
          (car rules)
          (let loop ((rem (cdr rules)) (acc (car rules)))
            (if (null? rem)
                acc
                (loop (cdr rem) (list 'picopass-choice acc (car rem))))))))

(define-macro (fuse-rules . args)
  (error "fuse-rules: cannot be used outside of define-pass" args))

(define-macro (fuse-tree-rules . args)
  (error "fuse-tree-rules: cannot be used outside of define-pass" args))

(define-macro (fuse-window-rules . args)
  (error "fuse-window-rules: cannot be used outside of define-pass" args))

