;;; =======================================================================
;;; Unit Test Suite: ULisp Pass 133 (LIR Peephole & DCE)
;;; Conforms to Issue #595 & Nanopass Architecture Quality Standard
;;; =======================================================================




(test-begin "Pass 133 (LIR Peephole & DCE)")

;; Helper to wrap instruction list in a canonical program
(define (make-test-program insts)
  (list '%lir-program
        '(strings ())
        '(stackmaps ())
        '(%lir-functions)
        (list '%lir-main
              '(frame-size 0)
              (cons 'body insts))))

(define (extract-main-body prog)
  (cdr (assq 'body (cdr (assq '%lir-main (cdr prog))))))

;; 1. Redundant self-move elimination: (%mov %rax %rax)
(let* ((in-insts '((%mov %rax %rax) (%return)))
       (out (optimize-peephole-fixpoint in-insts)))
  (assert-equal "redundant self-move eliminated"
                '((%return))
                out))

;; 2. Round-trip register move elimination: (%mov %rax %rbx) followed by (%mov %rbx %rax)
(let* ((in-insts '((%mov %rax %rbx) (%mov %rbx %rax) (%return)))
       (out (optimize-peephole-fixpoint in-insts)))
  (assert-equal "round-trip move eliminated"
                '((%mov %rax %rbx) (%return))
                out))

;; 3. Redundant jump to immediate next label: (%jump L1) followed by (%label L1)
(let* ((in-insts '((%jump L1) (%label L1) (%return)))
       (out (optimize-peephole-fixpoint in-insts)))
  (assert-equal "jump to immediate next label eliminated"
                '((%label L1) (%return))
                out))

;; 4. Identity addition simplification: (%add %rax 0)
(let* ((in-insts '((%add %rax 0) (%return)))
       (out (optimize-peephole-fixpoint in-insts)))
  (assert-equal "identity add zero eliminated"
                '((%return))
                out))

;; 5. Identity subtraction simplification: (%sub %rcx 0)
(let* ((in-insts '((%sub %rcx 0) (%return)))
       (out (optimize-peephole-fixpoint in-insts)))
  (assert-equal "identity sub zero eliminated"
                '((%return))
                out))

;; 6. Identity multiplication simplification: (%imul %rdx 1)
(let* ((in-insts '((%imul %rdx 1) (%return)))
       (out (optimize-peephole-fixpoint in-insts)))
  (assert-equal "identity imul one eliminated"
                '((%return))
                out))

;; 7. Unreachable code elimination after unconditional jump (jump to distant label)
(let* ((in-insts '((%jump L2) (%mov %rax 42) (%add %rax 10) (%label L1) (%return)))
       (out (optimize-peephole-fixpoint in-insts)))
  (assert-equal "dead code after jump eliminated"
                '((%jump L2) (%label L1) (%return))
                out))

;; 8. Multi-pass cascading optimization: DCE exposing redundant jump to next label
(let* ((in-insts '((%jump L1) (%mov %rax 42) (%label L1) (%return)))
       (out (optimize-peephole-fixpoint in-insts)))
  ;; Pass 1 drops (%mov %rax 42) -> (%jump L1) (%label L1)
  ;; Pass 2 drops (%jump L1) -> (%label L1) (%return)
  (assert-equal "cascading DCE and jump-elimination"
                '((%label L1) (%return))
                out))

;; 9. Full define-pass integration with L_lir_canonical schema validation
(let* ((orig (make-test-program '((%mov %rax %rax)
                                  (%add %rax 0)
                                  (%jump L1)
                                  (%mov %rbx 99)
                                  (%label L1)
                                  (%return))))
       (opt (lir-peephole-optimize orig))
       (body (extract-main-body opt)))
  (assert-equal "full pass optimizes main body"
                '((%label L1) (%return))
                body)
  (assert-true "optimized program satisfies L_lir_canonical schema"
               (L_lir_canonical? opt)))

;; 10. Verification of peephole optimization on functions
(let* ((fn (list '%lir-function
                 'foo
                 '(params (x))
                 '(frame-size 16)
                 '(body (%mov %rax %rax)
                        (%sub %rcx 0)
                        (%return))))
       (orig (list '%lir-program
                   '(strings ())
                   '(stackmaps ())
                   (list '%lir-functions fn)
                   (list '%lir-main '(frame-size 0) '(body (%return)))))
       (opt (lir-peephole-optimize orig))
       (funcs (cadr (assq '%lir-functions (cdr opt))))
       (fn-body (cdr (assq 'body (cdddr funcs)))))
  (assert-equal "function body optimized with peephole"
                '((%return))
                fn-body)
  (assert-true "function optimization satisfies L_lir_canonical schema"
               (L_lir_canonical? opt)))

;; 11. Distance-independent Store-Reload forwarding (distance = 2 instructions in between)
(let* ((in-insts '((%store %rsp 8 %rax)
                   (%mov %rbx 42)
                   (%store %rsp 16 %rcx)
                   (%load %rdx %rsp 8)
                   (%return)))
       (out (optimize-peephole-fixpoint in-insts)))
  (assert-equal "non-adjacent store-load forwarded to mov across 2 instructions"
                '((%store %rsp 8 %rax)
                  (%mov %rbx 42)
                  (%store %rsp 16 %rcx)
                  (%mov %rdx %rax)
                  (%return))
                out))

;; 12. Non-adjacent Store-Reload elimination (same register, distance = 3 instructions)
(let* ((in-insts '((%store %rsp 8 %rax)
                   (%mov %rbx 1)
                   (%store %rsp 16 %rcx)
                   (%add %rbx 2)
                   (%load %rax %rsp 8)
                   (%return)))
       (out (optimize-peephole-fixpoint in-insts)))
  (assert-equal "non-adjacent reload to same register eliminated across 3 instructions"
                '((%store %rsp 8 %rax)
                  (%mov %rbx 1)
                  (%store %rsp 16 %rcx)
                  (%add %rbx 2)
                  (%return))
                out))

;; 13. Source register clobber inhibits forwarding
(let* ((in-insts '((%store %rsp 8 %rax)
                   (%mov %rax 99)
                   (%load %rdx %rsp 8)
                   (%return)))
       (out (optimize-peephole-fixpoint in-insts)))
  (assert-equal "source register clobber safely preserves load"
                '((%store %rsp 8 %rax)
                  (%mov %rax 99)
                  (%load %rdx %rsp 8)
                  (%return))
                out))

;; 14. Function call memory barrier inhibits forwarding
(let* ((in-insts '((%store %rsp 8 %rax)
                   (%direct-call foo 0)
                   (%load %rdx %rsp 8)
                   (%return)))
       (out (optimize-peephole-fixpoint in-insts)))
  (assert-equal "function call barrier safely preserves load"
                '((%store %rsp 8 %rax)
                  (%direct-call foo 0)
                  (%load %rdx %rsp 8)
                  (%return))
                out))

;; 15. Overwritten stack slot forwards latest reaching value
(let* ((in-insts '((%store %rsp 8 %rax)
                   (%mov %rcx 10)
                   (%store %rsp 8 %rbx)
                   (%load %rdx %rsp 8)
                   (%return)))
       (out (optimize-peephole-fixpoint in-insts)))
  (assert-equal "overwritten stack slot forwards latest reaching value"
                '((%store %rsp 8 %rax)
                  (%mov %rcx 10)
                  (%store %rsp 8 %rbx)
                  (%mov %rdx %rbx)
                  (%return))
                out))

;; 16. Redundant self fmov elimination (Issue #934)
(let* ((in-insts '((%fmov %xmm2 %xmm2) (%return)))
       (out (optimize-peephole-fixpoint in-insts)))
  (assert-equal "redundant self fmov eliminated"
                '((%return))
                out))

;; 17. f64 Store-Reload forwarding vs f32 precision guard (Issue #934)
(let* ((in-f64 '((%store-typed f64 %rsp 16 %xmm0)
                 (%mov %rcx 1)
                 (%load-typed f64 %xmm1 %rsp 16)
                 (%return)))
       (out-f64 (optimize-peephole-fixpoint in-f64))
       (in-f32 '((%store-typed f32 %rsp 16 %xmm0)
                 (%load-typed f32 %xmm1 %rsp 16)
                 (%return)))
       (out-f32 (optimize-peephole-fixpoint in-f32)))
  (assert-equal "f64 store-load forwarded to fmov across distance=1"
                '((%store-typed f64 %rsp 16 %xmm0)
                  (%mov %rcx 1)
                  (%fmov %xmm1 %xmm0)
                  (%return))
                out-f64)
  (assert-equal "f32 store-load NOT converted to fmov (160_backend_c precision preserved)"
                in-f32
                out-f32))

;; 18. Backward DSE kills overwritten negative slot store across basic block, preserves positive offsets
(let* ((in-insts '((%store %rsp -16 %rax)
                   (%store %rsp 8 %rdi)
                   (%mov %rbx 1)
                   (%store %rsp -16 %rcx)
                   (%jump L_read)
                   (%label L_dead)
                   (%return)
                   (%label L_read)
                   (%load %rdx %rsp -16)
                   (%return)))
       (out (optimize-peephole-fixpoint in-insts)))
  (assert-equal "overwritten negative slot eliminated, caller +8 preserved"
                '((%store %rsp 8 %rdi)
                  (%mov %rbx 1)
                  (%store %rsp -16 %rcx)
                  (%jump L_read)
                  (%label L_dead)
                  (%return)
                  (%label L_read)
                  (%load %rdx %rsp -16)
                  (%return))
                out))

;; 19. Backward DSE eliminates dead store before %return, preserves (%stack -16) return operand
(let* ((in1 '((%store %rsp -16 %rax)
              (%mov %rax 7)
              (%return %rax)))
       (out1 (optimize-peephole-fixpoint in1))
       (in2 '((%store %rsp -16 %rax)
              (%store %rsp -24 %rbx)
              (%return (%stack -16))))
       (out2 (optimize-peephole-fixpoint in2)))
  (assert-equal "dead store before %return eliminated"
                '((%mov %rax 7)
                  (%return %rax))
                out1)
  (assert-equal "store live for (%stack -16) return preserved while -24 eliminated"
                '((%store %rsp -16 %rax)
                  (%return (%stack -16)))
                out2))

;; 20. Call memory barrier and %rsp escape conservatively preserve stores
(let* ((in-call '((%store %rsp -64 %rdi)
                  (%direct-call foo 64)
                  (%return)))
       (out-call (optimize-peephole-fixpoint in-call))
       (in-esc '((%store %rsp -16 %rdi)
                 (%mov %rdx %rsp)
                 (%add %rdx -16)
                 (%load %rax %rdx 0)
                 (%return)))
       (out-esc (optimize-peephole-fixpoint in-esc)))
  (assert-equal "outgoing stack store before call barrier preserved"
                in-call
                out-call)
  (assert-equal "%rsp escape conservatively preserves negative store before indirect load"
                in-esc
                out-esc))

;; 21. Leaf whole-function unread DSE vs overlapping partial u32 + i64 read interval safety
(let* ((in-leaf '((%store %rsp -16 %rdi)
                  (%store %rsp -24 %rsi)
                  (%jump-cond je L_zero)
                  (%load %rax %rsp -16)
                  (%return)
                  (%label L_zero)
                  (%mov %rax 0)
                  (%return)))
       (out-leaf (optimize-peephole-fixpoint in-leaf))
       (in-u64 '((%store-typed u32 %rsp -16 %rax)
                 (%store-typed u32 %rsp -12 %rcx)
                 (%load %rax %rsp -16)
                 (%return)))
       (out-u64 (optimize-peephole-fixpoint in-u64)))
  (assert-equal "leaf function drops completely unread -24 param spill across branch"
                '((%store %rsp -16 %rdi)
                  (%jump-cond je L_zero)
                  (%load %rax %rsp -16)
                  (%return)
                  (%label L_zero)
                  (%mov %rax 0)
                  (%return))
                out-leaf)
  (assert-equal "overlapping u32+u32 split stores preserved for 8B load at -16"
                in-u64
                out-u64))

