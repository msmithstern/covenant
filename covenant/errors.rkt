#lang racket/base

;; Raising Covenant errors that point at the program text.
;;
;; Copied from Tally (tally/errors.rkt) with names changed; Tally's
;; warning-export functions (warn_record, recorded_warnings) removed.
;; `data_error` gained a column. Payloads that break a contract are not
;; raised here: validate.rhm returns the list of everything wrong.
;;
;;   (static_error message stx)
;;
;; raises a Covenant error whose message starts with the source location of
;; `stx` ("file:line:col: message"). Racket counts columns from 0; Covenant
;; reports them from 1.
;;
;;   (static_error_at source line col message)
;;
;; does the same for a line and a column counted from 1. At compile time this stops `raco
;; make`. `stx` may be #f, in which case there is no location.
;;
;; Covenant errors (static and run time) are `exn:fail:covenant`, a subtype of
;; exn:fail:user carrying the location as `prop:exn:srclocs`. Racket's
;; default error display prints an exn:fail:user as its message only: no
;; "context...:", "compilation context...:" or "location...:" lines (an
;; exn:fail:syntax would print all three). DrRacket still highlights the
;; location: its REPL and its background expansion both read
;; `exn:srclocs`, and show them for an exn:fail:user too (decided
;; 2026-12-07; checked in drracket/private/debug.rkt, rep.rkt and
;; expanding-place.rkt). Covenant's own internal errors (`error`) keep their
;; stack trace: they are bugs.
;;
;; At run time (when a program loads its data):
;;
;;   (run_error message stx)        an error at a place in the program
;;   (data_error file line col message)
;;                                  an error at a place in a data file
;;   (warn where message)           prints "warning: where: message" to stderr
;;   (warn_at source line col message)
;;                                  the same for a line and a column counted
;;                                  from 1, written as in static errors

(provide static_error static_error_at location_of line_of run_error data_error warn warn_at)

(define (location-string stx)
  (and (syntax? stx)
       (syntax-source stx)
       (syntax-line stx)
       (srcloc->string (srcloc (syntax-source stx) (syntax-line stx) (add1 (syntax-column stx))
                               (syntax-position stx) (syntax-span stx)))))

;; "file:line:col", or "" when unknown.
(define (location_of stx)
  (string->immutable-string (or (location-string stx) "")))

;; The line number of `stx`, or #f.
(define (line_of stx)
  (and (syntax? stx) (syntax-line stx)))

(struct exn:fail:covenant exn:fail:user (locs)
  #:property prop:exn:srclocs (lambda (e) (exn:fail:covenant-locs e)))

(define (covenant-error message stx)
  (define where (location-string stx))
  (raise (exn:fail:covenant (string->immutable-string
                          (if where (string-append where ": " message) message))
                         (continuation-marks #f)
                         (if where
                             (list (srcloc (syntax-source stx) (syntax-line stx) (syntax-column stx)
                                           (syntax-position stx) (syntax-span stx)))
                             '()))))

(define (static_error message stx) (covenant-error message stx))

(define (static_error_at source line col message)
  (raise (exn:fail:covenant
          (string->immutable-string
           (string-append (srcloc->string (srcloc source line col #f #f)) ": " message))
          (continuation-marks #f)
          ;; For DrRacket's highlighting: Racket's own 0-based column.
          (list (srcloc source line (sub1 col) #f #f)))))

(define (run_error message stx) (covenant-error message stx))

(define (data_error file line col message)
  (raise (exn:fail:user (string->immutable-string (format "~a:~a:~a: ~a" file line col message))
                        (current-continuation-marks))))

(define (warn where message)
  (eprintf "warning: ~a: ~a\n" where message))

(define (warn_at source line col message)
  (warn (srcloc->string (srcloc source line col #f #f)) message))
