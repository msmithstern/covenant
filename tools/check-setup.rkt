#lang racket/base

;; Checks that this machine can build and run Covenant:
;;
;;     racket tools/check-setup.rkt      (or `make check`)
;;
;; Checks Racket, Z3, the covenant package, and compiling a program,
;; in that order, stopping at the first failure. Modeled on the Pricing
;; Rules starter kit's check-setup.rkt.

(require racket/system racket/port racket/string racket/file version/utils)

(define (bad fmt . args)
  (printf "FAIL  ~a\n" (apply format fmt args))
  (exit 1))
(define (ok fmt . args) (printf "ok    ~a\n" (apply format fmt args)))

;; 1. Racket.
(let ([v (version)])
  (if (version<? v "9.3")
      (printf "warn  Racket ~a; Covenant was built and tested on 9.3.\n" v)
      (ok "Racket ~a" v)))

;; 2. Z3, which Covenant's static checks run at compile time.
(define z3
  (with-handlers ([exn:fail? (lambda (e) (bad "~a" (exn-message e)))])
    (dynamic-require 'covenant/z3 'covenant_z3_path)))
(define z3-path (z3))
(ok "z3 found at ~a (~a)" z3-path
    (string-trim (with-output-to-string (lambda () (system* z3-path "--version")))))

;; 3. The language.
(unless (with-handlers ([(lambda (e) #t) (lambda (e) #f)])
          (dynamic-require '(lib "covenant/main.rkt") #f)
          #t)
  (bad "#lang covenant is not installed. Run:  make setup"))
(ok "#lang covenant is installed")

;; 4. End to end: a small program must compile.
;; TODO: once Covenant has a static check, replace this with a probe that
;; must FAIL to compile with a known error (as Tally's did), which proves
;; the checks run at compile time.
(define (beside-racket name)
  (let-values ([(dir _n _d?) (split-path (find-system-path 'exec-file))])
    (define p (build-path (if (path? dir) dir (current-directory)) name))
    (if (file-exists? p) p (find-executable-path name))))
(define tmp (make-temporary-file "covenant-setup-~a" 'directory))
(define probe (build-path tmp "probe.rhm"))
(call-with-output-file probe
  (lambda (o) (display "#lang covenant\ncontract Probe\n" o)))
(define err (open-output-string))
(define compiled?
  (parameterize ([current-error-port err] [current-output-port (open-output-nowhere)])
    (system* (beside-racket "raco") "make" (path->string probe))))
(delete-directory/files tmp)
(if compiled?
    (ok "a #lang covenant program compiles")
    (bad "a #lang covenant program did not compile:\n~a" (get-output-string err)))

(printf "\nAll set.\n")
