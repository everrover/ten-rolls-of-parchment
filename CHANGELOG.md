# Changelog

## Unreleased

- The editor's writing area and Preview start at about four lines and grow with the text, instead of filling half the
  screen.

## 1.2.0 — 2026-11-27

- **Ask AI is a chat** (Search tab): follow-up questions keep the conversation and its scope; **New chat** starts over.
  Each answer shows its scope, how many entries it used (in full, via AI notes, via daily or weekly summaries) and links
  to them.
- **Scope and filters in the question.** By default the last 7 days, at most 24 entries. Widen or narrow it with
  `last 3 months`, `this week`, `this year`, `in 2025`, `yesterday`, `mood:great`, `weather:rainy`, `place:Lisbon` and
  `#tags`.
- **Fits the model's context.** The newest entries go in full; older ones through weekly or daily summaries or AI notes,
  within a budget taken from the model's context size (or set in Settings).
- **AI notes** for each entry: a short summary, topic tags, and a description of each photo (and of a video when it fits
  the model's context), sent one by one to models that accept images. Open them from an entry (✦ on the web, More ›
  View AI notes on iOS), next to Export and Archive.
- **Daily and weekly summaries.** Each finished day gets a summary. When a week (Monday–Sunday) ends, a summary that
  names its three most interesting moments is posted to your feed as "Week in review" (you can remove it from the feed).
- **Settings › Summaries & Ask AI**: summarize automatically (on by default; runs only with a model available), Summarize
  now, and the Ask AI context size. The instructions for notes, photo descriptions, daily and weekly summaries are
  editable in AI prompts.
- **Place and weather on entries**: a place name, your location (Locate, or automatically for new entries if you turn
  it on), weather and temperature. Shown on posts, searchable, and usable as Ask AI filters.
- Database schema 3 and backup format 3 (with place, weather, notes and summaries). Older databases migrate on start;
  older backups still import.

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
