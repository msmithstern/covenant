#lang racket/base

;; The core notation of imports and of connections between them. (The core of
;; everything else is tested in programs/stage1/ok/, where nothing is imported.)

(require rackunit covenant/read racket/file
         (only-in (lib "covenant/parse.rhm") parse_program)
         (only-in (lib "covenant/core.rhm") core_datum))

(define file (make-temporary-file "covenant-core-~a.rhm"))
(display-lines-to-file
 '("#lang covenant"
   "connect Vendor.Order v3 -> Order v1"
   "import \"../vendor.rhm\" as Vendor"
   "contract Order v1:"
   "  fields:"
   "    n: int")
 file #:exists 'truncate)
(check-equal? (core_datum (parse_program (read_file file "t.rhm")))
              '(program
                (contract Order 1 open (fields (field n required int)) (rules))
                (import Vendor "../vendor.rhm")
                (connect (Vendor Order 3) (Order 1))))
(delete-file file)
