#lang racket/base

;; The replay of Z3's payloads, for versions and connections. With a correct
;; encoding it never has anything to report, so here it is given payloads that
;; do not show what was claimed. Each must be an internal error.

(require rackunit racket/file covenant/read covenant/json
         (only-in (lib "covenant/parse.rhm") parse_program)
         (only-in "helpers/fix.rhm" replay_notices))

(define text #<<END
#lang covenant
closed contract Order v1:
  fields:
    n: int
    m: int?
closed contract Invoice v1:
  fields:
    n: int
    m: int
  rules:
    n > 5
connect Order v1 -> Invoice v1
END
  )
(define file (make-temporary-file "covenant-replay-~a.rhm"))
(display-to-file text file #:exists 'truncate)
(define program (parse_program (read_file file "t.rhm")))
(delete-file file)

(define (payload text) (json_read_string text "payload"))
(check-equal? (replay_notices program
                              (payload "{\"n\": 6, \"m\": 1}")
                              (payload "{\"n\": \"x\", \"m\": null}")
                              (payload "{\"n\": 1, \"m\": null}"))
              '())
