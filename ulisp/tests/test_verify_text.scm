;;; =======================================================================
;;; Axiom Phase N3 Safe-Skeleton & Binary .text Matcher Test Suite (#1046)
;;; Conforms to DSN-33-46 §4.1, §5.1, §6
;;; Covers:
;;;   1. Pure-Scheme ELF64 parser & safe-skeleton extraction from real .o
;;;   2. 1:1 machine-code byte verification (skeleton vs ELF, ELF vs ELF,
;;;      LIR vs ELF via build-x86-64-elf-obj) -> 'verified
;;;   3. 1-byte tamper detection inside .text -> AXIOM-VERIFY-TEXT-FAIL (CWE-345)
;;;      reporting exact relative byte offset 2, plus LIR divergence rejection
;;;   4. Malformed / truncated ELF64 header rejection (CWE-125 / CWE-20)
;;;   5. File CLI helpers (--safe-skeleton / --verify-text) & CWE-22 path checks
;;; =======================================================================

(test-begin "Axiom Phase N3 safe-skeleton & verify-text Binary Matcher (#1046)")

(define (%vt-test-find-text-foff parsed-obj)
  (let* ((sec-vec (vector-ref parsed-obj 1))
         (n (vector-length sec-vec)))
    (let loop ((i 0))
      (if (>= i n)
          #f
          (let ((s (vector-ref sec-vec i)))
            (if (string=? (vector-ref s 1) ".text")
                (vector-ref s 5)
                (loop (+ i 1))))))))

(define (%vt-clone-bv bv)
  (let* ((n (bytevector-length bv))
         (out (make-bytevector n 0)))
    (elf64-copy-bytes! out 0 bv 0 n)
    out))

;;; -----------------------------------------------------------------------
;;; Group 1: Real ELF64 Object Skeleton Extraction & 1:1 Verification
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: ELF64 .o Safe Skeleton & 1:1 .text Verification ---\n")

(let* ((prog-orig
        (list '%lir-program
              '(strings ())
              '(stackmaps ())
              (list '%lir-functions
                    (list '%lir-function 'hot_add_one '(params (%rdi)) '(frame-size 0)
                          (cons 'body '((%mov %rax %rdi) (%add %rax 1) (%return))))
                    (list '%lir-function 'helper_const '(params ()) '(frame-size 0)
                          (cons 'body '((%mov %rax 7) (%return)))))
              '(%lir-main (frame-size 0) (body (%mov %rax 0) (%return)))))
       (prog-div
        (list '%lir-program
              '(strings ())
              '(stackmaps ())
              (list '%lir-functions
                    (list '%lir-function 'hot_add_one '(params (%rdi)) '(frame-size 0)
                          (cons 'body '((%mov %rax %rdi) (%add %rax 2) (%return))))
                    (list '%lir-function 'helper_const '(params ()) '(frame-size 0)
                          (cons 'body '((%mov %rax 7) (%return)))))
              '(%lir-main (frame-size 0) (body (%mov %rax 0) (%return)))))
       (obj-bv (build-x86-64-elf-obj prog-orig 'c-tu))
       (parsed (elf64-parse-object obj-bv))
       (contract-tag '(define-lir-contract hot_add_one (:reg-types ((%rdi u64)))))
       (sk-res (elf-extract-safe-skeleton obj-bv 'hot_add_one contract-tag)))
  (assert-equal "1.1a pure-Scheme ELF64 parser succeeds on real .o" 'ok (car parsed))
  (assert-equal "1.1b safe skeleton extraction succeeds" 'ok (car sk-res))
  (let* ((skel (cadr sk-res))
         (sz (cadr (assq 'size (cdr skel))))
         (off (cadr (assq 'offset (cdr skel))))
         (bytes (cadr (assq 'text-bytes (cdr skel))))
         (v-skel (elf-verify-text-bytes skel obj-bv 'hot_add_one))
         (v-elf  (elf-verify-text-bytes obj-bv obj-bv 'hot_add_one))
         (v-lir  (elf-verify-lir-against-object prog-orig 'c-tu obj-bv 'hot_add_one))
         (v-div  (elf-verify-lir-against-object prog-div  'c-tu obj-bv 'hot_add_one)))
    (assert-true  "1.2 extracted slice has size > 0 and matching bytes length"
                  (and (> sz 2) (= (length bytes) sz)))
    (assert-equal "1.3 contract metadata preserved in skeleton"
                  contract-tag (cadr (assq 'contract (cdr skel))))
    (assert-equal "1.4a skeleton vs ELF 1:1 verify-text passes" 'verified (car v-skel))
    (assert-equal "1.4b ELF vs ELF 1:1 verify-text passes" 'verified (car v-elf))
    (assert-equal "1.4c LIR vs ELF verify-text passes" 'verified (car v-lir))
    (assert-equal "1.5a divergent LIR fails verify-text" 'mismatch (car v-div))
    (assert-equal "1.5b divergent code is AXIOM-VERIFY-TEXT-FAIL" 'AXIOM-VERIFY-TEXT-FAIL (cadr v-div))

    ;; Group 2: 1-Byte Tamper Detection inside .text slice at relative offset 2
    (display "\n--- Group 2: 1-Byte Tamper Detection & Malformed ELF Guards ---\n")
    (let* ((text-foff (%vt-test-find-text-foff (cadr parsed)))
           (tamper-foff (+ text-foff off 2))
           (tampered-bv (%vt-clone-bv obj-bv))
           (orig-b (bytevector-u8-ref tampered-bv tamper-foff)))
      (bytevector-u8-set! tampered-bv tamper-foff (modulo (+ orig-b 1) 256))
      (let* ((v-tamper (elf-verify-text-bytes skel tampered-bv 'hot_add_one))
             (info (caddr v-tamper)))
        (assert-equal "2.1a 1-byte tamper detected as mismatch" 'mismatch (car v-tamper))
        (assert-equal "2.1b code is AXIOM-VERIFY-TEXT-FAIL" 'AXIOM-VERIFY-TEXT-FAIL (cadr v-tamper))
        (assert-equal "2.1c exact tampered byte offset 2 reported" 2 (cadr (memq 'offset info))))

      ;; Group 3: Malformed / Truncated ELF64 Header Rejections (CWE-125 / CWE-20)
      (let* ((trunc-bv (make-bytevector 10 0))
             (bad-magic-bv (%vt-clone-bv obj-bv))
             (oob-shoff-bv (%vt-clone-bv obj-bv)))
        (bytevector-u8-set! bad-magic-bv 0 65)
        (elf64-set-u64-le! oob-shoff-bv 40 9999999)
        (assert-equal "2.2 truncated ELF rejected" 'error (car (elf64-parse-object trunc-bv)))
        (assert-equal "2.3 bad ELF magic rejected" 'error (car (elf64-parse-object bad-magic-bv)))
        (assert-equal "2.4 out-of-bounds e_shoff rejected" 'error (car (elf64-parse-object oob-shoff-bv))))

      ;; Group 4: File CLI Helpers & CWE-22 Traversal Defenses
      (display "\n--- Group 3: File CLI Round-Trip & CWE-22 Defenses ---\n")
      (let ((obj-path "build/test_1046_obj.o")
            (tamper-path "build/test_1046_tampered.o")
            (skel-path "build/test_1046_skel.scm"))
        (elf64-write-binary-file! obj-path obj-bv)
        (elf64-write-binary-file! tamper-path tampered-bv)
        (assert-true  "3.1 verify-text-extract-skeleton-file writes valid skeleton"
                      (verify-text-extract-skeleton-file obj-path 'hot_add_one skel-path))
        (assert-true  "3.2 verify-text-compare-files passes for matching skeleton & .o"
                      (verify-text-compare-files skel-path obj-path 'hot_add_one))
        (assert-true  "3.3 verify-text-compare-files passes for matching .o vs .o"
                      (verify-text-compare-files obj-path obj-path 'hot_add_one))
        (reset-diagnostic-state!)
        (assert-false "3.4 tampered .o fails verify-text-compare-files"
                      (verify-text-compare-files skel-path tamper-path 'hot_add_one))
        (assert-false "3.5a CWE-22 path traversal rejected in --safe-skeleton"
                      (verify-text-extract-skeleton-file "../etc/passwd" 'hot_add_one skel-path))
        (assert-false "3.5b CWE-22 path traversal rejected in --verify-text"
                      (verify-text-compare-files skel-path "../../etc/shadow" 'hot_add_one))
        (assert-false "3.5c shell metacharacter rejected in --verify-text"
                      (verify-text-compare-files "build/test;evil.scm" obj-path 'hot_add_one))
        (assert-true  "3.6 AXIOM-VERIFY-TEXT-FAIL SAST rule registered"
                      (and (lookup-sast-rule 'AXIOM-VERIFY-TEXT-FAIL) #t))))))

(test-end)
