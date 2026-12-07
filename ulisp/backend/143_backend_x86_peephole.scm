;;; =======================================================================
;;; ULisp Compiler Pass 143: Native x86-64 Machine Peephole Driver
;;; Conforms to DSN-33 Architecture Specification & Issues #596, #814, #1018
;;; Coordinates 143a (picopass rules), 143b (CF/dispatch), 143c (reg/mem/XMM)
;;; via fused Nanopass window rules and x86-post-peephole-insts.
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; Nanopass DSL Pass: x86-peephole-pass (fuse-window-rules)
;;; -----------------------------------------------------------------------

(define-pass x86-peephole-pass : L_asm_x86 (ir) -> L_asm_x86 ()
  (fuse-window-rules
    rule-x86-self-mov-elim
    rule-x86-roundtrip-mov-elim
    rule-x86-zero-xor
    rule-x86-and-cmp-zero-branch-fuse
    rule-x86-cmp-zero-to-test
    rule-x86-jump-next-label
    rule-x86-jcc-invert-next-label
    rule-x86-lea-optimize
    rule-x86-lea-add-fold
    rule-x86-lea-mem-disp-fuse
    rule-x86-str-lea-sub-fuse
    rule-x86-overflow-branch-fuse
    rule-x86-unreachable-dce
    rule-x86-jump-to-ret))

(define-pass x86-peephole-compact-pass : L_asm_x86 (ir) -> L_asm_x86 ()
  (fuse-window-rules
    rule-x86-lea-zero-or-inc-dec
    rule-x86-movzx-movsxd-elim
    rule-x86-redundant-movsxd-elim
    rule-x86-movsxd-mov-coalesce
    rule-x86-movsxd-test-shrink
    rule-x86-movzx-cmp-shrink
    rule-x86-nop-alu-elim
    rule-x86-mov-neg1-to-or
    rule-x86-add-sub-one-inc-dec
    rule-x86-dead-reg-coalesce))

