;;; =======================================================================
;;; ULisp Phase T1: Small-Bitwidth Exhaustive Peephole Rule Verifier
;;; Conforms to DSN-33-42 §5, §8 & Issue #1048
;;; =======================================================================
;;; Provides:
;;;   - W-bit (W in {4, 8}) LIR & x86-64 ALU+Flags micro-evaluators
;;;   - Exhaustive input-space equivalence & %poison/%ub refinement checker
;;;     (verify-peephole-rule-w, verify-all-registered-peephole-rules)
;;;   - CWE-400 combinatorial budget guard & QF_BV 64-bit SMT-LIB2 exporter
;;;     (rewrite-rule->smt2)
;;;
;;; Self-hosting constraints:
;;;   - Zero local set!, 2-arg arithmetic only, no dotted variadics
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 1. Register State Helpers
;;; -----------------------------------------------------------------------

(define (%pev-reg-names arity)
  (let ((pool '(r0 r1 r2 r3)))
    (let loop ((xs pool) (i 0) (acc '()))
      (if (or (null? xs) (>= i arity))
          (reverse acc)
          (loop (cdr xs) (+ i 1) (cons (car xs) acc))))))

(define (%pev-make-init-regs arity vals)
  (let loop ((ns (%pev-reg-names arity)) (vs vals) (acc '()))
    (if (or (null? ns) (null? vs))
        (reverse acc)
        (loop (cdr ns) (cdr vs) (cons (cons (car ns) (car vs)) acc)))))

(define (%pev-get-opnd w regs opnd)
  (cond
    ((symbol? opnd)
     (let ((hit (assq opnd regs)))
       (if hit (cdr hit) (lir-ub-val 'unbound-reg opnd))))
    ((integer? opnd) (lir-sem-sW w opnd))
    (else opnd)))

(define (%pev-set-reg regs dst val)
  (let loop ((xs regs) (found? #f) (acc '()))
    (if (null? xs)
        (if found? (reverse acc) (reverse (cons (cons dst val) acc)))
        (let ((p (car xs)))
          (if (eq? (car p) dst)
              (loop (cdr xs) #t (cons (cons dst val) acc))
              (loop (cdr xs) found? (cons p acc)))))))

;;; -----------------------------------------------------------------------
;;; 2. LIR W-Bit Program Evaluator
;;; -----------------------------------------------------------------------

(define (%pev-eval-lir-prog w prog init-regs strict-ub?)
  (let loop ((xs prog) (regs init-regs))
    (if (null? xs)
        regs
        (let* ((inst (car xs))
               (op (car inst)))
          (cond
            ((eq? op 'nop)
             (loop (cdr xs) regs))
            ((eq? op 'mov)
             (let ((dst (cadr inst))
                   (val (%pev-get-opnd w regs (caddr inst))))
               (loop (cdr xs) (%pev-set-reg regs dst val))))
            ((memq op '(neg not zext-half sext-half))
             (let* ((dst (cadr inst))
                    (a (%pev-get-opnd w regs (caddr inst)))
                    (res (lir-sem-eval-op-w w op (list a) strict-ub?)))
               (loop (cdr xs) (%pev-set-reg regs dst res))))
            (else
             (let* ((dst (cadr inst))
                    (a (%pev-get-opnd w regs (caddr inst)))
                    (b (%pev-get-opnd w regs (cadddr inst)))
                    (res (lir-sem-eval-op-w w op (list a b) strict-ub?)))
               (loop (cdr xs) (%pev-set-reg regs dst res)))))))))

;;; -----------------------------------------------------------------------
;;; 3. x86-64 W-Bit ALU + Flags (ZF, SF, OF, CF) Micro-Semantics
;;; -----------------------------------------------------------------------

(define (%pev-x86-logic-flags w s)
  (let ((zf (if (= (lir-sem-uW w s) 0) 1 0))
        (sf (if (< s 0) 1 0)))
    (list zf sf 0 0)))

(define (%pev-x86-add-flags w ua ub sum-u)
  (let* ((twoW (lir-sem-pow2 w))
         (sa (lir-sem-sW w ua))
         (sb (lir-sem-sW w ub))
         (ss (lir-sem-sW w sum-u))
         (zf (if (= (lir-sem-uW w sum-u) 0) 1 0))
         (sf (if (< ss 0) 1 0))
         (cf (if (>= sum-u twoW) 1 0))
         (of (if (and (equal? (>= sa 0) (>= sb 0))
                      (not (equal? (>= sa 0) (>= ss 0))))
                 1 0)))
    (list zf sf of cf)))

(define (%pev-x86-sub-flags w ua ub diff-u)
  (let* ((sa (lir-sem-sW w ua))
         (sb (lir-sem-sW w ub))
         (sd (lir-sem-sW w diff-u))
         (zf (if (= (lir-sem-uW w diff-u) 0) 1 0))
         (sf (if (< sd 0) 1 0))
         (cf (if (< ua ub) 1 0))
         (of (if (and (not (equal? (>= sa 0) (>= sb 0)))
                      (not (equal? (>= sa 0) (>= sd 0))))
                 1 0)))
    (list zf sf of cf)))

(define (%pev-eval-x86-inst w inst regs flags)
  (let ((op (car inst))
        (old-cf (list-ref flags 3)))
    (cond
      ((eq? op 'nop)
       (cons regs flags))
      ((eq? op 'mov)
       (let ((dst (cadr inst))
             (val (%pev-get-opnd w regs (caddr inst))))
         (cons (%pev-set-reg regs dst val) flags)))
      ((eq? op 'lea)
       (let* ((dst (cadr inst))
              (a (%pev-get-opnd w regs (caddr inst)))
              (b (%pev-get-opnd w regs (cadddr inst)))
              (s (lir-sem-sW w (+ a b))))
         (cons (%pev-set-reg regs dst s) flags)))
      ((eq? op 'add)
       (let* ((dst (cadr inst))
              (ua (lir-sem-uW w (%pev-get-opnd w regs dst)))
              (ub (lir-sem-uW w (%pev-get-opnd w regs (caddr inst))))
              (raw (+ ua ub))
              (res (lir-sem-sW w raw)))
         (cons (%pev-set-reg regs dst res) (%pev-x86-add-flags w ua ub raw))))
      ((eq? op 'sub)
       (let* ((dst (cadr inst))
              (ua (lir-sem-uW w (%pev-get-opnd w regs dst)))
              (ub (lir-sem-uW w (%pev-get-opnd w regs (caddr inst))))
              (raw (- ua ub))
              (res (lir-sem-sW w raw)))
         (cons (%pev-set-reg regs dst res) (%pev-x86-sub-flags w ua ub raw))))
      ((eq? op 'cmp)
       (let* ((ua (lir-sem-uW w (%pev-get-opnd w regs (cadr inst))))
              (ub (lir-sem-uW w (%pev-get-opnd w regs (caddr inst))))
              (raw (- ua ub)))
         (cons regs (%pev-x86-sub-flags w ua ub raw))))
      ((eq? op 'inc)
       (let* ((dst (cadr inst))
              (ua (lir-sem-uW w (%pev-get-opnd w regs dst)))
              (raw (+ ua 1))
              (res (lir-sem-sW w raw))
              (nf (%pev-x86-add-flags w ua 1 raw)))
         (cons (%pev-set-reg regs dst res)
               (list (list-ref nf 0) (list-ref nf 1) (list-ref nf 2) old-cf))))
      ((eq? op 'dec)
       (let* ((dst (cadr inst))
              (ua (lir-sem-uW w (%pev-get-opnd w regs dst)))
              (raw (- ua 1))
              (res (lir-sem-sW w raw))
              (nf (%pev-x86-sub-flags w ua 1 raw)))
         (cons (%pev-set-reg regs dst res)
               (list (list-ref nf 0) (list-ref nf 1) (list-ref nf 2) old-cf))))
      ((memq op '(xor and or))
       (let* ((dst (cadr inst))
              (a (%pev-get-opnd w regs dst))
              (b (%pev-get-opnd w regs (caddr inst)))
              (res (lir-sem-eval-op-w w op (list a b) #f)))
         (cons (%pev-set-reg regs dst res) (%pev-x86-logic-flags w res))))
      ((eq? op 'test)
       (let* ((a (%pev-get-opnd w regs (cadr inst)))
              (b (%pev-get-opnd w regs (caddr inst)))
              (res (lir-sem-eval-op-w w 'and (list a b) #f)))
         (cons regs (%pev-x86-logic-flags w res))))
      ((eq? op 'movzx-half)
       (let* ((dst (cadr inst))
              (a (%pev-get-opnd w regs (caddr inst)))
              (res (lir-sem-eval-op-w w 'zext-half (list a) #f)))
         (cons (%pev-set-reg regs dst res) flags)))
      ((eq? op 'movsxd-half)
       (let* ((dst (cadr inst))
              (a (%pev-get-opnd w regs (caddr inst)))
              (res (lir-sem-eval-op-w w 'sext-half (list a) #f)))
         (cons (%pev-set-reg regs dst res) flags)))
      (else
       (cons (list (cons 'error (list 'unknown-x86-op op))) flags)))))

(define (%pev-eval-x86-prog w prog init-regs init-flags)
  (let loop ((xs prog) (regs init-regs) (flags init-flags))
    (if (null? xs)
        (cons regs flags)
        (let ((st (%pev-eval-x86-inst w (car xs) regs flags)))
          (loop (cdr xs) (car st) (cdr st))))))

;;; -----------------------------------------------------------------------
;;; 4. Exhaustive Verification Engine (W in {4, 8})
;;; -----------------------------------------------------------------------

(define (%pev-pow base exp)
  (let loop ((k exp) (acc 1))
    (if (<= k 0) acc (loop (- k 1) (* acc base)))))

(define (%pev-domain-values w)
  (let ((n (lir-sem-pow2 w)))
    (let loop ((i 0) (acc '()))
      (if (>= i n)
          (reverse acc)
          (loop (+ i 1) (cons (lir-sem-sW w i) acc))))))

(define (%pev-flag-states-for-live live-flags)
  (if (null? live-flags)
      '((0 0 0 0))
      (list '(0 0 0 0) '(1 1 1 1) '(0 0 0 1) '(1 0 1 0))))

(define (%pev-regs-refine? w r1 r2)
  (let loop ((xs r1) (ys r2))
    (cond
      ((and (null? xs) (null? ys)) #t)
      ((or (null? xs) (null? ys)) #f)
      ((and (eq? (car (car xs)) (car (car ys)))
            (lir-sem-refines-w? w (cdr (car xs)) (cdr (car ys))))
       (loop (cdr xs) (cdr ys)))
      (else #f))))

(define (%pev-live-flags-equal? live-flags f1 f2)
  (let loop ((ls live-flags))
    (if (null? ls)
        #t
        (let* ((f (car ls))
               (idx (cond ((eq? f 'zf) 0) ((eq? f 'sf) 1) ((eq? f 'of) 2) (else 3))))
          (if (= (list-ref f1 idx) (list-ref f2 idx))
              (loop (cdr ls))
              #f)))))

(define (%pev-verify-one-case w kind arity live-flags lhs-prog rhs-prog vals strict-ub?)
  (let ((regs (%pev-make-init-regs arity vals)))
    (if (eq? kind 'lir)
        (let ((r1 (%pev-eval-lir-prog w lhs-prog regs strict-ub?))
              (r2 (%pev-eval-lir-prog w rhs-prog regs strict-ub?)))
          (if (%pev-regs-refine? w r1 r2)
              #t
              (list 'counterexample vals r1 r2)))
        (let loop ((fstates (%pev-flag-states-for-live live-flags)))
          (if (null? fstates)
              #t
              (let* ((f0 (car fstates))
                     (s1 (%pev-eval-x86-prog w lhs-prog regs f0))
                     (s2 (%pev-eval-x86-prog w rhs-prog regs f0)))
                (if (and (%pev-regs-refine? w (car s1) (car s2))
                         (%pev-live-flags-equal? live-flags (cdr s1) (cdr s2)))
                    (loop (cdr fstates))
                    (list 'counterexample (list 'vals vals 'init-flags f0) s1 s2))))))))

(define (%pev-enumerate-tuples dom arity fn)
  (let loop-depth ((k arity) (acc '()))
    (if (= k 0)
        (fn (reverse acc))
        (let loop-vals ((vs dom))
          (if (null? vs)
              #t
              (let ((res (loop-depth (- k 1) (cons (car vs) acc))))
                (if (eq? res #t)
                    (loop-vals (cdr vs))
                    res)))))))

(define (verify-peephole-rule-w rule-spec w strict-ub?)
  (let* ((name (list-ref rule-spec 0))
         (kind (list-ref rule-spec 1))
         (arity (list-ref rule-spec 2))
         (live-flags (list-ref rule-spec 3))
         (lhs-prog (list-ref rule-spec 4))
         (rhs-prog (list-ref rule-spec 5))
         (dom-sz (lir-sem-pow2 w))
         (total (%pev-pow dom-sz arity)))
    (if (> total 65536)
        (list 'error 'budget-exceeded name w arity total)
        (let* ((dom (%pev-domain-values w))
               (res (%pev-enumerate-tuples
                     dom arity
                     (lambda (vals)
                       (%pev-verify-one-case w kind arity live-flags
                                             lhs-prog rhs-prog vals strict-ub?)))))
          (if (eq? res #t)
              (list 'verified name w total)
              (list 'counterexample name w (cadr res) (caddr res) (cadddr res)))))))

(define (verify-all-registered-peephole-rules w)
  (let loop ((rs (get-registered-peephole-verif-rules)) (ok-acc '()) (fail-acc '()))
    (if (null? rs)
        (if (null? fail-acc)
            (list 'ok (reverse ok-acc))
            (list 'fail (reverse fail-acc)))
        (let* ((spec (car rs))
               (arity (list-ref spec 2))
               (eff-w (if (and (> arity 2) (> w 4)) 4 w))
               (res (verify-peephole-rule-w spec eff-w #t)))
          (if (and (pair? res) (eq? (car res) 'verified))
              (loop (cdr rs) (cons res ok-acc) fail-acc)
              (loop (cdr rs) ok-acc (cons res fail-acc)))))))

;;; -----------------------------------------------------------------------
;;; 5. Optional 64-Bit SMT-LIB2 (QF_BV) Exporter for CI Cross-Check
;;; -----------------------------------------------------------------------

(define (%pev-smt2-op op)
  (cond
    ((memq op '(add lea)) "bvadd")
    ((eq? op 'sub) "bvsub")
    ((eq? op 'mul) "bvmul")
    ((eq? op 'and) "bvand")
    ((eq? op 'or) "bvor")
    ((eq? op 'xor) "bvxor")
    ((eq? op 'shl) "bvshl")
    ((eq? op 'shr) "bvlshr")
    ((eq? op 'sar) "bvashr")
    ((eq? op 'neg) "bvneg")
    ((eq? op 'not) "bvnot")
    (else #f)))

(define (%pev-smt2-term regs opnd)
  (cond
    ((symbol? opnd)
     (let ((hit (assq opnd regs)))
       (if hit (cdr hit) (symbol->string opnd))))
    ((integer? opnd)
     (if (< opnd 0)
         (string-append "(bvneg (_ bv" (number->string (- 0 opnd)) " 64))")
         (string-append "(_ bv" (number->string opnd) " 64)")))
    (else "(_ bv0 64)")))

(define (%pev-prog->smt2-r0 prog arity)
  (let ((init-regs (map (lambda (r) (cons r (symbol->string r))) (%pev-reg-names arity))))
    (let loop ((xs prog) (regs init-regs))
      (if (null? xs)
          (%pev-smt2-term regs 'r0)
          (let* ((inst (car xs))
                 (op (car inst)))
            (cond
              ((eq? op 'nop) (loop (cdr xs) regs))
              ((eq? op 'mov)
               (let ((t (%pev-smt2-term regs (caddr inst))))
                 (loop (cdr xs) (%pev-set-reg regs (cadr inst) t))))
              ((memq op '(neg not))
               (let ((t (string-append "(" (%pev-smt2-op op) " "
                                       (%pev-smt2-term regs (caddr inst)) ")")))
                 (loop (cdr xs) (%pev-set-reg regs (cadr inst) t))))
              ((memq op '(inc dec))
               (let* ((bop (if (eq? op 'inc) "bvadd" "bvsub"))
                      (t (string-append "(" bop " " (%pev-smt2-term regs (cadr inst)) " (_ bv1 64))")))
                 (loop (cdr xs) (%pev-set-reg regs (cadr inst) t))))
              (else
               (let* ((sop (%pev-smt2-op op))
                      (t1 (%pev-smt2-term regs (caddr inst)))
                      (t2 (if (pair? (cdddr inst))
                              (%pev-smt2-term regs (cadddr inst))
                              (%pev-smt2-term regs (cadr inst))))
                      (expr (if sop
                                (if (pair? (cdddr inst))
                                    (string-append "(" sop " " t1 " " t2 ")")
                                    (string-append "(" sop " " (%pev-smt2-term regs (cadr inst)) " " t1 ")"))
                                (%pev-smt2-term regs 'r0))))
                 (loop (cdr xs) (%pev-set-reg regs (cadr inst) expr))))))))))

(define (rewrite-rule->smt2 rule-spec)
  (let* ((name (list-ref rule-spec 0))
         (arity (list-ref rule-spec 2))
         (lhs-prog (list-ref rule-spec 4))
         (rhs-prog (list-ref rule-spec 5))
         (decls (let loop ((rs (%pev-reg-names arity)) (acc ""))
                  (if (null? rs)
                      acc
                      (loop (cdr rs)
                            (string-append acc "(declare-const "
                                           (symbol->string (car rs))
                                           " (_ BitVec 64))\n")))))
         (lhs-t (%pev-prog->smt2-r0 lhs-prog arity))
         (rhs-t (%pev-prog->smt2-r0 rhs-prog arity)))
    (string-append "; Peephole Equivalence Query: " (symbol->string name) "\n"
                   "(set-logic QF_BV)\n"
                   decls
                   "(assert (not (= " lhs-t " " rhs-t ")))\n"
                   "(check-sat)\n")))