;; 22. Issue #935: Identical and monotone integer extension folding + f32/f64 exclusion
(let* ((in-ident '((%mov %rax %rdi)
                   (%sext i32 %rax %rax)
                   (%sext i32 %rax %rax)
                   (%return %rax)))
       (in-u8 '((%load-typed u8 %rax %rsp -8)
                (%sext i32 %rax %rax)
                (%zext u32 %rax %rax)
                (%return %rax)))
       (in-i8 '((%load-typed i8 %rax %rsp -8)
                (%sext i32 %rax %rax)
                (%zext u32 %rax %rax)
                (%return %rax)))
       (in-u32 '((%load-typed u32 %rax %rsp -8)
                 (%sext i32 %rax %rax)
                 (%return %rax)))
       (in-i32 '((%load-typed i32 %rax %rsp -8)
                 (%sext i32 %rax %rax)
                 (%return %rax)))
       (in-imm1 '((%mov %rax 42)
                  (%sext i32 %rax %rax)
                  (%zext u8 %rax %rax)
                  (%return %rax)))
       (in-imm2 '((%mov %rax 300)
                  (%zext u8 %rax %rax)
                  (%return %rax)))
       (in-fp '((%trunc f32 %xmm0 %xmm0)
                (%zext f64 %xmm0 %xmm0)
                (%return))))
  (assert-equal "identical %sext i32 duplicate eliminated"
                '((%mov %rax %rdi) (%sext i32 %rax %rax) (%return %rax))
                (optimize-peephole-fixpoint in-ident))
  (assert-equal "u8 load subsumes both %sext i32 and %zext u32"
                '((%load-typed u8 %rax %rsp -8) (%return %rax))
                (optimize-peephole-fixpoint in-u8))
  (assert-equal "i8 load drops %sext i32 but keeps narrowing %zext u32"
                '((%load-typed i8 %rax %rsp -8) (%zext u32 %rax %rax) (%return %rax))
                (optimize-peephole-fixpoint in-i8))
  (assert-equal "u32 load does NOT subsume %sext i32"
                in-u32
                (optimize-peephole-fixpoint in-u32))
  (assert-equal "i32 load drops redundant %sext i32"
                '((%load-typed i32 %rax %rsp -8) (%return %rax))
                (optimize-peephole-fixpoint in-i32))
  (assert-equal "const 42 subsumes %sext i32 and %zext u8"
                '((%mov %rax 42) (%return %rax))
                (optimize-peephole-fixpoint in-imm1))
  (assert-equal "const 300 followed by %zext u8 folds to const 44"
                '((%mov %rax 44) (%return %rax))
                (optimize-peephole-fixpoint in-imm2))
  (assert-equal "f32/f64 conversions are never touched by integer extension folding"
                in-fp
                (optimize-peephole-fixpoint in-fp)))

