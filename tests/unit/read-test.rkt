#lang racket/base

;; `read_file` must close the file when it reports an error. It once did
;; not, and checking many bad programs in one process ran out of open files.

(require rackunit racket/file covenant/read)

(define (open-files) (length (directory-list "/dev/fd")))

(define file (make-temporary-file "covenant-read-~a.rhm"))
(for ([text '("#lang covenant\n(x\n"      ; a Shrubbery error
              "#lang other\n"             ; not a Covenant file
              "#lang covenant\nx\n")])    ; no error
  (display-to-file text file #:exists 'truncate)
  (define before (open-files))
  (for ([_ 20])
    (with-handlers ([exn:fail:user? void]) (read_file file "f.rhm")))
  (check-equal? (open-files) before text))
(delete-file file)
