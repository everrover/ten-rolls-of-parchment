// Pure journal rules shared by the server, the React client and (mirrored) ios/Shared/Domain.swift.
// Keep both sides in step; test/domain.test.js and the iOS DomainTests pin the same expected values.
import PROMPTS from '../shared/prompts.json' with { type: 'json' };

export { PROMPTS };

/** Unicode NFKC, trimmed, single spaces, English lower case. Used for journal identity and tags. */
export const normalize = value => String(value ?? '').normalize('NFKC').trim().replace(/\s+/g, ' ').toLocaleLowerCase('en');

// A word is a run of letters/digits, optionally joined by an apostrophe or hyphen ("don't", "well-known").
const WORD = /[\p{L}\p{N}]+(?:['’-][\p{L}\p{N}]+)*/gu;
export const wordCount = text => (String(text ?? '').match(WORD) || []).length;
export const entryWords = entry => wordCount(entry?.body);
export const readingMinutes = words => Math.max(1, Math.round(words / 200));

/** 32-bit FNV-1a over UTF-8 bytes. Identical in Domain.swift so both apps pick the same daily prompt. */
export function fnv1a(text) {
  let hash = 0x811c9dc5;
  for (const byte of new TextEncoder().encode(String(text))) { hash ^= byte; hash = Math.imul(hash, 0x01000193) >>> 0; }
  return hash >>> 0;
}
/** Today's prompt; `shift` lets "Another prompt" step through the list from the day's starting point. */
/** FNV-1a as 8 hex digits: a short fingerprint used to tell when an AI note or summary is out of date. */
export const fnvHex = text => fnv1a(text).toString(16).padStart(8, '0');
export const dailyPrompt = (day, shift = 0) => PROMPTS[(fnv1a(`prompt:${day}`) + shift) % PROMPTS.length];

export const MOODS = [
  { value: 1, label: 'Rough', glyph: '😣' },
  { value: 2, label: 'Low', glyph: '😕' },
  { value: 3, label: 'Okay', glyph: '😐' },
  { value: 4, label: 'Good', glyph: '🙂' },
  { value: 5, label: 'Great', glyph: '😄' },
];
export const moodOf = value => MOODS.find(mood => mood.value === value) || null;

// ---- Place and weather (geo-tag). Weather is chosen by hand; temperature is whole °C. ----
export const WEATHER = [
  { id: 'sunny', label: 'Sunny', glyph: '☀️' },
  { id: 'partly-cloudy', label: 'Partly cloudy', glyph: '⛅' },
  { id: 'cloudy', label: 'Cloudy', glyph: '☁️' },
  { id: 'rainy', label: 'Rainy', glyph: '🌧️' },
  { id: 'stormy', label: 'Stormy', glyph: '⛈️' },
  { id: 'snowy', label: 'Snowy', glyph: '❄️' },
  { id: 'foggy', label: 'Foggy', glyph: '🌫️' },
  { id: 'windy', label: 'Windy', glyph: '💨' },
];
export const weatherOf = id => WEATHER.find(item => item.id === id) || null;
export const PLACE_LIMIT = 120;
export const TEMPERATURE_RANGE = [-90, 60];
/** "Lisbon · 🌧️ Rainy 14°" (coordinates when there is no place name). Empty when nothing is set. */
export function placeLine(entry) {
  const weather = weatherOf(entry?.weather);
  const where = entry?.place || (Number.isFinite(entry?.latitude) && Number.isFinite(entry?.longitude) ? `${entry.latitude.toFixed(3)}, ${entry.longitude.toFixed(3)}` : '');
  const sky = [weather && `${weather.glyph} ${weather.label}`, Number.isInteger(entry?.temperature) ? `${entry.temperature}°` : ''].filter(Boolean).join(' ');
  return [where, sky].filter(Boolean).join(' · ');
}

// ---- Days (local calendar dates as YYYY-MM-DD) ----
export function validDay(value) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(`${value}T12:00:00Z`);
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value;
}
export const localDay = (date = new Date()) => `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
export function addDays(day, amount) {
  const date = new Date(`${day}T12:00:00Z`);
  date.setUTCDate(date.getUTCDate() + amount);
  return date.toISOString().slice(0, 10);
}
export const weekdayOf = day => new Date(`${day}T12:00:00Z`).getUTCDay(); // 0 = Sunday
/** The Monday that starts the week containing `day`. */
export const weekStart = day => addDays(day, -((weekdayOf(day) + 6) % 7));
export function formatDay(day, { weekday = true, year = true } = {}) {
  if (!validDay(day)) return day;
  return new Date(`${day}T12:00:00Z`).toLocaleDateString('en-GB', { timeZone: 'UTC', day: 'numeric', month: 'long', ...(year ? { year: 'numeric' } : {}), ...(weekday ? { weekday: 'long' } : {}) });
}
export const monthKey = day => day.slice(0, 7);
export const formatMonth = key => new Date(`${key}-01T12:00:00Z`).toLocaleDateString('en-GB', { timeZone: 'UTC', month: 'long', year: 'numeric' });
/** Same month and day in an earlier year ("On this day"). */
export const onThisDay = (day, today) => day.slice(5) === today.slice(5) && day < today;

// ---- Entry kinds ----
/** Short entries (the default) stay under 320 characters, can carry media and can be shared. Long entries are private. */
export const SHORT_LIMIT = 320;
export const KINDS = ['short', 'long'];
/** Characters as Unicode code points (Swift: unicodeScalars.count), so both apps agree. */
export const charCount = text => [...String(text ?? '')].length;
export const fitsShort = body => charCount(body) < SHORT_LIMIT;
export const MAX_PHOTOS = 3;
export const MAX_VIDEO_SECONDS = 120;
export function mediaSummary(media = []) {
  const photos = media.filter(item => item.type === 'photo').length, video = media.find(item => item.type === 'video');
  if (video) return `a ${Math.round(video.duration || 0)}-second video`;
  return photos ? `${photos} photo${photos === 1 ? '' : 's'}` : 'no photos or video';
}

// ---- Tags (written inline as #hashtags) ----
export const MAX_TAGS = 12;
// A hashtag starts with a letter/digit/underscore right after "#", and the "#" must not follow a word character, "/", "&" or "#"
// (so "# Heading", "C#", "page/#anchor" and "&#39;" are not tags). Identical pattern in Domain.swift.
export const HASHTAG = /(?<![\p{L}\p{N}_&\/#])#([\p{L}\p{N}_][\p{L}\p{N}_-]*)/gu;
/** Tags are the inline #hashtags of the text, normalized, first occurrence order, at most 12. */
export function extractTags(...texts) {
  return parseTags(texts.flatMap(text => [...String(text ?? '').matchAll(HASHTAG)].map(match => match[1].replace(/-+$/, ''))));
}
export function parseTags(value) {
  const parts = Array.isArray(value) ? value : String(value ?? '').split(/[,\n]/);
  const tags = [];
  for (const part of parts) {
    const tag = normalize(String(part).replace(/^#+/, '')).slice(0, 40);
    if (tag && !tags.includes(tag)) tags.push(tag);
    if (tags.length === MAX_TAGS) break;
  }
  return tags;
}

// ---- Ordering, search and excerpts ----
/** Newest day first; within a day, newest created first. */
export const compareEntries = (a, b) => b.day.localeCompare(a.day) || b.createdAt.localeCompare(a.createdAt) || a.id.localeCompare(b.id);

export function plainText(markdown) {
  return String(markdown ?? '')
    .replace(/```[\s\S]*?```/g, ' ')
    .replace(/!\[[^\]]*\]\([^)]*\)/g, ' ')
    .replace(/\[([^\]]*)\]\([^)]*\)/g, '$1')
    .replace(/^\s{0,3}(#{1,6}|>|[-*+]|\d+\.)\s+/gm, '')
    .replace(/[*_`~]+/g, '')
    .replace(/\s+/g, ' ')
    .trim();
}
export function excerpt(markdown, limit = 220) {
  const text = plainText(markdown);
  if (text.length <= limit) return text;
  const cut = text.slice(0, limit);
  return `${cut.slice(0, Math.max(cut.lastIndexOf(' '), limit - 30)).trimEnd()}…`;
}
/** Search over the text, tags and prompt. "#tag" terms must match a tag exactly. */
export function matchesSearch(entry, query) {
  const terms = normalize(query).split(' ').filter(Boolean);
  if (!terms.length) return true;
  const haystack = normalize([plainText(entry.body), entry.prompt || '', entry.place || '', ...(entry.tags || [])].join(' '));
  return terms.every(term => term.startsWith('#') && term.length > 1 ? (entry.tags || []).includes(term.slice(1)) : haystack.includes(term));
}

