// Portable ZIP backups, readable by both the web app and the iOS app (ios/ERsLog/Data/Migration.swift).
// Version 3: manifest.json + erslog.json (entries with place and weather, AI notes, summaries), plus media/<id>.<ext>
// for photos and videos (optional). Version 2 (no place, weather, notes or summaries) still imports.
// Backups from before the rename (application TenRollsOfParchment, format parchment, parchment.json) still import.
// Version 1 backups (titles and a separate tag list) still import: both are folded into the text.
// Everything is validated in memory before one write transaction.
import { zipSync, unzipSync, strToU8, strFromU8 } from 'fflate';
import { existsSync, writeFileSync, rmSync } from 'node:fs';
import { validDay, parseTags, mergeLegacyText, fitsShort, addDays, weekStart, MAX_PHOTOS } from '../lib/domain.js';
import { journalIdOf, validEntryId, cleanEntryFields, summaryId, SUMMARY_ID, LIMITS } from './store.js';
import { PORTABLE_FIELDS, SECRET_FIELDS, GOAL_OPTIONS, ASK_BUDGETS, validateSettings } from './defaults.js';
import { inspectUpload, TYPES } from './media.js';

export const FORMAT = 'erslog';
const LEGACY = { application: 'TenRollsOfParchment', format: 'parchment' };
export const FORMAT_VERSION = 3;
export const APPLICATION = 'ERsLog';
export const ZIP_LIMIT = 1024 * 1024 * 1024;
const CONTENT_LIMIT = 1100 * 1024 * 1024;
const JSON_LIMIT = 60 * 1024 * 1024;
const MAX_JOURNALS = 200, MAX_ENTRIES = 50000;
const MEDIA_NAME = /^media\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\.(jpg|png|webp|gif|mp4|mov)$/;

const fail = message => { throw Object.assign(new Error(message), { status: 400 }); };
const text = (value, label, limit) => { if (typeof value !== 'string' || value.length > limit) fail(`Invalid ${label} in backup file.`); return value; };
const timestamp = (value, label) => { text(value, label, 40); if (!Number.isFinite(Date.parse(value))) fail(`Invalid ${label} in backup file.`); return new Date(value).toISOString(); };
const bool = (value, label) => { if (typeof value !== 'boolean') fail(`Invalid ${label} in backup file.`); return value; };
const publicEntry = ({ kind, media, ...entry }) => ({ ...entry, media: media.map(({ id, type, ext, mime, bytes, duration, position, createdAt }) => ({ id, type, ext, mime, bytes, duration, position, createdAt })) });

export function exportZip(store, { includeCredentials = false, includeMedia = true } = {}) {
  const settings = store.settings();
  const portable = Object.fromEntries(PORTABLE_FIELDS.map(key => [key, settings[key]]));
  if (includeCredentials) for (const key of SECRET_FIELDS) portable[key] = settings[key];
  const entries = store.allEntries();
  const notes = store.allNotes(), summaries = store.allSummaries();
  const payload = { journals: store.journals(), entries: entries.map(publicEntry), notes, summaries, settings: portable, selectedJournalId: store.selectedJournalId() };
  const manifest = { application: APPLICATION, format: FORMAT, version: FORMAT_VERSION, exportedAt: new Date().toISOString(),
    counts: { journals: payload.journals.length, entries: entries.length, notes: notes.length, summaries: summaries.length }, includesCredentials: includeCredentials, includesMedia: includeMedia };
  const files = { 'manifest.json': strToU8(JSON.stringify(manifest, null, 2)), 'erslog.json': strToU8(JSON.stringify(payload)) };
  if (includeMedia) for (const entry of entries) for (const item of entry.media) {
    const path = store.mediaPath(item);
    if (existsSync(path)) files[`media/${item.id}.${item.ext}`] = [new Uint8Array(store.readMedia(item)), { level: 0 }]; // already compressed
  }
  return zipSync(files, { level: 6 });
}

