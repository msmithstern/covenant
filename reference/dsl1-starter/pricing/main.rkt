#lang racket/base

;; Racket-side language stub for `#lang pricing`. It re-exports
;; rhombus/main, and defines a reader that parses shrubbery notation and
;; uses pricing/main.rhm as the module language.

(require rhombus/main)
(provide (all-from-out rhombus/main))

(module reader syntax/module-reader
  #:language '(lib "pricing/main.rhm")
  #:info (lambda (key default make-default)
           ;; Editor support (lexer, indentation, etc.) comes from
           ;; Rhombus.
           (define get-info-proc (dynamic-require '(submod rhombus reader) 'get-info-proc))
           (get-info-proc key default make-default))
  #:read (lambda (in) (list (syntax->datum (parse-all in))))
  #:read-syntax (lambda (src in) (list (parse-all in #:source src)))
  #:whole-body-readers? #t
  (require shrubbery/parse))
