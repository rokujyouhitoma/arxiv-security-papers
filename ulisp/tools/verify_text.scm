;;; =======================================================================
;;; ULisp Phase N3: Safe-Skeleton Extractor & Binary .text Matcher Tool
;;; Conforms to DSN-33-46 §4.1, §5.1, §6 & Issue #1046
;;; =======================================================================
;;; Provides:
;;;   - Pure-Scheme bounds-checked ELF64 parser (elf64-parse-object)
;;;     with zero external objdump/readelf dependencies (CWE-125/CWE-20)
;;;   - safe-skeleton function slice extractor (elf-extract-safe-skeleton)
;;;   - 1:1 .text machine-code byte matcher (elf-verify-text-bytes &
;;;     elf-verify-lir-against-object, emitting AXIOM-VERIFY-TEXT-FAIL CWE-345)
;;;   - CWE-22 path-safe CLI helpers (verify-text-extract-skeleton-file &
;;;     verify-text-compare-files)
;;;
;;; Self-hosting constraints:
;;;   - Zero local set!, 2-arg arithmetic only, no dotted variadics, no Gauche
;;; =======================================================================

(define (%vt-sym-name-str x)
  (if (symbol? x) (symbol->string x) (if (string? x) x "")))

(define (%vt-dot-prefixed? s)
  (and (string? s) (> (string-length s) 0) (char=? (string-ref s 0) #\.)))

;;; -----------------------------------------------------------------------
;;; 1. Pure-Scheme Bounds-Checked ELF64 Parser (CWE-125 / CWE-20)
;;; -----------------------------------------------------------------------

(define (elf64-parse-object bv)
  (if (not (bytevector? bv))
      (list 'error 'malformed-elf 'not-bytevector)
      (let ((blen (bytevector-length bv)))
        (if (< blen 64)
            (list 'error 'malformed-elf 'truncated-ehdr)
            (let ((m0 (elf64-get-u8 bv 0))
                  (m1 (elf64-get-u8 bv 1))
                  (m2 (elf64-get-u8 bv 2))
                  (m3 (elf64-get-u8 bv 3))
                  (e-class (elf64-get-u8 bv 4))
                  (e-data (elf64-get-u8 bv 5))
                  (e-type (elf64-get-u16-le bv 16))
                  (e-mach (elf64-get-u16-le bv 18)))
              (cond
                ((not (and (= m0 127) (= m1 69) (= m2 76) (= m3 70)))
                 (list 'error 'malformed-elf 'invalid-magic))
                ((not (and (= e-class 2) (= e-data 1)))
                 (list 'error 'malformed-elf 'unsupported-elf-class))
                ((not (or (= e-type 1) (= e-type 2) (= e-type 3)))
                 (list 'error 'malformed-elf 'unsupported-e-type))
                ((not (= e-mach 62))
                 (list 'error 'malformed-elf 'unsupported-machine))
                (else
                 (let ((e-shoff (elf64-get-u64-le bv 40))
                       (e-shentsize (elf64-get-u16-le bv 58))
                       (e-shnum (elf64-get-u16-le bv 60))
                       (e-shstrndx (elf64-get-u16-le bv 62)))
                   (if (or (< e-shentsize 64)
                           (= e-shnum 0)
                           (< e-shoff 64)
                           (> (+ e-shoff (* e-shnum e-shentsize)) blen)
                           (>= e-shstrndx e-shnum))
                       (list 'error 'malformed-elf 'invalid-shdr-table)
                       (let* ((shstr-off (+ e-shoff (* e-shstrndx e-shentsize)))
                              (shstr-foff (elf64-get-u64-le bv (+ shstr-off 24)))
                              (shstr-sz (elf64-get-u64-le bv (+ shstr-off 32))))
                         (if (or (< shstr-foff 0) (> (+ shstr-foff shstr-sz) blen))
                             (list 'error 'malformed-elf 'oob-shstrtab)
                             (let ((shstr-bv (elf64-sub-bytevector bv shstr-foff shstr-sz)))
                               (%vt-parse-sections bv blen e-type e-shoff e-shentsize e-shnum shstr-bv)))))))))))))

(define (%vt-parse-sections bv blen e-type e-shoff e-shentsize e-shnum shstr-bv)
  (let loop ((idx 0) (secs '()))
    (if (< idx e-shnum)
        (let* ((off (+ e-shoff (* idx e-shentsize)))
               (sh-name (elf64-get-u32-le bv off))
               (sec-name (elf64-read-string-from-strtab shstr-bv sh-name))
               (sh-type (elf64-get-u32-le bv (+ off 4)))
               (sh-flags (elf64-get-u64-le bv (+ off 8)))
               (sh-addr (elf64-get-u64-le bv (+ off 16)))
               (sh-foff (elf64-get-u64-le bv (+ off 24)))
               (sh-size (elf64-get-u64-le bv (+ off 32)))
               (sh-link (elf64-get-u32-le bv (+ off 40))))
          (if (and (> sh-size 0) (not (= sh-type 8))
                   (or (< sh-foff 0) (> (+ sh-foff sh-size) blen)))
              (list 'error 'malformed-elf (list 'oob-section sec-name))
              (let ((data-bv (if (and (> sh-size 0) (not (= sh-type 8)))
                                 (elf64-sub-bytevector bv sh-foff sh-size)
                                 (make-bytevector 0 0))))
                (loop (+ idx 1)
                      (cons (vector idx sec-name sh-type sh-flags sh-addr sh-foff sh-size sh-link data-bv)
                            secs)))))
        (let* ((sec-vec (list->vector (reverse secs)))
               (syms (%vt-parse-symtab sec-vec e-type)))
          (if (and (pair? syms) (eq? (car syms) 'error))
              syms
              (list 'ok (vector e-type sec-vec syms)))))))

(define (%vt-find-symtab-sec sec-vec)
  (let ((n (vector-length sec-vec)))
    (let loop ((i 0))
      (if (>= i n)
          #f
          (let ((s (vector-ref sec-vec i)))
            (if (= (vector-ref s 2) 2) s (loop (+ i 1))))))))

(define (%vt-parse-symtab sec-vec e-type)
  (let ((symtab-sec (%vt-find-symtab-sec sec-vec)))
    (if (not symtab-sec)
        '()
        (let* ((symtab-bv (vector-ref symtab-sec 8))
               (str-idx (vector-ref symtab-sec 7))
               (nsecs (vector-length sec-vec)))
          (if (or (< str-idx 0) (>= str-idx nsecs))
              (list 'error 'malformed-elf 'invalid-strtab-link)
              (let* ((strtab-bv (vector-ref (vector-ref sec-vec str-idx) 8))
                     (cnt (quotient (bytevector-length symtab-bv) 24)))
                (let loop ((k 0) (acc '()))
                  (if (>= k cnt)
                      (reverse acc)
                      (let* ((off (* k 24))
                             (st-name (elf64-get-u32-le symtab-bv off))
                             (nm (elf64-read-string-from-strtab strtab-bv st-name))
                             (st-info (elf64-get-u8 symtab-bv (+ off 4)))
                             (st-shndx (elf64-get-u16-le symtab-bv (+ off 6)))
                             (st-value (elf64-get-u64-le symtab-bv (+ off 8)))
                             (st-size (elf64-get-u64-le symtab-bv (+ off 16)))
                             (rel-off (if (and (not (= e-type 1)) (< st-shndx nsecs))
                                          (- st-value (vector-ref (vector-ref sec-vec st-shndx) 4))
                                          st-value)))
                        (loop (+ k 1)
                              (cons (list nm st-shndx rel-off st-size st-info) acc)))))))))))

;;; -----------------------------------------------------------------------
;;; 2. Safe Skeleton Function Slice Extractor (safe skeleton)
;;; -----------------------------------------------------------------------

(define (%vt-find-symbol syms target-str)
  (let ((prefixed (string-append "ulisp_fn_" target-str)))
    (or (let loop ((xs syms))
          (cond
            ((null? xs) #f)
            ((string=? (car (car xs)) target-str) (car xs))
            (else (loop (cdr xs)))))
        (let loop2 ((xs syms))
          (cond
            ((null? xs) #f)
            ((string=? (car (car xs)) prefixed) (car xs))
            (else (loop2 (cdr xs))))))))

(define (%vt-next-sym-offset syms shndx cur-off sec-size)
  (let loop ((xs syms) (best sec-size))
    (if (null? xs)
        best
        (let* ((s (car xs))
               (sn (list-ref s 0))
               (si (list-ref s 1))
               (so (list-ref s 2)))
          (if (and (= si shndx)
                   (> so cur-off)
                   (< so best)
                   (not (%vt-dot-prefixed? sn)))
              (loop (cdr xs) so)
              (loop (cdr xs) best))))))

(define (%vt-bytevector->u8-list bv start len)
  (let loop ((i 0) (acc '()))
    (if (>= i len)
        (reverse acc)
        (loop (+ i 1) (cons (bytevector-u8-ref bv (+ start i)) acc)))))

(define (elf-extract-safe-skeleton elf-bv target-fn contract-or-false)
  (let ((parsed (elf64-parse-object elf-bv)))
    (if (not (and (pair? parsed) (eq? (car parsed) 'ok)))
        parsed
        (let* ((obj (cadr parsed))
               (sec-vec (vector-ref obj 1))
               (syms (vector-ref obj 2))
               (fn-str (%vt-sym-name-str target-fn))
               (fn-sym (if (symbol? target-fn) target-fn (string->symbol fn-str)))
               (sym-hit (%vt-find-symbol syms fn-str)))
          (if (not sym-hit)
              (list 'error 'missing-symbol fn-str)
              (let ((shndx (list-ref sym-hit 1))
                    (rel-off (list-ref sym-hit 2))
                    (st-size (list-ref sym-hit 3)))
                (if (or (< shndx 1) (>= shndx (vector-length sec-vec)))
                    (list 'error 'malformed-elf (list 'invalid-sym-shndx shndx))
                    (let* ((sec (vector-ref sec-vec shndx))
                           (sec-name (vector-ref sec 1))
                           (sec-bv (vector-ref sec 8))
                           (sec-len (bytevector-length sec-bv))
                           (eff-size (if (> st-size 0)
                                         st-size
                                         (- (%vt-next-sym-offset syms shndx rel-off sec-len) rel-off))))
                      (if (or (< rel-off 0)
                              (<= eff-size 0)
                              (> (+ rel-off eff-size) sec-len))
                          (list 'error 'malformed-elf (list 'oob-fn-slice fn-str rel-off eff-size sec-len))
                          (let ((bytes (%vt-bytevector->u8-list sec-bv rel-off eff-size)))
                            (list 'ok
                                  (list 'safe-text-skeleton
                                        (list 'fn fn-sym)
                                        (list 'section sec-name)
                                        (list 'offset rel-off)
                                        (list 'size eff-size)
                                        (list 'text-bytes bytes)
                                        (list 'contract contract-or-false)))))))))))))

(define (%vt-insert-fn-sorted entry lst)
  (cond
    ((null? lst) (list entry))
    ((and (string=? (car entry) (car (car lst)))
          (= (cadr entry) (cadr (car lst))))
     lst)
    ((< (cadr entry) (cadr (car lst)))
     (cons entry lst))
    (else
     (cons (car lst) (%vt-insert-fn-sorted entry (cdr lst))))))

(define (elf64-list-text-functions elf-bv)
  (let ((parsed (elf64-parse-object elf-bv)))
    (if (not (and (pair? parsed) (eq? (car parsed) 'ok)))
        parsed
        (let* ((obj (cadr parsed))
               (sec-vec (vector-ref obj 1))
               (syms (vector-ref obj 2))
               (nsecs (vector-length sec-vec)))
          (let loop ((xs syms) (acc '()))
            (if (null? xs)
                (list 'ok acc)
                (let* ((s (car xs))
                       (nm (list-ref s 0))
                       (shndx (list-ref s 1))
                       (rel-off (list-ref s 2))
                       (st-size (list-ref s 3)))
                  (if (or (string=? nm "")
                          (%vt-dot-prefixed? nm)
                          (< shndx 1)
                          (>= shndx nsecs))
                      (loop (cdr xs) acc)
                      (let* ((sec (vector-ref sec-vec shndx))
                             (sec-name (vector-ref sec 1))
                             (sh-flags (vector-ref sec 3))
                             (sec-bv (vector-ref sec 8))
                             (sec-len (bytevector-length sec-bv))
                             (is-text? (or (string=? sec-name ".text")
                                           (not (= (modulo (quotient sh-flags 4) 2) 0)))))
                        (if (not is-text?)
                            (loop (cdr xs) acc)
                            (let ((eff-size (if (> st-size 0)
                                                st-size
                                                (- (%vt-next-sym-offset syms shndx rel-off sec-len)
                                                   rel-off))))
                              (if (and (>= rel-off 0)
                                       (> eff-size 0)
                                       (<= (+ rel-off eff-size) sec-len))
                                  (let ((slice (elf64-sub-bytevector sec-bv rel-off eff-size)))
                                    (loop (cdr xs)
                                          (%vt-insert-fn-sorted (list nm rel-off eff-size slice) acc)))
                                  (loop (cdr xs) acc)))))))))))))

;;; -----------------------------------------------------------------------
;;; 3. 1:1 .text Machine-Code Matcher (verify-text)
;;; -----------------------------------------------------------------------

(define (%vt-skeleton-bytes skel)
  (let ((hit (assq 'text-bytes (cdr skel))))
    (if hit (elf64-list->bytevector (cadr hit)) #f)))

(define (%vt-resolve-expected-bv expected target-fn)
  (cond
    ((and (pair? expected) (eq? (car expected) 'safe-text-skeleton))
     (let ((bv (%vt-skeleton-bytes expected)))
       (if bv (list 'ok bv) (list 'error 'invalid-skeleton expected))))
    ((bytevector? expected)
     (if (and (>= (bytevector-length expected) 4)
              (= (elf64-get-u8 expected 0) 127)
              (= (elf64-get-u8 expected 1) 69)
              (= (elf64-get-u8 expected 2) 76)
              (= (elf64-get-u8 expected 3) 70))
         (let ((sk (elf-extract-safe-skeleton expected target-fn #f)))
           (if (and (pair? sk) (eq? (car sk) 'ok))
               (list 'ok (%vt-skeleton-bytes (cadr sk)))
               sk))
         (list 'ok expected)))
    (else (list 'error 'invalid-expected expected))))

(define (elf-verify-text-bytes expected actual-elf-bv target-fn)
  (let ((exp-res (%vt-resolve-expected-bv expected target-fn))
        (act-res (elf-extract-safe-skeleton actual-elf-bv target-fn #f)))
    (cond
      ((not (and (pair? exp-res) (eq? (car exp-res) 'ok)))
       (list 'mismatch 'AXIOM-VERIFY-TEXT-FAIL exp-res))
      ((not (and (pair? act-res) (eq? (car act-res) 'ok)))
       (list 'mismatch 'AXIOM-VERIFY-TEXT-FAIL act-res))
      (else
       (let* ((exp-bv (cadr exp-res))
              (act-bv (%vt-skeleton-bytes (cadr act-res)))
              (len-e (bytevector-length exp-bv))
              (len-a (bytevector-length act-bv))
              (nmin (if (< len-e len-a) len-e len-a)))
         (let loop ((i 0))
           (if (< i nmin)
               (let ((b1 (bytevector-u8-ref exp-bv i))
                     (b2 (bytevector-u8-ref act-bv i)))
                 (if (= b1 b2)
                     (loop (+ i 1))
                     (list 'mismatch 'AXIOM-VERIFY-TEXT-FAIL
                           (list 'fn target-fn 'offset i 'expected b1 'actual b2))))
               (if (not (= len-e len-a))
                   (list 'mismatch 'AXIOM-VERIFY-TEXT-FAIL
                         (list 'fn target-fn 'size-mismatch len-e len-a))
                   (list 'verified target-fn len-e)))))))))

(define (elf-verify-lir-against-object lir-prog gc-mode actual-elf-bv target-fn)
  (let ((exp-elf-bv (build-x86-64-elf-obj lir-prog gc-mode)))
    (elf-verify-text-bytes exp-elf-bv actual-elf-bv target-fn)))

;;; -----------------------------------------------------------------------
;;; 4. CWE-22 Hardened File CLI Helpers
;;; -----------------------------------------------------------------------

(define (verify-text-extract-skeleton-file elf-path fn-sym out-path)
  (if (or (not (%proof-safe-io-path? elf-path))
          (and out-path (not (%proof-safe-io-path? out-path))))
      (begin
        (proof-report-error!
         'AXIOM-VERIFY-TEXT-FAIL elf-path
         "Unsafe path rejected in --safe-skeleton (CWE-22)"
         "Use clean relative or workspace paths without '..' or shell metacharacters.")
        #f)
      (if (not (file-exists? elf-path))
          (begin
            (proof-report-error!
             'AXIOM-VERIFY-TEXT-FAIL elf-path
             (string-append "Input ELF file does not exist: " elf-path)
             "Verify the object or ELF file path.")
            #f)
          (let* ((bv (read-binary-file-to-bytevector elf-path))
                 (res (elf-extract-safe-skeleton bv fn-sym #f)))
            (if (not (and (pair? res) (eq? (car res) 'ok)))
                (begin
                  (proof-report-error!
                   'AXIOM-VERIFY-TEXT-FAIL res
                   "Failed to extract safe text skeleton from ELF binary"
                   "Ensure input is a valid ELF64 object containing the target symbol.")
                  #f)
                (let ((skel (cadr res)))
                  (if out-path
                      (let ((p (open-output-file out-path)))
                        (write skel p)
                        (newline p)
                        (close-output-port p)))
                  #t))))))

(define (verify-text-compare-files expected-path actual-elf-path fn-sym)
  (if (or (not (%proof-safe-io-path? expected-path))
          (not (%proof-safe-io-path? actual-elf-path)))
      (begin
        (proof-report-error!
         'AXIOM-VERIFY-TEXT-FAIL actual-elf-path
         "Unsafe path rejected in --verify-text (CWE-22)"
         "Use clean paths without '..' or shell metacharacters.")
        #f)
      (if (or (not (file-exists? expected-path))
              (not (file-exists? actual-elf-path)))
          (begin
            (proof-report-error!
             'AXIOM-VERIFY-TEXT-FAIL actual-elf-path
             "Expected skeleton/object or actual ELF file does not exist"
             "Check --verify-text input file paths.")
            #f)
          (let* ((actual-bv (read-binary-file-to-bytevector actual-elf-path))
                 (exp-raw-bv (read-binary-file-to-bytevector expected-path))
                 (exp-obj
                  (if (and (>= (bytevector-length exp-raw-bv) 4)
                           (= (elf64-get-u8 exp-raw-bv 0) 127)
                           (= (elf64-get-u8 exp-raw-bv 1) 69)
                           (= (elf64-get-u8 exp-raw-bv 2) 76)
                           (= (elf64-get-u8 exp-raw-bv 3) 70))
                      exp-raw-bv
                      (let ((p (open-input-file expected-path)))
                        (let ((form (read p)))
                          (close-input-port p)
                          form))))
                 (cmp (elf-verify-text-bytes exp-obj actual-bv fn-sym)))
            (if (and (pair? cmp) (eq? (car cmp) 'verified))
                #t
                (begin
                  (proof-report-error!
                   'AXIOM-VERIFY-TEXT-FAIL cmp
                   "Binary .text machine-code verification failed (1:1 mismatch or malformed ELF)"
                   "Rebuild from verified LIR or inspect tampering offset.")
                  #f))))))
