;;; =======================================================================
;;; ULisp Compiler Component: Pretty Diagnostic Reporter
;;; Conforms to DSN-33-02 §3.4, DSN-38 §1/§2 & Issue #833
;;; Provides Clang/Rustc-style pretty diagnostics with line snippets,
;;; carets, underlines, macro expansion traces, similar symbol help,
;;; and configurable ANSI color support (--color=auto|always|never).
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 1. Global Diagnostic Configuration & State
;;; -----------------------------------------------------------------------

(define *diagnostic-color-mode* (cons 'auto '())) ; 'auto | 'always | 'never
(define *diagnostic-error-count* (cons 0 '()))
(define *diagnostic-warning-count* (cons 0 '()))
(define *diagnostic-isatty-override* (cons #f '()))
(define *diagnostic-source-cache* (cons '() '())) ; ((file . #(line0 line1 ...)) ...)

(define *diagnostic-max-source-lines* 4096)
(define *diagnostic-max-line-len* 256)

;; Issue #993: Dual Output Format & SARIF 2.1.0 State
;; Issue #1015: Structured ast-path & fix-hint (patch ...) Metadata Table
(define *diagnostic-format-mode* (cons 'human '())) ; 'human | 'sexpr | 'sexpr-pretty | 'sarif
(define *diagnostic-suppress-output* (cons #f '()))
(define *diagnostic-sarif-out-path* (cons #f '()))
(define *diagnostic-collected-list* (cons '() '()))
(define *diagnostic-sarif-emitted* (cons #f '()))
(define *sast-rule-catalog* (cons '() '())) ; ((code cwe-id short-name help-uri) ...)
(define *diagnostic-meta-table* (cons '() '())) ; ((diag . (ast-path . fix-hint)) ...)

(define (reset-diagnostic-state!)
  (set-car! *diagnostic-error-count* 0)
  (set-car! *diagnostic-warning-count* 0)
  (set-car! *diagnostic-source-cache* '())
  (set-car! *diagnostic-collected-list* '())
  (set-car! *diagnostic-sarif-emitted* #f)
  (set-car! *diagnostic-meta-table* '()))

(define (%diag-meta-entry diag)
  (let ((hit (assq diag (car *diagnostic-meta-table*))))
    (if hit
        hit
        (let ((e (cons diag (cons #f #f))))
          (set-car! *diagnostic-meta-table* (cons e (car *diagnostic-meta-table*)))
          e))))

(define (diagnostic-set-ast-path! diag path)
  (let ((e (%diag-meta-entry diag)))
    (set-car! (cdr e) path)
    diag))

(define (diagnostic-ast-path diag)
  (let ((hit (assq diag (car *diagnostic-meta-table*))))
    (if hit (cadr hit) #f)))

(define (diagnostic-set-fix-hint! diag patch-sexpr)
  (let ((e (%diag-meta-entry diag)))
    (set-cdr! (cdr e) patch-sexpr)
    diag))

(define (diagnostic-fix-hint diag)
  (let ((hit (assq diag (car *diagnostic-meta-table*))))
    (if hit (cddr hit) #f)))

(define (diagnostic-collected-list)
  (car *diagnostic-collected-list*))

(define (set-diagnostic-format-mode! mode)
  (let ((m (cond
             ((symbol? mode) mode)
             ((string? mode) (string->symbol mode))
             (else 'human))))
    (if (memq m '(human sexpr sexpr-pretty sarif))
        (set-car! *diagnostic-format-mode* m)
        (set-car! *diagnostic-format-mode* 'human))))

(define (set-diagnostic-suppress-output! flag)
  (set-car! *diagnostic-suppress-output* (if flag #t #f))
  (car *diagnostic-suppress-output*))

(define (diagnostic-suppress-output?)
  (car *diagnostic-suppress-output*))

(define (diagnostic-format-mode)
  (car *diagnostic-format-mode*))

(define (diagnostic-safe-output-path? path)
  (if (not (string? path))
      #f
      (let ((len (string-length path)))
        (if (= len 0)
            #f
            (let loop ((i 0) (seg-start 0) (ok? #t))
              (cond
                ((not ok?) #f)
                ((>= i len)
                 (let ((seg (substring path seg-start len)))
                   (not (string=? seg ".."))))
                (else
                 (let* ((ch (string-ref path i))
                        (code (char->integer ch)))
                   (cond
                     ((= code 0) #f)
                     ((or (char=? ch #\/) (char=? ch #\\))
                      (let ((seg (substring path seg-start i)))
                        (if (string=? seg "..")
                            #f
                            (loop (+ i 1) (+ i 1) #t))))
                     (else
                      (loop (+ i 1) seg-start #t)))))))))))

(define (set-diagnostic-sarif-out! path)
  (if (not path)
      (set-car! *diagnostic-sarif-out-path* #f)
      (if (not (diagnostic-safe-output-path? path))
          (error "diagnostic: unsafe SARIF output path (THREAT-993-1)" path)
          (begin
            (set-car! *diagnostic-sarif-out-path* path)
            (set-car! *diagnostic-sarif-emitted* #f)))))

(define (diagnostic-sarif-out)
  (car *diagnostic-sarif-out-path*))

(define (register-sast-rule! code cwe-id short-name help-uri)
  (let* ((sym (if (symbol? code) code (string->symbol code)))
         (cur (car *sast-rule-catalog*))
         (filtered (let loop ((xs cur) (acc '()))
                     (if (null? xs)
                         (reverse acc)
                         (if (eq? (caar xs) sym)
                             (loop (cdr xs) acc)
                             (loop (cdr xs) (cons (car xs) acc))))))
         (entry (list sym cwe-id short-name help-uri)))
    (set-car! *sast-rule-catalog* (cons entry filtered))
    entry))

(define (lookup-sast-rule code)
  (let ((sym (cond
               ((symbol? code) code)
               ((string? code) (string->symbol code))
               (else #f))))
    (if sym
        (assq sym (car *sast-rule-catalog*))
        #f)))

(define (diagnostic-error-count)
  (car *diagnostic-error-count*))

(define (diagnostic-warning-count)
  (car *diagnostic-warning-count*))

(define (set-diagnostic-color-mode! mode)
  (if (memq mode '(auto always never))
      (set-car! *diagnostic-color-mode* mode)
      (set-car! *diagnostic-color-mode* 'auto)))

(define (diagnostic-color-mode)
  (car *diagnostic-color-mode*))

(define (set-diagnostic-isatty-override! val)
  (set-car! *diagnostic-isatty-override* val))

(define (diagnostic-color-enabled?)
  (let ((mode (car *diagnostic-color-mode*)))
    (cond
      ((eq? mode 'never) #f)
      ((eq? mode 'always) #t)
      (else
       ;; 'auto mode: check NO_COLOR and TERM environment variables
       (let ((no-color (sys-getenv "NO_COLOR"))
             (term (sys-getenv "TERM"))
             (override (car *diagnostic-isatty-override*)))
         (cond
           ((and (string? no-color) (> (string-length no-color) 0)) #f)
           ((and (string? term) (string=? term "dumb")) #f)
           ((boolean? override) override)
           (else #t)))))))

;;; -----------------------------------------------------------------------
;;; 2. ANSI Escape Codes
;;; -----------------------------------------------------------------------

(define *esc-char* (integer->char 27))
(define *ansi-reset-str*   (string *esc-char* #\[ #\0 #\m))
(define *ansi-bold-str*    (string *esc-char* #\[ #\1 #\m))
(define *ansi-red-str*     (string *esc-char* #\[ #\1 #\; #\3 #\1 #\m))
(define *ansi-yellow-str*  (string *esc-char* #\[ #\1 #\; #\3 #\3 #\m))
(define *ansi-cyan-str*    (string *esc-char* #\[ #\1 #\; #\3 #\6 #\m))
(define *ansi-green-str*   (string *esc-char* #\[ #\1 #\; #\3 #\2 #\m))
(define *ansi-dim-str*     (string *esc-char* #\[ #\2 #\m))
(define *ansi-gutter-str*  (string *esc-char* #\[ #\3 #\6 #\m))

(define (diagnostic-color-reset)
  (if (diagnostic-color-enabled?) *ansi-reset-str* ""))

(define (diagnostic-color-bold)
  (if (diagnostic-color-enabled?) *ansi-bold-str* ""))

(define (diagnostic-color-red)
  (if (diagnostic-color-enabled?) *ansi-red-str* ""))

(define (diagnostic-color-yellow)
  (if (diagnostic-color-enabled?) *ansi-yellow-str* ""))

(define (diagnostic-color-cyan)
  (if (diagnostic-color-enabled?) *ansi-cyan-str* ""))

(define (diagnostic-color-green)
  (if (diagnostic-color-enabled?) *ansi-green-str* ""))

(define (diagnostic-color-dim)
  (if (diagnostic-color-enabled?) *ansi-dim-str* ""))

(define (diagnostic-color-gutter)
  (if (diagnostic-color-enabled?) *ansi-gutter-str* ""))

;;; -----------------------------------------------------------------------
;;; 3. Diagnostic Data Structure (<diagnostic>)
;;; -----------------------------------------------------------------------

(define-record-type <diagnostic>
  (%make-diagnostic-raw level code span message labels-box notes-box help-box)
  diagnostic?
  (level       diagnostic-level)
  (code        diagnostic-code)
  (span        diagnostic-span)
  (message     diagnostic-message)
  (labels-box  %diagnostic-labels-box)
  (notes-box   %diagnostic-notes-box)
  (help-box    %diagnostic-help-box))

(define (diagnostic-labels diag)
  (car (%diagnostic-labels-box diag)))

(define (diagnostic-notes diag)
  (car (%diagnostic-notes-box diag)))

(define (diagnostic-help diag)
  (car (%diagnostic-help-box diag)))

(define (make-diagnostic level code span message)
  (let* ((clean-level (if (memq level '(error warning note help)) level 'error))
         (clean-code (cond
                       ((symbol? code) code)
                       ((string? code) (string->symbol code))
                       (else #f)))
         (dspan (cond
                  ((dual-source-span? span) span)
                  ((and (ast-has-span? span) (dual-source-span? (ast-source-span span)))
                   (ast-source-span span))
                  (else #f)))
         (clean-span (cond
                       ((dual-source-span? span) (dual-source-span->source-span span))
                       ((source-span? span) span)
                       ((source-loc? span) (ast-source-span span))
                       ((ast-has-span? span)
                        (let ((s (ast-source-span span)))
                          (if (dual-source-span? s)
                              (dual-source-span->source-span s)
                              s)))
                       (else #f)))
         (clean-msg (if (string? message)
                        message
                        (let ((p (open-output-string)))
                          (display message p)
                          (get-output-string p))))
         (diag (%make-diagnostic-raw clean-level clean-code clean-span clean-msg
                                     (cons '() '())
                                     (cons '() '())
                                     (cons '() '()))))
    (if (and dspan
             (string? (span-interp-file dspan))
             (not (string=? (span-interp-file dspan) "<unknown>")))
        (diagnostic-add-note! diag
                              (string-append "evaluator context: "
                                             (span-interp-file dspan)
                                             ":"
                                             (number->string (span-interp-line dspan)))))
    diag))

(define (diagnostic-add-label! diag span label-text)
  (let* ((box (%diagnostic-labels-box diag))
         (clean-span (cond
                       ((dual-source-span? span) (dual-source-span->source-span span))
                       ((source-span? span) span)
                       ((source-loc? span) (ast-source-span span))
                       ((ast-has-span? span)
                        (let ((s (ast-source-span span)))
                          (if (dual-source-span? s)
                              (dual-source-span->source-span s)
                              s)))
                       (else #f)))
         (entry (cons clean-span (if (string? label-text) label-text ""))))
    (set-car! box (append (car box) (list entry)))
    diag))

(define (diagnostic-add-note! diag note-item)
  (let ((box (%diagnostic-notes-box diag)))
    (set-car! box (append (car box) (list note-item)))
    diag))

(define (diagnostic-add-help! diag help-str)
  (let ((box (%diagnostic-help-box diag))
        (clean-help (if (string? help-str) help-str "")))
    (set-car! box (append (car box) (list clean-help)))
    diag))

;;; -----------------------------------------------------------------------
;;; 4. Source Line Caching & Sanitization (THREAT-833-1, THREAT-833-3)
;;; -----------------------------------------------------------------------

(define (sanitize-diagnostic-line-chars line)
  (let* ((len (string-length line))
         (out (make-string len)))
    (let loop ((i 0))
      (if (>= i len)
          out
          (let* ((ch (string-ref line i))
                 (code (char->integer ch)))
            (cond
              ;; Preserve TAB
              ((= code 9)
               (string-set! out i #\space))
              ;; Sanitize ASCII control characters (< 32, DEL 127)
              ((or (< code 32) (= code 127))
               (string-set! out i #\space))
              (else
               (string-set! out i ch)))
            (loop (+ i 1)))))))

(define (truncate-diagnostic-line line)
  (if (> (string-length line) *diagnostic-max-line-len*)
      (string-append (substring line 0 *diagnostic-max-line-len*) " ...")
      line))

(define (string-contains? str sub)
  (let ((len-str (string-length str))
        (len-sub (string-length sub)))
    (if (= len-sub 0)
        #t
        (if (> len-sub len-str)
            #f
            (let loop ((i 0))
              (if (> (+ i len-sub) len-str)
                  #f
                  (let check ((j 0))
                    (if (= j len-sub)
                        #t
                        (if (char=? (string-ref str (+ i j)) (string-ref sub j))
                            (check (+ j 1))
                            (loop (+ i 1)))))))))))

(define (diagnostic-register-source-lines! file-path lines-vector)
  (if (and (string? file-path) (vector? lines-vector))
      (let ((clean (sanitize-source-path file-path)))
        (set-car! *diagnostic-source-cache*
                  (cons (cons clean lines-vector)
                        (car *diagnostic-source-cache*))))))

(define (diagnostic-register-source-string! file-path source-string)
  (if (and (string? file-path) (string? source-string))
      (let ((len (string-length source-string)))
        (let loop ((i 0) (start 0) (acc '()))
          (cond
            ((>= i len)
             (let* ((last-line (substring source-string start len))
                    (all-lines (reverse (cons last-line acc)))
                    (vec (list->vector all-lines)))
               (diagnostic-register-source-lines! file-path vec)))
            ((char=? (string-ref source-string i) #\newline)
             (let ((line (substring source-string start i)))
               (loop (+ i 1) (+ i 1) (cons line acc))))
            (else
             (loop (+ i 1) start acc)))))))

(define (diagnostic-load-file-lines file-path)
  (if (not (string? file-path))
      #f
      (let* ((clean (sanitize-source-path file-path))
             (entry (assoc clean (car *diagnostic-source-cache*))))
        (if entry
            (cdr entry)
            (if (or (string=? clean "<unknown>")
                    (string=? clean "")
                    (string=? clean "none")
                    (string=? clean "-")
                    (not (file-exists? clean)))
                #f
                (let ((p (open-input-file clean)))
                  (if (not p)
                      #f
                      (guard (ex (else
                                  (close-input-port p)
                                  #f))
                        (let loop ((lines '()) (count 0))
                          (if (>= count *diagnostic-max-source-lines*)
                              (begin
                                (close-input-port p)
                                (let ((vec (list->vector (reverse lines))))
                                  (diagnostic-register-source-lines! clean vec)
                                  vec))
                              (let ((line (port-read-line p)))
                                (if (eof-object? line)
                                    (begin
                                      (close-input-port p)
                                      (let ((vec (list->vector (reverse lines))))
                                        (diagnostic-register-source-lines! clean vec)
                                        vec))
                                    (loop (cons line lines) (+ count 1))))))))))))))

(define (diagnostic-get-source-line file-path line-no)
  (if (or (not (integer? line-no)) (< line-no 1))
      #f
      (let ((vec (diagnostic-load-file-lines file-path)))
        (if (not vec)
            #f
            (let ((idx (- line-no 1)))
              (if (and (>= idx 0) (< idx (vector-length vec)))
                  (truncate-diagnostic-line
                   (sanitize-diagnostic-line-chars (vector-ref vec idx)))
                  #f))))))

;;; -----------------------------------------------------------------------
;;; 5. Visual Formatting Engine (Clang / Rustc Style)
;;; -----------------------------------------------------------------------

(define (%diagnostic-make-string-fill len ch)
  (let ((s (make-string (max 0 len))))
    (let loop ((i 0))
      (if (>= i len)
          s
          (begin
            (string-set! s i ch)
            (loop (+ i 1)))))))

(define (diagnostic-pad-spaces count)
  (%diagnostic-make-string-fill count #\space))

(define (format-diagnostic diag)
  (let* ((p (open-output-string))
         (lvl (diagnostic-level diag))
         (code (diagnostic-code diag))
         (span (diagnostic-span diag))
         (msg (diagnostic-message diag))
         (lvl-str (cond
                    ((eq? lvl 'error) "error")
                    ((eq? lvl 'warning) "warning")
                    ((eq? lvl 'note) "note")
                    ((eq? lvl 'help) "help")
                    (else "error")))
         (lvl-color (cond
                      ((eq? lvl 'error) (diagnostic-color-red))
                      ((eq? lvl 'warning) (diagnostic-color-yellow))
                      ((eq? lvl 'note) (diagnostic-color-cyan))
                      ((eq? lvl 'help) (diagnostic-color-green))
                      (else (diagnostic-color-red)))))

    ;; Line 1: Header (e.g. error[S0001]: unbound variable)
    (display lvl-color p)
    (display lvl-str p)
    (if code
        (begin
          (display "[" p)
          (display (if (symbol? code) (symbol->string code) code) p)
          (display "]" p)))
    (display (diagnostic-color-bold) p)
    (display ": " p)
    (display msg p)
    (display (diagnostic-color-reset) p)
    (newline p)

    ;; Line 2+: Source Location & Snippet
    (if span
        (let* ((file (span-file span))
               (s-line (span-start-line span))
               (s-col (span-start-col span))
               (e-line (span-end-line span))
               (e-col (span-end-col span))
               (s-line-str (number->string s-line))
               (gutter-width (string-length s-line-str))
               (gutter-pad (diagnostic-pad-spaces gutter-width)))

          ;; Location arrow: --> file:line:col
          (display (diagnostic-color-cyan) p)
          (display "  --> " p)
          (display (diagnostic-color-reset) p)
          (display file p)
          (display ":" p)
          (display s-line p)
          (display ":" p)
          (display s-col p)
          (newline p)

          ;; Source snippet if line is loadable
          (let ((source-line (diagnostic-get-source-line file s-line)))
            (if source-line
                (let* ((col-offset (max 0 (- s-col 1)))
                       (col-span (if (and (= s-line e-line) (>= e-col s-col))
                                     (+ 1 (- e-col s-col))
                                     1))
                       (safe-caret-len (max 1 (min col-span 80)))
                       (caret-ch (if (eq? lvl 'error) #\^ (if (eq? lvl 'warning) #\^ #\-)))
                       (labels (diagnostic-labels diag))
                       (label-text (if (pair? labels)
                                       (cdr (car labels))
                                       "")))
                  ;; Empty gutter line
                  (display gutter-pad p)
                  (display (diagnostic-color-gutter) p)
                  (display " |" p)
                  (display (diagnostic-color-reset) p)
                  (newline p)

                  ;; Source code line
                  (display s-line-str p)
                  (display (diagnostic-color-gutter) p)
                  (display " | " p)
                  (display (diagnostic-color-reset) p)
                  (display source-line p)
                  (newline p)

                  ;; Carets / underline line
                  (display gutter-pad p)
                  (display (diagnostic-color-gutter) p)
                  (display " | " p)
                  (display (diagnostic-color-reset) p)
                  (display (diagnostic-pad-spaces col-offset) p)
                  (display lvl-color p)
                  (display (%diagnostic-make-string-fill safe-caret-len caret-ch) p)
                  (if (and (string? label-text) (> (string-length label-text) 0))
                      (begin
                        (display " " p)
                        (display label-text p)))
                  (display (diagnostic-color-reset) p)
                  (newline p))))

          ;; Macro origin trace
          (let loop-macro ((cur-origin (span-macro-origin span)))
            (if (and cur-origin (source-span? cur-origin))
                (begin
                  (display "   " p)
                  (display (diagnostic-color-cyan) p)
                  (display "= note: " p)
                  (display (diagnostic-color-reset) p)
                  (display "expanded from macro at " p)
                  (display (span-file cur-origin) p)
                  (display ":" p)
                  (display (span-start-line cur-origin) p)
                  (display ":" p)
                  (display (span-start-col cur-origin) p)
                  (newline p)
                  (loop-macro (span-macro-origin cur-origin)))))))

    ;; Secondary Notes
    (let loop-notes ((ns (diagnostic-notes diag)))
      (if (pair? ns)
          (let ((note (car ns)))
            (display "   " p)
            (display (diagnostic-color-cyan) p)
            (display "= note: " p)
            (display (diagnostic-color-reset) p)
            (cond
              ((string? note)
               (display note p))
              ((and (pair? note) (source-span? (car note)))
               (display (cdr note) p)
               (display " (at " p)
               (display (span-file (car note)) p)
               (display ":" p)
               (display (span-start-line (car note)) p)
               (display ":" p)
               (display (span-start-col (car note)) p)
               (display ")" p))
              (else
               (display note p)))
            (newline p)
            (loop-notes (cdr ns)))))

    ;; Fix-it / Help suggestions
    (let loop-help ((hs (diagnostic-help diag)))
      (if (pair? hs)
          (let ((h (car hs)))
            (display "   " p)
            (display (diagnostic-color-green) p)
            (display "= help: " p)
            (display (diagnostic-color-reset) p)
            (display h p)
            (newline p)
            (loop-help (cdr hs)))))

    (get-output-string p)))

(define (diagnostic-default-error-port)
  (cond
    ((and (procedure? get-compiler-error-port) (not (null? (get-compiler-error-port))))
     (get-compiler-error-port))
    ((and (procedure? current-error-port) (not (null? (current-error-port))))
     (current-error-port))
    (else *stdout-port*)))

(define (render-diagnostic diag port)
  (let ((formatted (format-diagnostic diag)))
    (display formatted port)))

(define (render-diagnostic-default diag)
  (render-diagnostic diag (diagnostic-default-error-port)))

(define (report-diagnostic diag)
  (let ((lvl (diagnostic-level diag))
        (fmt (car *diagnostic-format-mode*)))
    (set-car! *diagnostic-collected-list*
              (append (car *diagnostic-collected-list*) (list diag)))
    (cond
      ((eq? lvl 'error)
       (set-car! *diagnostic-error-count* (+ (car *diagnostic-error-count*) 1)))
      ((eq? lvl 'warning)
       (set-car! *diagnostic-warning-count* (+ (car *diagnostic-warning-count*) 1))))
    (if (not (car *diagnostic-suppress-output*))
        (cond
          ((eq? fmt 'sexpr)
           (let ((p (diagnostic-default-error-port)))
             (display (format-diagnostic-sexpr diag) p)
             (newline p)))
          ((eq? fmt 'sexpr-pretty)
           (let ((p (diagnostic-default-error-port)))
             (display (format-diagnostic-sexpr-pretty diag) p)
             (newline p)))
          ((eq? fmt 'sarif)
           ;; Deferred single-document JSON emission via finalize-diagnostics!
           #t)
          (else
           (render-diagnostic diag (diagnostic-default-error-port)))))))

;;; -----------------------------------------------------------------------
;;; 5b. S-Expression & OASIS SARIF 2.1.0 Formatters (Issue #993)
;;; -----------------------------------------------------------------------

(define (%diag-code-str code)
  (cond
    ((symbol? code) (symbol->string code))
    ((string? code) code)
    (else "ULISP-DIAG")))

(define (%diag-rule-cwe code)
  (let ((entry (lookup-sast-rule code)))
    (if (and entry (pair? (cdr entry)) (cadr entry))
        (cadr entry)
        "")))

(define (%build-diagnostic-sexpr diag)
  (let* ((code (diagnostic-code diag))
         (cwe (%diag-rule-cwe code))
         (lvl (diagnostic-level diag))
         (sp (diagnostic-span diag))
         (file (if (and sp (string? (span-file sp))) (span-file sp) "<unknown>"))
         (line (if (and sp (integer? (span-start-line sp))) (span-start-line sp) 0))
         (col (if (and sp (integer? (span-start-col sp))) (span-start-col sp) 0))
         (notes (map (lambda (n)
                       (cond
                         ((string? n) n)
                         ((and (pair? n) (string? (cdr n))) (cdr n))
                         (else "")))
                     (diagnostic-notes diag)))
         (helps (diagnostic-help diag))
         (ast-path (diagnostic-ast-path diag))
         (fix-hint (diagnostic-fix-hint diag))
         (base-fields (list 'diagnostic
                            (list 'code (if (symbol? code) code (string->symbol (%diag-code-str code))))
                            (list 'cwe cwe)
                            (list 'level lvl)
                            (list 'location
                                  (list 'file file)
                                  (list 'line line)
                                  (list 'col col))
                            (list 'message (diagnostic-message diag))
                            (list 'notes notes)
                            (list 'help helps)))
         (extra-fields (let* ((e1 (if fix-hint (list (list 'fix-hint fix-hint)) '()))
                              (e2 (if ast-path (cons (list 'ast-path ast-path) e1) e1)))
                         e2)))
    (if (null? extra-fields)
        base-fields
        (append base-fields extra-fields))))

(define (format-diagnostic-sexpr diag)
  (let ((sexpr (%build-diagnostic-sexpr diag))
        (p (open-output-string)))
    (write sexpr p)
    (get-output-string p)))

(define (format-diagnostic-sexpr-pretty diag)
  (let ((sexpr (%build-diagnostic-sexpr diag))
        (p (open-output-string)))
    (display "(diagnostic" p)
    (let loop ((fields (cdr sexpr)))
      (if (null? fields)
          (begin
            (display ")" p)
            (get-output-string p))
          (begin
            (display "\n  " p)
            (write (car fields) p)
            (loop (cdr fields)))))))

(define *sarif-hex-digits* "0123456789abcdef")

(define (sarif-json-escape-string str)
  (let ((p (open-output-string))
        (len (string-length str)))
    (display "\"" p)
    (let loop ((i 0))
      (if (< i len)
          (let* ((ch (string-ref str i))
                 (c (char->integer ch)))
            (cond
              ((char=? ch #\") (display "\\\"" p))
              ((char=? ch #\\) (display "\\\\" p))
              ((= c 10) (display "\\n" p))
              ((= c 13) (display "\\r" p))
              ((= c 9) (display "\\t" p))
              ((or (< c 32) (= c 127))
               (display "\\u00" p)
               (display (string-ref *sarif-hex-digits* (quotient c 16)) p)
               (display (string-ref *sarif-hex-digits* (modulo c 16)) p))
              (else
               (display ch p)))
            (loop (+ i 1)))))
    (display "\"" p)
    (get-output-string p)))

(define (%sarif-level-str lvl)
  (cond
    ((eq? lvl 'error) "error")
    ((eq? lvl 'warning) "warning")
    (else "note")))

(define (%sarif-collect-used-rules diags)
  (let ((catalog (car *sast-rule-catalog*)))
    (let loop ((ds diags) (seen '()) (acc (reverse catalog)))
      (if (null? ds)
          (reverse acc)
          (let* ((code (diagnostic-code (car ds)))
                 (csym (cond
                         ((symbol? code) code)
                         ((string? code) (string->symbol code))
                         (else 'ULISP-DIAG))))
            (if (or (memq csym seen) (assq csym catalog))
                (loop (cdr ds) (cons csym seen) acc)
                (loop (cdr ds)
                      (cons csym seen)
                      (cons (list csym "" (symbol->string csym) "") acc))))))))

(define (%sarif-emit-rule-json entry p)
  (let ((id-str (symbol->string (car entry)))
        (cwe (if (and (pair? (cdr entry)) (cadr entry)) (cadr entry) ""))
        (short-name (if (and (pair? (cddr entry)) (caddr entry)) (caddr entry) "")))
    (display "{\"id\":" p)
    (display (sarif-json-escape-string id-str) p)
    (display ",\"name\":" p)
    (display (sarif-json-escape-string (if (> (string-length short-name) 0) short-name id-str)) p)
    (display ",\"shortDescription\":{\"text\":" p)
    (display (sarif-json-escape-string (if (> (string-length short-name) 0) short-name id-str)) p)
    (display "}" p)
    (if (and (string? cwe) (> (string-length cwe) 0))
        (begin
          (display ",\"properties\":{\"tags\":[" p)
          (display (sarif-json-escape-string cwe) p)
          (display "]}" p)))
    (display "}" p)))

(define (%sarif-emit-result-json diag p)
  (let* ((code (diagnostic-code diag))
         (id-str (%diag-code-str code))
         (cwe (%diag-rule-cwe code))
         (lvl (%sarif-level-str (diagnostic-level diag)))
         (sp (diagnostic-span diag))
         (file (if (and sp (string? (span-file sp)) (> (string-length (span-file sp)) 0))
                   (span-file sp)
                   "<unknown>"))
         (raw-line (if (and sp (integer? (span-start-line sp))) (span-start-line sp) 1))
         (raw-col (if (and sp (integer? (span-start-col sp))) (span-start-col sp) 1))
         (line (if (< raw-line 1) 1 raw-line))
         (col (if (< raw-col 1) 1 raw-col)))
    (display "{\"ruleId\":" p)
    (display (sarif-json-escape-string id-str) p)
    (display ",\"level\":" p)
    (display (sarif-json-escape-string lvl) p)
    (display ",\"message\":{\"text\":" p)
    (display (sarif-json-escape-string (diagnostic-message diag)) p)
    (display "},\"locations\":[{\"physicalLocation\":{\"artifactLocation\":{\"uri\":" p)
    (display (sarif-json-escape-string file) p)
    (display "},\"region\":{\"startLine\":" p)
    (display (number->string line) p)
    (display ",\"startColumn\":" p)
    (display (number->string col) p)
    (display "}}}]" p)
    (if (and (string? cwe) (> (string-length cwe) 0))
        (begin
          (display ",\"properties\":{\"cwe\":" p)
          (display (sarif-json-escape-string cwe) p)
          (display "}" p)))
    (display "}" p)))

(define (format-diagnostics-sarif-json)
  (let* ((diags (car *diagnostic-collected-list*))
         (rules (%sarif-collect-used-rules diags))
         (p (open-output-string)))
    (display "{\"$schema\":\"https://json.schemastore.org/sarif-2.1.0.json\",\"version\":\"2.1.0\",\"runs\":[{\"tool\":{\"driver\":{\"name\":\"ulisp-self-sast\",\"version\":\"1.0.0\",\"rules\":[" p)
    (let rloop ((rs rules) (first? #t))
      (if (not (null? rs))
          (begin
            (if (not first?) (display "," p))
            (%sarif-emit-rule-json (car rs) p)
            (rloop (cdr rs) #f))))
    (display "]}},\"results\":[" p)
    (let dloop ((ds diags) (first? #t))
      (if (not (null? ds))
          (begin
            (if (not first?) (display "," p))
            (%sarif-emit-result-json (car ds) p)
            (dloop (cdr ds) #f))))
    (display "]}]}" p)
    (get-output-string p)))

(define (write-sarif-file! path)
  (if (not (diagnostic-safe-output-path? path))
      (error "write-sarif-file!: unsafe output path (THREAT-993-1)" path)
      (let ((json-str (format-diagnostics-sarif-json))
            (p (open-output-file path)))
        (display json-str p)
        (newline p)
        (close-output-port p)
        #t)))

(define (finalize-diagnostics!)
  (if (not (car *diagnostic-sarif-emitted*))
      (let ((sarif-path (car *diagnostic-sarif-out-path*))
            (fmt (car *diagnostic-format-mode*)))
        (cond
          ((and (string? sarif-path) (> (string-length sarif-path) 0))
           (write-sarif-file! sarif-path)
           (set-car! *diagnostic-sarif-emitted* #t)
           (if (eq? fmt 'sarif)
               (let ((ep (diagnostic-default-error-port)))
                 (display (format-diagnostics-sarif-json) ep)
                 (newline ep))))
          ((eq? fmt 'sarif)
           (let ((ep (diagnostic-default-error-port)))
             (display (format-diagnostics-sarif-json) ep)
             (newline ep))
           (set-car! *diagnostic-sarif-emitted* #t))
          (else #f)))))

(set-car! *diagnostic-finalize-hook* finalize-diagnostics!)

;;; -----------------------------------------------------------------------
;;; 6. High-Level Emission Helpers
;;; -----------------------------------------------------------------------

(define (emit-diagnostic-error code span message help-str)
  (let ((diag (make-diagnostic 'error code span message)))
    (if (and (string? help-str) (> (string-length help-str) 0))
        (diagnostic-add-help! diag help-str))
    (report-diagnostic diag)
    diag))

(define (emit-diagnostic-warning code span message help-str)
  (let ((diag (make-diagnostic 'warning code span message)))
    (if (and (string? help-str) (> (string-length help-str) 0))
        (diagnostic-add-help! diag help-str))
    (report-diagnostic diag)
    diag))

(define (emit-diagnostic-note code span message)
  (let ((diag (make-diagnostic 'note code span message)))
    (report-diagnostic diag)
    diag))
