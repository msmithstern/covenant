#lang racket/base

;; Covenant's JSON reader (RFC 8259). Racket's own `json` library reads
;; 12.34 as a float and keeps no positions, so payloads are read here.
;;
;;   (json_read_file path source)    -> tree
;;   (json_read_string text source)  -> tree
;;   (json_to_datum tree)            -> the notation of the test files:
;;                                      (object ("key" V) ...), (list V ...),
;;                                      (string S), (number N), (bool B), null
;;
;; `source` is the name shown in errors. Bad input raises a `data_error`,
;; "source:line:col: message".
;;
;; Every node records the line and column where it starts, counting from 1.
;; Columns count characters: a tab is one column. LF, CRLF and a lone CR
;; each end a line.
;;
;; Where errors point:
;;   - a missing `,` or `:`          just after the previous token
;;   - an unclosed bracket or string  where it opens (the innermost one)
;;   - anything else                  at the offending character or token
;;
;; Stricter than RFC 8259 requires: duplicate keys, exponents beyond
;; +-exponent-limit and unpaired surrogate escapes are errors.

(require racket/list racket/file "errors.rkt")

(provide json_read_file json_read_string json_to_datum
         (struct-out json-node) (struct-out json-object) (struct-out json-member)
         (struct-out json-list) (struct-out json-string) (struct-out json-number)
         (struct-out json-bool) (struct-out json-null))

