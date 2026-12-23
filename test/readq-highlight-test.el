;;; readq-highlight-test.el --- Highlights of extracts in books -*- lexical-binding: t; -*-

;; Run with:
;;   emacs -Q --batch -L . -L test -l test/readq-highlight-test.el \
;;     -f ert-run-tests-batch-and-exit
;;
;; The EPUB tests need nov.el and zip; the multi-region test needs
;; multi-region 0.2 on the load path.

;;; Code:

(require 'ert)
(require 'readq)
(require 'readq-test)
(require 'readq-extract-test)
(require 'readq-formats-test)
(require 'readq-sections-test)
(require 'multi-region nil t)

(defconst readq-htest--para1
  "The heart is a muscular organ that pumps blood through the blood vessels of the circulatory system.  Blood provides the body with oxygen and nutrients, as well as assisting in the removal of metabolic wastes.")

(defconst readq-htest--para2
  "In humans, the heart is approximately the size of a closed fist and is located between the lungs, in the middle compartment of the chest, called the mediastinum.")

(defmacro readq-htest--with-epub (&rest body)
  "Run BODY in a nov.el buffer of a queued EPUB with two paragraphs."
  (declare (indent 0))
  `(readq-xtest--with-db
     (let* ((nov-save-place-file nil)
            (auto-mode-alist (cons '("\\.epub\\'" . nov-mode) auto-mode-alist))
            (f (expand-file-name "heart.epub" readq-test--dir))
            (transient-mark-mode t))
       (readq-stest--make-epub f "3.0"
                               (list (concat readq-htest--para1 "</p><p>" readq-htest--para2))
                               '(("One" 1)))
       (let ((book (readq-add-book f 20)))
         (readq-mode 1)
         (readq-open book)
         (nov-goto-document 1)
         (unwind-protect (progn ,@body)
           (kill-buffer (current-buffer)))))))

(defun readq-htest--range (from to)
  "Return (BEG . END) of the text from regexp FROM to the end of regexp TO."
  (goto-char (point-min))
  (re-search-forward from)
  (let ((beg (match-beginning 0)))
    (re-search-forward to)
    (cons beg (point))))

(defun readq-htest--highlights ()
  "Return the (BEG . END) of readq's highlights in this buffer, in order."
  (sort (mapcar (lambda (o) (cons (overlay-start o) (overlay-end o)))
                (cl-remove-if-not (lambda (o) (overlay-get o 'readq-extract))
                                  (overlays-in (point-min) (point-max))))
        (lambda (a b) (< (car a) (car b)))))

(defun readq-htest--select (range)
  "Make RANGE the active region."
  (goto-char (car range))
  (set-mark (car range))
  (goto-char (cdr range))
  (activate-mark))

(ert-deftest readq-htest-epub-region-across-paragraphs ()
  (skip-unless (and (require 'nov nil t) (executable-find "zip")))
  (readq-htest--with-epub
    ;; From the middle of one paragraph into the next: nov.el's paragraph
    ;; break has more whitespace than the extract's text.
    (let ((range (readq-htest--range "Blood[ \n]+provides" "the[ \n]+lungs,")))
      (readq-htest--select range)
      (let ((x (readq-extract)))
        (should (< (length (readq--get x :snippet)) (- (cdr range) (car range))))
        (should (equal (readq-htest--highlights) (list range)))
        ;; Still exact when the chapter is shown again.
        (nov-goto-document 1)
        (should (equal (readq-htest--highlights)
                       (list (readq-htest--range "Blood[ \n]+provides" "the[ \n]+lungs,"))))))))

(ert-deftest readq-htest-epub-old-extract-without-tail ()
  (skip-unless (and (require 'nov nil t) (executable-find "zip")))
  (readq-htest--with-epub
    ;; Extracts made before readq stored passages' last words are
    ;; measured the way their text was cleaned up.
    (let ((range (readq-htest--range "Blood[ \n]+provides" "the[ \n]+lungs,")))
      (readq-htest--select range)
      (let ((x (readq-extract)))
        (readq--put x :tail nil)
        (readq--decorate-extracts)
        (should (equal (readq-htest--highlights) (list range)))))))

(ert-deftest readq-htest-epub-multi-region-combined ()
  (skip-unless (and (require 'nov nil t) (executable-find "zip")
                    (fboundp 'multi-region-selections)))
  (readq-htest--with-epub
    (multi-region-mode 1)
    (let ((r1 (readq-htest--range "muscular[ \n]+organ" "metabolic[ \n]+wastes\\."))
          (r2 (readq-htest--range "located[ \n]+between" "the[ \n]+mediastinum\\.")))
      (multi-region--add (car r1) (cdr r1))
      (multi-region--add (car r2) (cdr r2))
      (readq-extract)
      (should (equal (readq-htest--highlights) (list r1 r2))))))

(ert-deftest readq-htest-eww-region ()
  (readq-ftest--with-db
    (let* ((file (readq-ftest--write
                  "web/heart.html"
                  (format "<html><body><p>%s</p><p>%s</p></body></html>"
                          readq-htest--para1 readq-htest--para2)))
           (book (readq-add-book file 20))
           (transient-mark-mode t))
      (readq-open book)
      (readq-ftest--run-timers)
      (let ((range (readq-htest--range "Blood[ \n]+provides" "the[ \n]+lungs,")))
        (readq-htest--select range)
        (readq-extract)
        (should (equal (readq-htest--highlights) (list range)))))))

(ert-deftest readq-htest-text-region ()
  (readq-ftest--with-db
    (let* ((file (readq-ftest--write "lib/heart.org"
                                     (concat "* Heart\n" readq-htest--para1 "\n\n"
                                             readq-htest--para2 "\n")))
           (book (readq-add-book file 20))
           (transient-mark-mode t))
      (readq-open book)
      (readq-ftest--run-timers)
      (let ((range (readq-htest--range "Blood provides" "the lungs,")))
        (readq-htest--select range)
        (readq-extract)
        (should (equal (readq-htest--highlights) (list range)))))))

(defun readq-htest--note-buffers ()
  "Return the live buffers showing an extract's note beside a book."
  (cl-remove-if-not (lambda (b) (buffer-local-value 'readq--edit-extract-id b))
                    (buffer-list)))

(ert-deftest readq-htest-next-mark ()
  (readq-ftest--with-db
    (let* ((file (readq-ftest--write "lib/heart.org"
                                     (concat "* Heart\n" readq-htest--para1 "\n\n"
                                             readq-htest--para2 "\n")))
           (book (readq-add-book file 20))
           (transient-mark-mode t)
           x1 x2)
      (ignore book)
      (readq-open book)
      (readq-ftest--run-timers)
      (unwind-protect
          (save-window-excursion
            (let ((h (readq-htest--range "muscular organ" "blood vessels")))
              (readq-htest--select (readq-htest--range "Blood provides" "oxygen"))
              (setq x1 (readq-extract))
              (readq-htest--select h)
              (readq-highlight)
              (readq-htest--select (readq-htest--range "located between" "the lungs,"))
              (setq x2 (readq-extract))
              (deactivate-mark)
              (let ((book-win (selected-window)))
                (goto-char (point-min))
                ;; A highlight: point goes there, no note is shown.
                (readq-next-mark)
                (should (= (point) (car h)))
                (should-not (readq-htest--note-buffers))
                ;; An extract: its note is shown beside, the book keeps the cursor.
                (readq-next-mark)
                (should (looking-at-p "Blood provides"))
                (should (eq (selected-window) book-win))
                (let ((notes (readq-htest--note-buffers)))
                  (should (= (length notes) 1))
                  (should (equal (buffer-local-value 'readq--edit-extract-id (car notes))
                                 (readq--get x1 :id)))
                  (should (get-buffer-window (car notes))))
                ;; The next one replaces it, in the same window.
                (readq-next-mark)
                (should (looking-at-p "located between"))
                (let ((notes (readq-htest--note-buffers)))
                  (should (= (length notes) 1))
                  (should (equal (buffer-local-value 'readq--edit-extract-id (car notes))
                                 (readq--get x2 :id))))
                (should-error (readq-next-mark) :type 'user-error)
                ;; Back, from inside a passage: the one before it.
                (forward-char 3)
                (readq-previous-mark)
                (should (looking-at-p "Blood provides"))
                ;; A changed note stays when going on to a highlight.
                (with-current-buffer (car (readq-htest--note-buffers))
                  (goto-char (point-max))
                  (insert "My note.\n"))
                (readq-previous-mark)
                (should (= (point) (car h)))
                (should (get-buffer-window (car (readq-htest--note-buffers))))
                ;; An unchanged one is closed.
                (with-current-buffer (buffer-base-buffer (car (readq-htest--note-buffers)))
                  (set-buffer-modified-p nil))
                (readq-next-mark)
                (readq-previous-mark)
                (should (= (point) (car h)))
                (should-not (readq-htest--note-buffers))
                (should (eq (selected-window) book-win))
                (should-error (readq-previous-mark) :type 'user-error)
                ;; Turned off, the note is not shown.
                (let ((readq-mark-show-note nil))
                  (mapc #'kill-buffer (readq-htest--note-buffers))
                  (readq-next-mark)
                  (should-not (readq-htest--note-buffers))))))
        (mapc #'kill-buffer (readq-htest--note-buffers))))))

(defmacro readq-htest--choosing (kind key &rest body)
  "Run BODY answering the missing passage of KIND (a string) and action KEY."
  (declare (indent 2))
  `(cl-letf (((symbol-function 'completing-read)
              (lambda (_prompt table &rest _)
                (car (cl-find-if (lambda (c) (string-prefix-p ,kind (car c))) table))))
             ((symbol-function 'read-multiple-choice)
              (lambda (_prompt choices &rest _) (assq ,key choices))))
     ,@body))

(ert-deftest readq-htest-missing-marks ()
  (readq-ftest--with-db
    (let* ((file (readq-ftest--write "lib/heart.org"
                                     (concat "* Heart\n" readq-htest--para1 "\n\n"
                                             readq-htest--para2 "\n")))
           (book (readq-add-book file 20))
           (transient-mark-mode t)
           x)
      (readq-open book)
      (readq-ftest--run-timers)
      (readq-htest--select (readq-htest--range "muscular organ" "blood vessels"))
      (readq-highlight)
      (readq-htest--select (readq-htest--range "located between" "the lungs,"))
      (setq x (readq-extract))
      (deactivate-mark)
      (run-hooks 'readq-book-display-hook)
      (should-not readq--missing-marks)
      ;; The text changes under both passages.
      (let ((inhibit-read-only t))
        (goto-char (point-min))
        (while (re-search-forward "muscular\\|located" nil t)
          (replace-match (if (equal (match-string 0) "located") "found" "strong"))))
      (let ((shown nil))
        (cl-letf (((symbol-function 'message)
                   (lambda (fmt &rest args) (setq shown (apply #'format fmt args)))))
          (run-hooks 'readq-book-display-hook))
        (should (= (length readq--missing-marks) 2))
        (should (string-match-p "2 passages" shown)))
      (should-not (readq-htest--highlights))
      ;; Select where the extract's passage is now, and move it there.
      (let ((range (readq-htest--range "found between" "the lungs,")))
        (readq-htest--select range)
        (readq-htest--choosing "Extract" ?m (readq-missing-marks))
        (should (string-prefix-p "found between" (readq--get x :snippet)))
        (should (equal (readq-htest--highlights) (list range)))
        (should (= (length readq--missing-marks) 1)))
      ;; Without a selection, a highlight can be removed.
      (deactivate-mark)
      (readq-htest--choosing "Highlight" ?r (readq-missing-marks))
      (should-not (readq--get book :highlights))
      (should-not readq--missing-marks)
      (should-error (readq-missing-marks) :type 'user-error))))

(ert-deftest readq-htest-move-missing-part ()
  (readq-xtest--with-db
    (let* ((book (readq-add-book (readq-test--touch "heart.txt") 20))
           (x (readq--create-extract book "One passage. Another passage.")))
      (readq--put x :parts (list (list :point 1 :snippet "One passage.")
                                 (list :point 50 :snippet "Another passage.")))
      ;; Only the passage moved changes.
      (readq--move-missing (list :kind 'extract :item x :piece 1)
                           (list :text "Another passage, rewritten." :point 70))
      (should (equal (plist-get (car (readq--get x :parts)) :snippet) "One passage."))
      (should (equal (plist-get (cadr (readq--get x :parts)) :snippet)
                     "Another passage, rewritten."))
      (should (= (plist-get (cadr (readq--get x :parts)) :point) 70)))))

(defun readq-htest--overlay-at (prop)
  "Return the overlay with property PROP at point."
  (cl-find-if (lambda (o) (overlay-get o prop)) (overlays-at (point))))

(ert-deftest readq-htest-pens ()
  (readq-ftest--with-db
    (let* ((file (readq-ftest--write "lib/heart.org"
                                     (concat "* Heart\n" readq-htest--para1 "\n\n"
                                             readq-htest--para2 "\n")))
           (book (readq-add-book file 20))
           (transient-mark-mode t)
           (readq-pens (append readq-pens
                               '(("urgent" :face readq-pen-yellow :priority 3)))))
      (readq-open book)
      (readq-ftest--run-timers)
      ;; Highlight with the pen chosen.
      (readq-htest--select (readq-htest--range "muscular organ" "blood vessels"))
      (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) "yellow")))
        (readq-pen))
      (let ((h (car (readq--get book :highlights))))
        (should (equal (plist-get h :pen) "yellow")))
      (goto-char (car (readq-htest--range "muscular organ" "blood")))
      (should (eq (overlay-get (readq-htest--overlay-at 'readq-highlight) 'face)
                  'readq-pen-yellow))
      ;; Nothing selected: change the pen of the highlight here.
      (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) "red-line")))
        (readq-pen))
      (let ((ov (readq-htest--overlay-at 'readq-highlight)))
        (should (eq (overlay-get ov 'face) 'readq-pen-red-line))
        (should (string-match-p "Review this" (overlay-get ov 'help-echo))))
      ;; Its extract keeps the pen and takes its tags, with the notes icon.
      (let ((x (readq-extract)))
        (should (equal (readq--get x :pen) "red-line"))
        (should (member "review" (readq--get x :tags)))
        (let ((ov (readq-htest--overlay-at 'readq-extract)))
          (should (eq (overlay-get ov 'face) 'readq-pen-red-line))
          (should (equal (substring-no-properties (overlay-get ov 'after-string))
                         readq-extract-icon))
          (should (eq (get-text-property 0 'face (overlay-get ov 'after-string))
                      'readq-pen-red-line))
          ;; The icon goes with the passage's text.
          (should (overlay-get ov 'evaporate))))
      ;; A pen's priority goes to its extracts.
      (readq-htest--select (readq-htest--range "located between" "the lungs,"))
      (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) "urgent")))
        (readq-pen))
      (goto-char (car (readq-htest--range "located between" "lungs")))
      (should (= (readq--get (readq-extract) :priority) 3))
      ;; C-c r H uses the first pen; no pen at all looks the same.
      (readq-htest--select (readq-htest--range "Blood provides" "oxygen"))
      (readq-highlight)
      (goto-char (car (readq-htest--range "Blood provides" "oxygen")))
      (should (eq (overlay-get (readq-htest--overlay-at 'readq-highlight) 'face)
                  'readq-highlight-face)))))

(ert-deftest readq-htest-highlights-in-one-second ()
  (readq-ftest--with-db
    (let* ((file (readq-ftest--write "lib/heart.org"
                                     (concat "* Heart\n" readq-htest--para1 "\n\n"
                                             readq-htest--para2 "\n")))
           (book (readq-add-book file 20))
           (transient-mark-mode t))
      (readq-open book)
      (readq-ftest--run-timers)
      ;; Two highlights made in the same second are told apart.
      (cl-letf* ((real (symbol-function 'format-time-string))
                 ((symbol-function 'format-time-string)
                  (lambda (fmt &optional _time zone)
                    (funcall real fmt (encode-time '(0 0 12 14 12 2026)) zone))))
        (readq-htest--select (readq-htest--range "muscular organ" "blood vessels"))
        (readq-highlight)
        (readq-htest--select (readq-htest--range "located between" "the lungs,"))
        (readq-highlight))
      (let ((ids (mapcar (lambda (h) (plist-get h :id)) (readq--get book :highlights))))
        (should (= (length (delete-dups (copy-sequence ids))) 2)))
      ;; The extract made from the second is the second's.
      (deactivate-mark)
      (goto-char (car (readq-htest--range "located between" "lungs")))
      (should (string-prefix-p "located between" (readq--get (readq-extract) :snippet))))))

(ert-deftest readq-htest-toggle-marks ()
  (readq-ftest--with-db
    (let* ((file (readq-ftest--write "lib/heart.org"
                                     (concat "* Heart\n" readq-htest--para1 "\n\n"
                                             readq-htest--para2 "\n")))
           (book (readq-add-book file 20))
           (transient-mark-mode t))
      (readq-open book)
      (readq-ftest--run-timers)
      (readq-htest--select (readq-htest--range "muscular organ" "blood vessels"))
      (readq-highlight)
      (readq-htest--select (readq-htest--range "located between" "the lungs,"))
      (readq-extract)
      (deactivate-mark)
      (cl-flet ((looks ()
                  (mapcar (lambda (o) (list (overlay-get o 'face) (overlay-get o 'after-string)))
                          (readq--marks))))
        (should (equal (looks) `((readq-highlight-face nil)
                                 (readq-extract-face ,readq-extract-icon))))
        ;; Hidden: no look, but still there to go to.
        (readq-toggle-marks)
        (should (equal (looks) '((nil nil) (nil nil))))
        (goto-char (point-min))
        (readq-next-mark)
        (should (looking-at-p "muscular organ"))
        ;; Drawn again, they stay hidden.
        (run-hooks 'readq-book-display-hook)
        (should (equal (looks) '((nil nil) (nil nil))))
        (readq-toggle-marks)
        (should (equal (mapcar #'car (looks)) '(readq-highlight-face readq-extract-face)))
        (should (equal-including-properties
                 (cadr (cadr (looks)))
                 (propertize readq-extract-icon 'face 'readq-extract-face)))))))

(ert-deftest readq-htest-passage-end-repeated-tail ()
  ;; The last words may also appear earlier: the end nearest the
  ;; expected length wins.
  (with-temp-buffer
    (insert "the end of it. More words follow here and the end of it.")
    (should (= (readq--passage-end 1 (list :length 56 :tail "the end of it.") nil) 57))
    (should (= (readq--passage-end 1 (list :length 14 :tail "the end of it.") nil) 15))))

(defun readq-htest--click (pos)
  "Return a mouse click at POS in the selected window."
  (list 'down-mouse-3 (list (selected-window) pos '(0 . 0) 0 nil pos '(0 . 0))))

(ert-deftest readq-htest-mark-at-event ()
  "The highlight or extract clicked can be changed, wherever point is."
  (readq-ftest--with-db
    (let* ((file (readq-ftest--write "lib/heart.org"
                                     (concat "* Heart\n" readq-htest--para1 "\n\n"
                                             readq-htest--para2 "\n")))
           (book (readq-add-book file 20))
           (transient-mark-mode t)
           (inhibit-message t))
      (readq-open book)
      (readq-ftest--run-timers)
      (readq-htest--select (readq-htest--range "muscular organ" "blood vessels"))
      (readq-highlight)
      (readq-htest--select (readq-htest--range "closed fist" "lungs"))
      (readq-extract)
      (let ((on-highlight (car (readq-htest--range "muscular" "organ")))
            (on-extract (car (readq-htest--range "fist" "and"))))
        (goto-char (point-min))
        (should-not (readq-mark-at-event (readq-htest--click (point-min))))
        ;; Something selected elsewhere does not matter.
        (push-mark 5 t t)
        (let ((mark (readq-mark-at-event (readq-htest--click on-highlight))))
          (should (eq (car mark) book))
          (readq-pen "yellow" mark)
          (should (= (length (readq--get book :highlights)) 1))
          (should (equal (plist-get (car (readq--get book :highlights)) :pen) "yellow")))
        (let ((x (readq-mark-at-event (readq-htest--click on-extract))))
          (should (readq--extract-p x))
          (readq-pen "red-line" x)
          (should (equal (readq--get x :pen) "red-line")))
        (readq-remove-highlight (readq-mark-at-event (readq-htest--click on-highlight)))
        (should-not (readq--get book :highlights))
        (should-not (readq-mark-at-event (readq-htest--click on-highlight)))
        (should (= (point) (point-min)))))))

(provide 'readq-highlight-test)
;;; readq-highlight-test.el ends here
