;;; =======================================================================
;;; ULisp Axiom Minimal TCB Kernel: Equivalence Seal & Top-Level Entry
;;; Conforms to DSN-33-46 §1.1, §3.1, §5.1 & Issue #1038 (Phase F1)
;;; =======================================================================
;;; Provides:
;;;   - Exclusive SSOT ownership of unforgeable capability *proof-seal-cap*
;;;   - Forged-seal AST defense (CWE-807)
;;;   - Phase N1/N2 Meets hook boundary (axiom-meets-hook-register!)
;;;   - Minimal TCB verification entrypoints:
;;;       axiom-equiv-verify / axiom-equiv-verify-total / axiom-equiv-seal!
;;;
;;; TCB & Self-hosting constraints:
;;;   - ZERO references to CLI, stats, define/total DSL, Lean4 export, file I/O
;;;   - Zero local set!, 2-arg arithmetic only, no dotted variadics, no Gauche
;;; =======================================================================

;;; Unforgeable capability object: identity verified strictly via eq? pointer equality.
(define *proof-seal-cap* (make-vector 1 '%proof-seal-cap))

(define *axiom-meets-hooks* (cons '() '()))

(define (axiom-seal-cap-valid? cap)
  (eq? cap *proof-seal-cap*))

(define (proof-make-seal attrs expr)
  (list '%proof-seal *proof-seal-cap* attrs expr))

(define (proof-valid-seal? form)
  (and (pair? form)
       (eq? (car form) '%proof-seal)
       (pair? (cdr form))
       (eq? (cadr form) *proof-seal-cap*)
       (pair? (cddr form))
       (pair? (cdddr form))
       (null? (cdr (cdddr form)))))

(define (proof-seal-has-attr? form attr)
  (and (proof-valid-seal? form)
       (list? (caddr form))
       (memq attr (caddr form))
       #t))

(define (proof-seal-inner form)
  (if (and (pair? form) (pair? (cdr form)) (pair? (cddr form)) (pair? (cdddr form)))
      (cadddr form)
      form))

;;; -----------------------------------------------------------------------
;;; TCB Forged Seal / Attribute Boundary Scanner (CWE-807)
;;; -----------------------------------------------------------------------

(define *axiom-forged-attrs*
  '(:equiv-verified :total-equiv :terminating :bounds-checked terminating bounds-checked))

(define (axiom-forged-ast? form)
  (let walk ((node form))
    (if (not (pair? node))
        (and (symbol? node) (memq node *axiom-forged-attrs*) #t)
        (let ((head (car node)))
          (cond
            ((eq? head 'quote) #f)
            ((eq? head '%proof-seal)
             (if (proof-valid-seal? node)
                 (walk (proof-seal-inner node))
                 #t))
            (else
             (or (walk head) (walk (cdr node)))))))))

;;; -----------------------------------------------------------------------
;;; Phase N1/N2 Meets Hook Boundary
;;; -----------------------------------------------------------------------

(define (axiom-meets-hooks-clear!)
  (set-car! *axiom-meets-hooks* '()))

(define (axiom-meets-hook-register! name proc)
  (if (and (symbol? name) (procedure? proc))
      (let* ((filtered (let loop ((xs (car *axiom-meets-hooks*)) (acc '()))
                         (if (null? xs)
                             (reverse acc)
                             (if (eq? (caar xs) name)
                                 (loop (cdr xs) acc)
                                 (loop (cdr xs) (cons (car xs) acc)))))))
        (set-car! *axiom-meets-hooks* (cons (cons name proc) filtered))
        #t)
      #f))

(define (axiom-check-meets fn-name orig-insts opt-insts unary-facts)
  (let loop ((hs (car *axiom-meets-hooks*)))
    (if (null? hs)
        (list #t 'ok)
        (let* ((entry (car hs))
               (name (car entry))
               (proc (cdr entry))
               (res (proc fn-name orig-insts opt-insts unary-facts)))
          (if (or (eq? res #t) (and (pair? res) (eq? (car res) #t)))
              (loop (cdr hs))
              (list #f (list 'meets-failed name res)))))))

;;; -----------------------------------------------------------------------
;;; Sealed Object Minting (Only via Genuine *proof-seal-cap*)
;;; -----------------------------------------------------------------------

(define (axiom-equiv-seal! cap-token attrs expr)
  (if (not (axiom-seal-cap-valid? cap-token))
      (list 'rejected 'unverified-seal 'PROOF-CWE-807)
      (if (axiom-forged-ast? expr)
          (list 'rejected 'forged-seal 'PROOF-CWE-807)
          (proof-make-seal attrs expr))))

;;; -----------------------------------------------------------------------
;;; Pure TCB Verification Entrypoints (PartialEquiv & TotalEquiv)
;;; -----------------------------------------------------------------------

(define (%axiom-legacy-states-obseq? st1 st2 obs-regs norm-fn)
  (let rloop ((rs obs-regs))
    (if (null? rs)
        (let ((m1 (norm-fn (%sym-state-mem st1)))
              (m2 (norm-fn (%sym-state-mem st2))))
          (if (not (equal? m1 m2))
              (list #f (list 'mem-mismatch m1 m2))
              (let ((t1 (%obs-norm-trace-events (%sym-state-trace st1) '(%c-call %syscall) norm-fn))
                    (t2 (%obs-norm-trace-events (%sym-state-trace st2) '(%c-call %syscall) norm-fn)))
                (if (equal? t1 t2)
                    (list #t 'ok)
                    (list #f (list 'trace-mismatch t1 t2))))))
        (let* ((r (car rs))
               (v1 (norm-fn (%sym-reg-ref st1 r #f)))
               (v2 (norm-fn (%sym-reg-ref st2 r #f))))
          (if (equal? v1 v2)
              (rloop (cdr rs))
              (list #f (list 'reg-mismatch r v1 v2)))))))

(define (axiom-equiv-verify orig-insts opt-insts obs-spec-or-regs frame-bytes unary-facts)
  (cond
    ((or (axiom-forged-ast? opt-insts) (not (proof-scan-for-forged-seal! opt-insts)))
     (list 'rejected 'forged-seal 'PROOF-CWE-807))
    ((and (symbol? obs-spec-or-regs) (not (lookup-obs-spec obs-spec-or-regs)))
     (list 'rejected 'unknown-obs-spec obs-spec-or-regs))
    ((and (not (symbol? obs-spec-or-regs))
          (not (list? obs-spec-or-regs)))
     (list 'rejected 'invalid-obs-spec obs-spec-or-regs))
    ((and (list? obs-spec-or-regs)
          (pair? obs-spec-or-regs)
          (eq? (car obs-spec-or-regs) '%obs-spec)
          (not (axiom-valid-obs-spec? obs-spec-or-regs)))
     (list 'rejected 'invalid-obs-spec obs-spec-or-regs))
    (else
     (let* ((fuel-box (cons *proof-equiv-max-steps* '()))
            (init-st (proof-sym-init-state))
            (leaves1 (proof-sym-exec-cfg orig-insts init-st '() unary-facts fuel-box))
            (leaves2 (proof-sym-exec-cfg opt-insts init-st '() unary-facts fuel-box))
            (use-obs-spec? (or (symbol? obs-spec-or-regs)
                               (axiom-valid-obs-spec? obs-spec-or-regs)))
            (norm-fn (lambda (e) (equiv-norm-expr e '() unary-facts fuel-box))))
       (cond
         ((<= (car fuel-box) 0)
          (list 'rejected 'budget-exceeded '()))
         ((not (= (length leaves1) (length leaves2)))
          (list 'rejected 'path-mismatch (list 'path-count-mismatch (length leaves1) (length leaves2))))
         (else
          (let ploop ((l1 leaves1) (l2 leaves2))
            (if (null? l1)
                (let* ((sec-regs (axiom-extract-secret-regs unary-facts #f))
                       (sec-res (axiom-security-check opt-insts obs-spec-or-regs frame-bytes sec-regs unary-facts)))
                  (if (car sec-res)
                      (list 'proved *proof-seal-cap* 'PartialEquiv)
                      (list 'rejected 'security-violation (cadr sec-res))))
                (let* ((pc1 (caar l1)) (st1 (cadar l1))
                       (pc2 (caar l2)) (st2 (cadar l2)))
                  (if (not (equal? pc1 pc2))
                      (list 'rejected 'path-cond-mismatch (list 'path-cond-mismatch pc1 pc2))
                      (let ((eqr (if use-obs-spec?
                                     (obs-spec-check-states obs-spec-or-regs st1 st2 frame-bytes norm-fn
                                                            %sym-reg-ref %sym-state-mem %sym-state-trace)
                                     (%axiom-legacy-states-obseq? st1 st2 obs-spec-or-regs norm-fn))))
                        (if (car eqr)
                            (ploop (cdr l1) (cdr l2))
                            (let* ((detail (cadr eqr))
                                   (reason (if (and (pair? detail)
                                                    (memq (car detail) '(unknown-obs-spec invalid-obs-spec)))
                                               (car detail)
                                               'obs-mismatch)))
                              (list 'rejected reason detail))))))))))))))

(define (%axiom-insts-arity-safe? insts)
  (let chk ((xs insts))
    (if (null? xs)
        #t
        (let ((inst (car xs)))
          (if (pair? inst)
              (if (%sec-arity-safe? inst)
                  (chk (cdr xs))
                  #f)
              (chk (cdr xs)))))))

(define (axiom-equiv-verify-total fn-name orig-insts opt-insts obs-spec-or-regs frame-bytes cert unary-facts)
  (cond
    ((or (axiom-forged-ast? opt-insts) (not (proof-scan-for-forged-seal! opt-insts)))
     (list 'rejected 'forged-seal 'PROOF-CWE-807))
    ((not (%axiom-insts-arity-safe? opt-insts))
     (list 'rejected 'unsafe-lir-arity opt-insts))
    (else
     (let* ((sec-regs (axiom-extract-secret-regs unary-facts cert))
            (sec-res (axiom-security-check opt-insts obs-spec-or-regs frame-bytes sec-regs unary-facts)))
       (if (not (car sec-res))
           (list 'rejected 'security-violation (cadr sec-res))
           (let* ((has-loop? (or (%equiv-has-backedge? orig-insts)
                                 (%equiv-has-backedge? opt-insts)))
                  (trace-prefix-mode?
                   (and (pair? cert)
                        (eq? (car cert) 'equiv-proof)
                        (let ((p (parse-equiv-proof-v2 cert)))
                          (and p (eq? (list-ref p 8) 'trace-prefix)))))
                  (term-ok? (or (not has-loop?)
                                trace-prefix-mode?
                                (proof-fn-terminating-sealed? fn-name)
                                (and (pair? cert) (memq (car cert) '(define-equiv-certificate equiv-proof))))))
             (if (not term-ok?)
                 (list 'rejected 'unproved-termination fn-name)
                 (let ((meets-res (axiom-check-meets fn-name orig-insts opt-insts unary-facts)))
                   (if (not (car meets-res))
                       (list 'rejected 'meets-failed (cadr meets-res))
                       (let ((eq-res (cond
                                       (trace-prefix-mode?
                                        (axiom-verify-trace-prefix-simulation cert orig-insts opt-insts unary-facts))
                                       ((and (pair? cert) (eq? (car cert) 'equiv-proof))
                                        (axiom-verify-simulation cert orig-insts opt-insts unary-facts))
                                       ((and (pair? cert) (eq? (car cert) 'define-equiv-certificate))
                                        (proof-verify-equiv-certificate cert orig-insts opt-insts unary-facts))
                                       (else
                                        (axiom-equiv-verify orig-insts opt-insts obs-spec-or-regs frame-bytes unary-facts)))))
                         (if (and (pair? eq-res) (eq? (car eq-res) 'proved) (eq? (cadr eq-res) *proof-seal-cap*))
                             (let ((seal-attrs (cond
                                                 ((eq? (caddr eq-res) 'CompositionalRegionEquiv)
                                                  '(:total-equiv :compositional-regions :equiv-verified))
                                                 ((eq? (caddr eq-res) 'TracePrefixSimulation)
                                                  '(:trace-sim-verified :simulation-equiv :equiv-verified))
                                                 (else '(:total-equiv :equiv-verified)))))
                               (list 'proved *proof-seal-cap* (if trace-prefix-mode? 'TracePrefixSimulation 'TotalEquiv)
                                     (axiom-equiv-seal! *proof-seal-cap* seal-attrs opt-insts)))
                             eq-res)))))))))))


;;; -----------------------------------------------------------------------
;;; Strict equiv_of_meets Composition (Phase N2 / Issue #1045)
;;; Meets(c_L) /\ Meets(c_R) /\ PartialEquiv(c_L, c_R) /\ (P_L => P_R) => TotalEquiv
;;; -----------------------------------------------------------------------

(define (%axiom-reg-sym? s)
  (and (symbol? s)
       (or (memq s '(x0 x1 x2 x3 x4 x5 x6 x7 sp lr fp))
           (let ((str (symbol->string s)))
             (and (> (string-length str) 1)
                  (char=? (string-ref str 0) #\%))))))

(define (%axiom-norm-pre-formula f)
  (cond
    ((%axiom-reg-sym? f) (list 'sym-in f))
    ((not (pair? f)) f)
    ((eq? (car f) 'sym-in) f)
    (else (cons (car f) (map %axiom-norm-pre-formula (cdr f))))))

(define (%axiom-flatten-assumptions pre)
  (cond
    ((or (eq? pre #t) (null? pre)) '())
    ((and (pair? pre) (eq? (car pre) 'and))
     (let loop ((xs (cdr pre)) (acc '()))
       (if (null? xs)
           acc
           (loop (cdr xs) (append acc (%axiom-flatten-assumptions (car xs)))))))
    (else (list (%axiom-norm-pre-formula pre)))))

(define (%axiom-check-pre-implication pre-L pre-R)
  (cond
    ((or (eq? pre-R #t) (null? pre-R))
     (list 'valid 'trivial-pre-r))
    ((equal? pre-L pre-R)
     (list 'valid 'identical-pre))
    (else
     (let* ((assumps (%axiom-flatten-assumptions pre-L))
            (goal (%axiom-norm-pre-formula pre-R)))
       (axiom-bv-check-formula assumps goal)))))

(define (axiom-equiv-of-meets-verify fn-name orig-insts opt-insts contract-L contract-R obs-spec frame-bytes cert)
  (let ((ml (axiom-check-lir-meets fn-name orig-insts contract-L '())))
    (if (not (car ml))
        (list 'rejected 'meets-left-failed (cadr ml))
        (let ((mr (axiom-check-lir-meets fn-name opt-insts contract-R '())))
          (if (not (car mr))
              (list 'rejected 'meets-right-failed (cadr mr))
              (let ((pre-sat (axiom-check-precondition-sat (lir-contract-pre contract-L))))
                (if (not (car pre-sat))
                    (list 'rejected 'vacuous-precondition (lir-contract-pre contract-L))
                    (let ((imp (%axiom-check-pre-implication
                                (lir-contract-pre contract-L)
                                (lir-contract-pre contract-R))))
                      (if (not (and (pair? imp) (eq? (car imp) 'valid)))
                          (list 'rejected 'precondition-strengthened imp)
                          (let* ((cap-facts (append (axiom-contract->unary-facts contract-L)
                                                    (axiom-contract->unary-facts contract-R)))
                                 (eq-res (axiom-equiv-verify-total
                                          fn-name orig-insts opt-insts obs-spec frame-bytes cert cap-facts)))
                            (if (and (pair? eq-res)
                                     (eq? (car eq-res) 'proved)
                                     (axiom-seal-cap-valid? (cadr eq-res)))
                                (list 'proved
                                      *proof-seal-cap*
                                      'EquivOfMeets
                                      (axiom-equiv-seal! *proof-seal-cap*
                                                         '(:total-equiv :equiv-of-meets :equiv-verified)
                                                         opt-insts))
                                eq-res)))))))))))
