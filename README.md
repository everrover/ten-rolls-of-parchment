# ERs Log

A private, local journal for the browser and for iPhone/iPad. Write short or long
entries, add photos or a short video, tag things inline with `#hashtags`, keep a
streak, and — only when you ask — use your own local AI model to answer questions
about your journal or draft a post to share.

Nothing is hosted and there are no accounts. The web app runs on your computer
(`127.0.0.1` only); the iOS app keeps everything on the device. Both use the same
rules and the same backup format, so a journal can move between them.

**Version 1.1.0** — see [CHANGELOG.md](CHANGELOG.md).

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

**Tabs:** Today/Entries · Search · Stats · Archive · Settings.

**Reading**
- The first tab is the feed. While the post at the top of the screen is from
  today it reads **Today** with a sun; once you scroll past today's posts it
  reads **Entries** with a book.
- The feed is Instagram-style: media you can swipe through, then the
  caption (about 320 characters, “… more” for the rest). Filters: All, Starred,
  On this day (same date in earlier years). Share a short entry from its post.
- **Search** (second tab) does three things: type to search (`#tag` matches a tag
  exactly); `/prompt` (or the **Prompt** button) gives a writing prompt; `/ask …`,
  a leading `?`, or **Ask AI** asks your local model about your journal.
- **Stats**: entries, words, streak and today's progress, plus a streak card —
  the last seven days, expandable to a month calendar and a year heatmap. Tap a
  day to see its entries.
- **Archive** keeps entries out of the feed and stats; permanent delete only from
  the archive, with confirmation.

**Everything else**
- Several journals (create, rename, switch).
- Dark and light themes with 15 accent colours, including 7 neons.
- Settings in numbered, collapsible sections (one open at a time): Display,
  Writing (daily goal: 250, 320, 640 or 1000 words), Local AI connection, Model,
  AI prompts, Local data, About. iOS adds **Privacy** (Face ID / passcode lock).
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
- **Ask AI** (Search tab): answer a question using the entries that best match it.
- **Draft with AI** (Share on a short entry): write an Instagram caption or an X post.

Nothing is sent until you press one of those, and never from the entry editor.

**Connect:** Settings › Local AI connection → base URL (e.g. `http://127.0.0.1:8000`)
and token → *Save & connect*, then pick a model in Settings › Model. On iPhone use
your computer's LAN address, not `localhost`. On iOS 26+ devices with Apple
Intelligence, the built-in **Apple on-device model** works with no server.

**Server contract** (any server that implements these two endpoints):

```http
GET  <base>/api/models          → [{"id": "llama", "name": "...", "default": true, "downloaded": true}, ...]
POST <base>/api/complete        ← {"model": "llama", "system_prompt": "...", "prompt": "..."}
                                → {"reply": "..."}
Authorization: Bearer <token>   (also sent as x-model-token)
```

`<think>…</think>` blocks are removed from replies. Every prompt (Ask AI,
Instagram, X) is editable in Settings › AI prompts, with *Restore defaults*.

---

## Backups and moving between devices

Settings › Local data → **Export backup ZIP** (optionally with photos/videos and
the model token) and **Import backup ZIP**. The same file works in both apps:
AirDrop it, or use Files/iCloud Drive.

- Import validates the whole file first, then merges in one transaction: new
  entries are added; where both sides have an entry, the more recently edited copy
  wins. Nothing is deleted.
- Backups made before the rename to ERs Log, and older version 1 backups, still
  import.
- The live data can also be copied directly: stop the app and copy `data/`.

---

## Privacy and security

- Local only: the web server listens on `127.0.0.1`, rejects other `Host` headers
  and cross-site writes, and sends a strict Content-Security-Policy.
- No analytics, no telemetry, no external requests except to the model server you
  configure.
- Media types are checked from the file bytes; video length is read from the file.
- iOS: data protection on the database and media, optional Face ID / passcode
  lock, and the journal is hidden in the app switcher when the lock is on.
- The model token is stored in the local database (web) / app container (iOS) and
  is never included in backups unless you tick that option.

---

## Development

```sh
npm test                # 21 web tests (domain, API, media, sharing, Ask AI, backups, migrations)
npm run build
cd ios && xcodebuild -project ERsLog.xcodeproj -scheme ERsLog \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath build/DerivedData test   # 32 iOS tests
```

| Path | Responsibility |
| --- | --- |
| `app/`, `proxy.js` | Next.js layout/routes, global CSS, localhost check and CSP |
| `components/` | React UI: `app-shell.js`, `use-app.js` (state), `editor.js`, `entries.js` (feed), `search.js` + `command-bar.js` (Search tab: search/prompt/Ask AI), `carousel.js`, `capture.js`, `stats.js`, `share.js`, `archive.js`, `settings.js` |
| `lib/` | Shared rules (`domain.js`), accents, version |
| `src/` | Server: `api.js`, `store.js` (SQLite), `media.js`, `ask.js`, `share.js`, `models.js`, `migration.js` (backups), `defaults.js` |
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
| iOS build: signing errors | Set `DEVELOPMENT_TEAM` and a unique `ERSLOG_BUNDLE_PREFIX` in `ios/Local.xcconfig`, then `xcodegen generate`. |
