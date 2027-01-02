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
;;   tests/spec/json/ (the user's) and tests/json/ (the agent's), alike:
;;     ok/X.json      must read as the tree in X.expected, compared as
;;                    Racket values
;;     error/X.json   must be rejected with exactly the message in
;;                    X.expected-error (one newline at its end is ignored)
;;     positions.txt  "FILE PATH LINE:COL" lines: where the value at PATH
;;                    in ok/FILE starts. `#` starts a comment line; the
;;                    path `.` is the whole document
;;   A missing expectation, a malformed line or an empty folder fails.
;;
;;   tests/spec/programs/stage1/ (the user's) and tests/programs/stage1/
;;   (the agent's), alike:
;;     ok/X.rhm       must desugar to the core in X.expected, compared as
;;                    Racket values, and pass the type checker
;;     error/X.rhm    must be rejected with exactly the message in
;;                    X.expected-error (one newline at its end is ignored)
;;   The parser and checker are called directly, since compiling takes about
;;   half a second per program. The user's programs also go through
;;   `raco make`, in a temporary folder; since that also runs the checks of
;;   stage 3, an accepted program may then print warnings. A stage folder this runner does not
;;   know fails, so no test is skipped silently.
;;
;;   tests/spec/programs/stage2/ (the user's) and tests/programs/stage2/
;;   (the agent's), alike. One folder per contract:
;;     contract.rhm   must pass the type checker and hold one contract
;;     ok/X.json      must be accepted
;;     error/X.json   must be rejected with exactly the lines in
;;                    X.expected-error (one newline at its end is ignored)
;;   An unexpected file or folder, or a contract without payloads, fails.
;;
;;   tests/spec/programs/stage3/ (the user's) and tests/programs/stage3/
;;   (the agent's), alike:
;;     ok/X.rhm       must compile without errors or warnings
;;     warning/X.rhm  must compile with exactly the warnings in
;;                    X.expected-warnings, in order
;;     error/X.rhm    must be rejected with exactly the text in
;;                    X.expected-error (warnings before the error included)
;;   One newline at the end of an expected file is ignored. The parser and
;;   the checks are called directly; the user's programs also go through
;;   `raco make`. An unexpected file fails, and so does an empty folder.
;;
;;   tests/spec/programs/stage4/ (the user's) and tests/programs/stage4/
;;   (the agent's), alike:
;;     ok/ warning/ error/  as in stage 3. An error may end with a payload
;;                    (`  v1 payload: ...`, `  migrated: ...`). Those lines
;;                    are not in X.expected-error, because Z3 may find a
;;                    different payload. Instead v1 must accept it, and v2
;;                    must reject it, or what the migration makes of it, for
;;                    the reason in the message
;;     migrate/NAME/  program.rhm must compile without errors or warnings.
;;                    Migrating X.json must give X.expected.json, compared as
;;                    JSON values, whatever the order of keys. v1 must accept
;;                    the first and v2 the second
;;
;;   tests/spec/programs/stage5/ (the user's) and tests/programs/stage5/
;;   (the agent's), alike:
;;     ok/ warning/ error/  as in stage 4, for connections. The payload line is
;;                    `  producer payload: ...`: the producer must accept it
;;                    and the consumer must reject it for the reason in the
;;                    message
;;     import/NAME/   main.rhm and the files it imports. `raco make main.rhm` in
;;                    a copy of the folder must print exactly what is in
;;                    main.expected-error (and fail) or main.expected-warnings,
;;                    or nothing if there is neither. Payloads as above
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
         racket/runtime-path racket/path racket/pretty
         covenant/json covenant/read
         (only-in (lib "covenant/parse.rhm") parse_program)
         (only-in (lib "covenant/types.rhm") check_program)
         (only-in (lib "covenant/imports.rhm") load_imports)
         (only-in (lib "covenant/connect.rhm") check_all)
         (only-in (lib "covenant/migrate.rhm") run_migration json_text)
         (only-in (lib "covenant/validate.rhm") problem_lines)
         (only-in (lib "covenant/core.rhm") core_datum program_contracts program_migrations
                  imported_contracts
                  contract_id migration_id))

(define-runtime-path here ".")

(define (beside-racket name)
  (let-values ([(dir _n _d?) (split-path (find-system-path 'exec-file))])
    (define p (build-path (if (path? dir) dir (current-directory)) name))
    (if (file-exists? p) p (find-executable-path name))))

(define racket (beside-racket "racket"))
(define raco (beside-racket "raco"))

;; ----- running the parts at the same time -----
;; The parts do not depend on each other. Without an argument, each runs in
;; its own process, `racket run-tests.rkt PART`, a few at once; their output is
;; printed in order. A part that ends without its totals counts as a failure.
(define parts
  '("unit" "stage3/warning" "stage4/error" "stage4/warning" "stage4/ok" "stage4/migrate"
    "stage5/error" "stage5/warning" "stage5/ok" "stage5/import"
    "stage3/error" "stage3/ok" "stage1" "stage2" "json" "programs"))
(define chosen (vector->list (current-command-line-arguments)))
(for ([c (in-list chosen)] #:unless (member c parts))
  (eprintf "unknown part ~a; the parts are ~a\n" c (string-join parts " "))
  (exit 2))
(define (part? name) (member name chosen))

(define totals-line #px"\n(\\d+) passed, (\\d+) failed\n$")
(define-runtime-path this-file "run-tests.rkt")
(when (null? chosen)
  (define slots (make-semaphore 4))
  (define runs
    (for/list ([part (in-list parts)])
      (define result (box ""))
      (cons result
            (thread (lambda ()
                      (call-with-semaphore
                       slots
                       (lambda ()
                         (define out (open-output-string))
                         (parameterize ([current-output-port out] [current-error-port out])
                           (system* racket (path->string this-file) part))
                         (set-box! result (get-output-string out)))))))))
  (define-values (all-passed all-failed)
    (for/fold ([p 0] [f 0]) ([r (in-list runs)] [part (in-list parts)])
      (thread-wait (cdr r))
      (define text (unbox (car r)))
      (define m (regexp-match totals-line text))
      (display (if m (regexp-replace totals-line text "") (format "FAIL  ~a: did not finish\n~a\n" part text)))
      (if m
          (values (+ p (string->number (cadr m))) (+ f (string->number (caddr m))))
          (values p (add1 f)))))
  (printf "\n~a passed, ~a failed\n" all-passed all-failed)
  (exit (if (zero? all-failed) 0 1)))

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
;; They run at the same time, a few at once, and are reported in order.
(define unit-slots (make-semaphore 3))
(define unit-runs
  (for/list ([f (in-list (if (part? "unit") (files-in "unit" #".rkt" #".rhm") '()))])
    (define result (box #f))
    (list f result
          (thread (lambda ()
                    (call-with-semaphore
                     unit-slots
                     (lambda ()
                       (define-values (ok? out err) (run raco "test" (path->string f)))
                       (set-box! result (cons ok? (string-append out err))))))))))
(for ([r (in-list unit-runs)])
  (define f (car r))
  (thread-wait (caddr r))
  (define result (or (unbox (cadr r)) (cons #f "the test did not run")))
  (if (car result)
      (pass! (short f))
      (fail! (short f) (cdr result))))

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

;; ----- the JSON reader -----

;; Calls (check tree) if f reads, or (reject message) if it is rejected.
;; Any other exception is a bug in the reader.
(define (read-json f check reject)
  (define-values (kind result)
    (with-handlers ([exn:fail:user? (lambda (e) (values 'rejected (exn-message e)))]
                    [exn:fail? (lambda (e) (values 'crashed (exn-message e)))])
      (define-values (_dir name _d?) (split-path f))
      (values 'read (json_read_file f (path->string name)))))
  (case kind
    [(read) (check result)]
    [(rejected) (reject result)]
    [else (fail! (short f) (string-append "the reader crashed:\n" result))]))

;; "a.b[1]" -> '("a" "b" 1), or #f if malformed.
(define (parse-path text)
  (cond
    [(string=? text ".") '()]
    [(regexp-match? #px"^(?:[^.\\[\\]]+|\\[[0-9]+\\])(?:\\.[^.\\[\\]]+|\\[[0-9]+\\])*$" text)
     (for/list ([part (in-list (regexp-match* #px"[^.\\[\\]]+|\\[[0-9]+\\]" text))])
       (define index (regexp-match #px"^\\[([0-9]+)\\]$" part))
       (if index (string->number (cadr index)) part))]
    [else #f]))

;; The node at a path, or #f.
(define (node-at tree path)
  (cond
    [(or (not tree) (null? path)) tree]
    [(and (string? (car path)) (json-object? tree))
     (define m (findf (lambda (m) (equal? (json-member-key m) (car path)))
                      (json-object-members tree)))
     (node-at (and m (json-member-value m)) (cdr path))]
    [(and (integer? (car path)) (json-list? tree)
          (< (car path) (length (json-list-items tree))))
     (node-at (list-ref (json-list-items tree) (car path)) (cdr path))]
    [else #f]))

(define (check-json-ok f)
  (define name (short f))
  (define expected-file (with-ext f #".expected"))
  (define expected
    (and (file-exists? expected-file)
         (with-handlers ([exn:fail:read? (lambda (_) '())])
           (call-with-input-file* expected-file (lambda (in) (port->list read in))))))
  (cond
    [(not expected) (fail! name (format "missing ~a" (short expected-file)))]
    [(not (= (length expected) 1))
     (fail! name (format "~a must hold exactly one tree" (short expected-file)))]
    [else
     (read-json f
                (lambda (tree)
                  (define got (json_to_datum tree))
                  (if (equal? got (car expected))
                      (pass! name)
                      (fail! name (format "expected:\n~s\ngot:\n~s" (car expected) got))))
                (lambda (message)
                  (fail! name (string-append "should be accepted, but was rejected:\n" message))))]))

(define (check-json-error f)
  (define name (short f))
  (define expected-file (with-ext f #".expected-error"))
  (cond
    [(not (file-exists? expected-file)) (fail! name (format "missing ~a" (short expected-file)))]
    [else
     (define expected (regexp-replace #rx"\r?\n$" (file->string expected-file) ""))
     (read-json f
                (lambda (tree)
                  (fail! name (format "should be rejected, but was read as:\n~s"
                                      (json_to_datum tree))))
                (lambda (message)
                  (if (string=? message expected)
                      (pass! name)
                      (fail! name (format "expected:\n~s\ngot:\n~s" expected message)))))]))

(define (check-json-positions dir file)
  (for ([line (in-list (file->lines file))]
        [n (in-naturals 1)]
        #:unless (regexp-match? #px"^\\s*(#|$)" line))
    (define name (format "~a:~a" (short file) n))
    (define m (regexp-match #px"^\\s*(\\S+)\\s+(\\S+)\\s+([0-9]+:[0-9]+)\\s*$" line))
    (define path (and m (parse-path (caddr m))))
    (define json (and m (build-path dir "ok" (cadr m))))
    (cond
      [(not path) (fail! name (format "expected `FILE PATH LINE:COL`, got: ~a" line))]
      [(not (file-exists? json)) (fail! name (format "no such file: ~a" (short json)))]
      [else
       (read-json json
                  (lambda (tree)
                    (define node (node-at tree path))
                    (define got
                      (and node (format "~a:~a" (json-node-line node) (json-node-col node))))
                    (cond
                      [(not got) (fail! name (format "nothing at ~a" (caddr m)))]
                      [(string=? got (cadddr m)) (pass! name)]
                      [else (fail! name (format "~a: expected ~a, got ~a"
                                                (caddr m) (cadddr m) got))]))
                  (lambda (message) (fail! name (string-append "was rejected:\n" message))))])))

(for (#:when (part? "json")
      [dir (in-list '("spec/json" "json"))])
  (for ([sub (in-list '("ok" "error"))]
        [check (in-list (list check-json-ok check-json-error))])
    (define where (format "~a/~a" dir sub))
    (define files (files-in where #".json"))
    (when (null? files) (fail! (string-append "tests/" where) "no .json files here"))
    (for-each check files))
  (define positions (build-path here dir "positions.txt"))
  (if (file-exists? positions)
      (check-json-positions (build-path here dir) positions)
      (fail! (format "tests/~a/positions.txt" dir) "missing")))

;; ----- stage 1: the parser and the type checker -----

;; The one Racket value in f's X.expected; else reports why not and gives #f.
(define (expected-core f)
  (define file (with-ext f #".expected"))
  (define found
    (and (file-exists? file)
         (with-handlers ([exn:fail:read? (lambda (_) '())])
           (call-with-input-file* file (lambda (in) (port->list read in))))))
  (cond
    [(not found) (fail! (short f) (format "missing ~a" (short file))) #f]
    [(not (= (length found) 1))
     (fail! (short f) (format "~a must hold exactly one program" (short file))) #f]
    [else (car found)]))

;; The text of f's X.expected-error (or another extension), without its final
;; newline, or #f.
(define (expected-error f [ext #".expected-error"])
  (define file (with-ext f ext))
  (cond
    [(file-exists? file) (regexp-replace #rx"\r?\n$" (file->string file) "")]
    [else (fail! (short f) (format "missing ~a" (short file))) #f]))

;; -> 'ok and the core, 'rejected and the message, or 'crashed and why
(define (front-end f)
  (define-values (_dir name _d?) (split-path f))
  (with-handlers ([exn:fail:user? (lambda (e) (values 'rejected (exn-message e)))]
                  [exn:fail? (lambda (e) (values 'crashed (exn-message e)))])
    (define program (parse_program (read_file f (path->string name))))
    (define core (core_datum program))
    (check_program program)
    (values 'ok core)))

(define (check-core f)
  (define expected (expected-core f))
  (when expected
    (define-values (kind got) (front-end f))
    (cond
      [(not (eq? kind 'ok)) (fail! (short f) (format "should be accepted, but ~a:\n~a" kind got))]
      [(equal? got expected) (pass! (short f))]
      [else (fail! (short f) (format "expected:\n~a\ngot:\n~a"
                                     (pretty-format expected) (pretty-format got)))])))

(define (check-rejected f)
  (define expected (expected-error f))
  (when expected
    (define-values (kind got) (front-end f))
    (cond
      [(eq? kind 'ok) (fail! (short f) "should be rejected, but was accepted")]
      [(eq? kind 'crashed) (fail! (short f) (string-append "crashed:\n" got))]
      [(string=? got expected) (pass! (short f))]
      [else (fail! (short f) (format "expected:\n~a\ngot:\n~a" expected got))])))

;; Compiles a copy of f, so that nothing is written next to the original. It
;; must print exactly `wanted` (#f: the test has no expectation, which was
;; already reported). `skip-warnings?` leaves out lines that are warnings.
(define (check-compiled f ok-expected? wanted #:skip-warnings? [skip-warnings? #f]
                        #:replay? [replay? #f])
  (define name (string-append (short f) " (raco make)"))
  (define dir (make-temporary-directory "covenant-test-~a"))
  (define-values (_dir base _d?) (split-path f))
  (copy-file f (build-path dir base))
  (define-values (made? out err)
    (parameterize ([current-directory dir]) (run/env (env-for f) raco "make" (path->string base))))
  (delete-directory/files dir)
  (define printed
    (string-join (for/list ([l (in-list (string-split (string-append out err) "\n"))]
                            #:unless (and skip-warnings? (string-prefix? l "warning: ")))
                   l)
                 "\n"))
  (when replay? (set! printed (let-values ([(message _p) (split-payloads printed)]) message)))
  (when wanted
    (cond
      [(not (eq? made? ok-expected?))
       (fail! name (format "~a:\n~a" (if made? "compiled" "did not compile") err))]
      [(string=? printed wanted) (pass! name)]
      [else (fail! name (format "expected:\n~a\ngot:\n~a" wanted printed))])))

(for (#:when (part? "stage1")
      [dir (in-list '("spec/programs" "programs"))]
      [compile-too? (in-list '(#t #f))])
  (for ([d (in-list (directory-list (build-path here dir)))]
        #:when (directory-exists? (build-path here dir d))
        #:unless (member (path->string d) '("stage1" "stage2" "stage3" "stage4" "stage5" "pass" "fail" "runfail")))
    (fail! (format "tests/~a/~a" dir d) "the runner does not know how to check this folder"))
  (for ([sub (in-list '("ok" "error"))]
        [check (in-list (list check-core check-rejected))]
        [ext (in-list '(#".expected" #".expected-error"))])
    (define where (format "~a/stage1/~a" dir sub))
    (define files (files-in where #".rhm"))
    (when (null? files) (fail! (string-append "tests/" where) "no .rhm files here"))
    (for ([f (in-list files)])
      (check f)
      (when compile-too?
        (define ok? (string=? sub "ok"))
        (check-compiled f ok? (if ok? "" (expected-error f)) #:skip-warnings? ok?)))
    (for ([e (in-list (files-in where ext))]
          #:unless (file-exists? (with-ext e #".rhm")))
      (fail! (short e) "has no program next to it"))))

;; ----- stage 2: validating payloads -----

;; The contract in f, or #f after reporting why there is none.
(define (one-contract f)
  (define name (short f))
  (define (no why) (fail! name why) #f)
  (if (not (file-exists? f))
      (no "missing")
      (with-handlers ([exn:fail? (lambda (e) (no (exn-message e)))])
        (define program (parse_program (read_file f "contract.rhm")))
        (check_program program)
        (define contracts (program_contracts program))
        (if (= (length contracts) 1)
            (car contracts)
            (no (format "must hold one contract, but has ~a" (length contracts)))))))

;; What is wrong with payload f, as lines of text; "" if it is accepted. An
;; error from the JSON reader counts. Any other exception is a bug.
(define (payload-errors contract f)
  (define-values (_dir base _d?) (split-path f))
  (define source (path->string base))
  (with-handlers ([exn:fail:user? exn-message]
                  [exn:fail? (lambda (e) (string-append "crashed: " (exn-message e)))])
    (string-join (problem_lines contract (json_read_file f source) source) "\n")))

(define (check-payload contract f expected)
  (define got (payload-errors contract f))
  (if (string=? got expected)
      (pass! (short f))
      (fail! (short f) (format "expected:\n~a\ngot:\n~a"
                               (if (string=? expected "") "(accepted)" expected)
                               (if (string=? got "") "(accepted)" got)))))

;; What is in a folder, without what editors and compiling leave there.
(define (contents dir)
  (for/list ([p (in-list (directory-list dir))]
             #:unless (regexp-match? #rx"^[.]|~$|^compiled$" (path->string p)))
    (path->string p)))

(define (check-contract-folder dir)
  (for ([name (in-list (contents dir))]
        #:unless (member name '("contract.rhm" "ok" "error")))
    (fail! (short (build-path dir name)) "does not belong in a contract's folder"))
  (define contract (one-contract (build-path dir "contract.rhm")))
  (define payloads
    (for*/list ([sub (in-list '("ok" "error"))]
                #:when (directory-exists? (build-path dir sub))
                [name (in-list (contents (build-path dir sub)))])
      (define f (build-path dir sub name))
      (cond
        [(regexp-match? #rx"[.]json$" name)
         (define expected (if (string=? sub "ok") "" (expected-error f)))
         (cond
           [(and (string=? sub "error") (equal? expected ""))
            (fail! (short f) "its .expected-error is empty")]
           [(and contract expected) (check-payload contract f expected)])
         f]
        [(and (string=? sub "error") (regexp-match? #rx"[.]expected-error$" name))
         (unless (file-exists? (with-ext f #".json")) (fail! (short f) "has no payload next to it"))
         #f]
        [else (fail! (short f) "is not a payload") #f])))
  (unless (ormap values payloads) (fail! (short dir) "has no payloads")))

(for (#:when (part? "stage2")
      [dir (in-list '("spec/programs/stage2" "programs/stage2"))])
  (define full (build-path here dir))
  (define names (if (directory-exists? full) (contents full) '()))
  (when (null? names) (fail! (string-append "tests/" dir) "no contracts here"))
  (for ([name (in-list names)])
    (define d (build-path full name))
    (if (directory-exists? d)
        (check-contract-folder d)
        (fail! (short d) "is not a contract's folder"))))

;; ----- stage 3: checking the rules with Z3 -----

;; Checks the program f as compiling does. -> 'ok, 'rejected or 'crashed, and
;; everything it printed, then the error.
(define (compile-here f)
  (define-values (_dir name _d?) (split-path f))
  (define printed (open-output-string))
  (define (with-error e)
    (string-append (get-output-string printed) (exn-message e) "\n"))
  (define-values (kind text)
    (with-handlers ([exn:fail:user? (lambda (e) (values 'rejected (with-error e)))]
                    [exn:fail? (lambda (e) (values 'crashed (with-error e)))])
      (parameterize ([current-error-port printed]
                     [current-environment-variables (env-for f)])
        (define program (parse_program (read_file f (path->string name))))
        (check_program program)
        (check_all program))
      (values 'ok (get-output-string printed))))
  (values kind (regexp-replace #rx"\n$" text "")))

;; `replay?`: for stages 4 and 5, whose errors may end with payloads.
(define (check-static f sub compile-too? #:replay? [replay? #f])
  (define ok-expected? (not (string=? sub "error")))
  (define wanted
    (case sub
      [("ok") ""]
      [("warning") (expected-error f #".expected-warnings")]
      [else (expected-error f)]))
  (cond
    [(not wanted) (void)]
    [(and (string=? wanted "") (not (string=? sub "ok")))
     (fail! (short f) "its expected file is empty")]
    [else
     (define-values (kind all) (compile-here f))
     (define-values (got payloads) (if replay? (split-payloads all) (values all '())))
     (define disagreement (and replay? (eq? kind 'rejected) (replay f got payloads)))
     (cond
       [disagreement (fail! (short f) (format "~a\nin:\n~a" disagreement all))]
       [(not (eq? kind (if ok-expected? 'ok 'rejected))) (fail! (short f) (format "~a:\n~a" kind got))]
       [(string=? got wanted) (pass! (short f))]
       [else (fail! (short f) (format "expected:\n~a\ngot:\n~a" wanted got))])
     (when compile-too? (check-compiled f ok-expected? wanted #:replay? replay?))]))

(for* ([dir (in-list '("spec/programs/stage3" "programs/stage3"))]
       [sub (in-list '("ok" "warning" "error"))]
       #:when (part? (string-append "stage3/" sub)))
  (define where (build-path here dir sub))
  (define names (if (directory-exists? where) (contents where) '()))
  (when (null? names) (fail! (format "tests/~a/~a" dir sub) "no programs here"))
  (for ([name (in-list names)])
    (define f (build-path where name))
    (cond
      [(regexp-match? #rx"[.]rhm$" name) (check-static f sub (string=? dir "spec/programs/stage3"))]
      [(not (member (path-get-extension f)
                    (list #".env" (if (string=? sub "error") #".expected-error" #".expected-warnings"))))
       (fail! (short f) "does not belong here")]
      [(not (file-exists? (with-ext f #".rhm"))) (fail! (short f) "has no program next to it")])))
(for* (#:when (part? "stage3/ok")
      [dir (in-list '("spec/programs/stage3" "programs/stage3"))]
       #:when (directory-exists? (build-path here dir))
       [name (in-list (contents (build-path here dir)))]
       #:unless (member name '("ok" "warning" "error")))
  (fail! (format "tests/~a/~a" dir name) "does not belong here"))

;; ----- stage 4: versions and migrations -----

;; The error without the payload lines at its end, and those lines as
;; ("v1 payload" . text) pairs.
(define (split-payloads text)
  (define payload-line #px"^  (v\\d+ payload|migrated|producer payload): (.*)$")
  (define-values (payloads others)
    (partition (lambda (l) (regexp-match? payload-line l)) (string-split text "\n" #:trim? #f)))
  (values (string-join others "\n")
          (for/list ([l payloads]) (let ([m (regexp-match payload-line l)]) (cons (cadr m) (caddr m))))))

;; `name` may have the prefix of an import: "Vendor.Order".
(define (find-contract program name version)
  (define parts (string-split name "."))
  (for/first ([c (in-list (if (null? (cdr parts))
                              (program_contracts program)
                              (imported_contracts program (string->immutable-string (car parts)))))]
              #:when (equal? (contract_id c) (list (last parts) version)))
    c))

;; What the validator must say, for each reason an error can give. A regexp
;; for the reason, and the start of the validator's message about it (`\\1` is
;; the field).
(define reasons
  '((#px"rule (`.*`) \\((?:[^()]+:)?[0-9]+:[0-9]+\\) can fail$" "rule \\1 failed")
    (#px"(`[^`]*`) can be missing$" "\\1 is missing")
    (#px"(`[^`]*`) can be null$" "\\1 must not be null")
    (#px"(`[^`]*`) can have a value that is not in its enum in (?:`[^`]*` )?v\\d+$" "\\1 must be one of")
    (#px"(`[^`]*`) is \\w+ in (?:`[^`]*` )?v\\d+, but \\w+ in (?:`[^`]*` )?v\\d+$" "\\1 must be")
    (#px"(`[^`]*`) can be a number that is not whole$" "\\1 must be int")
    (#px"(`[^`]*`) is not declared in (?:`[^`]*` )?v\\d+, which is closed$" "\\1 is not allowed")
    (#px"(`[^`]*`) can have no time zone$" "\\1 has no time zone")
    (#px"so (`[^`]*`) can have any type$" "\\1 must be")
    (#px"`([^`]*)` does not declare the type of its elements in (?:`[^`]*` )?v\\d+, so they can have any type$"
     "`\\1[]` must")
    (#px"it also accepts an undeclared (`[^`]*`) of any type" "\\1 must be")
    (#px"it also accepts undeclared fields, but (?:`[^`]*` )?v\\d+ is closed" "`note` is not allowed")))

(define (without-indexes text) (regexp-replace* #px"\\[\\d+\\]" text "[]"))

;; Checks an error's payloads without Z3: #f if they show what the message
;; says, or else what is wrong.
(define (replay f message payloads)
  ;; The old contract's name and version, then the new one's. For a connection
  ;; they are the producer and the consumer.
  (define (found px arrange)
    (define m (regexp-match px message))
    (and m (apply arrange (cdr m))))
  (define connected
    (or (found #px"`([^`]*)` v(\\d+) rejects some valid `([^`]*)` v(\\d+) payloads: "
               (lambda (new w old v) (list old v new w)))
        (found #px"`([^`]*)` v(\\d+) is open, so.*, but `([^`]*)` v(\\d+) (?:declares|is closed)"
               list)))
  (define pair
    (or connected
        (found #px"the migration of `([^`]*)` v(\\d+) -> v(\\d+) can break"
               (lambda (name v w) (list name v name w)))
        (found #px"`([^`]*)` v(\\d+) rejects some valid v(\\d+) payloads"
               (lambda (name w v) (list name v name w)))
        (found #px"`([^`]*)` v(\\d+) is open, so.* v(\\d+) (?:declares|is closed)"
               (lambda (name v w) (list name v name w)))))
  (define last-line (last (string-split message "\n")))
  (define reason
    (for/or ([r (in-list reasons)])
      (define m (regexp-match (car r) last-line))
      (and m (without-indexes
              (string-replace (cadr r) "\\1" (if (pair? (cdr m)) (cadr m) ""))))))
  (define migrated (assoc "migrated" payloads))
  (cond
    [(not pair) (and (pair? payloads) "unexpected payload lines")]
    [(regexp-match? #rx"without a time zone means" message)
     (and (pair? payloads) "this error should not have a payload")]
    [(not reason) "the runner does not know this reason"]
    [(not (assoc (if connected "producer payload" (format "v~a payload" (cadr pair))) payloads)) "the error has no payload"]
    [else
     (define program (load_imports (parse_program (read_file f "t.rhm")) f void))
     (define-values (old-name old new-name new)
       (values (car pair) (string->number (cadr pair)) (caddr pair) (string->number (cadddr pair))))
     (define payload (json_read_string (cdr (car payloads)) "payload"))
     (define migration
       (for/first ([m (in-list (program_migrations program))]
                   #:when (and (not connected) (equal? (migration_id m) (list old-name old new))))
         m))
     (define result (if migration (json_text (run_migration program migration payload)) (cdr (car payloads))))
     (define refused (problem_lines (find-contract program old-name old) payload "payload"))
     (define problems
       (problem_lines (find-contract program new-name new) (json_read_string result "result") "result"))
     (cond
       [(pair? refused) (format "v~a rejects the payload: ~a" old refused)]
       [(not (equal? (and migration result) (and migrated (cdr migrated))))
        (format "the migration gives ~a" result)]
       [(not (for/or ([p (in-list problems)])
               (string-prefix? (regexp-replace #px"^result:\\d+:\\d+: " (without-indexes p) "") reason)))
        (format "the validator does not say ~s, but ~s" reason problems)]
       [else #f])]))

;; A JSON value with the keys of every object sorted.
(define (sorted datum)
  (cond
    [(and (pair? datum) (eq? (car datum) 'object))
     (cons 'object (sort (for/list ([m (cdr datum)]) (list (car m) (sorted (cadr m)))) string<? #:key car))]
    [(and (pair? datum) (eq? (car datum) 'list)) (cons 'list (map sorted (cdr datum)))]
    [else datum]))

(define (check-migration-folder dir)
  (define names (contents dir))
  (define program-file (build-path dir "program.rhm"))
  (define payloads (filter (lambda (n) (and (regexp-match? #rx"[.]json$" n)
                                            (not (regexp-match? #rx"[.]expected[.]json$" n))))
                           names))
  (define (expected-name n) (regexp-replace #rx"[.]json$" n ".expected.json"))
  (for ([n (in-list names)]
        #:unless (or (string=? n "program.rhm") (member n payloads)
                     (member n (map expected-name payloads))))
    (fail! (short (build-path dir n)) "does not belong here, or has no payload next to it"))
  (cond
    [(not (file-exists? program-file)) (fail! (short dir) "has no program.rhm")]
    [(null? payloads) (fail! (short dir) "has no payloads")]
    [else
     (define-values (kind text) (compile-here program-file))
     (if (and (eq? kind 'ok) (string=? text ""))
         (pass! (short program-file))
         (fail! (short program-file) (format "~a:\n~a" kind text)))
     (when (eq? kind 'ok)
       (define program (parse_program (read_file program-file "program.rhm")))
       (define migrations (program_migrations program))
       (if (not (= (length migrations) 1))
           (fail! (short program-file) "must have one migration")
           (for ([n (in-list payloads)])
             (check-migrated program (car migrations) (build-path dir n)
                             (build-path dir (expected-name n))))))]))

(define (check-migrated program m payload-file expected-file)
  (define name (short payload-file))
  (define-values (contract-name old new) (apply values (migration_id m)))
  (define (problems version file)
    (problem_lines (find-contract program contract-name version) (json_read_file file "") ""))
  (cond
    [(not (file-exists? expected-file)) (fail! name "has no .expected.json")]
    [else
     (with-handlers ([exn:fail? (lambda (e) (fail! name (exn-message e)))])
       (define got (json_text (run_migration program m (json_read_file payload-file ""))))
       (cond
         [(pair? (problems old payload-file))
          (fail! name (format "the old version rejects it:\n~a" (problems old payload-file)))]
         [(pair? (problems new expected-file))
          (fail! name (format "the new version rejects the result:\n~a" (problems new expected-file)))]
         [(equal? (sorted (json_to_datum (json_read_string got "")))
                  (sorted (json_to_datum (json_read_file expected-file ""))))
          (pass! name)]
         [else (fail! name (format "expected:\n~a\ngot:\n~a" (file->string expected-file) got))]))]))

;; Stages 4 and 5. Stage 5 has no migrate/, and the user's stage 5 tests have
;; no warning/, so only there may a folder be missing.
(for* ([stage (in-list '("stage4" "stage5"))]
       [root (in-list '("spec/programs" "programs"))])
  (define dir (string-append root "/" stage))
  (define compile-too? (string=? root "spec/programs"))
  (define subs (append '("ok" "warning" "error") (if (string=? stage "stage4") '("migrate") '())))
  (define full (build-path here dir))
  (for ([sub (in-list subs)]
        #:when (part? (string-append stage "/" sub)))
    (define where (build-path full sub))
    (define names (if (directory-exists? where) (contents where) '()))
    (when (and (null? names) (not (and (string=? stage "stage5") (string=? sub "warning") compile-too?)))
      (fail! (format "tests/~a/~a" dir sub) "nothing here"))
    (for ([name (in-list names)])
      (define f (build-path where name))
      (cond
        [(string=? sub "migrate")
         (if (directory-exists? f) (check-migration-folder f) (fail! (short f) "is not a folder"))]
        [(regexp-match? #rx"[.]rhm$" name) (check-static f sub compile-too? #:replay? #t)]
        [(not (member (path-get-extension f)
                      (list #".env" (if (string=? sub "error") #".expected-error" #".expected-warnings"))))
         (fail! (short f) "does not belong here")]
        [(not (file-exists? (with-ext f #".rhm"))) (fail! (short f) "has no program next to it")])))
  (for ([name (in-list (if (directory-exists? full) (contents full) '()))]
        #:when (part? (string-append stage "/ok"))
        #:unless (member name (if (string=? stage "stage5") (cons "import" subs) subs)))
    (fail! (format "tests/~a/~a" dir name) "does not belong here")))

;; ----- stage 5: imports -----

(define (check-import-folder dir)
  (define main (build-path dir "main.rhm"))
  (define (expected ext) (let ([f (with-ext main ext)]) (and (file-exists? f) (expected-error main ext))))
  (define error-text (expected #".expected-error"))
  (define warnings (expected #".expected-warnings"))
  (for ([n (in-list (contents dir))]
        #:unless (or (regexp-match? #rx"[.]rhm$" n) (directory-exists? (build-path dir n))
                     (member n '("main.expected-error" "main.expected-warnings" "main.env"))))
    (fail! (short (build-path dir n)) "does not belong here"))
  (cond
    [(not (file-exists? main)) (fail! (short dir) "has no main.rhm")]
    [(and error-text warnings) (fail! (short dir) "has both an expected error and expected warnings")]
    [(member "" (list error-text warnings)) (fail! (short dir) "its expected file is empty")]
    [else
     (define temporary (make-temporary-directory "covenant-test-~a"))
     (define copy (build-path temporary "program"))
     (copy-directory/files dir copy)
     (for ([c (in-list (find-files (lambda (p) (regexp-match? #rx"compiled$" (path->string p))) copy))])
       (delete-directory/files c))
     (define-values (made? out err)
       (parameterize ([current-directory copy]) (run/env (env-for main) raco "make" "main.rhm")))
     (delete-directory/files temporary)
     (define all (string-trim (string-append out err) "\n" #:left? #f))
     (define-values (got payloads) (split-payloads all))
     (define wanted (or error-text warnings ""))
     ;; The error may be in an imported file; its payload is about that file.
     (define at-fault (regexp-match #rx"^([^:]+[.]rhm):" (last (string-split (string-append "\n" got) "\n" #:trim? #f))))
     (define disagreement
       (and (not made?) (string=? got wanted) at-fault (replay (build-path dir (cadr at-fault)) got payloads)))
     (cond
       [disagreement (fail! (short dir) (format "~a\nin:\n~a" disagreement all))]
       [(not (eq? made? (not error-text)))
        (fail! (short dir) (format "~a:\n~a" (if made? "compiled" "did not compile") all))]
       [(string=? got wanted) (pass! (short dir))]
       [else (fail! (short dir) (format "expected:\n~a\ngot:\n~a" wanted got))])]))

(for (#:when (part? "stage5/import")
      [root (in-list '("spec/programs" "programs"))])
  (define where (build-path here root "stage5" "import"))
  (define names (if (directory-exists? where) (contents where) '()))
  (when (null? names) (fail! (format "tests/~a/stage5/import" root) "nothing here"))
  (for ([name (in-list names)])
    (define d (build-path where name))
    (if (directory-exists? d) (check-import-folder d) (fail! (short d) "is not a folder"))))

;; ----- programs that must work -----
(for (#:when (part? "programs")
      [f (in-list (files-in "programs/pass" #".rhm"))])
  (check-pass f (short f) (with-ext f #".expected") (with-ext f #".expected-warnings")
              (path-replace-extension f #".files")))

;; ----- programs that must fail when run -----
(for (#:when (part? "programs")
      [f (in-list (files-in "programs/runfail" #".rhm"))])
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
(for (#:when (part? "programs")
      [f (in-list (files-in "programs/fail" #".rhm"))])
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
(for (#:when (part? "programs")
      [f (in-list example-files)])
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
