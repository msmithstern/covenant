#lang racket/base

;; Does each formula from covenant/encode.rhm say what its rule says? Random
;; rules are compared on random payloads: with every Z3 variable fixed to the
;; payload's values, Z3 must give the validator's result, and no other unless
;; a list is longer than the bound. Random patterns are compared as well.
;; COVENANT_FUZZ_SEED and COVENANT_AGREE_COUNT change the seed and the number
;; of contracts.

(require rackunit racket/list racket/string "helpers/random-contract.rkt"
         (only-in (lib "covenant/regex.rhm") parse_regex matches_whole)
         (only-in "helpers/fix.rhm" agreement regex_agrees))

(define seed (setting "COVENANT_FUZZ_SEED" 1730))
(make-random seed)
(define counts (make-hash))
(for ([_ (in-range (setting "COVENANT_AGREE_COUNT" 90))])
  (define-values (contract text) (random-contract 4))
  (for ([_ (in-range 2)])
    (define payload (random-payload))
    (for ([result (agreement contract payload 2)])
      (define ok?
        (or (equal? result "agree") (and (equal? result "allowed") (> (longest-list payload) 2))))
      (hash-update! counts (if ok? result 'wrong) add1 0)
      (unless ok? (fail (format "~a\nseed ~a, payload: ~s\n~a" result seed payload text))))))
(check-true (> (hash-ref counts "agree" 0) (* 5 (hash-ref counts "allowed" 0))) (format "~a" counts))

;; Patterns.
(define generator (make-pseudo-random-generator))
(parameterize ([current-pseudo-random-generator generator]) (random-seed seed))
(define (pick xs) (list-ref xs (random (length xs) generator)))
(define (random-pattern depth)
  (if (zero? depth)
      (pick '("a" "b" "0" "." "[ab]" "[^a]" "[^ab\\d]" "[a-c0-9]" "\\d" "\\D" "\\w" "\\W" "\\s" "\\S" "\\." ""))
      (let ([a (random-pattern (sub1 depth))] [b (random-pattern (sub1 depth))])
        (case (random 5 generator)
          [(0 1) (string-append a b)]
          [(2) (format "(~a|~a)" a b)]
          [else (format "(~a)~a" a (pick '("*" "+" "?" "{2}" "{1,}" "{0,2}" "{2,3}" "{0}")))]))))
(define (random-text)
  (string->immutable-string
   (list->string (for/list ([_ (in-range (random 7 generator))]) (pick (string->list "aaabbc09._ \n\té😀"))))))
(define matched 0)
(for ([_ (in-range 250)])
  (define pattern (random-pattern (random 4 generator)))
  (define regex (parse_regex (string->immutable-string pattern)))
  (define texts (for/list ([_ (in-range 20)]) (random-text)))
  (define results (for/list ([t texts]) (matches_whole regex t)))
  (set! matched (+ matched (count values results)))
  (unless (regex_agrees regex texts results)
    (fail (format "Z3 and the matcher disagree about ~s on one of ~s" pattern texts))))
(check-true (> matched 300) "enough strings matched")
