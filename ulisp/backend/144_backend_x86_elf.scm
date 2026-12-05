;;; =======================================================================
;;; ULisp Compiler Pass 144: Direct ELF64 Static Executable Generator
;;; Conforms to DSN-33 Architecture Specification & Issue #616
;;;
;;; Combines Pass 140 (x86-64 instruction selection & emission),
;;; Pass 144a (native 2-pass x86-64 machine code assembler),
;;; and Layer 2 (ELF64 static binary builder) to emit standalone ET_EXEC
;;; binaries directly from memory, eliminating GNU binutils (as, ld).
;;; =======================================================================

(define (with-emit-line-sink sink thunk)
  (let ((prev (get-emit-line-sink)))
    (set-emit-line-sink! sink)
    (let ((res (thunk)))
      (set-emit-line-sink! prev)
      res)))

(define (write-elf64-bytevector bv)
  (cond-expand
    (ulisp
     (write-bytevector bv)
     (flush-output-port))
    (else
     (let ((p (current-output-port)))
       (if (binary-port? p)
           (begin
             (write-bytevector bv p)
             (flush-output-port p))
           (let loop ((i 0) (len (bytevector-length bv)))
             (if (< i len)
                 (begin
                   (write-char (integer->char (bytevector-u8-ref bv i)))
                   (loop (+ i 1) len))
                 (flush-output-port))))))))

