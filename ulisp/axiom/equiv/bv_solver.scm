;;; =======================================================================
;;; ULisp Axiom TCB Kernel: Bitvector Bit-Blaster & LRAT-Verified Bridge
;;; Conforms to DSN-33-46 §3.5, §5.1, Issue #1040 (F3) & Issue #1058 (V4-1)
;;; =======================================================================
;;; Provides:
;;;   - Bitvector bit-blaster & Tseitin CSE encoder (constant propagation)
;;;   - Untrusted SAT search delegation (bv-search-solve in bv_search.scm)
;;;   - Mandatory minimal-TCB LRAT verification (lrat-verify-unsat-detailed
;;;     in lrat_checker.scm) for EVERY UNSAT claim (never trusts solver)
;;;   - Staged refutation (8-bit fast CEX verified at 64-bit) + exact 64-bit
;;;     LRAT-checked UNSAT proof (CWE-681 & CWE-345 sound)
;;;   - Fail-closed 'unknown on conflict budget or LRAT rejection (CWE-400)
;;;
;;; TCB & Self-hosting constraints:
;;;   - ZERO external Lean4/Z3/process/file/CLI/stats dependencies
;;;   - Zero local set!, 2-arg arithmetic only, no dotted variadics, no Gauche
;;; =======================================================================

