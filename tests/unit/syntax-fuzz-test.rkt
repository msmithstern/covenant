#lang racket/base

;; Damages valid programs at random and checks that the parser and the type
;; checker either accept the result or reject it with a proper Covenant
;; error ("FILE:LINE:COL: message", at a place inside the file). Anything
;; else, such as an internal Rhombus error, is a bug.
;;
;; The damage: one or two words are deleted, doubled, swapped, replaced by a
;; word from elsewhere in the file, or have punctuation put before them. The
;; punctuation includes Shrubbery notation that Covenant does not use. The seed is fixed, so runs repeat;
;; COVENANT_FUZZ_SEED and COVENANT_FUZZ_COUNT change it.

(require rackunit racket/file racket/list racket/string racket/runtime-path
         covenant/read
         (only-in (lib "covenant/parse.rhm") parse_program)
         (only-in (lib "covenant/types.rhm") check_program)
         (only-in (lib "covenant/core.rhm") core_datum))

(define-runtime-path here ".")
(define (setting name default)
  (or (string->number (or (getenv name) "")) default))
(define seed (setting "COVENANT_FUZZ_SEED" 1730))
(define per-program (setting "COVENANT_FUZZ_COUNT" 100))
;; Its own generator: `make-temporary-file` sometimes uses the shared one,
;; which would make runs differ.
(define generator (make-pseudo-random-generator))
(parameterize ([current-pseudo-random-generator generator]) (random-seed seed))
(define (pick n) (random n generator))

(define header "#lang covenant\n")

(define programs
  (for*/list ([dir '("../programs/stage1/ok" "../spec/programs/stage1/ok")]
              [f (directory-list (build-path here dir) #:build? #t)]
              #:when (regexp-match? #rx"[.]rhm$" (path->string f)))
    (file->string f)))

;; Words, strings, numbers, runs of spaces, and single other characters.
(define (split text)
  (regexp-match* #px"[A-Za-z_][A-Za-z0-9_]*|\"[^\"\n]*\"|[0-9.]+|\\s+|." text))

(define punctuation
  '("@" "@{x}" "{" "}" "(" ")" "[" "]" "[]" "()" "{}" "'" "'x'" "«" "»" "|" "\\" "," ";" ":"
    "::" "?" "#" "#//" "#{x y}" "~" "~x" "." "=" "-" "+" "/" "\"" "é" "1." "0x1F" "#true" "\n"))

(define (damage tokens)
  (define n (length tokens))
  (define i (pick n))
  (define j (pick n))
  (define-values (before after) (split-at tokens i))
  (case (pick 5)
    [(0) (append before (cdr after))]
    [(1) (append before (list (car after)) after)]
    [(2) (list-set (list-set tokens i (list-ref tokens j)) j (list-ref tokens i))]
    [(3) (list-set tokens i (list-ref tokens j))]
    [else (append before (list (list-ref punctuation (pick (length punctuation)))) after)]))

;; -> #f if the program is handled properly, else what went wrong
(define (problem text)
  (define file (make-temporary-file "covenant-fuzz-~a.rhm"))
  (display-to-file text file #:exists 'truncate)
  (define lines (regexp-split #rx"\n" text))
  (define result
    (with-handlers ([exn:fail?
                     (lambda (e)
                       (define m (regexp-match #px"^f[.]rhm:(\\d+):(\\d+): ." (exn-message e)))
                       (define line (and m (string->number (cadr m))))
                       (define col (and m (string->number (caddr m))))
                       (cond
                         [(not (and (exn:fail:user? e) m)) (exn-message e)]
                         [(not (<= 1 line (length lines))) (exn-message e)]
                         [(not (<= 1 col (add1 (string-length (list-ref lines (sub1 line))))))
                          (exn-message e)]
                         [else #f]))])
      (define p (parse_program (read_file file "f.rhm")))
      (core_datum p)
      (check_program p)
      #f))
  (delete-file file)
  result)

(test-case (format "damaged programs never crash the checker (seed ~a)" seed)
  (for* ([text programs] [_ per-program])
    (define body (split (substring text (string-length header))))
    (when (pair? body)
      (define damaged
        (string-append header
                       (string-append* (let ([once (damage body)])
                                         (if (or (null? once) (zero? (pick 2)))
                                             once
                                             (damage once))))))
      (define why (problem damaged))
      (check-false why (format "seed ~a, program:\n~a" seed damaged)))))
