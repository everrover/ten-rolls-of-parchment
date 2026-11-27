// "Ask AI" chat from the Search tab: questions about your own entries, answered by your model from a context that fits
// its window. Pure helpers, mirrored by ios/ERsLog/Services/Ask.swift. Nothing is sent until you ask.
//
// Scope: with no filters, the last 7 days and at most 24 entries (whichever is less). Filters written in the question
// widen or narrow it: "last 3 months", "this year", "in 2025", "yesterday", mood:great, weather:rainy, place:Lisbon, #tags.
// Context: the newest entries in full, then older ones through their weekly or daily summaries or their AI notes.
import { normalize, caption, compareEntries, addDays, weekStart, extractTags, formatDay, MOODS, WEATHER } from '../lib/domain.js';
import { entryHeader } from './summaries.js';

export const ASK_BUDGET = 8000;        // characters of journal context for a server model when its size is unknown
export const DEVICE_BUDGET = 2500;     // the Apple on-device model has a ~4K-token context
export const ASK_ENTRY_LIMIT = 1200;   // characters per entry shown in full
export const DEFAULT_DAYS = 7, DEFAULT_ENTRIES = 24;
const QUESTION_LIMIT = 1000, ANSWER_KEEP = 800, HISTORY_SHARE = 0.25, FULL_SHARE = 0.6;
const UNIT_DAYS = { day: 1, week: 7, month: 30, year: 365 };

/** Context size in characters: the setting, or from the model's context (≈4 characters a token, half kept for the reply). */
export function askBudget(setting, maxContext) {
  if (setting) return setting;
  if (Number.isFinite(maxContext) && maxContext > 0) return Math.max(DEVICE_BUDGET, Math.min(32000, Math.floor(maxContext * 2)));
  return ASK_BUDGET;
}

/** Reads filters out of a question. `key:value` filters are removed from the text; range words and #tags stay. */
export function parseAskFilters(question, today) {
  const filters = { from: null, to: null, range: '', moods: [], weather: [], place: '', tags: [] };
  let text = String(question ?? '').replace(/(^|\s)(mood|weather|place):(?:"([^"]*)"|(\S+))/gi, (_, space, key, quoted, plain) => {
    const raw = quoted ?? plain.replace(/[?.!;:]+$/, '');
    const values = raw.split(',').map(value => normalize(value)).filter(Boolean);
    const name = key.toLowerCase();
    if (name === 'place') filters.place = normalize(raw);
    for (const value of name === 'place' ? [] : values) {
      if (name === 'mood') {
        const mood = MOODS.find(item => String(item.value) === value || normalize(item.label) === value);
        if (mood && !filters.moods.includes(mood.value)) filters.moods.push(mood.value);
      } else {
        const weather = WEATHER.find(item => item.id === value || normalize(item.label) === value || item.id.startsWith(value));
        if (weather && !filters.weather.includes(weather.id)) filters.weather.push(weather.id);
      }
    }
    return space;
  }).replace(/\s+/g, ' ').trim();
  filters.tags = extractTags(text);
  const lower = normalize(text);
  let match;
  if ((match = /\b(?:last|past|previous)\s+(\d{1,3})\s+(day|week|month|year)s?\b/.exec(lower)) || (match = /\b(?:last|past|previous)\s+(day|week|month|year)\b/.exec(lower))) {
    const count = match.length === 3 ? Math.max(1, Number(match[1])) : 1, unit = match.length === 3 ? match[2] : match[1];
    Object.assign(filters, { from: addDays(today, -(count * UNIT_DAYS[unit]) + 1), to: today, range: `last ${count === 1 ? '' : `${count} `}${unit}${count === 1 ? '' : 's'}` });
  } else if ((match = /\bthis\s+(week|month|year)\b/.exec(lower))) {
    const from = match[1] === 'week' ? weekStart(today) : match[1] === 'month' ? `${today.slice(0, 7)}-01` : `${today.slice(0, 4)}-01-01`;
    Object.assign(filters, { from, to: today, range: `this ${match[1]}` });
  } else if (/\byesterday\b/.test(lower)) {
    const day = addDays(today, -1);
    Object.assign(filters, { from: day, to: day, range: 'yesterday' });
  } else if (/\btoday\b/.test(lower)) {
    Object.assign(filters, { from: today, to: today, range: 'today' });
  } else if ((match = /\b(?:in|during)\s+((?:19|20)\d{2})\b/.exec(lower))) {
    Object.assign(filters, { from: `${match[1]}-01-01`, to: `${match[1]}-12-31`, range: match[1] });
  } else if (/\b(?:ever|all time|always)\b/.test(lower)) {
    filters.range = 'all time';
  }
  return { question: text, filters };
}

