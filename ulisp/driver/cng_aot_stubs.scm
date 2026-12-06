;;; Minimal AOT-safe stubs for jit_buffer symbols referenced in fallback branch
(define *JIT-BUFFER-STATUS-EXECUTABLE* 'EXECUTABLE)
(define (install-jit-machine-code! pc lir-prog text-bv) 'executable)
(define (jit-buffer-status buf) 'EXECUTABLE)
