# ERs Log for iPhone and iPad

A native SwiftUI app (iOS/iPadOS 17+) with the same rules, SQLite schema (version 3)
and backup format as the web app. It runs entirely on the device and needs no
server. Product overview and setup: [../README.md](../README.md).

## Build and run

Requirements: Xcode 26+, [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`). `project.yml` is the source of truth; the generated
`ERsLog.xcodeproj` is committed for convenience — regenerate it after adding or
removing files. No package dependencies.

```sh
cd ios
cp Local.xcconfig.example Local.xcconfig     # first time: set DEVELOPMENT_TEAM and ERSLOG_BUNDLE_PREFIX
xcodegen generate
open ERsLog.xcodeproj
```

Command line:

```sh
xcodebuild -project ERsLog.xcodeproj -scheme ERsLog \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath build/DerivedData build
xcodebuild -project ERsLog.xcodeproj -scheme ERsLog \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath build/DerivedData test
xcodebuild -project ERsLog.xcodeproj -scheme ERsLog -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/DerivedData build     # device build, needs signing
```

## Install on a device

1. Xcode › Settings › Accounts: add your Apple ID (a free one works; the app uses
   no App Groups or other paid capabilities; free builds expire after 7 days).
2. `Local.xcconfig` (git-ignored): `DEVELOPMENT_TEAM` = your Team ID and
   `ERSLOG_BUNDLE_PREFIX` = something unique (e.g. `com.yourname.erslog`). Bundle
   IDs become `<prefix>.app` and `<prefix>.app.tests`.
3. `xcodegen generate`, open the project, choose your device, Run (⌘R). Enable
   Developer Mode on the device if asked, and with a free Apple ID trust the
   developer in Settings › General › VPN & Device Management.

Changing the bundle prefix installs a separate, empty app — export a backup first.
The rename from “Ten Rolls of Parchment” changed the bundle IDs, so an earlier
install is a separate app: export a backup from it and import it into ERs Log.

## Layout

| Path | Contents |
| --- | --- |
| `ERsLog/App/` | `ERsLogApp.swift` (entry, lock), `AppModel.swift` (state and actions; counterpart of `components/use-app.js` + `src/api.js`) |
| `ERsLog/Core/` | `Domain.swift` (mirror of `lib/domain.js`), `Models.swift` (records, settings, AI prompt defaults), `Database.swift`, `Store.swift` (mirror of `src/store.js`), `Theme.swift` (tokens, accents, preferences) |
| `ERsLog/Data/` | `Zip.swift`, `Migration.swift` (backups, mirror of `src/migration.js`), `Media.swift` (type sniffing, video length, photo/video preparation) |
| `ERsLog/Services/` | `ModelClient.swift`, `OnDeviceModel.swift` (Apple Foundation Models), `Ask.swift` (Ask AI chat: filters, context, search commands; mirror of `src/ask.js`), `Summaries.swift` (AI notes, daily/weekly summaries; mirror of `src/summaries.js` + `src/summarizer.js`), `Location.swift` (one-shot location + place name), `Share.swift` (share drafts) |
| `ERsLog/UI/` | `RootView` (tabs, journal menu, lock), `EditorView` (incl. place and weather), `NotesView` (AI notes), `HashtagTextView`, `EntriesView` (feed + Week in review posts), `SearchView` (search, prompts, Ask AI chat), `MediaCarousel` (+ `PostCard`), `StatsView`, `CaptureView`, `ShareView`, `ArchiveView`, `SettingsView`, `MarkdownText`, `Brand`, `Components` |
| `../shared/prompts.json` | Daily prompts, bundled as a resource |
| `ERsLogTests/` | Domain parity, store, media, Ask AI, backups (incl. a web-made fixture and a real Chrome recording) |
| `scripts/make-icon.swift` | Renders `AppIcon.png` / `AppIcon-Dark.png` |

## iOS specifics

- Tabs: Today/Entries (the feed: “Today” with a sun while today's posts are at the
  top, otherwise “Entries” with a book), Search, Stats, Archive, Settings. The
  journal menu (logo + name) switches, creates and renames journals; on the feed,
  the camera starts a photo post and the pencil starts a new entry dated today.
- The editor has no prompts, AI or lookup — select a word and choose **Look Up**
  for the system dictionary. Prompts and the **Ask AI** chat live in the Search tab
  (`/prompt`, `/ask …`, `?…`, or the two buttons under the field; follow-ups go in
  the chat's own field). Sharing is on each short post in the feed. The editor's
  **More** menu has *View AI notes*, *Export as Markdown* and *Archive*.
- Place and weather: a place field, **Locate** (Core Location, "while using"
  permission, plus Apple's reverse geocoder for the place name), weather chips and a
  °C field. *Settings › Writing › Add my location to new entries* tags new drafts.
- Summaries run while the app is active — on launch, on return, and every 15
  minutes — when *Summarize automatically* is on and a model is available (server,
  or the Apple on-device model, which reads text only). Photos are scaled to 1024 px
  JPEG before they go to a vision model.
- Settings are numbered, collapsible sections with one open at a time, including
  **Privacy**: Face ID / Touch ID / passcode lock, with the journal covered in the
  app switcher.
- Data: `Application Support/erslog.sqlite` and `media/`, with
  `completeUntilFirstUserAuthentication` protection; an older `parchment.sqlite`
  in the same container is moved over once. Preferences use `erslog-*` keys
  (older `parchment-*` values are still read).
- Model server: on a device `localhost` is the phone; use the computer's LAN
  address. ATS allows plain HTTP only to local-network hosts. With no server,
  Ask AI and share drafts use the Apple on-device model where available
  (iOS 26+, Apple Intelligence), with a smaller entry budget for its ~4K context.
- Deep links: `erslog://today`, `erslog://entries`, `erslog://stats`, `erslog://entry/<id>`.

## Verification

`xcodebuild … test` runs 35 tests (one export test is skipped unless
`TEST_RUNNER_ERSLOG_EXPORT_PATH=/path/out.zip` is set; that file then imports into
the web app). Checked in the iPhone 17 Pro simulator: editor (place/weather row,
AI notes), feed with Week in review, Ask AI chat with follow-ups and filters, Summarize
now (against a local mock vision server), Stats, Settings. Not verified: a
physical device, Face ID hardware, the real camera, Locate with a real GPS fix.
