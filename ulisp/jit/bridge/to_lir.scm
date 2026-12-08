;;; =======================================================================
;;; MLisp Bridge: Trace to ULisp Low-Level IR (to_lir.scm)
;;; Conforms to DSN-34 Architecture Specification & Issue #507
;;;
;;; 100% Pure Scheme Implementation:
;;; Transforms optimized MLisp S-expression traces into canonical
;;; ULisp %lir-program structures (Pass 6 specification).
;;; The resulting LIR can be directly emitted to native assembly or C
;;; via ULisp's multi-backend code generators (Pass 7).
;;; =======================================================================

;;; Map symbolic variable names to LIR virtual registers or stack offsets
(define *reg-pool* '(%ret %arg2 %arg3 %tmp0))

(define (allocate-lir-registers vars)
  (let loop ((vs vars)
             (pool *reg-pool*)
             (stack-offset -16)
             (vmap '()))
    (if (null? vs)
        vmap
        (let ((v (car vs)))
          (if (not (null? pool))
              (loop (cdr vs) (cdr pool) stack-offset
                    (cons (cons v (car pool)) vmap))
              (loop (cdr vs) pool (- stack-offset 8)
                    (cons (cons v (list '%stack stack-offset)) vmap)))))))

;;; Resolve an operand to its allocated LIR register/stack slot, or immediate
(define (lir-opnd vmap x)
  (cond
    ((number? x) x)
    ((boolean? x) (if x 111 47))
    ((symbol? x)
     (let ((entry (assq x vmap)))
       (if entry (cdr entry) '%ret)))
    (else x)))

;;; Generate unique labels for trace control flow
(define *trace-label-counter* 0)

(define (gen-trace-label prefix)
  (set! *trace-label-counter* (+ *trace-label-counter* 1))
  (let ((p-str (if (symbol? prefix) (symbol->string prefix) (number->string prefix))))
    (string->symbol (string-append "jit_" p-str "_"
                                   (number->string *trace-label-counter*)))))

;;; Translate a single trace instruction into LIR instruction(s)
(define (trace-inst->lir inst vmap loop-entry-lbl loop-jump-lbl)
  (let ((op (car inst)))
    (case op
      ;; Loop entry marker -> %label
      ((%trace-loop-entry)
       (list (list '%label loop-entry-lbl)))

      ;; Loop jump marker -> %jump back to loop entry
      ((%trace-loop-jump)
       (list (list '%jump loop-entry-lbl)))

      ;; Assignment / Move
      ((%mov)
       (let* ((dst (lir-opnd vmap (cadr inst)))
              (src (lir-opnd vmap (caddr inst))))
         (list (list '%mov dst src))))

      ;; Binary arithmetic (%add dst arg1 arg2)
      ((%add)
       (let* ((dst (lir-opnd vmap (cadr inst)))
              (arg1 (lir-opnd vmap (caddr inst)))
              (arg2 (lir-opnd vmap (cadddr inst))))
         (if (equal? dst arg1)
             ;; In-place: dst += arg2
             (list (list '%add dst arg2))
             ;; Two-step: dst = arg1; dst += arg2
             (list (list '%mov dst arg1)
                   (list '%add dst arg2)))))

      ;; Binary subtraction (%sub dst arg1 arg2)
      ((%sub)
       (let* ((dst (lir-opnd vmap (cadr inst)))
              (arg1 (lir-opnd vmap (caddr inst)))
              (arg2 (lir-opnd vmap (cadddr inst))))
         (if (equal? dst arg1)
             (list (list '%sub dst arg2))
             (list (list '%mov dst arg1)
                   (list '%sub dst arg2)))))

      ;; Binary multiplication (%mul dst arg1 arg2)
      ((%mul)
       (let* ((dst (lir-opnd vmap (cadr inst)))
              (arg1 (lir-opnd vmap (caddr inst)))
              (arg2 (lir-opnd vmap (cadddr inst))))
         (if (equal? dst arg1)
             (list (list '%imul dst arg2))
             (list (list '%mov dst arg1)
                   (list '%imul dst arg2)))))

      ;; Speculative Guard (%guard cond-type arg1 arg2 fail-lbl)
      ((%guard)
       (let* ((cond-type (cadr inst))
              (arg1 (lir-opnd vmap (caddr inst)))
              (arg2 (lir-opnd vmap (cadddr inst)))
              (fail-lbl (car (cddddr inst)))
              (ok-lbl (gen-trace-label 'guard_ok)))
         (case cond-type
           ;; Type fixnum check: test if lowest 2 bits are zero
           ((type-fixnum fixnum-check)
            (list (list '%mov '%arg2 arg1)
                  (list '%bit-and '%arg2 3)
                  (list '%cmp '%arg2 0)
                  (list '%jump-if-zero ok-lbl)
                  (list '%jump fail-lbl)
                  (list '%label ok-lbl)))

           ;; Comparison guards
           ((cmp-lt <)
            (list (list '%cmp arg1 arg2)
                  ;; if arg1 < arg2, continue to ok-lbl, else bail out
                  (list '%set-boolean '%ret "setl")
                  (list '%cmp '%ret 111)   ; 111 is #t
                  (list '%jump-if-zero ok-lbl)
                  (list '%jump fail-lbl)
                  (list '%label ok-lbl)))

           ((cmp-ge >=)
            (list (list '%cmp arg1 arg2)
                  (list '%set-boolean '%ret "setge")
                  (list '%cmp '%ret 111)
                  (list '%jump-if-zero ok-lbl)
                  (list '%jump fail-lbl)
                  (list '%label ok-lbl)))

           (else
            (list (list '%cmp arg1 arg2)
                  (list '%jump-if-zero ok-lbl)
                  (list '%jump fail-lbl)
                  (list '%label ok-lbl))))))

      ;; Fallback: preserve
      (else
       (list inst)))))

;;; Collect all variable symbols referenced in a trace
(define (collect-trace-variables body)
  (let loop ((rest body)
             (acc '()))
    (if (null? rest)
        acc
        (let* ((inst (car rest))
               (args (cdr inst))
               (syms (filter (lambda (x)
                               (and (symbol? x)
                                    (not (memq x '(%guard cmp-lt cmp-ge %mov %add %sub %mul)))))
                             args)))
          (loop (cdr rest) (append syms acc))))))

;;; Collect all failure labels from remaining guards in a trace
(define (collect-guard-fail-labels body)
  (let loop ((rest body) (acc '()))
    (if (null? rest)
        (reverse acc)
        (let ((inst (car rest)))
          (if (and (pair? inst) (eq? (car inst) '%guard))
              (let ((fail-lbl (car (cddddr inst))))
                (if (memq fail-lbl acc)
                    (loop (cdr rest) acc)
                    (loop (cdr rest) (cons fail-lbl acc))))
              (loop (cdr rest) acc))))))

;;; Synthesize an On-Stack Replacement (OSR) bailout adapter block (Issue #520)
;;; Restores VM frame/registers and exits JIT trace back to Scheme interpreter
(define (synthesize-osr-adapter fail-lbl vmap)
  (let* ((lbl-sym (if (symbol? fail-lbl) fail-lbl (string->symbol (number->string fail-lbl))))
         ;; Rebox unboxed integer virtual registers if needed (val << 2 for Fixnum tagging)
         (rebox-insts
          (map (lambda (entry)
                 (let ((loc (cdr entry)))
                   (if (and (symbol? loc) (not (eq? loc '%ret)))
                       (list '%sal loc 2)
                       #f)))
               vmap))
         (valid-rebox (filter (lambda (x) x) rebox-insts)))
    (append (list (list '%label lbl-sym))
            (append valid-rebox
                    (list (list '%mov '%ret 255) ; OSR deopt bailout sentinel
                          (list '%return))))))

;;; Extract and register any embedded deopt snapshots in trace guards (Issue #900)
(define (%to-lir-concat-lists lists)
  (if (null? lists)
      '()
      (append (car lists) (%to-lir-concat-lists (cdr lists)))))

(define (register-trace-deopt-snapshots! body)
  (for-each (lambda (inst)
              (if (and (pair? inst) (eq? (car inst) '%guard))
                  (let* ((fail-lbl (car (cddddr inst)))
                         (extra (cdr (cddddr inst))))
                    (if (not (null? extra))
                        (let ((snap (car extra)))
                          (if (and (pair? snap) (eq? (car snap) '%deopt-snapshot))
                              (register-deopt-snapshot! fail-lbl snap)))))))
            body))

;;; Translate complete MLisp trace S-expression to canonical ULisp %lir-program
(define (trace->lir-program trace)
  (if (not (and (pair? trace) (eq? (car trace) '%trace-loop)))
      (error "Invalid trace format for LIR bridge:" trace)
      (let* ((fields (cdr trace))
             (pc-entry (assq '%pc fields))
             (pc (if pc-entry (cadr pc-entry) 'loop_main))
             (body-entry (assq '%body fields))
             (body (if body-entry (cadr body-entry) '()))
             (vars (collect-trace-variables body))
             (vmap (allocate-lir-registers vars))
             (pc-str (if (symbol? pc) (symbol->string pc) (number->string pc)))
             (loop-entry-lbl (gen-trace-label (string->symbol (string-append "entry_" pc-str))))
             (loop-jump-lbl (gen-trace-label (string->symbol (string-append "jump_" pc-str))))
             ;; Translate all trace instructions into LIR stream
             (lir-insts
              (%to-lir-concat-lists
               (map (lambda (inst)
                      (trace-inst->lir inst vmap loop-entry-lbl loop-jump-lbl))
                    body)))
             ;; Collect guard bailout targets and synthesize OSR bailout adapters
             (fail-lbls (collect-guard-fail-labels body))
             (osr-blocks
              (%to-lir-concat-lists
               (map (lambda (lbl) (synthesize-osr-adapter lbl vmap)) fail-lbls)))
             ;; Add entry initialization, main trace loop, exit return, and OSR blocks
             (full-body
              (%to-lir-concat-lists
               (list (list (list '%label (string->symbol (string-append "jit_func_" pc-str))))
                     lir-insts
                     (list '(%return))
                     osr-blocks))))
        ;; Register any deopt snapshots embedded in guards
        (register-trace-deopt-snapshots! body)
        (list '%lir-program
              '(strings ())
              '(%lir-functions ())
              (list '%lir-main
                    '(frame-size 32)
                    (list 'body full-body))))))

;;; =======================================================================
;;; MLisp In-Memory x86-64 Emitter & Assembler Wiring (Issue #901)
;;; Conforms to DSN-33 Architecture Specification & Issue #901
;;; =======================================================================

;;; Convert LIR operand to GNU Intel-syntax string
(define (lir-opnd->intel-asm opnd)
  (cond
    ((number? opnd) (number->string opnd))
    ((boolean? opnd) (if opnd "111" "47"))
    ((symbol? opnd)
     (case opnd
       ((%ret)  "rax")  ((%arg0) "rdi") ((%arg1) "rsi") ((%arg2) "rdx")
       ((%arg3) "rcx")  ((%arg4) "r8")  ((%arg5) "r9")  ((%tmp0) "r10")
       ((%tmp1) "r11")  ((%tmp2) "rbx") ((%tmp3) "r15") ((%hp)   "r12")
       ((%env)  "r13")  ((%hlim) "r14") ((%fp)   "rbp") ((%sp)   "rsp")
       ((%ret8) "al")
       ((%f0)  "xmm0")  ((%f1)  "xmm1")  ((%f2)  "xmm2")  ((%f3)  "xmm3")
       ((%f4)  "xmm4")  ((%f5)  "xmm5")  ((%f6)  "xmm6")  ((%f7)  "xmm7")
       ((%f8)  "xmm8")  ((%f9)  "xmm9")  ((%f10) "xmm10") ((%f11) "xmm11")
       ((%f12) "xmm12") ((%f13) "xmm13") ((%f14) "xmm14") ((%f15) "xmm15")
       (else
        (let ((s (symbol->string opnd)))
          (if (and (> (string-length s) 1) (char=? (string-ref s 0) #\%))
              (substring s 1 (string-length s))
              s)))))
    ((and (pair? opnd) (eq? (car opnd) '%stack))
     (let ((off (cadr opnd)))
       (if (< off 0)
           (string-append "qword ptr [rbp - " (number->string (- 0 off)) "]")
           (string-append "qword ptr [rbp + " (number->string off) "]"))))
    (else (write-to-string opnd))))

;;; Translate single LIR instruction into list of Intel-syntax assembly lines
(define (lir-inst->x86-asm-lines inst)
  (let ((op (car inst)))
    (case op
      ((%label)
       (list (string-append (symbol->string (cadr inst)) ":")))
      ((%jump)
       (list (string-append "    jmp " (symbol->string (cadr inst)))))
      ((%jump-if-zero)
       (list (string-append "    jz " (symbol->string (cadr inst)))))
      ((%mov)
       (list (string-append "    mov " (lir-opnd->intel-asm (cadr inst)) ", " (lir-opnd->intel-asm (caddr inst)))))
      ((%add)
       (list (string-append "    add " (lir-opnd->intel-asm (cadr inst)) ", " (lir-opnd->intel-asm (caddr inst)))))
      ((%sub)
       (list (string-append "    sub " (lir-opnd->intel-asm (cadr inst)) ", " (lir-opnd->intel-asm (caddr inst)))))
      ((%imul)
       (list (string-append "    imul " (lir-opnd->intel-asm (cadr inst)) ", " (lir-opnd->intel-asm (caddr inst)))))
      ((%sal)
       (list (string-append "    sal " (lir-opnd->intel-asm (cadr inst)) ", " (lir-opnd->intel-asm (caddr inst)))))
      ((%bit-and)
       (list (string-append "    and " (lir-opnd->intel-asm (cadr inst)) ", " (lir-opnd->intel-asm (caddr inst)))))
      ((%cmp)
       (list (string-append "    cmp " (lir-opnd->intel-asm (cadr inst)) ", " (lir-opnd->intel-asm (caddr inst)))))
      ((%set-boolean)
       (let ((set-mnem (caddr inst)))
         (list (string-append "    " set-mnem " al")
               "    movzx eax, al"
               "    cmp eax, 1"
               "    mov rax, 47"
               "    mov rcx, 111"
               "    cmove rax, rcx")))
      ((%return)
       (list "    ret"))
      (else
       '()))))

;;; Translate %lir-program into full list of x86-64 Intel-syntax assembly lines
(define (lir-program->x86-asm-lines lir-prog)
  (let* ((fields (cdr lir-prog))
         (main-clause (assq '%lir-main fields))
         (body-clause (if main-clause (assq 'body (cdr main-clause)) #f))
         (insts (if body-clause (cadr body-clause) '()))
         (header '("    .intel_syntax noprefix"
                   "    .text"
                   "    .globl jit_entry"
                   "jit_entry:"))
         (lines (%to-lir-concat-lists (map lir-inst->x86-asm-lines insts))))
    (append header lines)))

;;; Translate MLisp trace directly to Intel-syntax assembly lines
(define (trace->x86-asm-lines trace)
  (let ((lir-prog (trace->lir-program trace)))
    (lir-program->x86-asm-lines lir-prog)))

;;; End-to-end: Compile trace directly to native x86-64 machine code bytevector via 144a assembler
(define (trace->x86-machine-code trace)
  (let* ((asm-lines (trace->x86-asm-lines trace))
         (res (assemble-x86-lines asm-lines)))
    (car res))) ; Returns text-bv
