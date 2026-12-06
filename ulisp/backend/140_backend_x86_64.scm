;;; =======================================================================
;;; ULisp Compiler Pass 140: Native x86-64 Backend Driver
;;; Modularized top-level entrypoint (Issue #968) coordinating:
;;;   140a_x86_isel.scm, 140c_x86_layout.scm, 140d_x86_emit.scm,
;;;   140e_x86_runtime_stubs.scm.
;;; =======================================================================
;;; -----------------------------------------------------------------------
;;; Pass 140 Entrypoint: Pipeline from LIR to Optimized x86 Assembly
;;; -----------------------------------------------------------------------

(define (compile-x86-64-ir prog gc-mode)
  (set-car! *backend-gc-mode* gc-mode)
  (set-car! *alloc-counter* 0)
  (let* ((mach-prog (lir-lower-abstract-regs-to-x86 prog))
         (asm-ast (select-instructions-x86 mach-prog))
         (asm-opt (if (memq 'x86-peephole (pipeline-disabled-passes))
                      asm-ast
                      (optimize-x86-peephole asm-ast))))
    (if (or (pipeline-print-after-all?)
            (eq? (pipeline-dump-ir) 'x86-peephole)
            (eq? (pipeline-dump-ir) 'x86-post-peephole)
            (eq? (pipeline-dump-ir) 'all))
        (dump-pass-ir (if (eq? (pipeline-dump-ir) 'x86-post-peephole)
                          'x86-post-peephole
                          'x86-peephole)
                      'output
                      asm-opt))
    asm-opt))

(define (emit-x86-64 prog gc-mode)
  (let ((asm-opt (compile-x86-64-ir prog gc-mode)))
    (emit-x86-asm-program asm-opt gc-mode)
    asm-opt))

(define (emit-x86-64-profiled prog gc-mode)
  (set-car! *backend-gc-mode* gc-mode)
  (set-car! *alloc-counter* 0)
  (let* ((mach-prog (lir-lower-abstract-regs-to-x86 prog))
         (t0 (current-time-monotonic-us))
         (asm-ast (select-instructions-x86 mach-prog))
         (t1 (current-time-monotonic-us))
         (asm-opt (if (memq 'x86-peephole (pipeline-disabled-passes))
                      asm-ast
                      (optimize-x86-peephole asm-ast)))
         (t2 (current-time-monotonic-us)))
    (if (or (pipeline-print-after-all?)
            (eq? (pipeline-dump-ir) 'x86-peephole)
            (eq? (pipeline-dump-ir) 'x86-post-peephole)
            (eq? (pipeline-dump-ir) 'all))
        (dump-pass-ir (if (eq? (pipeline-dump-ir) 'x86-post-peephole)
                          'x86-post-peephole
                          'x86-peephole)
                      'output
                      asm-opt))
    (emit-x86-asm-program asm-opt gc-mode)
    (let* ((t3 (current-time-monotonic-us))
           (d-isel (- t1 t0))
           (d-peep (- t2 t1))
           (d-emit (- t3 t2)))
      (list asm-opt
            (if (< d-isel 0) 0 d-isel)
            (if (< d-peep 0) 0 d-peep)
            (if (< d-emit 0) 0 d-emit)))))
