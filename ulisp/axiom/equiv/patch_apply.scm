;;; =======================================================================
;;; ULisp Axiom Phase F6: Profiler-Driven Verified LIR Patch Application
;;; Conforms to DSN-33-46 §4, §6 & Issue #1043
;;; =======================================================================
;;; Provides:
;;;   - axiom-valid-patch-bundle-form? (CWE-20 S-expr schema validation)
;;;   - axiom-verify-and-seal-patch-bundle (5-stage verification &
;;;     *proof-seal-cap* + :equiv-verified sealing gate)
;;;   - axiom-apply-patch-list-checked / axiom-apply-verified-patches
;;;     (Pass 133+ fail-closed replacement requiring valid seal,
;;;      :equiv-verified attribute, and exact original IR structural match)
;;;   - axiom-extract-hot-lir-functions (Hot LIR function S-expr extractor)
;;;
;;; Self-hosting constraints:
;;;   - Zero local set!, 2-arg arithmetic only, no dotted variadics, no Gauche
;;; =======================================================================

(define *axiom-verified-patches* (cons '() '()))
(define *axiom-patch-prefilter-hook* (cons #f '()))

(define (axiom-reset-verified-patches!)
  (set-car! *axiom-verified-patches* '()))

(define (axiom-verified-patches-list)
  (car *axiom-verified-patches*))

(define (axiom-register-patch-prefilter! proc)
  (if (procedure? proc)
      (begin
        (set-car! *axiom-patch-prefilter-hook* proc)
        #t)
      (begin
        (set-car! *axiom-patch-prefilter-hook* #f)
        #f)))

;;; -----------------------------------------------------------------------
;;; 1. Patch Bundle Schema Validator (CWE-20)
;;; -----------------------------------------------------------------------

(define (%pa-field fields key)
  (let loop ((xs fields))
    (cond
      ((null? xs) #f)
      ((and (pair? (car xs)) (eq? (caar xs) key) (pair? (cdar xs)))
       (car xs))
      (else (loop (cdr xs))))))

(define (axiom-valid-patch-bundle-form? form)
  (if (not (and (list? form) (pair? form) (eq? (car form) 'verified-lir-patch)))
      #f
      (let* ((fields (cdr form))
             (fn-f (%pa-field fields 'fn))
             (obs-f (%pa-field fields 'obs-spec))
             (orig-f (%pa-field fields 'orig))
             (opt-f (%pa-field fields 'opt))
             (cert-f (%pa-field fields 'cert)))
        (and fn-f (symbol? (cadr fn-f))
             obs-f (or (symbol? (cadr obs-f)) (list? (cadr obs-f)))
             orig-f (list? (cadr orig-f))
             opt-f (list? (cadr opt-f))
             cert-f #t))))

;;; -----------------------------------------------------------------------
;;; 2. 5-Stage Verification & *proof-seal-cap* Sealing Gate
;;; -----------------------------------------------------------------------

(define (%pa-extract-precondition cert pre-f)
  (cond
    ((and pre-f (pair? (cdr pre-f))) (cadr pre-f))
    ((and (pair? cert) (eq? (car cert) 'equiv-proof))
     (let loop ((cs (cdr cert)))
       (cond
         ((null? cs) '())
         ((and (pair? (car cs)) (memq (caar cs) '(precondition :pre)) (pair? (cdar cs)))
          (cadar cs))
         (else (loop (cdr cs))))))
    (else '())))

(define (%pa-register-sealed-patch! entry)
  (let* ((fn (car entry))
         (cur (car *axiom-verified-patches*))
         (filtered (let loop ((xs cur) (acc '()))
                     (if (null? xs)
                         (reverse acc)
                         (if (eq? (caar xs) fn)
                             (loop (cdr xs) acc)
                             (loop (cdr xs) (cons (car xs) acc)))))))
    (set-car! *axiom-verified-patches* (cons entry filtered))))

(define (axiom-verify-and-seal-patch-bundle bundle)
  (if (not (axiom-valid-patch-bundle-form? bundle))
      (list 'rejected 'malformed-patch-bundle bundle)
      (let* ((fields (cdr bundle))
             (fn (cadr (%pa-field fields 'fn)))
             (obs-spec (cadr (%pa-field fields 'obs-spec)))
             (orig (cadr (%pa-field fields 'orig)))
             (opt (cadr (%pa-field fields 'opt)))
             (cert (cadr (%pa-field fields 'cert)))
             (pre-f (%pa-field fields 'precondition))
             (sec-f (%pa-field fields 'secret-regs))
             (facts-f (%pa-field fields 'unary-facts))
             (frame-f (%pa-field fields 'frame-bytes))
             (pre (%pa-extract-precondition cert pre-f))
             (secret-regs (if (and sec-f (list? (cadr sec-f))) (cadr sec-f) '()))
             (base-facts (if (and facts-f (list? (cadr facts-f))) (cadr facts-f) '()))
             (eff-facts (if (pair? secret-regs)
                            (cons (cons ':secret secret-regs) base-facts)
                            base-facts))
             (frame-bytes (if (and frame-f (integer? (cadr frame-f))) (cadr frame-f) #f)))
        ;; Stage 1: CWE-807 forged seal AST check before running solvers
        (if (or (axiom-forged-ast? orig) (axiom-forged-ast? opt))
            (list 'rejected 'forged-seal 'PROOF-CWE-807)
            ;; Stage 2: Optional NON-TCB Reference VM differential prefilter
            (let* ((pf-proc (car *axiom-patch-prefilter-hook*))
                   (pf-res (if (and (procedure? pf-proc) (not (pair? cert)))
                               (pf-proc orig opt pre obs-spec 1043 16)
                               (list 'prefilter-skipped))))
              (if (and (pair? pf-res) (eq? (car pf-res) 'prefilter-reject))
                  (list 'rejected 'prefilter-rejected pf-res)
                  ;; Stage 3: TCB Kernel verification (TotalEquiv + Security + BV-CDCL)
                  (let ((v-res (axiom-equiv-verify-total fn orig opt obs-spec frame-bytes cert eff-facts)))
                    (if (not (and (pair? v-res)
                                  (eq? (car v-res) 'proved)
                                  (pair? (cdr v-res))
                                  (axiom-seal-cap-valid? (cadr v-res))
                                  (>= (length v-res) 4)))
                        (if (and (pair? v-res) (eq? (car v-res) 'rejected))
                            v-res
                            (list 'rejected 'verification-failed v-res))
                        ;; Stage 4 & 5: Verify minted seal & :equiv-verified attr before registry
                        (let ((sealed (list-ref v-res 3)))
                          (if (and (proof-valid-seal? sealed)
                                   (proof-seal-has-attr? sealed ':equiv-verified))
                              (let ((entry (list fn orig opt sealed)))
                                (%pa-register-sealed-patch! entry)
                                (list 'sealed fn sealed))
                              (list 'rejected 'forged-seal 'PROOF-CWE-807)))))))))))

;;; -----------------------------------------------------------------------
;;; 3. Safe Pass 133+ Replacement & Hot Function Extraction
;;; -----------------------------------------------------------------------

(define (%pa-body-clause clauses)
  (let loop ((xs clauses))
    (cond
      ((null? xs) #f)
      ((and (pair? (car xs)) (eq? (caar xs) 'body)) (car xs))
      (else (loop (cdr xs))))))

(define (%pa-replace-body-clause clauses new-body)
  (let loop ((xs clauses) (acc '()))
    (if (null? xs)
        (reverse acc)
        (if (and (pair? (car xs)) (eq? (caar xs) 'body))
            (loop (cdr xs) (cons (cons 'body new-body) acc))
            (loop (cdr xs) (cons (car xs) acc))))))

(define (%pa-find-fn-body ir-program fn-name)
  (if (not (and (pair? ir-program) (eq? (car ir-program) '%lir-program)))
      #f
      (if (eq? fn-name '%main)
          (let ((m (assq '%lir-main (cdr ir-program))))
            (if m
                (let ((bc (%pa-body-clause (cdr m))))
                  (if bc (cdr bc) #f))
                #f))
          (let ((fns-clause (assq '%lir-functions (cdr ir-program))))
            (if (not fns-clause)
                #f
                (let loop ((fs (cdr fns-clause)))
                  (cond
                    ((null? fs) #f)
                    ((and (pair? (car fs))
                          (eq? (caar fs) '%lir-function)
                          (pair? (cdar fs))
                          (eq? (cadar fs) fn-name))
                     (let ((bc (%pa-body-clause (cddar fs))))
                       (if bc (cdr bc) #f)))
                    (else (loop (cdr fs))))))))))

(define (%pa-set-fn-body ir-program fn-name new-body)
  (cons '%lir-program
        (let cloop ((cs (cdr ir-program)) (acc '()))
          (if (null? cs)
              (reverse acc)
              (let ((c (car cs)))
                (cond
                  ((and (eq? fn-name '%main) (pair? c) (eq? (car c) '%lir-main))
                   (cloop (cdr cs)
                          (cons (cons '%lir-main (%pa-replace-body-clause (cdr c) new-body)) acc)))
                  ((and (not (eq? fn-name '%main)) (pair? c) (eq? (car c) '%lir-functions))
                   (let ((new-fns
                          (let floop ((fs (cdr c)) (facc '()))
                            (if (null? fs)
                                (reverse facc)
                                (let ((f (car fs)))
                                  (if (and (pair? f)
                                           (eq? (car f) '%lir-function)
                                           (pair? (cdr f))
                                           (eq? (cadr f) fn-name))
                                      (floop (cdr fs)
                                             (cons (cons '%lir-function
                                                         (cons fn-name (%pa-replace-body-clause (cddr f) new-body)))
                                                   facc))
                                      (floop (cdr fs) (cons f facc))))))))
                     (cloop (cdr cs) (cons (cons '%lir-functions new-fns) acc))))
                  (else (cloop (cdr cs) (cons c acc)))))))))

(define (axiom-apply-patch-list-checked ir-program patch-entries)
  (if (or (null? patch-entries)
          (not (and (pair? ir-program) (eq? (car ir-program) '%lir-program))))
      (list 'ok ir-program 0)
      (let loop ((ps patch-entries) (cur-ir ir-program) (cnt 0))
        (if (null? ps)
            (list 'ok cur-ir cnt)
            (let ((entry (car ps)))
              (if (not (and (list? entry) (= (length entry) 4)))
                  (list 'rejected 'malformed-patch-entry entry ir-program)
                  (let* ((fn (list-ref entry 0))
                         (orig (list-ref entry 1))
                         (opt (list-ref entry 2))
                         (sealed (list-ref entry 3)))
                    (cond
                      ;; Mandatory CWE-807 seal & :equiv-verified capability verification
                      ((not (and (proof-valid-seal? sealed)
                                 (proof-seal-has-attr? sealed ':equiv-verified)))
                       (list 'rejected 'forged-seal fn ir-program))
                      (else
                       (let ((cur-body (%pa-find-fn-body cur-ir fn)))
                         (cond
                           ((not cur-body)
                            (loop (cdr ps) cur-ir cnt))
                           ;; Mandatory CWE-345 exact original IR match check
                           ((not (equal? cur-body orig))
                            (list 'rejected 'orig-ir-mismatch fn ir-program))
                           (else
                            (let ((verified-opt (proof-seal-inner sealed)))
                              (if (not (equal? verified-opt opt))
                                  (list 'rejected 'forged-seal fn ir-program)
                                  (loop (cdr ps)
                                        (%pa-set-fn-body cur-ir fn verified-opt)
                                        (+ cnt 1))))))))))))))))

(define (axiom-apply-verified-patches ir-program)
  (let ((entries (car *axiom-verified-patches*)))
    (if (null? entries)
        ir-program
        (let ((res (axiom-apply-patch-list-checked ir-program entries)))
          (if (and (pair? res) (eq? (car res) 'ok))
              (cadr res)
              ir-program)))))

(define (axiom-extract-hot-lir-functions ir-program target-fn)
  (if (not (and (pair? ir-program) (eq? (car ir-program) '%lir-program)))
      '()
      (let* ((fns-clause (assq '%lir-functions (cdr ir-program)))
             (fns (if fns-clause (cdr fns-clause) '()))
             (fn-items
              (let loop ((fs fns) (acc '()))
                (if (null? fs)
                    (reverse acc)
                    (let ((f (car fs)))
                      (if (and (pair? f) (eq? (car f) '%lir-function) (pair? (cdr f)))
                          (let ((nm (cadr f))
                                (bc (%pa-body-clause (cddr f))))
                            (if (and bc (or (not target-fn) (eq? nm target-fn)))
                                (loop (cdr fs) (cons (list 'lir-hot-fn (list 'name nm) (list 'insts (cdr bc))) acc))
                                (loop (cdr fs) acc)))
                          (loop (cdr fs) acc)))))))
        (if (or (eq? target-fn '%main)
                (and (not target-fn) (null? fn-items)))
            (let ((m (assq '%lir-main (cdr ir-program))))
              (if m
                  (let ((bc (%pa-body-clause (cdr m))))
                    (if bc
                        (append fn-items (list (list 'lir-hot-fn (list 'name '%main) (list 'insts (cdr bc)))))
                        fn-items))
                  fn-items))
            fn-items))))
