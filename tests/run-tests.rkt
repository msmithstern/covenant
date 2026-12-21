#lang racket/base

;; Covenant's test runner (copied from Tally's, names changed):  racket tests/run-tests.rkt   (or `make test`)
;;
;;   tests/unit/*.rkt, *.rhm       run with `raco test`; must pass
;;   tests/programs/pass/X.rhm     must compile (`raco make`) and run
;;                                 without error; if X.expected exists,
;;                                 stdout must equal it. Its stderr must
;;                                 be empty, unless X.expected-warnings
;;                                 exists: then stderr (compiling and
;;                                 running) must contain every non-empty
;;                                 line of it
;;   tests/programs/fail/X.rhm     `raco make` must FAIL, and its error
;;                                 output must contain every non-empty
;;                                 line of X.expected-error
;;   tests/programs/runfail/X.rhm  must compile, then FAIL when run, and
;;                                 its error output must contain every
;;                                 non-empty line of X.expected-error
;;
;; A program X.rhm may have an X.env file of NAME=VALUE lines, set while
;; compiling and running it; `$TESTS` in a value is this directory (used
;; to point COVENANT_Z3 at a fake z3 in tests/fixtures).
;;
;; A fail or runfail program's output must not
;; contain Racket's "context...:" or "location...:" lines: Covenant errors
;; show only their message and location.
;;
;; examples/**/X.rhm             the demos; expectations in
;;                                 tests/examples/ (see that section)
;;
;; Each program runs in its own process. Exits 1 if anything failed.

(require racket/system racket/port racket/string racket/list racket/file
         racket/runtime-path racket/path)

(define-runtime-path here ".")

