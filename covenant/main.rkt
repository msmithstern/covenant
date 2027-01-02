#lang racket/base

;; `#lang covenant`.
;;
;; Adapted from Tally (tally/main.rkt). The reader (below) parses the file
;; as Shrubbery notation (read.rkt). The whole body arrives at `covenant-module-begin` as one
;; `(multi (group ...) ...)` syntax object.
;;
;; The program is parsed and checked here, at compile time, so a failed check
;; makes `raco make` fail. The checks with Z3 (check.rhm for each contract,
;; versions.rhm between versions, connect.rhm between services) may also print
;; warnings. Running a file does nothing yet: payloads are validated by
;; validate.rhm, and the command for it is stage 6.

(require (for-syntax racket/base
                     (only-in (lib "covenant/parse.rhm") parse_program)
                     (only-in (lib "covenant/imports.rhm") load_imports)
                     (only-in covenant/imports compile_import)
                     (only-in (lib "covenant/types.rhm") check_program)
                     (only-in (lib "covenant/connect.rhm") check_all)))

(provide (rename-out [covenant-module-begin #%module-begin]))

;; The full path of the program being compiled, for its imports. An unsaved
;; program in DrRacket has none; its imports are looked for in the current folder.
(define-for-syntax (file-of stx)
  (define source (syntax-source stx))
  (path->complete-path (if (path? source) source "unsaved")
                       (or (current-load-relative-directory) (current-directory))))

(define-syntax (covenant-module-begin stx)
  (syntax-case stx ()
    [(_ body)
     (let ([program (load_imports (parse_program #'body) (file-of stx) compile_import)])
       (check_program program)
       (check_all program))]
    [(_) (void)])                       ; an empty file
  #'(#%module-begin))

(module reader syntax/module-reader
  #:language '(lib "covenant/main.rkt")
  #:info (lambda (key default make-default)
           ;; Editor support (lexer, indentation, etc.) comes from Rhombus.
           (define get-info-proc (dynamic-require '(submod rhombus reader) 'get-info-proc))
           (get-info-proc key default make-default))
  #:read (lambda (in) (read-body in #f))
  #:read-syntax (lambda (src in) (read-body in src))
  #:whole-body-readers? #t
  (require covenant/read)
  ;; An empty file has no groups; the module then has no body.
  (define (read-body in src)
    (define stx (read_program in src))
    (cond
      [(not stx) '()]
      [src (list stx)]
      [else (list (syntax->datum stx))])))
