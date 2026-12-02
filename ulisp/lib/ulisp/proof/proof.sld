;;; =======================================================================
;;; ULisp R7RS Library: (ulisp proof) Declarative Verification DSL
;;; Conforms to DSN-33-11, DSN-33-21 & Issue #994
;;; Traceability: ulisp/docs/ref_r7rs_compliance.md
;;; =======================================================================

(define-library (ulisp proof)
  (export
    *proof-max-vars*
    *proof-max-edges*
    *proof-max-tactic-steps*
    *proof-safe-int-bound*
    proof-safe-int?
    proof-normalize-affine
    proof-affine-equal?
    proof-dl-empty
    proof-dl-add-edge
    proof-dl-add-formula
    proof-dl-unsat?
    proof-dl-entails?
    proof-run-tactics)
  (import (scheme base))
  (include "diff_logic.scm")
  (include "tactics.scm"))
