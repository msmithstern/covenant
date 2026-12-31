#lang racket/base

;; Random migrations. With every Z3 variable fixed to the values of a random v1
;; payload, each v2 rule as rewrite.rhm rewrites it must give what the
;; validator says about the payload after the real migration. The same for
;; what v2 requires of its fields. COVENANT_FUZZ_SEED and
;; COVENANT_VERSIONS_COUNT change the seed and the number of programs.

(require rackunit racket/list "helpers/random-contract.rkt"
         (only-in "helpers/fix.rhm" versions_agreement))

(define seed (setting "COVENANT_FUZZ_SEED" 1730))
(make-random (+ seed 2))

(define results
  (append*
   (for/list ([_ (in-range (setting "COVENANT_VERSIONS_COUNT" 150))])
     (define-values (program text) (random-migration 0 2))
     (define payload (random-payload #:undeclared? #t))
     (define short? (<= (longest-list payload) 2))
     (define found (versions_agreement program payload 2))
     (for ([r found])
       (unless (or (string=? r "agree") (and (string=? r "allowed") (not short?)))
         (fail (format "Z3 disagrees: ~a\n~s\nseed ~a\n~a" r payload seed text))))
     found)))
(define agreed (count (lambda (r) (string=? r "agree")) results))
(check-true (> agreed (* 1/2 (length results))) (format "only ~a of ~a are exact" agreed (length results)))
(when (getenv "COVENANT_SHOW_COUNTS")
  (printf "~a of ~a exact\n" agreed (length results)))
