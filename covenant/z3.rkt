#lang racket/base

;; Covenant's interface to Z3.
;;
;; Copied from Tally (github.com/msmithstern/tally, tally/z3.rkt), with
;; names changed from tally_ to covenant_ and TALLY_Z3 to COVENANT_Z3.
;; Tally's version was adapted from the CSCI 1730 Pricing Rules starter
;; kit (reference/dsl1-starter/pricing/z3.rkt): same protocol (the query
;; goes to Z3 on standard input, -T limit plus a hard kill, one string as
;; the answer). Changes Tally made to the starter's version:
;;   - string values in models (Tally encoded merchant/memo/id as Z3
;;     Strings), and an SMT-LIB reader that understands SMT-LIB string
;;     escapes ("" for a quote, \u{...}), which Racket's `read` does not;
;;   - `covenant_smt_string`, to write a Racket string as an SMT-LIB literal;
;;   - (Covenant only) a string holding half of a surrogate pair, which Z3
;;     allows and Racket does not, is "?" instead of a crash;
;;   - Z3 lookup falls back to fixed install paths, and a sandbox that
;;     forbids subprocesses gives "no-subprocess" (both as in Liquid
;;     Shplait's verifier).
;;
;;   (covenant_z3_run smt vars seconds) -> string
;;
;; `smt` is SMT-LIB declarations and assertions with no (check-sat);
;; `vars` is the space-separated names whose values are wanted from a
;; model; `seconds` is the limit for this one query. The answer is one of
;;
;;   "unsat"
;;   "sat"                              when `vars` is empty
;;   "sat\nNAME VALUE\nNAME VALUE..."   VALUE is an exact rational ("7",
;;                                      "-3", "599/100"), "true", "false",
;;                                      a string in Racket `write` form
;;                                      ("\"TRADER JOE'S\""), or "?" for one
;;                                      that is none of these: an irrational
;;                                      number, or a string holding half of
;;                                      a surrogate pair
;;   "unknown REASON"                   Z3 gave up
;;   "timeout"                          Z3 ran out of time
;;   "error TEXT"                       Z3 rejected the input (a bug in
;;                                      the caller's encoding)
;;   "no-subprocess"                    the current security guard does not
;;                                      allow running Z3 (DrRacket's
;;                                      background expansion); the caller
;;                                      should skip the check
;;
;; `covenant_z3_value` turns a VALUE back into a Racket value (string,
;; exact rational, boolean, or #f for "?").
;;
;; A missing z3 raises an exception. Z3 is found from the COVENANT_Z3
;; environment variable if set, else on PATH, else at a few fixed paths.

(require racket/port racket/string racket/list)
(provide covenant_z3_run covenant_z3_path covenant_z3_value covenant_smt_string
         read-smt-all)

;; ----- Finding Z3 -----

;; DrRacket started from the Finder or the Dock does not inherit the
;; shell's PATH, so `find-executable-path` can fail even when the command
;; line works; hence the fixed candidates (from Liquid Shplait).
(define z3-candidates
  '("/opt/homebrew/bin/z3" "/usr/local/bin/z3" "/opt/local/bin/z3" "/usr/bin/z3"))

(define (covenant_z3_path)
  (define override (getenv "COVENANT_Z3"))
  (define p
    (cond
      [(and override (not (string=? override "")))
       (and (file-exists? override) (string->path override))]
      [else (or (find-executable-path "z3")
                (find-executable-path "z3.exe")
                (for/first ([c (in-list z3-candidates)] #:when (file-exists? c))
                  (string->path c)))]))
  (unless p
    (raise
     (exn:fail
      (string-append
       "covenant: z3 was not found"
       (if (and override (not (string=? override "")))
           (format " at COVENANT_Z3=~a" override)
           " on PATH")
       ". Covenant's static checks need it.\n"
       "  macOS: brew install z3\n"
       "  Debian/Ubuntu: apt install z3\n"
       "  Windows: winget install Microsoft.Z3")
      (current-continuation-marks))))
  (path->string p))

;; ----- SMT-LIB string literals -----

;; A Racket string as an SMT-LIB string literal. In SMT-LIB 2.6 a quote
;; inside a literal is written "", and Z3 interprets \u{...} escapes, so
;; a backslash and every character outside printable ASCII is written as
;; \u{hex}. (Z3 rejects C-style backslash escapes.)
(define (covenant_smt_string s)
  (define out (open-output-string))
  (write-char #\" out)
  (for ([c (in-string s)])
    (define n (char->integer c))
    (cond
      [(char=? c #\") (write-string "\"\"" out)]
      [(char=? c #\\) (write-string "\\u{5c}" out)]
      [(and (>= n #x20) (<= n #x7e)) (write-char c out)]
      [else (write-string (format "\\u{~x}" n) out)]))
  (write-char #\" out)
  (string->immutable-string (get-output-string out)))

;; ----- Reading Z3's output -----

;; Z3's output is SMT-LIB s-expressions. Racket's `read` misreads
;; SMT-LIB strings ("A""B" is one string), so this reader handles them:
;;   ( ... )        -> list
;;   "..."          -> Racket string, with "" and \u{...}/\uXXXX decoded, or
;;                     the symbol `surrogate` if it holds half of a pair
;;   |...|          -> symbol
;;   number         -> exact number (decimals read as exact)
;;   anything else  -> symbol
;; On malformed input it stops and appends 'unreadable.

(define (decode-smt-string s)
  ;; s is the text between the quotes, with "" already turned into ".
  (define out (open-output-string))
  (define surrogate? #f)
  (define (write-code hex)
    (define n (string->number hex 16))
    (if (<= #xD800 n #xDFFF)
        (set! surrogate? #t)
        (write-char (integer->char n) out)))
  (let loop ([i 0])
    (when (< i (string-length s))
      (define c (string-ref s i))
      (cond
        [(and (char=? c #\\)
              (< (+ i 1) (string-length s))
              (char=? (string-ref s (+ i 1)) #\u))
         (cond
           [(regexp-match #px"^\\\\u\\{([0-9a-fA-F]{1,5})\\}" s i)
            => (lambda (m)
                 (write-code (cadr m))
                 (loop (+ i (string-length (car m)))))]
           [(regexp-match #px"^\\\\u([0-9a-fA-F]{4})" s i)
            => (lambda (m)
                 (write-code (cadr m))
                 (loop (+ i (string-length (car m)))))]
           [else (write-char c out) (loop (+ i 1))])]
        [else (write-char c out) (loop (+ i 1))])))
  (if surrogate? 'surrogate (get-output-string out)))

(define (read-smt-all text)
  (define in (open-input-string text))
  (define (skip-ws)
    (define c (peek-char in))
    (cond
      [(eof-object? c) (void)]
      [(char-whitespace? c) (read-char in) (skip-ws)]
      [(char=? c #\;) (read-line in) (skip-ws)]
      [else (void)]))
  (define (read-string-lit)
    (read-char in) ; opening "
    (define out (open-output-string))
    (let loop ()
      (define c (read-char in))
      (cond
        [(eof-object? c) (raise 'unreadable)]
        [(char=? c #\")
         (cond
           [(and (char? (peek-char in)) (char=? (peek-char in) #\"))
            (read-char in) (write-char #\" out) (loop)]
           [else (void)])]
        [else (write-char c out) (loop)]))
    (decode-smt-string (get-output-string out)))
  (define (read-quoted-symbol)
    (read-char in)
    (define out (open-output-string))
    (let loop ()
      (define c (read-char in))
      (cond
        [(eof-object? c) (raise 'unreadable)]
        [(char=? c #\|) (void)]
        [else (write-char c out) (loop)]))
    (string->symbol (get-output-string out)))
  (define (read-atom)
    (define out (open-output-string))
    (let loop ()
      (define c (peek-char in))
      (unless (or (eof-object? c) (char-whitespace? c)
                  (memv c '(#\( #\) #\" #\;)))
        (write-char (read-char in) out)
        (loop)))
    (define s (get-output-string out))
    (or (and (regexp-match? #px"^[0-9]+(\\.[0-9]+)?$" s)
             (string->number s 10 'number-or-false 'decimal-as-exact))
        (string->symbol s)))
  (define (read-datum)
    (skip-ws)
    (define c (peek-char in))
    (cond
      [(eof-object? c) eof]
      [(char=? c #\()
       (read-char in)
       (let loop ([acc '()])
         (skip-ws)
         (define c2 (peek-char in))
         (cond
           [(eof-object? c2) (raise 'unreadable)]
           [(char=? c2 #\)) (read-char in) (reverse acc)]
           [else (loop (cons (read-datum) acc))]))]
      [(char=? c #\)) (read-char in) (raise 'unreadable)]
      [(char=? c #\") (read-string-lit)]
      [(char=? c #\|) (read-quoted-symbol)]
      [else (read-atom)]))
  (let loop ([acc '()])
    (define d (with-handlers ([(lambda (e) (eq? e 'unreadable)) (lambda (_) 'unreadable)])
                (read-datum)))
    (cond
      [(eof-object? d) (reverse acc)]
      [(eq? d 'unreadable) (reverse (cons d acc))]
      [else (loop (cons d acc))])))

;; An exact rational from Z3's term for one, or #f.
(define (term->rational t)
  (cond
    [(and (number? t) (exact? t) (rational? t)) t]
    [(and (pair? t) (eq? (car t) '-) (= (length t) 2))
     (let ([v (term->rational (cadr t))]) (and v (- v)))]
    [(and (pair? t) (eq? (car t) '/) (= (length t) 3))
     (let ([n (term->rational (cadr t))] [d (term->rational (caddr t))])
       (and n d (not (zero? d)) (/ n d)))]
    [(and (pair? t) (memq (car t) '(to_real to_int)) (= (length t) 2))
     (term->rational (cadr t))]
    [else #f]))

(define (show-value t)
  (cond
    [(eq? t 'true) "true"]
    [(eq? t 'false) "false"]
    [(string? t) (format "~s" t)]
    [(term->rational t) => number->string]
    [else "?"]))

;; The inverse of show-value, for callers.
(define (covenant_z3_value s)
  (cond
    [(string=? s "true") #t]
    [(string=? s "false") #f]
    [(string=? s "?") #f]
    [(and (positive? (string-length s)) (char=? (string-ref s 0) #\"))
     (string->immutable-string (read (open-input-string s)))]
    [else (string->number s)]))

(define (one-line s)
  (string-trim (regexp-replace* #rx"[\r\n]+" s " ")))

;; ----- Running Z3 -----

(struct no-subprocess ())

(define (run-process exe input seconds)
  ;; -> (values stdout-text timed-out?)
  (define-values (proc out in err)
    (with-handlers ([exn:fail?
                     (lambda (e)
                       (if (regexp-match? #rx"forbidden|access denied|not allowed"
                                          (exn-message e))
                           (raise (no-subprocess))
                           (raise e)))])
      (subprocess #f #f #f exe "-in" "-smt2" (format "-T:~a" seconds))))
  (define out-text (make-channel))
  (define reader (thread (lambda () (channel-put out-text (port->string out)))))
  (define err-drain (thread (lambda () (port->string err))))
  (define writer
    (thread (lambda ()
              (with-handlers ([exn:fail? void])
                (write-string input in)
                (close-output-port in)))))
  ;; -T makes Z3 stop itself; the extra 5 s covers a Z3 that does not.
  (define finished? (sync/timeout (+ seconds 5) proc))
  (unless finished? (subprocess-kill proc #t))
  (define text (or (sync/timeout 5 out-text) ""))
  (kill-thread writer)
  (kill-thread err-drain)
  (kill-thread reader)
  (close-input-port out)
  (close-input-port err)
  (with-handlers ([exn:fail? void]) (close-output-port in))
  (values text (not finished?)))

(define (covenant_z3_run smt vars seconds)
  (define exe (covenant_z3_path))
  (define names (string-split vars))
  (define input
    (string-append
     "(set-option :pp.decimal false)\n"
     smt
     "\n(check-sat)\n"
     (if (null? names) "" (format "(get-value (~a))\n" (string-join names " ")))
     "(get-info :reason-unknown)\n"))
  (define (answer s) (string->immutable-string s))
  (define-values (text killed?)
    (with-handlers ([no-subprocess? (lambda (_) (values #f #f))])
      (run-process exe input (max 1 seconds))))
  (cond
    [(not text) (answer "no-subprocess")]
    [killed? (answer "timeout")]
    [else
     (define data (read-smt-all text))
     (define (z3-error)
       (for/first ([d (in-list data)]
                   #:when (and (pair? d) (eq? (car d) 'error)))
         (if (and (pair? (cdr d)) (string? (cadr d))) (cadr d) (format "~s" d))))
     (cond
       [(null? data) (answer (format "error z3 printed nothing (~a)" exe))]
       [else
        (define status (car data))
        ;; An error in the query itself comes before the status, so
        ;; `status` is then the (error ...) datum. Errors after the
        ;; status (get-value after unsat) are expected and ignored.
        (cond
          [(eq? status 'unsat) (answer "unsat")]
          [(eq? status 'timeout) (answer "timeout")]
          [(eq? status 'unknown)
           (define reason
             (for/first ([d (in-list (cdr data))]
                         #:when (and (pair? d) (eq? (car d) ':reason-unknown)))
               (if (and (pair? (cdr d)) (string? (cadr d))) (cadr d) "")))
           (cond
             [(and reason (regexp-match? #rx"timeout|canceled" reason)) (answer "timeout")]
             [else (answer (string-append "unknown " (one-line (or reason "no reason given"))))])]
          [(eq? status 'sat)
           (cond
             [(null? names) (answer "sat")]
             [else
              (define (model? d)
                (and (pair? d) (list? d)
                     (andmap (lambda (b) (and (list? b) (= (length b) 2))) d)
                     (assq (string->symbol (car names)) d)
                     #t))
              (define model
                (for/first ([d (in-list (cdr data))] #:when (model? d)) d))
              (cond
                [(not model)
                 (answer (format "error z3 said sat but printed no model: ~a"
                                 (one-line text)))]
                [else
                 (answer
                  (string-join
                   (cons "sat"
                         (for/list ([n (in-list names)])
                           (define b (assq (string->symbol n) model))
                           (string-append n " " (if b (show-value (cadr b)) "?"))))
                   "\n"))])])]
          [else
           (answer (string-append "error " (one-line (or (z3-error) text))))])])]))