;; 23. Issue #935: Adjacent overwrite, non-self %mov, shift/mask facts, call barrier, %rcx schema
(let* ((in-over '((%mov %rax %rdi)
                  (%zext u32 %rax %rax)
                  (%sext i32 %rax %rax)
                  (%return %rax)))
       (in-nonself '((%load-typed u8 %rbx %rsp -8)
                     (%zext u32 %rax %rbx)
                     (%return %rax)))
       (in-and '((%mov %rax %rdi)
                 (%bit-and %rax 255)
                 (%sext i32 %rax %rax)
                 (%return %rax)))
       (in-sar '((%mov %rax %rdi)
                 (%sext i32 %rax %rax)
                 (%sar %rax %rcx)
                 (%sext i32 %rax %rax)
                 (%return %rax)))
       (in-call '((%sext i32 %rax %rax)
                  (%direct-call foo 0)
                  (%sext i32 %rax %rax)
                  (%return %rax)))
       (rcx-prog (make-test-program '((%bit-and %rcx 31)
                                      (%zext u32 %rax %rax)
                                      (%shr %rax %rcx)
                                      (%return %rax)))))
  (assert-equal "adjacent equal/narrower ext overwrites previous ext"
                '((%mov %rax %rdi) (%sext i32 %rax %rax) (%return %rax))
                (optimize-peephole-fixpoint in-over))
  (assert-equal "subsumed non-self ext becomes plain %mov"
                '((%load-typed u8 %rbx %rsp -8) (%mov %rax %rbx) (%return %rax))
                (optimize-peephole-fixpoint in-nonself))
  (assert-equal "%bit-and 255 infers u8 and drops following %sext i32"
                '((%mov %rax %rdi) (%bit-and %rax 255) (%return %rax))
                (optimize-peephole-fixpoint in-and))
  (assert-equal "i32 preserved across variable %sar %rcx drops trailing %sext i32"
                '((%mov %rax %rdi) (%sext i32 %rax %rax) (%sar %rax %rcx) (%return %rax))
                (optimize-peephole-fixpoint in-sar))
  (assert-equal "call barrier invalidates extension state conservatively"
                in-call
                (optimize-peephole-fixpoint in-call))
  (assert-true "program with (%shr %rax %rcx) satisfies L_lir_canonical?"
               (L_lir_canonical? (lir-peephole-optimize rcx-prog))))

