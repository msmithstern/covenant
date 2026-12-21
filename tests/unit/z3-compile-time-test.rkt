#lang racket/base

;; Covenant runs Z3 at compile time (its static checks happen during
;; expansion). This module calls Z3 from a macro, so compiling it runs Z3
;; at phase 1; the answers are embedded in the compiled code.

(require rackunit (for-syntax racket/base covenant/z3))

(define-syntax (z3-at-compile-time stx)
  (syntax-case stx ()
    [(_ smt vars)
     (datum->syntax stx (covenant_z3_run (syntax-e #'smt) (syntax-e #'vars) 5))]))

(check-equal? (z3-at-compile-time "(declare-const x Int)(assert (> x 1))(assert (< x 1))" "")
              "unsat")
(check-equal? (z3-at-compile-time "(declare-const s String)(assert (str.contains s \"PAYROLL\"))(assert (= (str.len s) 7))" "s")
              "sat\ns \"PAYROLL\"")
