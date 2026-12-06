;;; =======================================================================
;;; ULisp Standard Library: char.scm
;;; R7RS Section 6.6 & 7.1.3 (scheme char) Characters
;;; Classification, case conversion, and case-insensitive comparison
;;; Conforms to Issue #612
;;; =======================================================================

;; ---------------------------------------------------------------------
;; §6.6 Characters: Character classification predicates
;; ---------------------------------------------------------------------

(define (%code-latin-ext-upper? code)
  (or (and (>= code #x0100) (<= code #x0136) (= (remainder code 2) 0))
      (and (>= code #x0139) (<= code #x0147) (= (remainder code 2) 1))
      (and (>= code #x014A) (<= code #x0176) (= (remainder code 2) 0))
      (= code #x0178) (= code #x0179) (= code #x017B) (= code #x017D)))

(define (%code-latin-ext-lower? code)
  (or (and (>= code #x0101) (<= code #x0137) (= (remainder code 2) 1))
      (= code #x0138)
      (and (>= code #x013A) (<= code #x0148) (= (remainder code 2) 0))
      (= code #x0149)
      (and (>= code #x014B) (<= code #x0177) (= (remainder code 2) 1))
      (= code #x017A) (= code #x017C) (= code #x017E)
      (= code #x017F) (= code #x01F0)))

(define (char-upper-case? c)
  (let ((code (char->integer c)))
    (or (and (>= code 65) (<= code 90))
        (and (>= code #xC0) (<= code #xD6))
        (and (>= code #xD8) (<= code #xDE))
        (%code-latin-ext-upper? code)
        (= code #x0386)
        (and (>= code #x0388) (<= code #x038A))
        (= code #x038C)
        (= code #x038E)
        (= code #x038F)
        (and (>= code #x0391) (<= code #x03A1))
        (and (>= code #x03A3) (<= code #x03AB))
        (and (>= code #x0400) (<= code #x042F)))))

(define (char-lower-case? c)
  (let ((code (char->integer c)))
    (or (and (>= code 97) (<= code 122))
        (and (>= code #xDF) (<= code #xF6))
        (and (>= code #xF8) (<= code #xFF))
        (%code-latin-ext-lower? code)
        (= code #x0390)
        (and (>= code #x03AC) (<= code #x03CE))
        (and (>= code #x0430) (<= code #x045F)))))

(define (char-alphabetic? c)
  (let ((code (char->integer c)))
    (or (char-upper-case? c)
        (char-lower-case? c)
        (= code #x00AA)
        (= code #x00B5)
        (= code #x00BA)
        (and (>= code #x0370) (<= code #x0373))
        (= code #x0376) (= code #x0377)
        (and (>= code #x037B) (<= code #x037D)))))

(define (digit-value c)
  (let ((code (char->integer c)))
    (cond
      ((and (>= code #x0030) (<= code #x0039)) (- code #x0030))
      ((and (>= code #x0660) (<= code #x0669)) (- code #x0660))
      ((and (>= code #x06F0) (<= code #x06F9)) (- code #x06F0))
      ((and (>= code #x0966) (<= code #x096F)) (- code #x0966))
      ((and (>= code #x09E6) (<= code #x09EF)) (- code #x09E6))
      ((and (>= code #x0AE6) (<= code #x0AEF)) (- code #x0AE6))
      ((and (>= code #x0E50) (<= code #x0E59)) (- code #x0E50))
      ((and (>= code #xFF10) (<= code #xFF19)) (- code #xFF10))
      (else #f))))

(define (char-numeric? c)
  (if (digit-value c) #t #f))

(define (char-whitespace? c)
  (let ((code (char->integer c)))
    (or (= code 32)
        (and (>= code 9) (<= code 13))
        (= code #x0085)
        (= code #x00A0)
        (= code #x1680)
        (and (>= code #x2000) (<= code #x200A))
        (= code #x2028)
        (= code #x2029)
        (= code #x202F)
        (= code #x205F)
        (= code #x3000))))

;; ---------------------------------------------------------------------
;; §6.6 Characters: Case conversion & Case folding
;; ---------------------------------------------------------------------

(define (char-upcase c)
  (let ((code (char->integer c)))
    (cond
      ((and (>= code 97) (<= code 122)) (integer->char (- code 32)))
      ((or (and (>= code #xE0) (<= code #xF6))
           (and (>= code #xF8) (<= code #xFE)))
       (integer->char (- code 32)))
      ((and (>= code #x0101) (<= code #x0137) (= (remainder code 2) 1))
       (integer->char (- code 1)))
      ((and (>= code #x013A) (<= code #x0148) (= (remainder code 2) 0))
       (integer->char (- code 1)))
      ((and (>= code #x014B) (<= code #x0177) (= (remainder code 2) 1))
       (integer->char (- code 1)))
      ((or (= code #x017A) (= code #x017C) (= code #x017E))
       (integer->char (- code 1)))
      ((= code #x017F) #\S)
      ((= code #x03AC) (integer->char #x0386))
      ((and (>= code #x03AD) (<= code #x03AF)) (integer->char (- code 37)))
      ((= code #x03C2) (integer->char #x03A3))
      ((or (and (>= code #x03B1) (<= code #x03C1))
           (and (>= code #x03C3) (<= code #x03CB)))
       (integer->char (- code 32)))
      ((= code #x03CC) (integer->char #x038C))
      ((or (= code #x03CD) (= code #x03CE)) (integer->char (- code 63)))
      ((and (>= code #x0430) (<= code #x044F)) (integer->char (- code 32)))
      ((and (>= code #x0450) (<= code #x045F)) (integer->char (- code 80)))
      (else c))))

(define (char-downcase c)
  (let ((code (char->integer c)))
    (cond
      ((and (>= code 65) (<= code 90)) (integer->char (+ code 32)))
      ((or (and (>= code #xC0) (<= code #xD6))
           (and (>= code #xD8) (<= code #xDE)))
       (integer->char (+ code 32)))
      ((and (>= code #x0100) (<= code #x0136) (= (remainder code 2) 0))
       (if (= code #x0130) #\i (integer->char (+ code 1))))
      ((and (>= code #x0139) (<= code #x0147) (= (remainder code 2) 1))
       (integer->char (+ code 1)))
      ((and (>= code #x014A) (<= code #x0176) (= (remainder code 2) 0))
       (integer->char (+ code 1)))
      ((= code #x0178) (integer->char #x00FF))
      ((or (= code #x0179) (= code #x017B) (= code #x017D))
       (integer->char (+ code 1)))
      ((= code #x0386) (integer->char #x03AC))
      ((and (>= code #x0388) (<= code #x038A)) (integer->char (+ code 37)))
      ((= code #x038C) (integer->char #x03CC))
      ((or (= code #x038E) (= code #x038F)) (integer->char (+ code 63)))
      ((or (and (>= code #x0391) (<= code #x03A1))
           (and (>= code #x03A3) (<= code #x03AB)))
       (integer->char (+ code 32)))
      ((and (>= code #x0410) (<= code #x042F)) (integer->char (+ code 32)))
      ((and (>= code #x0400) (<= code #x040F)) (integer->char (+ code 80)))
      (else c))))

(define (char-foldcase c)
  (let ((code (char->integer c)))
    (cond
      ((= code #x017F) #\s)
      ((= code #x03C2) (integer->char #x03C3))
      (else (char-downcase c)))))

;; ---------------------------------------------------------------------
;; §6.6 Characters: Case-insensitive character comparisons
;; ---------------------------------------------------------------------

(define (%char-ci-compare c1 c2)
  (- (char->integer (char-foldcase c1))
     (char->integer (char-foldcase c2))))

(define (char-ci=? c1 c2)
  (= (%char-ci-compare c1 c2) 0))

(define (char-ci<? c1 c2)
  (< (%char-ci-compare c1 c2) 0))

(define (char-ci>? c1 c2)
  (> (%char-ci-compare c1 c2) 0))

(define (char-ci<=? c1 c2)
  (<= (%char-ci-compare c1 c2) 0))

(define (char-ci>=? c1 c2)
  (>= (%char-ci-compare c1 c2) 0))
