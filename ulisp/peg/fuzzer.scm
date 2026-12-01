;;; =======================================================================
;;; ULisp Self-DAST: Seeded PEG Grammar Inverter & Fuzzing Engine
;;; Conforms to DSN-33-04 & Issue #996 (THREAT-996-1, THREAT-996-4)
;;; =======================================================================
;;; Pure Scheme, self-hosting subset safe:
;;;   - No local `set!` (boxed state via (cons v '()) + set-car!)
;;;   - No dotted variadics, no case-lambda > 6 params
;;;   - Only 2-arg `+` / `*`, only 1-arg `make-string` / `make-vector`
;;;   - Always test pair? before procedure? on polymorphic values
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 1. Deterministic Boxed PRNG (31-bit Xorshift)
;;; -----------------------------------------------------------------------

(define (make-peg-rng seed)
  (let ((s (if (or (not (integer? seed)) (= seed 0))
               123456789
               (if (< seed 0) (- 0 seed) seed))))
    (cons (bitwise-and s 2147483647) '())))

(define (peg-rng-seed rng)
  (car rng))

(define (peg-rng-set! rng seed)
  (let ((s (if (= seed 0) 123456789 (bitwise-and (if (< seed 0) (- 0 seed) seed) 2147483647))))
    (set-car! rng s)
    s))

(define (%peg-rng-xor a b)
  (- (bitwise-ior a b) (bitwise-and a b)))

(define (peg-rng-next! rng)
  (let* ((seed (car rng))
         (x1 (%peg-rng-xor seed (bitwise-and (* seed 8192) 2147483647)))
         (x2 (%peg-rng-xor x1 (quotient x1 131072)))
         (x3 (%peg-rng-xor x2 (bitwise-and (* x2 32) 2147483647)))
         (next (if (= x3 0) 123456789 x3)))
    (set-car! rng next)
    next))

(define (peg-rng-range! rng lo hi)
  (if (>= lo hi)
      lo
      (let ((span (+ (- hi lo) 1)))
        (+ lo (modulo (peg-rng-next! rng) span)))))

(define (peg-rng-bool! rng)
  (= (modulo (peg-rng-next! rng) 2) 0))

(define (peg-rng-pick! rng lst)
  (if (null? lst)
      #f
      (let ((len (length lst)))
        (list-ref lst (peg-rng-range! rng 0 (- len 1))))))

(define (%peg-string-fill-char! s ch idx len)
  (if (< idx len)
      (begin
        (string-set! s idx ch)
        (%peg-string-fill-char! s ch (+ idx 1) len))
      s))

(define (%peg-fuzz-make-filled-string len ch)
  (let ((s (make-string len)))
    (%peg-string-fill-char! s ch 0 len)))

;;; -----------------------------------------------------------------------
;;; 2. Minimum Derivation Height Fixed-Point Analysis (THREAT-996-1)
;;; -----------------------------------------------------------------------

(define *peg-fuzz-inf-height* 999999)

(define (%peg-cap-height h)
  (if (>= h *peg-fuzz-inf-height*) *peg-fuzz-inf-height* h))

(define (%peg-add-height a b)
  (if (or (>= a *peg-fuzz-inf-height*) (>= b *peg-fuzz-inf-height*))
      *peg-fuzz-inf-height*
      (%peg-cap-height (+ a b))))

(define (%peg-lookup-height alist sym)
  (let ((e (assq sym alist)))
    (if e (cdr e) *peg-fuzz-inf-height*)))

(define (%peg-expr-min-height expr height-alist)
  (cond
    ((peg-lit-expr? expr) 0)
    ((peg-regex-expr? expr) 0)
    ((peg-char-class-expr? expr) 0)
    ((peg-any-char-expr? expr) 0)
    ((peg-cut-expr? expr) 0)
    ((peg-line-start-expr? expr) 0)
    ((peg-pred-expr? expr) 0)
    ((peg-opt-expr? expr) 0)
    ((peg-rule-ref-expr? expr)
     (%peg-add-height 1 (%peg-lookup-height height-alist (peg-rule-ref-expr-name expr))))
    ((peg-named-expr? expr)
     (%peg-expr-min-height (peg-named-expr-expr expr) height-alist))
    ((peg-action-expr? expr)
     (%peg-expr-min-height (peg-action-expr-expr expr) height-alist))
    ((peg-repeat-expr? expr)
     (if (= (peg-repeat-expr-min-count expr) 0)
         0
         (%peg-expr-min-height (peg-repeat-expr-expr expr) height-alist)))
    ((peg-gather-expr? expr)
     (if (peg-gather-expr-one-or-more? expr)
         (%peg-expr-min-height (peg-gather-expr-elem expr) height-alist)
         0))
    ((peg-seq-expr? expr)
     (let loop ((es (peg-seq-expr-elements expr)) (h 0))
       (if (null? es)
           h
           (let ((eh (%peg-expr-min-height (car es) height-alist)))
             (loop (cdr es) (if (> eh h) eh h))))))
    ((peg-choice-expr? expr)
     (let loop ((alts (peg-choice-expr-alternatives expr)) (best *peg-fuzz-inf-height*))
       (if (null? alts)
           best
           (let ((ah (%peg-expr-min-height (car alts) height-alist)))
             (loop (cdr alts) (if (< ah best) ah best))))))
    (else 0)))

(define (peg-compute-grammar-min-heights grammar-ast)
  (let* ((rules (peg-grammar-def-rules grammar-ast))
         (init (map (lambda (r) (cons (peg-rule-def-name r) *peg-fuzz-inf-height*)) rules))
         (max-iters (+ (length rules) 6)))
    (let fp ((cur init) (iter 0))
      (if (>= iter max-iters)
          cur
          (let ((changed-box (cons #f '())))
            (let ((next
                   (map (lambda (r)
                          (let* ((rname (peg-rule-def-name r))
                                 (old-h (%peg-lookup-height cur rname))
                                 (new-h (%peg-expr-min-height (peg-rule-def-expr r) cur)))
                            (if (< new-h old-h)
                                (set-car! changed-box #t))
                            (cons rname (if (< new-h old-h) new-h old-h))))
                        rules)))
              (if (car changed-box)
                  (fp next (+ iter 1))
                  next)))))))

;;; -----------------------------------------------------------------------
;;; 3. Character-Class & Regex Sampling Helpers
;;; -----------------------------------------------------------------------

(define (%peg-parse-char-class-candidates spec)
  (let ((len (string-length spec))
        (out-box (cons '() '())))
    (let loop ((i 0))
      (if (< i len)
          (let ((c (string-ref spec i)))
            (cond
              ((and (char=? c #\\) (< (+ i 1) len))
               (let* ((esc (string-ref spec (+ i 1)))
                      (ch (cond
                            ((char=? esc #\n) #\newline)
                            ((char=? esc #\r) #\return)
                            ((char=? esc #\t) #\tab)
                            ((char=? esc #\s) #\space)
                            (else esc))))
                 (set-car! out-box (cons ch (car out-box)))
                 (loop (+ i 2))))
              ((and (< (+ i 2) len)
                    (char=? (string-ref spec (+ i 1)) #\-))
               (let ((lo (char->integer c))
                     (hi (char->integer (string-ref spec (+ i 2)))))
                 (let rloop ((k lo) (count 0))
                   (if (and (<= k hi) (< count 64))
                       (begin
                         (set-car! out-box (cons (integer->char k) (car out-box)))
                         (rloop (+ k 1) (+ count 1)))))
                 (loop (+ i 3))))
              (else
               (set-car! out-box (cons c (car out-box)))
               (loop (+ i 1)))))))
    (if (null? (car out-box))
        (list #\a)
        (reverse (car out-box)))))

(define (%peg-sample-char-class spec inverted? rng)
  (let ((cands (%peg-parse-char-class-candidates spec)))
    (if (not inverted?)
        (string (peg-rng-pick! rng cands))
        (let ((pool (list #\a #\b #\z #\0 #\9 #\_ #\+ #\space #\: #\;)))
          (let loop ((ps pool))
            (cond
              ((null? ps) "x")
              ((not (memv (car ps) cands)) (string (car ps)))
              (else (loop (cdr ps)))))))))

(define (%peg-split-top-regex-alts pat)
  (let ((len (string-length pat))
        (alts-box (cons '() '()))
        (depth-box (cons 0 '()))
        (in-cls-box (cons #f '()))
        (start-box (cons 0 '())))
    (let loop ((i 0))
      (if (>= i len)
          (set-car! alts-box (cons (substring pat (car start-box) len) (car alts-box)))
          (let ((c (string-ref pat i)))
            (cond
              ((and (char=? c #\\) (< (+ i 1) len))
               (loop (+ i 2)))
              ((char=? c #\[)
               (set-car! in-cls-box #t)
               (loop (+ i 1)))
              ((and (car in-cls-box) (char=? c #\]))
               (set-car! in-cls-box #f)
               (loop (+ i 1)))
              ((car in-cls-box)
               (loop (+ i 1)))
              ((char=? c #\()
               (set-car! depth-box (+ (car depth-box) 1))
               (loop (+ i 1)))
              ((char=? c #\))
               (set-car! depth-box (if (> (car depth-box) 0) (- (car depth-box) 1) 0))
               (loop (+ i 1)))
              ((and (= (car depth-box) 0) (char=? c #\|))
               (set-car! alts-box (cons (substring pat (car start-box) i) (car alts-box)))
               (set-car! start-box (+ i 1))
               (loop (+ i 1)))
              (else
               (loop (+ i 1)))))))
    (reverse (car alts-box))))

(define (%peg-find-matching-paren s open-idx len)
  (let loop ((i (+ open-idx 1)) (depth 1) (in-cls #f))
    (if (>= i len)
        (- len 1)
        (let ((c (string-ref s i)))
          (cond
            ((and (char=? c #\\) (< (+ i 1) len))
             (loop (+ i 2) depth in-cls))
            ((and (not in-cls) (char=? c #\[))
             (loop (+ i 1) depth #t))
            ((and in-cls (char=? c #\]))
             (loop (+ i 1) depth #f))
            (in-cls
             (loop (+ i 1) depth #t))
            ((char=? c #\()
             (loop (+ i 1) (+ depth 1) #f))
            ((char=? c #\))
             (if (= depth 1) i (loop (+ i 1) (- depth 1) #f)))
            (else
             (loop (+ i 1) depth #f)))))))

(define (%peg-find-matching-bracket s open-idx len)
  (let loop ((i (+ open-idx 1)))
    (cond
      ((>= i len) (- len 1))
      ((and (char=? (string-ref s i) #\\) (< (+ i 1) len))
       (loop (+ i 2)))
      ((and (> i (+ open-idx 1)) (char=? (string-ref s i) #\]))
       i)
      (else (loop (+ i 1))))))

(define (%peg-sample-regex-escape esc-ch rng)
  (cond
    ((char=? esc-ch #\d) (string (integer->char (peg-rng-range! rng 48 57))))
    ((char=? esc-ch #\w) (string (peg-rng-pick! rng '(#\a #\b #\x #\0 #\_))))
    ((char=? esc-ch #\s) " ")
    ((char=? esc-ch #\n) "\n")
    ((char=? esc-ch #\t) "\t")
    ((char=? esc-ch #\r) "\r")
    ((char=? esc-ch #\D) "a")
    ((char=? esc-ch #\W) " ")
    ((char=? esc-ch #\S) "a")
    ((char=? esc-ch #\b) "")
    ((char=? esc-ch #\B) "")
    (else (string esc-ch))))

(define (%peg-sample-regex-piece pat rng depth)
  (if (> depth 8)
      ""
      (let* ((alts (%peg-split-top-regex-alts pat))
             (chosen (if (> (length alts) 1) (peg-rng-pick! rng alts) (car alts)))
             (len (string-length chosen))
             (p (open-output-string)))
        (let loop ((i 0))
          (if (< i len)
              (let ((c (string-ref chosen i)))
                (cond
                  ((char=? c #\^) (loop (+ i 1)))
                  ((char=? c #\$) (loop (+ i 1)))
                  ((char=? c #\\)
                   (let* ((atom (if (< (+ i 1) len)
                                    (%peg-sample-regex-escape (string-ref chosen (+ i 1)) rng)
                                    "\\"))
                          (next-i (if (< (+ i 1) len) (+ i 2) (+ i 1)))
                          (q (if (< next-i len) (string-ref chosen next-i) (integer->char 0)))
                          (after-i (if (or (char=? q #\*) (char=? q #\+) (char=? q #\?))
                                       (+ next-i 1)
                                       next-i)))
                     (cond
                       ((char=? q #\*) (if (peg-rng-bool! rng) (display atom p)))
                       ((char=? q #\+) (display atom p))
                       ((char=? q #\?) (if (peg-rng-bool! rng) (display atom p)))
                       (else (display atom p)))
                     (loop after-i)))
                  ((char=? c #\[)
                   (let* ((close-i (%peg-find-matching-bracket chosen i len))
                          (raw-spec (if (> close-i (+ i 1))
                                        (substring chosen (+ i 1) close-i)
                                        "a-z"))
                          (inv? (and (> (string-length raw-spec) 0)
                                     (char=? (string-ref raw-spec 0) #\^)))
                          (spec (if inv?
                                    (substring raw-spec 1 (string-length raw-spec))
                                    raw-spec))
                          (next-i (+ close-i 1))
                          (q (if (< next-i len) (string-ref chosen next-i) (integer->char 0)))
                          (after-i (if (or (char=? q #\*) (char=? q #\+) (char=? q #\?))
                                       (+ next-i 1)
                                       next-i))
                          (reps (cond
                                  ((char=? q #\*) (peg-rng-range! rng 0 2))
                                  ((char=? q #\+) (peg-rng-range! rng 1 3))
                                  ((char=? q #\?) (peg-rng-range! rng 0 1))
                                  (else 1))))
                     (let rloop ((k 0))
                       (if (< k reps)
                           (begin
                             (display (%peg-sample-char-class spec inv? rng) p)
                             (rloop (+ k 1)))))
                     (loop after-i)))
                  ((char=? c #\()
                   (let* ((close-i (%peg-find-matching-paren chosen i len))
                          (raw-sub (if (> close-i (+ i 1))
                                       (substring chosen (+ i 1) close-i)
                                       ""))
                          (sub-len (string-length raw-sub))
                          (lookahead? (and (>= sub-len 1)
                                           (char=? (string-ref raw-sub 0) #\?)
                                           (not (and (>= sub-len 2)
                                                     (char=? (string-ref raw-sub 1) #\:)))))
                          (clean-sub (if (and (>= sub-len 2)
                                              (char=? (string-ref raw-sub 0) #\?)
                                              (char=? (string-ref raw-sub 1) #\:))
                                         (substring raw-sub 2 sub-len)
                                         raw-sub))
                          (next-i (+ close-i 1))
                          (q (if (< next-i len) (string-ref chosen next-i) (integer->char 0)))
                          (after-i (if (or (char=? q #\*) (char=? q #\+) (char=? q #\?))
                                       (+ next-i 1)
                                       next-i)))
                     (if (not lookahead?)
                         (let ((reps (cond
                                       ((char=? q #\*) (peg-rng-range! rng 0 2))
                                       ((char=? q #\+) (peg-rng-range! rng 1 2))
                                       ((char=? q #\?) (peg-rng-range! rng 0 1))
                                       (else 1))))
                           (let rloop ((k 0))
                             (if (< k reps)
                                 (begin
                                   (display (%peg-sample-regex-piece clean-sub rng (+ depth 1)) p)
                                   (rloop (+ k 1)))))))
                     (loop after-i)))
                  (else
                   (let* ((ch-str (if (char=? c #\.) "a" (string c)))
                          (next-i (+ i 1))
                          (q (if (< next-i len) (string-ref chosen next-i) (integer->char 0)))
                          (after-i (if (or (char=? q #\*) (char=? q #\+) (char=? q #\?))
                                       (+ next-i 1)
                                       next-i)))
                     (cond
                       ((char=? q #\*) (if (peg-rng-bool! rng) (display ch-str p)))
                       ((char=? q #\+) (display ch-str p))
                       ((char=? q #\?) (if (peg-rng-bool! rng) (display ch-str p)))
                       (else (display ch-str p)))
                     (loop after-i)))))))
        (get-output-string p))))

;;; -----------------------------------------------------------------------
;;; 4. 14-Node PEG Grammar Inversion Generator
;;; -----------------------------------------------------------------------

(define (%peg-builtin-rule-fallback rule-sym rng mode)
  (cond
    ((memq rule-sym '(ENDMARKER EOF eof)) "")
    ((memq rule-sym '(NEWLINE nl)) "\n")
    ((memq rule-sym '(NAME IDENTIFIER ident id))
     (if (eq? mode 'boundary) "ident_boundary_0123456789" "x1"))
    ((memq rule-sym '(NUMBER INT integer num))
     (if (eq? mode 'boundary)
         (peg-rng-pick! rng '("0" "1" "-1" "2147483647" "65535"))
         (number->string (peg-rng-range! rng 0 99))))
    ((eq? rule-sym 'STRING) "\"abc\"")
    (else "")))

(define (%peg-find-rule rules sym)
  (let loop ((rs rules))
    (cond
      ((null? rs) #f)
      ((eq? (peg-rule-def-name (car rs)) sym) (car rs))
      (else (loop (cdr rs))))))

(define (%peg-min-height-alternatives alts heights)
  (if (null? alts)
      '()
      (let* ((scored (map (lambda (a) (cons (%peg-expr-min-height a heights) a)) alts))
             (min-h (let loop ((xs scored) (best *peg-fuzz-inf-height*))
                      (if (null? xs)
                          best
                          (let ((h (caar xs)))
                            (loop (cdr xs) (if (< h best) h best)))))))
        (let filter-loop ((xs scored) (acc '()))
          (if (null? xs)
              (reverse acc)
              (if (= (caar xs) min-h)
                  (filter-loop (cdr xs) (cons (cdar xs) acc))
                  (filter-loop (cdr xs) acc)))))))

(define (%peg-gen-expr expr rules heights rng mode depth fuel-box)
  (if (<= (car fuel-box) 0)
      ""
      (begin
        (set-car! fuel-box (- (car fuel-box) 1))
        (cond
          ((peg-lit-expr? expr)
           (peg-lit-expr-val expr))
          ((peg-regex-expr? expr)
           (%peg-sample-regex-piece (peg-regex-expr-pattern expr) rng 0))
          ((peg-char-class-expr? expr)
           (%peg-sample-char-class (peg-char-class-expr-spec expr)
                                   (peg-char-class-expr-inverted? expr)
                                   rng))
          ((peg-any-char-expr? expr)
           (string (peg-rng-pick! rng '(#\a #\0 #\_ #\x))))
          ((peg-cut-expr? expr) "")
          ((peg-line-start-expr? expr) "")
          ((peg-pred-expr? expr) "")
          ((peg-named-expr? expr)
           (%peg-gen-expr (peg-named-expr-expr expr) rules heights rng mode depth fuel-box))
          ((peg-action-expr? expr)
           (%peg-gen-expr (peg-action-expr-expr expr) rules heights rng mode depth fuel-box))
          ((peg-opt-expr? expr)
           (if (or (<= depth 1) (< (car fuel-box) 16))
               ""
               (if (or (eq? mode 'boundary) (peg-rng-bool! rng))
                   (%peg-gen-expr (peg-opt-expr-expr expr) rules heights rng mode (- depth 1) fuel-box)
                   "")))
          ((peg-repeat-expr? expr)
           (let* ((min-c (peg-repeat-expr-min-count expr))
                  (max-c (peg-repeat-expr-max-count expr))
                  (raw-hi (if (and max-c (< max-c 5)) max-c (if (eq? mode 'boundary) 4 2)))
                  (cnt (if (or (<= depth 1) (< (car fuel-box) 24))
                           min-c
                           (peg-rng-range! rng min-c (if (< raw-hi min-c) min-c raw-hi))))
                  (p (open-output-string)))
             (let rloop ((k 0))
               (if (< k cnt)
                   (begin
                     (display (%peg-gen-expr (peg-repeat-expr-expr expr) rules heights rng mode (- depth 1) fuel-box) p)
                     (rloop (+ k 1)))))
             (get-output-string p)))
          ((peg-gather-expr? expr)
           (let* ((one-more? (peg-gather-expr-one-or-more? expr))
                  (min-c (if one-more? 1 0))
                  (hi (if (eq? mode 'boundary) 4 2))
                  (cnt (if (or (<= depth 1) (< (car fuel-box) 24))
                           min-c
                           (peg-rng-range! rng min-c hi)))
                  (p (open-output-string)))
             (if (> cnt 0)
                 (begin
                   (display (%peg-gen-expr (peg-gather-expr-elem expr) rules heights rng mode (- depth 1) fuel-box) p)
                   (let gloop ((k 1))
                     (if (< k cnt)
                         (begin
                           (display (%peg-gen-expr (peg-gather-expr-sep expr) rules heights rng mode (- depth 1) fuel-box) p)
                           (display (%peg-gen-expr (peg-gather-expr-elem expr) rules heights rng mode (- depth 1) fuel-box) p)
                           (gloop (+ k 1)))))))
             (get-output-string p)))
          ((peg-seq-expr? expr)
           (let ((p (open-output-string)))
             (for-each
              (lambda (el)
                (display (%peg-gen-expr el rules heights rng mode depth fuel-box) p))
              (peg-seq-expr-elements expr))
             (get-output-string p)))
          ((peg-choice-expr? expr)
           (let* ((alts (peg-choice-expr-alternatives expr))
                  (pool (if (or (<= depth 1) (< (car fuel-box) 32))
                            (%peg-min-height-alternatives alts heights)
                            alts))
                  (chosen (peg-rng-pick! rng (if (null? pool) alts pool))))
             (if chosen
                 (%peg-gen-expr chosen rules heights rng mode (- depth 1) fuel-box)
                 "")))
          ((peg-rule-ref-expr? expr)
           (let* ((target (peg-rule-ref-expr-name expr))
                  (rdef (%peg-find-rule rules target)))
             (if rdef
                 (%peg-gen-expr (peg-rule-def-expr rdef) rules heights rng mode (- depth 1) fuel-box)
                 (%peg-builtin-rule-fallback target rng mode))))
          (else "")))))

(define (peg-fuzz-mutate-chaos str rng)
  (let* ((len (string-length str))
         (op (peg-rng-range! rng 0 4)))
    (cond
      ((= len 0)
       (if (peg-rng-bool! rng)
           (string (integer->char 0) #\a)
           (string (integer->char 255) (integer->char 128) #\!)))
      ((= op 0)
       ;; Random truncation / deletion
       (let ((cut (peg-rng-range! rng 0 (- len 1))))
         (string-append (substring str 0 cut) (substring str (+ cut 1) len))))
      ((= op 1)
       ;; Byte flip / printable mutation
       (let ((idx (peg-rng-range! rng 0 (- len 1)))
             (ch (integer->char (peg-rng-range! rng 33 126))))
         (string-append (substring str 0 idx)
                        (string ch)
                        (substring str (+ idx 1) len))))
      ((= op 2)
       ;; Embedded NUL insertion (THREAT safety test)
       (let ((idx (peg-rng-range! rng 0 len)))
         (string-append (substring str 0 idx)
                        (string (integer->char 0))
                        (substring str idx len))))
      ((= op 3)
       ;; UTF-8 high-byte boundary / invalid sequence injection
       (let ((idx (peg-rng-range! rng 0 len)))
         (string-append (substring str 0 idx)
                        (string (integer->char 240) (integer->char 159) (integer->char 128))
                        (substring str idx len))))
      (else
       ;; Deeply unbalanced bracket stress
       (string-append "(((((((" str ")))))")))))

(define (peg-fuzz-generate grammar-ast start-rule rng mode max-depth fuel)
  (let* ((rules (peg-grammar-def-rules grammar-ast))
         (heights (peg-compute-grammar-min-heights grammar-ast))
         (entry (or (%peg-find-rule rules start-rule)
                    (if (pair? rules) (car rules) #f)))
         (fuel-box (cons fuel '())))
    (if (not entry)
        ""
        (let ((base (%peg-gen-expr (peg-rule-def-expr entry) rules heights rng mode max-depth fuel-box)))
          (if (eq? mode 'chaos)
              (peg-fuzz-mutate-chaos base rng)
              base)))))

;;; -----------------------------------------------------------------------
;;; 5. Semantics-Preserving Metamorphic Generators (Scheme & C99)
;;; -----------------------------------------------------------------------

(define (peg-fuzz-metamorphic-scheme expr rng)
  (let ((k (peg-rng-range! rng 0 4)))
    (cond
      ((= k 0)
       (list '+ expr 0))
      ((= k 1)
       (list '* expr 1))
      ((= k 2)
       (list 'if #f 99999 expr))
      ((= k 3)
       (list 'let (list (list '_meta_tmp 0)) (list '+ expr '_meta_tmp)))
      (else
       (list 'stage-now (list '+ expr (list 'stage-now 0)))))))

(define (peg-fuzz-metamorphic-c99 body-stmt ret-expr rng)
  (let ((k (peg-rng-range! rng 0 2)))
    (cond
      ((= k 0)
       (string-append "  if (0) { return 999; }\n" body-stmt "  return (" ret-expr ") + 0;\n"))
      ((= k 1)
       (string-append body-stmt "  return ((" ret-expr ") * 1);\n"))
      (else
       (string-append "  int _meta_z = 0;\n" body-stmt "  return (" ret-expr ") + _meta_z;\n")))))
