#lang racket/base

;; Money and dates.
;;
;; Money is exact integer cents. Dates are day numbers (days since
;; 1970-01-01), so ranges and periods are integer comparisons.
;;
;; Parsers return the value, or a string saying what is wrong with the
;; text (the caller adds where it came from).
;;
;;   (parse_money "- $1,234.50")  ->  -123450
;;   (number_to_cents 40.1)       ->  4010     (a Shrubbery number literal)
;;   (format_cents -4010)         ->  "-40.10"
;;   (parse_date "11/04/2026" "MM/DD/YYYY")  ->  day number
;;   (day_to_iso day)             ->  "2026-11-04"
;;   date_patterns                ->  the supported patterns

(require racket/string racket/list racket/treelist)

(provide parse_money number_to_cents format_cents
         parse_date day_to_iso date_patterns)

(define (msg fmt . args) (string->immutable-string (apply format fmt args)))

;; ---------------------------------------------------------------- money

;; Optional sign, optional "$" (spaces allowed between them, as in
;; Venmo's "- $100.00"), digits with optional thousands separators,
;; optional decimals.
(define money-rx
  #px"^([+-]?)\\s*\\$?\\s*([0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\\.([0-9]*))?$")

(define (parse_money text)
  (define s (string-trim text))
  (define m (regexp-match money-rx s))
  (cond
    [(string=? s "") (msg "missing amount")]
    [(not m) (msg "not an amount: `~a`" s)]
    [else
     (define sign (if (equal? (cadr m) "-") -1 1))
     (define whole (string->number (string-replace (caddr m) "," "")))
     (define frac (or (cadddr m) ""))
     (cond
       [(> (string-length frac) 2)
        (msg "`~a` has more than two decimal places" s)]
       [else
        (define cents (if (string=? frac "")
                          0
                          (* (string->number frac) (if (= (string-length frac) 1) 10 1))))
        (* sign (+ (* 100 whole) cents))])]))

;; A number literal from a Tally program. Shrubbery reads 40.10 as the
;; flonum 40.1; its shortest printed form gives back the digits written
;; (for any amount of money), so more than two decimals can be detected.
(define (number_to_cents n)
  (cond
    [(exact-integer? n) (* 100 n)]
    [(flonum? n)
     (define s (number->string n))
     (define m (regexp-match #px"^(-?)([0-9]+)\\.([0-9]+)$" s))
     (cond
       [(not m) (msg "write amounts as plain decimals such as 40.00")]
       [(> (string-length (cadddr m)) 2)
        (msg "`~a` has more than two decimal places" s)]
       [else (parse_money s)])]
    [else (msg "write amounts as plain decimals such as 40.00")]))

(define (format_cents c)
  (define a (abs c))
  (string->immutable-string
   (format "~a~a.~a" (if (< c 0) "-" "") (quotient a 100)
           (let ([r (remainder a 100)]) (if (< r 10) (format "0~a" r) r)))))

;; ---------------------------------------------------------------- dates

;; Days since 1970-01-01 of a proleptic Gregorian date (H. Hinnant's
;; days_from_civil).
(define (days-from-civil y m d)
  (define y* (if (<= m 2) (- y 1) y))
  (define era (floor (/ y* 400)))
  (define yoe (- y* (* era 400)))
  (define mp (modulo (+ m 9) 12))
  (define doy (+ (quotient (+ (* 153 mp) 2) 5) (- d 1)))
  (define doe (+ (* yoe 365) (quotient yoe 4) (- (quotient yoe 100)) doy))
  (+ (* era 146097) doe -719468))

(define (civil-from-days z0)
  (define z (+ z0 719468))
  (define era (floor (/ z 146097)))
  (define doe (- z (* era 146097)))
  (define yoe (quotient (- doe (quotient doe 1460) (- (quotient doe 36524)) (quotient doe 146096)) 365))
  (define y (+ yoe (* era 400)))
  (define doy (- doe (- (+ (* 365 yoe) (quotient yoe 4)) (quotient yoe 100))))
  (define mp (quotient (+ (* 5 doy) 2) 153))
  (define d (+ (- doy (quotient (+ (* 153 mp) 2) 5)) 1))
  (define m (if (< mp 10) (+ mp 3) (- mp 9)))
  (values (if (<= m 2) (+ y 1) y) m d))

(define (leap? y) (and (zero? (modulo y 4)) (or (not (zero? (modulo y 100))) (zero? (modulo y 400)))))

(define (days-in-month y m)
  (case m
    [(1 3 5 7 8 10 12) 31]
    [(4 6 9 11) 30]
    [else (if (leap? y) 29 28)]))

;; pattern -> (regexp, which groups are year/month/day, two-digit year?)
(define patterns
  (list (list "MM/DD/YYYY" #px"^([0-9]{1,2})/([0-9]{1,2})/([0-9]{4})$" '(3 1 2) #f)
        (list "MM/DD/YY" #px"^([0-9]{1,2})/([0-9]{1,2})/([0-9]{2})$" '(3 1 2) #t)
        (list "YYYY-MM-DD" #px"^([0-9]{4})-([0-9]{2})-([0-9]{2})$" '(1 2 3) #f)
        ;; ISO date and time; the time is ignored (Venmo's Datetime).
        (list "YYYY-MM-DDThh:mm:ss"
              #px"^([0-9]{4})-([0-9]{2})-([0-9]{2})T[0-9]{2}:[0-9]{2}:[0-9]{2}$" '(1 2 3) #f)))

(define date_patterns (list->treelist (map (lambda (p) (string->immutable-string (car p))) patterns)))

(define (parse_date text pattern)
  (define s (string-trim text))
  (define p (assoc pattern patterns))
  (cond
    [(not p) (msg "unsupported date pattern `~a`" pattern)]
    [(regexp-match (cadr p) s)
     => (lambda (m)
          (define (field k) (string->number (list-ref m (list-ref (caddr p) k))))
          (define y (if (cadddr p) (+ 2000 (field 0)) (field 0)))
          (define mo (field 1))
          (define d (field 2))
          (if (and (<= 1 mo 12) (<= 1 d (days-in-month y mo)))
              (days-from-civil y mo d)
              (msg "`~a` is not a valid date" s)))]
    [(string=? s "") (msg "missing date")]
    [else (msg "`~a` is not a date in the form ~a" s pattern)]))

(define (day_to_iso day)
  (define-values (y m d) (civil-from-days day))
  (define (two n) (if (< n 10) (format "0~a" n) (format "~a" n)))
  (string->immutable-string (format "~a-~a-~a" y (two m) (two d))))
