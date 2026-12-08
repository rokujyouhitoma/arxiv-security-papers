;;; =======================================================================
;;; Pass 132b: C99 mem2reg Stack Scalar Promotion (132b_c99_mem2reg.scm)
;;; Extracted from 132_lir_braun_ssa.scm (Issue #1019)
;;; =======================================================================
;;; -----------------------------------------------------------------------
;;; mem2reg Stack Variable Promotion (DSN-38 Section 2 D1, Issue #922)
;;; -----------------------------------------------------------------------
(define (braun-inst-returns-twice? inst)
  (and (pair? inst)
       (pair? (cdr inst))
       (case (car inst)
         ((%direct-call)
          (if (memq (cadr inst) '(__ulisp_setjmp setjmp _setjmp sigsetjmp)) #t #f))
         ((%c-call %call-foreign)
          (let ((fn (cadr inst)))
            (cond
              ((symbol? fn)
               (if (memq fn '(__ulisp_setjmp setjmp _setjmp sigsetjmp)) #t #f))
              ((string? fn)
               (if (or (string=? fn "__ulisp_setjmp")
                       (string=? fn "setjmp")
                       (string=? fn "_setjmp")
                       (string=? fn "sigsetjmp"))
                   #t
                   #f))
              (else #f))))
         (else #f))))

(define (braun-cfg-has-returns-twice? cfg)
  (let loop-blocks ((bs (braun-cfg-ref cfg 'blocks)))
    (if (null? bs)
        #f
        (let loop-insts ((is (cdar bs)))
          (cond
            ((null? is) (loop-blocks (cdr bs)))
            ((braun-inst-returns-twice? (car is)) #t)
            (else (loop-insts (cdr is))))))))

(define (braun-promote-alloca-to-ssa cfg candidate-offsets)
  (if (braun-cfg-has-returns-twice? cfg)
      #f
      (let ((order (braun-cfg-ref cfg 'order)))
        (for-each
         (lambda (b)
           (let* ((insts (braun-get-insts cfg b))
                  (new-insts
                   (let loop ((is insts) (acc '()))
                     (if (null? is) (reverse acc)
                         (let ((inst (car is)))
                           (cond
                             ;; (%store %rsp offset val)
                             ((and (pair? inst) (eq? (car inst) '%store)
                                   (eq? (cadr inst) '%sp)
                                   (braun-member? (caddr inst) candidate-offsets))
                              (let* ((offset (caddr inst))
                                     (val (cadddr inst))
                                     (var (string->symbol (string-append "stk_" (number->string offset)))))
                                (braun-write-variable! cfg var b (braun-resolve-val cfg val))
                                (loop (cdr is) acc)))
                             ;; (%load dst %rsp offset)
                             ((and (pair? inst) (eq? (car inst) '%load)
                                   (eq? (caddr inst) '%sp)
                                   (braun-member? (cadddr inst) candidate-offsets))
                              (let* ((dst (cadr inst))
                                     (offset (cadddr inst))
                                     (var (string->symbol (string-append "stk_" (number->string offset))))
                                     (val (braun-read-variable cfg var b)))
                                (loop (cdr is) (cons (list '%mov dst (braun-resolve-val cfg val)) acc))))
                             (else
                              (loop (cdr is) (cons inst acc)))))))))
             ;; Update block instructions
             (let ((blocks (braun-cfg-ref cfg 'blocks)))
               (let ((entry (assq b blocks)))
                 (if entry (set-cdr! entry new-insts))))))
         order)
        #t)))

;;; -----------------------------------------------------------------------
;;; Register-Safe & ABI-Safe C99 LIR mem2reg & Intra-Block Promotion (Issue #927)
;;; -----------------------------------------------------------------------

(define (%c99-m2r-reg? x)
  (case x
    ((%ret %tmp2 %arg3 %arg2 %arg1 %arg0 %fp %sp
      %arg4 %arg5 %tmp0 %tmp1 %hp %env %hlim %tmp3 %ret8 %cl)
     #t)
    (else #f)))

(define (%c99-m2r-caller-saved? x)
  (case x
    ((%ret %arg3 %arg2 %arg1 %arg0 %arg4 %arg5 %tmp0 %tmp1 %ret8 %cl
      %f0 %f1 %f2 %f3 %f4 %f5 %f6 %f7
      %f8 %f9 %f10 %f11 %f12 %f13 %f14 %f15)
     #t)
    (else #f)))

(define (%c99-m2r-tree-has? tree sym)
  (cond
    ((eq? tree sym) #t)
    ((pair? tree)
     (or (%c99-m2r-tree-has? (car tree) sym)
         (%c99-m2r-tree-has? (cdr tree) sym)))
    (else #f)))

(define (%c99-m2r-type-width ty)
  (case ty
    ((bool i8 u8) 1)
    ((i16 u16) 2)
    ((i32 u32 f32) 4)
    ((i64 u64 f64 ptr raw-bits) 8)
    (else #f)))

(define (%c99-m2r-canon-int-kind ty)
  (case ty
    ((bool u8) 'u8)
    ((i8)      'i8)
    ((u16)     'u16)
    ((i16)     'i16)
    ((u32)     'u32)
    ((i32)     'i32)
    ((i64 u64 ptr raw-bits) 'i64)
    (else #f)))

(define (%c99-m2r-norm-int kind v)
  (case kind
    ((u8)  (modulo v 256))
    ((u16) (modulo v 65536))
    ((u32) (modulo v 4294967296))
    ((i8)  (let ((m (modulo v 256))) (if (>= m 128) (- m 256) m)))
    ((i16) (let ((m (modulo v 65536))) (if (>= m 32768) (- m 65536) m)))
    ((i32) (let ((m (modulo v 4294967296))) (if (>= m 2147483648) (- m 4294967296) m)))
    (else v)))

(define (%c99-m2r-managed-or-unsafe-body? insts)
  (let loop ((xs insts))
    (if (null? xs)
        #f
        (let ((inst (car xs)))
          (if (or (not (pair? inst))
                  (memq (car inst)
                        '(%block %alloc %alloc-stack %managed-alloc %managed-alloc-stack
                          %managed-safepoint-poll %safepoint-poll %managed-write-barrier
                          %managed-box %managed-unbox %capture-cc %push-handler %pop-handler
                          %raise %set-values-count %store-values-buf %call-closure
                          %dispatch-consumer %inline-asm %atomic-cas! %push %pop))
                  (%c99-m2r-tree-has? inst '%stack)
                  (%c99-m2r-tree-has? inst '%disp)
                  (%c99-m2r-tree-has? inst '%mem))
              #t
              (loop (cdr xs)))))))

(define (%c99-m2r-call-inst? inst)
  (and (pair? inst)
       (memq (car inst) '(%c-call %direct-call %call-indirect %call-foreign %syscall))))

(define (%c99-m2r-rsp-escape-inst? inst)
  (if (not (pair? inst))
      #t
      (let ((op (car inst)))
        (cond
          ((and (eq? op '%mov) (>= (length inst) 3))
           (or (eq? (cadr inst) '%sp) (eq? (caddr inst) '%sp)))
          ((and (memq op '(%store %store-byte)) (>= (length inst) 4))
           (or (not (eq? (cadr inst) '%sp))
               (not (integer? (caddr inst)))
               (eq? (cadddr inst) '%sp)))
          ((and (eq? op '%store-typed) (>= (length inst) 5))
           (or (not (eq? (caddr inst) '%sp))
               (not (integer? (cadddr inst)))
               (eq? (car (cddddr inst)) '%sp)))
          ((and (memq op '(%load %load-byte-zx)) (>= (length inst) 4))
           (or (eq? (cadr inst) '%sp)
               (and (eq? (caddr inst) '%sp) (not (integer? (cadddr inst))))))
          ((and (eq? op '%load-typed) (>= (length inst) 5))
           (or (eq? (caddr inst) '%sp)
               (and (eq? (cadddr inst) '%sp) (not (integer? (car (cddddr inst)))))))
          (else
           (%c99-m2r-tree-has? inst '%sp))))))

(define (%c99-m2r-match-rsp-load inst)
  ;; Returns (dst off width kind) or #f
  (if (not (pair? inst))
      #f
      (let ((op (car inst)))
        (cond
          ((and (eq? op '%load) (= (length inst) 4)
                (eq? (caddr inst) '%sp) (integer? (cadddr inst)))
           (list (cadr inst) (cadddr inst) 8 'i64))
          ((and (eq? op '%load-byte-zx) (= (length inst) 4)
                (eq? (caddr inst) '%sp) (integer? (cadddr inst)))
           (list (cadr inst) (cadddr inst) 1 'u8))
          ((and (eq? op '%load-typed) (= (length inst) 5)
                (eq? (cadddr inst) '%sp) (integer? (car (cddddr inst))))
           (let* ((mty (cadr inst))
                  (w (%c99-m2r-type-width mty)))
             (if w
                 (list (caddr inst) (car (cddddr inst)) w mty)
                 #f)))
          (else #f)))))

(define (%c99-m2r-match-rsp-store inst)
  ;; Returns (off width kind src) or #f
  (if (not (pair? inst))
      #f
      (let ((op (car inst)))
        (cond
          ((and (eq? op '%store) (= (length inst) 4)
                (eq? (cadr inst) '%sp) (integer? (caddr inst)))
           (list (caddr inst) 8 'i64 (cadddr inst)))
          ((and (eq? op '%store-byte) (= (length inst) 4)
                (eq? (cadr inst) '%sp) (integer? (caddr inst)))
           (list (caddr inst) 1 'u8 (cadddr inst)))
          ((and (eq? op '%store-typed) (= (length inst) 5)
                (eq? (caddr inst) '%sp) (integer? (cadddr inst)))
           (let* ((mty (cadr inst))
                  (w (%c99-m2r-type-width mty)))
             (if w
                 (list (cadddr inst) w mty (car (cddddr inst)))
                 #f)))
          (else #f)))))

(define (%c99-m2r-all-gprs)
  '(%ret %tmp2 %arg3 %arg2 %arg1 %arg0 %fp %sp
    %arg4 %arg5 %tmp0 %tmp1 %hp %env %hlim %tmp3 %ret8 %cl))

(define (%c99-m2r-all-kill-regs)
  '(%ret %tmp2 %arg3 %arg2 %arg1 %arg0 %fp %sp
    %arg4 %arg5 %tmp0 %tmp1 %hp %env %hlim %tmp3 %ret8 %cl
    %f0 %f1 %f2 %f3 %f4 %f5 %f6 %f7
    %f8 %f9 %f10 %f11 %f12 %f13 %f14 %f15))

(define (%c99-m2r-collect-used-gprs insts)
  (let ((regs-box (cons '() '())))
    (for-each
     (lambda (inst)
       (for-each
        (lambda (r)
          (if (and (not (memq r (car regs-box)))
                   (or (%c99-m2r-tree-has? inst r)
                       (lir-inst-defines-reg? inst r)))
              (set-car! regs-box (cons r (car regs-box)))))
        (%c99-m2r-all-gprs)))
     insts)
    (car regs-box)))

(define (%c99-m2r-free-scratch-pool insts)
  (let* ((used (%c99-m2r-collect-used-gprs insts))
         (has-switch?
          (let loop ((xs insts))
            (and (pair? xs)
                 (or (and (pair? (car xs)) (eq? (caar xs) '%switch))
                     (loop (cdr xs))))))
         (p0 '())
         (p1 (if (memq '%arg4 used) p0 (cons '%arg4 p0)))
         (p2 (if (memq '%arg5 used) p1 (cons '%arg5 p1)))
         (p3 (if (or has-switch? (memq '%tmp0 used)) p2 (cons '%tmp0 p2)))
         (p4 (if (or has-switch? (memq '%tmp1 used)) p3 (cons '%tmp1 p3))))
    (reverse p4)))

(define (%c99-m2r-free-callee-pool insts)
  (let ((used (%c99-m2r-collect-used-gprs insts)))
    (if (not (car *lir-c99-mode*))
        '()
        (%c99-m2r-free-callee-pool-scan used))))

(define (%c99-m2r-free-callee-pool-scan used)
  (let loop ((rs (if (car *lir-c99-mode*)
                     '(%tmp2 %hp %fp %env %hlim %tmp3)
                     '(%tmp2 %fp %env %hlim %tmp3)))
             (acc '()))
    (if (null? rs)
        (reverse acc)
        (loop (cdr rs) (if (memq (car rs) used) acc (cons (car rs) acc))))))

(define (%c99-m2r-intervals-overlap? lo1 hi1 lo2 hi2)
  (and (< lo1 hi2) (< lo2 hi1)))

(define (%c99-m2r-insert-sort-candidates xs)
  (let loop ((rem xs) (sorted '()))
    (if (null? rem)
        sorted
        (let ((cur (car rem)))
          (let ins ((ss sorted) (acc '()))
            (if (null? ss)
                (loop (cdr rem) (reverse (cons cur acc)))
                (if (>= (cdr cur) (cdr (car ss)))
                    (loop (cdr rem) (append (reverse acc) (cons cur ss)))
                    (ins (cdr ss) (cons (car ss) acc)))))))))

(define (%c99-m2r-rsp-lea-offset inst next-inst)
  ;; Matches (%mov r %rsp) immediately followed by (%add/%raw-add r k) with integer k < 0; returns k or #f
  (and (pair? inst) (eq? (car inst) '%mov) (= (length inst) 3)
       (%c99-m2r-reg? (cadr inst)) (eq? (caddr inst) '%sp)
       (pair? next-inst) (memq (car next-inst) '(%add %raw-add)) (= (length next-inst) 3)
       (eq? (cadr next-inst) (cadr inst))
       (integer? (caddr next-inst))
       (< (caddr next-inst) 0)
       (caddr next-inst)))

(define (%c99-m2r-call-returns-without-reading? ivec n lbl-idx call-k off)
  (let loop ((k (+ call-k 1)) (steps 0) (visited '()))
    (if (or (>= k n) (>= steps 16))
        #f
        (let ((inst (vector-ref ivec k)))
          (cond
            ((not (pair? inst)) #f)
            ((eq? (car inst) '%loc)
             (loop (+ k 1) steps visited))
            ((lir-label-inst? inst)
             (loop (+ k 1) (+ steps 1) visited))
            ((%c99-m2r-tree-has? inst '%stack) #f)
            (else
             (let ((ld (%c99-m2r-match-rsp-load inst))
                   (st (%c99-m2r-match-rsp-store inst))
                   (op (car inst)))
               (cond
                 ((and ld (%c99-m2r-intervals-overlap? (cadr ld) (+ (cadr ld) (caddr ld)) off (+ off 8)))
                  #f)
                 ((memq op '(%return %ret %raise))
                  #t)
                 ((%c99-m2r-call-inst? inst)
                  #f)
                 ((memq op '(%jump %direct-jump))
                  (let ((hit (and (pair? (cdr inst)) (assq (cadr inst) lbl-idx))))
                    (if (and hit (not (memv (cdr hit) visited)))
                        (loop (cdr hit) (+ steps 1) (cons (cdr hit) visited))
                        #f)))
                 ((lir-inst-terminates-block? inst)
                  #f)
                 ((and (not ld) (not st) (%c99-m2r-tree-has? inst '%sp))
                  #f)
                 (else
                  (loop (+ k 1) (+ steps 1) visited))))))))))

(define (%c99-m2r-slot-spans-live-call? ivec n lbl-idx call-idxs fst lst off)
  (let loop ((cs call-idxs))
    (and (pair? cs)
         (let ((ck (car cs)))
           (or (and (< fst ck)
                    (< ck lst)
                    (not (%c99-m2r-call-returns-without-reading? ivec n lbl-idx ck off)))
               (loop (cdr cs)))))))

(define (%c99-m2r-find-leaf-slot-map insts scratch-pool callee-pool has-call?)
  ;; Scans all negative %rsp accesses; returns list of (off preg canon-kind callee-saved?)
  (let* ((n (length insts))
         (ivec (make-vector n '()))
         (lbl-idx-box (cons '() '()))
         (call-idxs-box (cons '() '()))
         (stats-box (cons '() '()))
         (escaped-offs-box (cons '() '()))
         (bad-box (cons #f '())))
    (define (record-acc! off width kind is-load? idx)
      (let ((cur (assv off (car stats-box))))
        (if cur
            (let ((rec (cdr cur)))
              ;; rec = (width loads stores kinds-list-l kinds-list-s fst-box lst-box)
              (if (or (not (= (list-ref rec 0) width))
                      (memq kind '(f32 f64)))
                  (set-car! rec -1))
              (let ((fbox (list-ref rec 5))
                    (lbox (list-ref rec 6)))
                (if (< idx (car fbox)) (set-car! fbox idx))
                (if (> idx (car lbox)) (set-car! lbox idx)))
              (if is-load?
                  (let ((ld-box (list-ref rec 1)))
                    (set-car! ld-box (+ (car ld-box) 1))
                    (let ((ks (list-ref rec 3)))
                      (if (not (memq kind (car ks)))
                          (set-car! ks (cons kind (car ks))))))
                  (let ((st-box (list-ref rec 2)))
                    (set-car! st-box (+ (car st-box) 1))
                    (let ((ks (list-ref rec 4)))
                      (if (not (memq kind (car ks)))
                          (set-car! ks (cons kind (car ks))))))))
            (let ((init-w (if (memq kind '(f32 f64)) -1 width)))
              (set-car! stats-box
                        (cons (cons off
                                    (list init-w
                                          (cons (if is-load? 1 0) '())
                                          (cons (if is-load? 0 1) '())
                                          (cons (if is-load? (list kind) '()) '())
                                          (cons (if is-load? '() (list kind)) '())
                                          (cons idx '())
                                          (cons idx '())))
                              (car stats-box)))))))
    (let init ((xs insts) (idx 0))
      (if (pair? xs)
          (let ((inst (car xs)))
            (vector-set! ivec idx inst)
            (if (and (lir-label-inst? inst) (pair? (cdr inst)))
                (set-car! lbl-idx-box (cons (cons (cadr inst) idx) (car lbl-idx-box))))
            (if (%c99-m2r-call-inst? inst)
                (set-car! call-idxs-box (cons idx (car call-idxs-box))))
            (init (cdr xs) (+ idx 1)))))
    (let scan-xs ((xs insts) (idx 0))
      (if (and (pair? xs) (not (car bad-box)))
          (let ((inst (car xs))
                (nxt (and (pair? (cdr xs)) (cadr xs))))
            (if (%c99-m2r-tree-has? inst '%stack)
                (begin (set-car! bad-box #t) (scan-xs (cdr xs) (+ idx 1)))
                (let ((lea-off (%c99-m2r-rsp-lea-offset inst nxt)))
                  (if lea-off
                      (begin
                        (if (not (memv lea-off (car escaped-offs-box)))
                            (set-car! escaped-offs-box (cons lea-off (car escaped-offs-box))))
                        (scan-xs (cddr xs) (+ idx 2)))
                      (let ((ld (%c99-m2r-match-rsp-load inst))
                            (st (%c99-m2r-match-rsp-store inst)))
                        (cond
                          (ld
                           (if (< (cadr ld) 0)
                               (record-acc! (cadr ld) (caddr ld) (cadddr ld) #t idx)
                               (set-car! bad-box #t)))
                          (st
                           (if (< (car st) 0)
                               (record-acc! (car st) (cadr st) (caddr st) #f idx)
                               (set-car! bad-box #t)))
                          ((%c99-m2r-tree-has? inst '%sp)
                           (set-car! bad-box #t)))
                        (scan-xs (cdr xs) (+ idx 1)))))))))
    (if (car bad-box)
        '()
        (let* ((stats (car stats-box))
               (lbl-idx (car lbl-idx-box))
               (call-idxs (reverse (car call-idxs-box)))
               (escaped-offs (car escaped-offs-box))
               ;; Outgoing stack-argument slots: for each call with frame-shift S, the contiguous run
               ;; of stored slots starting at -S (within the straight-line window before the call)
               ;; is read implicitly by the callee and must never be promoted to a register.
               (unsafe-offs
                (let scan-calls ((xs insts) (window '()) (acc '()))
                  (if (null? xs)
                      acc
                      (let ((inst (car xs)))
                        (cond
                          ((%c99-m2r-call-inst? inst)
                           (let* ((shift (and (pair? (cdr inst)) (pair? (cddr inst)) (integer? (caddr inst)) (caddr inst)))
                                  (run
                                   (if (and shift (> shift 0))
                                       (let run-loop ((off (- 0 shift)) (r '()))
                                         (if (and (< off 0) (memv off window))
                                             (run-loop (+ off 8) (cons off r))
                                             r))
                                       '())))
                             (scan-calls (cdr xs) '() (append run acc))))
                          ((or (not (pair? inst)) (lir-label-inst? inst) (lir-inst-terminates-block? inst))
                           (scan-calls (cdr xs) '() acc))
                          (else
                           (let ((st (%c99-m2r-match-rsp-store inst)))
                             (scan-calls (cdr xs)
                                         (if (and st (< (car st) 0))
                                             (cons (* 8 (quotient (car st) 8)) window)
                                             window)
                                         acc))))))))
               (esc-min
                (and (pair? escaped-offs)
                     (let mloop ((es (cdr escaped-offs)) (m (car escaped-offs)))
                       (if (null? es) m (mloop (cdr es) (min m (car es)))))))
               (eligible
                (let loop ((xs stats) (acc '()))
                  (if (null? xs)
                      acc
                      (let* ((off (caar xs))
                             (rec (cdar xs))
                             (w (list-ref rec 0))
                             (lds (car (list-ref rec 1)))
                             (sts (car (list-ref rec 2)))
                             (l-kinds (car (list-ref rec 3)))
                             (s-kinds (car (list-ref rec 4)))
                             (fst (car (list-ref rec 5)))
                             (lst (car (list-ref rec 6)))
                             (hi (+ off w))
                             (escaped?
                              (and esc-min
                                   (or (> hi esc-min)
                                       (memv off escaped-offs)
                                       (let chk-e ((es escaped-offs))
                                         (and (pair? es)
                                              (or (%c99-m2r-intervals-overlap? off hi (car es) (+ (car es) 8))
                                                  (chk-e (cdr es))))))))
                             (overlaps?
                              (let chk ((ys stats))
                                (if (null? ys)
                                    #f
                                    (let* ((o2 (caar ys))
                                           (r2 (cdar ys))
                                           (w2 (let ((raw-w (list-ref r2 0)))
                                                 (if (> raw-w 0) raw-w 8))))
                                      (if (and (not (= o2 off))
                                               (%c99-m2r-intervals-overlap? off hi o2 (+ o2 w2)))
                                          #t
                                          (chk (cdr ys))))))))
                        (if (and (> w 0)
                                 (not (memv off unsafe-offs))
                                 (not escaped?)
                                 (not overlaps?)
                                 (> lds 0)
                                 (> sts 0)
                                 (= (length l-kinds) 1)
                                 (>= w 1))
                            (let ((lk (%c99-m2r-canon-int-kind (car l-kinds)))
                                  (all-compat-stores?
                                   (let cl ((sks s-kinds))
                                     (or (null? sks)
                                         (and (%c99-m2r-canon-int-kind (car sks))
                                              (= (%c99-m2r-type-width (car sks)) w)
                                              (cl (cdr sks)))))))
                              (if (and lk all-compat-stores?)
                                  (loop (cdr xs) (cons (cons (list off lk fst lst) (+ lds sts)) acc))
                                  (loop (cdr xs) acc)))
                            (loop (cdr xs) acc))))))
               (min-call-sh
                (let mloop ((xs insts) (m #f))
                  (if (null? xs)
                      m
                      (let ((inst (car xs)))
                        (if (and (pair? inst)
                                 (memq (car inst) '(%direct-call %c-call %call-foreign %call-indirect))
                                 (pair? (cddr inst))
                                 (integer? (caddr inst))
                                 (> (caddr inst) 0))
                            (let ((sh (caddr inst)))
                              (mloop (cdr xs) (if m (min m sh) sh)))
                            (mloop (cdr xs) m))))))
               (ranked (%c99-m2r-insert-sort-candidates eligible)))
          (let assign ((cs ranked) (sps scratch-pool) (cps callee-pool) (res '()))
            (if (null? cs)
                (reverse res)
                (let* ((off (caaar cs))
                       (kind (cadar (car cs)))
                       (fst (caddar (car cs)))
                       (lst (car (cdddar (car cs))))
                       (cnt (cdar cs)))
                  (cond
                    ((pair? sps)
                     (assign (cdr cs) (cdr sps) cps
                             (cons (list off (car sps) kind #f) res)))
                    ((and (pair? cps)
                          (>= cnt (if has-call? 3 4))
                          (or (not min-call-sh) (> off (- 0 min-call-sh)))
                          (and has-call?
                               (%c99-m2r-slot-spans-live-call? ivec n lbl-idx call-idxs fst lst off)))
                     (assign (cdr cs) sps (cdr cps)
                             (cons (list off (car cps) kind #t) res)))
                    (else
                     (assign (cdr cs) sps cps res))))))))))

(define (%c99-m2r-promote-leaf-slots insts)
  (let* ((has-call?
          (let loop ((xs insts))
            (and (pair? xs) (or (%c99-m2r-call-inst? (car xs)) (loop (cdr xs))))))
         (has-raw-or-rt?
          (or (braun-cfg-has-returns-twice? (list (cons 'blocks (list (cons 'entry insts)))))
              (let loop ((xs insts))
                (and (pair? xs)
                     (or (and (pair? (car xs)) (eq? (caar xs) '%raw-asm))
                         (loop (cdr xs))))))))
    (if (or has-raw-or-rt? (not (car *lir-c99-m2r-first-iter*)))
        insts
        (let* ((scratch-pool (if has-call? '() (%c99-m2r-free-scratch-pool insts)))
               (callee-pool (%c99-m2r-free-callee-pool insts)))
          (if (and (null? scratch-pool) (null? callee-pool))
              insts
              (let ((slot-map (%c99-m2r-find-leaf-slot-map insts scratch-pool callee-pool has-call?)))
                (if (null? slot-map)
                    insts
                    (let* ((callee-saves
                            (let collect ((sm slot-map) (acc '()))
                              (if (null? sm)
                                  (reverse acc)
                                  (if (list-ref (car sm) 3)
                                      (collect (cdr sm) (cons (list '%store '%sp (caar sm) (cadar sm)) acc))
                                      (collect (cdr sm) acc)))))
                           (callee-restores
                            (let collect ((sm slot-map) (acc '()))
                              (if (null? sm)
                                  acc
                                  (if (list-ref (car sm) 3)
                                      (collect (cdr sm) (cons (list '%load (cadar sm) '%sp (caar sm)) acc))
                                      (collect (cdr sm) acc)))))
                           (rewritten
                            (let loop ((xs insts) (acc '()))
                              (if (null? xs)
                                  (reverse acc)
                                  (let* ((inst (car xs))
                                         (ld (%c99-m2r-match-rsp-load inst))
                                         (st (%c99-m2r-match-rsp-store inst)))
                                    (cond
                                      ((and (pair? inst) (memq (car inst) '(%return %ret))
                                            (pair? callee-restores))
                                       (loop (cdr xs)
                                             (cons inst (append callee-restores acc))))
                                      ((and ld (assv (cadr ld) slot-map))
                                       => (lambda (slot)
                                            (let ((dst (car ld))
                                                  (preg (cadr slot)))
                                              (loop (cdr xs)
                                                    (if (eq? dst preg)
                                                        acc
                                                        (cons (list '%mov dst preg) acc))))))
                                      ((and st (assv (car st) slot-map))
                                       => (lambda (slot)
                                            (let* ((preg (cadr slot))
                                                   (kind (caddr slot))
                                                   (src (cadddr st))
                                                   (new-inst
                                                    (cond
                                                      ((integer? src)
                                                       (list '%mov preg (%c99-m2r-norm-int kind src)))
                                                      ((eq? kind 'i64)
                                                       (if (eq? preg src) #f (list '%mov preg src)))
                                                      ((memq kind '(i8 i16 i32))
                                                       (list '%sext kind preg src))
                                                      (else
                                                       (list '%zext kind preg src)))))
                                              (loop (cdr xs)
                                                    (if new-inst (cons new-inst acc) acc)))))
                                      (else
                                       (loop (cdr xs) (cons inst acc)))))))))
                      (if (null? callee-saves)
                          rewritten
                          (append callee-saves rewritten))))))))))

(define (%c99-m2r-inst-reads-any-reg? inst regs)
  ;; Over-approximation: check if any symbol in regs appears in rhs operands or implicit uses
  (if (not (pair? inst))
      #f
      (let ((op (car inst)))
        (or (and (memq op '(%cqo %idiv %udiv %urem))
                 (or (memq '%ret regs) (memq '%arg2 regs)))
            (and (memq op '(%shl %shr %sar))
                 (= (length inst) 3)
                 (not (integer? (caddr inst)))
                 (memq '%arg3 regs))
            (and (memq op '(%return))
                 (or (memq '%ret regs)
                     (memq '%arg2 regs)
                     (memq '%f0 regs)
                     (memq '%f1 regs)))
            (let loop ((rs regs))
              (if (null? rs)
                  #f
                  (if (%c99-m2r-tree-has? inst (car rs))
                      #t
                      (loop (cdr rs)))))))))

(define (%c99-m2r-slot-env-kill-overlap env off w)
  (let ((hi (+ off w)))
    (let loop ((xs env) (acc '()))
      (if (null? xs)
          (reverse acc)
          (let* ((e (car xs))
                 (eo (list-ref e 0))
                 (ew (list-ref e 1)))
            (if (%c99-m2r-intervals-overlap? off hi eo (+ eo ew))
                (loop (cdr xs) acc)
                (loop (cdr xs) (cons e acc))))))))

(define (%c99-m2r-slot-env-kill-reg env reg)
  (let loop ((xs env) (acc '()))
    (if (null? xs)
        (reverse acc)
        (let* ((e (car xs))
               (val (list-ref e 3)))
          (if (and (memq (car val) '(reg loaded-reg freg))
                   (lir-reg-aliases? (cdr val) reg))
              (loop (cdr xs) acc)
              (loop (cdr xs) (cons e acc)))))))

(define (%c99-m2r-slot-env-kill-caller-regs env keep-consts?)
  (let loop ((xs env) (acc '()))
    (if (null? xs)
        (reverse acc)
        (let* ((e (car xs))
               (val (list-ref e 3)))
          (cond
            ((eq? (car val) 'const)
             (if keep-consts?
                 (loop (cdr xs) (cons e acc))
                 (loop (cdr xs) acc)))
            ((and (memq (car val) '(reg loaded-reg)) (not (%c99-m2r-caller-saved? (cdr val))))
             (loop (cdr xs) (cons e acc)))
            (else
             (loop (cdr xs) acc)))))))

(define (%c99-m2r-reg-env-kill env inst)
  (let loop ((xs env) (acc '()))
    (if (null? xs)
        (reverse acc)
        (let* ((r (caar xs))
               (val (cdar xs)))
          (if (or (lir-inst-defines-reg? inst r)
                  (and (eq? (car val) 'reg) (lir-inst-defines-reg? inst (cdr val))))
              (loop (cdr xs) acc)
              (loop (cdr xs) (cons (car xs) acc)))))))

(define (%c99-m2r-compute-escape-floor insts)
  ;; Returns 'all if returns-twice or unanalyzable %rsp escape exists;
  ;; otherwise returns min_escaped_off <= 0 (0 if no negative %rsp leas exist).
  (if (braun-cfg-has-returns-twice? (list (cons 'blocks (list (cons 'entry insts)))))
      'all
      (let loop ((xs insts) (min-off 0))
        (if (null? xs)
            min-off
            (let ((inst (car xs))
                  (nxt (and (pair? (cdr xs)) (cadr xs))))
              (if (not (%c99-m2r-rsp-escape-inst? inst))
                  (loop (cdr xs) min-off)
                  (let ((lea-off (%c99-m2r-rsp-lea-offset inst nxt)))
                    (if lea-off
                        (loop (cddr xs) (min min-off lea-off))
                        'all))))))))

(define (%c99-m2r-slot-escaped? off width esc-floor)
  (cond
    ((eq? esc-floor 'all) #t)
    ((>= esc-floor 0) #f)
    (else (> (+ off width) esc-floor))))

(define (%c99-m2r-slot-env-drop-escaped env esc-floor)
  (cond
    ((eq? esc-floor 'all) '())
    ((>= esc-floor 0) env)
    (else
     (let loop ((xs env) (acc '()))
       (if (null? xs)
           (reverse acc)
           (let ((e (car xs)))
             (if (%c99-m2r-slot-escaped? (list-ref e 0) (list-ref e 1) esc-floor)
                 (loop (cdr xs) acc)
                 (loop (cdr xs) (cons e acc)))))))))

(define (%c99-m2r-forward-blocks insts)
  (let* ((esc-floor (%c99-m2r-compute-escape-floor insts))
         (has-rt? (braun-cfg-has-returns-twice? (list (cons 'blocks (list (cons 'entry insts)))))))
    (let loop ((xs insts) (slot-env '()) (reg-env '()) (acc '()))
      (if (null? xs)
          (reverse acc)
          (let ((inst (car xs)))
            (if (not (pair? inst))
                (loop (cdr xs) '() '() (cons inst acc))
                (let ((op (car inst))
                      (ld (%c99-m2r-match-rsp-load inst))
                      (st (%c99-m2r-match-rsp-store inst)))
                  (cond
                    ;; 1. Block terminators / labels reset intrablock state
                    ((or (lir-label-inst? inst)
                         (lir-inst-terminates-block? inst))
                     (loop (cdr xs) '() '() (cons inst acc)))

                    ;; 2. Calls preserve non-escaped constant/callee-saved stack slots when no setjmp
                    ((%c99-m2r-call-inst? inst)
                     (loop (cdr xs)
                           (if has-rt?
                               '()
                               (%c99-m2r-slot-env-drop-escaped
                                (%c99-m2r-slot-env-kill-caller-regs slot-env #t)
                                esc-floor))
                           '()
                           (cons inst acc)))

                    ;; 3. Other memory barriers reset everything
                    ((lir-inst-memory-barrier? inst)
                     (loop (cdr xs) '() '() (cons inst acc)))

                    ;; 4. Store to negative %rsp slot
                    ((and st (< (car st) 0))
                     (let* ((off (car st))
                            (w (cadr st))
                            (skind (caddr st))
                            (src (cadddr st))
                            (s-env0 (%c99-m2r-slot-env-kill-overlap slot-env off w))
                            (s-val (cond
                                     ((integer? src)
                                      (if (memq skind '(f32 f64))
                                          #f
                                          (let ((c-k (%c99-m2r-canon-int-kind skind)))
                                            (cons 'const (if c-k (%c99-m2r-norm-int c-k src) src)))))
                                     ((%c99-m2r-reg? src)
                                      (let ((r-hit (assq src reg-env)))
                                        (if (and r-hit (eq? (car (cdr r-hit)) 'const))
                                            (let ((c-k (%c99-m2r-canon-int-kind skind)))
                                              (cons 'const (if c-k
                                                               (%c99-m2r-norm-int c-k (cdr (cdr r-hit)))
                                                               (cdr (cdr r-hit)))))
                                            (if r-hit (cdr r-hit) (cons 'reg src)))))
                                     ((and (memq skind '(f32 f64)) (lir-float-register? src))
                                      (cons 'freg src))
                                     (else #f)))
                            (s-env1 (if s-val
                                        (cons (list off w skind s-val) s-env0)
                                        s-env0)))
                       (loop (cdr xs) s-env1 reg-env (cons inst acc))))

                    ;; 5. Store to non-%rsp memory only aliases slots in [esc-floor, 0)
                    ((memq op '(%store %store-byte %store-typed))
                     (loop (cdr xs)
                           (%c99-m2r-slot-env-drop-escaped slot-env esc-floor)
                           reg-env
                           (cons inst acc)))

                    ;; 6. Load from negative %rsp slot
                    ((and ld (< (cadr ld) 0))
                     (let* ((dst (car ld))
                            (off (cadr ld))
                            (w (caddr ld))
                            (lkind (cadddr ld))
                            (l-c-kind (%c99-m2r-canon-int-kind lkind))
                            (hit (assv off slot-env))
                            (forwarded-inst
                             (if (and hit (= (list-ref hit 1) w))
                                 (let ((skind (list-ref hit 2))
                                       (vdesc (list-ref hit 3)))
                                   (cond
                                     ((and l-c-kind (not (memq skind '(f32 f64))) (eq? (car vdesc) 'const))
                                      (list '%mov dst (%c99-m2r-norm-int l-c-kind (cdr vdesc))))
                                     ((and l-c-kind (not (memq skind '(f32 f64))) (memq (car vdesc) '(reg loaded-reg)))
                                      (let ((sreg (cdr vdesc))
                                            (s-c-kind (%c99-m2r-canon-int-kind skind))
                                            (already-ext? (eq? (car vdesc) 'loaded-reg)))
                                        (cond
                                          ((or (= w 8)
                                               (and already-ext? (eq? s-c-kind l-c-kind)))
                                           (list '%mov dst sreg))
                                          ((memq l-c-kind '(i8 i16 i32))
                                           (list '%sext l-c-kind dst sreg))
                                          ((memq l-c-kind '(u8 u16 u32))
                                           (list '%zext l-c-kind dst sreg))
                                          (else #f))))
                                     ((and (memq lkind '(f32 f64)) (eq? lkind skind) (eq? (car vdesc) 'freg))
                                      (list '%fmov dst (cdr vdesc)))
                                     (else #f)))
                                 #f))
                            (emit-i (or forwarded-inst inst))
                            (r-env1 (%c99-m2r-reg-env-kill reg-env emit-i))
                            (s-env1
                             (let loop-kill ((rs (%c99-m2r-all-kill-regs)) (se slot-env))
                               (if (null? rs)
                                   se
                                   (loop-kill (cdr rs)
                                              (if (lir-inst-defines-reg? emit-i (car rs))
                                                  (%c99-m2r-slot-env-kill-reg se (car rs))
                                                  se)))))
                            (r-env2 (cond
                                      ((and (pair? emit-i) (eq? (car emit-i) '%mov) (= (length emit-i) 3)
                                            (%c99-m2r-reg? (cadr emit-i)) (integer? (caddr emit-i)))
                                       (cons (cons (cadr emit-i) (cons 'const (caddr emit-i))) r-env1))
                                      ((and (pair? emit-i) (eq? (car emit-i) '%mov) (= (length emit-i) 3)
                                            (%c99-m2r-reg? (cadr emit-i)) (%c99-m2r-reg? (caddr emit-i)))
                                       (let ((rh (assq (caddr emit-i) r-env1)))
                                         (if (and rh (eq? (car (cdr rh)) 'const))
                                             (cons (cons (cadr emit-i) (cdr rh)) r-env1)
                                             r-env1)))
                                      (else r-env1)))
                            (s-env2 (cond
                                      ((and (not forwarded-inst) l-c-kind (%c99-m2r-reg? dst))
                                       (cons (list off w lkind (cons 'loaded-reg dst))
                                             (%c99-m2r-slot-env-kill-overlap s-env1 off w)))
                                      ((and (not forwarded-inst) (memq lkind '(f32 f64)) (lir-float-register? dst))
                                       (cons (list off w lkind (cons 'freg dst))
                                             (%c99-m2r-slot-env-kill-overlap s-env1 off w)))
                                      (else s-env1))))
                       (loop (cdr xs)
                             s-env2
                             r-env2
                             (if (and (memq (car emit-i) '(%mov %fmov)) (eq? (cadr emit-i) (caddr emit-i)))
                                 acc
                                 (cons emit-i acc)))))

                    ;; 7. Any other instruction: propagate reg-env & kill overwritten regs
                    (else
                     (let* ((r-env1 (%c99-m2r-reg-env-kill reg-env inst))
                            (s-env1
                             (let loop-kill ((rs (%c99-m2r-all-kill-regs)) (se slot-env))
                               (if (null? rs)
                                   se
                                   (loop-kill (cdr rs)
                                              (if (lir-inst-defines-reg? inst (car rs))
                                                  (%c99-m2r-slot-env-kill-reg se (car rs))
                                                  se)))))
                            (r-env2
                             (cond
                               ((and (eq? op '%mov) (= (length inst) 3)
                                     (%c99-m2r-reg? (cadr inst)) (integer? (caddr inst)))
                                (cons (cons (cadr inst) (cons 'const (caddr inst))) r-env1))
                               ((and (eq? op '%mov) (= (length inst) 3)
                                     (%c99-m2r-reg? (cadr inst)) (%c99-m2r-reg? (caddr inst)))
                                (let ((rh (assq (caddr inst) reg-env)))
                                  (if (and rh (not (eq? (cadr inst) (caddr inst))))
                                      (if (eq? (car (cdr rh)) 'const)
                                          (cons (cons (cadr inst) (cdr rh)) r-env1)
                                          r-env1)
                                      r-env1)))
                               (else r-env1)))
                            ;; If %mov reg1 reg2 where reg2 holds a constant in reg-env, replace with (%mov reg1 imm)!
                            (final-inst
                             (if (and (eq? op '%mov) (= (length inst) 3)
                                      (%c99-m2r-reg? (cadr inst)) (%c99-m2r-reg? (caddr inst)))
                                 (let ((rh (assq (caddr inst) reg-env)))
                                   (if (and rh (eq? (car (cdr rh)) 'const))
                                       (list '%mov (cadr inst) (cdr (cdr rh)))
                                       inst))
                                 inst)))
                       (loop (cdr xs) s-env1 r-env2 (cons final-inst acc))))))))))
    ))

(define (%c99-m2r-elim-dead-stores-intra-block insts)
  (let* ((esc-floor (%c99-m2r-compute-escape-floor insts)))
    (let loop ((xs (reverse insts)) (dead-ivs '()) (acc '()))
      (if (null? xs)
          acc
          (let* ((inst (car xs))
                 (ld (%c99-m2r-match-rsp-load inst))
                 (st (%c99-m2r-match-rsp-store inst)))
            (cond
              ((or (not (pair? inst))
                   (lir-label-inst? inst)
                   (lir-inst-terminates-block? inst))
               (loop (cdr xs) '() (cons inst acc)))
              ((%c99-m2r-call-inst? inst)
               ;; Outside the outgoing call frame, stores overwritten later in subsequent blocks
               ;; aren't tracked in intra-block DSE; reset dead-ivs at calls conservatively.
               (loop (cdr xs) '() (cons inst acc)))
              ((lir-inst-memory-barrier? inst)
               (loop (cdr xs) '() (cons inst acc)))
              ((and st (< (car st) 0) (<= (+ (car st) (cadr st)) 0))
               (let* ((off (car st))
                      (w (cadr st))
                      (hi (+ off w))
                      (subsumed? (lir-iv-subsumed? dead-ivs off hi)))
                 (if subsumed?
                     (loop (cdr xs) dead-ivs acc)
                     (loop (cdr xs) (lir-iv-insert dead-ivs off hi) (cons inst acc)))))
              ((and ld (< (cadr ld) 0))
               (let ((off (cadr ld))
                     (w (caddr ld)))
                 (loop (cdr xs) (lir-iv-remove dead-ivs off (+ off w)) (cons inst acc))))
              ((or (%c99-m2r-tree-has? inst '%load)
                   (and (pair? inst) (memq (car inst) '(%load-typed %load-byte-zx))))
               (let ((next-dead
                      (cond
                        ((eq? esc-floor 'all) '())
                        ((< esc-floor 0) (lir-iv-remove dead-ivs esc-floor 0))
                        (else dead-ivs))))
                 (loop (cdr xs) next-dead (cons inst acc))))
              (else
               (loop (cdr xs) dead-ivs (cons inst acc)))))))))

(define (c99-lir-mem2reg-function-body body)
  (if (or (null? body) (%c99-m2r-managed-or-unsafe-body? body))
      body
      (let* ((b1 (%c99-m2r-promote-leaf-slots body))
             (b2 (%c99-m2r-forward-blocks b1))
             (b3 (%c99-m2r-elim-dead-stores-intra-block b2)))
        (if (equal? b3 body) body b3))))

(define (%c99-m2r-transform-clause form)
  (if (not (pair? form))
      form
      (case (car form)
        ((%lir-function)
         (let ((new-clauses
                (map (lambda (sub)
                       (if (and (pair? sub) (eq? (car sub) 'body))
                           (let* ((old-b (cdr sub))
                                  (new-b (c99-lir-mem2reg-function-body old-b)))
                             (if (eq? new-b old-b) sub (cons 'body new-b)))
                           sub))
                     (cdr form))))
           (if (equal? new-clauses (cdr form))
               form
               (cons '%lir-function new-clauses))))
        ((%lir-main)
         (let ((new-clauses
                (map (lambda (sub)
                       (if (and (pair? sub) (eq? (car sub) 'body))
                           (let* ((old-b (cdr sub))
                                  (new-b (c99-lir-mem2reg-function-body old-b)))
                             (if (eq? new-b old-b) sub (cons 'body new-b)))
                           sub))
                     (cdr form))))
           (if (equal? new-clauses (cdr form))
               form
               (cons '%lir-main new-clauses))))
        ((%lir-functions)
         (let ((new-fns (map %c99-m2r-transform-clause (cdr form))))
           (if (equal? new-fns (cdr form))
               form
               (cons '%lir-functions new-fns))))
        (else form))))

(define (c99-lir-mem2reg-optimize ir)
  (let ((res
         (cond
           ((null? ir) '())
           ((and (pair? ir) (eq? (car ir) '%lir-program))
            (let ((new-body (map %c99-m2r-transform-clause (cdr ir))))
              (if (equal? new-body (cdr ir))
                  ir
                  (cons '%lir-program new-body))))
           ((pair? ir)
            (if (memq (car ir) '(%lir-function %lir-main))
                (%c99-m2r-transform-clause ir)
                (c99-lir-mem2reg-function-body ir)))
           (else ir))))
    (set-car! *lir-c99-m2r-first-iter* #f)
    res))

