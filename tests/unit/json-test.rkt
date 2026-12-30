#lang racket/base

;; Tests for covenant/json.rkt that don't fit the file format of tests/json/.

(require rackunit racket/file racket/list covenant/json)

(define (read-text text) (json_read_string text "t.json"))
(define (read-bytes-file bytes)
  (define f (make-temporary-file "covenant-json-~a.json"))
  (dynamic-wind
   void
   (lambda ()
     (call-with-output-file f #:exists 'truncate (lambda (out) (write-bytes bytes out)))
     (json_read_file f "t.json"))
   (lambda () (delete-file f))))

;; ----- number text and key positions -----

(let ([n (read-text "12.340")])
  (check-equal? (json-number-value n) 617/50)
  (check-equal? (json-number-text n) "12.340"))

(let ([members (json-object-members (read-text "{\"a\": 1,\n  \"b\": 2}"))])
  (check-equal? (for/list ([m (in-list members)])
                  (list (json-member-key m) (json-member-line m) (json-member-col m)))
                '(("a" 1 2) ("b" 2 3))))

;; ----- strings and keys as written -----

(let* ([m (car (json-object-members (read-text "{\"\\u0061\": \"b\\n\\u0063\"}")))]
       [v (json-member-value m)])
  (check-equal? (list (json-member-key m) (json-member-text m)) '("a" "\"\\u0061\""))
  (check-equal? (list (json-string-value v) (json-string-text v)) '("b\nc" "\"b\\n\\u0063\"")))

;; ----- encoding -----

(check-exn #rx"^t[.]json:1:3: invalid UTF-8$"
           (lambda () (read-bytes-file #"[\"\377\"]")))
(check-equal? (json_to_datum (read-bytes-file #"\"\357\277\275\"")) '(string "\uFFFD")
              "a real U+FFFD is not invalid UTF-8")
(let ([n (read-bytes-file #"\357\273\2771")])
  (check-equal? (json_to_datum n) '(number 1) "a byte-order mark is ignored")
  (check-equal? (json-node-col n) 1 "and takes no column"))

;; ----- deep nesting -----

(let* ([depth 10000]
       [tree (read-text (string-append (make-string depth #\[) (make-string depth #\])))])
  (check-equal? (let loop ([t tree] [n 1])
                  (define items (json-list-items t))
                  (if (null? items) n (loop (car items) (add1 n))))
                depth))

;; ----- random trees, written out and read back -----

(define seed 1730)
(random-seed seed)

(define alphabet "ab\"\\/\n\té😀 {}[]:,")
(define (random-text)
  (build-string (random 6)
                (lambda (_) (string-ref alphabet (random (string-length alphabet))))))
(define (random-datum depth)
  (case (random (if (zero? depth) 4 6))
    [(0) 'null]
    [(1) (list 'bool (zero? (random 2)))]
    [(2) (list 'number (/ (- (random 2000001) 1000000) (expt 10 (random 6))))]
    [(3) (list 'string (random-text))]
    [(4) (cons 'list (for/list ([_ (in-range (random 5))]) (random-datum (sub1 depth))))]
    [else (cons 'object
                (for/list ([key (in-list (remove-duplicates
                                          (for/list ([_ (in-range (random 5))]) (random-text))))])
                  (list key (random-datum (sub1 depth)))))]))

(define (write-string* s)
  (apply string-append
         (append '("\"")
                 (for/list ([c (in-string s)])
                   (case c
                     [(#\") "\\\""] [(#\\) "\\\\"] [(#\newline) "\\n"] [(#\tab) "\\t"]
                     [else (string c)]))
                 '("\""))))
;; Written as an integer with an exponent, which is exact.
(define (write-number n) (format "~ae-5" (* n 100000)))
(define (space) (list-ref '("" " " "\n" "\t" "\r\n") (random 5)))
(define (write-datum d)
  (define (items open close strings)
    (string-append open (space)
                   (apply string-append (add-between strings (string-append (space) "," (space))))
                   (space) close))
  (cond
    [(eq? d 'null) "null"]
    [else
     (case (car d)
       [(bool) (if (cadr d) "true" "false")]
       [(number) (write-number (cadr d))]
       [(string) (write-string* (cadr d))]
       [(list) (items "[" "]" (map write-datum (cdr d)))]
       [else (items "{" "}" (for/list ([m (in-list (cdr d))])
                              (string-append (write-string* (car m)) (space) ":" (space)
                                             (write-datum (cadr m)))))])]))

(for ([_ (in-range 500)])
  (define d (random-datum 4))
  (define text (write-datum d))
  (check-equal? (json_to_datum (read-text text)) d (format "seed ~a: ~s" seed text)))
