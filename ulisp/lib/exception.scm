;;; =======================================================================
;;; ULisp Standard Library: Exception Handling Substrate (R7RS Section 6.11)
;;; Conforms to DSN-33 Architecture Specification, Issue #531 & Issue #561
;;; Traceability: ulisp/docs/r7rs_specification_compliance.md
;;; =======================================================================

;; ---------------------------------------------------------------------
;; §6.11 Exceptions: error-object?
;; ---------------------------------------------------------------------
(define (error-object? obj)
  (and (pair? obj)
       (or (eq? (car obj) 'error-object)
           (eq? (car obj) 'read-error)
           (eq? (car obj) 'file-error)
           (eq? (car obj) 'json-error))))

;; ---------------------------------------------------------------------
;; §6.11 Exceptions: error-object-message
;; ---------------------------------------------------------------------
(define (error-object-message obj)
  (if (error-object? obj)
      (cadr obj)
      (raise (list 'error-object "error-object-message: expected error-object" obj))))

;; ---------------------------------------------------------------------
;; §6.11 Exceptions: error-object-irritants
;; ---------------------------------------------------------------------
(define (error-object-irritants obj)
  (if (error-object? obj)
      (cddr obj)
      (raise (list 'error-object "error-object-irritants: expected error-object" obj))))

;; ---------------------------------------------------------------------
;; §6.11 Exceptions: error-object-traceback (Issue #604)
;; ---------------------------------------------------------------------
(define (error-object-traceback obj)
  '())

;; ---------------------------------------------------------------------
;; §6.11 Exceptions: file-error?
;; ---------------------------------------------------------------------
(define (file-error? obj)
  (and (pair? obj) (eq? (car obj) 'file-error)))

;; ---------------------------------------------------------------------
;; §6.11 Exceptions: read-error?
;; ---------------------------------------------------------------------
(define (read-error? obj)
  (and (pair? obj)
       (or (eq? (car obj) 'read-error)
           (eq? (car obj) 'json-error))))

;; ---------------------------------------------------------------------
;; §6.11 Exceptions: with-exception-handler, raise-continuable & raise
;;   Supports dynamic continuable resumption AND non-continuable handler
;;   return secondary-exception semantics (CWE-755).
;; ---------------------------------------------------------------------
(define *r7rs-handler-stack* (cons '() '()))

(define (%r7rs-with-exception-handler handler thunk)
  (let* ((saved (car *r7rs-handler-stack*))
         (wrapped-handler
          (lambda (exn)
            (set-car! *r7rs-handler-stack* saved)
            (let ((res (handler exn)))
              (raise (list 'error-object "exception handler returned from non-continuable raise" res))))))
    (dynamic-wind
      (lambda ()
        (set-car! *r7rs-handler-stack* (cons handler saved)))
      (lambda ()
        (%with-handler wrapped-handler thunk))
      (lambda ()
        (set-car! *r7rs-handler-stack* saved)))))

(define (with-exception-handler handler thunk)
  (%r7rs-with-exception-handler handler thunk))

(define (raise-continuable obj)
  (let ((cur (car *r7rs-handler-stack*)))
    (if (pair? cur)
        (let ((h (car cur))
              (rest (cdr cur)))
          (dynamic-wind
            (lambda ()
              (set-car! *r7rs-handler-stack* rest))
            (lambda ()
              (h obj))
            (lambda ()
              (set-car! *r7rs-handler-stack* cur))))
        (raise obj))))

(define (%r7rs-raise obj)
  (let ((cur (car *r7rs-handler-stack*)))
    (if (pair? cur)
        (let ((h (car cur))
              (rest (cdr cur)))
          (let ((res
                 (dynamic-wind
                   (lambda ()
                     (set-car! *r7rs-handler-stack* rest))
                   (lambda ()
                     (h obj))
                   (lambda ()
                     (set-car! *r7rs-handler-stack* cur)))))
            (raise (list 'error-object "exception handler returned from non-continuable raise" res))))
        (raise obj))))
