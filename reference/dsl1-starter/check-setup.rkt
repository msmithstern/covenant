#lang racket/base

;; Checks that this machine can run the assignment:
;;
;;     racket check-setup.rkt
;;
;; It checks Racket, Z3, the pricing language, and one analysis end to
;; end, in that order, and stops at the first failure.

(require racket/system racket/port racket/string racket/file racket/path version/utils)

(define (bad fmt . args)
  (printf "FAIL  ~a\n" (apply format fmt args))
  (exit 1))
(define (ok fmt . args) (printf "ok    ~a\n" (apply format fmt args)))

;; 1. Racket itself.
(let ([v (version)])
  (if (version<? v "8.11")
      (bad "Racket ~a is too old; 9.3 is what this was built and tested on." v)
      (ok "Racket ~a" v)))

;; 2. Z3, which the verifier runs as a separate process.
(define z3 (find-executable-path "z3"))
(unless z3
  (bad (string-append "z3 is not on PATH. The verifier needs it.\n"
                      "      macOS: brew install z3\n"
                      "      Debian/Ubuntu: apt install z3\n"
                      "      Windows: winget install Microsoft.Z3")))
(define z3-version
  (with-output-to-string (lambda () (system* z3 "--version"))))
(ok "z3 found at ~a (~a)" z3 (string-trim z3-version))

;; 3. The language, installed as a package.
(define pricing-ok?
  (with-handlers ([values (lambda (e) #f)])
    (dynamic-require '(lib "pricing/semantics.rhm") #f) #t))
(unless pricing-ok?
  (bad (string-append
        "the `pricing` package is not installed.\n"
        (if (directory-exists? (build-path (current-directory) "pricing"))
            "      Run this first:  racket install.rkt"
            (string-append
             "      This directory has no bundled language to install from.\n"
             "      In an assignment kit: racket install.rkt\n"
             "      In the course repo: make setup")))))
(ok "#lang pricing is installed")

;; 4. End to end: the verifier must find the conflict in this rule set.
(define racket-exe
  (let ([p (find-system-path 'exec-file)])
    (cond [(complete-path? p) p]
          [(find-executable-path p) => values]
          [else (path->complete-path p (find-system-path 'orig-dir))])))
(define tmp (make-temporary-file "dsl1-setup-~a" 'directory))
(define (write-to name text)
  (call-with-output-file (build-path tmp name) #:exists 'truncate
    (lambda (o) (display text o))))

(write-to "probe_rules.rhm" #<<EOF
#lang pricing
// Both rules apply to a cart of $50 or more.
rule a:
  scope: cart
  when: CondCmp(">=", CondCartField("subtotal"), CondLiteral(30))
  effect: Amount(1)
rule b:
  scope: cart
  when: CondCmp(">=", CondCartField("subtotal"), CondLiteral(50))
  effect: Amount(2)
rule_set the_rule_set:
  rules: [a, b]
  line_combiner: only_one_applicable
  cart_combiner: only_one_applicable
EOF
)
(write-to "probe.rhm" #<<EOF
#lang pricing/check
import: "probe_rules.rhm" as shop
block:
  def found = verify_mutual_exclusion(shop.the_rule_set)
                .filter(~keep: fun (r): r is_a Conflict)
  println(if found.length() == 1 | "CONFLICT-FOUND" | "WRONG:" +& found.length())
EOF
)
(define out
  (parameterize ([current-directory tmp])
    (with-output-to-string
      (lambda () (system* racket-exe "probe.rhm")))))
(delete-directory/files tmp)
(if (regexp-match #rx"CONFLICT-FOUND" out)
    (ok "the verifier found the conflict in a test rule set")
    (bad (string-append "the verifier ran but did not find a conflict it should have.\n"
                        "      Output was: " (string-trim out))))

(printf "\nAll set.\n")