;;; -----------------------------------------------------------------------
;;; Public Utility: Assemble assembly lines directly into ELF bytevector
;;; -----------------------------------------------------------------------
(define (assemble-and-build-elf lines)
  (let* ((assembled (assemble-x86-lines lines))
         (text-bv (car assembled))
         (rodata-bv (cadr assembled))
         (data-bv (caddr assembled))
         (bss-size (cadddr assembled))
         (entry-off (car (cddddr assembled)))
         (file-table (if (> (length assembled) 5) (list-ref assembled 5) '()))
         (line-table (if (> (length assembled) 6) (list-ref assembled 6) '()))
         (sym-table (if (> (length assembled) 7) (list-ref assembled 7) '()))
         (debug-payload (if (or (pair? file-table) (pair? line-table) (pair? sym-table))
                            (list file-table line-table sym-table)
                            #f)))
    (build-elf64-executable-ex text-bv rodata-bv data-bv bss-size entry-off debug-payload)))

(define (assemble-and-build-elf-with-rodata lines frozen-payload)
  (let* ((assembled (assemble-x86-lines lines))
         (text-bv (car assembled))
         (orig-rodata-bv (cadr assembled))
         (data-bv (caddr assembled))
         (bss-size (cadddr assembled))
         (entry-off (car (cddddr assembled)))
         (file-table (if (> (length assembled) 5) (list-ref assembled 5) '()))
         (line-table (if (> (length assembled) 6) (list-ref assembled 6) '()))
         (sym-table (if (> (length assembled) 7) (list-ref assembled 7) '()))
         (frozen-bv (if (bytevector? frozen-payload)
                        frozen-payload
                        (freeze-serialized->bytevector frozen-payload)))
         (append-res (elf64-append-rodata-payload-with-offset orig-rodata-bv frozen-bv))
         (rodata-bv (car append-res))
         (frozen-off (cdr append-res))
         (frozen-sym (list "__ulisp_frozen_graph_root" 'rodata frozen-off (bytevector-length frozen-bv)))
         (updated-sym-table (cons frozen-sym (if (list? sym-table) sym-table '())))
         (debug-payload (list file-table line-table updated-sym-table)))
    (build-elf64-executable-ex text-bv rodata-bv data-bv bss-size entry-off debug-payload)))

;;; -----------------------------------------------------------------------
;;; Pass 144 Entrypoint: Direct-to-ELF Native Code Generator
;;; -----------------------------------------------------------------------
(define (emit-x86-64-elf prog gc-mode)
  (let ((lines-box (vector '())))
    (with-emit-line-sink
      (lambda (line)
        (vector-set! lines-box 0 (cons line (vector-ref lines-box 0))))
      (lambda ()
        (emit-x86-64 prog gc-mode)))
    (let* ((asm-lines (reverse (vector-ref lines-box 0)))
           (elf-bv (assemble-and-build-elf asm-lines)))
      (write-elf64-bytevector elf-bv)
      elf-bv)))

;;; -----------------------------------------------------------------------
;;; Issue #783: Builtin Assembler & ELF64 Relocatable Object (.o, ET_REL)
;;; -----------------------------------------------------------------------
(define (assemble-and-build-elf-obj lines)
  (let ((assembled (assemble-x86-relocatable-ir lines)))
    (build-elf64-relocatable assembled)))

(define (emit-x86-64-elf-obj prog gc-mode)
  (let ((elf-bv (build-x86-64-elf-obj prog gc-mode)))
    (write-elf64-bytevector elf-bv)
    elf-bv))

(define (build-x86-64-elf-obj prog gc-mode)
  (let ((lines-box (vector '()))
        (prev-sm (car *emit-structured-mode*)))
    (set-car! *emit-structured-mode* #t)
    (with-emit-line-sink
      (lambda (line)
        (vector-set! lines-box 0 (cons line (vector-ref lines-box 0))))
      (lambda ()
        (emit-x86-64 prog gc-mode)))
    (set-car! *emit-structured-mode* prev-sm)
    (let* ((asm-lines (reverse (vector-ref lines-box 0))))
      (assemble-and-build-elf-obj asm-lines))))

(define (build-x86-64-elf-obj-profiled prog gc-mode)
  (let ((lines-box (vector '()))
        (count-box (vector 0 0))
        (emit-prof-box (vector #f))
        (prev-sm (car *emit-structured-mode*))
        (nonneg (lambda (d) (if (< d 0) 0 d))))
    (set-car! *emit-structured-mode* #t)
    (with-emit-line-sink
      (lambda (line)
        (vector-set! lines-box 0 (cons line (vector-ref lines-box 0)))
        (vector-set! count-box 0 (+ (vector-ref count-box 0) 1))
        (vector-set! count-box 1
                     (+ (vector-ref count-box 1)
                        (if (string? line) (+ (string-length line) 1) 16))))
      (lambda ()
        (vector-set! emit-prof-box 0 (emit-x86-64-profiled prog gc-mode))))
    (set-car! *emit-structured-mode* prev-sm)
    (let* ((ep (vector-ref emit-prof-box 0))
           (isel-us (cadr ep))
           (peephole-us (caddr ep))
           (emit-core-us (cadddr ep))
           (t-rev0 (current-time-monotonic-us))
           (asm-lines (reverse (vector-ref lines-box 0)))
           (t-rev1 (current-time-monotonic-us))
           (asm-emit-us (+ emit-core-us (nonneg (- t-rev1 t-rev0))))
           (asm-res (assemble-x86-relocatable-ir-profiled asm-lines))
           (assembled (car asm-res))
           (asm-pass1-us (cadr asm-res))
           (asm-pass2-us (caddr asm-res))
           (t-elf0 (current-time-monotonic-us))
           (elf-bv (build-elf64-relocatable assembled))
           (t-elf1 (current-time-monotonic-us))
           (elf-build-us (nonneg (- t-elf1 t-elf0))))
      (list elf-bv
            isel-us
            peephole-us
            asm-emit-us
            asm-pass1-us
            asm-pass2-us
            elf-build-us
            (vector-ref count-box 0)
            (vector-ref count-box 1)
            asm-lines))))

(define (read-asm-lines-from-stdin)
  (cond-expand
    (ulisp
     (let ((p (list '%file-input-port
                    0
                    (cons (make-string 4096) '())
                    (cons 0 '())
                    (cons 0 '())
                    (cons 1 '())
                    (cons 1 '())
                    "stdin"
                    #f)))
       (let loop ((cur '()) (lines '()))
         (let ((c (port-read-char p)))
           (cond
             ((eof-object? c)
              (if (null? cur)
                  (reverse lines)
                  (reverse (cons (list->string (reverse cur)) lines))))
             ((char=? c #\newline)
              (loop '() (cons (list->string (reverse cur)) lines)))
             ((char=? c (integer->char 13))
              (loop cur lines))
             (else
              (loop (cons c cur) lines)))))))
    (else
     (let loop ((cur '()) (lines '()))
       (let ((c (read-char)))
         (cond
           ((eof-object? c)
            (if (null? cur)
                (reverse lines)
                (reverse (cons (list->string (reverse cur)) lines))))
           ((char=? c #\newline)
            (loop '() (cons (list->string (reverse cur)) lines)))
           ((char=? c (integer->char 13))
            (loop cur lines))
           (else
            (loop (cons c cur) lines))))))))

(define (assemble-stream-to-elf-obj)
  (let* ((lines (read-asm-lines-from-stdin))
         (elf-bv (assemble-and-build-elf-obj lines)))
    (write-elf64-bytevector elf-bv)
    elf-bv))

;;; -----------------------------------------------------------------------
;;; Public Utility: Link multiple ELF64 ET_REL objects into static executable (Issue #784)
;;; -----------------------------------------------------------------------
(define (link-elf64-objects-to-file obj-paths out-path entry-sym)
  (let ((bin-bv (link-elf64-relocatable-objects obj-paths entry-sym)))
    (if (and (string? out-path) (> (string-length out-path) 0) (not (string=? out-path "-")))
        (begin
          (elf64-write-binary-file! out-path bin-bv)
          (if (procedure? sys-chmod)
              (sys-chmod out-path 493)))
        (write-elf64-bytevector bin-bv))
    bin-bv))

(define (link-elf64-bytevectors-to-file obj-inputs out-path entry-sym)
  (let ((bin-bv (link-elf64-relocatable-bytevectors obj-inputs entry-sym)))
    (if (and (string? out-path) (> (string-length out-path) 0) (not (string=? out-path "-")))
        (begin
          (elf64-write-binary-file! out-path bin-bv)
          (if (procedure? sys-chmod)
              (sys-chmod out-path 493)))
        (write-elf64-bytevector bin-bv))
    bin-bv))


