// Summaries: AI notes per entry, a summary per finished day, and a weekly summary posted to the feed.
// Pure helpers (what is missing or out of date, prompts, reply parsing), mirrored by ios/ERsLog/Services/Summaries.swift.
// The runner that calls the model is src/summarizer.js.
import { addDays, weekStart, fnvHex, caption, formatDay, moodOf, weatherOf, parseTags, compareEntries, MAX_TAGS } from '../lib/domain.js';

export const NOTE_WINDOW_DAYS = 14;   // entries this recent get AI notes automatically (older ones on request)
export const DAY_WINDOW_DAYS = 14;    // finished days this recent get a daily summary
export const WEEK_WINDOW_DAYS = 28;   // finished weeks ending this recently get a weekly summary
export const SUMMARY_TEXT_LIMIT = 2000;
const SEP = '\u001f';

const live = entries => entries.filter(entry => !entry.archived && (entry.body.trim() || entry.media.length));

/** Fingerprint of everything a note is made from; a different value means the note is out of date. */
export const noteSource = entry => fnvHex([entry.body, entry.mood ?? '', entry.place ?? '', entry.weather ?? '', entry.temperature ?? '', entry.media.map(item => item.id).join(',')].join(SEP));
/** Fingerprint of a set of entries (a day or a week). */
export const periodSource = entries => fnvHex([...entries].sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0)).map(entry => `${entry.id}:${entry.updatedAt}`).join('|'));

/**
 * Work that is due, oldest first within each kind: notes for recent entries, then summaries of finished days, then of
 * finished weeks (Monday–Sunday). `notes` is a Map by entry id; `summaries` a Map by summary key (`day:<day>`, `week:<monday>`).
 * Also lists stale summaries whose period no longer has any entries (`drop`).
 */
export function pendingWork(entries, notes, summaries, today) {
  const list = live(entries).sort((a, b) => -compareEntries(a, b));
  const jobs = [];
  for (const entry of list) if (entry.day <= today && entry.day >= addDays(today, -(NOTE_WINDOW_DAYS - 1)) && notes.get(entry.id)?.source !== noteSource(entry)) jobs.push({ kind: 'note', entryId: entry.id });
  const byDay = groupBy(list, entry => entry.day), byWeek = groupBy(list, entry => weekStart(entry.day));
  for (const [day, items] of byDay) if (day < today && day >= addDays(today, -DAY_WINDOW_DAYS) && summaries.get(`day:${day}`)?.source !== periodSource(items)) jobs.push({ kind: 'day', start: day, end: day });
  for (const [start, items] of byWeek) {
    const end = addDays(start, 6);
    if (end < today && end >= addDays(today, -WEEK_WINDOW_DAYS) && summaries.get(`week:${start}`)?.source !== periodSource(items)) jobs.push({ kind: 'week', start, end });
  }
  for (const [key, summary] of summaries) {
    const empty = summary.period === 'day' ? !byDay.has(summary.start) : !byWeek.has(summary.start);
    if (empty) jobs.push({ kind: 'drop', key, id: summary.id });
  }
  return jobs;
}

function groupBy(list, key) {
  const map = new Map();
  for (const item of list) { const value = key(item); if (!map.has(value)) map.set(value, []); map.get(value).push(item); }
  return map;
}

/** "Wednesday 25 November 2026 · mood: good · Lisbon · 🌧️ rainy 14°" */
export function entryHeader(entry) {
  const mood = moodOf(entry.mood), weather = weatherOf(entry.weather);
  return [formatDay(entry.day), mood && `mood: ${mood.label.toLowerCase()}`, entry.place,
    weather && `${weather.label.toLowerCase()}${Number.isInteger(entry.temperature) ? ` ${entry.temperature}°C` : ''}`].filter(Boolean).join(' · ');
}

const mediaLabel = (item, index) => item.type === 'video' ? `Video (${Math.round(item.duration || 0)} s)` : `Photo ${index + 1}`;

