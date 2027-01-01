#lang racket/base

;; Random connections, checked as compiling does. When one gives no error and
;; no warning, there is no payload to replay, so it is tested here: the consumer
;; must accept every random payload that the producer accepts. When one fails,
;; the payload in the error must show it, for the two validators. The bound is 2
;; and lists have up to 5 elements. COVENANT_FUZZ_SEED and
;; COVENANT_CONNECTION_COUNT change the seed and the number of connections.

(require rackunit racket/list "helpers/random-contract.rkt" covenant/json
         (only-in (lib "covenant/connect.rhm") check_connections)
         (only-in (lib "covenant/core.rhm") program_contracts)
         (only-in (lib "covenant/validate.rhm") problem_lines))

(define seed (setting "COVENANT_FUZZ_SEED" 1730))
(make-random (+ seed 4))
(define payloads (for/list ([_ (in-range 400)]) (random-payload #:undeclared? #t)))
(define (accepts? contract payload) (null? (problem_lines contract payload "payload")))

;; -> 'passed, 'undecided or the error's text
(define (outcome program)
  (define printed (open-output-string))
  (parameterize ([current-error-port printed])
    (with-handlers ([exn:fail:user? exn-message])
      (putenv "COVENANT_LIST_BOUND" "2")
      (check_connections program)
      (if (string=? (get-output-string printed) "") 'passed 'undecided))))

(define-values (passed failed)
  (for/fold ([passed 0] [failed 0]) ([_ (in-range (setting "COVENANT_CONNECTION_COUNT" 120))])
    (define-values (program text) (random-connection))
    (define producer (first (program_contracts program)))
    (define consumer (second (program_contracts program)))
    (define result (outcome program))
    (define (wrong why payload)
      (fail (format "~a\nfor ~s\nseed ~a\n~a" why payload seed text)))
    (cond
      [(eq? result 'passed)
       (for ([p payloads] #:when (accepts? producer p))
         (unless (accepts? consumer p) (wrong "passed, but the consumer rejects a payload" p)))
       (values (add1 passed) failed)]
      [(string? result)
       (define shown (regexp-match #rx"\n  producer payload: (.*)$" result))
       (when shown
         (define p (json_read_string (cadr shown) "payload"))
         (unless (and (accepts? producer p) (not (accepts? consumer p)))
           (wrong (string-append "the payload does not show it: " result) (cadr shown))))
       (values passed (add1 failed))]
      [else (values passed failed)])))
(check-true (> passed 20) (format "only ~a connections passed" passed))
(check-true (> failed 20) (format "only ~a connections failed" failed))
(when (getenv "COVENANT_SHOW_COUNTS") (printf "~a connections passed, ~a failed\n" passed failed))
