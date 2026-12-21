# magyarq transcripts in readq — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Queue magyarq transcripts in readq; they open in `magyarq-listen-mode` where you stopped, and readq records time, position and progress.

**Architecture:** magyarq gets a small public API (open at a time, position reached, library, info, transcript of a buffer). readq's core gets a format hook and shows a transcript's position like media's; a new `readq-magyarq.el` adds the command, an opener and a finisher through the existing `readq--add-opener` / `readq--add-finisher` handlers, and a doctor check. Neither package requires the other.

**Tech Stack:** Emacs Lisp, ERT, `make compile` / `make test` in each repo.

**Spec:** `docs/superpowers/specs/2026-12-21-readq-magyarq-design.md` (readq repo)

## Global Constraints

- readq must not require magyarq, and magyarq must not require readq. readq calls magyarq through `declare-function ... "ext:magyarq-listen"` and `(require 'magyarq-listen nil t)` at use time.
- No change to how magyarq behaves when used on its own.
- readq: `Package-Requires` 27.1, no newer APIs without a fallback; `make check` clean (warnings are errors). Core (`readq-core.el`) never names higher modules: add a hook.
- magyarq: `make compile` and `make test` clean; symbols `magyarq-listen-` / `magyarq-listen--`; no audio, model or network in tests.
- Tests never touch `~/notes/` (the live queue and transcripts): temp folders only (`readq-xtest--with-db`, `magyarq-listen-test--with-library`).
- Work on a branch `readq-magyarq` in each repo (both are on `main`); commit per task, messages in the repo's style (a sentence title, then prose), ending with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. No push.
- Don't leave `.elc` files in either repo (`make compile` removes them).

## Review Focus

1. A queued transcript whose folder was deleted or moved: shown missing, and opening it is a `user-error "Missing transcript: …"`, not a crash in magyarq.
2. Opening a transcript while another's session runs (or opening the same one again): the running session is saved first, once.
3. A session in which nothing was played: `:time` stays as it was; the session counts only if it lasted `readq-min-session-seconds`.
4. A finished transcript, or one at its end, opens at the top, not at the end.
5. A transcript whose duration is unknown (nil or 0): no progress computed, no division by zero, position shows "m:ss / ?".

---

### Task 1: magyarq public API for readq

**Repo:** `~/.emacs.d/lisp/magyarq`

**Files:**
- Modify: `magyarq-listen.el` (`magyarq-listen-open` ~431, `magyarq-listen--event` ~619, `magyarq-listen--library` ~418, `magyarq-listen--meta` ~402)
- Test: `test/magyarq-listen-test.el`
- Docs: header commentary of `magyarq-listen.el`, `README.md` (one line: transcripts can be queued in readq with `M-x readq-add-magyarq`), `doc/magyarq.texi` (a short "In readq" node/paragraph in the listening chapter with `@findex magyarq-listen-position`), `make info`.

**Interfaces:**
- Produces:
  - `(magyarq-listen-open DIR &optional START)` — START in seconds; point goes to the start of the sentence holding the word spoken at START (`magyarq-listen--word-at-time` → `magyarq-listen--sentence-start`); before the first word or nil → current behaviour (first word). Doesn't play. Returns the buffer.
  - `(magyarq-listen-position &optional BUFFER)` → float seconds mpv last reported while playing BUFFER's audio, or nil if nothing was played since it was opened. Kept in a new `defvar-local magyarq-listen--position`, set in the `"time-pos"` branch of `magyarq-listen--event` inside `magyarq-listen--buffer` (when live).
  - `(magyarq-listen-transcript &optional BUFFER)` → the transcript folder of BUFFER (`magyarq-listen--dir`), or nil if it isn't a transcript.
  - `(magyarq-listen-library)` → alist `(LABEL . DIR)`, newest first (public name for `magyarq-listen--library`; keep the private one as the implementation or make it an alias, callers inside magyarq unchanged).
  - `(magyarq-listen-info DIR)` → alist with `title`, `source`, `duration` (public name for `magyarq-listen--meta`).

