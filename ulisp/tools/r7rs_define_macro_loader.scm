;;; =======================================================================
;;; Portable R7RS-small Pre-Expansion Loader for `define-macro` (Issue #1067)
;;; Implemented strictly using R7RS-small standard procedures (read + eval).
;;;
;;; Usage:
;;;   ULISP_LOADER_TARGET=<file.scm> ./bin/ulisp-{vm,jit,cng} -q tools/r7rs_define_macro_loader.scm
;;;   ULISP_LOADER_DUMP=1 ULISP_LOADER_TARGET=<file.scm> ./bin/ulisp-vm -q tools/r7rs_define_macro_loader.scm
;;;   (On R7RS hosts forwarding trailing script args via command-line: <host> tools/r7rs_define_macro_loader.scm <file.scm>)
;;; =======================================================================

(define *dm-max-expansion-depth* 256)
(define *dm-macro-table* (cons '() '()))

(define (%dm-register-macro! name proc)
  (set-car! *dm-macro-table* (cons (cons name proc) (car *dm-macro-table*))))

(define (%dm-lookup-macro sym)
  (assq sym (car *dm-macro-table*)))

(define (%dm-ends-with? s suffix)
  (let ((slen (string-length s))
        (suflen (string-length suffix)))
    (and (>= slen suflen)
         (string=? (substring s (- slen suflen) slen) suffix))))

(define (%dm-collect-formals formals acc)
  (cond
    ((null? formals) acc)
    ((symbol? formals) (if (memq formals acc) acc (cons formals acc)))
    ((pair? formals)
     (%dm-collect-formals (cdr formals)
                          (%dm-collect-formals (car formals) acc)))
    (else acc)))

(define (%dm-extend-bound vars lex-bound)
  (let loop ((vs vars) (acc lex-bound))
    (if (null? vs)
        acc
        (let ((v (car vs)))
          (loop (cdr vs)
                (if (and (symbol? v) (not (memq v acc)))
                    (cons v acc)
                    acc))))))

(define (%dm-binding-vars bs)
  (let loop ((cur bs) (acc '()))
    (if (null? cur)
        acc
        (let ((b (car cur)))
          (loop (cdr cur)
                (if (and (pair? b) (symbol? (car b)))
                    (cons (car b) acc)
                    acc))))))

(define (%dm-expand-qq datum lex-bound qq-depth exp-depth)
  (cond
    ((pair? datum)
     (let ((h (car datum)))
       (cond
         ((and (eq? h 'unquote) (pair? (cdr datum)) (null? (cddr datum)))
          (if (= qq-depth 0)
              (list 'unquote (%dm-expand (cadr datum) lex-bound exp-depth))
              (list 'unquote (%dm-expand-qq (cadr datum) lex-bound (- qq-depth 1) exp-depth))))
         ((and (pair? h)
               (eq? (car h) 'unquote-splicing)
               (pair? (cdr h))
               (null? (cddr h)))
          (let ((nh (if (= qq-depth 0)
                        (list 'unquote-splicing (%dm-expand (cadr h) lex-bound exp-depth))
                        (list 'unquote-splicing (%dm-expand-qq (cadr h) lex-bound (- qq-depth 1) exp-depth)))))
            (cons nh (%dm-expand-qq (cdr datum) lex-bound qq-depth exp-depth))))
         ((and (eq? h 'quasiquote) (pair? (cdr datum)) (null? (cddr datum)))
          (list 'quasiquote (%dm-expand-qq (cadr datum) lex-bound (+ qq-depth 1) exp-depth)))
         (else
          (cons (%dm-expand-qq h lex-bound qq-depth exp-depth)
                (%dm-expand-qq (cdr datum) lex-bound qq-depth exp-depth))))))
    ((vector? datum)
     (list->vector (%dm-expand-qq (vector->list datum) lex-bound qq-depth exp-depth)))
    (else datum)))

(define (%dm-expand-list xs lex-bound depth)
  (cond
    ((null? xs) '())
    ((pair? xs)
     (cons (%dm-expand (car xs) lex-bound depth)
           (%dm-expand-list (cdr xs) lex-bound depth)))
    (else
     (%dm-expand xs lex-bound depth))))

(define (%dm-expand-bindings bs lex-bound depth)
  (let loop ((cur bs) (acc '()))
    (if (null? cur)
        (reverse acc)
        (let ((b (car cur)))
          (if (and (pair? b) (pair? (cdr b)))
              (loop (cdr cur)
                    (cons (cons (car b) (%dm-expand-list (cdr b) lex-bound depth))
                          acc))
              (loop (cdr cur) (cons b acc)))))))

(define (%dm-expand expr lex-bound depth)
  (if (> depth *dm-max-expansion-depth*)
      (error "r7rs-define-macro-loader: maximum macro expansion depth exceeded (CWE-400)" expr))
  (cond
    ((not (pair? expr)) expr)
    (else
     (let ((head (car expr)))
       (cond
         ;; Bound locally: shadowed macro names are NOT expanded
         ((and (symbol? head) (memq head lex-bound))
          (cons head (%dm-expand-list (cdr expr) lex-bound depth)))

         ;; Active define-macro call
         ((and (symbol? head) (%dm-lookup-macro head))
          => (lambda (entry)
               (let ((expanded (apply (cdr entry) (cdr expr))))
                 (%dm-expand expanded lex-bound (+ depth 1)))))

         ;; Quote & syntax templates: preserve verbatim
         ((eq? head 'quote)
          expr)
         ((eq? head 'syntax-rules)
          expr)
         ((eq? head 'define-syntax)
          expr)
         ((eq? head 'define-macro)
          expr)

         ;; Quasiquote: expand only inside unquote/unquote-splicing at depth 0
         ((and (eq? head 'quasiquote) (pair? (cdr expr)) (null? (cddr expr)))
          (list 'quasiquote (%dm-expand-qq (cadr expr) lex-bound 0 depth)))

         ;; Case: preserve datum lists in clauses
         ((and (eq? head 'case) (pair? (cdr expr)) (pair? (cddr expr)))
          (cons 'case
                (cons (%dm-expand (cadr expr) lex-bound depth)
                      (let cloop ((cs (cddr expr)) (acc '()))
                        (cond
                          ((null? cs) (reverse acc))
                          ((not (pair? cs)) (append (reverse acc) cs))
                          ((pair? (car cs))
                           (let ((cl (car cs)))
                             (cloop (cdr cs)
                                    (cons (cons (car cl)
                                                (%dm-expand-list (cdr cl) lex-bound depth))
                                          acc))))
                          (else
                           (cloop (cdr cs) (cons (car cs) acc))))))))

         ;; Lambda: add formals to lex-bound
         ((and (eq? head 'lambda) (pair? (cdr expr)) (pair? (cddr expr)))
          (let* ((formals (cadr expr))
                 (inner (%dm-collect-formals formals lex-bound)))
            (cons 'lambda
                  (cons formals (%dm-expand-list (cddr expr) inner depth)))))

         ;; Case-lambda: extend lex-bound per clause
         ((eq? head 'case-lambda)
          (cons 'case-lambda
                (map (lambda (cl)
                       (if (and (pair? cl) (pair? (cdr cl)))
                           (let ((inner (%dm-collect-formals (car cl) lex-bound)))
                             (cons (car cl) (%dm-expand-list (cdr cl) inner depth)))
                           cl))
                     (cdr expr))))

         ;; Let (named and standard)
         ((and (eq? head 'let) (pair? (cdr expr)))
          (cond
            ((and (symbol? (cadr expr)) (pair? (cddr expr)) (list? (caddr expr)))
             (let* ((lname (cadr expr))
                    (bs (caddr expr))
                    (exp-bs (%dm-expand-bindings bs lex-bound depth))
                    (inner (%dm-extend-bound (cons lname (%dm-binding-vars bs)) lex-bound)))
               (cons 'let
                     (cons lname
                           (cons exp-bs (%dm-expand-list (cdddr expr) inner depth))))))
            ((and (list? (cadr expr)) (pair? (cddr expr)))
             (let* ((bs (cadr expr))
                    (exp-bs (%dm-expand-bindings bs lex-bound depth))
                    (inner (%dm-extend-bound (%dm-binding-vars bs) lex-bound)))
               (cons 'let
                     (cons exp-bs (%dm-expand-list (cddr expr) inner depth)))))
            (else (%dm-expand-list expr lex-bound depth))))

         ;; Let*: extend lex-bound sequentially
         ((and (eq? head 'let*) (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
          (let loop ((bs (cadr expr)) (cur-lex lex-bound) (acc '()))
            (if (null? bs)
                (cons 'let*
                      (cons (reverse acc)
                            (%dm-expand-list (cddr expr) cur-lex depth)))
                (let ((b (car bs)))
                  (if (and (pair? b) (pair? (cdr b)))
                      (let* ((v (car b))
                             (eb (cons v (%dm-expand-list (cdr b) cur-lex depth)))
                             (next-lex (if (and (symbol? v) (not (memq v cur-lex)))
                                           (cons v cur-lex)
                                           cur-lex)))
                        (loop (cdr bs) next-lex (cons eb acc)))
                      (loop (cdr bs) cur-lex (cons b acc)))))))

         ;; Letrec / Letrec*
         ((and (or (eq? head 'letrec) (eq? head 'letrec*))
               (pair? (cdr expr))
               (list? (cadr expr))
               (pair? (cddr expr)))
          (let* ((bs (cadr expr))
                 (inner (%dm-extend-bound (%dm-binding-vars bs) lex-bound))
                 (exp-bs (%dm-expand-bindings bs inner depth)))
            (cons head
                  (cons exp-bs (%dm-expand-list (cddr expr) inner depth)))))

         ;; Do loop: ((var init [step]) ...) (test expr ...) body ...
         ((and (eq? head 'do) (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
          (let* ((specs (cadr expr))
                 (dvars (%dm-binding-vars specs))
                 (inner (%dm-extend-bound dvars lex-bound))
                 (exp-specs
                  (map (lambda (sp)
                         (if (and (pair? sp) (pair? (cdr sp)))
                             (let ((var (car sp))
                                   (init (%dm-expand (cadr sp) lex-bound depth)))
                               (if (pair? (cddr sp))
                                   (list var init (%dm-expand (caddr sp) inner depth))
                                   (list var init)))
                             sp))
                       specs)))
            (cons 'do
                  (cons exp-specs (%dm-expand-list (cddr expr) inner depth)))))

         ;; Define: handle procedure shorthand formals
         ((and (eq? head 'define) (pair? (cdr expr)))
          (let ((tgt (cadr expr)))
            (cond
              ((and (pair? tgt) (symbol? (car tgt)))
               (let ((inner (%dm-collect-formals (cdr tgt) lex-bound)))
                 (cons 'define
                       (cons tgt (%dm-expand-list (cddr expr) inner depth)))))
              ((and (symbol? tgt) (pair? (cddr expr)))
               (cons 'define
                     (cons tgt (%dm-expand-list (cddr expr) lex-bound depth))))
              (else expr))))

         ;; cond-expand: preserve <feature-req> heads, expand clause bodies
         ((and (eq? head 'cond-expand) (pair? (cdr expr)))
          (cons 'cond-expand
                (map (lambda (cl)
                       (if (pair? cl)
                           (cons (car cl) (%dm-expand-list (cdr cl) lex-bound depth))
                           cl))
                     (cdr expr))))

         ;; define-values: preserve <formals>, expand producer expr(s)
         ((and (eq? head 'define-values) (pair? (cdr expr)) (pair? (cddr expr)))
          (cons 'define-values
                (cons (cadr expr) (%dm-expand-list (cddr expr) lex-bound depth))))

         ;; let-values: expand producers in outer lex-bound, bind all formals for body
         ((and (eq? head 'let-values) (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
          (let* ((bs (cadr expr))
                 (exp-bs (%dm-expand-bindings bs lex-bound depth))
                 (inner (let loop ((cur bs) (acc lex-bound))
                          (if (null? cur)
                              acc
                              (let ((b (car cur)))
                                (loop (cdr cur)
                                      (if (pair? b) (%dm-collect-formals (car b) acc) acc)))))))
            (cons 'let-values
                  (cons exp-bs (%dm-expand-list (cddr expr) inner depth)))))

         ;; let*-values: expand producers sequentially and extend lex-bound
         ((and (eq? head 'let*-values) (pair? (cdr expr)) (list? (cadr expr)) (pair? (cddr expr)))
          (let loop ((bs (cadr expr)) (cur-lex lex-bound) (acc '()))
            (if (null? bs)
                (cons 'let*-values
                      (cons (reverse acc)
                            (%dm-expand-list (cddr expr) cur-lex depth)))
                (let ((b (car bs)))
                  (if (and (pair? b) (pair? (cdr b)))
                      (let* ((formals (car b))
                             (eb (cons formals (%dm-expand-list (cdr b) cur-lex depth)))
                             (next-lex (%dm-collect-formals formals cur-lex)))
                        (loop (cdr bs) next-lex (cons eb acc)))
                      (loop (cdr bs) cur-lex (cons b acc)))))))

         ;; guard: (guard (var cond-clause ...) body ...)
         ((and (eq? head 'guard)
               (pair? (cdr expr))
               (pair? (cadr expr))
               (symbol? (caadr expr))
               (pair? (cddr expr)))
          (let* ((spec (cadr expr))
                 (gvar (car spec))
                 (gclauses (cdr spec))
                 (inner (%dm-extend-bound (list gvar) lex-bound))
                 (exp-clauses
                  (map (lambda (cl)
                         (if (pair? cl)
                             (if (eq? (car cl) 'else)
                                 (cons 'else (%dm-expand-list (cdr cl) inner depth))
                                 (%dm-expand-list cl inner depth))
                             cl))
                       gclauses)))
            (cons 'guard
                  (cons (cons gvar exp-clauses)
                        (%dm-expand-list (cddr expr) lex-bound depth)))))

         ;; let-syntax / letrec-syntax: preserve transformer specs, shadow syntax names in body
         ((and (or (eq? head 'let-syntax) (eq? head 'letrec-syntax))
               (pair? (cdr expr))
               (list? (cadr expr))
               (pair? (cddr expr)))
          (let* ((bs (cadr expr))
                 (inner (%dm-extend-bound (%dm-binding-vars bs) lex-bound)))
            (cons head
                  (cons bs (%dm-expand-list (cddr expr) inner depth)))))

         ;; General pair / application
         (else
          (cons (%dm-expand head lex-bound depth)
                (%dm-expand-list (cdr expr) lex-bound depth))))))))

(define (r7rs-dm-expand expr)
  (%dm-expand expr '() 0))

(define (%dm-install-macro-def! form env)
  (if (not (and (pair? form) (eq? (car form) 'define-macro) (pair? (cdr form))))
      (error "r7rs-define-macro-loader: malformed define-macro form" form)
      (let ((sig (cadr form))
            (rest (cddr form)))
        (cond
          ((and (pair? sig) (symbol? (car sig)) (pair? rest))
           (let* ((name (car sig))
                  (formals (cdr sig))
                  (lam-expr (cons 'lambda (cons formals rest)))
                  (proc (eval lam-expr env)))
             (if (not (procedure? proc))
                 (error "r7rs-define-macro-loader: define-macro did not produce procedure" name))
             (%dm-register-macro! name proc)
             name))
          ((and (symbol? sig) (pair? rest) (null? (cdr rest)))
           (let ((proc (eval (car rest) env)))
             (if (not (procedure? proc))
                 (error "r7rs-define-macro-loader: define-macro did not produce procedure" sig))
             (%dm-register-macro! sig proc)
             sig))
          (else
           (error "r7rs-define-macro-loader: invalid define-macro syntax" form))))))

(define (%dm-process-forms forms env dump? last-val)
  (let loop ((q forms) (acc last-val))
    (if (null? q)
        acc
        (let ((exp (%dm-expand (car q) '() 0))
              (rest (cdr q)))
          (cond
            ((and (pair? exp) (eq? (car exp) 'define-macro))
             (%dm-install-macro-def! exp env)
             (loop rest acc))
            ((and (pair? exp) (eq? (car exp) 'begin))
             (loop (append (cdr exp) rest) acc))
            (else
             (if dump?
                 (begin
                   (write exp)
                   (newline)
                   (if (and (pair? exp)
                            (memq (car exp) '(define define-values define-syntax define-record-type cond-expand)))
                       (eval exp env))
                   (loop rest exp))
                 (loop rest (eval exp env)))))))))

(define (r7rs-dm-load-file path env dump?)
  (if (or (not (string? path)) (string=? path ""))
      (error "r7rs-define-macro-loader: empty target path" path))
  (let ((port (open-input-file path)))
    (if (not port)
        (error "r7rs-define-macro-loader: cannot open input file" path))
    (let ((forms
           (let rloop ((acc '()))
             (let ((x (read port)))
               (if (eof-object? x)
                   (begin
                     (close-input-port port)
                     (reverse acc))
                   (rloop (cons x acc)))))))
      (%dm-process-forms forms env dump? (if #f #f)))))

(define (%dm-find-after-loader args)
  (let loop ((xs args))
    (cond
      ((null? xs) '())
      ((and (string? (car xs)) (%dm-ends-with? (car xs) "r7rs_define_macro_loader.scm"))
       (cdr xs))
      (else (loop (cdr xs))))))

(define (%dm-resolve-target-and-args)
  (let ((env-target (get-environment-variable "ULISP_LOADER_TARGET"))
        (after-loader (%dm-find-after-loader (command-line))))
    (if (and (string? env-target) (> (string-length env-target) 0))
        (let ((target-args
               (if (and (pair? after-loader) (string=? (car after-loader) "--"))
                   (cdr after-loader)
                   after-loader)))
          (cons env-target (cons env-target target-args)))
        (let ((rem (if (and (pair? after-loader) (string=? (car after-loader) "--"))
                       (cdr after-loader)
                       after-loader)))
          (if (or (null? rem)
                  (not (string? (car rem)))
                  (string=? (car rem) "")
                  (string=? (car rem) "--"))
              #f
              (let* ((t (car rem))
                     (rest (cdr rem))
                     (target-args (if (and (pair? rest) (string=? (car rest) "--"))
                                      (cdr rest)
                                      rest)))
                (cons t (cons t target-args))))))))

(define (%dm-dump-mode?)
  (let ((v (get-environment-variable "ULISP_LOADER_DUMP")))
    (and (string? v)
         (or (string=? v "1") (string=? v "true") (string=? v "yes")))))

(define (%dm-compat-mode?)
  (let ((v (get-environment-variable "ULISP_LOADER_COMPAT")))
    (and (string? v)
         (or (string=? v "1") (string=? v "true") (string=? v "yes")))))

(define (%dm-silent-mode?)
  (let ((v (get-environment-variable "ULISP_LOADER_SILENT")))
    (and (string? v)
         (or (string=? v "1") (string=? v "true") (string=? v "yes")))))

(define (%dm-install-compat-shims! env dump?)
  (for-each
    (lambda (def)
      (if dump?
          (begin
            (write def)
            (newline)))
      (eval def env))
    '((define sys-open #f)
      (define sys-close #f)
      (define sys-dup2 #f)
      (define sys-chmod #f)
      (define (sys-unlink p) (if (file-exists? p) (delete-file p) #f))
      (define (sys-getenv name) (get-environment-variable name))
      (define (%make-vector n) (make-vector n #f))
      (define (fixnum? x) (and (integer? x) (exact? x)))
      (define *dm-compat-gensym-counter* (cons 0 '()))
      (define (gensym . opt)
        (let ((n (+ (car *dm-compat-gensym-counter*) 1))
              (pfx (if (and (pair? opt) (string? (car opt)))
                       (car opt)
                       (if (and (pair? opt) (symbol? (car opt)))
                           (symbol->string (car opt))
                           "g"))))
          (set-car! *dm-compat-gensym-counter* n)
          (string->symbol (string-append pfx "__dm_" (number->string n))))))))

(let ((resolved (%dm-resolve-target-and-args)))
  (if (not resolved)
      (error "r7rs-define-macro-loader: missing target file (set ULISP_LOADER_TARGET or pass script arg)"
             (command-line))
      (let ((target (car resolved))
            (shifted-argv (cdr resolved))
            (env (interaction-environment))
            (dump? (%dm-dump-mode?))
            (silent? (%dm-silent-mode?)))
        (if (not dump?)
            (eval (list 'define (list 'command-line) (list 'quote shifted-argv)) env))
        (if (%dm-compat-mode?)
            (%dm-install-compat-shims! env dump?))
        (let ((res (r7rs-dm-load-file target env dump?)))
          (if (or dump? silent?)
              (begin
                (flush-output-port)
                (exit 0))
              res)))))
