;;; =======================================================================
;;; ULisp Axiom NON-TCB Phase F5: Reference VM Differential Prefilter
;;; & Counterexample Cross-Check Engine
;;; Conforms to DSN-33-46 §4, §5.1, DSN-33-42 & Issue #1042
;;; =======================================================================
;;; Provides:
;;;   - axiom-vm-generate-vectors (Boundary + deterministic seeded PRNG,
;;;     precondition-guided range, alignment & non-overlapping heap pointers)
;;;   - axiom-vm-exec-snapshot (ObsSpec-aware Reference VM snapshot capture)
;;;   - axiom-vm-prefilter / axiom-vm-prefilter-with-fuel (Fast differential
;;;     rejection prior to TCB symbolic execution / SAT solver)
;;;   - axiom-vm-crosscheck-cex (Validates BV/CDCL counterexamples on ground
;;;     truth VM; flags false positives as AXIOM-INTERNAL-SPURIOUS-CEX)
;;;   - axiom-fuzz-check-accepted-pair (Post-acceptance TCB soundness fuzzer)
;;;
;;; NON-TCB & Self-hosting constraints:
;;;   - Strictly NON-TCB: ZERO capability minting or seal-token references
;;;   - Zero local set!, 2-arg arithmetic only, no dotted variadics, no Gauche
;;; =======================================================================

(define *axiom-prefilter-default-fuel* 5000)
(define *axiom-prefilter-vm-mem-size* 262144)
(define *axiom-prefilter-heap-slot-base* 131072)
(define *axiom-prefilter-heap-slot-stride* 4096)

