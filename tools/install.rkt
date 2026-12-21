#lang racket/base

;; Installs `#lang covenant` from ../covenant as a linked package:
;;
;;     racket tools/install.rkt        (run by `make setup`)
;;
;; Does nothing if `covenant` already resolves to this directory. Adapted
;; from the Pricing Rules starter kit's install.rkt.

(require racket/system racket/port racket/string racket/runtime-path racket/path)

(define-runtime-path root "..")
(define bundle (simplify-path (path->complete-path (build-path root "covenant"))))

(define (beside-racket name)
  (let-values ([(dir _n _d?) (split-path (find-system-path 'exec-file))])
    (define p (build-path (if (path? dir) dir (current-directory)) name))
    (if (file-exists? p) p (find-executable-path name))))

(define raco (beside-racket "raco"))
(unless raco
  (eprintf "Could not find `raco` next to this Racket or on PATH.\n")
  (exit 1))

(unless (directory-exists? bundle)
  (eprintf "Missing ~a; this copy of Covenant is incomplete.\n" bundle)
  (exit 1))

;; Is a package named covenant listed?
(define (installed?)
  (define out (with-output-to-string (lambda () (system* raco "pkg" "show" "covenant"))))
  (for/or ([line (in-list (string-split out "\n"))])
    (define fields (string-split line))
    (and (pair? fields) (string=? (car fields) "covenant"))))

;; Where the `covenant` collection resolves, or #f.
(define (resolved-dir)
  (with-handlers ([exn:fail? (lambda (_) #f)])
    (define-values (dir _n _d?) (split-path (collection-file-path "info.rkt" "covenant")))
    (simplify-path (path->complete-path dir))))

(define (same-dir? a b)
  (equal? (path->directory-path (normalize-path a)) (path->directory-path (normalize-path b))))

(define (install!)
  (printf "installing #lang covenant from ~a ...\n" bundle)
  (unless (system* raco "pkg" "install" "--link" "--auto" "--name" "covenant"
                   (path->string bundle))
    (eprintf "install failed.\n")
    (exit 1)))

(define here (resolved-dir))
(cond
  [(and here (same-dir? here bundle))
   (printf "covenant is already installed from this directory.\n")]
  [here
   (eprintf "A different `covenant` collection is installed, at ~a.\n" here)
   (eprintf "Remove it first:  raco pkg remove covenant\n")
   (exit 1)]
  [(installed?)
   ;; listed but does not resolve: a link to a directory that is gone
   (printf "removing a `covenant` package whose directory no longer exists ...\n")
   (unless (system* raco "pkg" "remove" "covenant")
     (eprintf "could not remove it; remove it by hand:  raco pkg remove covenant\n")
     (exit 1))
   (install!)]
  [else (install!)])