(define (beside-racket name)
  (let-values ([(dir _n _d?) (split-path (find-system-path 'exec-file))])
    (define p (build-path (if (path? dir) dir (current-directory)) name))
    (if (file-exists? p) p (find-executable-path name))))

(define racket (beside-racket "racket"))
(define raco (beside-racket "raco"))

;; Each program's exports go to a fresh temporary directory: COVENANT_TEST_OUT
;; (test-only) makes Covenant resolve export paths against it, so the suite
;; writes nothing into the repository.
(define out-dirs (make-hash))
(define (out-dir-for f)
  (hash-ref! out-dirs f (lambda () (make-temporary-directory "covenant-test-~a"))))

;; All files under dir, as (relative-path . contents).
(define (files-under d)
  (define dir (simplify-path d))
  (if (directory-exists? dir)
      (for/list ([p (in-directory dir)] #:when (file-exists? p))
        (cons (path->string (find-relative-path dir (simplify-path p))) (file->string p)))
      '()))

;; The environment for a program: X.env's settings, if any, and
;; COVENANT_TEST_OUT.
(define (env-for f)
  (define env (environment-variables-copy (current-environment-variables)))
  (environment-variables-set! env #"COVENANT_TEST_OUT"
                              (string->bytes/utf-8 (path->string (out-dir-for f))))
  (define file (path-replace-extension f #".env"))
  (when (file-exists? file)
    (for ([line (in-list (file->lines file))]
          #:when (regexp-match? #rx"=" line))
      (define m (regexp-match #rx"^([^=]+)=(.*)$" line))
      (environment-variables-set!
       env (string->bytes/utf-8 (cadr m))
       (string->bytes/utf-8
        (string-replace (caddr m) "$TESTS" (path->string (simplify-path here)))))))
  env)

;; -> (values ok? stdout stderr)
(define (run/env env exe . args)
  (define out (open-output-string))
  (define err (open-output-string))
  (define ok?
    (parameterize ([current-output-port out] [current-error-port err]
                   [current-environment-variables env])
      (apply system* exe args)))
  (values ok? (get-output-string out) (get-output-string err)))

(define (run exe . args)
  (apply run/env (current-environment-variables) exe args))

;; Compile or run program f in its environment. Compiling always starts
;; fresh: static checks (and their warnings) depend on the environment
;; (e.g. COVENANT_Z3), which raco make's dependency tracking does not see.
(define (make-program f)
  (define-values (dir name _d) (split-path f))
  (define base (path->string (path-replace-extension name #"")))
  (for ([ext (in-list '("_rhm.zo" "_rhm.dep"))])
    (define c (build-path dir "compiled" (string-append base ext)))
    (when (file-exists? c) (delete-file c)))
  (run/env (env-for f) raco "make" (path->string f)))
(define (run-program f) (run/env (env-for f) racket (path->string f)))

(define (files-in dir . exts)
  (define d (build-path here dir))
  (if (directory-exists? d)
      (sort (for/list ([f (in-list (directory-list d #:build? #t))]
                       #:when (and (file-exists? f)
                                   (member (path-get-extension f) exts)))
              f)
            string<? #:key path->string)
      '()))

(define (with-ext f ext) (path-replace-extension f ext))

;; The non-empty lines of `file` that `text` lacks.
(define (missing-lines file text)
  (filter (lambda (l) (and (not (string=? (string-trim l) ""))
                           (not (string-contains? text l))))
          (file->lines file)))

;; Strings no program's output may contain. Tally listed its synthetic
;; data's account numbers here; Covenant has none yet. Add any secret-
;; looking values from test data (e.g. fake card numbers) to this list.
(define account-numbers '())
(define (leaked text)
  (filter (lambda (n) (string-contains? text n)) account-numbers))

(define failures '())
(define passed 0)

(define (racket-trace text)
  (filter (lambda (s) (string-contains? text s))
          '("context...:" "location...:")))

(define (fail! name why)
  (set! failures (cons name failures))
  (printf "FAIL  ~a\n~a\n" name
          (string-join (for/list ([l (in-list (string-split why "\n"))]) (string-append "      " l))
                       "\n")))

(define (pass! name)
  (set! passed (add1 passed))
  (printf "ok    ~a\n" name))

(define (short f)
  (path->string (find-relative-path (simplify-path (build-path here ".."))
                                    (simplify-path f))))

;; ----- unit tests -----
(for ([f (in-list (files-in "unit" #".rkt" #".rhm"))])
  (define-values (ok? out err) (run raco "test" (path->string f)))
  (if ok?
      (pass! (short f))
      (fail! (short f) (string-append out err))))

(define (check-pass f name expected-file warnings-file files-dir)
  (define-values (made? _o make-err) (make-program f))
  (cond
    [(not made?) (fail! name (string-append "did not compile:\n" make-err))]
    [else
     (define-values (ran? out run-err) (run-program f))
     (define err (string-append make-err run-err))
     ;; files-dir/<name>: each must equal the exported file of that name.
     (define expected-files (files-under files-dir))
     (define exported (files-under (out-dir-for f)))
     (define file-problems
       (for/list ([ef (in-list expected-files)]
                  #:unless (equal? (cdr ef) (cond [(assoc (car ef) exported) => cdr] [else #f])))
         (format "exported file ~a differs.\nexpected:\n~a\ngot:\n~a" (car ef) (cdr ef)
                 (cond [(assoc (car ef) exported) => cdr] [else "(not written)"]))))
     (define exported-text (apply string-append (map cdr exported)))
     (cond
       [(not ran?) (fail! name (string-append "failed when run:\n" err))]
       [(pair? (leaked (string-append out err)))
        (fail! name (format "printed an account number: ~a" (leaked (string-append out err))))]
       [(pair? (leaked exported-text))
        (fail! name (format "exported an account number: ~a" (leaked exported-text)))]
       [(pair? file-problems) (fail! name (string-join file-problems "\n"))]
       [(and (file-exists? expected-file)
             (not (equal? out (file->string expected-file))))
        (fail! name (format "output differs.\nexpected:\n~a\ngot:\n~a"
                            (file->string expected-file) out))]
       [(and (not (file-exists? warnings-file)) (not (string=? err "")))
        (fail! name (string-append "unexpected output on stderr:\n" err))]
       [(and (file-exists? warnings-file) (pair? (missing-lines warnings-file err)))
        (fail! name (format "warnings lack:\n~a\nstderr was:\n~a"
                            (string-join (missing-lines warnings-file err) "\n") err))]
       [else (pass! name)])]))

;; ----- programs that must work -----
(for ([f (in-list (files-in "programs/pass" #".rhm"))])
  (check-pass f (short f) (with-ext f #".expected") (with-ext f #".expected-warnings")
              (path-replace-extension f #".files")))

;; ----- programs that must fail when run -----
(for ([f (in-list (files-in "programs/runfail" #".rhm"))])
  (define name (short f))
  (define expected-file (with-ext f #".expected-error"))
  (define-values (made? _o make-err) (make-program f))
  (cond
    [(not made?) (fail! name (string-append "did not compile:\n" make-err))]
    [(not (file-exists? expected-file))
     (fail! name (format "missing ~a" (short expected-file)))]
    [else
     (define-values (ran? out err) (run-program f))
     (define text (string-append out err))
     (cond
       [ran? (fail! name "ran without error, but it should have failed")]
       [(pair? (files-under (out-dir-for f)))
        (fail! name (format "failed but wrote files: ~a" (map car (files-under (out-dir-for f)))))]
       [(pair? (leaked text))
        (fail! name (format "printed an account number: ~a" (leaked text)))]
       [(pair? (racket-trace text))
        (fail! name (format "printed Racket's ~a:\n~a" (string-join (racket-trace text) ", ") text))]
       [(pair? (missing-lines expected-file text))
        (fail! name (format "error output lacks:\n~a\nerror output was:\n~a"
                            (string-join (missing-lines expected-file text) "\n") text))]
       [else (pass! name)])]))

;; ----- programs that must be rejected -----
(for ([f (in-list (files-in "programs/fail" #".rhm"))])
  (define name (short f))
  (define expected-file (with-ext f #".expected-error"))
  (define-values (made? out err) (make-program f))
  (cond
    [made? (fail! name "compiled, but it should have been rejected")]
    [(not (file-exists? expected-file))
     (fail! name (format "missing ~a" (short expected-file)))]
    [else
     (define text (string-append out err))
     (define missing (missing-lines expected-file text))
     (cond
       [(pair? (leaked text))
        (fail! name (format "printed an account number: ~a" (leaked text)))]
       [(pair? (racket-trace text))
        (fail! name (format "printed Racket's ~a:\n~a" (string-join (racket-trace text) ", ") text))]
       [(pair? missing)
        (fail! name (format "error output lacks:\n~a\nerror output was:\n~a"
                            (string-join missing "\n") text))]
       [else (pass! name)])]))

;; ----- the demo programs in examples/ -----
;; Expectations live in tests/examples/, at the same relative path: an
;; example with X.expected-error must fail (compiling or running) with
;; those lines; any other must work, like a pass program (X.expected,
;; X.expected-warnings, X.files/).
(define examples-dir (simplify-path (build-path here ".." "examples")))
(define (example-expect f ext)
  (path-replace-extension
   (build-path here "examples" (find-relative-path examples-dir (simplify-path f))) ext))
(define example-files
  (if (directory-exists? examples-dir)
      (sort (for/list ([f (in-directory examples-dir)]
                       #:when (and (file-exists? f) (equal? (path-get-extension f) #".rhm")))
              f)
            string<? #:key path->string)
      '()))
(for ([f (in-list example-files)])
  (define name (short f))
  (define error-file (example-expect f #".expected-error"))
  (cond
    [(file-exists? error-file)
     (define-values (made? mout merr) (make-program f))
     (define-values (ran? rout rerr)
       (if made? (run-program f) (values #f "" "")))
     (define text (string-append mout merr rout rerr))
     (cond
       [ran? (fail! name "ran without error, but it should have failed")]
       [(pair? (leaked text))
        (fail! name (format "printed an account number: ~a" (leaked text)))]
       [(pair? (racket-trace text))
        (fail! name (format "printed Racket's ~a:\n~a" (string-join (racket-trace text) ", ") text))]
       [(pair? (missing-lines error-file text))
        (fail! name (format "error output lacks:\n~a\nerror output was:\n~a"
                            (string-join (missing-lines error-file text) "\n") text))]
       [else (pass! name)])]
    [else
     (check-pass f name (example-expect f #".expected") (example-expect f #".expected-warnings")
                 (example-expect f #".files"))]))

;; Remove the temporary export directories.
(for ([d (in-hash-values out-dirs)])
  (when (directory-exists? d) (delete-directory/files d)))

(printf "\n~a passed, ~a failed\n" passed (length failures))
(exit (if (null? failures) 0 1))