(struct json-node (line col) #:transparent)
(struct json-object json-node (members) #:transparent) ; json-members, in file order
(struct json-list json-node (items) #:transparent)
;; value: the decoded text, the only part with meaning; text: the string as
;; written, with its quotes and escapes, for error messages
(struct json-string json-node (value text) #:transparent)
;; value: exact rational, the only part with meaning (12.340 is 12.34, and
;; 5.0 is 5); text: the number as written, for error messages
(struct json-number json-node (value text) #:transparent)
(struct json-bool json-node (value) #:transparent)
(struct json-null json-node () #:transparent)

;; One `"key": value` of an object; line and col are the key's, and text is
;; the key as written, with its quotes.
(struct json-member (line col key text value) #:transparent)

;; Exact numbers are stored in full, so 1e1000000000 would need a billion
;; digits. Digits written out in the payload are not limited.
(define exponent-limit 1000)

(define (json_to_datum t)
  (cond
    [(json-object? t)
     (cons 'object (for/list ([m (in-list (json-object-members t))])
                     (list (json-member-key m) (json_to_datum (json-member-value m)))))]
    [(json-list? t) (cons 'list (map json_to_datum (json-list-items t)))]
    [(json-string? t) (list 'string (json-string-value t))]
    [(json-number? t) (list 'number (json-number-value t))]
    [(json-bool? t) (list 'bool (json-bool-value t))]
    [else 'null]))

;; ----- decoding -----

(define (json_read_file path source)
  (json_read_string (decode (file->bytes path) source) source))

(define (decode bytes source)
  (define text (bytes->string/utf-8 bytes #\uFFFD))
  ;; Invalid bytes decode to U+FFFD, which may also really be in the file:
  ;; it is real only if the bytes there are its encoding.
  (let loop ([i 0] [at 0])
    (when (< i (string-length text))
      (define c (string-ref text i))
      (when (and (char=? c #\uFFFD)
                 (not (and (<= (+ at 3) (bytes-length bytes))
                           (equal? (subbytes bytes at (+ at 3)) #"\357\277\275"))))
        (define-values (line col) (position-of (strip-bom text) (- i (bom-length text))))
        (data_error source line col "invalid UTF-8"))
      (loop (add1 i) (+ at (char-utf-8-length c)))))
  text)

;; A leading byte-order mark is ignored and takes no column.
(define (bom-length text)
  (if (and (positive? (string-length text)) (char=? (string-ref text 0) #\uFEFF)) 1 0))
(define (strip-bom text) (substring text (bom-length text)))

;; The line and column after moving past the character at index i.
(define (step text i line col)
  (define c (string-ref text i))
  (cond
    [(or (char=? c #\newline)
         (and (char=? c #\return)
              (not (and (< (add1 i) (string-length text))
                        (char=? (string-ref text (add1 i)) #\newline)))))
     (values (add1 line) 1)]
    [else (values line (add1 col))]))

(define (position-of text index)
  (for/fold ([line 1] [col 1]) ([i (in-range index)])
    (step text i line col)))

;; ----- parsing -----

(define (json_read_string given-text source)
  (define text (strip-bom given-text))
  (define end (string-length text))
  (define pos 0)
  (define line 1)
  (define col 1)

  (define (fail l c fmt . args) (data_error source l c (apply format fmt args)))
  (define (fail-here fmt . args) (apply fail line col fmt args))

  (define (peek) (if (< pos end) (string-ref text pos) eof))
  (define (at? c) (eqv? (peek) c))
  (define (advance!)
    (define-values (l c) (step text pos line col))
    (set! pos (add1 pos))
    (set! line l)
    (set! col c))
  (define (skip-space!)
    (when (memv (peek) '(#\space #\tab #\newline #\return))
      (advance!)
      (skip-space!)))
  ;; Reads the longest run of characters satisfying `ok?`.
  (define (take-while! ok?)
    (define start pos)
    (let loop ()
      (when (and (< pos end) (ok? (peek)))
        (advance!)
        (loop)))
    (string->immutable-string (substring text start pos)))

  ;; The payload's text from index `start` up to here.
  (define (written-from start)
    (string->immutable-string (substring text start pos)))

  (define (read-value)
    (define c (peek))
    (cond
      [(eof-object? c) (fail-here "expected a value")]
      [(char=? c #\{) (read-object)]
      [(char=? c #\[) (read-list)]
      [(char=? c #\")
       (define-values (l k) (values line col))
       (define start pos)
       (define value (read-string-text))
       (json-string l k value (written-from start))]
      [(memv c (string->list "0123456789-+.")) (read-number)]
      [(char-alphabetic? c)
       (define-values (l k) (values line col))
       (define word (take-while! word-char?))
       (cond
         [(string=? word "true") (json-bool l k #t)]
         [(string=? word "false") (json-bool l k #f)]
         [(string=? word "null") (json-null l k)]
         [else (fail l k "unexpected '~a'" word)])]
      [else (fail-here "expected a value")]))

  ;; Reads `open item, item, ... close`. (read-item so-far) reads one item;
  ;; so-far is the items already read, latest first.
  (define (read-items open close read-item)
    (define-values (open-line open-col) (values line col))
    (define (check-closed)
      (when (eof-object? (peek))
        (fail open-line open-col "'~a' is never closed" open)))
    (advance!)
    (skip-space!)
    (check-closed)
    (cond
      [(at? close) (advance!) '()]
      [else
       (let loop ([items '()])
         (define more (cons (read-item items check-closed) items))
         (define-values (after-line after-col) (values line col))
         (skip-space!)
         (check-closed)
         (cond
           [(at? close) (advance!) (reverse more)]
           [(at? #\,)
            (define-values (comma-line comma-col) (values line col))
            (advance!)
            (skip-space!)
            (check-closed)
            (when (at? close)
              (fail comma-line comma-col "trailing comma before '~a'" close))
            (loop more)]
           [else (fail after-line after-col "expected ',' or '~a'" close)]))]))

  (define (read-list)
    (define-values (l k) (values line col))
    (json-list l k (read-items #\[ #\] (lambda (_items _check-closed) (read-value)))))

  (define (read-object)
    (define-values (l k) (values line col))
    (define seen (make-hash)) ; key -> (cons line col)
    (define (read-member _items check-closed)
      (unless (at? #\") (fail-here "expected a key in double quotes"))
      (define-values (key-line key-col) (values line col))
      (define start pos)
      (define key (read-string-text))
      (define key-text (written-from start))
      (define first-use (hash-ref seen key #f))
      (when first-use
        (fail key-line key-col "duplicate key ~s (first at ~a:~a)"
              key (car first-use) (cdr first-use)))
      (hash-set! seen key (cons key-line key-col))
      (define-values (after-line after-col) (values line col))
      (skip-space!)
      (check-closed)
      (unless (at? #\:) (fail after-line after-col "expected ':'"))
      (advance!)
      (skip-space!)
      (check-closed)
      (json-member key-line key-col key key-text (read-value)))
    (json-object l k (read-items #\{ #\} read-member)))

  (define (read-number)
    (define-values (l k) (values line col))
    ;; Take the whole word, so that 1.2.3 or 12abc is reported in full.
    (define written (take-while! (lambda (c) (or (word-char? c) (memv c '(#\+ #\- #\.))))))
    (define m (regexp-match #px"^(-?)(0|[1-9][0-9]*)(?:\\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?$"
                            written))
    (unless m (fail l k "malformed number '~a'" written))
    (define fraction (or (fourth m) ""))
    (define exponent (if (fifth m) (string->number (fifth m)) 0))
    (when (> (abs exponent) exponent-limit)
      (fail l k "exponent too large (limit ~a)" exponent-limit))
    (define digits (string->number (string-append (third m) fraction)))
    (define value (* digits (expt 10 (- exponent (string-length fraction)))))
    (json-number l k (if (string=? (second m) "-") (- value) value) written))

  ;; Reads a string, at its opening quote; returns the decoded text.
  (define (read-string-text)
    (define-values (open-line open-col) (values line col))
    (define out (open-output-string))
    (advance!)
    (let loop ()
      (define c (peek))
      (cond
        [(or (eof-object? c) (memv c '(#\newline #\return)))
         (fail open-line open-col "string is never closed")]
        [(char=? c #\") (advance!)]
        [(char=? c #\\) (write-char (read-escape open-line open-col) out) (loop)]
        [(char<? c #\space) (fail-here "unescaped control character in string")]
        [else (write-char c out) (advance!) (loop)]))
    (string->immutable-string (get-output-string out)))

  ;; Reads an escape, at its backslash; returns the character it stands for.
  (define (read-escape open-line open-col)
    (define-values (l k) (values line col))
    (advance!)
    (define c (peek))
    (when (or (eof-object? c) (memv c '(#\newline #\return)))
      (fail open-line open-col "string is never closed"))
    (define simple (assv c '((#\" . #\") (#\\ . #\\) (#\/ . #\/) (#\b . #\backspace)
                             (#\f . #\page) (#\n . #\newline) (#\r . #\return)
                             (#\t . #\tab))))
    (cond
      [simple (advance!) (cdr simple)]
      [(char=? c #\u)
       (define high (read-hex4 l k))
       (cond
         [(<= #xD800 high #xDBFF)
          ;; A character beyond U+FFFF is written as two escapes.
          (define-values (low-line low-col) (values line col))
          (define low
            (and (at? #\\) (< (add1 pos) end) (char=? (string-ref text (add1 pos)) #\u)
                 (begin (advance!) (read-hex4 low-line low-col))))
          (unless (and low (<= #xDC00 low #xDFFF)) (fail-surrogate l k high))
          (integer->char (+ #x10000 (* (- high #xD800) #x400) (- low #xDC00)))]
         [(<= #xDC00 high #xDFFF) (fail-surrogate l k high)]
         [else (integer->char high)])]
      [else (fail l k "invalid escape '\\~a'" c)]))

  (define (fail-surrogate l k code)
    (fail l k "unpaired surrogate \\u~a" (number->string code 16)))

  ;; Reads `uXXXX`; l and k are the position of its backslash.
  (define (read-hex4 l k)
    (advance!)
    (define hex (and (<= (+ pos 4) end) (substring text pos (+ pos 4))))
    (unless (and hex (regexp-match? #px"^[0-9a-fA-F]{4}$" hex))
      (fail l k "\\u needs four hex digits"))
    (for ([_ (in-range 4)]) (advance!))
    (string->number hex 16))

  (skip-space!)
  ;; Blank input is reported at its start, not after the blank lines.
  (when (eof-object? (peek)) (fail 1 1 "expected a value"))
  (define tree (read-value))
  (skip-space!)
  (unless (eof-object? (peek)) (fail-here "unexpected text after the value"))
  tree)

(define (word-char? c)
  (or (char-alphabetic? c) (char-numeric? c) (char=? c #\_)))