export function readBackupZip(bytes) {
  if (!(bytes instanceof Uint8Array) || !bytes.length) fail('Choose a backup ZIP file.');
  if (bytes.length > ZIP_LIMIT) fail('Backup ZIP is larger than 1 GB.');
  let total = 0, files;
  try {
    files = unzipSync(bytes, { filter: file => {
      if (!['manifest.json', 'erslog.json', 'parchment.json'].includes(file.name) && !MEDIA_NAME.test(file.name)) throw new Error('unexpected');
      total += file.originalSize;
      if (total > CONTENT_LIMIT || (file.name.endsWith('.json') && file.originalSize > JSON_LIMIT)) throw new Error('large');
      return true;
    } });
  } catch { fail('This is not an ERs Log backup, or it contains unexpected or oversized files.'); }
  const data = files['erslog.json'] || files['parchment.json'];
  if (!files['manifest.json'] || !data) fail('Backup ZIP is missing manifest.json or erslog.json.');
  let manifest, payload;
  try { manifest = JSON.parse(strFromU8(files['manifest.json'])); payload = JSON.parse(strFromU8(data)); } catch { fail('Backup files are not valid JSON.'); }
  const ours = manifest?.format === FORMAT && manifest?.application === APPLICATION;
  const legacy = manifest?.format === LEGACY.format && manifest?.application === LEGACY.application;
  if (!ours && !legacy) fail('This ZIP was not made by ERs Log.');
  if (![1, 2, 3].includes(manifest.version)) fail(`Unsupported backup version ${manifest.version}.`);
  const mediaFiles = new Map(Object.entries(files).filter(([name]) => MEDIA_NAME.test(name)).map(([name, data]) => [MEDIA_NAME.exec(name)[1], { name, data }]));
  return validatePayload(payload, { version: manifest.version, mediaFiles });
}

function validateMedia(list, body, mediaFiles) {
  if (!Array.isArray(list) || list.length > MAX_PHOTOS) fail('Invalid media in backup file.');
  const media = list.map((item, position) => {
    if (!validEntryId(item?.id) || !TYPES[item.ext] || TYPES[item.ext].type !== item.type) fail('Invalid media in backup file.');
    const file = mediaFiles.get(item.id);
    let info = { type: item.type, ext: item.ext, mime: TYPES[item.ext].mime, bytes: Number(item.bytes) || 0, duration: Number.isFinite(item.duration) ? item.duration : null };
    if (file) {
      // Re-check the real bytes: the stored type and duration come from the file, not from the JSON.
      if (file.name !== `media/${item.id}.${item.ext}`) fail('A media file does not match its record.');
      let checked;
      try { checked = inspectUpload(file.data); } catch (error) { fail(`A photo or video in the backup was rejected: ${error.message}`); }
      if (checked.ext !== item.ext && !(new Set(['mp4', 'mov']).has(checked.ext) && new Set(['mp4', 'mov']).has(item.ext))) fail('A media file does not match its record.');
      info = { ...checked, ext: item.ext, mime: TYPES[item.ext].mime };
    }
    return { id: item.id, ...info, position, createdAt: timestamp(item.createdAt, 'media date'), data: file?.data || null };
  });
  const videos = media.filter(item => item.type === 'video').length;
  if (media.length && (!fitsShort(body) || videos > 1 || (videos && media.length > 1))) fail('Media is only allowed on short entries: one video or up to three photos.');
  return media;
}

