#lang racket/base

;; Random migrations, and pairs of versions without one. When the checks prove
;; that v2 accepts every v1 payload, there is no payload to replay, so it is
;; tested here: v2 must accept every valid random v1 payload, once it is
;; migrated if there is a migration. The bound is 2 and lists have up to
;; 5 elements. COVENANT_FUZZ_SEED and COVENANT_PROVEN_COUNT change the seed
;; and the number of programs of each kind.

(require rackunit "helpers/random-contract.rkt"
         (only-in "helpers/fix.rhm" passes refused))

(define seed (setting "COVENANT_FUZZ_SEED" 1730))
(make-random (+ seed 3))
(define payloads (for/list ([_ (in-range 400)]) (random-payload #:undeclared? #t)))
;; How many of `tries` programs from `make` are proven. None of the payloads may
;; show otherwise.
(define (count-proven tries make)
  (for/fold ([proven 0]) ([_ (in-range tries)])
    (define-values (program text) (make))
    (cond
      [(passes program 2)
       (define why (for/or ([p payloads]) (define r (refused program p)) (and r (cons r p))))
       (when why
         (fail (format "proven, but v2 says ~a\nfor ~s\nseed ~a\n~a" (car why) (cdr why) seed text)))
       (add1 proven)]
      [else proven])))

(define tries (setting "COVENANT_PROVEN_COUNT" 120))
(define with-migration (count-proven tries (lambda () (random-migration 1 1))))
(define without-migration (count-proven tries random-versions))
(check-true (> with-migration 5) (format "only ~a migrations were proven" with-migration))
(check-true (> without-migration 20) (format "only ~a pairs were proven" without-migration))
(when (getenv "COVENANT_SHOW_COUNTS")
  (printf "~a migrations and ~a pairs proven\n" with-migration without-migration))
