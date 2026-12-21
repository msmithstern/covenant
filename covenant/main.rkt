#lang racket/base

;; `#lang covenant`.
;;
;; Adapted from Tally (tally/main.rkt). The reader (below) parses the file
;; as Shrubbery notation, as the Pricing Rules starter's `#lang pricing`
;; does. The whole body arrives at `covenant-module-begin` as one
;; `(multi (group ...) ...)` syntax object.
;;
;; STUB: for now the body is accepted and ignored, so `#lang covenant`
;; installs and any file compiles. Tally's version parsed every
;; declaration and ran its static checks here, at compile time (so a
;; failed check makes `raco make` fail), then expanded to a call that ran
;; the program:
;;
;;   (begin
;;     (check_program (parse_program #'body))
;;     #'(#%module-begin (run_program (quote-syntax body) dir)))
;;
;; Covenant will do the same once its parser and checks exist.

(require (for-syntax racket/base))

(provide (rename-out [covenant-module-begin #%module-begin]))

(define-syntax (covenant-module-begin stx)
  (syntax-case stx ()
    [(_ body) #'(#%module-begin)]
    [(_) #'(#%module-begin)]))

(module reader syntax/module-reader
  #:language '(lib "covenant/main.rkt")
  #:info (lambda (key default make-default)
           ;; Editor support (lexer, indentation, etc.) comes from Rhombus.
           (define get-info-proc (dynamic-require '(submod rhombus reader) 'get-info-proc))
           (get-info-proc key default make-default))
  #:read (lambda (in) (read-body in #f))
  #:read-syntax (lambda (src in) (read-body in src))
  #:whole-body-readers? #t
  (require shrubbery/parse)
  ;; An empty file parses to eof; the module then has no body.
  (define (read-body in src)
    (define stx (if src (parse-all in #:source src) (parse-all in)))
    (cond
      [(eof-object? stx) '()]
      [src (list stx)]
      [else (list (syntax->datum stx))])))