/** The note request for one entry; `mediaNotes` are the descriptions already made for its photos or video. */
export function notePrompt(entry, mediaNotes = []) {
  const media = entry.media.map((item, index) => `- ${mediaLabel(item, index)}: ${mediaNotes.find(note => note.id === item.id)?.text || 'not described'}`);
  return [`Journal entry (${entryHeader(entry)}):`, caption(entry.body, 4000).text || '(no text)',
    media.length ? `Media:\n${media.join('\n')}` : '', entry.tags.length ? `Tags written in the entry: ${entry.tags.map(tag => `#${tag}`).join(' ')}` : ''].filter(Boolean).join('\n\n');
}
export function mediaPrompt(entry, item, index) {
  const text = caption(entry.body, 600).text;
  return `${mediaLabel(item, index)} from a journal entry on ${formatDay(entry.day)}.${text ? ` The entry says: ${text}` : ''}\n\nDescribe it.`;
}

/** Splits "Summary: … / Tags: a, b" (lenient: without labels the whole reply is the summary). */
export function parseNoteReply(reply) {
  const lines = String(reply ?? '').replace(/\r/g, '').split('\n');
  let tags = [];
  const rest = [];
  for (const line of lines) {
    const match = /^\s*\**\s*tags?\s*\**\s*:\s*\**\s*(.*)$/i.exec(line);
    if (match) tags = parseTags(match[1].split(/[,;]|\s(?=#)/).map(tag => tag.trim().replace(/\s+/g, '-')));
    else rest.push(line);
  }
  const summary = rest.join('\n').replace(/^\s*\**\s*summary\s*\**\s*:\s*\**\s*/im, '').trim().replace(/\n{2,}/g, '\n');
  return { summary: [...summary].slice(0, 600).join(''), tags: tags.slice(0, MAX_TAGS) };
}

/** What a day or week summary is made from: notes where they exist (shorter), the entry text otherwise. */
export function periodPrompt(kind, start, end, entries, notes, daySummaries = [], budget = 6000) {
  const items = [...entries].sort((a, b) => -compareEntries(a, b));
  const head = kind === 'day' ? `Journal entries from ${formatDay(start)}:` : `Journal from ${formatDay(start)} to ${formatDay(end)}.`;
  const parts = [head];
  let used = head.length;
  if (kind === 'week' && daySummaries.length) {
    const days = [...daySummaries].sort((a, b) => a.start.localeCompare(b.start)).map(summary => `${formatDay(summary.start, { year: false })}: ${summary.text}`);
    const block = `Daily summaries:\n${days.join('\n')}`;
    parts.push(block); used += block.length;
  }
  const lines = [];
  for (const entry of items) {
    const note = notes.get(entry.id);
    const text = note?.summary || caption(entry.body, kind === 'day' ? 1200 : 500).text || '(photos only)';
    const described = (note?.media || []).filter(item => item.described !== false);
    const media = described.length ? ` Media: ${described.map(item => item.text).join(' ')}` : '';
    const line = `- [${entryHeader(entry)}] ${text}${media}`;
    if (used + line.length > budget && lines.length) break;
    lines.push(line); used += line.length;
  }
  parts.push(`Entries:\n${lines.join('\n')}`);
  return parts.join('\n\n');
}

export const cleanSummary = reply => [...String(reply ?? '').trim()].slice(0, SUMMARY_TEXT_LIMIT).join('');

/** "16–22 November 2026" for a week summary card. */
export function weekLabel(start, end) {
  const a = new Date(`${start}T12:00:00Z`), b = new Date(`${end}T12:00:00Z`);
  const month = date => date.toLocaleDateString('en-GB', { timeZone: 'UTC', month: 'long' });
  if (a.getUTCMonth() === b.getUTCMonth()) return `${a.getUTCDate()}–${b.getUTCDate()} ${month(b)} ${b.getUTCFullYear()}`;
  if (a.getUTCFullYear() === b.getUTCFullYear()) return `${a.getUTCDate()} ${month(a)} – ${b.getUTCDate()} ${month(b)} ${b.getUTCFullYear()}`;
  return `${formatDay(start, { weekday: false })} – ${formatDay(end, { weekday: false })}`;
}
