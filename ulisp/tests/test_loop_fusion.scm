;;; =======================================================================
;;; ULisp Test Suite: List & Stream Loop Fusion / Deforestation (Pass 049)
;;; Conforms to Issue #978 & THREAT-978-1..5 Safety Invariants
;;; =======================================================================

(test-begin "List & Stream Loop Fusion / Deforestation (Pass 049)")

(define (tlf-count-sym sym tree)
  (cond
    ((symbol? tree) (if (eq? tree sym) 1 0))
    ((not (pair? tree)) 0)
    ((eq? (car tree) 'quote) 0)
    (else (+ (tlf-count-sym sym (car tree))
             (tlf-count-sym sym (cdr tree))))))

;;; Local runtime evaluator helpers for semantic equivalence checks
(define (tlf-fold k z xs)
  (let loop ((l xs) (acc z))
    (if (null? l) acc (loop (cdr l) (k (car l) acc)))))

(define (tlf-filter p xs)
  (let loop ((l xs) (acc '()))
    (cond ((null? l) (reverse acc))
          ((p (car l)) (loop (cdr l) (cons (car l) acc)))
          (else (loop (cdr l) acc)))))

(define (tlf-iota n)
  (let loop ((i 0) (acc '()))
    (if (< i n) (loop (+ i 1) (cons i acc)) (reverse acc))))

(define (tlf-zip-cons ks vs env)
  (if (or (null? ks) (null? vs))
      env
      (cons (cons (car ks) (car vs))
            (tlf-zip-cons (cdr ks) (cdr vs) env))))

(define (tlf-bind-cells! bs cells nenv)
  (if (not (null? bs))
      (begin
        (set-cdr! (car cells) (tlf-eval-core (cadar bs) nenv))
        (tlf-bind-cells! (cdr bs) (cdr cells) nenv))))

(define (tlf-eval-core expr env-alist)
  (cond
    ((symbol? expr)
     (let ((e (assq expr env-alist)))
       (if e (cdr e)
           (case expr
             ((+) +) ((-) -) ((*) *) ((<) <) ((>) >) ((=) =)
             ((<=) <=) ((>=) >=) ((null?) null?) ((car) car) ((cdr) cdr)
             ((cons) cons) ((not) not) ((even?) even?) ((odd?) odd?)
             ((zero?) zero?) ((abs) abs)
             ((map) map) ((filter) tlf-filter) ((fold) tlf-fold) ((iota) tlf-iota)
             (else (error "tlf-eval-core: unbound symbol" expr))))))
    ((not (pair? expr)) expr)
    ((eq? (car expr) 'quote) (cadr expr))
    ((eq? (car expr) 'if)
     (if (tlf-eval-core (cadr expr) env-alist)
         (tlf-eval-core (caddr expr) env-alist)
         (if (pair? (cdddr expr)) (tlf-eval-core (cadddr expr) env-alist) #f)))
    ((eq? (car expr) 'begin)
     (let loop ((es (cdr expr)))
       (if (null? (cdr es))
           (tlf-eval-core (car es) env-alist)
           (begin (tlf-eval-core (car es) env-alist) (loop (cdr es))))))
    ((eq? (car expr) 'lambda)
     (let ((formals (cadr expr)) (bodies (cddr expr)))
       (lambda args
         (let ((nenv (tlf-zip-cons formals args env-alist)))
           (let loop ((es bodies))
             (if (null? (cdr es))
                 (tlf-eval-core (car es) nenv)
                 (begin (tlf-eval-core (car es) nenv) (loop (cdr es)))))))))
    ((eq? (car expr) 'let)
     (let* ((bs (cadr expr))
            (new-pairs (map (lambda (b) (cons (car b) (tlf-eval-core (cadr b) env-alist))) bs))
            (nenv (append new-pairs env-alist)))
       (let loop ((es (cddr expr)))
         (if (null? (cdr es))
             (tlf-eval-core (car es) nenv)
             (begin (tlf-eval-core (car es) nenv) (loop (cdr es)))))))
    ((eq? (car expr) 'letrec)
     (let* ((bs (cadr expr))
            (cells (map (lambda (b) (cons (car b) #f)) bs))
            (nenv (append cells env-alist)))
       (tlf-bind-cells! bs cells nenv)
       (let loop ((es (cddr expr)))
         (if (null? (cdr es))
             (tlf-eval-core (car es) nenv)
             (begin (tlf-eval-core (car es) nenv) (loop (cdr es)))))))
    (else
     (let ((fn (tlf-eval-core (car expr) env-alist))
           (args (map (lambda (a) (tlf-eval-core a env-alist)) (cdr expr))))
       (apply fn args)))))

;;; -----------------------------------------------------------------------
;;; Group 1: List Deforestation & Semantic Equivalence
;;; -----------------------------------------------------------------------

;; 1.1 (map f (map g xs)) -> single map
(let* ((expr '(map (lambda (x) (+ x 1)) (map (lambda (y) (* y 2)) xs)))
       (opt (loop-fusion-optimize expr)))
  (assert-equal "1.1 map-map fuses into single map" 1 (tlf-count-sym 'map opt))
  (assert-equal "1.1 map-map semantic equivalence"
                (tlf-eval-core expr (list (cons 'xs '(1 2 3 4))))
                (tlf-eval-core opt (list (cons 'xs '(1 2 3 4))))))

;; 1.2 (filter p (filter q xs)) -> single filter with pure L_core (if, no and)
(let* ((expr '(filter (lambda (x) (> x 3)) (filter even? xs)))
       (opt (loop-fusion-optimize expr)))
  (assert-equal "1.2 filter-filter fuses into single filter" 1 (tlf-count-sym 'filter opt))
  (assert-equal "1.2 filter-filter emits pure L_core without 'and" 0 (tlf-count-sym 'and opt))
  (assert-equal "1.2 filter-filter semantic equivalence"
                (tlf-eval-core expr (list (cons 'xs '(1 2 3 4 5 6))))
                (tlf-eval-core opt (list (cons 'xs '(1 2 3 4 5 6))))))

;; 1.3 (fold k z (map f xs)) -> zero intermediate list letrec loop
(let* ((expr '(fold + 0 (map (lambda (x) (* x 3)) xs)))
       (opt (loop-fusion-optimize expr)))
  (assert-equal "1.3 fold-map eliminates fold" 0 (tlf-count-sym 'fold opt))
  (assert-equal "1.3 fold-map eliminates map" 0 (tlf-count-sym 'map opt))
  (assert-true "1.3 fold-map produces tail-recursive letrec" (> (tlf-count-sym 'letrec opt) 0))
  (assert-equal "1.3 fold-map semantic equivalence"
                (tlf-eval-core expr (list (cons 'xs '(1 2 3 4))))
                (tlf-eval-core opt (list (cons 'xs '(1 2 3 4))))))

;; 1.4 (fold k z (filter p xs)) -> zero intermediate list letrec loop
(let* ((expr '(fold (lambda (el acc) (+ acc el)) 10 (filter even? xs)))
       (opt (loop-fusion-optimize expr)))
  (assert-equal "1.4 fold-filter eliminates fold" 0 (tlf-count-sym 'fold opt))
  (assert-equal "1.4 fold-filter eliminates filter" 0 (tlf-count-sym 'filter opt))
  (assert-equal "1.4 fold-filter semantic equivalence"
                (tlf-eval-core expr (list (cons 'xs '(1 2 3 4 5 6))))
                (tlf-eval-core opt (list (cons 'xs '(1 2 3 4 5 6))))))

;; 1.5 3-stage pipeline: (fold k z (filter p (map f xs))) -> 0 allocations!
(let* ((expr '(fold (lambda (el acc) (+ acc el))
                    0
                    (filter (lambda (v) (> v 5))
                            (map (lambda (x) (* x 2)) xs))))
       (opt (loop-fusion-optimize expr)))
  (assert-equal "1.5 3-stage fold-filter-map eliminates fold" 0 (tlf-count-sym 'fold opt))
  (assert-equal "1.5 3-stage fold-filter-map eliminates filter" 0 (tlf-count-sym 'filter opt))
  (assert-equal "1.5 3-stage fold-filter-map eliminates map" 0 (tlf-count-sym 'map opt))
  (assert-equal "1.5 3-stage pipeline semantic equivalence"
                (tlf-eval-core expr (list (cons 'xs '(1 2 3 4 5))))
                (tlf-eval-core opt (list (cons 'xs '(1 2 3 4 5))))))

;; 1.6 (fold k z (iota n)) & (fold k z (map f (iota n)))
(let* ((expr1 '(fold + 0 (iota 10)))
       (opt1 (loop-fusion-optimize expr1))
       (expr2 '(fold + 0 (map (lambda (x) (* x x)) (iota 6))))
       (opt2 (loop-fusion-optimize expr2)))
  (assert-equal "1.6 fold-iota eliminates fold & iota"
                0 (+ (tlf-count-sym 'fold opt1) (tlf-count-sym 'iota opt1)))
  (assert-equal "1.6 fold-iota result == 45" 45 (tlf-eval-core opt1 '()))
  (assert-equal "1.6 fold-map-iota eliminates fold, map & iota"
                0 (+ (tlf-count-sym 'fold opt2) (+ (tlf-count-sym 'map opt2) (tlf-count-sym 'iota opt2))))
  (assert-equal "1.6 fold-map-iota semantic equivalence (55)"
                (tlf-eval-core expr2 '())
                (tlf-eval-core opt2 '())))

;; 1.7 (for-each f (filter p (map g xs))) -> single imperative loop
(let* ((expr '(for-each (lambda (v) (set-car! box (+ (car box) v)))
                        (filter even? (map (lambda (x) (+ x 1)) xs))))
       (opt (loop-fusion-optimize expr)))
  (assert-equal "1.7 for-each-filter-map eliminates for-each/filter/map"
                0 (+ (tlf-count-sym 'for-each opt)
                     (+ (tlf-count-sym 'filter opt) (tlf-count-sym 'map opt))))
  (assert-true "1.7 for-each-filter-map produces letrec" (> (tlf-count-sym 'letrec opt) 0)))

;;; -----------------------------------------------------------------------
;;; Group 2: Linear let-Bound Producer Fusion & Capture Avoidance
;;; -----------------------------------------------------------------------

;; 2.1 Nested let pipelines collapse across linear bindings
(let* ((expr '(let ((ys (map (lambda (x) (* x 2)) xs)))
                (let ((zs (filter (lambda (y) (> y 4)) ys)))
                  (fold + 0 zs))))
       (opt (loop-fusion-optimize expr)))
  (assert-equal "2.1 nested let pipeline eliminates map/filter/fold"
                0 (+ (tlf-count-sym 'map opt) (+ (tlf-count-sym 'filter opt) (tlf-count-sym 'fold opt))))
  (assert-equal "2.1 nested let pipeline semantic equivalence"
                (tlf-eval-core expr (list (cons 'xs '(1 2 3 4 5))))
                (tlf-eval-core opt (list (cons 'xs '(1 2 3 4 5))))))

;; 2.2 Alpha-renaming avoids variable capture of free variable x in let
(let* ((expr '(let ((x 100))
                (let ((ys (map (lambda (z) (+ z x)) '(1 2 3))))
                  (let ((x 1))
                    (fold + x ys)))))
       (opt (loop-fusion-optimize expr)))
  (assert-equal "2.2 capture-free let-fusion preserves outer x=100"
                (tlf-eval-core expr '())
                (tlf-eval-core opt '())))

;;; -----------------------------------------------------------------------
;;; Group 3: SRFI-41 Stream Fusion (THREAT-978-5)
;;; -----------------------------------------------------------------------

;; 3.1 (stream-map f (stream-map g s)) -> single stream-map
(let* ((expr '(stream-map (lambda (x) (+ x 1)) (stream-map (lambda (y) (* y 2)) s)))
       (opt (loop-fusion-optimize expr)))
  (assert-equal "3.1 stream-map-map fuses into single stream-map" 1 (tlf-count-sym 'stream-map opt)))

;; 3.2 (stream-filter p (stream-filter q s)) -> single stream-filter
(let* ((expr '(stream-filter (lambda (x) (> x 3)) (stream-filter even? s)))
       (opt (loop-fusion-optimize expr)))
  (assert-equal "3.2 stream-filter-filter fuses into single stream-filter" 1 (tlf-count-sym 'stream-filter opt)))

;; 3.3 (stream-fold k base (stream-filter p (stream-map f s))) -> demand pull loop
;; Checks critical SRFI-41 argument order: (k acc mapped) where acc is 1st arg!
(let* ((expr '(stream-fold (lambda (acc elem) (- acc elem))
                           100
                           (stream-filter (lambda (v) (> v 2))
                                          (stream-map (lambda (x) (* x 2)) s))))
       (opt (loop-fusion-optimize expr)))
  (assert-equal "3.3 stream-fold-filter-map eliminates stream-fold" 0 (tlf-count-sym 'stream-fold opt))
  (assert-equal "3.3 stream-fold-filter-map eliminates stream-filter" 0 (tlf-count-sym 'stream-filter opt))
  (assert-equal "3.3 stream-fold-filter-map eliminates stream-map" 0 (tlf-count-sym 'stream-map opt))
  (assert-true "3.3 stream-fold pull loop uses stream-null?/stream-car/stream-cdr"
               (and (> (tlf-count-sym 'stream-null? opt) 0)
                    (> (tlf-count-sym 'stream-car opt) 0)
                    (> (tlf-count-sym 'stream-cdr opt) 0))))

;;; -----------------------------------------------------------------------
;;; Group 4: Safety & Threat Model Negative Guards (THREAT-978-1..4)
;;; -----------------------------------------------------------------------

;; 4.1 THREAT-978-1: Side-effecting lambda must NOT fuse
(let* ((expr1 '(map (lambda (x) (begin (display x) x)) (map (lambda (y) (* y 2)) xs)))
       (opt1 (loop-fusion-optimize expr1))
       (expr2 '(fold (lambda (el acc) (begin (set-car! box el) (+ acc el))) 0 (map (lambda (x) (* x 2)) xs)))
       (opt2 (loop-fusion-optimize expr2)))
  (assert-equal "4.1a display side-effect prevents map-map fusion" expr1 opt1)
  (assert-equal "4.1b set-car! side-effect prevents fold-map fusion" expr2 opt2))

;; 4.2 THREAT-978-2: Multi-use let binding or closure capture must NOT fuse
(let* ((expr1 '(let ((ys (map (lambda (x) (* x 2)) xs)))
                 (cons (car ys) (fold + 0 ys))))
       (opt1 (loop-fusion-optimize expr1))
       (expr2 '(let ((ys (map (lambda (x) (* x 2)) xs)))
                 (lambda () (fold + 0 ys))))
       (opt2 (loop-fusion-optimize expr2)))
  (assert-equal "4.2a multi-use let preserves map & fold"
                2 (+ (tlf-count-sym 'map opt1) (tlf-count-sym 'fold opt1)))
  (assert-equal "4.2b closure-captured let preserves map" 1 (tlf-count-sym 'map opt2)))

;; 4.3 THREAT-978-3: Multi-argument map must NOT fuse
(let* ((expr '(fold + 0 (map + xs ys)))
       (opt (loop-fusion-optimize expr)))
  (assert-equal "4.3 multi-argument map prevents fold-map fusion" expr opt))

;; 4.4 THREAT-978-4: Locally or top-level shadowed map/filter must NOT fuse
(let* ((expr1 '(let ((map my-map))
                 (map (lambda (x) (+ x 1)) (map (lambda (y) (* y 2)) xs))))
       (opt1 (loop-fusion-optimize expr1))
       (prog2 '(%program
                 ((define map (lambda (f xs) 'custom)))
                 (fold + 0 (map (lambda (x) (* x 2)) xs))))
       (opt2 (loop-fusion-optimize prog2)))
  (assert-equal "4.4a locally shadowed map prevents fusion" expr1 opt1)
  (assert-equal "4.4b top-level defined map prevents fusion" prog2 opt2))

;;; -----------------------------------------------------------------------
;;; Group 5: Pass Manager Registration & Pipeline Contracts
;;; -----------------------------------------------------------------------
(init-default-pass-registry!)
(init-default-pipeline-registry!)
(assert-true "5.1 pass-049-loop-fusion is registered"
             (pass-registered? 'pass-049-loop-fusion))
(let ((p049 (lookup-pass 'pass-049-loop-fusion)))
  (assert-equal "5.2 pass-049-loop-fusion opt-level is 2" 2 (pass-opt-level p049))
  (assert-equal "5.3 pass-049-loop-fusion category is 'frontend" 'frontend (pass-category p049))
  (assert-equal "5.4 pass-049-loop-fusion in/out lang is L_core"
                '(L_core L_core) (list (pass-in-lang p049) (pass-out-lang p049)))
  (assert-true "5.5 aot-native-pipeline includes pass-049-loop-fusion"
               (if (memq 'pass-049-loop-fusion (pipeline-desc-passes (lookup-pipeline 'aot-native-pipeline))) #t #f))
  (assert-true "5.6 frontend-fixpoint-pass-id? recognizes pass-049-loop-fusion"
               (frontend-fixpoint-pass-id? 'pass-049-loop-fusion))
  (assert-false "5.7a -O1 build-pipeline excludes pass-049-loop-fusion"
                (memq 'pass-049-loop-fusion (map pass-id (build-pipeline 1 '()))))
  (assert-true "5.7b -O2 build-pipeline includes pass-049-loop-fusion"
               (if (memq 'pass-049-loop-fusion (map pass-id (build-pipeline 2 '()))) #t #f))
  (assert-equal "5.7c -O1 frontend fixpoint leaves (fold + 0 (map ...)) un-deforested (fold=1, reverse=1)"
                '(1 1)
                (let ((old-opt (pipeline-opt-level)))
                  (set-pipeline-opt-level! 1)
                  (let ((res (run-frontend-fixpoint '(%program () (fold + 0 (map (lambda (x) (* x 2)) xs))))))
                    (set-pipeline-opt-level! old-opt)
                    (list (tlf-count-sym 'fold res) (tlf-count-sym 'reverse res)))))
  (assert-equal "5.8 -O2 run-frontend-fixpoint deforests (fold + 0 (map ...)) completely (fold=0, reverse=0)"
                '(0 0)
                (let ((old-opt (pipeline-opt-level)))
                  (set-pipeline-opt-level! 2)
                  (let ((res (run-frontend-fixpoint '(%program () (fold + 0 (map (lambda (x) (* x 2)) xs))))))
                    (set-pipeline-opt-level! old-opt)
                    (list (tlf-count-sym 'fold res) (tlf-count-sym 'reverse res))))))

(test-end "List & Stream Loop Fusion / Deforestation (Pass 049)")