// ---- Writing history ----
/** Levels for the heatmap and the daily goal. `all` = goal met; with no goal, any writing counts as `all`. */
export function writingLevel(words, goal) {
  if (!words) return 'none';
  if (!goal) return 'all';
  const ratio = words / goal;
  return ratio >= 1 ? 'all' : ratio >= 0.5 ? 'partial' : 'some';
}
/** Words per day from non-archived entries. */
export function wordsByDay(entries) {
  const days = {};
  for (const entry of entries) if (!entry.archived) {
    const words = entryWords(entry);
    if (words) days[entry.day] = (days[entry.day] || 0) + words;
  }
  return days;
}
/** Consecutive days with writing, ending today (or yesterday, so the streak survives until today ends). */
export function currentStreak(days, today) {
  let day = days[today] ? today : addDays(today, -1), count = 0;
  while (days[day]) { count += 1; day = addDays(day, -1); }
  return count;
}
export function longestStreak(days) {
  const sorted = Object.keys(days).filter(day => days[day]).sort();
  let best = 0, run = 0, previous = null;
  for (const day of sorted) { run = previous && addDays(previous, 1) === day ? run + 1 : 1; best = Math.max(best, run); previous = day; }
  return best;
}
export function journalStats(entries, today, goal) {
  const days = wordsByDay(entries), live = entries.filter(entry => !entry.archived);
  return {
    entries: live.length,
    words: Object.values(days).reduce((sum, words) => sum + words, 0),
    daysWritten: Object.keys(days).length,
    streak: currentStreak(days, today),
    longest: longestStreak(days),
    todayWords: days[today] || 0,
    todayLevel: writingLevel(days[today] || 0, goal),
    days,
  };
}
/** Week columns (Monday first) covering the last `weeks` weeks up to `today`, for the year heatmap. */
export function heatmapWeeks(today, weeks = 53) {
  const offset = (weekdayOf(today) + 6) % 7; // days since Monday
  const start = addDays(today, -offset - (weeks - 1) * 7);
  return Array.from({ length: weeks }, (_, week) => Array.from({ length: 7 }, (_, index) => {
    const day = addDays(start, week * 7 + index);
    return day > today ? null : day;
  }));
}

