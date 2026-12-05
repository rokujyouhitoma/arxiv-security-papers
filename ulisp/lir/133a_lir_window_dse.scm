;;; =======================================================================
;;; ULisp Compiler Pass 133a: LIR Window Picopass Rules & Stack DSE
;;; Extracted from 133_lir_peephole.scm (Issue #1000)
;;; =======================================================================

(define *lir-c99-mode* (cons #f '()))
(define *lir-c99-m2r-first-iter* (cons #f '()))
(define (lir-set-c99-mode! v)
  (set-car! *lir-c99-mode* v)
  (set-car! *lir-c99-m2r-first-iter* v)
  v)

(define (lir-body-scheme-lir? insts)
  ;; New aggressive LIR optimizations apply only inside the C99 pipeline.
  (not (car *lir-c99-mode*)))

;;; =======================================================================
;;; ULisp Compiler Pass 133: LIR Peephole Optimization & Dead Code Elimination
;;; Conforms to DSN-33 Architecture Specification & Issues #595, #767
;;; Implements sliding-window local simplifications, unreachable code pruning,
;;; and distance-independent DAG Store-Reload forwarding.
;;; =======================================================================

(define (lir-peephole-reg? opnd)
  (and (symbol? opnd)
       (case opnd
         ((%rax %rcx %rdx %rbx %rsp %rbp %rsi %rdi
           %r8 %r9 %r10 %r11 %r12 %r13 %r14 %r15)
          #t)
         (else
          (let ((s (symbol->string opnd)))
            (and (> (string-length s) 1)
                 (char=? (string-ref s 0) #\%)))))))

(define (lir-unconditional-terminator? inst)
  (and (pair? inst)
       (case (car inst)
         ((%jump %direct-jump %switch %return) #t)
         (else #f))))

(define (lir-label-inst? inst)
  (and (pair? inst)
       (let ((op (car inst)))
         (or (eq? op '%label) (eq? op '%block)))))

;;; -----------------------------------------------------------------------
;;; Linear O(N) Backward-Liveness Stack Dead-Store Elimination (Issue #934)
;;; -----------------------------------------------------------------------

(define (lir-iv-insert ivs lo hi)
  (if (>= lo hi)
      ivs
      (let loop ((xs ivs) (cur-lo lo) (cur-hi hi) (acc '()))
        (cond
          ((null? xs)
           (reverse (cons (cons cur-lo cur-hi) acc)))
          ((< (cdar xs) cur-lo)
           (loop (cdr xs) cur-lo cur-hi (cons (car xs) acc)))
          ((> (caar xs) cur-hi)
           (let append-rest ((ys xs) (out (cons (cons cur-lo cur-hi) acc)))
             (if (null? ys)
                 (reverse out)
                 (append-rest (cdr ys) (cons (car ys) out)))))
          (else
           (loop (cdr xs)
                 (min cur-lo (caar xs))
                 (max cur-hi (cdar xs))
                 acc))))))

(define (lir-iv-remove ivs lo hi)
  (if (>= lo hi)
      ivs
      (let loop ((xs ivs) (acc '()))
        (if (null? xs)
            (reverse acc)
            (let ((xlo (caar xs))
                  (xhi (cdar xs)))
              (cond
                ((or (<= xhi lo) (>= xlo hi))
                 (loop (cdr xs) (cons (car xs) acc)))
                (else
                 (let* ((acc1 (if (< xlo lo) (cons (cons xlo lo) acc) acc))
                        (acc2 (if (< hi xhi) (cons (cons hi xhi) acc1) acc1)))
                   (loop (cdr xs) acc2)))))))))

(define (lir-iv-subsumed? ivs lo hi)
  (let loop ((xs ivs))
    (cond
      ((null? xs) #f)
      ((> (caar xs) lo) #f)
      ((<= (caar xs) lo)
       (if (>= (cdar xs) hi)
           #t
           (loop (cdr xs))))
      (else (loop (cdr xs))))))

(define (lir-iv-overlaps? ivs lo hi)
  (let loop ((xs ivs))
    (cond
      ((null? xs) #f)
      ((>= (caar xs) hi) #f)
      ((> (cdar xs) lo) #t)
      (else (loop (cdr xs))))))

(define (lir-iv-union ivs1 ivs2)
  (cond
    ((or (eq? ivs1 'all) (eq? ivs2 'all)) 'all)
    ((null? ivs2) ivs1)
    ((null? ivs1) ivs2)
    (else
     (let loop ((xs ivs2) (acc ivs1))
       (if (null? xs)
           acc
           (loop (cdr xs) (lir-iv-insert acc (caar xs) (cdar xs))))))))

(define (lir-collect-prologue-cs-ivs insts)
  (let skip ((xs insts))
    (if (and (pair? xs) (pair? (car xs)) (eq? (caar xs) '%loc))
        (skip (cdr xs))
        (let loop ((rem xs) (ivs '()))
          (if (and (pair? rem) (pair? (car rem))
                   (eq? (caar rem) '%store)
                   (= (length (car rem)) 4)
                   (eq? (cadar rem) '%rsp)
                   (integer? (caddar rem))
                   (< (caddar rem) 0)
                   (memq (cadddr (car rem)) '(%rbx %r12 %rbp %r13 %r14 %r15)))
              (let ((off (caddar rem)))
                (loop (cdr rem) (lir-iv-insert ivs off (+ off 8))))
              ivs)))))

(define (lir-dse-type-width ty)
  (case ty
    ((i8 u8 bool) 1)
    ((i16 u16) 2)
    ((i32 u32 f32) 4)
    (else 8)))

(define (lir-dse-tree-contains-sym? x sym)
  (cond
    ((eq? x sym) #t)
    ((pair? x) (or (lir-dse-tree-contains-sym? (car x) sym)
                   (lir-dse-tree-contains-sym? (cdr x) sym)))
    (else #f)))

(define (lir-dse-inst-escapes-rsp? inst)
  (if (not (pair? inst))
      #f
      (let ((op (car inst)))
        (cond
          ((case op
             ((%inline-asm %alloc-stack %managed-alloc-stack %capture-cc) #t)
             (else #f))
           #t)
          ((or (eq? op '%store) (eq? op '%store-byte))
           (and (>= (length inst) 4) (eq? (list-ref inst 3) '%rsp)))
          ((eq? op '%store-typed)
           (and (>= (length inst) 5) (eq? (list-ref inst 4) '%rsp)))
          ((or (eq? op '%load) (eq? op '%load-byte-zx))
           (and (>= (length inst) 4) (eq? (list-ref inst 3) '%rsp)))
          ((eq? op '%load-typed)
           (and (>= (length inst) 5) (eq? (list-ref inst 4) '%rsp)))
          ((case op
             ((%add %sub %raw-add %raw-sub) #t)
             (else #f))
           (and (>= (length inst) 3)
                (or (eq? (caddr inst) '%rsp)
                    (and (not (eq? (cadr inst) '%rsp))
                         (lir-dse-tree-contains-sym? (cdr inst) '%rsp)))))
          (else
           (lir-dse-tree-contains-sym? (cdr inst) '%rsp))))))

(define (lir-dse-inst-modifies-rsp? inst)
  (and (pair? inst) (lir-inst-defines-reg? inst '%rsp)))

(define (lir-dse-inst-indirect-read? inst)
  (and (pair? inst)
       (let ((op (car inst)))
         (or (and (or (eq? op '%load) (eq? op '%load-byte-zx))
                  (>= (length inst) 4)
                  (not (eq? (caddr inst) '%rsp)))
             (and (eq? op '%load-typed)
                  (>= (length inst) 5)
                  (not (eq? (cadddr inst) '%rsp)))
             (case op
               ((%unbox-flonum %unbox-fixnum %atomic-cas!
                 %managed-unbox %managed-write-barrier
                 %box-flonum %managed-box)
                #t)
               (else #f))))))

(define (lir-c99-safe-typed-int-slots insts escaped-ivs)
  ;; Scans C99 insts and returns list of (sb . ty) for 8-byte-aligned negative %rsp
  ;; slots below esc-top whose overlapping accesses are uniformly integer type ty
  ;; (i32/u32/i16/u16/i8/u8) at exact offset sb.
  (if (or (lir-body-scheme-lir? insts) (eq? escaped-ivs 'all))
      '()
      (let ((tbl-box (cons '() '())))
        (let ((mark!
               (lambda (sb tag)
                 (let ((e (assv sb (car tbl-box))))
                   (cond
                     ((not e) (set-car! tbl-box (cons (cons sb tag) (car tbl-box))))
                     ((eq? (cdr e) 'bad) #f)
                     ((not (eq? (cdr e) tag)) (set-cdr! e 'bad)))))))
          (for-each
           (lambda (inst)
             (if (pair? inst)
                 (let ((op (car inst)))
                   (cond
                     ((and (eq? op '%store) (>= (length inst) 4)
                           (eq? (cadr inst) '%rsp) (integer? (caddr inst)) (< (caddr inst) 0))
                      (let ((o (caddr inst)))
                        (mark! (lir-floor8 o) (if (= (modulo (- 0 o) 8) 0) 'u64 'bad))))
                     ((and (eq? op '%load) (>= (length inst) 4)
                           (eq? (caddr inst) '%rsp) (integer? (cadddr inst)) (< (cadddr inst) 0))
                      (let ((o (cadddr inst)))
                        (mark! (lir-floor8 o) (if (= (modulo (- 0 o) 8) 0) 'u64 'bad))))
                     ((and (eq? op '%store-byte) (>= (length inst) 4)
                           (eq? (cadr inst) '%rsp) (integer? (caddr inst)) (< (caddr inst) 0))
                      (mark! (lir-floor8 (caddr inst)) 'bad))
                     ((and (eq? op '%load-byte-zx) (>= (length inst) 4)
                           (eq? (caddr inst) '%rsp) (integer? (cadddr inst)) (< (cadddr inst) 0))
                      (mark! (lir-floor8 (cadddr inst)) 'bad))
                     ((and (eq? op '%store-typed) (>= (length inst) 5)
                           (eq? (caddr inst) '%rsp) (integer? (cadddr inst)) (< (cadddr inst) 0))
                      (let* ((ty (cadr inst))
                             (o (cadddr inst))
                             (sb (lir-floor8 o)))
                        (if (= (modulo (- 0 o) 8) 0)
                            (cond
                              ((memq ty '(i32 u32)) (mark! sb 'w32))
                              ((memq ty '(i16 u16)) (mark! sb 'w16))
                              ((memq ty '(i8 u8)) (mark! sb 'w8))
                              (else (mark! sb 'bad)))
                            (mark! sb 'bad))))
                     ((and (eq? op '%load-typed) (>= (length inst) 5)
                           (eq? (cadddr inst) '%rsp) (integer? (list-ref inst 4)) (< (list-ref inst 4) 0))
                      (let* ((ty (cadr inst))
                             (o (list-ref inst 4))
                             (sb (lir-floor8 o)))
                        (if (= (modulo (- 0 o) 8) 0)
                            (cond
                              ((memq ty '(i32 u32)) (mark! sb 'w32))
                              ((memq ty '(i16 u16)) (mark! sb 'w16))
                              ((memq ty '(i8 u8)) (mark! sb 'w8))
                              (else (mark! sb 'bad)))
                            (mark! sb 'bad))))
                     (else #f)))))
           insts)
        (let filter-ok ((xs (car tbl-box)) (acc '()))
          (if (null? xs)
              acc
              (let ((e (car xs)))
                (if (and (memq (cdr e) '(w32 w16 w8))
                         (not (lir-iv-overlaps? escaped-ivs (car e) (+ (car e) 8))))
                    (filter-ok (cdr xs) (cons e acc))
                    (filter-ok (cdr xs) acc)))))))))

(define (lir-dse-neg-store-range inst)
  ;; Returns (lo . hi) if inst stores strictly into negative %rsp offset (< 0) with known integer width, else #f
  (if (not (pair? inst))
      #f
      (let ((op (car inst)))
        (cond
          ((and (eq? op '%store)
                (>= (length inst) 4)
                (eq? (cadr inst) '%rsp)
                (integer? (caddr inst)))
           (let ((off (caddr inst)))
             (if (and (< off 0) (<= (+ off 8) 0) (not (eq? (cadddr inst) '%rsp)))
                 (cons off (+ off 8))
                 #f)))
          ((and (eq? op '%store-byte)
                (>= (length inst) 4)
                (eq? (cadr inst) '%rsp)
                (integer? (caddr inst)))
           (let ((off (caddr inst)))
             (if (and (< off 0) (<= (+ off 1) 0) (not (eq? (cadddr inst) '%rsp)))
                 (cons off (+ off 1))
                 #f)))
          ((and (eq? op '%store-typed)
                (>= (length inst) 5)
                (eq? (caddr inst) '%rsp)
                (integer? (cadddr inst)))
           (let* ((off (cadddr inst))
                  (w (lir-dse-type-width (cadr inst))))
             (if (and (< off 0) (<= (+ off w) 0) (not (eq? (list-ref inst 4) '%rsp)))
                 (cons off (+ off w))
                 #f)))
          (else #f)))))

(define (lir-dse-rsp-load-range inst)
  ;; Returns (lo . hi) for direct %rsp load, 'unknown if non-const %rsp load, or #f if not a %rsp load
  (if (not (pair? inst))
      #f
      (let ((op (car inst)))
        (cond
          ((and (eq? op '%load) (>= (length inst) 4) (eq? (caddr inst) '%rsp))
           (let ((off (cadddr inst)))
             (if (integer? off) (cons off (+ off 8)) 'unknown)))
          ((and (eq? op '%load-byte-zx) (>= (length inst) 4) (eq? (caddr inst) '%rsp))
           (let ((off (cadddr inst)))
             (if (integer? off) (cons off (+ off 1)) 'unknown)))
          ((and (eq? op '%load-typed) (>= (length inst) 5) (eq? (cadddr inst) '%rsp))
           (let ((off (list-ref inst 4))
                 (w (lir-dse-type-width (cadr inst))))
             (if (integer? off) (cons off (+ off w)) 'unknown)))
          (else #f)))))

(define (lir-dse-live-dead? live lo hi)
  (if (eq? (car live) 'exact)
      (not (lir-iv-overlaps? (cdr live) lo hi))
      (lir-iv-subsumed? (cdr live) lo hi)))

(define (lir-dse-live-mark-read live lo hi)
  (if (eq? (car live) 'exact)
      (cons 'exact (lir-iv-insert (cdr live) lo hi))
      (cons 'all-except (lir-iv-remove (cdr live) lo hi))))

(define (lir-dse-live-mark-written live lo hi)
  (if (eq? (car live) 'exact)
      (cons 'exact (lir-iv-remove (cdr live) lo hi))
      (cons 'all-except (lir-iv-insert (cdr live) lo hi))))

;;; -----------------------------------------------------------------------
;;; Zero-Allocation Bitset Liveness Fast-Path (Issue #998)
;;; -----------------------------------------------------------------------
;;; Slot index encoding for 8-byte aligned negative %rsp slots:
;;;   idx = (- (quotient (- 0 off) 8) 1)   (off = -8 -> idx 0, -16 -> 1, ...)
;;; Mode 1 (<= 30 slots, off in [-240, -8]): single fixnum `m`:
;;;   m >= 0 : exact live bitmask (bit idx = 1 iff slot live; 0 = empty)
;;;   m < 0  : all-except dead bitmask `dead = (- -1 m)` (bit idx = 1 iff slot known dead; -1 = all live)
;;; Mode nw >= 2 (<= nw*30 slots): vector #(tag w0 w1 ... w_{nw-1})
;;;   tag = 0: exact, tag = 1: all-except

(define *lir-dse-word-all* 1073741823)

(define *lir-dse-bit-pow2*
  (let ((v (make-vector 30 1)))
    (let loop ((i 1) (p 2))
      (if (< i 30)
          (begin
            (vector-set! v i p)
            (loop (+ i 1) (* p 2)))))
    v))

(define (lir-dse-off->idx off)
  (- (quotient (- 0 off) 8) 1))

(define (lir-bm1-dead? m idx)
  (let ((bit (vector-ref *lir-dse-bit-pow2* idx)))
    (if (>= m 0)
        (= (bitwise-and m bit) 0)
        (not (= (bitwise-and (- -1 m) bit) 0)))))

(define (lir-bm1-mark-read m idx)
  (let ((bit (vector-ref *lir-dse-bit-pow2* idx)))
    (if (>= m 0)
        (bitwise-ior m bit)
        (- -1 (bitwise-and (- -1 m) (- *lir-dse-word-all* bit))))))

(define (lir-bm1-mark-written m idx)
  (let ((bit (vector-ref *lir-dse-bit-pow2* idx)))
    (if (>= m 0)
        (bitwise-and m (- *lir-dse-word-all* bit))
        (- -1 (bitwise-ior (- -1 m) bit)))))

(define (lir-bm1-mark-range-read m lo hi)
  (let loop ((cur lo) (acc m))
    (if (>= cur hi)
        acc
        (loop (+ cur 8) (lir-bm1-mark-read acc (lir-dse-off->idx cur))))))

(define (lir-bm1-union m1 m2)
  (cond
    ((= m1 m2) m1)
    ((and (>= m1 0) (>= m2 0)) (bitwise-ior m1 m2))
    ((and (< m1 0) (< m2 0))
     (- -1 (bitwise-and (- -1 m1) (- -1 m2))))
    ((>= m1 0)
     (- -1 (bitwise-and (- *lir-dse-word-all* m1) (- -1 m2))))
    (else
     (- -1 (bitwise-and (- -1 m1) (- *lir-dse-word-all* m2))))))

(define (lir-bm1-fold-stack-opnds tree m)
  (cond
    ((not (pair? tree)) m)
    ((eq? (car tree) '%stack)
     (let ((off (and (pair? (cdr tree)) (cadr tree))))
       (if (integer? off)
           (lir-bm1-mark-read m (lir-dse-off->idx off))
           -1)))
    (else
     (lir-bm1-fold-stack-opnds (cdr tree)
                               (lir-bm1-fold-stack-opnds (car tree) m)))))

(define (lir-bm1-fold-inst-stack-opnds inst m)
  (if (lir-dse-inst-cannot-have-stack-opnd? inst)
      m
      (lir-bm1-fold-stack-opnds inst m)))

(define (lir-bmw-make-empty nw)
  (make-vector (+ nw 1) 0))

(define (lir-bmw-make-all nw)
  (let ((v (make-vector (+ nw 1) 0)))
    (vector-set! v 0 1)
    v))

(define (lir-bmw-copy v)
  (let* ((len (vector-length v))
         (nv (make-vector len 0)))
    (let loop ((i 0))
      (if (< i len)
          (begin
            (vector-set! nv i (vector-ref v i))
            (loop (+ i 1)))))
    nv))

(define (lir-bmw-copy-into! dst src)
  (let ((len (vector-length dst)))
    (let loop ((i 0))
      (if (< i len)
          (begin
            (vector-set! dst i (vector-ref src i))
            (loop (+ i 1)))))))

(define (lir-bmw-reset-empty! v)
  (let ((len (vector-length v)))
    (let loop ((i 0))
      (if (< i len)
          (begin (vector-set! v i 0) (loop (+ i 1)))))))

(define (lir-bmw-reset-all! v)
  (let ((len (vector-length v)))
    (vector-set! v 0 1)
    (let loop ((i 1))
      (if (< i len)
          (begin (vector-set! v i 0) (loop (+ i 1)))))))

(define (lir-bmw-equal? v1 v2)
  (let ((len (vector-length v1)))
    (let loop ((i 0))
      (or (>= i len)
          (and (= (vector-ref v1 i) (vector-ref v2 i))
               (loop (+ i 1)))))))

(define (lir-bmw-dead? v idx)
  (let* ((w (+ (quotient idx 30) 1))
         (b (modulo idx 30))
         (bit (vector-ref *lir-dse-bit-pow2* b))
         (word (vector-ref v w)))
    (if (= (vector-ref v 0) 0)
        (= (bitwise-and word bit) 0)
        (not (= (bitwise-and word bit) 0)))))

(define (lir-bmw-mark-read! v idx)
  (let* ((w (+ (quotient idx 30) 1))
         (b (modulo idx 30))
         (bit (vector-ref *lir-dse-bit-pow2* b))
         (word (vector-ref v w)))
    (if (= (vector-ref v 0) 0)
        (vector-set! v w (bitwise-ior word bit))
        (vector-set! v w (bitwise-and word (- *lir-dse-word-all* bit))))))

(define (lir-bmw-mark-written! v idx)
  (let* ((w (+ (quotient idx 30) 1))
         (b (modulo idx 30))
         (bit (vector-ref *lir-dse-bit-pow2* b))
         (word (vector-ref v w)))
    (if (= (vector-ref v 0) 0)
        (vector-set! v w (bitwise-and word (- *lir-dse-word-all* bit)))
        (vector-set! v w (bitwise-ior word bit)))))

(define (lir-bmw-mark-range-read! v lo hi)
  (let loop ((cur lo))
    (if (< cur hi)
        (begin
          (lir-bmw-mark-read! v (lir-dse-off->idx cur))
          (loop (+ cur 8))))))

(define (lir-bmw-union-into! dst src)
  (let ((len (vector-length dst))
        (t1 (vector-ref dst 0))
        (t2 (vector-ref src 0)))
    (cond
      ((and (= t1 0) (= t2 0))
       (let loop ((i 1))
         (if (< i len)
             (begin
               (vector-set! dst i (bitwise-ior (vector-ref dst i) (vector-ref src i)))
               (loop (+ i 1))))))
      ((and (= t1 1) (= t2 1))
       (let loop ((i 1))
         (if (< i len)
             (begin
               (vector-set! dst i (bitwise-and (vector-ref dst i) (vector-ref src i)))
               (loop (+ i 1))))))
      ((= t1 0)
       (vector-set! dst 0 1)
       (let loop ((i 1))
         (if (< i len)
             (begin
               (vector-set! dst i (bitwise-and (- *lir-dse-word-all* (vector-ref dst i)) (vector-ref src i)))
               (loop (+ i 1))))))
      (else
       (let loop ((i 1))
         (if (< i len)
             (begin
               (vector-set! dst i (bitwise-and (vector-ref dst i) (- *lir-dse-word-all* (vector-ref src i))))
               (loop (+ i 1)))))))))

(define (lir-bmw-fold-stack-opnds! tree v)
  (cond
    ((not (pair? tree)) v)
    ((eq? (car tree) '%stack)
     (let ((off (and (pair? (cdr tree)) (cadr tree))))
       (if (integer? off)
           (begin (lir-bmw-mark-read! v (lir-dse-off->idx off)) v)
           (begin (lir-bmw-reset-all! v) v))))
    (else
     (lir-bmw-fold-stack-opnds! (car tree) v)
     (lir-bmw-fold-stack-opnds! (cdr tree) v))))

(define (lir-bmw-fold-inst-stack-opnds! inst v)
  (if (lir-dse-inst-cannot-have-stack-opnd? inst)
      v
      (lir-bmw-fold-stack-opnds! inst v)))

(define (lir-dse-scan-stack-opnds-elig tree min-box)
  (cond
    ((not (pair? tree)) #t)
    ((eq? (car tree) '%stack)
     (let ((off (and (pair? (cdr tree)) (cadr tree))))
       (if (and (integer? off)
                (< off 0)
                (= (modulo (- 0 off) 8) 0)
                (>= off -3840))
           (begin
             (if (< off (car min-box)) (set-car! min-box off))
             #t)
           #f)))
    (else
     (and (lir-dse-scan-stack-opnds-elig (car tree) min-box)
          (lir-dse-scan-stack-opnds-elig (cdr tree) min-box)))))

(define (lir-dse-analyze-bitset-eligibility insts c99? escaped-ivs safe-typed-slots)
  (if (not (null? escaped-ivs))
      0
      (let ((min-box (cons 0 '())))
        (let loop ((xs insts))
          (if (null? xs)
              (let ((moff (car min-box)))
                (if (>= moff -240)
                    1
                    (let ((nslots (quotient (- 0 moff) 8)))
                      (quotient (+ nslots 29) 30))))
              (let ((inst (car xs)))
                (if (not (pair? inst))
                    (loop (cdr xs))
                    (let* ((op (car inst))
                           (st (let ((r (lir-dse-neg-store-range-with-typed inst safe-typed-slots)))
                                 (and r (not (lir-dse-tree-contains-sym? inst '%stack)) r)))
                           (ld (if st #f (lir-dse-rsp-load-range inst)))
                           (opnds-ok?
                            (or (lir-dse-inst-cannot-have-stack-opnd? inst)
                                (lir-dse-scan-stack-opnds-elig inst min-box))))
                      (cond
                        ((not opnds-ok?) 0)
                        (st
                         (let ((lo (car st)) (hi (cdr st)))
                           (if (and (< lo 0) (<= hi 0)
                                    (= (- hi lo) 8)
                                    (= (modulo (- 0 lo) 8) 0)
                                    (>= lo -3840))
                               (begin
                                 (if (< lo (car min-box)) (set-car! min-box lo))
                                 (loop (cdr xs)))
                               0)))
                        (ld
                         (if (eq? ld 'unknown)
                             0
                             (let ((lo (car ld)) (hi (cdr ld)))
                               (if (and (< lo 0) (<= hi 0)
                                        (= (modulo (- 0 lo) 8) 0)
                                        (>= lo -3840)
                                        (or (= (- hi lo) 8)
                                            (and (pair? safe-typed-slots)
                                                 (assv lo safe-typed-slots))))
                                   (begin
                                     (if (< lo (car min-box)) (set-car! min-box lo))
                                     (loop (cdr xs)))
                                   0))))
                        ((and (not c99?) (or (eq? op '%direct-call) (eq? op '%call-closure)))
                         (let ((sh (cond
                                     ((and (eq? op '%direct-call) (pair? (cdr inst)) (pair? (cddr inst)) (integer? (caddr inst)))
                                      (caddr inst))
                                     ((and (eq? op '%call-closure) (pair? (cdr inst)) (integer? (cadr inst)))
                                      (cadr inst))
                                     (else #f))))
                           (cond
                             ((not sh) (loop (cdr xs)))
                             ((and (>= sh 0) (= (modulo sh 8) 0) (<= sh 3840))
                              (let ((lo (- 0 sh)))
                                (if (< lo (car min-box)) (set-car! min-box lo))
                                (loop (cdr xs))))
                             (else 0))))
                        ((and c99? (memq op '(%direct-call %c-call %call-foreign %call-indirect)))
                         (let ((sh (and (pair? (cdr inst)) (pair? (cddr inst)) (integer? (caddr inst)) (caddr inst))))
                           (cond
                             ((not sh) (loop (cdr xs)))
                             ((and (>= sh 0) (= (modulo sh 8) 0) (<= sh 3840))
                              (let ((lo (- 0 sh)))
                                (if (< lo (car min-box)) (set-car! min-box lo))
                                (loop (cdr xs))))
                             (else 0))))
                        (else
                         (loop (cdr xs))))))))))))

(define (lir-dse-fold-stack-opnds tree live)
  ;; Records any (%stack off) operands anywhere in tree into liveness state.
  (cond
    ((not (pair? tree)) live)
    ((eq? (car tree) '%stack)
     (let ((off (and (pair? (cdr tree)) (cadr tree))))
       (if (integer? off)
           (lir-dse-live-mark-read live off (+ off 8))
           '(all-except))))
    (else
     (lir-dse-fold-stack-opnds (cdr tree)
                               (lir-dse-fold-stack-opnds (car tree) live)))))

(define (lir-dse-inst-cannot-have-stack-opnd? inst)
  (and (pair? inst)
       (case (car inst)
         ((%loc %label %load %load-byte-zx %store %store-byte
           %direct-jump %jump-cond %jump-if-zero %set-boolean
           %direct-call %call-closure %alloc)
          #t)
         (else #f))))

(define (lir-dse-fold-inst-stack-opnds inst live)
  (if (lir-dse-inst-cannot-have-stack-opnd? inst)
      live
      (lir-dse-fold-stack-opnds inst live)))

(define (lir-dse-collect-leaf-reads insts)
  ;; Scans all direct %rsp reads & (%stack off) reads in a function -> (unknown? . ivs)
  (let loop ((xs insts) (unk #f) (ivs '()))
    (if (or unk (null? xs))
        (cons unk ivs)
        (let* ((inst (car xs))
               (ld (lir-dse-rsp-load-range inst))
               (live0 (cons 'exact ivs))
               (live1 (lir-dse-fold-inst-stack-opnds inst live0)))
          (cond
            ((eq? ld 'unknown)
             (loop (cdr xs) #t '()))
            ((eq? (car live1) 'all-except)
             (loop (cdr xs) #t '()))
            (ld
             (loop (cdr xs) #f (lir-iv-insert (cdr live1) (car ld) (cdr ld))))
            (else
             (loop (cdr xs) #f (cdr live1))))))))

(define (%lir-make-filled-vector n init)
  (let ((v (make-vector n)))
    (let loop ((i 0))
      (if (< i n)
          (begin
            (vector-set! v i init)
            (loop (+ i 1)))
          v))))

(define (lir-has-nested-blocks? insts)
  (let loop ((xs insts))
    (if (null? xs)
        #f
        (let ((inst (car xs)))
          (if (and (pair? inst)
                   (eq? (car inst) '%block)
                   (pair? (cdr inst))
                   (pair? (cddr inst))
                   (pair? (cdddr inst)))
              #t
              (loop (cdr xs)))))))

(define (lir-peephole-stack-op-subst-safe? inst)
  (and (pair? inst)
       (case (car inst)
         ((%cmp %raw-cmp %bit-and %bit-or %bit-xor
           %add %raw-add %sub %raw-sub %imul %raw-mul
           %mov %add-overflow %sub-overflow %mul-overflow)
          #t)
         (else #f))))

(define (lir-peephole-replace-stack-in-opnd opnd off reg)
  (if (and (pair? opnd)
           (eq? (car opnd) '%stack)
           (pair? (cdr opnd))
           (null? (cddr opnd))
           (eqv? (cadr opnd) off))
      reg
      opnd))

(define (lir-peephole-subst-stack-read inst off reg)
  (let ((op (car inst)))
    (case op
      ((%cmp %raw-cmp)
       (if (= (length inst) 3)
           (let ((a1 (lir-peephole-replace-stack-in-opnd (cadr inst) off reg))
                 (a2 (lir-peephole-replace-stack-in-opnd (caddr inst) off reg)))
             (if (and (eq? a1 (cadr inst)) (eq? a2 (caddr inst)))
                 inst
                 (list op a1 a2)))
           inst))
      ((%bit-and %bit-or %bit-xor %add %raw-add %sub %raw-sub %imul %raw-mul %mov)
       (if (and (= (length inst) 3) (lir-peephole-reg? (cadr inst)))
           (let ((a2 (lir-peephole-replace-stack-in-opnd (caddr inst) off reg)))
             (if (eq? a2 (caddr inst))
                 inst
                 (list op (cadr inst) a2)))
           inst))
      ((%add-overflow %sub-overflow %mul-overflow)
       (if (= (length inst) 5)
           (let* ((d (cadr inst))
                  (f (caddr inst))
                  (s1 (cadddr inst))
                  (s2 (list-ref inst 4))
                  (ns1 (lir-peephole-replace-stack-in-opnd s1 off reg))
                  (ns2 (lir-peephole-replace-stack-in-opnd s2 off reg)))
             (if (and (eq? ns1 s1) (eq? ns2 s2))
                 inst
                 (list op d f ns1 ns2)))
           inst))
      (else inst))))

(define (lir-dse-linear-eliminate-dead-stack-stores insts)
  (let* ((has-escape?
          (let loop ((xs insts))
            (and (pair? xs)
                 (or (lir-dse-inst-escapes-rsp? (car xs))
                     (loop (cdr xs))))))
         (has-barrier?
          (let loop ((xs insts))
            (and (pair? xs)
                 (or (lir-inst-memory-barrier? (car xs))
                     (lir-dse-inst-modifies-rsp? (car xs))
                     (loop (cdr xs))))))
         (leaf-info (if (and (not has-escape?) (not has-barrier?))
                        (lir-dse-collect-leaf-reads insts)
                        (cons #t '())))
         (leaf-exact-reads? (not (car leaf-info)))
         (leaf-read-ivs (cdr leaf-info)))
    (let loop ((xs (reverse insts))
               (live '(all-except))
               (acc '())
               (changed? #f))
      (if (null? xs)
          (if changed? acc insts)
          (let* ((inst (car xs))
                 (st (let ((r (lir-dse-neg-store-range inst)))
                       (and r (not (lir-dse-tree-contains-sym? inst '%stack)) r))))
            (if st
                (let* ((lo (car st))
                       (hi (cdr st))
                       (dead? (or (and leaf-exact-reads?
                                       (not (lir-iv-overlaps? leaf-read-ivs lo hi)))
                                  (lir-dse-live-dead? live lo hi))))
                  (if dead?
                      (loop (cdr xs) live acc #t)
                      (loop (cdr xs) (lir-dse-live-mark-written live lo hi) (cons inst acc) changed?)))
                (let ((next-live
                       (cond
                         ((and (pair? inst) (eq? (car inst) '%return))
                          (lir-dse-fold-stack-opnds (cdr inst) '(exact)))
                         ((or (not (pair? inst))
                              (lir-inst-memory-barrier? inst)
                              (and (lir-inst-terminates-block? inst)
                                   (not (lir-label-inst? inst)))
                              (lir-dse-inst-modifies-rsp? inst))
                          '(all-except))
                         ((lir-dse-rsp-load-range inst)
                          => (lambda (ld)
                               (if (eq? ld 'unknown)
                                   '(all-except)
                                   (lir-dse-fold-inst-stack-opnds
                                    inst
                                    (lir-dse-live-mark-read live (car ld) (cdr ld))))))
                         ((and has-escape? (lir-dse-inst-indirect-read? inst))
                          '(all-except))
                         (else
                          (lir-dse-fold-inst-stack-opnds inst live)))))
                  (loop (cdr xs) next-live (cons inst acc) changed?))))))))

(define (lir-peephole-inst-returns-twice? inst)
  (and (pair? inst)
       (cond
         ((eq? (car inst) '%direct-call)
          (and (pair? (cdr inst))
               (memq (cadr inst) '(__ulisp_setjmp setjmp _setjmp sigsetjmp))
               #t))
         ((eq? (car inst) '%c-call)
          (let ((fn (and (pair? (cdr inst)) (cadr inst))))
            (cond
              ((symbol? fn) (and (memq fn '(__ulisp_setjmp setjmp _setjmp sigsetjmp)) #t))
              ((string? fn) (or (string=? fn "__ulisp_setjmp")
                                (string=? fn "setjmp")
                                (string=? fn "_setjmp")
                                (string=? fn "sigsetjmp")))
              (else #f))))
         (else #f))))

(define (lir-peephole-rsp-lea-offset inst next-inst)
  ;; Matches (%mov r %rsp) followed by (%add/%raw-add r k) with integer k; returns k or #f.
  (and (pair? inst) (eq? (car inst) '%mov) (= (length inst) 3)
       (lir-peephole-reg? (cadr inst))
       (not (eq? (cadr inst) '%rsp))
       (eq? (caddr inst) '%rsp)
       (pair? next-inst) (memq (car next-inst) '(%add %raw-add)) (= (length next-inst) 3)
       (eq? (cadr next-inst) (cadr inst))
       (integer? (caddr next-inst))
       (caddr next-inst)))

(define (lir-collect-escaped-stack-ivs insts)
  ;; Returns 'all if Scheme LIR escapes %rsp, returns-twice call, rsp modification,
  ;; non-const rsp load/store, or unanalyzable %rsp reference exists; otherwise returns
  ;; sorted interval list (with [floor8(min_neg_lea), 0) covering all negative address-taken frame regions).
  (let ((c99? (not (lir-body-scheme-lir? insts))))
    (let loop ((xs insts) (neg-min #f) (ivs '()))
      (if (null? xs)
          (if neg-min (lir-iv-insert ivs neg-min 0) ivs)
          (let ((inst (car xs))
                (nxt (and (pair? (cdr xs)) (cadr xs))))
            (cond
              ((lir-peephole-inst-returns-twice? inst) 'all)
              ((lir-dse-inst-modifies-rsp? inst) 'all)
              ((not (lir-dse-inst-escapes-rsp? inst))
               ;; Verify any direct %rsp load/store uses an integer offset
               (let ((op (and (pair? inst) (car inst))))
                 (cond
                   ((and (memq op '(%store %store-byte)) (>= (length inst) 4)
                         (eq? (cadr inst) '%rsp) (not (integer? (caddr inst))))
                    'all)
                   ((and (eq? op '%store-typed) (>= (length inst) 5)
                         (eq? (caddr inst) '%rsp) (not (integer? (cadddr inst))))
                    'all)
                   ((and (memq op '(%load %load-byte-zx)) (>= (length inst) 4)
                         (eq? (caddr inst) '%rsp) (not (integer? (cadddr inst))))
                    'all)
                   ((and (eq? op '%load-typed) (>= (length inst) 5)
                         (eq? (cadddr inst) '%rsp) (not (integer? (list-ref inst 4))))
                    'all)
                   (else (loop (cdr xs) neg-min ivs)))))
              ((and c99? (lir-peephole-rsp-lea-offset inst nxt))
               => (lambda (k)
                    (if (< k 0)
                        (let ((fk (lir-floor8 k)))
                          (loop (cddr xs) (if neg-min (min neg-min fk) fk) ivs))
                        (loop (cddr xs) neg-min (lir-iv-insert ivs (lir-floor8 k) (+ k 65536))))))
              (else 'all)))))))

(define (lir-dse-cfg-hard-barrier-mode? inst c99?)
  (and (pair? inst)
       (or (lir-dse-inst-modifies-rsp? inst)
           (and c99? (lir-peephole-inst-returns-twice? inst))
           (case (car inst)
             ((%push %pop %memory-fence %capture-cc %store-values-buf
               %push-handler %pop-handler %dispatch-consumer %syscall
               %safepoint-poll %managed-safepoint-poll)
              #t)
             ((%c-call %call-foreign %call-indirect)
              (not c99?))
             (else #f))
           (and (eq? (car inst) '%inline-asm)
                (lir-inline-asm-memory-barrier? inst)))))

(define (lir-dse-cfg-hard-barrier? inst)
  (lir-dse-cfg-hard-barrier-mode? inst #f))

(define (lir-dse-call-read-ivs inst prev-nonloc)
  ;; Returns 'all-except or a list of (lo . hi) negative %rsp intervals read by call inst.
  (let ((op (car inst)))
    (cond
      ((eq? op '%direct-call)
       (let* ((lbl (if (pair? (cdr inst)) (cadr inst) #f))
              (frame-shift (if (and (pair? (cdr inst)) (pair? (cddr inst)) (integer? (caddr inst)))
                               (caddr inst)
                               #f))
              (lbl-str (cond ((symbol? lbl) (symbol->raw-name lbl))
                             ((string? lbl) lbl)
                             (else ""))))
         (cond
           ((not frame-shift) 'all-except)
           ((or (unboxed-fn? lbl)
                (and (string? lbl) (unboxed-fn? (string->symbol lbl))))
            '())
           ((string-starts-with? lbl-str "__ulisp_slow_")
            (if (> frame-shift 0)
                (let ((len (string-length lbl-str)))
                  (cond
                    ((and (>= len 4)
                          (string=? (substring lbl-str (- len 4) len) "_a16")
                          (>= frame-shift 16))
                     (list (cons (+ (- 0 frame-shift) 8) (+ (- 0 frame-shift) 16))))
                    ((and (>= len 3)
                          (string=? (substring lbl-str (- len 3) len) "_a8"))
                     (list (cons (- 0 frame-shift) (+ (- 0 frame-shift) 8))))
                    (else
                     (list (cons (- 0 frame-shift) (+ (- 0 frame-shift) (if (< frame-shift 16) frame-shift 16)))))))
                '()))
           ((and (pair? prev-nonloc)
                 (eq? (car prev-nonloc) '%mov)
                 (pair? (cdr prev-nonloc))
                 (eq? (cadr prev-nonloc) '%rax)
                 (pair? (cddr prev-nonloc))
                 (integer? (caddr prev-nonloc))
                 (>= (caddr prev-nonloc) 0)
                 (= (modulo (caddr prev-nonloc) 4) 0))
            (let ((argc (quotient (caddr prev-nonloc) 4)))
              (if (<= argc 6)
                  '()
                  (let* ((stack-bytes (* 8 (- argc 6)))
                         (lo (- 0 frame-shift))
                         (hi (+ lo stack-bytes)))
                    (if (> hi 0)
                        (if (< lo 0) (list (cons lo 0)) '())
                        (list (cons lo hi)))))))
           (else
            ;; Unknown/unit-test %direct-call without mov rax arg count
            (if (> frame-shift 0)
                (let* ((lo (- 0 frame-shift))
                       (hi (+ lo (if (< frame-shift 64) frame-shift 64))))
                  (list (cons lo hi)))
                '())))))
      ((eq? op '%call-closure)
       (let ((frame-shift (if (and (pair? (cdr inst)) (integer? (cadr inst))) (cadr inst) #f)))
         (cond
           ((not frame-shift) 'all-except)
           ((and (pair? prev-nonloc)
                 (eq? (car prev-nonloc) '%mov)
                 (pair? (cdr prev-nonloc))
                 (eq? (cadr prev-nonloc) '%rax)
                 (pair? (cddr prev-nonloc))
                 (integer? (caddr prev-nonloc))
                 (>= (caddr prev-nonloc) 0)
                 (= (modulo (caddr prev-nonloc) 4) 0))
            (let ((argc (quotient (caddr prev-nonloc) 4)))
              (if (<= argc 6)
                  '()
                  (let* ((stack-bytes (* 8 (- argc 6)))
                         (lo (- 0 frame-shift))
                         (hi (+ lo stack-bytes)))
                    (if (> hi 0)
                        (if (< lo 0) (list (cons lo 0)) '())
                        (list (cons lo hi)))))))
           (else
            (if (> frame-shift 0)
                (let* ((lo (- 0 frame-shift))
                       (hi (+ lo (if (< frame-shift 64) frame-shift 64))))
                  (list (cons lo hi)))
                '())))))
      (else #f))))

(define (lir-dse-live-union l1 l2)
  (cond
    ((eq? l1 l2) l1)
    ((or (eq? (car l1) 'all-except) (eq? (car l2) 'all-except))
     (if (and (eq? (car l1) 'all-except) (eq? (car l2) 'all-except))
         (if (equal? (cdr l1) (cdr l2)) l1 '(all-except))
         '(all-except)))
    ((null? (cdr l1)) l2)
    ((null? (cdr l2)) l1)
    ((equal? l1 l2) l1)
    (else
     (let loop ((xs (cdr l2)) (acc (cdr l1)))
       (if (null? xs)
           (cons 'exact acc)
           (loop (cdr xs) (lir-iv-insert acc (caar xs) (cdar xs))))))))

(define (lir-dse-split-blocks insts)
  ;; Splits flat insts into a list of basic blocks, each block is a list of instructions.
  (let loop ((xs insts) (cur '()) (prev-term? #f) (blks '()))
    (if (null? xs)
        (let ((final-blks (if (null? cur) blks (cons (reverse cur) blks))))
          (reverse final-blks))
        (let ((inst (car xs)))
          (cond
            ((and (pair? cur) (or prev-term? (lir-label-inst? inst)))
             (let ((term? (and (pair? inst)
                               (not (lir-label-inst? inst))
                               (lir-inst-terminates-block? inst))))
               (loop (cdr xs) (list inst) term? (cons (reverse cur) blks))))
            (else
             (let ((term? (and (pair? inst)
                               (not (lir-label-inst? inst))
                               (lir-inst-terminates-block? inst))))
               (loop (cdr xs) (cons inst cur) term? blks))))))))

(define (lir-extract-switch-cases inst)
  (cond
    ((not (and (pair? inst) (pair? (cdr inst)) (pair? (cddr inst)) (pair? (cdddr inst))))
     '())
    ((and (= (length inst) 5) (list? (car (cddddr inst))))
     (car (cddddr inst)))
    ((and (= (length inst) 4) (list? (cadddr inst))
          (or (null? (cadddr inst))
              (not (pair? (car (cadddr inst))))
              (not (integer? (caar (cadddr inst))))))
     (cadddr inst))
    ((list? (cadddr inst))
     (cadddr inst))
    (else
     (cdddr inst))))

(define (lir-extract-switch-case-label c)
  (if (pair? c)
      (if (pair? (cdr c)) (cadr c) (cdr c))
      #f))

(define (lir-dse-block-succs insts b num-blks lbl-map)
  (if (null? insts)
      (if (< (+ b 1) num-blks) (list (+ b 1)) '())
      (let loop ((xs insts))
        (if (pair? (cdr xs))
            (loop (cdr xs))
            (let ((last (car xs)))
              (if (not (pair? last))
                  (if (< (+ b 1) num-blks) (list (+ b 1)) '())
                  (let ((op (car last)))
                    (cond
                      ((or (eq? op '%return) (eq? op '%ret) (eq? op '%raise))
                       '())
                      ((eq? op '%jump)
                       (let* ((lbl (and (pair? (cdr last)) (cadr last)))
                              (hit (and lbl (assq lbl lbl-map))))
                         (if hit (list (cdr hit)) '())))
                      ((eq? op '%direct-jump)
                       (let* ((lbl (and (pair? (cdr last)) (cadr last)))
                              (hit (and lbl (assq lbl lbl-map))))
                         (if hit (list (cdr hit)) '())))
                      ((or (eq? op '%jump-cond) (eq? op '%jump-if-false))
                       (let* ((lbl (and (pair? (cdr last)) (pair? (cddr last)) (caddr last)))
                              (hit (and lbl (assq lbl lbl-map)))
                              (ft (if (< (+ b 1) num-blks) (list (+ b 1)) '())))
                         (if hit
                             (if (memv (cdr hit) ft) ft (cons (cdr hit) ft))
                             ft)))
                      ((eq? op '%jump-if)
                       (let* ((then-lbl (and (pair? (cdr last)) (pair? (cddr last)) (caddr last)))
                              (else-lbl (cond ((= (length last) 4) (cadddr last))
                                              ((pair? (cddddr last)) (car (cddddr last)))
                                              (else #f)))
                              (thit (and then-lbl (assq then-lbl lbl-map)))
                              (ehit (and else-lbl (assq else-lbl lbl-map)))
                              (s0 (if (and (not ehit) (< (+ b 1) num-blks)) (list (+ b 1)) '()))
                              (s1 (if (and thit (not (memv (cdr thit) s0))) (cons (cdr thit) s0) s0)))
                         (if (and ehit (not (memv (cdr ehit) s1)))
                             (cons (cdr ehit) s1)
                             s1)))
                      ((eq? op '%jump-if-zero)
                       (let* ((lbl (and (pair? (cdr last)) (cadr last)))
                              (hit (and lbl (assq lbl lbl-map)))
                              (ft (if (< (+ b 1) num-blks) (list (+ b 1)) '())))
                         (if hit
                             (if (memv (cdr hit) ft) ft (cons (cdr hit) ft))
                             ft)))
                      ((eq? op '%switch)
                       (if (and (pair? (cdr last)) (pair? (cddr last)))
                           (let* ((def-lbl (caddr last))
                                  (dhit (assq def-lbl lbl-map))
                                  (targets0 (if dhit (list (cdr dhit)) '())))
                             (let cloop ((cs (lir-extract-switch-cases last)) (targets targets0))
                               (if (not (pair? cs))
                                   targets
                                   (let* ((clbl (lir-extract-switch-case-label (car cs)))
                                          (chit (and clbl (assq clbl lbl-map)))
                                          (targets1 (if (and chit (not (memv (cdr chit) targets)))
                                                        (cons (cdr chit) targets)
                                                        targets)))
                                     (cloop (cdr cs) targets1)))))
                           '()))
                      (else
                       (if (< (+ b 1) num-blks) (list (+ b 1)) '()))))))))))

(define (lir-dse-build-prev-nonloc-list blk)
  ;; Returns list aligned with blk where each element is the previous non-%loc inst or #f
  (let loop ((xs blk) (prev #f) (acc '()))
    (if (null? xs)
        (reverse acc)
        (let ((inst (car xs)))
          (loop (cdr xs)
                (if (and (pair? inst) (eq? (car inst) '%loc)) prev inst)
                (cons prev acc))))))

(define (lir-dse-c99-call-arg-reads inst written-ivs)
  ;; Given a C99 call inst and sorted intervals written in the current basic block before it,
  ;; returns 'all-except or interval list of outgoing stack arg slots in [-shift, ...).
  (let* ((op (car inst))
         (shift (cond
                  ((memq op '(%direct-call %c-call %call-foreign %call-indirect))
                   (and (pair? (cdr inst)) (pair? (cddr inst)) (integer? (caddr inst)) (caddr inst)))
                  (else #f))))
    (cond
      ((lir-peephole-inst-returns-twice? inst) 'all-except)
      ((not shift) 'all-except)
      ((<= shift 0) '())
      (else
       (let ((lo (- 0 shift)))
         ;; Collect contiguous outgoing stack argument region starting at (- 0 shift).
         ;; In SysV AMD64 C ABI (c99_lower_abi.scm), stack arguments always begin at [rsp + (- 0 shift)].
         (let loop ((cur-lo lo) (acc '()))
           (let ((has-word? (lir-iv-overlaps? written-ivs cur-lo (+ cur-lo 8))))
             (if has-word?
                 (loop (+ cur-lo 8) (lir-iv-insert acc cur-lo (+ cur-lo 8)))
                 acc))))))))

(define (lir-dse-build-call-arg-reads-list blk)
  ;; Forward pass over blk returning list aligned with blk: each entry is
  ;; '() or 'all-except or ((lo . hi) ...) for C99 calls, #f otherwise.
  (let loop ((xs blk) (written '()) (acc '()))
    (if (null? xs)
        (reverse acc)
        (let ((inst (car xs)))
          (cond
            ((not (pair? inst))
             (loop (cdr xs) '() (cons #f acc)))
            ((lir-dse-neg-store-range inst)
             => (lambda (st)
                  (loop (cdr xs)
                        (lir-iv-insert written (car st) (cdr st))
                        (cons #f acc))))
            ((let ((ld (lir-dse-rsp-load-range inst)))
               (and (pair? ld) ld))
             => (lambda (ld)
                  (loop (cdr xs)
                        (lir-iv-remove written (car ld) (cdr ld))
                        (cons #f acc))))
            ((memq (car inst) '(%direct-call %c-call %call-foreign %call-indirect))
             (let ((reads (lir-dse-c99-call-arg-reads inst written)))
               (loop (cdr xs) '() (cons reads acc))))
            ((or (lir-label-inst? inst)
                 (lir-inst-terminates-block? inst)
                 (lir-dse-cfg-hard-barrier-mode? inst #t))
             (loop (cdr xs) '() (cons #f acc)))
            (else
             (loop (cdr xs) written (cons #f acc))))))))

(define (lir-dse-mark-ivs-read live ivs)
  (cond
    ((eq? ivs 'all) '(all-except))
    ((eq? ivs 'all-except) '(all-except))
    (else
     (let loop ((rs ivs) (cur live))
       (if (null? rs)
           cur
           (loop (cdr rs) (lir-dse-live-mark-read cur (caar rs) (cdar rs))))))))

(define (lir-dse-step-live-with-ctx-full inst prev-nonloc call-reads escaped-ivs c99? safe-typed-slots live)
  (let ((st (let ((r (lir-dse-neg-store-range-with-typed inst safe-typed-slots)))
              (and r (not (lir-dse-tree-contains-sym? inst '%stack)) r))))
    (cond
      (st
       (lir-dse-live-mark-written live (car st) (cdr st)))
      ((and (pair? inst) (eq? (car inst) '%return))
       (lir-dse-fold-stack-opnds (cdr inst) '(exact)))
      ((not (pair? inst))
       '(all-except))
      ((lir-dse-cfg-hard-barrier-mode? inst c99?)
       '(all-except))
      ((and c99?
            (memq (car inst) '(%direct-call %c-call %call-foreign %call-indirect)))
       (cond
         ((or (eq? call-reads 'all-except) (eq? escaped-ivs 'all))
          '(all-except))
         (else
          (let* ((l1 (if (pair? call-reads) (lir-dse-mark-ivs-read live call-reads) live))
                 (l2 (if (pair? escaped-ivs) (lir-dse-mark-ivs-read l1 escaped-ivs) l1)))
            (lir-dse-fold-inst-stack-opnds inst l2)))))
      ((and (not c99?)
            (or (eq? (car inst) '%direct-call) (eq? (car inst) '%call-closure)))
       (let ((creads (lir-dse-call-read-ivs inst prev-nonloc)))
         (if (or (eq? creads 'all-except) (eq? escaped-ivs 'all))
             '(all-except)
             (let* ((l1 (lir-dse-mark-ivs-read live creads))
                    (l2 (if (pair? escaped-ivs) (lir-dse-mark-ivs-read l1 escaped-ivs) l1)))
               (lir-dse-fold-inst-stack-opnds inst l2)))))
      ((lir-dse-rsp-load-range inst)
       => (lambda (ld)
            (if (eq? ld 'unknown)
                '(all-except)
                (lir-dse-fold-inst-stack-opnds
                 inst
                 (lir-dse-live-mark-read live (car ld) (cdr ld))))))
      ((and (lir-dse-inst-indirect-read? inst)
            (or (eq? escaped-ivs 'all) (pair? escaped-ivs)))
       (if (eq? escaped-ivs 'all)
           '(all-except)
           (lir-dse-fold-inst-stack-opnds inst (lir-dse-mark-ivs-read live escaped-ivs))))
      (else
       (lir-dse-fold-inst-stack-opnds inst live)))))

(define (lir-dse-step-live-with-ctx inst prev-nonloc call-reads escaped-ivs c99? live)
  (lir-dse-step-live-with-ctx-full inst prev-nonloc call-reads escaped-ivs c99? '() live))

(define (lir-dse-step-live inst prev-nonloc live)
  (lir-dse-step-live-with-ctx inst prev-nonloc #f '() #f live))

(define (lir-sp-label-hash lbl)
  (cond
    ((symbol? lbl) (modulo (symbol->hash-idx lbl) 1024))
    ((string? lbl) (modulo (symbol-hash-str lbl) 1024))
    (else 0)))

(define (lir-dse-any-live-empty? live)
  (cond
    ((integer? live) (= live 0))
    ((vector? live)
     (and (= (vector-ref live 0) 0)
          (let ((len (vector-length live)))
            (let loop ((i 1))
              (or (>= i len)
                  (and (= (vector-ref live i) 0)
                       (loop (+ i 1))))))))
    (else (and (eq? (car live) 'exact) (null? (cdr live))))))

(define (lir-dse-any-live-dead? live slot-off)
  (cond
    ((integer? live) (lir-bm1-dead? live (lir-dse-off->idx slot-off)))
    ((vector? live) (lir-bmw-dead? live (lir-dse-off->idx slot-off)))
    (else (lir-dse-live-dead? live slot-off (+ slot-off 8)))))

(define (lir-dse-scheme-call-read-bm1 inst prev-nonloc m)
  (let ((op (car inst)))
    (cond
      ((eq? op '%direct-call)
       (let* ((lbl (if (pair? (cdr inst)) (cadr inst) #f))
              (frame-shift (if (and (pair? (cdr inst)) (pair? (cddr inst)) (integer? (caddr inst)))
                               (caddr inst)
                               #f))
              (lbl-str (cond ((symbol? lbl) (symbol->raw-name lbl))
                             ((string? lbl) lbl)
                             (else ""))))
         (cond
           ((not frame-shift) -1)
           ((or (unboxed-fn? lbl)
                (and (string? lbl) (unboxed-fn? (string->symbol lbl))))
            m)
           ((string-starts-with? lbl-str "__ulisp_slow_")
            (if (> frame-shift 0)
                (let ((len (string-length lbl-str)))
                  (cond
                    ((and (>= len 4)
                          (string=? (substring lbl-str (- len 4) len) "_a16")
                          (>= frame-shift 16))
                     (lir-bm1-mark-range-read m (+ (- 0 frame-shift) 8) (+ (- 0 frame-shift) 16)))
                    ((and (>= len 3)
                          (string=? (substring lbl-str (- len 3) len) "_a8"))
                     (lir-bm1-mark-range-read m (- 0 frame-shift) (+ (- 0 frame-shift) 8)))
                    (else
                     (lir-bm1-mark-range-read m (- 0 frame-shift) (+ (- 0 frame-shift) (if (< frame-shift 16) frame-shift 16))))))
                m))
           ((and (pair? prev-nonloc)
                 (eq? (car prev-nonloc) '%mov)
                 (pair? (cdr prev-nonloc))
                 (eq? (cadr prev-nonloc) '%rax)
                 (pair? (cddr prev-nonloc))
                 (integer? (caddr prev-nonloc))
                 (>= (caddr prev-nonloc) 0)
                 (= (modulo (caddr prev-nonloc) 4) 0))
            (let ((argc (quotient (caddr prev-nonloc) 4)))
              (if (<= argc 6)
                  m
                  (let* ((stack-bytes (* 8 (- argc 6)))
                         (lo (- 0 frame-shift))
                         (hi (+ lo stack-bytes)))
                    (if (> hi 0)
                        (if (< lo 0) (lir-bm1-mark-range-read m lo 0) m)
                        (lir-bm1-mark-range-read m lo hi))))))
           (else
            (if (> frame-shift 0)
                (let* ((lo (- 0 frame-shift))
                       (hi (+ lo (if (< frame-shift 64) frame-shift 64))))
                  (lir-bm1-mark-range-read m lo hi))
                m)))))
      ((eq? op '%call-closure)
       (let ((frame-shift (if (and (pair? (cdr inst)) (integer? (cadr inst))) (cadr inst) #f)))
         (cond
           ((not frame-shift) -1)
           ((and (pair? prev-nonloc)
                 (eq? (car prev-nonloc) '%mov)
                 (pair? (cdr prev-nonloc))
                 (eq? (cadr prev-nonloc) '%rax)
                 (pair? (cddr prev-nonloc))
                 (integer? (caddr prev-nonloc))
                 (>= (caddr prev-nonloc) 0)
                 (= (modulo (caddr prev-nonloc) 4) 0))
            (let ((argc (quotient (caddr prev-nonloc) 4)))
              (if (<= argc 6)
                  m
                  (let* ((stack-bytes (* 8 (- argc 6)))
                         (lo (- 0 frame-shift))
                         (hi (+ lo stack-bytes)))
                    (if (> hi 0)
                        (if (< lo 0) (lir-bm1-mark-range-read m lo 0) m)
                        (lir-bm1-mark-range-read m lo hi))))))
           (else
            (if (> frame-shift 0)
                (let* ((lo (- 0 frame-shift))
                       (hi (+ lo (if (< frame-shift 64) frame-shift 64))))
                  (lir-bm1-mark-range-read m lo hi))
                m)))))
      (else m))))

(define (lir-dse-scheme-call-read-bmw! inst prev-nonloc v)
  (let ((op (car inst)))
    (cond
      ((eq? op '%direct-call)
       (let* ((lbl (if (pair? (cdr inst)) (cadr inst) #f))
              (frame-shift (if (and (pair? (cdr inst)) (pair? (cddr inst)) (integer? (caddr inst)))
                               (caddr inst)
                               #f))
              (lbl-str (cond ((symbol? lbl) (symbol->raw-name lbl))
                             ((string? lbl) lbl)
                             (else ""))))
         (cond
           ((not frame-shift) (lir-bmw-reset-all! v))
           ((or (unboxed-fn? lbl)
                (and (string? lbl) (unboxed-fn? (string->symbol lbl))))
            #f)
           ((string-starts-with? lbl-str "__ulisp_slow_")
            (if (> frame-shift 0)
                (let ((len (string-length lbl-str)))
                  (cond
                    ((and (>= len 4)
                          (string=? (substring lbl-str (- len 4) len) "_a16")
                          (>= frame-shift 16))
                     (lir-bmw-mark-range-read! v (+ (- 0 frame-shift) 8) (+ (- 0 frame-shift) 16)))
                    ((and (>= len 3)
                          (string=? (substring lbl-str (- len 3) len) "_a8"))
                     (lir-bmw-mark-range-read! v (- 0 frame-shift) (+ (- 0 frame-shift) 8)))
                    (else
                     (lir-bmw-mark-range-read! v (- 0 frame-shift) (+ (- 0 frame-shift) (if (< frame-shift 16) frame-shift 16))))))))
           ((and (pair? prev-nonloc)
                 (eq? (car prev-nonloc) '%mov)
                 (pair? (cdr prev-nonloc))
                 (eq? (cadr prev-nonloc) '%rax)
                 (pair? (cddr prev-nonloc))
                 (integer? (caddr prev-nonloc))
                 (>= (caddr prev-nonloc) 0)
                 (= (modulo (caddr prev-nonloc) 4) 0))
            (let ((argc (quotient (caddr prev-nonloc) 4)))
              (if (> argc 6)
                  (let* ((stack-bytes (* 8 (- argc 6)))
                         (lo (- 0 frame-shift))
                         (hi (+ lo stack-bytes)))
                    (if (> hi 0)
                        (if (< lo 0) (lir-bmw-mark-range-read! v lo 0))
                        (lir-bmw-mark-range-read! v lo hi))))))
           (else
            (if (> frame-shift 0)
                (let* ((lo (- 0 frame-shift))
                       (hi (+ lo (if (< frame-shift 64) frame-shift 64))))
                  (lir-bmw-mark-range-read! v lo hi)))))))
      ((eq? op '%call-closure)
       (let ((frame-shift (if (and (pair? (cdr inst)) (integer? (cadr inst))) (cadr inst) #f)))
         (cond
           ((not frame-shift) (lir-bmw-reset-all! v))
           ((and (pair? prev-nonloc)
                 (eq? (car prev-nonloc) '%mov)
                 (pair? (cdr prev-nonloc))
                 (eq? (cadr prev-nonloc) '%rax)
                 (pair? (cddr prev-nonloc))
                 (integer? (caddr prev-nonloc))
                 (>= (caddr prev-nonloc) 0)
                 (= (modulo (caddr prev-nonloc) 4) 0))
            (let ((argc (quotient (caddr prev-nonloc) 4)))
              (if (> argc 6)
                  (let* ((stack-bytes (* 8 (- argc 6)))
                         (lo (- 0 frame-shift))
                         (hi (+ lo stack-bytes)))
                    (if (> hi 0)
                        (if (< lo 0) (lir-bmw-mark-range-read! v lo 0))
                        (lir-bmw-mark-range-read! v lo hi))))))
           (else
            (if (> frame-shift 0)
                (let* ((lo (- 0 frame-shift))
                       (hi (+ lo (if (< frame-shift 64) frame-shift 64))))
                  (lir-bmw-mark-range-read! v lo hi))))))))))

(define (lir-bm1-step-live inst prev-nonloc call-reads c99? safe-typed-slots m)
  (let ((st (let ((r (lir-dse-neg-store-range-with-typed inst safe-typed-slots)))
              (and r (not (lir-dse-tree-contains-sym? inst '%stack)) r))))
    (cond
      (st
       (lir-bm1-mark-written m (lir-dse-off->idx (car st))))
      ((and (pair? inst) (eq? (car inst) '%return))
       (lir-bm1-fold-stack-opnds (cdr inst) 0))
      ((not (pair? inst))
       -1)
      ((lir-dse-cfg-hard-barrier-mode? inst c99?)
       -1)
      ((and c99?
            (memq (car inst) '(%direct-call %c-call %call-foreign %call-indirect)))
       (if (eq? call-reads 'all-except)
           -1
           (let ((m1 (if (pair? call-reads)
                         (let loop ((rs call-reads) (cur m))
                           (if (null? rs)
                               cur
                               (let* ((lo (caar rs))
                                      (hi0 (cdar rs))
                                      (hi (if (> hi0 0) 0 hi0)))
                                 (loop (cdr rs) (if (< lo hi) (lir-bm1-mark-range-read cur lo hi) cur)))))
                         m)))
             (lir-bm1-fold-inst-stack-opnds inst m1))))
      ((and (not c99?)
            (or (eq? (car inst) '%direct-call) (eq? (car inst) '%call-closure)))
       (let ((m1 (lir-dse-scheme-call-read-bm1 inst prev-nonloc m)))
         (lir-bm1-fold-inst-stack-opnds inst m1)))
      ((lir-dse-rsp-load-range inst)
       => (lambda (ld)
            (if (eq? ld 'unknown)
                -1
                (lir-bm1-fold-inst-stack-opnds
                 inst
                 (let* ((lo (car ld))
                        (hi0 (cdr ld))
                        (hi (if (> hi0 0) 0 hi0)))
                   (if (< lo hi) (lir-bm1-mark-range-read m lo hi) m))))))
      (else
       (lir-bm1-fold-inst-stack-opnds inst m)))))

(define (lir-bmw-step-live! inst prev-nonloc call-reads c99? safe-typed-slots v)
  (let ((st (let ((r (lir-dse-neg-store-range-with-typed inst safe-typed-slots)))
              (and r (not (lir-dse-tree-contains-sym? inst '%stack)) r))))
    (cond
      (st
       (lir-bmw-mark-written! v (lir-dse-off->idx (car st)))
       v)
      ((and (pair? inst) (eq? (car inst) '%return))
       (lir-bmw-reset-empty! v)
       (lir-bmw-fold-stack-opnds! (cdr inst) v))
      ((not (pair? inst))
       (lir-bmw-reset-all! v)
       v)
      ((lir-dse-cfg-hard-barrier-mode? inst c99?)
       (lir-bmw-reset-all! v)
       v)
      ((and c99?
            (memq (car inst) '(%direct-call %c-call %call-foreign %call-indirect)))
       (if (eq? call-reads 'all-except)
           (begin (lir-bmw-reset-all! v) v)
           (begin
             (if (pair? call-reads)
                 (let loop ((rs call-reads))
                   (if (pair? rs)
                       (begin
                         (let* ((lo (caar rs))
                                (hi0 (cdar rs))
                                (hi (if (> hi0 0) 0 hi0)))
                           (if (< lo hi) (lir-bmw-mark-range-read! v lo hi)))
                         (loop (cdr rs))))))
             (lir-bmw-fold-inst-stack-opnds! inst v))))
      ((and (not c99?)
            (or (eq? (car inst) '%direct-call) (eq? (car inst) '%call-closure)))
       (lir-dse-scheme-call-read-bmw! inst prev-nonloc v)
       (lir-bmw-fold-inst-stack-opnds! inst v))
      ((lir-dse-rsp-load-range inst)
       => (lambda (ld)
            (if (eq? ld 'unknown)
                (begin (lir-bmw-reset-all! v) v)
                (begin
                  (let* ((lo (car ld))
                         (hi0 (cdr ld))
                         (hi (if (> hi0 0) 0 hi0)))
                    (if (< lo hi) (lir-bmw-mark-range-read! v lo hi)))
                  (lir-bmw-fold-inst-stack-opnds! inst v)))))
      (else
       (lir-bmw-fold-inst-stack-opnds! inst v)))))

(define (lir-dse-prune-safepoint-bitmap sp-lbl live sp-updates-box)
  (if (and sp-updates-box sp-lbl)
      (let* ((ht (cdr sp-updates-box))
             (entry (assoc sp-lbl (vector-ref ht (lir-sp-label-hash sp-lbl)))))
        (if entry
            (let* ((frame-shift (cadr entry))
                   (old-bm (caddr entry))
                   (slot-count (quotient frame-shift 8)))
              (cond
                ((= old-bm 0) #f)
                ((lir-dse-any-live-empty? live)
                 (set-car! (cddr entry) 0)
                 (set-car! sp-updates-box #t))
                ((and (fixnum? old-bm) (<= slot-count 29))
                 (let loop ((k 0) (bm old-bm) (pw 1) (new-bm old-bm))
                   (if (or (= bm 0) (>= k slot-count))
                       (if (not (= new-bm old-bm))
                           (begin
                             (set-car! (cddr entry) new-bm)
                             (set-car! sp-updates-box #t)))
                       (let ((has-bit? (= (modulo bm 2) 1)))
                         (if has-bit?
                             (let ((slot-off (- (* k 8) frame-shift)))
                               (if (lir-dse-any-live-dead? live slot-off)
                                   (loop (+ k 1) (quotient bm 2) (* pw 2) (- new-bm pw))
                                   (loop (+ k 1) (quotient bm 2) (* pw 2) new-bm)))
                             (loop (+ k 1) (quotient bm 2) (* pw 2) new-bm))))))))))))

(define (lir-dse-neg-store-range-with-typed inst safe-typed-slots)
  (let ((r (lir-dse-neg-store-range inst)))
    (if (and r (pair? safe-typed-slots) (eq? (car inst) '%store-typed)
             (pair? (cdddr inst)) (assv (cadddr inst) safe-typed-slots))
        (cons (car r) (+ (car r) 8))
        r)))

(define (lir-cfg-dse-with-ctx-mode insts sp-table-box escaped-ivs return-ctx?)
  (let* ((blk-list (lir-dse-split-blocks insts))
         (num-blks (length blk-list))
         (c99? (not (lir-body-scheme-lir? insts)))
         (safe-typed-slots (if c99? (lir-c99-safe-typed-int-slots insts escaped-ivs) '())))
    (if (= num-blks 0)
        (if return-ctx? (cons insts #f) insts)
        (let* ((bm-mode (lir-dse-analyze-bitset-eligibility insts c99? escaped-ivs safe-typed-slots))
               (empty-live (cond ((= bm-mode 1) 0)
                                 ((>= bm-mode 2) (lir-bmw-make-empty bm-mode))
                                 (else '(exact))))
               (blk-vec (%lir-make-filled-vector num-blks '()))
               (rev-blk-vec (%lir-make-filled-vector num-blks '()))
               (prev-vec (%lir-make-filled-vector num-blks '()))
               (rev-prev-vec (%lir-make-filled-vector num-blks '()))
               (rev-cread-vec (if c99? (%lir-make-filled-vector num-blks '()) #f))
               (succ-vec (%lir-make-filled-vector num-blks '()))
               (live-in (%lir-make-filled-vector num-blks empty-live))
               (live-out (%lir-make-filled-vector num-blks empty-live))
               (lbl-map-box (cons '() '())))
          (if (>= bm-mode 2)
              (let init-lv ((i 0))
                (if (< i num-blks)
                    (begin
                      (vector-set! live-in i (lir-bmw-make-empty bm-mode))
                      (vector-set! live-out i (lir-bmw-make-empty bm-mode))
                      (init-lv (+ i 1))))))
          ;; 1. Populate block vectors and label map
          (let init-loop ((bs blk-list) (i 0))
            (if (pair? bs)
                (let* ((blk (car bs))
                       (pvs (lir-dse-build-prev-nonloc-list blk)))
                  (vector-set! blk-vec i blk)
                  (vector-set! rev-blk-vec i (reverse blk))
                  (vector-set! prev-vec i pvs)
                  (vector-set! rev-prev-vec i (reverse pvs))
                  (if c99?
                      (vector-set! rev-cread-vec i (reverse (lir-dse-build-call-arg-reads-list blk))))
                  (if (and (pair? blk) (lir-label-inst? (car blk)) (pair? (cdar blk)))
                      (set-car! lbl-map-box (cons (cons (cadar blk) i) (car lbl-map-box))))
                  (init-loop (cdr bs) (+ i 1)))))
          ;; 2. Compute CFG successors
          (let ((lbl-map (car lbl-map-box)))
            (let succ-loop ((i 0))
              (if (< i num-blks)
                  (begin
                    (vector-set! succ-vec i (lir-dse-block-succs (vector-ref blk-vec i) i num-blks lbl-map))
                    (succ-loop (+ i 1)))))
            ;; 3. Iterative backward dataflow fixpoint
            (if (not (and (= num-blks 1) (null? (vector-ref succ-vec 0))))
                (let ((blk0-labeled? (and (pair? (vector-ref blk-vec 0))
                                          (lir-label-inst? (car (vector-ref blk-vec 0)))))
                      (scratch-out (if (>= bm-mode 2) (lir-bmw-make-empty bm-mode) #f))
                      (scratch-in (if (>= bm-mode 2) (lir-bmw-make-empty bm-mode) #f)))
                  (let fix ((iter 0))
                    (if (< iter 128)
                        (let ((any-changed-box (cons #f '())))
                          (let blk-loop ((b (- num-blks 1)))
                            (if (>= b 0)
                                (let ((succs (vector-ref succ-vec b)))
                                  (cond
                                    ((= bm-mode 1)
                                     (let* ((out-l
                                             (if (null? succs)
                                                 0
                                                 (let uloop ((ss (cdr succs))
                                                             (acc (vector-ref live-in (car succs))))
                                                   (if (null? ss)
                                                       acc
                                                       (uloop (cdr ss)
                                                              (lir-bm1-union acc (vector-ref live-in (car ss))))))))
                                            (old-out (vector-ref live-out b))
                                            (out-same? (= out-l old-out)))
                                       (if (not out-same?)
                                           (vector-set! live-out b out-l))
                                       (if (and (or (> b 0) blk0-labeled?)
                                                (or (= iter 0) (not out-same?)))
                                           (let ((in-l
                                                  (let iloop ((xs (vector-ref rev-blk-vec b))
                                                              (ps (vector-ref rev-prev-vec b))
                                                              (cs (if rev-cread-vec (vector-ref rev-cread-vec b) #f))
                                                              (cur out-l))
                                                    (if (null? xs)
                                                        cur
                                                        (iloop (cdr xs) (cdr ps) (if cs (cdr cs) #f)
                                                               (lir-bm1-step-live
                                                                (car xs) (car ps) (if cs (car cs) #f) c99? safe-typed-slots cur))))))
                                             (if (not (= in-l (vector-ref live-in b)))
                                                 (begin
                                                   (vector-set! live-in b in-l)
                                                   (set-car! any-changed-box #t)))))))
                                    ((>= bm-mode 2)
                                     (if (null? succs)
                                         (lir-bmw-reset-empty! scratch-out)
                                         (begin
                                           (lir-bmw-copy-into! scratch-out (vector-ref live-in (car succs)))
                                           (let uloop ((ss (cdr succs)))
                                             (if (pair? ss)
                                                 (begin
                                                   (lir-bmw-union-into! scratch-out (vector-ref live-in (car ss)))
                                                   (uloop (cdr ss)))))))
                                     (let ((out-same? (lir-bmw-equal? scratch-out (vector-ref live-out b))))
                                       (if (not out-same?)
                                           (lir-bmw-copy-into! (vector-ref live-out b) scratch-out))
                                       (if (and (or (> b 0) blk0-labeled?)
                                                (or (= iter 0) (not out-same?)))
                                           (begin
                                             (lir-bmw-copy-into! scratch-in scratch-out)
                                             (let iloop ((xs (vector-ref rev-blk-vec b))
                                                         (ps (vector-ref rev-prev-vec b))
                                                         (cs (if rev-cread-vec (vector-ref rev-cread-vec b) #f)))
                                               (if (pair? xs)
                                                   (begin
                                                     (lir-bmw-step-live!
                                                      (car xs) (car ps) (if cs (car cs) #f) c99? safe-typed-slots scratch-in)
                                                     (iloop (cdr xs) (cdr ps) (if cs (cdr cs) #f)))))
                                             (if (not (lir-bmw-equal? scratch-in (vector-ref live-in b)))
                                                 (begin
                                                   (lir-bmw-copy-into! (vector-ref live-in b) scratch-in)
                                                   (set-car! any-changed-box #t)))))))
                                    (else
                                     (let* ((out-l
                                             (if (null? succs)
                                                 '(exact)
                                                 (let uloop ((ss (cdr succs))
                                                             (acc (vector-ref live-in (car succs))))
                                                   (if (null? ss)
                                                       acc
                                                       (uloop (cdr ss)
                                                              (lir-dse-live-union acc (vector-ref live-in (car ss))))))))
                                            (old-out (vector-ref live-out b))
                                            (out-same? (equal? out-l old-out)))
                                       (if (not out-same?)
                                           (vector-set! live-out b out-l))
                                       (if (and (or (> b 0) blk0-labeled?)
                                                (or (= iter 0) (not out-same?)))
                                           (let ((in-l
                                                  (let iloop ((xs (vector-ref rev-blk-vec b))
                                                              (ps (vector-ref rev-prev-vec b))
                                                              (cs (if rev-cread-vec (vector-ref rev-cread-vec b) #f))
                                                              (cur out-l))
                                                    (if (null? xs)
                                                        cur
                                                        (iloop (cdr xs) (cdr ps) (if cs (cdr cs) #f)
                                                               (lir-dse-step-live-with-ctx-full
                                                                (car xs) (car ps) (if cs (car cs) #f) escaped-ivs c99? safe-typed-slots cur))))))
                                             (if (not (equal? in-l (vector-ref live-in b)))
                                                 (begin
                                                   (vector-set! live-in b in-l)
                                                   (set-car! any-changed-box #t))))))))
                                  (blk-loop (- b 1)))))
                          (if (car any-changed-box) (fix (+ iter 1))))))))
            ;; 4. Sweep blocks backwards and drop dead negative %rsp stores + prune stackmaps
            (let ((sweep-v (if (>= bm-mode 2) (lir-bmw-make-empty bm-mode) #f)))
              (let sweep-blk ((b (- num-blks 1)) (global-changed? #f) (out-blks '()))
                (if (< b 0)
                    (let ((res-insts
                           (if global-changed?
                               (let flatten ((rbs (reverse out-blks)) (acc '()))
                                 (if (null? rbs)
                                     acc
                                     (flatten (cdr rbs) (append (car rbs) acc))))
                               insts)))
                      (if return-ctx?
                          (cons res-insts
                                (if global-changed?
                                    #f
                                    (vector blk-vec rev-blk-vec prev-vec rev-prev-vec
                                            rev-cread-vec succ-vec lbl-map live-in live-out
                                            bm-mode escaped-ivs safe-typed-slots)))
                          res-insts))
                    (let* ((blk (vector-ref blk-vec b))
                           (rblk (vector-ref rev-blk-vec b))
                           (rpvs (vector-ref rev-prev-vec b))
                           (rcrs (if rev-cread-vec (vector-ref rev-cread-vec b) #f))
                           (out-l (vector-ref live-out b)))
                      (if (>= bm-mode 2)
                          (lir-bmw-copy-into! sweep-v out-l))
                      (let iloop ((xs rblk)
                                  (ps rpvs)
                                  (cs rcrs)
                                  (live (if (>= bm-mode 2) sweep-v out-l))
                                  (acc '())
                                  (bchanged? #f))
                        (if (null? xs)
                            (sweep-blk (- b 1)
                                       (or global-changed? bchanged?)
                                       (cons (if bchanged? acc blk) out-blks))
                            (let* ((inst (car xs))
                                   (pinst (car ps))
                                   (cinst (if cs (car cs) #f))
                                   (st (let ((r (lir-dse-neg-store-range-with-typed inst safe-typed-slots)))
                                         (and r (not (lir-dse-tree-contains-sym? inst '%stack)) r))))
                              (if st
                                  (let ((lo (car st)) (hi (cdr st)))
                                    (cond
                                      ((= bm-mode 1)
                                       (let ((idx (lir-dse-off->idx lo)))
                                         (if (lir-bm1-dead? live idx)
                                             (iloop (cdr xs) (cdr ps) (if cs (cdr cs) #f) live acc #t)
                                             (iloop (cdr xs) (cdr ps) (if cs (cdr cs) #f)
                                                    (lir-bm1-mark-written live idx)
                                                    (cons inst acc)
                                                    bchanged?))))
                                      ((>= bm-mode 2)
                                       (let ((idx (lir-dse-off->idx lo)))
                                         (if (lir-bmw-dead? live idx)
                                             (iloop (cdr xs) (cdr ps) (if cs (cdr cs) #f) live acc #t)
                                             (begin
                                               (lir-bmw-mark-written! live idx)
                                               (iloop (cdr xs) (cdr ps) (if cs (cdr cs) #f)
                                                      live
                                                      (cons inst acc)
                                                      bchanged?)))))
                                      (else
                                       (if (lir-dse-live-dead? live lo hi)
                                           (iloop (cdr xs) (cdr ps) (if cs (cdr cs) #f) live acc #t)
                                           (iloop (cdr xs) (cdr ps) (if cs (cdr cs) #f)
                                                  (lir-dse-live-mark-written live lo hi)
                                                  (cons inst acc)
                                                  bchanged?)))))
                                  (begin
                                    (if (and sp-table-box (pair? inst)
                                             (or (eq? (car inst) '%direct-call)
                                                 (eq? (car inst) '%call-closure)))
                                        (let ((sp-lbl (cond
                                                        ((and (eq? (car inst) '%direct-call)
                                                              (>= (length inst) 4))
                                                         (cadddr inst))
                                                        ((and (eq? (car inst) '%call-closure)
                                                              (>= (length inst) 3))
                                                         (caddr inst))
                                                        (else #f))))
                                          (lir-dse-prune-safepoint-bitmap sp-lbl live sp-table-box)))
                                    (let ((next-live
                                           (cond
                                             ((= bm-mode 1)
                                              (lir-bm1-step-live inst pinst cinst c99? safe-typed-slots live))
                                             ((>= bm-mode 2)
                                              (lir-bmw-step-live! inst pinst cinst c99? safe-typed-slots live))
                                             (else
                                              (lir-dse-step-live-with-ctx-full inst pinst cinst escaped-ivs c99? safe-typed-slots live)))))
                                      (iloop (cdr xs) (cdr ps) (if cs (cdr cs) #f)
                                             next-live
                                             (cons inst acc)
                                             bchanged?))))))))))))))))

(define (lir-cfg-eliminate-dead-stack-stores-with-ctx insts sp-table-box escaped-ivs)
  (lir-cfg-dse-with-ctx-mode insts sp-table-box escaped-ivs #f))

(define (lir-cfg-eliminate-dead-stack-stores insts sp-table-box)
  (lir-cfg-eliminate-dead-stack-stores-with-ctx insts sp-table-box '()))

(define (lir-eliminate-dead-stack-stores-with-sp-ctx insts sp-table-box)
  (if (or (null? insts)
          (not (let has-neg? ((xs insts))
                 (and (pair? xs)
                      (or (let ((r (lir-dse-neg-store-range (car xs))))
                            (and r (not (lir-dse-tree-contains-sym? (car xs) '%stack))))
                          (has-neg? (cdr xs)))))))
      (cons insts #f)
      (let ((escaped-ivs (lir-iv-union (lir-collect-escaped-stack-ivs insts)
                                       (lir-collect-prologue-cs-ivs insts))))
        (if (or (not (lir-linear-scan-enabled?))
                (lir-has-nested-blocks? insts)
                (eq? escaped-ivs 'all))
            (cons (lir-dse-linear-eliminate-dead-stack-stores insts) #f)
            (lir-cfg-dse-with-ctx-mode insts sp-table-box escaped-ivs #t)))))

(define (lir-eliminate-dead-stack-stores-with-sp insts sp-table-box)
  (car (lir-eliminate-dead-stack-stores-with-sp-ctx insts sp-table-box)))

(define (lir-eliminate-dead-stack-stores insts)
  (lir-eliminate-dead-stack-stores-with-sp insts #f))

(define (%lir-map-keep-eq proc xs)
  (let loop ((rem xs) (acc '()) (changed? #f))
    (if (null? rem)
        (if changed? (reverse acc) xs)
        (let* ((orig (car rem))
               (mapped (proc orig)))
          (if (eq? mapped orig)
              (loop (cdr rem) (cons orig acc) changed?)
              (loop (cdr rem) (cons mapped acc) #t))))))

(define (%lir-transform-fn-body form body-fn)
  (if (not (pair? form))
      form
      (case (car form)
        ((%lir-function %lir-main)
         (let ((new-rest
                (%lir-map-keep-eq
                 (lambda (sub)
                   (if (and (pair? sub) (eq? (car sub) 'body))
                       (let* ((ob (cdr sub))
                              (nb (body-fn ob)))
                         (if (eq? nb ob) sub (cons 'body nb)))
                       sub))
                 (cdr form))))
           (if (eq? new-rest (cdr form))
               form
               (cons (car form) new-rest))))
        ((%lir-functions)
         (let ((new-fns (%lir-map-keep-eq (lambda (f) (%lir-transform-fn-body f body-fn)) (cdr form))))
           (if (eq? new-fns (cdr form))
               form
               (cons '%lir-functions new-fns))))
        (else form))))

(define (%lir-transform-ir-bodies ir body-fn transform-raw-list?)
  (cond
    ((null? ir) '())
    ((and (pair? ir) (eq? (car ir) '%lir-program))
     (let ((new-clauses (%lir-map-keep-eq (lambda (c) (%lir-transform-fn-body c body-fn)) (cdr ir))))
       (if (eq? new-clauses (cdr ir))
           ir
           (cons '%lir-program new-clauses))))
    ((pair? ir)
     (if (or (eq? (car ir) '%lir-function) (eq? (car ir) '%lir-main))
         (%lir-transform-fn-body ir body-fn)
         (if transform-raw-list? (body-fn ir) ir)))
    (else ir)))

(define (lir-dse-transform-clause form)
  (%lir-transform-fn-body form lir-eliminate-dead-stack-stores))

(define (lir-eliminate-dead-stack-stores-in-ir ir)
  (if (and (pair? ir) (eq? (car ir) '%lir-program) (lir-linear-scan-enabled?))
      (let* ((sp-clause (assq 'stackmaps (cdr ir)))
             (sp-copy (if (and sp-clause (pair? (cdr sp-clause)))
                          (map (lambda (e) (list (car e) (cadr e) (caddr e))) (cadr sp-clause))
                          '()))
             (sp-box (if (pair? sp-copy)
                         (let ((sp-ht (%lir-make-filled-vector 1024 '())))
                           (for-each
                            (lambda (e)
                              (let ((h (lir-sp-label-hash (car e))))
                                (vector-set! sp-ht h (cons e (vector-ref sp-ht h)))))
                            sp-copy)
                           (cons #f sp-ht))
                         #f))
             (dse-fn (lambda (body) (lir-eliminate-dead-stack-stores-with-sp body sp-box)))
             (new-clauses (%lir-map-keep-eq (lambda (c) (%lir-transform-fn-body c dse-fn)) (cdr ir))))
        (if (and (eq? new-clauses (cdr ir))
                 (or (not sp-box) (not (car sp-box))))
            ir
            (cons '%lir-program
                  (if (and sp-box (car sp-box))
                      (map (lambda (c)
                             (if (and (pair? c) (eq? (car c) 'stackmaps))
                                 (list 'stackmaps sp-copy)
                                 c))
                           new-clauses)
                      new-clauses))))
      (%lir-transform-ir-bodies ir lir-eliminate-dead-stack-stores #t)))

