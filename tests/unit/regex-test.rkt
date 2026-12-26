#lang racket/base

;; The patterns of MATCHES: which are accepted, and the errors that have no
;; row in CLAUDE.md. Whether a pattern matches the right strings is tested
;; once patterns are translated (stages 2 and 3).

(require rackunit (only-in (lib "covenant/regex.rhm") parse_regex))

(for ([p '("" "abc" "a|b|" "(ab|c)?" "[a-z_-]+" "[^0-9]{2,}" "a{2}" "a{2,5}" "\\d+\\.\\w\\s"
           "[\\d,]+" "a\\$" "\\^" "é*" "[.*+?]" "\\t\\n\\r" "\\D\\W\\S")])
  (check-false (string? (parse_regex p)) p))

(for ([c '(("(a" "`(` is never closed")
           ("[a" "`[` is never closed")
           ("[a-" "`[` is never closed")
           ("[]" "`[]` has no characters")
           ("[^]" "`[^]` has no characters")
           ("[z-a]" "`z-a` has its limits reversed")
           ("[\\d-z]" "`\\d-z` is not a range of characters")
           ("[\\D]" "`\\D` is not supported inside `[]`")
           ("a{" "`{` is never closed")
           ("a{x}" "malformed repetition `{x}`")
           ("a{,3}" "malformed repetition `{,3}`")
           ("a}" "unmatched `}`")
           ("a]" "unmatched `]`")
           ("a**" "`**` is not supported")
           ("a{2}{3}" "`{2}{` is not supported")
           ("a\\" "nothing after `\\`")
           ("\\bcat" "`\\b` is not supported")
           ("[\b]" "`\\b` is a backspace character; word boundaries are not supported")
           ("(^a)" "`^` is not supported"))])
  (check-equal? (parse_regex (car c)) (cadr c) (car c)))