// ---- Markdown export ----
export function entryMarkdown(entry, journalTitle = '') {
  const mood = moodOf(entry.mood);
  const meta = [formatDay(entry.day), journalTitle, mood ? `Mood: ${mood.label}` : '', placeLine(entry)].filter(Boolean).join(' · ');
  return `# ${formatDay(entry.day)}\n\n_${meta}_\n\n${entry.prompt ? `> ${entry.prompt}\n\n` : ''}${entry.body.trim()}\n`;
}
/** File name from the date and the first few words of the text. */
export const entryFileName = entry => `${entry.day}-${(normalize(plainText(entry.body).replace(/#/g, '')).split(' ').slice(0, 6).join(' ').replace(/[^\p{L}\p{N}]+/gu, '-').replace(/^-|-$/g, '').slice(0, 60) || 'entry')}.md`;

// ---- Schema 1 → 2 (titles and separate tags were removed) ----
/** Folds an old entry's title and any tags not already written inline into its text, so nothing is lost. */
export function mergeLegacyText({ title = '', body = '', tags = [] }) {
  let text = String(body ?? '');
  const heading = String(title ?? '').trim();
  if (heading) text = text.trim() ? `${heading}\n\n${text}` : heading;
  const present = extractTags(text);
  const missing = parseTags(tags).map(tag => tag.replace(/\s+/g, '-')).filter(tag => !present.includes(tag));
  if (missing.length) text = `${text.trimEnd()}${text.trim() ? '\n\n' : ''}${missing.map(tag => `#${tag}`).join(' ')}`;
  return text;
}
export const kindOf = body => fitsShort(body) ? 'short' : 'long';

// ---- Feed captions ----
/** Caption text for a post: Markdown markers removed, line breaks kept, cut near `limit` code points at a word boundary. */
export function caption(body, limit = SHORT_LIMIT) {
  const text = String(body ?? '')
    .replace(/```[\s\S]*?```/g, ' ')
    .replace(/!\[[^\]]*\]\([^)]*\)/g, ' ')
    .replace(/\[([^\]]*)\]\([^)]*\)/g, '$1')
    .replace(/^[ \t]{0,3}(#{1,6}|>|[-*+]|\d+\.)[ \t]+/gm, '')
    .replace(/[*`~]+/g, '')
    .replace(/[ \t]+/g, ' ')
    .replace(/ ?\n ?/g, '\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
  const points = [...text];
  if (points.length <= limit) return { text, more: false };
  let cut = points.slice(0, limit).join('');
  const space = Math.max(cut.lastIndexOf(' '), cut.lastIndexOf('\n'));
  if (space > [...cut].length - 40 && space > 0) cut = cut.slice(0, space);
  return { text: cut.trimEnd(), more: true };
}

// ---- Stats views ----
/** The last `count` days ending today, oldest first. */
export const lastDays = (today, count = 7) => Array.from({ length: count }, (_, index) => addDays(today, index - count + 1));
/** Monday-first weeks for the month containing `day`; days outside the month are null. */
export function monthWeeks(day) {
  const first = `${day.slice(0, 7)}-01`;
  const start = addDays(first, -((weekdayOf(first) + 6) % 7));
  const weeks = [];
  for (let cursor = start; cursor.slice(0, 7) <= day.slice(0, 7) || weeks.length === 0; ) {
    const week = Array.from({ length: 7 }, (_, index) => { const value = addDays(cursor, index); return value.slice(0, 7) === day.slice(0, 7) ? value : null; });
    weeks.push(week);
    cursor = addDays(cursor, 7);
    if (cursor.slice(0, 7) > day.slice(0, 7)) break;
  }
  return weeks;
}
export const addMonths = (day, amount) => {
  const date = new Date(`${day.slice(0, 7)}-01T12:00:00Z`);
  date.setUTCMonth(date.getUTCMonth() + amount);
  return date.toISOString().slice(0, 10);
};
export const weekdayShort = day => new Date(`${day}T12:00:00Z`).toLocaleDateString('en-GB', { timeZone: 'UTC', weekday: 'short' });