export function validatePayload(payload, { version = FORMAT_VERSION, mediaFiles = new Map() } = {}) {
  if (!payload || typeof payload !== 'object' || Array.isArray(payload)) fail('Backup content is malformed.');
  if (!Array.isArray(payload.journals) || payload.journals.length > MAX_JOURNALS) fail('Invalid journals in backup file.');
  if (!Array.isArray(payload.entries) || payload.entries.length > MAX_ENTRIES) fail('Invalid entries in backup file.');
  const journals = payload.journals.map(item => {
    const originalTitle = text(item?.originalTitle, 'journal title', LIMITS.journalTitle).trim();
    if (!originalTitle) fail('Invalid journal title in backup file.');
    // The id is a hash of the original title; a mismatch means the file was edited or corrupted.
    if (item.id !== journalIdOf(originalTitle)) fail('A journal id does not match its title.');
    const title = text(item.title, 'journal title', LIMITS.journalTitle).trim() || originalTitle;
    return { id: item.id, originalTitle, title, createdAt: timestamp(item.createdAt, 'journal date'), updatedAt: timestamp(item.updatedAt, 'journal date') };
  });
  const journalIds = new Set(journals.map(item => item.id));
  if (journalIds.size !== journals.length) fail('Duplicate journals in backup file.');
  const seen = new Set(), mediaIds = new Set();
  const entries = payload.entries.map(item => {
    if (!validEntryId(item?.id) || seen.has(item.id)) fail('Invalid or duplicate entry id in backup file.');
    seen.add(item.id);
    if (!journalIds.has(item.journalId)) fail('An entry belongs to a journal that is not in the backup.');
    if (!validDay(item.day)) fail('Invalid entry date in backup file.');
    const mood = item.mood ?? null;
    if (mood !== null && !(Number.isInteger(mood) && mood >= 1 && mood <= 5)) fail('Invalid mood in backup file.');
    const prompt = item.prompt ?? null;
    if (prompt !== null) text(prompt, 'prompt', LIMITS.prompt);
    let body = text(item.body, 'entry text', LIMITS.body);
    if (version === 1) {
      if (!Array.isArray(item.tags) || item.tags.length > 50) fail('Invalid tags in backup file.');
      body = mergeLegacyText({ title: text(item.title ?? '', 'entry title', 200), body, tags: parseTags(item.tags.filter(tag => typeof tag === 'string')) });
      if (body.length > LIMITS.body) fail('An entry is too long.');
    }
    const media = version === 1 ? [] : validateMedia(item.media ?? [], body, mediaFiles);
    for (const entry of media) { if (mediaIds.has(entry.id)) fail('Duplicate media in backup file.'); mediaIds.add(entry.id); }
    let where;
    try { where = cleanEntryFields({ place: item.place ?? null, latitude: item.latitude ?? null, longitude: item.longitude ?? null, weather: item.weather ?? null, temperature: item.temperature ?? null }, { partial: true }); }
    catch { fail('Invalid place or weather in backup file.'); }
    return { id: item.id, journalId: item.journalId, day: item.day, body, mood, starred: bool(item.starred, 'star'), archived: bool(item.archived, 'archive flag'),
      prompt: prompt || null, ...where, media, createdAt: timestamp(item.createdAt, 'entry date'), updatedAt: timestamp(item.updatedAt, 'entry date') };
  });
  const notes = validateNotes(payload.notes ?? []), summaries = validateSummaries(payload.summaries ?? [], journalIds);
  let settings = {};
  if (payload.settings !== undefined) {
    if (!payload.settings || typeof payload.settings !== 'object') fail('Invalid settings in backup file.');
    const known = Object.fromEntries(Object.entries(payload.settings).filter(([key]) => PORTABLE_FIELDS.includes(key) || SECRET_FIELDS.includes(key)));
    // A goal outside today's options (older backups allowed any number) is ignored rather than rejected.
    if (known.dailyGoal !== undefined && !GOAL_OPTIONS.includes(known.dailyGoal)) delete known.dailyGoal;
    if (known.askBudget !== undefined && !ASK_BUDGETS.includes(known.askBudget)) delete known.askBudget;
    try { settings = validateSettings(known); } catch { fail('Invalid settings in backup file.'); }
  }
  const selectedJournalId = journalIds.has(payload.selectedJournalId) ? payload.selectedJournalId : null;
  return { journals, entries, notes, summaries, settings, selectedJournalId };
}

function validateNotes(list) {
  if (!Array.isArray(list) || list.length > MAX_ENTRIES) fail('Invalid AI notes in backup file.');
  const seen = new Set();
  return list.map(item => {
    if (!validEntryId(item?.entryId) || seen.has(item.entryId)) fail('Invalid AI note in backup file.');
    seen.add(item.entryId);
    if (!Array.isArray(item.tags) || item.tags.length > 50 || !Array.isArray(item.media) || item.media.length > MAX_PHOTOS) fail('Invalid AI note in backup file.');
    const media = item.media.map(part => {
      if (!validEntryId(part?.id)) fail('Invalid AI note in backup file.');
      return { id: part.id, text: text(part.text, 'AI note', 2000), described: part.described !== false };
    });
    return { entryId: item.entryId, summary: text(item.summary, 'AI note', 2000), tags: parseTags(item.tags.filter(tag => typeof tag === 'string')), media,
      source: text(item.source, 'AI note', 64), model: text(item.model ?? '', 'AI note', 200), createdAt: timestamp(item.createdAt, 'AI note date') };
  });
}

