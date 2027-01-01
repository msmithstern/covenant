#lang racket/base

;; Random contracts and random payloads for them, for the tests that compare
;; Z3 with the validator. Values come from small ranges, so that rules hold
;; and fail about equally often, and lists have up to 5 elements, more than
;; the bound of 2 that the tests use.

(require racket/list racket/string racket/file
         covenant/read covenant/json
         (only-in (lib "covenant/parse.rhm") parse_program)
         (only-in (lib "covenant/types.rhm") check_program)
         (only-in (lib "covenant/core.rhm") program_contracts))

(provide make-random random-contract random-migration random-versions random-connection random-payload longest-list setting)

(define (setting name default) (or (string->number (or (getenv name) "")) default))

(define generator (make-pseudo-random-generator))
(define (make-random seed)
  (parameterize ([current-pseudo-random-generator generator]) (random-seed seed)))
(define (rnd n) (random n generator))
(define (pick xs) (list-ref xs (rnd (length xs))))

(define fields #<<END
    n: int
    k: int
    m: int?
    optional o: int
    d: decimal
    b: bool
    s: string
    e: enum {"a", "b"}
    t: timestamp
    u: timestamp(assume "-05:00")?
    bare: list
    card:
      object?:
        w: int
        optional x: string?
    optional tags: list(string)
    xs: list(int)
    items:
      list:
        q: int
        p: decimal
        r: int?
    orders:
      list:
        c: int
        parts:
          list:
            q: int

END
  )

