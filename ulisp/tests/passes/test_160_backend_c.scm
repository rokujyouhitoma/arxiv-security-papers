;;; =======================================================================
;;; Unit Test Suite: ULisp Pass 160 (Portable C Backend)
;;; Conforms to Issue #572 & Nanopass Architecture Quality Standard
;;; =======================================================================




(test-begin "Pass 160 (Portable C Backend)")

;; 1. Label sanitization
(assert-equal "c sanitize leading dot" "ulisp_L_else_1" (c-sanitize-label ".L_else_1"))
(assert-equal "c sanitize normal" "scheme_entry" (c-sanitize-label "scheme_entry"))

;; 2. Register formatting
(assert-equal "c reg ret" "reg_ret" (c-reg->str '%ret))
(assert-equal "c reg hp" "reg_hp" (c-reg->str '%hp))
(assert-equal "c reg sp" "reg_sp" (c-reg->str '%sp))

;; 3. Memory reference formatting
(assert-equal "c mem sp" "(*(uint64_t *)(reg_sp + (-8)))" (c-mem-ref '%sp -8))
(assert-equal "c mem reg" "(*(uint64_t *)(((char *)(uintptr_t)reg_ret) + (7)))" (c-mem-ref '%ret 7))
(assert-equal "c mem byte" "(*(uint8_t *)(((char *)(uintptr_t)reg_arg2) + (reg_ret)))" (c-mem-byte-ref '%arg2 '%ret))

;; 4. Operand formatting
(assert-equal "c operand int" "42LL" (c-operand->str 42))
(assert-equal "c operand stack" "(*(uint64_t *)(reg_sp + (-8)))" (c-operand->str '(%stack -8)))

;; 5. Target directive predicate
(assert-true "c target directive matches" (c-target-directive? '(!target c)))
(assert-true "c target directive rejects x86" (not (c-target-directive? '(!target x86_64))))
(assert-true "c target directive rejects other" (not (c-target-directive? '(+ 1 2))))

;; 6. End-to-end pipeline to LIR verification for C backend
(let* ((core-ast (desugar-all '(let ((x 10)) (+ x 32))))
       (opt-ast (cp0-optimize core-ast))
       (anf-ast (anf-all opt-ast))
       (clos-ast (closure-convert anf-ast))
       (lir (generate-lir clos-ast)))
  (assert-true "lir generated for c backend" (pair? lir))
  (assert-equal "lir tag" '%lir-program (car lir)))

;; 7. Issue #935: Variable register shift count C emission with unsigned &63 mask
(let ((captured '()))
  (set-emit-line-sink! (lambda (line) (set! captured (cons line captured))))
  (emit-c-instruction '(%shl %ret %arg3))
  (emit-c-instruction '(%shr %ret %arg3))
  (emit-c-instruction '(%shr %tmp2 %ret %arg3))
  (emit-c-instruction '(%sar %ret %arg3))
  (set-emit-line-sink! #f)
  (assert-equal "emit-c-instruction emits masked uint64_t shifts for %arg3"
                '("    reg_ret = ((uint64_t)reg_ret) << ((uint64_t)reg_arg3 & 63);"
                  "    reg_ret = ((uint64_t)reg_ret) >> ((uint64_t)reg_arg3 & 63);"
                  "    reg_tmp2 = ((uint64_t)reg_ret) >> ((uint64_t)reg_arg3 & 63);"
                  "    reg_ret = (uint64_t)(((int64_t)reg_ret) >> ((uint64_t)reg_arg3 & 63));")
                (reverse captured)))

;; 8. Issue #957: Shared arithmetic slow-path stub definition & call site name parity
(let* ((core-ast (desugar-all '((lambda (x) (* x x)) 10)))
       (opt-ast (cp0-optimize core-ast))
       (anf-ast (anf-all opt-ast))
       (clos-ast (closure-convert anf-ast))
       (lir (generate-lir clos-ast))
       (captured '())
       (has-line-prefix?
         (lambda (lines prefix)
           (let loop ((xs lines))
             (cond
               ((null? xs) #f)
               ((string-starts-with? (car xs) prefix) #t)
               (else (loop (cdr xs))))))))
  (set-emit-line-sink! (lambda (line) (set! captured (cons line captured))))
  (emit-c lir 'hybrid)
  (set-emit-line-sink! #f)
  (let ((lines (reverse captured)))
    (assert-true "emit-c defines __ulisp_slow_ulisp_fn_num_star_a16"
                 (has-line-prefix? lines "static void __ulisp_slow_ulisp_fn_num_star_a16(void) {"))
    (assert-true "emit-c calls matching __ulisp_slow_ulisp_fn_num_star_a16();"
                 (has-line-prefix? lines "    __ulisp_slow_ulisp_fn_num_star_a16();"))
    (assert-true "emit-c does not emit mismatched ulisp_fn___ulisp_slow_ stub name"
                 (not (has-line-prefix? lines "static void ulisp_fn___ulisp_slow_")))))

(test-end "Pass 160 (Portable C Backend)")
