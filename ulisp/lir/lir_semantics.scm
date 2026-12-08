;;; =======================================================================
;;; ULisp Canonical LIR Executable Formal Semantics & Single Source of Truth
;;; Conforms to DSN-33-42, DSN-33-13, Issue #997, #988, #989
;;; =======================================================================
;;; Defines the executable `define-lir-op` registry as the single source of
;;; truth (SSOT) projected to:
;;;   1. LIR Reference VM (vm/lir_interpreter.scm)
;;;   2. SCCP / Constant Folding (132_lir_braun_ssa.scm / 133_lir_peephole.scm)
;;;   3. Nanopass Metadata (compiler/nanopass_meta.scm)
;;;   4. LIR Structural Verifier (lir/lir_verifier.scm)
;;;   5. Canonical LIR Specification Table (docs/spec_lir.md)
;;;
;;; Also defines the 2-layer %poison / %ub undefined-behavior value model
;;; and the pluggable per-pass VM translation validation hook.
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 1. 64/32/16/8-Bit Arithmetic Constants & Wrap Normalization
;;; -----------------------------------------------------------------------

(define *lir-sem-two8*    256)
(define *lir-sem-sign8*   128)
(define *lir-sem-two16*   65536)
(define *lir-sem-sign16*  32768)
(define *lir-sem-two32*   4294967296)
(define *lir-sem-sign32*  2147483648)
(define *lir-sem-two64*   18446744073709551616)
(define *lir-sem-sign64*  9223372036854775808)
(define *lir-sem-max-s64* 9223372036854775807)
(define *lir-sem-min-s64* -9223372036854775808)
(define *lir-sem-max-u64* 18446744073709551615)

(define (lir-sem-u64 n)
  (modulo n *lir-sem-two64*))

(define (lir-sem-s64 n)
  (let ((u (modulo n *lir-sem-two64*)))
    (if (>= u *lir-sem-sign64*)
        (- u *lir-sem-two64*)
        u)))

(define (lir-sem-u32 n)
  (modulo n *lir-sem-two32*))

(define (lir-sem-s32 n)
  (let ((u (modulo n *lir-sem-two32*)))
    (if (>= u *lir-sem-sign32*)
        (- u *lir-sem-two32*)
        u)))

(define (lir-sem-u16 n)
  (modulo n *lir-sem-two16*))

(define (lir-sem-s16 n)
  (let ((u (modulo n *lir-sem-two16*)))
    (if (>= u *lir-sem-sign16*)
        (- u *lir-sem-two16*)
        u)))

(define (lir-sem-u8 n)
  (modulo n *lir-sem-two8*))

(define (lir-sem-s8 n)
  (let ((u (modulo n *lir-sem-two8*)))
    (if (>= u *lir-sem-sign8*)
        (- u *lir-sem-two8*)
        u)))

(define (lir-sem-pow2 n)
  (let loop ((k n) (acc 1))
    (if (<= k 0)
        acc
        (loop (- k 1) (+ acc acc)))))

(define (lir-sem-u64-and a b)
  (let* ((ua (lir-sem-u64 a))
         (ub (lir-sem-u64 b))
         (ha (quotient ua *lir-sem-two32*))
         (la (modulo ua *lir-sem-two32*))
         (hb (quotient ub *lir-sem-two32*))
         (lb (modulo ub *lir-sem-two32*)))
    (+ (* (bitwise-and ha hb) *lir-sem-two32*)
       (bitwise-and la lb))))

(define (lir-sem-u64-ior a b)
  (let* ((ua (lir-sem-u64 a))
         (ub (lir-sem-u64 b))
         (ha (quotient ua *lir-sem-two32*))
         (la (modulo ua *lir-sem-two32*))
         (hb (quotient ub *lir-sem-two32*))
         (lb (modulo ub *lir-sem-two32*)))
    (+ (* (bitwise-ior ha hb) *lir-sem-two32*)
       (bitwise-ior la lb))))

(define (lir-sem-u64-xor a b)
  (let* ((ua (lir-sem-u64 a))
         (ub (lir-sem-u64 b))
         (ha (quotient ua *lir-sem-two32*))
         (la (modulo ua *lir-sem-two32*))
         (hb (quotient ub *lir-sem-two32*))
         (lb (modulo ub *lir-sem-two32*))
         (hx (- (bitwise-ior ha hb) (bitwise-and ha hb)))
         (lx (- (bitwise-ior la lb) (bitwise-and la lb))))
    (+ (* hx *lir-sem-two32*) lx)))

(define (lir-sem-u64-not a)
  (- *lir-sem-max-u64* (lir-sem-u64 a)))

(define (lir-sem-shl64 val cnt)
  (let ((c (modulo cnt 64))
        (u (lir-sem-u64 val)))
    (if (= c 0)
        (lir-sem-s64 u)
        (lir-sem-s64 (* u (lir-sem-pow2 c))))))

(define (lir-sem-shr64 val cnt)
  (let ((c (modulo cnt 64))
        (u (lir-sem-u64 val)))
    (if (= c 0)
        (lir-sem-s64 u)
        (lir-sem-s64 (quotient u (lir-sem-pow2 c))))))

(define (lir-sem-sar64 val cnt)
  (let ((c (modulo cnt 64))
        (s (lir-sem-s64 val)))
    (if (= c 0)
        s
        (let ((d (lir-sem-pow2 c)))
          (if (>= s 0)
              (quotient s d)
              (let ((q (quotient s d)))
                (if (= (* q d) s) q (- q 1))))))))

;;; -----------------------------------------------------------------------
;;; 2. Two-Layer Undefined Behavior Value Model (%poison & %ub)
;;; -----------------------------------------------------------------------

