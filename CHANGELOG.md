# Changelog

## 1.1.0 — 2026-11-27

- Tabs are now Today/Entries, Search, Stats, Archive, Settings. The separate Today tab is gone: writing today's entry is
  part of the normal new-entry and edit flow (New entry opens the editor dated today).
- The first tab shows a sun and "Today" while the feed is showing today's posts, and a book and "Entries" otherwise.
- New Search tab: search words and #tags, tag chips, /prompt writing prompts and /ask (Ask AI), with matching posts.

## 1.0.0 — 2026-11-27

First release of **ERs Log** (previously developed as “Ten Rolls of Parchment”), for the browser and iPhone/iPad.

- Journals with autosaving entries: date, mood, Markdown text, inline `#tags`; no titles.
- Short (under 320 characters) and long entries, inferred automatically. Short entries can carry up to three photos or one
  video of up to two minutes, and can be shared.
- New photo post: take photos or record video (stops at two minutes) or pick files, then write the caption.
- Instagram-style feed with swipeable media and ~320-character captions; filters All / Starred / On this day.
- Search bar with `/prompt` (writing prompts) and `/ask` / Ask AI (questions about your journal, answered by your local
  model). No prompts or AI in entry views.
- Share short entries to Instagram or X with an optional AI-drafted caption; prompts editable per platform.
- Stats tab: entries, words, streak, today's goal (250 / 320 / 640 / 1000 words), and a streak card with week, month
  and year views.
- Archive with restore and permanent delete.
- Dark/light themes and 15 accent colours (7 neon).
- Settings in numbered, collapsible sections; iOS Face ID / passcode lock.
- Local AI connection (any server with `/api/models` and `/api/complete`), plus the Apple on-device model on iOS.
- Backup ZIPs that move journals, media and settings between the web app and iOS; older backups still import.
- Local-only web server (127.0.0.1, host and cross-site checks, strict CSP).
