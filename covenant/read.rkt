#lang racket/base

;; Reads a Covenant file as Shrubbery notation.
;;
;;   (read_program in source)   -> the file's groups as one syntax object,
;;                                 or #f for an empty file. `in` is just
;;                                 after `#lang covenant`.
;;   (read_file path source)    -> the same, for a whole file
;;   (layout_message field optional? type nullable?)
;;                              -> the "must be on its own line" message
;;
;; `source` is what errors show as the file. Shrubbery's errors become
;; Covenant errors: the same wording in Covenant's format, except for three
;; mistakes that get a better message (see `explain`).

(require racket/port racket/string shrubbery/lex shrubbery/parse "errors.rkt")

(provide read_program read_file layout_message)

(define (read_file path source)
  ;; The * version also closes the file when an error is raised.
  (call-with-input-file* path
    (lambda (in)
      (port-count-lines! in)
      (define first-line (read-line in 'any))
      (unless (equal? first-line "#lang covenant")
        (static_error_at source 1 1 "expected `#lang covenant`"))
      (read_program in source))))

(define (read_program in source)
  ;; The text is needed to explain errors, so read it all, then parse a
  ;; copy whose positions continue from where `in` was.
  (define-values (line col pos) (port-next-location in))
  (define text (port->string in))
  (define (copy-of-text)
    (define copy (open-input-string text))
    (port-count-lines! copy)
    (when line (set-port-next-location! copy line col pos))
    copy)
  (reject-semicolons (copy-of-text) source)
  (define stx
    (with-handlers ([(lambda (e) (and (exn:fail:read? e) (pair? (locations e))))
                     (lambda (e)
                       (define loc (car (locations e)))
                       (explain source text
                                (- (srcloc-position loc) (or pos 1))
                                (srcloc-line loc)
                                (add1 (srcloc-column loc))
                                (without-location (exn-message e) loc)))])
      (parse-all (copy-of-text) #:source source)))
  (if (eof-object? stx) #f stx))

;; Shrubbery allows `;` between groups, but Covenant puts one thing on each
;; line. This looks at Shrubbery's own tokens, so a `;` in a string or a
;; comment is fine. It must happen before parsing, because Shrubbery's parser
;; fails with an internal error when a file ends in `;`.
(define (reject-semicolons in source)
  ;; At text that is not a token, stop looking: the parser reports it.
  (define tokens (lex-all in (lambda (token message) '()) #:source source #:consume-eof? #t))
  (for ([t (in-list tokens)]
        #:when (eq? (token-name t) 'semicolon-operator))
    (define loc (token-srcloc t))
    (static_error_at source (srcloc-line loc) (add1 (srcloc-column loc)) "unexpected `;`")))

(define (locations e) ((exn:srclocs-accessor e) e))

;; Shrubbery's message starts with the location, which Covenant writes itself.
(define (without-location message loc)
  (define prefix (string-append (srcloc->string loc) ": "))
  (if (string-prefix? message prefix)
      (substring message (string-length prefix))
      message))

;; Raises the Covenant error for a Shrubbery error at text[at].
(define (explain source text at line col message)
  (define (fail c m) (static_error_at source line c m))
  (define before (last-line (substring text 0 at)))
  (define after (substring text at))
  (cond
    ;; `items: list:` with the fields on the next lines
    [(and (string-prefix? message "empty block not allowed")
          (regexp-match #px"^(\\s*(optional\\s+)?([^\\s:]+)\\s*:\\s*)(list|object)\\s*([?]?)\\s*$"
                        before))
     => (lambda (m)
          (define type-col (- col (- (string-length before) (string-length (cadr m)))))
          (fail type-col
                (layout_message (cadddr m) (and (caddr m) #t) (list-ref m 4)
                                (string=? (list-ref m 5) "?"))))]
    ;; a rule, or a value in a migration, continued on the next line without `\`
    [(and (string-prefix? message "wrong indentation")
          (regexp-match #px"^(AND|OR|THEN|ELSE)\\b" after))
     => (lambda (m)
          (define what (if (in-migration? (substring text 0 at)) "value" "rule"))
          (fail col (string-append "unexpected `" (cadr m) "`; to continue a " what ", "
                                   "end the previous line with `\\`")))]
    ;; "\d": a backslash that should be doubled
    [(and (string=? message "read error") (unknown-escape after))
     => (lambda (escape)
          (fail col (string-append "unknown escape `" escape "` in a string; write `\\"
                                   escape "`")))]
    [else (fail col message)]))

;; Whether the text ends inside a `migrate` declaration: whether that is the
;; last line that is not indented.
(define (in-migration? text)
  (define starts (regexp-match* #px"(?m:^[^\\s/].*$)" text))
  (and (pair? starts) (regexp-match? #px"^migrate\\b" (car (reverse starts)))))

(define (last-line text)
  (cadr (regexp-match #rx"([^\r\n]*)$" text)))

;; `text` starts at a string literal: its first escape that Shrubbery does
;; not know, such as "\\d", or #f.
(define (unknown-escape text)
  (and (string-prefix? text "\"")
       (let loop ([i 1])
         (cond
           [(>= (add1 i) (string-length text)) #f]
           [(memv (string-ref text i) '(#\" #\newline)) #f]
           [(char=? (string-ref text i) #\\)
            (if (regexp-match? #px"^\\\\([abtnvfre\"'\\\\0-7\n]|x[0-9a-fA-F]|[uU][0-9a-fA-F])"
                               text i)
                (loop (+ i 2))
                (substring text i (+ i 2)))]
           [else (loop (add1 i))]))))

(define (layout_message field optional? type nullable?)
  (define head (string-append type (if nullable? "?" "") ":"))
  (string->immutable-string
   (string-append "`" head "` must be on its own line, with its fields indented below it:\n"
                  "  " (if optional? "optional " "") field ":\n"
                  "    " head "\n"
                  "      ...")))
