;;; =======================================================================
;;; ULisp Axiom Phase N1: Typed LIR Capability Contracts & Meets Verifier
;;; Conforms to DSN-33-46 §3.1, §3.6, §5.1 & Issue #1044
;;; =======================================================================
;;; Provides:
;;;   - define-lir-contract registry & schema validator (CWE-20)
;;;   - Typed register & borrow capability verification (ro/rw exclusivity,
;;;     bounds [0, len), immutable ro write rejection: AXIOM-MEETS-001)
;;;   - Loop decreases-k strict rank descent verification (AXIOM-MEETS-002)
;;;   - Forged :meets-verified / :bounds-checked defense (AXIOM-MEETS-003)
;;;   - Proven bounds-check elimination (axiom-eliminate-proven-bounds-checks)
;;;   - Kernel Phase N1/N2 hook (axiom-install-typed-lir-meets-hook!)
;;;
;;; Self-hosting constraints:
;;;   - Zero local set!, 2-arg arithmetic only, no dotted variadics, no Gauche
;;; =======================================================================

(define *axiom-lir-contracts* (cons '() '()))

(define *tl-valid-reg-types*
  '(i8 i16 i32 i64 u8 u16 u32 u64 f32 f64 ptr raw-bits))

(define *tl-param-regs*
  '(%rdi %rsi %rdx %rcx %r8 %r9 %arg0 %arg1 %arg2 %arg3 %arg4 %arg5 x0 x1 x2 x3 x4 x5))

(define (axiom-reset-lir-contracts!)
  (set-car! *axiom-lir-contracts* '()))

(define (axiom-lookup-lir-contract fn-name)
  (if (symbol? fn-name)
      (let ((hit (assq fn-name (car *axiom-lir-contracts*))))
        (if hit (cdr hit) #f))
      #f))

(define (%tl-clause fields key)
  (let loop ((xs fields))
    (cond
      ((null? xs) #f)
      ((and (pair? (car xs)) (eq? (caar xs) key) (pair? (cdar xs)))
       (car xs))
      (else (loop (cdr xs))))))

(define (%tl-norm-borrow-entry b)
  (cond
    ((and (list? b) (= (length b) 3))
     b)
    ((and (list? b) (= (length b) 4) (eq? (car b) 'borrow))
     (cdr b))
    (else #f)))

(define (%tl-valid-reg-type-entry? e)
  (and (list? e)
       (= (length e) 2)
       (symbol? (car e))
       (memq (cadr e) *tl-valid-reg-types*)
       #t))

(define (%tl-valid-borrow-entry? b)
  (let ((nb (%tl-norm-borrow-entry b)))
    (and nb
         (symbol? (car nb))
         (integer? (cadr nb))
         (> (cadr nb) 0)
         (memq (caddr nb) '(ro rw))
         #t)))

(define (%tl-valid-frame-region? r)
  (and (list? r)
       (= (length r) 3)
       (symbol? (car r))
       (integer? (cadr r))
       (>= (cadr r) 0)
       (integer? (caddr r))
       (> (caddr r) (cadr r))))

(define (%tl-valid-frame-clause? fc)
  (and (list? (cadr fc))
       (let loop ((xs (cadr fc)))
         (or (null? xs)
             (and (%tl-valid-frame-region? (car xs))
                  (loop (cdr xs)))))))

(define (axiom-valid-lir-contract? form)
  (if (not (and (list? form)
                (>= (length form) 3)
                (eq? (car form) 'define-lir-contract)
                (symbol? (cadr form))))
      #f
      (let* ((fields (cddr form))
             (rt-c (%tl-clause fields ':reg-types))
             (br-c (%tl-clause fields ':borrow))
             (mod-c (%tl-clause fields ':modifies))
             (pre-c (%tl-clause fields ':preserves))
             (dec-c (%tl-clause fields ':decreases)))
        (and (if rt-c
                 (and (list? (cadr rt-c))
                      (let loop ((xs (cadr rt-c)))
                        (or (null? xs)
                            (and (%tl-valid-reg-type-entry? (car xs))
                                 (loop (cdr xs))))))
                 #t)
             (if br-c
                 (and (list? (cadr br-c))
                      (let loop ((xs (cadr br-c)))
                        (or (null? xs)
                            (and (%tl-valid-borrow-entry? (car xs))
                                 (loop (cdr xs))))))
                 #t)
             (if mod-c (%tl-valid-frame-clause? mod-c) #t)
             (if pre-c (%tl-valid-frame-clause? pre-c) #t)
             (if dec-c
                 (or (symbol? (cadr dec-c)) (pair? (cadr dec-c)))
                 #t)))))

(define (lir-contract-fn c) (cadr c))

(define (lir-contract-reg-types c)
  (let ((hit (%tl-clause (cddr c) ':reg-types)))
    (if hit (cadr hit) '())))

(define (lir-contract-borrows c)
  (let ((hit (%tl-clause (cddr c) ':borrow)))
    (if hit
        (let loop ((xs (cadr hit)) (acc '()))
          (if (null? xs)
              (reverse acc)
              (loop (cdr xs) (cons (%tl-norm-borrow-entry (car xs)) acc))))
        '())))

(define (lir-contract-pre c)
  (let ((hit (%tl-clause (cddr c) ':pre)))
    (if hit (cadr hit) #t)))

(define (lir-contract-post c)
  (let ((hit (%tl-clause (cddr c) ':post)))
    (if hit (cadr hit) #t)))

(define (lir-contract-decreases c)
  (let ((hit (%tl-clause (cddr c) ':decreases)))
    (if hit (cadr hit) #f)))

(define (lir-contract-modifies c)
  (let ((hit (%tl-clause (cddr c) ':modifies)))
    (if hit (cadr hit) '())))

(define (lir-contract-preserves c)
  (let ((hit (%tl-clause (cddr c) ':preserves)))
    (if hit (cadr hit) '())))

(define (axiom-register-lir-contract! form)
  (if (not (axiom-valid-lir-contract? form))
      #f
      (let* ((fn (lir-contract-fn form))
             (filtered (let loop ((xs (car *axiom-lir-contracts*)) (acc '()))
                         (if (null? xs)
                             (reverse acc)
                             (if (eq? (caar xs) fn)
                                 (loop (cdr xs) acc)
                                 (loop (cdr xs) (cons (car xs) acc)))))))
        (set-car! *axiom-lir-contracts* (cons (cons fn form) filtered))
        form)))

;;; -----------------------------------------------------------------------
;;; 1. Borrow Exclusivity, Bounds & Immutability Verification (AXIOM-MEETS-001)
;;; -----------------------------------------------------------------------

(define (%tl-check-borrow-exclusivity borrows)
  (let loop ((xs borrows) (seen '()))
    (if (null? xs)
        (list #t 'ok)
        (let* ((b (car xs))
               (reg (car b))
               (mode (caddr b))
               (prev (assq reg seen)))
          (if (and prev (or (eq? mode 'rw) (eq? (cdr prev) 'rw)))
              (list #f (list 'AXIOM-MEETS-001 'mutable-borrow-alias reg))
              (loop (cdr xs) (cons (cons reg mode) seen)))))))

(define (%tl-mty-bytes mty)
  (cond
    ((memq mty '(i8 u8)) 1)
    ((memq mty '(i16 u16)) 2)
    ((memq mty '(i32 u32 f32)) 4)
    (else 8)))

(define (%tl-inst-mem-access inst)
  (if (not (pair? inst))
      #f
      (let ((op (car inst))
            (len (length inst)))
        (cond
          ((and (eq? op '%load) (= len 4))
           (list 'load (caddr inst) (cadddr inst) 8))
          ((and (eq? op '%load) (= len 3) (pair? (caddr inst)) (eq? (car (caddr inst)) '%mem))
           (let ((m (caddr inst)))
             (list 'load (cadr m) (if (pair? (cddr m)) (caddr m) 0) 8)))
          ((and (eq? op '%load-byte-zx) (= len 4))
           (list 'load (caddr inst) (cadddr inst) 1))
          ((and (eq? op '%load-byte-zx) (= len 3) (pair? (caddr inst)) (eq? (car (caddr inst)) '%mem))
           (let ((m (caddr inst)))
             (list 'load (cadr m) (if (pair? (cddr m)) (caddr m) 0) 1)))
          ((and (eq? op '%load-typed) (>= len 5))
           (list 'load (cadddr inst) (list-ref inst 4) (%tl-mty-bytes (cadr inst))))
          ((and (eq? op '%store) (= len 4))
           (list 'store (cadr inst) (caddr inst) 8))
          ((and (eq? op '%store) (= len 3) (pair? (cadr inst)) (eq? (car (cadr inst)) '%mem))
           (let ((m (cadr inst)))
             (list 'store (cadr m) (if (pair? (cddr m)) (caddr m) 0) 8)))
          ((and (eq? op '%store-byte) (= len 4))
           (list 'store (cadr inst) (caddr inst) 1))
          ((and (eq? op '%store-byte) (= len 3) (pair? (cadr inst)) (eq? (car (cadr inst)) '%mem))
           (let ((m (cadr inst)))
             (list 'store (cadr m) (if (pair? (cddr m)) (caddr m) 0) 1)))
          ((and (eq? op '%store-typed) (>= len 5))
           (list 'store (caddr inst) (cadddr inst) (%tl-mty-bytes (cadr inst))))
          ((and (memq op '(%mov %mov64 %movq)) (= len 3) (pair? (cadr inst)) (eq? (car (cadr inst)) '%mem))
           (let ((m (cadr inst)))
             (list 'store (cadr m) (if (pair? (cddr m)) (caddr m) 0) 8)))
          ((and (memq op '(%mov %mov64 %movq)) (= len 3) (pair? (caddr inst)) (eq? (car (caddr inst)) '%mem))
           (let ((m (caddr inst)))
             (list 'load (cadr m) (if (pair? (cddr m)) (caddr m) 0) 8)))
          (else #f)))))

(define (%tl-stack-reg? sym)
  (memq sym '(%rsp sp %sp %stack)))

(define (%tl-check-mem-accesses insts borrows)
  (let loop ((xs insts))
    (if (null? xs)
        (list #t 'ok)
        (let* ((inst (car xs))
               (acc (%tl-inst-mem-access inst)))
          (if (not acc)
              (loop (cdr xs))
              (let* ((kind (list-ref acc 0))
                     (base (list-ref acc 1))
                     (off (list-ref acc 2))
                     (width (list-ref acc 3)))
                (if (%tl-stack-reg? base)
                    (loop (cdr xs))
                    (let ((bhit (assq base borrows)))
                      (cond
                        ((not bhit)
                         (if (and (pair? borrows) (memq base *tl-param-regs*))
                             (list #f (list 'AXIOM-MEETS-001 'unborrowed-mem-access inst))
                             (loop (cdr xs))))
                        ((and (eq? kind 'store) (eq? (caddr bhit) 'ro))
                         (list #f (list 'AXIOM-MEETS-001 'write-to-ro-borrow inst)))
                        ((not (and (integer? off)
                                   (>= off 0)
                                   (<= (+ off width) (cadr bhit))))
                         (list #f (list 'AXIOM-MEETS-001 'borrow-oob-access inst)))
                        (else (loop (cdr xs))))))))))))

;;; -----------------------------------------------------------------------
;;; 2. Loop Decreases-k Termination Rank Verifier (AXIOM-MEETS-002)
;;; -----------------------------------------------------------------------

(define (%tl-find-backedge-span insts)
  (let loop ((xs insts) (seen '()))
    (if (null? xs)
        #f
        (let ((inst (car xs)))
          (cond
            ((not (pair? inst)) (loop (cdr xs) seen))
            ((eq? (car inst) '%label)
             (loop (cdr xs) (cons (cons (cadr inst) xs) seen)))
            ((memq (lir-sem-op-sym-kind (car inst)) '(jump branch))
             (let* ((tgt (if (eq? (car inst) '%jump-cond) (caddr inst) (cadr inst)))
                    (hit (assoc tgt seen)))
               (if hit
                   (let take ((ys (cdr hit)) (acc '()))
                     (if (or (null? ys) (eq? ys xs))
                         (reverse (cons inst acc))
                         (take (cdr ys) (cons (car ys) acc))))
                   (loop (cdr xs) seen))))
            (else (loop (cdr xs) seen)))))))

(define (%tl-rank-delta-in-span span rank-reg)
  (let loop ((xs span) (delta 0) (has-guard? #f))
    (if (null? xs)
        (cons has-guard? delta)
        (let ((inst (car xs)))
          (if (not (pair? inst))
              (loop (cdr xs) delta has-guard?)
              (let ((op (car inst))
                    (len (length inst)))
                (cond
                  ((and (eq? op '%cmp) (= len 3) (eq? (cadr inst) rank-reg) (integer? (caddr inst)) (<= (caddr inst) 0))
                   (loop (cdr xs) delta #t))
                  ((and (eq? op '%cmp) (= len 3) (eq? (cadr inst) rank-reg) (integer? (caddr inst)))
                   (loop (cdr xs) delta #t))
                  ((and (memq op '(%sub %sub64 %raw-sub)) (= len 3) (eq? (cadr inst) rank-reg))
                   (if (and (integer? (caddr inst)) (> (caddr inst) 0))
                       (loop (cdr xs) (- delta (caddr inst)) has-guard?)
                       (cons #f 'unknown)))
                  ((and (eq? op '%dec) (= len 2) (eq? (cadr inst) rank-reg))
                   (loop (cdr xs) (- delta 1) has-guard?))
                  ((and (memq op '(%add %add64 %raw-add)) (= len 3) (eq? (cadr inst) rank-reg))
                   (if (integer? (caddr inst))
                       (loop (cdr xs) (+ delta (caddr inst)) has-guard?)
                       (cons #f 'unknown)))
                  ((and (eq? op '%inc) (= len 2) (eq? (cadr inst) rank-reg))
                   (loop (cdr xs) (+ delta 1) has-guard?))
                  ((and (memq op '(%mov %xor %and %or %imul %load)) (>= len 2) (eq? (cadr inst) rank-reg))
                   (cons #f 'unknown))
                  (else (loop (cdr xs) delta has-guard?)))))))))

(define (%tl-check-decreases insts rank-expr)
  (let ((has-loop? (%equiv-has-backedge? insts)))
    (cond
      ((and has-loop? (not rank-expr))
       (list #f (list 'AXIOM-MEETS-002 'missing-decreases-rank insts)))
      ((not has-loop?)
       (list #t 'ok))
      ((not (symbol? rank-expr))
       (list #f (list 'AXIOM-MEETS-002 'invalid-decreases-expr rank-expr)))
      (else
       (let ((span (%tl-find-backedge-span insts)))
         (if (not span)
             (list #t 'ok)
             (let* ((res (%tl-rank-delta-in-span span rank-expr))
                    (guard? (car res))
                    (delta (cdr res)))
               (if (and guard? (integer? delta) (< delta 0))
                   (list #t 'ok)
                   (list #f (list 'AXIOM-MEETS-002 'non-decreasing-rank rank-expr))))))))))

;;; -----------------------------------------------------------------------
;;; 3. Forged Meets Attribute Check (AXIOM-MEETS-003), Top-Level Gate & BCE
;;; -----------------------------------------------------------------------

(define (%tl-contains-meets-forged-sym? node)
  (cond
    ((not (pair? node))
     (and (symbol? node) (eq? node ':meets-verified)))
    ((eq? (car node) 'quote) #f)
    (else
     (or (%tl-contains-meets-forged-sym? (car node))
         (%tl-contains-meets-forged-sym? (cdr node))))))

(define (%tl-regions-overlap? r1 r2)
  (and (eq? (car r1) (car r2))
       (< (cadr r1) (caddr r2))
       (> (caddr r1) (cadr r2))))

(define (%tl-check-frame-disjointness modifies preserves)
  (let loop-m ((ms modifies))
    (if (null? ms)
        (list #t 'ok)
        (let ((mr (car ms)))
          (let loop-p ((ps preserves))
            (if (null? ps)
                (loop-m (cdr ms))
                (if (%tl-regions-overlap? mr (car ps))
                    (list #f (list 'AXIOM-FRAME-001 'overlapping-modifies-preserves mr (car ps)))
                    (loop-p (cdr ps)))))))))

(define (%tl-check-frame-writes insts modifies preserves has-mod-decl?)
  (if (and (not has-mod-decl?) (null? preserves))
      (list #t 'ok)
      (let loop ((xs insts))
        (if (null? xs)
            (list #t 'ok)
            (let* ((inst (car xs))
                   (acc (%tl-inst-mem-access inst)))
              (if (or (not acc) (not (eq? (car acc) 'store)))
                  (loop (cdr xs))
                  (let ((base (list-ref acc 1))
                        (off  (list-ref acc 2))
                        (w    (list-ref acc 3)))
                    (if (%tl-stack-reg? base)
                        (loop (cdr xs))
                        (if (not (integer? off))
                            (list #f (list 'AXIOM-FRAME-002 'non-constant-frame-write inst))
                            (let* ((hi (+ off w))
                                   (hits-pres?
                                    (let pchk ((ps preserves))
                                      (and (pair? ps)
                                           (or (and (eq? (caar ps) base)
                                                    (< off (caddr (car ps)))
                                                    (> hi (cadr (car ps))))
                                               (pchk (cdr ps)))))))
                              (cond
                                (hits-pres?
                                 (list #f (list 'AXIOM-FRAME-002 'write-to-preserved-region inst)))
                                (has-mod-decl?
                                 (let ((in-mod?
                                        (let mchk ((ms modifies))
                                          (and (pair? ms)
                                               (or (and (eq? (caar ms) base)
                                                        (>= off (cadr (car ms)))
                                                        (<= hi (caddr (car ms))))
                                                   (mchk (cdr ms)))))))
                                   (if in-mod?
                                       (loop (cdr xs))
                                       (list #f (list 'AXIOM-FRAME-002 'undeclared-frame-write inst)))))
                                (else
                                 (let ((in-pres-base?
                                        (let bchk ((ps preserves))
                                          (and (pair? ps)
                                               (or (eq? (caar ps) base)
                                                   (bchk (cdr ps)))))))
                                   (if in-pres-base?
                                       (loop (cdr xs))
                                       (list #f (list 'AXIOM-FRAME-002 'undeclared-frame-write inst))))))))))))))))

(define (axiom-check-lir-meets fn-name insts contract unary-facts)
  (cond
    ((or (axiom-forged-ast? insts) (%tl-contains-meets-forged-sym? insts))
     (list #f (list 'AXIOM-MEETS-003 'forged-seal fn-name)))
    ((not (axiom-valid-lir-contract? contract))
     (list #f (list 'AXIOM-MEETS-001 'invalid-contract contract)))
    (else
     (let* ((borrows (lir-contract-borrows contract))
            (modifies (lir-contract-modifies contract))
            (preserves (lir-contract-preserves contract))
            (has-mod-decl? (and (%tl-clause (cddr contract) ':modifies) #t))
            (ex-chk (%tl-check-borrow-exclusivity borrows)))
       (if (not (car ex-chk))
           ex-chk
           (let ((fdis-chk (%tl-check-frame-disjointness modifies preserves)))
             (if (not (car fdis-chk))
                 fdis-chk
                 (let ((mem-chk (%tl-check-mem-accesses insts borrows)))
                   (if (not (car mem-chk))
                       mem-chk
                       (let ((fw-chk (%tl-check-frame-writes insts modifies preserves has-mod-decl?)))
                         (if (not (car fw-chk))
                             fw-chk
                             (let ((dec-chk (%tl-check-decreases insts (lir-contract-decreases contract))))
                               (if (not (car dec-chk))
                                   dec-chk
                                   (list #t (list 'meets-ok
                                                  fn-name
                                                  (axiom-equiv-seal! *proof-seal-cap*
                                                                     '(:meets-verified)
                                                                     insts))))))))))))))))

(define (%tl-safe-bounds-check-removable? inst borrows)
  (if (not (and (pair? inst)
                (memq (car inst) '(%bounds-check %check-bounds))
                (>= (length inst) 4)))
      #f
      (let* ((base (cadr inst))
             (off (caddr inst))
             (bound-limit (cadddr inst))
             (bhit (assq base borrows)))
        (and bhit
             (integer? off)
             (>= off 0)
             (<= (+ off 8) (cadr bhit))
             (if (integer? bound-limit)
                 (<= bound-limit (cadr bhit))
                 #t)))))

(define (axiom-eliminate-proven-bounds-checks insts contract)
  (let* ((fn-name (if (axiom-valid-lir-contract? contract) (lir-contract-fn contract) 'anon))
         (mres (axiom-check-lir-meets fn-name insts contract '())))
    (if (not (car mres))
        (list 'rejected (cadr mres) insts)
        (let ((borrows (lir-contract-borrows contract)))
          (let loop ((xs insts) (acc '()) (removed 0))
            (if (null? xs)
                (let ((new-insts (reverse acc)))
                  (list 'eliminated
                        new-insts
                        removed
                        (axiom-equiv-seal! *proof-seal-cap*
                                           '(:meets-verified :bounds-checked)
                                           new-insts)))
                (if (%tl-safe-bounds-check-removable? (car xs) borrows)
                    (loop (cdr xs) acc (+ removed 1))
                    (loop (cdr xs) (cons (car xs) acc) removed))))))))

(define (axiom-install-typed-lir-meets-hook!)
  (axiom-meets-hook-register!
   'typed-lir-meets
   (lambda (fn-name orig-insts opt-insts unary-facts)
     (let ((c (axiom-lookup-lir-contract fn-name)))
       (if (not c)
           #t
           (let ((res (axiom-check-lir-meets fn-name opt-insts c unary-facts)))
             (if (car res)
                 #t
                 (cadr res))))))))

;;; -----------------------------------------------------------------------
;;; 4. Capability-to-Unary-Facts Derivation (Phase N2 / Issue #1045)
;;; -----------------------------------------------------------------------

(define (axiom-contract->unary-facts contract)
  (if (not (axiom-valid-lir-contract? contract))
      '()
      (let* ((borrows (lir-contract-borrows contract))
             (modifies (lir-contract-modifies contract))
             (preserves (lir-contract-preserves contract))
             (ex-chk (%tl-check-borrow-exclusivity borrows))
             (fdis-chk (%tl-check-frame-disjointness modifies preserves)))
        (if (or (not (car ex-chk)) (not (car fdis-chk)))
            '()
            (let* ((borrow-facts
                    (let outer ((xs borrows) (acc '()))
                      (if (null? xs)
                          (reverse acc)
                          (let* ((b1 (car xs))
                                 (r1 (car b1))
                                 (l1 (cadr b1))
                                 (m1 (caddr b1))
                                 (acc2 (let inner ((ys (cdr xs)) (cur acc))
                                         (if (null? ys)
                                             cur
                                             (let* ((b2 (car ys))
                                                    (r2 (car b2))
                                                    (l2 (cadr b2))
                                                    (m2 (caddr b2)))
                                               (if (and (not (eq? r1 r2))
                                                        (or (eq? m1 'rw) (eq? m2 'rw)))
                                                   (inner (cdr ys)
                                                          (cons (list 'disjoint-range r1 0 l1 r2 0 l2)
                                                                (cons (list 'disjoint-base r1 r2) cur)))
                                                   (inner (cdr ys) cur)))))))
                            (outer (cdr xs) acc2)))))
                   (pres-facts
                    (let ploop ((ps preserves) (acc '()))
                      (if (null? ps)
                          (reverse acc)
                          (let ((pr (car ps)))
                            (ploop (cdr ps)
                                   (cons (list 'frame-preserved (car pr) (cadr pr) (caddr pr)) acc))))))
                   (frame-disjoint-facts
                    (let mloop ((ms modifies) (acc '()))
                      (if (null? ms)
                          (reverse acc)
                          (let ((mr (car ms)))
                            (let ploop2 ((ps preserves) (cur acc))
                              (if (null? ps)
                                  (mloop (cdr ms) cur)
                                  (let ((pr (car ps)))
                                    (ploop2 (cdr ps)
                                            (cons (list 'disjoint-range
                                                        (car mr) (cadr mr) (caddr mr)
                                                        (car pr) (cadr pr) (caddr pr))
                                                  cur))))))))))
              (append borrow-facts (append pres-facts frame-disjoint-facts)))))))
