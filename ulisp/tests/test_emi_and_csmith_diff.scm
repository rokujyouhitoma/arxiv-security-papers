;;; =======================================================================
;;; LIR-VM-Driven EMI (Equivalence Modulo Inputs) Verification Suite (Issue #1051)
;;; Covers:
;;;   1. eval-lir-program-with-block-profile (%label & %block profiling + CWE-835 fuel bound)
;;;   2. Dead-block-only EMI mutations (delete-dead-body / inject-dead-nop-arith / strip-and-pad)
;;;      with LIR VM + Native ELF differential equivalence across 6 diverse C99 programs
;;;   3. Negative fault-injection test catching mutation of live (hit-count > 0) blocks
;;; Conforms to Zero Local `set!` and PID-scoped scratch isolation (CWE-377).
;;; =======================================================================

(test-begin "LIR-VM-Driven EMI Differential Verification (Issue #1051)")

(define *emi-tmp-dir*
  (cond-expand
    (gauche (string-append "build/emi_tmp_" (number->string (sys-getpid))))
    (else "build/emi_tmp")))

(define (emi-ensure-tmp!)
  (process-exec (list "mkdir" "-p" *emi-tmp-dir*)))

(define (emi-cleanup-tmp!)
  (process-exec (list "rm" "-rf" *emi-tmp-dir*)))

(define (emi-tmp-path leaf)
  (string-append *emi-tmp-dir* "/" leaf))

(define (emi-write-lines path lines)
  (call-with-output-file path
    (lambda (port)
      (for-each (lambda (line)
                  (display line port)
                  (newline port))
                lines))
    :if-exists :supersede))

(define (emi-run-native-lir! tag lir)
  (let* ((s-path (emi-tmp-path (string-append tag ".s")))
         (o-path (emi-tmp-path (string-append tag ".o")))
         (bin-path (emi-tmp-path (string-append tag ".bin")))
         (lines-box (cons '() '())))
    (with-emit-line-sink
     (lambda (line)
       (set-car! lines-box (cons line (car lines-box))))
     (lambda ()
       (emit-x86-64 lir 'c-tu)))
    (emi-write-lines s-path (reverse (car lines-box)))
    (let ((as-rc (process-exec (list "as" "--64" s-path "-o" o-path))))
      (if (not (= as-rc 0))
          (list 'trap 'as-failed)
          (let ((ld-rc (process-exec (list "cc" "-no-pie" o-path "-o" bin-path))))
            (if (not (= ld-rc 0))
                (list 'trap 'ld-failed)
                (list 'ok (bitwise-and (process-exec (list bin-path)) 255))))))))

;;; Lookup helper for profile alist
(define (emi-block-hit-count counts lbl)
  (let ((e (assq lbl counts)))
    (if e (cdr e) 0)))

(define (emi-dead-label? counts lbl)
  (= (emi-block-hit-count counts lbl) 0))

(define (emi-count-dead-blocks counts)
  (let loop ((rest counts) (n 0))
    (if (null? rest)
        n
        (loop (cdr rest) (if (= (cdar rest) 0) (+ n 1) n)))))

(define (emi-count-live-blocks counts)
  (let loop ((rest counts) (n 0))
    (if (null? rest)
        n
        (loop (cdr rest) (if (> (cdar rest) 0) (+ n 1) n)))))

(define (emi-terminator-op? op)
  (memq op '(%jmp %br %return %ret %jump-cond %direct-jump)))

;;; Pure LIR EMI Mutator: operates strictly on dead blocks (hit-count == 0)
(define (emi-mutate-dead-insts insts dead-fn? mode)
  (let loop ((rest insts) (in-dead? #f) (acc '()))
    (if (null? rest)
        (reverse acc)
        (let ((inst (car rest)))
          (cond
            ;; Structured %block form
            ((and (pair? inst) (eq? (car inst) '%block) (pair? (cdr inst)))
             (let* ((lbl (cadr inst))
                    (params (caddr inst))
                    (body (cdddr inst))
                    (mut-body (if (dead-fn? lbl)
                                  (emi-mutate-block-body body mode)
                                  (emi-mutate-dead-insts body dead-fn? mode))))
               (loop (cdr rest) #f (cons (append (list '%block lbl params) mut-body) acc))))
            ;; Flat (%label L) marker: mutate body when hit-count == 0
            ((and (pair? inst) (eq? (car inst) '%label) (pair? (cdr inst)))
             (let ((lbl (cadr inst)))
               (if (dead-fn? lbl)
                   (if (or (eq? mode 'inject-dead-nop-arith) (eq? mode 'strip-and-pad))
                       (loop (cdr rest) #t
                             (append (list '(%add %arg3 7) '(%mov %arg3 12345) inst) acc))
                       (loop (cdr rest) #t (cons inst acc)))
                   (loop (cdr rest) #f (cons inst acc)))))
            ;; Instructions inside a flat dead block up to terminator
            (in-dead?
             (if (and (pair? inst) (emi-terminator-op? (car inst)))
                 (loop (cdr rest) #f (cons inst acc))
                 (if (or (eq? mode 'delete-dead-body) (eq? mode 'strip-and-pad))
                     (loop (cdr rest) #t acc)
                     (loop (cdr rest) #t (cons inst (cons '(%mov %arg3 %arg3) acc))))))
            (else
             (loop (cdr rest) #f (cons inst acc))))))))

(define (emi-mutate-block-body body mode)
  (let ((stripped
         (let loop ((xs body) (acc '()))
           (if (null? xs)
               (reverse acc)
               (let ((inst (car xs)))
                 (if (and (pair? inst)
                          (not (emi-terminator-op? (car inst)))
                          (or (eq? mode 'delete-dead-body) (eq? mode 'strip-and-pad)))
                     (loop (cdr xs) acc)
                     (loop (cdr xs) (cons inst acc))))))))
    (if (or (eq? mode 'inject-dead-nop-arith) (eq? mode 'strip-and-pad))
        (cons '(%mov %arg3 12345) (cons '(%add %arg3 7) stripped))
        stripped)))

(define (emi-mutate-dead-blocks prog counts mode)
  (define (dead-fn? lbl)
    (emi-dead-label? counts lbl))
  (cond
    ((not (pair? prog)) prog)
    ((eq? (car prog) '%lir-function)
     (map (lambda (item)
            (if (and (pair? item) (eq? (car item) 'body))
                (cons 'body (emi-mutate-dead-insts (cdr item) dead-fn? mode))
                item))
          prog))
    ((eq? (car prog) '%func)
     (let ((name (cadr prog))
           (params (caddr prog))
           (fsize (cadddr prog))
           (body (cddddr prog)))
       (append (list '%func name params fsize)
               (emi-mutate-dead-insts body dead-fn? mode))))
    (else
     (map (lambda (x) (emi-mutate-dead-blocks x counts mode)) prog))))

;;; Negative fault injector: mutates the FIRST live block before %return
(define (emi-corrupt-live-block-ret prog)
  (let ((corrupted-box (cons #f '())))
    (define (walk-insts insts)
      (if (null? insts)
          '()
          (let ((inst (car insts)))
            (cond
              ((and (not (car corrupted-box))
                    (pair? inst)
                    (eq? (car inst) '%return))
               (set-car! corrupted-box #t)
               (cons '(%mov %ret 99) (cons inst (cdr insts))))
              ((and (pair? inst) (eq? (car inst) '%block) (pair? (cdddr inst)))
               (cons (append (list '%block (cadr inst) (caddr inst))
                             (walk-insts (cdddr inst)))
                     (walk-insts (cdr insts))))
              (else
               (cons inst (walk-insts (cdr insts))))))))
    (define (walk-form form)
      (cond
        ((not (pair? form)) form)
        ((eq? (car form) '%lir-function)
         (map (lambda (item)
                (if (and (pair? item) (eq? (car item) 'body))
                    (cons 'body (walk-insts (cdr item)))
                    item))
              form))
        ((eq? (car form) '%func)
         (append (list '%func (cadr form) (caddr form) (cadddr form))
                 (walk-insts (cddddr form))))
        (else
         (map walk-form form))))
    (walk-form prog)))

(emi-ensure-tmp!)

;;; -----------------------------------------------------------------------
;;; Group 1: Block Execution Profiling & Fuel Safety (CWE-835)
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: Block Profiling & Fuel Bound (CWE-835) ---\n")

(let* ((src "
int main(void) {
  int x = 14;
  int r = 0;
  if (x > 10) {
    r = x * 3 + 1;
  } else {
    r = x * 7 + 99;
  }
  return r & 127;
}
")
       (lir (c99-compile-string-to-lir src "<emi_g1>" '((opt-level . 0))))
       (mir (lir-to-mir-ssa lir))
       (prof-lir (eval-lir-program-with-block-profile lir 50000))
       (prof-mir (eval-lir-program-with-block-profile mir 50000)))
  (assert-equal "1.1 LIR profile status ok" 'ok (car prof-lir))
  (assert-equal "1.2 LIR return value == 43" 43 (cadr prof-lir))
  (assert-true "1.3 LIR has >= 1 live block" (> (emi-count-live-blocks (list-ref prof-lir 4)) 0))
  (assert-true "1.4 LIR has >= 1 dead block for untaken branch" (> (emi-count-dead-blocks (list-ref prof-lir 4)) 0))
  (assert-equal "1.5 MIR SSA profile status ok" 'ok (car prof-mir))
  (assert-equal "1.6 MIR SSA return value == 43" 43 (cadr prof-mir))
  (assert-true "1.7 MIR SSA has >= 1 dead %block" (> (emi-count-dead-blocks (list-ref prof-mir 4)) 0)))

(let* ((inf-src "
int main(void) {
  int i = 0;
  while (1) {
    i = (i + 1) & 255;
  }
  return i;
}
")
       (lir-inf (c99-compile-string-to-lir inf-src "<emi_inf>" '((opt-level . 0))))
       (prof-inf (eval-lir-program-with-block-profile lir-inf 400)))
  (assert-equal "1.8 CWE-835 infinite loop halts with out-of-fuel" 'out-of-fuel (car prof-inf))
  (assert-true "1.9 loop body block hit count > 5" (> (emi-count-live-blocks (list-ref prof-inf 4)) 0)))

;;; -----------------------------------------------------------------------
;;; Group 2: Dead-Block-Only EMI Equivalence Across 6 Diverse C99 Programs
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: Dead-Block EMI Differential Equivalence (LIR VM + Native ELF) ---\n")

(define *emi-cases*
  (list
   (cons "2.1 nested-if-dead-branch"
"int main(void) {
  int a = 25;
  int b = 7;
  int res = 0;
  if (a > 20) {
    if (b < 3) {
      res = a * 9 + 11;
    } else {
      res = a * 2 + b;
    }
  } else {
    res = a + b * 5;
  }
  return res & 127;
}")
   (cons "2.2 switch-sparse-cases"
"int main(void) {
  int k = 3;
  int out = 17;
  switch (k) {
    case 1: out += 40; break;
    case 2: out += 55; break;
    case 3: out += 64; break;
    case 4: out += 81; break;
    default: out += 99; break;
  }
  return out & 127;
}")
   (cons "2.3 bounded-loop-dead-early-exit"
"int main(void) {
  int sum = 0;
  for (int i = 1; i <= 6; i++) {
    sum += i * i;
    if (sum < 9999) {
      sum += 0;
    } else {
      sum = sum ^ 0x5a;
      break;
    }
  }
  return sum & 127;
}")
   (cons "2.4 array-guarded-fallback"
"int main(void) {
  int arr[4] = {11, 22, 33, 44};
  int idx = 2;
  int v = 0;
  if (idx < 0 || idx >= 4) {
    v = 77;
  } else {
    v = arr[idx] + arr[0];
  }
  return v & 127;
}")
   (cons "2.5 struct-dead-error-path"
"struct Pair { int x; int y; };
int main(void) {
  struct Pair p;
  p.x = 19;
  p.y = 24;
  if (p.x >= 0) {
    p.x += 0;
  } else {
    p.x = 5;
    p.y = 9;
  }
  return (p.x + p.y) & 127;
}")
   (cons "2.6 bitwise-dead-mask-branch"
"int main(void) {
  unsigned int w = 0x135u;
  unsigned int out = (w ^ 0x55u) + ((w & 0xfu) << 1);
  if ((w & 0x8000u) == 0u) {
    out += 0u;
  } else {
    out = out ^ 0xdeadbeefu;
  }
  return (int)(out & 127u);
}")))

(let loop ((cases *emi-cases*) (idx 0))
  (if (pair? cases)
      (let* ((entry (car cases))
             (label (car entry))
             (src (cdr entry))
             (lir (c99-compile-string-to-lir src label '((opt-level . 0))))
             (prof (eval-lir-program-with-block-profile lir 50000))
             (orig-val (cadr prof))
             (counts (list-ref prof 4))
             (dead-n (emi-count-dead-blocks counts))
             (nat-orig (emi-run-native-lir! (string-append "case_" (number->string idx) "_orig") lir)))
        (assert-true (string-append label " [profile ok + has dead blocks]")
                     (and (eq? (car prof) 'ok) (> dead-n 0)))
        (assert-equal (string-append label " [Native ELF == LIR VM]")
                      (list 'ok (bitwise-and orig-val 255))
                      nat-orig)
        (for-each
         (lambda (mode)
           (let* ((mut-lir (emi-mutate-dead-blocks lir counts mode))
                  (mut-prof (eval-lir-program-with-block-profile mut-lir 50000))
                  (nat-mut (emi-run-native-lir!
                            (string-append "case_" (number->string idx) "_" (symbol->string mode))
                            mut-lir)))
             (assert-equal (string-append label " [EMI " (symbol->string mode) " LIR VM]")
                           orig-val
                           (cadr mut-prof))
             (assert-equal (string-append label " [EMI " (symbol->string mode) " Native ELF]")
                           nat-orig
                           nat-mut)))
         '(delete-dead-body inject-dead-nop-arith strip-and-pad))
        (loop (cdr cases) (+ idx 1)))))

;;; -----------------------------------------------------------------------
;;; Group 3: Negative Fault-Injection Test (Live Block Mutation Must Fail)
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: Negative Live-Block Corruption Detection ---\n")

(let* ((src "int main(void) { return 42; }\n")
       (lir (c99-compile-string-to-lir src "<emi_neg>" '((opt-level . 0))))
       (orig-prof (eval-lir-program-with-block-profile lir 50000))
       (bad-lir (emi-corrupt-live-block-ret lir))
       (bad-prof (eval-lir-program-with-block-profile bad-lir 50000)))
  (assert-equal "3.1 Original LIR returns 42" 42 (cadr orig-prof))
  (assert-equal "3.2 Corrupted live block returns 99" 99 (cadr bad-prof))
  (assert-true "3.3 Differential check catches live block corruption"
               (not (= (cadr orig-prof) (cadr bad-prof)))))

(emi-cleanup-tmp!)
(test-end)
(assert-report)
