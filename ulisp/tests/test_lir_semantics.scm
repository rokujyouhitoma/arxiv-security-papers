;;; =======================================================================
;;; Test Suite: Executable LIR Formal Semantics & 5-Subsystem SSOT Projection
;;; Conforms to DSN-33-42, Issue #997, #988, #989
;;; =======================================================================

(test-begin "Executable LIR Formal Semantics & 5-Subsystem SSOT Projection")

;;; -----------------------------------------------------------------------
;;; Group 1: define-lir-op Registry Completeness & Verifier Arity Projection
;;; -----------------------------------------------------------------------
(display "\n--- Group 1: define-lir-op Registry & Verifier Projection ---\n")

(let ((specs (all-lir-op-specs)))
  (assert-true "1.1 at least 95 canonical LIR opcodes registered"
               (>= (length specs) 95)))

(for-each
 (lambda (op)
   (assert-true (string-append "1.2 core opcode registered: " (symbol->string op))
                (lir-op-registered? op)))
 '(%nop %loc %label %block %jump %jump-if-false %jump-if %jump-cond
   %jump-if-zero %direct-jump %switch %return %ret
   %c-call %call-foreign %call-indirect %call-closure %direct-call
   %dispatch-consumer %tail-call-closure
   %mov %load %store %load-byte-zx %store-byte %load-typed %store-typed
   %push %pop %code-ref %str-ref %global-ref %global-addr %global-set! %alloc-stack
   %add %raw-add %sub %raw-sub %imul %raw-mul %neg %not %inc %cqo
   %idiv %udiv %urem %shl %shr %sar %bit-and %bit-or %bit-xor
   %cmp %raw-cmp %set-boolean %add-overflow %sub-overflow %mul-overflow
   %setb %setbe %seta %setae %sext %zext %trunc
   %fmov %fadd %fsub %fmul %fdiv %fcmp %fneg %fpext %fptrunc %sitofp %fptosi
   %bitcast-f64-to-i64 %bitcast-i64-to-f64
   %box-fixnum %unbox-fixnum %box-flonum %unbox-flonum
   %syscall %memory-fence %safepoint-poll %alloc %atomic-cas!
   %managed-alloc %managed-safepoint-poll %managed-write-barrier
   %capture-cc %push-handler %pop-handler %raise %set-values-count %store-values-buf))

