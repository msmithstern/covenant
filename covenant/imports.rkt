#lang racket/base

;; Finding and compiling imported files, for imports.rhm.
;;
;;   (path_beside file path)   `path`, as written in `file`, as a full path; #f
;;                             if it is not the path of an existing file
;;   (is_absolute path)
;;   (same_file a b)           whether two full paths are the same file, also
;;                             through links or a different case
;;   (file_name file)          "main.rhm"
;;   (compile_import file)     compiles the file, which runs all its checks

(require compiler/cm-accomplice)
(provide path_beside is_absolute same_file file_name compile_import)

(define (path_beside file path)
  (define-values (dir _name _d?) (split-path file))
  (and (path-string? path)
       (let ([full (simplify-path (build-path dir path))])
         (and (file-exists? full) full))))

(define (is_absolute path) (and (path-string? path) (absolute-path? path)))

;; A program that was never saved is no file, so it is not the same as any.
(define (same_file a b)
  (and (file-exists? a) (file-exists? b)
       (= (file-or-directory-identity a) (file-or-directory-identity b))))

(define (file_name file)
  (define-values (_dir name _d?) (split-path file))
  (string->immutable-string (path->string name)))

;; An error in the file stops here, and points into it. If it is already
;; compiled and has not changed, Racket does not check it again.
;;
;; The importing file must be checked again when this one changes. Racket
;; normally compares compiled files, and two versions of a contract compile to
;; the same (empty) module, so it would miss the change; `register-external-file`
;; makes it compare the text. `register-external-module` makes it also check
;; this file again when something that it imports has changed.
(define (compile_import file)
  (dynamic-require file (void))
  (register-external-module file)
  (register-external-file file))
