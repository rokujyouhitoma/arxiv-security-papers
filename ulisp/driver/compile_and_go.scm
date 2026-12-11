;;; =======================================================================
;;; ULisp Phase I5-1: In-Memory Compile-and-Go Scheme Interpreter / REPL
;;; Conforms to DSN-33-43 §8.1, §9.2 & Issue #1013
;;; Pure Scheme. Zero External Subprocesses. Zero Temporary Files.
;;; =======================================================================
;;; Pipeline (100% In-Memory):
;;;   Input S-expr
;;;     -> Pass 020 Macro Expansion (R7RS <environment>)
;;;     -> Frontend (rewrite-top-level -> desugar-all -> cp0 -> anf -> closure-convert -> generate-lir)
;;;     -> Pass 140 In-Memory x86-64 Codegen (with-emit-line-sink + emit-x86-64)
;;;     -> Pass 144a In-Memory Native Assembler (assemble-x86-lines -> machine-code bytevector)
;;;     -> W^X JIT Buffer Registration (install-jit-machine-code!)
;;;     -> Canonical <lir-vm> Execution (eval-lir-program-scheme-checked)
;;; =======================================================================

(define *cng-max-cache-entries* 1024)
(define *cng-max-native-cache-entries* 256)
(define *cng-max-code-bytes* 1048576)
(define *cng-max-slab-bytes* 33554432)
(define *cng-hard-max-cache-entries* 16384)
(define *cng-hard-max-native-cache-entries* 8192)
(define *cng-hard-max-code-bytes* 33554432)
(define *cng-hard-max-slab-bytes* 268435456)
(define *cng-max-cache-entries-box* (cons *cng-max-cache-entries* '()))
(define *cng-max-native-cache-entries-box* (cons *cng-max-native-cache-entries* '()))
(define *cng-max-code-bytes-box* (cons *cng-max-code-bytes* '()))
(define *cng-max-slab-bytes-box* (cons *cng-max-slab-bytes* '()))

(define (cng-max-cache-entries) (car *cng-max-cache-entries-box*))
(define (cng-max-native-cache-entries) (car *cng-max-native-cache-entries-box*))
(define (cng-max-code-bytes) (car *cng-max-code-bytes-box*))
(define (cng-max-slab-bytes) (car *cng-max-slab-bytes-box*))

(define (%cng-parse-bounded-env name hard-cap default-val)
  (let ((s (get-environment-variable name)))
    (if (not (and (string? s) (> (string-length s) 0)))
        default-val
        (let ((n (string->number s)))
          (if (and n (integer? n) (exact? n) (> n 0) (<= n hard-cap))
              n
              (error "ulisp-cng: invalid resource limit env var" (list name s hard-cap)))))))

(define (cng-apply-env-limits!)
  (let ((prof (get-environment-variable "ULISP_CNG_PROFILE")))
    (cond
      ((or (not (string? prof)) (string=? prof "") (string=? prof "default"))
       (set-car! *cng-max-cache-entries-box* *cng-max-cache-entries*)
       (set-car! *cng-max-native-cache-entries-box* *cng-max-native-cache-entries*)
       (set-car! *cng-max-code-bytes-box* *cng-max-code-bytes*)
       (set-car! *cng-max-slab-bytes-box* *cng-max-slab-bytes*))
      ((string=? prof "bootstrap")
       (set-car! *cng-max-cache-entries-box* 4096)
       (set-car! *cng-max-native-cache-entries-box* 4096)
       (set-car! *cng-max-code-bytes-box* 16777216)
       (set-car! *cng-max-slab-bytes-box* 134217728))
      (else
       (error "ulisp-cng: invalid ULISP_CNG_PROFILE (expected default|bootstrap)" prof))))
  (set-car! *cng-max-cache-entries-box*
            (%cng-parse-bounded-env "ULISP_CNG_MAX_CACHE_ENTRIES"
                                    *cng-hard-max-cache-entries*
                                    (car *cng-max-cache-entries-box*)))
  (set-car! *cng-max-native-cache-entries-box*
            (%cng-parse-bounded-env "ULISP_CNG_MAX_NATIVE_CACHE_ENTRIES"
                                    *cng-hard-max-native-cache-entries*
                                    (car *cng-max-native-cache-entries-box*)))
  (set-car! *cng-max-code-bytes-box*
            (%cng-parse-bounded-env "ULISP_CNG_MAX_CODE_BYTES"
                                    *cng-hard-max-code-bytes*
                                    (car *cng-max-code-bytes-box*)))
  (set-car! *cng-max-slab-bytes-box*
            (%cng-parse-bounded-env "ULISP_CNG_MAX_SLAB_BYTES"
                                    *cng-hard-max-slab-bytes*
                                    (car *cng-max-slab-bytes-box*)))
  #t)
(define *cng-scratch-heap-bytes* 4194304)
(define *cng-native-exec-enabled* (cons #f '()))
(define *cng-pc-counter* (cons 0 '()))
(define *cng-host-export-map* (cons #f '()))
(define *cng-host-heap-hooks* (cons #f '()))
(define *cng-ssot-fallback-hook* (cons #f '()))
(define *cng-ssot-session-sticky* (cons #f '()))

(define *cng-ssot-fallback-syms*
  '(define-syntax let-syntax letrec-syntax syntax-rules
    define-values define-record-type
    delay delay-force force case-lambda
    zero? / numerator denominator
    string-copy! utf8->string string->utf8 string-ref string-length
    raise raise-continuable with-exception-handler file-error? guard))

(define (%cng-quoted-requires-ssot? x)
  (cond
    ((or (vector? x) (flonum? x) (ratnum? x) (compnum? x)) #t)
    ((pair? x) (or (%cng-quoted-requires-ssot? (car x)) (%cng-quoted-requires-ssot? (cdr x))))
    (else #f)))

(define (%cng-requires-ssot-fallback? x)
  (cond
    ((or (vector? x) (flonum? x) (ratnum? x) (compnum? x)) #t)
    ((symbol? x) (if (memq x *cng-ssot-fallback-syms*) #t #f))
    ((pair? x)
     (cond
       ((eq? (car x) 'quote) (%cng-quoted-requires-ssot? (cdr x)))
       ((and (memq (car x) '(let let* letrec letrec*))
             (pair? (cdr x))
             (list? (cadr x))
             (let loop ((bs (cadr x)))
               (and (pair? bs)
                    (or (and (pair? (car bs))
                             (memq (caar bs) '(=> else)))
                        (loop (cdr bs))))))
        #t)
       (else
        (or (%cng-requires-ssot-fallback? (car x))
            (%cng-requires-ssot-fallback? (cdr x))))))
    (else #f)))

(define (cng-set-ssot-fallback-hook! fn)
  (set-car! *cng-ssot-fallback-hook* fn))

(define (%cng-invoke-ssot-fallback! session expr raw-env-alist)
  (let ((fn (car *cng-ssot-fallback-hook*)))
    (if (not (procedure? fn))
        (error "cng SSOT fallback hook is not registered" expr)
        (begin
          (set-car! *cng-ssot-fallback-hook* #f)
          (let ((res (guard (ex (else
                                 (set-car! *cng-ssot-fallback-hook* fn)
                                 (raise ex)))
                       (fn session expr raw-env-alist))))
            (set-car! *cng-ssot-fallback-hook* fn)
            res)))))

(define (cng-set-host-export-map! sym-map)
  (set-car! *cng-host-export-map* sym-map)
  (if sym-map
      (set-host-extern-symbol-pred!
       (if (procedure? sym-map)
           (lambda (sym)
             (and (symbol? sym)
                  (if (sym-map (mangle-gvar-label sym)) #t #f)))
           (lambda (sym)
             (and (symbol? sym)
                  (symbol-map-contains? sym-map (mangle-gvar-label sym))))))
      (set-host-extern-symbol-pred! #f)))

(define (cng-set-host-heap-hooks! hooks)
  (set-car! *cng-host-heap-hooks* hooks))

(define (%cng-next-pc!)
  (let ((n (car *cng-pc-counter*)))
    (set-car! *cng-pc-counter* (+ n 1))
    (string->symbol (string-append "cng_entry_" (number->string n)))))

;;; -----------------------------------------------------------------------
;;; 1. Session Management (Persistent R7RS <environment> & Code Cache)
;;; -----------------------------------------------------------------------

;; Session record (tagged list with boxed mutable cells for ULisp AOT safety):
;; (%cng-session r7rs-env cache-box hits-box misses-box bytes-box heap-box fenv)
(define (cng-make-session)
  (cng-apply-env-limits!)
  (set-car! *cng-ssot-session-sticky* #f)
  (let ((renv (case-a-make-r7rs-env '() #t 'cng-repl))
        (fenv (make-frontend-env 'dynamic-incremental)))
    (frontend-env-set-r7rs-env! fenv renv)
    (list '%cng-session
          renv
          (cons '() '())
          (cons 0 '())
          (cons 0 '())
          (cons 0 '())
          (cons #f '())
          fenv)))

(define (cng-session? obj)
  (and (pair? obj) (eq? (car obj) '%cng-session)))

(define (%cng-session-env s) (cadr s))
(define (%cng-session-cache-box s) (caddr s))
(define (%cng-session-hits-box s) (cadddr s))
(define (%cng-session-misses-box s) (car (cddddr s)))
(define (%cng-session-bytes-box s) (cadr (cddddr s)))
(define (%cng-session-heap-box s) (caddr (cddddr s)))
(define (%cng-session-fenv s)
  (let ((tail (cdddr (cddddr s))))
    (if (pair? tail) (car tail) #f)))

(define (cng-session-stats s)
  (list (cons 'cache-entries (length (car (%cng-session-cache-box s))))
        (cons 'cache-hits (car (%cng-session-hits-box s)))
        (cons 'cache-misses (car (%cng-session-misses-box s)))
        (cons 'total-code-bytes (car (%cng-session-bytes-box s)))))

(define (%cng-cache-lookup session key)
  (let loop ((xs (car (%cng-session-cache-box session))))
    (if (null? xs)
        #f
        (if (string=? (caar xs) key)
            (cdar xs)
            (loop (cdr xs))))))

(define (%cng-free-native-payload! payload)
  (if (and (pair? payload) (eq? (car payload) '%cng-native-compiled))
      (let ((slab-ptr (list-ref payload 1))
            (total-len (list-ref payload 2)))
        (if (and slab-ptr (> total-len 0))
            (sys-munmap slab-ptr total-len)))))

(define (cng-close-session! session)
  (if (cng-session? session)
      (begin
        (let ((cache-box (%cng-session-cache-box session)))
          (let loop ((xs (car cache-box)))
            (if (pair? xs)
                (begin
                  (%cng-free-native-payload! (cdar xs))
                  (loop (cdr xs)))))
          (set-car! cache-box '()))
        (let* ((heap-box (%cng-session-heap-box session))
               (hs (car heap-box)))
          (if (pair? hs)
              (let ((heap-base (car hs))
                    (heap-size (list-ref hs 3)))
                (if (and heap-base (> heap-size 0))
                    (sys-munmap heap-base heap-size))))
          (set-car! heap-box #f)))))

(define (%cng-trim-list-to-limit ls limit)
  (if (or (null? ls) (<= limit 0))
      (begin
        (let free-loop ((rest ls))
          (if (pair? rest)
              (begin
                (%cng-free-native-payload! (cdar rest))
                (free-loop (cdr rest)))))
        '())
      (cons (car ls) (%cng-trim-list-to-limit (cdr ls) (- limit 1)))))

(define (%cng-cache-insert! session key payload)
  (let* ((box (%cng-session-cache-box session))
         (cur (car box))
         (max-entries (if (and (pair? payload) (eq? (car payload) '%cng-native-compiled))
                          (cng-max-native-cache-entries)
                          (cng-max-cache-entries)))
         (trimmed (if (>= (length cur) max-entries)
                      (%cng-trim-list-to-limit cur (- max-entries 1))
                      cur)))
    (set-car! box (cons (cons key payload) trimmed))))

(define (%cng-make-stats result cache-hit? code-bytes wx-status lir-prog machine-code)
  (list (cons 'result result)
        (cons 'cache-hit? cache-hit?)
        (cons 'code-bytes code-bytes)
        (cons 'wx-status wx-status)
        (cons 'lir-prog lir-prog)
        (cons 'machine-code machine-code)))

;;; -----------------------------------------------------------------------
;;; 2. In-Memory Scheme -> LIR -> x86-64 Machine Code Bytevector Pipeline
;;; -----------------------------------------------------------------------

(define (%cng-compile-forms-to-asm-lines-with-fenv forms gc-mode fenv)
  (let* ((prev-sm (car *emit-structured-mode*))
         (prev-ext (allow-extern-symbols?))
         (prev-slab (cng-jit-slab-mode?))
         (prev-dp (car *pipeline-disabled-passes*))
         (fast-t1? (car *cng-tier1-fast-compile*))
         (use-host? (if (car *cng-host-export-map*) #t #f)))
    (set-car! *emit-structured-mode* #f)
    (if fast-t1?
        (set-car! *pipeline-disabled-passes* (cons 'x86-peephole prev-dp)))
    (if use-host?
        (begin
          (set-allow-extern-symbols! #t)
          (set-cng-jit-slab-mode! #t)))
    (guard (ex (else
                (set-allow-extern-symbols! prev-ext)
                (set-cng-jit-slab-mode! prev-slab)
                (set-car! *pipeline-disabled-passes* prev-dp)
                (set-car! *emit-structured-mode* prev-sm)
                (raise ex)))
      (let* ((ast3 (if fast-t1?
                       (anf-all (cp0-optimize (scope-resolve-all (desugar-all (rewrite-top-level forms)))))
                       (r7rs-frontend-compile-to-core-anf forms fenv)))
             (ast4 (closure-convert ast3))
             (scheme-lir (generate-lir ast4))
             (lines-box (vector '())))
        (with-emit-line-sink
          (lambda (line)
            (if (string? line)
                (vector-set! lines-box 0 (cons line (vector-ref lines-box 0)))))
          (lambda ()
            (emit-x86-64 scheme-lir gc-mode)))
        (set-allow-extern-symbols! prev-ext)
        (set-cng-jit-slab-mode! prev-slab)
        (set-car! *pipeline-disabled-passes* prev-dp)
        (set-car! *emit-structured-mode* prev-sm)
        (list scheme-lir (reverse (vector-ref lines-box 0)))))))

(define (%cng-compile-to-asm-lines-with-fenv wrapped-expr gc-mode fenv)
  (%cng-compile-forms-to-asm-lines-with-fenv (list wrapped-expr) gc-mode fenv))

(define (%cng-compile-to-asm-lines wrapped-expr gc-mode)
  (%cng-compile-to-asm-lines-with-fenv wrapped-expr gc-mode #f))

(define (%cng-compile-to-x86-bytevector-with-fenv wrapped-expr fenv)
  (let* ((res (%cng-compile-to-asm-lines-with-fenv wrapped-expr 'all fenv))
         (scheme-lir (car res))
         (asm-lines (cadr res))
         (assembled (assemble-x86-lines asm-lines))
         (text-bv (car assembled)))
    (list scheme-lir text-bv)))

(define (%cng-compile-to-x86-bytevector wrapped-expr)
  (%cng-compile-to-x86-bytevector-with-fenv wrapped-expr #f))

(define (%cng-copy-bv-to-raw! dst-ptr dst-off bv)
  (let ((n (bytevector-length bv)))
    (let loop ((i 0))
      (if (< i n)
          (begin
            (%raw-store-u8! dst-ptr (+ dst-off i) (bytevector-u8-ref bv i))
            (loop (+ i 1)))))))

(define (%cng-session-ensure-heap! session)
  (let* ((heap-box (%cng-session-heap-box session))
         (hs (car heap-box))
         (need-new?
          (or (not (pair? hs))
              (let ((cur-addr (%to-fixnum (cadr hs)))
                    (end-addr (%to-fixnum (caddr hs))))
                (< (- end-addr cur-addr) 65536)))))
    (if (not need-new?)
        hs
        (let* ((ptr (sys-mmap *cng-scratch-heap-bytes*))
               (addr (%to-fixnum ptr)))
          (if (<= addr 0)
              #f
              (let* ((end-ptr (%ptr-add ptr *cng-scratch-heap-bytes*))
                     (state (list ptr ptr end-ptr *cng-scratch-heap-bytes*)))
                (set-car! heap-box state)
                state))))))

(define (%cng-collect-syms-into x acc)
  (cond
    ((symbol? x) (if (memq x acc) acc (cons x acc)))
    ((pair? x) (%cng-collect-syms-into (cdr x) (%cng-collect-syms-into (car x) acc)))
    (else acc)))

(define (%cng-filter-env-alist expr env-alist)
  (if (null? env-alist)
      '()
      (let fix ((needed (let ((s0 (%cng-collect-syms-into expr '())))
                          (if (and (memq 'map s0) (not (memq 'reverse s0)))
                              (cons 'reverse s0)
                              s0))))
        (let loop ((bs env-alist) (next-needed needed) (changed? #f))
          (if (null? bs)
              (if changed?
                  (fix next-needed)
                  (let pick ((rs env-alist) (out '()))
                    (if (null? rs)
                        (reverse out)
                        (let ((b (car rs)))
                          (if (memq (car b) next-needed)
                              (pick (cdr rs) (cons b out))
                              (pick (cdr rs) out))))))
              (let* ((b (car bs))
                     (sym (car b))
                     (val (cdr b)))
                (if (and (memq sym next-needed)
                         (pair? val)
                         (eq? (car val) '%case-a-lambda))
                    (let ((expanded (%cng-collect-syms-into (caddr val) next-needed)))
                      (loop (cdr bs)
                            expanded
                            (or changed? (not (eq? expanded next-needed)))))
                    (loop (cdr bs) next-needed changed?))))))))

(define *cng-io-flush-syms*
  '(display write write-simple write-shared newline write-char write-u8
    write-string write-bytevector flush-output-port
    port-display port-write port-write-simple port-write-shared
    port-newline port-write-char port-write-u8 port-write-string
    port-write-bytevector port-write-bytevector-range port-flush-output
    sys-write sys-flush))

(define (%cng-expr-may-output? x)
  (cond
    ((symbol? x) (if (memq x *cng-io-flush-syms*) #t #f))
    ((pair? x) (or (%cng-expr-may-output? (car x)) (%cng-expr-may-output? (cdr x))))
    (else #f)))

(define (%cng-bytevector->list bv)
  (let ((n (bytevector-length bv)))
    (let loop ((i (- n 1)) (acc '()))
      (if (< i 0)
          acc
          (loop (- i 1) (cons (bytevector-u8-ref bv i) acc))))))

(define (%cng-normalize-literals x)
  (cond
    ((bytevector? x)
     (if (= (bytevector-length x) 0)
         '(make-bytevector 0 0)
         (cons 'bytevector (%cng-bytevector->list x))))
    ((pair? x)
     (cond
       ((and (eq? (car x) 'quote) (pair? (cdr x)) (null? (cddr x)))
        (if (bytevector? (cadr x))
            (%cng-normalize-literals (cadr x))
            x))
       ((eq? (car x) 'quasiquote)
        x)
       (else
        (let ((a (%cng-normalize-literals (car x)))
              (d (%cng-normalize-literals (cdr x))))
          (if (and (eq? a (car x)) (eq? d (cdr x)))
              x
              (cons a d))))))
    (else x)))

(define *cng-live-env-vals* (cons (make-vector 64 #f) '()))
(define *cng-live-env-count* (cons 0 '()))

(define (%cng-register-live-val! val)
  (let* ((vec (car *cng-live-env-vals*))
         (idx (car *cng-live-env-count*))
         (cap (vector-length vec)))
    (if (>= idx cap)
        (let* ((new-cap (* cap 2))
               (new-vec (make-vector new-cap #f)))
          (let copy ((i 0))
            (if (< i idx)
                (begin
                  (vector-set! new-vec i (vector-ref vec i))
                  (copy (+ i 1)))))
          (set-car! *cng-live-env-vals* new-vec)))
    (vector-set! (car *cng-live-env-vals*) idx val)
    (set-car! *cng-live-env-count* (+ idx 1))
    idx))

(define (%cng-env-ref idx)
  (vector-ref (car *cng-live-env-vals*) idx))

(define *cng-live-cell-cache* (cons '() '()))

(define (%cng-register-live-cell! cell)
  (let ((found (assq cell (car *cng-live-cell-cache*))))
    (if found
        (cdr found)
        (let ((idx (%cng-register-live-val! cell)))
          (set-car! *cng-live-cell-cache* (cons (cons cell idx) (car *cng-live-cell-cache*)))
          idx))))

(define (%cng-has-live-env-val? env-alist)
  (and (list? env-alist)
       (let loop ((bs env-alist))
         (and (pair? bs)
              (let ((val (cdar bs)))
                (or (and (not (and (pair? val) (eq? (car val) '%case-a-lambda)))
                         (not (case-a-literal-const? val)))
                    (loop (cdr bs))))))))

(define (%cng-r7rs-lookup-cell env sym)
  (if (not (case-a-r7rs-env? env))
      #f
      (let loop ((cur env))
        (if (not cur)
            #f
            (or (assq sym (case-a-r7rs-env-bindings cur))
                (loop (case-a-r7rs-env-parent cur)))))))

(define (%cng-formals->syms ps)
  (cond
    ((null? ps) '())
    ((symbol? ps) (list ps))
    ((pair? ps) (cons (car ps) (%cng-formals->syms (cdr ps))))
    (else '())))

(define (%cng-collect-free-sets x bound acc)
  (cond
    ((not (pair? x)) acc)
    ((eq? (car x) 'quote) acc)
    ((and (eq? (car x) 'set!) (pair? (cdr x)) (symbol? (cadr x)) (pair? (cddr x)))
     (let ((acc1 (if (memq (cadr x) bound)
                     acc
                     (if (memq (cadr x) acc) acc (cons (cadr x) acc)))))
       (%cng-collect-free-sets (caddr x) bound acc1)))
    ((and (eq? (car x) 'lambda) (pair? (cdr x)))
     (%cng-collect-free-sets (cddr x) (append (%cng-formals->syms (cadr x)) bound) acc))
    ((and (memq (car x) '(let let* letrec letrec*)) (pair? (cdr x)) (list? (cadr x)))
     (let* ((bs (cadr x))
            (bvars (let loop ((cur bs) (vs '()))
                     (if (null? cur) vs
                         (loop (cdr cur) (if (pair? (car cur)) (cons (caar cur) vs) vs)))))
            (b-in (if (eq? (car x) 'let) bound (append bvars bound)))
            (acc1 (let loop ((cur bs) (a acc))
                    (if (null? cur) a
                        (loop (cdr cur)
                              (if (and (pair? (car cur)) (pair? (cdar cur)))
                                  (%cng-collect-free-sets (cadar cur) b-in a)
                                  a))))))
       (%cng-collect-free-sets (cddr x) (append bvars bound) acc1)))
    (else
     (%cng-collect-free-sets (cdr x) bound (%cng-collect-free-sets (car x) bound acc)))))

(define (%cng-rewrite-cell-sets x cell-map bound)
  (cond
    ((symbol? x)
     (let ((ce (and (not (memq x bound)) (assq x cell-map))))
       (if ce (list 'cdr (cdr ce)) x)))
    ((not (pair? x)) x)
    ((eq? (car x) 'quote) x)
    ((and (eq? (car x) 'set!) (pair? (cdr x)) (symbol? (cadr x)) (pair? (cddr x)))
     (let* ((v (cadr x))
            (nrhs (%cng-rewrite-cell-sets (caddr x) cell-map bound))
            (ce (and (not (memq v bound)) (assq v cell-map))))
       (if ce
           (list 'set-cdr! (cdr ce) nrhs)
           (list 'set! v nrhs))))
    ((and (eq? (car x) 'lambda) (pair? (cdr x)))
     (let ((bound2 (append (%cng-formals->syms (cadr x)) bound)))
       (cons 'lambda (cons (cadr x)
                           (map (lambda (e) (%cng-rewrite-cell-sets e cell-map bound2)) (cddr x))))))
    ((and (memq (car x) '(let let* letrec letrec*)) (pair? (cdr x)) (list? (cadr x)))
     (let* ((bs (cadr x))
            (bvars (let loop ((cur bs) (vs '()))
                     (if (null? cur) vs
                         (loop (cdr cur) (if (pair? (car cur)) (cons (caar cur) vs) vs)))))
            (bound2 (append bvars bound))
            (b-in (if (eq? (car x) 'let) bound bound2))
            (nbs (map (lambda (b)
                        (if (and (pair? b) (pair? (cdr b)))
                            (list (car b) (%cng-rewrite-cell-sets (cadr b) cell-map b-in))
                            b))
                      bs)))
       (cons (car x) (cons nbs
                           (map (lambda (e) (%cng-rewrite-cell-sets e cell-map bound2)) (cddr x))))))
    (else
     (cons (%cng-rewrite-cell-sets (car x) cell-map bound)
           (%cng-rewrite-cell-sets (cdr x) cell-map bound)))))

(define (%cng-wrap-env-bindings expr env-alist . opt-r7rs-env)
  (if (or (not (list? env-alist)) (null? env-alist))
      expr
      (let* ((r7rs-env (if (pair? opt-r7rs-env) (car opt-r7rs-env) #f))
             (allow-live? (if (car *cng-host-export-map*) #t #f))
             (fn-names (let loop ((bs env-alist) (acc '()))
                         (if (null? bs) acc
                             (let ((b (car bs)))
                               (loop (cdr bs)
                                     (if (and (pair? (cdr b)) (eq? (cadr b) '%case-a-lambda))
                                         (cons (car b) acc)
                                         acc))))))
             (mut-syms (if (and allow-live? r7rs-env)
                           (let* ((s0 (%cng-collect-free-sets expr '() '()))
                                  (s1 (let loop ((bs env-alist) (acc s0))
                                        (if (null? bs) acc
                                            (let ((b (car bs)))
                                              (if (and (pair? (cdr b)) (eq? (cadr b) '%case-a-lambda))
                                                  (%cng-collect-free-sets
                                                   (caddr (cdr b))
                                                   (append (%cng-formals->syms (cadr (cdr b))) fn-names)
                                                   acc)
                                                  (loop (cdr bs) acc)))))))
                             s1)
                           '()))
             (cell-map (let loop ((bs env-alist) (cm '()))
                         (if (null? bs)
                             (reverse cm)
                             (let ((sym (caar bs)))
                               (if (and (memq sym mut-syms)
                                        (not (and (pair? (cdar bs)) (eq? (cadar bs) '%case-a-lambda))))
                                   (let ((cell (%cng-r7rs-lookup-cell r7rs-env sym)))
                                     (if cell
                                         (loop (cdr bs)
                                               (cons (cons sym (string->symbol
                                                                (string-append "__cng_cell_" (symbol->string sym))))
                                                     cm))
                                         (loop (cdr bs) cm)))
                                   (loop (cdr bs) cm))))))
             (rew-expr (if (null? cell-map) expr (%cng-rewrite-cell-sets expr cell-map fn-names))))
        (let loop ((bs env-alist) (const-bs '()) (fn-bs '()))
          (if (null? bs)
              (let* ((with-fns (if (null? fn-bs)
                                   rew-expr
                                   (list 'letrec (reverse fn-bs) rew-expr))))
                (if (null? const-bs)
                    with-fns
                    (list 'let (reverse const-bs) with-fns)))
              (let* ((b (car bs))
                     (sym (car b))
                     (val (cdr b))
                     (ce (assq sym cell-map)))
                (cond
                  (ce
                   (let* ((cell (%cng-r7rs-lookup-cell r7rs-env sym))
                          (idx (%cng-register-live-val! cell)))
                     (loop (cdr bs)
                           (cons (list (cdr ce) (list '%cng-env-ref idx)) const-bs)
                           fn-bs)))
                  ((and (pair? val) (eq? (car val) '%case-a-lambda))
                   (let* ((params (cadr val))
                          (raw-body (caddr val))
                          (b2 (append (%cng-formals->syms params) fn-names))
                          (body (if (null? cell-map) raw-body (%cng-rewrite-cell-sets raw-body cell-map b2))))
                     (loop (cdr bs)
                           const-bs
                           (cons (list sym (list 'lambda params body)) fn-bs))))
                  ((case-a-literal-const? val)
                   (loop (cdr bs)
                         (cons (list sym (if (null? val) (list 'quote '()) val)) const-bs)
                         fn-bs))
                  (allow-live?
                   (let ((idx (%cng-register-live-val! val)))
                     (loop (cdr bs)
                           (cons (list sym (list '%cng-env-ref idx)) const-bs)
                           fn-bs)))
                  (else
                   (loop (cdr bs) const-bs fn-bs)))))))))

(define (%cng-normalize-literals-list forms)
  (let loop ((fs forms) (rev-out '()))
    (if (null? fs)
        (reverse rev-out)
        (loop (cdr fs) (cons (%cng-normalize-literals (car fs)) rev-out)))))

(define (%cng-build-native-slab-from-forms forms gc-mode fenv suppress?)
  (let* ((slab-box (cons #f '()))
         (len-box (cons 0 '()))
         (prev-sup (car *compiler-suppress-diagnostics*)))
    (set-car! *compiler-suppress-diagnostics* suppress?)
    (let ((compile-out
           (guard (ex (else
                       (set-car! *compiler-suppress-diagnostics* prev-sup)
                       (if (and (car slab-box) (> (car len-box) 0))
                           (sys-munmap (car slab-box) (car len-box)))
                       (list '%cng-error
                             (make-case-a-error 'cng-compile-error
                                                "Compile-and-Go native compilation failed"
                                                ex))))
             (let* ((comp (%cng-compile-forms-to-asm-lines-with-fenv forms gc-mode fenv))
                    (asm-lines (cadr comp))
                    (alloc-cb
                     (lambda (rx-len rw-len total-len)
                       (if (or (<= rx-len 0) (> rx-len (cng-max-code-bytes))
                               (<= total-len 0) (> total-len (cng-max-slab-bytes)))
                           (list '%cng-error
                                 (make-case-a-error 'cng-code-limit
                                                    "CWE-400: Compile-and-Go slab size exceeds bound"
                                                    total-len))
                           (let* ((slab-ptr (sys-mmap-32bit total-len))
                                  (slab-addr (%to-fixnum slab-ptr)))
                             (if (<= slab-addr 0)
                                 (list '%cng-error
                                       (make-case-a-error 'cng-mmap-error
                                                          "sys-mmap-32bit failed for JIT slab"
                                                          slab-addr))
                                 (begin
                                   (set-car! slab-box slab-ptr)
                                   (set-car! len-box total-len)
                                   (list '%cng-slab slab-ptr slab-addr)))))))
                    (asm-res (assemble-x86-lines-at-base-with-externs
                              asm-lines alloc-cb (car *cng-host-export-map*))))
               (set-car! *compiler-suppress-diagnostics* prev-sup)
               (if (and (pair? asm-res)
                        (memq (car asm-res) '(%cng-error %asm-unresolved-symbol %asm-reloc-overflow)))
                   (begin
                     (if (and (car slab-box) (> (car len-box) 0))
                         (sys-munmap (car slab-box) (car len-box)))
                     (if (eq? (car asm-res) '%cng-error)
                         asm-res
                         (list '%cng-error
                               (make-case-a-error 'cng-reloc-error
                                                  (if (eq? (car asm-res) '%asm-unresolved-symbol)
                                                      "CWE-829: Unresolved external symbol in JIT slab"
                                                      "JIT slab 32-bit relocation overflow")
                                                  (cadr asm-res)))))
                   (let* ((slab-ptr (car slab-box))
                          (total-len (car len-box))
                          (text-bv (list-ref asm-res 0))
                          (rodata-bv (list-ref asm-res 1))
                          (data-bv (list-ref asm-res 2))
                          (entry-off (list-ref asm-res 4))
                          (rx-len (list-ref asm-res 5))
                          (heap-limit-off (list-ref asm-res 7))
                          (final-r12-off (list-ref asm-res 8))
                          (gstart-off (if (> (length asm-res) 10) (list-ref asm-res 10) #f))
                          (gstop-off (if (> (length asm-res) 11) (list-ref asm-res 11) #f)))
                     (%cng-copy-bv-to-raw! slab-ptr 0 text-bv)
                     (%cng-copy-bv-to-raw! slab-ptr (asm-align-16 (bytevector-length text-bv)) rodata-bv)
                     (%cng-copy-bv-to-raw! slab-ptr rx-len data-bv)
                     (let ((mret (sys-mprotect slab-ptr rx-len 5)))
                       (if (not (= mret 0))
                           (begin
                             (sys-munmap slab-ptr total-len)
                             (list '%cng-error
                                   (make-case-a-error 'cng-mprotect-error
                                                      "sys-mprotect(RX) failed for JIT slab"
                                                      mret)))
                           (list '%cng-native-compiled
                                 slab-ptr
                                 total-len
                                 entry-off
                                 text-bv
                                 heap-limit-off
                                 final-r12-off
                                 gstart-off
                                 gstop-off)))))))))
      (set-car! *compiler-suppress-diagnostics* prev-sup)
      compile-out)))

(define (%cng-host-gc-ready?)
  (let ((ext-fn (car *cng-host-export-map*)))
    (and (procedure? ext-fn)
         (ext-fn "ulisp_alloc_slow_trampoline")
         (ext-fn "ulisp_heap_limit")
         (ext-fn "ulisp_gc_write_barrier")
         (ext-fn "ulisp_grow_nursery_for_large_alloc")
         #t)))

(define (%cng-compile-native-slab-with-fenv raw-expr env-alist fenv . opt-rest)
  (let* ((r7rs-env (if (pair? opt-rest) (car opt-rest) #f))
         (gc-override (if (and (pair? opt-rest) (pair? (cdr opt-rest)))
                          (cadr opt-rest)
                          #f))
         (host-gc? (and (pair? (car *cng-host-heap-hooks*)) (%cng-host-gc-ready?)))
         (slab-gc-mode (cond
                         ((eq? gc-override 'all) (if (%cng-host-gc-ready?) 'all 'none))
                         ((eq? gc-override 'none) 'none)
                         (host-gc? 'all)
                         (else 'none)))
         (expr (%cng-normalize-literals raw-expr))
         (filtered-env (%cng-filter-env-alist expr env-alist))
         (wrapped (if (null? filtered-env)
                      expr
                      (%cng-wrap-env-bindings expr filtered-env r7rs-env)))
         (needs-flush? (or (pair? filtered-env) (%cng-expr-may-output? wrapped)))
         (flushed (if needs-flush?
                      (list 'let (list (list '__cng_r wrapped))
                            '(flush-output-port)
                            '__cng_r)
                      wrapped))
         (suppress? (if (procedure? (car *cng-ssot-fallback-hook*)) #t (car *compiler-suppress-diagnostics*))))
    (%cng-build-native-slab-from-forms (list flushed) slab-gc-mode fenv suppress?)))

(define (%cng-compile-native-slab expr env-alist)
  (%cng-compile-native-slab-with-fenv expr env-alist #f))

(define (%cng-exec-native-slab! session payload)
  (let* ((hooks (car *cng-host-heap-hooks*))
         (slab-ptr (list-ref payload 1))
         (entry-off (list-ref payload 3))
         (heap-limit-off (list-ref payload 5))
         (final-r12-off (list-ref payload 6))
         (ext-fn (car *cng-host-export-map*))
         (start-e (and (procedure? ext-fn) (ext-fn "ulisp_cng_globals_start")))
         (stop-e (and (procedure? ext-fn) (ext-fn "ulisp_cng_globals_stop")))
         (gstart-off (if (> (length payload) 7) (list-ref payload 7) #f))
         (gstop-off (if (> (length payload) 8) (list-ref payload 8) #f))
         (has-globals? (and start-e stop-e (integer? gstart-off) (integer? gstop-off)))
         (start-slot (if has-globals? (%ptr-add 0 (cdr start-e)) #f))
         (stop-slot (if has-globals? (%ptr-add 0 (cdr stop-e)) #f))
         (prev-start (if has-globals? (%raw-load start-slot 0) 0))
         (prev-stop (if has-globals? (%raw-load stop-slot 0) 0)))
    (if has-globals?
        (begin
          (%raw-store! start-slot 0 (%ptr-add slab-ptr gstart-off))
          (%raw-store! stop-slot 0 (%ptr-add slab-ptr gstop-off))))
    (let ((res
           (guard (ex (else
                       (if has-globals?
                           (begin
                             (%raw-store! start-slot 0 prev-start)
                             (%raw-store! stop-slot 0 prev-stop)))
                       (raise ex)))
             (if (pair? hooks)
                 (let* ((get-heap-fn (car hooks))
                        (set-heap-fn (cadr hooks))
                        (get-limit-fn (caddr hooks))
                        (heap-cur (get-heap-fn))
                        (heap-end (get-limit-fn)))
                   (if (integer? heap-limit-off)
                       (%raw-store! (%ptr-add slab-ptr heap-limit-off) 0 heap-end))
                   (let ((val (%jit-call-raw1 (%ptr-add slab-ptr entry-off) heap-cur)))
                     (if (integer? final-r12-off)
                         (let* ((new-r12 (%raw-load slab-ptr final-r12-off))
                                (new-addr (%to-fixnum new-r12))
                                (rem (bitwise-and new-addr 7))
                                (aligned-r12 (if (= rem 0)
                                                 new-r12
                                                 (%ptr-add new-r12 (- 8 rem)))))
                           (if (not (= new-addr 0))
                               (set-heap-fn aligned-r12))))
                     val))
                 (let ((hs (%cng-session-ensure-heap! session)))
                   (if (not hs)
                       (make-case-a-error 'cng-heap-mmap-error
                                          "Failed to allocate Compile-and-Go scratch heap"
                                          #f)
                       (let ((heap-cur (list-ref hs 1))
                             (heap-end (list-ref hs 2)))
                         (if (integer? heap-limit-off)
                             (%raw-store! (%ptr-add slab-ptr heap-limit-off) 0 heap-end))
                         (let ((val (%jit-call-raw1 (%ptr-add slab-ptr entry-off) heap-cur)))
                           (if (integer? final-r12-off)
                               (let* ((new-r12 (%raw-load slab-ptr final-r12-off))
                                      (new-addr (%to-fixnum new-r12))
                                      (cur-addr (%to-fixnum heap-cur))
                                      (end-addr (%to-fixnum heap-end))
                                      (rem (bitwise-and new-addr 7))
                                      (aligned-r12 (if (= rem 0)
                                                       new-r12
                                                       (%ptr-add new-r12 (- 8 rem)))))
                                 (if (and (>= new-addr cur-addr) (<= (+ new-addr 8) end-addr))
                                     (set-car! (cdr hs) aligned-r12))))
                           val))))))))
      (if has-globals?
          (begin
            (%raw-store! start-slot 0 prev-start)
            (%raw-store! stop-slot 0 prev-stop)))
      res)))

(define (%cng-compile-expr-in-memory-with-fenv expr env-alist pc fenv)
  (let* ((wrapped (if (null? env-alist)
                      expr
                      (case-a-wrap-env-bindings expr env-alist)))
         (x86-res (%cng-compile-to-x86-bytevector-with-fenv wrapped fenv))
         (scheme-lir (car x86-res))
         (text-bv (cadr x86-res))
         (jit-buf (install-jit-machine-code! pc scheme-lir text-bv))
         (scoped-prog (scope-resolve-all (desugar-all (rewrite-top-level (list wrapped)))))
         (scoped-expr (if (and (pair? scoped-prog)
                               (eq? (car scoped-prog) '%program)
                               (pair? (cdr scoped-prog))
                               (pair? (cddr scoped-prog)))
                          (caddr scoped-prog)
                          scoped-prog))
         (residual (stage-poly-lower scoped-expr '())))
    (if (stage-csp-error? residual)
        (list '%cng-error
              (make-case-a-error (stage-csp-error-reason residual)
                                 "Compile-and-Go CSP error"
                                 residual))
        (let ((vm-lir (case-a-lower-residual-to-lir-program residual)))
          (list '%cng-compiled vm-lir text-bv jit-buf pc)))))

(define (%cng-compile-expr-in-memory expr env-alist pc)
  (%cng-compile-expr-in-memory-with-fenv expr env-alist pc #f))

;;; -----------------------------------------------------------------------
;;; 3. Instant Execution Engine & REPL Session Entrypoints
;;; -----------------------------------------------------------------------

(define (%cng-begin-has-top-def? forms)
  (and (pair? forms)
       (let ((f (car forms)))
         (or (and (pair? f)
                  (or (memq (car f) '(define define-syntax define-values define-record-type))
                      (and (eq? (car f) 'begin)
                           (%cng-begin-has-top-def? (cdr f)))))
             (%cng-begin-has-top-def? (cdr forms))))))

(define (cng-eval-with-stats session expr . opt-opts)
  (if (not (cng-session? session))
      (error "cng-eval-with-stats: invalid session" session))
  (let* ((opts (if (pair? opt-opts) (car opt-opts) '()))
         (vm-fuel (case-a-opt-ref opts 'vm-fuel *lir-vm-default-fuel*))
         (r7rs-env (%cng-session-env session))
         (mut-check (case-a-r7rs-env-validate-mutability! expr '() r7rs-env)))
    (if (case-a-error? mut-check)
        (list (cons 'result mut-check)
              (cons 'cache-hit? #f)
              (cons 'code-bytes 0)
              (cons 'wx-status 'none)
              (cons 'lir-prog #f)
              (cons 'machine-code #f))
        (if (and (pair? expr) (eq? (car expr) 'import))
            (let ((fenv (%cng-session-fenv session)))
              (frontend-validate-forms-imports! (list expr))
              (if fenv
                  (let iloop ((isets (cdr expr)))
                    (if (pair? isets)
                        (begin
                          (frontend-env-add-import! fenv (car isets))
                          (iloop (cdr isets))))))
              (%cng-make-stats #t #f 0 'none #f #f))
        (if (and (car *cng-native-exec-enabled*)
                 (procedure? (car *cng-ssot-fallback-hook*))
                 (or (car *cng-ssot-session-sticky*)
                     (%cng-requires-ssot-fallback? expr)))
            (begin
              (if (and (pair? expr)
                       (memq (car expr) '(define define-syntax set! define-values define-record-type)))
                  (set-car! *cng-ssot-session-sticky* #t))
              (%cng-make-stats (%cng-invoke-ssot-fallback! session expr (case-a-r7rs-env->alist r7rs-env))
                               #f 0 'ssot-fallback #f #f))
        (if (and (pair? expr)
                 (if (car *cng-native-exec-enabled*)
                     (memq (car expr) '(define define-syntax set! define-values define-record-type))
                     (memq (car expr) '(define define-syntax set!))))
            (let ((fenv (%cng-session-fenv session)))
              (if (car *cng-native-exec-enabled*)
                  (let ((head (car expr)))
                    (cond
                      ((memq head '(define-values define-record-type))
                       (if (procedure? (car *cng-ssot-fallback-hook*))
                           (let ((fb-val (%cng-invoke-ssot-fallback! session expr (case-a-r7rs-env->alist r7rs-env))))
                             (%cng-make-stats fb-val #f 0 'ssot-fallback #f #f))
                           (let* ((expanded-defs
                                   (if (eq? head 'define-record-type)
                                       (expand-define-record-type expr)
                                       (expand-define-values expr)))
                                  (eval-res (cng-eval-program! session expanded-defs opts)))
                             (%cng-make-stats eval-res #f 0 'none #f #f))))
                      ((eq? head 'define-syntax)
                       (let ((syn-res
                              (guard (ex (else (list '%cng-syn-err ex)))
                                (if fenv (frontend-env-seed-macros! fenv (list expr)))
                                (case-a-r7rs-env-define-macro! r7rs-env (cadr expr) (caddr expr))
                                (cadr expr))))
                         (if (and (pair? syn-res) (eq? (car syn-res) '%cng-syn-err))
                             (if (procedure? (car *cng-ssot-fallback-hook*))
                                 (%cng-make-stats (%cng-invoke-ssot-fallback! session expr (case-a-r7rs-env->alist r7rs-env))
                                                  #f 0 'ssot-fallback #f #f)
                                 (error "define-syntax failed" (cadr syn-res)))
                             (%cng-make-stats syn-res #f 0 'none #f #f))))
                      ((eq? head 'define)
                       (let ((target (cadr expr)))
                         (cond
                           ((pair? target)
                            (let* ((fn-name (car target))
                                   (params (cdr target))
                                   (raw-forms (cddr expr))
                                   (body-forms (let strip ((fs raw-forms))
                                                 (if (and (pair? fs) (pair? (car fs)) (eq? (caar fs) 'declare))
                                                     (strip (cdr fs))
                                                     fs)))
                                   (body (cond
                                           ((null? body-forms) #f)
                                           ((null? (cdr body-forms)) (car body-forms))
                                           (else (cons 'begin body-forms)))))
                              (case-a-r7rs-env-define! r7rs-env fn-name (list '%case-a-lambda params body))
                              (%cng-make-stats fn-name #f 0 'none #f #f)))
                           ((and (symbol? target)
                                 (pair? (cddr expr))
                                 (null? (cdddr expr))
                                 (pair? (caddr expr))
                                 (eq? (car (caddr expr)) 'lambda)
                                 (pair? (cdr (caddr expr)))
                                 (pair? (cddr (caddr expr))))
                            (let* ((lam (caddr expr))
                                   (params (cadr lam))
                                   (raw-forms (cddr lam))
                                   (body-forms (let strip ((fs raw-forms))
                                                 (if (and (pair? fs) (pair? (car fs)) (eq? (caar fs) 'declare))
                                                     (strip (cdr fs))
                                                     fs)))
                                   (body (cond
                                           ((null? body-forms) #f)
                                           ((null? (cdr body-forms)) (car body-forms))
                                           (else (cons 'begin body-forms)))))
                              (case-a-r7rs-env-define! r7rs-env target (list '%case-a-lambda params body))
                              (%cng-make-stats target #f 0 'none #f #f)))
                           ((and (symbol? target) (pair? (cddr expr)) (null? (cdddr expr)))
                            (let ((rhs-val (cng-eval! session (caddr expr) opts)))
                              (if (case-a-error? rhs-val)
                                  (%cng-make-stats rhs-val #f 0 'none #f #f)
                                  (begin
                                    (case-a-r7rs-env-define! r7rs-env target rhs-val)
                                    (%cng-make-stats target #f 0 'none #f #f)))))
                           (else
                            (if (procedure? (car *cng-ssot-fallback-hook*))
                                (%cng-make-stats (%cng-invoke-ssot-fallback! session expr (case-a-r7rs-env->alist r7rs-env))
                                                 #f 0 'ssot-fallback #f #f)
                                (%cng-make-stats
                                 (make-case-a-error 'cng-invalid-define "Malformed top-level define" expr)
                                 #f 0 'none #f #f))))))
                      (else ;; set!
                       (let ((rhs-val (cng-eval! session (caddr expr) opts)))
                         (if (case-a-error? rhs-val)
                             (%cng-make-stats rhs-val #f 0 'none #f #f)
                             (%cng-make-stats (case-a-r7rs-env-set! r7rs-env (cadr expr) rhs-val)
                                              #f 0 'none #f #f))))))
                  (let* ((_seed-syn (if (eq? (car expr) 'define-syntax)
                                        (if fenv (frontend-env-seed-macros! fenv (list expr)) #f)
                                        #f))
                         (top-res (case-a-handle-mutable-top-form
                                   expr r7rs-env 'tier3-vm *ctfe-default-step-limit* *ctfe-default-depth-limit*)))
                    (%cng-make-stats top-res #f 0 'none #f #f))))
            (let* ((fenv (%cng-session-fenv session))
                   (expanded (guard (ex (else (list '%cng-macro-error ex)))
                               (case-a-r7rs-env-expand-macros expr r7rs-env))))
              (if (and (pair? expanded) (eq? (car expanded) '%cng-macro-error))
                  (if (and (car *cng-native-exec-enabled*)
                           (procedure? (car *cng-ssot-fallback-hook*)))
                      (%cng-make-stats (%cng-invoke-ssot-fallback! session expr (case-a-r7rs-env->alist r7rs-env))
                                       #f 0 'ssot-fallback #f #f)
                      (error "Macro expansion failed" (cadr expanded)))
                  (if (and (car *cng-native-exec-enabled*)
                           (pair? expanded)
                           (memq (car expanded) '(define define-syntax define-values define-record-type)))
                      (cng-eval-with-stats session expanded opts)
                  (if (and (car *cng-native-exec-enabled*)
                           (pair? expanded)
                           (eq? (car expanded) 'begin)
                           (pair? (cdr expanded))
                           (%cng-begin-has-top-def? (cdr expanded)))
                      (%cng-make-stats (cng-eval-program! session (cdr expanded) opts)
                                       #f 0 'none #f #f)
                  (let* ((norm-expanded (%cng-normalize-literals expanded))
                         (raw-env-alist (case-a-r7rs-env->alist r7rs-env))
                         (env-alist (if (car *cng-native-exec-enabled*)
                                        (%cng-filter-env-alist norm-expanded raw-env-alist)
                                        raw-env-alist))
                         (has-live? (and (car *cng-native-exec-enabled*)
                                         (or (%cng-has-live-env-val? env-alist)
                                             (pair? (%cng-collect-free-sets norm-expanded '() '())))))
                         (cache-key (if has-live? #f (sbi-canonical-expr->string (list norm-expanded env-alist))))
                         (cached (if cache-key (%cng-cache-lookup session cache-key) #f)))
                    (if (car *cng-native-exec-enabled*)
                        (if (and cached (eq? (car cached) '%cng-native-compiled))
                            (let* ((text-bv (list-ref cached 4))
                                   (val (%cng-exec-native-slab! session cached)))
                              (set-car! (%cng-session-hits-box session)
                                        (+ (car (%cng-session-hits-box session)) 1))
                              (%cng-make-stats val #t (bytevector-length text-bv) *JIT-BUFFER-STATUS-EXECUTABLE* #f text-bv))
                            (let ((compiled (%cng-compile-native-slab-with-fenv norm-expanded env-alist fenv r7rs-env)))
                              (if (eq? (car compiled) '%cng-error)
                                  (let ((err (cadr compiled)))
                                    (if (and (procedure? (car *cng-ssot-fallback-hook*))
                                             (not (memq (case-a-error-code err)
                                                        '(cng-code-limit cng-mmap-error cng-mprotect-error))))
                                        (%cng-make-stats (%cng-invoke-ssot-fallback! session expr raw-env-alist)
                                                         #f 0 'ssot-fallback #f #f)
                                        (%cng-make-stats err #f 0 'none #f #f)))
                                  (let* ((text-bv (list-ref compiled 4))
                                         (code-len (bytevector-length text-bv))
                                         (val (%cng-exec-native-slab! session compiled)))
                                    (set-car! (%cng-session-misses-box session)
                                              (+ (car (%cng-session-misses-box session)) 1))
                                    (set-car! (%cng-session-bytes-box session)
                                              (+ (car (%cng-session-bytes-box session)) code-len))
                                    (if (and cache-key (not (procedure? val)) (not (pair? val)) (not (vector? val)))
                                        (%cng-cache-insert! session cache-key compiled))
                                    (%cng-make-stats val #f code-len *JIT-BUFFER-STATUS-EXECUTABLE* #f text-bv)))))
                        (if cached
                            (let* ((vm-lir (cadr cached))
                                   (text-bv (caddr cached))
                                   (jit-buf (cadddr cached))
                                   (val (case-a-eval-tier3-vm-from-lir vm-lir vm-fuel)))
                              (set-car! (%cng-session-hits-box session)
                                        (+ (car (%cng-session-hits-box session)) 1))
                              (%cng-make-stats val #t (bytevector-length text-bv) (jit-buffer-status jit-buf) vm-lir text-bv))
                            (let* ((pc (%cng-next-pc!))
                                   (compiled (%cng-compile-expr-in-memory-with-fenv norm-expanded env-alist pc fenv)))
                              (if (eq? (car compiled) '%cng-error)
                                  (%cng-make-stats (cadr compiled) #f 0 'none #f #f)
                                  (let* ((vm-lir (cadr compiled))
                                         (text-bv (caddr compiled))
                                         (jit-buf (cadddr compiled))
                                         (code-len (bytevector-length text-bv))
                                         (val (case-a-eval-tier3-vm-from-lir vm-lir vm-fuel)))
                                    (set-car! (%cng-session-misses-box session)
                                              (+ (car (%cng-session-misses-box session)) 1))
                                    (set-car! (%cng-session-bytes-box session)
                                              (+ (car (%cng-session-bytes-box session)) code-len))
                                    (%cng-cache-insert! session cache-key compiled)
                                    (%cng-make-stats val #f code-len (jit-buffer-status jit-buf) vm-lir text-bv)))))))))))))))))

(define (cng-eval! session expr . opt-opts)
  (let* ((opts (if (pair? opt-opts) (car opt-opts) '()))
         (stats (cng-eval-with-stats session expr opts)))
    (cdr (assq 'result stats))))

(define (cng-eval-program! session forms . opt-opts)
  (let ((opts (if (pair? opt-opts) (car opt-opts) '())))
    (let loop ((fs forms) (last-val #f))
      (if (null? fs)
          last-val
          (let ((v (cng-eval! session (car fs) opts)))
            (if (case-a-error? v)
                v
                (loop (cdr fs) v)))))))

(define (cng-compile-whole-module-slab session forms)
  (let* ((norm-forms (%cng-normalize-literals-list forms))
         (prev-dp (car *pipeline-disabled-passes*)))
    (set-car! *pipeline-disabled-passes* (cons 'x86-peephole prev-dp))
    (let ((compiled (guard (ex (else
                                (set-car! *pipeline-disabled-passes* prev-dp)
                                (raise ex)))
                      (%cng-build-native-slab-from-forms norm-forms 'all (%cng-session-fenv session) #f))))
      (set-car! *pipeline-disabled-passes* prev-dp)
      (if (eq? (car compiled) '%cng-error)
          compiled
          (let* ((text-bv (list-ref compiled 4))
                 (code-len (bytevector-length text-bv)))
            (set-car! (%cng-session-misses-box session)
                      (+ (car (%cng-session-misses-box session)) 1))
            (set-car! (%cng-session-bytes-box session)
                      (+ (car (%cng-session-bytes-box session)) code-len))
            (%cng-cache-insert! session "__cng_whole_module__" compiled)
            compiled)))))

(define (cng-exec-whole-module-slab! session payload)
  (%cng-exec-native-slab! session payload))

;;; -----------------------------------------------------------------------
;;; 5. Tiered JIT Promotion Bridge: Bytecode VM -> Native W^X Slab (#1031)
;;; -----------------------------------------------------------------------

(define *cng-tier1-arg-buf* (cons #f '()))
(define *cng-tier1-fast-compile* (cons #f '()))

(define (%cng-ensure-tier1-arg-buf!)
  (or (car *cng-tier1-arg-buf*)
      (let* ((ptr (sys-mmap-32bit 4096))
             (addr (%to-fixnum ptr)))
        (if (<= addr 0)
            #f
            (begin
              (set-car! *cng-tier1-arg-buf* ptr)
              ptr)))))

(define (cng-free-tier1-arg-buf!)
  (let ((ptr (car *cng-tier1-arg-buf*)))
    (if ptr
        (begin
          (sys-munmap ptr 4096)
          (set-car! *cng-tier1-arg-buf* #f)))))

(define (%cng-tier1-sym-append idx)
  (string->symbol (string-append "__t1_arg" (number->string idx))))

(define (%cng-ast-size-bounded expr limit)
  (let walk ((x expr) (cnt 0))
    (cond
      ((> cnt limit) cnt)
      ((pair? x)
       (let ((c1 (walk (car x) (+ cnt 1))))
         (if (> c1 limit)
             c1
             (walk (cdr x) c1))))
      (else cnt))))

(define (%cng-merge-gvars dst extra)
  (let loop ((xs extra) (acc dst))
    (if (null? xs)
        acc
        (let ((g (car xs)))
          (loop (cdr xs) (if (memq g acc) acc (cons g acc)))))))

(define (%cng-build-gvar-binds gvar-syms glob-env)
  (if (null? gvar-syms)
      '()
      (if (or (not glob-env) (> (length gvar-syms) 12))
          #f
          (let loop ((gs gvar-syms) (acc '()))
            (if (null? gs)
                acc
                (let* ((g (car gs))
                       (cell (%r7rs-env-find-cell glob-env g)))
                  (if (not (pair? cell))
                      #f
                      (let ((idx (%cng-register-live-cell! cell)))
                        (loop (cdr gs)
                              (cons (list g (list 'cdr (list '%cng-env-ref idx)))
                                    acc))))))))))

(define (%cng-collect-tier1-closure fname params body callees allocs? has-loop? gvars glob-env)
  (let ((max-nodes (if has-loop? 300 180))
        (max-fns (if has-loop? 8 6)))
    (if (null? callees)
        (let ((sz (%cng-ast-size-bounded body max-nodes)))
          (if (or (and (not has-loop?) (< sz 6)) (> sz max-nodes))
              #f
              (let ((gvar-binds (%cng-build-gvar-binds gvars glob-env)))
                (if (not gvar-binds)
                    #f
                    (list allocs? (list (list fname (list 'lambda params body))) gvar-binds)))))
        (if (not glob-env)
            #f
            (let ((init-nodes (%cng-ast-size-bounded body max-nodes)))
              (if (> init-nodes max-nodes)
                  #f
                  (let bfs ((work callees)
                            (seen (list fname))
                            (bindings (list (list fname (list 'lambda params body))))
                            (fn-count 1)
                            (node-count init-nodes)
                            (any-allocs? allocs?)
                            (all-gvars gvars))
                    (cond
                      ((null? work)
                       (let ((gvar-binds (%cng-build-gvar-binds all-gvars glob-env)))
                         (if (not gvar-binds)
                             #f
                             (list any-allocs? bindings gvar-binds))))
                      ((memq (car work) seen)
                       (bfs (cdr work) seen bindings fn-count node-count any-allocs? all-gvars))
                      ((>= fn-count max-fns) #f)
                      (else
                       (let* ((c (car work))
                              (cell (%r7rs-env-find-cell glob-env c))
                              (val (if (pair? cell) (cdr cell) #f)))
                         (if (not (and (pair? cell)
                                       (vm-closure? val)
                                       (null? (vm-closure-env val))))
                             #f
                             (let* ((cproto (vm-closure-proto val))
                                    (cmeta (vm-proto-tier1-meta cproto)))
                               (if (not (and (pair? cmeta)
                                             (pair? (cdr cmeta))
                                             (pair? (cddr cmeta))
                                             (pair? (cdddr cmeta))
                                             (eq? (car cmeta) c)))
                                   #f
                                   (let* ((cparams (cadr cmeta))
                                          (cbody (caddr cmeta))
                                          (ccallees (cadddr cmeta))
                                          (calloc? (if (pair? (cddddr cmeta)) (car (cddddr cmeta)) #f))
                                          (cgvars (let ((t (if (pair? (cddddr cmeta)) (cddr (cddddr cmeta)) '())))
                                                    (if (pair? t) (car t) '())))
                                          (next-gvars (%cng-merge-gvars all-gvars cgvars))
                                          (next-nodes (+ node-count (%cng-ast-size-bounded cbody (- max-nodes node-count)))))
                                     (if (or (> next-nodes max-nodes) (> (length next-gvars) 12))
                                         #f
                                         (bfs (append ccallees (cdr work))
                                              (cons c seen)
                                              (cons (list c (list 'lambda cparams cbody)) bindings)
                                              (+ fn-count 1)
                                              next-nodes
                                              (or any-allocs? calloc?)
                                              next-gvars))))))))))))))))

(define (%cng-finish-tier1-alloc! slab-r12-ptr hcur-addr hend-addr)
  (let* ((nr12 (%raw-load slab-r12-ptr 0))
         (nr12-addr (%to-fixnum nr12)))
    (if (and (>= nr12-addr hcur-addr) (<= nr12-addr hend-addr))
        (let ((rem (bitwise-and nr12-addr 7)))
          (%set-heap-ptr! (if (= rem 0) nr12 (%ptr-add nr12 (- 8 rem))))))))

(define (%cng-promote-vm-proto! session proto glob-env)
  (let ((meta (if (and (vector? proto)
                       (= (vector-length proto) 13)
                       (eq? (vector-ref proto 0) '%vm-proto))
                  (vector-ref proto 10)
                  #f)))
    (if (not (and (cng-session? session)
                  (pair? meta)
                  (pair? (cdr meta))
                  (pair? (cddr meta))))
        'tier1-disabled
        (let ((cur-cache (car (%cng-session-cache-box session)))
              (cur-bytes (car (%cng-session-bytes-box session))))
          (if (or (>= (length cur-cache) (cng-max-native-cache-entries))
                  (>= cur-bytes (cng-max-code-bytes)))
              'tier1-disabled
              (let ((arg-buf-ptr (%cng-ensure-tier1-arg-buf!)))
                (if (not arg-buf-ptr)
                    'tier1-disabled
                    (let* ((fname (car meta))
                           (params (cadr meta))
                           (arity (length params))
                           (body (caddr meta))
                           (callees (if (pair? (cdddr meta)) (cadddr meta) '()))
                           (allocs? (if (pair? (cddddr meta)) (car (cddddr meta)) #f))
                           (has-loop? (if (and (pair? (cddddr meta))
                                               (pair? (cdr (cddddr meta))))
                                          (cadr (cddddr meta))
                                          #f))
                           (gvars (let ((t (if (pair? (cddddr meta)) (cddr (cddddr meta)) '())))
                                    (if (pair? t) (car t) '())))
                           (closure-res
                            (if (and (>= arity 0) (<= arity 8))
                                (%cng-collect-tier1-closure fname params body callees allocs? has-loop? gvars glob-env)
                                #f)))
                      (if (not closure-res)
                          'tier1-disabled
                          (let* ((any-allocs? (car closure-res))
                                 (closure-bindings (cadr closure-res))
                                 (gvar-binds (caddr closure-res))
                                 (arg-buf-addr (%to-fixnum arg-buf-ptr))
                                 (tmp-syms
                                  (let loop ((ps params) (i 0) (acc '()))
                                    (if (null? ps)
                                        (reverse acc)
                                        (loop (cdr ps) (+ i 1) (cons (%cng-tier1-sym-append i) acc)))))
                                 (load-binds
                                  (let loop ((ts tmp-syms) (i 0) (acc '()))
                                    (if (null? ts)
                                        (reverse acc)
                                        (loop (cdr ts)
                                              (+ i 1)
                                              (cons (list (car ts)
                                                          (list '%raw-load
                                                                (list '%ptr-add 0 arg-buf-addr)
                                                                (* i 8)))
                                                    acc)))))
                                 (core-expr
                                  (list 'letrec closure-bindings
                                        (cons fname tmp-syms)))
                                 (core-plus-gvars
                                  (if (null? gvar-binds)
                                      core-expr
                                      (list 'let gvar-binds core-expr)))
                                 (wrapped-expr
                                  (if (null? load-binds)
                                      core-plus-gvars
                                      (list 'let load-binds core-plus-gvars)))
                                 (hooks (car *cng-host-heap-hooks*))
                                 (use-hooks? (pair? hooks))
                                 (tier1-host-gc? (and any-allocs? (not use-hooks?) (%cng-host-gc-ready?)))
                                 (compiled
                                  (let ((prev-fast (car *cng-tier1-fast-compile*)))
                                    (set-car! *cng-tier1-fast-compile* #t)
                                    (guard (ex (else
                                                (set-car! *cng-tier1-fast-compile* prev-fast)
                                                (list '%cng-error ex)))
                                      (let ((res (%cng-compile-native-slab-with-fenv
                                                  wrapped-expr
                                                  '()
                                                  (%cng-session-fenv session)
                                                  #f
                                                  (if tier1-host-gc? 'all 'none))))
                                        (set-car! *cng-tier1-fast-compile* prev-fast)
                                        res)))))
                            (if (or (not (pair? compiled))
                                    (not (eq? (car compiled) '%cng-native-compiled)))
                                'tier1-disabled
                                (let* ((code-len (bytevector-length (list-ref compiled 4)))
                                       (slab-ptr (list-ref compiled 1))
                                       (entry-off (list-ref compiled 3))
                                       (heap-limit-off (list-ref compiled 5))
                                       (final-r12-off (list-ref compiled 6))
                                       (entry-ptr (%ptr-add slab-ptr entry-off)))
                                  (if (and any-allocs?
                                           (not use-hooks?)
                                           (or (not (integer? final-r12-off))
                                               (and (not tier1-host-gc?)
                                                    (not (integer? heap-limit-off)))))
                                      'tier1-disabled
                                      (let* ((hs (if (or use-hooks? any-allocs?)
                                                     #f
                                                     (%cng-session-ensure-heap! session)))
                                             (heap-cur (if hs (list-ref hs 1) 0))
                                             (heap-end (if hs (list-ref hs 2) 0))
                                             (hlim-ptr (if (and any-allocs? (not tier1-host-gc?)) (%get-heap-limit-ptr) 0))
                                             (slab-hlim-ptr (if (integer? heap-limit-off) (%ptr-add slab-ptr heap-limit-off) 0))
                                             (slab-r12-ptr (if (integer? final-r12-off) (%ptr-add slab-ptr final-r12-off) 0)))
                                        (if (and (not use-hooks?) (not any-allocs?) (integer? heap-limit-off) hs)
                                            (%raw-store! slab-hlim-ptr 0 heap-end))
                                        (if (pair? callees)
                                            (vm-tier1-register-transitive-proto! proto))
                                        (set-car! (%cng-session-misses-box session)
                                                  (+ (car (%cng-session-misses-box session)) 1))
                                        (set-car! (%cng-session-bytes-box session)
                                                  (+ (car (%cng-session-bytes-box session)) code-len))
                                        (%cng-cache-insert! session (list '%tier1-proto proto) compiled)
                                        (cond
                                          (use-hooks?
                                           (lambda (stack arg-base argc)
                                             (if (or (< argc 0) (> argc 8))
                                                 (error "ulisp-jit: tier1 argc out of bounds (CWE-787)" argc))
                                             (let copy ((i 0))
                                               (if (< i argc)
                                                   (begin
                                                     (%raw-store! arg-buf-ptr (* i 8) (vector-ref stack (+ arg-base i)))
                                                     (copy (+ i 1)))))
                                             (%cng-exec-native-slab! session compiled)))
                                          (tier1-host-gc?
                                           (vector entry-ptr 0 arg-buf-ptr 'host-gc slab-r12-ptr))
                                          (any-allocs?
                                           (vector entry-ptr hlim-ptr arg-buf-ptr slab-hlim-ptr slab-r12-ptr))
                                          (else
                                           (vector entry-ptr heap-cur arg-buf-ptr #f #f)))))))))))))))))
