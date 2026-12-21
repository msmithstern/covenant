#lang racket/base

;; Racket-side language stub for `#lang pricing/check`, the language of
;; files that test or verify a `#lang pricing` rule set.
;;
;; The language is Rhombus with the names in check.rhm imported. The
;; reader appends a call to `#%finish_checks` (from check.rhm) to the
;; body. That call reports the file's `check`s, and exits with a non-zero
;; status if any failed.

(require rhombus/main)
(provide (all-from-out rhombus/main))

(module reader syntax/module-reader
  #:language '(lib "pricing/check.rhm")
  #:info (lambda (key default make-default)
           (define get-info-proc (dynamic-require '(submod rhombus reader) 'get-info-proc))
           (get-info-proc key default make-default))
  #:read (lambda (in) (list (syntax->datum (finish (parse-all in)))))
  #:read-syntax (lambda (src in) (list (finish (parse-all in #:source src))))
  #:whole-body-readers? #t
  (require shrubbery/parse)

  ;; stx is the parsed `(multi (group ...) ...)`. Appends the group for
  ;; the call `#%finish_checks()`.
  (define (finish stx)
    (define parts (syntax->list stx))
    (cond
      [parts
       (datum->syntax stx
                      (append parts
                              (list (datum->syntax #f '(group #%finish_checks (parens)))))
                      stx stx)]
      [else stx])))