(define (lir-poison-val reason)
  (list '%poison reason))

(define (lir-poison? x)
  (and (pair? x) (eq? (car x) '%poison)))

(define (lir-poison-reason x)
  (if (lir-poison? x) (cadr x) #f))

(define (lir-ub-val tag detail)
  (list '%ub tag detail))

(define (lir-ub? x)
  (and (pair? x) (eq? (car x) '%ub)))

(define (lir-ub-tag x)
  (if (lir-ub? x) (cadr x) #f))

(define (lir-ub-detail x)
  (if (and (lir-ub? x) (pair? (cddr x))) (caddr x) #f))

(define (lir-concrete-val? x)
  (and (not (lir-poison? x)) (not (lir-ub? x))))

;;; -----------------------------------------------------------------------
;;; 3. Pluggable Per-Pass VM Translation Validation Hook
;;; -----------------------------------------------------------------------

(define *pass-vm-tv-hook* (cons #f '()))

(define (register-pass-vm-tv-hook! proc)
  (set-car! *pass-vm-tv-hook* proc)
  proc)

(define (current-pass-vm-tv-hook)
  (car *pass-vm-tv-hook*))

;;; -----------------------------------------------------------------------
;;; 4. `define-lir-op` Specification Registry
;;; -----------------------------------------------------------------------
;;; Spec vector layout (12 slots):
;;;   0: 'lir-op-spec
;;;   1: name          (symbol, e.g. '%add)
;;;   2: category      (symbol: control-flow | call-abi | memory | arithmetic-logic | float-sse2 | runtime-gc | misc)
;;;   3: syntax        (string, canonical S-expression syntax for spec_lir.md)
;;;   4: arity-min     (integer >= 1, total list length including opcode)
;;;   5: arity-max     (integer >= arity-min, or #f for variadic)
;;;   6: flags-effect  (symbol: none | set-arith | set-logic | set-cmp | reads-flags | clobber-all | fn)
;;;   7: writes-fn     (procedure (inst) -> list of written regs/operands)
;;;   8: clobbers-fn   (procedure (inst arch) -> list of implicitly clobbered regs)
;;;   9: mem-effect-fn (procedure (inst) -> none | read | write | barrier)
;;;  10: pure-eval-fn  (procedure (args strict-ub?) -> value/%poison/%ub, or #f)
;;;  11: summary       (string, concise Japanese semantics description)

(define *lir-op-registry* (cons '() '()))

(define *lir-op-hash-buckets*
  (let ((v (make-vector 256)))
    (let loop ((i 0))
      (if (= i 256)
          v
          (begin
            (vector-set! v i '())
            (loop (+ i 1)))))))

(define (%lir-op-bucket-idx op)
  (if (not (symbol? op))
      0
      (let* ((s (symbol->string op))
             (n (string-length s)))
        (if (< n 2)
            n
            (let* ((c1 (char->integer (string-ref s 1)))
                   (c2 (if (> n 2) (char->integer (string-ref s 2)) 0))
                   (cL (char->integer (string-ref s (- n 1)))))
              (bitwise-and (+ (+ (* c1 33) (* c2 7))
                              (+ (* cL 13) n))
                           255))))))

(define (make-lir-op-spec name category syntax arity-min arity-max
                          flags-effect writes-fn clobbers-fn mem-effect-fn pure-eval-fn summary)
  (let ((v (make-vector 12)))
    (vector-set! v 0 'lir-op-spec)
    (vector-set! v 1 name)
    (vector-set! v 2 category)
    (vector-set! v 3 syntax)
    (vector-set! v 4 arity-min)
    (vector-set! v 5 arity-max)
    (vector-set! v 6 flags-effect)
    (vector-set! v 7 writes-fn)
    (vector-set! v 8 clobbers-fn)
    (vector-set! v 9 mem-effect-fn)
    (vector-set! v 10 pure-eval-fn)
    (vector-set! v 11 summary)
    v))

(define (lir-op-spec? x)
  (and (vector? x) (= (vector-length x) 12) (eq? (vector-ref x 0) 'lir-op-spec)))

(define (lir-op-spec-name s) (vector-ref s 1))
(define (lir-op-spec-category s) (vector-ref s 2))
(define (lir-op-spec-syntax s) (vector-ref s 3))
(define (lir-op-spec-arity-min s) (vector-ref s 4))
(define (lir-op-spec-arity-max s) (vector-ref s 5))
(define (lir-op-spec-flags-effect s) (vector-ref s 6))
(define (lir-op-spec-writes-fn s) (vector-ref s 7))
(define (lir-op-spec-clobbers-fn s) (vector-ref s 8))
(define (lir-op-spec-mem-effect-fn s) (vector-ref s 9))
(define (lir-op-spec-pure-eval-fn s) (vector-ref s 10))
(define (lir-op-spec-summary s) (vector-ref s 11))

(define *lir-op-registry-initialized* (cons #f '()))

(define (%ensure-lir-op-registry-initialized!)
  (if (not (car *lir-op-registry-initialized*))
      (begin
        (set-car! *lir-op-registry-initialized* #t)
        (%init-all-lir-op-specs!))))

(define (register-lir-op! spec)
  (%ensure-lir-op-registry-initialized!)
  (if (not (lir-op-spec? spec))
      (error "register-lir-op!: expected lir-op-spec" spec))
  (let* ((name (lir-op-spec-name spec))
         (cur (car *lir-op-registry*))
         (filtered (let loop ((xs cur))
                     (cond
                       ((null? xs) '())
                       ((eq? (caar xs) name) (loop (cdr xs)))
                       (else (cons (car xs) (loop (cdr xs)))))))
         (bidx (%lir-op-bucket-idx name))
         (bcur (vector-ref *lir-op-hash-buckets* bidx))
         (bfiltered (let bloop ((xs bcur))
                      (cond
                        ((null? xs) '())
                        ((eq? (caar xs) name) (bloop (cdr xs)))
                        (else (cons (car xs) (bloop (cdr xs))))))))
    (set-car! *lir-op-registry* (cons (cons name spec) filtered))
    (vector-set! *lir-op-hash-buckets* bidx (cons (cons name spec) bfiltered))
    spec))

(define (lookup-lir-op op)
  (%ensure-lir-op-registry-initialized!)
  (let* ((bucket (vector-ref *lir-op-hash-buckets* (%lir-op-bucket-idx op)))
         (entry (assq op bucket)))
    (if entry (cdr entry) #f)))

(define (lir-op-registered? op)
  (if (lookup-lir-op op) #t #f))

(define (all-lir-op-specs)
  (%ensure-lir-op-registry-initialized!)
  (map (lambda (e) (cdr e)) (reverse (car *lir-op-registry*))))

(define (%lir-op-no-writes inst) '())
(define (%lir-op-write-op1 inst) (if (pair? (cdr inst)) (list (cadr inst)) '()))
(define (%lir-op-write-op2 inst) (if (and (pair? (cdr inst)) (pair? (cddr inst))) (list (caddr inst)) '()))
(define (%lir-op-write-op1-and-op2 inst)
  (cond
    ((not (pair? (cdr inst))) '())
    ((not (pair? (cddr inst))) (list (cadr inst)))
    (else (list (cadr inst) (caddr inst)))))

(define (%lir-op-no-clobbers inst arch) '())
(define (%lir-op-mem-none inst) 'none)
(define (%lir-op-mem-read inst) 'read)
(define (%lir-op-mem-write inst) 'write)
(define (%lir-op-mem-barrier inst) 'barrier)

(define (make-lir-op-spec-from-clauses name clauses)
  (let loop ((cs clauses)
             (category 'misc)
             (syntax "")
             (arity-min 1)
             (arity-max #f)
             (flags-effect 'none)
             (writes-fn %lir-op-no-writes)
             (clobbers-fn %lir-op-no-clobbers)
             (mem-effect-fn %lir-op-mem-none)
             (pure-eval-fn #f)
             (summary ""))
    (if (null? cs)
        (make-lir-op-spec name category syntax arity-min arity-max
                          flags-effect writes-fn clobbers-fn mem-effect-fn pure-eval-fn summary)
        (let* ((cl (car cs))
               (k (car cl))
               (v (cadr cl)))
          (cond
            ((eq? k ':category)
             (loop (cdr cs) v syntax arity-min arity-max flags-effect writes-fn clobbers-fn mem-effect-fn pure-eval-fn summary))
            ((eq? k ':syntax)
             (loop (cdr cs) category v arity-min arity-max flags-effect writes-fn clobbers-fn mem-effect-fn pure-eval-fn summary))
            ((eq? k ':arity)
             (let ((amin (if (pair? v) (car v) v))
                   (amax (if (pair? v) (cadr v) v)))
               (loop (cdr cs) category syntax amin amax flags-effect writes-fn clobbers-fn mem-effect-fn pure-eval-fn summary)))
            ((eq? k ':flags-effect)
             (loop (cdr cs) category syntax arity-min arity-max v writes-fn clobbers-fn mem-effect-fn pure-eval-fn summary))
            ((eq? k ':writes)
             (let ((wfn (cond
                          ((eq? v 'none) %lir-op-no-writes)
                          ((eq? v 'op1) %lir-op-write-op1)
                          ((eq? v 'op2) %lir-op-write-op2)
                          ((eq? v 'op1-op2) %lir-op-write-op1-and-op2)
                          ((null? v) %lir-op-no-writes)
                          ;; Check list-of-symbols before procedure?: native ULisp pairs/closures share tag 0x1
                          ((and (pair? v) (symbol? (car v))) (lambda (inst) v))
                          ((procedure? v) v)
                          (else %lir-op-no-writes))))
               (loop (cdr cs) category syntax arity-min arity-max flags-effect wfn clobbers-fn mem-effect-fn pure-eval-fn summary)))
            ((eq? k ':clobbers)
             (let ((cfn (cond
                          ((eq? v 'none) %lir-op-no-clobbers)
                          ((null? v) %lir-op-no-clobbers)
                          ((and (pair? v) (symbol? (car v))) (lambda (inst arch) v))
                          ((procedure? v) v)
                          (else %lir-op-no-clobbers))))
               (loop (cdr cs) category syntax arity-min arity-max flags-effect writes-fn cfn mem-effect-fn pure-eval-fn summary)))
            ((eq? k ':mem-effect)
             (let ((mfn (cond
                          ((eq? v 'none) %lir-op-mem-none)
                          ((eq? v 'read) %lir-op-mem-read)
                          ((eq? v 'write) %lir-op-mem-write)
                          ((eq? v 'barrier) %lir-op-mem-barrier)
                          ((procedure? v) v)
                          (else %lir-op-mem-none))))
               (loop (cdr cs) category syntax arity-min arity-max flags-effect writes-fn clobbers-fn mfn pure-eval-fn summary)))
            ((eq? k ':pure-eval)
             (loop (cdr cs) category syntax arity-min arity-max flags-effect writes-fn clobbers-fn mem-effect-fn v summary))
            ((eq? k ':summary)
             (loop (cdr cs) category syntax arity-min arity-max flags-effect writes-fn clobbers-fn mem-effect-fn pure-eval-fn v))
            (else
             (error "define-lir-op: unknown clause key" (list name k))))))))

(define-syntax define-lir-op
  (syntax-rules ()
    ((_ op (k v) ...)
     (register-lir-op!
       (make-lir-op-spec-from-clauses 'op (list (list 'k v) ...))))))

;;; -----------------------------------------------------------------------
;;; 5. Metadata Projection & Query APIs
;;; -----------------------------------------------------------------------

(define (lir-op-arity-ok? inst)
  (if (not (pair? inst))
      #f
      (let ((spec (lookup-lir-op (car inst))))
        (if (not spec)
            #f
            (let ((len (length inst))
                  (amin (lir-op-spec-arity-min spec))
                  (amax (lir-op-spec-arity-max spec)))
              (and (>= len amin)
                   (or (not amax) (<= len amax))))))))

(define (lir-op-writes inst)
  (if (not (pair? inst))
      '()
      (let ((spec (lookup-lir-op (car inst))))
        (if spec
            ((lir-op-spec-writes-fn spec) inst)
            '()))))

(define (lir-op-clobbers inst arch)
  (if (not (pair? inst))
      '()
      (let ((spec (lookup-lir-op (car inst))))
        (if spec
            ((lir-op-spec-clobbers-fn spec) inst arch)
            '()))))

(define (lir-op-mem-effect inst)
  (if (not (pair? inst))
      'none
      (let ((spec (lookup-lir-op (car inst))))
        (if spec
            ((lir-op-spec-mem-effect-fn spec) inst)
            'none))))

(define (lir-op-flags-effect inst)
  (if (not (pair? inst))
      'none
      (let ((spec (lookup-lir-op (car inst))))
        (if spec
            (lir-op-spec-flags-effect spec)
            'none))))

(define (lir-op-memory-barrier? inst inline-asm-barrier-fn)
  (and (pair? inst)
       (or (eq? (lir-op-mem-effect inst) 'barrier)
           (and (eq? (car inst) '%inline-asm)
                inline-asm-barrier-fn
                (inline-asm-barrier-fn inst)))))

(define (lir-op-defines-reg? inst reg reg-alias-fn inline-asm-def-fn arch)
  (and (pair? inst)
       (if (eq? (car inst) '%inline-asm)
           (and inline-asm-def-fn (inline-asm-def-fn inst reg))
           (let ((spec (lookup-lir-op (car inst))))
             (if (not spec)
                 #f
                 (let ((ws ((lir-op-spec-writes-fn spec) inst)))
                   (if (let check-w ((xs ws))
                         (and (pair? xs)
                              (or (reg-alias-fn (car xs) reg)
                                  (check-w (cdr xs)))))
                       #t
                       (let ((cs ((lir-op-spec-clobbers-fn spec) inst arch)))
                         (let check-c ((xs cs))
                           (and (pair? xs)
                                (or (reg-alias-fn (car xs) reg)
                                    (check-c (cdr xs)))))))))))))

;;; -----------------------------------------------------------------------
;;; 6. Pure Semantics Evaluator (Shared by VM, SCCP 132a, Peephole 133a)
;;; -----------------------------------------------------------------------

(define (%lir-sem-first-abnormal xs)
  (let loop ((rem xs) (first-poison #f))
    (if (null? rem)
        first-poison
        (let ((v (car rem)))
          (cond
            ((lir-ub? v) v)
            ((and (not first-poison) (lir-poison? v))
             (loop (cdr rem) v))
            (else
             (loop (cdr rem) first-poison)))))))

(define (lir-semantics-eval-pure op args strict-ub?)
  (let ((abn (%lir-sem-first-abnormal args)))
    (if abn
        abn
        (let ((spec (lookup-lir-op op)))
          (if (not spec)
              #f
              (let ((fn (lir-op-spec-pure-eval-fn spec)))
                (if fn
                    (fn args strict-ub?)
                    #f)))))))

;;; Pure evaluator helpers for ALU, Shifts, Divisions, Conversions
(define (%sem-eval-mov args strict-ub?)
  (if (null? args) #f (car args)))

(define (%sem-eval-neg args strict-ub?)
  (let* ((v (car args))
         (nsw? (and (pair? (cdr args)) (eq? (cadr args) ':nsw)))
         (s (lir-sem-s64 v)))
    (if (and nsw? (= s *lir-sem-min-s64*))
        (lir-poison-val 'signed-overflow)
        (lir-sem-s64 (- 0 s)))))

(define (%sem-eval-not args strict-ub?)
  (lir-sem-s64 (lir-sem-u64-not (car args))))

(define (%sem-eval-inc args strict-ub?)
  (let* ((v (car args))
         (nsw? (and (pair? (cdr args)) (eq? (cadr args) ':nsw)))
         (s (lir-sem-s64 v)))
    (if (and nsw? (= s *lir-sem-max-s64*))
        (lir-poison-val 'signed-overflow)
        (lir-sem-s64 (+ s 1)))))

(define (%sem-eval-add args strict-ub?)
  (let* ((a (lir-sem-s64 (car args)))
         (b (lir-sem-s64 (cadr args)))
         (flag (if (pair? (cddr args)) (caddr args) #f))
         (sum (+ a b)))
    (cond
      ((and (eq? flag ':nsw) (or (< sum *lir-sem-min-s64*) (> sum *lir-sem-max-s64*)))
       (lir-poison-val 'signed-overflow))
      ((and (eq? flag ':nuw) (> (+ (lir-sem-u64 a) (lir-sem-u64 b)) *lir-sem-max-u64*))
       (lir-poison-val 'unsigned-overflow))
      (else
       (lir-sem-s64 sum)))))

(define (%sem-eval-sub args strict-ub?)
  (let* ((a (lir-sem-s64 (car args)))
         (b (lir-sem-s64 (cadr args)))
         (flag (if (pair? (cddr args)) (caddr args) #f))
         (diff (- a b)))
    (cond
      ((and (eq? flag ':nsw) (or (< diff *lir-sem-min-s64*) (> diff *lir-sem-max-s64*)))
       (lir-poison-val 'signed-overflow))
      ((and (eq? flag ':nuw) (< (lir-sem-u64 a) (lir-sem-u64 b)))
       (lir-poison-val 'unsigned-overflow))
      (else
       (lir-sem-s64 diff)))))

(define (%sem-eval-imul args strict-ub?)
  (let* ((a (lir-sem-s64 (car args)))
         (b (lir-sem-s64 (cadr args)))
         (flag (if (pair? (cddr args)) (caddr args) #f))
         (prod (* a b)))
    (cond
      ((and (eq? flag ':nsw) (or (< prod *lir-sem-min-s64*) (> prod *lir-sem-max-s64*)))
       (lir-poison-val 'signed-overflow))
      ((and (eq? flag ':nuw) (> (* (lir-sem-u64 a) (lir-sem-u64 b)) *lir-sem-max-u64*))
       (lir-poison-val 'unsigned-overflow))
      (else
       (lir-sem-s64 prod)))))

(define (%sem-eval-bit-and args strict-ub?)
  (lir-sem-s64 (lir-sem-u64-and (car args) (cadr args))))

(define (%sem-eval-bit-or args strict-ub?)
  (lir-sem-s64 (lir-sem-u64-ior (car args) (cadr args))))

(define (%sem-eval-bit-xor args strict-ub?)
  (lir-sem-s64 (lir-sem-u64-xor (car args) (cadr args))))

(define (%sem-eval-shl args strict-ub?)
  (let ((v (car args))
        (cnt (cadr args)))
    (if (and strict-ub? (or (< cnt 0) (>= cnt 64)))
        (lir-poison-val 'shift-out-of-range)
        (lir-sem-shl64 v cnt))))

(define (%sem-eval-shr args strict-ub?)
  (let ((v (car args))
        (cnt (cadr args)))
    (if (and strict-ub? (or (< cnt 0) (>= cnt 64)))
        (lir-poison-val 'shift-out-of-range)
        (lir-sem-shr64 v cnt))))

(define (%sem-eval-sar args strict-ub?)
  (let ((v (car args))
        (cnt (cadr args)))
    (if (and strict-ub? (or (< cnt 0) (>= cnt 64)))
        (lir-poison-val 'shift-out-of-range)
        (lir-sem-sar64 v cnt))))

(define (%sem-eval-idiv args strict-ub?)
  (let ((lhs (lir-sem-s64 (car args)))
        (rhs (lir-sem-s64 (cadr args))))
    (cond
      ((= rhs 0)
       (lir-ub-val 'division-by-zero "Integer division by zero"))
      ((and (= lhs *lir-sem-min-s64*) (= rhs -1))
       (lir-ub-val 'signed-div-overflow "INT64_MIN divided by -1"))
      (else
       (cons (lir-sem-s64 (quotient lhs rhs))
             (lir-sem-s64 (remainder lhs rhs)))))))

(define (%sem-eval-udiv args strict-ub?)
  (let ((lhs (lir-sem-u64 (car args)))
        (rhs (lir-sem-u64 (cadr args))))
    (if (= rhs 0)
        (lir-ub-val 'division-by-zero "Unsigned division by zero")
        (cons (lir-sem-u64 (quotient lhs rhs))
              (lir-sem-u64 (modulo lhs rhs))))))

(define (%sem-eval-urem args strict-ub?)
  (let ((lhs (lir-sem-u64 (car args)))
        (rhs (lir-sem-u64 (cadr args))))
    (if (= rhs 0)
        (lir-ub-val 'division-by-zero "Unsigned remainder by zero")
        (lir-sem-u64 (modulo lhs rhs)))))

(define (%sem-eval-add-overflow args strict-ub?)
  (let* ((a (lir-sem-s64 (car args)))
         (b (lir-sem-s64 (cadr args)))
         (sum (+ a b))
         (of (if (or (< sum *lir-sem-min-s64*) (> sum *lir-sem-max-s64*)) 1 0)))
    (cons (lir-sem-s64 sum) of)))

(define (%sem-eval-sub-overflow args strict-ub?)
  (let* ((a (lir-sem-s64 (car args)))
         (b (lir-sem-s64 (cadr args)))
         (diff (- a b))
         (of (if (or (< diff *lir-sem-min-s64*) (> diff *lir-sem-max-s64*)) 1 0)))
    (cons (lir-sem-s64 diff) of)))

(define (%sem-eval-mul-overflow args strict-ub?)
  (let* ((a (lir-sem-s64 (car args)))
         (b (lir-sem-s64 (cadr args)))
         (prod (* a b))
         (of (if (or (< prod *lir-sem-min-s64*) (> prod *lir-sem-max-s64*)) 1 0)))
    (cons (lir-sem-s64 prod) of)))

(define (%sem-eval-trunc args strict-ub?)
  (let ((mty (car args))
        (v (cadr args)))
    (case mty
      ((i8 u8 bool) (lir-sem-u8 v))
      ((i16 u16)    (lir-sem-u16 v))
      ((i32 u32)    (lir-sem-u32 v))
      ((i64 u64 ptr raw-bits scheme-val) (lir-sem-s64 v))
      (else #f))))

(define (%sem-eval-zext args strict-ub?)
  (let ((mty (car args))
        (v (cadr args)))
    (case mty
      ((i8 u8 bool) (lir-sem-u8 v))
      ((i16 u16)    (lir-sem-u16 v))
      ((i32 u32)    (lir-sem-u32 v))
      ((i64 u64 ptr raw-bits scheme-val) (lir-sem-u64 v))
      (else #f))))

(define (%sem-eval-sext args strict-ub?)
  (let ((mty (car args))
        (v (cadr args)))
    (case mty
      ((i8 u8 bool) (lir-sem-s8 v))
      ((i16 u16)    (lir-sem-s16 v))
      ((i32 u32)    (lir-sem-s32 v))
      ((i64 u64 ptr raw-bits scheme-val) (lir-sem-s64 v))
      (else #f))))

(define (%sem-eval-box-fixnum args strict-ub?)
  (lir-sem-s64 (* (lir-sem-s64 (car args)) 4)))

(define (%sem-eval-unbox-fixnum args strict-ub?)
  (lir-sem-sar64 (car args) 2))

;;; Conditional clobber / memory-effect functions matching nanopass_meta & 140a_x86_isel
(define (%sem-load-clobbers inst arch)
  (if (and (= (length inst) 4)
           (memq (cadr inst) '(%ret %rax))
           (memq (caddr inst) '(%ret %rax))
           (or (eqv? (cadddr inst) -1)
               (eqv? (cadddr inst) 7)))
      '(%arg3)
      '()))

(define (%sem-store-clobbers inst arch)
  (if (and (>= (length inst) 4)
           (memq (cadr inst) '(%arg2 %rdx))
           (not (integer? (cadddr inst))))
      (let ((off (caddr inst)))
        (cond
          ((or (eqv? off -1) (eqv? off 7))
           '(%arg2))
          ((or (memq off '(%arg3 %rcx))
               (and (pair? off) (eq? (car off) '%sib)))
           '(%arg2 %ret))
          (else '())))
      '()))

(define (%sem-call-clobbers inst arch)
  (if (eq? arch 'aarch64)
      '(%ret %tmp2 %arg3 %arg2 %arg1 %arg0 %arg4 %arg5 %tmp0 %tmp1 %ret8
        %f0 %f1 %f2 %f3 %f4 %f5 %f6 %f7
        %f8 %f9 %f10 %f11 %f12 %f13 %f14 %f15)
      '(%ret %arg3 %arg2 %arg1 %arg0 %arg4 %arg5 %tmp0 %tmp1 %ret8
        %f0 %f1 %f2 %f3 %f4 %f5 %f6 %f7
        %f8 %f9 %f10 %f11 %f12 %f13 %f14 %f15)))

(define (%sem-syscall-clobbers inst arch)
  (if (eq? arch 'aarch64)
      '(%ret %arg3 %tmp1)
      '(%ret %arg3 %tmp1)))

(define (%sem-div-writes inst)
  (if (= (length inst) 4)
      (list (cadr inst))
      '(%ret %arg2)))

(define (%sem-div-clobbers inst arch)
  '(%ret %arg2 %tmp1))

;;; -----------------------------------------------------------------------
;;; 7. Canonical LIR Opcode Definitions (`define-lir-op` Registry)
;;; -----------------------------------------------------------------------

(define (%init-all-lir-op-specs!)
;; --- Control Flow & Debug ---
(define-lir-op %nop
  (:category 'misc)
  (:syntax "(%nop)")
  (:arity '(1 1))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "何もしない疑似命令（テスト用レガシー拡張）"))

(define-lir-op %loc
  (:category 'misc)
  (:syntax "(%loc <file-id> <line> <col>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "DWARF 用ソース位置メタデータ"))

(define-lir-op %label
  (:category 'control-flow)
  (:syntax "(%label <lbl>)")
  (:arity '(2 2))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "基本ブロックのラベル定義"))

(define-lir-op %block
  (:category 'control-flow)
  (:syntax "(%block <lbl> (<p1> ...) <inst> ...)")
  (:arity '(3 #f))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "仮引数付き SSA 基本ブロック"))

(define-lir-op %jump
  (:category 'control-flow)
  (:syntax "(%jump <lbl> [(<a1> ...)])")
  (:arity '(2 3))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "無条件ジャンプ（任意で SSA ブロック引数を並列代入）"))

(define-lir-op %jump-if-false
  (:category 'control-flow)
  (:syntax "(%jump-if-false <reg> <lbl> [(<a1> ...)])")
  (:arity '(3 4))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "`<reg>` が `#f` (0x2F) のときジャンプ（`%poison` なら即時 `%ub`）"))

(define-lir-op %jump-if
  (:category 'control-flow)
  (:syntax "(%jump-if <reg> <t_lbl> (<ta> ...) <e_lbl> (<ea> ...))")
  (:arity '(6 6))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "真偽値条件分岐（then/else ブロック引数渡し、`%poison` なら即時 `%ub`）"))

(define-lir-op %jump-cond
  (:category 'control-flow)
  (:syntax "(%jump-cond <cond-op> <lbl>)")
  (:arity '(3 3))
  (:flags-effect 'reads-flags)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "CPU 条件フラグ（`je`/`jne`/`jl`/`jle`/`jg`/`jge`/`jb`/`jbe`/`ja`/`jae` 等）による分岐"))

(define-lir-op %jump-if-zero
  (:category 'control-flow)
  (:syntax "(%jump-if-zero <lbl>)")
  (:arity '(2 2))
  (:flags-effect 'reads-flags)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "ゼロフラグ `ZF=1` のときジャンプ"))

(define-lir-op %direct-jump
  (:category 'control-flow)
  (:syntax "(%direct-jump <lbl>)")
  (:arity '(2 2))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "直接ラベルまたは末尾呼び出し先へのジャンプ"))

(define-lir-op %switch
  (:category 'control-flow)
  (:syntax "(%switch <val> <def-lbl> [(<def-args> ...)] ((<case-val> <case-lbl> [(<args> ...)]) ...))")
  (:arity '(4 5))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "整数値による多方向分岐（`%poison` なら即時 `%ub`）"))

(define-lir-op %return
  (:category 'control-flow)
  (:syntax "(%return [<val>])")
  (:arity '(1 2))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "関数からの復帰（任意で `<val>` を `%rax` に設定）"))

(define-lir-op %ret
  (:category 'control-flow)
  (:syntax "(%ret [<val>])")
  (:arity '(1 2))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "`%return` の別名形式"))

;; --- Calls & ABI ---
(define-lir-op %c-call
  (:category 'call-abi)
  (:syntax "(%c-call <fn-name> <shift> [<al-val> [<abi-info>]])")
  (:arity '(3 5))
  (:flags-effect 'clobber-all)
  (:writes 'none)
  (:clobbers %sem-call-clobbers)
  (:mem-effect 'barrier)
  (:summary "C ランタイム / 外部関数 ABI 呼出（caller-saved 破壊＋メモリバリア）"))

(define-lir-op %call-foreign
  (:category 'call-abi)
  (:syntax "(%call-foreign <fn-name> <shift> [<al-val> [<abi-info>]])")
  (:arity '(3 5))
  (:flags-effect 'clobber-all)
  (:writes 'none)
  (:clobbers %sem-call-clobbers)
  (:mem-effect 'barrier)
  (:summary "外部 FFI 関数 ABI 呼出（`abi_info` 明示マスク対応）"))

(define-lir-op %call-indirect
  (:category 'call-abi)
  (:syntax "(%call-indirect <reg> <shift> [<al-val> [<abi-info>]])")
  (:arity '(3 5))
  (:flags-effect 'clobber-all)
  (:writes 'none)
  (:clobbers %sem-call-clobbers)
  (:mem-effect 'barrier)
  (:summary "関数ポインタ経由の間接呼出（`0`/`%poison` アドレスは `%ub`）"))

(define-lir-op %call-closure
  (:category 'call-abi)
  (:syntax "(%call-closure <shift> [<safepoint>])")
  (:arity '(2 3))
  (:flags-effect 'clobber-all)
  (:writes 'none)
  (:clobbers %sem-call-clobbers)
  (:mem-effect 'barrier)
  (:summary "Scheme クロージャ間接呼出（`%r10` 経由）"))

(define-lir-op %direct-call
  (:category 'call-abi)
  (:syntax "(%direct-call <lbl> <shift> [<safepoint> [<abi-info>]])")
  (:arity '(3 5))
  (:flags-effect 'clobber-all)
  (:writes 'none)
  (:clobbers %sem-call-clobbers)
  (:mem-effect 'barrier)
  (:summary "既知関数ラベルへの直接呼出"))

(define-lir-op %dispatch-consumer
  (:category 'call-abi)
  (:syntax "(%dispatch-consumer <c-si> <a-si> <shift>)")
  (:arity '(4 4))
  (:flags-effect 'clobber-all)
  (:writes 'none)
  (:clobbers %sem-call-clobbers)
  (:mem-effect 'barrier)
  (:summary "多値コンシューマ呼び出しディスパッチ"))

(define-lir-op %tail-call-closure
  (:category 'call-abi)
  (:syntax "(%tail-call-closure <shift>)")
  (:arity '(1 3))
  (:flags-effect 'clobber-all)
  (:writes 'none)
  (:clobbers %sem-call-clobbers)
  (:mem-effect 'barrier)
  (:summary "末尾クロージャ呼び出し"))

;; --- Memory & Data Transfer ---
(define-lir-op %mov
  (:category 'memory)
  (:syntax "(%mov <dst> <src>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-mov)
  (:summary "レジスタ・即値・スタックスロット間の 64-bit 転送"))

(define-lir-op %load
  (:category 'memory)
  (:syntax "(%load <dst> <base> <offset>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers %sem-load-clobbers)
  (:mem-effect 'read)
  (:summary "メモリ 8 バイト読出 `*(uint64_t*)(base + offset)`（境界外/NULL/`%poison` アドレスは `%ub`）"))

(define-lir-op %store
  (:category 'memory)
  (:syntax "(%store <base> <offset> <src>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers %sem-store-clobbers)
  (:mem-effect 'write)
  (:summary "メモリ 8 バイト書込（Scheme WB 経路では `%rdx`/`%rax` 条件付き破壊、`#989` 契約）"))

(define-lir-op %load-byte-zx
  (:category 'memory)
  (:syntax "(%load-byte-zx <dst> <base> <offset>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'read)
  (:summary "メモリ 1 バイトゼロ拡張読出"))

(define-lir-op %store-byte
  (:category 'memory)
  (:syntax "(%store-byte <base> <offset> <src>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'write)
  (:summary "メモリ 1 バイト書込"))

(define-lir-op %load-typed
  (:category 'memory)
  (:syntax "(%load-typed <mty> <dst> <base> <offset>)")
  (:arity '(5 5))
  (:flags-effect 'none)
  (:writes 'op2)
  (:clobbers 'none)
  (:mem-effect 'read)
  (:summary "機械型 `<mty>`（`i8..i64`/`u8..u64`/`f32`/`f64`/`ptr`）に応じた型付きメモリ読出"))

(define-lir-op %store-typed
  (:category 'memory)
  (:syntax "(%store-typed <mty> <base> <offset> <src>)")
  (:arity '(5 5))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'write)
  (:summary "機械型 `<mty>` に応じた型付きメモリ書込"))

(define-lir-op %push
  (:category 'memory)
  (:syntax "(%push <src>)")
  (:arity '(2 2))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'barrier)
  (:summary "スタックへ 8 バイト push（`%rsp -= 8`）"))

(define-lir-op %pop
  (:category 'memory)
  (:syntax "(%pop <dst>)")
  (:arity '(2 2))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'barrier)
  (:summary "スタックから 8 バイト pop（`%rsp += 8`）"))

(define-lir-op %code-ref
  (:category 'memory)
  (:syntax "(%code-ref <dst> <lbl>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "コードシンボルのアドレス取得"))

(define-lir-op %str-ref
  (:category 'memory)
  (:syntax "(%str-ref <dst> <lbl>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "文字列リテラルのタグ付きポインタ取得"))

(define-lir-op %global-ref
  (:category 'memory)
  (:syntax "(%global-ref <dst> <var>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers '(%tmp1))
  (:mem-effect 'read)
  (:summary "グローバル変数領域からのロード"))

(define-lir-op %global-addr
  (:category 'memory)
  (:syntax "(%global-addr <dst> <var>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "グローバル変数／静的データのアドレス取得"))

(define-lir-op %global-set!
  (:category 'memory)
  (:syntax "(%global-set! <var> <src>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers '(%tmp1))
  (:mem-effect 'write)
  (:summary "グローバル変数領域へのストア"))

;; --- Arithmetic, Logic, Shifts & Conversions ---
(define-lir-op %add
  (:category 'arithmetic-logic)
  (:syntax "(%add <dst> <src>)")
  (:arity '(3 3))
  (:flags-effect 'set-arith)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-add)
  (:summary "64-bit 加算（mod $2^{64}$ ラップアラウンド、`:nsw` 指定時は超過で `%poison`）"))

(define-lir-op %raw-add
  (:category 'arithmetic-logic)
  (:syntax "(%raw-add <dst> <src>)")
  (:arity '(3 3))
  (:flags-effect 'set-arith)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-add)
  (:summary "アンボックス生 64-bit 加算"))

(define-lir-op %sub
  (:category 'arithmetic-logic)
  (:syntax "(%sub <dst> <src>)")
  (:arity '(3 3))
  (:flags-effect 'set-arith)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-sub)
  (:summary "64-bit 減算（mod $2^{64}$ ラップアラウンド）"))

(define-lir-op %raw-sub
  (:category 'arithmetic-logic)
  (:syntax "(%raw-sub <dst> <src>)")
  (:arity '(3 3))
  (:flags-effect 'set-arith)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-sub)
  (:summary "アンボックス生 64-bit 減算"))

(define-lir-op %imul
  (:category 'arithmetic-logic)
  (:syntax "(%imul <dst> <src>)")
  (:arity '(3 3))
  (:flags-effect 'set-arith)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-imul)
  (:summary "符号付き 64-bit 乗算（mod $2^{64}$ ラップアラウンド）"))

(define-lir-op %raw-mul
  (:category 'arithmetic-logic)
  (:syntax "(%raw-mul <dst> <src>)")
  (:arity '(3 3))
  (:flags-effect 'set-arith)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-imul)
  (:summary "アンボックス生 64-bit 乗算"))

(define-lir-op %neg
  (:category 'arithmetic-logic)
  (:syntax "(%neg <dst>)")
  (:arity '(2 2))
  (:flags-effect 'set-arith)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-neg)
  (:summary "64-bit 符号反転 `dst = -dst`"))

(define-lir-op %not
  (:category 'arithmetic-logic)
  (:syntax "(%not <dst>)")
  (:arity '(2 2))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-not)
  (:summary "64-bit ビット反転 `dst = ~dst`（1 オペランド）"))

(define-lir-op %inc
  (:category 'arithmetic-logic)
  (:syntax "(%inc <dst>)")
  (:arity '(2 2))
  (:flags-effect 'set-arith)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-inc)
  (:summary "64-bit インクリメント `dst = dst + 1`"))

(define-lir-op %cqo
  (:category 'arithmetic-logic)
  (:syntax "(%cqo)")
  (:arity '(1 1))
  (:flags-effect 'none)
  (:writes '(%arg2))
  (:clobbers '(%ret %arg2 %tmp1))
  (:mem-effect 'none)
  (:summary "除算用符号拡張 `rdx:rax = sign_extend(rax)`"))

(define-lir-op %idiv
  (:category 'arithmetic-logic)
  (:syntax "(%idiv <src>)")
  (:arity '(2 2))
  (:flags-effect 'clobber-all)
  (:writes '(%ret %arg2))
  (:clobbers %sem-div-clobbers)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-idiv)
  (:summary "符号付き 64-bit 除算（`src == 0` または `INT64_MIN / -1` は即時 `%ub`）"))

(define-lir-op %udiv
  (:category 'arithmetic-logic)
  (:syntax "(%udiv <src>) | (%udiv <dst> <src1> <src2>)")
  (:arity '(2 4))
  (:flags-effect 'clobber-all)
  (:writes %sem-div-writes)
  (:clobbers %sem-div-clobbers)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-udiv)
  (:summary "符号なし 64-bit 除算（ゼロ除算は即時 `%ub`）"))

(define-lir-op %urem
  (:category 'arithmetic-logic)
  (:syntax "(%urem <src>) | (%urem <dst> <src1> <src2>)")
  (:arity '(2 4))
  (:flags-effect 'clobber-all)
  (:writes %sem-div-writes)
  (:clobbers %sem-div-clobbers)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-urem)
  (:summary "符号なし 64-bit 剰余（ゼロ除算は即時 `%ub`）"))

(define-lir-op %shl
  (:category 'arithmetic-logic)
  (:syntax "(%shl <dst> <count>)")
  (:arity '(3 3))
  (:flags-effect 'set-logic)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-shl)
  (:summary "左ビットシフト（strict 時 `count < 0 || count >= 64` で `%poison`）"))

(define-lir-op %shr
  (:category 'arithmetic-logic)
  (:syntax "(%shr <dst> <count>) | (%shr <dst> <src> <count>)")
  (:arity '(3 4))
  (:flags-effect 'set-logic)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-shr)
  (:summary "論理右ビットシフト（strict 時 `count < 0 || count >= 64` で `%poison`）"))

(define-lir-op %sar
  (:category 'arithmetic-logic)
  (:syntax "(%sar <dst> <count>)")
  (:arity '(3 3))
  (:flags-effect 'set-logic)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-sar)
  (:summary "算術右ビットシフト（strict 時 `count < 0 || count >= 64` で `%poison`）"))

(define-lir-op %bit-and
  (:category 'arithmetic-logic)
  (:syntax "(%bit-and <dst> <src>)")
  (:arity '(3 3))
  (:flags-effect 'set-logic)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-bit-and)
  (:summary "64-bit ビット論理積"))

(define-lir-op %bit-or
  (:category 'arithmetic-logic)
  (:syntax "(%bit-or <dst> <src>)")
  (:arity '(3 3))
  (:flags-effect 'set-logic)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-bit-or)
  (:summary "64-bit ビット論理和"))

(define-lir-op %bit-xor
  (:category 'arithmetic-logic)
  (:syntax "(%bit-xor <dst> <src>)")
  (:arity '(3 3))
  (:flags-effect 'set-logic)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-bit-xor)
  (:summary "64-bit ビット排他的論理和"))

(define-lir-op %cmp
  (:category 'arithmetic-logic)
  (:syntax "(%cmp <s1> <s2>)")
  (:arity '(3 3))
  (:flags-effect 'set-cmp)
  (:writes 'none)
  (:clobbers '(%tmp1))
  (:mem-effect 'none)
  (:summary "64-bit 比較（`ZF`/`SF`/`OF`/`CF` 更新、`%poison` 入力時はフラグも汚染）"))

(define-lir-op %raw-cmp
  (:category 'arithmetic-logic)
  (:syntax "(%raw-cmp <s1> <s2>)")
  (:arity '(3 3))
  (:flags-effect 'set-cmp)
  (:writes 'none)
  (:clobbers '(%tmp1))
  (:mem-effect 'none)
  (:summary "アンボックス生 64-bit 比較"))

(define-lir-op %set-boolean
  (:category 'arithmetic-logic)
  (:syntax "(%set-boolean <dst> <cond>)")
  (:arity '(3 3))
  (:flags-effect 'reads-flags)
  (:writes 'op1)
  (:clobbers '(%ret))
  (:mem-effect 'none)
  (:summary "条件フラグに基づき Scheme 真偽値（`1` / `47`）を生成"))

(define-lir-op %add-overflow
  (:category 'arithmetic-logic)
  (:syntax "(%add-overflow <dst-val> <dst-flag> <src1> <src2>)")
  (:arity '(5 5))
  (:flags-effect 'set-arith)
  (:writes 'op1-op2)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-add-overflow)
  (:summary "オーバーフロー検査付き 64-bit 加算"))

(define-lir-op %sub-overflow
  (:category 'arithmetic-logic)
  (:syntax "(%sub-overflow <dst-val> <dst-flag> <src1> <src2>)")
  (:arity '(5 5))
  (:flags-effect 'set-arith)
  (:writes 'op1-op2)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-sub-overflow)
  (:summary "オーバーフロー検査付き 64-bit 減算"))

(define-lir-op %mul-overflow
  (:category 'arithmetic-logic)
  (:syntax "(%mul-overflow <dst-val> <dst-flag> <src1> <src2>)")
  (:arity '(5 5))
  (:flags-effect 'set-arith)
  (:writes 'op1-op2)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-mul-overflow)
  (:summary "オーバーフロー検査付き 64-bit 乗算"))

(define-lir-op %setb
  (:category 'arithmetic-logic)
  (:syntax "(%setb <dst> [<s1> <s2>])")
  (:arity '(2 4))
  (:flags-effect 'reads-flags)
  (:writes 'op1)
  (:clobbers '(%tmp1))
  (:mem-effect 'none)
  (:summary "符号なし `<`（CF=1）なら 1、そうでなければ 0"))

(define-lir-op %setbe
  (:category 'arithmetic-logic)
  (:syntax "(%setbe <dst> [<s1> <s2>])")
  (:arity '(2 4))
  (:flags-effect 'reads-flags)
  (:writes 'op1)
  (:clobbers '(%tmp1))
  (:mem-effect 'none)
  (:summary "符号なし `<=`（CF=1 or ZF=1）なら 1、そうでなければ 0"))

(define-lir-op %seta
  (:category 'arithmetic-logic)
  (:syntax "(%seta <dst> [<s1> <s2>])")
  (:arity '(2 4))
  (:flags-effect 'reads-flags)
  (:writes 'op1)
  (:clobbers '(%tmp1))
  (:mem-effect 'none)
  (:summary "符号なし `>`（CF=0 and ZF=0）なら 1、そうでなければ 0"))

(define-lir-op %setae
  (:category 'arithmetic-logic)
  (:syntax "(%setae <dst> [<s1> <s2>])")
  (:arity '(2 4))
  (:flags-effect 'reads-flags)
  (:writes 'op1)
  (:clobbers '(%tmp1))
  (:mem-effect 'none)
  (:summary "符号なし `>=`（CF=0）なら 1、そうでなければ 0"))

(define-lir-op %trunc
  (:category 'arithmetic-logic)
  (:syntax "(%trunc <mty> <dst> <src>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'op2)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-trunc)
  (:summary "整数ビット幅切り詰め"))

(define-lir-op %zext
  (:category 'arithmetic-logic)
  (:syntax "(%zext <mty> <dst> <src>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'op2)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-zext)
  (:summary "整数ゼロ拡張"))

(define-lir-op %sext
  (:category 'arithmetic-logic)
  (:syntax "(%sext <mty> <dst> <src>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'op2)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-sext)
  (:summary "整数符号拡張"))

;; --- Floating-Point (SSE2 / IEEE 754) ---
(define-lir-op %fmov
  (:category 'float-sse2)
  (:syntax "(%fmov <dst-freg> <src>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "XMM 浮動小数点レジスタ転送"))

(define-lir-op %fadd
  (:category 'float-sse2)
  (:syntax "(%fadd <dst-freg> <src>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "IEEE 754 倍精度浮動小数点加算"))

(define-lir-op %fsub
  (:category 'float-sse2)
  (:syntax "(%fsub <dst-freg> <src>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "IEEE 754 倍精度浮動小数点減算"))

(define-lir-op %fmul
  (:category 'float-sse2)
  (:syntax "(%fmul <dst-freg> <src>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "IEEE 754 倍精度浮動小数点乗算"))

(define-lir-op %fdiv
  (:category 'float-sse2)
  (:syntax "(%fdiv <dst-freg> <src>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "IEEE 754 倍精度浮動小数点除算"))

(define-lir-op %fcmp
  (:category 'float-sse2)
  (:syntax "(%fcmp <s1> <s2>)")
  (:arity '(3 3))
  (:flags-effect 'set-cmp)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "IEEE 754 順序付き浮動小数点比較（`ucomisd` フラグ更新）"))

(define-lir-op %fneg
  (:category 'float-sse2)
  (:syntax "(%fneg <f32|f64> <dst-freg> <src>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'op2)
  (:clobbers '(%tmp0 %tmp1))
  (:mem-effect 'none)
  (:summary "IEEE 754 符号ビット反転"))

(define-lir-op %fpext
  (:category 'float-sse2)
  (:syntax "(%fpext f64 <dst-freg> <src>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'op2)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "f32 -> f64 精度拡張"))

(define-lir-op %fptrunc
  (:category 'float-sse2)
  (:syntax "(%fptrunc f32 <dst-freg> <src>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'op2)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "f64 -> f32 精度縮小"))

(define-lir-op %sitofp
  (:category 'float-sse2)
  (:syntax "(%sitofp <dst-freg> <src-gpr>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "符号付き整数 -> f64 変換"))

(define-lir-op %uitofp
  (:category 'float-sse2)
  (:syntax "(%uitofp <dst-freg> <src-gpr>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers '(%arg3 %arg5 %tmp0 %tmp1))
  (:mem-effect 'none)
  (:summary "符号なし 64-bit 整数 -> f64 変換"))

(define-lir-op %fptosi
  (:category 'float-sse2)
  (:syntax "(%fptosi <dst-gpr> <src-freg>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "f64 -> 符号付き 64-bit 整数変換"))

(define-lir-op %fptoui
  (:category 'float-sse2)
  (:syntax "(%fptoui <dst-gpr> <src-freg>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers '(%tmp0 %tmp1 %f11 %f12 %f13 %f14 %f15))
  (:mem-effect 'none)
  (:summary "f64 -> 符号なし 64-bit 整数変換"))

(define-lir-op %fcmp-oeq
  (:category 'float-sse2)
  (:syntax "(%fcmp-oeq <dst-gpr> <lhs-freg> <rhs-fopnd>)")
  (:arity '(4 4))
  (:flags-effect 'set-cmp)
  (:writes 'op1)
  (:clobbers '(%tmp0 %tmp1))
  (:mem-effect 'none)
  (:summary "順序付き浮動小数点 `==` 比較（1/0 を `<dst-gpr>` へ格納）"))

(define-lir-op %fcmp-une
  (:category 'float-sse2)
  (:syntax "(%fcmp-une <dst-gpr> <lhs-freg> <rhs-fopnd>)")
  (:arity '(4 4))
  (:flags-effect 'set-cmp)
  (:writes 'op1)
  (:clobbers '(%tmp0 %tmp1))
  (:mem-effect 'none)
  (:summary "非順序付き浮動小数点 `!=` 比較"))

(define-lir-op %fcmp-olt
  (:category 'float-sse2)
  (:syntax "(%fcmp-olt <dst-gpr> <lhs-freg> <rhs-fopnd>)")
  (:arity '(4 4))
  (:flags-effect 'set-cmp)
  (:writes 'op1)
  (:clobbers '(%f14 %f15))
  (:mem-effect 'none)
  (:summary "順序付き浮動小数点 `<` 比較"))

(define-lir-op %fcmp-ole
  (:category 'float-sse2)
  (:syntax "(%fcmp-ole <dst-gpr> <lhs-freg> <rhs-fopnd>)")
  (:arity '(4 4))
  (:flags-effect 'set-cmp)
  (:writes 'op1)
  (:clobbers '(%f14 %f15))
  (:mem-effect 'none)
  (:summary "順序付き浮動小数点 `<=` 比較"))

(define-lir-op %fcmp-ogt
  (:category 'float-sse2)
  (:syntax "(%fcmp-ogt <dst-gpr> <lhs-freg> <rhs-fopnd>)")
  (:arity '(4 4))
  (:flags-effect 'set-cmp)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "順序付き浮動小数点 `>` 比較"))

(define-lir-op %fcmp-oge
  (:category 'float-sse2)
  (:syntax "(%fcmp-oge <dst-gpr> <lhs-freg> <rhs-fopnd>)")
  (:arity '(4 4))
  (:flags-effect 'set-cmp)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "順序付き浮動小数点 `>=` 比較"))

(define-lir-op %bitcast-f64-to-i64
  (:category 'float-sse2)
  (:syntax "(%bitcast-f64-to-i64 <dst-gpr> <src-freg>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "f64 ビット列をそのまま 64-bit GPR へ転送"))

(define-lir-op %bitcast-i64-to-f64
  (:category 'float-sse2)
  (:syntax "(%bitcast-i64-to-f64 <dst-freg> <src-gpr>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "64-bit GPR ビット列をそのまま XMM レジスタへ転送"))

;; --- Runtime, GC, Managed Dialect, Concurrency & Inline Asm ---
(define-lir-op %syscall
  (:category 'runtime-gc)
  (:syntax "(%syscall [<si>])")
  (:arity '(1 2))
  (:flags-effect 'clobber-all)
  (:writes '(%ret))
  (:clobbers %sem-syscall-clobbers)
  (:mem-effect 'barrier)
  (:summary "OS システムコール（TV 時には実カーネル発行せず抽象トレースへ記録）"))

(define-lir-op %memory-fence
  (:category 'runtime-gc)
  (:syntax "(%memory-fence)")
  (:arity '(1 1))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'barrier)
  (:summary "フルメモリフェンス（`mfence`）"))

(define-lir-op %safepoint-poll
  (:category 'runtime-gc)
  (:syntax "(%safepoint-poll)")
  (:arity '(1 1))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'barrier)
  (:summary "GC セーフポイントポーリング"))

(define-lir-op %atomic-cas!
  (:category 'runtime-gc)
  (:syntax "(%atomic-cas! <dst> <box-reg> <new-reg>)")
  (:arity '(4 4))
  (:flags-effect 'set-cmp)
  (:writes 'op1)
  (:clobbers '(%ret %arg2 %tmp0))
  (:mem-effect 'barrier)
  (:summary "アトミック Compare-And-Swap（`%rax`/`%rdx`/`%r10` 破壊＋バリア）"))

(define-lir-op %inline-asm
  (:category 'runtime-gc)
  (:syntax "(%inline-asm <template> <clause> ...)")
  (:arity '(2 #f))
  (:flags-effect 'clobber-all)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "レジスタ制約付きインラインアセンブリ（`:outputs`/`:clobbers` は AST 動的解析）"))

(define-lir-op %alloc
  (:category 'runtime-gc)
  (:syntax "(%alloc <dst> <bytes> <tag> [<si>])")
  (:arity '(4 5))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'write)
  (:summary "ヒープ領域確保（Managed 方言）"))

(define-lir-op %alloc-stack
  (:category 'runtime-gc)
  (:syntax "(%alloc-stack <dst> <offset> <tag>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "非エスケープオブジェクトのスタック領域割当"))

(define-lir-op %managed-alloc
  (:category 'runtime-gc)
  (:syntax "(%managed-alloc <dst> <bytes> <tag> [<si>])")
  (:arity '(4 5))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'write)
  (:summary "管理ヒープ領域確保（Pass 131 で Core LIR へ降格）"))

(define-lir-op %managed-alloc-stack
  (:category 'runtime-gc)
  (:syntax "(%managed-alloc-stack <dst> <offset> <tag>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "管理スタック領域割当（Pass 131 で Core LIR へ降格）"))

(define-lir-op %managed-safepoint-poll
  (:category 'runtime-gc)
  (:syntax "(%managed-safepoint-poll)")
  (:arity '(1 1))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'barrier)
  (:summary "管理ランタイム用セーフポイントポーリング"))

(define-lir-op %managed-write-barrier
  (:category 'runtime-gc)
  (:syntax "(%managed-write-barrier <obj> <offset> <val>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers '(%tmp0 %tmp1))
  (:mem-effect 'barrier)
  (:summary "管理ヒープ用ライトバリア"))

(define-lir-op %managed-box
  (:category 'runtime-gc)
  (:syntax "(%managed-box <mty> <dst> <src>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'op2)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "管理方言の汎用ボクシング"))

(define-lir-op %managed-unbox
  (:category 'runtime-gc)
  (:syntax "(%managed-unbox <mty> <dst> <src>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'op2)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:summary "管理方言の汎用アンボクシング"))

(define-lir-op %box-fixnum
  (:category 'runtime-gc)
  (:syntax "(%box-fixnum <dst> <src>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-box-fixnum)
  (:summary "Fixnum タグ付与 `dst = src << 2`"))

(define-lir-op %unbox-fixnum
  (:category 'runtime-gc)
  (:syntax "(%unbox-fixnum <dst> <src>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'none)
  (:pure-eval %sem-eval-unbox-fixnum)
  (:summary "Fixnum タグ除去 `dst = src >> 2`"))

(define-lir-op %box-flonum
  (:category 'runtime-gc)
  (:syntax "(%box-flonum <dst> <src-freg>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'write)
  (:summary "Flonum ボックス化"))

(define-lir-op %unbox-flonum
  (:category 'runtime-gc)
  (:syntax "(%unbox-flonum <dst-freg> <src>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'op1)
  (:clobbers 'none)
  (:mem-effect 'read)
  (:summary "Flonum アンボックス化"))

(define-lir-op %capture-cc
  (:category 'runtime-gc)
  (:syntax "(%capture-cc <ret-lbl> <k-si>)")
  (:arity '(3 3))
  (:flags-effect 'clobber-all)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'barrier)
  (:summary "現在スタックをヒープへ退避し一級継続を生成"))

(define-lir-op %push-handler
  (:category 'runtime-gc)
  (:syntax "(%push-handler <catch-lbl> <f-si> <h-si>)")
  (:arity '(4 4))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'barrier)
  (:summary "例外ハンドラチェーンへの登録"))

(define-lir-op %pop-handler
  (:category 'runtime-gc)
  (:syntax "(%pop-handler <f-si>)")
  (:arity '(2 2))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'barrier)
  (:summary "例外ハンドラチェーンからの解除"))

(define-lir-op %raise
  (:category 'runtime-gc)
  (:syntax "(%raise)")
  (:arity '(1 1))
  (:flags-effect 'clobber-all)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'barrier)
  (:summary "最も内側の例外ハンドラへ大域脱出"))

(define-lir-op %set-values-count
  (:category 'runtime-gc)
  (:syntax "(%set-values-count <cnt>)")
  (:arity '(2 2))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers '(%arg2))
  (:mem-effect 'none)
  (:summary "多値返却カウントのセット"))

(define-lir-op %store-values-buf
  (:category 'runtime-gc)
  (:syntax "(%store-values-buf <base-si> <cnt>)")
  (:arity '(3 3))
  (:flags-effect 'none)
  (:writes 'none)
  (:clobbers 'none)
  (:mem-effect 'barrier)
  (:summary "多値返却バッファへのストア"))
  #t)

;;; -----------------------------------------------------------------------
;;; 4. Symbolic Execution Algebra Projection (Issue #1016 / DSN-33-46)
;;; Single Source of Truth mapping LIR opcodes -> symbolic step algebra kind
;;; -----------------------------------------------------------------------

(define (lir-sem-op-sym-kind op)
  (cond
    ((memq op '(%mov %mov64 %mov-imm %movq)) 'copy)
    ((memq op '(%add %add64)) 'add64)
    ((memq op '(%sub %sub64)) 'sub64)
    ((memq op '(%mul %imul %mul64)) 'mul64)
    ((memq op '(%shl %shl64)) 'shl64)
    ((memq op '(%shr %shr64)) 'shr64)
    ((memq op '(%sar %sar64)) 'sar64)
    ((memq op '(%and %and64)) 'and64)
    ((memq op '(%or %or64)) 'or64)
    ((memq op '(%xor %xor64)) 'xor64)
    ((memq op '(%neg %neg64)) 'neg64)
    ((memq op '(%not %not64)) 'not64)
    ((memq op '(%cmp %cmp64)) 'cmp)
    ((memq op '(%load %load-typed %load-byte-zx)) 'load)
    ((memq op '(%store %store-typed %store-byte)) 'store)
    ((eq? op '%label) 'label)
    ((memq op '(%jump %direct-jump)) 'jump)
    ((memq op '(%jump-if-false %jump-cond %jump-if-zero %jump-if)) 'branch)
    ((eq? op '%return) 'ret)
    ((eq? op '%nop) 'nop)
    (else 'opaque)))

;;; -----------------------------------------------------------------------
;;; 5. W-Bit Parameterized Semantics, Refinement & Peephole Verif Registry
;;;    Conforms to DSN-33-42 §5, §8 & Issue #1048 (Phase T1)
;;; -----------------------------------------------------------------------

(define (lir-sem-uW w n)
  (modulo n (lir-sem-pow2 w)))

(define (lir-sem-sW w n)
  (let* ((twoW (lir-sem-pow2 w))
         (signW (lir-sem-pow2 (- w 1)))
         (u (modulo n twoW)))
    (if (>= u signW)
        (- u twoW)
        u)))

(define (lir-sem-bit-xor-w w a b)
  (let ((ua (lir-sem-uW w a))
        (ub (lir-sem-uW w b)))
    (- (bitwise-ior ua ub) (bitwise-and ua ub))))

(define (lir-sem-bit-not-w w a)
  (- (- (lir-sem-pow2 w) 1) (lir-sem-uW w a)))

(define (lir-sem-refines-w? w src-val dst-val)
  (cond
    ((lir-ub? src-val) #t)
    ((lir-poison? src-val) (not (lir-ub? dst-val)))
    (else
     (and (lir-concrete-val? dst-val)
          (= (lir-sem-uW w src-val) (lir-sem-uW w dst-val))))))

(define (lir-sem-eval-op-w w op args strict-ub?)
  (let ((ab (%lir-sem-first-abnormal args)))
    (if ab
        ab
        (cond
          ((memq op '(add %add %raw-add))
           (lir-sem-sW w (+ (car args) (cadr args))))
          ((memq op '(sub %sub %raw-sub))
           (lir-sem-sW w (- (car args) (cadr args))))
          ((memq op '(mul %imul %raw-mul))
           (lir-sem-sW w (* (car args) (cadr args))))
          ((memq op '(and %and))
           (lir-sem-sW w (bitwise-and (lir-sem-uW w (car args)) (lir-sem-uW w (cadr args)))))
          ((memq op '(or %or))
           (lir-sem-sW w (bitwise-ior (lir-sem-uW w (car args)) (lir-sem-uW w (cadr args)))))
          ((memq op '(xor %xor))
           (lir-sem-sW w (lir-sem-bit-xor-w w (car args) (cadr args))))
          ((memq op '(neg %neg))
           (lir-sem-sW w (- 0 (car args))))
          ((memq op '(not %not))
           (lir-sem-sW w (lir-sem-bit-not-w w (car args))))
          ((memq op '(shl %shl))
           (let ((a (car args)) (b (cadr args)))
             (if (and strict-ub? (or (< b 0) (>= b w)))
                 (lir-poison-val 'shift-oob)
                 (let ((c (modulo b w)))
                   (lir-sem-sW w (* (lir-sem-uW w a) (lir-sem-pow2 c)))))))
          ((memq op '(shr %shr))
           (let ((a (car args)) (b (cadr args)))
             (if (and strict-ub? (or (< b 0) (>= b w)))
                 (lir-poison-val 'shift-oob)
                 (let ((c (modulo b w)))
                   (lir-sem-sW w (quotient (lir-sem-uW w a) (lir-sem-pow2 c)))))))
          ((memq op '(sar %sar))
           (let ((a (car args)) (b (cadr args)))
             (if (and strict-ub? (or (< b 0) (>= b w)))
                 (lir-poison-val 'shift-oob)
                 (let ((c (modulo b w))
                       (s (lir-sem-sW w a)))
                   (if (= c 0)
                       s
                       (let ((d (lir-sem-pow2 c)))
                         (if (>= s 0)
                             (quotient s d)
                             (let ((q (quotient s d)))
                               (if (= (* q d) s) q (- q 1))))))))))
          ((memq op '(sdiv %sdiv))
           (let ((sa (lir-sem-sW w (car args)))
                 (sb (lir-sem-sW w (cadr args)))
                 (min-s (- 0 (lir-sem-pow2 (- w 1)))))
             (cond
               ((= sb 0) (lir-ub-val 'div-zero op))
               ((and (= sa min-s) (= sb -1)) (lir-ub-val 'sdiv-overflow op))
               (else (lir-sem-sW w (quotient sa sb))))))
          ((memq op '(udiv %udiv))
           (let ((ua (lir-sem-uW w (car args)))
                 (ub (lir-sem-uW w (cadr args))))
             (if (= ub 0)
                 (lir-ub-val 'div-zero op)
                 (lir-sem-sW w (quotient ua ub)))))
          ((eq? op 'zext-half)
           (let ((half (let ((h (quotient w 2))) (if (< h 1) 1 h))))
             (lir-sem-sW w (lir-sem-uW half (car args)))))
          ((eq? op 'sext-half)
           (let ((half (let ((h (quotient w 2))) (if (< h 1) 1 h))))
             (lir-sem-sW w (lir-sem-sW half (car args)))))
          ((eq? op 'cmp-eq)
           (if (= (lir-sem-uW w (car args)) (lir-sem-uW w (cadr args))) 1 0))
          ((eq? op 'cmp-lt)
           (if (< (lir-sem-sW w (car args)) (lir-sem-sW w (cadr args))) 1 0))
          ((eq? op 'cmp-ult)
           (if (< (lir-sem-uW w (car args)) (lir-sem-uW w (cadr args))) 1 0))
          (else (lir-ub-val 'unknown-op op))))))

(define *peephole-verif-rules* (cons '() '()))

(define (register-peephole-verif-rule! name kind arity live-flags lhs-prog rhs-prog)
  (let* ((spec (list name kind arity live-flags lhs-prog rhs-prog))
         (filtered
          (let loop ((xs (car *peephole-verif-rules*)) (acc '()))
            (cond
              ((null? xs) (reverse acc))
              ((eq? (car (car xs)) name) (loop (cdr xs) acc))
              (else (loop (cdr xs) (cons (car xs) acc)))))))
    (set-car! *peephole-verif-rules* (append filtered (list spec)))
    spec))

(define (get-registered-peephole-verif-rules)
  (car *peephole-verif-rules*))

;;; -----------------------------------------------------------------------
;;; 7. Interpreter <-> LIR/ELF Trace Refinement Verifier (Phase V4-4 / #1061)
;;; -----------------------------------------------------------------------

(define (%ref-field trace-rec key default)
  (if (and (pair? trace-rec) (list? (cdr trace-rec)))
      (let ((hit (assq key (cdr trace-rec))))
        (if hit (cdr hit) default))
      default))

(define (axiom-verify-interpreter-refinement ref-trace impl-trace-or-val bitwidth)
  ;; Compares high-level reference interpreter trace ('interp-trace ...)
  ;; against low-level LIR VM / native ELF execution trace or result:
  ;;   - impl-trace-or-val may be ('impl-trace (status . ok/error) (value . v) (events . es))
  ;;     or a raw scalar value.
  ;; Detects silent integer wraparound/truncation, error propagation divergence,
  ;; and observable event sequence mismatch (AXIOM-REFINE-001).
  (if (not (and (pair? ref-trace) (eq? (car ref-trace) 'interp-trace)))
      (list 'rejected 'AXIOM-REFINE-001 (list 'malformed-ref-trace ref-trace))
      (let* ((ref-status (%ref-field ref-trace 'status 'error))
             (ref-val    (%ref-field ref-trace 'value #f))
             (ref-evs    (%ref-field ref-trace 'events '()))
             (is-impl-rec? (and (pair? impl-trace-or-val) (eq? (car impl-trace-or-val) 'impl-trace)))
             (impl-status (if is-impl-rec? (%ref-field impl-trace-or-val 'status 'ok) 'ok))
             (impl-val    (if is-impl-rec? (%ref-field impl-trace-or-val 'value #f) impl-trace-or-val))
             (impl-evs    (if is-impl-rec? (%ref-field impl-trace-or-val 'events #f) #f))
             (w (if (and (integer? bitwidth) (> bitwidth 0)) bitwidth 64))
             (min-s (- 0 (lir-sem-pow2 (- w 1))))
             (max-s (- (lir-sem-pow2 (- w 1)) 1)))
        (cond
          ((not (eq? ref-status impl-status))
           (list 'rejected 'AXIOM-REFINE-001
                 (list 'status-divergence ref-status impl-status ref-val impl-val)))
          ((and (eq? ref-status 'ok)
                (integer? ref-val)
                (or (< ref-val min-s) (> ref-val max-s))
                (integer? impl-val)
                (= impl-val (lir-sem-sW w ref-val))
                (not (= impl-val ref-val)))
           (list 'rejected 'AXIOM-REFINE-001
                 (list 'integer-wrap-truncation w ref-val impl-val)))
          ((and (eq? ref-status 'ok) (not (equal? ref-val impl-val)))
           (list 'rejected 'AXIOM-REFINE-001
                 (list 'value-mismatch ref-val impl-val)))
          ((and (list? impl-evs) (not (equal? ref-evs impl-evs)))
           (list 'rejected 'AXIOM-REFINE-001
                 (list 'trace-event-divergence ref-evs impl-evs)))
          (else
           (list 'refined 'RefinementOk
                 (list 'bitwidth w 'value impl-val 'event-count (length ref-evs))))))))
