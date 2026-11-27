# ERs Log

A private, local journal for the browser and for iPhone/iPad. Write short or long
entries, add photos or a short video, tag things inline with `#hashtags`, keep a
streak, and — only when you ask — use your own local AI model to answer questions
about your journal or draft a post to share.

Nothing is hosted and there are no accounts. The web app runs on your computer
(`127.0.0.1` only); the iOS app keeps everything on the device. Both use the same
rules and the same backup format, so a journal can move between them.

**Version 1.2.0** — see [CHANGELOG.md](CHANGELOG.md).

---

## Contents

1. [Features](#features)
2. [Setup: web app](#setup-web-app)
3. [Setup: iPhone and iPad](#setup-iphone-and-ipad)
4. [Optional: local AI](#optional-local-ai)
5. [Backups and moving between devices](#backups-and-moving-between-devices)
6. [Privacy and security](#privacy-and-security)
7. [Development](#development)
8. [Troubleshooting](#troubleshooting)
9. [Roadmap: places, trips and maps](#roadmap-places-trips-and-maps)

---

## Features

**Writing**
- **New entry** opens the editor dated today (change the date to backdate);
  tap any post to edit it. Everything autosaves — 0.8 s after you stop typing,
  when you leave, and with ⌘/Ctrl+S.
- Entries have a date (backdating is fine), an optional mood, Markdown text with a
  Preview tab, and inline `#tags` highlighted as you type. No titles.
- **Short or long, automatically:** under **320 characters** an entry is *short*
  (it can carry media and can be shared); from 320 it is *long* and private.
- **Photos and video (short entries):** up to three photos, or one video of at
  most two minutes. **New photo post** (camera button) takes photos or records a
  video right away and opens a new entry for the caption.
- **Place and weather:** type a place, or tap **Locate** to add where you are
  (iOS also fills in the place name; the browser stores coordinates only). Pick
  the weather and, optionally, the temperature in °C. With *Settings › Writing ›
  Add my location to new entries* on, new entries get your location by
  themselves. Posts show it as “📍 Lisbon · 🌧️ Rainy 14°”.

**Tabs:** Today/Entries · Search · Stats · Archive · Settings.

**Reading**
- The first tab is the feed. While the post at the top of the screen is from
  today it reads **Today** with a sun; once you scroll past today's posts it
  reads **Entries** with a book.
- The feed is Instagram-style: media you can swipe through, then the
  caption (about 320 characters, “… more” for the rest). Filters: All, Starred,
  On this day (same date in earlier years). Share a short entry from its post.
- **Search** (second tab) does three things: type to search (`#tag` matches a tag
  exactly; places are searched too); `/prompt` (or the **Prompt** button) gives a
  writing prompt; `/ask …`, a leading `?`, or **Ask AI** starts a **chat** with your
  model about your journal (see [Ask AI and summaries](#ask-ai-and-summaries)).
- **Week in review:** when a week ends, your model's summary of it — with its three
  most interesting moments — is posted to the feed. Remove it with ✕ (Ask AI keeps
  using it).
- **Stats**: entries, words, streak and today's progress, plus a streak card —
  the last seven days, expandable to a month calendar and a year heatmap. Tap a
  day to see its entries.
- **Archive** keeps entries out of the feed and stats; permanent delete only from
  the archive, with confirmation.

**Everything else**
- Several journals (create, rename, switch).
- Dark and light themes with 15 accent colours, including 7 neons.
- Settings in numbered, collapsible sections (one open at a time): Display,
  Writing (daily goal: 250, 320, 640 or 1000 words; location for new entries),
  Local AI connection, Model, Summaries & Ask AI, AI prompts, Local data, About.
  iOS adds **Privacy** (Face ID / passcode lock).
- Word lookup is left to the system: on iPhone/iPad select a word → *Look Up*;
  in browsers use the built-in dictionary (macOS: Force Click or Ctrl+⌘+D;
  Chrome/Edge: right-click → *Search*/*Look up*).

---

## Setup: web app

**Requirements:** Node.js 24 or newer (`node --version`), npm, macOS/Linux/Windows.

```sh
git clone <this repository> ers-log      # or use the folder you have
cd ers-log
npm ci                                   # install exact dependencies
npm run build                            # production build
npm start                                # serves http://127.0.0.1:3002
```

Open **<http://127.0.0.1:3002>**. The first run creates `data/erslog.sqlite` and a
journal called *My Journal*.

| Command | What it does |
| --- | --- |
| `npm start` | Production server on 127.0.0.1:3002 (run `npm run build` first) |
| `npm run dev` | Development server with live reload on the same port |
| `npm test` | Node test suite |
| `npm run verify` | Tests + production build |

**Configuration** (optional, in `.env.local` — see `.env.example`):

| Variable | Default | Purpose |
| --- | --- | --- |
| `DATA_DIR` | `./data` | Where `erslog.sqlite` and `media/` live |

**Keep it running (optional).** Any process manager works; for example with
[pm2](https://pm2.keymetrics.io): `pm2 start npm --name ers-log -- start`. The app
binds to `127.0.0.1` only and refuses other host names, so it is not reachable
from other machines.

**Updating:** `git pull && npm ci && npm run build`, then restart. The database
migrates itself on start and keeps a copy of the old file first.

---

## Setup: iPhone and iPad

**Requirements:** a Mac with Xcode 26+, [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`), iOS/iPadOS 17+ on the device. A free Apple ID is enough.

1. Generate the project:
   ```sh
   cd ios
   cp Local.xcconfig.example Local.xcconfig   # first time only
   xcodegen generate
   open ERsLog.xcodeproj
   ```
2. In `ios/Local.xcconfig` set `DEVELOPMENT_TEAM` (Xcode › Settings › Accounts)
   and a unique `ERSLOG_BUNDLE_PREFIX`, e.g. `com.yourname.erslog`.
3. **Simulator:** choose the **ERsLog** scheme and an iPhone or iPad simulator,
   then Run (⌘R).
4. **Your device:** connect it, trust the Mac, turn on *Settings › Privacy &
   Security › Developer Mode*, pick it as the run destination and Run. With a free
   Apple ID, trust the developer under *Settings › General › VPN & Device
   Management*; free builds expire after 7 days (run again from Xcode — data stays).

Command line build and tests: see [ios/README.md](ios/README.md).

---

## Optional: local AI

ERs Log works fully without AI. If you run a model server on your own machine
(or LAN), it can:
- **Ask AI** (Search tab): a chat about your journal — see below.
- **AI notes and summaries**: notes for each entry, daily summaries and a weekly
  summary posted to your feed — see below.
- **Draft with AI** (Share on a short entry): write an Instagram caption or an X post.

Ask AI and share drafts send nothing until you press them. Notes and summaries run
in the background only while *Summarize automatically* is on (Settings ›
Summaries & Ask AI) and a model is available; turn it off and they run only when
you press *Summarize now* or *Make notes*. Nothing is ever posted outside the app.

### Ask AI and summaries

Small local models have small context windows, so ERs Log keeps short notes and
summaries and sends only what fits:

- **AI notes** (per entry, last 14 days automatically, any entry on request): a
  one- or two-sentence summary, topic tags, and a description of each photo — sent
  one at a time — and of the video when it fits in half the model's context. View
  them from an entry: ✦ on the web, *More › View AI notes* on iOS (next to Export
  and Archive). They are remade when the entry changes.
- **Daily summaries** of each finished day (last 14 days).
- **Weekly summaries** when a week (Monday–Sunday) ends, naming its three most
  interesting moments; posted to the feed as *Week in review*.
- **Ask AI chat**: by default a question covers the **last 7 days, at most 24
  entries**. Change the scope in the question itself:

  | Write | Means |
  | --- | --- |
  | `last 3 months`, `past 2 weeks`, `last year` | from that long ago until today |
  | `this week` / `this month` / `this year` | since Monday / the 1st / 1 January |
  | `in 2025`, `yesterday`, `today`, `ever` | that year, day, or all time |
  | `mood:great` (or `mood:good,great`) | entries with that mood |
  | `weather:rainy`, `place:Lisbon`, `place:"New York"` | entries with that weather / place |
  | `#travel` | entries with that tag |

  Follow-up questions keep the conversation's scope unless they set their own. The
  newest entries go in full; older ones through their weekly or daily summary (when
  no mood/weather/place/tag filter is used) or their AI note, within the context
  size — automatic from the model's `max_context` (≈2 characters per token, up to
  32,000; 2,500 for the Apple on-device model) or set in Settings. Each answer says
  what it used and links to those entries.

Every instruction is editable in Settings › AI prompts (Ask AI, Entry notes,
Photos & video, Daily, Weekly, Instagram, X), with *Restore defaults*.

**Connect:** Settings › Local AI connection → base URL (e.g. `http://127.0.0.1:8000`)
and token → *Save & connect*, then pick a model in Settings › Model. On iPhone use
your computer's LAN address, not `localhost`. On iOS 26+ devices with Apple
Intelligence, the built-in **Apple on-device model** works with no server.

**Server contract** (any server that implements these two endpoints):

```http
GET  <base>/api/models          → [{"id": "llama", "name": "...", "default": true, "downloaded": true,
                                     "max_context": 8192, "vision": true}, ...]
POST <base>/api/complete        ← {"model": "llama", "system_prompt": "...", "prompt": "...",
                                   "media": [{"type": "image/jpeg", "data": "<base64>"}]}
                                → {"reply": "..."}
Authorization: Bearer <token>   (also sent as x-model-token)
```

`max_context` (tokens) sizes Ask AI's context; `vision: true` (or `multimodal`)
marks models that accept `media` — one photo (≤ 4 MB; scaled to 1024 px on iOS) or
one video per request. Other models never receive media. `<think>…</think>` blocks
are removed from replies.

---

## Backups and moving between devices

Settings › Local data → **Export backup ZIP** (optionally with photos/videos and
the model token) and **Import backup ZIP**. The same file works in both apps:
AirDrop it, or use Files/iCloud Drive.

- Backups (format 3) include place and weather, AI notes and summaries.
- Import validates the whole file first, then merges in one transaction: new
  entries are added; where both sides have an entry, the more recently edited copy
  wins (for notes and summaries, the more recently made one). Nothing is deleted.
- Backups made before the rename to ERs Log, and older version 1 backups, still
  import.
- The live data can also be copied directly: stop the app and copy `data/`.

---

## Privacy and security

- Local only: the web server listens on `127.0.0.1`, rejects other `Host` headers
  and cross-site writes, and sends a strict Content-Security-Policy.
- No analytics, no telemetry, no external requests except to the model server you
  configure (and, on iOS, Apple's reverse geocoder when you add a location).
- Location is read only when you tap Locate or turn on *Add my location to new
  entries*; it is stored with the entry and nowhere else. Weather is never fetched.
- With *Summarize automatically* on, entry text and photos are sent to your own model
  server in the background (or stay on the device with the Apple on-device model).
- Media types are checked from the file bytes; video length is read from the file.
- iOS: data protection on the database and media, optional Face ID / passcode
  lock, and the journal is hidden in the app switcher when the lock is on.
- The model token is stored in the local database (web) / app container (iOS) and
  is never included in backups unless you tick that option.

---

## Development

```sh
npm test                # 27 web tests (domain, API, media, sharing, Ask AI, summaries, place/weather, backups, migrations)
npm run build
cd ios && xcodebuild -project ERsLog.xcodeproj -scheme ERsLog \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath build/DerivedData test   # 35 iOS tests
```

| Path | Responsibility |
| --- | --- |
| `app/`, `proxy.js` | Next.js layout/routes, global CSS, localhost check and CSP |
| `components/` | React UI: `app-shell.js`, `use-app.js` (state), `editor.js`, `notes.js` (AI notes), `entries.js` (feed, weekly posts), `search.js` + `command-bar.js` (Search tab: search/prompt/Ask AI chat), `carousel.js`, `capture.js`, `stats.js`, `share.js`, `archive.js`, `settings.js` |
| `lib/` | Shared rules (`domain.js`), accents, version |
| `src/` | Server: `api.js`, `store.js` (SQLite), `media.js`, `ask.js` (Ask AI filters and context), `summaries.js` (what to summarize, prompts) + `summarizer.js` (runs them), `share.js`, `models.js`, `migration.js` (backups), `defaults.js` |
| `shared/prompts.json` | Daily writing prompts (bundled into iOS too) |
| `ios/` | SwiftUI app (`ERsLog/`), tests (`ERsLogTests/`), XcodeGen spec |

Rules that both platforms share are mirrored file by file (see [AGENTS.md](AGENTS.md));
change both sides together. The version lives in `package.json`, `lib/version.js`
and `ios/project.yml` (`MARKETING_VERSION`).

---

## Troubleshooting

| Problem | Fix |
| --- | --- |
| `This app accepts localhost connections only.` | Open `http://127.0.0.1:3002` or `http://localhost:3002`, not a LAN address. |
| `node:sqlite` errors on start | Use Node.js 24+. An `ExperimentalWarning` about SQLite is harmless. |
| Port 3002 busy | Stop the other process, or run `npx next start -H 127.0.0.1 -p <port>`. |
| “Camera access was blocked” | Allow the camera for 127.0.0.1 in the browser's site settings, or use *Choose files*. |
| “This browser can’t record MP4 video” | Use a current Chrome, Edge or Safari, or choose a video file. |
| Ask AI says to connect a model | Settings › Local AI connection; on iPhone use the computer's LAN address. |
| Locate does nothing / “Location access was blocked” | Allow location for 127.0.0.1 in the browser's site settings; on iOS, Settings › Privacy & Security › Location Services › ERs Log. |
| No weekly summary in the feed | A model must be connected (or Apple Intelligence on) and *Summarize automatically* on; the week must be over. Try *Summarize now*. |
| iOS build: signing errors | Set `DEVELOPMENT_TEAM` and a unique `ERSLOG_BUNDLE_PREFIX` in `ios/Local.xcconfig`, then `xcodegen generate`. |

---

## Roadmap: places, trips and maps

Geo-tagging is a small first step toward a bigger feature. Today each entry can
carry a place name, coordinates, weather and temperature; nothing more is built on
them yet beyond search and Ask AI filters. Planned:

- **Map view** — every geo-tagged entry on a map; tap a pin to open the entry, filter
  by date range, tag or mood.
- **Trips** — group entries by date range and distance from home into trips,
  automatically suggested and editable.
- **Trip montage** — a trip's photos, videos, places and captions arranged into a
  scrollable story (and an exportable slideshow), with an AI-written trip summary
  built from the same notes and summaries Ask AI uses.
- **Better geo-tags** — place and time from a photo's own metadata (EXIF), and
  optional automatic weather for the entry's place and time from a provider you
  choose (off by default, since it means an outside request).

The data needed for these (place, latitude, longitude, weather, temperature, and the
AI notes) is already stored and included in backups, so entries written now will
show up on the map later.