;; 23. Issue #961: Arbitrary-distance forwarding, CFG-DSE across <=6-arg calls, and call-free linear scan
(let* ((prog-cons-like
        (make-test-program
         '((%store %rsp -8 %rax)
           (%mov %rax %r12)
           (%add %rax 9)
           (%add %r12 24)
           (%mov %rdx 4196356)
           (%store %rax -9 %rdx)
           (%load %rdx %rsp -8)
           (%store %rax 7 %rdx)
           (%return %rax))))
       (opt-cons (lir-peephole-optimize prog-cons-like))
       (opt-cons-body (cdr (assq 'body (cdr (assq '%lir-main (cdr opt-cons))))))
       (has-rsp-mem?
        (let loop ((xs opt-cons-body))
          (and (pair? xs)
               (or (and (pair? (car xs))
                        (memq (caar xs) '(%store %load))
                        (lir-dse-tree-contains-sym? (car xs) '%rsp))
                   (loop (cdr xs))))))
       (prog-cfg-dse
        '(%lir-program
          (strings ())
          (stackmaps ((sp_dead 32 2)))
          (%lir-functions)
          (%lir-main
           (frame-size 32)
           (body
            (%store %rsp -24 %rdi)
            (%mov %rax 0)
            (%direct-call foo 32 sp_dead)
            (%mov %rax 4)
            (%return %rax)))))
       (opt-cfg (lir-peephole-optimize prog-cfg-dse))
       (opt-cfg-body (cdr (assq 'body (cdr (assq '%lir-main (cdr opt-cfg))))))
       (opt-cfg-sp (cadr (assq 'stackmaps (cdr opt-cfg)))))
  (assert-false "linear scan eliminates [rsp -8] store & reload across lowered alloc"
                has-rsp-mem?)
  (assert-true "linear scan output satisfies L_lir_canonical?"
               (L_lir_canonical? opt-cons))
  (assert-equal "CFG-DSE drops unread -24 spill before <=6-arg call & prunes dead stackmap bit"
                '((%mov %rax 0) (%direct-call foo 32 sp_dead) (%mov %rax 4) (%return %rax))
                opt-cfg-body)
  (assert-equal "dead stackmap bit cleared when pre-call store eliminated"
                '((sp_dead 32 0))
                opt-cfg-sp))

;; 24. %switch CFG successor liveness preserves stores read in switch arms (Issue #966 / Duff's device)
(let* ((prog-switch-dse
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions)
          (%lir-main
           (frame-size 24)
           (body
            (%store %rsp -16 %rdi)
            (%mov %rax %rsi)
            (%switch %rax .L_sw_def ((0 . .L_sw_0) (1 . .L_sw_1)))
            (%label .L_sw_0)
            (%load %rax %rsp -16)
            (%return %rax)
            (%label .L_sw_1)
            (%mov %rax 99)
            (%return %rax)
            (%label .L_sw_def)
            (%mov %rax 0)
            (%return %rax)))))
       (opt-sw (lir-peephole-optimize prog-switch-dse))
       (opt-sw-body (cdr (assq 'body (cdr (assq '%lir-main (cdr opt-sw))))))
       (kept-store? (let loop ((xs opt-sw-body))
                      (and (pair? xs)
                           (or (equal? (car xs) '(%store %rsp -16 %rdi))
                               (loop (cdr xs)))))))
  (assert-true "CFG-DSE preserves entry stack store read in %switch case arm"
               kept-store?))

