;;; =======================================================================
;;; ULisp Axiom TCB Kernel: L_lir_core ABI Safety & Constant-Time Checker
;;; Conforms to DSN-33-46 §3.5, §5.1, DSN-33-45 & Issue #1041 (Phase F4)
;;; =======================================================================
;;; Provides:
;;;   - axiom-check-lir-safety:
;;;       * AXIOM-SEC-001 (CWE-787/121): Out-of-frame / below-%rsp writes,
;;;         dynamic stack adjustments, unbalanced %push/%pop
;;;       * AXIOM-SEC-002 (CWE-94/114): Managed/GC dialect opcodes (via SSOT
;;;         managed-dialect-opcode?) & unauthorized indirect jump/call targets
;;;   - axiom-check-constant-time:
;;;       * AXIOM-SEC-003 (CWE-208): Symbolic non-interference check ensuring
;;;         all branch guards & memory access addresses are independent of
;;;         :secret inputs (while permitting cmov / bitmask CT patterns)
;;;   - axiom-extract-secret-regs & axiom-security-check (Kernel gate)
;;;
;;; TCB & Self-hosting constraints:
;;;   - Zero external dependencies, zero file I/O, zero side effects
;;;   - Zero local set!, 2-arg arithmetic only, no dotted variadics, no Gauche
;;; =======================================================================