- [ ] **Step 1: Branch** — `git switch -c readq-magyarq`.
- [ ] **Step 2: Write the failing tests**

```elisp
(ert-deftest magyarq-listen-test-open-at-time ()
  "Opened at a time, point is at the start of that sentence."
  (magyarq-listen-test--with-library
    (let ((dir (magyarq-listen-test--write-segments
                root (list (magyarq-listen-test--said "Egy." 0.0 nil)
                           (magyarq-listen-test--said "Kettő." 0.4 nil)))))
      (cl-letf (((symbol-function 'pop-to-buffer-same-window) #'set-buffer))
        (magyarq-listen-open dir 0.5))
      (unwind-protect (should (looking-at "Kettő\\."))
        (kill-buffer)))))

(ert-deftest magyarq-listen-test-open-at-nil-time-is-first-word ()
  ;; START nil and START 0.0 before any word → (looking-at "Egy\\.")
  )

(ert-deftest magyarq-listen-test-position ()
  "The position is the last time mpv reported for the buffer playing."
  (magyarq-listen-test--with-player
    (should-not (magyarq-listen-position))
    (setq magyarq-listen--buffer (current-buffer))
    (magyarq-listen-test--time 12.5)
    (should (= (magyarq-listen-position) 12.5))
    (should (= (magyarq-listen-position (current-buffer)) 12.5))))

(ert-deftest magyarq-listen-test-position-other-buffer ()
  ;; a time reported while buffer A plays leaves buffer B's position nil
  )

(ert-deftest magyarq-listen-test-transcript-and-info ()
  (magyarq-listen-test--with-library
    (let ((dir (magyarq-listen-test--make root "a" "Első")))
      (should (equal (alist-get 'title (magyarq-listen-info dir)) "Első"))
      (should (= (alist-get 'duration (magyarq-listen-info dir)) 2.0))
      (should (equal (cdar (magyarq-listen-library)) dir))
      (cl-letf (((symbol-function 'pop-to-buffer-same-window) #'set-buffer))
        (magyarq-listen-open dir))
      (unwind-protect
          (should (equal (magyarq-listen-transcript) dir))
        (kill-buffer))
      (with-temp-buffer (should-not (magyarq-listen-transcript))))))
```

`magyarq-listen-test--write-segments (ROOT SEGMENTS)` → DIR is the folder-writing half of `magyarq-listen-test--with-segments`, factored out; that macro then calls it.

- [ ] **Step 3: Run, expect failures** — `make test` → the new tests fail (`void-function magyarq-listen-position`, wrong-number-of-arguments for `magyarq-listen-open`).
- [ ] **Step 4: Implement** the five interfaces above.
- [ ] **Step 5: Run** — `make compile && make test` → all pass, no warnings. Check `magyarq-listen-test-open-at-time` fails if the `START` handling is removed.
- [ ] **Step 6: Docs** as listed under Files; `make info`.
- [ ] **Step 7: Commit** — "Transcripts for other packages: open at a time, and the position reached" + prose + trailer.

---

### Task 2: readq core: a format hook, and a transcript's position

**Repo:** `~/.emacs.d/lisp/readq`

**Files:**
- Modify: `readq-core.el` (`readq--format` ~1270, `readq--position-string` ~1485)
- Test: `test/readq-formats-test.el`

**Interfaces:**
- Produces:
  - `(defvar readq-format-functions nil ...)` in readq-core.el, next to the other hooks: functions called with FILE; the first non-nil return is FILE's format. `readq--format` runs it (`run-hook-with-args-until-success`) after the URL check and before the extension lookup.
  - `readq--position-string` gives a `magyarq` item the media form: `"m:ss / m:ss"` from `:time` (0 if nil) and `:total` (`"?"` if nil).

- [ ] **Step 1: Branch** — `git switch -c readq-magyarq`.
- [ ] **Step 2: Failing tests**

