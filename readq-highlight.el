;;; readq-highlight.el --- Highlights that are not extracts -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Hormoz Zamanpour Siahkal

;; Author: Hormoz Zamanpour Siahkal <n0w1ht@users.noreply.github.com>
;; This file is not part of GNU Emacs.

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.


;;; Commentary:

;; Part of readq; see readq.el.  Load readq with (require 'readq).
;;
;; Three things can be done with a passage, from lightest to heaviest:
;;
;;   `readq-highlight'     mark it in the book, and nothing more;
;;   `readq-extract-keep'  make it an extract, a note of its own, that
;;                         is not reviewed;
;;   `readq-extract'       make it an extract that comes back for review.
;;
;; A highlight is kept with its book in the queue file, as a plist
;; (:id :text :page :point :edges :key :snippet :tail :length :section
;; :date) in the book's :highlights.  In a PDF it is also an annotation
;; saved into the file, so other viewers show it.  `readq-extract' or
;; `readq-extract-keep' on a highlight, with nothing selected, makes it
;; an extract.

;;; Code:

(require 'readq-extract-tools)

(defvar nov-documents-index)
(declare-function multi-region-selections "ext:multi-region" (&optional sort))

(defcustom readq-highlight-color "#b8f0b0"
  "The color of the highlights `readq-highlight' adds to a PDF.
Nil uses `readq-extract-highlight-color', the color of extracts."
  :type '(choice (const :tag "The color of extracts" nil) color)
  :group 'readq-extracts)

(defface readq-highlight-face
  '((((class color) (min-colors 88) (background light))
     :underline "#aecf90" :background "#ecf7ed")
    (((class color) (min-colors 88) (background dark))
     :underline "#00422a" :background "#1d3c25")
    (t :inherit highlight))
  "Face of the passages you highlighted in an EPUB, text or web page.
It is the face of the first pen in `readq-pens'."
  :group 'readq-extracts)

(defun readq--selection-p ()
  "Return non-nil when something is selected in this buffer."
  (or (use-region-p)
      (and (readq--multi-region-p) (multi-region-selections))
      (readq--viewer-call :selection-p)))

(defun readq--text-cleaner ()
  "Return the function that tidies text selected in this buffer."
  ;; nov.el, eww and Info wrap lines; text files keep their lines.
  (if (derived-mode-p 'nov-mode 'eww-mode 'Info-mode) #'readq--unfill #'string-trim))

(defun readq--pen-color (pen)
  "Return the color in a PDF of the pen called PEN."
  (or (plist-get (readq--pen pen) :color)
      readq-highlight-color
      readq-extract-highlight-color))

(defun readq--highlight-id (taken)
  "Return a new highlight id, none of TAKEN, a list of ids."
  (let ((stamp (format-time-string "%Y%m%dT%H%M%S"))
        (n 1))
    ;; Highlights made in the same second differ by their number.
    (while (member (format "h%s-%d" stamp n) taken)
      (cl-incf n))
    (format "h%s-%d" stamp n)))

(defun readq--highlight-record (part id pen)
  "Return the highlight made of the passage PART, with ID.
PEN is the name of the pen it was made with."
  (append (list :id id
                :text (plist-get part :text)
                :section (plist-get part :section)
                :date (readq--today)
                :pen pen)
          (readq--part-meta part)))

;;;###autoload
(defun readq-highlight (&optional remove pen)
  "Highlight the selected text in this book, without making an extract.
In a PDF the highlight is saved into the file, in the color
`readq-highlight-color'.  In an EPUB, a text or a web page, readq
remembers it and shows it whenever you read there.

PEN is the name of the pen to use, the first of `readq-pens' if nil;
in a PDF, its color.  \\[readq-pen] lets you choose it.

To make an extract of a highlight later, put point on it (in a PDF,
show its page) and use `readq-extract' or `readq-extract-keep' with
nothing selected.  With a prefix argument (REMOVE), remove the
highlight at point instead.  Return the highlights made."
  (interactive "P")
  (if remove
      (readq-remove-highlight)
    (let* ((book (readq--source-book-here))
           (pen (or pen (caar readq-pens)))
           (kind (readq--viewer-get :kind))
           (pdf (eq kind 'pdf))
           (parts (cond
                   (pdf (readq--pdf-parts))
                   ((eq kind 'comic) (user-error "A comic has no text to highlight"))
                   ((or (readq--viewer-get :text)
                        (readq--point-format-p (readq--get book :format)))
                    (readq--text-parts (readq--text-cleaner)))
                   (t (user-error "readq cannot highlight in this kind of buffer"))))
           (parts (cl-remove-if (lambda (p) (or (plist-get p :image)
                                                (string-empty-p (or (plist-get p :text) ""))))
                                parts))
           made)
      (unless parts (user-error "The selection has no text"))
      (when pdf
        (unless (readq--viewer-get :highlight)
          (user-error "This PDF viewer cannot save highlights"))
        (let ((readq-extract-highlight-color (readq--pen-color pen)))
          (readq--viewer-call :highlight parts))
        (readq--viewer-call :clear-selection))
      (dolist (p parts)
        (push (readq--highlight-record
               p (readq--highlight-id
                  (mapcar (lambda (h) (plist-get h :id))
                          (append made (readq--get book :highlights))))
               pen)
              made))
      (setq made (nreverse made))
      (readq--put book :highlights (append (readq--get book :highlights) made))
      (readq--done-selecting)
      (unless pdf (readq--decorate-highlights))
      (readq--save)
      (message "Highlighted%s.  %s here makes it an extract."
               (if (cdr made) (format " %d passages" (length made)) "")
               (substitute-command-keys "\\[readq-extract]"))
      made)))

(defun readq--highlights-on-page (book page)
  "Return the highlights of BOOK on PAGE."
  (cl-remove-if-not (lambda (h) (eql (plist-get h :page) page))
                    (readq--get book :highlights)))

(defun readq--highlight-label (book h)
  "Return a line describing highlight H of BOOK."
  (format "%s%s: %s"
          (let ((pen (plist-get h :pen)))
            (if (and pen (not (equal pen (caar readq-pens))))
                (format "[%s] " pen)
              ""))
          (readq--source-description book (plist-get h :page) (plist-get h :section))
          (truncate-string-to-width
           (replace-regexp-in-string "[ \t\n]+" " " (or (plist-get h :text) ""))
           70 nil nil "…")))

(defun readq--read-highlight (prompt book highlights)
  "Read one of HIGHLIGHTS of BOOK with PROMPT."
  (let* ((table (mapcar (lambda (h) (cons (readq--highlight-label book h) h)) highlights))
         (choice (completing-read prompt table nil t)))
    (cdr (assoc choice table))))

(defun readq--highlight-here ()
  "Return the highlight at point as (BOOK . HIGHLIGHT), or nil.
In a PDF, that is the one on the page shown, or one you choose there."
  (when-let* ((book (readq--buffer-book)))
    (let ((h (if (eq (readq--viewer-get :kind) 'pdf)
                 (let ((here (readq--highlights-on-page book (readq--pdf-page-here))))
                   (if (cdr here)
                       (readq--read-highlight "Which highlight on this page? " book here)
                     (car here)))
               (when-let* ((ov (cl-find-if (lambda (o) (overlay-get o 'readq-highlight-id))
                                           (overlays-at (point))))
                           (id (overlay-get ov 'readq-highlight-id)))
                 (cl-find id (readq--get book :highlights)
                          :key (lambda (h) (plist-get h :id)) :test #'equal)))))
      (and h (cons book h)))))

(defun readq-mark-at-event (event)
  "Return the highlight or extract that the mouse EVENT is on, or nil.
A highlight is returned as (BOOK . HIGHLIGHT), an extract as the item
itself, whose car is a keyword.  Give either to `readq-pen', a
highlight to `readq-remove-highlight' and an extract to
`readq-delete-extract'.  This is for menus; in a PDF, it needs a
viewer that tells where a click is, as pdf-canvas does."
  (when-let* ((book (readq--buffer-book)))
    (if (eq (readq--viewer-get :kind) 'pdf)
        (pcase (readq--viewer-call :place (event-start event))
          (`(,page ,x ,y)
           ;; Of several that overlap here, the smallest, and of those the
           ;; one made last, which is on top.
           (let ((mark nil) (size nil))
             (cl-flet ((try (passage this)
                         (when (and (eql (plist-get passage :page) page)
                                    (cl-some (pcase-lambda (`(,left ,top ,right ,bottom))
                                               (and (<= left x right) (<= top y bottom)))
                                             (plist-get passage :edges)))
                           (let ((area (readq--edges-area (plist-get passage :edges))))
                             (when (or (null size) (<= area size))
                               (setq mark this size area))))))
               (dolist (item (readq--extracts-of (readq--item-book book) t))
                 (dolist (piece (readq--extract-pieces item))
                   (try piece item)))
               (dolist (h (readq--get book :highlights))
                 (try h (cons book h))))
             mark)))
      (let ((pos (posn-point (event-start event))))
        (when (integer-or-marker-p pos)
          (save-excursion
            (goto-char pos)
            (or (readq--highlight-here)
                (when-let* ((ov (cl-find-if (lambda (o) (overlay-get o 'readq-extract-id))
                                            (overlays-at pos))))
                  (readq--book-by-id (overlay-get ov 'readq-extract-id))))))))))

(defun readq--forget-highlight (book h)
  "Take highlight H out of BOOK's list, leaving the book's file alone."
  (readq--put book :highlights (remq h (readq--get book :highlights))))

;;;###autoload
(defun readq-remove-highlight (&optional highlight)
  "Remove the highlight at point; in a PDF, from the file too.
HIGHLIGHT, if given, is the one to remove, as (BOOK . HIGHLIGHT); see
`readq-mark-at-event'."
  (interactive)
  (pcase-let ((`(,book . ,h) (or highlight
                                 (readq--highlight-here)
                                 (user-error "No highlight here"))))
    (when (and (eq (readq--get book :format) 'pdf) (plist-get h :edges))
      (readq--delete-pdf-highlights
       (list :format 'extract :book (readq--get book :id)
             :page (plist-get h :page) :edges (plist-get h :edges))))
    (readq--forget-highlight book h)
    (readq--decorate-highlights)
    (readq--save)
    (message "Highlight removed")))

(defun readq--extract-highlight-here (ask)
  "Make the highlight at point an extract, if nothing is selected.
With ASK, read its priority.  Return a list of the extract, or nil
when something is selected or no highlight is here.  The highlight in
a PDF stays and is the extract's from now on.  The extract keeps the
highlight's pen, and takes the pen's tags and priority."
  (when-let* (((not (readq--selection-p)))
              (found (readq--highlight-here)))
    (list (readq--highlight-to-extract found ask))))

(defun readq--highlight-to-extract (highlight &optional ask)
  "Make HIGHLIGHT, a (BOOK . HIGHLIGHT), an extract and return it.
With ASK, read its priority."
  (pcase-let* ((`(,book . ,h) highlight)
               (pen (readq--pen (plist-get h :pen)))
               (x (readq--create-extract book (plist-get h :text)
                                         :page (plist-get h :page)
                                         :point (plist-get h :point)
                                         :edges (plist-get h :edges)
                                         :section (plist-get h :section)
                                         :tags (plist-get pen :tags)
                                         :priority (unless ask (plist-get pen :priority))
                                         :ask ask)))
    (when (plist-get h :pen)
      (readq--put x :pen (plist-get h :pen)))
    (readq--forget-highlight book h)
    (readq--decorate-highlights)
    (readq--decorate-extracts)
    x))

(defun readq-extract-highlight (highlight &optional keep)
  "Make HIGHLIGHT an extract, whatever is selected, and return it.
HIGHLIGHT is a (BOOK . HIGHLIGHT) from `readq-mark-at-event'.  With
KEEP, the extract is a note that is not reviewed, as with
`readq-extract-keep'."
  (let ((x (readq--highlight-to-extract highlight)))
    (when keep (readq--put x :status 'finished))
    (readq--save)
    (readq--queue-changed)
    (message (if keep "Highlight kept as a note, out of the queue"
               "Extract created with priority %s, due %s")
             (readq--get x :priority) (readq--get x :due))
    x))

(add-hook 'readq-extract-without-selection-functions #'readq--extract-highlight-here)

;;;###autoload
(defun readq-extract-keep (&optional arg)
  "Turn the selected text into an extract that is not reviewed.
Like `readq-extract', ARG included, but the extract stays out of the
queue: it is a note of its own, listed with its book, and never comes
up.  `readq-toggle-finished' on it puts it in the queue after all."
  (interactive "P")
  (let* ((made (readq-extract arg))
         (items (if (keywordp (car made)) (list made) made)))
    (dolist (x items)
      (readq--put x :status 'finished))
    (readq--save)
    (readq--queue-changed)
    (message "%s kept as %s, out of the queue"
             (if (cdr items) (format "%d passages" (length items)) "Passage")
             (if (cdr items) "notes" "a note"))
    made))

;;;###autoload
(defun readq-find-highlight (&optional all)
  "Choose a highlight and show it in its book.
Those of the book here; with a prefix argument (ALL), or outside a
book, those of every book.  Your bookmark in the book does not move."
  (interactive "P")
  (let* ((here (and (not all) (readq--buffer-book)))
         (table (mapcan (lambda (book)
                          (mapcar (lambda (h)
                                    (cons (readq--highlight-label book h) (cons book h)))
                                  (readq--get book :highlights)))
                        (if here (list here) (readq--books))))
         (choice (if table
                     (completing-read "Highlight: " table nil t)
                   (user-error "No highlights%s" (if here " in this book" ""))))
         (found (cdr (assoc choice table))))
    (readq--visit-location (car found) (plist-get (cdr found) :page)
                           (plist-get (cdr found) :point)
                           (plist-get (cdr found) :snippet))))

(defun readq--decorate-highlights ()
  "Show the highlights of this book in its buffer.
For an EPUB, those of the current chapter.  PDFs have their own.
Those not found are kept in `readq--missing-marks'."
  (remove-overlays (point-min) (point-max) 'readq-highlight t)
  (let (missing)
    (when-let* ((book (readq--buffer-book))
                (format (readq--get book :format))
                ((or (readq--chapter-format-p format) (readq--point-format-p format))))
      (dolist (h (readq--get book :highlights))
        (when (and (plist-get h :snippet)
                   (or (not (readq--chapter-format-p format))
                       (eql (plist-get h :page) (readq--viewer-call :page))))
          (if-let* ((m (readq--find-text (plist-get h :snippet) (plist-get h :point))))
              (let ((ov (make-overlay (car m)
                                      (max (cdr m)
                                           (readq--passage-end (car m) h
                                                               (memq format '(epub html info)))))))
                (overlay-put ov 'readq-highlight t)
                (overlay-put ov 'readq-highlight-id (plist-get h :id))
                (let ((pen (readq--pen (plist-get h :pen))))
                  (readq--mark-look ov (or (plist-get pen :face) 'readq-highlight-face))
                  (overlay-put ov 'help-echo
                               (concat (when-let* ((help (plist-get pen :help)))
                                         (concat help "\n"))
                                       (substitute-command-keys
                                        "Highlight.  \\[readq-extract] makes it an extract, \\[universal-argument] \\[readq-highlight] removes it")))))
            (push (list :kind 'highlight :book book :mark h) missing)))))
    (readq--note-missing 'highlight (nreverse missing))))

(add-hook 'readq-book-display-hook #'readq--decorate-highlights)

;;;;; Passages that are no longer found

;; A web page or a book file can change after you marked a passage in
;; it.  readq then cannot show it, and says so.

(defun readq--report-missing ()
  "Say how many passages marked in this buffer were not found."
  (when readq--missing-marks
    (let ((n (length readq--missing-marks)))
      (message "%s you marked %s not found here; %s shows %s"
               (if (= n 1) "A passage" (format "%d passages" n))
               (if (= n 1) "was" "were")
               (substitute-command-keys "\\[readq-missing-marks]")
               (if (= n 1) "it" "them")))))

(add-hook 'readq-book-display-hook #'readq--report-missing 90)

(defun readq--missing-label (entry)
  "Return a line describing ENTRY of `readq--missing-marks'."
  (if (eq (plist-get entry :kind) 'highlight)
      (concat "Highlight, "
              (readq--highlight-label (plist-get entry :book) (plist-get entry :mark)))
    (let* ((x (plist-get entry :item))
           (pieces (readq--extract-pieces x)))
      (format "Extract: %s%s" (readq--get x :title)
              (if (cdr pieces)
                  (format " (passage %d of %d)" (1+ (plist-get entry :piece)) (length pieces))
                "")))))

(defun readq--move-missing (entry part)
  "Move the passage of ENTRY, a missing one, to the selected PART."
  (let ((meta (readq--part-meta part)))
    (if (eq (plist-get entry :kind) 'highlight)
        (let* ((book (plist-get entry :book))
               (h (plist-get entry :mark))
               (new (append (list :id (plist-get h :id)
                                  :text (plist-get part :text)
                                  :section (plist-get part :section)
                                  :date (plist-get h :date))
                            meta)))
          (readq--put book :highlights
                      (mapcar (lambda (o) (if (eq o h) new o))
                              (readq--get book :highlights))))
      (let ((x (plist-get entry :item)))
        (if-let* ((parts (readq--get x :parts)))
            (readq--put x :parts
                        (let ((i -1))
                          (mapcar (lambda (p)
                                    (if (= (cl-incf i) (plist-get entry :piece))
                                        (append meta (list :section (plist-get part :section)))
                                      p))
                                  parts)))
          (apply #'readq--put x meta))))))

;;;###autoload
(defun readq-missing-marks ()
  "Find again a passage you marked here that is no longer found.
That happens when a web page or a book's file changed.  readq says
so when it shows the book.  Choose the passage; then, with the place
where it is now selected, move it there.  Otherwise remove a
highlight, or open an extract's note to see what it was.  In an
EPUB, those of the chapter shown."
  (interactive)
  (unless (readq--buffer-book) (user-error "Not in a book of your queue"))
  (unless readq--missing-marks
    (user-error "Everything you marked here was found"))
  (let* ((table (mapcar (lambda (e) (cons (readq--missing-label e) e))
                        readq--missing-marks))
         (entry (cdr (assoc (completing-read "Passage not found: " table nil t) table)))
         (highlight (eq (plist-get entry :kind) 'highlight))
         (parts (and (readq--selection-p)
                     (cl-remove-if (lambda (p) (plist-get p :image))
                                   (readq--text-parts (readq--text-cleaner)))))
         (choice (read-multiple-choice
                  "Do what? "
                  (append (when parts '((?m "move it to the selection")))
                          (if highlight
                              '((?r "remove the highlight"))
                            '((?o "open its note")))
                          '((?q "quit"))))))
    (pcase (car choice)
      (?m
       (when (cdr parts) (user-error "Select only the one passage"))
       (readq--move-missing entry (car parts))
       (readq--done-selecting)
       (readq--save)
       (readq--decorate-highlights)
       (readq--decorate-extracts)
       (message "Moved"))
      (?r
       (readq--forget-highlight (plist-get entry :book) (plist-get entry :mark))
       (readq--save)
       (readq--decorate-highlights)
       (message "Highlight removed"))
      (?o (readq--show-extract-note (plist-get entry :item))))))

;;;;; Highlighting with a pen

(defun readq--recolor (pieces pen)
  "Give the highlights at PIECES in this PDF the color of PEN.
Each piece is a plist with :page and :edges."
  (when (eql 0 (readq--viewer-call :recolor-highlights
                                   (cl-remove-if-not (lambda (p) (plist-get p :edges)) pieces)
                                   (readq--pen-color pen)))
    (user-error "This highlight is no longer in the PDF")))

;;;###autoload
(defun readq-pen (&optional pen mark)
  "Highlight the selected text with a pen you choose.
With nothing selected, change the pen of the highlight or extract at
point; in a PDF, of a highlight on the page shown, which takes the
pen's color in the file.  PEN is the pen's name; interactively, you
choose among `readq-pens'.  Extracts made with a pen take its tags and
priority, and an extract made from a highlight keeps its pen.

MARK, if given, is the highlight or extract to change, whatever is
selected; see `readq-mark-at-event'."
  (interactive)
  (if (and (not mark) (readq--selection-p))
      (readq-highlight nil (or pen (readq--read-pen "Highlight with pen: ")))
    (let* ((pdf (eq (readq--viewer-get :kind) 'pdf))
           (ov (cl-find-if (lambda (o) (or (overlay-get o 'readq-highlight-id)
                                           (overlay-get o 'readq-extract-id)))
                           (overlays-at (point))))
           (found (cond (mark (unless (keywordp (car mark)) mark))
                        ((or pdf (and ov (overlay-get ov 'readq-highlight-id)))
                         (readq--highlight-here))))
           (x (cond (mark (unless found mark))
                    ((and ov (not found))
                     (readq--book-by-id (overlay-get ov 'readq-extract-id))))))
      (cond
       ((and pdf (or found x) (not (readq--viewer-get :recolor-highlights)))
        (user-error "This PDF viewer cannot change the color of a highlight"))
       ((not (or found x))
        (user-error "Select some text, or go to a highlight or an extract"))
       (found
        (let ((pen (or pen (readq--read-pen "Change to pen: " (plist-get (cdr found) :pen)))))
          (when pdf (readq--recolor (list (cdr found)) pen))
          (readq--put (car found) :highlights
                      (mapcar (lambda (h) (if (eq h (cdr found)) (plist-put h :pen pen) h))
                              (readq--get (car found) :highlights)))
          (readq--decorate-highlights)))
       (t
        (let ((pen (or pen (readq--read-pen "Change to pen: " (readq--get x :pen)))))
          (when pdf (readq--recolor (readq--extract-pieces x) pen))
          (readq--put x :pen pen))
        (readq--decorate-extracts)))
      (readq--save))))

;;;;; Hiding highlights

;;;###autoload
(defun readq-toggle-marks ()
  "Hide the highlights and extracts of this book, or show them again.
Hidden, they are still there: \\[readq-next-mark] goes to them, and
\\[readq-extract] on one makes it an extract.  They stay hidden in
this buffer until you show them, in other chapters too."
  (interactive)
  (unless (readq--buffer-book) (user-error "Not in a book of your queue"))
  (when (eq (readq--viewer-get :kind) 'pdf)
    (user-error "A PDF's highlights are part of the file"))
  (setq readq--marks-hidden (not readq--marks-hidden))
  (dolist (o (overlays-in (point-min) (point-max)))
    (when (or (overlay-get o 'readq-highlight) (overlay-get o 'readq-extract))
      (readq--mark-look o (overlay-get o 'readq-face) (overlay-get o 'readq-icon))))
  (message (if readq--marks-hidden
               (substitute-command-keys "Highlights hidden; \\[readq-toggle-marks] shows them")
             "Highlights shown")))

;;;;; Going from one highlight to the next

(defcustom readq-mark-show-note t
  "Non-nil means `readq-next-mark' shows the note of an extract it reaches.
The note is shown beside the book, as with `readq-edit-extract', and
the cursor stays in the book."
  :type 'boolean
  :group 'readq-extracts)

(defun readq--marks ()
  "Return the highlights and extracts shown in this buffer, in order.
Each is an overlay; of two starting at the same place, the extract."
  (let (marks)
    (dolist (o (sort (cl-remove-if-not (lambda (o) (or (overlay-get o 'readq-extract)
                                                       (overlay-get o 'readq-highlight)))
                                       (overlays-in (point-min) (point-max)))
                     (lambda (a b) (or (< (overlay-start a) (overlay-start b))
                                       (and (= (overlay-start a) (overlay-start b))
                                            (overlay-get a 'readq-extract))))))
      (unless (and marks (= (overlay-start (car marks)) (overlay-start o)))
        (push o marks)))
    (nreverse marks)))

(defun readq--mark-description (ov)
  "Return a line describing the highlight or extract OV."
  (if-let* ((id (overlay-get ov 'readq-extract-id))
            (x (readq--book-by-id id)))
      (format "Extract: %s" (readq--get x :title))
    (format "Highlight: %s"
            (truncate-string-to-width
             (replace-regexp-in-string
              "[ \t\n]+" " " (buffer-substring-no-properties (overlay-start ov)
                                                             (overlay-end ov)))
             70 nil nil "…"))))

;;;###autoload
(defun readq-next-mark (&optional n)
  "Go to the next highlight or extract in this book, and show its note.
With N, go that many; a negative N goes back.  In an EPUB, those of
the chapter shown.  An extract's note is shown beside the book while
the cursor stays here; on a highlight, the note shown is closed,
unless you changed it.  See `readq-mark-show-note'.  Repeat with
\\<readq-mark-repeat-map>\\[readq-next-mark] and \\[readq-previous-mark] when `repeat-mode' is on."
  (interactive "p")
  (setq n (or n 1))
  (unless (readq--buffer-book) (user-error "Not in a book of your queue"))
  (when (eq (readq--viewer-get :kind) 'pdf)
    (user-error "In a PDF, %s lists the highlights"
                (substitute-command-keys "\\[readq-find-highlight]")))
  (let* ((marks (or (readq--marks) (user-error "No highlights or extracts here")))
         (inside (cl-find-if (lambda (o) (and (<= (overlay-start o) (point))
                                              (< (point) (overlay-end o))))
                             marks))
         (from (if inside (overlay-start inside) (point)))
         (ahead (cl-remove-if-not (lambda (o) (> (overlay-start o) from)) marks))
         (behind (reverse (cl-remove-if-not (lambda (o) (< (overlay-start o) from)) marks)))
         (ov (or (nth (1- (abs n)) (if (< n 0) behind ahead))
                 (user-error "No more highlights or extracts %s%s"
                             (if (< n 0) "before this" "after this")
                             (cond ((derived-mode-p 'nov-mode) " in this chapter")
                                   ((derived-mode-p 'Info-mode) " in this node")
                                   (t ""))))))
    (goto-char (overlay-start ov))
    (when-let* ((win (get-buffer-window (current-buffer))))
      (set-window-point win (point)))
    (when readq-mark-show-note
      (if-let* ((id (overlay-get ov 'readq-extract-id))
                (x (readq--book-by-id id)))
          (readq--show-extract-note x)
        ;; A highlight has no note: close the one shown, unless changed.
        (dolist (b (buffer-list))
          (when-let* (((buffer-local-value 'readq--edit-extract-id b))
                      (win (get-buffer-window b))
                      ((not (buffer-modified-p (buffer-base-buffer b)))))
            (delete-window win)
            (kill-buffer b)))))
    (message "%s" (readq--mark-description ov))
    ov))

;;;###autoload
(defun readq-previous-mark (&optional n)
  "Go to the previous highlight or extract in this book.
With N, go that many back.  Like `readq-next-mark' otherwise."
  (interactive "p")
  (readq-next-mark (- (or n 1))))

(defvar readq-mark-repeat-map
  (let ((map (make-sparse-keymap)))
    (define-key map "]" #'readq-next-mark)
    (define-key map "[" #'readq-previous-mark)
    map)
  "Keys that repeat `readq-next-mark' and `readq-previous-mark'.")

(put 'readq-next-mark 'repeat-map 'readq-mark-repeat-map)
(put 'readq-previous-mark 'repeat-map 'readq-mark-repeat-map)

(provide 'readq-highlight)

;;; readq-highlight.el ends here
