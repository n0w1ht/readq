;;; readq-magyarq-test.el --- Tests for magyarq transcripts in readq -*- lexical-binding: t; -*-

;; Run with:
;;   emacs -Q --batch -L . -L test -l test/readq-magyarq-test.el \
;;     -f ert-run-tests-batch-and-exit
;;
;; magyarq is not loaded: its functions are faked, and the transcripts
;; are folders made in the test directory.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'json)
(require 'readq)
(require 'readq-test)
(require 'readq-extract-test)

(defvar readq-mqtest--opened nil
  "Calls to the fake `magyarq-listen-open', newest first: (DIR START).")

(defvar readq-mqtest--pos nil
  "What the fake `magyarq-listen-position' says was last played.")

(defvar readq-mqtest--furthest nil
  "What the fake `magyarq-listen-furthest' says; nil means `readq-mqtest--pos'.")

(defun readq-mqtest--transcript (name &optional duration)
  "Make a transcript folder NAME of DURATION seconds (default 100); return it."
  (let ((dir (expand-file-name name readq-test--dir)))
    (make-directory dir t)
    (with-temp-file (expand-file-name "transcript.json" dir)
      (insert "{}"))
    (with-temp-file (expand-file-name "meta.json" dir)
      (insert (json-encode `((title . ,(concat "Hallgatás " name))
                             (source . "https://example.com")
                             (duration . ,(or duration 100.0))))))
    dir))

(defmacro readq-mqtest--with-db (&rest body)
  "Run BODY with an empty queue and a fake magyarq."
  (declare (indent 0))
  `(readq-xtest--with-db
     (let ((readq-mqtest--opened nil)
           (readq-mqtest--pos nil)
           (readq-mqtest--furthest nil)
           (readq--magyarq-session nil)
           (readq-min-session-seconds 60)
           (readq-media-finish-at-end t))
       (cl-letf (((symbol-function 'readq--magyarq-load) #'ignore)
                 ((symbol-function 'magyarq-listen-open)
                  (lambda (dir &optional start)
                    (push (list dir start) readq-mqtest--opened)
                    (let ((buf (generate-new-buffer "*magyarq-listen: test*")))
                      (with-current-buffer buf (setq-local readq-mqtest--dir dir))
                      (set-buffer buf)
                      buf)))
                 ((symbol-function 'magyarq-listen-position)
                  (lambda (&optional _buffer) readq-mqtest--pos))
                 ((symbol-function 'magyarq-listen-furthest)
                  (lambda (&optional _buffer) (or readq-mqtest--furthest readq-mqtest--pos)))
                 ((symbol-function 'magyarq-listen-transcript)
                  (lambda (&optional buffer)
                    (buffer-local-value 'readq-mqtest--dir (or buffer (current-buffer)))))
                 ((symbol-function 'magyarq-listen-info)
                  (lambda (dir)
                    (with-temp-buffer
                      (insert-file-contents (expand-file-name "meta.json" dir))
                      (json-parse-buffer :object-type 'alist))))
                 ((symbol-function 'magyarq-listen-library)
                  (lambda ()
                    (mapcar (lambda (d) (cons (file-name-nondirectory d) d))
                            (directory-files readq-test--dir t "\\`t")))))
         (unwind-protect (progn ,@body)
           (dolist (b (buffer-list))
             (when (string-prefix-p "*magyarq-listen: test" (buffer-name b))
               (let ((kill-buffer-hook nil)) (kill-buffer b)))))))))

(defvar-local readq-mqtest--dir nil "The folder of a fake transcript buffer.")

(defun readq-mqtest--add (name &optional duration)
  "Add a transcript NAME of DURATION seconds to the queue; return the item."
  (readq-add-magyarq (readq-mqtest--transcript name duration) 30))

(defun readq-mqtest--listen (item secs pos)
  "Open ITEM, listen for SECS seconds up to POS, and move on."
  (readq-open item)
  (plist-put readq--magyarq-session :started (- (float-time) secs))
  (setq readq-mqtest--pos pos)
  (readq-finish-session))

;;;; Adding

(ert-deftest readq-mqtest-add ()
  "A transcript is queued with its title and length."
  (readq-mqtest--with-db
    (let ((item (readq-mqtest--add "t1")))
      (should (eq (readq--get item :format) 'magyarq))
      (should (equal (readq--get item :title) "Hallgatás t1"))
      (should (= (readq--get item :total) 100.0))
      (should-error (readq-add-magyarq (readq--get item :file) 30) :type 'user-error))))

(ert-deftest readq-mqtest-kind-and-format ()
  "A transcript folder is of the magyarq format, other folders aren't."
  (readq-mqtest--with-db
    (let ((item (readq-mqtest--add "t1")))
      (should (eq (readq--format (readq--get item :file)) 'magyarq))
      (should-not (readq--format readq-test--dir))
      (should (equal (readq--kind item) "magyarq"))
      (should (equal (readq--position-string item) "0:00 / 1:40")))))

;;;; Opening

(ert-deftest readq-mqtest-open-resumes ()
  "A transcript opens where you stopped, or at the top once done."
  (readq-mqtest--with-db
    (let ((item (readq-mqtest--add "t1")))
      (readq--put item :time 40.0)
      (readq-open item)
      (should (equal (car readq-mqtest--opened) (list (readq--get item :file) 40.0)))
      (should (eq (plist-get readq--magyarq-session :id) (readq--get item :id)))
      (let ((readq-media-finish-at-end nil))
        (readq--put item :progress 0.995)
        (readq-open item)
        (should (eq (readq--get item :status) 'active))
        (should-not (cadr (car readq-mqtest--opened))))
      (readq--put item :progress 0.4 :status 'finished)
      (readq-open item)
      (should-not (cadr (car readq-mqtest--opened))))))

(ert-deftest readq-mqtest-missing ()
  "A transcript whose folder is gone is missing, and doesn't open."
  (readq-mqtest--with-db
    (let ((item (readq-mqtest--add "t1"))
          (readq-file-check-seconds 0))
      (delete-directory (readq--get item :file) t)
      (should (readq--missing-p item))
      (should-error (readq-open item) :type 'user-error)
      (should-not readq-mqtest--opened))))

;;;; Saving

(ert-deftest readq-mqtest-finish-saves-place ()
  "Moving on keeps the time listened, the place and the progress."
  (readq-mqtest--with-db
    (let ((item (readq-mqtest--add "t1")))
      (readq-mqtest--listen item 120 60.0)
      (should-not readq--magyarq-session)
      (should (= (readq--get item :time) 60.0))
      (should (= (readq--get item :progress) 0.6))
      (should (= (readq--get item :sessions) 1))
      (should (= (readq--get item :seconds) 120))
      (should (string> (readq--get item :due) (readq--today))))))

(ert-deftest readq-mqtest-nothing-played ()
  "A short session with nothing played keeps the place and doesn't count."
  (readq-mqtest--with-db
    (let ((item (readq-mqtest--add "t1")))
      (readq--put item :time 40.0 :progress 0.4)
      (readq-mqtest--listen item 10 nil)
      (should (= (readq--get item :time) 40.0))
      (should (= (readq--get item :progress) 0.4))
      (should (= (readq--get item :sessions) 0))
      (should (= (readq--get item :seconds) 10)))))

(ert-deftest readq-mqtest-finished-at-end ()
  "A transcript heard to its end is finished, unless that is turned off."
  (readq-mqtest--with-db
    (let ((item (readq-mqtest--add "t1")))
      (readq-mqtest--listen item 120 99.5)
      (should (eq (readq--get item :status) 'finished)))
    (let ((item (readq-mqtest--add "t2"))
          (readq-media-finish-at-end nil))
      (readq-mqtest--listen item 120 99.5)
      (should (eq (readq--get item :status) 'active)))))

(ert-deftest readq-mqtest-unknown-duration ()
  "Without a length, the place is kept but there is no progress."
  (readq-mqtest--with-db
    (let ((item (readq-mqtest--add "t1" 0)))
      (should-not (readq--get item :total))
      (readq-mqtest--listen item 120 30.0)
      (should (= (readq--get item :time) 30.0))
      (should (= (or (readq--get item :progress) 0) 0)))))

(ert-deftest readq-mqtest-kill-buffer-finishes-once ()
  "Killing the transcript's buffer saves the session, once."
  (readq-mqtest--with-db
    (let ((item (readq-mqtest--add "t1")))
      (readq-open item)
      (plist-put readq--magyarq-session :started (- (float-time) 120))
      (setq readq-mqtest--pos 30.0)
      (kill-buffer (plist-get readq--magyarq-session :buffer))
      (should-not readq--magyarq-session)
      (should (= (readq--get item :time) 30.0))
      (should (= (readq--get item :sessions) 1))
      (should-error (readq-finish-session) :type 'user-error)
      (should (= (readq--get item :sessions) 1)))))

(ert-deftest readq-mqtest-open-other-saves-first ()
  "Opening another transcript saves the one you were listening to."
  (readq-mqtest--with-db
    (let ((a (readq-mqtest--add "t1"))
          (b (readq-mqtest--add "t2")))
      (readq-open a)
      (plist-put readq--magyarq-session :started (- (float-time) 120))
      (setq readq-mqtest--pos 50.0)
      (readq-open b)
      (should (= (readq--get a :time) 50.0))
      (should (= (readq--get a :sessions) 1))
      (should (eq (plist-get readq--magyarq-session :id) (readq--get b :id))))))

(ert-deftest readq-mqtest-earlier-word-keeps-place ()
  "Playing an earlier word doesn't move the place back."
  (readq-mqtest--with-db
    (let ((item (readq-mqtest--add "t1")))
      (readq--put item :time 80.0 :progress 0.8)
      (readq-mqtest--listen item 120 0.2)
      (should (= (readq--get item :time) 80.0))
      (should (= (readq--get item :progress) 0.8)))
    (let ((item (readq-mqtest--add "t2")))
      (setq readq-mqtest--furthest 60.0)
      (readq-mqtest--listen item 120 20.0)
      (should (= (readq--get item :time) 60.0)))))

(ert-deftest readq-mqtest-finished-starts-again ()
  "A finished transcript opened again starts from the top."
  (readq-mqtest--with-db
    (let ((item (readq-mqtest--add "t1")))
      (readq--put item :time 99.5 :progress 0.995 :status 'finished)
      (setq readq-mqtest--furthest nil)
      (readq-mqtest--listen item 120 10.0)
      (should (= (readq--get item :time) 10.0))
      (should (= (readq--get item :progress) 0.1)))))

(ert-deftest readq-mqtest-missing-just-checked ()
  "A transcript gone since readq last looked doesn't open."
  (readq-mqtest--with-db
    (let ((item (readq-mqtest--add "t1"))
          (readq-file-check-seconds 30))
      (should-not (readq--missing-p item))
      (delete-file (expand-file-name "transcript.json" (readq--get item :file)))
      (should-error (readq-open item) :type 'user-error)
      (should-not readq-mqtest--opened))))

(ert-deftest readq-mqtest-trailing-slash ()
  "A folder named with a slash at the end is the same transcript."
  (readq-mqtest--with-db
    (let* ((dir (readq-mqtest--transcript "t1"))
           (item (readq-add-book (file-name-as-directory dir) 30 "T")))
      (should-not (string-suffix-p "/" (readq--get item :file)))
      (should-error (readq-add-magyarq dir 30) :type 'user-error)
      (should-not (readq--get item :total))
      (readq-open item)
      (should (= (readq--get item :total) 100.0)))))

(ert-deftest readq-mqtest-quit-window-finishes ()
  "Leaving the transcript with `quit-window' saves the session."
  (readq-mqtest--with-db
    (let ((item (readq-mqtest--add "t1")))
      (readq-open item)
      (plist-put readq--magyarq-session :started (- (float-time) 120))
      (setq readq-mqtest--pos 30.0)
      (with-current-buffer (plist-get readq--magyarq-session :buffer)
        (run-hooks 'quit-window-hook))
      (should-not readq--magyarq-session)
      (should (= (readq--get item :time) 30.0)))))

(ert-deftest readq-mqtest-doctor ()
  "The setup check looks for magyarq only when transcripts are queued."
  (readq-mqtest--with-db
    (let ((readq--doctor-results nil)
          (readq--doctor-items nil))
      (cl-letf (((symbol-function 'locate-library) #'ignore))
        (readq--doctor-magyarq)
        (should (eq (car (car readq--doctor-results)) 'info))
        (setq readq--doctor-items (list (readq-mqtest--add "t1")))
        (readq--doctor-magyarq)
        (should (eq (car (car readq--doctor-results)) 'fail)))
      (cl-letf (((symbol-function 'locate-library) (lambda (_) "/x/magyarq-listen.el")))
        (readq--doctor-magyarq)
        (should (eq (car (car readq--doctor-results)) 'ok))))))

(provide 'readq-magyarq-test)
;;; readq-magyarq-test.el ends here