(define *pf-u64-mod* 18446744073709551616)
(define *pf-s64-sign* 9223372036854775808)
(define *pf-default-input-regs* '(%rdi %rsi %rdx %rcx %r8 %r9))

(define (%pf-u64 n)
  (modulo n *pf-u64-mod*))

(define (%pf-s64 n)
  (let ((u (%pf-u64 n)))
    (if (>= u *pf-s64-sign*)
        (- u *pf-u64-mod*)
        u)))

;;; -----------------------------------------------------------------------
;;; 1. LIR Shorthand Normalization & VM Program Wrapper
;;; -----------------------------------------------------------------------

(define (%pf-map-alu-op op)
  (cond
    ((memq op '(%add %add64)) '%add)
    ((memq op '(%sub %sub64)) '%sub)
    ((memq op '(%mul %imul %mul64)) '%imul)
    ((memq op '(%shl %shl64)) '%shl)
    ((memq op '(%shr %shr64)) '%shr)
    ((memq op '(%sar %sar64)) '%sar)
    ((memq op '(%and %and64 %bit-and)) '%bit-and)
    ((memq op '(%or %or64 %bit-or)) '%bit-or)
    ((memq op '(%xor %xor64 %bit-xor)) '%bit-xor)
    (else op)))

(define (%pf-mem-base m)
  (if (and (pair? m) (eq? (car m) '%mem) (pair? (cdr m)))
      (cadr m)
      (if (and (pair? m) (eq? (car m) '%stack))
          '%rsp
          '%rsp)))

(define (%pf-mem-off m)
  (if (and (pair? m) (eq? (car m) '%mem) (pair? (cddr m)))
      (caddr m)
      (if (and (pair? m) (eq? (car m) '%stack) (pair? (cdr m)))
          (cadr m)
          0)))

(define (%pf-normalize-inst inst)
  (if (not (and (pair? inst) (symbol? (car inst))))
      (list inst)
      (let ((op (car inst))
            (len (length inst)))
        (cond
          ((memq op '(%mov %mov64 %mov-imm %movq))
           (if (>= len 3)
               (let ((dst (cadr inst))
                     (src (caddr inst)))
                 (cond
                   ((and (pair? dst) (memq (car dst) '(%mem %stack)))
                    (list (list '%store (%pf-mem-base dst) (%pf-mem-off dst) src)))
                   ((and (pair? src) (memq (car src) '(%mem %stack)))
                    (list (list '%load dst (%pf-mem-base src) (%pf-mem-off src))))
                   (else (list (list '%mov dst src)))))
               (list inst)))
          ((and (memq op '(%load %load-byte-zx)) (= len 3) (pair? (caddr inst)))
           (list (list op (cadr inst) (%pf-mem-base (caddr inst)) (%pf-mem-off (caddr inst)))))
          ((and (memq op '(%store %store-byte)) (= len 3) (pair? (cadr inst)))
           (list (list op (%pf-mem-base (cadr inst)) (%pf-mem-off (cadr inst)) (caddr inst))))
          ((memq op '(%cmp %cmp64))
           (if (>= len 3)
               (list (list '%cmp (cadr inst) (caddr inst)))
               (list inst)))
          ((memq op '(%neg %neg64))
           (list (cons '%neg (cdr inst))))
          ((memq op '(%not %not64))
           (list (cons '%not (cdr inst))))
          ((memq op '(%add %add64 %sub %sub64 %mul %imul %mul64 %shl %shl64
                      %shr %shr64 %sar %sar64 %and %and64 %bit-and %or %or64
                      %bit-or %xor %xor64 %bit-xor))
           (let ((vm-op (%pf-map-alu-op op)))
             (if (= len 4)
                 (let ((dst (cadr inst))
                       (lhs (caddr inst))
                       (rhs (cadddr inst)))
                   (cond
                     ((eq? dst lhs)
                      (list (list vm-op dst rhs)))
                     ((and (eq? dst rhs) (memq vm-op '(%add %imul %bit-and %bit-or %bit-xor)))
                      (list (list vm-op dst lhs)))
                     (else
                      (list (list '%mov dst lhs)
                            (list vm-op dst rhs)))))
                 (list (cons vm-op (cdr inst))))))
          (else (list inst))))))

(define (%pf-normalize-insts insts)
  (let loop ((xs insts) (acc '()))
    (if (null? xs)
        acc
        (loop (cdr xs) (append acc (%pf-normalize-inst (car xs)))))))

(define (%pf-wrap-program fn-or-insts)
  (if (and (pair? fn-or-insts) (eq? (car fn-or-insts) '%lir-program))
      fn-or-insts
      (let ((norm (%pf-normalize-insts fn-or-insts)))
        (list '%lir-program
              '(%lir-functions)
              (list '%lir-main '(params ()) (cons 'body norm))))))

;;; -----------------------------------------------------------------------
;;; 2. Deterministic PRNG & Precondition-Guided Vector Generator
;;; -----------------------------------------------------------------------

(define (%pf-prng-next state)
  ;; Deterministic 64-bit LCG (Knuth MMIX constants, masked mod 2^64).
  (let* ((a 6364136223846793005)
         (c 1442695040888963407)
         (prod (* (%pf-u64 state) a)))
    (%pf-u64 (+ prod c))))

(define (%pf-default-constraints)
  ;; (list umax-alist umin-alist smax-alist smin-alist align-alist eq-alist non-overlap-syms)
  (list '() '() '() '() '() '() '()))

(define (%pf-c-umax c) (list-ref c 0))
(define (%pf-c-umin c) (list-ref c 1))
(define (%pf-c-smax c) (list-ref c 2))
(define (%pf-c-smin c) (list-ref c 3))
(define (%pf-c-align c) (list-ref c 4))
(define (%pf-c-eq c) (list-ref c 5))
(define (%pf-c-nonoverlap c) (list-ref c 6))

(define (%pf-update-bound alist reg val cmp-fn)
  (let ((hit (assq reg alist)))
    (if hit
        (let ((nv (if (cmp-fn val (cdr hit)) val (cdr hit))))
          (let loop ((xs alist) (acc '()))
            (if (null? xs)
                (reverse acc)
                (if (eq? (caar xs) reg)
                    (loop (cdr xs) (cons (cons reg nv) acc))
                    (loop (cdr xs) (cons (car xs) acc))))))
        (cons (cons reg val) alist))))

(define (%pf-append-unique xs ys)
  (let loop ((cur ys) (acc (reverse xs)))
    (if (null? cur)
        (reverse acc)
        (if (memq (car cur) acc)
            (loop (cdr cur) acc)
            (loop (cdr cur) (cons (car cur) acc))))))

(define (%pf-merge-clause item acc)
  (if (not (pair? item))
      acc
      (let ((head (car item))
            (umax (%pf-c-umax acc))
            (umin (%pf-c-umin acc))
            (smax (%pf-c-smax acc))
            (smin (%pf-c-smin acc))
            (alns (%pf-c-align acc))
            (eqs (%pf-c-eq acc))
            (novs (%pf-c-nonoverlap acc)))
        (cond
          ((memq head '(and precondition :pre))
           (let loop ((cs (cdr item)) (cur acc))
             (if (null? cs) cur (loop (cdr cs) (%pf-merge-clause (car cs) cur)))))
          ((and (eq? head '<=u) (= (length item) 3) (symbol? (cadr item)) (integer? (caddr item)))
           (list (%pf-update-bound umax (cadr item) (caddr item) <) umin smax smin alns eqs novs))
          ((and (eq? head '<u) (= (length item) 3) (symbol? (cadr item)) (integer? (caddr item)) (> (caddr item) 0))
           (list (%pf-update-bound umax (cadr item) (- (caddr item) 1) <) umin smax smin alns eqs novs))
          ((and (eq? head '>=u) (= (length item) 3) (symbol? (cadr item)) (integer? (caddr item)))
           (list umax (%pf-update-bound umin (cadr item) (caddr item) >) smax smin alns eqs novs))
          ((and (eq? head '<=s) (= (length item) 3) (symbol? (cadr item)) (integer? (caddr item)))
           (list umax umin (%pf-update-bound smax (cadr item) (caddr item) <) smin alns eqs novs))
          ((and (eq? head '<s) (= (length item) 3) (symbol? (cadr item)) (integer? (caddr item)))
           (list umax umin (%pf-update-bound smax (cadr item) (- (caddr item) 1) <) smin alns eqs novs))
          ((and (eq? head '>=s) (= (length item) 3) (symbol? (cadr item)) (integer? (caddr item)))
           (list umax umin smax (%pf-update-bound smin (cadr item) (caddr item) >) alns eqs novs))
          ((and (eq? head 'aligned?) (= (length item) 3) (symbol? (cadr item)) (integer? (caddr item)) (> (caddr item) 0))
           (list umax umin smax smin (%pf-update-bound alns (cadr item) (caddr item) >) eqs novs))
          ((eq? head 'non-overlapping?)
           (list umax umin smax smin alns eqs (%pf-append-unique novs (cdr item))))
          ((and (eq? head '=) (= (length item) 3) (symbol? (cadr item)) (integer? (caddr item)))
           (list umax umin smax smin alns (cons (cons (cadr item) (%pf-u64 (caddr item))) eqs) novs))
          (else acc)))))

(define (%pf-parse-precondition pre)
  (cond
    ((or (not pre) (null? pre)) (%pf-default-constraints))
    ((and (pair? pre) (symbol? (car pre))) (%pf-merge-clause pre (%pf-default-constraints)))
    ((list? pre)
     (let loop ((xs pre) (acc (%pf-default-constraints)))
       (if (null? xs) acc (loop (cdr xs) (%pf-merge-clause (car xs) acc)))))
    (else (%pf-default-constraints))))

(define (%pf-nonoverlap-addr novs r)
  (let loop ((xs novs) (idx 0))
    (cond
      ((null? xs) #f)
      ((eq? (car xs) r)
       (+ *axiom-prefilter-heap-slot-base* (* idx *axiom-prefilter-heap-slot-stride*)))
      (else (loop (cdr xs) (+ idx 1))))))

(define (%pf-clamp-val raw reg cons-rec)
  (let* ((eq-hit (assq reg (%pf-c-eq cons-rec)))
         (nov-addr (%pf-nonoverlap-addr (%pf-c-nonoverlap cons-rec) reg)))
    (cond
      (eq-hit (cdr eq-hit))
      (nov-addr nov-addr)
      (else
       (let* ((u0 (%pf-u64 raw))
              (umax-h (assq reg (%pf-c-umax cons-rec)))
              (umin-h (assq reg (%pf-c-umin cons-rec)))
              (smax-h (assq reg (%pf-c-smax cons-rec)))
              (smin-h (assq reg (%pf-c-smin cons-rec)))
              (aln-h  (assq reg (%pf-c-align cons-rec)))
              (u1 (if umax-h (modulo u0 (+ (cdr umax-h) 1)) u0))
              (u2 (if (and umin-h (< u1 (cdr umin-h))) (cdr umin-h) u1))
              (s0 (if (or smax-h smin-h)
                      (let* ((sv (%pf-s64 u2))
                             (sv1 (if (and smax-h (> sv (cdr smax-h))) (cdr smax-h) sv))
                             (sv2 (if (and smin-h (< sv1 (cdr smin-h))) (cdr smin-h) sv1)))
                        (%pf-u64 sv2))
                      u2))
              (a1 (if (and aln-h (> (cdr aln-h) 1))
                      (let ((al (cdr aln-h)))
                        (- s0 (modulo s0 al)))
                      s0)))
         (%pf-u64 a1))))))

(define *pf-boundary-values*
  (list 0
        1
        18446744073709551615 ; -1 (all ones u64)
        9223372036854775807  ; INT64_MAX
        9223372036854775808  ; INT64_MIN
        2
        255
        65535
        65536))

(define (%pf-collect-insts-regs insts acc)
  (let loop ((xs insts) (res acc))
    (if (null? xs)
        res
        (let ((inst (car xs)))
          (if (not (pair? inst))
              (loop (cdr xs) res)
              (let inner ((ys (cdr inst)) (r2 res))
                (if (null? ys)
                    (loop (cdr xs) r2)
                    (let ((tok (car ys)))
                      (cond
                        ((memq tok *pf-default-input-regs*)
                         (inner (cdr ys) (if (memq tok r2) r2 (cons tok r2))))
                        ((and (pair? tok) (eq? (car tok) '%mem) (pair? (cdr tok))
                              (memq (cadr tok) *pf-default-input-regs*))
                         (let ((b (cadr tok)))
                           (inner (cdr ys) (if (memq b r2) r2 (cons b r2)))))
                        (else (inner (cdr ys) r2)))))))))))

(define (axiom-vm-generate-vectors pre input-regs seed num-vectors)
  (let* ((cons-rec (%pf-parse-precondition pre))
         (regs0 (if (and (list? input-regs) (pair? input-regs))
                    input-regs
                    *pf-default-input-regs*))
         (regs (%pf-append-unique regs0 (%pf-c-nonoverlap cons-rec)))
         (n-vec (if (and (integer? num-vectors) (> num-vectors 0)) num-vectors 16))
         (bvals *pf-boundary-values*)
         (n-bound (length bvals))
         (s0 (if (integer? seed) (%pf-u64 (+ seed 1)) 20261207)))
    (let loop ((idx 0) (rng s0) (acc '()))
      (if (>= idx n-vec)
          (reverse acc)
          (if (< idx n-bound)
              (let ((bval (list-ref bvals idx)))
                (let rloop ((rs regs) (cur-rng rng) (vec '()))
                  (if (null? rs)
                      (loop (+ idx 1) cur-rng (cons (reverse vec) acc))
                      (let* ((r (car rs))
                             (v (%pf-clamp-val bval r cons-rec)))
                        (rloop (cdr rs) cur-rng (cons (cons r v) vec))))))
              (let rloop ((rs regs) (cur-rng rng) (vec '()))
                (if (null? rs)
                    (loop (+ idx 1) cur-rng (cons (reverse vec) acc))
                    (let* ((r (car rs))
                           (nr (%pf-prng-next cur-rng))
                           (v (%pf-clamp-val nr r cons-rec)))
                      (rloop (cdr rs) nr (cons (cons r v) vec))))))))))

;;; -----------------------------------------------------------------------
;;; 3. ObsSpec-Aware Reference VM Execution & Snapshot Capture
;;; -----------------------------------------------------------------------

(define (%pf-resolve-obs obs-spec-or-regs frame-bytes)
  (let ((spec (cond
                ((symbol? obs-spec-or-regs) (lookup-obs-spec obs-spec-or-regs))
                ((axiom-valid-obs-spec? obs-spec-or-regs) obs-spec-or-regs)
                (else #f))))
    (cond
      (spec
       (list (obs-spec-outs spec)
             (obs-spec-callee-saved spec)
             (obs-spec-stack-reg spec)
             (if (and (integer? frame-bytes) (>= frame-bytes 0))
                 frame-bytes
                 (obs-spec-scratch-frame-bytes spec))
             (obs-spec-trace-ops spec)))
      ((list? obs-spec-or-regs)
       (list obs-spec-or-regs '() '%rsp
             (if (and (integer? frame-bytes) (>= frame-bytes 0)) frame-bytes 0)
             '(%c-call %syscall)))
      (else
       (list '(%rax) '() '%rsp 64 '(%c-call %syscall))))))

(define (%pf-xmm-reg? r)
  (and (symbol? r) (xmm-name->index r) #t))

(define (%pf-read-obs-regs vm regs)
  (let loop ((rs regs) (acc '()))
    (if (null? rs)
        (reverse acc)
        (let* ((r (car rs))
               (v (if (%pf-xmm-reg? r)
                      (vm-get-xmm-raw-u64 vm r)
                      (%pf-u64 (vm-get-reg vm r)))))
          (loop (cdr rs) (cons (cons r v) acc))))))

(define (%pf-init-callee-saved! vm regs)
  (let loop ((rs regs) (idx 1))
    (if (null? rs)
        #t
        (let ((r (car rs))
              (sentinel (%pf-u64 (* idx 123456789012345))))
          (if (%pf-xmm-reg? r)
              (vm-set-xmm-raw-u64! vm r sentinel)
              (vm-set-reg! vm r sentinel))
          (loop (cdr rs) (+ idx 1))))))

(define (%pf-init-reg-alist! vm reg-alist)
  (let loop ((xs reg-alist))
    (if (pair? xs)
        (let* ((entry (car xs))
               (r (car entry))
               (v (cdr entry)))
          (if (not (memq r '(%rsp %sp sp)))
              (begin
                (if (%pf-xmm-reg? r)
                    (vm-set-xmm-raw-u64! vm r (%pf-u64 v))
                    (vm-set-reg! vm r (%pf-u64 v)))
                ;; If v looks like a disjoint pre-allocated heap slot address,
                ;; initialize 64 bytes deterministically so pointer loads see valid bytes.
                (if (and (integer? v)
                         (>= v *axiom-prefilter-heap-slot-base*)
                         (< v (- *axiom-prefilter-vm-mem-size* 65536)))
                    (let zloop ((off 0))
                      (if (< off 64)
                          (begin
                            (vm-mem-write-i64! vm (+ v off) (+ off 17))
                            (zloop (+ off 8))))))))
          (loop (cdr xs))))))

(define (%pf-insert-sorted-mem addr byte-val sorted)
  (cond
    ((null? sorted) (list (cons addr byte-val)))
    ((< addr (caar sorted)) (cons (cons addr byte-val) sorted))
    ((= addr (caar sorted)) (cons (cons addr byte-val) (cdr sorted)))
    (else (cons (car sorted) (%pf-insert-sorted-mem addr byte-val (cdr sorted))))))

(define (%pf-finalize-mem-map trace-list rsp0 eff-frame)
  (let ((lo (- rsp0 eff-frame))
        (hi rsp0))
    (let loop ((xs trace-list) (acc '()))
      (if (null? xs)
          acc
          (let* ((addr (caar xs))
                 (bval (cdar xs))
                 (in-scratch? (and (> eff-frame 0) (>= addr lo) (< addr hi))))
            (if in-scratch?
                (loop (cdr xs) acc)
                (loop (cdr xs) (%pf-insert-sorted-mem addr bval acc))))))))

(define (axiom-vm-exec-snapshot prog-or-insts reg-alist obs-spec-or-regs frame-bytes fuel)
  (let* ((obs (%pf-resolve-obs obs-spec-or-regs frame-bytes))
         (outs-regs (list-ref obs 0))
         (cs-regs (list-ref obs 1))
         (stack-reg (list-ref obs 2))
         (eff-frame (list-ref obs 3))
         (trace-ops (list-ref obs 4))
         (eff-fuel (if (and (integer? fuel) (> fuel 0)) fuel *axiom-prefilter-default-fuel*))
         (prog (%pf-wrap-program prog-or-insts))
         (vm (make-lir-vm-with-size *axiom-prefilter-vm-mem-size*))
         (ext-events-box (cons '() '())))
    (vm-set-strict-ub! vm #t)
    (vm-set-trace-enabled! vm #t)
    (vm-set-sandbox-extern! vm #t)
    (lir-vm-load! vm prog)
    (%pf-init-callee-saved! vm cs-regs)
    (%pf-init-reg-alist! vm reg-alist)
    ;; Clear setup writes so trace only captures candidate program effects.
    (vm-clear-mem-trace! vm)
    (vm-clear-syscall-trace! vm)
    (vm-set-fuel! vm eff-fuel)
    (let ((rsp0 (%pf-u64 (vm-get-reg vm stack-reg))))
      (set-lir-vm-tracer!
       vm
       (lambda (cur-vm inst)
         (if (and (pair? inst) (memq (car inst) trace-ops))
             (let ((op (car inst)))
               (set-car! ext-events-box
                         (cons (list op
                                     (if (and (memq op '(%c-call %call-foreign)) (pair? (cdr inst)))
                                         (cadr inst)
                                         op)
                                     (%pf-u64 (vm-get-reg cur-vm '%rdi))
                                     (%pf-u64 (vm-get-reg cur-vm '%rsi))
                                     (%pf-u64 (vm-get-reg cur-vm '%rdx))
                                     (%pf-u64 (vm-get-reg cur-vm '%rax)))
                               (car ext-events-box)))))))
      (let* ((run-st (lir-vm-run! vm))
             (tr (vm-last-trap vm))
             (trap-kind (if tr (vm-trap-type tr) #f))
             (status (cond
                       ((eq? run-st 'trapped)
                        (if (eq? trap-kind 'out-of-fuel) 'out-of-fuel 'trap))
                       (else 'ok)))
             (outs-val (%pf-read-obs-regs vm outs-regs))
             (cs-val (%pf-read-obs-regs vm cs-regs))
             (mem-map (%pf-finalize-mem-map (vm-mem-trace vm) rsp0 eff-frame))
             (ext-tr (reverse (car ext-events-box))))
        (list status trap-kind outs-val cs-val mem-map ext-tr (vm-step-count vm))))))

(define (%pf-snap-status s) (list-ref s 0))
(define (%pf-snap-trap s) (list-ref s 1))
(define (%pf-snap-outs s) (list-ref s 2))
(define (%pf-snap-callee-saved s) (list-ref s 3))
(define (%pf-snap-mem s) (list-ref s 4))
(define (%pf-snap-trace s) (list-ref s 5))

(define (%pf-compare-snapshots snap-l snap-r)
  (let ((sl (%pf-snap-status snap-l))
        (sr (%pf-snap-status snap-r)))
    (cond
      ((and (eq? sl 'ok) (eq? sr 'out-of-fuel))
       (list #f (list 'target-diverged sl sr)))
      ((and (eq? sl 'ok) (eq? sr 'trap))
       (list #f (list 'target-trapped (%pf-snap-trap snap-r))))
      ((not (eq? sl sr))
       (list #f (list 'status-mismatch sl sr)))
      ((not (equal? (%pf-snap-outs snap-l) (%pf-snap-outs snap-r)))
       (list #f (list 'outs-mismatch (%pf-snap-outs snap-l) (%pf-snap-outs snap-r))))
      ((not (equal? (%pf-snap-callee-saved snap-l) (%pf-snap-callee-saved snap-r)))
       (list #f (list 'callee-saved-mismatch (%pf-snap-callee-saved snap-l) (%pf-snap-callee-saved snap-r))))
      ((not (equal? (%pf-snap-mem snap-l) (%pf-snap-mem snap-r)))
       (list #f (list 'mem-mismatch (%pf-snap-mem snap-l) (%pf-snap-mem snap-r))))
      ((not (equal? (%pf-snap-trace snap-l) (%pf-snap-trace snap-r)))
       (list #f (list 'trace-mismatch (%pf-snap-trace snap-l) (%pf-snap-trace snap-r))))
      (else (list #t 'ok)))))

;;; -----------------------------------------------------------------------
;;; 4. Public Differential Prefilter, CEX Cross-Check & Soundness Fuzz
;;; -----------------------------------------------------------------------

(define (axiom-vm-prefilter-with-fuel orig-insts opt-insts pre obs-spec-or-regs seed num-vectors frame-bytes fuel)
  (let* ((in-regs (%pf-append-unique (%pf-collect-insts-regs orig-insts '())
                                      (%pf-collect-insts-regs opt-insts '())))
         (vectors (axiom-vm-generate-vectors pre in-regs seed num-vectors)))
    (let loop ((vs vectors))
      (if (null? vs)
          (list 'prefilter-pass (length vectors) seed)
          (let* ((vec (car vs))
                 (snap-l (axiom-vm-exec-snapshot orig-insts vec obs-spec-or-regs frame-bytes fuel))
                 (snap-r (axiom-vm-exec-snapshot opt-insts vec obs-spec-or-regs frame-bytes fuel))
                 (cmp (%pf-compare-snapshots snap-l snap-r)))
            (if (car cmp)
                (loop (cdr vs))
                (list 'prefilter-reject
                      (list 'seed seed 'vector vec)
                      (list 'mismatch (cadr cmp)))))))))

(define (axiom-vm-prefilter orig-insts opt-insts pre obs-spec-or-regs seed num-vectors)
  (axiom-vm-prefilter-with-fuel
   orig-insts opt-insts pre obs-spec-or-regs seed num-vectors #f *axiom-prefilter-default-fuel*))

(define (%pf-unwrap-cex-model cex)
  (cond
    ((and (pair? cex) (eq? (car cex) 'invalid) (pair? (cdr cex)))
     (%pf-unwrap-cex-model (cadr cex)))
    ((and (pair? cex) (eq? (car cex) 'counterexample) (pair? (cdr cex)))
     (cadr cex))
    ((list? cex) cex)
    (else '())))

(define (axiom-vm-crosscheck-cex orig-insts opt-insts cex-model obs-spec-or-regs frame-bytes fuel)
  (let* ((model (%pf-unwrap-cex-model cex-model))
         (snap-l (axiom-vm-exec-snapshot orig-insts model obs-spec-or-regs frame-bytes fuel))
         (snap-r (axiom-vm-exec-snapshot opt-insts model obs-spec-or-regs frame-bytes fuel))
         (cmp (%pf-compare-snapshots snap-l snap-r)))
    (if (not (car cmp))
        (list 'cex-confirmed (list 'vector model 'mismatch (cadr cmp)))
        (list 'cex-spurious
              'AXIOM-INTERNAL-SPURIOUS-CEX
              (list 'vector model 'left snap-l 'right snap-r)))))

(define (axiom-fuzz-check-accepted-pair orig-insts opt-insts pre obs-spec-or-regs seed num-vectors)
  (let ((res (axiom-vm-prefilter orig-insts opt-insts pre obs-spec-or-regs seed num-vectors)))
    (if (and (pair? res) (eq? (car res) 'prefilter-pass))
        (list 'soundness-ok (cadr res))
        (list 'soundness-violation 'AXIOM-INTERNAL-SOUNDNESS-BUG (cdr res)))))