;; 25. Issue #983: Fine-grained escaped interval [-32, 0), C99 CFG-DSE across %c-call, & slot compaction
(let ((prev-c99 (car *lir-c99-mode*))
      (prev-ls (lir-linear-scan-enabled?)))
  (dynamic-wind
    (lambda ()
      (lir-set-c99-mode! #t)
      (set-lir-linear-scan-enabled! #t))
    (lambda ()
      (let* ((insts-esc '((%mov %rdi %rsp) (%add %rdi -32) (%store %rsp -32 %rax) (%store %rsp -48 %rcx)))
             (eivs (lir-collect-escaped-stack-ivs insts-esc)))
        (assert-equal "escaped interval isolates [-32, 0) from non-escaped -48"
                      '((-32 . 0)) eivs))
      (let* ((prog-c99
              '(%lir-program
                (strings ())
                (stackmaps ())
                (%lir-functions
                 (%lir-function c99_dse_test
                                (params ())
                                (frame-size 96)
                                (body
                                 (%mov %rdi %rsp)
                                 (%add %rdi -32)
                                 (%store %rsp -32 %rsi)    ;; escaped: keep
                                 (%store %rsp -88 %rax)    ;; dead non-escaped across call: eliminate!
                                 (%store %rsp -80 %rcx)    ;; live non-escaped at -80 -> compacted to -40!
                                 (%c-call "helper_fn" 96)
                                 (%load %rax %rsp -80)
                                 (%return))))
                (%lir-main (frame-size 16) (body (%mov %rax 0) (%return)))))
             (opt (lir-peephole-optimize prog-c99))
             (fns (cdr (assq '%lir-functions (cdr opt))))
             (obody (cdr (assq 'body (cdr (car fns)))))
             (has-dead-88? (let chk ((xs obody))
                             (and (pair? xs)
                                  (or (equal? (car xs) '(%store %rsp -88 %rax))
                                      (chk (cdr xs))))))
             (compacted-to-40? (let chk ((xs obody))
                                 (and (pair? xs)
                                      (or (and (pair? (car xs)) (memv -40 (car xs)))
                                          (chk (cdr xs)))))))
        (assert-false "C99 CFG-DSE eliminates dead non-escaped -88 store across %c-call" has-dead-88?)
        (assert-true "C99 slot compaction packs -80 up to -40 next to esc-top -32" compacted-to-40?)))
    (lambda ()
      (lir-set-c99-mode! prev-c99)
      (set-lir-linear-scan-enabled! prev-ls))))

;; 26. Post-fixpoint stack slot coloring across mutually exclusive branches
(let ((prev-c99 (car *lir-c99-mode*)))
  (dynamic-wind
    (lambda () (lir-set-c99-mode! #t))
    (lambda ()
      (let* ((insts-disjoint
              '((%jump-cond %rdi .L_arm2)
                (%label .L_arm1)
                (%store %rsp -40 %rax)
                (%load %rcx %rsp -40)
                (%jump .L_join)
                (%label .L_arm2)
                (%store %rsp -88 %rbx)
                (%load %rcx %rsp -88)
                (%label .L_join)
                (%mov %rax %rcx)
                (%return)))
             (colored-disjoint (lir-color-stack-slots insts-disjoint))
             (uses-only-neg8?
              (let chk ((xs colored-disjoint))
                (if (null? xs)
                    #t
                    (let* ((inst (car xs))
                           (has-neg40-or-88? (and (pair? inst) (or (memv -40 inst) (memv -88 inst)))))
                      (and (not has-neg40-or-88?)
                           (chk (cdr xs)))))))
             (has-neg8?
              (let chk ((xs colored-disjoint))
                (and (pair? xs)
                     (or (and (pair? (car xs)) (memv -8 (car xs)))
                         (chk (cdr xs))))))
             (insts-overlap
              '((%store %rsp -40 %rax)
                (%store %rsp -88 %rbx)
                (%load %rcx %rsp -40)
                (%load %rdx %rsp -88)
                (%return)))
             (colored-overlap (lir-color-stack-slots insts-overlap))
             (has-neg16?
              (let chk ((xs colored-overlap))
                (and (pair? xs)
                     (or (and (pair? (car xs)) (memv -16 (car xs)))
                         (chk (cdr xs)))))))
        (assert-true "lir-color-stack-slots folds disjoint branch slots to -8(%rsp)"
                     (and uses-only-neg8? has-neg8?))
        (assert-true "lir-color-stack-slots keeps overlapping slots distinct (-8 and -16)"
                     has-neg16?)))
    (lambda () (lir-set-c99-mode! prev-c99))))

;; 27. Issue #988: Explicit 5th-operand ABI argument masks on C99 calls
(let ((prev-c99 (car *lir-c99-mode*))
      (prev-ls (lir-linear-scan-enabled?)))
  (dynamic-wind
    (lambda ()
      (lir-set-c99-mode! #t)
      (set-lir-linear-scan-enabled! #t))
    (lambda ()
      ;; 27a. 1-arg call frees %rsi/%rdx/%rcx/%r8/%r9 and marks only %rdi (bit 32)
      (assert-equal "Issue #988: 1-arg C99 call mask equals 32 (%rdi only)"
                    32
                    (lir-regalloc-call-arg-use-mask '(%c-call "one_arg" 16 #f 1) #f))
      (assert-equal "Issue #988: 5-arg C99 call mask equals 61 (%rdi..%r8)"
                    61
                    (lir-regalloc-call-arg-use-mask '(%c-call "lua_load" 40 #f 5) #f))
      ;; Dead %rsi write before 1-arg call is eliminated while %rdi is kept
      (let* ((dce-res (lir-coalesce-and-eliminate-dead-regs
                       '((%mov %rsi 99)
                         (%mov %rdi 42)
                         (%c-call "one_arg" 16 #f 1)
                         (%return %rax))))
             (has-rsi? (let chk ((xs dce-res))
                         (and (pair? xs)
                              (or (equal? (car xs) '(%mov %rsi 99))
                                  (chk (cdr xs))))))
             (has-rdi? (let chk ((xs dce-res))
                         (and (pair? xs)
                              (or (equal? (car xs) '(%mov %rdi 42))
                                  (chk (cdr xs)))))))
        (assert-false "Issue #988: DCE eliminates unused %rsi before 1-arg C99 call" has-rsi?)
        (assert-true "Issue #988: DCE preserves live %rdi before 1-arg C99 call" has-rdi?))
      ;; 27b. luaL_loadbufferx pattern: forwarded entry %rdi not clobbered across %r8 compute + 5-arg call
      (let* ((prog-lbx
              '(%lir-program
                (strings ())
                (stackmaps ())
                (%lir-functions
                 (%lir-function lbx_like
                                (params (L buff size name mode))
                                (frame-size 40)
                                (body
                                 (%store %rsp -32 %rdi)
                                 (%store %rsp -24 %r8)
                                 (%code-ref %rsi .L_getS)
                                 (%load %r8 %rsp -24)
                                 (%mov %rdx %r8)
                                 (%mov %rcx %rbp)
                                 (%load %rdi %rsp -32)
                                 (%c-call "lua_load" 40 #f 5)
                                 (%return %rax))))
                (%lir-main (frame-size 16) (body (%mov %rax 0) (%return %rax)))))
             (opt-lbx (lir-peephole-optimize prog-lbx))
             (obody (cdr (assq 'body (cdr (car (cdr (assq '%lir-functions (cdr opt-lbx))))))))
             ;; No instruction before %c-call may clobber %rdi except reload of %rdi from -32
             (bad-rdi-overwrite?
              (let chk ((xs obody))
                (cond
                  ((null? xs) #f)
                  ((and (pair? (car xs)) (eq? (caar xs) '%c-call)) #f)
                  ((and (pair? (car xs))
                        (eq? (caar xs) '%mov)
                        (eq? (cadar xs) '%rdi)
                        (not (eq? (caddar xs) '%rdi)))
                   #t)
                  (else (chk (cdr xs)))))))
        (assert-false "Issue #988: forwarded entry %rdi not clobbered before 5-arg %c-call"
                      bad-rdi-overwrite?))
      ;; 27c. Conditional sanitizer check + .L_san_ok label preserves %rdi/%rsi/%rdx for 3-arg call
      (let* ((prog-san
              '(%lir-program
                (strings ())
                (stackmaps ())
                (%lir-functions
                 (%lir-function san_call_like
                                (params (a b c))
                                (frame-size 32)
                                (body
                                 (%store %rsp -16 %rdi)
                                 (%cmp %rsi 0)
                                 (%jump-cond jae .L_san_trap)
                                 (%label .L_san_ok)
                                 (%load %rdi %rsp -16)
                                 (%c-call "checked" 32 #f 3)
                                 (%return %rax)
                                 (%label .L_san_trap)
                                 (%direct-call __ulisp_san_trap 0 #f 2)
                                 (%return %rax))))
                (%lir-main (frame-size 16) (body (%mov %rax 0) (%return %rax)))))
             (opt-san (lir-peephole-optimize prog-san))
             (obody (cdr (assq 'body (cdr (car (cdr (assq '%lir-functions (cdr opt-san))))))))
             (calls-checked?
              (let chk ((xs obody))
                (and (pair? xs)
                     (or (and (pair? (car xs)) (eq? (caar xs) '%c-call) (equal? (cadar xs) "checked"))
                         (chk (cdr xs)))))))
        (assert-true "Issue #988: conditional sanitizer check + 3-arg %c-call survives peephole/regalloc"
                     calls-checked?))
      ;; 27d. Internal varargs (%direct-call ... #f 18) preserves (%mov %rax 2) in DCE
      (let* ((va-res (lir-coalesce-and-eliminate-dead-regs
                      '((%mov %rdi 1)
                        (%mov %rsi 2)
                        (%mov %rax 2)
                        (%direct-call my_varfn 16 #f 18)
                        (%return %rax))))
             (kept-al? (let chk ((xs va-res))
                         (and (pair? xs)
                              (or (equal? (car xs) '(%mov %rax 2))
                                  (chk (cdr xs)))))))
        (assert-true "Issue #988: DCE preserves (%mov %rax 2) AL setup for internal varargs %direct-call"
                     kept-al?)))
    (lambda ()
      (lir-set-c99-mode! prev-c99)
      (set-lir-linear-scan-enabled! prev-ls))))

;; 28. Issue #989: Scheme LIR write-barrier clobber metadata & call/cc loop safety
(let ((prev-c99 (car *lir-c99-mode*))
      (prev-ls (lir-linear-scan-enabled?)))
  (dynamic-wind
    (lambda ()
      (lir-set-c99-mode! #f)
      (set-lir-linear-scan-enabled! #t))
    (lambda ()
      ;; 28a. nanopass_meta lir-inst-defines-reg? & lir-inst-memory-barrier? contracts
      (assert-true "Issue #989: (%store %rdx -1 %rax) clobbers %rdx via write barrier"
                   (lir-inst-defines-reg? '(%store %rdx -1 %rax) '%rdx))
      (assert-true "Issue #989: (%store %rdx %rcx %rsi) clobbers %rax and %rdx"
                   (and (lir-inst-defines-reg? '(%store %rdx %rcx %rsi) '%rax)
                        (lir-inst-defines-reg? '(%store %rdx %rcx %rsi) '%rdx)))
      (assert-false "Issue #989: stack spill (%store %rsp -24 %rax) does not clobber %rdx"
                    (lir-inst-defines-reg? '(%store %rsp -24 %rax) '%rdx))
      (assert-false "Issue #989: immediate store (%store %rdx -1 0) does not invoke WB or clobber %rdx"
                    (lir-inst-defines-reg? '(%store %rdx -1 0) '%rdx))
      (assert-true "Issue #989: (%atomic-cas! %rcx %rdi %rsi) clobbers %rdx and %r10"
                   (and (lir-inst-defines-reg? '(%atomic-cas! %rcx %rdi %rsi) '%rdx)
                        (lir-inst-defines-reg? '(%atomic-cas! %rcx %rdi %rsi) '%r10)))
      (assert-true "Issue #989: (%atomic-cas! ...) is a memory barrier"
                   (lir-inst-memory-barrier? '(%atomic-cas! %rcx %rdi %rsi)))
      (assert-true "Issue #989: (%managed-write-barrier ...) clobbers %r10/%r11 and is a memory barrier"
                   (and (lir-inst-defines-reg? '(%managed-write-barrier %rdi -1 %rax) '%r10)
                        (lir-inst-defines-reg? '(%managed-write-barrier %rdi -1 %rax) '%r11)
                        (lir-inst-memory-barrier? '(%managed-write-barrier %rdi -1 %rax))))
      ;; 28b. test_call_cc Test 5 reproduction: do NOT forward untagged %rdx across (%store %rdx -1 %rax)
      (let* ((wb-fwd-res (lir-forward-stack-slots
                          '((%load %rdx %rsp -24)
                            (%store %rdx -1 %rax)
                            (%load %rax %rsp -24)
                            (%return %rax))))
             (kept-reload? (let chk ((xs wb-fwd-res))
                             (and (pair? xs)
                                  (or (equal? (car xs) '(%load %rax %rsp -24))
                                      (chk (cdr xs)))))))
        (assert-true "Issue #989: lir-forward-stack-slots does not forward %rdx across heap (%store %rdx -1 %rax)"
                     kept-reload?))
      ;; 28c. Scheme mode extends store-first loop variable across backward jump containing a call
      (let* ((loop-res (lir-regalloc-global-callfree
                        '((%label .L_loop)
                          (%store %rsp -32 %rdi)
                          (%direct-call helper_scheme 16)
                          (%load %rax %rsp -32)
                          (%cmp %rax 0)
                          (%jump-cond jne .L_loop)
                          (%return %rax))
                        '()))
             (still-uses-slot? (let chk ((xs loop-res))
                                 (and (pair? xs)
                                      (or (and (pair? (car xs)) (memv -32 (car xs)))
                                          (chk (cdr xs)))))))
        (assert-true "Issue #989: Scheme mode extends store-first loop interval across backward jump + call"
                     still-uses-slot?)))
    (lambda ()
      (lir-set-c99-mode! prev-c99)
      (set-lir-linear-scan-enabled! prev-ls))))

;; 29. Issue #990: Global SSA interval coloring, XMM promotion, typed/narrowing forwarding & 140c push/pop
(let ((prev-c99 (car *lir-c99-mode*))
      (prev-ls (lir-linear-scan-enabled?))
      (prev-gc (car *backend-gc-mode*)))
  (dynamic-wind
    (lambda ()
      (lir-set-c99-mode! #t)
      (set-lir-linear-scan-enabled! #t)
      (set-car! *backend-gc-mode* 'c-tu))
    (lambda ()
      ;; 29a. Disjoint call-spanning intervals share 1 callee-saved GPR & emit single prologue/epilogue save/restore
      (let* ((disjoint-res
              (lir-regalloc-global-callfree
               '((%store-typed u32 %rsp -24 %rdi)
                 (%c-call "f1" 8 #f 1)
                 (%load-typed i32 %rax %rsp -24)
                 (%store-typed u32 %rsp -32 %rax)
                 (%c-call "f2" 8 #f 1)
                 (%load-typed i32 %rax %rsp -32)
                 (%return %rax))
               '()))
             (save-count (let cnt ((xs disjoint-res) (n 0))
                           (if (null? xs) n
                               (let ((i (car xs)))
                                 (cnt (cdr xs)
                                      (if (and (pair? i) (eq? (car i) '%store) (eq? (cadr i) '%rsp))
                                          (+ n 1) n))))))
             (has-slot-ref? (let chk ((xs disjoint-res))
                              (and (pair? xs)
                                   (or (and (pair? (car xs)) (memv -32 (car xs)))
                                       (chk (cdr xs)))))))
        (assert-true "Issue #990: disjoint call-spanning u32/i32 slots share one callee-saved save & leave no -32 ref"
                     (and (= save-count 1) (not has-slot-ref?))))
      ;; 29b. Deduplicated prologue save when %rbx is already cleanly saved & restored
      (let* ((dedup-res
              (lir-regalloc-global-callfree
               '((%store %rsp -8 %rbx)
                 (%store-typed u32 %rsp -16 %rdi)
                 (%load-typed i32 %rax %rsp -16)
                 (%c-call "f1" 8 #f 1)
                 (%load-typed i32 %rcx %rsp -16)
                 (%add %rax %rcx)
                 (%load %rbx %rsp -8)
                 (%return %rax))
               '()))
             (rbx-saves (let cnt ((xs dedup-res) (n 0))
                          (if (null? xs) n
                              (let ((i (car xs)))
                                (cnt (cdr xs)
                                     (if (and (pair? i) (eq? (car i) '%store)
                                              (eq? (cadr i) '%rsp) (eq? (cadddr i) '%rbx))
                                         (+ n 1) n)))))))
        (assert-true "Issue #990: global regalloc reuses already-saved %rbx without duplicate prologue save"
                     (= rbx-saves 1)))
      ;; 29c. XMM call-free promotion for uniform f64 slot & exclusion when spanning call
      (let* ((xmm-body
              '((%store-typed f64 %rsp -8 %xmm0)
                (%add %rdi 1)
                (%load-typed f64 %xmm1 %rsp -8)
                (%fadd f64 %xmm1 %xmm0)
                (%return %xmm1)))
             (xmm-unsafe (lir-regalloc-collect-unsafe-ivs-with-mode xmm-body #f))
             (xmm-res (lir-regalloc-global-callfree xmm-body xmm-unsafe))
             (promoted-xmm? (let chk ((xs xmm-res))
                              (and (pair? xs)
                                   (or (and (pair? (car xs)) (eq? (caar xs) '%fmov))
                                       (chk (cdr xs))))))
             (no-f64-rsp? (not (let chk ((xs xmm-res))
                                 (and (pair? xs)
                                      (or (and (pair? (car xs)) (memq '%rsp (car xs)))
                                          (chk (cdr xs))))))))
        (assert-true "Issue #990: uniform call-free f64 slot promotes to %fmov XMM register"
                     (and promoted-xmm? no-f64-rsp?)))
      ;; 29d. Typed forwarding, narrowing forward (%store -> %load-typed u32), and cross-call callee-saved/const retention
      (let* ((fwd-res
              (lir-forward-stack-slots
               '((%store %rsp -8 42)
                 (%store %rsp -16 %rbx)
                 (%store %rsp -24 %rax)
                 (%mov %rcx %r8)
                 (%load-typed u32 %r8 %rsp -24)
                 (%c-call "f1" 32 #f 1)
                 (%load %rsi %rsp -8)
                 (%load %rdx %rsp -16)
                 (%return %rsi))))
             (narrowed-u32? (let chk ((xs fwd-res))
                              (and (pair? xs)
                                   (or (equal? (car xs) '(%zext u32 %r8 %rax))
                                       (chk (cdr xs))))))
             (fwd-const? (let chk ((xs fwd-res))
                           (and (pair? xs)
                                (or (equal? (car xs) '(%mov %rsi 42))
                                    (chk (cdr xs))))))
             (fwd-cs? (let chk ((xs fwd-res))
                        (and (pair? xs)
                             (or (equal? (car xs) '(%mov %rdx %rbx))
                                 (chk (cdr xs)))))))
        (assert-true "Issue #990: typed/narrowing forwarding & cross-call const/callee-saved retention"
                     (and narrowed-u32? fwd-const? fwd-cs?)))
      ;; 29e. Negative safety tests: setjmp blocks call-spanning promotion & %mov dst %rsp protects escaped slot
      (let* ((sj-body
              '((%store-typed u32 %rsp -8 %rdi)
                (%c-call "setjmp" 8 #f 1)
                (%load-typed i32 %rax %rsp -8)
                (%return %rax)))
             (sj-res (lir-regalloc-global-callfree sj-body '()))
             (kept-sj? (let chk ((xs sj-res))
                         (and (pair? xs)
                              (or (equal? (car xs) '(%load-typed i32 %rax %rsp -8))
                                  (chk (cdr xs))))))
             (lea-body
              '((%store %rsp -16 7)
                (%mov %rdi %rsp)
                (%add %rdi -16)
                (%c-call "ext_ptr" 24 #f 1)
                (%load %rax %rsp -16)
                (%return %rax)))
             (lea-unsafe (lir-regalloc-collect-unsafe-ivs-with-mode lea-body #f))
             (lea-res (lir-regalloc-global-callfree lea-body lea-unsafe))
             (kept-lea? (let chk ((xs lea-res))
                          (and (pair? xs)
                               (or (equal? (car xs) '(%load %rax %rsp -16))
                                   (chk (cdr xs)))))))
        (assert-true "Issue #990: setjmp & address-taken %rsp slots remain safely on stack"
                     (and kept-sj? kept-lea?)))
      ;; 29f. 140c push/pop zero-frame emission (negative &local lea + 0-local alignment push/pop)
      (let* ((fn-lea
              '((%store %rsp -8 %rbx)
                (%mov %rbx %rdi)
                (%mov %rsi %rsp)
                (%add %rsi -16)
                (%store %rsp -16 %rsi)
                (%direct-call ext_lea 8)
                (%load %rbx %rsp -8)
                (%return)))
             (plan-lea (c-tu-analyze-hoist-frame fn-lea))
             (fn-zero
              '((%direct-call ext_zero 24)
                (%return)))
             (plan-zero (c-tu-analyze-hoist-frame fn-zero))
             (fn-odd-delta
              '((%store %rsp -8 %rbx)
                (%store %rsp -24 7)
                (%store %rsp -24 8)
                (%c-call "ext_stackarg" 24 #f 8)
                (%store %rsp -64 9)
                (%c-call "ext_norm" 24 #f 1)
                (%load %rbx %rsp -8)
                (%return)))
             (plan-odd-delta (c-tu-analyze-hoist-frame fn-odd-delta)))
        (assert-true "Issue #990: 140c extracts %rbx push/pop even with negative %mov %rsi %rsp + %add -16"
                     (and plan-lea (= (length (caddr plan-lea)) 1) (eq? (car (caddr plan-lea)) '%rbx)))
        (assert-true "Issue #990: 140c replaces 0-local even-push alignment sub $8,%rsp with push/pop"
                     (and plan-zero (= (car plan-zero) 0) (= (length (caddr plan-zero)) 1)))
        (assert-true "Issue #990: odd-push function with deltas stack-arg call preserves 16B alignment"
                     (and plan-odd-delta
                          (or (null? (caddr plan-odd-delta))
                              (= (modulo (- (car plan-odd-delta) 24) 16) 0)))))
      ;; 29g. Frequency-priority global allocation picks higher-count slot ahead of lower-count earlier slots
      (let* ((freq-res
              (lir-regalloc-global-callfree
               '((%store %rsp -8 %rdi)
                 (%store %rsp -16 %rsi)
                 (%store %rsp -24 %rdx)
                 (%store %rsp -32 %rcx)
                 (%store %rsp -40 %r8)
                 (%store %rsp -48 %r9)
                 (%store %rsp -56 99)
                 (%load %rax %rsp -56)
                 (%load %rbx %rsp -56)
                 (%load %rcx %rsp -56)
                 (%c-call "f_freq" 8 #f 6)
                 (%load %rax %rsp -8)
                 (%load %rdi %rsp -16)
                 (%load %rsi %rsp -24)
                 (%load %rdx %rsp -32)
                 (%load %r8 %rsp -40)
                 (%load %r9 %rsp -48)
                 (%load %r10 %rsp -56)
                 (%add %rax %r10)
                 (%return %rax))
               '()))
             (still-reads-56?
              (let chk ((xs freq-res))
                (and (pair? xs)
                     (or (equal? (car xs) '(%load %r10 %rsp -56))
                         (chk (cdr xs)))))))
        (assert-false "Issue #990: frequency-priority promotes -56 (cnt=5) into register ahead of 6 earlier cnt=2 slots"
                      still-reads-56?))
      ;; 30. Issue #991: hot-slot disp8 ordering, cross-call callee-saved ext retention & 32-bit demand across %label/%c-call
      (let* ((slot-prog
              '((%store %rsp -8 1)
                (%store %rsp -16 2)
                (%store %rsp -24 3)
                (%store %rsp -32 4)
                (%store %rsp -40 5)
                (%store %rsp -48 6)
                (%store %rsp -56 7)
                (%store %rsp -64 8)
                (%store %rsp -72 9)
                (%store %rsp -80 10)
                (%store %rsp -88 11)
                (%store %rsp -96 12)
                (%store %rsp -104 13)
                (%store %rsp -112 14)
                (%store %rsp -120 15)
                (%store %rsp -128 16)
                (%store %rsp -136 17)
                (%store %rsp -144 18)
                (%store %rsp -152 19)
                (%load %rax %rsp -152)
                (%add %rax 1)
                (%store %rsp -152 %rax)
                (%load %rcx %rsp -152)
                (%add %rax %rcx)
                (%return %rax)))
             (compacted (lir-compact-stack-slots slot-prog))
             (hot-off (let find-hot ((xs compacted))
                        (if (null? xs) 0
                            (let ((i (car xs)))
                              (if (and (pair? i) (eq? (car i) '%store)
                                       (eq? (cadr i) '%rsp) (equal? (cadddr i) 19))
                                  (caddr i)
                                  (find-hot (cdr xs)))))))
             (cold-off (let find-cold ((xs compacted))
                         (if (null? xs) 0
                             (let ((i (car xs)))
                               (if (and (pair? i) (eq? (car i) '%store)
                                        (eq? (cadr i) '%rsp) (equal? (cadddr i) 1))
                                   (caddr i)
                                   (find-cold (cdr xs)))))))
             (ext-call-res
              (lir-fold-redundant-extensions
               '((%sext i32 %rbx %rdi)
                 (%c-call "helper_ext" 8 #f 1)
                 (%sext i32 %rax %rbx)
                 (%return %rax))))
             (ext-folded? (let chk ((xs ext-call-res))
                            (and (pair? xs)
                                 (or (equal? (car xs) '(%mov %rax %rbx))
                                     (chk (cdr xs))))))
             (demand-res
              (lir-fold-redundant-extensions
               '((%c-call "ret_i32" 8 #f 0)
                 (%sext i32 %rax %rax)
                 (%label L_after_sext)
                 (%store-typed i32 %rsp -8 %rax)
                 (%c-call "sink_void" 8 #f 1)
                 (%return))))
             (dropped-sext? (not (let chk ((xs demand-res))
                                   (and (pair? xs)
                                        (or (and (pair? (car xs)) (eq? (caar xs) '%sext))
                                            (chk (cdr xs))))))))
        (assert-true "Issue #991: lir-compact-stack-slots packs hot slot deeper (disp8 after hoist) than cold slot"
                     (and (< hot-off 0) (< hot-off cold-off)))
        (assert-true "Issue #991: callee-saved %rbx sign-extension fact survives non-setjmp C99 call"
                     ext-folded?)
        (assert-true "Issue #991: 32-bit-only demand propagates across %label and clobbered %c-call"
                     dropped-sext?)))
    (lambda ()
      (lir-set-c99-mode! prev-c99)
      (set-lir-linear-scan-enabled! prev-ls)
      (set-car! *backend-gc-mode* prev-gc))))

(test-end "Pass 133 (LIR Peephole & DCE)")
