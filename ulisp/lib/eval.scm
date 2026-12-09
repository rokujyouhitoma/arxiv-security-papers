;;; =======================================================================
;;; ULisp Standard Library: Environments, Dynamic Evaluation, and Load
;;; (R7RS-small Section 6.12, Section 6.14, (scheme eval), (scheme repl),
;;;  (scheme load), (scheme r5rs))
;;; Conforms to Issues #716, #717, #718
;;; Traceability: ulisp/docs/ref_r7rs_compliance.md
;;; =======================================================================

;; -----------------------------------------------------------------------
;; §6.12 First-Class Environment Specifier Objects (<environment>)
;; Representation: #(ulisp-env-tag <bindings-box> <macros-box> <parent> <mutable?> <name>)
;; -----------------------------------------------------------------------

(define *r7rs-env-buckets* 1024)

(define (%r7rs-sym-bucket sym)
  (if (symbol? sym)
      (let* ((s (symbol->string sym))
             (len (string-length s)))
        (if (= len 0)
            0
            (let* ((c0 (char->integer (string-ref s 0)))
                   (cm (char->integer (string-ref s (quotient len 2))))
                   (cl (char->integer (string-ref s (- len 1))))
                   (h (+ (* c0 131) (* cm 37) (* cl 17) (* len 7))))
              (modulo h *r7rs-env-buckets*))))
      0))