function validateSummaries(list, journalIds) {
  if (!Array.isArray(list) || list.length > MAX_ENTRIES) fail('Invalid summaries in backup file.');
  const seen = new Set();
  return list.map(item => {
    const match = SUMMARY_ID.exec(item?.id ?? '');
    if (!match || seen.has(item.id) || !journalIds.has(item.journalId) || match[2] !== item.journalId || match[1] !== item.period || match[3] !== item.start
      || !validDay(item.start) || item.end !== (item.period === 'day' ? item.start : addDays(item.start, 6)) || (item.period === 'week' && weekStart(item.start) !== item.start)
      || item.id !== summaryId(item.period, item.journalId, item.start)) fail('Invalid summary in backup file.');
    seen.add(item.id);
    if (!Number.isInteger(item.entryCount) || item.entryCount < 0) fail('Invalid summary in backup file.');
    return { id: item.id, journalId: item.journalId, period: item.period, start: item.start, end: item.end, text: text(item.text, 'summary', 4000),
      entryCount: item.entryCount, source: text(item.source, 'summary', 64), model: text(item.model ?? '', 'summary', 200), hidden: bool(item.hidden ?? false, 'summary flag'),
      createdAt: timestamp(item.createdAt, 'summary date') };
  });
}

/**
 * Merges a validated backup. Journals and entries are matched by id; the copy with the newer `updatedAt` wins
 * (ties keep the local copy). A media record without its file (a backup made without media) keeps the local file
 * if there is one and is otherwise dropped.
 */
export function importBackup(store, backup, { applySettings = false, importCredentials = false } = {}) {
  const written = [];
  try {
    return store.transaction(() => {
      const summary = { journalsAdded: 0, journalsUpdated: 0, entriesAdded: 0, entriesUpdated: 0, entriesKept: 0, mediaAdded: 0, notesAdded: 0, summariesAdded: 0, settingsApplied: false };
      for (const journal of backup.journals) {
        const current = store.journal(journal.id);
        if (!current) { store.putJournal(journal); summary.journalsAdded += 1; }
        else if (journal.updatedAt > current.updatedAt) { store.putJournal(journal); summary.journalsUpdated += 1; }
      }
      for (const entry of backup.entries) {
        const current = store.entry(entry.id);
        if (current && entry.updatedAt <= current.updatedAt) { summary.entriesKept += 1; continue; }
        const media = [];
        for (const item of entry.media) {
          const path = store.mediaPath(item);
          if (item.data) {
            if (!existsSync(path)) { writeFileSync(path, item.data); written.push(path); summary.mediaAdded += 1; }
            media.push(item);
          } else if (existsSync(path)) media.push(item);
        }
        store.putEntry({ ...entry, media });
        if (current) summary.entriesUpdated += 1; else summary.entriesAdded += 1;
      }
      // Notes and summaries: the newer copy wins; a note needs its entry here.
      for (const note of backup.notes || []) {
        if (!store.entry(note.entryId)) continue;
        const current = store.note(note.entryId);
        if (!current || note.createdAt > current.createdAt) { store.putNote(note); summary.notesAdded += 1; }
      }
      for (const item of backup.summaries || []) {
        const current = store.summary(item.id);
        if (!current || item.createdAt > current.createdAt) { store.putSummary(item); summary.summariesAdded += 1; }
      }
      if (applySettings) {
        const values = Object.fromEntries(Object.entries(backup.settings).filter(([key]) => PORTABLE_FIELDS.includes(key) || (importCredentials && SECRET_FIELDS.includes(key))));
        store.saveSettings(values);
        summary.settingsApplied = true;
      }
      return summary;
    });
  } catch (error) {
    for (const path of written) rmSync(path, { force: true });
    throw error;
  }
}
