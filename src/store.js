import { DatabaseSync } from 'node:sqlite';
import { createHash, randomUUID } from 'node:crypto';
import { mkdirSync, mkdtempSync, existsSync, writeFileSync, readFileSync, rmSync, renameSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { tmpdir } from 'node:os';
import { normalize, validDay, compareEntries, extractTags, parseTags, fitsShort, kindOf, mergeLegacyText, weatherOf, SHORT_LIMIT, MAX_PHOTOS, PLACE_LIMIT, TEMPERATURE_RANGE } from '../lib/domain.js';
import { normalizeSettings } from './defaults.js';

export const SCHEMA_VERSION = 3;
export const hashText = value => createHash('sha256').update(normalize(value)).digest('hex');
export const journalIdOf = originalTitle => hashText(originalTitle);
export const DEFAULT_JOURNAL = 'My Journal';
export const LIMITS = { body: 200000, prompt: 500, journalTitle: 80 };

const fail = (status, message) => { throw Object.assign(new Error(message), { status }); };
const now = () => new Date().toISOString();
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
export const validEntryId = value => typeof value === 'string' && UUID.test(value);

const journalRow = row => row && ({ id: row.id, originalTitle: row.original_title, title: row.title, createdAt: row.created_at, updatedAt: row.updated_at });
const noteRow = row => !row ? null : ({ entryId: row.entry_id, summary: row.summary, tags: JSON.parse(row.tags || '[]'), media: JSON.parse(row.media || '[]'),
  source: row.source, model: row.model, createdAt: row.created_at });
const summaryRow = row => !row ? null : ({ id: row.id, journalId: row.journal_id, period: row.period, start: row.start_day, end: row.end_day, text: row.text,
  entryCount: row.entry_count, source: row.source, model: row.model, hidden: !!row.hidden, createdAt: row.created_at });
/** Deterministic ids, so the web and iOS apps merge the same summary: `day:<journal>:<day>` and `week:<journal>:<monday>`. */
export const summaryId = (period, journalId, start) => `${period}:${journalId}:${start}`;
export const SUMMARY_ID = /^(day|week):([0-9a-f]{64}):(\d{4}-\d{2}-\d{2})$/;
const ENTRY_COLUMNS = { place: 'TEXT', latitude: 'REAL', longitude: 'REAL', weather: 'TEXT', temperature: 'INTEGER' };
const mediaRow = row => ({ id: row.id, type: row.type, ext: row.ext, mime: row.mime, bytes: row.bytes, duration: row.duration ?? null, position: row.position, createdAt: row.created_at });

/** Validates editable entry fields. Tags come from the text's #hashtags; kind is inferred from the length. */
export function cleanEntryFields(input, { partial = false } = {}) {
  const out = {};
  if (input.body !== undefined || !partial) {
    const body = input.body ?? '';
    if (typeof body !== 'string' || body.length > LIMITS.body) fail(400, `The entry can be at most ${LIMITS.body} characters.`);
    out.body = body;
  }
  if (input.day !== undefined || !partial) { if (!validDay(input.day)) fail(400, 'day must be a YYYY-MM-DD date.'); out.day = input.day; }
  if (input.mood !== undefined || !partial) {
    const mood = input.mood ?? null;
    if (mood !== null && !(Number.isInteger(mood) && mood >= 1 && mood <= 5)) fail(400, 'mood must be 1–5 or empty.');
    out.mood = mood;
  }
  if (input.prompt !== undefined || !partial) {
    const prompt = input.prompt ?? null;
    if (prompt !== null && (typeof prompt !== 'string' || prompt.length > LIMITS.prompt)) fail(400, 'prompt is too long.');
    out.prompt = prompt || null;
  }
  if (input.place !== undefined || !partial) {
    const place = input.place ?? null;
    if (place !== null && (typeof place !== 'string' || place.length > PLACE_LIMIT)) fail(400, `The place can be at most ${PLACE_LIMIT} characters.`);
    out.place = place?.trim().replace(/\s+/g, ' ') || null;
  }
  if (input.latitude !== undefined || input.longitude !== undefined || !partial) {
    const latitude = input.latitude ?? null, longitude = input.longitude ?? null;
    if ((latitude === null) !== (longitude === null)) fail(400, 'Send both latitude and longitude, or neither.');
    if (latitude !== null && !(Number.isFinite(latitude) && Math.abs(latitude) <= 90 && Number.isFinite(longitude) && Math.abs(longitude) <= 180)) fail(400, 'Invalid coordinates.');
    out.latitude = latitude; out.longitude = longitude;
  }
  if (input.weather !== undefined || !partial) {
    const weather = input.weather ?? null;
    if (weather !== null && !weatherOf(weather)) fail(400, 'Unknown weather.');
    out.weather = weather;
  }
  if (input.temperature !== undefined || !partial) {
    const temperature = input.temperature ?? null;
    if (temperature !== null && !(Number.isInteger(temperature) && temperature >= TEMPERATURE_RANGE[0] && temperature <= TEMPERATURE_RANGE[1])) fail(400, 'Temperature must be a whole number of °C.');
    out.temperature = temperature;
  }
  for (const flag of ['starred', 'archived']) if (input[flag] !== undefined) {
    if (typeof input[flag] !== 'boolean') fail(400, `${flag} must be true or false.`);
    out[flag] = input[flag];
  }
  return out;
}

export class Store {
  /** `path` ':memory:' keeps media in a temporary folder. */
  constructor(path, { mediaDir } = {}) {
    const dir = process.env.DATA_DIR || join(process.cwd(), 'data');
    if (!path) {
      mkdirSync(dir, { recursive: true });
      path = join(/* turbopackIgnore: true */ dir, 'erslog.sqlite');
      // Before the rename the database was parchment.sqlite: move it (and its WAL files) over once.
      const legacy = join(/* turbopackIgnore: true */ dir, 'parchment.sqlite');
      if (!existsSync(path) && existsSync(legacy)) for (const suffix of ['', '-wal', '-shm']) if (existsSync(legacy + suffix)) renameSync(legacy + suffix, path + suffix);
    }
    this.path = path;
    this.mediaDir = mediaDir || (path === ':memory:' ? mkdtempSync(join(tmpdir(), 'erslog-media-')) : join(dirname(path), 'media'));
    mkdirSync(this.mediaDir, { recursive: true });
    this.db = new DatabaseSync(path);
    this.db.exec('PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON;');
    this.migrate();
  }

  migrate() {
    this.db.exec(`
      CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS journals (
        id TEXT PRIMARY KEY, original_title TEXT NOT NULL, title TEXT NOT NULL,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS entries (
        id TEXT PRIMARY KEY, journal_id TEXT NOT NULL REFERENCES journals(id),
        day TEXT NOT NULL, body TEXT NOT NULL DEFAULT '',
        mood INTEGER, tags TEXT NOT NULL DEFAULT '[]', starred INTEGER NOT NULL DEFAULT 0,
        archived INTEGER NOT NULL DEFAULT 0, prompt TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        place TEXT, latitude REAL, longitude REAL, weather TEXT, temperature INTEGER);
      CREATE INDEX IF NOT EXISTS entries_journal_day ON entries (journal_id, day);
      CREATE TABLE IF NOT EXISTS media (
        id TEXT PRIMARY KEY, entry_id TEXT NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
        type TEXT NOT NULL, ext TEXT NOT NULL, mime TEXT NOT NULL, bytes INTEGER NOT NULL, duration REAL,
        position INTEGER NOT NULL, created_at TEXT NOT NULL);
      CREATE INDEX IF NOT EXISTS media_entry ON media (entry_id, position);
      CREATE TABLE IF NOT EXISTS notes (
        entry_id TEXT PRIMARY KEY REFERENCES entries(id) ON DELETE CASCADE, summary TEXT NOT NULL, tags TEXT NOT NULL DEFAULT '[]',
        media TEXT NOT NULL DEFAULT '[]', source TEXT NOT NULL, model TEXT NOT NULL DEFAULT '', created_at TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS summaries (
        id TEXT PRIMARY KEY, journal_id TEXT NOT NULL REFERENCES journals(id), period TEXT NOT NULL, start_day TEXT NOT NULL, end_day TEXT NOT NULL,
        text TEXT NOT NULL, entry_count INTEGER NOT NULL DEFAULT 0, source TEXT NOT NULL, model TEXT NOT NULL DEFAULT '',
        hidden INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL);
      CREATE INDEX IF NOT EXISTS summaries_journal ON summaries (journal_id, period, start_day);`);
    const version = Number(this.meta('schemaVersion') ?? 0);
    if (version > SCHEMA_VERSION) fail(500, `This database was written by a newer version (schema ${version}).`);
    if (version === 1) this.migrateFromV1();
    // Schema 3 added place and weather to entries (notes and summaries are new tables, created above).
    const columns = this.db.prepare('PRAGMA table_info(entries)').all().map(column => column.name);
    for (const [name, type] of Object.entries(ENTRY_COLUMNS)) if (!columns.includes(name)) this.db.exec(`ALTER TABLE entries ADD COLUMN ${name} ${type}`);
    if (version < SCHEMA_VERSION) this.setMeta('schemaVersion', SCHEMA_VERSION);
    if (!this.journals().length) this.createJournal(DEFAULT_JOURNAL);
  }

  /** Schema 1 had titles and a separate tag list: fold both into the text, then drop the title column. A copy is kept first. */
  migrateFromV1() {
    if (this.path !== ':memory:') {
      const backup = `${this.path}.before-v2.sqlite`;
      if (!existsSync(backup)) this.db.exec(`VACUUM INTO '${backup.replace(/'/g, "''")}'`);
    }
    this.transaction(() => {
      const columns = this.db.prepare('PRAGMA table_info(entries)').all().map(column => column.name);
      if (!columns.includes('title')) return;
      for (const row of this.db.prepare('SELECT id, title, body, tags FROM entries').all()) {
        const body = mergeLegacyText({ title: row.title, body: row.body, tags: JSON.parse(row.tags || '[]') });
        this.db.prepare('UPDATE entries SET body = ?, tags = ? WHERE id = ?').run(body, JSON.stringify(extractTags(body)), row.id);
      }
      this.db.exec('ALTER TABLE entries DROP COLUMN title');
    });
  }

  meta(key) { const row = this.db.prepare('SELECT value FROM meta WHERE key = ?').get(key); return row ? JSON.parse(row.value) : undefined; }
  setMeta(key, value) { this.db.prepare('INSERT INTO meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value').run(key, JSON.stringify(value)); }

  transaction(work) {
    this.db.exec('BEGIN IMMEDIATE');
    try { const result = work(); this.db.exec('COMMIT'); return result; } catch (error) { this.db.exec('ROLLBACK'); throw error; }
  }

  // ---- Settings ----
  settings() { return normalizeSettings(this.meta('settings') || {}); }
  saveSettings(values) { const next = normalizeSettings({ ...this.settings(), ...values }); this.setMeta('settings', next); return next; }

  // ---- Journals ----
  journals() { return this.db.prepare('SELECT * FROM journals ORDER BY created_at, id').all().map(journalRow); }
  journal(id) { return journalRow(this.db.prepare('SELECT * FROM journals WHERE id = ?').get(id)); }
  createJournal(title) {
    const clean = typeof title === 'string' ? title.trim().replace(/\s+/g, ' ') : '';
    if (!clean || clean.length > LIMITS.journalTitle) fail(400, `Journal name must be 1–${LIMITS.journalTitle} characters.`);
    const id = journalIdOf(clean);
    if (this.journal(id)) fail(409, 'A journal with that name already exists.');
    const time = now();
    this.db.prepare('INSERT INTO journals (id, original_title, title, created_at, updated_at) VALUES (?, ?, ?, ?, ?)').run(id, clean, clean, time, time);
    if (!this.meta('selectedJournalId')) this.setMeta('selectedJournalId', id);
    return this.journal(id);
  }
  renameJournal(id, title) {
    const journal = this.journal(id) || fail(404, 'Journal not found.');
    const nextTitle = typeof title === 'string' ? title.trim().replace(/\s+/g, ' ') : '';
    if (!nextTitle || nextTitle.length > LIMITS.journalTitle) fail(400, `Journal name must be 1–${LIMITS.journalTitle} characters.`);
    if (nextTitle !== journal.title) this.db.prepare('UPDATE journals SET title = ?, updated_at = ? WHERE id = ?').run(nextTitle, now(), id);
    return this.journal(id);
  }
  selectedJournalId() {
    const id = this.meta('selectedJournalId');
    return this.journal(id) ? id : this.journals()[0].id;
  }
  selectJournal(id) { if (!this.journal(id)) fail(404, 'Journal not found.'); this.setMeta('selectedJournalId', id); return id; }

  // ---- Entries ----
  entryRow(row) {
    if (!row) return null;
    const media = this.db.prepare('SELECT * FROM media WHERE entry_id = ? ORDER BY position, created_at').all(row.id).map(mediaRow);
    return { id: row.id, journalId: row.journal_id, day: row.day, body: row.body, kind: kindOf(row.body), mood: row.mood ?? null,
      tags: JSON.parse(row.tags || '[]'), starred: !!row.starred, archived: !!row.archived, prompt: row.prompt ?? null,
      place: row.place ?? null, latitude: row.latitude ?? null, longitude: row.longitude ?? null, weather: row.weather ?? null, temperature: row.temperature ?? null,
      media, createdAt: row.created_at, updatedAt: row.updated_at };
  }
  entry(id) { return this.entryRow(this.db.prepare('SELECT * FROM entries WHERE id = ?').get(id)); }
  entries(journalId) { return this.db.prepare('SELECT * FROM entries WHERE journal_id = ?').all(journalId).map(row => this.entryRow(row)).sort(compareEntries); }
  archived() { return this.db.prepare('SELECT * FROM entries WHERE archived = 1').all().map(row => this.entryRow(row)).sort(compareEntries); }
  allEntries() { return this.db.prepare('SELECT * FROM entries').all().map(row => this.entryRow(row)).sort(compareEntries); }

  createEntry(journalId, input) {
    if (!this.journal(journalId)) fail(404, 'Journal not found.');
    const fields = cleanEntryFields(input);
    const id = randomUUID(), time = now();
    this.db.prepare(`INSERT INTO entries (id, journal_id, day, body, mood, tags, starred, archived, prompt, place, latitude, longitude, weather, temperature, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?)`).run(id, journalId, fields.day, fields.body, fields.mood, JSON.stringify(extractTags(fields.body)), fields.starred ? 1 : 0, fields.prompt,
      fields.place, fields.latitude, fields.longitude, fields.weather, fields.temperature, time, time);
    return this.entry(id);
  }
  updateEntry(id, input) {
    const entry = this.entry(id) || fail(404, 'Entry not found.');
    const next = { ...entry, ...cleanEntryFields(input, { partial: true }) };
    // Photos and a video belong to short entries only, so text can't grow past the short limit while media is attached.
    if (entry.media.length && !fitsShort(next.body)) fail(409, `With photos or a video attached, the entry must stay under ${SHORT_LIMIT} characters. Remove them to write a long entry.`);
    this.db.prepare('UPDATE entries SET day = ?, body = ?, mood = ?, tags = ?, starred = ?, archived = ?, prompt = ?, place = ?, latitude = ?, longitude = ?, weather = ?, temperature = ?, updated_at = ? WHERE id = ?')
      .run(next.day, next.body, next.mood, JSON.stringify(extractTags(next.body)), next.starred ? 1 : 0, next.archived ? 1 : 0, next.prompt,
        next.place, next.latitude, next.longitude, next.weather, next.temperature, now(), id);
    return this.entry(id);
  }
  /** Permanent deletion is allowed only for archived entries; its media files go with it. */
  deleteEntry(id) {
    const entry = this.entry(id) || fail(404, 'Entry not found.');
    if (!entry.archived) fail(409, 'Archive the entry before deleting it permanently.');
    this.db.prepare('DELETE FROM entries WHERE id = ?').run(id);
    for (const item of entry.media) rmSync(this.mediaPath(item), { force: true });
  }

  // ---- Media (short entries only: up to three photos, or one video of at most two minutes) ----
  mediaPath(item) { return join(/* turbopackIgnore: true */ this.mediaDir, `${item.id}.${item.ext}`); }
  readMedia(item) { return readFileSync(this.mediaPath(item)); }
  mediaItem(id) { const row = this.db.prepare('SELECT * FROM media WHERE id = ?').get(id); return row ? { ...mediaRow(row), entryId: row.entry_id } : null; }
  /** `info` comes from inspectUpload (type, ext, mime, bytes, duration). */
  addMedia(entryId, info, bytes) {
    const entry = this.entry(entryId) || fail(404, 'Entry not found.');
    if (entry.kind !== 'short') fail(409, `Photos and video can only go on short entries (under ${SHORT_LIMIT} characters).`);
    const photos = entry.media.filter(item => item.type === 'photo').length, video = entry.media.some(item => item.type === 'video');
    if (info.type === 'video' && entry.media.length) fail(409, 'An entry can have one video or up to three photos, not both. Remove the current media first.');
    if (info.type === 'photo' && video) fail(409, 'This entry already has a video. Remove it to add photos.');
    if (info.type === 'photo' && photos >= MAX_PHOTOS) fail(409, `An entry can have at most ${MAX_PHOTOS} photos.`);
    const item = { id: randomUUID(), ...info, position: entry.media.length, createdAt: now() };
    writeFileSync(this.mediaPath(item), bytes);
    this.putMediaRow(entryId, item);
    this.touch(entryId);
    return this.entry(entryId);
  }
  removeMedia(id) {
    const item = this.mediaItem(id) || fail(404, 'Photo or video not found.');
    this.db.prepare('DELETE FROM media WHERE id = ?').run(id);
    rmSync(this.mediaPath(item), { force: true });
    this.touch(item.entryId);
    return this.entry(item.entryId);
  }
  touch(entryId) { this.db.prepare('UPDATE entries SET updated_at = ? WHERE id = ?').run(now(), entryId); }
  putMediaRow(entryId, item) {
    this.db.prepare(`INSERT INTO media (id, entry_id, type, ext, mime, bytes, duration, position, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET entry_id = excluded.entry_id, position = excluded.position`)
      .run(item.id, entryId, item.type, item.ext, item.mime, item.bytes, item.duration ?? null, item.position, item.createdAt);
  }

  // ---- Raw writes used by the backup importer (inside its transaction) ----
  putJournal(journal) {
    this.db.prepare(`INSERT INTO journals (id, original_title, title, created_at, updated_at) VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET title = excluded.title, updated_at = excluded.updated_at`)
      .run(journal.id, journal.originalTitle, journal.title, journal.createdAt, journal.updatedAt);
  }
  /** Replaces an entry and its media list (files are written by the caller). Media rows no longer listed are removed. */
  putEntry(entry) {
    this.db.prepare(`INSERT INTO entries (id, journal_id, day, body, mood, tags, starred, archived, prompt, place, latitude, longitude, weather, temperature, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET journal_id = excluded.journal_id, day = excluded.day, body = excluded.body, mood = excluded.mood,
        tags = excluded.tags, starred = excluded.starred, archived = excluded.archived, prompt = excluded.prompt, place = excluded.place,
        latitude = excluded.latitude, longitude = excluded.longitude, weather = excluded.weather, temperature = excluded.temperature, updated_at = excluded.updated_at`)
      .run(entry.id, entry.journalId, entry.day, entry.body, entry.mood, JSON.stringify(extractTags(entry.body)), entry.starred ? 1 : 0, entry.archived ? 1 : 0, entry.prompt,
        entry.place ?? null, entry.latitude ?? null, entry.longitude ?? null, entry.weather ?? null, entry.temperature ?? null, entry.createdAt, entry.updatedAt);
    const keep = new Set(entry.media.map(item => item.id));
    for (const old of this.db.prepare('SELECT * FROM media WHERE entry_id = ?').all(entry.id)) {
      if (!keep.has(old.id)) { this.db.prepare('DELETE FROM media WHERE id = ?').run(old.id); rmSync(this.mediaPath(mediaRow(old)), { force: true }); }
    }
    entry.media.forEach((item, position) => this.putMediaRow(entry.id, { ...item, position }));
  }

  // ---- AI notes (one per entry) and summaries (per day and per week). Both are derived and can be regenerated. ----
  note(entryId) { return noteRow(this.db.prepare('SELECT * FROM notes WHERE entry_id = ?').get(entryId)); }
  notes(journalId) {
    return new Map(this.db.prepare('SELECT notes.* FROM notes JOIN entries ON entries.id = notes.entry_id WHERE entries.journal_id = ?').all(journalId).map(row => [row.entry_id, noteRow(row)]));
  }
  allNotes() { return this.db.prepare('SELECT * FROM notes ORDER BY entry_id').all().map(noteRow); }
  putNote(note) {
    this.db.prepare(`INSERT INTO notes (entry_id, summary, tags, media, source, model, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(entry_id) DO UPDATE SET summary = excluded.summary, tags = excluded.tags, media = excluded.media, source = excluded.source,
        model = excluded.model, created_at = excluded.created_at`)
      .run(note.entryId, note.summary, JSON.stringify(parseTags(note.tags || [])), JSON.stringify(note.media || []), note.source, note.model || '', note.createdAt || now());
    return this.note(note.entryId);
  }
  summary(id) { return summaryRow(this.db.prepare('SELECT * FROM summaries WHERE id = ?').get(id)); }
  summaries(journalId) { return this.db.prepare('SELECT * FROM summaries WHERE journal_id = ? ORDER BY start_day DESC, period').all(journalId).map(summaryRow); }
  allSummaries() { return this.db.prepare('SELECT * FROM summaries ORDER BY id').all().map(summaryRow); }
  putSummary(summary) {
    this.db.prepare(`INSERT INTO summaries (id, journal_id, period, start_day, end_day, text, entry_count, source, model, hidden, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET text = excluded.text, entry_count = excluded.entry_count, source = excluded.source, model = excluded.model,
        hidden = excluded.hidden, created_at = excluded.created_at`)
      .run(summary.id, summary.journalId, summary.period, summary.start, summary.end, summary.text, summary.entryCount || 0, summary.source, summary.model || '', summary.hidden ? 1 : 0, summary.createdAt || now());
    return this.summary(summary.id);
  }
  /** Takes a weekly summary off the feed (it stays available to Ask AI). */
  hideSummary(id) {
    if (!this.summary(id)) fail(404, 'Summary not found.');
    this.db.prepare('UPDATE summaries SET hidden = 1 WHERE id = ?').run(id);
    return this.summary(id);
  }
  deleteSummary(id) { this.db.prepare('DELETE FROM summaries WHERE id = ?').run(id); }
}
