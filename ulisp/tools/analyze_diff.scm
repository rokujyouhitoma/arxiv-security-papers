;;; =======================================================================
;;; ULisp Phase N4: Pure-Scheme ELF64 Disassembler, CFG & `analyze diff`
;;; Conforms to DSN-33-46 §4.1, §5.1, §6 & Issue #1047
;;; =======================================================================
;;; Provides:
;;;   - Bounds-checked pure-Scheme x86-64 instruction decoder
;;;     (x86-decode-inst, x86-disasm-slice) with zero objdump/readelf deps
;;;   - Basic-block CFG recovery (cfg-build-from-disasm)
;;;   - Function & block-level structural/semantic ELF diff reporter
;;;     (elf-analyze-diff, analyze-diff-files) with CWE-125/20/22/835 guards
;;;
;;; Self-hosting constraints:
;;;   - Zero local set!, 2-arg arithmetic only, no dotted variadics
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 1. Register Names, Signed Extensions & Bounds-Checked Reads (CWE-125)
;;; -----------------------------------------------------------------------

(define *ad-gpr64-names*
  '#(rax rcx rdx rbx rsp rbp rsi rdi r8 r9 r10 r11 r12 r13 r14 r15))

(define *ad-gpr32-names*
  '#(eax ecx edx ebx esp ebp esi edi r8d r9d r10d r11d r12d r13d r14d r15d))

(define *ad-jcc-names*
  '#(jo jno jb jae je jne jbe ja js jns jp jnp jl jge jle jg))

(define (%ad-gpr-name id is64)
  (let ((idx (modulo id 16)))
    (if is64
        (vector-ref *ad-gpr64-names* idx)
        (vector-ref *ad-gpr32-names* idx))))

(define (%ad-jcc-mnemonic cc)
  (vector-ref *ad-jcc-names* (modulo cc 16)))

(define (%ad-s8 u)
  (if (>= u 128) (- u 256) u))

(define (%ad-s32 u)
  (if (>= u 2147483648) (- u 4294967296) u))

(define (%ad-u8 bv pos limit)
  (if (and (>= pos 0) (< pos limit))
      (bytevector-u8-ref bv pos)
      #f))

(define (%ad-u32-le bv pos limit)
  (if (and (>= pos 0) (<= (+ pos 4) limit))
      (elf64-get-u32-le bv pos)
      #f))

(define (%ad-u64-le bv pos limit)
  (if (and (>= pos 0) (<= (+ pos 8) limit))
      (elf64-get-u64-le bv pos)
      #f))

;;; -----------------------------------------------------------------------
;;; 2. Bounded x86-64 ModRM/SIB & Instruction Decoder (15-byte SDM cap)
;;; -----------------------------------------------------------------------

(define (%ad-decode-disp bv pos limit disp-kind)
  (cond
    ((= disp-kind 0) (list pos 0))
    ((= disp-kind 1)
     (let ((b (%ad-u8 bv pos limit)))
       (if b (list (+ pos 1) (%ad-s8 b)) #f)))
    (else
     (let ((d (%ad-u32-le bv pos limit)))
       (if d (list (+ pos 4) (%ad-s32 d)) #f)))))

(define (%ad-decode-rm-mem bv pos limit mod rm-low rex-x rex-b)
  (if (= rm-low 4)
      ;; SIB addressing
      (let ((sib (%ad-u8 bv pos limit)))
        (if (not sib)
            #f
            (let* ((scale-bits (quotient sib 64))
                   (idx-low (modulo (quotient sib 8) 8))
                   (base-low (modulo sib 8))
                   (idx-id (+ idx-low (if rex-x 8 0)))
                   (base-id (+ base-low (if rex-b 8 0)))
                   (has-index? (not (and (= idx-low 4) (not rex-x))))
                   (scale (cond ((= scale-bits 0) 1) ((= scale-bits 1) 2) ((= scale-bits 2) 4) (else 8)))
                   (base-disp32? (and (= mod 0) (= base-low 5)))
                   (dk (cond (base-disp32? 4) ((= mod 1) 1) ((= mod 2) 4) (else 0)))
                   (dres (%ad-decode-disp bv (+ pos 1) limit dk)))
              (if (not dres)
                  #f
                  (let* ((npos (car dres))
                         (disp (cadr dres))
                         (base-op (if base-disp32? 'disp-only (%ad-gpr-name base-id #t)))
                         (idx-part (if has-index?
                                       (list '+ (%ad-gpr-name idx-id #t) scale)
                                       #f)))
                    (list npos
                          (if idx-part
                              (list 'mem base-op idx-part disp)
                              (list 'mem base-op disp))))))))
      (if (and (= mod 0) (= rm-low 5))
          ;; RIP-relative [rip + disp32]
          (let ((d (%ad-u32-le bv pos limit)))
            (if d
                (list (+ pos 4) (list 'mem 'rip (%ad-s32 d)))
                #f))
          (let* ((dk (cond ((= mod 1) 1) ((= mod 2) 4) (else 0)))
                 (dres (%ad-decode-disp bv pos limit dk))
                 (rm-id (+ rm-low (if rex-b 8 0))))
            (if (not dres)
                #f
                (list (car dres) (list 'mem (%ad-gpr-name rm-id #t) (cadr dres))))))))

(define (%ad-decode-modrm bv pos limit rex-r rex-x rex-b is64)
  (let ((m (%ad-u8 bv pos limit)))
    (if (not m)
        #f
        (let* ((mod (quotient m 64))
               (reg-low (modulo (quotient m 8) 8))
               (rm-low (modulo m 8))
               (reg-id (+ reg-low (if rex-r 8 0)))
               (rm-id (+ rm-low (if rex-b 8 0))))
          (if (= mod 3)
              (list (+ pos 1) reg-low (%ad-gpr-name reg-id is64) (%ad-gpr-name rm-id is64))
              (let ((mem-res (%ad-decode-rm-mem bv (+ pos 1) limit mod rm-low rex-x rex-b)))
                (if mem-res
                    (list (car mem-res) reg-low (%ad-gpr-name reg-id is64) (cadr mem-res))
                    #f)))))))

(define (%ad-alu-op-from-reg reg-low)
  (cond
    ((= reg-low 0) 'add)
    ((= reg-low 1) 'or)
    ((= reg-low 2) 'adc)
    ((= reg-low 3) 'sbb)
    ((= reg-low 4) 'and)
    ((= reg-low 5) 'sub)
    ((= reg-low 6) 'xor)
    ((= reg-low 7) 'cmp)
    (else 'alu)))

(define (%ad-finish-inst start-pos end-pos mnem opnds target-off)
  (if (> (- end-pos start-pos) 15)
      #f
      (list start-pos (- end-pos start-pos) mnem opnds target-off)))

(define (%ad-decode-0f bv start-pos pos limit rex-w rex-r rex-x rex-b is64)
  (let ((op2 (%ad-u8 bv pos limit)))
    (if (not op2)
        #f
        (let ((p (+ pos 1)))
          (cond
            ((and (>= op2 128) (<= op2 143))
             (let ((d (%ad-u32-le bv p limit)))
               (if d
                   (let ((npos (+ p 4)))
                     (%ad-finish-inst start-pos npos (%ad-jcc-mnemonic (- op2 128))
                                      (list (+ npos (%ad-s32 d))) (+ npos (%ad-s32 d))))
                   #f)))
            ((or (= op2 175) (= op2 182) (= op2 183) (= op2 190) (= op2 191))
             (let ((mr (%ad-decode-modrm bv p limit rex-r rex-x rex-b is64))
                   (mnem (cond ((= op2 175) 'imul)
                               ((or (= op2 182) (= op2 183)) 'movzx)
                               (else 'movsx))))
               (if mr
                   (%ad-finish-inst start-pos (car mr) mnem (list (caddr mr) (cadddr mr)) #f)
                   #f)))
            ((= op2 31)
             (let ((mr (%ad-decode-modrm bv p limit rex-r rex-x rex-b is64)))
               (if mr (%ad-finish-inst start-pos (car mr) 'nop '() #f) #f)))
            (else #f))))))

(define (%ad-decode-main bv start-pos pos limit rex-w rex-r rex-x rex-b has-66?)
  (let ((op (%ad-u8 bv pos limit))
        (is64 (or rex-w (not has-66?))))
    (if (not op)
        #f
        (let ((p (+ pos 1)))
          (cond
            ((= op 15)
             (%ad-decode-0f bv start-pos p limit rex-w rex-r rex-x rex-b (or rex-w #t)))
            ((= op 144) (%ad-finish-inst start-pos p 'nop '() #f))
            ((= op 195) (%ad-finish-inst start-pos p 'ret '() #f))
            ((= op 201) (%ad-finish-inst start-pos p 'leave '() #f))
            ((= op 153) (%ad-finish-inst start-pos p (if rex-w 'cqo 'cdq) '() #f))
            ((and (>= op 80) (<= op 87))
             (%ad-finish-inst start-pos p 'push
                              (list (%ad-gpr-name (+ (- op 80) (if rex-b 8 0)) #t)) #f))
            ((and (>= op 88) (<= op 95))
             (%ad-finish-inst start-pos p 'pop
                              (list (%ad-gpr-name (+ (- op 88) (if rex-b 8 0)) #t)) #f))
            ((and (>= op 184) (<= op 191))
             (let ((reg (%ad-gpr-name (+ (- op 184) (if rex-b 8 0)) rex-w)))
               (if rex-w
                   (let ((imm (%ad-u64-le bv p limit)))
                     (if imm (%ad-finish-inst start-pos (+ p 8) 'mov (list reg imm) #f) #f))
                   (let ((imm (%ad-u32-le bv p limit)))
                     (if imm (%ad-finish-inst start-pos (+ p 4) 'mov (list reg (%ad-s32 imm)) #f) #f)))))
            ((= op 232)
             (let ((d (%ad-u32-le bv p limit)))
               (if d
                   (let* ((npos (+ p 4)) (tgt (+ npos (%ad-s32 d))))
                     (%ad-finish-inst start-pos npos 'call (list tgt) tgt))
                   #f)))
            ((= op 233)
             (let ((d (%ad-u32-le bv p limit)))
               (if d
                   (let* ((npos (+ p 4)) (tgt (+ npos (%ad-s32 d))))
                     (%ad-finish-inst start-pos npos 'jmp (list tgt) tgt))
                   #f)))
            ((= op 235)
             (let ((b (%ad-u8 bv p limit)))
               (if b
                   (let* ((npos (+ p 1)) (tgt (+ npos (%ad-s8 b))))
                     (%ad-finish-inst start-pos npos 'jmp (list tgt) tgt))
                   #f)))
            ((and (>= op 112) (<= op 127))
             (let ((b (%ad-u8 bv p limit)))
               (if b
                   (let* ((npos (+ p 1)) (tgt (+ npos (%ad-s8 b))))
                     (%ad-finish-inst start-pos npos (%ad-jcc-mnemonic (- op 112)) (list tgt) tgt))
                   #f)))
            ((= op 199)
             (let ((mr (%ad-decode-modrm bv p limit rex-r rex-x rex-b is64)))
               (if (and mr (= (cadr mr) 0))
                   (let ((imm (%ad-u32-le bv (car mr) limit)))
                     (if imm
                         (%ad-finish-inst start-pos (+ (car mr) 4) 'mov
                                          (list (cadddr mr) (%ad-s32 imm)) #f)
                         #f))
                   #f)))
            ((= op 131)
             (let ((mr (%ad-decode-modrm bv p limit rex-r rex-x rex-b is64)))
               (if mr
                   (let ((imm (%ad-u8 bv (car mr) limit)))
                     (if imm
                         (%ad-finish-inst start-pos (+ (car mr) 1)
                                          (%ad-alu-op-from-reg (cadr mr))
                                          (list (cadddr mr) (%ad-s8 imm)) #f)
                         #f))
                   #f)))
            ((= op 129)
             (let ((mr (%ad-decode-modrm bv p limit rex-r rex-x rex-b is64)))
               (if mr
                   (let ((imm (%ad-u32-le bv (car mr) limit)))
                     (if imm
                         (%ad-finish-inst start-pos (+ (car mr) 4)
                                          (%ad-alu-op-from-reg (cadr mr))
                                          (list (cadddr mr) (%ad-s32 imm)) #f)
                         #f))
                   #f)))
            ((= op 255)
             (let ((mr (%ad-decode-modrm bv p limit rex-r rex-x rex-b #t)))
               (if mr
                   (let* ((subop (cadr mr))
                          (mnem (cond ((= subop 0) 'inc) ((= subop 1) 'dec)
                                      ((= subop 2) 'call) ((= subop 4) 'jmp)
                                      ((= subop 6) 'push) (else #f))))
                     (if mnem
                         (%ad-finish-inst start-pos (car mr) mnem (list (cadddr mr)) #f)
                         #f))
                   #f)))
            ((or (= op 137) (= op 139) (= op 141) (= op 99) (= op 133)
                 (= op 1) (= op 3) (= op 41) (= op 43) (= op 49) (= op 51)
                 (= op 33) (= op 35) (= op 9) (= op 11) (= op 57) (= op 59))
             (let ((mr (%ad-decode-modrm bv p limit rex-r rex-x rex-b rex-w)))
               (if (not mr)
                   #f
                   (let* ((npos (car mr))
                          (regop (caddr mr))
                          (rmop (cadddr mr))
                          (reg-dst? (or (= op 139) (= op 141) (= op 99)
                                        (= op 3) (= op 43) (= op 51)
                                        (= op 35) (= op 11) (= op 59)))
                          (mnem (cond ((or (= op 137) (= op 139)) 'mov)
                                      ((= op 141) 'lea)
                                      ((= op 99) 'movsxd)
                                      ((= op 133) 'test)
                                      ((or (= op 1) (= op 3)) 'add)
                                      ((or (= op 41) (= op 43)) 'sub)
                                      ((or (= op 49) (= op 51)) 'xor)
                                      ((or (= op 33) (= op 35)) 'and)
                                      ((or (= op 9) (= op 11)) 'or)
                                      (else 'cmp)))
                          (opnds (if reg-dst? (list regop rmop) (list rmop regop))))
                     (%ad-finish-inst start-pos npos mnem opnds #f)))))
            (else #f))))))

(define (x86-decode-inst bv pos)
  (let ((blen (bytevector-length bv)))
    (if (or (< pos 0) (>= pos blen))
        #f
        (let ((limit (let ((cap (+ pos 15))) (if (< cap blen) cap blen))))
          (or (let loop ((p pos) (rex-w #f) (rex-r #f) (rex-x #f) (rex-b #f) (has-66? #f))
                (let ((b (%ad-u8 bv p limit)))
                  (if (not b)
                      #f
                      (cond
                        ((= b 102) (loop (+ p 1) rex-w rex-r rex-x rex-b #t))
                        ((and (>= b 64) (<= b 79))
                         (let ((low (modulo b 16)))
                           (loop (+ p 1)
                                 (>= low 8)
                                 (= (modulo (quotient low 4) 2) 1)
                                 (= (modulo (quotient low 2) 2) 1)
                                 (= (modulo low 2) 1)
                                 has-66?)))
                        (else (%ad-decode-main bv pos p limit rex-w rex-r rex-x rex-b has-66?))))))
              (list pos 1 'db (list (bytevector-u8-ref bv pos)) #f))))))

(define (x86-disasm-slice bv max-insts)
  (if (not (bytevector? bv))
      '()
      (let ((blen (bytevector-length bv))
            (cap (if (and max-insts (> max-insts 0)) max-insts 65536)))
        (let loop ((pos 0) (cnt 0) (acc '()))
          (if (or (>= pos blen) (>= cnt cap))
              (reverse acc)
              (let ((inst (x86-decode-inst bv pos)))
                (if (not inst)
                    (reverse acc)
                    (let ((step (cadr inst)))
                      (loop (+ pos (if (> step 0) step 1))
                            (+ cnt 1)
                            (cons inst acc))))))))))

;;; -----------------------------------------------------------------------
;;; 3. Basic-Block CFG Recovery (`cfg-build-from-disasm`)
;;; -----------------------------------------------------------------------

(define (%ad-jcc-mnemonic? mnem)
  (memq mnem '(jo jno jb jae je jne jbe ja js jns jp jnp jl jge jle jg)))

(define (%ad-insert-sorted-uniq-int x lst)
  (cond
    ((null? lst) (list x))
    ((= x (car lst)) lst)
    ((< x (car lst)) (cons x lst))
    (else (cons (car lst) (%ad-insert-sorted-uniq-int x (cdr lst))))))

(define (%ad-inst-offsets insts)
  (map (lambda (x) (car x)) insts))

(define (%ad-collect-leaders insts)
  (if (null? insts)
      '()
      (let* ((valid-offs (%ad-inst-offsets insts))
             (first-off (car (car insts))))
        (let loop ((xs insts) (leaders (list first-off)))
          (if (null? xs)
              leaders
              (let* ((inst (car xs))
                     (off (list-ref inst 0))
                     (len (list-ref inst 1))
                     (mnem (list-ref inst 2))
                     (tgt (list-ref inst 4))
                     (fall (+ off len))
                     (is-term? (or (eq? mnem 'jmp) (eq? mnem 'ret) (%ad-jcc-mnemonic? mnem)))
                     (l1 (if (and is-term? (memv fall valid-offs))
                             (%ad-insert-sorted-uniq-int fall leaders)
                             leaders))
                     (l2 (if (and tgt (memv tgt valid-offs) (not (eq? mnem 'call)))
                             (%ad-insert-sorted-uniq-int tgt l1)
                             l1)))
                (loop (cdr xs) l2)))))))

(define (%ad-bb-id idx)
  (string->symbol (string-append "bb" (number->string idx))))

(define (%ad-make-off-bb-map leaders)
  (let loop ((ls leaders) (idx 0) (acc '()))
    (if (null? ls)
        (reverse acc)
        (loop (cdr ls) (+ idx 1) (cons (cons (car ls) (%ad-bb-id idx)) acc)))))

(define (%ad-lookup-bb off off->bb)
  (let ((hit (assv off off->bb)))
    (if hit (cdr hit) #f)))

(define (%ad-partition-blocks insts leaders off->bb)
  (let loop ((ls leaders) (rem insts) (acc '()))
    (if (null? ls)
        (reverse acc)
        (let* ((s-off (car ls))
               (next-leader (if (pair? (cdr ls)) (cadr ls) #f))
               (bb-id (%ad-lookup-bb s-off off->bb)))
          (let take ((xs rem) (binsts '()))
            (if (or (null? xs)
                    (and next-leader (>= (car (car xs)) next-leader)))
                (let* ((ordered (reverse binsts))
                       (last-inst (if (pair? binsts) (car binsts) #f))
                       (e-off (if last-inst (+ (car last-inst) (cadr last-inst)) s-off))
                       (succs
                        (if (not last-inst)
                            '()
                            (let ((mnem (list-ref last-inst 2))
                                  (tgt (list-ref last-inst 4))
                                  (fall (+ (car last-inst) (cadr last-inst))))
                              (cond
                                ((eq? mnem 'ret) '())
                                ((eq? mnem 'jmp)
                                 (let ((tb (if tgt (%ad-lookup-bb tgt off->bb) #f)))
                                   (if tb (list tb) '())))
                                ((%ad-jcc-mnemonic? mnem)
                                 (let* ((tb (if tgt (%ad-lookup-bb tgt off->bb) #f))
                                        (fb (%ad-lookup-bb fall off->bb))
                                        (s1 (if fb (list fb) '())))
                                   (if tb (cons tb s1) s1)))
                                (else
                                 (let ((fb (%ad-lookup-bb fall off->bb)))
                                   (if fb (list fb) '()))))))))
                  (loop (cdr ls)
                        xs
                        (cons (list 'bb
                                    (list 'id bb-id)
                                    (list 'start-off s-off)
                                    (list 'end-off e-off)
                                    (list 'insts ordered)
                                    (list 'succs succs))
                              acc)))
                (take (cdr xs) (cons (car xs) binsts))))))))

(define (cfg-build-from-disasm insts)
  (if (null? insts)
      (list 'cfg '())
      (let* ((leaders (%ad-collect-leaders insts))
             (off->bb (%ad-make-off-bb-map leaders))
             (blocks (%ad-partition-blocks insts leaders off->bb)))
        (list 'cfg blocks))))

;;; -----------------------------------------------------------------------
;;; 4. Structural & Semantic ELF Diff Engine (`elf-analyze-diff`)
;;; -----------------------------------------------------------------------

(define (%ad-normalize-inst inst off->bb)
  (let ((mnem (list-ref inst 2))
        (opnds (list-ref inst 3))
        (tgt (list-ref inst 4)))
    (if (and tgt (not (eq? mnem 'call)))
        (let ((tb (%ad-lookup-bb tgt off->bb)))
          (list mnem (list (or tb (list 'ext-off tgt)))))
        (list mnem opnds))))

(define (%ad-inst->str inst)
  (let ((mnem (symbol->string (list-ref inst 2)))
        (opnds (list-ref inst 3)))
    (if (null? opnds)
        mnem
        (string-append mnem " "
                       (let loop ((xs opnds) (first? #t) (acc ""))
                         (if (null? xs)
                             acc
                             (let ((s (let ((p (open-output-string)))
                                        (write (car xs) p)
                                        (get-output-string p))))
                               (loop (cdr xs) #f
                                     (if first? s (string-append acc ", " s))))))))))

(define (%ad-diff-block-insts bb-id i1s i2s o2b1 o2b2)
  (let loop ((a i1s) (b i2s) (diffs '()))
    (cond
      ((and (null? a) (null? b)) (reverse diffs))
      ((null? a)
       (let ((ib (car b)))
         (loop a (cdr b)
               (cons (list bb-id 'inserted #f #f (car ib) (%ad-inst->str ib)) diffs))))
      ((null? b)
       (let ((ia (car a)))
         (loop (cdr a) b
               (cons (list bb-id 'deleted (car ia) (%ad-inst->str ia) #f #f) diffs))))
      (else
       (let* ((ia (car a))
              (ib (car b))
              (na (%ad-normalize-inst ia o2b1))
              (nb (%ad-normalize-inst ib o2b2)))
         (if (equal? na nb)
             (loop (cdr a) (cdr b) diffs)
             (loop (cdr a) (cdr b)
                   (cons (list bb-id 'changed (car ia) (%ad-inst->str ia) (car ib) (%ad-inst->str ib))
                         diffs))))))))

(define (%ad-diff-cfg cfg1 cfg2)
  (let* ((bs1 (cadr cfg1))
         (bs2 (cadr cfg2))
         (o2b1 (map (lambda (b) (cons (cadr (assq 'start-off (cdr b))) (cadr (assq 'id (cdr b))))) bs1))
         (o2b2 (map (lambda (b) (cons (cadr (assq 'start-off (cdr b))) (cadr (assq 'id (cdr b))))) bs2)))
    (let loop ((a bs1) (b bs2) (acc '()))
      (cond
        ((and (null? a) (null? b)) acc)
        ((null? a)
         (let ((bid (cadr (assq 'id (cdr (car b))))))
           (loop a (cdr b) (append acc (list (list bid 'extra-block #f #f #f #f))))))
        ((null? b)
         (let ((bid (cadr (assq 'id (cdr (car a))))))
           (loop (cdr a) b (append acc (list (list bid 'missing-block #f #f #f #f))))))
        (else
         (let* ((ba (car a))
                (bb (car b))
                (bid (cadr (assq 'id (cdr ba))))
                (i1 (cadr (assq 'insts (cdr ba))))
                (i2 (cadr (assq 'insts (cdr bb))))
                (bdiffs (%ad-diff-block-insts bid i1 i2 o2b1 o2b2)))
           (loop (cdr a) (cdr b) (append acc bdiffs))))))))

(define (%ad-bv-equal? b1 b2)
  (let ((n1 (bytevector-length b1))
        (n2 (bytevector-length b2)))
    (if (not (= n1 n2))
        #f
        (let loop ((i 0))
          (cond
            ((>= i n1) #t)
            ((= (bytevector-u8-ref b1 i) (bytevector-u8-ref b2 i)) (loop (+ i 1)))
            (else #f))))))

(define (%ad-fn-match-name? entry target-str)
  (let ((nm (car entry))
        (pref (string-append "ulisp_fn_" target-str)))
    (or (string=? nm target-str) (string=? nm pref))))

(define (%ad-find-fn-entry fns nm)
  (let loop ((xs fns))
    (cond
      ((null? xs) #f)
      ((string=? (car (car xs)) nm) (car xs))
      (else (loop (cdr xs))))))

(define (%ad-filter-fns fns target-fn-or-false)
  (if (not target-fn-or-false)
      fns
      (let ((tstr (%vt-sym-name-str target-fn-or-false)))
        (let loop ((xs fns) (acc '()))
          (if (null? xs)
              (reverse acc)
              (if (%ad-fn-match-name? (car xs) tstr)
                  (loop (cdr xs) (cons (car xs) acc))
                  (loop (cdr xs) acc)))))))

(define (elf-analyze-diff elf1-bv elf2-bv target-fn-or-false)
  (let ((r1 (elf64-list-text-functions elf1-bv))
        (r2 (elf64-list-text-functions elf2-bv)))
    (cond
      ((not (and (pair? r1) (eq? (car r1) 'ok))) r1)
      ((not (and (pair? r2) (eq? (car r2) 'ok))) r2)
      (else
       (let* ((fns1 (%ad-filter-fns (cadr r1) target-fn-or-false))
              (fns2 (%ad-filter-fns (cadr r2) target-fn-or-false)))
         (if (and target-fn-or-false (null? fns1) (null? fns2))
             (list 'error 'missing-symbol (%vt-sym-name-str target-fn-or-false))
             (let* ((removed
                     (let loop ((xs fns1) (acc '()))
                       (if (null? xs)
                           (reverse acc)
                           (let ((nm (car (car xs))))
                             (if (%ad-find-fn-entry fns2 nm)
                                 (loop (cdr xs) acc)
                                 (loop (cdr xs) (cons nm acc)))))))
                    (added
                     (let loop ((xs fns2) (acc '()))
                       (if (null? xs)
                           (reverse acc)
                           (let ((nm (car (car xs))))
                             (if (%ad-find-fn-entry fns1 nm)
                                 (loop (cdr xs) acc)
                                 (loop (cdr xs) (cons nm acc)))))))
                    (mod-diffs
                     (let loop ((xs fns1) (checked 0) (acc '()))
                       (if (null? xs)
                           (cons checked (reverse acc))
                           (let* ((e1 (car xs))
                                  (nm (car e1))
                                  (e2 (%ad-find-fn-entry fns2 nm)))
                             (if (not e2)
                                 (loop (cdr xs) checked acc)
                                 (let ((bv1 (list-ref e1 3))
                                       (bv2 (list-ref e2 3)))
                                   (if (%ad-bv-equal? bv1 bv2)
                                       (loop (cdr xs) (+ checked 1) acc)
                                       (let* ((ins1 (x86-disasm-slice bv1 65536))
                                              (ins2 (x86-disasm-slice bv2 65536))
                                              (cfg1 (cfg-build-from-disasm ins1))
                                              (cfg2 (cfg-build-from-disasm ins2))
                                              (cdiffs (%ad-diff-cfg cfg1 cfg2)))
                                         (loop (cdr xs)
                                               (+ checked 1)
                                               (cons (list 'fn-diff
                                                           (list 'fn nm)
                                                           (list 'bb-count-1 (length (cadr cfg1)))
                                                           (list 'bb-count-2 (length (cadr cfg2)))
                                                           (list 'diffs cdiffs))
                                                     acc))))))))))
                    (checked (car mod-diffs))
                    (mods (cdr mod-diffs)))
               (if (and (null? removed) (null? added) (null? mods))
                   (list 'identical checked)
                   (list 'diff
                         (list 'added added)
                         (list 'removed removed)
                         (list 'modified mods))))))))))

(define (%ad-print-report res)
  (cond
    ((and (pair? res) (eq? (car res) 'identical))
     (display "[analyze-diff] IDENTICAL across ")
     (display (cadr res))
     (display " function(s).\n"))
    ((and (pair? res) (eq? (car res) 'diff))
     (let ((added (cadr (assq 'added (cdr res))))
           (removed (cadr (assq 'removed (cdr res))))
           (mods (cadr (assq 'modified (cdr res)))))
       (display "[analyze-diff] DIFF DETECTED:\n")
       (if (pair? added)
           (begin (display "  Added functions: ") (write added) (newline)))
       (if (pair? removed)
           (begin (display "  Removed functions: ") (write removed) (newline)))
       (for-each
        (lambda (fd)
          (let ((nm (cadr (assq 'fn (cdr fd))))
                (n1 (cadr (assq 'bb-count-1 (cdr fd))))
                (n2 (cadr (assq 'bb-count-2 (cdr fd))))
                (ds (cadr (assq 'diffs (cdr fd)))))
            (display "  Function ") (display nm)
            (display " (CFG blocks: ") (display n1)
            (display " vs ") (display n2) (display "):\n")
            (for-each
             (lambda (d)
               (display "    [") (display (list-ref d 0)) (display "] ")
               (display (list-ref d 1)) (display " @")
               (display (list-ref d 2)) (display " \"") (display (list-ref d 3))
               (display "\" vs @") (display (list-ref d 4))
               (display " \"") (display (list-ref d 5)) (display "\"\n"))
             ds)))
        mods)))
    (else
     (display "[analyze-diff] ERROR: ")
     (write res)
     (newline))))

(define (analyze-diff-files path1 path2 target-fn-or-false)
  (if (or (not (%proof-safe-io-path? path1))
          (not (%proof-safe-io-path? path2)))
      (begin
        (proof-report-error!
         'AXIOM-VERIFY-TEXT-FAIL (list path1 path2)
         "Unsafe path rejected in --analyze-diff (CWE-22)"
         "Use clean relative or workspace paths without '..' or shell metacharacters.")
        #f)
      (if (or (not (file-exists? path1))
              (not (file-exists? path2)))
          (begin
            (proof-report-error!
             'AXIOM-VERIFY-TEXT-FAIL (list path1 path2)
             "Input ELF file does not exist in --analyze-diff"
             "Check both ELF/object file paths.")
            #f)
          (let* ((bv1 (read-binary-file-to-bytevector path1))
                 (bv2 (read-binary-file-to-bytevector path2))
                 (res (elf-analyze-diff bv1 bv2 target-fn-or-false)))
            (%ad-print-report res)
            (and (pair? res) (eq? (car res) 'identical))))))