/**
 * Follow-up questions keep the scope of the conversation: with no filters of its own a question reuses the previous
 * question's filters; with only mood/weather/place/tags it keeps the previous date range.
 */
export function followUpFilters(filters, previous) {
  if (!previous) return filters;
  if (isDefaultScope(filters)) return previous;
  if (!filters.range && previous.range) return { ...filters, from: previous.from, to: previous.to, range: previous.range };
  return filters;
}

const hasAttributes = filters => !!(filters.moods.length || filters.weather.length || filters.place || filters.tags.length);
export const isDefaultScope = filters => !filters.range && !hasAttributes(filters);

/** "Last 3 months · mood: great · rainy · Lisbon · #travel" (or the default scope). */
export function scopeLabel(filters) {
  const parts = [filters.range ? filters.range[0].toUpperCase() + filters.range.slice(1) : isDefaultScope(filters) ? `Last ${DEFAULT_DAYS} days (up to ${DEFAULT_ENTRIES} entries)` : 'All time'];
  if (filters.moods.length) parts.push(`mood: ${filters.moods.map(value => MOODS.find(mood => mood.value === value).label.toLowerCase()).join(', ')}`);
  if (filters.weather.length) parts.push(filters.weather.map(id => WEATHER.find(item => item.id === id).label.toLowerCase()).join(', '));
  if (filters.place) parts.push(filters.place);
  parts.push(...filters.tags.map(tag => `#${tag}`));
  return parts.join(' · ');
}

export function matchesFilters(entry, filters) {
  return (!filters.from || entry.day >= filters.from) && (!filters.to || entry.day <= filters.to)
    && (!filters.moods.length || filters.moods.includes(entry.mood))
    && (!filters.weather.length || filters.weather.includes(entry.weather))
    && (!filters.place || normalize(entry.place || '').includes(filters.place))
    && filters.tags.every(tag => entry.tags.includes(tag));
}

/** The entries a question is about, newest first. */
export function scopeEntries(entries, filters, today) {
  const live = entries.filter(entry => !entry.archived && (entry.body.trim() || entry.media.length) && entry.day <= today).sort(compareEntries);
  if (isDefaultScope(filters)) return live.filter(entry => entry.day >= addDays(today, -(DEFAULT_DAYS - 1))).slice(0, DEFAULT_ENTRIES);
  return live.filter(entry => matchesFilters(entry, filters));
}

const excerpt = (body, limit) => { const text = caption(body, limit); return text.more ? `${text.text}…` : text.text; };
const mediaLine = note => { const described = (note?.media || []).filter(item => item.described !== false); return described.length ? `\nMedia: ${described.map(item => item.text).join(' ')}` : ''; };
export const fullBlock = (entry, note) => `[${entryHeader(entry)}]\n${excerpt(entry.body, ASK_ENTRY_LIMIT) || '(photos only)'}${mediaLine(note)}`;
export const noteBlock = (entry, note) => `[${entryHeader(entry)} · AI note]\n${note?.summary || excerpt(entry.body, 240) || '(photos only)'}${mediaLine(note)}`;

/**
 * Builds the journal context for a question within `budget` characters. The newest entries go in full (up to 60%);
 * older ones are covered by a weekly summary (whole week in range, no mood/weather/place/tag filter), else a daily
 * summary (same rule), else the entry's AI note or a short excerpt. `notes`: Map by entry id. `summaries`: this
 * journal's summaries (`{ period, start, end, text }`).
 */
