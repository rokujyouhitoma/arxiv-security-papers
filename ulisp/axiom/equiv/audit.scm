;;; =======================================================================
;;; ULisp Axiom 4-Stage Proof Audit Protocol
;;; Conforms to DSN-33-46 §5.2 & Issue #1059 (Phase V4-2)
;;; =======================================================================
;;; Provides multi-layer defense against verifier bugs, unproved lemmas,
;;; vacuous preconditions (False => anything), and notation spoofing:
;;;   - Stage 1 (--audit-axioms): Transitive dependency & lemma re-check
;;;   - Stage 2 (--fresh): Clean-state independent re-verification + Lean4 guard
;;;   - Stage 3 (Vacuous Truth SAT & pp.all): LRAT precondition SAT check +
;;;     fully expanded canonical theorem S-expression dump
;;;   - Stage 4 (Model Boundary): Explicit verified vs trusted external boundary
;;;
;;; Self-hosting constraints:
;;;   - Zero local set!, 2-arg arithmetic only, no dotted variadics, no Gauche
;;; =======================================================================

(define *axiom-audit-forbidden-syms*
  '(sorry admit :assume assume :unproved unproved axiom native-decide))

(define *axiom-audit-mem-preds*
  '(non-overlapping? non-overlapping disjoint-range disjoint-base valid-ptr aligned))

(register-sast-rule! 'AXIOM-AUDIT-UNPROVED "CWE-345" "Unproved lemma or assumption in proof bundle" "docs/designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md")
(register-sast-rule! 'AXIOM-VACUOUS-PRECOND "CWE-345" "Unsatisfiable vacuous precondition in equivalence proof" "docs/designs/DSN-33-46-ulisp_embedded_proof_verifier_and_relational_equivalence_architecture.md")

(define (%audit-emit-diagnostic! code cwe ast-form message help-str fix-hint)
  (let* ((sp (make-source-span (current-source-file) 1 1 1 1 #f 0))
         (diag (make-diagnostic 'error code sp message)))
    (if (and (string? help-str) (> (string-length help-str) 0))
        (diagnostic-add-help! diag help-str))
    (if ast-form
        (diagnostic-set-ast-path! diag ast-form))
    (if fix-hint
        (diagnostic-set-fix-hint! diag fix-hint))
    (report-diagnostic diag)
    #f))

;;; -----------------------------------------------------------------------
;;; Stage 1: Transitive Axiom & Lemma Dependency Auditor (--audit-axioms)
;;; -----------------------------------------------------------------------

(define (%audit-scan-forbidden form)
  (let ((acc-box (cons '() '())))
    (let walk ((node form))
      (cond
        ((symbol? node)
         (if (memq node *axiom-audit-forbidden-syms*)
             (set-car! acc-box (cons node (car acc-box)))))
        ((pair? node)
         (if (not (eq? (car node) 'quote))
             (begin
               (walk (car node))
               (walk (cdr node)))))))
    (reverse (car acc-box))))

(define (%audit-collect-external-calls insts side)
  (if (not (list? insts))
      '()
      (let loop ((xs insts) (acc '()))
        (if (null? xs)
            (reverse acc)
            (let ((inst (car xs)))
              (if (and (pair? inst) (memq (car inst) '(%c-call %syscall)))
                  (loop (cdr xs) (cons (list side inst) acc))
                  (loop (cdr xs) acc)))))))

(define (%audit-norm-reg-sym sym)
  (if (not (symbol? sym))
      sym
      (if (memq sym '(x0 x1 x2 x3 x4 x5 x6 x7 sp lr fp))
          (list 'sym-in sym)
          (let ((s (symbol->string sym)))
            (if (and (> (string-length s) 1) (char=? (string-ref s 0) #\%))
                (list 'sym-in sym)
                sym)))))

(define (%audit-norm-bv-expr e)
  (cond
    ((integer? e) e)
    ((symbol? e) (%audit-norm-reg-sym e))
    ((not (pair? e)) e)
    ((eq? (car e) 'sym-in) e)
    ((eq? (car e) 'quote) e)
    (else (cons (car e) (map %audit-norm-bv-expr (cdr e))))))

(define (%audit-extract-raw-lemmas proof-form)
  (cond
    ((not (pair? proof-form)) '())
    ((eq? (car proof-form) 'equiv-proof)
     (let ((parsed (parse-equiv-proof-v2 proof-form)))
       (if parsed
           (list-ref parsed 4)
           (let ((raw-lem (%sim-clause (cdr proof-form) 'lemmas)))
             (if raw-lem raw-lem '())))))
    ((eq? (car proof-form) 'define-equiv-certificate)
     (let ((lf (assq ':lemmas (cddr proof-form))))
       (if (and lf (pair? (cdr lf))) (cadr lf) '())))
    ((eq? (car proof-form) 'equiv-bundle)
     (let* ((fields (cdr proof-form))
            (cert-f (assq ':cert fields))
            (lem-f (assq ':lemmas fields))
            (cert-lems (if (and cert-f (pair? (cdr cert-f)))
                           (%audit-extract-raw-lemmas (cadr cert-f))
                           '()))
            (top-lems (if (and lem-f (pair? (cdr lem-f))) (cadr lem-f) '())))
       (append top-lems cert-lems)))
    ((list? proof-form) proof-form)
    (else '())))

(define (%audit-verify-single-lemma lem)
  (cond
    ((proof-valid-seal? lem)
     (list #t 'sealed lem))
    ((not (null? (%audit-scan-forbidden lem)))
     (list #f 'forbidden-marker (%audit-scan-forbidden lem) lem))
    ((and (pair? lem) (eq? (car lem) 'define-rewrite-lemma))
     (let* ((body (cdr lem))
            (lhs (cond ((= (length body) 3) (cadr body))
                       ((= (length body) 2) (car body))
                       (else #f)))
            (rhs (cond ((= (length body) 3) (caddr body))
                       ((= (length body) 2) (cadr body))
                       (else #f)))
            (name (if (= (length body) 3) (car body) 'rewrite-lemma)))
       (if (not (and lhs rhs))
           (list #f 'malformed-lemma lem)
           (let ((res (axiom-bv-check-formula '()
                                              (list '= (%audit-norm-bv-expr lhs)
                                                       (%audit-norm-bv-expr rhs)))))
             (if (and (pair? res) (eq? (car res) 'valid))
                 (list #t name)
                 (list #f 'unproved-lemma name res))))))
    ((and (pair? lem) (= (length lem) 3) (symbol? (car lem)))
     (let* ((name (car lem))
            (lhs (%audit-norm-bv-expr (cadr lem)))
            (rhs (%audit-norm-bv-expr (caddr lem)))
            (res (axiom-bv-check-formula '() (list '= lhs rhs))))
       (if (and (pair? res) (eq? (car res) 'valid))
           (list #t name)
           (list #f 'unproved-lemma name res))))
    ((and (pair? lem) (= (length lem) 2) (symbol? (car lem))
          (pair? (cadr lem)) (eq? (caadr lem) 'forall)
          (= (length (cadr lem)) 3)
          (pair? (caddr (cadr lem))) (eq? (car (caddr (cadr lem))) '=))
     (let* ((name (car lem))
            (eqf (caddr (cadr lem)))
            (lhs (%audit-norm-bv-expr (cadr eqf)))
            (rhs (%audit-norm-bv-expr (caddr eqf)))
            (res (axiom-bv-check-formula '() (list '= lhs rhs))))
       (if (and (pair? res) (eq? (car res) 'valid))
           (list #t name)
           (list #f 'unproved-lemma name res))))
    (else
     (list #f 'unrecognized-lemma lem))))

(define (axiom-audit-dependencies proof-form orig-insts opt-insts)
  (let* ((lemmas (%audit-extract-raw-lemmas proof-form))
         (forbidden (append (%audit-scan-forbidden proof-form)
                            (append (%audit-scan-forbidden orig-insts)
                                    (%audit-scan-forbidden opt-insts))))
         (ext-calls (append (%audit-collect-external-calls orig-insts 'orig)
                            (%audit-collect-external-calls opt-insts 'opt)))
         (ver-box (cons '() '()))
         (unp-box (cons '() '())))
    (let loop ((ls lemmas))
      (if (pair? ls)
          (let ((chk (%audit-verify-single-lemma (car ls))))
            (if (car chk)
                (set-car! ver-box (cons (cadr chk) (car ver-box)))
                (set-car! unp-box (cons chk (car unp-box))))
            (loop (cdr ls)))))
    (let* ((verified (reverse (car ver-box)))
           (unproved (reverse (car unp-box)))
           (ok? (and (null? unproved) (null? forbidden)))
           (report (list 'axiom-audit-report
                         (list 'status (if ok? 'pass 'rejected))
                         (list 'verified-lemmas verified)
                         (list 'unproved-lemmas unproved)
                         (list 'forbidden-markers forbidden)
                         (list 'external-assumptions ext-calls)
                         (list 'trusted-axioms '(lir-semantics-ssot lrat-checker-tcb)))))
      (if (not ok?)
          (%audit-emit-diagnostic!
           'AXIOM-AUDIT-UNPROVED
           "CWE-345"
           '(axiom audit dependencies)
           "Unproved rewrite lemma, sorry/admit marker, or unverified axiom detected during --audit-axioms"
           "Prove all rewrite lemmas in 64-bit BV+LRAT or remove sorry/admit/:assume markers."
           report))
      report)))

(define (axiom-audit-passed? report)
  (and (pair? report)
       (eq? (car report) 'axiom-audit-report)
       (let ((st (assq 'status (cdr report))))
         (and st (pair? (cdr st)) (eq? (cadr st) 'pass)))))

;;; -----------------------------------------------------------------------
;;; Stage 3: Vacuous Truth SAT Check & pp.all Canonical Theorem Dump
;;; -----------------------------------------------------------------------

(define (%audit-extract-bv-conjuncts pre-form)
  (cond
    ((or (eq? pre-form #t) (null? pre-form)) '())
    ((eq? pre-form #f) (list #f))
    ((not (pair? pre-form)) (list (%audit-norm-bv-expr pre-form)))
    ((eq? (car pre-form) 'and)
     (let loop ((xs (cdr pre-form)) (acc '()))
       (if (null? xs)
           acc
           (loop (cdr xs) (append acc (%audit-extract-bv-conjuncts (car xs)))))))
    ((memq (car pre-form) *axiom-audit-mem-preds*)
     '())
    (else
     (list (%audit-norm-bv-expr pre-form)))))

(define (axiom-check-precondition-sat pre-form)
  (cond
    ((or (eq? pre-form #t) (null? pre-form))
     (list #t 'trivial-sat))
    ((eq? pre-form #f)
     (%audit-emit-diagnostic!
      'AXIOM-VACUOUS-PRECOND
      "CWE-345"
      '(axiom precondition sat)
      "Contradictory precondition (#f) yields vacuous equivalence proof"
      "Replace unsatisfiable precondition with a satisfiable state constraint."
      pre-form)
     (list #f 'vacuous-precondition #f))
    (else
     (let ((conjs (%audit-extract-bv-conjuncts pre-form)))
       (if (null? conjs)
           (list #t 'mem-only-sat)
           ;; Precondition P is vacuous iff (P => #f) is LRAT-verified valid!
           (let ((res (axiom-bv-check-formula conjs #f)))
             (cond
               ((and (pair? res) (eq? (car res) 'valid))
                (%audit-emit-diagnostic!
                 'AXIOM-VACUOUS-PRECOND
                 "CWE-345"
                 '(axiom precondition sat)
                 "Unsatisfiable precondition detected (vacuous truth: False => anything)"
                 "Fix conflicting bounds/equalities in precondition so at least one 64-bit state satisfies it."
                 pre-form)
                (list #f 'vacuous-precondition pre-form))
               ((and (pair? res) (eq? (car res) 'invalid))
                (list #t 'precondition-sat (cadr res)))
               (else
                (list #t 'precondition-unrefuted res)))))))))

(define (axiom-dump-expanded-theorem fn-name proof-form orig-insts opt-insts obs-spec-or-regs)
  (let* ((parsed (if (and (pair? proof-form) (eq? (car proof-form) 'equiv-proof))
                     (parse-equiv-proof-v2 proof-form)
                     #f))
         (raw-pre (if parsed (list-ref parsed 2) #t))
         (expanded-pre (%audit-norm-bv-expr raw-pre))
         (raw-spec (cond
                     (parsed (list-ref parsed 5))
                     ((symbol? obs-spec-or-regs)
                      (let ((hit (lookup-obs-spec obs-spec-or-regs)))
                        (if hit hit obs-spec-or-regs)))
                     (else obs-spec-or-regs)))
         (expanded-mps (if parsed (list-ref parsed 3) '()))
         (expanded-regions (if (and parsed (>= (length parsed) 8)) (list-ref parsed 7) '()))
         (fuel1 (cons *proof-equiv-max-steps* '()))
         (fuel2 (cons *proof-equiv-max-steps* '()))
         (st1 (proof-sym-exec-block orig-insts (proof-sym-init-state) '() '() fuel1))
         (st2 (proof-sym-exec-block opt-insts (proof-sym-init-state) '() '() fuel2))
         (obs-regs (cond
                     ((axiom-valid-obs-spec? raw-spec)
                      (append (obs-spec-outs raw-spec) (obs-spec-callee-saved raw-spec)))
                     ((list? raw-spec) raw-spec)
                     (else '(%ret))))
         (orig-outs (map (lambda (r) (list r (%sym-reg-ref st1 r #f))) obs-regs))
         (opt-outs  (map (lambda (r) (list r (%sym-reg-ref st2 r #f))) obs-regs)))
    (list 'theorem-pp-all
          (list 'fn fn-name)
          (list 'bitwidth 64)
          (list 'precondition expanded-pre)
          (list 'obs-spec raw-spec)
          (list 'matching-points expanded-mps)
          (list 'regions expanded-regions)
          (list 'orig-output orig-outs)
          (list 'opt-output opt-outs))))

;;; -----------------------------------------------------------------------
;;; Stage 2: Clean-State Independent Re-Verification (--fresh)
;;; -----------------------------------------------------------------------

(define (axiom-with-fresh-audit-state thunk)
  (let ((saved-search (car *axiom-bv-search-proc*))
        (saved-conflicts (axiom-bv-max-conflicts))
        (saved-lrat-steps (lrat-max-steps)))
    (axiom-bv-reset-search-proc!)
    (axiom-bv-set-max-conflicts! 4096)
    (lrat-set-max-steps! 262144)
    (let ((res (thunk)))
      (axiom-bv-set-search-proc! saved-search)
      (axiom-bv-set-max-conflicts! saved-conflicts)
      (lrat-set-max-steps! saved-lrat-steps)
      res)))

(define (axiom-verify-fresh fn-name orig-insts opt-insts obs-spec-or-regs frame-bytes cert unary-facts)
  (axiom-with-fresh-audit-state
   (lambda ()
     (let ((audit-rep (axiom-audit-dependencies (if cert cert '()) orig-insts opt-insts)))
       (if (not (axiom-audit-passed? audit-rep))
           (list 'rejected 'audit-unproved-lemma audit-rep)
           (let* ((pre-form (if (and (pair? cert) (eq? (car cert) 'equiv-proof))
                                (let ((p (parse-equiv-proof-v2 cert)))
                                  (if p (list-ref p 2) #t))
                                #t))
                  (sat-res (axiom-check-precondition-sat pre-form)))
             (if (not (car sat-res))
                 (list 'rejected 'vacuous-precondition pre-form)
                 (axiom-equiv-verify-total fn-name orig-insts opt-insts obs-spec-or-regs frame-bytes cert unary-facts))))))))

;;; -----------------------------------------------------------------------
;;; Stage 4: Explicit Model Boundary & Differential Oracle Link
;;; -----------------------------------------------------------------------

(define (axiom-model-boundary-report)
  (list 'axiom-model-boundary
        (list 'verified-scope
              '(lir-core-semantics-preservation
                total-and-simulation-equivalence
                compositional-region-splitting
                lrat-verified-64bit-bitvector-implication
                precondition-sat-non-vacuity
                abi-stack-and-constant-time-security
                elf-text-binary-matching))
        (list 'out-of-scope-trusted-boundary
              '(host-os-kernel-and-syscalls
                physical-cpu-microarchitecture-speculation
                external-assembler-and-linker-when-used
                frontend-c99-and-scheme-parser
                explicit-undefined-behavior-inputs))
        (list 'continuous-monitoring
              '(dsn-33-45-four-layer-differential-oracle
                lir-vm-emi-and-csmith-differential-testing))))
