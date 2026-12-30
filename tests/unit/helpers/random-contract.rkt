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

(provide make-random random-contract random-payload longest-list setting)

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
  (define text
    (string-append "#lang covenant\ncontract T v1:\n  fields:\n" fields "\n  rules:\n"
                   (string-append* (for/list ([_ rules]) (format "    ~a\n" (statement (rnd 4) '()))))))
  (define file (make-temporary-file "covenant-random-~a.rhm"))
  (display-to-file text file #:exists 'truncate)
  (define program (parse_program (read_file file "t.rhm")))
  (delete-file file)
  (check_program program)
  (values (car (program_contracts program)) text))

(define (random-list make) (string-append "[" (string-join (for/list ([_ (pick '(0 1 1 2 2 3 4 5))]) (make)) ", ") "]"))
(define (small) (number->string (- (rnd 4) 1)))
(define (or-null make) (if (zero? (rnd 3)) "null" (make)))
(define (object . members)
  (string-append "{" (string-join (for/list ([m members] #:when (cdr m)) (format "~s: ~a" (car m) (cdr m))) ", ") "}"))
(define (text) (pick '("\"\"" "\"a\"" "\"ab\"" "\"b\"" "\"aa\"" "\"a\\n\"" "\"é\"")))
(define (time) (pick '("\"2026-01-01T00:00:00Z\"" "\"2025-12-31T19:00:00-05:00\"" "\"2026-01-01T00:00:00.5Z\"")))
(define (sometimes make) (and (positive? (rnd 3)) (make)))

(define (random-payload)
  ;; Lists of equal elements make FOR EACH and SUM rules hold more often.
  (define same (small))
  (define (often-same) (if (zero? (rnd 2)) same (small)))
  (json_read_string
   (object (cons "n" (small)) (cons "k" (small)) (cons "m" (or-null small)) (cons "o" (sometimes small))
           (cons "d" (pick '("0.5" "1" "0" "-0.25" "1.5"))) (cons "b" (pick '("true" "false")))
           (cons "s" (text)) (cons "e" (pick '("\"a\"" "\"b\""))) (cons "t" (time))
           (cons "u" (or-null (lambda () (pick '("\"2026-01-01T00:00:00Z\"" "\"2025-12-31T19:00:00\"")))))
           (cons "bare" (random-list small))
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
