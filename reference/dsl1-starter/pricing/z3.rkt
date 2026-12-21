#lang racket/base

;; The verifier's interface to Z3.
;;
;;   (pricing_z3_run smt vars seconds) -> string
;;
;; `smt` is SMT-LIB declarations and assertions with no (check-sat);
;; `vars` is the space-separated names whose values are wanted from a
;; model; `seconds` is the limit for this one query. The answer is one of
;;
;;   "unsat"
;;   "sat\nNAME VALUE\nNAME VALUE..."   VALUE is an exact rational ("7",
;;                                      "-3", "599/100"), "true", "false",
;;                                      or "?" if Z3 printed something that
;;                                      is not a rational number
;;   "unknown REASON"                   Z3 gave up
;;   "timeout"                          Z3 ran out of time
;;   "error TEXT"                       Z3 rejected the input, which is a
;;                                      bug in the caller's encoding
;;
;; Any other output from Z3 is reported as "error ...". A missing z3
;; raises an exception.
;;
;; The query goes to Z3 on standard input, so concurrent runs share no
;; files. The result is one immutable string because a Racket list is not
;; a Rhombus List.
;;
;; Z3 is found on PATH; the PRICING_Z3 environment variable, if set,
;; names the executable to use instead.

(require racket/port racket/string racket/list)
(provide pricing_z3_run pricing_z3_path)

(define (pricing_z3_path)
  (define override (getenv "PRICING_Z3"))
  (define p
    (cond
      [(and override (not (string=? override "")))
       (and (file-exists? override) (string->path override))]
      [else (or (find-executable-path "z3") (find-executable-path "z3.exe"))]))
  (unless p
    (raise
     (exn:fail
      (string-append
       "verifier: z3 was not found"
       (if (and override (not (string=? override "")))
           (format " at PRICING_Z3=~a" override)
           " on PATH")
       ". The analyses need it.\n"
       "  macOS: brew install z3\n"
       "  Debian/Ubuntu: apt install z3\n"
       "  Windows: winget install Microsoft.Z3, or download a release from\n"
       "           https://github.com/Z3Prover/z3/releases and put z3.exe on PATH")
      (current-continuation-marks))))
  (path->string p))

;; Read every datum Z3 printed. Decimals are read as exact numbers, so
;; "20.0" is 20 and "0.5" is 1/2.
(define (read-all text)
  (define in (open-input-string text))
  (parameterize ([read-decimal-as-inexact #f])
    (let loop ([acc '()])
      (define d (with-handlers ([exn:fail? (lambda (_) 'unreadable)]) (read in)))
      (cond
        [(eof-object? d) (reverse acc)]
        [(eq? d 'unreadable) (reverse (cons d acc))]
        [else (loop (cons d acc))]))))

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
    [(term->rational t) => number->string]
    [else "?"]))

(define (one-line s)
  (string-trim (regexp-replace* #rx"[\r\n]+" s " ")))

(define (run-process exe input seconds)
  ;; -> (values stdout-text timed-out?)
  (define-values (proc out in err)
    (subprocess #f #f #f exe "-in" "-smt2" (format "-T:~a" seconds)))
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

(define (pricing_z3_run smt vars seconds)
  (define exe (pricing_z3_path))
  (define names (string-split vars))
  (define input
    (string-append
     "(set-option :pp.decimal false)\n"
     smt
     "\n(check-sat)\n"
     (if (null? names) "" (format "(get-value (~a))\n" (string-join names " ")))
     "(get-info :reason-unknown)\n"))
  (define-values (text killed?) (run-process exe input (max 1 seconds)))
  (define data (read-all text))
  (define (z3-error)
    (for/first ([d (in-list data)]
                #:when (and (pair? d) (eq? (car d) 'error)))
      (if (and (pair? (cdr d)) (string? (cadr d))) (cadr d) (format "~s" d))))
  (define (answer s) (string->immutable-string s))
  (cond
    [killed? (answer "timeout")]
    [(null? data) (answer (format "error z3 printed nothing (~a)" exe))]
    [else
     (define status (car data))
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
           ;; The model is the first datum after "sat" that has the shape
           ;; ((name value) ...) and binds a requested name. (With soft
           ;; constraints, some versions of Z3 print other data first.)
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
                              (one-line (or (z3-error) text))))]
             [else
              (answer
               (string-join
                (cons "sat"
                      (for/list ([n (in-list names)])
                        (define b (assq (string->symbol n) model))
                        (string-append n " " (if b (show-value (cadr b)) "?"))))
                "\n"))])])]
       [else
        (answer (string-append "error " (one-line (or (z3-error) text))))])]))
