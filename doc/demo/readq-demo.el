;;; readq-demo.el --- the GIF at the top of the README  -*- lexical-binding: t; -*-

;; Recorded with framecast (github.com/n0w1ht/framecast), which runs it in
;; an Emacs of its own with a temporary home: your queue is never read.
;;   M-x framecast-record RET doc/demo/readq-demo.el
;; or
;;   emacs -Q --batch -l framecast.el -f framecast-batch-record doc/demo/readq-demo.el
;;
;; The books are in books/: the EPUB is made with
;;   pandoc how-memory-works.md --epub-title-page=false -o how-memory-works.epub
;; and the PDF by printing renal-physiology.html from a browser.  The
;; recording comes from the test fixtures.

(framecast-use-packages "~/.emacs.d/lisp/readq" "~/.emacs.d/lisp/card-export"
                       "~/.emacs.d/lisp/readq-comic")
(setq load-prefer-newer t
      readq-db-file "~/notes/readq.eld"
      readq-extracts-directory "~/notes/"
      denote-directory "~/notes/")
(make-directory "~/notes/" t)
(require 'readq)
(readq-mode 1)
(keymap-global-set "C-c r" 'readq-command-map)
(require 'nov)
(add-to-list 'auto-mode-alist '("\\.epub\\'" . nov-mode))
(setq nov-text-width 72)
(add-hook 'org-mode-hook #'visual-line-mode)

(defun readq-demo-book (file prio title &rest props)
  "Add FILE from books/ with PRIO and TITLE, then set PROPS."
  (let ((b (readq-add-book (framecast-file (concat "books/" file)) prio title)))
    (while props (readq--put b (pop props) (pop props)))
    b))

(defun readq-demo-setup ()
  "A queue of four books, read for a while, and one extract due today."
  (let ((memory (readq-demo-book "how-memory-works.epub" 5 "How Memory Works"
                                 :sessions 6 :seconds 4100 :progress 0.31))
        (today (readq--today)))
    (readq-demo-book "renal-physiology.pdf" 10 "Renal Physiology"
                     :sessions 11 :seconds 9800 :progress 0.61 :due (readq--date-in 1))
    (copy-file (expand-file-name "test/fixtures/lecture.opus"
                                 (framecast-real-file "~/.emacs.d/lisp/readq"))
               "~/lecture-12-acid-base.opus")
    (let ((b (readq-add-book (expand-file-name "~/lecture-12-acid-base.opus") 15
                             "Lecture 12: Acid-base")))
      (readq--put b :sessions 2) (readq--put b :seconds 1500)
      (readq--put b :progress 0.30) (readq--put b :due (readq--date-in 3)))
    (readq-demo-book "krebs-cycle.org" 30 "The Krebs Cycle"
                     :sessions 1 :seconds 600 :progress 0.10 :due (readq--date-in 6))
    ;; An extract made in an earlier session, due today.
    (readq-open memory)
    (let ((i 0))
      (while (progn (nov-goto-document i)
                    (goto-char (point-min))
                    (not (search-forward "Ebbinghaus" nil t)))
        (cl-incf i)))
    (goto-char (point-min))
    (framecast-find "The curve is not fixed" t)
    (push-mark (point) t t)
    (framecast-find "than before.")
    (let ((x (readq-extract)))
      (readq--put x :priority 8)
      (readq--put x :due today))
    (deactivate-mark)
    (readq--finish-book-session nil)
    (readq--put memory :due today)
    (dolist (b (buffer-list))
      (when (or (buffer-file-name b)
                (with-current-buffer b (derived-mode-p 'nov-mode)))
        (kill-buffer b)))
    (readq--save)
    (switch-to-buffer "*scratch*")
    (delete-other-windows)
    (framecast-clear)))

(framecast (:output "../readq-demo.gif" :title "readq" :columns 112 :lines 26)
  (readq-demo-setup)
  (framecast-key "C-c r l" 3.0)
  (framecast-key "C-c r n" 1.8)
  (framecast-clear)
  (goto-char (point-min))
  (framecast-find "Memory decays fastest" t)
  (recenter 6)
  (framecast-shot 0.6)
  (framecast-select "Memory decays fastest right after learning, then levels off.")
  (framecast-shot 0.5)
  (framecast-key "C-c r e" 2.2)
  (framecast-key "C-c r n" 2.6)
  (framecast-key "C-c r l" 3.5))