(define *axiom-bv-max-conflicts* (cons 4096 '()))
(define *axiom-bv-search-proc* (cons bv-search-solve '()))

(define (axiom-bv-max-conflicts)
  (car *axiom-bv-max-conflicts*))

(define (axiom-bv-set-max-conflicts! n)
  (if (and (integer? n) (> n 0))
      (begin
        (set-car! *axiom-bv-max-conflicts* n)
        #t)
      #f))

(define (axiom-bv-set-search-proc! proc)
  (if (procedure? proc)
      (begin
        (set-car! *axiom-bv-search-proc* proc)
        #t)
      #f))

(define (axiom-bv-reset-search-proc!)
  (set-car! *axiom-bv-search-proc* bv-search-solve)
  #t)

;;; -----------------------------------------------------------------------
;;; 1. Tseitin Gate Encoder with Constant Propagation & Hash-Consed CSE
;;;    (CDCL solver extracted to untrusted bv_search.scm; checked by lrat_checker.scm)
;;; -----------------------------------------------------------------------

;; Constant boolean literals for bit-blaster (never passed into CDCL directly):
;;   *bv-true-lit*  = -1
;;   *bv-false-lit* = -2

(define *bv-true-lit* -1)
(define *bv-false-lit* -2)

(define (%bv-make-ctx width)
  ;; #(width next-var-box clauses-box unsat-box var-map-box gate-cache-box)
  (vector width (cons 1 '()) (cons '() '()) (cons #f '()) (cons '() '()) (cons '() '())))

(define (%bv-ctx-width ctx)      (vector-ref ctx 0))
(define (%bv-ctx-next-box ctx)   (vector-ref ctx 1))
(define (%bv-ctx-clauses ctx)    (vector-ref ctx 2))
(define (%bv-ctx-unsat? ctx)     (car (vector-ref ctx 3)))
(define (%bv-ctx-set-unsat! ctx) (set-car! (vector-ref ctx 3) #t))
(define (%bv-ctx-varmap ctx)     (vector-ref ctx 4))
(define (%bv-ctx-gates ctx)      (vector-ref ctx 5))

(define (%bv-new-lit! ctx)
  (let* ((b (vector-ref ctx 1))
         (v (car b)))
    (set-car! b (+ v 1))
    (* 2 v)))

(define (%bv-lit-not l)
  (cond
    ((= l *bv-true-lit*) *bv-false-lit*)
    ((= l *bv-false-lit*) *bv-true-lit*)
    (else (%cdcl-lit-neg l))))

(define (%bv-emit! ctx raw-lits)
  (let loop ((xs raw-lits) (acc '()) (taut? #f))
    (if taut?
        #t
        (if (null? xs)
            (if (null? acc)
                (begin
                  (%bv-ctx-set-unsat! ctx)
                  (let ((cbox (%bv-ctx-clauses ctx)))
                    (set-car! cbox (cons '() (car cbox)))))
                (let ((cbox (%bv-ctx-clauses ctx)))
                  (set-car! cbox (cons (reverse acc) (car cbox)))))
            (let ((l (car xs)))
              (cond
                ((= l *bv-true-lit*) (loop '() acc #t))
                ((= l *bv-false-lit*) (loop (cdr xs) acc #f))
                (else (loop (cdr xs) (cons l acc) #f))))))))

(define (%bv-gate-lookup ctx op a b)
  (let ((key (list op a b)))
    (let ((hit (assoc key (car (%bv-ctx-gates ctx)))))
      (if hit (cdr hit) #f))))

(define (%bv-gate-save! ctx op a b out)
  (let ((gbox (%bv-ctx-gates ctx)))
    (if (< (length (car gbox)) 4096)
        (set-car! gbox (cons (cons (list op a b) out) (car gbox)))))
  out)

(define (%bv-gate-and ctx a b)
  (cond
    ((or (= a *bv-false-lit*) (= b *bv-false-lit*)) *bv-false-lit*)
    ((= a *bv-true-lit*) b)
    ((= b *bv-true-lit*) a)
    ((= a b) a)
    ((= a (%bv-lit-not b)) *bv-false-lit*)
    (else
     (let* ((la (if (< a b) a b))
            (lb (if (< a b) b a))
            (hit (%bv-gate-lookup ctx 'and la lb)))
       (if hit
           hit
           (let ((out (%bv-new-lit! ctx)))
             (%bv-emit! ctx (list (%bv-lit-not out) la))
             (%bv-emit! ctx (list (%bv-lit-not out) lb))
             (%bv-emit! ctx (list out (%bv-lit-not la) (%bv-lit-not lb)))
             (%bv-gate-save! ctx 'and la lb out)))))))

(define (%bv-gate-or ctx a b)
  (cond
    ((or (= a *bv-true-lit*) (= b *bv-true-lit*)) *bv-true-lit*)
    ((= a *bv-false-lit*) b)
    ((= b *bv-false-lit*) a)
    ((= a b) a)
    ((= a (%bv-lit-not b)) *bv-true-lit*)
    (else
     (let* ((la (if (< a b) a b))
            (lb (if (< a b) b a))
            (hit (%bv-gate-lookup ctx 'or la lb)))
       (if hit
           hit
           (let ((out (%bv-new-lit! ctx)))
             (%bv-emit! ctx (list (%bv-lit-not la) out))
             (%bv-emit! ctx (list (%bv-lit-not lb) out))
             (%bv-emit! ctx (list (%bv-lit-not out) la lb))
             (%bv-gate-save! ctx 'or la lb out)))))))

(define (%bv-gate-xor ctx a b)
  (cond
    ((= a *bv-false-lit*) b)
    ((= b *bv-false-lit*) a)
    ((= a *bv-true-lit*) (%bv-lit-not b))
    ((= b *bv-true-lit*) (%bv-lit-not a))
    ((= a b) *bv-false-lit*)
    ((= a (%bv-lit-not b)) *bv-true-lit*)
    (else
     (let* ((la (if (< a b) a b))
            (lb (if (< a b) b a))
            (hit (%bv-gate-lookup ctx 'xor la lb)))
       (if hit
           hit
           (let ((out (%bv-new-lit! ctx)))
             (%bv-emit! ctx (list (%bv-lit-not la) (%bv-lit-not lb) (%bv-lit-not out)))
             (%bv-emit! ctx (list la lb (%bv-lit-not out)))
             (%bv-emit! ctx (list la (%bv-lit-not lb) out))
             (%bv-emit! ctx (list (%bv-lit-not la) lb out))
             (%bv-gate-save! ctx 'xor la lb out)))))))

(define (%bv-gate-ite ctx c t e)
  (cond
    ((= c *bv-true-lit*) t)
    ((= c *bv-false-lit*) e)
    ((= t e) t)
    ((and (= t *bv-true-lit*) (= e *bv-false-lit*)) c)
    ((and (= t *bv-false-lit*) (= e *bv-true-lit*)) (%bv-lit-not c))
    ((= t *bv-true-lit*) (%bv-gate-or ctx c e))
    ((= e *bv-false-lit*) (%bv-gate-and ctx c t))
    (else
     (let ((out (%bv-new-lit! ctx)))
       (%bv-emit! ctx (list (%bv-lit-not c) (%bv-lit-not t) out))
       (%bv-emit! ctx (list (%bv-lit-not c) t (%bv-lit-not out)))
       (%bv-emit! ctx (list c (%bv-lit-not e) out))
       (%bv-emit! ctx (list c e (%bv-lit-not out)))
       out))))

(define (%bv-gate-eq ctx a b)
  (%bv-lit-not (%bv-gate-xor ctx a b)))

;;; -----------------------------------------------------------------------
;;; 3. Bitvector Word Operations & Predicate Encoding (width w)
;;; -----------------------------------------------------------------------

(define (%bv-const w val)
  (let ((vec (make-vector w *bv-false-lit*)))
    (let loop ((i 0) (cur val))
      (if (< i w)
          (begin
            (vector-set! vec i (if (= (remainder cur 2) 0) *bv-false-lit* *bv-true-lit*))
            (loop (+ i 1) (quotient cur 2)))))
    vec))

(define (%bv-var! ctx term)
  (let* ((vm (%bv-ctx-varmap ctx))
         (hit (assoc term (car vm))))
    (if hit
        (cdr hit)
        (let* ((w (%bv-ctx-width ctx))
               (vec (make-vector w *bv-false-lit*)))
          (let loop ((i 0))
            (if (< i w)
                (begin
                  (vector-set! vec i (%bv-new-lit! ctx))
                  (loop (+ i 1)))))
          (set-car! vm (cons (cons term vec) (car vm)))
          vec))))

(define (%bv-vec-not v)
  (let* ((w (vector-length v))
         (res (make-vector w *bv-false-lit*)))
    (let loop ((i 0))
      (if (< i w)
          (begin
            (vector-set! res i (%bv-lit-not (vector-ref v i)))
            (loop (+ i 1)))))
    res))

(define (%bv-vec-map2 ctx fn v1 v2)
  (let* ((w (vector-length v1))
         (res (make-vector w *bv-false-lit*)))
    (let loop ((i 0))
      (if (< i w)
          (begin
            (vector-set! res i (fn ctx (vector-ref v1 i) (vector-ref v2 i)))
            (loop (+ i 1)))))
    res))

(define (%bv-vec-ite ctx c v1 v2)
  (let* ((w (vector-length v1))
         (res (make-vector w *bv-false-lit*)))
    (let loop ((i 0))
      (if (< i w)
          (begin
            (vector-set! res i (%bv-gate-ite ctx c (vector-ref v1 i) (vector-ref v2 i)))
            (loop (+ i 1)))))
    res))

(define (%bv-vec-add ctx v1 v2 carry0)
  (let* ((w (vector-length v1))
         (res (make-vector w *bv-false-lit*)))
    (let loop ((i 0) (cin carry0))
      (if (< i w)
          (let* ((a (vector-ref v1 i))
                 (b (vector-ref v2 i))
                 (s1 (%bv-gate-xor ctx a b))
                 (sum (%bv-gate-xor ctx s1 cin))
                 (g1 (%bv-gate-and ctx a b))
                 (g2 (%bv-gate-and ctx s1 cin))
                 (cout (%bv-gate-or ctx g1 g2)))
            (vector-set! res i sum)
            (loop (+ i 1) cout))))
    res))

(define (%bv-vec-neg ctx v)
  (%bv-vec-add ctx (%bv-vec-not v) (%bv-const (vector-length v) 0) *bv-true-lit*))

(define (%bv-vec-sub ctx v1 v2)
  (%bv-vec-add ctx v1 (%bv-vec-not v2) *bv-true-lit*))

(define (%bv-vec-shl-const v k)
  (let* ((w (vector-length v))
         (res (make-vector w *bv-false-lit*)))
    (if (or (< k 0) (>= k w))
        res
        (let loop ((i 0))
          (if (< i w)
              (begin
                (if (>= i k)
                    (vector-set! res i (vector-ref v (- i k))))
                (loop (+ i 1))))
          res))))

(define (%bv-vec-shr-const v k)
  (let* ((w (vector-length v))
         (res (make-vector w *bv-false-lit*)))
    (if (or (< k 0) (>= k w))
        res
        (let loop ((i 0))
          (if (< i (- w k))
              (begin
                (vector-set! res i (vector-ref v (+ i k)))
                (loop (+ i 1))))
          res))))

(define (%bv-vec-sar-const v k)
  (let* ((w (vector-length v))
         (sign-lit (vector-ref v (- w 1)))
         (res (make-vector w sign-lit)))
    (if (and (>= k 0) (< k w))
        (let loop ((i 0))
          (if (< i (- w k))
              (begin
                (vector-set! res i (vector-ref v (+ i k)))
                (loop (+ i 1))))))
    res))

(define (%bv-vec-eq ctx v1 v2)
  (let ((w (vector-length v1)))
    (let loop ((i 0) (acc *bv-true-lit*))
      (if (>= i w)
          acc
          (if (= acc *bv-false-lit*)
              *bv-false-lit*
              (loop (+ i 1) (%bv-gate-and ctx acc (%bv-gate-eq ctx (vector-ref v1 i) (vector-ref v2 i)))))))))

(define (%bv-vec-ult ctx v1 v2)
  ;; unsigned v1 < v2 iff borrow out of v1 - v2 = (~cout of v1 + ~v2 + 1)
  (let ((w (vector-length v1)))
    (let loop ((i 0) (cin *bv-true-lit*))
      (if (>= i w)
          (%bv-lit-not cin)
          (let* ((a (vector-ref v1 i))
                 (b (%bv-lit-not (vector-ref v2 i)))
                 (s1 (%bv-gate-xor ctx a b))
                 (g1 (%bv-gate-and ctx a b))
                 (g2 (%bv-gate-and ctx s1 cin))
                 (cout (%bv-gate-or ctx g1 g2)))
            (loop (+ i 1) cout))))))

(define (%bv-vec-slt ctx v1 v2)
  ;; signed v1 < v2 iff flip MSB and compare unsigned
  (let* ((w (vector-length v1))
         (f1 (make-vector w *bv-false-lit*))
         (f2 (make-vector w *bv-false-lit*)))
    (let loop ((i 0))
      (if (< i (- w 1))
          (begin
            (vector-set! f1 i (vector-ref v1 i))
            (vector-set! f2 i (vector-ref v2 i))
            (loop (+ i 1)))))
    (vector-set! f1 (- w 1) (%bv-lit-not (vector-ref v1 (- w 1))))
    (vector-set! f2 (- w 1) (%bv-lit-not (vector-ref v2 (- w 1))))
    (%bv-vec-ult ctx f1 f2)))

(define (%bv-vec-barrel-shift ctx v cnt mode)
  ;; mode = 'shl | 'shr | 'sar
  (let* ((w (%bv-ctx-width ctx))
         (fill (if (eq? mode 'sar) (vector-ref v (- w 1)) *bv-false-lit*))
         (zeros (make-vector w fill)))
    ;; If any upper bit >= log2(w) is 1, result is all-fill
    (let ((logw (cond ((<= w 8) 3) ((<= w 16) 4) ((<= w 32) 5) (else 6))))
      (let* ((stage0
              (let sloop ((b 0) (cur v))
                (if (>= b logw)
                    cur
                    (let* ((step (let p2 ((i 0) (acc 1)) (if (= i b) acc (p2 (+ i 1) (* acc 2)))))
                           (shifted (cond
                                      ((eq? mode 'shl) (%bv-vec-shl-const cur step))
                                      ((eq? mode 'shr) (%bv-vec-shr-const cur step))
                                      (else (%bv-vec-sar-const cur step))))
                           (cbit (vector-ref cnt b)))
                      (sloop (+ b 1) (%bv-vec-ite ctx cbit shifted cur))))))
             (ovf (let oloop ((b logw) (acc *bv-false-lit*))
                    (if (>= b w)
                        acc
                        (oloop (+ b 1) (%bv-gate-or ctx acc (vector-ref cnt b)))))))
        (%bv-vec-ite ctx ovf zeros stage0)))))

(define (%bv-vec-mul-const ctx v k)
  (let ((w (%bv-ctx-width ctx)))
    (let loop ((i 0) (rem k) (acc (%bv-const w 0)))
      (if (or (>= i w) (= rem 0))
          acc
          (let ((next-acc (if (= (remainder rem 2) 1)
                              (%bv-vec-add ctx acc (%bv-vec-shl-const v i) *bv-false-lit*)
                              acc)))
            (loop (+ i 1) (quotient rem 2) next-acc))))))

(define (%bv-vec-mul ctx v1 v2)
  (let* ((w (%bv-ctx-width ctx))
         (zeros (%bv-const w 0)))
    (let loop ((i 0) (acc zeros))
      (if (>= i w)
          acc
          (let ((b (vector-ref v2 i)))
            (if (= b *bv-false-lit*)
                (loop (+ i 1) acc)
                (let* ((shifted (%bv-vec-shl-const v1 i))
                       (masked (%bv-vec-ite ctx b shifted zeros))
                       (next-acc (%bv-vec-add ctx acc masked *bv-false-lit*)))
                  (loop (+ i 1) next-acc))))))))

(define (%bv-const-int-value e)
  (if (integer? e) e #f))

(define (%bv-encode-expr ctx expr)
  (let ((w (%bv-ctx-width ctx)))
    (cond
      ((integer? expr)
       (%bv-const w (lir-sem-u64 expr)))
      ((and (pair? expr) (eq? (car expr) 'sym-in) (= (length expr) 2))
       (%bv-var! ctx expr))
      ((not (pair? expr))
       (%bv-var! ctx expr))
      (else
       (let ((op (car expr)))
         (cond
           ((and (memq op '(sym-add +)) (= (length expr) 3))
            (%bv-vec-add ctx (%bv-encode-expr ctx (cadr expr))
                         (%bv-encode-expr ctx (caddr expr)) *bv-false-lit*))
           ((and (memq op '(sym-sub -)) (= (length expr) 3))
            (%bv-vec-sub ctx (%bv-encode-expr ctx (cadr expr))
                         (%bv-encode-expr ctx (caddr expr))))
           ((and (memq op '(sym-neg -)) (= (length expr) 2))
            (%bv-vec-neg ctx (%bv-encode-expr ctx (cadr expr))))
           ((and (memq op '(sym-not bit-not)) (= (length expr) 2))
            (%bv-vec-not (%bv-encode-expr ctx (cadr expr))))
           ((and (memq op '(sym-and bit-and)) (= (length expr) 3))
            (%bv-vec-map2 ctx %bv-gate-and
                          (%bv-encode-expr ctx (cadr expr))
                          (%bv-encode-expr ctx (caddr expr))))
           ((and (memq op '(sym-or bit-or)) (= (length expr) 3))
            (%bv-vec-map2 ctx %bv-gate-or
                          (%bv-encode-expr ctx (cadr expr))
                          (%bv-encode-expr ctx (caddr expr))))
           ((and (memq op '(sym-xor bit-xor)) (= (length expr) 3))
            (%bv-vec-map2 ctx %bv-gate-xor
                          (%bv-encode-expr ctx (cadr expr))
                          (%bv-encode-expr ctx (caddr expr))))
           ((and (memq op '(sym-shl shl)) (= (length expr) 3))
            (let ((v (%bv-encode-expr ctx (cadr expr)))
                  (kc (%bv-const-int-value (caddr expr))))
              (if kc
                  (%bv-vec-shl-const v kc)
                  (%bv-vec-barrel-shift ctx v (%bv-encode-expr ctx (caddr expr)) 'shl))))
           ((and (memq op '(sym-shr shr)) (= (length expr) 3))
            (let ((v (%bv-encode-expr ctx (cadr expr)))
                  (kc (%bv-const-int-value (caddr expr))))
              (if kc
                  (%bv-vec-shr-const v (if (>= kc 63) (if (>= w 64) kc (- w 1)) kc))
                  (%bv-vec-barrel-shift ctx v (%bv-encode-expr ctx (caddr expr)) 'shr))))
           ((and (memq op '(sym-sar sar)) (= (length expr) 3))
            (let ((v (%bv-encode-expr ctx (cadr expr)))
                  (kc (%bv-const-int-value (caddr expr))))
              (if kc
                  (%bv-vec-sar-const v (if (>= kc w) (- w 1) kc))
                  (%bv-vec-barrel-shift ctx v (%bv-encode-expr ctx (caddr expr)) 'sar))))
           ((and (memq op '(sym-mul *)) (= (length expr) 3))
            (let ((k1 (%bv-const-int-value (cadr expr)))
                  (k2 (%bv-const-int-value (caddr expr))))
              (cond
                (k2 (%bv-vec-mul-const ctx (%bv-encode-expr ctx (cadr expr)) k2))
                (k1 (%bv-vec-mul-const ctx (%bv-encode-expr ctx (caddr expr)) k1))
                (else (%bv-vec-mul ctx (%bv-encode-expr ctx (cadr expr)) (%bv-encode-expr ctx (caddr expr)))))))
           ((and (eq? op 'ite) (= (length expr) 4))
            (%bv-vec-ite ctx (%bv-encode-pred ctx (cadr expr))
                         (%bv-encode-expr ctx (caddr expr))
                         (%bv-encode-expr ctx (cadddr expr))))
           ((and (eq? op 'zero-extend) (= (length expr) 3) (integer? (caddr expr)))
            (let* ((from-bits (caddr expr))
                   (sub (%bv-encode-expr ctx (cadr expr)))
                   (res (make-vector w *bv-false-lit*)))
              (let loop ((i 0))
                (if (and (< i w) (< i from-bits))
                    (begin
                      (vector-set! res i (vector-ref sub i))
                      (loop (+ i 1)))))
              res))
           ((and (eq? op 'sign-extend) (= (length expr) 3) (integer? (caddr expr)))
            (let* ((from-bits (caddr expr))
                   (sub (%bv-encode-expr ctx (cadr expr)))
                   (s-idx (if (> from-bits 0) (if (< (- from-bits 1) w) (- from-bits 1) (- w 1)) 0))
                   (slit (vector-ref sub s-idx))
                   (res (make-vector w slit)))
              (let loop ((i 0))
                (if (and (< i w) (< i from-bits))
                    (begin
                      (vector-set! res i (vector-ref sub i))
                      (loop (+ i 1)))))
              res))
           (else
            (%bv-var! ctx expr))))))))

(define (%bv-encode-cmp ctx cc a-expr b-expr)
  (let ((va (%bv-encode-expr ctx a-expr))
        (vb (%bv-encode-expr ctx b-expr)))
    (cond
      ((memq cc '(= je %je eq))           (%bv-vec-eq ctx va vb))
      ((memq cc '(!= jne %jne))           (%bv-lit-not (%bv-vec-eq ctx va vb)))
      ((memq cc '(<u jb %jb))             (%bv-vec-ult ctx va vb))
      ((memq cc '(<=u jbe %jbe))          (%bv-lit-not (%bv-vec-ult ctx vb va)))
      ((memq cc '(>u ja %ja))             (%bv-vec-ult ctx vb va))
      ((memq cc '(>=u jae %jae))          (%bv-lit-not (%bv-vec-ult ctx va vb)))
      ((memq cc '(< <s jl %jl))           (%bv-vec-slt ctx va vb))
      ((memq cc '(<= <=s jle %jle))       (%bv-lit-not (%bv-vec-slt ctx vb va)))
      ((memq cc '(> >s jg %jg))           (%bv-vec-slt ctx vb va))
      ((memq cc '(>= >=s jge %jge))       (%bv-lit-not (%bv-vec-slt ctx va vb)))
      (else (%bv-new-lit! ctx)))))

(define (%bv-encode-pred ctx pred)
  (cond
    ((eq? pred #t) *bv-true-lit*)
    ((eq? pred #f) *bv-false-lit*)
    ((not (pair? pred)) (%bv-new-lit! ctx))
    (else
     (let ((op (car pred)))
       (cond
         ((and (eq? op 'true) (= (length pred) 2))
          (%bv-encode-pred ctx (cadr pred)))
         ((and (eq? op 'false) (= (length pred) 2))
          (%bv-lit-not (%bv-encode-pred ctx (cadr pred))))
         ((and (eq? op 'not) (= (length pred) 2))
          (%bv-lit-not (%bv-encode-pred ctx (cadr pred))))
         ((eq? op 'and)
          (let loop ((xs (cdr pred)) (acc *bv-true-lit*))
            (if (null? xs)
                acc
                (loop (cdr xs) (%bv-gate-and ctx acc (%bv-encode-pred ctx (car xs)))))))
         ((eq? op 'or)
          (let loop ((xs (cdr pred)) (acc *bv-false-lit*))
            (if (null? xs)
                acc
                (loop (cdr xs) (%bv-gate-or ctx acc (%bv-encode-pred ctx (car xs)))))))
         ((and (eq? op '<=>) (= (length pred) 3))
          (%bv-gate-eq ctx (%bv-encode-pred ctx (cadr pred)) (%bv-encode-pred ctx (caddr pred))))
         ((and (eq? op '=>) (= (length pred) 3))
          (%bv-gate-or ctx (%bv-lit-not (%bv-encode-pred ctx (cadr pred))) (%bv-encode-pred ctx (caddr pred))))
         ((and (eq? op 'pred) (>= (length pred) 3)
               (pair? (caddr pred)) (eq? (car (caddr pred)) 'sym-cmp) (= (length (caddr pred)) 3))
          (%bv-encode-cmp ctx (cadr pred) (cadr (caddr pred)) (caddr (caddr pred))))
         ((and (memq op '(= != <u <=u >u >=u < <s <= <=s > >s >= >=s)) (= (length pred) 3))
          (%bv-encode-cmp ctx op (cadr pred) (caddr pred)))
         (else (%bv-new-lit! ctx)))))))

;;; -----------------------------------------------------------------------
;;; 4. Concrete 64-bit Evaluator, Counterexample Decoder & Staged Solver
;;; -----------------------------------------------------------------------

(define (%bv-lookup-model model key)
  (let ((hit (assoc key model)))
    (if hit (cdr hit) 0)))

(define (%bv-eval-u64 expr model)
  (cond
    ((integer? expr) (lir-sem-u64 expr))
    ((and (pair? expr) (eq? (car expr) 'sym-in) (= (length expr) 2))
     (lir-sem-u64 (%bv-lookup-model model expr)))
    ((not (pair? expr))
     (lir-sem-u64 (%bv-lookup-model model expr)))
    (else
     (let ((op (car expr)))
       (cond
         ((and (memq op '(sym-add +)) (= (length expr) 3))
          (lir-sem-u64 (+ (%bv-eval-u64 (cadr expr) model) (%bv-eval-u64 (caddr expr) model))))
         ((and (memq op '(sym-sub -)) (= (length expr) 3))
          (lir-sem-u64 (- (%bv-eval-u64 (cadr expr) model) (%bv-eval-u64 (caddr expr) model))))
         ((and (memq op '(sym-neg -)) (= (length expr) 2))
          (lir-sem-u64 (- 0 (%bv-eval-u64 (cadr expr) model))))
         ((and (memq op '(sym-not bit-not)) (= (length expr) 2))
          (lir-sem-u64-not (%bv-eval-u64 (cadr expr) model)))
         ((and (memq op '(sym-and bit-and)) (= (length expr) 3))
          (lir-sem-u64-and (%bv-eval-u64 (cadr expr) model) (%bv-eval-u64 (caddr expr) model)))
         ((and (memq op '(sym-or bit-or)) (= (length expr) 3))
          (lir-sem-u64-ior (%bv-eval-u64 (cadr expr) model) (%bv-eval-u64 (caddr expr) model)))
         ((and (memq op '(sym-xor bit-xor)) (= (length expr) 3))
          (lir-sem-u64-xor (%bv-eval-u64 (cadr expr) model) (%bv-eval-u64 (caddr expr) model)))
         ((and (memq op '(sym-shl shl)) (= (length expr) 3))
          (lir-sem-shl64 (%bv-eval-u64 (cadr expr) model) (%bv-eval-u64 (caddr expr) model)))
         ((and (memq op '(sym-shr shr)) (= (length expr) 3))
          (lir-sem-shr64 (%bv-eval-u64 (cadr expr) model) (%bv-eval-u64 (caddr expr) model)))
         ((and (memq op '(sym-sar sar)) (= (length expr) 3))
          (lir-sem-sar64 (%bv-eval-u64 (cadr expr) model) (%bv-eval-u64 (caddr expr) model)))
         ((and (memq op '(sym-mul *)) (= (length expr) 3))
          (lir-sem-u64 (* (%bv-eval-u64 (cadr expr) model) (%bv-eval-u64 (caddr expr) model))))
         ((and (eq? op 'ite) (= (length expr) 4))
          (if (%bv-eval-pred (cadr expr) model)
              (%bv-eval-u64 (caddr expr) model)
              (%bv-eval-u64 (cadddr expr) model)))
         ((and (eq? op 'zero-extend) (= (length expr) 3) (integer? (caddr expr)))
          (let ((mask (- (lir-sem-pow2 (caddr expr)) 1)))
            (lir-sem-u64-and (%bv-eval-u64 (cadr expr) model) mask)))
         ((and (eq? op 'sign-extend) (= (length expr) 3) (integer? (caddr expr)))
          (let* ((k (caddr expr))
                 (p2 (lir-sem-pow2 k))
                 (half (lir-sem-pow2 (- k 1)))
                 (raw (lir-sem-u64-and (%bv-eval-u64 (cadr expr) model) (- p2 1))))
            (if (>= raw half)
                (lir-sem-u64 (- raw p2))
                raw)))
         (else
          (lir-sem-u64 (%bv-lookup-model model expr))))))))

(define (%bv-eval-cmp cc a b)
  (let ((ua (lir-sem-u64 a))
        (ub (lir-sem-u64 b))
        (sa (lir-sem-s64 a))
        (sb (lir-sem-s64 b)))
    (cond
      ((memq cc '(= je %je eq))      (= ua ub))
      ((memq cc '(!= jne %jne))      (not (= ua ub)))
      ((memq cc '(<u jb %jb))        (< ua ub))
      ((memq cc '(<=u jbe %jbe))     (<= ua ub))
      ((memq cc '(>u ja %ja))        (> ua ub))
      ((memq cc '(>=u jae %jae))     (>= ua ub))
      ((memq cc '(< <s jl %jl))      (< sa sb))
      ((memq cc '(<= <=s jle %jle))  (<= sa sb))
      ((memq cc '(> >s jg %jg))      (> sa sb))
      ((memq cc '(>= >=s jge %jge))  (>= sa sb))
      (else #f))))

(define (%bv-eval-pred pred model)
  (cond
    ((eq? pred #t) #t)
    ((eq? pred #f) #f)
    ((not (pair? pred)) #f)
    (else
     (let ((op (car pred)))
       (cond
         ((and (eq? op 'true) (= (length pred) 2)) (%bv-eval-pred (cadr pred) model))
         ((and (eq? op 'false) (= (length pred) 2)) (not (%bv-eval-pred (cadr pred) model)))
         ((and (eq? op 'not) (= (length pred) 2)) (not (%bv-eval-pred (cadr pred) model)))
         ((eq? op 'and)
          (let loop ((xs (cdr pred)))
            (or (null? xs) (and (%bv-eval-pred (car xs) model) (loop (cdr xs))))))
         ((eq? op 'or)
          (let loop ((xs (cdr pred)))
            (and (pair? xs) (or (%bv-eval-pred (car xs) model) (loop (cdr xs))))))
         ((and (eq? op '<=>) (= (length pred) 3))
          (eq? (%bv-eval-pred (cadr pred) model) (%bv-eval-pred (caddr pred) model)))
         ((and (eq? op '=>) (= (length pred) 3))
          (or (not (%bv-eval-pred (cadr pred) model)) (%bv-eval-pred (caddr pred) model)))
         ((and (eq? op 'pred) (>= (length pred) 3)
               (pair? (caddr pred)) (eq? (car (caddr pred)) 'sym-cmp) (= (length (caddr pred)) 3))
          (%bv-eval-cmp (cadr pred)
                        (%bv-eval-u64 (cadr (caddr pred)) model)
                        (%bv-eval-u64 (caddr (caddr pred)) model)))
         ((and (memq op '(= != <u <=u >u >=u < <s <= <=s > >s >= >=s)) (= (length pred) 3))
          (%bv-eval-cmp op (%bv-eval-u64 (cadr pred) model) (%bv-eval-u64 (caddr pred) model)))
         (else #f))))))

(define (%bv-decode-model ctx assign)
  (let* ((w (%bv-ctx-width ctx))
         (vm (car (%bv-ctx-varmap ctx))))
    (let loop ((xs (reverse vm)) (acc '()))
      (if (null? xs)
          (reverse acc)
          (let* ((term (caar xs))
                 (vec (cdar xs))
                 (val (let bloop ((i (- w 1)) (cur 0))
                        (if (< i 0)
                            cur
                            (let* ((lit (vector-ref vec i))
                                   (bit (cond
                                          ((= lit *bv-true-lit*) 1)
                                          ((= lit *bv-false-lit*) 0)
                                          ((= (%cdcl-lit-val assign lit) 1) 1)
                                          (else 0))))
                              (bloop (- i 1) (+ (* cur 2) bit)))))))
            (loop (cdr xs) (cons (cons term val) acc)))))))

(define (%bv-pretty-cex-model raw-model)
  (let loop ((xs raw-model) (acc '()))
    (if (null? xs)
        (reverse acc)
        (let* ((term (caar xs))
               (val (cdar xs))
               (key (if (and (pair? term) (eq? (car term) 'sym-in) (= (length term) 2))
                        (cadr term)
                        term)))
          (loop (cdr xs) (cons (cons key val) acc))))))

(define (%bv-has-64bit-literal-shift? expr)
  (cond
    ((integer? expr) (>= expr 256))
    ((not (pair? expr)) #f)
    (else (or (%bv-has-64bit-literal-shift? (car expr))
              (%bv-has-64bit-literal-shift? (cdr expr))))))

(define (%bv-verify-search-result num-vars clauses res)
  (if (and (pair? res) (eq? (car res) 'unsat))
      (let* ((proof (if (and (pair? (cdr res)) (list? (cadr res)))
                        (cadr res)
                        '()))
             (chk (lrat-verify-unsat-detailed num-vars clauses proof)))
        (if (and (pair? chk) (eq? (car chk) #t))
            (list 'unsat 'lrat-verified)
            (list 'unknown (list 'lrat-verification-failed
                                 (if (pair? chk) (cadr chk) 'invalid-result)
                                 (if (and (pair? chk) (pair? (cdr chk)) (pair? (cddr chk)))
                                     (caddr chk)
                                     '())))))
      res))

(define (%bv-run-verified-search num-vars clauses max-conflicts)
  (let* ((search-fn (car *axiom-bv-search-proc*))
         (raw-res (search-fn num-vars clauses max-conflicts)))
    (%bv-verify-search-result num-vars clauses raw-res)))

(define (%bv-solve-eq-inductive width assumptions lhs rhs)
  (let* ((ctx (%bv-make-ctx width))
         (vl (%bv-encode-expr ctx lhs))
         (vr (%bv-encode-expr ctx rhs)))
    (let aloop ((as assumptions))
      (if (pair? as)
          (begin
            (%bv-emit! ctx (list (%bv-encode-pred ctx (car as))))
            (aloop (cdr as)))))
    (if (%bv-ctx-unsat? ctx)
        (let ((nv (- (car (%bv-ctx-next-box ctx)) 1))
              (cls (car (%bv-ctx-clauses ctx)))
              (max-c (car *axiom-bv-max-conflicts*)))
          (%bv-run-verified-search nv cls max-c))
        (let* ((base-clauses (car (%bv-ctx-clauses ctx)))
               (num-vars (- (car (%bv-ctx-next-box ctx)) 1))
               (max-c (car *axiom-bv-max-conflicts*)))
          (let bloop ((k 0) (acc-units '()))
            (if (>= k width)
                ;; Every bit k in 0..width-1 was either literal identity (*bv-true-lit*)
                ;; in TCB Tseitin DAG or verified UNSAT via LRAT checker.
                (list 'unsat 'lrat-inductive-verified)
                (let ((eqk (%bv-gate-eq ctx (vector-ref vl k) (vector-ref vr k))))
                  (cond
                    ((= eqk *bv-true-lit*)
                     (bloop (+ k 1) acc-units))
                    ((= eqk *bv-false-lit*)
                     ;; Bit k differs unconditionally -> run base-clauses through verified search
                     (let ((res (%bv-run-verified-search num-vars base-clauses max-c)))
                       (cond
                         ((eq? (car res) 'unsat) res)
                         ((eq? (car res) 'sat) (list 'sat (%bv-decode-model ctx (cadr res))))
                         (else res))))
                    (else
                     (let* ((cur-nv (- (car (%bv-ctx-next-box ctx)) 1))
                            (cur-clauses (car (%bv-ctx-clauses ctx)))
                            (q-clauses (cons (list (%bv-lit-not eqk)) (append acc-units cur-clauses)))
                            (res (%bv-run-verified-search cur-nv q-clauses max-c)))
                       (cond
                         ((eq? (car res) 'unsat)
                          (bloop (+ k 1) (cons (list eqk) acc-units)))
                         ((eq? (car res) 'sat)
                          (list 'sat (%bv-decode-model ctx (cadr res))))
                         (else res))))))))))))

(define (%bv-solve-goal-at-width width assumptions goal-pred)
  (if (and (>= width 32) (pair? goal-pred) (eq? (car goal-pred) '=) (= (length goal-pred) 3))
      (%bv-solve-eq-inductive width assumptions (cadr goal-pred) (caddr goal-pred))
      (let ((ctx (%bv-make-ctx width)))
        (let aloop ((as assumptions))
          (if (pair? as)
              (begin
                (%bv-emit! ctx (list (%bv-encode-pred ctx (car as))))
                (aloop (cdr as)))))
        (%bv-emit! ctx (list (%bv-lit-not (%bv-encode-pred ctx goal-pred))))
        (let* ((num-vars (- (car (%bv-ctx-next-box ctx)) 1))
               (clauses (car (%bv-ctx-clauses ctx)))
               (res (%bv-run-verified-search num-vars clauses (car *axiom-bv-max-conflicts*))))
          (cond
            ((eq? (car res) 'unsat)
             res)
            ((eq? (car res) 'sat)
             (list 'sat (%bv-decode-model ctx (cadr res))))
            (else res))))))

(define (%bv-model-refutes-at-64? assumptions goal-pred model)
  (and (let aloop ((as assumptions))
         (or (null? as) (and (%bv-eval-pred (car as) model) (aloop (cdr as)))))
       (not (%bv-eval-pred goal-pred model))))

(define (axiom-bv-check-formula assumptions goal-pred)
  ;; Stage 1: Fast 8-bit refutation (verified strictly at 64-bit concrete semantics; NEVER trust 8-bit UNSAT)
  (let ((fast-8 (if (or (%bv-has-64bit-literal-shift? assumptions)
                        (%bv-has-64bit-literal-shift? goal-pred))
                    #f
                    (%bv-solve-goal-at-width 8 assumptions goal-pred))))
    (if (and fast-8 (eq? (car fast-8) 'sat)
             (%bv-model-refutes-at-64? assumptions goal-pred (cadr fast-8)))
        (list 'invalid (list 'counterexample (%bv-pretty-cex-model (cadr fast-8))))
        ;; Stage 2: Exact 64-bit proof / refutation (CWE-681 sound)
        (let ((exact-64 (%bv-solve-goal-at-width 64 assumptions goal-pred)))
          (cond
            ((eq? (car exact-64) 'unsat)
             (list 'valid assumptions goal-pred))
            ((eq? (car exact-64) 'sat)
             (list 'invalid (list 'counterexample (%bv-pretty-cex-model (cadr exact-64)))))
            (else
             (list 'unknown (cadr exact-64))))))))

(define (axiom-bv-prove-implication assumptions lhs rhs lemmas unary-facts fuel-box)
  (let* ((goal (list '= lhs rhs))
         (res (axiom-bv-check-formula assumptions goal)))
    (if (eq? (car res) 'valid)
        (list 'valid lhs rhs)
        res)))

;; Auto-register Phase F3 solver into normalize.scm implication boundary
(axiom-register-implication-solver! axiom-bv-prove-implication)
