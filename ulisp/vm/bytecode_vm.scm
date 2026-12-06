;;; =======================================================================
;;; ULisp Fast Bytecode VM: AOT-Compiled Bytecode Virtual Machine
;;; Conforms to DSN-33-43 §9.3, Phase I5-2 & Issue #1014
;;; Pure ULisp R7RS Scheme (Zero Gauche Dependencies, Zero Local set!)
;;; =======================================================================

;; -----------------------------------------------------------------------
;; Security Limits & Closure Representation (CWE-400 / CWE-829)
;; -----------------------------------------------------------------------
(define *vm-default-fuel* 50000000)
(define *vm-max-call-depth* 4096)
(define *vm-max-stack-size* 16384)

(define (%vm-make-frame ret-pc p c k gc e rbase)
  (let ((v (make-vector 7 #f)))
    (vector-set! v 0 ret-pc)
    (vector-set! v 1 p)
    (vector-set! v 2 c)
    (vector-set! v 3 k)
    (vector-set! v 4 gc)
    (vector-set! v 5 e)
    (vector-set! v 6 rbase)
    v))

(define (vm-make-closure proto env)
  (let ((v (make-vector 3 #f)))
    (vector-set! v 0 '%vm-closure)
    (vector-set! v 1 proto)
    (vector-set! v 2 env)
    v))

(define (vm-closure? x)
  (and (vector? x)
       (= (vector-length x) 3)
       (eq? (vector-ref x 0) '%vm-closure)))

(define (vm-closure-proto c) (vector-ref c 1))
(define (vm-closure-env c)   (vector-ref c 2))

;; -----------------------------------------------------------------------
;; Whitelisted Host Primitive Table (aligned 1:1 with *vm-prim-names*)
;; -----------------------------------------------------------------------
(define *vm-prim-procs-box* (make-vector 1 #f))

(define (%vm-init-prim-procs!)
  (or (vector-ref *vm-prim-procs-box* 0)
      (let ((tbl
             (vector
               %eval-plus %eval-minus %eval-mul %eval-div
               %eval-num= %eval-num< %eval-num<= %eval-num> %eval-num>=
               (lambda (a b) (cons a b))
               (lambda (x) (car x))
               (lambda (x) (cdr x))
               (lambda (x) (null? x))
               (lambda (x) (pair? x))
               (lambda (x) (not x))
               (lambda (a b) (eq? a b))
               (lambda (a b) (eqv? a b))
               equal?
               (lambda (v i) (vector-ref v i))
               (lambda (v i x) (vector-set! v i x))
               (lambda (v) (vector-length v))
               (case-lambda
                 ((k) (make-vector k #f))
                 ((k fill) (make-vector k fill)))
               (lambda (s) (string-length s))
               (lambda (s i) (string-ref s i))
               (lambda (s i c) (string-set! s i c))
               (lambda (bv) (bytevector-length bv))
               (lambda (bv i) (bytevector-u8-ref bv i))
               %eval-list
               length
               %eval-append
               reverse
               (lambda (x) (number? x))
               (lambda (x) (boolean? x))
               (lambda (x) (symbol? x))
               (lambda (x) (string? x))
               (lambda (x) (vector? x))
               (lambda (x) (char? x))
               (lambda (x) (procedure? x)))))
        (vector-set! *vm-prim-procs-box* 0 tbl)
        tbl)))

(define (%vm-call-host proc args)
  (let ((n (length args)))
    (cond
      ((= n 0) (proc))
      ((= n 1) (proc (car args)))
      ((= n 2) (proc (car args) (cadr args)))
      ((= n 3) (proc (car args) (cadr args) (caddr args)))
      ((= n 4) (proc (car args) (cadr args) (caddr args) (cadddr args)))
      (else (apply proc args)))))

(define (%vm-make-global-env)
  (let ((env (make-interaction-environment)))
    (%r7rs-env-define! env '%%make-promise %%make-promise)
    (%r7rs-env-define! env '%eval-make-parameter %eval-make-parameter)
    env))

;; -----------------------------------------------------------------------
;; Lexical Frame Binding & Host Closure Bridge
;; -----------------------------------------------------------------------
(define (%vm-bind-closure-frame proto stack arg-base argc parent-env)
  (let* ((arity (vm-proto-arity proto))
         (rest? (vm-proto-rest? proto))
         (num-locals (vm-proto-num-locals proto)))
    (if rest?
        (if (< argc arity)
            (error "ulisp-vm: too few arguments" (vm-proto-name proto)))
        (if (not (= argc arity))
            (error "ulisp-vm: arity mismatch" (vm-proto-name proto))))
    (let ((fvec (if (= num-locals 0) '#() (make-vector num-locals #f))))
      (let loop ((i 0))
        (if (< i arity)
            (begin
              (vector-set! fvec i (vector-ref stack (+ arg-base i)))
              (loop (+ i 1)))))
      (if rest?
          (let loop ((j (- argc 1)) (rlist '()))
            (if (< j arity)
                (vector-set! fvec arity rlist)
                (loop (- j 1) (cons (vector-ref stack (+ arg-base j)) rlist)))))
      (cons fvec parent-env))))

(define (%vm-bind-closure-frame-list proto args parent-env)
  (let* ((arity (vm-proto-arity proto))
         (rest? (vm-proto-rest? proto))
         (num-locals (vm-proto-num-locals proto))
         (argc (length args)))
    (if rest?
        (if (< argc arity)
            (error "ulisp-vm: too few arguments" (vm-proto-name proto)))
        (if (not (= argc arity))
            (error "ulisp-vm: arity mismatch" (vm-proto-name proto))))
    (let ((fvec (if (= num-locals 0) '#() (make-vector num-locals #f))))
      (let loop ((i 0) (xs args))
        (cond
          ((< i arity)
           (vector-set! fvec i (car xs))
           (loop (+ i 1) (cdr xs)))
          (rest?
           (vector-set! fvec arity xs))))
      (cons fvec parent-env))))

(define (%vm-export-arg val glob-env fuel-box)
  (if (vm-closure? val)
      (case-lambda
        (args
         (vm-apply-closure val args glob-env fuel-box)))
      val))

(define (%vm-call-host-with-bridge proc argc stack arg-base glob-env fuel-box)
  (cond
    ((= argc 0) (proc))
    ((= argc 1) (proc (%vm-export-arg (vector-ref stack arg-base) glob-env fuel-box)))
    ((= argc 2)
     (proc (%vm-export-arg (vector-ref stack arg-base) glob-env fuel-box)
           (%vm-export-arg (vector-ref stack (+ arg-base 1)) glob-env fuel-box)))
    ((= argc 3)
     (proc (%vm-export-arg (vector-ref stack arg-base) glob-env fuel-box)
           (%vm-export-arg (vector-ref stack (+ arg-base 1)) glob-env fuel-box)
           (%vm-export-arg (vector-ref stack (+ arg-base 2)) glob-env fuel-box)))
    ((= argc 4)
     (proc (%vm-export-arg (vector-ref stack arg-base) glob-env fuel-box)
           (%vm-export-arg (vector-ref stack (+ arg-base 1)) glob-env fuel-box)
           (%vm-export-arg (vector-ref stack (+ arg-base 2)) glob-env fuel-box)
           (%vm-export-arg (vector-ref stack (+ arg-base 3)) glob-env fuel-box)))
    (else
     (let loop ((i (- argc 1)) (acc '()))
       (if (< i 0)
           (apply proc acc)
           (loop (- i 1)
                 (cons (%vm-export-arg (vector-ref stack (+ arg-base i)) glob-env fuel-box)
                       acc)))))))

(define (%vm-env-walk-ref env depth slot)
  (let loop ((cur env) (d depth))
    (if (= d 0)
        (vector-ref (car cur) slot)
        (loop (cdr cur) (- d 1)))))

(define (%vm-env-walk-set! env depth slot val)
  (let loop ((cur env) (d depth))
    (if (= d 0)
        (vector-set! (car cur) slot val)
        (loop (cdr cur) (- d 1)))))

;; -----------------------------------------------------------------------
;; Flat Bytecode Dispatch Engine (SSA named-let registers)
;; -----------------------------------------------------------------------
(define (vm-execute-proto-with-env proto init-env glob-env fuel-box)
  (let* ((prim-tbl (%vm-init-prim-procs!))
         (stack (make-vector *vm-max-stack-size* #f))
         (frames (make-vector 4097 #f)))
    (let loop ((sp 0)
               (fp 0)
               (cur-proto proto)
               (code (vm-proto-code proto))
               (consts (vm-proto-consts proto))
               (gcache (vm-proto-gcache proto))
               (cur-env init-env)
               (pc 0))
      (let ((f-left (car fuel-box)))
        (if (<= f-left 0)
            (error "ulisp-vm: fuel limit exceeded" *vm-default-fuel*)
            (set-car! fuel-box (- f-left 1))))
      (if (>= sp (- *vm-max-stack-size* 16))
          (error "ulisp-vm: operand stack limit exceeded" *vm-max-stack-size*))
      (let ((op (vector-ref code pc)))
        (cond
          ;; 0: CONST [const-idx]
          ((= op 0)
           (vector-set! stack sp (vector-ref consts (vector-ref code (+ pc 1))))
           (loop (+ sp 1) fp cur-proto code consts gcache cur-env (+ pc 2)))

          ;; 3: LREF0 [slot]
          ((= op 3)
           (vector-set! stack sp (vector-ref (car cur-env) (vector-ref code (+ pc 1))))
           (loop (+ sp 1) fp cur-proto code consts gcache cur-env (+ pc 2)))

          ;; 4: LSET0 [slot] (leaves value on TOS)
          ((= op 4)
           (vector-set! (car cur-env) (vector-ref code (+ pc 1)) (vector-ref stack (- sp 1)))
           (loop sp fp cur-proto code consts gcache cur-env (+ pc 2)))

          ;; 1: LREF [depth slot]
          ((= op 1)
           (vector-set! stack sp
                        (%vm-env-walk-ref cur-env (vector-ref code (+ pc 1)) (vector-ref code (+ pc 2))))
           (loop (+ sp 1) fp cur-proto code consts gcache cur-env (+ pc 3)))

          ;; 2: LSET [depth slot] (leaves value on TOS)
          ((= op 2)
           (%vm-env-walk-set! cur-env
                              (vector-ref code (+ pc 1))
                              (vector-ref code (+ pc 2))
                              (vector-ref stack (- sp 1)))
           (loop sp fp cur-proto code consts gcache cur-env (+ pc 3)))

          ;; 16..30: Specialized fast primitives
          ((= op 16) ; ADD2
           (let ((b (vector-ref stack (- sp 1)))
                 (a (vector-ref stack (- sp 2))))
             (vector-set! stack (- sp 2) (+ a b))
             (loop (- sp 1) fp cur-proto code consts gcache cur-env (+ pc 1))))

          ((= op 17) ; SUB2
           (let ((b (vector-ref stack (- sp 1)))
                 (a (vector-ref stack (- sp 2))))
             (vector-set! stack (- sp 2) (- a b))
             (loop (- sp 1) fp cur-proto code consts gcache cur-env (+ pc 1))))

          ((= op 18) ; MUL2
           (let ((b (vector-ref stack (- sp 1)))
                 (a (vector-ref stack (- sp 2))))
             (vector-set! stack (- sp 2) (* a b))
             (loop (- sp 1) fp cur-proto code consts gcache cur-env (+ pc 1))))

          ((= op 19) ; LT2
           (let ((b (vector-ref stack (- sp 1)))
                 (a (vector-ref stack (- sp 2))))
             (vector-set! stack (- sp 2) (< a b))
             (loop (- sp 1) fp cur-proto code consts gcache cur-env (+ pc 1))))

          ((= op 20) ; LE2
           (let ((b (vector-ref stack (- sp 1)))
                 (a (vector-ref stack (- sp 2))))
             (vector-set! stack (- sp 2) (<= a b))
             (loop (- sp 1) fp cur-proto code consts gcache cur-env (+ pc 1))))

          ((= op 21) ; GT2
           (let ((b (vector-ref stack (- sp 1)))
                 (a (vector-ref stack (- sp 2))))
             (vector-set! stack (- sp 2) (> a b))
             (loop (- sp 1) fp cur-proto code consts gcache cur-env (+ pc 1))))

          ((= op 22) ; GE2
           (let ((b (vector-ref stack (- sp 1)))
                 (a (vector-ref stack (- sp 2))))
             (vector-set! stack (- sp 2) (>= a b))
             (loop (- sp 1) fp cur-proto code consts gcache cur-env (+ pc 1))))

          ((= op 23) ; NUM-EQ2
           (let ((b (vector-ref stack (- sp 1)))
                 (a (vector-ref stack (- sp 2))))
             (vector-set! stack (- sp 2) (= a b))
             (loop (- sp 1) fp cur-proto code consts gcache cur-env (+ pc 1))))

          ((= op 24) ; CONS
           (let ((b (vector-ref stack (- sp 1)))
                 (a (vector-ref stack (- sp 2))))
             (vector-set! stack (- sp 2) (cons a b))
             (loop (- sp 1) fp cur-proto code consts gcache cur-env (+ pc 1))))

          ((= op 25) ; CAR
           (vector-set! stack (- sp 1) (car (vector-ref stack (- sp 1))))
           (loop sp fp cur-proto code consts gcache cur-env (+ pc 1)))

          ((= op 26) ; CDR
           (vector-set! stack (- sp 1) (cdr (vector-ref stack (- sp 1))))
           (loop sp fp cur-proto code consts gcache cur-env (+ pc 1)))

          ((= op 27) ; NULLP
           (vector-set! stack (- sp 1) (null? (vector-ref stack (- sp 1))))
           (loop sp fp cur-proto code consts gcache cur-env (+ pc 1)))

          ((= op 28) ; PAIRP
           (vector-set! stack (- sp 1) (pair? (vector-ref stack (- sp 1))))
           (loop sp fp cur-proto code consts gcache cur-env (+ pc 1)))

          ((= op 29) ; NOT
           (vector-set! stack (- sp 1) (not (vector-ref stack (- sp 1))))
           (loop sp fp cur-proto code consts gcache cur-env (+ pc 1)))

          ((= op 30) ; EQP
           (let ((b (vector-ref stack (- sp 1)))
                 (a (vector-ref stack (- sp 2))))
             (vector-set! stack (- sp 2) (eq? a b))
             (loop (- sp 1) fp cur-proto code consts gcache cur-env (+ pc 1))))

          ;; 8: POP
          ((= op 8)
           (loop (- sp 1) fp cur-proto code consts gcache cur-env (+ pc 1)))

          ;; 9: JMP [target-pc]
          ((= op 9)
           (loop sp fp cur-proto code consts gcache cur-env (vector-ref code (+ pc 1))))

          ;; 10: JMPF [target-pc]
          ((= op 10)
           (let ((v (vector-ref stack (- sp 1))))
             (loop (- sp 1)
                   fp cur-proto code consts gcache cur-env
                   (if v (+ pc 2) (vector-ref code (+ pc 1))))))

          ;; 11: CLOSURE [const-idx]
          ((= op 11)
           (let ((cproto (vector-ref consts (vector-ref code (+ pc 1)))))
             (vector-set! stack sp (vm-make-closure cproto cur-env))
             (loop (+ sp 1) fp cur-proto code consts gcache cur-env (+ pc 2))))

          ;; 5: GREF [const-idx]
          ((= op 5)
           (let* ((ci (vector-ref code (+ pc 1)))
                  (cached (vector-ref gcache ci)))
             (if cached
                 (begin
                   (vector-set! stack sp (cdr cached))
                   (loop (+ sp 1) fp cur-proto code consts gcache cur-env (+ pc 2)))
                 (let* ((sym (vector-ref consts ci))
                        (cell (%r7rs-env-find-cell glob-env sym)))
                   (if cell
                       (begin
                         (vector-set! gcache ci cell)
                         (vector-set! stack sp (cdr cell))
                         (loop (+ sp 1) fp cur-proto code consts gcache cur-env (+ pc 2)))
                       (error "ulisp-vm: unbound variable" sym))))))

          ;; 6: GSET [const-idx] (leaves value on TOS)
          ((= op 6)
           (let* ((ci (vector-ref code (+ pc 1)))
                  (sym (vector-ref consts ci))
                  (val (vector-ref stack (- sp 1))))
             (%r7rs-env-set! glob-env sym val)
             (loop sp fp cur-proto code consts gcache cur-env (+ pc 2))))

          ;; 7: GDEF [const-idx] (leaves value on TOS)
          ((= op 7)
           (let* ((ci (vector-ref code (+ pc 1)))
                  (sym (vector-ref consts ci))
                  (val (vector-ref stack (- sp 1))))
             (%r7rs-env-define! glob-env sym val)
             (loop sp fp cur-proto code consts gcache cur-env (+ pc 2))))

          ;; 31: PRIM [prim-id argc]
          ((= op 31)
           (let* ((pid (vector-ref code (+ pc 1)))
                  (argc (vector-ref code (+ pc 2)))
                  (arg-base (- sp argc))
                  (proc (vector-ref prim-tbl pid))
                  (args (let mk ((i (- argc 1)) (acc '()))
                          (if (< i 0) acc
                              (mk (- i 1) (cons (vector-ref stack (+ arg-base i)) acc)))))
                  (res (%vm-call-host proc args)))
             (vector-set! stack arg-base res)
             (loop (+ arg-base 1) fp cur-proto code consts gcache cur-env (+ pc 3))))

          ;; 12: CALL [argc]
          ((= op 12)
           (let* ((argc (vector-ref code (+ pc 1)))
                  (arg-base (- sp argc))
                  (callee (vector-ref stack (- arg-base 1))))
             (cond
               ((vm-closure? callee)
                (if (>= fp 4096)
                    (error "ulisp-vm: call stack depth limit exceeded" 4096))
                (let* ((cproto (vm-closure-proto callee))
                       (new-env (%vm-bind-closure-frame cproto stack arg-base argc (vm-closure-env callee)))
                       (save-vec (%vm-make-frame (+ pc 2) cur-proto code consts gcache cur-env (- arg-base 1))))
                  (vector-set! frames fp save-vec)
                  (loop (- arg-base 1)
                        (+ fp 1)
                        cproto
                        (vm-proto-code cproto)
                        (vm-proto-consts cproto)
                        (vm-proto-gcache cproto)
                        new-env
                        0)))
               ((procedure? callee)
                (let ((res (%vm-call-host-with-bridge callee argc stack arg-base glob-env fuel-box)))
                  (vector-set! stack (- arg-base 1) res)
                  (loop arg-base fp cur-proto code consts gcache cur-env (+ pc 2))))
               (else
                (error "ulisp-vm: attempt to call non-procedure" callee)))))

          ;; 13: TAILCALL [argc] (O(1) stack tail call)
          ((= op 13)
           (let* ((argc (vector-ref code (+ pc 1)))
                  (arg-base (- sp argc))
                  (callee (vector-ref stack (- arg-base 1))))
             (cond
               ((vm-closure? callee)
                (let* ((cproto (vm-closure-proto callee))
                       (new-env (%vm-bind-closure-frame cproto stack arg-base argc (vm-closure-env callee))))
                  (loop (- arg-base 1)
                        fp
                        cproto
                        (vm-proto-code cproto)
                        (vm-proto-consts cproto)
                        (vm-proto-gcache cproto)
                        new-env
                        0)))
               ((procedure? callee)
                (let ((res (%vm-call-host-with-bridge callee argc stack arg-base glob-env fuel-box)))
                  (if (= fp 0)
                      res
                      (let* ((fv (vector-ref frames (- fp 1)))
                             (ret-base (vector-ref fv 6)))
                        (vector-set! stack ret-base res)
                        (loop (+ ret-base 1)
                              (- fp 1)
                              (vector-ref fv 1)
                              (vector-ref fv 2)
                              (vector-ref fv 3)
                              (vector-ref fv 4)
                              (vector-ref fv 5)
                              (vector-ref fv 0))))))
               (else
                (error "ulisp-vm: attempt to tail-call non-procedure" callee)))))

          ;; 14: RET
          ((= op 14)
           (let ((res (vector-ref stack (- sp 1))))
             (if (= fp 0)
                 res
                 (let* ((fv (vector-ref frames (- fp 1)))
                        (ret-base (vector-ref fv 6)))
                   (vector-set! stack ret-base res)
                   (loop (+ ret-base 1)
                         (- fp 1)
                         (vector-ref fv 1)
                         (vector-ref fv 2)
                         (vector-ref fv 3)
                         (vector-ref fv 4)
                         (vector-ref fv 5)
                         (vector-ref fv 0))))))

          ;; 15: HALT
          ((= op 15)
           (if (> sp 0) (vector-ref stack (- sp 1)) (if #f #f)))

          (else
           (error "ulisp-vm: illegal opcode in runtime dispatch" op)))))))

(define (vm-apply-closure closure args glob-env fuel-box)
  (let* ((proto (vm-closure-proto closure))
         (init-env (%vm-bind-closure-frame-list proto args (vm-closure-env closure))))
    (vm-execute-proto-with-env proto init-env glob-env fuel-box)))

(define (%vm-run-core proto glob-env fuel)
  (let ((chk (verify-bytecode-proto proto)))
    (if (not (car chk))
        (error (cadr chk) (vm-proto-name proto))))
  (let* ((fuel-box (cons fuel '()))
         (num-locals (vm-proto-num-locals proto))
         (init-fvec (if (= num-locals 0) '#() (make-vector num-locals #f))))
    (vm-execute-proto-with-env proto (cons init-fvec '()) glob-env fuel-box)))

(define vm-run
  (case-lambda
    ((proto glob-env) (%vm-run-core proto glob-env *vm-default-fuel*))
    ((proto glob-env fuel) (%vm-run-core proto glob-env fuel))))
