#lang racket/base

;; Installs the pricing language from ./pricing, as a copy:
;;
;;     racket install.rkt
;;
;; Does nothing if the language is already installed and loads.
;;
;; Needs Racket 9.3 or later, and network access the first time (to fetch
;; rhombus-lib and shrubbery-lib). The analyses also need Z3, which
;; check-setup.rkt checks for.

(require racket/system racket/port racket/string racket/runtime-path)

(define-runtime-path here ".")
(current-directory here)

(define (beside-racket name)
  (let-values ([(dir _n _d?) (split-path (find-system-path 'exec-file))])
    (define p (build-path (if (path? dir) dir (current-directory)) name))
    (if (file-exists? p) p (find-executable-path name))))

(define raco (beside-racket "raco"))
(unless raco
  (eprintf "Could not find `raco` next to this Racket or on PATH.\n")
  (exit 1))

;; Does the package system list the package?
(define (installed?)
  (define out (with-output-to-string (lambda () (system* raco "pkg" "show" "pricing"))))
  (for/or ([line (in-list (string-split out "\n"))])
    (define fields (string-split line))
    (and (pair? fields) (string=? (car fields) "pricing"))))

;; Does the collection resolve? A package that is a link to a directory
;; that no longer exists is listed but does not resolve.
(define (resolves?)
  (with-handlers ([exn:fail? (lambda (_) #f)])
    (collection-file-path "semantics.rhm" "pricing")
    #t))

(define bundle (path->string (build-path here "pricing")))

(unless (directory-exists? bundle)
  (eprintf "This kit is missing its ./pricing directory; it is incomplete.\n")
  (exit 1))

(define (install!)
  (printf "installing the pricing language from ~a ...\n" bundle)
  (unless (system* raco "pkg" "install" "--copy" "--auto" "--name" "pricing" bundle)
    (eprintf "install failed.\n")
    (exit 1)))

(cond
  [(resolves?)
   (printf "pricing is already installed; not reinstalling.\n")
   (printf "  (`raco pkg remove pricing` first if you want this copy instead.)\n")]
  [(installed?)
   (printf "found a `pricing` whose collection does not resolve --- most\n")
   (printf "likely a link to a directory that is not on this machine.\n")
   (printf "removing it ...\n")
   (unless (system* raco "pkg" "remove" "pricing")
     (eprintf "could not remove it; remove it by hand:  raco pkg remove pricing\n")
     (exit 1))
   (install!)]
  [else (install!)])

;; Load the language in a new process, which sees the new collection.
(printf "\nverifying ...\n")
(define racket-exe (beside-racket "racket"))
(define ok?
  (system* racket-exe "-l" "racket/base" "-e"
           "(dynamic-require '(lib \"pricing/check.rhm\") #f)"))
(if ok?
    (printf "\nDone. Now run:  racket check-setup.rkt\n")
    (begin
      (eprintf "\nThe language installed but does not load.\n")
      (exit 1)))
