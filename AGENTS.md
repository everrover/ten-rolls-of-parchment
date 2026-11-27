# ERs Log — agent instructions

- Read `README.md` (and `ios/README.md` for iOS work) before changing behavior, and keep both current in the same change.
  Add user-visible changes to `CHANGELOG.md`. Version lives in `package.json`, `lib/version.js` and `ios/project.yml`
  (`MARKETING_VERSION`); bump all three together and tag `vX.Y.Z`.
- Personal, local journal named **ERs Log** (internal ids: `ERsLog`, `erslog`). Web: Next.js + React + Tailwind v4,
  JavaScript only (ES modules), Node 24+ `node:sqlite`, port 3002, localhost only. iOS: SwiftUI, iOS 17+, XcodeGen
  (`ios/project.yml` is the source of truth). No hosting, no remote, no accounts.
- Preserve user data. Never reset `data/erslog.sqlite`; schema changes need a versioned migration on both platforms.
  Keep the one-time move from `parchment.sqlite` and the `parchment-*` preference fallbacks.
- Parity: `lib/domain.js` ↔ `ios/ERsLog/Core/Domain.swift`, `src/store.js` ↔ `Core/Store.swift`, `src/migration.js` ↔
  `Data/Migration.swift`, `src/media.js` ↔ `Data/Media.swift`, `src/ask.js` + `components/command-bar.js` (parseCommand) ↔
  `Services/Ask.swift`, `src/summaries.js` + `src/summarizer.js` ↔ `Services/Summaries.swift`, `src/share.js` ↔
  `Services/Share.swift`, `src/defaults.js` prompts ↔ `AskPrompts`/`SharePrompts`/`SummaryPrompts` in `Core/Models.swift`, `styles/tokens.css` + `lib/accents.js` ↔ `Core/Theme.swift`, `components/brand.js` paths ↔
  `UI/Brand.swift` + `ios/scripts/make-icon.swift`. Change both sides together; keep the pinned test values identical.
- Prompts live only in `shared/prompts.json` (bundled into iOS). Reordering changes which prompt each day gets.
- Backup ZIP: `manifest.json` + `erslog.json` (journals, entries, notes, summaries, settings) + optional
  `media/<id>.<ext>`, application `ERsLog`, format `erslog` v3; v2 must keep importing. Legacy
  `TenRollsOfParchment`/`parchment`/`parchment.json` (v1 and v2) must keep importing. Validate everything before
  one write transaction; merge by id with newer `updatedAt` winning. Credentials only with explicit opt-in. Regenerate
  the iOS fixture with `node scripts/make-ios-fixture.js` when the format changes.
- CSP: no inline styles or scripts in the web app (use classes; `style` props break production). Keep the localhost and
  cross-site write checks in `proxy.js` / `src/api.js`.
- Entries have no titles. Kind is inferred, never stored: under 320 code points = short (media + sharing), else long.
  Tags come from inline #hashtags. Media: ≤3 photos or 1 video ≤120 s, short only; types from bytes. Text can't reach
  320 while media is attached.
- Tabs, in order: Today/Entries (the feed; "Today" + sun while the top post is from today, else "Entries" + book), Search,
  Stats, Archive, Settings. There is no separate Today view: writing today's entry is the normal new-entry/edit flow.
- The editor has no prompts, no AI writing help and no word lookup (the OS provides lookup); its menu only *views* AI
  notes. Prompts (`/prompt`) and the Ask AI chat (`/ask …`, `?…`, Ask AI) live in the Search tab; sharing (with optional
  AI drafts) is on feed posts. Ask AI and share drafts run only on an explicit user action. AI notes and daily/weekly
  summaries may run in the background only while `autoSummaries` is on and a model is available. Never post anything
  outside the app; the weekly summary goes only to the in-app feed (summaries table, never an entry, never in stats).
- Ask AI scope: default last 7 days, max 24 entries; filters parsed from the question (ranges, `mood:`, `weather:`,
  `place:`, #tags); follow-ups inherit the scope. Context = newest entries in full, then weekly/daily summaries (no
  attribute filters) or AI notes, within the budget. Summary ids are `day|week:<journalId>:<start>`; weeks start Monday.
- Geo-tag: `place`, `latitude`/`longitude` (both or neither), `weather` (WEATHER ids ↔ `Weather`), whole-°C
  `temperature`. Location only on user action or the per-device opt-in; weather is never fetched. Maps/trips are roadmap.
- Daily goal is one of 250, 320, 640, 1000 words (`GOAL_OPTIONS` ↔ `Settings.goalOptions`); other stored values fall
  back to 250 and are ignored on import. Goal/streak views appear only on the Stats tab.
- Settings are numbered, collapsible sections with one open at a time on both platforms.
- Feed = Instagram-style posts: media carousel, then `caption()` (≈320 code points, "more"); no kind badge there.
  Carousels page horizontally only; never add gestures that block vertical scroll.
- Verify: `npm test`, `npm run build`, and `xcodebuild … test` (see ios/README.md). Check dark/light and
  phone/tablet/desktop widths.
- Never commit `data/`, `.next/`, `node_modules/`, `ios/build/`, `ios/Local.xcconfig`, secrets, or test artifacts.
