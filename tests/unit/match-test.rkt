#lang racket/base

;; Tests for the pattern matcher in covenant/regex.rhm. Racket's regexps are
;; the independent check: random patterns must match the same strings. They
;; reject a repetition of something that can be empty, so such patterns have
;; their own tests.

(require rackunit racket/list racket/string
         (only-in (lib "covenant/regex.rhm") parse_regex matches_whole))

(define (matches? pattern text)
  (matches_whole (parse_regex (string->immutable-string pattern)) (string->immutable-string text)))
(define (racket-regexp pattern)
  (with-handlers ([exn:fail? (lambda (_) #f)]) (pregexp (string-append "^(?:" pattern ")$"))))

(define generator (make-pseudo-random-generator))
(parameterize ([current-pseudo-random-generator generator]) (random-seed 1730))
(define (pick xs) (list-ref xs (random (length xs) generator)))

(define (random-pattern depth)
  (if (zero? depth)
      (pick '("a" "b" "0" "." "[ab]" "[^a]" "[a-c0-9]" "\\d" "\\D" "\\w" "\\W" "\\s" "\\S" "\\."))
      (case (pick '(sequence sequence either repeat repeat))
        [(sequence) (string-append (random-pattern (sub1 depth)) (random-pattern (sub1 depth)))]
        [(either) (format "(~a|~a)" (random-pattern (sub1 depth)) (random-pattern (sub1 depth)))]
        [else (format "(~a)~a" (random-pattern (sub1 depth))
                      (pick '("*" "+" "?" "{2}" "{1,}" "{0,2}" "{2,3}" "{0}")))])))
(define (random-string)
  (list->string (for/list ([_ (in-range (random 7 generator))])
                  (pick (string->list "aaabbc09._ \n\té")))))

(define compared 0)
(define matched 0)
(for ([_ (in-range 1500)])
  (define pattern (random-pattern (random 4 generator)))
  (define expected (racket-regexp pattern))
  (when expected
    (for ([_ (in-range 20)])
      (define text (random-string))
      (define result (matches? pattern text))
      (set! compared (add1 compared))
      (when result (set! matched (add1 matched)))
      (unless (eq? result (regexp-match? expected text))
        (fail (format "~s on ~s: got ~a, but Racket disagrees" pattern text result))))))
(check-true (and (> compared 15000) (> matched 1000)) "enough was compared, and enough matched")

;; Repeating something that can be empty.
(for ([test '(("(a*)*" "aaa" #t) ("(a*)*" "" #t) ("(a*)*" "ab" #f) ("(a|)+" "aa" #t)
              ("(a?){2,3}" "" #t) ("(a?){2,3}" "aaa" #t) ("(a?){2,3}" "aaaa" #f)
              ("((a?b?)*c)*" "abcbac" #t) ("()*" "" #t) ("()*" "a" #f) ("(a{0}){5}" "" #t))])
  (check-equal? (matches? (car test) (cadr test)) (caddr test) (format "~s" test)))

(check-true (matches? "." "\n") "`.` matches a line break")
(check-false (matches? "a" "a\n") "the end is the end of the text")
(check-false (matches? "\\d" "٣") "`\\d` is ASCII only")
(check-false (matches? "\\w" "é") "`\\w` is ASCII only")
(check-true (matches? "\\W" "é"))

;; A backtracking matcher would need longer than the universe has existed.
(define-values (_results _cpu ms _gc)
  (time-apply (lambda ()
                (check-false (matches? "(a|aa)*b" (string-append (make-string 5000 #\a) "cb")))
                (check-true (matches? "(a*)*b?" (make-string 5000 #\a))))
              '()))
(check-true (< ms 5000) (format "slow patterns took ~a ms" ms))
