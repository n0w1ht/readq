;;; readq-evince-test.el --- Tests for reading PDFs in Evince -*- lexical-binding: t; -*-

;; Run with:
;;   emacs -Q --batch -L . -L test -l test/readq-evince-test.el \
;;     -f ert-run-tests-batch-and-exit
;;
;; Evince is played by test/fake-evince.sh.  The page Evince remembers
;; and whether the PDF is still open in it are played by the tests.

;;; Code:

(require 'ert)
(require 'org)
(require 'readq)
(require 'readq-test)
(require 'readq-extract-test)
(require 'readq-sumatra-test)

(defconst readq-evtest--dir
  (file-name-directory (or load-file-name buffer-file-name)))

(defvar readq-evtest--page nil
  "The page the fake Evince remembers, or nil.")

(defvar readq-evtest--open nil
  "Non-nil while the PDF is open in a window of the fake Evince.")

(defmacro readq-evtest--with-evince (vars &rest body)
  "Run BODY with an empty database and the fake Evince.
VARS are extra environment settings for it, such as
\"FAKE_EVINCE_SLEEP=30\".  In BODY, `log' is the file of its arguments."
  (declare (indent 1))
  `(readq-xtest--with-db
     (let* ((log (expand-file-name "evince.log" readq-test--dir))
            (readq-evince-program (expand-file-name "fake-evince.sh" readq-evtest--dir))
            (readq-sumatra-poll-interval 0.2)
            (readq-evtest--page nil)
            (readq-evtest--open nil)
            (process-environment (append (list (concat "FAKE_EVINCE_LOG=" log))
                                         ,vars process-environment)))
       (ignore log)
       (cl-letf (((symbol-function 'readq--evince-page) (lambda (_file) readq-evtest--page))
                 ((symbol-function 'readq--evince-open-p) (lambda (_file) readq-evtest--open)))
         (unwind-protect (progn ,@body)
           (dolist (proc (process-list))
             (when (string-prefix-p "readq-evince" (process-name proc))
               (delete-process proc)))
           (setq readq--external-session nil)
           (when readq--sumatra-timer
             (cancel-timer readq--sumatra-timer)
             (setq readq--sumatra-timer nil)))))))

(defun readq-evtest--book (name &optional pages)
  "Add a PDF NAME of PAGES pages (default 200) read in Evince."
  (let ((book (readq-add-book (readq-test--touch name) 10)))
    (readq--put book :total (or pages 200))
    (readq-set-viewer book 'evince)
    book))

;;;; Asking Evince

(ert-deftest readq-evtest-info ()
  ;; gio prints the URI, then the page Evince remembers, from 0.
  (readq-test--with-db
    (let* ((bin (make-temp-file "gio" t))
           (gio (expand-file-name "gio" bin))
           (exec-path (cons bin exec-path))
           (file (readq-test--touch "my book.pdf")))
      (with-temp-file gio
        (insert "#!/bin/sh\necho 'uri: file:///books/my%20book.pdf'\n"
                "echo 'local path: /books/my book.pdf'\necho 'attributes:'\n"
                "[ -n \"$PAGE\" ] && echo \"  metadata::evince::page: $PAGE\"\nexit 0\n"))
      (set-file-modes gio #o755)
      (let ((process-environment (cons "PAGE=41" process-environment)))
        (should (equal (readq--evince-info file) '("file:///books/my%20book.pdf" . 42)))
        (should (= (readq--evince-page file) 42)))
      ;; Never opened in Evince: no page yet.
      (let ((process-environment (cons "PAGE=" process-environment)))
        (should (equal (readq--evince-info file) '("file:///books/my%20book.pdf"))))
      (delete-directory bin t))))

(ert-deftest readq-evtest-viewer ()
  (readq-xtest--with-db
    (let ((book (readq-add-book (readq-test--touch "a.pdf") 10))
          (comic (readq-add-book (readq-test--touch "a.cbz") 10))
          (epub (readq-add-book (readq-test--touch "a.epub") 10)))
      (readq-set-viewer book 'evince)
      (should (eq (readq--viewer book) 'evince))
      (should (readq--external-viewer-p book))
      (should (equal (readq--kind book) "evince"))
      (let ((readq-default-pdf-viewer 'evince)
            (readq-default-comic-viewer 'evince))
        (should (eq (readq--viewer (readq-add-book (readq-test--touch "b.pdf") 10)) 'evince))
        (should (eq (readq--viewer comic) 'evince))
        (should-not (readq--external-viewer-p epub))))))

;;;; Sessions

(ert-deftest readq-evtest-closing-saves-the-page ()
  (readq-evtest--with-evince '("FAKE_EVINCE_SLEEP=0.5")
    (let ((book (readq-evtest--book "my book.pdf")))
      (readq--put book :page 12)
      (with-temp-buffer (readq-open book))
      (should (equal (plist-get readq--external-session :id) (readq--get book :id)))
      (should (eq (plist-get readq--external-session :viewer) 'evince))
      (should (readq-sutest--wait (lambda () (readq-sutest--log log))))
      (should (equal (readq-sutest--log log)
                     (list (concat "--page-index=12 "
                                   (expand-file-name (readq--get book :file))))))
      (setq readq-evtest--page 40)
      ;; Closing Evince ends the session without asking anything.
      (cl-letf (((symbol-function 'read-number) (lambda (&rest _) (error "Asked")))
                ((symbol-function 'y-or-n-p) (lambda (&rest _) (error "Asked"))))
        (should (readq-sutest--wait (lambda () (null readq--external-session)))))
      (should (= (readq--get book :page) 40))
      (should (= (readq--get book :progress) 0.2))
      (should (= (readq--get book :sessions) 1))
      (should-not readq--sumatra-timer)
      ;; The next session starts there.
      (with-temp-buffer (readq-open book))
      (should (readq-sutest--wait (lambda () (= (length (readq-sutest--log log)) 2))))
      (should (string-prefix-p "--page-index=40 " (cadr (readq-sutest--log log)))))))

(ert-deftest readq-evtest-window-already-open ()
  ;; The PDF is open in Evince already: the document goes to that
  ;; window, and the process readq started ends at once.
  (readq-evtest--with-evince nil
    (let ((book (readq-evtest--book "book.pdf")))
      (setq readq-evtest--open t
            readq-evtest--page 5)
      (with-temp-buffer (readq-open book))
      (should (readq-sutest--wait
               (lambda () (not (process-live-p (plist-get readq--external-session :process))))))
      (accept-process-output nil 0.5)
      ;; The session goes on while that window shows the PDF.
      (should readq--external-session)
      (setq readq-evtest--page 50
            readq-evtest--open nil)
      (should (readq-sutest--wait (lambda () (null readq--external-session))))
      (should (= (readq--get book :page) 50)))))

(ert-deftest readq-evtest-next-while-open ()
  ;; Evince saves the page as you turn pages, so `readq-next' takes it
  ;; while the PDF is still open, without asking.
  (readq-evtest--with-evince '("FAKE_EVINCE_SLEEP=30")
    (let ((book (readq-evtest--book "book.pdf"))
          (other (readq-add-book (readq-test--touch "next.pdf") 20)))
      (with-temp-buffer (readq-open book))
      (setq readq-evtest--open t
            readq-evtest--page 77)
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) (error "Asked")))
                ((symbol-function 'read-number) (lambda (&rest _) (error "Asked for the page")))
                ((symbol-function 'readq-open) (lambda (b) (should (eq b other)) t)))
        (with-temp-buffer (readq-next)))
      (should-not readq--external-session)
      (should (= (readq--get book :page) 77)))))

(ert-deftest readq-evtest-page-typed-when-unknown ()
  ;; A file Evince keeps no metadata for: readq asks for the page.
  (readq-evtest--with-evince '("FAKE_EVINCE_SLEEP=30")
    (let ((book (readq-evtest--book "book.pdf")))
      (with-temp-buffer (readq-open book))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) (error "Asked to close it")))
                ((symbol-function 'read-number) (lambda (&rest _) 33)))
        (should (eq (with-temp-buffer (readq-finish-session)) book)))
      (should (= (readq--get book :page) 33)))))

(ert-deftest readq-evtest-section ()
  (readq-evtest--with-evince nil
    (let* ((book (readq-evtest--book "ok.pdf"))
           (section (readq-add-section book "Ch" 10 19 5)))
      (setq readq-evtest--page 14)
      (with-temp-buffer (readq-open section))
      (should (readq-sutest--wait (lambda () (null readq--external-session))))
      (should (string-prefix-p "--page-index=10 " (car (readq-sutest--log log))))
      (should (= (readq--get section :page) 14))
      (should (= (readq--get section :progress) 0.5))
      (should-not (readq--get book :page)))))

(ert-deftest readq-evtest-goto-source ()
  (readq-evtest--with-evince nil
    (let* ((book (readq-evtest--book "book.pdf"))
           (x (readq--create-extract book "a passage" :page 77))
           launched)
      (cl-letf (((symbol-function 'call-process)
                 (lambda (program _in dest _display &rest args)
                   (should (eq dest 0))
                   (push (cons program args) launched)
                   0)))
        (readq-goto-source x))
      ;; Shown in Evince, without starting a session.
      (should (equal (car launched)
                     (list readq-evince-program "--page-index=77"
                           (expand-file-name (readq--get book :file)))))
      (should-not readq--external-session))))

(provide 'readq-evince-test)
;;; readq-evince-test.el ends here
