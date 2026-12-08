;;; =======================================================================
;;; ULisp Axiom TCB Kernel: Fixed ABI Observational Equivalence Specs
;;; Conforms to DSN-33-46 §3.4, §5.1 & Issue #1038 (Phase F1)
;;; =======================================================================
;;; Provides:
;;;   - define-obs-spec parser / validator / registry (CWE-20 hardened)
;;;   - Built-in fixed ABI templates: sysv-amd64-obs & aapcs64-obs
;;;   - mem-eq-outside-scratch? (filters self-frame scratch stores [-frame, 0))
;;;   - obs-spec-check-states (outs, callee-saved, memory, %c-call/%syscall trace)
;;;
;;; TCB & Self-hosting constraints:
;;;   - Zero dependencies on CLI, stats, or theorem/define-total DSL
;;;   - Zero local set!, 2-arg arithmetic only, no dotted variadics, no Gauche
;;; =======================================================================

(define *axiom-obs-specs* (cons '() '()))

(define (%obs-all-symbols? xs)
  (and (list? xs)
       (let loop ((cur xs))
         (if (null? cur)
             #t
             (and (symbol? (car cur)) (loop (cdr cur)))))))

(define (axiom-valid-obs-spec? spec)
  (and (list? spec)
       (= (length spec) 7)
       (eq? (list-ref spec 0) '%obs-spec)
       (symbol? (list-ref spec 1))
       (%obs-all-symbols? (list-ref spec 2))
       (%obs-all-symbols? (list-ref spec 3))
       (symbol? (list-ref spec 4))
       (integer? (list-ref spec 5))
       (>= (list-ref spec 5) 0)
       (%obs-all-symbols? (list-ref spec 6))))

(define (axiom-make-obs-spec name outs callee-saved stack-reg scratch-frame-bytes trace-ops)
  (let ((spec (list '%obs-spec name outs callee-saved stack-reg scratch-frame-bytes trace-ops)))
    (if (axiom-valid-obs-spec? spec)
        spec
        #f)))

(define (obs-spec-name spec)                (list-ref spec 1))
(define (obs-spec-outs spec)                (list-ref spec 2))
(define (obs-spec-callee-saved spec)        (list-ref spec 3))
(define (obs-spec-stack-reg spec)           (list-ref spec 4))
(define (obs-spec-scratch-frame-bytes spec) (list-ref spec 5))
(define (obs-spec-trace-ops spec)           (list-ref spec 6))

(define (axiom-register-obs-spec! spec)
  (if (axiom-valid-obs-spec? spec)
      (let* ((name (obs-spec-name spec))
             (filtered (let loop ((xs (car *axiom-obs-specs*)) (acc '()))
                         (if (null? xs)
                             (reverse acc)
                             (if (eq? (caar xs) name)
                                 (loop (cdr xs) acc)
                                 (loop (cdr xs) (cons (car xs) acc)))))))
        (set-car! *axiom-obs-specs* (cons (cons name spec) filtered))
        spec)
      #f))

(define (lookup-obs-spec name)
  (if (symbol? name)
      (let ((hit (assq name (car *axiom-obs-specs*))))
        (if hit (cdr hit) #f))
      #f))

(define (%obs-clause-val fields key)
  (let loop ((xs fields))
    (cond
      ((null? xs) #f)
      ((and (pair? (car xs)) (eq? (caar xs) key) (pair? (cdar xs)))
       (cdar xs))
      (else (loop (cdr xs))))))

(define (expand-define-obs-spec form)
  (if (not (and (pair? form)
                (eq? (car form) 'define-obs-spec)
                (pair? (cdr form))
                (symbol? (cadr form))
                (list? (cddr form))))
      #f
      (let* ((name (cadr form))
             (fields (cddr form))
             (outs-c (%obs-clause-val fields ':outs))
             (callee-c (%obs-clause-val fields ':callee-saved))
             (stack-c (%obs-clause-val fields ':stack-reg))
             (frame-c (%obs-clause-val fields ':scratch-frame-bytes))
             (trace-c (%obs-clause-val fields ':trace-ops)))
        (if (or (not outs-c)
                (not callee-c)
                (not stack-c)
                (not (pair? stack-c))
                (not (symbol? (car stack-c)))
                (not (null? (cdr stack-c)))
                (not trace-c))
            #f
            (let* ((outs (if (and (= (length outs-c) 1) (list? (car outs-c))) (car outs-c) outs-c))
                   (callee (if (and (= (length callee-c) 1) (list? (car callee-c))) (car callee-c) callee-c))
                   (trace-ops (if (and (= (length trace-c) 1) (list? (car trace-c))) (car trace-c) trace-c))
                   (frame-bytes (if (and frame-c (pair? frame-c) (integer? (car frame-c)) (null? (cdr frame-c)))
                                    (car frame-c)
                                    (if frame-c -1 64))))
              (if (or (null? outs) (null? trace-ops) (< frame-bytes 0))
                  #f
                  (let ((spec (axiom-make-obs-spec name outs callee (car stack-c) frame-bytes trace-ops)))
                    (if spec
                        (axiom-register-obs-spec! spec)
                        #f))))))))

;;; -----------------------------------------------------------------------
;;; Built-in Fixed ABI Templates (SysV AMD64 & ARM AAPCS64)
;;; -----------------------------------------------------------------------

(axiom-register-obs-spec!
 (axiom-make-obs-spec
  'sysv-amd64-obs
  '(%rax %rdx %xmm0)
  '(%rbx %rbp %r12 %r13 %r14 %r15)
  '%rsp
  64
  '(%c-call %syscall)))

(axiom-register-obs-spec!
 (axiom-make-obs-spec
  'aapcs64-obs
  '(x0 x1 v0)
  '(x19 x20 x21 x22 x23 x24 x25 x26 x27 x28 x29 x30)
  'sp
  64
  '(%c-call %syscall)))

(axiom-register-obs-spec!
 (axiom-make-obs-spec
  'reactive-actor-obs
  '(%rax %rdx %xmm0 %ret x0)
  '(%rbx %rbp %r12 %r13 %r14 %r15 %tmp2 %tmp3 %hp %hlim %env %fp)
  '%rsp
  256
  '(%syscall %c-call %channel-send %channel-recv %yield)))

;;; -----------------------------------------------------------------------
;;; Scratch-Frame Memory Filtering (mem-eq-outside-scratch?)
;;; -----------------------------------------------------------------------

(define (%obs-signed-i64-off n)
  (if (>= n *lir-sem-sign64*)
      (- n *lir-sem-two64*)
      n))

(define (%obs-stack-base? expr stack-reg)
  (or (eq? expr stack-reg)
      (eq? expr '%stack)
      (and (pair? expr)
           (= (length expr) 2)
           (eq? (car expr) 'sym-in)
           (eq? (cadr expr) stack-reg))))

(define (%obs-extract-stack-offset addr stack-reg)
  (cond
    ((not (pair? addr)) #f)
    ;; (sym-addr base off) or (%mem base off)
    ((and (memq (car addr) '(sym-addr %mem))
          (= (length addr) 3)
          (%obs-stack-base? (cadr addr) stack-reg)
          (integer? (caddr addr)))
     (%obs-signed-i64-off (caddr addr)))
    ;; (+ base off) or (sym-add base off)
    ((and (memq (car addr) '(+ sym-add)) (= (length addr) 3))
     (let ((a (cadr addr))
           (b (caddr addr)))
       (cond
         ((and (%obs-stack-base? a stack-reg) (integer? b))
          (%obs-signed-i64-off b))
         ((and (%obs-stack-base? b stack-reg) (integer? a))
          (%obs-signed-i64-off a))
         (else #f))))
    ;; (lin-sum const ((1 . (sym-in %rsp))))
    ((and (eq? (car addr) 'lin-sum)
          (= (length addr) 3)
          (integer? (cadr addr))
          (pair? (caddr addr))
          (null? (cdr (caddr addr)))
          (pair? (caaddr addr))
          (= (caar (caddr addr)) 1)
          (%obs-stack-base? (cdar (caddr addr)) stack-reg))
     (%obs-signed-i64-off (cadr addr)))
    (else #f)))

(define (%obs-addr-in-scratch-frame? addr stack-reg frame-bytes)
  (if (<= frame-bytes 0)
      #f
      (let ((off (%obs-extract-stack-offset addr stack-reg)))
        (and (integer? off)
             (< off 0)
             (>= off (- 0 frame-bytes))))))

(define (%obs-strip-scratch-stores mem-expr stack-reg frame-bytes)
  (if (<= frame-bytes 0)
      mem-expr
      (let strip ((m mem-expr))
        (if (and (pair? m)
                 (memq (car m) '(sym-store mem-store store))
                 (= (length m) 4))
            (let ((prev (strip (cadr m)))
                  (addr (caddr m))
                  (val (cadddr m)))
              (if (%obs-addr-in-scratch-frame? addr stack-reg frame-bytes)
                  prev
                  (list (car m) prev addr val)))
            m))))

(define (mem-eq-outside-scratch? m1 m2 stack-reg frame-bytes norm-fn)
  (let* ((s1 (%obs-strip-scratch-stores m1 stack-reg frame-bytes))
         (s2 (%obs-strip-scratch-stores m2 stack-reg frame-bytes))
         (n1 (norm-fn s1))
         (n2 (norm-fn s2)))
    (equal? n1 n2)))

;;; -----------------------------------------------------------------------
;;; Unified Observational Equivalence Checker
;;; -----------------------------------------------------------------------

(define (%obs-norm-trace-events trace trace-ops norm-fn)
  (let loop ((xs trace) (acc '()))
    (if (null? xs)
        (reverse acc)
        (let ((ev (car xs)))
          (if (and (pair? ev) (memq (car ev) trace-ops))
              (let ((norm-args (let aloop ((as (cdr ev)) (aacc '()))
                                 (if (null? as)
                                     (reverse aacc)
                                     (aloop (cdr as) (cons (norm-fn (car as)) aacc))))))
                (loop (cdr xs) (cons (cons (car ev) norm-args) acc)))
              (loop (cdr xs) acc))))))

(define (obs-spec-check-states-with-eq spec-or-name st1 st2 frame-bytes norm-fn eq-fn reg-ref-fn mem-fn trace-fn)
  (let ((spec (if (symbol? spec-or-name)
                  (lookup-obs-spec spec-or-name)
                  spec-or-name)))
    (cond
      ((symbol? spec-or-name)
       (if (not spec)
           (list #f (list 'unknown-obs-spec spec-or-name))
           (obs-spec-check-states-with-eq spec st1 st2 frame-bytes norm-fn eq-fn reg-ref-fn mem-fn trace-fn)))
      ((not (axiom-valid-obs-spec? spec))
       (list #f (list 'invalid-obs-spec spec)))
      (else
       (let* ((eff-frame (if (and (integer? frame-bytes) (>= frame-bytes 0))
                             frame-bytes
                             (obs-spec-scratch-frame-bytes spec)))
              (outs-chk
               (let oloop ((rs (obs-spec-outs spec)))
                 (if (null? rs)
                     #t
                     (let* ((r (car rs))
                            (v1 (norm-fn (reg-ref-fn st1 r #f)))
                            (v2 (norm-fn (reg-ref-fn st2 r #f)))
                            (eqr (eq-fn v1 v2)))
                       (cond
                         ((eq? eqr #t) (oloop (cdr rs)))
                         ((and (pair? eqr) (eq? (car eqr) 'valid)) (oloop (cdr rs)))
                         ((and (pair? eqr) (memq (car eqr) '(invalid unknown)))
                          (list #f (list 'reg-mismatch r v1 v2 eqr)))
                         (else (list #f (list 'reg-mismatch r v1 v2)))))))))
         (if (not (eq? outs-chk #t))
             outs-chk
             (let ((cs-chk
                    (let cloop ((rs (obs-spec-callee-saved spec)))
                      (if (null? rs)
                          #t
                          (let* ((r (car rs))
                                 (v1 (norm-fn (reg-ref-fn st1 r #f)))
                                 (v2 (norm-fn (reg-ref-fn st2 r #f)))
                                 (eqr (eq-fn v1 v2)))
                            (cond
                              ((eq? eqr #t) (cloop (cdr rs)))
                              ((and (pair? eqr) (eq? (car eqr) 'valid)) (cloop (cdr rs)))
                              ((and (pair? eqr) (memq (car eqr) '(invalid unknown)))
                               (list #f (list 'callee-saved-mismatch r v1 v2 eqr)))
                              (else (list #f (list 'callee-saved-mismatch r v1 v2)))))))))
               (if (not (eq? cs-chk #t))
                   cs-chk
                   (if (not (mem-eq-outside-scratch? (mem-fn st1)
                                                     (mem-fn st2)
                                                     (obs-spec-stack-reg spec)
                                                     eff-frame
                                                     norm-fn))
                       (let ((nm1 (norm-fn (%obs-strip-scratch-stores (mem-fn st1) (obs-spec-stack-reg spec) eff-frame)))
                             (nm2 (norm-fn (%obs-strip-scratch-stores (mem-fn st2) (obs-spec-stack-reg spec) eff-frame))))
                         (list #f (list 'mem-mismatch nm1 nm2)))
                       (let ((t1 (%obs-norm-trace-events (trace-fn st1) (obs-spec-trace-ops spec) norm-fn))
                             (t2 (%obs-norm-trace-events (trace-fn st2) (obs-spec-trace-ops spec) norm-fn)))
                         (if (equal? t1 t2)
                             (list #t 'ok)
                             (list #f (list 'trace-mismatch t1 t2)))))))))))))

(define (obs-spec-check-states spec-or-name st1 st2 frame-bytes norm-fn reg-ref-fn mem-fn trace-fn)
  (obs-spec-check-states-with-eq
   spec-or-name st1 st2 frame-bytes norm-fn
   (lambda (a b) (equal? a b))
   reg-ref-fn mem-fn trace-fn))

;;; -----------------------------------------------------------------------
;;; Reactive / Non-Terminating Event Trace Prefix Verification (Issue #1061)
;;; -----------------------------------------------------------------------

(define (obs-spec-check-trace-prefix spec-or-name trace1 trace2 norm-fn)
  (let ((spec (if (symbol? spec-or-name)
                  (lookup-obs-spec spec-or-name)
                  spec-or-name)))
    (cond
      ((and (symbol? spec-or-name) (not spec))
       (list #f (list 'unknown-obs-spec spec-or-name)))
      ((not (axiom-valid-obs-spec? spec))
       (list #f (list 'invalid-obs-spec spec)))
      ((or (not (list? trace1)) (not (list? trace2)))
       (list #f (list 'invalid-trace-sequence trace1 trace2)))
      (else
       (let* ((ops (obs-spec-trace-ops spec))
              (t1 (%obs-norm-trace-events trace1 ops norm-fn))
              (t2 (%obs-norm-trace-events trace2 ops norm-fn)))
         (let loop ((xs1 t1) (xs2 t2) (idx 0))
           (cond
             ((and (null? xs1) (null? xs2))
              (list #t (list 'trace-prefix-ok idx)))
             ((or (null? xs1) (null? xs2))
              (list #f (list 'trace-length-mismatch (length t1) (length t2) t1 t2)))
             ((not (equal? (car xs1) (car xs2)))
              (list #f (list 'trace-prefix-mismatch idx (car xs1) (car xs2))))
             (else
              (loop (cdr xs1) (cdr xs2) (+ idx 1))))))))))