export function askContext({ entries, notes = new Map(), summaries = [], filters, today, budget = ASK_BUDGET }) {
  const scope = scopeEntries(entries, filters, today);
  const blocks = [], sources = [];
  const coverage = { entries: scope.length, full: 0, notes: 0, days: 0, weeks: 0, omitted: 0 };
  let used = 0, index = 0;
  for (; index < scope.length; index += 1) {
    const block = fullBlock(scope[index], notes.get(scope[index].id));
    if (used + block.length > budget * FULL_SHARE && blocks.length) break;
    blocks.push(block); used += block.length; coverage.full += 1; sources.push(scope[index]);
  }
  const rest = scope.slice(index), done = new Set();
  const byKey = new Map(summaries.map(summary => [`${summary.period}:${summary.start}`, summary]));
  const summarize = !hasAttributes(filters);
  const inRange = (start, end) => (!filters.from || start >= filters.from) && (!filters.to || end <= filters.to);
  for (const entry of rest) {
    if (done.has(entry.id)) continue;
    let block = null, covered = [entry], kind = 'notes';
    const week = summarize && byKey.get(`week:${weekStart(entry.day)}`);
    const day = summarize && byKey.get(`day:${entry.day}`);
    if (week && inRange(week.start, week.end)) {
      covered = rest.filter(item => weekStart(item.day) === week.start);
      block = `[Week of ${formatDay(week.start, { weekday: false })} · weekly summary of ${covered.length} entr${covered.length === 1 ? 'y' : 'ies'}]\n${week.text}`; kind = 'weeks';
    } else if (day && inRange(day.start, day.end)) {
      covered = rest.filter(item => item.day === entry.day);
      block = `[${formatDay(day.start)} · daily summary of ${covered.length} entr${covered.length === 1 ? 'y' : 'ies'}]\n${day.text}`; kind = 'days';
    } else block = noteBlock(entry, notes.get(entry.id));
    for (const item of covered) done.add(item.id);
    if (used + block.length > budget) { coverage.omitted += covered.length; continue; }
    blocks.push(block); used += block.length; coverage[kind] += 1; sources.push(...covered);
  }
  return { blocks, sources: sources.sort(compareEntries), coverage, used };
}

/** The most recent turns that fit `budget` characters, oldest first. */
export function historyText(history = [], budget) {
  const turns = [];
  let used = 0;
  for (const turn of [...history].reverse()) {
    const text = `User: ${String(turn.question ?? '').slice(0, QUESTION_LIMIT)}\nAssistant: ${excerpt(String(turn.answer ?? ''), ANSWER_KEEP)}`;
    if (used + text.length > budget) break;
    turns.unshift(text); used += text.length;
  }
  return turns.join('\n\n');
}

/** The whole request: journal context, scope, the conversation so far, then the question. */
export function askPrompt(context, { question, scope, history = [], budget = ASK_BUDGET }) {
  const past = historyText(history, Math.floor(budget * HISTORY_SHARE));
  return [`Journal context (newest first; older periods may be summaries):\n\n${context.blocks.join('\n\n---\n\n') || '(no entries in this scope)'}`,
    `Scope: ${scope} · ${context.coverage.entries} entr${context.coverage.entries === 1 ? 'y' : 'ies'}${context.coverage.omitted ? `, ${context.coverage.omitted} left out to fit` : ''}.`,
    past ? `Conversation so far:\n${past}` : '',
    `Question: ${question.trim()}`].filter(Boolean).join('\n\n');
}

/** Validates the chat history sent by a client: at most 20 turns of question/answer text. */
export function cleanHistory(value) {
  if (value === undefined) return [];
  if (!Array.isArray(value) || value.length > 20) throw Object.assign(new Error('Invalid chat history.'), { status: 400 });
  return value.map(turn => {
    if (!turn || typeof turn.question !== 'string' || typeof turn.answer !== 'string' || turn.question.length > QUESTION_LIMIT || turn.answer.length > 20000) throw Object.assign(new Error('Invalid chat history.'), { status: 400 });
    return { question: turn.question, answer: turn.answer };
  });
}
export { QUESTION_LIMIT };