(define (%r7rs-alist->bucket-vec alist)
  (let ((vec (make-vector *r7rs-env-buckets* '())))
    (let loop ((cur alist))
      (if (null? cur)
          vec
          (let* ((entry (car cur))
                 (sym (car entry))
                 (idx (%r7rs-sym-bucket sym))
                 (bucket (vector-ref vec idx)))
            (if (not (assq sym bucket))
                (vector-set! vec idx (cons (cons sym (cdr entry)) bucket)))
            (loop (cdr cur)))))))

(define (%make-r7rs-env bindings macros parent mutable? name)
  (let ((vec (make-vector 6 #f))
        (b-box (make-vector 1 (%r7rs-alist->bucket-vec bindings)))
        (m-box (make-vector 1 macros)))
    (vector-set! vec 0 'ulisp-env-tag)
    (vector-set! vec 1 b-box)
    (vector-set! vec 2 m-box)
    (vector-set! vec 3 parent)
    (vector-set! vec 4 (if mutable? #t #f))
    (vector-set! vec 5 name)
    vec))

(define (environment? x)
  (and (vector? x)
       (= (vector-length x) 6)
       (eq? (vector-ref x 0) 'ulisp-env-tag)))

(define (%r7rs-env-bindings-box env) (vector-ref env 1))
(define (%r7rs-env-macros-box env)   (vector-ref env 2))
(define (%r7rs-env-parent env)       (vector-ref env 3))
(define (%r7rs-env-mutable? env)     (vector-ref env 4))
(define (%r7rs-env-name env)         (vector-ref env 5))

(define (%r7rs-env-bindings env)
  (vector-ref (%r7rs-env-bindings-box env) 0))

(define (%r7rs-env-macros env)
  (vector-ref (%r7rs-env-macros-box env) 0))

(define (%r7rs-env-find-cell env sym)
  (let ((idx (%r7rs-sym-bucket sym)))
    (let loop ((cur env))
      (if (not cur)
          #f
          (let ((cell (assq sym (vector-ref (%r7rs-env-bindings cur) idx))))
            (if cell
                cell
                (loop (%r7rs-env-parent cur))))))))

(define (%r7rs-env-bound? env sym)
  (if (not (environment? env))
      #f
      (if (%r7rs-env-find-cell env sym)
          #t
          #f)))

(define (%r7rs-env-lookup env sym)
  (if (not (environment? env))
      (error "eval: expected environment specifier" env)
      (let ((cell (%r7rs-env-find-cell env sym)))
        (if cell
            (cdr cell)
            (error "eval: unbound variable" sym)))))

(define (%r7rs-env-define! env sym val)
  (if (not (environment? env))
      (error "define: expected environment specifier" env)
      (if (not (%r7rs-env-mutable? env))
          (error "define: cannot define in immutable environment" sym)
          (let* ((vec (%r7rs-env-bindings env))
                 (idx (%r7rs-sym-bucket sym))
                 (bucket (vector-ref vec idx))
                 (cell (assq sym bucket)))
            (if cell
                (set-cdr! cell val)
                (vector-set! vec idx (cons (cons sym val) bucket)))
            val))))

(define (%r7rs-env-set! env sym val)
  (if (not (environment? env))
      (error "set!: expected environment specifier" env)
      (let ((idx (%r7rs-sym-bucket sym)))
        (let loop ((cur env))
          (if (not cur)
              (error "set!: unbound variable" sym)
              (let* ((vec (%r7rs-env-bindings cur))
                     (cell (assq sym (vector-ref vec idx))))
                (if cell
                    (if (not (%r7rs-env-mutable? cur))
                        (error "set!: cannot mutate binding in immutable environment" sym)
                        (begin
                          (set-cdr! cell val)
                          val))
                    (loop (%r7rs-env-parent cur)))))))))

(define (%r7rs-env-find-macro env sym)
  (let loop ((cur env))
    (if (not cur)
        #f
        (let ((cell (assq sym (%r7rs-env-macros cur))))
          (if cell
              (cdr cell)
              (loop (%r7rs-env-parent cur)))))))

(define (%r7rs-env-define-macro! env sym transformer)
  (if (not (%r7rs-env-mutable? env))
      (error "define-syntax: cannot define macro in immutable environment" sym)
      (let* ((box (%r7rs-env-macros-box env))
             (alist (vector-ref box 0))
             (cell (assq sym alist)))
        (if cell
            (set-cdr! cell transformer)
            (vector-set! box 0 (cons (cons sym transformer) alist)))
        sym)))

;; -----------------------------------------------------------------------
;; First-Class Wrappers for Standard Procedures & Primitives
;; -----------------------------------------------------------------------

(define *eval-apply-sentinel* (cons '%eval-apply-sentinel '()))

(define (%eval-wrap-callable invoke)
  (case-lambda
    (() (invoke '()))
    ((a0) (invoke (cons a0 '())))
    ((a0 a1)
     (if (eq? a0 *eval-apply-sentinel*)
         (invoke a1)
         (invoke (cons a0 (cons a1 '())))))
    ((a0 a1 a2) (invoke (cons a0 (cons a1 (cons a2 '())))))
    ((a0 a1 a2 a3) (invoke (cons a0 (cons a1 (cons a2 (cons a3 '()))))))
    ((a0 a1 a2 a3 a4) (invoke (cons a0 (cons a1 (cons a2 (cons a3 (cons a4 '())))))))
    ((a0 a1 a2 a3 a4 a5) (invoke (cons a0 (cons a1 (cons a2 (cons a3 (cons a4 (cons a5 '()))))))))
    (args (invoke args))))

(define *eval-wrapped-code-ptr*
  (%raw-load (%eval-wrap-callable (lambda (a) a)) -1))

(define (%eval-wrapped-proc? proc)
  (and (procedure? proc)
       (eq? (%raw-load proc -1) *eval-wrapped-code-ptr*)))

(%set-apply-custom-hook!
 (lambda (proc vals)
   (if (%eval-wrapped-proc? proc)
       (cons 'ok (proc *eval-apply-sentinel* vals))
       #f)))

(define %eval-plus
  (%eval-wrap-callable
   (lambda (args)
     (cond
       ((null? args) 0)
       ((null? (cdr args)) (num+ 0 (car args)))
       (else
        (let loop ((acc (car args)) (rs (cdr args)))
          (if (null? rs)
              acc
              (loop (num+ acc (car rs)) (cdr rs)))))))))

(define %eval-minus
  (%eval-wrap-callable
   (lambda (args)
     (cond
       ((null? args) (error "-: expected at least 1 argument"))
       ((null? (cdr args)) (num- (car args)))
       (else
        (let loop ((acc (car args)) (rs (cdr args)))
          (if (null? rs)
              acc
              (loop (num- acc (car rs)) (cdr rs)))))))))

(define %eval-mul
  (%eval-wrap-callable
   (lambda (args)
     (cond
       ((null? args) 1)
       ((null? (cdr args)) (num* 1 (car args)))
       (else
        (let loop ((acc (car args)) (rs (cdr args)))
          (if (null? rs)
              acc
              (loop (num* acc (car rs)) (cdr rs)))))))))

(define %eval-div
  (%eval-wrap-callable
   (lambda (args)
     (cond
       ((null? args) (error "/: expected at least 1 argument"))
       ((null? (cdr args)) (num/ 1 (car args)))
       (else
        (let loop ((acc (car args)) (rs (cdr args)))
          (if (null? rs)
              acc
              (loop (num/ acc (car rs)) (cdr rs)))))))))

(define (%eval-chain-cmp pred)
  (%eval-wrap-callable
   (lambda (args)
     (if (or (null? args) (null? (cdr args)))
         #t
         (let loop ((prev (car args)) (rs (cdr args)))
           (if (null? rs)
               #t
               (if (pred prev (car rs))
                   (loop (car rs) (cdr rs))
                   #f)))))))

(define %eval-num=  (%eval-chain-cmp (lambda (a b) (num= a b))))
(define %eval-num<  (%eval-chain-cmp (lambda (a b) (num< a b))))
(define %eval-num<= (%eval-chain-cmp (lambda (a b) (num<= a b))))
(define %eval-num>  (%eval-chain-cmp (lambda (a b) (num> a b))))
(define %eval-num>= (%eval-chain-cmp (lambda (a b) (num>= a b))))

(define %eval-char=?  (%eval-chain-cmp (lambda (a b) (char=? a b))))
(define %eval-char<?  (%eval-chain-cmp (lambda (a b) (char<? a b))))
(define %eval-char<=? (%eval-chain-cmp (lambda (a b) (char<=? a b))))
(define %eval-char>?  (%eval-chain-cmp (lambda (a b) (char>? a b))))
(define %eval-char>=? (%eval-chain-cmp (lambda (a b) (char>=? a b))))

(define %eval-char-ci=?  (%eval-chain-cmp (lambda (a b) (char-ci=? a b))))
(define %eval-char-ci<?  (%eval-chain-cmp (lambda (a b) (char-ci<? a b))))
(define %eval-char-ci<=? (%eval-chain-cmp (lambda (a b) (char-ci<=? a b))))
(define %eval-char-ci>?  (%eval-chain-cmp (lambda (a b) (char-ci>? a b))))
(define %eval-char-ci>=? (%eval-chain-cmp (lambda (a b) (char-ci>=? a b))))

(define %eval-string=?  (%eval-chain-cmp (lambda (a b) (string=? a b))))
(define %eval-string<?  (%eval-chain-cmp (lambda (a b) (string<? a b))))
(define %eval-string<=? (%eval-chain-cmp (lambda (a b) (string<=? a b))))
(define %eval-string>?  (%eval-chain-cmp (lambda (a b) (string>? a b))))
(define %eval-string>=? (%eval-chain-cmp (lambda (a b) (string>=? a b))))

(define %eval-string-ci=?  (%eval-chain-cmp (lambda (a b) (string-ci=? a b))))
(define %eval-string-ci<?  (%eval-chain-cmp (lambda (a b) (string-ci<? a b))))
(define %eval-string-ci<=? (%eval-chain-cmp (lambda (a b) (string-ci<=? a b))))
(define %eval-string-ci>?  (%eval-chain-cmp (lambda (a b) (string-ci>? a b))))
(define %eval-string-ci>=? (%eval-chain-cmp (lambda (a b) (string-ci>=? a b))))

(define %eval-boolean=? (%eval-chain-cmp (lambda (a b) (boolean=? a b))))
(define %eval-symbol=?  (%eval-chain-cmp (lambda (a b) (symbol=? a b))))

(define %eval-gcd
  (%eval-wrap-callable
   (lambda (args)
     (cond
       ((null? args) 0)
       ((null? (cdr args)) (%math-abs (car args)))
       (else
        (let loop ((acc (car args)) (rs (cdr args)))
          (if (null? rs)
              acc
              (loop (gcd-2 acc (car rs)) (cdr rs)))))))))

(define %eval-lcm
  (%eval-wrap-callable
   (lambda (args)
     (cond
       ((null? args) 1)
       ((null? (cdr args)) (%math-abs (car args)))
       (else
        (let loop ((acc (car args)) (rs (cdr args)))
          (if (null? rs)
              acc
              (loop (lcm-2 acc (car rs)) (cdr rs)))))))))

(define %eval-list
  (%eval-wrap-callable
   (lambda (args) (list-copy args))))

(define %eval-vector
  (%eval-wrap-callable
   (lambda (args) (list->vector args))))

(define %eval-string
  (%eval-wrap-callable
   (lambda (args) (list->string args))))

(define %eval-bytevector
  (%eval-wrap-callable
   (lambda (args)
     (let* ((len (length args))
            (bv (make-bytevector len 0)))
       (let loop ((i 0) (as args))
         (if (null? as)
             bv
             (begin
               (bytevector-u8-set! bv i (car as))
               (loop (+ i 1) (cdr as)))))))))

(define %eval-append
  (%eval-wrap-callable
   (lambda (args)
     (cond
       ((null? args) '())
       ((null? (cdr args)) (car args))
       (else
        (let loop ((acc (car args)) (rs (cdr args)))
          (if (null? rs)
              acc
              (loop (append acc (car rs)) (cdr rs)))))))))

(define %eval-string-append
  (%eval-wrap-callable
   (lambda (args)
     (cond
       ((null? args) "")
       ((null? (cdr args)) (car args))
       (else
        (let loop ((acc (car args)) (rs (cdr args)))
          (if (null? rs)
              acc
              (loop (string-append acc (car rs)) (cdr rs)))))))))

(define %eval-values
  (case-lambda
    (() (values))
    ((a) a)
    ((a b) (values a b))
    ((a b c) (values a b c))
    ((a b c d) (values a b c d))
    ((a b c d e) (values a b c d e))))

(define %eval-error
  (%eval-wrap-callable
   (lambda (args)
     (cond
       ((null? args) (error "error: expected message"))
       ((null? (cdr args)) (error (car args)))
       (else (raise-continuable (cons 'error-object (cons (car args) (cdr args)))))))))

(define (%eval-check-range name len start end)
  (if (or (< start 0) (< end start) (> end len))
      (error "range index out of bounds" name start end len)))

(define (%eval-check-copy! name dst-len at src-len start end)
  (%eval-check-range name src-len start end)
  (if (or (< at 0) (> (+ at (- end start)) dst-len))
      (error "copy destination index out of bounds" name at start end dst-len)))

(define (%eval-equal? a b)
  (cond
    ((eq? a b) #t)
    ((or (boolean? a) (boolean? b) (null? a) (null? b)) #f)
    ((and (%number? a) (%number? b)) (%eqv? a b))
    ((and (string? a) (string? b)) (string=? a b))
    ((and (char? a) (char? b)) (char=? a b))
    ((and (vector? a) (vector? b))
     (let ((len-a (vector-length a))
           (len-b (vector-length b)))
       (if (= len-a len-b)
           (let loop ((i 0))
             (if (= i len-a)
                 #t
                 (if (%eval-equal? (vector-ref a i) (vector-ref b i))
                     (loop (+ i 1))
                     #f)))
           #f)))
    ((and (pair? a) (pair? b))
     (and (%eval-equal? (car a) (car b))
          (%eval-equal? (cdr a) (cdr b))))
    ((and (bytevector? a) (bytevector? b)) (bytevector=? a b))
    (else #f)))

(define %eval-memv
  (lambda (x ls)
    (cond ((null? ls) #f)
          ((eqv? x (car ls)) ls)
          (else (%eval-memv x (cdr ls))))))

(define %eval-member
  (case-lambda
    ((x ls)
     (let loop ((cur ls))
       (cond ((null? cur) #f)
             ((%eval-equal? x (car cur)) cur)
             (else (loop (cdr cur))))))
    ((x ls cmp)
     (let loop ((cur ls))
       (cond ((null? cur) #f)
             ((cmp x (car cur)) cur)
             (else (loop (cdr cur))))))))

(define %eval-assv
  (lambda (x ls)
    (cond ((null? ls) #f)
          ((eqv? x (caar ls)) (car ls))
          (else (%eval-assv x (cdr ls))))))

(define %eval-assoc
  (case-lambda
    ((x ls)
     (let loop ((cur ls))
       (cond ((null? cur) #f)
             ((%eval-equal? x (caar cur)) (car cur))
             (else (loop (cdr cur))))))
    ((x ls cmp)
     (let loop ((cur ls))
       (cond ((null? cur) #f)
             ((cmp x (caar cur)) (car cur))
             (else (loop (cdr cur))))))))

(define %eval-make-list
  (case-lambda
    ((k)
     (if (< k 0) (error "make-list: negative length" k))
     (make-list k))
    ((k fill)
     (if (< k 0) (error "make-list: negative length" k))
     (make-list-fill k fill))))

(define %eval-make-string
  (case-lambda
    ((n)
     (if (< n 0) (error "make-string: negative length" n))
     (make-string n))
    ((n ch)
     (if (< n 0) (error "make-string: negative length" n))
     (let ((s (make-string n)))
       (string-fill-range! s ch 0 n)
       s))))

(define %eval-string->list
  (case-lambda
    ((s) (string->list-range s 0 (string-length s)))
    ((s start)
     (let ((len (string-length s)))
       (%eval-check-range 'string->list len start len)
       (string->list-range s start len)))
    ((s start end)
     (%eval-check-range 'string->list (string-length s) start end)
     (string->list-range s start end))))

(define %eval-string-copy
  (case-lambda
    ((s) (string-copy-range s 0 (string-length s)))
    ((s start)
     (let ((len (string-length s)))
       (%eval-check-range 'string-copy len start len)
       (string-copy-range s start len)))
    ((s start end)
     (%eval-check-range 'string-copy (string-length s) start end)
     (string-copy-range s start end))))

(define %eval-string-copy!
  (case-lambda
    ((to at from)
     (let ((slen (string-length from)))
       (%eval-check-copy! 'string-copy! (string-length to) at slen 0 slen)
       (string-copy-range! to at from 0 slen)))
    ((to at from start)
     (let ((slen (string-length from)))
       (%eval-check-copy! 'string-copy! (string-length to) at slen start slen)
       (string-copy-range! to at from start slen)))
    ((to at from start end)
     (%eval-check-copy! 'string-copy! (string-length to) at (string-length from) start end)
     (string-copy-range! to at from start end))))

(define %eval-string-fill!
  (case-lambda
    ((s fill) (string-fill-range! s fill 0 (string-length s)))
    ((s fill start)
     (let ((len (string-length s)))
       (%eval-check-range 'string-fill! len start len)
       (string-fill-range! s fill start len)))
    ((s fill start end)
     (%eval-check-range 'string-fill! (string-length s) start end)
     (string-fill-range! s fill start end))))

(define %eval-vector->list
  (case-lambda
    ((v) (vector->list-range v 0 (vector-length v)))
    ((v start)
     (let ((len (vector-length v)))
       (%eval-check-range 'vector->list len start len)
       (vector->list-range v start len)))
    ((v start end)
     (%eval-check-range 'vector->list (vector-length v) start end)
     (vector->list-range v start end))))

(define %eval-string->vector
  (case-lambda
    ((s) (string->vector-range s 0 (string-length s)))
    ((s start)
     (let ((len (string-length s)))
       (%eval-check-range 'string->vector len start len)
       (string->vector-range s start len)))
    ((s start end)
     (%eval-check-range 'string->vector (string-length s) start end)
     (string->vector-range s start end))))

(define %eval-vector->string
  (case-lambda
    ((v) (vector->string-range v 0 (vector-length v)))
    ((v start)
     (let ((len (vector-length v)))
       (%eval-check-range 'vector->string len start len)
       (vector->string-range v start len)))
    ((v start end)
     (%eval-check-range 'vector->string (vector-length v) start end)
     (vector->string-range v start end))))

(define %eval-vector-copy
  (case-lambda
    ((v) (vector-copy-range v 0 (vector-length v)))
    ((v start)
     (let ((len (vector-length v)))
       (%eval-check-range 'vector-copy len start len)
       (vector-copy-range v start len)))
    ((v start end)
     (%eval-check-range 'vector-copy (vector-length v) start end)
     (vector-copy-range v start end))))

(define %eval-vector-copy!
  (case-lambda
    ((to at from)
     (let ((slen (vector-length from)))
       (%eval-check-copy! 'vector-copy! (vector-length to) at slen 0 slen)
       (vector-copy-range! to at from 0 slen)))
    ((to at from start)
     (let ((slen (vector-length from)))
       (%eval-check-copy! 'vector-copy! (vector-length to) at slen start slen)
       (vector-copy-range! to at from start slen)))
    ((to at from start end)
     (%eval-check-copy! 'vector-copy! (vector-length to) at (vector-length from) start end)
     (vector-copy-range! to at from start end))))

(define %eval-vector-append
  (case-lambda
    (() (%make-vector 0))
    ((v) (vector-copy-range v 0 (vector-length v)))
    ((v1 v2) (vector-append2 v1 v2))
    ((v1 v2 . rest)
     (let loop ((acc (vector-append2 v1 v2)) (rs rest))
       (if (null? rs)
           acc
           (loop (vector-append2 acc (car rs)) (cdr rs)))))))

(define %eval-vector-fill!
  (case-lambda
    ((v fill) (vector-fill-range! v fill 0 (vector-length v)))
    ((v fill start)
     (let ((len (vector-length v)))
       (%eval-check-range 'vector-fill! len start len)
       (vector-fill-range! v fill start len)))
    ((v fill start end)
     (%eval-check-range 'vector-fill! (vector-length v) start end)
     (vector-fill-range! v fill start end))))

(define %eval-bytevector-copy
  (case-lambda
    ((bv) (bytevector-copy-range bv 0 (bytevector-length bv)))
    ((bv start)
     (let ((len (bytevector-length bv)))
       (%eval-check-range 'bytevector-copy len start len)
       (bytevector-copy-range bv start len)))
    ((bv start end)
     (%eval-check-range 'bytevector-copy (bytevector-length bv) start end)
     (bytevector-copy-range bv start end))))

(define %eval-bytevector-copy!
  (case-lambda
    ((to at from)
     (let ((slen (bytevector-length from)))
       (%eval-check-copy! 'bytevector-copy! (bytevector-length to) at slen 0 slen)
       (bytevector-copy-range! to at from 0 slen)))
    ((to at from start)
     (let ((slen (bytevector-length from)))
       (%eval-check-copy! 'bytevector-copy! (bytevector-length to) at slen start slen)
       (bytevector-copy-range! to at from start slen)))
    ((to at from start end)
     (%eval-check-copy! 'bytevector-copy! (bytevector-length to) at (bytevector-length from) start end)
     (bytevector-copy-range! to at from start end))))

(define %eval-bytevector-append
  (case-lambda
    (() (%make-bytevector 0))
    ((bv) (bytevector-copy-range bv 0 (bytevector-length bv)))
    ((bv1 bv2) (bytevector-append2 bv1 bv2))
    ((bv1 bv2 . rest)
     (let loop ((acc (bytevector-append2 bv1 bv2)) (rs rest))
       (if (null? rs)
           acc
           (loop (bytevector-append2 acc (car rs)) (cdr rs)))))))

(define %eval-utf8->string
  (case-lambda
    ((bv) (utf8->string-range bv 0 (bytevector-length bv)))
    ((bv start)
     (let ((len (bytevector-length bv)))
       (%eval-check-range 'utf8->string len start len)
       (utf8->string-range bv start len)))
    ((bv start end)
     (%eval-check-range 'utf8->string (bytevector-length bv) start end)
     (utf8->string-range bv start end))))

(define %eval-string->utf8
  (case-lambda
    ((s) (string->utf8-range s 0 (string-length s)))
    ((s start)
     (let ((len (string-length s)))
       (%eval-check-range 'string->utf8 len start len)
       (string->utf8-range s start len)))
    ((s start end)
     (%eval-check-range 'string->utf8 (string-length s) start end)
     (string->utf8-range s start end))))

(define (%eval-lists-any-null? lists)
  (cond ((null? lists) #f)
        ((null? (car lists)) #t)
        (else (%eval-lists-any-null? (cdr lists)))))

(define (%eval-lists-cars lists)
  (if (null? lists)
      '()
      (cons (car (car lists)) (%eval-lists-cars (cdr lists)))))

(define (%eval-lists-cdrs lists)
  (if (null? lists)
      '()
      (cons (cdr (car lists)) (%eval-lists-cdrs (cdr lists)))))

(define %eval-map
  (case-lambda
    ((proc ls)
     (let loop ((l ls))
       (if (null? l) '() (cons (proc (car l)) (loop (cdr l))))))
    ((proc l1 l2)
     (let loop ((a l1) (b l2))
       (if (or (null? a) (null? b))
           '()
           (cons (proc (car a) (car b)) (loop (cdr a) (cdr b))))))
    ((proc l1 l2 . rest)
     (let loop ((ls (cons l1 (cons l2 rest))))
       (if (%eval-lists-any-null? ls)
           '()
           (cons (apply proc (%eval-lists-cars ls))
                 (loop (%eval-lists-cdrs ls))))))))

(define %eval-for-each
  (case-lambda
    ((proc ls)
     (let loop ((l ls))
       (if (null? l) 63 (begin (proc (car l)) (loop (cdr l))))))
    ((proc l1 l2)
     (let loop ((a l1) (b l2))
       (if (or (null? a) (null? b))
           63
           (begin (proc (car a) (car b)) (loop (cdr a) (cdr b))))))
    ((proc l1 l2 . rest)
     (let loop ((ls (cons l1 (cons l2 rest))))
       (if (%eval-lists-any-null? ls)
           63
           (begin
             (apply proc (%eval-lists-cars ls))
             (loop (%eval-lists-cdrs ls))))))))

(define (%eval-strings-min-len strs)
  (let loop ((cur (cdr strs)) (m (string-length (car strs))))
    (if (null? cur)
        m
        (let ((l (string-length (car cur))))
          (loop (cdr cur) (if (< l m) l m))))))

(define (%eval-strings-ref-args strs i)
  (if (null? strs)
      '()
      (cons (string-ref (car strs) i) (%eval-strings-ref-args (cdr strs) i))))

(define %eval-string-map
  (case-lambda
    ((proc s)
     (let* ((len (string-length s))
            (res (make-string len)))
       (let loop ((i 0))
         (if (< i len)
             (begin (string-set! res i (proc (string-ref s i))) (loop (+ i 1)))
             res))))
    ((proc s1 s2)
     (let* ((l1 (string-length s1))
            (l2 (string-length s2))
            (len (if (< l1 l2) l1 l2))
            (res (make-string len)))
       (let loop ((i 0))
         (if (< i len)
             (begin (string-set! res i (proc (string-ref s1 i) (string-ref s2 i))) (loop (+ i 1)))
             res))))
    ((proc s1 s2 . rest)
     (let* ((strs (cons s1 (cons s2 rest)))
            (len (%eval-strings-min-len strs))
            (res (make-string len)))
       (let loop ((i 0))
         (if (< i len)
             (begin
               (string-set! res i (apply proc (%eval-strings-ref-args strs i)))
               (loop (+ i 1)))
             res))))))

(define %eval-string-for-each
  (case-lambda
    ((proc s)
     (let ((len (string-length s)))
       (let loop ((i 0))
         (if (< i len)
             (begin (proc (string-ref s i)) (loop (+ i 1)))
             63))))
    ((proc s1 s2)
     (let* ((l1 (string-length s1))
            (l2 (string-length s2))
            (len (if (< l1 l2) l1 l2)))
       (let loop ((i 0))
         (if (< i len)
             (begin (proc (string-ref s1 i) (string-ref s2 i)) (loop (+ i 1)))
             63))))
    ((proc s1 s2 . rest)
     (let* ((strs (cons s1 (cons s2 rest)))
            (len (%eval-strings-min-len strs)))
       (let loop ((i 0))
         (if (< i len)
             (begin
               (apply proc (%eval-strings-ref-args strs i))
               (loop (+ i 1)))
             63))))))

(define (%eval-vectors-min-len vecs)
  (let loop ((cur (cdr vecs)) (m (vector-length (car vecs))))
    (if (null? cur)
        m
        (let ((l (vector-length (car cur))))
          (loop (cdr cur) (if (< l m) l m))))))

(define (%eval-vectors-ref-args vecs i)
  (if (null? vecs)
      '()
      (cons (vector-ref (car vecs) i) (%eval-vectors-ref-args (cdr vecs) i))))

(define %eval-vector-map
  (case-lambda
    ((proc v)
     (let* ((len (vector-length v))
            (res (%make-vector len)))
       (let loop ((i 0))
         (if (< i len)
             (begin (vector-set! res i (proc (vector-ref v i))) (loop (+ i 1)))
             res))))
    ((proc v1 v2)
     (let* ((l1 (vector-length v1))
            (l2 (vector-length v2))
            (len (if (< l1 l2) l1 l2))
            (res (%make-vector len)))
       (let loop ((i 0))
         (if (< i len)
             (begin (vector-set! res i (proc (vector-ref v1 i) (vector-ref v2 i))) (loop (+ i 1)))
             res))))
    ((proc v1 v2 . rest)
     (let* ((vecs (cons v1 (cons v2 rest)))
            (len (%eval-vectors-min-len vecs))
            (res (%make-vector len)))
       (let loop ((i 0))
         (if (< i len)
             (begin
               (vector-set! res i (apply proc (%eval-vectors-ref-args vecs i)))
               (loop (+ i 1)))
             res))))))

(define %eval-vector-for-each
  (case-lambda
    ((proc v)
     (let ((len (vector-length v)))
       (let loop ((i 0))
         (if (< i len)
             (begin (proc (vector-ref v i)) (loop (+ i 1)))
             63))))
    ((proc v1 v2)
     (let* ((l1 (vector-length v1))
            (l2 (vector-length v2))
            (len (if (< l1 l2) l1 l2)))
       (let loop ((i 0))
         (if (< i len)
             (begin (proc (vector-ref v1 i) (vector-ref v2 i)) (loop (+ i 1)))
             63))))
    ((proc v1 v2 . rest)
     (let* ((vecs (cons v1 (cons v2 rest)))
            (len (%eval-vectors-min-len vecs)))
       (let loop ((i 0))
         (if (< i len)
             (begin
               (apply proc (%eval-vectors-ref-args vecs i))
               (loop (+ i 1)))
             63))))))

(define %eval-read-char
  (case-lambda
    (() (read-char))
    ((p) (read-char p))))

(define %eval-peek-char
  (case-lambda
    (() (peek-char))
    ((p) (peek-char p))))

(define %eval-read-line
  (case-lambda
    (() (%r7rs-port-read-line (current-input-port)))
    ((p) (%r7rs-port-read-line p))))

(define %eval-char-ready?
  (case-lambda
    (() (char-ready?))
    ((p) (char-ready? p))))

(define %eval-read-u8
  (case-lambda
    (() (read-u8))
    ((p) (read-u8 p))))

(define %eval-peek-u8
  (case-lambda
    (() (peek-u8))
    ((p) (peek-u8 p))))

(define %eval-u8-ready?
  (case-lambda
    (() (u8-ready?))
    ((p) (u8-ready? p))))

(define %eval-write-char
  (case-lambda
    ((c) (write-char c))
    ((c p) (write-char c p))))

(define %eval-read-string
  (case-lambda
    ((k)
     (if (< k 0) (error "read-string: negative length" k))
     (port-read-string k (current-input-port)))
    ((k p)
     (if (< k 0) (error "read-string: negative length" k))
     (port-read-string k p))))

(define %eval-write-string
  (case-lambda
    ((s) (port-write-string-range s (current-output-port) 0 (string-length s)))
    ((s p) (port-write-string-range s p 0 (string-length s)))
    ((s p start)
     (let ((len (string-length s)))
       (%eval-check-range 'write-string len start len)
       (port-write-string-range s p start len)))
    ((s p start end)
     (%eval-check-range 'write-string (string-length s) start end)
     (port-write-string-range s p start end))))

(define %eval-read-bytevector
  (case-lambda
    ((k)
     (if (< k 0) (error "read-bytevector: negative length" k))
     (port-read-bytevector k (current-input-port)))
    ((k p)
     (if (< k 0) (error "read-bytevector: negative length" k))
     (port-read-bytevector k p))))

(define %eval-read-bytevector!
  (case-lambda
    ((bv)
     (port-read-bytevector! bv (current-input-port) 0 (bytevector-length bv)))
    ((bv p)
     (port-read-bytevector! bv p 0 (bytevector-length bv)))
    ((bv p start)
     (let ((len (bytevector-length bv)))
       (%eval-check-range 'read-bytevector! len start len)
       (port-read-bytevector! bv p start len)))
    ((bv p start end)
     (%eval-check-range 'read-bytevector! (bytevector-length bv) start end)
     (port-read-bytevector! bv p start end))))

(define %eval-write-bytevector
  (case-lambda
    ((bv) (port-write-bytevector-range bv (current-output-port) 0 (bytevector-length bv)))
    ((bv p) (port-write-bytevector-range bv p 0 (bytevector-length bv)))
    ((bv p start)
     (let ((len (bytevector-length bv)))
       (%eval-check-range 'write-bytevector len start len)
       (port-write-bytevector-range bv p start len)))
    ((bv p start end)
     (%eval-check-range 'write-bytevector (bytevector-length bv) start end)
     (port-write-bytevector-range bv p start end))))

(define %eval-write-u8
  (case-lambda
    ((b) (write-u8 b))
    ((b p) (write-u8 b p))))

(define %eval-flush-output-port
  (case-lambda
    (() (flush-output-port))
    ((p) (flush-output-port p))))

(define %eval-read
  (case-lambda
    (() (read))
    ((p) (read p))))

(define %eval-string->number
  (case-lambda
    ((s) (string->number s))
    ((s r) (string->number s r))))

(define %eval-make-parameter
  (case-lambda
    ((init) (make-parameter-1 init))
    ((init conv) (make-parameter-2 init conv))))

;; -----------------------------------------------------------------------
;; Standard Library Export Catalog for `(environment ...)`
;; -----------------------------------------------------------------------

(define *r7rs-core-syntax-markers*
  (list
    (cons 'quote 'core-syntax)
    (cons 'quasiquote 'core-syntax)
    (cons 'unquote 'core-syntax)
    (cons 'unquote-splicing 'core-syntax)
    (cons 'lambda 'core-syntax)
    (cons 'if 'core-syntax)
    (cons 'set! 'core-syntax)
    (cons 'begin 'core-syntax)
    (cons 'cond 'core-syntax)
    (cons 'and 'core-syntax)
    (cons 'or 'core-syntax)
    (cons 'case 'core-syntax)
    (cons 'let 'core-syntax)
    (cons 'let* 'core-syntax)
    (cons 'letrec 'core-syntax)
    (cons 'letrec* 'core-syntax)
    (cons 'let-values 'core-syntax)
    (cons 'let*-values 'core-syntax)
    (cons 'define 'core-syntax)
    (cons 'define-values 'core-syntax)
    (cons 'define-syntax 'core-syntax)
    (cons 'let-syntax 'core-syntax)
    (cons 'letrec-syntax 'core-syntax)
    (cons 'syntax-rules 'core-syntax)
    (cons 'do 'core-syntax)
    (cons 'when 'core-syntax)
    (cons 'unless 'core-syntax)
    (cons 'parameterize 'core-syntax)
    (cons 'guard 'core-syntax)
    (cons 'cond-expand 'core-syntax)
    (cons 'define-record-type 'core-syntax)
    (cons 'delay 'core-syntax)
    (cons 'delay-force 'core-syntax)))

(define (%build-scheme-base-numeric-1)
  (list
    ;; Numeric operations
    (cons '+ %eval-plus)
    (cons '- %eval-minus)
    (cons '* %eval-mul)
    (cons '/ %eval-div)
    (cons '= %eval-num=)
    (cons '< %eval-num<)
    (cons '<= %eval-num<=)
    (cons '> %eval-num>)
    (cons '>= %eval-num>=)
    (cons 'number? (lambda (x) (number? x)))
    (cons 'complex? (lambda (x) (complex? x)))
    (cons 'real? (lambda (x) (real? x)))
    (cons 'rational? (lambda (x) (rational? x)))
    (cons 'integer? (lambda (x) (integer? x)))
    (cons 'exact? (lambda (x) (exact? x)))
    (cons 'inexact? (lambda (x) (inexact? x)))
    (cons 'exact-integer? exact-integer?)
    (cons 'exact exact)
    (cons 'inexact inexact)
    (cons 'zero? (lambda (x) (num= x 0)))
    (cons 'positive? (lambda (x) (num> x 0)))
    (cons 'negative? (lambda (x) (num< x 0)))
    (cons 'odd? (lambda (x) (not (= (modulo x 2) 0))))
    (cons 'even? (lambda (x) (= (modulo x 2) 0)))
    (cons 'max max)
  ))

(define (%build-scheme-base-numeric-2)
  (list
    (cons 'min min)
    (cons 'abs (lambda (x) (if (num< x 0) (num- x) x)))
    (cons 'quotient (lambda (a b) (quotient a b)))
    (cons 'remainder remainder)
    (cons 'modulo (lambda (a b) (modulo a b)))
    (cons 'floor/ floor/)
    (cons 'floor-quotient floor-quotient)
    (cons 'floor-remainder floor-remainder)
    (cons 'truncate/ truncate/)
    (cons 'truncate-quotient truncate-quotient)
    (cons 'truncate-remainder truncate-remainder)
    (cons 'gcd %eval-gcd)
    (cons 'lcm %eval-lcm)
    (cons 'numerator numerator)
    (cons 'denominator denominator)
    (cons 'floor floor)
    (cons 'ceiling ceiling)
    (cons 'truncate truncate)
    (cons 'round round)
    (cons 'rationalize rationalize)
    (cons 'square square)
    (cons 'exact-integer-sqrt exact-integer-sqrt)
    (cons 'expt expt)
    (cons 'number->string number->string)
    (cons 'string->number %eval-string->number)
    ;; Booleans & Equivalence
  ))

(define (%build-scheme-base-bool-pair)
  (list
    (cons 'not (lambda (x) (not x)))
    (cons 'boolean? (lambda (x) (boolean? x)))
    (cons 'boolean=? %eval-boolean=?)
    (cons 'eq? (lambda (a b) (eq? a b)))
    (cons 'eqv? (lambda (a b) (eqv? a b)))
    (cons 'equal? %eval-equal?)
    ;; Pairs & Lists
    (cons 'pair? (lambda (x) (pair? x)))
    (cons 'cons (lambda (a b) (cons a b)))
    (cons 'car (lambda (x) (car x)))
    (cons 'cdr (lambda (x) (cdr x)))
    (cons 'set-car! (lambda (p v) (set-car! p v)))
    (cons 'set-cdr! (lambda (p v) (set-cdr! p v)))
    (cons 'caar caar)
    (cons 'cadr cadr)
    (cons 'cdar cdar)
    (cons 'cddr cddr)
    (cons 'null? (lambda (x) (null? x)))
    (cons 'list? list?)
    (cons 'make-list %eval-make-list)
    (cons 'list %eval-list)
  ))

(define (%build-scheme-base-list)
  (list
    (cons 'length length)
    (cons 'append %eval-append)
    (cons 'reverse reverse)
    (cons 'list-tail list-tail)
    (cons 'list-ref list-ref)
    (cons 'list-set! list-set!)
    (cons 'list-copy list-copy)
    (cons 'memq memq)
    (cons 'memv %eval-memv)
    (cons 'member %eval-member)
    (cons 'assq assq)
    (cons 'assv %eval-assv)
    (cons 'assoc %eval-assoc)
    ;; Symbols
  ))

(define (%build-scheme-base-sym-char)
  (list
    (cons 'symbol? (lambda (x) (symbol? x)))
    (cons 'symbol=? %eval-symbol=?)
    (cons 'symbol->string (lambda (s) (symbol->string s)))
    (cons 'string->symbol (lambda (s) (string->symbol s)))
    ;; Characters
    (cons 'char? (lambda (x) (char? x)))
    (cons 'char=? %eval-char=?)
    (cons 'char<? %eval-char<?)
    (cons 'char>? %eval-char>?)
    (cons 'char<=? %eval-char<=?)
    (cons 'char>=? %eval-char>=?)
    (cons 'char->integer (lambda (c) (char->integer c)))
    (cons 'integer->char (lambda (n) (integer->char n)))
    ;; Strings
  ))

(define (%build-scheme-base-string)
  (list
    (cons 'string? (lambda (x) (string? x)))
    (cons 'make-string %eval-make-string)
    (cons 'string %eval-string)
    (cons 'string-length (lambda (s) (%utf8-string-length s)))
    (cons 'string-ref (lambda (s i) (%utf8-string-ref s i)))
    (cons 'string-set! (lambda (s i c) (string-set! s i c)))
    (cons 'string=? %eval-string=?)
    (cons 'string<? %eval-string<?)
    (cons 'string>? %eval-string>?)
    (cons 'string<=? %eval-string<=?)
    (cons 'string>=? %eval-string>=?)
    (cons 'string->list %eval-string->list)
    (cons 'list->string list->string)
    (cons 'substring substring)
    (cons 'string-append %eval-string-append)
    (cons 'string-copy %eval-string-copy)
    (cons 'string-copy! %eval-string-copy!)
    (cons 'string-fill! %eval-string-fill!)
    ;; Vectors
  ))

(define (%build-scheme-base-vector)
  (list
    (cons 'vector? (lambda (x) (vector? x)))
    (cons 'make-vector
          (case-lambda
            ((k)
             (if (< k 0) (error "make-vector: negative length" k))
             (make-vector k #f))
            ((k fill)
             (if (< k 0) (error "make-vector: negative length" k))
             (make-vector k fill))))
    (cons 'vector %eval-vector)
    (cons 'vector-length (lambda (v) (vector-length v)))
    (cons 'vector-ref (lambda (v i) (vector-ref v i)))
    (cons 'vector-set! (lambda (v i x) (vector-set! v i x)))
    (cons 'vector->list %eval-vector->list)
    (cons 'list->vector list->vector)
    (cons 'vector->string %eval-vector->string)
    (cons 'string->vector %eval-string->vector)
    (cons 'vector-copy %eval-vector-copy)
    (cons 'vector-copy! %eval-vector-copy!)
    (cons 'vector-append %eval-vector-append)
    (cons 'vector-fill! %eval-vector-fill!)
    ;; Bytevectors
    (cons 'bytevector? (lambda (x) (bytevector? x)))
    (cons 'make-bytevector
          (case-lambda
            ((k)
             (if (< k 0) (error "make-bytevector: negative length" k))
             (make-bytevector k 0))
            ((k byte)
             (if (< k 0) (error "make-bytevector: negative length" k))
             (make-bytevector k byte))))
    (cons 'bytevector %eval-bytevector)
    (cons 'bytevector-length (lambda (bv) (bytevector-length bv)))
    (cons 'bytevector-u8-ref (lambda (bv i) (bytevector-u8-ref bv i)))
    (cons 'bytevector-u8-set! (lambda (bv i b) (bytevector-u8-set! bv i b)))
    (cons 'bytevector-copy %eval-bytevector-copy)
    (cons 'bytevector-copy! %eval-bytevector-copy!)
    (cons 'bytevector-append %eval-bytevector-append)
    (cons 'utf8->string %eval-utf8->string)
    (cons 'string->utf8 %eval-string->utf8)
    ;; Control features
  ))

(define (%build-scheme-base-control)
  (list
    (cons 'procedure? (lambda (x) (procedure? x)))
    (cons 'apply apply)
    (cons 'map %eval-map)
    (cons 'string-map %eval-string-map)
    (cons 'vector-map %eval-vector-map)
    (cons 'for-each %eval-for-each)
    (cons 'string-for-each %eval-string-for-each)
    (cons 'vector-for-each %eval-vector-for-each)
    (cons 'call-with-current-continuation call-with-current-continuation)
    (cons 'call/cc call/cc)
    (cons 'values %eval-values)
    (cons 'call-with-values (lambda (prod cons-fn) (call-with-values prod cons-fn)))
    (cons 'dynamic-wind dynamic-wind)
    ;; Exceptions & Parameters
    (cons 'with-exception-handler with-exception-handler)
    (cons 'raise %r7rs-raise)
    (cons 'raise-continuable raise-continuable)
    (cons 'error %eval-error)
    (cons 'error-object? error-object?)
    (cons 'error-object-message error-object-message)
    (cons 'error-object-irritants error-object-irritants)
    (cons 'read-error? read-error?)
    (cons 'file-error? file-error?)
    (cons 'make-parameter %eval-make-parameter)
    ;; Ports & I/O
  ))

(define (%build-scheme-base-io-1)
  (list
    (cons 'port? port?)
    (cons 'input-port? input-port?)
    (cons 'output-port? output-port?)
    (cons 'textual-port? textual-port?)
    (cons 'binary-port? binary-port?)
    (cons 'input-port-open? input-port-open?)
    (cons 'output-port-open? output-port-open?)
    (cons 'current-input-port current-input-port)
    (cons 'current-output-port current-output-port)
    (cons 'current-error-port current-error-port)
    (cons 'close-port close-port)
    (cons 'close-input-port close-input-port)
    (cons 'close-output-port close-output-port)
    (cons 'open-input-string open-input-string)
    (cons 'open-output-string open-output-string)
    (cons 'get-output-string get-output-string)
    (cons 'open-input-bytevector open-input-bytevector)
  ))

(define (%build-scheme-base-io-2)
  (list
    (cons 'open-output-bytevector open-output-bytevector)
    (cons 'get-output-bytevector get-output-bytevector)
    (cons 'read-char %eval-read-char)
    (cons 'peek-char %eval-peek-char)
    (cons 'read-line %eval-read-line)
    (cons 'read-string %eval-read-string)
    (cons 'eof-object? (lambda (x) (eof-object? x)))
    (cons 'eof-object (lambda () (eof-object)))
    (cons 'char-ready? %eval-char-ready?)
    (cons 'read-u8 %eval-read-u8)
    (cons 'peek-u8 %eval-peek-u8)
    (cons 'u8-ready? %eval-u8-ready?)
    (cons 'read-bytevector %eval-read-bytevector)
    (cons 'read-bytevector! %eval-read-bytevector!)
    (cons 'newline newline)
    (cons 'write-char %eval-write-char)
    (cons 'write-string %eval-write-string)
    (cons 'write-u8 %eval-write-u8)
    (cons 'write-bytevector %eval-write-bytevector)
    (cons 'flush-output-port %eval-flush-output-port)
    (cons 'features features)
  ))

(define (%build-scheme-base-bindings)
  (append (%build-scheme-base-numeric-1)
          (append (%build-scheme-base-numeric-2)
          (append (%build-scheme-base-bool-pair)
          (append (%build-scheme-base-list)
          (append (%build-scheme-base-sym-char)
          (append (%build-scheme-base-string)
          (append (%build-scheme-base-vector)
          (append (%build-scheme-base-control)
          (append (%build-scheme-base-io-1)
          (%build-scheme-base-io-2)))))))))))

(define (%build-scheme-inexact-bindings)
  (list
    (cons 'acos acos)
    (cons 'asin asin)
    (cons 'atan atan)
    (cons 'cos cos)
    (cons 'exp exp)
    (cons 'finite? finite?)
    (cons 'infinite? infinite?)
    (cons 'log log)
    (cons 'nan? nan?)
    (cons 'sin sin)
    (cons 'sqrt sqrt)
    (cons 'tan tan)))

(define (%build-scheme-complex-bindings)
  (list
    (cons 'angle angle)
    (cons 'imag-part imag-part)
    (cons 'magnitude magnitude)
    (cons 'make-polar make-polar)
    (cons 'make-rectangular make-rectangular)
    (cons 'real-part real-part)))

(define (%build-scheme-char-bindings)
  (list
    (cons 'char-alphabetic? char-alphabetic?)
    (cons 'char-ci<=? %eval-char-ci<=?)
    (cons 'char-ci<? %eval-char-ci<?)
    (cons 'char-ci=? %eval-char-ci=?)
    (cons 'char-ci>=? %eval-char-ci>=?)
    (cons 'char-ci>? %eval-char-ci>?)
    (cons 'char-downcase char-downcase)
    (cons 'char-foldcase char-foldcase)
    (cons 'char-lower-case? char-lower-case?)
    (cons 'char-numeric? char-numeric?)
    (cons 'char-upcase char-upcase)
    (cons 'char-upper-case? char-upper-case?)
    (cons 'char-whitespace? char-whitespace?)
    (cons 'digit-value digit-value)
    (cons 'string-ci<=? %eval-string-ci<=?)
    (cons 'string-ci<? %eval-string-ci<?)
    (cons 'string-ci=? %eval-string-ci=?)
    (cons 'string-ci>=? %eval-string-ci>=?)
    (cons 'string-ci>? %eval-string-ci>?)
    (cons 'string-downcase string-downcase)
    (cons 'string-foldcase string-foldcase)
    (cons 'string-upcase string-upcase)))

(define (%build-scheme-cxr-bindings)
  (list
    (cons 'caaaar (lambda (x) (car (car (car (car x))))))
    (cons 'caaadr (lambda (x) (car (car (car (cdr x))))))
    (cons 'caaar  (lambda (x) (car (car (car x)))))
    (cons 'caadar (lambda (x) (car (car (cdr (car x))))))
    (cons 'caaddr (lambda (x) (car (car (cdr (cdr x))))))
    (cons 'caadr  (lambda (x) (car (car (cdr x)))))
    (cons 'cadaar (lambda (x) (car (cdr (car (car x))))))
    (cons 'cadadr (lambda (x) (car (cdr (car (cdr x))))))
    (cons 'cadar  (lambda (x) (car (cdr (car x)))))
    (cons 'caddar (lambda (x) (car (cdr (cdr (car x))))))
    (cons 'cadddr (lambda (x) (car (cdr (cdr (cdr x))))))
    (cons 'caddr  caddr)
    (cons 'cdaaar (lambda (x) (cdr (car (car (car x))))))
    (cons 'cdaadr (lambda (x) (cdr (car (car (cdr x))))))
    (cons 'cdaar  (lambda (x) (cdr (car (car x)))))
    (cons 'cdadar (lambda (x) (cdr (car (cdr (car x))))))
    (cons 'cdaddr (lambda (x) (cdr (car (cdr (cdr x))))))
    (cons 'cdadr  (lambda (x) (cdr (car (cdr x)))))
    (cons 'cddaar (lambda (x) (cdr (cdr (car (car x))))))
    (cons 'cddadr (lambda (x) (cdr (cdr (car (cdr x))))))
    (cons 'cddar  (lambda (x) (cdr (cdr (car x)))))
    (cons 'cdddar (lambda (x) (cdr (cdr (cdr (car x))))))
    (cons 'cddddr (lambda (x) (cdr (cdr (cdr (cdr x))))))
    (cons 'cdddr  cdddr)))

(define (%build-scheme-lazy-bindings)
  (list
    (cons 'delay 'core-syntax)
    (cons 'delay-force 'core-syntax)
    (cons '%%make-promise %%make-promise)
    (cons 'force force)
    (cons 'make-promise make-promise)
    (cons 'promise? promise?)))

(define (%build-scheme-file-bindings)
  (list
    (cons 'call-with-input-file call-with-input-file)
    (cons 'call-with-output-file call-with-output-file)
    (cons 'delete-file delete-file)
    (cons 'file-exists? file-exists?)
    (cons 'open-binary-input-file
          (lambda (fn)
            (or (open-binary-input-file fn)
                (raise (list 'file-error "open-binary-input-file: failed to open file" fn)))))
    (cons 'open-binary-output-file open-binary-output-file)
    (cons 'open-input-file
          (lambda (fn)
            (or (open-input-file fn)
                (raise (list 'file-error "open-input-file: failed to open file" fn)))))
    (cons 'open-output-file open-output-file)
    (cons 'with-input-from-file with-input-from-file)
    (cons 'with-output-to-file with-output-to-file)))

(define (%build-scheme-process-context-bindings)
  (list
    (cons 'command-line command-line)
    (cons 'emergency-exit emergency-exit)
    (cons 'exit exit)
    (cons 'get-environment-variable get-environment-variable)
    (cons 'get-environment-variables get-environment-variables)))

(define (%build-scheme-read-bindings)
  (list
    (cons 'read %eval-read)))

(define (%build-scheme-write-bindings)
  (list
    (cons 'display display)
    (cons 'write write)
    (cons 'write-shared write-shared)
    (cons 'write-simple write-simple)))

(define (%build-scheme-time-bindings)
  (list
    (cons 'current-jiffy current-jiffy)
    (cons 'current-second current-second)
    (cons 'jiffies-per-second jiffies-per-second)))

(define (%build-scheme-case-lambda-bindings)
  (list
    (cons 'case-lambda 'core-syntax)))

;; Forward-referenced wrappers for eval / load / environments
(define (%build-scheme-eval-bindings)
  (list
    (cons 'eval (case-lambda
                  ((expr) (eval expr))
                  ((expr env) (eval expr env))))
    (cons 'environment (case-lambda (specs (apply environment specs))))))

(define (%build-scheme-repl-bindings)
  (list
    (cons 'interaction-environment (lambda () (interaction-environment)))))

(define (%build-scheme-load-bindings)
  (list
    (cons 'load (case-lambda
                  ((filename) (load filename))
                  ((filename env) (load filename env))))))

(define (%build-scheme-r5rs-bindings)
  (let* ((b1 (append (%build-scheme-base-bindings) (%build-scheme-inexact-bindings)))
         (b2 (append b1 (%build-scheme-complex-bindings)))
         (b3 (append b2 (%build-scheme-char-bindings)))
         (b4 (append b3 (%build-scheme-cxr-bindings)))
         (b5 (append b4 (%build-scheme-lazy-bindings)))
         (b6 (append b5 (%build-scheme-file-bindings)))
         (b7 (append b6 (%build-scheme-read-bindings)))
         (b8 (append b7 (%build-scheme-write-bindings)))
         (b9 (append b8 (%build-scheme-eval-bindings)))
         (b10 (append b9 (%build-scheme-repl-bindings)))
         (b11 (append b10 (%build-scheme-load-bindings))))
    (append b11
      (list
        (cons 'exact->inexact exact->inexact)
        (cons 'inexact->exact inexact->exact)
        (cons 'null-environment (lambda (v) (null-environment v)))
        (cons 'scheme-report-environment (lambda (v) (scheme-report-environment v)))))))

(define (%lookup-library-exports lib-name)
  (cond
    ((equal? lib-name '(scheme base))
     (append *r7rs-core-syntax-markers* (%build-scheme-base-bindings)))
    ((equal? lib-name '(scheme inexact))
     (%build-scheme-inexact-bindings))
    ((equal? lib-name '(scheme complex))
     (%build-scheme-complex-bindings))
    ((equal? lib-name '(scheme char))
     (%build-scheme-char-bindings))
    ((equal? lib-name '(scheme cxr))
     (%build-scheme-cxr-bindings))
    ((equal? lib-name '(scheme lazy))
     (%build-scheme-lazy-bindings))
    ((equal? lib-name '(scheme file))
     (%build-scheme-file-bindings))
    ((equal? lib-name '(scheme process-context))
     (%build-scheme-process-context-bindings))
    ((equal? lib-name '(scheme read))
     (%build-scheme-read-bindings))
    ((equal? lib-name '(scheme write))
     (%build-scheme-write-bindings))
    ((equal? lib-name '(scheme time))
     (%build-scheme-time-bindings))
    ((equal? lib-name '(scheme case-lambda))
     (%build-scheme-case-lambda-bindings))
    ((equal? lib-name '(scheme eval))
     (%build-scheme-eval-bindings))
    ((equal? lib-name '(scheme repl))
     (%build-scheme-repl-bindings))
    ((equal? lib-name '(scheme load))
     (%build-scheme-load-bindings))
    ((equal? lib-name '(scheme r5rs))
     (append *r7rs-core-syntax-markers* (%build-scheme-r5rs-bindings)))
    ((or (equal? lib-name '(scheme box)) (equal? lib-name '(srfi 111)))
     (list (cons 'box box) (cons 'box? box?) (cons 'unbox unbox) (cons 'set-box! set-box!)))
    ((or (equal? lib-name '(scheme comparator)) (equal? lib-name '(srfi 128)))
     (list (cons 'comparator? (lambda (x) (comparator? x)))
           (cons 'make-comparator make-comparator)
           (cons 'make-default-comparator make-default-comparator)
           (cons '=? =?)
           (cons '<? <?)
           (cons '<=? <=?)
           (cons '>? >?)
           (cons '>=? >=?)))
    (else
     (error "environment: unknown library specifier" lib-name))))

;; -----------------------------------------------------------------------
;; Import Set Modifiers: only, except, prefix, rename
;; -----------------------------------------------------------------------

(define (%resolve-import-set spec)
  (if (not (pair? spec))
      (error "environment: malformed import set" spec)
      (let ((head (car spec)))
        (cond
          ((eq? head 'only)
           (let ((base (%resolve-import-set (cadr spec)))
                 (ids (cddr spec)))
             (let loop ((ids-left ids) (acc '()))
               (if (null? ids-left)
                   (reverse acc)
                   (let* ((id (car ids-left))
                          (cell (assq id base)))
                     (if (not cell)
                         (error "environment (only): identifier not exported by import set" id)
                         (loop (cdr ids-left) (cons cell acc))))))))
          ((eq? head 'except)
           (let ((base (%resolve-import-set (cadr spec)))
                 (ids (cddr spec)))
             (let check-ids ((rem ids))
               (if (pair? rem)
                   (if (not (assq (car rem) base))
                       (error "environment (except): identifier not exported by import set" (car rem))
                       (check-ids (cdr rem)))))
             (let loop ((bs base) (acc '()))
               (if (null? bs)
                   (reverse acc)
                   (if (memq (caar bs) ids)
                       (loop (cdr bs) acc)
                       (loop (cdr bs) (cons (car bs) acc)))))))
          ((eq? head 'prefix)
           (if (or (null? (cdr spec)) (null? (cddr spec)) (not (symbol? (caddr spec))))
               (error "environment (prefix): malformed prefix import set" spec)
               (let ((base (%resolve-import-set (cadr spec)))
                     (pref-str (symbol->string (caddr spec))))
                 (let loop ((bs base) (acc '()))
                   (if (null? bs)
                       (reverse acc)
                       (let* ((old-sym (caar bs))
                              (new-sym (string->symbol (string-append pref-str (symbol->string old-sym)))))
                         (loop (cdr bs) (cons (cons new-sym (cdar bs)) acc))))))))
          ((eq? head 'rename)
           (let ((base (%resolve-import-set (cadr spec)))
                 (pairs (cddr spec)))
             (let check-pairs ((ps pairs))
               (if (pair? ps)
                   (let ((p (car ps)))
                     (if (or (not (pair? p)) (null? (cdr p)) (not (assq (car p) base)))
                         (error "environment (rename): invalid rename pair" p)
                         (check-pairs (cdr ps))))))
             (let loop ((bs base) (acc '()))
               (if (null? bs)
                   (reverse acc)
                   (let* ((old-sym (caar bs))
                          (ren-pair (assq old-sym pairs))
                          (new-sym (if ren-pair (cadr ren-pair) old-sym)))
                     (loop (cdr bs) (cons (cons new-sym (cdar bs)) acc)))))))
          (else
           (%lookup-library-exports spec))))))

;; -----------------------------------------------------------------------
;; §6.12 Environment Constructors:
;;   environment, null-environment, scheme-report-environment, interaction-environment
;; -----------------------------------------------------------------------

(define environment
  (case-lambda
    (specs
     (let loop ((ss specs) (acc '()))
       (if (null? ss)
           (%make-r7rs-env acc '() #f #f specs)
           (let ((resolved (%resolve-import-set (car ss))))
             (loop (cdr ss) (append resolved acc))))))))

(define (null-environment version)
  (if (not (or (eqv? version 5) (eqv? version 7)))
      (error "null-environment: unsupported Scheme report version (expected 5)" version)
      (%make-r7rs-env *r7rs-core-syntax-markers* '() #f #f 'null-environment)))

(define (scheme-report-environment version)
  (if (not (or (eqv? version 5) (eqv? version 7)))
      (error "scheme-report-environment: unsupported Scheme report version (expected 5)" version)
      (%make-r7rs-env
        (append *r7rs-core-syntax-markers* (%build-scheme-r5rs-bindings))
        '()
        #f
        #f
        'scheme-report-environment)))

(define (%build-ulisp-runtime-bindings)
  (list
    (cons 'bitwise-and
          (%eval-wrap-callable
           (lambda (args)
             (let loop ((acc -1) (xs args))
               (if (null? xs) acc (loop (bitwise-and acc (car xs)) (cdr xs)))))))
    (cons 'bitwise-ior
          (%eval-wrap-callable
           (lambda (args)
             (let loop ((acc 0) (xs args))
               (if (null? xs) acc (loop (bitwise-ior acc (car xs)) (cdr xs)))))))
    (cons 'bitwise-xor
          (%eval-wrap-callable
           (lambda (args)
             (let loop ((acc 0) (xs args))
               (if (null? xs) acc (loop (%bitwise-xor2 acc (car xs)) (cdr xs)))))))
    (cons 'bitwise-eqv
          (%eval-wrap-callable
           (lambda (args)
             (let loop ((acc -1) (xs args))
               (if (null? xs) acc (loop (%bitwise-eqv2 acc (car xs)) (cdr xs)))))))
    (cons 'bitwise-not (lambda (i) (bitwise-not i)))
    (cons 'arithmetic-shift (lambda (i count) (arithmetic-shift i count)))
    (cons 'bitwise-arithmetic-shift (lambda (i count) (arithmetic-shift i count)))
    (cons 'ash (lambda (i count) (arithmetic-shift i count)))
    (cons 'bit-count (lambda (i) (bit-count i)))
    (cons 'integer-length (lambda (i) (integer-length i)))
    (cons 'bitwise-if (lambda (m i j) (bitwise-if m i j)))
    (cons 'bit-set? (lambda (idx i) (bit-set? idx i)))
    (cons 'copy-bit (lambda (idx i b) (copy-bit idx i b)))
    (cons 'call-with-port (lambda (p proc) (call-with-port p proc)))
    (cons 'gc-current-heap-bytes (lambda () (gc-current-heap-bytes)))
    (cons 'sys-clock-gettime-monotonic (lambda () (sys-clock-gettime-monotonic)))))

(define *global-interaction-env-box* (make-vector 1 #f))

(define (make-interaction-environment)
  (let* ((b1 (append *r7rs-core-syntax-markers* (%build-scheme-r5rs-bindings)))
         (b2 (append b1 (%build-scheme-process-context-bindings)))
         (b3 (append b2 (%build-scheme-time-bindings)))
         (b4 (append b3 (%build-scheme-case-lambda-bindings)))
         (b5 (append b4 (%build-ulisp-runtime-bindings))))
    (%make-r7rs-env
      b5
      '()
      #f
      #t
      'interaction-environment)))

(define (interaction-environment)
  (let ((cur (vector-ref *global-interaction-env-box* 0)))
    (if cur
        cur
        (let ((fresh (make-interaction-environment)))
          (vector-set! *global-interaction-env-box* 0 fresh)
          fresh))))

;; -----------------------------------------------------------------------
;; R7RS §6.12 Metacircular Core Evaluator
;; -----------------------------------------------------------------------

(define (%eval-bind-formals formals actuals lex-env)
  (cond
    ((null? formals)
     (if (null? actuals)
         lex-env
         (error "eval: too many arguments supplied to procedure" actuals)))
    ((symbol? formals)
     (cons (cons formals actuals) lex-env))
    ((pair? formals)
     (if (null? actuals)
         (error "eval: too few arguments supplied to procedure" formals)
         (%eval-bind-formals (cdr formals) (cdr actuals) (cons (cons (car formals) (car actuals)) lex-env))))
    (else
     (error "eval: invalid formals list" formals))))

(define (%eval-match-formals? formals actuals)
  (cond
    ((null? formals) (null? actuals))
    ((symbol? formals) #t)
    ((pair? formals)
     (if (null? actuals)
         #f
         (%eval-match-formals? (cdr formals) (cdr actuals))))
    (else #f)))

(define (%make-eval-lambda formals body lex-env dyn-env)
  (%eval-wrap-callable
   (lambda (args)
     (let ((extended-env (%eval-bind-formals formals args lex-env)))
       (%eval-body body extended-env dyn-env)))))

(define (%make-eval-case-lambda clauses lex-env dyn-env)
  (%eval-wrap-callable
   (lambda (args)
     (let loop ((cs clauses))
       (if (null? cs)
           (error "eval: no matching clause in case-lambda for arguments" args)
           (let* ((c (car cs))
                  (formals (car c))
                  (body (cdr c)))
             (if (%eval-match-formals? formals args)
                 (let ((extended-env (%eval-bind-formals formals args lex-env)))
                   (%eval-body body extended-env dyn-env))
                 (loop (cdr cs)))))))))

(define *eval-foreign-apply-hook* (cons #f '()))

(define (%eval-set-foreign-apply-hook! fn)
  (set-car! *eval-foreign-apply-hook* fn))

(define (%eval-apply-proc proc args)
  (cond
    ((%eval-wrapped-proc? proc)
     (proc *eval-apply-sentinel* args))
    ((procedure? proc)
     (apply proc args))
    (else
     (let ((hook (car *eval-foreign-apply-hook*)))
       (if hook
           (hook proc args)
           (error "eval: attempted to call non-procedure object" proc))))))

(define (%eval-sequence exprs lex-env dyn-env)
  (if (null? exprs)
      (if #f #f)
      (let loop ((es exprs))
        (if (null? (cdr es))
            (%eval-core (car es) lex-env dyn-env)
            (begin
              (%eval-core (car es) lex-env dyn-env)
              (loop (cdr es)))))))

(define (%eval-hyg-cell? x)
  (and (pair? x) (eq? (car x) '%eval-hyg-cell)))

(define (%eval-unhyg-head h)
  (let ((cell (assq h '((%hyg-if . if)
                         (%hyg-begin . begin)
                         (%hyg-lambda . lambda)
                         (%hyg-case-lambda . case-lambda)
                         (%hyg-let . let)
                         (%hyg-let* . let*)
                         (%hyg-letrec . letrec)
                         (%hyg-letrec* . letrec*)
                         (%hyg-let-values . let-values)
                         (%hyg-let*-values . let*-values)
                         (%hyg-set! . set!)
                         (%hyg-quote . quote)
                         (%hyg-quasiquote . quasiquote)
                         (%hyg-cond . cond)
                         (%hyg-case . case)
                         (%hyg-and . and)
                         (%hyg-or . or)
                         (%hyg-when . when)
                         (%hyg-unless . unless)
                         (%hyg-do . do)
                         (%hyg-parameterize . parameterize)
                         (%hyg-guard . guard)
                         (%hyg-define . define)
                         (%hyg-define-values . define-values)
                         (%hyg-define-syntax . define-syntax)
                         (%hyg-let-syntax . let-syntax)
                         (%hyg-letrec-syntax . letrec-syntax)
                         (%hyg-define-record-type . define-record-type)
                         (%hyg-cond-expand . cond-expand)
                         (%hyg-delay . delay)
                         (%hyg-delay-force . delay-force)))))
    (if cell (cdr cell) #f)))

(define *eval-macro-expansion-depth* (cons 0 '()))
(define *eval-max-macro-expansion-depth* 256)

(define (%eval-with-macro-depth name thunk)
  (let ((cur (car *eval-macro-expansion-depth*)))
    (if (>= cur *eval-max-macro-expansion-depth*)
        (error "macro-expansion-limit: maximum macro expansion depth exceeded (CWE-674/CWE-400)" name)
        (begin
          (set-car! *eval-macro-expansion-depth* (+ cur 1))
          (let ((res (guard (ex (else
                                 (set-car! *eval-macro-expansion-depth* cur)
                                 (raise ex)))
                       (thunk))))
            (set-car! *eval-macro-expansion-depth* cur)
            res)))))

(define (%eval-make-record-bindings type-name ctor-spec pred-name field-specs)
  (let* ((ctor-name (car ctor-spec))
         (ctor-args (cdr ctor-spec))
         (num-fields (length field-specs))
         (vec-len (+ num-fields 1))
         (rtd (cons '%ulisp-record-rtd type-name))
         (field-index
          (lambda (fname)
            (let loop ((fs field-specs) (idx 1))
              (cond
                ((null? fs) #f)
                ((eq? (caar fs) fname) idx)
                (else (loop (cdr fs) (+ idx 1)))))))
         (arg-indices
          (map (lambda (arg)
                 (let ((pos (field-index arg)))
                   (if (not pos)
                       (error "define-record-type: constructor field missing from record spec" arg)
                       pos)))
               ctor-args))
         (ctor-fn
          (%eval-wrap-callable
           (lambda (vals)
             (if (not (= (length vals) (length arg-indices)))
                 (error "record-constructor: argument count mismatch" ctor-name)
                 (let ((v (make-vector vec-len (if #f #f))))
                   (vector-set! v 0 rtd)
                   (let loop ((idxs arg-indices) (vs vals))
                     (if (pair? idxs)
                         (begin
                           (vector-set! v (car idxs) (car vs))
                           (loop (cdr idxs) (cdr vs)))))
                   v)))))
         (pred-fn
          (lambda (obj)
            (and (vector? obj)
                 (= (vector-length obj) vec-len)
                 (eq? (vector-ref obj 0) rtd))))
         (pairs (list (cons ctor-name ctor-fn) (cons pred-name pred-fn))))
    (let loop ((fs field-specs) (idx 1) (acc pairs))
      (if (null? fs)
          acc
          (let* ((spec (car fs))
                 (acc-name (cadr spec))
                 (mut-name (if (pair? (cddr spec)) (caddr spec) #f))
                 (fidx idx)
                 (acc-fn
                  (lambda (obj)
                    (if (and (vector? obj)
                             (= (vector-length obj) vec-len)
                             (eq? (vector-ref obj 0) rtd))
                        (vector-ref obj fidx)
                        (error "record-accessor: expected record instance of type (CWE-843)" type-name))))
                 (acc2 (cons (cons acc-name acc-fn) acc)))
            (if mut-name
                (let ((mut-fn
                       (lambda (obj new-val)
                         (if (and (vector? obj)
                                  (= (vector-length obj) vec-len)
                                  (eq? (vector-ref obj 0) rtd))
                             (vector-set! obj fidx new-val)
                             (error "record-modifier: expected record instance of type (CWE-843)" type-name)))))
                  (loop (cdr fs) (+ idx 1) (cons (cons mut-name mut-fn) acc2)))
                (loop (cdr fs) (+ idx 1) acc2)))))))

(define (%eval-resolve-macro-call expr lex-env dyn-env)
  (if (not (pair? expr))
      #f
      (let ((raw-head (car expr)))
        (cond
          ((and (pair? raw-head) (eq? (car raw-head) '%eval-hyg-macro-ref))
           (list '%macro (cdr raw-head) 'local-macro))
          ((symbol? raw-head)
           (let ((lcell (assq raw-head lex-env)))
             (if lcell
                 (if (and (pair? (cdr lcell)) (eq? (cadr lcell) '%eval-local-macro))
                     (list '%macro (cddr lcell) raw-head)
                     #f)
                 (if (%eval-unhyg-head raw-head)
                     #f
                     (let ((gtrans (%r7rs-env-find-macro dyn-env raw-head)))
                       (if gtrans
                           (list '%macro gtrans raw-head)
                           #f))))))
          (else #f)))))

(define (%eval-cond-expand-req? req depth)
  (if (> depth 64)
      (error "cond-expand: maximum requirement nesting depth exceeded (CWE-400)" req)
      (cond
        ((symbol? req)
         (if (memq req (features)) #t #f))
        ((pair? req)
         (let ((op (car req)))
           (cond
             ((eq? op 'and)
              (if (not (list? (cdr req)))
                  (error "cond-expand: malformed (and ...) requirement" req)
                  (let loop ((rs (cdr req)))
                    (cond
                      ((null? rs) #t)
                      ((%eval-cond-expand-req? (car rs) (+ depth 1))
                       (loop (cdr rs)))
                      (else #f)))))
             ((eq? op 'or)
              (if (not (list? (cdr req)))
                  (error "cond-expand: malformed (or ...) requirement" req)
                  (let loop ((rs (cdr req)))
                    (cond
                      ((null? rs) #f)
                      ((%eval-cond-expand-req? (car rs) (+ depth 1))
                       #t)
                      (else (loop (cdr rs)))))))
             ((eq? op 'not)
              (if (not (and (pair? (cdr req)) (null? (cddr req))))
                  (error "cond-expand: (not ...) expects exactly 1 requirement" req)
                  (not (%eval-cond-expand-req? (cadr req) (+ depth 1)))))
             ((eq? op 'library)
              (if (not (and (pair? (cdr req)) (null? (cddr req)) (pair? (cadr req))))
                  (error "cond-expand: malformed (library ...) requirement" req)
                  (guard (ex (else #f))
                    (if (%lookup-library-exports (cadr req)) #t #f))))
             (else
              (error "cond-expand: unknown feature requirement operator" req)))))
        (else
         (error "cond-expand: invalid feature requirement" req)))))

(define (%eval-expand-cond-expand clauses)
  (let loop ((cs clauses))
    (cond
      ((null? cs)
       (error "cond-expand: no matching clause" clauses))
      ((or (not (pair? cs)) (not (pair? (car cs))))
       (error "cond-expand: malformed clause" cs))
      (else
       (let* ((cl (car cs))
              (req (car cl))
              (body (cdr cl)))
         (cond
           ((eq? req 'else)
            (if (not (null? (cdr cs)))
                (error "cond-expand: else must be last clause" clauses)
                body))
           ((%eval-cond-expand-req? req 0)
            body)
           (else
            (loop (cdr cs)))))))))

(define (%eval-body exprs lex-env dyn-env)
  (if (null? exprs)
      (if #f #f)
      (let ((first (car exprs)))
        (if (or (pair? (cdr exprs))
                (and (pair? first)
                     (let ((h (or (and (symbol? (car first)) (%eval-unhyg-head (car first)))
                                  (car first))))
                       (or (memq h '(define define-values define-syntax define-record-type cond-expand))
                           (%eval-resolve-macro-call first lex-env dyn-env)))))
            (let* ((body-env (cons (cons '%eval-body-sentinel #f) lex-env))
                   (insert-local!
                    (lambda (sym val)
                      (let ((existing (let find ((p (cdr body-env)))
                                        (cond
                                          ((or (null? p) (eq? p lex-env)) #f)
                                          ((and (pair? (car p)) (eq? (caar p) sym)) (car p))
                                          (else (find (cdr p)))))))
                        (if existing
                            (set-cdr! existing val)
                            (set-cdr! body-env (cons (cons sym val) (cdr body-env))))))))
              (let loop ((es exprs) (allow-defs? #t))
                (let* ((cur (car es))
                       (rest (cdr es))
                       (raw-h (if (pair? cur) (car cur) #f))
                       (h (if (symbol? raw-h) (or (%eval-unhyg-head raw-h) raw-h) raw-h))
                       (macro-hit (if allow-defs? (%eval-resolve-macro-call cur body-env dyn-env) #f)))
                  (cond
                    (macro-hit
                     (%eval-with-macro-depth
                      (caddr macro-hit)
                      (lambda ()
                        (let ((expanded ((cadr macro-hit) cur)))
                          (loop (cons expanded rest) #t)))))
                    ((and allow-defs? (pair? cur) (eq? h 'begin))
                     (if (null? (cdr cur))
                         (if (null? rest)
                             (if #f #f)
                             (loop rest #t))
                         (loop (append (cdr cur) rest) #t)))
                    ((and allow-defs? (pair? cur) (eq? h 'cond-expand))
                     (let ((matched (%eval-expand-cond-expand (cdr cur))))
                       (if (null? matched)
                           (if (null? rest)
                               (if #f #f)
                               (loop rest #t))
                           (loop (append matched rest) #t))))
                    ((and allow-defs? (pair? cur) (eq? h 'define))
                     (let ((target (cadr cur)))
                       (if (pair? target)
                           (insert-local! (car target)
                                          (%make-eval-lambda (cdr target) (cddr cur) body-env dyn-env))
                           (insert-local! target (%eval-core (caddr cur) body-env dyn-env))))
                     (if (null? rest) (if #f #f) (loop rest #t)))
                    ((and allow-defs? (pair? cur) (eq? h 'define-values))
                     (let ((vars (cadr cur))
                           (prod (caddr cur)))
                       (call-with-values
                         (lambda () (%eval-core prod body-env dyn-env))
                         (%eval-wrap-callable
                          (lambda (vals)
                            (let ((bound (%eval-bind-formals vars vals '())))
                              (let bloop ((bs bound))
                                (if (pair? bs)
                                    (begin
                                      (insert-local! (caar bs) (cdar bs))
                                      (bloop (cdr bs))))))))))
                     (if (null? rest) (if #f #f) (loop rest #t)))
                    ((and allow-defs? (pair? cur) (eq? h 'define-syntax))
                     (let* ((name (cadr cur))
                            (spec (caddr cur))
                            (trans (if (and (pair? spec) (eq? (car spec) 'syntax-rules))
                                       (%eval-compile-syntax-rules spec body-env dyn-env)
                                       (%eval-core spec body-env dyn-env))))
                       (insert-local! name (cons '%eval-local-macro trans)))
                     (if (null? rest) (if #f #f) (loop rest #t)))
                    ((and allow-defs? (pair? cur) (eq? h 'define-record-type))
                     (let ((rec-pairs (%eval-make-record-bindings (cadr cur) (caddr cur) (cadddr cur) (cddddr cur))))
                       (let rloop ((ps rec-pairs))
                         (if (pair? ps)
                             (begin
                               (insert-local! (caar ps) (cdar ps))
                               (rloop (cdr ps))))))
                     (if (null? rest) (if #f #f) (loop rest #t)))
                    ((null? rest)
                     (%eval-core cur body-env dyn-env))
                    (else
                     (%eval-core cur body-env dyn-env)
                     (loop rest #f))))))
            (%eval-sequence exprs lex-env dyn-env)))))

(define (%eval-cond-or-miss clauses lex-env dyn-env miss-thunk)
  (if (null? clauses)
      (miss-thunk)
      (let* ((clause (car clauses))
             (rest (cdr clauses)))
        (if (not (pair? clause))
            (error "eval: malformed cond clause" clause)
            (let ((test (car clause)))
              (cond
                ((and (eq? test 'else) (not (assq 'else lex-env)))
                 (%eval-sequence (cdr clause) lex-env dyn-env))
                ((and (pair? (cdr clause)) (eq? (cadr clause) '=>) (not (assq '=> lex-env)))
                 (let ((test-val (%eval-core test lex-env dyn-env)))
                   (if test-val
                       (let ((proc (%eval-core (caddr clause) lex-env dyn-env)))
                         (%eval-apply-proc proc (list test-val)))
                       (%eval-cond-or-miss rest lex-env dyn-env miss-thunk))))
                (else
                 (let ((test-val (%eval-core test lex-env dyn-env)))
                   (if test-val
                       (if (null? (cdr clause))
                           test-val
                           (%eval-sequence (cdr clause) lex-env dyn-env))
                       (%eval-cond-or-miss rest lex-env dyn-env miss-thunk))))))))))

(define (%eval-cond clauses lex-env dyn-env)
  (%eval-cond-or-miss clauses lex-env dyn-env (lambda () (if #f #f))))

(define (%eval-case key clauses lex-env dyn-env)
  (if (null? clauses)
      (if #f #f)
      (let* ((clause (car clauses))
             (rest (cdr clauses)))
        (if (not (pair? clause))
            (error "eval: malformed case clause" clause)
            (let ((datums (car clause)))
              (cond
                ((and (eq? datums 'else) (not (assq 'else lex-env)))
                 (if (and (pair? (cdr clause)) (eq? (cadr clause) '=>) (not (assq '=> lex-env)))
                     (let ((proc (%eval-core (caddr clause) lex-env dyn-env)))
                       (%eval-apply-proc proc (list key)))
                     (%eval-sequence (cdr clause) lex-env dyn-env)))
                ((and (list? datums) (%eval-memv key datums))
                 (if (and (pair? (cdr clause)) (eq? (cadr clause) '=>) (not (assq '=> lex-env)))
                     (let ((proc (%eval-core (caddr clause) lex-env dyn-env)))
                       (%eval-apply-proc proc (list key)))
                     (%eval-sequence (cdr clause) lex-env dyn-env)))
                (else
                 (%eval-case key rest lex-env dyn-env))))))))

(define (%eval-quasiquote datum depth lex-env dyn-env)
  (cond
    ((pair? datum)
     (let ((head (car datum)))
       (cond
         ((eq? head 'quasiquote)
          (cons 'quasiquote (%eval-quasiquote (cdr datum) (+ depth 1) lex-env dyn-env)))
         ((eq? head 'unquote)
          (if (= depth 0)
              (%eval-core (cadr datum) lex-env dyn-env)
              (cons 'unquote (%eval-quasiquote (cdr datum) (- depth 1) lex-env dyn-env))))
         ((and (pair? head) (eq? (car head) 'unquote-splicing))
          (if (= depth 0)
              (let ((spliced (%eval-core (cadr head) lex-env dyn-env))
                    (rest-tail (%eval-quasiquote (cdr datum) depth lex-env dyn-env)))
                (append spliced rest-tail))
              (cons (cons 'unquote-splicing (%eval-quasiquote (cdr head) (- depth 1) lex-env dyn-env))
                    (%eval-quasiquote (cdr datum) depth lex-env dyn-env))))
         (else
          (let ((car-val (%eval-quasiquote head depth lex-env dyn-env))
                (cdr-val (%eval-quasiquote (cdr datum) depth lex-env dyn-env)))
            (cons car-val cdr-val))))))
    ((vector? datum)
     (let* ((lst (vector->list datum))
            (expanded (let expand-vec ((items lst))
                        (cond
                          ((null? items) '())
                          ((and (pair? (car items)) (eq? (caar items) 'unquote-splicing) (= depth 0))
                           (append (%eval-core (cadar items) lex-env dyn-env) (expand-vec (cdr items))))
                          (else
                           (cons (%eval-quasiquote (car items) depth lex-env dyn-env)
                                 (expand-vec (cdr items))))))))
       (list->vector expanded)))
    (else datum)))

(define (%eval-core expr lex-env dyn-env)
  (cond
    ;; 1. Self-evaluating literals
    ((or (number? expr) (boolean? expr) (char? expr) (string? expr) (bytevector? expr) (vector? expr) (null? expr))
     expr)
    ;; 2. Identifiers (Variable reference)
    ((symbol? expr)
     (let ((cell (assq expr lex-env)))
       (if cell
           (cdr cell)
           (%r7rs-env-lookup dyn-env expr))))
    ;; 2b. Hygienic lexical cell reference
    ((%eval-hyg-cell? expr)
     (cdr (cdr expr)))
    ;; 3. Compound forms (Pairs)
    ((pair? expr)
     (let* ((raw-head (car expr))
            (hyg-macro? (and (pair? raw-head) (eq? (car raw-head) '%eval-hyg-macro-ref)))
            (lex-head-cell (if (and (not hyg-macro?) (symbol? raw-head))
                               (assq raw-head lex-env)
                               #f)))
       (cond
         (hyg-macro?
          (%eval-with-macro-depth
           'local-macro
           (lambda ()
             (%eval-core ((cdr raw-head) expr) lex-env dyn-env))))
         (lex-head-cell
          (let ((lval (cdr lex-head-cell)))
            (if (and (pair? lval) (eq? (car lval) '%eval-local-macro))
                (%eval-with-macro-depth
                 raw-head
                 (lambda ()
                   (%eval-core ((cdr lval) expr) lex-env dyn-env)))
                (let ((args (map (lambda (arg) (%eval-core arg lex-env dyn-env)) (cdr expr))))
                  (%eval-apply-proc lval args)))))
         (else
          (let ((head (or (and (symbol? raw-head) (%eval-unhyg-head raw-head)) raw-head)))
            (cond
         ;; (quote datum)
         ((eq? head 'quote)
          (cadr expr))

         ;; (quasiquote datum)
         ((eq? head 'quasiquote)
          (%eval-quasiquote (cadr expr) 0 lex-env dyn-env))

         ;; (if test then [else])
         ((eq? head 'if)
          (let ((test-val (%eval-core (cadr expr) lex-env dyn-env)))
            (if test-val
                (%eval-core (caddr expr) lex-env dyn-env)
                (if (null? (cdddr expr))
                    (if #f #f)
                    (%eval-core (cadddr expr) lex-env dyn-env)))))

         ;; (set! var val)
         ((eq? head 'set!)
          (let* ((target (cadr expr))
                 (val (%eval-core (caddr expr) lex-env dyn-env)))
            (if (%eval-hyg-cell? target)
                (begin (set-cdr! (cdr target) val) val)
                (let ((cell (assq target lex-env)))
                  (if cell
                      (begin (set-cdr! cell val) val)
                      (%r7rs-env-set! dyn-env target val))))))

         ;; (define var val) or (define (f . args) body ...)
         ((eq? head 'define)
          (let ((target (cadr expr)))
            (if (pair? target)
                (let* ((name (car target))
                       (formals (cdr target))
                       (body (cddr expr))
                       (fn (%make-eval-lambda formals body lex-env dyn-env)))
                  (%r7rs-env-define! dyn-env name fn)
                  name)
                (let* ((var target)
                       (val (%eval-core (caddr expr) lex-env dyn-env)))
                  (%r7rs-env-define! dyn-env var val)
                  var))))

         ;; (define-values (var ...) expr)
         ((eq? head 'define-values)
          (let* ((vars (cadr expr))
                 (prod (caddr expr)))
            (call-with-values
              (lambda () (%eval-core prod lex-env dyn-env))
              (%eval-wrap-callable
               (lambda (vals)
                 (let loop ((vs vars) (vls vals))
                   (cond
                     ((null? vs)
                      (if (null? vls)
                          (if #f #f)
                          (error "eval: define-values: too many values" vls)))
                     ((symbol? vs)
                      (%r7rs-env-define! dyn-env vs vls))
                     ((pair? vs)
                      (if (null? vls)
                          (error "eval: define-values: too few values" vs)
                          (begin
                            (%r7rs-env-define! dyn-env (car vs) (car vls))
                            (loop (cdr vs) (cdr vls))))))))))))

         ;; (lambda formals body ...)
         ((eq? head 'lambda)
          (%make-eval-lambda (cadr expr) (cddr expr) lex-env dyn-env))

         ;; (case-lambda (formals body ...) ...)
         ((eq? head 'case-lambda)
          (%make-eval-case-lambda (cdr expr) lex-env dyn-env))

         ;; (begin expr ...)
         ((eq? head 'begin)
          (%eval-sequence (cdr expr) lex-env dyn-env))

         ;; (cond clause ...)
         ((eq? head 'cond)
          (%eval-cond (cdr expr) lex-env dyn-env))

         ;; (case key clause ...)
         ((eq? head 'case)
          (let ((key (%eval-core (cadr expr) lex-env dyn-env)))
            (%eval-case key (cddr expr) lex-env dyn-env)))

         ;; (and expr ...)
         ((eq? head 'and)
          (let loop ((es (cdr expr)) (last-val #t))
            (if (null? es)
                last-val
                (let ((val (%eval-core (car es) lex-env dyn-env)))
                  (if (not val)
                      #f
                      (loop (cdr es) val))))))

         ;; (or expr ...)
         ((eq? head 'or)
          (let loop ((es (cdr expr)))
            (if (null? es)
                #f
                (let ((val (%eval-core (car es) lex-env dyn-env)))
                  (if val
                      val
                      (loop (cdr es)))))))

         ;; (when test expr ...)
         ((eq? head 'when)
          (let ((test-val (%eval-core (cadr expr) lex-env dyn-env)))
            (if test-val
                (%eval-sequence (cddr expr) lex-env dyn-env)
                (if #f #f))))

         ;; (unless test expr ...)
         ((eq? head 'unless)
          (let ((test-val (%eval-core (cadr expr) lex-env dyn-env)))
            (if (not test-val)
                (%eval-sequence (cddr expr) lex-env dyn-env)
                (if #f #f))))

         ;; (let ((var val) ...) body ...) or (let name ((var val) ...) body ...)
         ((eq? head 'let)
          (if (symbol? (cadr expr))
              ;; Named let (reuse single recursive binding cell across iterations)
              (let* ((name (cadr expr))
                     (bindings (caddr expr))
                     (body (cdddr expr))
                     (vars (map (lambda (x) (car x)) bindings))
                     (inits (map (lambda (x) (cadr x)) bindings))
                     (init-vals (map (lambda (init) (%eval-core init lex-env dyn-env)) inits))
                     (loop-cell (cons name #f))
                     (loop-lex-env (cons loop-cell lex-env)))
                (letrec ((do-loop
                          (lambda (cur-vals)
                            (let ((extended-env (%eval-bind-formals vars cur-vals loop-lex-env)))
                              (%eval-body body extended-env dyn-env)))))
                  (set-cdr! loop-cell (%eval-wrap-callable do-loop))
                  (do-loop init-vals)))
              ;; Standard let
              (let* ((bindings (cadr expr))
                     (body (cddr expr))
                     (vals (map (lambda (b) (%eval-core (cadr b) lex-env dyn-env)) bindings))
                     (new-pairs (let loop ((bs bindings) (vs vals))
                                  (if (null? bs) '()
                                      (cons (cons (caar bs) (car vs)) (loop (cdr bs) (cdr vs))))))
                     (new-lex-env (append new-pairs lex-env)))
                (%eval-body body new-lex-env dyn-env))))

         ;; (let* ((var val) ...) body ...)
         ((eq? head 'let*)
          (let* ((bindings (cadr expr))
                 (body (cddr expr)))
            (let loop ((bs bindings) (cur-lex-env lex-env))
              (if (null? bs)
                  (%eval-body body cur-lex-env dyn-env)
                  (let* ((b (car bs))
                         (var (car b))
                         (val (%eval-core (cadr b) cur-lex-env dyn-env)))
                    (loop (cdr bs) (cons (cons var val) cur-lex-env)))))))

         ;; (letrec ((var val) ...) body ...) or (letrec* ...)
         ((or (eq? head 'letrec) (eq? head 'letrec*))
          (let* ((bindings (cadr expr))
                 (body (cddr expr))
                 (cells (map (lambda (b) (cons (car b) #f)) bindings))
                 (new-lex-env (append cells lex-env)))
            (let loop ((bs bindings) (cs cells))
              (if (pair? bs)
                  (begin
                    (set-cdr! (car cs) (%eval-core (cadar bs) new-lex-env dyn-env))
                    (loop (cdr bs) (cdr cs)))))
            (%eval-body body new-lex-env dyn-env)))

         ;; (let-values (((var ...) expr) ...) body ...)
         ((eq? head 'let-values)
          (let* ((clauses (cadr expr))
                 (body (cddr expr)))
            (let loop-clauses ((cs clauses) (all-new-bindings '()))
              (if (null? cs)
                  (%eval-body body (append all-new-bindings lex-env) dyn-env)
                  (let* ((c (car cs))
                         (formals (car c))
                         (prod-expr (cadr c)))
                    (call-with-values
                      (lambda () (%eval-core prod-expr lex-env dyn-env))
                      (%eval-wrap-callable
                       (lambda (vals)
                         (let ((bound (%eval-bind-formals formals vals '())))
                           (loop-clauses (cdr cs) (append bound all-new-bindings)))))))))))

         ;; (let*-values (((var ...) expr) ...) body ...)
         ((eq? head 'let*-values)
          (let* ((clauses (cadr expr))
                 (body (cddr expr)))
            (let loop-clauses ((cs clauses) (cur-lex-env lex-env))
              (if (null? cs)
                  (%eval-body body cur-lex-env dyn-env)
                  (let* ((c (car cs))
                         (formals (car c))
                         (prod-expr (cadr c)))
                    (call-with-values
                      (lambda () (%eval-core prod-expr cur-lex-env dyn-env))
                      (%eval-wrap-callable
                       (lambda (vals)
                         (let ((bound (%eval-bind-formals formals vals '())))
                           (loop-clauses (cdr cs) (append bound cur-lex-env)))))))))))

         ;; (do ((var init [step]) ...) (test expr ...) body ...)
         ((eq? head 'do)
          (let* ((specs (cadr expr))
                 (test-clause (caddr expr))
                 (body (cdddr expr))
                 (vars (map (lambda (x) (car x)) specs))
                 (inits (map (lambda (x) (cadr x)) specs))
                 (steps (map (lambda (s) (if (null? (cddr s)) (car s) (caddr s))) specs))
                 (init-vals (map (lambda (init) (%eval-core init lex-env dyn-env)) inits)))
            (let do-loop ((cur-vals init-vals))
              (let* ((loop-env (let bind ((vs vars) (vals cur-vals))
                                 (if (null? vs) lex-env
                                     (cons (cons (car vs) (car vals)) (bind (cdr vs) (cdr vals))))))
                     (test-val (%eval-core (car test-clause) loop-env dyn-env)))
                (if test-val
                    (if (null? (cdr test-clause))
                        test-val
                        (%eval-sequence (cdr test-clause) loop-env dyn-env))
                    (begin
                      (if (not (null? body))
                          (%eval-sequence body loop-env dyn-env)
                          (if #f #f))
                      (let ((next-vals (map (lambda (step) (%eval-core step loop-env dyn-env)) steps)))
                        (do-loop next-vals))))))))

         ;; (parameterize ((param val) ...) body ...)
         ((eq? head 'parameterize)
          (let* ((bindings (cadr expr))
                 (body (cddr expr)))
            (let loop ((bs bindings) (params '()) (old-vals '()))
              (if (pair? bs)
                  (let* ((b (car bs))
                         (param (%eval-core (car b) lex-env dyn-env))
                         (new-val (%eval-core (cadr b) lex-env dyn-env))
                         (old-val (param)))
                    (param new-val)
                    (loop (cdr bs) (cons param params) (cons old-val old-vals)))
                  (dynamic-wind
                    (lambda () (if #f #f))
                    (lambda () (%eval-sequence body lex-env dyn-env))
                    (lambda ()
                      (let restore ((ps params) (vs old-vals))
                        (if (and (pair? ps) (pair? vs))
                            (begin
                              ((car ps) (car vs))
                              (restore (cdr ps) (cdr vs)))))))))))

         ;; (guard (var cond-clause ...) body ...)
         ((eq? head 'guard)
          (let* ((clause-spec (cadr expr))
                 (var (car clause-spec))
                 (cond-clauses (cdr clause-spec))
                 (body (cddr expr)))
            (call/cc
              (lambda (k)
                (with-exception-handler
                  (lambda (exn)
                    (let ((handler-env (cons (cons var exn) lex-env)))
                      (let ((res (%eval-cond-or-miss cond-clauses handler-env dyn-env
                                                     (lambda () (raise-continuable exn)))))
                        (k res))))
                  (lambda ()
                    (%eval-sequence body lex-env dyn-env)))))))

         ;; (delay expr) and (delay-force expr)
         ((eq? head 'delay)
          (%%make-promise 'lazy (lambda () (make-promise (%eval-core (cadr expr) lex-env dyn-env)))))

         ((eq? head 'delay-force)
          (%%make-promise 'lazy (lambda () (%eval-core (cadr expr) lex-env dyn-env))))

         ;; (define-syntax name (syntax-rules ...)) or (define-syntax name transformer)
         ((eq? head 'define-syntax)
          (if (not (%r7rs-env-mutable? dyn-env))
              (error "define-syntax: cannot define macro in immutable environment" (cadr expr))
              (let* ((name (cadr expr))
                     (spec (caddr expr))
                     (transformer (if (and (pair? spec) (eq? (car spec) 'syntax-rules))
                                      (%eval-compile-syntax-rules spec lex-env dyn-env)
                                      (%eval-core spec lex-env dyn-env))))
                (%r7rs-env-define-macro! dyn-env name transformer))))

         ;; (let-syntax ((name transformer-spec) ...) body ...)
         ((eq? head 'let-syntax)
          (let* ((bindings (cadr expr))
                 (body (cddr expr))
                 (new-pairs
                  (map (lambda (b)
                         (let* ((name (car b))
                                (spec (cadr b))
                                (trans (if (and (pair? spec) (eq? (car spec) 'syntax-rules))
                                           (%eval-compile-syntax-rules spec lex-env dyn-env)
                                           (%eval-core spec lex-env dyn-env))))
                           (cons name (cons '%eval-local-macro trans))))
                       bindings))
                 (new-lex-env (append new-pairs lex-env)))
            (%eval-body body new-lex-env dyn-env)))

         ;; (letrec-syntax ((name transformer-spec) ...) body ...)
         ((eq? head 'letrec-syntax)
          (let* ((bindings (cadr expr))
                 (body (cddr expr))
                 (cells (map (lambda (b) (cons (car b) (cons '%eval-local-macro #f))) bindings))
                 (rec-lex-env (append cells lex-env)))
            (let loop ((bs bindings) (cs cells))
              (if (pair? bs)
                  (let* ((spec (cadar bs))
                         (trans (if (and (pair? spec) (eq? (car spec) 'syntax-rules))
                                    (%eval-compile-syntax-rules spec rec-lex-env dyn-env)
                                    (%eval-core spec rec-lex-env dyn-env))))
                    (set-cdr! (car cs) (cons '%eval-local-macro trans))
                    (loop (cdr bs) (cdr cs)))))
            (%eval-body body rec-lex-env dyn-env)))

         ;; (define-record-type <name> (<ctor> <field> ...) <pred> (<field> <acc> [<mut>]) ...)
         ((eq? head 'define-record-type)
          (if (not (%r7rs-env-mutable? dyn-env))
              (error "define-record-type: cannot define record type in immutable environment" (cadr expr))
              (let ((rec-pairs (%eval-make-record-bindings (cadr expr) (caddr expr) (cadddr expr) (cddddr expr))))
                (let loop ((ps rec-pairs))
                  (if (pair? ps)
                      (begin
                        (%r7rs-env-define! dyn-env (caar ps) (cdar ps))
                        (loop (cdr ps)))))
                (cadr expr))))

         ;; (cond-expand <ce-clause> ...)
         ((eq? head 'cond-expand)
          (%eval-sequence (%eval-expand-cond-expand (cdr expr)) lex-env dyn-env))

         ;; Procedure Application (or Macro)
         (else
          (let ((macro-trans (if (symbol? head) (%r7rs-env-find-macro dyn-env head) #f)))
            (if macro-trans
                (%eval-with-macro-depth
                 head
                 (lambda ()
                   (%eval-core (macro-trans expr) lex-env dyn-env)))
                (let* ((proc (%eval-core head lex-env dyn-env))
                       (args (map (lambda (arg) (%eval-core arg lex-env dyn-env)) (cdr expr))))
                  (%eval-apply-proc proc args)))))))))))
    (else
     (error "eval: cannot evaluate expression" expr))))

(define (%eval-collect-formal-syms formals acc)
  (cond
    ((null? formals) acc)
    ((symbol? formals) (cons formals acc))
    ((pair? formals)
     (%eval-collect-formal-syms (cdr formals) (cons (car formals) acc)))
    (else acc)))

(define *eval-hyg-counter* (cons 0 '()))

(define (%eval-hyg-gensym sym)
  (let ((n (car *eval-hyg-counter*)))
    (set-car! *eval-hyg-counter* (+ n 1))
    (string->symbol (string-append "__eval_hyg_" (symbol->string sym) "_" (number->string n)))))

(define *eval-hyg-keyword-map*
  '((if . %hyg-if)
    (begin . %hyg-begin)
    (lambda . %hyg-lambda)
    (case-lambda . %hyg-case-lambda)
    (let . %hyg-let)
    (let* . %hyg-let*)
    (letrec . %hyg-letrec)
    (letrec* . %hyg-letrec*)
    (let-values . %hyg-let-values)
    (let*-values . %hyg-let*-values)
    (set! . %hyg-set!)
    (quote . %hyg-quote)
    (quasiquote . %hyg-quasiquote)
    (cond . %hyg-cond)
    (case . %hyg-case)
    (and . %hyg-and)
    (or . %hyg-or)
    (when . %hyg-when)
    (unless . %hyg-unless)
    (do . %hyg-do)
    (parameterize . %hyg-parameterize)
    (guard . %hyg-guard)
    (define . %hyg-define)
    (define-values . %hyg-define-values)
    (define-syntax . %hyg-define-syntax)
    (let-syntax . %hyg-let-syntax)
    (letrec-syntax . %hyg-letrec-syntax)
    (define-record-type . %hyg-define-record-type)
    (cond-expand . %hyg-cond-expand)
    (delay . %hyg-delay)
    (delay-force . %hyg-delay-force)))

(define (%eval-pair-spine-len x)
  (let loop ((cur x) (n 0))
    (if (pair? cur)
        (loop (cdr cur) (+ n 1))
        n)))

(define (%eval-drop-pairs x n)
  (let loop ((cur x) (i n))
    (if (or (<= i 0) (not (pair? cur)))
        cur
        (loop (cdr cur) (- i 1)))))

(define (%eval-take-pairs x n)
  (let loop ((cur x) (i n) (acc '()))
    (if (or (<= i 0) (not (pair? cur)))
        (reverse acc)
        (loop (cdr cur) (- i 1) (cons (car cur) acc)))))

(define (%eval-syntax-rules-match pat form ell literals)
  (cond
    ((symbol? pat)
     (cond
       ((memq pat literals)
        (if (eq? form pat) '() #f))
       ((eq? pat '_) '())
       (else (list (cons pat form)))))
    ((pair? pat)
     (if (and ell
              (pair? (cdr pat))
              (eq? (cadr pat) ell))
         (let* ((elem-pat (car pat))
                (rest-pat (cddr pat))
                (min-tail (%eval-pair-spine-len rest-pat))
                (form-pairs (%eval-pair-spine-len form)))
           (if (< form-pairs min-tail)
               #f
               (let ((max-k (- form-pairs min-tail)))
                 (let greedy ((cur form) (k 0) (matched-rev '()))
                   (if (>= k max-k)
                       (let try-backtrack ((n k) (mrev matched-rev))
                         (let* ((tail (%eval-drop-pairs form n))
                                (tail-m (%eval-syntax-rules-match rest-pat tail ell literals)))
                           (if tail-m
                               (cons (cons '%ellipsis (cons elem-pat (reverse mrev)))
                                     tail-m)
                               (if (<= n 0)
                                   #f
                                   (try-backtrack (- n 1) (cdr mrev))))))
                       (let ((em (%eval-syntax-rules-match elem-pat (car cur) ell literals)))
                         (if em
                             (greedy (cdr cur) (+ k 1) (cons em matched-rev))
                             (let* ((tail cur)
                                    (tail-m (%eval-syntax-rules-match rest-pat tail ell literals)))
                               (if tail-m
                                   (cons (cons '%ellipsis (cons elem-pat (reverse matched-rev)))
                                         tail-m)
                                   (let try-backtrack ((n (- k 1)) (mrev (if (pair? matched-rev) (cdr matched-rev) '())))
                                     (if (< n 0)
                                         #f
                                         (let* ((bt-tail (%eval-drop-pairs form n))
                                                (bt-m (%eval-syntax-rules-match rest-pat bt-tail ell literals)))
                                           (if bt-m
                                               (cons (cons '%ellipsis (cons elem-pat (reverse mrev)))
                                                     bt-m)
                                               (try-backtrack (- n 1) (if (pair? mrev) (cdr mrev) '())))))))))))))))
         (if (not (pair? form))
             #f
             (let ((m1 (%eval-syntax-rules-match (car pat) (car form) ell literals)))
               (if (not m1)
                   #f
                   (let ((m2 (%eval-syntax-rules-match (cdr pat) (cdr form) ell literals)))
                     (if (not m2)
                         #f
                         (append m1 m2))))))))
    ((vector? pat)
     (if (not (vector? form))
         #f
         (%eval-syntax-rules-match (vector->list pat) (vector->list form) ell literals)))
    (else
     (if (equal? pat form) '() #f))))

(define (%eval-collect-pattern-vars pat ell literals acc)
  (cond
    ((symbol? pat)
     (if (or (eq? pat '_) (and ell (eq? pat ell)) (memq pat literals) (memq pat acc))
         acc
         (cons pat acc)))
    ((pair? pat)
     (%eval-collect-pattern-vars (cdr pat) ell literals
       (%eval-collect-pattern-vars (car pat) ell literals acc)))
    ((vector? pat)
     (%eval-collect-pattern-vars (vector->list pat) ell literals acc))
    (else acc)))

(define (%eval-collect-template-binders tmpl pat-vars acc)
  (cond
    ((not (pair? tmpl)) acc)
    ((eq? (car tmpl) 'quote) acc)
    ((eq? (car tmpl) 'lambda)
     (let* ((formals (if (pair? (cdr tmpl)) (cadr tmpl) '()))
            (fvars (%eval-collect-formal-syms formals '()))
            (acc2 (let loop ((fs fvars) (a acc))
                    (if (null? fs) a
                        (let ((s (car fs)))
                          (loop (cdr fs) (if (or (memq s pat-vars) (memq s a)) a (cons s a))))))))
       (%eval-collect-template-binders (if (pair? (cdr tmpl)) (cddr tmpl) '()) pat-vars acc2)))
    ((memq (car tmpl) '(let let* letrec letrec*))
     (let* ((named? (and (eq? (car tmpl) 'let) (pair? (cdr tmpl)) (symbol? (cadr tmpl))))
            (name-vars (if (and named? (not (memq (cadr tmpl) pat-vars)) (not (memq (cadr tmpl) acc)))
                           (list (cadr tmpl))
                           '()))
            (bindings (if named? (if (pair? (cddr tmpl)) (caddr tmpl) '())
                          (if (pair? (cdr tmpl)) (cadr tmpl) '())))
            (body (if named? (if (pair? (cddr tmpl)) (cdddr tmpl) '())
                      (if (pair? (cdr tmpl)) (cddr tmpl) '())))
            (bvars (let loop ((bs (if (list? bindings) bindings '())) (a (append name-vars acc)))
                     (if (null? bs) a
                         (let ((b (car bs)))
                           (if (and (pair? b) (symbol? (car b))
                                    (not (memq (car b) pat-vars)) (not (memq (car b) a)))
                               (loop (cdr bs) (cons (car b) a))
                               (loop (cdr bs) a))))))
            (acc2 (%eval-collect-template-binders bindings pat-vars bvars)))
       (%eval-collect-template-binders body pat-vars acc2)))
    ((and (eq? (car tmpl) 'define) (pair? (cdr tmpl)))
     (let* ((target (cadr tmpl))
            (dname (cond ((symbol? target) target)
                         ((and (pair? target) (symbol? (car target))) (car target))
                         (else #f)))
            (acc2 (if (and dname (not (memq dname pat-vars)) (not (memq dname acc)))
                      (cons dname acc)
                      acc)))
       (%eval-collect-template-binders (cdr tmpl) pat-vars acc2)))
    (else
     (%eval-collect-template-binders (cdr tmpl) pat-vars
       (%eval-collect-template-binders (car tmpl) pat-vars acc)))))

(define (%eval-tmpl-uses-any-var? tmpl vars)
  (cond
    ((symbol? tmpl) (if (memq tmpl vars) #t #f))
    ((pair? tmpl)
     (or (%eval-tmpl-uses-any-var? (car tmpl) vars)
         (%eval-tmpl-uses-any-var? (cdr tmpl) vars)))
    ((vector? tmpl)
     (%eval-tmpl-uses-any-var? (vector->list tmpl) vars))
    (else #f)))

(define (%eval-find-ellipsis-entry bindings tmpl-elem ell literals)
  (let loop ((bs bindings))
    (if (null? bs)
        #f
        (let ((b (car bs)))
          (if (and (pair? b) (eq? (car b) '%ellipsis))
              (let* ((sub-pat (cadr b))
                     (pvars (%eval-collect-pattern-vars sub-pat ell literals '())))
                (if (%eval-tmpl-uses-any-var? tmpl-elem pvars)
                    (cddr b)
                    (loop (cdr bs))))
              (loop (cdr bs)))))))

(define (%eval-resolve-hyg-symbol sym bindings rename-map def-lex-env in-quote?)
  (let ((cell (assq sym bindings)))
    (if (and cell (not (eq? (car cell) '%ellipsis)))
        (cdr cell)
        (if in-quote?
            sym
            (let ((rcell (assq sym rename-map)))
              (if rcell
                  (cdr rcell)
                  (let ((lcell (assq sym def-lex-env)))
                    (if lcell
                        (let ((lv (cdr lcell)))
                          (if (and (pair? lv) (eq? (car lv) '%eval-local-macro))
                              (cons '%eval-hyg-macro-ref (cdr lv))
                              (cons '%eval-hyg-cell lcell)))
                        (let ((kw (assq sym *eval-hyg-keyword-map*)))
                          (if kw (cdr kw) sym))))))))))

(define (%eval-syntax-rules-expand tmpl bindings ell literals rename-map def-lex-env in-quote?)
  (cond
    ((symbol? tmpl)
     (%eval-resolve-hyg-symbol tmpl bindings rename-map def-lex-env in-quote?))
    ((pair? tmpl)
     (cond
       ;; Escaped ellipsis template: (ell sub-tmpl) -> expand sub-tmpl with ellipsis disabled
       ((and ell (eq? (car tmpl) ell) (pair? (cdr tmpl)) (null? (cddr tmpl)))
        (%eval-syntax-rules-expand (cadr tmpl) bindings #f literals rename-map def-lex-env in-quote?))
       ;; Preserve quoted data structure while substituting pattern vars & escaped ellipses
       ((and (not in-quote?) (eq? (car tmpl) 'quote) (pair? (cdr tmpl)))
        (list (let ((qkw (assq 'quote def-lex-env)))
                (if qkw (cons '%eval-hyg-cell qkw) '%hyg-quote))
              (%eval-syntax-rules-expand (cadr tmpl) bindings ell literals '() '() #t)))
       ;; Nested syntax-rules: keep inner pattern/literals unrenamed (substitute outer pat-vars only)
       ((and (not in-quote?) (eq? (car tmpl) 'syntax-rules) (pair? (cdr tmpl)))
        (let* ((has-custom? (symbol? (cadr tmpl)))
               (spec-head (if has-custom?
                              (list 'syntax-rules (cadr tmpl)
                                    (%eval-syntax-rules-expand (caddr tmpl) bindings ell literals '() '() #t))
                              (list 'syntax-rules
                                    (%eval-syntax-rules-expand (cadr tmpl) bindings ell literals '() '() #t))))
               (spec-clauses (if has-custom? (cdddr tmpl) (cddr tmpl)))
               (inner-ell (if has-custom? (cadr tmpl) '...))
               (inner-lits (if has-custom? (caddr tmpl) (cadr tmpl)))
               (expanded-clauses
                (map (lambda (cl)
                       (let* ((ipat (car cl))
                              (itmpl (cadr cl))
                              (ipvars (%eval-collect-pattern-vars
                                       (if (pair? ipat) (cdr ipat) ipat)
                                       inner-ell inner-lits '()))
                              (sub-ren (let flt ((rs rename-map) (acc '()))
                                         (if (null? rs) (reverse acc)
                                             (flt (cdr rs)
                                                  (if (memq (caar rs) ipvars) acc (cons (car rs) acc))))))
                              (sub-lex (let flt ((ls def-lex-env) (acc '()))
                                         (if (null? ls) (reverse acc)
                                             (flt (cdr ls)
                                                  (if (and (pair? (car ls)) (memq (caar ls) ipvars))
                                                      acc
                                                      (cons (car ls) acc)))))))
                         (list (%eval-syntax-rules-expand ipat bindings ell literals '() '() #t)
                               (%eval-syntax-rules-expand itmpl bindings ell literals sub-ren sub-lex #f))))
                     spec-clauses)))
          (append spec-head expanded-clauses)))
       ;; Ellipsis repetition in template: (elem ell . rest)
       ((and ell (pair? (cdr tmpl)) (eq? (cadr tmpl) ell))
        (let ((items (%eval-find-ellipsis-entry bindings (car tmpl) ell literals))
              (rest-expanded (%eval-syntax-rules-expand
                              (cddr tmpl) bindings ell literals rename-map def-lex-env in-quote?)))
          (if (not items)
              rest-expanded
              (let loop ((its items) (acc '()))
                (if (null? its)
                    (append (reverse acc) rest-expanded)
                    (loop (cdr its)
                          (cons (%eval-syntax-rules-expand
                                  (car tmpl)
                                  (append (car its) bindings)
                                  ell literals rename-map def-lex-env in-quote?)
                                acc)))))))
       (else
        (cons (%eval-syntax-rules-expand (car tmpl) bindings ell literals rename-map def-lex-env in-quote?)
              (%eval-syntax-rules-expand (cdr tmpl) bindings ell literals rename-map def-lex-env in-quote?)))))
    ((vector? tmpl)
     (list->vector (%eval-syntax-rules-expand (vector->list tmpl) bindings ell literals rename-map def-lex-env in-quote?)))
    (else tmpl)))

(define (%eval-compile-syntax-rules spec . opt-envs)
  (let* ((def-lex-env (if (pair? opt-envs) (car opt-envs) '()))
         (has-custom-ell? (and (pair? (cdr spec)) (symbol? (cadr spec))))
         (raw-ell (if has-custom-ell? (cadr spec) '...))
         (literals (if has-custom-ell? (caddr spec) (cadr spec)))
         (clauses (if has-custom-ell? (cdddr spec) (cddr spec)))
         (ell (if (memq raw-ell literals) #f raw-ell)))
    (lambda (form)
      (let loop ((cs clauses))
        (if (null? cs)
            (error "syntax-error: no matching syntax-rules clause" form)
            (let* ((clause (car cs))
                   (pat (car clause))
                   (tmpl (cadr clause))
                   (matched (if (and (pair? pat) (pair? form))
                                (%eval-syntax-rules-match (cdr pat) (cdr form) ell literals)
                                #f)))
              (if matched
                  (let* ((pat-vars (%eval-collect-pattern-vars (cdr pat) ell literals '()))
                         (binders (%eval-collect-template-binders tmpl pat-vars '()))
                         (rename-map (map (lambda (s) (cons s (%eval-hyg-gensym s))) binders)))
                    (%eval-syntax-rules-expand tmpl matched ell literals rename-map def-lex-env #f))
                  (loop (cdr cs)))))))))

(define (%r7rs-env-validate-mutability-list! exprs lex-bound env)
  (let loop ((es exprs))
    (cond
      ((null? es) #t)
      ((pair? es)
       (%r7rs-env-validate-mutability! (car es) lex-bound env)
       (loop (cdr es)))
      (else
       (%r7rs-env-validate-mutability! es lex-bound env)))))

(define (%r7rs-env-validate-mutability! expr lex-bound env)
  (if (%r7rs-env-mutable? env)
      #t
      (if (not (pair? expr))
          #t
          (let ((head (car expr)))
            (cond
              ((eq? head 'quote) #t)
              ((eq? head 'define)
               (error "define: cannot define in immutable environment" (cadr expr)))
              ((eq? head 'define-values)
               (error "define-values: cannot define in immutable environment" (cadr expr)))
              ((eq? head 'define-record-type)
               (error "define-record-type: cannot define in immutable environment" (cadr expr)))
              ((eq? head 'define-syntax)
               (error "define-syntax: cannot define macro in immutable environment" (cadr expr)))
              ((eq? head 'set!)
               (let ((var (cadr expr)))
                 (if (and (symbol? var) (memq var lex-bound))
                     (if (pair? (cddr expr))
                         (%r7rs-env-validate-mutability! (caddr expr) lex-bound env)
                         #t)
                     (error "set!: cannot mutate binding in immutable environment" var))))
              ((eq? head 'lambda)
               (let ((nb (%eval-collect-formal-syms (cadr expr) lex-bound)))
                 (%r7rs-env-validate-mutability-list! (cddr expr) nb env)))
              ((eq? head 'case-lambda)
               (let loop ((cs (cdr expr)))
                 (if (null? cs)
                     #t
                     (let* ((cl (car cs))
                            (nb (%eval-collect-formal-syms (car cl) lex-bound)))
                       (%r7rs-env-validate-mutability-list! (cdr cl) nb env)
                       (loop (cdr cs))))))
              ((eq? head 'let)
               (if (symbol? (cadr expr))
                   (let* ((name (cadr expr))
                          (bindings (caddr expr))
                          (vars (map (lambda (b) (car b)) bindings))
                          (inits (map (lambda (b) (cadr b)) bindings))
                          (nb (cons name (append vars lex-bound))))
                     (%r7rs-env-validate-mutability-list! inits lex-bound env)
                     (%r7rs-env-validate-mutability-list! (cdddr expr) nb env))
                   (let* ((bindings (cadr expr))
                          (vars (map (lambda (b) (car b)) bindings))
                          (inits (map (lambda (b) (cadr b)) bindings))
                          (nb (append vars lex-bound)))
                     (%r7rs-env-validate-mutability-list! inits lex-bound env)
                     (%r7rs-env-validate-mutability-list! (cddr expr) nb env))))
              ((eq? head 'let*)
               (let loop ((bs (cadr expr)) (cur lex-bound))
                 (if (null? bs)
                     (%r7rs-env-validate-mutability-list! (cddr expr) cur env)
                     (begin
                       (%r7rs-env-validate-mutability! (cadar bs) cur env)
                       (loop (cdr bs) (cons (caar bs) cur))))))
              ((or (eq? head 'letrec) (eq? head 'letrec*))
               (let* ((bindings (cadr expr))
                      (vars (map (lambda (b) (car b)) bindings))
                      (inits (map (lambda (b) (cadr b)) bindings))
                      (nb (append vars lex-bound)))
                 (%r7rs-env-validate-mutability-list! inits nb env)
                 (%r7rs-env-validate-mutability-list! (cddr expr) nb env)))
              ((eq? head 'let-values)
               (let loop ((cs (cadr expr)) (nb lex-bound))
                 (if (null? cs)
                     (%r7rs-env-validate-mutability-list! (cddr expr) nb env)
                     (begin
                       (%r7rs-env-validate-mutability! (cadar cs) lex-bound env)
                       (loop (cdr cs) (%eval-collect-formal-syms (caar cs) nb))))))
              ((eq? head 'let*-values)
               (let loop ((cs (cadr expr)) (cur lex-bound))
                 (if (null? cs)
                     (%r7rs-env-validate-mutability-list! (cddr expr) cur env)
                     (begin
                       (%r7rs-env-validate-mutability! (cadar cs) cur env)
                       (loop (cdr cs) (%eval-collect-formal-syms (caar cs) cur))))))
              ((eq? head 'do)
               (let* ((specs (cadr expr))
                      (vars (map (lambda (s) (car s)) specs))
                      (inits (map (lambda (s) (cadr s)) specs))
                      (steps (map (lambda (s) (if (null? (cddr s)) (car s) (caddr s))) specs))
                      (nb (append vars lex-bound)))
                 (%r7rs-env-validate-mutability-list! inits lex-bound env)
                 (%r7rs-env-validate-mutability-list! steps nb env)
                 (%r7rs-env-validate-mutability-list! (caddr expr) nb env)
                 (%r7rs-env-validate-mutability-list! (cdddr expr) nb env)))
              ((eq? head 'guard)
               (let* ((spec (cadr expr))
                      (var (car spec))
                      (clauses (cdr spec)))
                 (%r7rs-env-validate-mutability-list! clauses (cons var lex-bound) env)
                 (%r7rs-env-validate-mutability-list! (cddr expr) lex-bound env)))
              (else
               (%r7rs-env-validate-mutability-list! expr lex-bound env)))))))

(define *r7rs-eval-case-a-hook-box* (make-vector 1 #f))

(define (%r7rs-set-eval-backend! proc)
  (vector-set! *r7rs-eval-case-a-hook-box* 0 proc))

(define eval
  (case-lambda
    ((expr)
     (%r7rs-eval expr (interaction-environment)))
    ((expr env)
     (%r7rs-eval expr env))))

(define (%r7rs-eval expr env)
  (if (not (environment? env))
      (error "eval: expected environment specifier" env)
      (begin
        (%r7rs-env-validate-mutability! expr '() env)
        (let ((hook (vector-ref *r7rs-eval-case-a-hook-box* 0)))
          (if hook
              (hook expr env)
              (%eval-core expr '() env))))))

(define load
  (case-lambda
    ((filename)
     (load filename (interaction-environment)))
    ((filename env)
     (if (not (string? filename))
         (error "load: expected string filename" filename)
         (if (not (environment? env))
             (error "load: expected environment specifier" env)
             (let* ((resolved (ulisp-resolve-load-path filename))
                    (port (open-input-file resolved)))
               (if (not port)
                   (error "load: unable to open file" filename)
                   (dynamic-wind
                     (lambda () (if #f #f))
                     (lambda ()
                       (let loop ()
                         (let ((expr (port-read port)))
                           (if (eof-object? expr)
                               #t
                               (begin
                                 (eval expr env)
                                 (loop))))))
                     (lambda ()
                       (close-port port))))))))))