(assert-true "1.3 lir-op-arity-ok? accepts (%not %rax)"
             (lir-op-arity-ok? '(%not %ret)))
(assert-false "1.4 lir-op-arity-ok? rejects (%not %rax %rbx)"
              (lir-op-arity-ok? '(%not %ret %tmp2)))
(assert-true "1.5 lir-op-arity-ok? accepts 3-op (%udiv %rax %rbx %rcx)"
             (lir-op-arity-ok? '(%udiv %ret %tmp2 %arg3)))
(assert-true "1.6 lir-op-arity-ok? accepts 1-op (%udiv %rbx)"
             (lir-op-arity-ok? '(%udiv %tmp2)))
(assert-true "1.7 lir-valid-inst? accepts (%not %rax) via SSOT verifier projection"
             (lir-valid-inst? '(%not %ret)))
(assert-false "1.8 lir-valid-inst? rejects (%not %rax %rbx) via SSOT verifier projection"
              (lir-valid-inst? '(%not %ret %tmp2)))

;;; -----------------------------------------------------------------------
;;; Group 2: nanopass_meta Projection Parity (Issues #988 & #989)
;;; -----------------------------------------------------------------------
(display "\n--- Group 2: nanopass_meta Metadata Projection Parity ---\n")

(assert-true "2.1 %c-call defines %rax"
             (lir-inst-defines-reg? '(%c-call foo 0) '%ret))
(assert-true "2.2 %load (%load %rcx %rax 8) defines %rcx and not %rax"
             (and (lir-inst-defines-reg? '(%load %arg3 %ret 8) '%arg3)
                  (not (lir-inst-defines-reg? '(%load %arg3 %ret 8) '%ret))))
(assert-true "2.3 %load dst=%rax (-1 path) defines %rax and clobbers %rcx"
             (and (lir-inst-defines-reg? '(%load %ret %ret -1) '%ret)
                  (lir-inst-defines-reg? '(%load %ret %ret -1) '%arg3)))
(assert-true "2.4 #989: %store heap WB indexed write on %rdx defines %rdx & %rax"
             (and (lir-inst-defines-reg? '(%store %arg2 %arg3 %arg4) '%arg2)
                  (lir-inst-defines-reg? '(%store %arg2 %arg3 %arg4) '%ret)
                  (lir-inst-defines-reg? '(%store %arg2 -1 %arg4) '%arg2)))
(assert-false "2.5 #989: %store stack spill writes nothing to %rdx or %rax"
              (or (lir-inst-defines-reg? '(%store %sp 0 %arg3) '%arg2)
                  (lir-inst-defines-reg? '(%store %sp 0 %arg3) '%ret)))
(assert-true "2.6 #989: %atomic-cas! defines %rax and %rdx"
             (and (lir-inst-defines-reg? '(%atomic-cas! %tmp2 %arg3 %arg4) '%ret)
                  (lir-inst-defines-reg? '(%atomic-cas! %tmp2 %arg3 %arg4) '%arg2)))
(assert-true "2.7 #988: %c-call clobbers volatile x86_64 regs"
             (let ((cs (lir-op-clobbers '(%c-call foo 0) 'x86_64)))
               (and (memq '%arg0 cs) (memq '%tmp1 cs) #t)))
(assert-true "2.8 %atomic-cas! is memory barrier"
             (lir-inst-memory-barrier? '(%atomic-cas! %tmp2 %arg3 %arg4)))
(assert-false "2.9 %add is not memory barrier"
              (lir-inst-memory-barrier? '(%add %ret %tmp2)))

;;; -----------------------------------------------------------------------
;;; Group 3: %not 1-Op Bitwise NOT & Constant Folding / SCCP / VM Parity
;;; -----------------------------------------------------------------------
(display "\n--- Group 3: %not Bitwise NOT Parity Across Projections ---\n")

(assert-equal "3.1 lir-semantics-eval-pure (%not 0) = -1"
              -1
              (lir-semantics-eval-pure '%not '(0) #t))
(assert-equal "3.2 lir-semantics-eval-pure (%not -1) = 0"
              0
              (lir-semantics-eval-pure '%not '(-1) #t))
(assert-equal "3.3 lir-semantics-eval-pure (%not 5) = -6"
              -6
              (lir-semantics-eval-pure '%not '(5) #t))

(assert-equal "3.4 133a lir-peephole-eval-unary-const (%not 5) = -6"
              -6
              (lir-peephole-eval-unary-const '%not 5))
(assert-equal "3.5 133a lir-peephole-eval-bin-const (%add 40 2) = 42"
              42
              (lir-peephole-eval-bin-const '%add 40 2))

(let ((sccp-res (%mir-sccp-eval-inst '(%not (%reg i64 v0)) '((v0 const . 5)))))
  (assert-equal "3.6 132a %mir-sccp-eval-inst (%not 5) folds to (v0 const . -6)"
                '(v0 const . -6)
                sccp-res))

(let ((shl-oob (%mir-sccp-eval-inst '(%shl (%reg i64 v0) 64) '((v0 const . 1)))))
  (assert-equal "3.7 132a %mir-sccp-eval-inst refuses to fold out-of-range %shl poison"
                '(v0 . bottom)
                shl-oob))

(assert-equal "3.8 LIR VM executes (%not %rax) as 64-bit bitwise NOT"
              -6
              (eval-lir-program
               '(%lir-program
                 (strings ())
                 (stackmaps ())
                 (%lir-functions)
                 (%lir-main
                  (frame-size 0)
                  (body
                   (%mov %ret 5)
                   (%not %ret)
                   (%return %ret))))))

;;; -----------------------------------------------------------------------
;;; Group 4: 2-Layer %poison / %ub Model (Pure Eval + VM Strict Execution)
;;; -----------------------------------------------------------------------
(display "\n--- Group 4: 2-Layer %poison / %ub Semantics ---\n")

(assert-true "4.1 (%shl 1 64) produces %poison in strict UB mode"
             (lir-poison? (lir-semantics-eval-pure '%shl '(1 64) #t)))
(assert-true "4.2 (%sar 8 -1) produces %poison in strict UB mode"
             (lir-poison? (lir-semantics-eval-pure '%sar '(8 -1) #t)))
(assert-true "4.3 %poison propagates through %add"
             (lir-poison? (lir-semantics-eval-pure '%add (list (lir-poison-val 'shift) 1) #t)))
(assert-true "4.4 (%idiv 10 0) produces %ub division-by-zero"
             (lir-ub? (lir-semantics-eval-pure '%idiv '(10 0) #t)))
(assert-true "4.5 (%idiv INT64_MIN -1) produces %ub signed-div-overflow"
             (lir-ub? (lir-semantics-eval-pure '%idiv (list *lir-sem-min-s64* -1) #t)))

;; Unused poison propagates through ALU & %mov & stack without trapping; function returns 99
(let ((res
       (lir-vm-run-tv-vector
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions)
          (%lir-main
           (frame-size 16)
           (body
            (%mov %tmp2 1)
            (%shl %tmp2 64)
            (%add %tmp2 5)
            (%mov (%stack 0) %tmp2)
            (%mov %arg3 (%stack 0))
            (%mov %ret 99)
            (%return %ret))))
        '%main '() 10000)))
  (assert-equal "4.6 dead %poison does not trap and returns 99"
                'ok
                (car res))
  (assert-equal "4.7 dead %poison program return value is 99"
                99
                (cadr res)))

;; Poison used as branch condition promotes to immediate %ub trap
(let ((res
       (lir-vm-run-tv-vector
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions)
          (%lir-main
           (frame-size 0)
           (body
            (%mov %tmp2 1)
            (%shl %tmp2 64)
            (%jump-if-false %tmp2 .L_bad)
            (%mov %ret 1)
            (%return %ret)
            (%label .L_bad)
            (%mov %ret 2)
            (%return %ret))))
        '%main '() 10000)))
  (assert-equal "4.8 %poison reaching %jump-if-false promotes to %ub"
                'ub
                (car res)))

;; Poison used as %load base promotes to %ub
(let ((res
       (lir-vm-run-tv-vector
        '(%lir-program
          (strings ())
          (stackmaps ())
          (%lir-functions)
          (%lir-main
           (frame-size 0)
           (body
            (%mov %tmp2 1)
            (%shr %tmp2 64)
            (%load %ret %tmp2 0)
            (%return %ret))))
        '%main '() 10000)))
  (assert-equal "4.9 %poison reaching %load address promotes to %ub"
                'ub
                (car res)))

;; INT64_MIN / -1 traps under strict-ub VM
(let ((res
       (lir-vm-run-tv-vector
        (list '%lir-program
              '(strings ())
              '(stackmaps ())
              '(%lir-functions)
              (list '%lir-main
                    '(frame-size 0)
                    (list 'body
                          (list '%mov '%ret *lir-sem-min-s64*)
                          '(%mov %tmp2 -1)
                          '(%cqo)
                          '(%idiv %tmp2)
                          '(%return %ret))))
        '%main '() 10000)))
  (assert-equal "4.10 INT64_MIN / -1 promotes to %ub"
                'ub
                (car res)))

;;; -----------------------------------------------------------------------
;;; Group 5: Full L_mir_ssa VM Execution (Virtual Registers, Blocks, Recursion)
;;; -----------------------------------------------------------------------
(display "\n--- Group 5: Full L_mir_ssa VM Execution & vregs Frame Isolation ---\n")

(let ((mir-rec-prog
       '(%lir-program
         (strings ())
         (stackmaps ())
         (%lir-functions
          (%lir-function .fact (%arg0)
            (frame-size 0)
            (body
             (%block %entry ()
               (%mov (vreg 0) %arg0)
               (%cmp (vreg 0) 1)
               (%jump-cond jle .L_base)
               (%jump .L_rec ()))
             (%block .L_base ()
               (%return 1))
             (%block .L_rec ()
               (%mov (%reg i64 v1) (vreg 0))
               (%sub (%reg i64 v1) 1)
               (%mov %arg0 (%reg i64 v1))
               (%direct-call .fact 0)
               (%mov (%reg i64 v2) %ret)
               (%imul (%reg i64 v2) (vreg 0))
               (%return (%reg i64 v2))))))
         (%lir-main
          (frame-size 0)
          (body
           (%mov %arg0 6)
           (%direct-call .fact 0)
           (%return %ret))))))
  (assert-equal "5.1 L_mir_ssa recursive factorial(6) evaluates to 720 with vreg frame isolation"
                720
                (eval-lir-program mir-rec-prog)))

(let ((mir-switch-prog
       '(%lir-program
         (strings ())
         (stackmaps ())
         (%lir-functions
          (%lir-function .sel (%arg0)
            (frame-size 0)
            (body
             (%block %entry ()
               (%mov x %arg0)
               (%switch x .L_def ((0 .L_zero (10)) (1 .L_one (20)))))
             (%block .L_zero (p0)
               (%add p0 5)
               (%return p0))
             (%block .L_one (p1)
               (%add p1 7)
               (%return p1))
             (%block .L_def ()
               (%return 99)))))
         (%lir-main
          (frame-size 0)
          (body
           (%mov %arg0 1)
           (%direct-call .sel 0)
           (%return %ret))))))
  (assert-equal "5.2 L_mir_ssa %switch with block args evaluates to 27"
                27
                (eval-lir-program mir-switch-prog)))

;;; -----------------------------------------------------------------------
;;; Group 6: Refinement Check lir-vm-refines? Truth Table
;;; -----------------------------------------------------------------------
(display "\n--- Group 6: Refinement Truth Table (src <= tgt) ---\n")

(assert-true "6.1 identical concrete results refine"
             (eq? #t (lir-vm-refines? '(ok 42 #f () ()) '(ok 42 #f () ()))))
(assert-true "6.2 src=%ub refines to concrete tgt (UB exploitation)"
             (eq? #t (lir-vm-refines? '(ub div0 "trap" () ()) '(ok 0 #f () ()))))
(assert-true "6.3 src=%poison refines to concrete tgt"
             (eq? #t (lir-vm-refines? (list 'ok (lir-poison-val 'shift) #f '() '())
                                      '(ok 123 #f () ()))))
(assert-false "6.4 concrete src cannot refine to %ub tgt"
              (eq? #t (lir-vm-refines? '(ok 42 #f () ()) '(ub div0 "trap" () ()))))
(assert-false "6.5 concrete return value mismatch rejected"
              (eq? #t (lir-vm-refines? '(ok 42 #f () ()) '(ok 43 #f () ()))))
(assert-false "6.6 concrete mem-trace mismatch rejected"
              (eq? #t (lir-vm-refines? '(ok 0 #f ((100 8 7)) ()) '(ok 0 #f ((100 8 8)) ()))))
(assert-false "6.7 concrete syscall-trace mismatch rejected"
              (eq? #t (lir-vm-refines? '(ok 0 #f () ((syscall 1))) '(ok 0 #f () ((syscall 2))))))

(test-end)
(assert-report)
