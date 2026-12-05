;;; =======================================================================
;;; Unit Test Suite: In-Memory Compiler Pipeline & Bytevector Linker (#999)
;;; =======================================================================

(test-begin "In-Memory Compiler Pipeline (#999)")

(define (test-bytevector=? a b)
  (and (bytevector? a)
       (bytevector? b)
       (= (bytevector-length a) (bytevector-length b))
       (let ((len (bytevector-length a)))
         (let loop ((i 0))
           (cond
             ((>= i len) #t)
             ((= (bytevector-u8-ref a i) (bytevector-u8-ref b i))
              (loop (+ i 1)))
             (else #f))))))

(define (test-write-bv path bv)
  (let ((p (open-binary-output-file path)))
    (let loop ((i 0) (len (bytevector-length bv)))
      (if (< i len)
          (begin
            (write-u8 (bytevector-u8-ref bv i) p)
            (loop (+ i 1) len))
          (close-output-port p)))))

;; 1. Structured IR Emission vs Legacy Text .s -> Pass 144a Bit-Identity
(let* ((lir-prog '(%lir-program
                   (strings ((str_0 "ok")))
                   (stackmaps ())
                   (%lir-functions
                     (%lir-func fn_add
                       (frame-size 16)
                       (body
                         (%mov %rax 7)
                         (%cmp %rax 7)
                         (%jump-if-zero .L_eq)
                         (%mov %rax 0)
                         (%jump .L_done)
                         (%label .L_eq)
                         (%mov %rax 42)
                         (%cqo)
                         (%label .L_done)
                         (%return))))
                   (%lir-main
                     (frame-size 16)
                     (body
                       (%mov %rax 84)
                       (%return)))))
       (structured-obj (build-x86-64-elf-obj lir-prog 'none))
       (lines-box (vector '()))
       (_emit (with-emit-line-sink
                (lambda (line)
                  (vector-set! lines-box 0 (cons line (vector-ref lines-box 0))))
                (lambda ()
                  (emit-x86-64 lir-prog 'none))))
       (legacy-lines (reverse (vector-ref lines-box 0)))
       (legacy-obj (assemble-and-build-elf-obj legacy-lines)))
  (assert-true "structured build-x86-64-elf-obj returns bytevector" (bytevector? structured-obj))
  (assert-true "structured obj has ET_REL e_type=1" (= 1 (bytevector-u8-ref structured-obj 16)))
  (assert-true "structured IR .o == legacy .s -> assemble-and-build-elf-obj byte-for-byte"
               (test-bytevector=? structured-obj legacy-obj)))

;; 2. Direct Structured IR Items (%ir-sec / %ir-align / %ir-lbl / %ir-inst) Bit-Identity
(let* ((ir-items (list
                   "    .intel_syntax noprefix"
                   (cons '%ir-sec 'text)
                   "    .globl _start"
                   (cons '%ir-align 16)
                   (cons '%ir-lbl "_start")
                   (list '%ir-inst "mov" (list (list 'reg "eax") (list 'imm 60)) #f)
                   (list '%ir-inst "mov" (list (list 'reg "edi") (list 'imm 0)) #f)
                   (list '%ir-inst "jmp" (list (list 'rel-sym ".L_exit" 0)) #f)
                   (cons '%ir-lbl ".L_exit")
                   (list '%ir-inst "syscall" '() #f)))
       (txt-lines '("    .intel_syntax noprefix"
                    "    .text"
                    "    .globl _start"
                    "    .p2align 4"
                    "_start:"
                    "    mov eax, 60"
                    "    mov edi, 0"
                    "    jmp .L_exit"
                    ".L_exit:"
                    "    syscall"))
       (ir-obj (build-elf64-relocatable (assemble-x86-relocatable-ir ir-items)))
       (txt-obj (assemble-and-build-elf-obj txt-lines)))
  (assert-true "direct %ir-* obj == text assembly obj byte-for-byte"
               (test-bytevector=? ir-obj txt-obj)))

;; 3. In-Memory Multi-Object Bytevector Linking == Disk .o Linking
(let* ((mod-a '("    .intel_syntax noprefix"
                "    .text"
                "    .globl helper_exit_code"
                "    .type helper_exit_code, @function"
                "helper_exit_code:"
                "    mov eax, 21"
                "    add eax, eax"
                "    ret"))
       (mod-b '("    .intel_syntax noprefix"
                "    .text"
                "    .globl _start"
                "    .type _start, @function"
                "_start:"
                "    call helper_exit_code"
                "    mov edi, eax"
                "    mov eax, 60"
                "    syscall"))
       (obj-a (assemble-and-build-elf-obj mod-a))
       (obj-b (assemble-and-build-elf-obj mod-b))
       (path-a "/tmp/test_in_memory_mod_a.o")
       (path-b "/tmp/test_in_memory_mod_b.o")
       (_wa (test-write-bv path-a obj-a))
       (_wb (test-write-bv path-b obj-b))
       (linked-mem (link-elf64-relocatable-bytevectors (list obj-a obj-b) "_start"))
       (linked-disk (link-elf64-relocatable-objects (list path-a path-b) "_start")))
  (assert-true "linked-mem returns ET_EXEC bytevector"
               (and (bytevector? linked-mem)
                    (= #x7f (bytevector-u8-ref linked-mem 0))
                    (= 2 (bytevector-u8-ref linked-mem 16))))
  (assert-true "link-elf64-relocatable-bytevectors == link-elf64-relocatable-objects"
               (test-bytevector=? linked-mem linked-disk)))

(test-end "In-Memory Compiler Pipeline (#999)")