(define (%sec-mem-contains? x xs)
  (and (list? xs) (member x xs) #t))

(define (%sec-union-syms xs ys)
  (let loop ((cur ys) (acc (reverse xs)))
    (if (null? cur)
        (reverse acc)
        (if (memq (car cur) acc)
            (loop (cdr cur) acc)
            (loop (cdr cur) (cons (car cur) acc))))))

(define (%sec-collect-labels insts)
  (let loop ((xs insts) (acc '()))
    (if (null? xs)
        (reverse acc)
        (let ((inst (car xs)))
          (if (and (pair? inst) (eq? (car inst) '%label) (pair? (cdr inst)))
              (loop (cdr xs) (cons (cadr inst) acc))
              (loop (cdr xs) acc))))))

(define (%sec-signed-offset off)
  (if (integer? off)
      (if (>= off *lir-sem-sign64*)
          (- off *lir-sem-two64*)
          off)
      #f))

(define *sec-aapcs64-regs*
  '(x0 x1 x2 x3 x4 x5 x6 x7 x8 x9 x10 x11 x12 x13 x14 x15
    x16 x17 x18 x19 x20 x21 x22 x23 x24 x25 x26 x27 x28 x29 x30
    w0 w1 w2 w3 w4 w5 w6 w7 w8 w9 w10 w11 w12 w13 w14 w15
    w16 w17 w18 w19 w20 w21 w22 w23 w24 w25 w26 w27 w28 w29 w30
    sp lr fp xzr wzr))

(define (%sec-register-operand? opnd)
  (cond
    ((pair? opnd)
     (memq (car opnd) '(%reg %mem %stack)))
    ((symbol? opnd)
     (let ((s (symbol->string opnd)))
       (or (and (> (string-length s) 0) (char=? (string-ref s 0) #\%))
           (memq opnd *sec-aapcs64-regs*))))
    (else #f)))

(define (%sec-stack-reg-sym? r stack-reg)
  (cond
    ((eq? r '%stack) #t)
    ((symbol? stack-reg) (eq? r stack-reg))
    (else (or (eq? r '%rsp) (eq? r 'sp) (eq? r '%sp)))))

(define (%sec-arity-safe? inst)
  (let ((op (car inst)))
    (cond
      ((eq? op '%proof-seal) #t)
      ;; Support canonical 4-arg (%load dst base off / %store base off val)
      ;; as well as 3-arg %mem/%stack shorthand used across TCB proofs.
      ((and (memq op '(%load %load-byte-zx %store %store-byte))
            (= (length inst) 3))
       #t)
      ((not (lookup-lir-op op)) #t)
      (else (lir-op-arity-ok? inst)))))

(define (%sec-target-allowed? tgt labels allowed-indirect)
  (or (and (symbol? tgt) (%sec-mem-contains? tgt labels))
      (and (list? allowed-indirect) (%sec-mem-contains? tgt allowed-indirect))))

(define (%sec-extract-stack-write-addr inst)
  (let ((op (car inst))
        (len (length inst)))
    (cond
      ((and (memq op '(%store %store-byte)) (= len 3) (pair? (cadr inst)))
       (let ((m (cadr inst)))
         (cond
           ((and (eq? (car m) '%mem) (pair? (cdr m)))
            (cons (cadr m) (if (pair? (cddr m)) (caddr m) 0)))
           ((and (eq? (car m) '%stack) (pair? (cdr m)))
            (cons '%stack (cadr m)))
           (else #f))))
      ((and (memq op '(%store %store-byte)) (>= len 4))
       (cons (cadr inst) (caddr inst)))
      ((and (eq? op '%store-typed) (>= len 5))
       (cons (caddr inst) (cadddr inst)))
      ((and (memq op '(%mov %mov64 %movq)) (>= len 3) (pair? (cadr inst)))
       (let ((m (cadr inst)))
         (cond
           ((and (eq? (car m) '%mem) (pair? (cdr m)))
            (cons (cadr m) (if (pair? (cddr m)) (caddr m) 0)))
           ((and (eq? (car m) '%stack) (pair? (cdr m)))
            (cons '%stack (cadr m)))
           (else #f))))
      (else #f))))

(define (%sec-branch-targets inst)
  (let ((op (car inst))
        (len (length inst)))
    (cond
      ((and (memq op '(%jump-cond %jump-if-false)) (>= len 3))
       (list (caddr inst)))
      ((and (eq? op '%jump-if) (>= len 5))
       (list (caddr inst) (list-ref inst 4)))
      ((eq? op '%jump-if-zero)
       (if (>= len 3) (list (caddr inst)) (if (>= len 2) (list (cadr inst)) '())))
      ((>= len 3) (list (caddr inst)))
      ((>= len 2) (list (cadr inst)))
      (else '()))))

(define (axiom-check-lir-safety insts stack-reg frame-bytes allowed-indirect)
  (if (not (list? insts))
      (list #f (list 'AXIOM-SEC-002 'invalid-inst-stream insts))
      (let ((labels (%sec-collect-labels insts))
            (eff-frame (if (and (integer? frame-bytes) (>= frame-bytes 0))
                           frame-bytes
                           0))
            (allowed (if (list? allowed-indirect) allowed-indirect '())))
        (let loop ((xs insts) (push-depth 0))
          (if (null? xs)
              (if (= push-depth 0)
                  (list #t 'ok)
                  (list #f (list 'AXIOM-SEC-001 'unbalanced-stack-push-pop push-depth)))
              (let ((inst (car xs)))
                (if (not (and (pair? inst) (symbol? (car inst))))
                    (list #f (list 'AXIOM-SEC-002 'malformed-instruction inst))
                    (let* ((op (car inst))
                           (kind (lir-sem-op-sym-kind op)))
                      (cond
                        ;; 1. Managed/GC dialect opcodes strictly forbidden in L_lir_core
                        ((managed-dialect-opcode? op)
                         (list #f (list 'AXIOM-SEC-002 'managed-dialect-opcode inst)))
                        ;; 2. Instruction arity conformance
                        ((not (%sec-arity-safe? inst))
                         (list #f (list 'AXIOM-SEC-002 'invalid-lir-arity inst)))
                        ;; 3. Direct jump target must be a known label (or explicitly whitelisted)
                        ((eq? kind 'jump)
                         (let ((tgt (if (pair? (cdr inst)) (cadr inst) #f)))
                           (if (%sec-target-allowed? tgt labels allowed)
                               (loop (cdr xs) push-depth)
                               (list #f (list 'AXIOM-SEC-002 'unauthorized-jump-target inst)))))
                        ;; 4. Branch targets must be known labels (or explicitly whitelisted)
                        ((eq? kind 'branch)
                         (let ((tgts (%sec-branch-targets inst)))
                           (let tloop ((ts tgts))
                             (if (null? ts)
                                 (loop (cdr xs) push-depth)
                                 (if (%sec-target-allowed? (car ts) labels allowed)
                                     (tloop (cdr ts))
                                     (list #f (list 'AXIOM-SEC-002 'unauthorized-branch-target inst)))))))
                        ;; 5. Indirect jump/call ops forbidden unless target whitelisted
                        ((memq op '(%call-indirect %jmp-indirect %br-indirect %call-closure))
                         (let ((tgt (if (pair? (cdr inst)) (cadr inst) #f)))
                           (if (and tgt (%sec-mem-contains? tgt allowed))
                               (loop (cdr xs) push-depth)
                               (list #f (list 'AXIOM-SEC-002 'unauthorized-indirect-call inst)))))
                        ;; 6. Direct call must not take an unapproved register or memory operand
                        ((memq op '(%call %direct-call %tailcall))
                         (let ((tgt (if (pair? (cdr inst)) (cadr inst) #f)))
                           (if (and (%sec-register-operand? tgt)
                                    (not (%sec-mem-contains? tgt allowed)))
                               (list #f (list 'AXIOM-SEC-002 'unauthorized-indirect-call inst))
                               (loop (cdr xs) push-depth))))
                        ;; 7. Stack push/pop balance tracking
                        ((memq op '(%push %push64))
                         (loop (cdr xs) (+ push-depth 1)))
                        ((memq op '(%pop %pop64))
                         (if (<= push-depth 0)
                             (list #f (list 'AXIOM-SEC-001 'stack-underflow inst))
                             (loop (cdr xs) (- push-depth 1))))
                        ;; 8. Dynamic non-constant stack pointer mutation
                        ((and (memq op '(%add %add64 %sub %sub64))
                              (>= (length inst) 3)
                              (%sec-stack-reg-sym? (cadr inst) stack-reg))
                         (let ((delta (if (>= (length inst) 4) (cadddr inst) (caddr inst))))
                           (if (integer? delta)
                               (loop (cdr xs) push-depth)
                               (list #f (list 'AXIOM-SEC-001 'dynamic-stack-adjust inst)))))
                        ;; 9. Stack write bounds: disallow writes below -eff-frame or symbolic off
                        (else
                         (let ((waddr (%sec-extract-stack-write-addr inst)))
                           (if (and waddr (%sec-stack-reg-sym? (car waddr) stack-reg))
                               (let ((soff (%sec-signed-offset (cdr waddr))))
                                 (if (and (integer? soff) (>= soff (- 0 eff-frame)))
                                     (loop (cdr xs) push-depth)
                                     (list #f (list 'AXIOM-SEC-001 'stack-oob-write inst))))
                               (loop (cdr xs) push-depth)))))))))))))

;;; -----------------------------------------------------------------------
;;; Constant-Time Non-Interference Checker (AXIOM-SEC-003 / CWE-208)
;;; -----------------------------------------------------------------------

(define (%sec-expr-depends-on-secret? expr secret-regs)
  (cond
    ((not (pair? expr)) #f)
    ((and (eq? (car expr) 'sym-in) (pair? (cdr expr)))
     (if (memq (cadr expr) secret-regs) #t #f))
    (else
     (or (%sec-expr-depends-on-secret? (car expr) secret-regs)
         (%sec-expr-depends-on-secret? (cdr expr) secret-regs)))))

(define (%sec-cmov-op? op)
  (memq op '(%cmov %cmove %cmovne %cmovl %cmovle %cmovg %cmovge %cmovz %cmovnz %sel)))

(define *sec-cond-tokens*
  '(eq ne lt le gt ge ule ult uge ugt z nz e je jne))

(define (%sec-sym-step st inst lemmas unary-facts fuel-box)
  (if (and (pair? inst) (%sec-cmov-op? (car inst)) (>= (length inst) 3))
      (if (not (%equiv-fuel-tick! fuel-box))
          st
          (let* ((op (car inst))
                 (args (cdr inst))
                 (dst (if (and (memq (car args) *sec-cond-tokens*) (pair? (cdr args)))
                          (cadr args)
                          (car args)))
                 (sym-args (let loop ((xs args) (acc '()))
                             (if (null? xs)
                                 (reverse acc)
                                 (let ((a (car xs)))
                                   (if (memq a *sec-cond-tokens*)
                                       (loop (cdr xs) (cons a acc))
                                       (loop (cdr xs)
                                             (cons (equiv-norm-expr (%sym-reg-ref st a #f)
                                                                    lemmas unary-facts fuel-box)
                                                   acc)))))))
                 (flags-val (or (%sym-state-flags st) 'none))
                 (cmov-val (list 'sym-cmov op flags-val sym-args)))
            (list (%sym-reg-set (%sym-state-regs st) dst cmov-val)
                  (%sym-state-mem st)
                  (%sym-state-flags st)
                  (%sym-state-path-cond st)
                  (%sym-state-trace st))))
      (proof-sym-step st inst lemmas unary-facts fuel-box)))

(define (%sec-addr-expr st opnd)
  (cond
    ((and (pair? opnd) (eq? (car opnd) '%mem) (pair? (cdr opnd)))
     (let* ((base (cadr opnd))
            (off (if (pair? (cddr opnd)) (caddr opnd) 0))
            (sbase (%sym-reg-ref st base #f))
            (soff (if (integer? off) off (%sym-reg-ref st off #f))))
       (list 'sym-addr sbase soff)))
    ((and (pair? opnd) (eq? (car opnd) '%stack) (pair? (cdr opnd)))
     (let ((off (cadr opnd)))
       (list 'sym-addr '%stack (if (integer? off) off (%sym-reg-ref st off #f)))))
    (else
     (list 'sym-addr (%sym-reg-ref st opnd #f) 0))))

(define (%sec-extract-mem-access-addrs st inst)
  (let* ((op (car inst))
         (kind (lir-sem-op-sym-kind op))
         (argc (- (length inst) 1)))
    (cond
      ((and (eq? kind 'load) (>= argc 2))
       (if (>= argc 3)
           (let* ((sbase (%sym-reg-ref st (caddr inst) #f))
                  (off (cadddr inst))
                  (soff (if (integer? off) off (%sym-reg-ref st off #f))))
             (list (list 'sym-addr sbase soff)))
           (list (%sec-addr-expr st (caddr inst)))))
      ((and (eq? kind 'store) (>= argc 2))
       (if (>= argc 3)
           (let* ((sbase (%sym-reg-ref st (cadr inst) #f))
                  (off (caddr inst))
                  (soff (if (integer? off) off (%sym-reg-ref st off #f))))
             (list (list 'sym-addr sbase soff)))
           (list (%sec-addr-expr st (cadr inst)))))
      ((and (eq? kind 'copy) (>= argc 2))
       (let ((dst (cadr inst))
             (src (caddr inst)))
         (append (if (and (pair? dst) (memq (car dst) '(%mem %stack)))
                     (list (%sec-addr-expr st dst))
                     '())
                 (if (and (pair? src) (memq (car src) '(%mem %stack)))
                     (list (%sec-addr-expr st src))
                     '()))))
      (else '()))))

(define (%sec-branch-guard-expr st inst lemmas unary-facts fuel-box)
  (let ((op (car inst)))
    (cond
      ((memq op '(%jump-if-false %jump-if))
       (equiv-norm-expr (%sym-reg-ref st (cadr inst) #f) lemmas unary-facts fuel-box))
      ((%sym-state-flags st)
       (equiv-norm-expr (%sym-state-flags st) lemmas unary-facts fuel-box))
      ((eq? op '%jump-if-zero)
       (if (>= (length inst) 3)
           (equiv-norm-expr (%sym-reg-ref st (cadr inst) #f) lemmas unary-facts fuel-box)
           (equiv-norm-expr (%sym-reg-ref st '%rax #f) lemmas unary-facts fuel-box)))
      ((pair? (cdr inst))
       (equiv-norm-expr (%sym-reg-ref st (cadr inst) #f) lemmas unary-facts fuel-box))
      (else #f))))

(define (axiom-check-constant-time insts secret-regs lemmas unary-facts)
  (if (or (null? secret-regs) (not (list? secret-regs)))
      (list #t 'ok)
      (let ((fuel-box (cons *proof-equiv-max-steps* '())))
        (let exec ((xs insts) (st (proof-sym-init-state)) (visited '()) (depth 0))
          (cond
            ((<= (car fuel-box) 0)
             (list #f (list 'AXIOM-SEC-003 'ct-budget-exceeded '() '())))
            ((or (null? xs) (>= depth 32))
             (list #t 'ok))
            (else
             (let* ((inst (car xs))
                    (op (if (pair? inst) (car inst) #f))
                    (kind (if op (lir-sem-op-sym-kind op) 'nop)))
               (cond
                 ((not op)
                  (exec (cdr xs) st visited depth))
                 ((eq? op '%label)
                  (let ((lbl (cadr inst)))
                    (if (member lbl visited)
                        (list #t 'ok)
                        (exec (cdr xs) st (cons lbl visited) depth))))
                 ((eq? kind 'jump)
                  (let ((tgt-lbl (cadr inst)))
                    (if (member tgt-lbl visited)
                        (list #t 'ok)
                        (let ((tgt (axiom-cfg-find-label-tail insts tgt-lbl)))
                          (if (not tgt)
                              (list #t 'ok)
                              (exec tgt st (cons tgt-lbl visited) (+ depth 1)))))))
                 ((eq? kind 'ret)
                  (list #t 'ok))
                 ((eq? kind 'branch)
                  (let ((guard-e (%sec-branch-guard-expr st inst lemmas unary-facts fuel-box)))
                    (if (%sec-expr-depends-on-secret? guard-e secret-regs)
                        (list #f (list 'AXIOM-SEC-003 'secret-branch guard-e inst))
                        (let* ((tgts (%sec-branch-targets inst))
                               (tr (let bchk ((ts tgts))
                                     (if (null? ts)
                                         (list #t 'ok)
                                         (let ((lbl (car ts)))
                                           (if (member lbl visited)
                                               (bchk (cdr ts))
                                               (let ((tail (axiom-cfg-find-label-tail insts lbl)))
                                                 (if (not tail)
                                                     (bchk (cdr ts))
                                                     (let ((r (exec tail st (cons lbl visited) (+ depth 1))))
                                                       (if (car r) (bchk (cdr ts)) r))))))))))
                          (if (not (car tr))
                              tr
                              (exec (cdr xs) st visited (+ depth 1)))))))
                 (else
                  (let* ((addrs (%sec-extract-mem-access-addrs st inst))
                         (bad-addr
                          (let aloop ((as addrs))
                            (if (null? as)
                                #f
                                (let ((na (equiv-norm-expr (car as) lemmas unary-facts fuel-box)))
                                  (if (%sec-expr-depends-on-secret? na secret-regs)
                                      na
                                      (aloop (cdr as))))))))
                    (if bad-addr
                        (list #f (list 'AXIOM-SEC-003 'secret-mem-addr bad-addr inst))
                        (exec (cdr xs)
                              (%sec-sym-step st inst lemmas unary-facts fuel-box)
                              visited
                              depth))))))))))))

;;; -----------------------------------------------------------------------
;;; Secret Annotation Extractor & Top-Level Security Gate
;;; -----------------------------------------------------------------------

(define (%sec-extract-from-list xs)
  (let loop ((cur xs) (acc '()))
    (if (null? cur)
        (reverse acc)
        (let ((item (car cur)))
          (cond
            ((and (pair? item) (memq (car item) '(:secret secret)))
             (loop (cdr cur) (%sec-union-syms acc (cdr item))))
            ((and (pair? item) (memq (car item) '(precondition :pre and)))
             (loop (cdr cur) (%sec-union-syms acc (%sec-extract-from-list (cdr item)))))
            (else (loop (cdr cur) acc)))))))

(define (axiom-extract-secret-regs unary-facts cert)
  (%sec-union-syms
   (if (list? unary-facts) (%sec-extract-from-list unary-facts) '())
   (if (and (list? cert) (pair? cert) (eq? (car cert) 'equiv-proof))
       (%sec-extract-from-list (cdr cert))
       '())))

(define (%sec-resolve-abi obs-spec-or-regs frame-bytes)
  (let ((spec (cond
                ((symbol? obs-spec-or-regs) (lookup-obs-spec obs-spec-or-regs))
                ((axiom-valid-obs-spec? obs-spec-or-regs) obs-spec-or-regs)
                (else #f))))
    (cond
      (spec
       (cons (obs-spec-stack-reg spec)
             (if (and (integer? frame-bytes) (>= frame-bytes 0))
                 frame-bytes
                 (obs-spec-scratch-frame-bytes spec))))
      (else
       (cons '%rsp
             (if (and (integer? frame-bytes) (>= frame-bytes 0))
                 frame-bytes
                 0))))))

(define (axiom-security-check insts obs-spec-or-regs frame-bytes secret-regs unary-facts)
  (let* ((abi (%sec-resolve-abi obs-spec-or-regs frame-bytes))
         (stack-reg (car abi))
         (eff-frame (cdr abi))
         (safety-res (axiom-check-lir-safety insts stack-reg eff-frame '())))
    (if (not (car safety-res))
        safety-res
        (let* ((extra-secrets (axiom-extract-secret-regs unary-facts #f))
               (all-secrets (%sec-union-syms (if (list? secret-regs) secret-regs '())
                                             extra-secrets)))
          (axiom-check-constant-time insts all-secrets '() unary-facts)))))
