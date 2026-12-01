;;; =======================================================================
;;; ULisp Script: generate_spec_lir.scm
;;; Auto-generates Section 3 (Opcode Dictionary) of docs/spec_lir.md from
;;; the single source of truth `define-lir-op` registry in
;;; lir/lir_semantics.scm.
;;; Conforms to DSN-33-42 and Issue #997.
;;; =======================================================================

(define *lir-doc-categories*
  '((control-flow     "3.1 制御フロー命令 (Control Flow)")
    (call-abi         "3.2 手続き呼出・ABI 命令 (Procedure Calls & ABI)")
    (memory           "3.3 データ転送・メモリ・定数命令 (Data Transfer & Memory)")
    (arithmetic-logic "3.4 算術・論理・ビット演算命令 (Arithmetic & Logic)")
    (float-sse2       "3.5 浮動小数点・SSE2 命令 (Floating-Point & SSE2)")
    (runtime-gc       "3.6 アロケーション・ランタイム・GC・継続・多値・例外制御 (Runtime, GC, CC & Values)")
    (misc             "3.7 拡張・属性・その他命令 (Misc & Extensions)")))

(define (spec-doc-arity-str s)
  (let ((amin (lir-op-spec-arity-min s))
        (amax (lir-op-spec-arity-max s)))
    (cond
      ((and (number? amax) (= amin amax))
       (string-append (number->string (- amin 1)) "引数"))
      ((number? amax)
       (string-append (number->string (- amin 1)) ".." (number->string (- amax 1)) "引数"))
      (else
       (string-append (number->string (- amin 1)) "+引数")))))

(define (spec-doc-mem-str s)
  (let* ((op (lir-op-spec-name s))
         (m ((lir-op-spec-mem-effect-fn s) (list op))))
    (cond
      ((eq? m 'none) "なし")
      ((eq? m 'read) "読出")
      ((eq? m 'write) "書込")
      ((eq? m 'barrier) "バリア")
      (else (symbol->string m)))))

(define (spec-doc-escape-md str)
  (let ((len (string-length str)))
    (let loop ((i 0) (acc '()))
      (if (>= i len)
          (list->string (reverse acc))
          (let ((ch (string-ref str i)))
            (if (char=? ch #\|)
                (loop (+ i 1) (cons #\| (cons #\\ acc)))
                (loop (+ i 1) (cons ch acc))))))))

(define (spec-doc-emit-category heading cat specs)
  (let ((matching
         (let loop ((xs specs) (acc '()))
           (if (null? xs)
               (reverse acc)
               (if (eq? (lir-op-spec-category (car xs)) cat)
                   (loop (cdr xs) (cons (car xs) acc))
                   (loop (cdr xs) acc))))))
    (if (not (null? matching))
        (begin
          (display "### ")
          (display heading)
          (newline)
          (newline)
          (display "| オペコード | 構文形式 | アリティ | メモリ効果 | 意味論 |\n")
          (display "| :--- | :--- | :--- | :--- | :--- |\n")
          (for-each
           (lambda (s)
             (display "| `")
             (display (lir-op-spec-name s))
             (display "` | `")
             (display (spec-doc-escape-md (lir-op-spec-syntax s)))
             (display "` | ")
             (display (spec-doc-arity-str s))
             (display " | ")
             (display (spec-doc-mem-str s))
             (display " | ")
             (display (spec-doc-escape-md (lir-op-spec-summary s)))
             (display " |\n"))
           matching)
          (newline)))))

(define (spec-doc-emit-all-tables)
  (let ((specs (all-lir-op-specs)))
    (for-each
     (lambda (cat-entry)
       (spec-doc-emit-category (cadr cat-entry) (car cat-entry) specs))
     *lir-doc-categories*)))

(define (spec-doc-string-contains? haystack needle)
  (let ((hlen (string-length haystack))
        (nlen (string-length needle)))
    (if (> nlen hlen)
        #f
        (let loop ((i 0))
          (cond
            ((> (+ i nlen) hlen) #f)
            ((string=? (substring haystack i (+ i nlen)) needle) #t)
            (else (loop (+ i 1))))))))

(define (spec-doc-read-lines path)
  (call-with-input-file path
    (lambda (port)
      (let loop ((acc '()))
        (let ((line (read-line port)))
          (if (eof-object? line)
              (reverse acc)
              (loop (cons line acc))))))))

(define (generate-spec-lir-md path)
  (let ((lines (spec-doc-read-lines path)))
    (let loop ((xs lines) (state 'before))
      (if (null? xs)
          (if (not (eq? state 'after))
              (error "generate-spec-lir-md: missing LIR_SEMANTICS_TABLE markers in" path))
          (let ((line (car xs)))
            (cond
              ((eq? state 'before)
               (display line)
               (newline)
               (if (spec-doc-string-contains? line "<!-- BEGIN LIR_SEMANTICS_TABLE -->")
                   (begin
                     (spec-doc-emit-all-tables)
                     (loop (cdr xs) 'inside))
                   (loop (cdr xs) 'before)))
              ((eq? state 'inside)
               (if (spec-doc-string-contains? line "<!-- END LIR_SEMANTICS_TABLE -->")
                   (begin
                     (display line)
                     (newline)
                     (loop (cdr xs) 'after))
                   (loop (cdr xs) 'inside)))
              (else
               (display line)
               (newline)
               (loop (cdr xs) 'after))))))))

(generate-spec-lir-md "docs/spec_lir.md")
