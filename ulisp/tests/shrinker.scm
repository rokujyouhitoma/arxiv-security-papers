;;; =======================================================================
;;; ULisp Self-DAST: Structure-Aware Monotonic AST & List Shrinker
;;; Conforms to DSN-33-04 & Issue #996 (THREAT-996-1)
;;; =======================================================================
;;; Pure Scheme, self-hosting subset safe (boxed step budget, no local set!).
;;; =======================================================================

(define (shrink-sexpr-size expr)
  (cond
    ((pair? expr)
     (let loop ((xs expr) (acc 1))
       (cond
         ((null? xs) acc)
         ((pair? xs) (loop (cdr xs) (+ acc (shrink-sexpr-size (car xs)))))
         (else (+ acc 1)))))
    (else 1)))

(define (%shrink-try-candidate cand best best-size fail-pred? valid-pred? steps-box max-steps)
  (if (>= (car steps-box) max-steps)
      #f
      (let ((cand-size (shrink-sexpr-size cand)))
        (if (>= cand-size best-size)
            #f
            (begin
              (set-car! steps-box (+ (car steps-box) 1))
              (if (and (valid-pred? cand) (fail-pred? cand))
                  cand
                  #f))))))

(define (shrink-scalar-int n fail-pred? valid-pred? steps-box max-steps)
  (if (or (not (integer? n)) (= n 0) (>= (car steps-box) max-steps))
      n
      (let loop ((cur n) (best n))
        (if (or (= cur 0) (>= (car steps-box) max-steps))
            best
            (let ((half (quotient cur 2))
                  (step-one (if (> cur 0) (- cur 1) (+ cur 1))))
              (cond
                ((and (< (car steps-box) max-steps)
                      (begin
                        (set-car! steps-box (+ (car steps-box) 1))
                        (and (valid-pred? 0) (fail-pred? 0))))
                 0)
                ((and (not (= half cur))
                      (< (car steps-box) max-steps)
                      (begin
                        (set-car! steps-box (+ (car steps-box) 1))
                        (and (valid-pred? half) (fail-pred? half))))
                 (loop half half))
                ((and (not (= step-one cur))
                      (< (car steps-box) max-steps)
                      (begin
                        (set-car! steps-box (+ (car steps-box) 1))
                        (and (valid-pred? step-one) (fail-pred? step-one))))
                 (loop step-one step-one))
                (else best)))))))

(define (%shrink-list-take xs k)
  (if (or (<= k 0) (null? xs))
      '()
      (cons (car xs) (%shrink-list-take (cdr xs) (- k 1)))))

(define (%shrink-list-drop xs k)
  (if (or (<= k 0) (null? xs))
      xs
      (%shrink-list-drop (cdr xs) (- k 1))))

(define (%shrink-ddmin-split xs n)
  (let* ((len (length xs))
         (chunk (max 1 (quotient len n))))
    (let loop ((rem xs) (chunks '()))
      (if (null? rem)
          (reverse chunks)
          (let ((head (%shrink-list-take rem chunk))
                (tail (%shrink-list-drop rem chunk)))
            (loop tail (cons head chunks)))))))

(define (%shrink-ddmin-complement chunks skip-idx)
  (let loop ((cs chunks) (i 0) (acc '()))
    (if (null? cs)
        acc
        (if (= i skip-idx)
            (loop (cdr cs) (+ i 1) acc)
            (loop (cdr cs) (+ i 1) (append acc (car cs)))))))

(define (shrink-ddmin-list items fail-pred? valid-pred? steps-box max-steps)
  (if (or (not (list? items)) (<= (length items) 1) (>= (car steps-box) max-steps))
      items
      (let loop ((cur items) (granularity 2))
        (let ((len (length cur)))
          (if (or (<= len 1) (>= (car steps-box) max-steps))
              cur
              (let ((chunks (%shrink-ddmin-split cur (if (> granularity len) len granularity))))
                (let check-chunks ((idx 0))
                  (if (< idx (length chunks))
                      (let ((c (list-ref chunks idx)))
                        (if (and (< (car steps-box) max-steps)
                                 (begin
                                   (set-car! steps-box (+ (car steps-box) 1))
                                   (and (valid-pred? c) (fail-pred? c))))
                            (loop c 2)
                            (check-chunks (+ idx 1))))
                      (let check-comp ((idx 0))
                        (if (< idx (length chunks))
                            (let ((comp (%shrink-ddmin-complement chunks idx)))
                              (if (and (< (length comp) len)
                                       (< (car steps-box) max-steps)
                                       (begin
                                         (set-car! steps-box (+ (car steps-box) 1))
                                         (and (valid-pred? comp) (fail-pred? comp))))
                                  (loop comp (max 2 (- (length chunks) 1)))
                                  (check-comp (+ idx 1))))
                            (if (< granularity len)
                                (loop cur (let ((d (* granularity 2))) (if (> d len) len d)))
                                cur)))))))))))

(define (%shrink-direct-children expr)
  (if (not (pair? expr))
      '()
      (let ((head (car expr))
            (args (cdr expr)))
        (cond
          ((eq? head 'if)
           (append (if (and (pair? args) (pair? (cdr args))) (list (cadr args)) '())
                   (if (and (pair? args) (pair? (cdr args)) (pair? (cddr args)))
                       (list (caddr args))
                       '())))
          ((memq head '(let let* letrec))
           (if (and (pair? args) (pair? (cdr args)))
               (if (symbol? (car args))
                   (if (pair? (cddr args)) (cddr args) '())
                   (cdr args))
               '()))
          ((eq? head 'begin)
           (if (list? args) args '()))
          ((memq head '(stage-now stage-later stage-lift))
           (if (and (pair? args) (null? (cdr args))) (list (car args)) '()))
          (else
           (let collect ((xs args) (acc '()))
             (if (null? xs)
                 (reverse acc)
                 (if (pair? xs)
                     (collect (cdr xs) (cons (car xs) acc))
                     (reverse acc)))))))))

(define (%shrink-replace-nth xs idx val)
  (if (null? xs)
      '()
      (if (= idx 0)
          (cons val (cdr xs))
          (cons (car xs) (%shrink-replace-nth (cdr xs) (- idx 1) val)))))

(define (%shrink-sexpr-one expr fail-pred? valid-pred? steps-box max-steps)
  (let ((cur-size (shrink-sexpr-size expr)))
    (cond
      ((>= (car steps-box) max-steps) expr)
      ((integer? expr)
       (shrink-scalar-int expr fail-pred? valid-pred? steps-box max-steps))
      ((and (string? expr) (> (string-length expr) 1))
       (or (%shrink-try-candidate "" expr cur-size fail-pred? valid-pred? steps-box max-steps)
           (%shrink-try-candidate "a" expr cur-size fail-pred? valid-pred? steps-box max-steps)
           expr))
      ((not (pair? expr)) expr)
      (else
       ;; Stage A: Atom replacements (0, 1, #f) and direct child promotion
       (let* ((atom-cands (list 0 1 #f))
              (child-cands (%shrink-direct-children expr))
              (all-cands (append atom-cands child-cands))
              (picked
               (let loop ((cs all-cands))
                 (if (null? cs)
                     #f
                     (let ((hit (%shrink-try-candidate (car cs) expr cur-size fail-pred? valid-pred? steps-box max-steps)))
                       (if hit hit (loop (cdr cs))))))))
         (if picked
             picked
             ;; Stage B: ddmin over `begin` / `let` binding lists or recursively shrink each element
             (let ((best-box (cons expr '())))
               (if (and (eq? (car expr) 'begin) (list? (cdr expr)) (> (length (cdr expr)) 1))
                   (let ((reduced (shrink-ddmin-list
                                   (cdr expr)
                                   (lambda (sub) (fail-pred? (cons 'begin sub)))
                                   (lambda (sub) (valid-pred? (cons 'begin sub)))
                                   steps-box max-steps)))
                     (if (< (length reduced) (length (cdr expr)))
                         (set-car! best-box (if (= (length reduced) 1) (car reduced) (cons 'begin reduced))))))
               (if (and (memq (car (car best-box)) '(let let* letrec))
                        (pair? (cdr (car best-box)))
                        (list? (cadr (car best-box)))
                        (> (length (cadr (car best-box))) 1))
                   (let* ((e0 (car best-box))
                          (op (car e0))
                          (bs (cadr e0))
                          (tail (cddr e0))
                          (reduced-bs (shrink-ddmin-list
                                       bs
                                       (lambda (sub) (fail-pred? (cons op (cons sub tail))))
                                       (lambda (sub) (valid-pred? (cons op (cons sub tail))))
                                       steps-box max-steps)))
                     (if (< (length reduced-bs) (length bs))
                         (set-car! best-box (cons op (cons reduced-bs tail))))))
               ;; Stage C: Shrink child subtrees in context
               (let cloop ((idx 1))
                 (let ((cur (car best-box)))
                   (if (and (< (car steps-box) max-steps)
                            (list? cur)
                            (< idx (length cur)))
                       (let* ((child (list-ref cur idx))
                              (shrunk-child
                               (%shrink-sexpr-one
                                child
                                (lambda (nc) (fail-pred? (%shrink-replace-nth cur idx nc)))
                                (lambda (nc) (valid-pred? (%shrink-replace-nth cur idx nc)))
                                steps-box max-steps)))
                         (if (< (shrink-sexpr-size shrunk-child) (shrink-sexpr-size child))
                             (set-car! best-box (%shrink-replace-nth cur idx shrunk-child)))
                         (cloop (+ idx 1))))))
               (car best-box))))))))

(define (shrink-sexpr expr fail-pred? valid-pred? steps-box max-steps)
  (let loop ((cur expr))
    (if (>= (car steps-box) max-steps)
        cur
        (let ((nxt (%shrink-sexpr-one cur fail-pred? valid-pred? steps-box max-steps)))
          (if (< (shrink-sexpr-size nxt) (shrink-sexpr-size cur))
              (loop nxt)
              cur)))))

(define (shrink-failing-case failing-input fail-pred? valid-pred? max-steps)
  (let* ((limit (if (and (integer? max-steps) (> max-steps 0)) max-steps 500))
         (steps-box (cons 0 '()))
         (orig-size (shrink-sexpr-size failing-input))
         (minimal
          (cond
            ((list? failing-input)
             (let ((head (if (pair? failing-input) (car failing-input) #f)))
               (if (and head (symbol? head))
                   (shrink-sexpr failing-input fail-pred? valid-pred? steps-box limit)
                   (shrink-ddmin-list failing-input fail-pred? valid-pred? steps-box limit))))
            (else
             (shrink-sexpr failing-input fail-pred? valid-pred? steps-box limit)))))
    (list minimal orig-size (shrink-sexpr-size minimal) (car steps-box))))
