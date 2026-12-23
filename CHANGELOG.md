# Changelog

What changed in readq, newest first. Version numbers follow [semantic versioning](https://semver.org/): the middle number goes up when something is added or changes how your files are stored, the last one for fixes.

## Unreleased

- **Other packages can add to an extract's note.** The functions in `readq-extract-metadata-functions` are asked about each new extract's book, and their tags and front matter lines go in the note when it is written, such as a `#+reference:` line with a paper's citation key.
- **Right-click in the dashboard.** With `context-menu-mode` on (Emacs 28 or later), right-clicking an item offers what you can do with it: open or review it, change its priority and schedule, pause or finish it, its tags, its note, and more for a book. It acts on the item clicked, wherever the cursor is, and shows the key of each entry. Below that, and on an empty line, is what concerns the whole queue: read next, search, add, what is shown, flashcards, workload and stats.
- **Fixed: overlapping highlights in a PDF were removed together.** Removing a highlight, or deleting an extract, also took out of the PDF any other highlight that covered more than half of the same text. Only the one meant goes now, and only it changes color with `C-c r w`.
- **Change the pen of a highlight in a PDF.** In pdf-canvas, `C-c r w` (`readq-pen`) with nothing selected now changes the pen of a highlight on the page shown, and its color in the file. It used to refuse. This needs a pdf-canvas with `pdf-canvas-change-color`; pdf-tools still cannot.
- **For menus: act on the highlight you click.** `(readq-mark-at-event EVENT)` returns the highlight or the extract under the mouse, also in a PDF shown in pdf-canvas. `readq-remove-highlight` and `readq-pen` take it as an argument, so that a right-click menu can remove that highlight or change its pen; `readq-extract-highlight` makes a highlight an extract. A PDF viewer gives `:place` and `:recolor-highlights` for this, see `readq-define-viewer`.
- **Hungarian transcripts from magyarq in the queue.** With magyarq installed, `M-x readq-add-magyarq` adds one of its transcripts, the one you are in first. It opens in magyarq at the sentence where you stopped; moving on, quitting it with `q` or killing its buffer saves the time you listened, the furthest place you played (an earlier word played again doesn't take you back) and how much is done, and it is finished at its end, as a recording is. `C-c r ?` checks that magyarq is found. Packages can teach readq other kinds of items with `readq-format-functions`.
- **Read Info manuals.** `M-x readq-add-info-manual` adds an Info manual, such as the Emacs Lisp introduction, to the queue; `C-c r a` on an `.info` file works too. readq reads it node by node, as an EPUB chapter by chapter: it remembers the node and the spot in it, shows your progress as "node 12/317", and keeps highlights and extracts for each node. A manual opens in an Info buffer of its own; following a link there to another manual leaves your place alone. `C-c r T` splits a manual into chapters: its nodes, nested as the manual nests them, each chapter going on to the end of its sections.
- **Hide highlights while you read.** `C-c r .` (`readq-toggle-marks`) hides the highlights and extracts of the book you are in, and shows them again. Hidden, they are still there: `C-c r ]` goes to them, and `C-c r e` on one makes it an extract. They stay hidden in that buffer, in other chapters too.
- **`C-c r ]` closes the note when it reaches a plain highlight.** The note of the extract before used to stay beside the book, as if it were the highlight's. It now closes, unless you changed it.
- **Fixed: an extract made from a highlight could take another highlight's passage.** Two highlights made in the same second got the same name, so `C-c r e` on the second made an extract of the first. Each highlight now has a name of its own.
- **Pens: highlight in different ways, as in org-remark.** `C-c r w` (`readq-pen`) highlights the selection with a pen you choose; on a highlight or an extract with nothing selected, it changes its pen. There are three pens, those of org-remark: *green*, the one `C-c r H` uses; *yellow*, underlined in gold, which tags its extracts "important"; and *red-line*, a wavy dark red underline, which tags them "review" and says "Review this" under the mouse. An extract made from a highlight keeps its pen and takes the pen's tags. Pens are set in `readq-pens`, where a pen can also give its extracts a priority and its PDF highlights a color.
- **Highlights and extracts look like org-remark's.** In an EPUB, a text or a web page, highlights now have org-remark's look, a green underline on a pale green background, and so do extracts. An extract has `(*)` after it, which says it has a note. `readq-extract-icon` changes or removes it.
- **readq tells you when it cannot find a passage you marked.** When a web page or a book's file changes, a highlight or an extract may no longer be found in it, and readq used to leave it out without a word. Now it says how many were not found when it shows the book (in an EPUB, the chapter). `C-c r N` (`readq-missing-marks`) lists them. Select where a passage is now and choose it to move it there; otherwise remove a highlight, or open an extract's note to see what it was.
- **Go from one highlight to the next, with its note beside the book.** In an EPUB, a text or a web page, `C-c r ]` (`readq-next-mark`) goes to the next highlight or extract, and `C-c r [` (`readq-previous-mark`) to the one before. On an extract, its note opens beside the book, as with `C-c r '`, but the cursor stays in the book; the next one takes its place. With `repeat-mode` on, keep pressing `]` or `[`. To move without opening notes, set `readq-mark-show-note` to nil.
- **Read PDFs and comics in Evince (Document Viewer).** On Linux, `C-c r v` (`readq-set-viewer`) now offers `evince`, and `readq-default-pdf-viewer` and `readq-default-comic-viewer` take it too. readq opens Evince at your page and reads the page back from what Evince remembers for the file, which it saves as you turn pages. Closing the PDF in Evince ends the session by itself; `C-c r n` takes the page even while it is still open. `C-c r ?` checks Evince, gio and D-Bus when you use it. The program is `readq-evince-program`.
- **readq no longer saves over a queue file another program changed.** If a second Emacs, or a program that syncs your notes, wrote `readq.eld` while this Emacs had it loaded, saving used to throw their changes away without a word. Now readq warns once and keeps what you do here unsaved until you choose: `M-x readq-reload-database` reads the file as it is now, `M-x readq-save-database` saves this Emacs's queue over it. Closing Emacs asks.
- **Faster dashboard and stats with a large queue.** Looking an item up used to count the whole queue each time, so the dashboard took 5 seconds with 20,000 items, and stats 3. They now take 1.4 seconds and 0.2.
- **Denote silos: a book's extracts in a notes folder of their own.** `C-c r @` (`readq-set-silo`), or `@` on the dashboard, keeps the notes of a book's extracts in another folder, such as `~/Pathology/notes/`; the notes already made move there. The silos offered are those of `denote-silo-directories`, or of the new option `readq-silos`. A book you add gets the silo whose parent folder holds its file, so a book in `~/Pathology/` keeps its extracts in `~/Pathology/notes/`. All books stay in one queue; notes are found by identifier in any silo. A book's org-srs cards file goes in its silo too.
- **Fixed: merging from a book said "Only extracts can be merged".** `readq-merge-extract` used to take the book you were reading, or the book on the dashboard row, as the extract to merge. It now takes the extract there, as `C-c r '` does (its note, its highlight, or one on the PDF page shown), and otherwise lets you choose from all extracts.

- **Denote commands work while editing an extract.** In the window of `C-c r '` (`readq-edit-extract`), Denote's commands, such as `C-c n k` for keywords, now act on the extract's note instead of asking for a file. The window shows the note in an indirect buffer, which visits no file; commands whose names match `readq-edit-extract-note-commands` (`denote-` by default) are now run in the note's own buffer. This works from a key or a menu, but not with `M-x`.
- **Click an extract's highlight in a PDF to open its note** beside the book, as `C-c r '` does. Other highlights and annotations still open pdf-tools' annotation editor. Turn it off with `readq-click-opens-extract`.

## 0.4.0 (2026-11-16)

- **For other packages: `readq-add-extract` and `readq-current-book`.** `(readq-current-book)` is the book of the queue shown in the current buffer; `(readq-add-extract TEXT :book BOOK :page PAGE :title TITLE :tags TAGS :keep t)` adds TEXT as an extract of it, `:keep` keeping it out of the queue. my-gptel-study uses them to put a model's answer in the queue (`C-c C-e` in an answer). Packages that called the internal `readq--create-extract` and `readq--buffer-book` can switch; those stay as they are.

## 0.3.0 (2026-11-16)

- **Three things to do with a passage.** `C-c r H` (`readq-highlight`) only highlights it: in a PDF the highlight is saved into the file, in green (`readq-highlight-color`); in an EPUB, a text or a web page readq remembers it and shows it again. `C-c r E` (`readq-extract-keep`) makes an extract that is kept as a note but never comes up. `C-c r e` makes an extract for review, as before. On a highlight with nothing selected, `C-c r e` or `C-c r E` makes it an extract; `C-c r J` (`readq-find-highlight`) jumps to a highlight; `C-u C-c r H` removes one.
- **Card drafts from a model.** `C-c r Q` (`readq-draft-cards`) asks the model gptel is set up with for a few cloze and question drafts of an extract. The one you choose is written into the note for you to correct. Needs the gptel package; nothing is exported by itself.
- **Failed cards send you back to the source.** When the card of an extract has failed `readq-card-lapse-threshold` times (3), the extract is due again today and opens with its place in the book beside it. org-srs failures are counted as you rate; Anki is asked once a day while it is running, or with `M-x readq-check-failed-cards`.
- **Exam mode.** `C-c r t` (`readq-exam`) takes a name, a date and tags, and plans back: reading with a deadline, then days for extracts only, then days for cards only, with the daily budget growing over the last two weeks. `C-c r L` shows the plan.
- **Changed key:** a book's extracts in Dired (`readq-visit-extracts`) moved from `E` to `Z`, in `C-c r` and on the dashboard, so that `C-c r E` sits next to `C-c r e`.
- **A manual in Emacs.** `C-h R readq`, or `C-c r h` (`readq-manual`), opens readq's Info manual: a practical guide by task, with an index of every command and option (`i`). Its source is `doc/readq.org`; `make info` rebuilds it.
- The README is now a short introduction; the details moved to the manual.

## 0.2.0 (2026-11-15)

### Changed: where and how things are stored

- **Extracts are Denote notes.** Each extract is one Org file in one flat folder (`~/notes/`), named and written the way Denote does it, with no property drawers. Extracts made before are turned into notes with `M-x readq-convert-extracts`; the old files are kept.
- **Figures live in `~/notes/figures/`**, with the same file names as before.
- **The queue file has a version number.** An older file is brought up to date step by step when it is read, and the daily backup made before that keeps the old one.
- Removed: `readq-group-extracts`, `readq-narrow-to-extract`, `readq-extracts-fallback-directory`.

### Changed: scheduling

- Books come back at a steady rhythm set by their priority, from every day to once a week (`readq-book-schedule`, `readq-book-min-interval`, `readq-book-max-interval`). Extracts still drift apart.
- An extract reviewed late gets credit for the wait (`readq-late-credit`).
- A short session moves an item less far than a full one (`readq-session-weight-floor`).
- New dates avoid days that are already full (`readq-schedule-fuzz`).
- An item pushed past the daily budget again and again waits longer each time, low priority first (`readq-overflow-stretch`, `readq-overflow-stretch-after`).

### Faster

- The dashboard is redrawn once after a command, and only while it is on screen; a hidden one is redrawn when you come back to it.
- The queue is written to disk a moment after the last change (`readq-save-delay`), not at every change. It is still written at once when Emacs closes.
- Whether a book's file is still there is checked every 30 seconds at most (`readq-file-check-seconds`), not at every look at the queue.
- Each item keeps the sessions of its last 400 days, and at least its last 20 (`readq-history-days`, `readq-history-length`), so the queue file stops growing. Reading stats look back a year at most and do not change.
- Looking up an item, a book's extracts or an extract's children no longer walks the whole queue.

### Inside

- **Viewers are a table.** What readq needs from pdf-tools, doc-view, nov.el or readq-comic (where am I, go there, what is selected) is declared with `readq-define-viewer`. Everything readq knows about pdf-canvas is now one file, `readq-pdf-canvas.el`, which is the example to follow for another viewer.
- **The files hear from each other through hooks**: `readq-queue-changed-hook`, `readq-reading-functions`, `readq-rescheduled-functions`, `readq-book-display-hook`, `readq-save-all-hook`. The core no longer names the dashboard, mpv, extracts or deadlines.
- **The setup check is made of small checks** listed in `readq-doctor-functions`, so an add-on can add its own.
- **Checks run on GitHub** for every change, on Emacs 30.1 and on the development version of Emacs: every file must compile without a warning, and the tests run with nov.el, consult, Denote, org-srs, multi-region, mpv and ripgrep installed.
- `make check` compiles and tests on your machine.
- `readq-version` holds the version number.

## 0.1.0 (2026-10-07 to 2026-11-15)

Everything before version numbers were kept: the queue with priorities, PDF, EPUB, comic, text, HTML, audio and video books, SumatraPDF, sections, tags and focus, the daily budget, deadlines, extracts and figures, flashcards for org-srs and Anki, extract search, stale extracts, reading stats, subset review, chapters in the dashboard, reading aloud with Kokoro, backups and the setup check.
