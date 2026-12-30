#lang racket/base

;; Tests for covenant/z3.rkt: answers, string values in models, SMT-LIB
;; string escaping (round trip through Z3), errors, and Z3 lookup.

(require rackunit racket/string covenant/z3)

(define (values-of answer)
  ;; "sat\nNAME VALUE..." -> hash of name -> Racket value
  (check-true (string-prefix? answer "sat\n") answer)
  (for/hash ([line (in-list (cdr (string-split answer "\n")))])
    (define m (regexp-match #rx"^([^ ]+) (.*)$" line))
    (values (cadr m) (covenant_z3_value (caddr m)))))

;; ----- answers -----

(check-equal? (covenant_z3_run "(declare-const x Int)(assert (> x 1))(assert (< x 1))" "x" 5)
              "unsat"
              "unsat, even with vars requested (get-value after unsat is an error Z3 prints)")

(check-equal? (covenant_z3_run "(declare-const x Int)(assert (> x 1))" "" 5)
              "sat"
              "sat with no vars")

(let ([v (values-of (covenant_z3_run "(declare-const x Int)(assert (= x (- 7)))" "x" 5))])
  (check-equal? (hash-ref v "x") -7 "negative Int value"))

(let ([v (values-of (covenant_z3_run "(declare-const b Bool)(assert b)" "b" 5))])
  (check-equal? (hash-ref v "b") #t "Bool value"))

;; ----- strings -----

;; (From Tally: its overlap queries looked like this, two rules' predicates on one
;; transaction. Kept as a test of string values in models.)
(let ([v (values-of
          (covenant_z3_run
           (string-append
            "(declare-const merchant String)(declare-const amount Int)\n"
            "(assert (and (str.prefixof \"TRADER JOE\" merchant) (< amount 20000)))\n"
            "(assert (str.contains merchant \"JOE'S\"))\n")
           "merchant amount" 5))])
  (define m (hash-ref v "merchant"))
  (check-true (string? m))
  (check-true (string-prefix? m "TRADER JOE") m)
  (check-true (string-contains? m "JOE'S") m))

;; Every string must survive Racket -> SMT-LIB literal -> Z3 -> model ->
;; Racket unchanged.
(define (round-trip s)
  (define answer
    (covenant_z3_run (format "(declare-const s String)(assert (= s ~a))" (covenant_smt_string s))
                  "s" 5))
  (hash-ref (values-of answer) "s"))

(for ([s (in-list (list ""
                        "TRADER JOE'S"
                        "AL FORNO #12  PROVIDENCE"
                        "say \"hi\""
                        "\"\""
                        "back\\slash \\u{41} not an escape"
                        "CAFÉ CRÈME"
                        "tab\there\nnewline"
                        "emoji 🍕"))])
  (check-equal? (round-trip s) s (format "round trip of ~s" s)))

(check-equal? (covenant_smt_string "A\"B") "\"A\"\"B\"")
(check-equal? (covenant_smt_string "É") "\"\\u{c9}\"")

;; ----- the reader -----

(check-equal? (read-smt-all "((s \"A\"\"B\") (n 3) (r (/ 1 2)))")
              '(((s "A\"B") (n 3) (r (/ 1 2)))))
(check-equal? (read-smt-all "\"\\u{48}i\"") '("Hi"))

;; ----- errors -----

(let ([a (covenant_z3_run "(assert (> y 1))" "" 5)])
  (check-true (string-prefix? a "error ") a)
  (check-true (string-contains? a "unknown constant") a))

(let ([a (covenant_z3_run "(declare-const s String)(assert (= s \"A\\\"B\"))" "s" 5)])
  (check-true (string-prefix? a "error ") (format "C-style escape is rejected: ~a" a)))

;; Z3's strings can hold half of a surrogate pair; Racket's cannot.
(check-equal? (covenant_z3_run "(declare-const s String)(declare-const x Int)(assert (= x 1))(assert (str.in_re s (re.range \"\\u{d800}\" \"\\u{dfff}\")))" "s x" 5)
              "sat\ns ?\nx 1")

;; ----- lookup -----

(check-exn #rx"z3 was not found at COVENANT_Z3=/nonexistent/z3"
           (lambda ()
             (putenv "COVENANT_Z3" "/nonexistent/z3")
             (dynamic-wind void
                           (lambda () (covenant_z3_run "(assert true)" "" 5))
                           (lambda () (putenv "COVENANT_Z3" "")))))

(check-true (file-exists? (covenant_z3_path)) "z3 is found")