;; `scope` lists the names bound so far, as (name . kind), where kind is
;; 'int, 'item, 'order or 'part.
(define (fresh scope) (format "v~a" (length scope)))
(define (bound scope kind) (for/list ([b scope] #:when (eq? (cdr b) kind)) (car b)))

(define (int-atoms scope)
  (append '("n" "k" "0" "1" "2" "-1" "COUNT(xs)" "COUNT(items)" "COUNT(bare)")
          (bound scope 'int) (bound scope 'int)
          (append* (for/list ([x (append (bound scope 'item) (bound scope 'part))])
                     (define q (string-append x ".q")) (list q q q)))
          (append* (for/list ([x (bound scope 'order)])
                     (list (string-append x ".c") (format "COUNT(~a.parts)" x))))))

(define (int depth scope)
  (if (or (zero? depth) (zero? (rnd 2)))
      (pick (int-atoms scope))
      (case (rnd 4)
        [(0 1) (format "(~a ~a ~a)" (int (sub1 depth) scope) (pick '("+" "-" "*")) (int 0 scope))]
        [else
         (define-values (name list-text inside) (loop scope))
         (if (zero? (rnd 2))
             (format "SUM(~a IN ~a: ~a)" name list-text (int 0 inside))
             (format "SUM(~a IN ~a WHERE ~a: ~a)" name list-text (condition 0 inside) (int 0 inside)))])))

(define (loop scope)
  (define name (fresh scope))
  (define choices
    (append '(("xs" . int) ("xs" . int) ("items" . item) ("orders" . order))
            (for/list ([o (bound scope 'order)]) (cons (string-append o ".parts") 'part))
            (for/list ([o (bound scope 'order)]) (cons (string-append o ".parts") 'part))))
  (define c (pick choices))
  (values name (car c) (cons (cons name (cdr c)) scope)))

(define (atom scope)
  (define op (pick '("==" "!=" "<" "<=" ">" ">=")))
  (define items (bound scope 'item))
  (case (rnd (if (null? items) 16 19))
    [(0 1 2 3 4) (format "~a ~a ~a" (int 1 scope) op (int 0 scope))]
    [(5) (format "d ~a ~a" op (pick '("0.5" "1" "n" "n * 0.5" "d * d")))]
    [(6) (pick '("b" "b == true" "b != false"))]
    [(7) (format "s ~a ~a" (pick '("==" "!=")) (pick '("\"a\"" "\"ab\"" "e" "\"\"")))]
    [(8) (pick '("e == \"a\"" "e != \"b\"" "e IN {\"a\"}"))]
    [(9) (format "s MATCHES ~s" (pick '("a*" "[^a]*" "a.|b" "(ab?){1,2}" ".+")))]
    [(10) (pick '("m IS NULL" "m IS NOT NULL" "o IS PRESENT" "o IS MISSING" "u IS NULL" "card IS NULL"))]
    [(11) (format "(~a AND ~a ~a ~a)" "m IS NOT NULL" "m" op (int 0 scope))]
    [(12) (format "(o IS PRESENT AND o ~a ~a)" op (int 0 scope))]
    [(13) (pick (list (format "(u IS NOT NULL AND u ~a t)" op) "t == t"
                      "(card IS NOT NULL AND card.x IS MISSING)"
                      "(card IS NOT NULL AND card.x IS PRESENT AND card.x IS NULL)"
                      (format "(card IS NOT NULL AND card.w ~a n)" op)))]
    [(14) (pick '("EXACTLY ONE OF {m, card}" "EXACTLY ONE OF {m, o, u}" "n IN {0, 1.5}" "d IN {0, 0.5}"))]
    [(15) (format "(tags IS PRESENT AND (FOR EACH ~a IN tags: ~a MATCHES \"a.?\"))" (fresh scope) (fresh scope))]
    [(16) (format "~a.p ~a ~a.q" (pick items) op (pick items))]
    [(17) (format "(~a.r IS NOT NULL AND ~a.r ~a 1)" (car items) (car items) op)]
    [else (format "~a.r IS NULL" (pick items))]))

;; An operand of AND, OR and NOT.
(define (condition depth scope)
  (if (zero? depth)
      (atom scope)
      (case (rnd 7)
        [(0) (format "(~a AND ~a)" (condition (sub1 depth) scope) (condition (sub1 depth) scope))]
        [(1) (format "(~a OR ~a)" (condition (sub1 depth) scope) (condition (sub1 depth) scope))]
        [(2) (format "NOT (~a)" (condition (sub1 depth) scope))]
        [(3 4) (format "(~a)" (statement (sub1 depth) scope))]
        [else (atom scope)])))

;; A whole rule, or the body of a FOR EACH or THEN.
(define (statement depth scope)
  (case (if (zero? depth) 9 (rnd 8))
    [(0) (format "IF ~a THEN ~a" (condition (sub1 depth) scope) (statement (sub1 depth) scope))]
    [(1 2 3 4)
     (define-values (name list-text inside) (loop scope))
     (format "FOR EACH ~a IN ~a: ~a" name list-text (statement (sub1 depth) inside))]
    [(5) (format "~a AND ~a" (condition (sub1 depth) scope) (condition (sub1 depth) scope))]
    [else (condition (max 0 (sub1 depth)) scope)]))

;; -> the contract and its text
(define (random-contract rules)
  (define text (contract-text 1 rules ""))
  (values (car (program_contracts (read-text (string-append "#lang covenant\n" text)))) text))

(define (contract-text version rules more #:fields [fields fields] #:closed? [closed? #f])
  (define texts (if (number? rules) (for/list ([_ rules]) (statement (rnd 4) '())) rules))
  (string-append (if closed? "closed " "") (format "contract T v~a:\n  fields:\n" version) fields more
                 (if (null? texts) "" "\n  rules:\n")
                 (string-append* (for/list ([r texts]) (format "    ~a\n" r)))))

;; Two versions without a migration: v2 has some other types, and rules that
;; often follow from v1's. -> the program and its text
(define (random-versions)
  (define others
    '(("    n: int\n" . "    n: decimal\n") ("m: int?" . "m: int") ("optional o" . "o") ("d: decimal" . "d: int")
      ("e: enum {\"a\", \"b\"}" . "e: enum {\"a\", \"b\", \"c\"}") ("s: string" . "s: enum {\"a\", \"ab\", \"\"}")
      ("\"-05:00\")?" . "\"-05:00\")") ("bare: list" . "bare: list(int)") ("xs: list(int)" . "xs: list(decimal)")
      ("optional x: string?" . "optional x: string")))
  (define changed
    (for/fold ([f fields]) ([o others] #:when (zero? (rnd 12))) (string-replace f (car o) (cdr o))))
  (define old (for/list ([_ 2]) (statement (rnd 4) '())))
  (define new
    (pick (list (list (car old)) (reverse old) (list (format "(~a) OR ~a" (cadr old) (condition 1 '())))
                (list (statement (rnd 4) '())))))
  (define text
    (string-append "#lang covenant\n" (contract-text 1 old "" #:closed? (zero? (rnd 2)))
                   (contract-text 2 new "" #:fields changed #:closed? (zero? (rnd 4)))))
  ;; A rule may not fit the changed types; then another try.
  (define program (with-handlers ([exn:fail:user? (lambda (_) #f)]) (read-text text)))
  (if program (values program text) (random-versions)))

;; The same two contracts as a producer and a consumer. -> the program and its text
(define (random-connection)
  (define-values (_ versions) (random-versions))
  (define text (string-append (string-replace versions "contract T v2:" "contract U v1:")
                              "connect T v1 -> U v1\n"))
  (values (read-text text) text))

(define (read-text text)
  (define file (make-temporary-file "covenant-random-~a.rhm"))
  (display-to-file text file #:exists 'truncate)
  (define program (parse_program (read_file file "t.rhm")))
  (delete-file file)
  (check_program program)
  program)

;; ----- random migrations -----
;; v2 has the fields of v1 and an optional `extra`, and its own rules. The
;; migration assigns some of the fields. Every value has the right type, but
;; may be null, missing or outside the enum where v2 does not allow it.
;; -> the program and its text
(define (random-migration old-rules new-rules)
  (define names '("n" "k" "m" "o" "d" "b" "s" "e" "t" "u" "card" "tags" "xs" "items" "orders" "extra"))
  (define assigned (for/list ([n names] #:when (zero? (rnd 3))) n))
  (define removed (for/list ([n '("o" "tags" "m")] #:unless (member n assigned) #:when (zero? (rnd 12))) n))
  (define text
    (string-append "#lang covenant\n" (contract-text 1 old-rules "")
                   (contract-text 2 new-rules "    optional extra: int\n")
                   "migrate T v1 -> v2" (if (null? (append assigned removed)) "" ":") "\n"
                   (string-append* (for/list ([n assigned]) (format "  ~a = ~a\n" n (value n '() 2))))
                   (if (null? removed) "" (format "  remove {~a}\n" (string-join removed ", ")))))
  (values (read-text text) text))

;; A value for the field, in terms of v1.
(define (value name scope depth)
  (define (again [n name]) (value n scope (sub1 depth)))
  (define (either) (format "IF ~a THEN ~a ELSE ~a" (condition 1 scope) (again) (again)))
  (define (map-over list-text kind make)
    (define v (fresh scope))
    (format "MAP(~a IN ~a: ~a)" v list-text (make (cons (cons v kind) scope))))
  (if (and (positive? depth) (zero? (rnd 4)))
      (either)
      (case name
        [("n" "k" "extra") (int 1 scope)]
        [("m") (pick (list "m" "null" (int 1 scope) "o"))]
        [("o") (pick (list "o" (int 1 scope) (int 1 scope)))]
        [("d") (pick (list "d * 0.5" "d" (int 0 scope) "d - 1"))]
        [("b") (condition 1 scope)]
        [("s") (pick '("s" "e" "\"a\"" "\"ab\"" "\"\""))]
        [("e") (pick '("e" "\"a\"" "\"b\"" "e"))]
        [("t") "t"]
        [("u") (pick '("u" "t" "null"))]
        [("card") (pick (list "card" "null" (format "{w: ~a}" (int 1 scope))
                              (format "{w: ~a, x: ~a}" (int 0 scope) (pick '("s" "null" "\"a\"")))))]
        [("tags") (pick (list "tags" "[]" "[s, \"a\"]" (map-over "items" 'item (lambda (_) "\"ab\""))))]
        [("xs") (pick (list "xs" (format "[~a]" (int 1 scope)) (format "[~a, ~a]" (int 0 scope) (int 0 scope))
                            (map-over "xs" 'int (lambda (s) (value "n" s (sub1 depth))))
                            (map-over "items" 'item (lambda (s) (value "n" s (sub1 depth))))))]
        [("items")
         (define (item s) (format "{q: ~a, p: ~a, r: ~a}" (value "n" s 0) (value "d" s 0) (value "m" s (sub1 depth))))
         (pick (list "items" (map-over "items" 'item item) (map-over "xs" 'int item) (format "[~a]" (item scope))
                     (format "[~a, ~a]" (item scope) (item scope))))]
        [("orders")
         (define (order parts)
           (lambda (s) (format "{c: ~a, parts: ~a}" (value "n" s 0) (parts s))))
         (define (part s) (format "{q: ~a}" (value "n" s 0)))
         (define (inner s)
           (define v (fresh s))
           (format "MAP(~a IN ~a.parts: ~a)" v (car (car s)) (part (cons (cons v 'part) s))))
         (pick (list "orders" (map-over "orders" 'order (order (lambda (s) (string-append (car (car s)) ".parts"))))
                     (map-over "orders" 'order (order inner))
                     (map-over "orders" 'order
                               (order (lambda (s) (format "IF ~a THEN ~a ELSE [~a]" (condition 0 s) (inner s) (part s)))))
                     (map-over "items" 'item (order (lambda (s) (format "[~a, ~a]" (part s) (part s)))))))])))

(define (random-list make) (string-append "[" (string-join (for/list ([_ (pick '(0 1 1 2 2 3 4 5))]) (make)) ", ") "]"))
(define (small) (number->string (- (rnd 4) 1)))
(define (or-null make) (if (zero? (rnd 3)) "null" (make)))
(define (object . members)
  (string-append "{" (string-join (for/list ([m members] #:when (cdr m)) (format "~s: ~a" (car m) (cdr m))) ", ") "}"))
(define (text) (pick '("\"\"" "\"a\"" "\"ab\"" "\"b\"" "\"aa\"" "\"a\\n\"" "\"é\"")))
(define (time) (pick '("\"2026-01-01T00:00:00Z\"" "\"2025-12-31T19:00:00-05:00\"" "\"2026-01-01T00:00:00.5Z\"")))
(define (sometimes make) (and (positive? (rnd 3)) (make)))

(define (random-payload #:undeclared? [undeclared? #f])
  ;; Lists of equal elements make FOR EACH and SUM rules hold more often.
  (define same (small))
  (define (often-same) (if (zero? (rnd 2)) same (small)))
  (json_read_string
   (object (cons "n" (small)) (cons "k" (small)) (cons "m" (or-null small)) (cons "o" (sometimes small))
           (cons "d" (pick '("0.5" "1" "0" "-0.25" "1.5"))) (cons "b" (pick '("true" "false")))
           (cons "s" (text)) (cons "e" (pick '("\"a\"" "\"b\""))) (cons "t" (time))
           (cons "u" (or-null (lambda () (pick '("\"2026-01-01T00:00:00Z\"" "\"2025-12-31T19:00:00\"")))))
           (cons "bare" (random-list small))
           ;; Not declared in v1.
           (cons "extra" (and undeclared? (zero? (rnd 3)) (pick '("1" "\"x\"" "null"))))
           (cons "card" (or-null (lambda () (object (cons "w" (small))
                                                    (cons "x" (sometimes (lambda () (or-null text))))))))
           (cons "tags" (sometimes (lambda () (random-list text))))
           (cons "xs" (random-list often-same))
           (cons "items" (random-list (lambda () (object (cons "q" (often-same))
                                                         (cons "p" (pick '("0.5" "1" "0")))
                                                         (cons "r" (or-null small))))))
           (cons "orders" (random-list
                           (lambda () (object (cons "c" (often-same))
                                              (cons "parts" (random-list
                                                             (lambda () (object (cons "q" (often-same)))))))))))
   "payload"))

(define (longest-list node)
  (cond
    [(json-object? node) (apply max 0 (map (lambda (m) (longest-list (json-member-value m))) (json-object-members node)))]
    ;; The rules can only COUNT the plain list, whose length is exact.
    [(json-list? node) (apply max (length (json-list-items node)) (map longest-list (json-list-items node)))]
    [else 0]))