(define (x86-str-contains? hay needle)
  (let ((hlen (string-length hay))
        (nlen (string-length needle)))
    (cond
      ((= nlen 0) #t)
      ((> nlen hlen) #f)
      (else
       (let loop ((i 0))
         (cond
           ((> (+ i nlen) hlen) #f)
           ((string=? (substring hay i (+ i nlen)) needle) #t)
           (else (loop (+ i 1)))))))))

(define (x86-internal-c99-dead-lbl? lbl)
  (let ((s (if (symbol? lbl) (symbol->string lbl) (if (string? lbl) lbl ""))))
    (and (or (string-starts-with? s ".L_c99_")
             (string-starts-with? s "L_c99_"))
         (not (string-starts-with? s ".L_c99_static_"))
         (not (string-starts-with? s ".L_c99_gvar_"))
         (not (string-starts-with? s ".L_c99_str_"))
         (not (string-starts-with? s ".L_c99_fp"))
         (not (string-starts-with? s ".L_c99_sw_"))
         (not (string-starts-with? s ".L_c99_u_"))
         (not (string=? s ".L_c99_tu_init")))))

(define (x86-lbl-ref-count counts lbl s)
  (let ((p (or (assq lbl counts) (assoc lbl counts) (assoc s counts))))
    (if p (cdr p) 0)))

(define (x86-jt-target? lbl s)
  (let loop ((jts (car *x86-switch-jump-tables*)))
    (if (null? jts)
        #f
        (let* ((jt (car jts))
               (targets (list-ref jt 2)))
          (if (or (eq? (list-ref jt 1) lbl)
                  (let tloop ((ts targets))
                    (and (pair? ts)
                         (let* ((t (car ts))
                                (ts-str (asm-label->str t)))
                           (or (eq? t lbl)
                               (string=? ts-str s)
                               (tloop (cdr ts)))))))
              #t
              (loop (cdr jts)))))))

(define (x86-raws-mention? raws s)
  (let loop ((rs raws))
    (cond
      ((null? rs) #f)
      ((x86-str-contains? (car rs) s) #t)
      (else (loop (cdr rs))))))

(define (x86-strip-dead-internal-labels-insts insts)
  (if (or (null? insts) (not (eq? (car *backend-gc-mode*) 'c-tu)))
      insts
      (let* ((refs (x86-collect-label-refs insts))
             (counts (car refs))
             (raws (cdr refs)))
        (let loop ((xs insts) (seen-entry? #f) (acc '()) (changed? #f))
          (if (null? xs)
              (if changed? (reverse acc) insts)
              (let ((i0 (car xs)) (r0 (cdr xs)))
                (if (and (pair? i0) (eq? (car i0) '%label) (= (length i0) 2))
                    (let* ((lbl (cadr i0))
                           (s (if (symbol? lbl) (symbol->string lbl) (if (string? lbl) lbl ""))))
                      (if (and seen-entry?
                               (x86-internal-c99-dead-lbl? lbl)
                               (= (x86-lbl-ref-count counts lbl s) 0)
                               (not (x86-jt-target? lbl s))
                               (not (x86-raws-mention? raws s)))
                          (loop r0 seen-entry? acc #t)
                          (loop r0 #t (cons i0 acc) changed?)))
                    (loop r0 seen-entry? (cons i0 acc) changed?))))))))

(define (x86-tco-direct-sym? sym-str)
  (let ((n (string-length sym-str)))
    (and (> n 0)
         (not (member sym-str '("setjmp" "_setjmp" "__ulisp_setjmp" "__ulisp_longjmp" "sigsetjmp"
                                "rax" "rbx" "rcx" "rdx" "rsi" "rdi" "rbp" "rsp"
                                "r8" "r9" "r10" "r11" "r12" "r13" "r14" "r15")))
         (let loop ((i 0))
           (if (>= i n)
               #t
               (let ((ch (string-ref sym-str i)))
                 (if (or (char=? ch #\space) (char=? ch #\[) (char=? ch #\*))
                     #f
                     (loop (+ i 1)))))))))

(define (x86-tco-callee-pop? inst)
  (and (pair? inst) (eq? (car inst) 'pop) (= (length inst) 2)
       (memq (x86-asm-reg->sym (cadr inst)) '(rbx rbp r12 r13 r14 r15))))

(define (x86-tco-collect-epilogues insts)
  (let loop ((xs insts) (acc '()))
    (if (null? xs)
        acc
        (let ((i0 (car xs)) (r0 (cdr xs)))
          (if (and (pair? i0) (eq? (car i0) '%label) (= (length i0) 2))
              (let scan ((rem r0) (pops '()) (cnt 0))
                (cond
                  ((and (pair? rem) (pair? (car rem)) (eq? (caar rem) '%loc))
                   (scan (cdr rem) pops cnt))
                  ((and (<= cnt 6) (pair? rem) (x86-tco-callee-pop? (car rem)))
                   (scan (cdr rem) (cons (car rem) pops) (+ cnt 1)))
                  ((and (pair? rem) (pair? (car rem)) (eq? (caar rem) 'ret))
                   (loop r0 (cons (cons (cadr i0) pops) acc)))
                  (else (loop r0 acc))))
              (loop r0 acc))))))

(define (x86-tco-epilogue-pops lbl lbl-tails)
  (let ((p (or (assq lbl lbl-tails) (assoc lbl lbl-tails))))
    (if p p #f)))

(define (x86-tco-no-frame-insts insts)
  (if (or (null? insts) (not (eq? (car *backend-gc-mode*) 'c-tu)))
      insts
      (let ((lbl-tails (x86-tco-collect-epilogues insts)))
        (let loop ((xs insts) (acc '()) (changed? #f))
          (if (null? xs)
              (if changed? (reverse acc) insts)
              (let ((i0 (car xs)) (r0 (cdr xs)))
                (if (and (pair? i0) (eq? (car i0) '%raw-asm) (string? (cadr i0))
                         (string-starts-with? (cadr i0) "    call ")
                         (x86-tco-direct-sym? (substring (cadr i0) 9 (string-length (cadr i0)))))
                    (let ((sym (substring (cadr i0) 9 (string-length (cadr i0)))))
                      (if (and (pair? r0) (pair? (car r0)) (eq? (caar r0) 'jmp) (= (length (car r0)) 2))
                          (let ((ep (x86-tco-epilogue-pops (cadar r0) lbl-tails)))
                            (if (and ep (<= (length (cdr ep)) 6))
                                (loop (cdr r0)
                                      (cons (list '%raw-asm (string-append "    jmp " sym))
                                            (append (cdr ep) acc))
                                      #t)
                                (loop r0 (cons i0 acc) changed?)))
                          (let scan ((rem r0) (pops '()) (cnt 0) (keep-from #f))
                            (cond
                              ((and (pair? rem) (pair? (car rem)) (eq? (caar rem) '%loc))
                               (scan (cdr rem) pops cnt keep-from))
                              ((and (pair? rem) (pair? (car rem)) (eq? (caar rem) '%label))
                               (scan (cdr rem) pops cnt (or keep-from rem)))
                              ((and (<= cnt 6) (pair? rem) (x86-tco-callee-pop? (car rem)))
                               (scan (cdr rem) (cons (car rem) pops) (+ cnt 1) keep-from))
                              ((and (pair? rem) (pair? (car rem)) (eq? (caar rem) 'ret))
                               (loop (if keep-from keep-from (cdr rem))
                                     (cons (list '%raw-asm (string-append "    jmp " sym))
                                           (append pops acc))
                                     #t))
                              (else (loop r0 (cons i0 acc) changed?))))))
                    (loop r0 (cons i0 acc) changed?))))))))

(define (x86-align-reg-canon64 sym)
  (or (x86-asm-reg-canon64 sym)
      (case (x86-asm-reg->sym sym)
        ((ax) 'rax) ((bx) 'rbx) ((cx) 'rcx) ((dx) 'rdx)
        ((si) 'rsi) ((di) 'rdi) ((bp) 'rbp) ((sp) 'rsp)
        ((r8w) 'r8) ((r9w) 'r9) ((r10w) 'r10) ((r11w) 'r11)
        ((r12w) 'r12) ((r13w) 'r13) ((r14w) 'r14) ((r15w) 'r15)
        (else #f))))

(define (x86-align-raw-mentions? s target-r64)
  (let ((n (string-length s)))
    (let loop ((i 0))
      (if (>= i n)
          #f
          (if (x86-asm-word-char? (string-ref s i))
              (let end ((j (+ i 1)))
                (if (and (< j n) (x86-asm-word-char? (string-ref s j)))
                    (end (+ j 1))
                    (let* ((tok (string->symbol (substring s i j)))
                           (canon (x86-align-reg-canon64 tok)))
                      (if (or (eq? canon target-r64) (eq? canon 'rsp))
                          #t
                          (loop j)))))
              (loop (+ i 1)))))))

(define (x86-align-tree-mentions? x r64)
  (cond
    ((symbol? x) (let ((c (x86-align-reg-canon64 x))) (or (eq? c r64) (eq? c 'rsp))))
    ((pair? x) (or (x86-align-tree-mentions? (car x) r64)
                   (x86-align-tree-mentions? (cdr x) r64)))
    (else #f)))

(define (x86-align-next-is-ret-or-jmp? rem)
  (let loop ((xs rem))
    (cond
      ((null? xs) #f)
      ((and (pair? (car xs)) (eq? (caar xs) '%loc))
       (loop (cdr xs)))
      ((pair? (car xs))
       (let ((nx (car xs)))
         (or (eq? (car nx) 'ret)
             (eq? (car nx) 'jmp)
             (and (eq? (car nx) '%raw-asm) (string? (cadr nx))
                  (string-starts-with? (cadr nx) "    jmp ")))))
      (else #f))))

(define (x86-align-header-directive? inst)
  (and (pair? inst)
       (or (x86-asm-meta-boundary? inst)
           (memq (car inst) '(%globl %type %align))
           (and (eq? (car inst) '%raw-asm)
                (pair? (cdr inst))
                (string? (cadr inst))
                (or (string-starts-with? (cadr inst) "    .")
                    (string-starts-with? (cadr inst) "."))))))

(define (x86-strip-unused-align-push-insts insts)
  (if (or (null? insts) (not (eq? (car *backend-gc-mode*) 'c-tu)))
      insts
      (let skip-head ((xs insts) (hd '()))
        (cond
          ((null? xs) insts)
          ((x86-align-header-directive? (car xs))
           (skip-head (cdr xs) (cons (car xs) hd)))
          (else
           (let collect-p ((rem xs) (pushed '()) (pregs '()))
             (if (and (pair? rem) (pair? (car rem)) (eq? (caar rem) 'push) (= (length (car rem)) 2)
                      (memq (x86-asm-reg-canon64 (cadar rem)) '(rbx rbp r12 r13 r14 r15))
                      (< (length pushed) 8))
                 (collect-p (cdr rem)
                            (cons (car rem) pushed)
                            (cons (x86-asm-reg-canon64 (cadar rem)) pregs))
                 (if (null? pushed)
                     insts
                     (let* ((r64 (car pregs))
                            (earlier-regs (cdr pregs))
                            (kept-pushed (reverse (cdr pushed)))
                            (body rem)
                            (ok?
                             (and (not (memq r64 earlier-regs))
                                  (let scan ((srem body))
                                    (if (null? srem)
                                        #t
                                        (let ((inst (car srem)))
                                          (cond
                                            ((not (pair? inst)) #f)
                                            ((x86-align-header-directive? inst) (scan (cdr srem)))
                                            ((eq? (car inst) 'call) #f)
                                            ((eq? (car inst) 'push) #f)
                                            ((eq? (car inst) 'pop)
                                             (let ep ((ep-rem srem) (er pregs))
                                               (cond
                                                 ((null? er)
                                                  (and (x86-align-next-is-ret-or-jmp? ep-rem)
                                                       (scan ep-rem)))
                                                 ((and (pair? ep-rem) (pair? (car ep-rem)) (eq? (caar ep-rem) '%loc))
                                                  (ep (cdr ep-rem) er))
                                                 ((and (pair? ep-rem) (pair? (car ep-rem)) (eq? (caar ep-rem) 'pop)
                                                       (= (length (car ep-rem)) 2)
                                                       (eq? (x86-asm-reg-canon64 (cadar ep-rem)) (car er)))
                                                  (ep (cdr ep-rem) (cdr er)))
                                                 (else #f))))
                                            ((eq? (car inst) '%raw-asm)
                                             (let ((s (and (pair? (cdr inst)) (cadr inst))))
                                               (and (string? s)
                                                    (not (x86-str-contains? s "call "))
                                                    (not (x86-str-contains? s "push "))
                                                    (not (x86-str-contains? s "pop "))
                                                    (not (x86-str-contains? s "rsp"))
                                                    (not (x86-str-contains? s "esp"))
                                                    (not (x86-align-raw-mentions? s r64))
                                                    (scan (cdr srem)))))
                                            (else
                                             (and (not (x86-align-tree-mentions? (cdr inst) r64))
                                                  (not (x86-align-tree-mentions? (cdr inst) 'rsp))
                                                  (not (x86-sw-tree-has-sym? (cdr inst) '%stack))
                                                  (scan (cdr srem)))))))))))
                       (if (not ok?)
                           insts
                           (let rebuild ((rrem body) (out (append (reverse kept-pushed) hd)))
                             (if (null? rrem)
                                 (reverse out)
                                 (let ((inst (car rrem)))
                                   (if (and (pair? inst) (eq? (car inst) 'pop) (= (length inst) 2)
                                            (eq? (x86-asm-reg-canon64 (cadr inst)) r64))
                                       (rebuild (cdr rrem) out)
                                       (rebuild (cdr rrem) (cons inst out))))))))))))))))

(define *x86-sw-id* (cons 0 '()))

(define (x86-sw-next-lbl!)
  (let ((n (+ (car *x86-sw-id*) 1)))
    (set-car! *x86-sw-id* n)
    (string->symbol (string-append ".L_c99_sw_" (number->string n)))))

(define (x86-sw-reg32 r64)
  (case r64
    ((rax) 'eax) ((rcx) 'ecx) ((rdx) 'edx) ((rbx) 'ebx)
    ((rsp) 'esp) ((rbp) 'ebp) ((rsi) 'esi) ((rdi) 'edi)
    ((r8) 'r8d) ((r9) 'r9d) ((r10) 'r10d) ((r11) 'r11d)
    ((r12) 'r12d) ((r13) 'r13d) ((r14) 'r14d) ((r15) 'r15d)
    (else #f)))

(define (x86-sw-reg16 r64)
  (case r64
    ((rax) 'ax) ((rcx) 'cx) ((rdx) 'dx) ((rbx) 'bx)
    ((rsp) 'sp) ((rbp) 'bp) ((rsi) 'si) ((rdi) 'di)
    ((r8) 'r8w) ((r9) 'r9w) ((r10) 'r10w) ((r11) 'r11w)
    ((r12) 'r12w) ((r13) 'r13w) ((r14) 'r14w) ((r15) 'r15w)
    (else #f)))

(define (x86-sw-reg8 r64)
  (case r64
    ((rax) 'al) ((rcx) 'cl) ((rdx) 'dl) ((rbx) 'bl)
    ((rsp) 'spl) ((rbp) 'bpl) ((rsi) 'sil) ((rdi) 'dil)
    ((r8) 'r8b) ((r9) 'r9b) ((r10) 'r10b) ((r11) 'r11b)
    ((r12) 'r12b) ((r13) 'r13b) ((r14) 'r14b) ((r15) 'r15b)
    (else #f)))

(define (x86-sw-callee64? r64)
  (and (memq r64 '(rbx rbp r12 r13 r14 r15)) #t))

(define (x86-sw-caller64? r64)
  (and (memq r64 '(rax rcx rdx rsi rdi r8 r9 r10 r11)) #t))

(define (x86-sw-build-token-map amap)
  ;; amap entry: (r_cs64 r_dst64 64/32)
  (let loop ((xs amap) (acc '()))
    (if (null? xs)
        acc
        (let* ((e (car xs))
               (rc (car e))
               (rd (cadr e))
               (w (caddr e))
               (r32c (x86-sw-reg32 rc))
               (r32d (x86-sw-reg32 rd))
               (r16c (x86-sw-reg16 rc))
               (r16d (x86-sw-reg16 rd))
               (r8c (x86-sw-reg8 rc))
               (r8d (x86-sw-reg8 rd))
               (a1 (if (and r32c r32d) (cons (cons r32c r32d) acc) acc))
               (a2 (if (= w 64) (cons (cons rc rd) a1) a1))
               (a3 (if (and (= w 64) r16c r16d) (cons (cons r16c r16d) a2) a2))
               (a4 (if (and (= w 64) r8c r8d) (cons (cons r8c r8d) a3) a3)))
          (loop (cdr xs) a4)))))

(define (x86-sw-subst-raw-str s tmap)
  (let ((n (string-length s)))
    (let loop ((i 0) (parts '()))
      (if (>= i n)
          (let cat ((ps (reverse parts)) (out ""))
            (if (null? ps)
                out
                (cat (cdr ps) (string-append out (car ps)))))
          (if (x86-asm-word-char? (string-ref s i))
              (let end ((j (+ i 1)))
                (if (and (< j n) (x86-asm-word-char? (string-ref s j)))
                    (end (+ j 1))
                    (let* ((w (substring s i j))
                           (hit (assq (string->symbol w) tmap)))
                      (loop j (cons (if hit (symbol->string (cdr hit)) w) parts)))))
              (let nonw ((j (+ i 1)))
                (if (and (< j n) (not (x86-asm-word-char? (string-ref s j))))
                    (nonw (+ j 1))
                    (loop j (cons (substring s i j) parts)))))))))

(define (x86-sw-subst-tree x tmap)
  (cond
    ((symbol? x) (let ((hit (assq x tmap))) (if hit (cdr hit) x)))
    ((pair? x) (cons (x86-sw-subst-tree (car x) tmap) (x86-sw-subst-tree (cdr x) tmap)))
    (else x)))

(define (x86-sw-subst-inst inst amap)
  (if (null? amap)
      inst
      (let ((tmap (x86-sw-build-token-map amap)))
        (if (and (pair? inst) (eq? (car inst) '%raw-asm) (string? (cadr inst)))
            (list '%raw-asm (x86-sw-subst-raw-str (cadr inst) tmap))
            (cons (car inst) (x86-sw-subst-tree (cdr inst) tmap))))))

(define (x86-sw-tree-mentions? x r64)
  (cond
    ((symbol? x) (eq? (x86-align-reg-canon64 x) r64))
    ((pair? x) (or (x86-sw-tree-mentions? (car x) r64)
                   (x86-sw-tree-mentions? (cdr x) r64)))
    (else #f)))

(define (x86-sw-tree-has-sym? x sym)
  (cond
    ((symbol? x) (eq? x sym))
    ((pair? x) (or (x86-sw-tree-has-sym? (car x) sym)
                   (x86-sw-tree-has-sym? (cdr x) sym)))
    (else #f)))

(define (x86-sw-inst-uses-any-canon? inst canon-regs)
  (let check ((rs canon-regs))
    (and (pair? rs)
         (or (x86-sw-tree-mentions? inst (car rs))
             (and (pair? inst) (eq? (car inst) '%raw-asm) (string? (cadr inst))
                  (x86-raw-asm-mentions-reg? (cadr inst) (car rs)))
             (check (cdr rs))))))

(define (x86-sw-inst-mentions-rsp? inst)
  (or (x86-sw-inst-uses-any-canon? inst '(rsp))
      (x86-sw-tree-has-sym? inst '%stack)))

(define (x86-sw-body-mentions-rsp? body)
  (let loop ((bs body))
    (and (pair? bs)
         (or (x86-sw-inst-mentions-rsp? (car bs))
             (loop (cdr bs))))))

(define (x86-sw-mem-opnd? opnd)
  (and (pair? opnd)
       (memq (car opnd) '(%mem %disp %stack mem))))

(define (x86-sw-rsp-mem-opnd? opnd)
  (and (pair? opnd)
       (or (eq? (car opnd) '%stack)
           (and (memq (car opnd) '(%mem mem))
                (pair? (cdr opnd))
                (eq? (x86-asm-reg-canon64 (cadr opnd)) 'rsp))
           (and (eq? (car opnd) '%disp)
                (pair? (cdr opnd))
                (pair? (cddr opnd))
                (eq? (x86-asm-reg-canon64 (caddr opnd)) 'rsp)))))

(define (x86-sw-raw-dest-and-rhs s)
  ;; Parses "    op lhs, rhs" for allowed pure read/ALU ops; returns (op lhs rhs) or #f.
  (let loop ((prefixes '("    mov " "    lea " "    movsx " "    movsxd " "    movzx "
                         "    add " "    sub " "    and " "    or " "    xor "
                         "    shl " "    shr " "    sar " "    cmp " "    test ")))
    (if (null? prefixes)
        #f
        (let ((p (x86-raw-asm-split-lhs-rhs s (car prefixes))))
          (if p
              (list (car prefixes) (car p) (cdr p))
              (loop (cdr prefixes)))))))

(define (x86-sw-analyze-write-inst inst)
  ;; For pure/load instructions, returns (list kind dst-sym src-rhs is-cmp? width) or #f.
  ;; kind is 'reg-write or 'cmp
  (cond
    ((not (pair? inst)) #f)
    ((and (eq? (car inst) 'mov) (= (length inst) 3)
          (x86-sw-mem-opnd? (cadr inst))
          (not (x86-sw-inst-mentions-rsp? inst)))
     (list 'mem-store #f #f #f 64))
    ((and (eq? (car inst) 'mov) (= (length inst) 3)
          (x86-asm-gpr64-32? (cadr inst))
          (x86-sw-rsp-mem-opnd? (caddr inst)))
     (let* ((d (cadr inst))
            (w (if (eq? d (x86-sw-reg32 (x86-asm-reg-canon64 d))) 32 64)))
       (list 'stk-load d (caddr inst) #f w)))
    ((and (memq (car inst) '(cmp test)) (= (length inst) 3)
          (not (x86-sw-mem-opnd? (cadr inst)))
          (not (x86-sw-inst-mentions-rsp? inst)))
     (list 'cmp #f #f #t 64))
    ((and (memq (car inst) '(mov lea add sub and or xor shl shr sar movzx movsx movsxd))
          (>= (length inst) 3)
          (x86-asm-gpr64-32? (cadr inst))
          (not (x86-sw-inst-mentions-rsp? inst)))
     (let* ((d (cadr inst))
            (d32 (x86-sw-reg32 (x86-asm-reg-canon64 d)))
            (w (if (eq? d d32) 32 64)))
       (list 'reg-write d (caddr inst) #f w)))
    ((and (memq (car inst) '(inc dec)) (= (length inst) 2)
          (x86-asm-gpr64-32? (cadr inst))
          (not (eq? (x86-asm-reg-canon64 (cadr inst)) 'rsp)))
     (let* ((d (cadr inst))
            (d32 (x86-sw-reg32 (x86-asm-reg-canon64 d)))
            (w (if (eq? d d32) 32 64)))
       (list 'reg-write d d #f w)))
    ((and (eq? (car inst) '%raw-asm) (string? (cadr inst)))
     (let* ((s (cadr inst))
            (parsed (x86-sw-raw-dest-and-rhs s)))
       (if (not parsed)
           #f
           (let ((pfx (car parsed)) (lhs (cadr parsed)) (rhs (caddr parsed)))
             (cond
               ((or (string=? pfx "    cmp ") (string=? pfx "    test "))
                (and (not (x86-raw-asm-mentions-reg? s 'rsp))
                     (list 'cmp #f #f #t 64)))
               ((and (string=? pfx "    mov ")
                     (x86-str-contains? lhs "[")
                     (not (x86-raw-asm-mentions-reg? s 'rsp)))
                (list 'mem-store #f #f #f 64))
               (else
                (let ((lsym (string->symbol lhs)))
                  (and (x86-asm-gpr64-32? lsym)
                       (let* ((l64 (x86-asm-reg-canon64 lsym))
                              (w (if (eq? lsym (x86-sw-reg32 l64)) 32 64)))
                         (if (and (string=? pfx "    mov ")
                                  (or (x86-raw-asm-mentions-reg? rhs 'rsp)
                                      (and (pair? (string->list rhs)) (x86-str-contains? rhs "[rsp"))))
                             (list 'stk-load lsym rhs #f w)
                             (and (not (x86-raw-asm-mentions-reg? s 'rsp))
                                  (if (string=? pfx "    mov ")
                                      (list 'mov-reg-or-mem lsym rhs #f w)
                                      (list 'reg-write lsym rhs #f w)))))))))))))
    (else #f)))

(define (x86-sw-reg-dead-at? r64 tail)
  (let loop ((rem tail) (budget 16))
    (if (or (null? rem) (<= budget 0))
        #f
        (let ((inst (car rem)))
          (cond
            ((not (pair? inst)) #f)
            ((memq (car inst) '(%loc %label)) (loop (cdr rem) budget))
            ((and (eq? (car inst) '%raw-asm) (string? (cadr inst)))
             (let ((s (cadr inst)))
               (cond
                 ((x86-raw-asm-kills-reg? s r64) #t)
                 ((x86-raw-asm-mentions-reg? s r64) #f)
                 ((x86-sw-raw-dest-and-rhs s) (loop (cdr rem) (- budget 1)))
                 (else #f))))
            ((and (memq (car inst) '(mov lea movzx movsx movsxd)) (>= (length inst) 3)
                  (x86-asm-gpr64-32? (cadr inst))
                  (eq? (x86-asm-reg-canon64 (cadr inst)) r64)
                  (not (x86-sw-tree-mentions? (caddr inst) r64)))
             #t)
            ((memq (car inst) '(jmp jcc ret call push pop)) #f)
            ((x86-sw-tree-mentions? inst r64) #f)
            (else (loop (cdr rem) (- budget 1))))))))

(define (x86-sw-match-epilogue-pops tail push-regs)
  (let loop ((rem tail) (exp (reverse push-regs)))
    (cond
      ((and (pair? rem) (pair? (car rem)) (memq (caar rem) '(%loc %label)))
       (loop (cdr rem) exp))
      ((null? exp)
       (and (pair? rem) (pair? (car rem)) (eq? (caar rem) 'ret)))
      ((and (pair? rem) (pair? (car rem)) (eq? (caar rem) 'pop) (= (length (car rem)) 2)
            (eq? (x86-asm-reg-canon64 (cadar rem)) (car exp)))
       (loop (cdr rem) (cdr exp)))
      (else #f))))

(define (x86-sw-rhs-callee-ok? rhs push-regs)
  (let check ((rs push-regs))
    (if (null? rs)
        #t
        (and (not (if (string? rhs)
                      (x86-raw-asm-mentions-reg? rhs (car rs))
                      (x86-sw-tree-mentions? rhs (car rs))))
             (check (cdr rs))))))

(define (x86-shrink-wrap-early-ret-insts insts)
  (if (or (null? insts) (not (eq? (car *backend-gc-mode*) 'c-tu)))
      insts
      (let skip-hd ((xs insts) (hd '()))
        (cond
          ((null? xs) insts)
          ((x86-align-header-directive? (car xs))
           (skip-hd (cdr xs) (cons (car xs) hd)))
          (else
           (let collect-p ((rem xs) (pushed '()) (pregs '()))
             (if (and (pair? rem) (pair? (car rem)) (eq? (caar rem) 'push) (= (length (car rem)) 2)
                      (x86-sw-callee64? (x86-asm-reg-canon64 (cadar rem)))
                      (< (length pushed) 8))
                 (collect-p (cdr rem)
                            (cons (car rem) pushed)
                            (cons (x86-asm-reg-canon64 (cadar rem)) pregs))
                 (if (null? pushed)
                     insts
                     (let* ((pushed-insts (reverse pushed))
                            (push-regs (reverse pregs))
                            (free-r10? (not (x86-sw-inst-uses-any-canon? rem '(r10))))
                            (free-r11? (not (x86-sw-inst-uses-any-canon? rem '(r11))))
                            (r-load (cond (free-r10? 'r10) (free-r11? 'r11) (else #f))))
                       ;; Scan entry fast-check up to first jcc
                       (let scan-ent ((cur rem) (cnt 0) (fast-chk '()) (def-insts '()) (amap '())
                                      (prot-srcs '()) (clob '()) (stk-ban '()) (used-load? #f))
                         (if (or (null? cur) (>= cnt 24))
                             insts
                             (let ((i0 (car cur)) (r0 (cdr cur)))
                               (cond
                                 ((and (pair? i0) (eq? (car i0) '%loc))
                                  (scan-ent r0 cnt (cons i0 fast-chk) def-insts amap prot-srcs clob stk-ban used-load?))
                                 ((and (pair? i0) (eq? (car i0) 'jcc) (= (length i0) 3))
                                  (let* ((cc (cadr i0))
                                         (slow-lbl (caddr i0))
                                         (slow-tail (x86-find-label-tail insts slow-lbl)))
                                    (if (not slow-tail)
                                        insts
                                        (let ((try-scan-ret
                                               (lambda (start-tail slow-check-tail mirror?)
                                                 (let scan-ret ((fr start-tail) (rcnt 0) (fast-ret '()) (cur-amap amap))
                                                   (cond
                                                     ((or (null? fr) (>= rcnt 10)) #f)
                                                     ((and (pair? (car fr)) (eq? (caar fr) '%loc))
                                                      (scan-ret (cdr fr) rcnt
                                                                (if mirror? fast-ret (cons (car fr) fast-ret))
                                                                cur-amap))
                                                     ((and (pair? (car fr)) (eq? (caar fr) 'jmp) (= (length (car fr)) 2))
                                                      (let* ((ep-lbl (cadar fr))
                                                             (ep-tail (x86-find-label-tail insts ep-lbl)))
                                                        (and ep-tail
                                                             (x86-sw-match-epilogue-pops ep-tail push-regs)
                                                             (let clob-ok? ((cs clob))
                                                               (or (null? cs)
                                                                   (and (or (and used-load? (eq? (car cs) r-load))
                                                                            (x86-sw-reg-dead-at? (car cs) slow-check-tail))
                                                                        (clob-ok? (cdr cs)))))
                                                             (let ((wrap-lbl (x86-sw-next-lbl!)))
                                                               (if mirror?
                                                                   (let ((fcc (let ((fc (x86-flip-cc cc)))
                                                                                (and fc (x86-cc->jcc fc)))))
                                                                     (and fcc
                                                                          (backend-concat
                                                                           (list (reverse hd)
                                                                                 (reverse fast-chk)
                                                                                 (list (list 'jcc fcc wrap-lbl))
                                                                                 (reverse fast-ret)
                                                                                 (list '(ret))
                                                                                 (cons (list '%label wrap-lbl)
                                                                                       (append pushed-insts
                                                                                               (append (reverse def-insts) r0)))))))
                                                                   (backend-concat
                                                                    (list (reverse hd)
                                                                          (reverse fast-chk)
                                                                          (list (list 'jcc cc wrap-lbl))
                                                                          (reverse fast-ret)
                                                                          (cons '(ret) (cdr fr))
                                                                          (cons (list '%label wrap-lbl)
                                                                                (append pushed-insts
                                                                                        (append (reverse def-insts)
                                                                                                (list (list 'jmp slow-lbl))))))))))))
                                                     ((x86-sw-match-epilogue-pops fr push-regs)
                                                      (and (let clob-ok? ((cs clob))
                                                             (or (null? cs)
                                                                 (and (or (and used-load? (eq? (car cs) r-load))
                                                                          (x86-sw-reg-dead-at? (car cs) slow-check-tail))
                                                                      (clob-ok? (cdr cs)))))
                                                           (let ((wrap-lbl (x86-sw-next-lbl!)))
                                                             (if mirror?
                                                                 (let ((fcc (let ((fc (x86-flip-cc cc)))
                                                                              (and fc (x86-cc->jcc fc)))))
                                                                   (and fcc
                                                                        (backend-concat
                                                                         (list (reverse hd)
                                                                               (reverse fast-chk)
                                                                               (list (list 'jcc fcc wrap-lbl))
                                                                               (reverse fast-ret)
                                                                               (list '(ret))
                                                                               (cons (list '%label wrap-lbl)
                                                                                     (append pushed-insts
                                                                                             (append (reverse def-insts) r0)))))))
                                                                 (backend-concat
                                                                  (list (reverse hd)
                                                                        (reverse fast-chk)
                                                                        (list (list 'jcc cc wrap-lbl))
                                                                        (reverse fast-ret)
                                                                        (cons '(ret) (cdr fr))
                                                                        (cons (list '%label wrap-lbl)
                                                                              (append pushed-insts
                                                                                      (append (reverse def-insts)
                                                                                              (list (list 'jmp slow-lbl)))))))))))
                                                     (else
                                                      (let* ((ri (car fr))
                                                             (wi (x86-sw-analyze-write-inst ri)))
                                                        (and wi
                                                             (let ((wkind (car wi)))
                                                               (cond
                                                                 ((eq? wkind 'mem-store)
                                                                  (and (not (x86-sw-inst-uses-any-canon? ri stk-ban))
                                                                       (let ((si (x86-sw-subst-inst ri cur-amap)))
                                                                         (and (not (x86-sw-inst-uses-any-canon? si push-regs))
                                                                              (scan-ret (cdr fr) (+ rcnt 1) (cons si fast-ret) cur-amap)))))
                                                                 ((memq wkind '(reg-write mov-reg-or-mem))
                                                                  (let ((d64 (x86-asm-reg-canon64 (cadr wi))))
                                                                    (and (x86-sw-caller64? d64)
                                                                         (not (memq d64 stk-ban))
                                                                         (not (x86-sw-inst-uses-any-canon? ri stk-ban))
                                                                         (let* ((si (x86-sw-subst-inst ri cur-amap))
                                                                                (next-amap
                                                                                 (let filt ((as cur-amap) (out '()))
                                                                                   (if (null? as)
                                                                                       (reverse out)
                                                                                       (if (eq? (cadar as) d64)
                                                                                           (filt (cdr as) out)
                                                                                           (filt (cdr as) (cons (car as) out)))))))
                                                                           (and (not (x86-sw-inst-uses-any-canon? si push-regs))
                                                                                (scan-ret (cdr fr) (+ rcnt 1) (cons si fast-ret) next-amap))))))
                                                                 (else #f)))))))))))
                                          (or (try-scan-ret r0 slow-tail #f)
                                              (try-scan-ret slow-tail r0 #t)
                                              insts)))))
                                 (else
                                  (let ((wi (x86-sw-analyze-write-inst i0)))
                                    (if (not wi)
                                        insts
                                        (let ((kind (car wi)))
                                          (cond
                                            ((eq? kind 'stk-load)
                                             (let* ((d64 (x86-asm-reg-canon64 (cadr wi)))
                                                    (alias-banned
                                                     (let fl ((as amap) (b (list d64)))
                                                       (if (null? as) b (if (eq? (cadar as) d64) (fl (cdr as) (cons (caar as) b)) (fl (cdr as) b))))))
                                               (if (and (x86-sw-caller64? d64) (not (memq d64 clob)))
                                                   (scan-ent r0 (+ cnt 1) fast-chk (cons i0 def-insts) amap
                                                             prot-srcs clob (append alias-banned stk-ban) used-load?)
                                                   insts)))
                                            ((eq? kind 'cmp)
                                             (if (x86-sw-inst-uses-any-canon? i0 stk-ban)
                                                 insts
                                                 (let ((si (x86-sw-subst-inst i0 amap)))
                                                   (if (x86-sw-inst-uses-any-canon? si push-regs)
                                                       insts
                                                       (scan-ent r0 (+ cnt 1) (cons si fast-chk) def-insts amap
                                                                 prot-srcs clob stk-ban used-load?)))))
                                            (else
                                             (let* ((d (cadr wi))
                                                    (d64 (x86-asm-reg-canon64 d))
                                                    (rhs (caddr wi))
                                                    (w (list-ref wi 4))
                                                    (rsym (cond ((symbol? rhs) rhs)
                                                                ((and (string? rhs) (x86-asm-gpr64-32? (string->symbol rhs)))
                                                                 (string->symbol rhs))
                                                                (else #f)))
                                                    (r64 (and rsym (x86-asm-reg-canon64 rsym))))
                                               (cond
                                                 ;; Case A: mov r_cs, caller_reg
                                                 ((and (memq d64 push-regs)
                                                       (not (assq d64 amap))
                                                       (not (x86-sw-inst-uses-any-canon? i0 stk-ban))
                                                       r64 (x86-sw-caller64? r64)
                                                       (not (memq r64 clob)))
                                                  (scan-ent r0 (+ cnt 1) fast-chk (cons i0 def-insts)
                                                            (cons (list d64 r64 w) amap)
                                                            (cons r64 prot-srcs) clob stk-ban used-load?))
                                                 ;; Case C: pure load/mov into r_cs via free r-load scratch
                                                 ((and (memq d64 push-regs)
                                                       (not (assq d64 amap))
                                                       r-load (not used-load?)
                                                       (not (x86-sw-inst-uses-any-canon? i0 stk-ban))
                                                       (not (x86-sw-inst-uses-any-canon? (if (string? rhs) (list '%raw-asm rhs) rhs) clob))
                                                       (x86-sw-rhs-callee-ok? rhs push-regs))
                                                  (let* ((new-amap (cons (list d64 r-load 64) amap))
                                                         (chk-inst (x86-sw-subst-inst i0 (list (list d64 r-load 64))))
                                                         (rhs-form (if (string? rhs) (list '%raw-asm rhs) rhs))
                                                         (prot2
                                                          (let addp ((cs '(rax rcx rdx rsi rdi r8 r9 r10 r11)) (ps prot-srcs))
                                                            (if (null? cs)
                                                                ps
                                                                (addp (cdr cs)
                                                                      (if (and (not (memq (car cs) ps))
                                                                               (x86-sw-inst-uses-any-canon? rhs-form (list (car cs))))
                                                                          (cons (car cs) ps)
                                                                          ps))))))
                                                    (scan-ent r0 (+ cnt 1) (cons chk-inst fast-chk) (cons i0 def-insts)
                                                              new-amap prot2 (cons r-load clob) stk-ban #t)))
                                                 ;; Normal caller-reg op in fast-check
                                                 ((and (x86-sw-caller64? d64)
                                                       (not (memq d64 prot-srcs))
                                                       (not (memq d64 stk-ban))
                                                       (not (x86-sw-inst-uses-any-canon? i0 stk-ban)))
                                                  (let ((si (x86-sw-subst-inst i0 amap)))
                                                    (if (x86-sw-inst-uses-any-canon? si push-regs)
                                                        insts
                                                        (scan-ent r0 (+ cnt 1) (cons si fast-chk) def-insts amap
                                                                  prot-srcs clob
                                                                   stk-ban used-load?))))
                                                 (else insts))))))))))))))))))))))

(define (x86-sw-tree-mentions-any-lbl? tree lbls)
  (cond
    ((symbol? tree) (memq tree lbls))
    ((pair? tree)
     (or (x86-sw-tree-mentions-any-lbl? (car tree) lbls)
         (x86-sw-tree-mentions-any-lbl? (cdr tree) lbls)))
    (else #f)))

(define (x86-shrink-wrap-fast-region-insts insts)
  (if (or (null? insts) (not (eq? (car *backend-gc-mode*) 'c-tu)))
      insts
      (let skip-hd ((xs insts) (hd '()))
        (cond
          ((null? xs) insts)
          ((x86-align-header-directive? (car xs))
           (skip-hd (cdr xs) (cons (car xs) hd)))
          (else
           (let collect-p ((rem xs) (pushed '()) (pregs '()))
             (if (and (pair? rem) (pair? (car rem)) (eq? (caar rem) 'push) (= (length (car rem)) 2)
                      (x86-sw-callee64? (x86-asm-reg-canon64 (cadar rem)))
                      (< (length pushed) 8))
                 (collect-p (cdr rem)
                            (cons (car rem) pushed)
                            (cons (x86-asm-reg-canon64 (cadar rem)) pregs))
                 (if (null? pushed)
                     insts
                     (let* ((pushed-insts (reverse pushed))
                            (push-regs (reverse pregs))
                            (banned (cons 'rsp push-regs))
                            (sp-f (let ((f0 (and (pair? rem) (pair? (car rem))
                                                 (eq? (caar rem) 'sub) (= (length (car rem)) 3)
                                                 (eq? (cadar rem) 'rsp)
                                                 (x86-imm-int (caddar rem)))))
                                    (if (and (integer? f0) (> f0 0)) f0 #f)))
                            (prolog-insts (if sp-f (append pushed-insts (list (car rem))) pushed-insts))
                            (body (if sp-f (cdr rem) rem))
                            (match-epilogue?
                             (lambda (ep-tail)
                               (let skip-loc ((es ep-tail))
                                 (if (and (pair? es) (pair? (car es)) (eq? (caar es) '%loc))
                                     (skip-loc (cdr es))
                                     (if sp-f
                                         (and (pair? es) (pair? (car es))
                                              (eq? (caar es) 'add) (= (length (car es)) 3)
                                              (eq? (cadar es) 'rsp)
                                              (let ((av (x86-imm-int (caddar es))))
                                                (and (integer? av) (= av sp-f)))
                                              (x86-sw-match-epilogue-pops (cdr es) push-regs))
                                         (x86-sw-match-epilogue-pops es push-regs)))))))
                       (let scan-ent ((cur body) (cnt 0) (entry '()))
                         (if (or (null? cur) (>= cnt 16))
                             insts
                             (let ((i0 (car cur)) (r0 (cdr cur)))
                               (cond
                                 ((not (pair? i0)) insts)
                                 ((eq? (car i0) '%loc)
                                  (scan-ent r0 cnt (cons i0 entry)))
                                 ((and (eq? (car i0) 'jcc) (= (length i0) 3))
                                  (let ((cc (cadr i0))
                                        (slow-lbl (caddr i0)))
                                    (let split-fast ((fs r0) (fcnt 0) (frev '()) (flbls '()))
                                      (cond
                                        ((or (null? fs) (>= fcnt 64) (not (pair? (car fs))))
                                         insts)
                                        ((and (eq? (caar fs) '%label) (= (length (car fs)) 2)
                                              (eq? (cadar fs) slow-lbl))
                                         (if (null? frev)
                                             insts
                                             (let ((fast-region (reverse frev))
                                                   (slow-tail fs))
                                               (if (and (pair? flbls)
                                                        (let ref? ((ss slow-tail))
                                                          (and (pair? ss)
                                                               (or (x86-sw-tree-mentions-any-lbl? (car ss) flbls)
                                                                   (ref? (cdr ss))))))
                                                   insts
                                                   (let ((wrap-lbl (x86-sw-next-lbl!)))
                                                     (let val-rw ((xs fast-region) (racc '()) (has-ep? #f))
                                                       (if (null? xs)
                                                           (if has-ep?
                                                               (backend-concat
                                                                (list (reverse hd)
                                                                      (reverse entry)
                                                                      (list (list 'jcc cc wrap-lbl))
                                                                      (reverse racc)
                                                                      (list (list '%label wrap-lbl))
                                                                      prolog-insts
                                                                      slow-tail))
                                                               insts)
                                                           (let ((fi (car xs)))
                                                             (cond
                                                               ((not (pair? fi)) insts)
                                                               ((memq (car fi) '(%loc %label))
                                                                (val-rw (cdr xs) (cons fi racc) has-ep?))
                                                               ((and (eq? (car fi) 'jmp) (= (length fi) 2))
                                                                (let ((lbl (cadr fi)))
                                                                  (cond
                                                                    ((memq lbl flbls)
                                                                     (val-rw (cdr xs) (cons fi racc) has-ep?))
                                                                    ((eq? lbl slow-lbl)
                                                                     (val-rw (cdr xs) (cons (list 'jmp wrap-lbl) racc) has-ep?))
                                                                    (else
                                                                     (let ((et (x86-find-label-tail insts lbl)))
                                                                       (if (and et (match-epilogue? et))
                                                                           (val-rw (cdr xs) (cons '(ret) racc) #t)
                                                                           insts))))))
                                                               ((and (eq? (car fi) 'jcc) (= (length fi) 3))
                                                                (let ((c2 (cadr fi))
                                                                      (lbl (caddr fi)))
                                                                  (cond
                                                                    ((memq lbl flbls)
                                                                     (val-rw (cdr xs) (cons fi racc) has-ep?))
                                                                    ((eq? lbl slow-lbl)
                                                                     (val-rw (cdr xs) (cons (list 'jcc c2 wrap-lbl) racc) has-ep?))
                                                                    (else insts))))
                                                               ((memq (car fi) '(call ret push pop leave syscall %raise jmp jcc))
                                                                insts)
                                                               ((and (eq? (car fi) '%raw-asm) (string? (cadr fi))
                                                                     (or (string-starts-with? (cadr fi) "    call ")
                                                                         (string-starts-with? (cadr fi) "    jmp ")
                                                                         (string=? (cadr fi) "    ret")))
                                                                insts)
                                                               ((x86-sw-inst-uses-any-canon? fi banned)
                                                                insts)
                                                               (else
                                                                (val-rw (cdr xs) (cons fi racc) has-ep?)))))))))))
                                        ((and (eq? (caar fs) '%label) (= (length (car fs)) 2))
                                         (split-fast (cdr fs) (+ fcnt 1) (cons (car fs) frev) (cons (cadar fs) flbls)))
                                        ((eq? (caar fs) '%loc)
                                         (split-fast (cdr fs) fcnt (cons (car fs) frev) flbls))
                                        (else
                                         (split-fast (cdr fs) (+ fcnt 1) (cons (car fs) frev) flbls))))))
                                 ((memq (car i0) '(%label jmp call ret push pop leave syscall %raise))
                                  insts)
                                 ((and (eq? (car i0) '%raw-asm) (string? (cadr i0))
                                       (or (string-starts-with? (cadr i0) "    call ")
                                           (string-starts-with? (cadr i0) "    jmp ")
                                           (string=? (cadr i0) "    ret")))
                                  insts)
                                 ((x86-sw-inst-uses-any-canon? i0 banned)
                                  insts)
                                 (else
                                  (scan-ent r0 (+ cnt 1) (cons i0 entry))))))))))))))))

(define (x86-reg64->l32 opnd)
  (case (x86-asm-reg-canon64 opnd)
    ((rax) 'eax) ((rcx) 'ecx) ((rdx) 'edx) ((rbx) 'ebx)
    ((rsp) 'esp) ((rbp) 'ebp) ((rsi) 'esi) ((rdi) 'edi)
    (else #f)))

(define (x86-flip-cc cc)
  (case cc
    ((e je z jz) 'ne) ((ne jne nz jnz) 'e)
    ((l jl) 'ge) ((ge jge) 'l) ((le jle) 'g) ((g jg) 'le)
    ((b jb) 'ae) ((ae jae) 'b) ((be jbe) 'a) ((a ja) 'be)
    ((o jo) 'no) ((no jno) 'o) ((s js) 'ns) ((ns jns) 's)
    ((p jp) 'np) ((np jnp) 'p)
    (else #f)))

(define (x86-cc->jcc cc)
  (case cc
    ((e z je jz) 'je) ((ne nz jne jnz) 'jne)
    ((l jl) 'jl) ((ge jge) 'jge) ((le jle) 'jle) ((g jg) 'jg)
    ((b jb) 'jb) ((ae jae) 'jae) ((be jbe) 'jbe) ((a ja) 'ja)
    ((o jo) 'jo) ((no jno) 'jno) ((s js) 'js) ((ns jns) 'jns)
    ((p jp) 'jp) ((np jnp) 'jnp)
    (else #f)))

(define (x86-split-locs xs)
  (let loop ((rem xs) (locs '()))
    (if (and (pair? rem) (pair? (car rem)) (eq? (caar rem) '%loc))
        (loop (cdr rem) (cons (car rem) locs))
        (cons locs rem))))

(define (x86-match-setcc inst)
  (cond
    ((and (pair? inst) (memq (car inst) '(set setcc)) (= (length inst) 3) (symbol? (cadr inst)))
     (let ((r8 (x86-asm-reg->sym (caddr inst))))
       (if r8 (cons (cadr inst) r8) #f)))
    ((and (pair? inst) (eq? (car inst) '%raw-asm) (string? (cadr inst))
          (string-starts-with? (cadr inst) "    set"))
     (let* ((s (cadr inst))
            (n (string-length s))
            (sp (let loop ((i 7))
                  (cond ((>= i n) #f)
                        ((char=? (string-ref s i) #\space) i)
                        (else (loop (+ i 1)))))))
       (if (and sp (> sp 7) (< (+ sp 1) n))
           (let ((cc-sym (string->symbol (substring s 7 sp)))
                 (r8-sym (string->symbol (substring s (+ sp 1) n))))
             (if (and (x86-cc->jcc cc-sym) (x86-reg8->reg64 r8-sym))
                 (cons cc-sym r8-sym)
                 #f))
           #f)))
    (else #f)))

(define (x86-parse-movzx-any s)
  (let ((p (x86-raw-asm-split-lhs-rhs s "    movzx ")))
    (if p
        (let ((d-sym (string->symbol (car p))))
          (if (x86-asm-gpr64-32? d-sym)
              (cons d-sym (cdr p))
              #f))
        #f)))

(define (x86-match-movzx-reg8 inst reg8-sym)
  (cond
    ((and (pair? inst) (eq? (car inst) 'movzx) (= (length inst) 3)
          (x86-asm-gpr64-32? (cadr inst))
          (eq? (x86-asm-reg->sym (caddr inst)) reg8-sym))
     (cadr inst))
    ((and (pair? inst) (eq? (car inst) '%raw-asm) (string? (cadr inst)))
     (let ((p (x86-parse-movzx-any (cadr inst))))
       (if (and p (string=? (cdr p) (symbol->string reg8-sym))) (car p) #f)))
    (else #f)))

(define (x86-test-or-cmp0-reg inst canon64)
  (and (pair? inst)
       (or (and (eq? (car inst) 'test) (= (length inst) 3)
                (equal? (cadr inst) (caddr inst))
                (x86-asm-gpr64-32? (cadr inst))
                (eq? (x86-asm-reg-canon64 (cadr inst)) canon64))
           (and (eq? (car inst) 'cmp) (= (length inst) 3)
                (x86-asm-gpr64-32? (cadr inst))
                (eq? (x86-asm-reg-canon64 (cadr inst)) canon64)
                (x86-asm-zero-imm? (caddr inst)))
           (and (eq? (car inst) '%raw-asm) (string? (cadr inst))
                (let ((tp (x86-raw-asm-split-lhs-rhs (cadr inst) "    test ")))
                  (and tp
                       (string=? (car tp) (cdr tp))
                       (let ((r (string->symbol (car tp))))
                         (and (x86-asm-gpr64-32? r)
                              (eq? (x86-asm-reg-canon64 r) canon64))))))
           (and (eq? (car inst) '%raw-asm) (string? (cadr inst))
                (let ((cp (x86-raw-asm-split-lhs-rhs (cadr inst) "    cmp ")))
                  (and cp
                       (string=? (cdr cp) "0")
                       (let ((r (string->symbol (car cp))))
                         (and (x86-asm-gpr64-32? r)
                              (eq? (x86-asm-reg-canon64 r) canon64)))))))))

(define (x86-shrink-ext-tests-and-setcc-insts insts)
  (if (or (null? insts) (not (eq? (car *backend-gc-mode*) 'c-tu)))
      insts
      (let ((lbl-tails (x86-collect-label-tails insts)))
        (let loop ((xs insts) (acc '()) (changed? #f))
          (if (null? xs)
              (if changed? (reverse acc) insts)
              (let* ((i0 (car xs)) (r0 (cdr xs))
                     (sc (x86-match-setcc i0))
                     (mp (and (not sc) (pair? i0) (eq? (car i0) '%raw-asm) (string? (cadr i0))
                              (x86-parse-movsxd (cadr i0))))
                     (sp1 (if (or sc mp
                                  (and (pair? i0) (eq? (car i0) 'movzx))
                                  (and (pair? i0) (eq? (car i0) '%raw-asm) (string? (cadr i0))
                                       (x86-parse-movzx-any (cadr i0))))
                              (x86-split-locs r0)
                              #f)))
                (cond
                  ;; 1. set<cc> r8; movzx rd r8; test/cmp0 rd; jcc je/jne lbl -> jcc target lbl
                  ((and sc sp1 (pair? (cdr sp1))
                        (let* ((locs1 (car sp1)) (rem1 (cdr sp1))
                               (sp2 (x86-split-locs (cdr rem1)))
                               (rem2 (cdr sp2)))
                          (and (pair? rem2)
                               (let* ((locs2 (car sp2))
                                      (sp3 (x86-split-locs (cdr rem2)))
                                      (locs3 (car sp3)) (rem3 (cdr sp3)))
                                 (and (pair? rem3) (pair? (car rem3)) (eq? (caar rem3) 'jcc) (= (length (car rem3)) 3)
                                      (let* ((cc (car sc)) (r8 (cdr sc))
                                             (i1 (car rem1)) (i2 (car rem2)) (i3 (car rem3))
                                             (rest (cdr rem3))
                                             (rd (x86-match-movzx-reg8 i1 r8))
                                             (jop (cadr i3)) (lbl (caddr i3))
                                             (tcc (cond ((memq jop '(jne jnz ne nz)) (x86-cc->jcc cc))
                                                        ((memq jop '(je jz e z)) (x86-cc->jcc (x86-flip-cc cc)))
                                                        (else #f))))
                                        (and rd tcc
                                             (x86-test-or-cmp0-reg i2 (x86-asm-reg-canon64 rd))
                                             (x86-dead-both? (x86-asm-reg-canon64 rd) rest lbl lbl-tails)
                                             (list rest tcc lbl (append locs3 (append locs2 locs1))))))))))
                   => (lambda (hit)
                        (loop (car hit)
                              (cons (list 'jcc (cadr hit) (caddr hit))
                                    (append (cadddr hit) acc))
                              #t)))
                  ;; 2. movsxd rDst, ... + test/cmp + optional jcc
                  ((and mp sp1 (pair? (cdr sp1)))
                   (let* ((locs1 (car sp1)) (rem1 (cdr sp1))
                          (dst-canon (x86-asm-reg-canon64 (car mp)))
                          (src32 (cdr mp))
                          (i1 (car rem1))
                          (sp2 (x86-split-locs (cdr rem1)))
                          (locs2 (car sp2)) (rem2 (cdr sp2)))
                     (cond
                       ;; 2a. Dead movsxd rDst, rSrc32 before (test rX rX)/(cmp rX imm32) + (jcc ...)
                       ((and (x86-asm-reg32? src32) (pair? rem2)
                             (pair? (car rem2)) (eq? (caar rem2) 'jcc) (= (length (car rem2)) 3)
                             (pair? i1)
                             (or (and (eq? (car i1) 'test) (= (length i1) 3) (equal? (cadr i1) (caddr i1))
                                      (x86-asm-gpr64-32? (cadr i1))
                                      (or (eq? (x86-asm-reg-canon64 (cadr i1)) dst-canon)
                                          (eq? (x86-asm-reg-canon64 (cadr i1)) (x86-asm-reg-canon64 src32))))
                                 (and (eq? (car i1) 'cmp) (= (length i1) 3)
                                      (x86-asm-gpr64-32? (cadr i1))
                                      (let ((v (x86-imm-int (caddr i1))))
                                        (and (integer? v) (>= v -2147483648) (<= v 2147483647)))
                                      (or (eq? (x86-asm-reg-canon64 (cadr i1)) dst-canon)
                                          (eq? (x86-asm-reg-canon64 (cadr i1)) (x86-asm-reg-canon64 src32)))))
                             (x86-dead-both? dst-canon (cdr rem2) (caddar rem2) lbl-tails))
                        (let ((new-op (if (eq? (x86-asm-reg-canon64 (cadr i1)) dst-canon)
                                          (list (car i1) src32 (if (eq? (car i1) 'test) src32 (caddr i1)))
                                          i1)))
                          (loop rem2 (cons new-op (append locs2 (append locs1 acc))) #t)))
                       ;; 2b. movsxd (any src) + (test r64 r64) -> (test l32 l32)
                       ((and (pair? i1) (eq? (car i1) 'test) (= (length i1) 3)
                             (equal? (cadr i1) (caddr i1))
                             (x86-asm-reg64? (cadr i1))
                             (eq? (x86-asm-reg-canon64 (cadr i1)) dst-canon)
                             (x86-reg64->l32 (cadr i1)))
                        (let ((l32 (x86-reg64->l32 (cadr i1))))
                          (loop (cdr rem1) (cons (list 'test l32 l32) (append locs1 (cons i0 acc))) #t)))
                       (else (loop r0 (cons i0 acc) changed?)))))
                  ;; 3. movzx ... + (test r64 r64) -> (test l32 l32)
                  ((and sp1 (pair? (cdr sp1))
                        (let* ((locs1 (car sp1)) (rem1 (cdr sp1)) (i1 (car rem1)))
                          (and (pair? i1) (eq? (car i1) 'test) (= (length i1) 3)
                               (equal? (cadr i1) (caddr i1)) (x86-asm-reg64? (cadr i1))
                               (x86-reg64->l32 (cadr i1))
                               (or (and (pair? i0) (eq? (car i0) 'movzx) (= (length i0) 3)
                                        (x86-asm-gpr64-32? (cadr i0))
                                        (eq? (x86-asm-reg-canon64 (cadr i0)) (x86-asm-reg-canon64 (cadr i1))))
                                   (and (pair? i0) (eq? (car i0) '%raw-asm) (string? (cadr i0))
                                        (let ((p (x86-parse-movzx-any (cadr i0))))
                                          (and p (eq? (x86-asm-reg-canon64 (car p))
                                                      (x86-asm-reg-canon64 (cadr i1))))))))))
                   (let* ((locs1 (car sp1)) (rem1 (cdr sp1))
                          (l32 (x86-reg64->l32 (cadar rem1))))
                     (loop (cdr rem1) (cons (list 'test l32 l32) (append locs1 (cons i0 acc))) #t)))
                  (else (loop r0 (cons i0 acc) changed?)))))))))


(define (x86-post-peephole-insts insts)
  (x86-align-hot-labels-insts
   (x86-fold-load-copy-test-insts
    (x86-coalesce-mov-lea-insts
     (x86-fold-shl-add-to-lea-insts
      (x86-elim-mov-chain-and-zext-insts
      (x86-elim-switch-cmp-copy-insts
      (x86-fuse-jcc-dead-insts
    (x86-elim-dead-ext-before-store-insts
     (x86-fold-addr-and-cmp-insts
      (x86-elim-redundant-movsxd-insts
      (x86-forward-rsp-spills-insts
      (x86-coalesce-xmm-moves-insts
       (x86-thread-short-tail-dispatch-insts
        (x86-thread-switch-dispatch-insts
         (x86-elim-masked-switch-bounds-insts
          (x86-shrink-wrap-fast-region-insts
           (x86-shrink-wrap-early-ret-insts
           (x86-strip-unused-align-push-insts
            (x86-tco-no-frame-insts
             (x86-demote-leaf-callee-saved-insts
              (x86-elim-callee-saved-copies-insts
              (x86-tco-no-frame-insts
              (x86-fuse-bitfield-shift-insts
               (x86-thread-known-zero-jcc-insts
                (x86-fold-const-test-insts
                 (x86-strength-reduce-udiv-const-insts
                  (x86-coalesce-3op-alu-insts
                   (x86-shrink-ext-tests-and-setcc-insts
                    (x86-fuse-jcc-dead-insts
                     (x86-fold-bool-diamonds-insts
                      (x86-coalesce-postinc-and-lea-insts
                       (x86-thread-jumps-insts
                        (x86-strip-dead-internal-labels-insts
                         (x86-thread-const-cond-jumps-insts insts)))))))))))))))))))))))))))))))))))

;;; Transparent backwards-compatible wrappers
(define (optimize-x86-peephole-insts insts)
  (let* ((p1 (x86-peephole-compact-pass (x86-peephole-pass insts)))
         (p2 (x86-transform-inst-lists p1 x86-post-peephole-insts)))
    (if (or (eq? p1 p2) (equal? p1 p2)) p1 (x86-peephole-compact-pass (x86-peephole-pass p2)))))

(define (optimize-x86-peephole prog)
  (let* ((p1 (x86-peephole-compact-pass (x86-peephole-pass prog)))
         (p2 (if (memq 'x86-post-peephole (pipeline-disabled-passes))
                 p1
                 (x86-transform-inst-lists p1 x86-post-peephole-insts))))
    (if (or (eq? p1 p2) (equal? p1 p2)) p1 (x86-peephole-compact-pass (x86-peephole-pass p2)))))

;;; -----------------------------------------------------------------------
;;; Declarative x86-64 Peephole Equivalence Verification Specs (Issue #1048)
;;; -----------------------------------------------------------------------

(register-peephole-verif-rule!
  'rule-x86-zero-xor 'x86 1 '()
  '((mov r0 0))
  '((xor r0 r0)))

(register-peephole-verif-rule!
  'rule-x86-cmp-zero-to-test 'x86 1 '(zf sf of cf)
  '((cmp r0 0))
  '((test r0 r0)))

(register-peephole-verif-rule!
  'rule-x86-add-one-to-inc-no-cf 'x86 1 '(zf sf of)
  '((add r0 1))
  '((inc r0)))

(register-peephole-verif-rule!
  'rule-x86-sub-one-to-dec-no-cf 'x86 1 '(zf sf of)
  '((sub r0 1))
  '((dec r0)))

(register-peephole-verif-rule!
  'rule-x86-redundant-movsxd-elim 'x86 1 '(zf sf of cf)
  '((movsxd-half r0 r0) (movsxd-half r0 r0))
  '((movsxd-half r0 r0)))

(register-peephole-verif-rule!
  'rule-x86-mov-neg1-to-or 'x86 1 '()
  '((mov r0 -1))
  '((or r0 -1)))

(register-peephole-verif-rule!
  'rule-x86-lea-add-preserve-flags 'x86 2 '(zf sf of cf)
  '((lea r0 r0 r1))
  '((lea r0 r1 r0)))
