;;; =======================================================================
;;; ULisp Axiom TCB Kernel: Hash-Consed DAG, mod 2^64 & RoW Normalizer
;;; Conforms to DSN-33-46 §3.2, §3.5, §5.1 & Issue #1039 (Phase F2)
;;; =======================================================================
;;; Provides:
;;;   - *proof-equiv-max-nodes*, *proof-equiv-max-steps*, *proof-rewrite-lemmas*
;;;   - Hash-consed Term DAG (%equiv-intern) & mod 2^64 arithmetic/carry normalization
;;;   - Read-over-Write memory simplification (%equiv-mem-non-alias? + disjoint-base)
;;;   - Assumption-guided implication checker & Phase F3 solver hook
;;;
;;; TCB & Self-hosting constraints:
;;;   - ZERO references to CLI, stats, define/total DSL, Lean4 export, file I/O
;;;   - Zero local set!, 2-arg arithmetic only, no dotted variadics, no Gauche
;;; =======================================================================

(define *proof-equiv-max-nodes* 2048)
(define *proof-equiv-max-steps* 4096)
(define *proof-rewrite-lemmas* (cons '() '()))
(define *axiom-implication-solver* (cons #f '()))

(define (axiom-register-implication-solver! proc)
  (if (procedure? proc)
      (begin
        (set-car! *axiom-implication-solver* proc)
        #t)
      (begin
        (set-car! *axiom-implication-solver* #f)
        #f)))

(define (%equiv-fuel-tick! fuel-box)
  (let ((rem (car fuel-box)))
    (if (<= rem 0)
        #f
        (begin
          (set-car! fuel-box (- rem 1))
          #t))))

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

(define (%equiv-addr-root-base addr)
  (cond
    ((not (pair? addr)) addr)
    ((eq? (car addr) 'sym-addr) (%equiv-addr-root-base (cadr addr)))
    ((and (memq (car addr) '(sym-add +)) (= (length addr) 3))
     (cond
       ((integer? (cadr addr)) (%equiv-addr-root-base (caddr addr)))
       ((integer? (caddr addr)) (%equiv-addr-root-base (cadr addr)))
       (else (%equiv-addr-root-base (cadr addr)))))
    (else addr)))

(define (%equiv-base-matches? root fact-base)
  (or (equal? root fact-base)
      (and (pair? root) (eq? (car root) 'sym-in) (pair? (cdr root))
           (equal? (cadr root) fact-base))
      (and (pair? fact-base) (eq? (car fact-base) 'sym-in) (pair? (cdr fact-base))
           (equal? root (cadr fact-base)))))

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
           (b2 (cadr a2)) (o2 (caddr a2))
           (r1 (%equiv-addr-root-base a1))
           (r2 (%equiv-addr-root-base a2)))
       (let loop ((fs unary-facts))
         (if (null? fs)
             #f
             (let ((f (car fs)))
               (cond
                 ((and (pair? f) (eq? (car f) 'non-alias) (= (length f) 5)
                       (or (and (equal? (list-ref f 1) b1) (equal? (list-ref f 2) o1)
                                (equal? (list-ref f 3) b2) (equal? (list-ref f 4) o2))
                           (and (equal? (list-ref f 1) b2) (equal? (list-ref f 2) o2)
                                (equal? (list-ref f 3) b1) (equal? (list-ref f 4) o1))))
                  #t)
                 ((and (pair? f) (eq? (car f) 'disjoint-base) (= (length f) 3)
                       (or (and (%equiv-base-matches? r1 (cadr f))
                                (%equiv-base-matches? r2 (caddr f)))
                           (and (%equiv-base-matches? r2 (cadr f))
                                (%equiv-base-matches? r1 (caddr f)))))
                  #t)
                 ((and (pair? f) (eq? (car f) 'disjoint-range) (= (length f) 7)
                       (integer? o1) (integer? o2))
                  (let ((fb1 (list-ref f 1)) (lo1 (list-ref f 2)) (hi1 (list-ref f 3))
                        (fb2 (list-ref f 4)) (lo2 (list-ref f 5)) (hi2 (list-ref f 6)))
                    (if (or (and (%equiv-base-matches? r1 fb1) (>= o1 lo1) (< o1 hi1)
                                 (%equiv-base-matches? r2 fb2) (>= o2 lo2) (< o2 hi2))
                            (and (%equiv-base-matches? r2 fb1) (>= o2 lo1) (< o2 hi1)
                                 (%equiv-base-matches? r1 fb2) (>= o1 lo2) (< o1 hi2)))
                        #t
                        (loop (cdr fs)))))
                 ((and (pair? f) (eq? (car f) 'frame-preserved) (= (length f) 4)
                       (integer? o1) (integer? o2))
                  (let ((pbase (list-ref f 1)) (plo (list-ref f 2)) (phi (list-ref f 3)))
                    (if (or (and (%equiv-base-matches? r1 pbase) (>= o1 plo) (< o1 phi)
                                 (or (not (%equiv-base-matches? r2 pbase))
                                     (< o2 plo) (>= o2 phi)))
                            (and (%equiv-base-matches? r2 pbase) (>= o2 plo) (< o2 phi)
                                 (or (not (%equiv-base-matches? r1 pbase))
                                     (< o1 plo) (>= o1 phi))))
                        #t
                        (loop (cdr fs)))))
                 (else (loop (cdr fs)))))))))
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

(define (%equiv-norm-core-d expr dag-box lemmas unary-facts fuel-box lemma-depth)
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
                (args (map (lambda (a) (%equiv-norm-core-d a dag-box lemmas unary-facts fuel-box lemma-depth)) raw-args))
                (reduced
                 (cond
                   ((and (eq? op 'sym-add) (= (length args) 2))
                    (let ((a (car args)) (b (cadr args)))
                      (cond
                        ((and (integer? a) (integer? b)) (lir-sem-u64 (+ a b)))
                        ((equal? a 0) b)
                        ((equal? b 0) a)
                        ((equal? a b) (%equiv-norm-core-d (list 'sym-mul a 2) dag-box lemmas unary-facts fuel-box lemma-depth))
                        ((and (pair? a) (eq? (car a) 'sym-mul) (= (length a) 3)
                              (pair? b) (eq? (car b) 'sym-mul) (= (length b) 3)
                              (equal? (cadr a) (cadr b))
                              (integer? (caddr a)) (integer? (caddr b)))
                         (%equiv-norm-core-d (list 'sym-mul (cadr a) (lir-sem-u64 (+ (caddr a) (caddr b))))
                                             dag-box lemmas unary-facts fuel-box lemma-depth))
                        ((and (integer? a) (pair? b) (eq? (car b) 'sym-add) (= (length b) 3) (integer? (cadr b)))
                         (%equiv-norm-core-d (list 'sym-add (lir-sem-u64 (+ a (cadr b))) (caddr b))
                                             dag-box lemmas unary-facts fuel-box lemma-depth))
                        ((and (pair? a) (eq? (car a) 'sym-add) (= (length a) 3)
                              (integer? (caddr a)) (integer? b))
                         (%equiv-norm-core-d (list 'sym-add (cadr a) (lir-sem-u64 (+ (caddr a) b)))
                                             dag-box lemmas unary-facts fuel-box lemma-depth))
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
                         (%equiv-norm-core-d (list 'sym-mul (lir-sem-u64 (* a (cadr b))) (caddr b))
                                             dag-box lemmas unary-facts fuel-box lemma-depth))
                        ((and (pair? a) (eq? (car a) 'sym-mul) (= (length a) 3)
                              (integer? (caddr a)) (integer? b))
                         (%equiv-norm-core-d (list 'sym-mul (cadr a) (lir-sem-u64 (* (caddr a) b)))
                                             dag-box lemmas unary-facts fuel-box lemma-depth))
                        ((%equiv-expr<? b a) (list 'sym-mul b a))
                        (else (list 'sym-mul a b)))))

                   ((and (eq? op 'sym-shl) (= (length args) 2))
                    (let ((a (car args)) (k (cadr args)))
                      (let ((p2 (%equiv-pow2-u64 k)))
                        (if p2
                            (%equiv-norm-core-d (list 'sym-mul a p2) dag-box lemmas unary-facts fuel-box lemma-depth)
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

                   ((and (eq? op 'sym-store) (= (length args) 3))
                    (let ((prev-m (car args)) (a2 (cadr args)) (v2 (caddr args)))
                      (if (and (pair? prev-m) (eq? (car prev-m) 'sym-store) (= (length prev-m) 4)
                               (%equiv-mem-non-alias? (caddr prev-m) a2 unary-facts)
                               (%equiv-expr<? a2 (caddr prev-m)))
                          (%equiv-norm-core-d
                           (list 'sym-store
                                 (list 'sym-store (cadr prev-m) a2 v2)
                                 (caddr prev-m)
                                 (cadddr prev-m))
                           dag-box lemmas unary-facts fuel-box lemma-depth)
                          (list 'sym-store prev-m a2 v2))))

                   (else (cons op args))))
                (rewritten (if (> lemma-depth 0)
                               (%equiv-apply-lemmas reduced lemmas)
                               reduced)))
           (let ((final (if (or (equal? rewritten reduced) (<= lemma-depth 0))
                            reduced
                            (%equiv-norm-core-d rewritten dag-box lemmas unary-facts fuel-box (- lemma-depth 1)))))
             (%equiv-intern dag-box final)))))))

(define (%equiv-norm-core expr dag-box lemmas unary-facts fuel-box)
  (%equiv-norm-core-d expr dag-box lemmas unary-facts fuel-box 8))

(define (equiv-norm-expr expr lemmas unary-facts fuel-box)
  (let ((dag-box (cons '() '()))
        (all-lemmas (append lemmas (car *proof-rewrite-lemmas*))))
    (%equiv-norm-core expr dag-box all-lemmas unary-facts fuel-box)))

;;; -----------------------------------------------------------------------
;;; Assumption-Guided Equality Closure & Phase F3 Implication Solver Hook
;;; -----------------------------------------------------------------------

(define (%axiom-extract-pc-equalities assumptions norm-fn)
  (let loop ((xs assumptions) (eqs '()))
    (if (null? xs)
        eqs
        (let ((a (car xs)))
          (cond
            ((and (pair? a) (eq? (car a) 'true) (pair? (cdr a))
                  (pair? (cadr a)) (eq? (caadr a) 'pred)
                  (>= (length (cadr a)) 3)
                  (memq (cadr (cadr a)) '(je %je = eq))
                  (pair? (caddr (cadr a))) (eq? (car (caddr (cadr a))) 'sym-cmp)
                  (= (length (caddr (cadr a))) 3))
             (let* ((cmp-e (caddr (cadr a)))
                    (lhs (norm-fn (cadr cmp-e)))
                    (rhs (norm-fn (caddr cmp-e))))
               (loop (cdr xs) (cons (cons lhs rhs) eqs))))
            ((and (pair? a) (eq? (car a) 'false) (pair? (cdr a))
                  (pair? (cadr a)) (eq? (caadr a) 'pred)
                  (>= (length (cadr a)) 3)
                  (memq (cadr (cadr a)) '(jne %jne))
                  (pair? (caddr (cadr a))) (eq? (car (caddr (cadr a))) 'sym-cmp)
                  (= (length (caddr (cadr a))) 3))
             (let* ((cmp-e (caddr (cadr a)))
                    (lhs (norm-fn (cadr cmp-e)))
                    (rhs (norm-fn (caddr cmp-e))))
               (loop (cdr xs) (cons (cons lhs rhs) eqs))))
            ((and (pair? a) (eq? (car a) '=) (= (length a) 3))
             (loop (cdr xs) (cons (cons (norm-fn (cadr a)) (norm-fn (caddr a))) eqs)))
            (else (loop (cdr xs) eqs)))))))

(define (%axiom-subst-eqs expr eqs)
  (let ((hit (let loop ((ps eqs))
               (cond
                 ((null? ps) #f)
                 ((equal? expr (caar ps)) (cdar ps))
                 ((equal? expr (cdar ps)) (caar ps))
                 (else (loop (cdr ps)))))))
    (cond
      (hit hit)
      ((pair? expr)
       (cons (%axiom-subst-eqs (car expr) eqs)
             (%axiom-subst-eqs (cdr expr) eqs)))
      (else expr))))

(define (axiom-check-implication assumptions lhs rhs lemmas unary-facts fuel-box)
  (let* ((norm-fn (lambda (e) (equiv-norm-expr e lemmas unary-facts fuel-box)))
         (nl (norm-fn lhs))
         (nr (norm-fn rhs)))
    (if (equal? nl nr)
        (list 'valid nl nr)
        (let* ((eqs (%axiom-extract-pc-equalities assumptions norm-fn))
               (sl (norm-fn (%axiom-subst-eqs nl eqs)))
               (sr (norm-fn (%axiom-subst-eqs nr eqs))))
          (cond
            ((or (equal? sl nr) (equal? nl sr) (equal? sl sr))
             (list 'valid sl sr))
            ((car *axiom-implication-solver*)
             ((car *axiom-implication-solver*) assumptions nl nr lemmas unary-facts fuel-box))
            (else
             (list 'invalid (list 'mismatch nl nr))))))))