```elisp
(ert-deftest readq-ftest-format-functions ()
  (let ((readq-format-functions
         (list (lambda (f) (and (string-suffix-p "/talk" f) 'magyarq)))))
    (should (eq (readq--format "/tmp/talk") 'magyarq))
    (should (eq (readq--format "/tmp/a.pdf") 'pdf))
    (should-not (readq--format "/tmp/other"))))

(ert-deftest readq-ftest-magyarq-position-string ()
  (should (equal (readq--position-string
                  (list :format 'magyarq :time 75.0 :total 1550.21))
                 "1:15 / 25:50"))
  (should (equal (readq--position-string (list :format 'magyarq)) "0:00 / ?")))
```

(Use whatever item constructor the file's other position tests use if `readq--get` needs more than a plist.)

- [ ] **Step 3: Run** `emacs -Q --batch -L . -L ../card-export -L ../readq-comic -L test -l test/readq-formats-test.el -f ert-run-tests-batch-and-exit` → the two fail.
- [ ] **Step 4: Implement.**
- [ ] **Step 5: Run** `make check` → clean.
- [ ] **Step 6: Commit** — "Formats from other packages, and a transcript's place shown as time".

---

### Task 3: `readq-magyarq.el`

**Repo:** `~/.emacs.d/lisp/readq`

**Files:**
- Create: `readq-magyarq.el` (`(require 'readq-media)`; header as the other modules; provide `readq-magyarq`)
- Modify: `readq.el` (`(require 'readq-magyarq)` after `readq-kokoro`; `readq--doctor-magyarq` added to `readq-doctor-functions`), `CLAUDE.md` layout list (one line)
- Test: `test/readq-magyarq-test.el` (create)
- Docs: `doc/readq.org` (a "magyarq transcripts" subsection next to audio and video: adding, resuming, progress, finishing; `make info`), `CHANGELOG.md` Unreleased entry.

**Interfaces:**
- Consumes: Task 1's `magyarq-listen-open DIR START`, `magyarq-listen-position BUFFER`, `magyarq-listen-transcript BUFFER`, `magyarq-listen-library`, `magyarq-listen-info DIR` (all `declare-function "ext:magyarq-listen"`); Task 2's `readq-format-functions`; readq's `readq-add-book`, `readq--put`, `readq--get`, `readq--missing-p`, `readq--at-end-p`, `readq--add-seconds`, `readq--count-session`, `readq--save`, `readq--queue-changed`, `readq--book-by-id`, `readq--format-time`, `readq-media-finish-at-end`, `readq-min-session-seconds`, `readq-external-max-session-minutes`.
- Produces:
  - `(readq--magyarq-dir-p FILE)` → non-nil when FILE is a directory holding `transcript.json`; on `readq-format-functions` returning `'magyarq`.
  - `(readq-magyarq-p ITEM)` → non-nil for a non-extract item whose book's `:format` is `magyarq`.
  - `(readq-add-magyarq DIR PRIORITY &optional TITLE TAGS)` autoloaded command → the book. Interactive: requires `magyarq-listen` (user-error "magyarq is not installed" if absent), completes over `magyarq-listen-library`, default `magyarq-listen-transcript` of the current buffer; title default from `magyarq-listen-info`. Calls `readq-add-book` (which rejects duplicates), then puts `:total` (float duration, if > 0) and saves.
  - `readq--magyarq-session`: nil or plist `(:id ID :buffer BUF :started FLOAT-TIME)`.
  - `(readq--open-magyarq ITEM)` opener at depth 25: user-error `"Missing transcript: %s"` if `readq--missing-p`; finishes a running magyarq session first; START = `:time` unless finished or `readq--at-end-p`; opens with `magyarq-listen-open`; adds buffer-local `kill-buffer-hook` → `readq--magyarq-finish`; message like media's ("Listening to \"%s\" from m:ss"); returns t.
  - `(readq--magyarq-finish)` → the item: clears the session first (so it runs once), secs = min(now − started, 60 × `readq-external-max-session-minutes`), time = `magyarq-listen-position` of the buffer if live and non-nil else unchanged; if time: `:time`, and `:progress` = time / `:total` clamped to [0,1] when `:total` > 0; `readq--add-seconds`; `readq--count-session` when secs ≥ `readq-min-session-seconds` or time moved by > 1 s; when `readq-media-finish-at-end` and `readq--at-end-p`, status `finished` with `:finished-on`; save, queue-changed, message "Saved \"%s\" at m:ss, comes back DATE" / "— finished". Registered with `readq--add-finisher 25 (lambda () readq--magyarq-session) #'readq--magyarq-finish`; also on `readq-save-all-hook` (quietly, only when a session runs).
  - `(readq--doctor-magyarq)`: if the queue has `magyarq` items, `ok` "magyarq" when `(locate-library "magyarq-listen")`, else `fail` "not found; needed for magyarq transcripts"; with none, `info`.

- [ ] **Step 1: Failing tests** in `test/readq-magyarq-test.el`. A macro `readq-mqtest--with-db` wraps `readq-xtest--with-db`, makes a fake transcript folder in `readq-test--dir` (`transcript.json` + `meta.json` with title "Hallgatás", duration 100.0), and stubs with `cl-letf`: `magyarq-listen-open` (records `(dir start)` in `opened`, returns a fresh buffer it creates), `magyarq-listen-position` (returns the variable `pos`), `magyarq-listen-info` (reads meta.json), `magyarq-listen-library`, `magyarq-listen-transcript`, and `require` of `magyarq-listen` succeeding (provide a feature in the test). Tests:

```elisp
(ert-deftest readq-mqtest-add ()
  ;; (readq-add-magyarq dir 30) → :format 'magyarq, :title "Hallgatás", :total 100.0
  ;; adding it again → user-error
  )
(ert-deftest readq-mqtest-open-resumes ()
  ;; :time 40.0 → readq-open calls magyarq-listen-open with (dir 40.0)
  ;; :status finished → start nil (or 0); progress 0.995 → start nil
  )
(ert-deftest readq-mqtest-finish-saves-place ()
  ;; open, pos 60.0, session :started pushed back 120 s, readq-finish-session
  ;; → :time 60.0, :progress 0.6, :sessions 1, :seconds 120, :due later than today
  )
(ert-deftest readq-mqtest-nothing-played ()
  ;; :time 40.0, pos nil, 10 s session → :time 40.0, :sessions 0, :seconds 10
  )
(ert-deftest readq-mqtest-finished-at-end ()
  ;; pos 99.5 of 100 → status finished; with readq-media-finish-at-end nil → active
  )
(ert-deftest readq-mqtest-kill-buffer-finishes-once ()
  ;; killing the transcript buffer saves; readq--magyarq-session nil afterwards;
  ;; :sessions incremented once
  )
(ert-deftest readq-mqtest-open-other-saves-first ()
  ;; session on A, open B → A saved (its :time set), session now B's
  )
(ert-deftest readq-mqtest-missing ()
  ;; delete the folder → readq--missing-p, readq-open → user-error "Missing transcript"
  )
(ert-deftest readq-mqtest-unknown-duration ()
  ;; :total nil, pos 30.0 → :time 30.0, :progress unchanged, no error
  )
(ert-deftest readq-mqtest-kind-and-format ()
  ;; readq--format on the folder → magyarq; readq--kind → "magyarq"
  )
```

- [ ] **Step 2: Run** `emacs -Q --batch -L . -L ../card-export -L ../readq-comic -L test -l test/readq-magyarq-test.el -f ert-run-tests-batch-and-exit` → fail (file missing).
- [ ] **Step 3: Implement** `readq-magyarq.el` and the `readq.el` changes per the Interfaces block.
- [ ] **Step 4: Run** `make check` → clean; confirm `readq-mqtest-finish-saves-place` fails if the `:time` update is removed.
- [ ] **Step 5: Docs** (`doc/readq.org`, `make info`, CHANGELOG, CLAUDE.md layout line).
- [ ] **Step 6: Try by hand without the live queue:** `emacs -Q` with `-L` for readq, magyarq and dictate, `readq-db-file` set to a temp file and `magyarq-listen-directory` to a copy of one transcript; add, open, play a few words, `readq-next`; check the saved `:time`. Report what was seen.
- [ ] **Step 7: Commit** — "Queue magyarq transcripts: they open where you stopped, with progress".
