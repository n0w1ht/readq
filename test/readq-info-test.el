;;; readq-info-test.el --- Tests for Info manuals as books -*- lexical-binding: t; -*-

;; Run with:
;;   emacs -Q --batch -L . -L test -l test/readq-info-test.el \
;;     -f ert-run-tests-batch-and-exit

;;; Code:

(require 'ert)
(require 'info)
(require 'readq)
(require 'readq-test)
(require 'readq-extract-test)
(require 'readq-formats-test)

(defconst readq-itest--nodes
  '(("Top" . "File: heart.info,  Node: Top,  Next: One,  Up: (dir)\n\n\
The heart\n*********\n\nThis manual is about the heart.\n\n\
* Menu:\n\n* One::  What the heart is.\n* Two::  Where it is.\n\n")
    ("One" . "File: heart.info,  Node: One,  Next: Two,  Prev: Top,  Up: Top\n\n\
1 One\n*****\n\nThe heart is a muscular organ that pumps blood through the\n\
blood vessels of the circulatory system.\n\n")
    ("Two" . "File: heart.info,  Node: Two,  Prev: One,  Up: Top\n\n\
2 Two\n*****\n\nIn humans, the heart is located between the lungs, in the\n\
middle compartment of the chest, called the mediastinum.\n\n"))
  "The nodes of a small Info manual, as (NAME . TEXT).")

(defun readq-itest--manual-of (nodes)
  "Return the text of an Info manual of NODES, a list of (NAME . TEXT).
It is laid out as makeinfo does, with a tag table giving where each
node starts."
  (let ((text "This is heart.info, written by hand for readq's tests.\n\n")
        (tags ""))
    (dolist (node nodes)
      (setq tags (concat tags (format "Node: %s\177%d\n" (car node) (length text))))
      (setq text (concat text "\^_\n" (cdr node))))
    (concat text "\^_\nTag Table:\n" tags "\^_\nEnd Tag Table\n")))

(defconst readq-itest--manual (readq-itest--manual-of readq-itest--nodes)
  "A small Info manual of three nodes.")

(defmacro readq-itest--with-manual (&rest body)
  "Run BODY with `file', a queued Info manual, and `book', its book."
  (declare (indent 0))
  `(readq-ftest--with-db
     (let* ((file (readq-ftest--write "info/heart.info" readq-itest--manual))
            (book (readq-add-book file 20 "The heart"))
            (transient-mark-mode t))
       (unwind-protect (progn ,@body)
         (dolist (b (buffer-list))
           (when (with-current-buffer b (derived-mode-p 'Info-mode))
             (kill-buffer b)))))))

(defun readq-itest--select (from to)
  "Select from regexp FROM to the end of regexp TO."
  (goto-char (point-min))
  (re-search-forward from)
  (set-mark (match-beginning 0))
  (re-search-forward to)
  (activate-mark))

(ert-deftest readq-itest-format ()
  (should (eq (readq--format "/usr/share/info/emacs.info.gz") 'info))
  (should (eq (readq--format "/usr/share/info/eintr.info") 'info))
  (should (eq (readq--format "/tmp/notes.org") 'text)))

(ert-deftest readq-itest-read-and-come-back ()
  (readq-itest--with-manual
    (should (eq (readq--get book :format) 'info))
    (readq-open book)
    (should (derived-mode-p 'Info-mode))
    (should readq-book-mode)
    (should (eq (readq--buffer-book) book))
    (Info-goto-node "Two")
    (re-search-forward "located")
    (readq--record-position)
    (should (= (readq--get book :page) 2))
    (should (= (readq--get book :total) 3))
    (should (equal (readq--position-string book) "node 3/3"))
    ;; Closed and opened again: back in node Two, at the same place.
    (let ((pos (point)))
      (readq-finish-session)
      (kill-buffer (current-buffer))
      (readq-open book)
      (readq-ftest--run-timers)
      (should (equal Info-current-node "Two"))
      (should (= (point) pos)))))

(ert-deftest readq-itest-other-manual-is-not-the-book ()
  (readq-itest--with-manual
    (readq-open book)
    (Info-goto-node "Two")
    (readq--record-position)
    ;; Following a link to another manual leaves your place alone.
    (let ((other (readq-ftest--write "info/lungs.info"
                                     (replace-regexp-in-string
                                      "heart.info" "lungs.info" readq-itest--manual))))
      (Info-find-node other "One")
      (readq--record-position)
      (should (= (readq--get book :page) 2)))))

(ert-deftest readq-itest-highlight-and-extract ()
  (readq-itest--with-manual
    (readq-open book)
    (Info-goto-node "Two")
    (readq-itest--select "located between" "the lungs,")
    (readq-highlight)
    (let ((h (car (readq--get book :highlights))))
      (should (= (plist-get h :page) 2))
      ;; Its text is unfilled, as in an EPUB.
      (should (equal (plist-get h :text) "located between the lungs,")))
    (should (= (length (readq--marks)) 1))
    ;; In another node it is not shown, and not missing.
    (Info-goto-node "One")
    (should-not (readq--marks))
    (should-not readq--missing-marks)
    (readq-itest--select "muscular organ" "pumps blood")
    (let ((x (readq-extract)))
      (should (= (readq--get x :page) 1))
      (should (equal (readq--source-description book 1 (readq--get x :section))
                     "The heart, One")))
    (Info-goto-node "Two")
    (should (= (length (readq--marks)) 1))))

(ert-deftest readq-itest-add-manual ()
  (readq-ftest--with-db
    (let* ((dir (expand-file-name "info/" readq-test--dir))
           (Info-directory-list (list dir))
           (Info-additional-directory-list nil))
      (readq-ftest--write "info/heart.info" readq-itest--manual)
      (let ((book (readq-add-info-manual "heart" 30)))
        (should (eq (readq--get book :format) 'info))
        (should (equal (readq--get book :title) "The heart"))
        (should (readq--same-file-p (readq--get book :file)
                                    (readq--normalize-file
                                     (expand-file-name "heart.info" dir))))))))

(defconst readq-itest--chapters
  (readq-itest--manual-of
   '(("Top" . "File: heart.info,  Node: Top,  Next: One,  Up: (dir)\n\n\
The heart\n*********\n\n* Menu:\n\n* One::\n* Two::\n\n")
     ("One" . "File: heart.info,  Node: One,  Next: Two,  Prev: Top,  Up: Top\n\n\
1 One\n*****\n\nWhat the heart is.\n\n* Menu:\n\n* One A::\n\n")
     ("One A" . "File: heart.info,  Node: One A,  Up: One\n\n\
1.1 One A\n=========\n\nIt is a muscular organ.\n\n")
     ("Two" . "File: heart.info,  Node: Two,  Prev: One,  Up: Top\n\n\
2 Two\n*****\n\nIt lies between the lungs.\n\n")))
  "An Info manual of two chapters, the first with a section.")

(ert-deftest readq-itest-chapters ()
  (readq-ftest--with-db
    (let* ((file (readq-ftest--write "info/heart.info" readq-itest--chapters))
           (book (readq-add-book file 20 "The heart"))
           (outline (readq--book-outline book)))
      ;; Its nodes, nested by their Up pointers; Top is not a chapter.
      (should (equal (mapcar (lambda (e) (list (plist-get e :title) (plist-get e :depth)
                                               (plist-get e :start) (plist-get e :end)))
                             outline)
                     '(("One" 1 1 2) ("One A" 2 2 2) ("Two" 1 3 3))))
      ;; The list to choose from says where each is.
      (save-window-excursion
        (readq-add-sections book)
        (should (equal (aref (cadr (car (readq--sections-entries))) 3) "node 2–3"))
        (kill-buffer))
      (let ((section (readq--make-section book (car outline) 20)))
        (should (equal (readq--section-location section) "node 2–3"))
        ;; Read as an item of its own, from its first node.
        (unwind-protect
            (progn
              (readq-open section)
              (readq-ftest--run-timers)
              (should (equal Info-current-node "One"))
              (Info-goto-node "One A")
              (readq--record-position)
              (should (= (readq--get section :page) 2))
              (should (> (readq--get section :progress) 0.4))
              ;; The book's own place does not move.
              (should-not (readq--get book :page))
              (should (string-prefix-p "node 3 (2–3)" (readq--position-string section))))
          (dolist (b (buffer-list))
            (when (with-current-buffer b (derived-mode-p 'Info-mode))
              (kill-buffer b))))))))

(ert-deftest readq-itest-split-manual ()
  (readq-test--with-db
    ;; A big manual is split: its first file lists the others.
    (let ((main (readq-ftest--write
                 "info/big.info"
                 (concat "This is big.info.\n\n\^_\nIndirect:\nbig.info-1: 100\nbig.info-2: 200\n"
                         "\^_\nTag Table:\n(Indirect)\nNode: Top\177100\n"
                         "Ref: One-Footnote-1\177150\n\^_\nEnd Tag Table\n"))))
      (readq-ftest--write "info/big.info-1"
                          (concat "\^_\nFile: big.info,  Node: Top,  Next: One,  Up: (dir)\n\nTop.\n"
                                  "\^_\nFile: big.info,  Node: One,  Up: Top\n\nOne.\n"))
      (readq-ftest--write "info/big.info-2"
                          "\^_\nFile: big.info,  Node: Two,  Up: Top\n\nTwo.\n")
      (should (equal (readq--info-headers main)
                     '(("Top" . "(dir)") ("One" . "Top") ("Two" . "Top")))))))

(provide 'readq-info-test)
;;; readq-info-test.el ends here
