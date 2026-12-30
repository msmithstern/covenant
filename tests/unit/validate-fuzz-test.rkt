#lang racket/base

;; Damages valid payloads at random and validates them. Each must be
;; accepted, or rejected with proper messages: "FILE:LINE:COL: message", at
;; places inside the payload, in order, without repeats. Anything else, such
;; as an internal Rhombus error, is a bug.
;;
;; The payloads are those in ok/ of every stage 2 contract. The damage is to
;; one or two values, keys or marks. COVENANT_FUZZ_SEED and
;; COVENANT_FUZZ_COUNT change the seed and the number per payload.

(require rackunit racket/file racket/list racket/string racket/runtime-path
         covenant/read covenant/json
         (only-in (lib "covenant/parse.rhm") parse_program)
         (only-in (lib "covenant/types.rhm") check_program)
         (only-in (lib "covenant/core.rhm") program_contracts)
         (only-in (lib "covenant/validate.rhm") problem_lines))

(define-runtime-path here ".")
(define (setting name default) (or (string->number (or (getenv name) "")) default))
(define seed (setting "COVENANT_FUZZ_SEED" 1730))
(define per-payload (setting "COVENANT_FUZZ_COUNT" 60))
(define generator (make-pseudo-random-generator))
(parameterize ([current-pseudo-random-generator generator]) (random-seed seed))
(define (pick xs) (list-ref xs (random (length xs) generator)))

(define (tokens text) (regexp-match* #px"\"(?:[^\"\\\\]|\\\\.)*\"|[-0-9.eE+]+|\\w+|\\s+|." text))
(define values-to-try
  '("null" "true" "0" "-1" "1.5" "1e3" "\"\"" "\"x\"" "{}" "[]" "[null]" "[{}]" "{\"x\": 1}"
    "\"2026-01-01T00:00:00Z\"" "\"2026-01-01T00:00:00\""))

(define (damage ts)
  (define solid (for/list ([t (in-list ts)] [i (in-naturals)] #:unless (regexp-match? #px"^\\s" t)) i))
  (define i (pick solid))
  ;; Values: not marks, and not keys (which have a `:` after them).
  (define value-places
    (for/list ([i (in-list solid)]
               #:when (regexp-match? #px"^[\"\\w-]" (list-ref ts i))
               #:unless (and (< (add1 i) (length ts)) (equal? (list-ref ts (add1 i)) ":")))
      i))
  (case (pick '(value value value value copy delete))
    [(value) (if (null? value-places) ts (list-set ts (pick value-places) (pick values-to-try)))]
    [(copy) (list-set ts i (list-ref ts (pick solid)))]
    [else (append (take ts i) (drop ts (add1 i)))]))

;; -> 'accepted, 'rejected or 'malformed, or a string saying what went wrong
(define (outcome contract text)
  (define tree
    (with-handlers ([exn:fail:user? (lambda (_) #f)]) (json_read_string text "p.json")))
  (cond
    [(not tree) 'malformed]
    [else
     (with-handlers ([exn:fail? (lambda (e) (string-append "crashed: " (exn-message e)))])
       (define lines (problem_lines contract tree "p.json"))
       (define places
         (for/list ([l (in-list lines)])
           (define m (regexp-match #px"^p[.]json:([1-9][0-9]*):([1-9][0-9]*): \\S.*$" l))
           (and m (list (string->number (cadr m)) (string->number (caddr m))))))
       (define file-lines (string-split text "\n" #:trim? #f))
       (define (inside? p)
         (and p (<= (car p) (length file-lines))
              (<= (cadr p) (string-length (list-ref file-lines (sub1 (car p)))))))
       (define (before? a b)
         (or (< (car a) (car b)) (and (= (car a) (car b)) (<= (cadr a) (cadr b)))))
       (cond
         [(null? lines) 'accepted]
         [(not (andmap inside? places)) (format "a bad position in: ~s" lines)]
         [(not (for/and ([a (in-list places)] [b (in-list (cdr places))]) (before? a b)))
          (format "not in order: ~s" lines)]
         [(check-duplicates lines) (format "repeated: ~s" lines)]
         [else 'rejected]))]))

(define counts (make-hash))
(for* ([dir '("../programs/stage2" "../spec/programs/stage2")]
       [folder (directory-list (build-path here dir) #:build? #t)]
       #:when (directory-exists? (build-path folder "ok")))
  (define program (parse_program (read_file (build-path folder "contract.rhm") "contract.rhm")))
  (check_program program)
  (define contract (car (program_contracts program)))
  (for ([f (directory-list (build-path folder "ok") #:build? #t)]
        #:when (regexp-match? #rx"[.]json$" (path->string f)))
    (define original (tokens (file->string f)))
    (for ([_ (in-range per-payload)])
      (define once (damage original))
      (define text (string-append* (if (zero? (random 2 generator)) once (damage once))))
      (define result (outcome contract text))
      (if (string? result)
          (fail (format "~a\nseed ~a, ~a:\n~a" result seed f text))
          (hash-update! counts result add1 0)))))

;; The damage must reach the validator, and not only break the JSON.
(check-true (> (hash-ref counts 'rejected 0) (* 5 per-payload)) (format "~a" counts))
(check-true (> (hash-ref counts 'accepted 0) per-payload) (format "~a" counts))
