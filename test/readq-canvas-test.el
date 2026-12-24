;;; readq-canvas-test.el --- readq with pdf-canvas -*- lexical-binding: t; -*-

;; Run with pdf-canvas, built for the Emacs that runs the tests, on the
;; load path:
;;   emacs -Q --batch -L . -L test -L /path/to/pdf-canvas \
;;     -l test/readq-canvas-test.el -f ert-run-tests-batch-and-exit
;;
;; The tests are skipped where pdf-canvas or its module cannot be loaded.

;;; Code:

(require 'ert)
(require 'org)
(require 'readq)
(require 'readq-test)
(require 'readq-extract-test)
(require 'readq-figure-test)
(require 'pdf-canvas nil t)

(defun readq-pctest--available-p ()
  "Return non-nil when pdf-canvas and its module can be used."
  (and (fboundp 'pdf-canvas--load-module)
       (ignore-errors (pdf-canvas--load-module) t)
       (fboundp 'pdf-canvas-selections)))

(defmacro readq-pctest--with-book (book &rest body)
  "Open outline.pdf in pdf-canvas as a queued book, bind it to BOOK, run BODY."
  (declare (indent 1))
  `(readq-ftest--with-db
     (let* ((file (readq-xtest--copy-fixture "outline.pdf"))
            (,book (readq-add-book file 30 "Outline"))
            (auto-mode-alist (cons '("\\.pdf\\'" . pdf-canvas-mode) auto-mode-alist))
            (magic-mode-alist nil)
            (pdf-canvas-prefetch nil)
            (readq-ask-figure-caption nil))
       (readq-mode 1)
       (unwind-protect
           (progn
             (readq-open ,book)
             (pdf-canvas--update)
             ,@body)
         (readq-mode -1)))))

(ert-deftest readq-pctest-session ()
  (skip-unless (readq-pctest--available-p))
  (readq-pctest--with-book book
    (should (eq major-mode 'pdf-canvas-mode))
    (should readq-book-mode)
    ;; Turning pages is recorded through pdf-canvas's page hook.
    (pdf-canvas-goto-page 5)
    (should (= (readq--get book :page) 5))
    (should (= (readq--get book :total) 8))
    (should (equal (readq--buffer-position) '(:page 5 :total 8)))
    (readq--restore-position '(:page 2))
    (should (= (pdf-canvas-current-page) 2))))

(ert-deftest readq-pctest-keeps-place-on-page ()
  "Restoring a book leaves the PDF alone if it is on the right page already.
pdf-canvas opens a PDF at the spot on the page it was left at."
  (skip-unless (readq-pctest--available-p))
  (readq-pctest--with-book book
    (pdf-canvas--goto-place '(4 . 0.4))
    (let ((y pdf-canvas--y))
      (readq--deferred-restore (current-buffer) '(:page 5))
      (should (= pdf-canvas--y y))
      (readq--deferred-restore (current-buffer) '(:page 2))
      (should (= (pdf-canvas-current-page) 2)))))

(ert-deftest readq-pctest-extract-highlight-and-delete ()
  (skip-unless (readq-pctest--available-p))
  (readq-pctest--with-book book
    (let ((readq-extract-add-highlight t))
      (pdf-canvas-add-selection '(:page 2 :ends (0.0 0.0 1.0 1.0) :mode 2))
      (let ((x (readq-extract)))
        ;; The highlight is in the file, where pdf-tools would see it too.
        (should-not (buffer-modified-p))
        (should-not (pdf-canvas--modified-p pdf-canvas--doc))
        (should (equal (mapcar (lambda (a) (plist-get a :type))
                               (pdf-canvas-annotations 2))
                       '(highlight)))
        ;; The extract records the boxes of the highlight.
        (should (equal (readq--get x :edges)
                       (plist-get (car (pdf-canvas-annotations 2)) :quads)))
        ;; Deleting the extract takes the highlight out of the PDF.
        (should (= (readq--delete-pdf-highlights x) 1))
        (should-not (pdf-canvas-annotations 2))
        (should-not (buffer-modified-p))))))

(ert-deftest readq-pctest-extract ()
  (skip-unless (readq-pctest--available-p))
  (readq-pctest--with-book book
    (setq-local readq-extract-add-highlight nil)
    (should-error (readq-extract) :type 'user-error)
    ;; The two lines of page 2, selected by line.
    (pdf-canvas-add-selection '(:page 2 :ends (0.0 0.0 1.0 1.0) :mode 2))
    (let* ((sel (car (pdf-canvas-selections)))
           (x (readq-extract)))
      (should (string-match-p "Some text on page 2" (plist-get sel :text)))
      (should (= (readq--get x :page) 2))
      (should (equal (readq--get x :edges) (list (plist-get sel :edges))))
      (should (string-match-p "Some text on page 2"
                              (readq-xtest--org-text x)))
      ;; Extracting deselects.
      (should-not (pdf-canvas-selections)))))

(ert-deftest readq-pctest-figure ()
  (skip-unless (readq-pctest--available-p))
  (readq-pctest--with-book book
    (pdf-canvas-add-selection '(:page 3 :edges (0.1 0.1 0.6 0.3) :figure t))
    (let ((x (readq-extract-figure)))
      (should (= (readq--get x :page) 3))
      (should (readq-figtest--png-p (readq--figure-file x)))
      ;; At `readq-figure-dpi', half the page width.
      (let ((width (* 0.5 (car (pdf-canvas--page-size pdf-canvas--doc 2))
                      (/ readq-figure-dpi 72.0))))
        (should (< (abs (- (readq-figtest--png-width (readq--figure-file x))
                           width))
                   3)))
      (should-not (pdf-canvas-selections)))
    ;; A figure selected along with text goes into the same extract.
    (pdf-canvas-add-selection '(:page 4 :ends (0.0 0.0 1.0 1.0) :mode 2))
    (pdf-canvas-add-selection '(:page 4 :edges (0.2 0.2 0.5 0.5) :figure t))
    (let* ((readq-extract-multiple 'combine)
           (x (readq-extract)))
      (should (= (readq--get x :page) 4))
      (should (string-match-p "\\[\\[file:" (readq-xtest--org-text x))))))

(ert-deftest readq-pctest-change-pen-and-remove ()
  "The highlight clicked changes color, or goes, and no other."
  (skip-unless (and (readq-pctest--available-p)
                    (fboundp 'pdf-canvas--set-annotation-color)))
  (readq-pctest--with-book book
    ;; Two highlights on page 2, a line each.
    (dolist (line (let ((all (progn (pdf-canvas-add-selection
                                     '(:page 2 :ends (0.0 0.0 1.0 1.0) :mode 2))
                                    (plist-get (car (pdf-canvas-annotate 'highlight)) :quads))))
                    (pdf-canvas-delete-annotation (car (pdf-canvas-annotations 2)))
                    all))
      (pcase-let ((`(,l ,top ,r ,bottom) line))
        (pdf-canvas-add-selection (list :page 2 :mode 0
                                        :ends (list l (/ (+ top bottom) 2.0)
                                                    r (/ (+ top bottom) 2.0)))))
      (readq-highlight))
    (should (= (length (readq--get book :highlights)) 2))
    (should (= (length (pdf-canvas-annotations 2)) 2))
    (let* ((h (cadr (readq--get book :highlights)))
           (text (plist-get h :text))
           (box (car (plist-get h :edges)))
           (place (list 2 (/ (+ (nth 0 box) (nth 2 box)) 2.0)
                        (/ (+ (nth 1 box) (nth 3 box)) 2.0)))
           (event '(down-mouse-3 nil))
           (colors (lambda () (mapcar (lambda (a) (plist-get a :color))
                                      (pdf-canvas-annotations 2)))))
      (pdf-canvas-edit-annotation (apply #'pdf-canvas-annotation-at place) "a comment")
      (cl-letf (((symbol-function 'pdf-canvas-posn-place) (lambda (_) place)))
        (let ((mark (readq-mark-at-event event)))
          (should (equal (plist-get (cdr mark) :text) text))
          (let ((readq-pens '(("red" :color "#ff0000"))))
            (readq-pen "red" mark))
          (should (= (length (pdf-canvas-annotations 2)) 2))
          (should (= (cl-count "#ff0000" (funcall colors) :test #'equal) 1))
          (let ((a (apply #'pdf-canvas-annotation-at place)))
            (should (equal (plist-get a :color) "#ff0000"))
            (should (equal (plist-get a :contents) "a comment")))
          (should-not (pdf-canvas--modified-p pdf-canvas--doc))
          (should-not (pdf-canvas-selections)))
        (let ((mark (readq-mark-at-event event)))
          (should (equal (plist-get (cdr mark) :pen) "red"))
          (readq-remove-highlight mark))
        (should-not (readq-mark-at-event event))
        (should (= (length (readq--get book :highlights)) 1))
        (should (= (length (pdf-canvas-annotations 2)) 1))
        (should-not (member "#ff0000" (funcall colors)))))
    ;; An extract changes color as well.
    (pdf-canvas-add-selection '(:page 3 :ends (0.0 0.0 1.0 1.0) :mode 2))
    (let ((x (readq-extract))
          (readq-pens '(("red" :color "#ff0000"))))
      (readq-pen "red" x)
      (should (equal (readq--get x :pen) "red"))
      (should (equal (plist-get (car (pdf-canvas-annotations 3)) :color) "#ff0000")))))

(ert-deftest readq-pctest-overlapping-highlights ()
  "Of highlights that overlap, only the one clicked changes or goes."
  (skip-unless (and (readq-pctest--available-p)
                    (fboundp 'pdf-canvas--set-annotation-color)))
  (readq-pctest--with-book book
    (let* ((line (progn
                   (pdf-canvas-add-selection '(:page 2 :ends (0.0 0.0 1.0 1.0) :mode 2))
                   (let ((a (car (pdf-canvas-annotate 'highlight))))
                     (pdf-canvas-delete-annotation a)
                     (car (last (plist-get a :quads))))))
           (y (/ (+ (nth 1 line) (nth 3 line)) 2.0))
           (left (nth 0 line))
           (width (- (nth 2 line) left))
           (highlight (lambda (from to)
                        (pdf-canvas-add-selection
                         (list :page 2 :mode 0 :ends (list (+ left (* from width)) y
                                                           (+ left (* to width)) y)))
                        (car (readq-highlight))))
           (long (funcall highlight 0.0 1.0))
           (short (funcall highlight 0.0 0.4))
           (at (lambda (part)
                 (cl-letf (((symbol-function 'pdf-canvas-posn-place)
                            (lambda (_) (list 2 (+ left (* part width)) y))))
                   (readq-mark-at-event '(down-mouse-3 nil)))))
           (color-of (lambda (h)
                       (plist-get (cl-find-if
                                   (lambda (a) (readq--canvas-same-boxes-p a h))
                                   (pdf-canvas-annotations 2))
                                  :color)))
           (readq-pens '(("red" :color "#ff0000"))))
      (cl-letf (((symbol-function 'readq--canvas-same-boxes-p)
                 (lambda (a h) (< (abs (- (readq--edges-area (plist-get a :quads))
                                          (readq--edges-area (plist-get h :edges))))
                                  1e-4))))
        ;; Where both are, the short one is meant.
        (should (equal (plist-get (cdr (funcall at 0.2)) :id) (plist-get short :id)))
        (should (equal (plist-get (cdr (funcall at 0.8)) :id) (plist-get long :id)))
        (readq-pen "red" (funcall at 0.2))
        (should (equal (funcall color-of short) "#ff0000"))
        (should-not (equal (funcall color-of long) "#ff0000"))
        (readq-remove-highlight (funcall at 0.8))
        (should (= (length (pdf-canvas-annotations 2)) 1))
        (should (funcall color-of short))
        (should-not (funcall color-of long))
        (should (equal (mapcar (lambda (h) (plist-get h :id)) (readq--get book :highlights))
                       (list (plist-get short :id))))))))

(ert-deftest readq-pctest-extract-highlight-clicked ()
  "A highlight becomes an extract, and its mark in the PDF stays."
  (skip-unless (readq-pctest--available-p))
  (readq-pctest--with-book book
    (pdf-canvas-add-selection '(:page 2 :ends (0.0 0.0 1.0 1.0) :mode 2))
    (let* ((h (car (readq-highlight nil "yellow")))
           (x (readq-extract-highlight (cons book h) t)))
      (should (readq--extract-p x))
      (should (eq (readq--get x :status) 'finished))
      (should (equal (readq--get x :pen) "yellow"))
      (should (member "important" (readq--get x :tags)))
      (should-not (readq--get book :highlights))
      (should (= (length (pdf-canvas-annotations 2)) 1)))))

(provide 'readq-canvas-test)
;;; readq-canvas-test.el ends here
