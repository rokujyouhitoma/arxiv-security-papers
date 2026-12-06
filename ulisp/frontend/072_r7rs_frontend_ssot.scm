;;; =======================================================================
;;; ULisp Shared R7RS Frontend SSOT with Explicit Environment Handle
;;; Issue #1025 (SSOT Phase 1)
;;; Conforms to DSN-33-43 Architecture Specification
;;; =======================================================================
;;; Provides a single, explicit-environment frontend entrypoint:
;;;   r7rs-frontend-compile-to-core-anf : (forms, fenv) -> Core ANF (L_anf)
;;; Parameterized by an explicit <frontend-env> record supporting:
;;;   - 'aot-static:          Isolated per-compilation macro/import table
;;;   - 'dynamic-incremental: Persistent session macro/import table (CNG/REPL/eval)
;;; Eliminates divergence between AOT (driver.scm) and CNG (compile_and_go.scm).
;;; =======================================================================

(define *frontend-default-macro-fuel* 2000)

(define (%fenv-str-contains? s sub)
  (let ((slen (string-length s))
        (sublen (string-length sub)))
    (if (= sublen 0)
        #t
        (let loop ((i 0))
          (if (> (+ i sublen) slen)
              #f
              (if (string=? (substring s i (+ i sublen)) sub)
                  #t
                  (loop (+ i 1))))))))

;; Record layout:
;; (%frontend-env mode macros-box imports-box r7rs-env-box fuel-limit)
(define (make-frontend-env mode)
  (let ((norm-mode (if (eq? mode 'dynamic-incremental)
                       'dynamic-incremental
                       'aot-static)))
    (list '%frontend-env
          norm-mode
          (cons '() '())
          (cons '() '())
          (cons #f '())
          *frontend-default-macro-fuel*)))

(define (frontend-env? obj)
  (and (pair? obj) (eq? (car obj) '%frontend-env)))

(define (frontend-env-mode fenv)
  (if (frontend-env? fenv) (list-ref fenv 1) 'aot-static))

(define (%frontend-env-macros-box fenv) (list-ref fenv 2))
(define (%frontend-env-imports-box fenv) (list-ref fenv 3))
(define (%frontend-env-r7rs-env-box fenv) (list-ref fenv 4))

(define (frontend-env-macros fenv)
  (if (frontend-env? fenv) (car (%frontend-env-macros-box fenv)) '()))

(define (frontend-env-set-macros! fenv tbl)
  (if (frontend-env? fenv)
      (set-car! (%frontend-env-macros-box fenv) tbl))
  tbl)

(define (frontend-env-imports fenv)
  (if (frontend-env? fenv) (car (%frontend-env-imports-box fenv)) '()))

(define (frontend-env-add-import! fenv iset)
  (if (frontend-env? fenv)
      (let* ((box (%frontend-env-imports-box fenv))
             (cur (car box)))
        (if (not (member iset cur))
            (set-car! box (cons iset cur)))
        (car box))
      '()))

(define (frontend-env-r7rs-env fenv)
  (if (frontend-env? fenv) (car (%frontend-env-r7rs-env-box fenv)) #f))

(define (frontend-env-set-r7rs-env! fenv renv)
  (if (frontend-env? fenv)
      (set-car! (%frontend-env-r7rs-env-box fenv) renv))
  renv)

(define (frontend-env-fuel-limit fenv)
  (if (frontend-env? fenv)
      (list-ref fenv 5)
      *frontend-default-macro-fuel*))

(define (frontend-env-seed-macros! fenv forms)
  (let* ((cur (frontend-env-macros fenv))
         (updated
          (let loop ((fs forms) (tbl cur))
            (if (null? fs)
                tbl
                (let ((f (car fs)))
                  (if (macro-def? f)
                      (let* ((desc (parse-syntax-rules-def f))
                             (name (macro-name desc)))
                        (loop (cdr fs) (cons (cons name desc) tbl)))
                      (loop (cdr fs) tbl)))))))
    (frontend-env-set-macros! fenv updated)
    updated))

(define (%frontend-unsafe-import-part? part)
  (cond
    ((symbol? part)
     (let ((s (symbol->string part)))
       (or (string=? s "..")
           (%fenv-str-contains? s "/")
           (%fenv-str-contains? s "\\"))))
    ((string? part)
     (or (%fenv-str-contains? part "..")
         (%fenv-str-contains? part "/")
         (%fenv-str-contains? part "\\")))
    (else #f)))

(define (frontend-validate-import-spec! spec)
  (cond
    ((not (pair? spec)) #t)
    ((memq (car spec) '(only except prefix rename))
     (if (pair? (cdr spec))
         (frontend-validate-import-spec! (cadr spec))
         #t))
    (else
     (let loop ((ps spec))
       (if (null? ps)
           #t
           (if (%frontend-unsafe-import-part? (car ps))
               (begin
                 (error "CWE-22: Unsafe path traversal token in R7RS import specification" spec)
                 #f)
               (loop (cdr ps))))))))

(define (frontend-validate-forms-imports! forms)
  (if (not (pair? forms))
      #t
      (let loop ((fs forms) (ok? #t))
        (if (or (null? fs) (not ok?))
            ok?
            (let* ((raw (car fs))
                   (f (cond
                        ((ast-has-span? raw) (ast-strip-span raw))
                        ((source-loc? raw) (source-loc-form raw))
                        (else raw)))
                   (imp-ok?
                    (if (and (pair? f) (eq? (car f) 'import))
                        (let iloop ((isets (cdr f)) (iok? #t))
                          (if (or (null? isets) (not iok?))
                              iok?
                              (iloop (cdr isets)
                                     (and iok? (frontend-validate-import-spec! (car isets))))))
                        #t))
                   (sub-ok?
                    (if (and imp-ok? (pair? f) (eq? (car f) 'begin))
                        (frontend-validate-forms-imports! (cdr f))
                        #t)))
              (loop (cdr fs) (and imp-ok? sub-ok?)))))))

(define (r7rs-frontend-compile-to-core-anf forms fenv)
  (let* ((env-handle (if (frontend-env? fenv) fenv (make-frontend-env 'aot-static)))
         (_imp-ok (frontend-validate-forms-imports! forms))
         (lib-desugared (desugar-libraries-and-imports forms))
         (dsl-expanded (expand-dsl-forms lib-desugared))
         (macro-res (expand-macros-in-forms-with-env dsl-expanded (frontend-env-macros env-handle)))
         (macro-forms (car macro-res))
         (next-macros (cdr macro-res))
         (_save-macros (if (eq? (frontend-env-mode env-handle) 'dynamic-incremental)
                           (frontend-env-set-macros! env-handle next-macros)
                           #f))
         (renv (frontend-env-r7rs-env env-handle))
         (renv-expanded (if (and renv (case-a-r7rs-env? renv))
                            (map (lambda (f) (case-a-r7rs-env-expand-macros f renv)) macro-forms)
                            macro-forms))
         (ast0 (rewrite-top-level renv-expanded))
         (ast1 (desugar-all ast0))
         (ast1b (scope-resolve-all ast1))
         (ast2 (cp0-optimize ast1b)))
    (anf-all ast2)))

(define (compile-forms-to-core-anf forms)
  (r7rs-frontend-compile-to-core-anf forms (make-frontend-env 'aot-static)))
