# magyarq transcripts in the readq queue — design

## Why

Hormoz listens to Hungarian transcripts in magyarq (`magyarq-listen-mode`:
word-by-word audio, grammar, English) and reads everything else through
readq. They want transcripts to come up in the queue like any other item,
spread over short sessions, resuming where they stopped, with real
progress.

## Goals

- `M-x readq-add-magyarq` queues a magyarq transcript (a folder with
  `transcript.json`, `audio.opus`, `meta.json`).
- `readq-next` / `readq-open` opens it in `magyarq-listen-mode` at the
  place last reached, with all of magyarq's keys working.
- Leaving it (`readq-next`, `readq-finish-session`, killing the buffer,
  quitting Emacs) records the seconds spent, the position reached, the
  progress (position / duration) and reschedules it; it is finished at
  the end, as media is (`readq-media-finish-at-end`).

## Non-goals

- Marks or extracts from a transcript (magyarq has its own cards and clips).
- Sections / tables of contents of a transcript.
- `readq-add-directory` picking up transcript folders.

## Anti-goals

- readq must not require magyarq, and magyarq must not require readq.
- No change to how magyarq behaves when used on its own.

## Approaches

1. **Resume + progress (picked by Hormoz).** Small API additions in
   magyarq (open at a time; ask the position reached), readq stores the
   time and progress as it does for media.
2. Timing only: readq-only, opens at the top each time, progress by hand.
   Rejected: long podcasts are taken in several sittings.

## Design

**magyarq (`magyarq-listen.el`):**
- `magyarq-listen-open` takes an optional START (seconds): point goes to
  the sentence holding that time instead of the first one. It doesn't
  start playing.
- The time mpv last reported is kept per transcript buffer; a public
  `magyarq-listen-position` returns it for a buffer (nil if nothing was
  played there).

**readq (new `readq-magyarq.el`, loaded by `readq.el` like the other
optional modules; magyarq loaded lazily, `declare-function "ext:magyarq-listen"`):**
- A `magyarq` format: `:file` is the transcript folder, `:total` the
  duration from `meta.json`, `:time` the position reached, title from
  `meta.json`.
- `readq-add-magyarq`: completes over magyarq's transcripts (defaulting
  to the one in the current buffer), then priority/title/tags as
  `readq-add-book` does; refuses one already queued.
- Opener (`readq--add-opener`): opens the transcript at `:time` (top if
  finished or at the end) and starts a session.
- Finisher (`readq--add-finisher`) and `kill-buffer-hook` /
  `readq-save-all-hook`: save seconds (capped by
  `readq-external-max-session-minutes`), `:time` from
  `magyarq-listen-position` (unchanged if nothing played), `:progress`,
  count the session, finish at the end.
- Dashboard kind shows "magyarq"; `readq-doctor` gets a check that
  magyarq is found when such items are queued; a missing folder shows as
  missing, like a missing file.
- `readq--format` gets an extension point (hook) so the core learns about
  transcript folders without naming the new module.

**Tests:** ERT in both repos, magyarq and mpv stubbed, temp folders only.
Manual and CHANGELOG updated in readq; magyarq manual mentions it.

## Left to the builder

The exact hook name for formats, the end-of-transcript threshold, and
whether progress is shown as time or percent in the dashboard (follow
media).
