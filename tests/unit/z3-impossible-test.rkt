#lang racket/base

;; An "impossible" answer has no payload to replay, so it is tested here:
;; whatever the static checks prove about a random contract, no random payload
;; may contradict. The bound is 2 and the payloads have lists of up to 5
;; elements, so claims about longer lists are tested too.
;; COVENANT_FUZZ_SEED and COVENANT_IMPOSSIBLE_COUNT change the seed and the
;; number of contracts.

(require rackunit "helpers/random-contract.rkt"
         (only-in "helpers/fix.rhm" impossible contradicts claim_text))

(define seed (setting "COVENANT_FUZZ_SEED" 1730))
(make-random (add1 seed))
(define payloads (for/list ([_ (in-range 600)]) (random-payload)))
(define claims 0)
(for ([_ (in-range (setting "COVENANT_IMPOSSIBLE_COUNT" 110))])
  (define-values (contract text) (random-contract 3))
  (for ([claim (impossible contract 2)])
    (set! claims (add1 claims))
    (define wrong (for/first ([p payloads] #:when (contradicts contract claim p)) p))
    (when wrong
      (fail (format "~a\nbut this payload shows otherwise: ~s\nseed ~a\n~a" (claim_text claim) wrong seed text)))))
(check-true (> claims 40) (format "only ~a claims" claims))
