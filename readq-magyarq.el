;;; readq-magyarq.el --- magyarq transcripts in the queue -*- lexical-binding: t; -*-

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

;;; Code:

(require 'readq-media)

;;;; magyarq transcripts

;; readq works with magyarq (https://github.com/n0w1ht/magyarq), if it
;; is installed: `readq-add-magyarq' queues a transcript, a folder of
;; magyarq's.  It opens in `magyarq-listen-mode' at the sentence where
;; you stopped; when you move on, readq keeps the time you listened,
;; the furthest time played and how much of the transcript that is.  It is
;; finished at its end, as audio is (`readq-media-finish-at-end').

(declare-function magyarq-listen-open "ext:magyarq-listen" (dir &optional start))
(declare-function magyarq-listen-furthest "ext:magyarq-listen" (&optional buffer))
(declare-function magyarq-listen-transcript "ext:magyarq-listen" (&optional buffer))
(declare-function magyarq-listen-library "ext:magyarq-listen" ())
(declare-function magyarq-listen-info "ext:magyarq-listen" (dir))

(defvar readq--magyarq-session nil
  "The transcript being listened to, or nil.
A plist (:id ID :buffer BUFFER :started TIME :from SECONDS), :from
being the time it was opened at.")

(defun readq--magyarq-dir-p (file)
  "Return `magyarq' when FILE is the folder of a magyarq transcript."
  (and (file-directory-p file)
       (file-exists-p (expand-file-name "transcript.json" file))
       'magyarq))

(defun readq-magyarq-p (item)
  "Return non-nil when ITEM is a magyarq transcript."
  (and (not (readq--extract-p item))
       (eq (readq--get (readq--item-book item) :format) 'magyarq)))

(defun readq--magyarq-load ()
  "Load magyarq's transcripts, or say it is missing."
  (unless (require 'magyarq-listen nil t)
    (user-error "magyarq is not installed; it is needed for transcripts")))

;;;###autoload
(defun readq-add-magyarq (dir priority &optional title tags)
  "Add the magyarq transcript in DIR to the queue with PRIORITY and TITLE.
TAGS is a list of tags, see `readq-set-tags'.  Interactively, choose
from magyarq's transcripts; the one you are in comes first.  Return
the item."
  (interactive
   (progn
     (readq--magyarq-load)
     (let* ((library (or (magyarq-listen-library)
                         (user-error "No transcripts yet; make one with M-x magyarq-listen-add")))
            (here (magyarq-listen-transcript))
            (default (car (rassoc here library)))
            (dir (cdr (assoc (completing-read (format-prompt "Add transcript" default)
                                              library nil t nil nil default)
                             library))))
       (when (readq--book-by-file dir)
         (user-error "Already in your queue: %s" (alist-get 'title (magyarq-listen-info dir))))
       (list dir
             (readq--read-priority)
             (read-string "Title: " (alist-get 'title (magyarq-listen-info dir)))
             (and readq-ask-tags (readq--read-tags "Tags (optional): "))))))
  (unless (readq--magyarq-dir-p dir)
    (user-error "Not a magyarq transcript: %s" dir))
  (readq--magyarq-load)
  (let* ((info (magyarq-listen-info dir))
         (duration (alist-get 'duration info))
         (item (readq-add-book dir priority
                               (if (or (null title) (string-empty-p title))
                                   (alist-get 'title info)
                                 title)
                               tags)))
    (when (and (numberp duration) (> duration 0))
      (readq--put item :total (float duration))
      (readq--save)
      (readq--queue-changed))
    (when (called-interactively-p 'interactive)
      (message "Added \"%s\" with priority %s" (readq--get item :title) priority))
    item))

(defun readq--open-magyarq (item)
  "Open the transcript ITEM where you stopped, and start a session.
Return t."
  ;; Not `readq--missing-p' alone: it remembers for a while.
  (unless (and (not (readq--missing-p item))
               (readq--magyarq-dir-p (readq--get item :file)))
    (user-error "Missing transcript: %s" (readq--get item :file)))
  (readq--magyarq-load)
  (when readq--magyarq-session (readq--magyarq-finish))
  ;; Added with `readq-add-book', it doesn't know its length yet.
  (unless (readq--get item :total)
    (let ((duration (alist-get 'duration (magyarq-listen-info (readq--get item :file)))))
      (when (and (numberp duration) (> duration 0))
        (readq--put item :total (float duration)))))
  (let* ((time (readq--get item :time))
         (start (and time
                     (not (eq (readq--get item :status) 'finished))
                     (not (readq--at-end-p item))
                     time))
         (buf (magyarq-listen-open (readq--get item :file) start)))
    (with-current-buffer buf
      (add-hook 'kill-buffer-hook #'readq--magyarq-left nil t)
      (add-hook 'quit-window-hook #'readq--magyarq-left nil t))
    (setq readq--magyarq-session
          (list :id (readq--get item :id) :buffer buf :started (float-time)
                :from (or start 0)))
    (message "Listening to \"%s\" from %s" (readq--get item :title)
             (readq--format-time (or start 0)))
    t))

(defun readq--magyarq-left ()
  "Save the session when you quit its transcript or kill its buffer."
  (when (and readq--magyarq-session
             (eq (plist-get readq--magyarq-session :buffer) (current-buffer)))
    (readq--magyarq-finish)))

(defun readq--magyarq-finish ()
  "Save the transcript session: time listened, place and progress.
Return the item."
  (let* ((session readq--magyarq-session)
         (item (readq--book-by-id (plist-get session :id)))
         (buf (plist-get session :buffer)))
    (setq readq--magyarq-session nil)
    (when item
      ;; The furthest time played, so that playing an earlier word again
      ;; doesn't take you back; but not before where it was opened.
      (let* ((furthest (and (buffer-live-p buf) (magyarq-listen-furthest buf)))
             (time (and furthest (max furthest (plist-get session :from))))
             (from-time (readq--get item :time))
             (from (or (readq--get item :progress) 0))
             (total (readq--get item :total))
             (secs (min (round (- (float-time) (plist-get session :started)))
                        (* 60 readq-external-max-session-minutes))))
        (when time
          (readq--put item :time (float time))
          (when (and total (> total 0))
            (readq--put item :progress (max 0.0 (min 1.0 (/ time (float total)))))))
        (readq--add-seconds item secs)
        (when (or (>= secs readq-min-session-seconds)
                  (and time (or (null from-time) (> (abs (- time from-time)) 1))))
          (readq--count-session item nil from secs))
        (when (and readq-media-finish-at-end (readq--at-end-p item))
          (readq--put item :status 'finished :finished-on (readq--today)))
        (readq--save)
        (readq--queue-changed)
        (message "Saved \"%s\"%s" (readq--get item :title)
                 (if (eq (readq--get item :status) 'finished)
                     " — finished"
                   (format " at %s, comes back %s"
                           (readq--format-time (or (readq--get item :time) 0))
                           (readq--get item :due))))))
    item))

(defun readq--magyarq-stop-quietly ()
  "Save the transcript session if there is one, without complaining."
  (when readq--magyarq-session (ignore-errors (readq--magyarq-finish))))

;; How transcripts are recognized, opened, finished and saved with the rest.
(add-hook 'readq-format-functions #'readq--magyarq-dir-p)
(readq--add-opener 25 #'readq-magyarq-p #'readq--open-magyarq)
(readq--add-finisher 25 (lambda () readq--magyarq-session) #'readq--magyarq-finish)
(add-hook 'readq-save-all-hook #'readq--magyarq-stop-quietly)

(provide 'readq-magyarq)
;;; readq-magyarq.el ends here
