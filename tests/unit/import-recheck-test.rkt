#lang racket/base

;; An importing file must be checked again when an imported file changes, or a
;; broken connection would keep passing. Racket compares compiled files, and
;; all Covenant files compile to the same empty module, so this does not
;; happen by itself (see compile_import in imports.rkt).

(require rackunit racket/file racket/port racket/system)

(define dir (make-temporary-directory "covenant-recheck-~a"))
(define raco
  (let-values ([(bin _n _d?) (split-path (find-system-path 'exec-file))])
    (define beside (and (path? bin) (build-path bin "raco")))
    (if (and beside (file-exists? beside)) beside (find-executable-path "raco"))))
(define (write! name . lines)
  (display-lines-to-file (cons "#lang covenant" lines) (build-path dir name) #:exists 'truncate))
(define (contract name rule)
  (list (format "closed contract ~a v1:" name) "  fields:" "    n: int" "  rules:" (string-append "    " rule)))
;; What compiling main.rhm prints. Racket compares times in whole seconds.
(define (compile)
  (sleep 1.1)
  (begin0
    (with-output-to-string
      (lambda ()
        (parameterize ([current-directory dir] [current-error-port (current-output-port)])
          (system* raco "make" "main.rhm"))))
    (sleep 1.1)))

(apply write! "vendor.rhm" (contract "A" "n > 6"))
(apply write! "billing.rhm" "import \"inner.rhm\" as Inner" (append (contract "B" "n > 5") '("connect B v1 -> Inner.C v1")))
(apply write! "inner.rhm" (contract "C" "n > 0"))
(write! "main.rhm" "import \"vendor.rhm\" as Vendor" "import \"billing.rhm\" as Billing"
        "connect Vendor.A v1 -> Billing.B v1")
(check-equal? (compile) "" "everything fits")

(apply write! "vendor.rhm" (contract "A" "n > 1"))
(check-regexp-match #rx"^main.rhm:4:1: `Billing.B` v1 rejects" (compile) "the producer changed")
(apply write! "vendor.rhm" (contract "A" "n > 6"))
(check-equal? (compile) "" "and changed back")

;; main.rhm does not use inner.rhm itself, but billing.rhm does.
(apply write! "inner.rhm" (contract "C" "n > 9"))
(check-regexp-match #rx"^billing.rhm:8:1: `Inner.C` v1 rejects" (compile) "an import of an import changed")
(delete-directory/files dir)
