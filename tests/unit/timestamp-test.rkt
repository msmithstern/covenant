#lang racket/base

;; Tests for covenant/timestamp.rhm: which instant a timestamp stands for.
;; Racket's own calendar (`find-seconds`) is the check for the days.

(require rackunit racket/date (only-in (lib "covenant/timestamp.rhm") read_timestamp timestamp_text))

(define (read text [assumed #f]) (read_timestamp (string->immutable-string text) assumed))

(check-equal? (read "1970-01-01T00:00:00Z") 0)
(check-equal? (read "1969-12-31T23:59:59Z") -1)
(check-equal? (read "1970-01-01T00:00:00.25Z") 1/4 "fractions are exact")
(check-equal? (read "1970-01-01T00:00:00-05:30") 19800 "a zone behind UTC is later")
(check-equal? (read "1970-01-01T00:00:00+05:30") -19800)
(check-equal? (read "1970-01-01T00:00:00-00:00") 0)
(check-equal? (read "1970-01-01T00:00:00" "-05:00") 18000 "the assumed zone")
(check-equal? (read "1970-01-01T00:00:00Z" "-05:00") 0 "a written zone wins")
(check-equal? (read "1970-01-01T00:00:00") "no zone")
(check-equal? (- (read "0001-01-01T00:00:00Z") (read "0000-01-01T00:00:00Z")) (* 366 86400)
              "year 0 is a leap year")

;; Leap years: every 4 years, but not every 100, but every 400.
(for ([year '("2024" "2000" "0400")])
  (check-true (number? (read (string-append year "-02-29T00:00:00Z"))) year))
(for ([year '("2023" "1900" "2100")])
  (check-equal? (read (string-append year "-02-29T00:00:00Z")) "invalid" year))

(for ([text '("" "2026" "x026-01-01T00:00:00Z" "2026-00-01T00:00:00Z" "2026-01-00T00:00:00Z"
              "2026-04-31T00:00:00Z" "2026-01-01T00:60:00Z" "2026-01-01 00:00:00Z"
              "2026-01-01T00:00:00 Z" "2026-01-01T00:00:00Z " "2026-01-01T00:00:00Z\n"
              "2026-01-01T00:00:00+0500" "2026-01-01T00:00:00+05" "2026-01-01T00:00:00+05:60"
              "2026-01-01T00:00:00.5" "２026-01-01T00:00:00Z" "+026-01-01T00:00:00Z")])
  (check-equal? (read text) (if (equal? text "2026-01-01T00:00:00.5") "no zone" "invalid") text))

;; One day in every month from 1600 to 2400.
(define (two n) (if (< n 10) (format "0~a" n) n))
(for* ([year (in-range 1600 2400 7)] [month (in-range 1 13)])
  (define day (add1 (modulo (* year month) 28)))
  (check-equal? (read (format "~a-~a-~aT13:07:09Z" year (two month) (two day)))
                (find-seconds 9 7 13 day month year #f)))

;; Writing an instant and reading it back.
(for ([text '("1970-01-01T00:00:00Z" "1969-12-31T23:59:59.5Z" "0000-01-01T00:00:00Z"
              "9999-12-31T23:59:59.125Z" "2024-02-29T12:03:04Z" "2023-12-31T00:00:00Z")])
  (check-equal? (timestamp_text (read text)) text))
(for ([instant (in-range -62167219200 253402300800 1234567890)])
  (check-equal? (read (timestamp_text instant)) instant))
