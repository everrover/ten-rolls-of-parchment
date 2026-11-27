import test from 'node:test';
import assert from 'node:assert/strict';
import { unzipSync, zipSync, strToU8, strFromU8 } from 'fflate';
import { DatabaseSync } from 'node:sqlite';
import { mkdtempSync, existsSync, readdirSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { Store, journalIdOf } from '../src/store.js';
import { createApi } from '../src/api.js';
import { parseAskFilters, followUpFilters, askContext, askPrompt, scopeLabel, askBudget, historyText } from '../src/ask.js';
import { pendingWork, noteSource, periodSource, parseNoteReply, weekLabel } from '../src/summaries.js';
import { videoFits } from '../src/summarizer.js';
import { videoDuration, sniff } from '../src/media.js';
import { sharePrompt } from '../src/share.js';
import { DEFAULT_SETTINGS } from '../src/defaults.js';
import { mp4, jpeg, heic } from './fixtures.js';

const BASE = 'http://127.0.0.1:3002';
const setup = (fetcher) => { const store = new Store(':memory:'); return { store, api: createApi({ store, fetcher }) }; };
const call = async (api, method, path, data, headers = {}) => {
  const response = await api(new Request(BASE + path, { method, headers: { host: '127.0.0.1:3002', origin: BASE, 'content-type': 'application/json', ...headers }, body: data === undefined ? undefined : data instanceof Uint8Array ? data : JSON.stringify(data) }));
  const type = response.headers.get('content-type') || '';
  return { status: response.status, headers: response.headers, data: type.includes('json') ? await response.json() : new Uint8Array(await response.arrayBuffer()) };
};
const newEntry = async (api, fields = {}) => {
  const state = (await call(api, 'GET', '/api/state')).data;
  return (await call(api, 'POST', '/api/entries', { journalId: state.selectedJournalId, day: '2026-11-27', body: 'Hello', ...fields })).data.entry;
};

test('entries: no titles, tags from inline hashtags, kind inferred from length; archive and delete', async () => {
  const { api } = setup();
  const state = (await call(api, 'GET', '/api/state')).data;
  assert.equal(state.journals[0].id, journalIdOf('My Journal'));
  const created = await call(api, 'POST', '/api/entries', { journalId: state.selectedJournalId, day: '2026-11-27', title: 'ignored', body: 'Quiet day. #Calm #calm', tags: ['ignored'], mood: 4 });
  assert.equal(created.status, 201);
  const entry = created.data.entry;
  assert.equal(entry.title, undefined);
  assert.deepEqual(entry.tags, ['calm']);
  assert.equal(entry.kind, 'short');
  const long = await call(api, 'PATCH', `/api/entries/${entry.id}`, { body: `${'word '.repeat(64)}#later` });
  assert.equal(long.data.entry.kind, 'long');
  assert.deepEqual(long.data.entry.tags, ['later']);
  assert.equal((await call(api, 'PATCH', `/api/entries/${entry.id}`, { mood: 9 })).status, 400);
  assert.equal((await call(api, 'DELETE', `/api/entries/${entry.id}`)).status, 409);
  await call(api, 'PATCH', `/api/entries/${entry.id}`, { archived: true });
  assert.equal((await call(api, 'GET', '/api/archive')).data.entries.length, 1);
  assert.equal((await call(api, 'DELETE', `/api/entries/${entry.id}`)).status, 204);
});

test('host and origin checks', async () => {
  const { api } = setup();
  assert.equal((await call(api, 'GET', '/api/state', undefined, { host: 'evil.example' })).status, 403);
  assert.equal((await call(api, 'POST', '/api/journals', { title: 'X' }, { origin: 'https://evil.example' })).status, 403);
  assert.equal((await call(api, 'POST', '/api/journals', { title: 'X' }, { 'sec-fetch-site': 'cross-site' })).status, 403);
});

test('journals: create, duplicate, rename keeps id, select', async () => {
  const { api } = setup();
  const made = await call(api, 'POST', '/api/journals', { title: 'Dreams' });
  assert.equal(made.status, 201);
  assert.equal((await call(api, 'POST', '/api/journals', { title: '  dreams ' })).status, 409);
  const renamed = await call(api, 'PATCH', `/api/journals/${made.data.journal.id}`, { title: 'Night dreams' });
  assert.equal(renamed.data.journal.id, journalIdOf('Dreams'));
  assert.equal((await call(api, 'GET', '/api/state')).data.selectedJournalId, made.data.journal.id);
});

test('settings mask the token, validate values and keep share prompts', async () => {
  const { api } = setup();
  const saved = await call(api, 'PATCH', '/api/settings', { dailyGoal: 640, modelToken: 'secret', shareTwitterPrompt: 'Short: {{text}}' });
  assert.equal(saved.data.settings.modelToken, '');
  assert.equal(saved.data.settings.hasModelToken, true);
  assert.equal(saved.data.settings.shareTwitterPrompt, 'Short: {{text}}');
  assert.equal(saved.data.settings.dailyGoal, 640);
  assert.equal((await call(api, 'PATCH', '/api/settings', { dailyGoal: 300 })).status, 400, 'goal must be one of the options');
  assert.equal((await call(api, 'PATCH', '/api/settings', { dailyGoal: -1 })).status, 400);
  assert.equal(saved.data.settings.dictionaryLookups, undefined);
  assert.equal((await call(api, 'PATCH', '/api/settings', { shareInstagramPrompt: '  ' })).status, 400);
});

test('model connection uses Bearer auth and lists ready models first', async () => {
  const seen = [];
  const fetcher = async (url, options) => {
    seen.push([url, options.headers.Authorization]);
    if (url.endsWith('/api/models')) return Response.json([{ id: 'b', index: 2 }, { id: 'a', index: 1, default: true }, { id: 'c', downloaded: false }]);
    return Response.json({ reply: '<think>hmm</think>What made you smile today?' });
  };
  const { api } = setup(fetcher);
  const connected = await call(api, 'POST', '/api/model/connect', { modelUrl: 'http://127.0.0.1:8000/', modelToken: 'tok' });
  assert.deepEqual(connected.data.models.map(model => model.id), ['a', 'b']);
  assert.deepEqual(connected.data.unavailable.map(model => model.id), ['c']);
  assert.equal(seen[0][1], 'Bearer tok');
  assert.equal((await call(api, 'POST', '/api/models/test', { modelId: 'a' })).data.reply, 'What made you smile today?');
});

test('media: type from bytes, duration from the movie header, short entries only, limits', async () => {
  assert.equal(sniff(jpeg()), 'jpg');
  assert.equal(sniff(heic()), null);
  assert.equal(videoDuration(mp4(95.5)), 95.5);
  assert.equal(sniff(mp4(3, 'qt  ')), 'mov');
  // A real recording from Chrome's MediaRecorder (fragmented MP4): length from the header, and from the fragments if the header says 0.
  const recorded = new Uint8Array(readFileSync(new URL('./fixtures/chrome-recording.mp4', import.meta.url)));
  assert.equal(videoDuration(recorded), 2.474);
  const zeroed = new Uint8Array(recorded), at = Buffer.from(zeroed).indexOf('mvhd');
  new DataView(zeroed.buffer).setBigUint64(at + 4 + 24, 0n);
  assert.ok(Math.abs(videoDuration(zeroed) - 2.473) < 0.01);
  const { api, store } = setup();
  const entry = await newEntry(api);
  const upload = (bytes, id = entry.id) => call(api, 'POST', `/api/entries/${id}/media`, bytes, { 'content-type': 'application/octet-stream' });
  assert.equal((await upload(heic())).status, 400);
  assert.equal((await upload(mp4(121))).status, 400);
  for (let i = 0; i < 3; i++) assert.equal((await upload(jpeg())).status, 201);
  assert.equal((await upload(jpeg())).status, 409);
  const withPhotos = (await upload(mp4(10))).status;
  assert.equal(withPhotos, 409, 'a video cannot join photos');
  const photo = store.entry(entry.id).media[0];
  const served = await call(api, 'GET', `/api/media/${photo.id}`);
  assert.equal(served.headers.get('content-type'), 'image/jpeg');
  const ranged = await call(api, 'GET', `/api/media/${photo.id}`, undefined, { range: 'bytes=0-3' });
  assert.equal(ranged.status, 206);
  assert.deepEqual([...ranged.data], [0xff, 0xd8, 0xff, 0xe0]);
  // With media attached the text must stay short.
  assert.equal((await call(api, 'PATCH', `/api/entries/${entry.id}`, { body: 'x'.repeat(400) })).status, 409);
  for (const item of store.entry(entry.id).media) await call(api, 'DELETE', `/api/media/${item.id}`);
  assert.equal(readdirSync(store.mediaDir).length, 0);
  assert.equal((await upload(mp4(60))).status, 201);
  assert.equal(store.entry(entry.id).media[0].duration, 60);
  const long = await newEntry(api, { body: 'y'.repeat(500) });
  assert.equal((await upload(jpeg(), long.id)).status, 409);
});

test('share drafts: short entries only, per-platform prompts, quotes cleaned', async () => {
  const prompts = [];
  const fetcher = async (url, options) => {
    if (url.endsWith('/api/models')) return Response.json([{ id: 'm', default: true }]);
    prompts.push(JSON.parse(options.body));
    return Response.json({ reply: '"Rain on the window, coffee in hand. #slowmornings"' });
  };
  const { api } = setup(fetcher);
  const entry = await newEntry(api, { body: 'Coffee by the window while it rained. #slowmornings', mood: 5 });
  assert.equal((await call(api, 'POST', '/api/share/draft', { entryId: entry.id, platform: 'twitter' })).status, 400, 'needs a model');
  await call(api, 'POST', '/api/model/connect', { modelUrl: 'http://127.0.0.1:8000', modelToken: 't' });
  const draft = await call(api, 'POST', '/api/share/draft', { entryId: entry.id, platform: 'twitter' });
  assert.equal(draft.data.text, 'Rain on the window, coffee in hand. #slowmornings');
  assert.equal(draft.data.overLimit, false);
  assert.match(prompts[0].system_prompt, /X \(Twitter\)/);
  assert.match(prompts[0].prompt, /mood: great/);
  assert.match(prompts[0].prompt, /Coffee by the window/);
  await call(api, 'POST', '/api/share/draft', { entryId: entry.id, platform: 'instagram' });
  assert.match(prompts[1].system_prompt, /Instagram/);
  assert.match(prompts[1].prompt, /no photos or video/);
  assert.equal((await call(api, 'POST', '/api/share/draft', { entryId: entry.id, platform: 'myspace' })).status, 400);
  const long = await newEntry(api, { body: 'z'.repeat(400) });
  assert.equal((await call(api, 'POST', '/api/share/draft', { entryId: long.id, platform: 'twitter' })).status, 409);
  const custom = sharePrompt({ body: 'Hi', mood: null, tags: [], day: '2026-11-27', media: [] }, 'twitter', { ...DEFAULT_SETTINGS, shareTwitterPrompt: 'No placeholder' });
  assert.match(custom.prompt, /Note:\nHi$/);
});

test('Ask AI filters: ranges, mood, weather, place and #tags (pinned for Ask.swift)', () => {
  const today = '2026-11-27';
  const parse = text => parseAskFilters(text, today);
  assert.deepEqual(parse('What made me happy?').filters, { from: null, to: null, range: '', moods: [], weather: [], place: '', tags: [] });
  assert.equal(scopeLabel(parse('What made me happy?').filters), 'Last 7 days (up to 24 entries)');
  const wide = parse('What did I do in the last 3 months mood:great,good weather:rain place:"New York" #Travel?');
  assert.equal(wide.question, 'What did I do in the last 3 months #Travel?');
  assert.deepEqual([wide.filters.from, wide.filters.to, wide.filters.range], ['2026-08-30', today, 'last 3 months']);
  assert.deepEqual([wide.filters.moods, wide.filters.weather, wide.filters.place, wide.filters.tags], [[5, 4], ['rainy'], 'new york', ['travel']]);
  assert.equal(scopeLabel(wide.filters), 'Last 3 months · mood: great, good · rainy · new york · #travel');
  assert.deepEqual([parse('how was last week').filters.from, parse('this week?').filters.from, parse('this month').filters.from, parse('this year').filters.from], ['2026-11-21', '2026-11-23', '2026-11-01', '2026-01-01']);
  assert.deepEqual([parse('trips in 2025').filters.from, parse('trips in 2025').filters.to], ['2025-01-01', '2025-12-31']);
  assert.deepEqual([parse('yesterday?').filters.from, parse('last 2 years').filters.from], ['2026-11-26', '2024-11-28']);
  assert.equal(scopeLabel(parse('#work').filters), 'All time · #work');
  // Follow-ups keep the conversation's scope.
  const month = parse('this month').filters;
  assert.equal(scopeLabel(followUpFilters(parse('why?').filters, month)), 'This month');
  assert.equal(scopeLabel(followUpFilters(parse('and weather:rainy').filters, month)), 'This month · rainy');
  assert.equal(scopeLabel(followUpFilters(parse('in 2025 then?').filters, month)), '2025');
  assert.equal(followUpFilters(month, null), month);
  assert.equal(askBudget(0, 8192), 16384);
  assert.equal(askBudget(0, undefined), 8000);
  assert.equal(askBudget(4000, 8192), 4000);
  assert.equal(historyText([{ question: 'a', answer: 'b' }, { question: 'c', answer: 'd' }], 20), 'User: c\nAssistant: d');
});

test('Ask AI context: newest in full, older through weekly/daily summaries or notes, within the budget', () => {
  const entry = (day, body, extra = {}) => ({ id: `${day}-${body.length}`, day, body, mood: null, tags: [], media: [], archived: false, createdAt: `${day}T10:00:00.000Z`, updatedAt: `${day}T10:00:00.000Z`, ...extra });
  const today = '2026-11-27';
  const entries = [entry('2026-11-27', 'Today '.repeat(100)), entry('2026-11-26', 'Market day'), entry('2026-11-18', 'Rainy walk', { weather: 'rainy' }), entry('2026-11-17', 'Work'), entry('2026-11-10', 'Old'), entry('2026-11-01', 'Older', { archived: true })];
  // Default scope: the last 7 days only.
  const recent = askContext({ entries, filters: parseAskFilters('hi', today).filters, today, budget: 8000 });
  assert.deepEqual([recent.coverage.entries, recent.coverage.full], [2, 2]);
  const summaries = [{ period: 'week', start: '2026-11-16', end: '2026-11-22', text: 'A wet week.' }, { period: 'day', start: '2026-11-10', end: '2026-11-10', text: 'An old day.' }];
  const notes = new Map([['2026-11-26-10', { summary: 'Bought figs.', media: [{ text: 'Not described.', described: false }] }]]);
  const wide = askContext({ entries, notes, summaries, filters: parseAskFilters('last month', today).filters, today, budget: 1000 });
  assert.deepEqual(wide.coverage, { entries: 5, full: 1, notes: 1, days: 1, weeks: 1, omitted: 0 });
  assert.match(wide.blocks[1], /AI note\]\nBought figs\.$/);
  assert.match(wide.blocks[2], /weekly summary of 2 entries\]\nA wet week\./);
  assert.match(wide.blocks[3], /daily summary of 1 entry\]\nAn old day\./);
  // A weather filter can't use summaries (they mix weathers): notes or excerpts instead.
  const wet = askContext({ entries, summaries, filters: parseAskFilters('weather:rainy last month', today).filters, today, budget: 8000 });
  assert.deepEqual([wet.coverage.entries, wet.coverage.full, wet.sources[0].day], [1, 1, '2026-11-18']);
  const tight = askContext({ entries, summaries: [], filters: parseAskFilters('this month', today).filters, today, budget: 700 });
  assert.ok(tight.coverage.omitted > 0 && tight.used <= 700 + 700);
  const prompt = askPrompt(wide, { question: 'How was it?', scope: 'Last month', history: [{ question: 'Hi', answer: 'Hello' }], budget: 1000 });
  assert.match(prompt, /Scope: Last month · 5 entries\.\n\nConversation so far:\nUser: Hi\nAssistant: Hello\n\nQuestion: How was it\?$/);
});

test('Ask AI chat: model required, filters and history reach the model, sources come back', async () => {
  const sent = [];
  const fetcher = async (url, options) => {
    if (url.endsWith('/api/models')) return Response.json([{ id: 'm', default: true, max_context: 4096 }]);
    sent.push(JSON.parse(options.body));
    return Response.json({ reply: '<think>…</think>You felt calm on 26 November.' });
  };
  const { api, store } = setup(fetcher);
  const one = await newEntry(api, { day: '2026-11-26', body: 'Coffee by the window, felt calm. #rain', mood: 4, place: 'Lisbon', weather: 'rainy', temperature: 14 });
  await newEntry(api, { day: '2026-11-10', body: 'Busy day at work, meetings.' });
  assert.equal((await call(api, 'POST', '/api/ask', { question: 'When was I calm?', today: '2026-11-27' })).status, 400, 'needs a model');
  await call(api, 'POST', '/api/model/connect', { modelUrl: 'http://127.0.0.1:8000', modelToken: 't' });
  const result = await call(api, 'POST', '/api/ask', { question: 'When was I calm?', today: '2026-11-27', history: [{ question: 'Hi', answer: 'Hello there' }] });
  assert.equal(result.data.answer, 'You felt calm on 26 November.');
  assert.deepEqual(result.data.entries.map(entry => entry.id), [one.id]);
  assert.equal(result.data.scope, 'Last 7 days (up to 24 entries)');
  assert.equal(sent[0].system_prompt, store.settings().askSystem);
  assert.match(sent[0].prompt, /\[Thursday,? 26 November 2026 · mood: good · Lisbon · rainy 14°C\]\nCoffee by the window, felt calm\. #rain/);
  assert.match(sent[0].prompt, /User: Hi\nAssistant: Hello there\n\nQuestion: When was I calm\?$/);
  assert.doesNotMatch(sent[0].prompt, /meetings/);
  const wider = await call(api, 'POST', '/api/ask', { question: 'What happened this month mood:okay?', today: '2026-11-27' });
  assert.equal(wider.data.scope, 'This month · mood: okay');
  const follow = await call(api, 'POST', '/api/ask', { question: 'and #rain?', today: '2026-11-27', history: [{ question: 'What happened this month mood:okay?', answer: 'Nothing.' }] });
  assert.equal(follow.data.scope, 'This month · #rain');
  sent.pop();
  assert.deepEqual(wider.data.entries, []);
  assert.match(sent[1].prompt, /\(no entries in this scope\)[\s\S]*Question: What happened this month$/);
  assert.equal((await call(api, 'POST', '/api/ask', { question: '  ' })).status, 400);
  assert.equal((await call(api, 'POST', '/api/ask', { question: 'x', history: [{ question: 1 }] })).status, 400);
});

test('place and weather: validated, searchable in Ask filters, kept on update', async () => {
  const { api } = setup();
  const entry = await newEntry(api, { place: '  Porto  ', latitude: 41.15, longitude: -8.61, weather: 'sunny', temperature: 21 });
  assert.deepEqual([entry.place, entry.latitude, entry.weather, entry.temperature], ['Porto', 41.15, 'sunny', 21]);
  assert.equal((await call(api, 'PATCH', `/api/entries/${entry.id}`, { weather: 'hail' })).status, 400);
  assert.equal((await call(api, 'PATCH', `/api/entries/${entry.id}`, { latitude: 10 })).status, 400);
  assert.equal((await call(api, 'PATCH', `/api/entries/${entry.id}`, { temperature: 21.5 })).status, 400);
  const updated = (await call(api, 'PATCH', `/api/entries/${entry.id}`, { body: 'Changed' })).data.entry;
  assert.deepEqual([updated.place, updated.longitude, updated.weather], ['Porto', -8.61, 'sunny']);
  assert.equal((await call(api, 'PATCH', `/api/entries/${entry.id}`, { place: '', latitude: null, longitude: null })).data.entry.place, null);
});

test('summaries: due work, notes with per-photo descriptions, daily and weekly summaries, feed and hiding', async () => {
  const sent = [];
  let vision = true;
  const fetcher = async (url, options) => {
    if (url.endsWith('/api/models')) return Response.json([{ id: 'v', default: true, vision, max_context: 8192 }]);
    const request = JSON.parse(options.body);
    sent.push(request);
    if (request.media) return Response.json({ reply: 'A bowl of figs on a table.' });
    if (request.system_prompt.startsWith('You write private notes')) return Response.json({ reply: 'Summary: You bought figs.\nTags: Market, food, #figs' });
    return Response.json({ reply: request.system_prompt.includes('weekly') ? 'A good week.\nHighlights:\n1. Mon: figs\n2. Tue\n3. Wed' : 'A calm day.' });
  };
  const { api, store } = setup(fetcher);
  const today = '2026-11-27';
  const market = await newEntry(api, { day: '2026-11-23', body: 'Market #food' });
  await call(api, 'POST', `/api/entries/${market.id}/media`, jpeg());
  await newEntry(api, { day: '2026-11-24', body: 'Quiet' });
  await newEntry(api, { day: '2026-11-27', body: 'Today' });
  await newEntry(api, { day: '2026-10-01', body: 'Too old for automatic notes' });
  const journalId = store.selectedJournalId();
  const jobs = pendingWork(store.entries(journalId), new Map(), new Map(), today);
  assert.deepEqual(jobs.map(job => `${job.kind}:${job.entryId ? store.entry(job.entryId).day : job.start}`), ['note:2026-11-23', 'note:2026-11-24', 'note:2026-11-27', 'day:2026-11-23', 'day:2026-11-24']);
  assert.equal((await call(api, 'POST', '/api/summaries/run', { today })).data.reason, 'Connect a model in Settings to make summaries.');
  await call(api, 'POST', '/api/model/connect', { modelUrl: 'http://127.0.0.1:8000', modelToken: 't' });
  const run = (await call(api, 'POST', '/api/summaries/run', { today })).data;
  assert.deepEqual([run.done, run.pending], [5, 0]);
  const photoCall = sent.find(request => request.media);
  assert.equal(photoCall.media[0].type, 'image/jpeg');
  assert.match(sent[1].prompt, /Media:\n- Photo 1: A bowl of figs on a table\./);
  const note = (await call(api, 'GET', `/api/entries/${market.id}/notes`)).data.note;
  assert.deepEqual([note.summary, note.tags, note.media[0].described, note.stale], ['You bought figs.', ['market', 'food', 'figs'], true, false]);
  assert.equal(store.summary(`day:${journalId}:2026-11-23`).text, 'A calm day.');
  // Next week: the finished week gets its summary, posted to the feed.
  const later = (await call(api, 'POST', '/api/summaries/run', { today: '2026-11-30' })).data;
  assert.equal(later.summaries.length, 1);
  assert.deepEqual([later.summaries[0].start, later.summaries[0].end, later.summaries[0].entryCount], ['2026-11-23', '2026-11-29', 3]);
  assert.match(sent.at(-1).prompt, /Daily summaries:\n.*A calm day\./);
  assert.equal((await call(api, 'GET', '/api/state')).data.summaries.length, 1);
  assert.deepEqual((await call(api, 'POST', '/api/summaries/hide', { id: later.summaries[0].id })).data.summaries, []);
  assert.equal(store.summary(later.summaries[0].id).hidden, true);
  // Editing makes the note stale; it is remade on request. Without vision, media is not sent.
  vision = false;
  await call(api, 'PATCH', `/api/entries/${market.id}`, { body: 'Market and #food' });
  assert.equal((await call(api, 'GET', `/api/entries/${market.id}/notes`)).data.note.stale, true);
  const count = sent.length;
  const remade = (await call(api, 'POST', `/api/entries/${market.id}/notes`)).data.note;
  assert.deepEqual([remade.stale, remade.media[0].described, sent.length - count], [false, false, 1]);
  // Off: nothing runs unless asked.
  await call(api, 'PATCH', '/api/settings', { autoSummaries: false });
  assert.equal((await call(api, 'POST', '/api/summaries/run', { today })).data.reason, 'Automatic summaries are off.');
  // Archiving every entry of a day drops its summary.
  const quiet = store.entries(journalId).find(entry => entry.day === '2026-11-24');
  await call(api, 'PATCH', `/api/entries/${quiet.id}`, { archived: true });
  await call(api, 'POST', '/api/summaries/run', { today, manual: true });
  assert.equal(store.summary(`day:${journalId}:2026-11-24`), null);
});

test('summary helpers (pinned for Summaries.swift)', () => {
  const entry = { id: 'a', body: 'Hi', mood: 4, place: 'Porto', weather: 'sunny', temperature: 21, media: [{ id: 'm1' }], updatedAt: '2026-11-27T10:00:00.000Z' };
  assert.equal(noteSource(entry), '1f91d2ad');
  assert.equal(periodSource([entry, { ...entry, id: '0' }]), '9d20b142');
  assert.deepEqual(parseNoteReply('**Summary:** A walk.\nTags: Sea, #long walk'), { summary: 'A walk.', tags: ['sea', 'long-walk'] });
  assert.deepEqual(parseNoteReply('Just text'), { summary: 'Just text', tags: [] });
  assert.equal(weekLabel('2026-11-23', '2026-11-29'), '23–29 November 2026');
  assert.equal(weekLabel('2026-11-30', '2026-12-06'), '30 November – 6 December 2026');
  assert.equal(videoFits(9000, 8192), true);
  assert.equal(videoFits(30000, 8192), false);
  assert.equal(videoFits(10, undefined), false);
});

test('backup v2 round trip carries media; newer edits win; media-less backups keep local files', async () => {
  const one = setup(), two = setup();
  const entry = await newEntry(one.api, { body: 'v1 #sea' });
  await call(one.api, 'POST', `/api/entries/${entry.id}/media`, jpeg());
  await call(one.api, 'PATCH', '/api/settings', { dailyGoal: 1000, modelToken: 'secret' });
  const zip = (await call(one.api, 'GET', '/api/export')).data;
  const files = unzipSync(zip);
  assert.equal(Object.keys(files).filter(name => name.startsWith('media/')).length, 1);
  assert.equal(JSON.parse(strFromU8(files['erslog.json'])).settings.modelToken, undefined);
  const manifest = JSON.parse(strFromU8(files['manifest.json']));
  assert.deepEqual([manifest.application, manifest.format, manifest.version], ['ERsLog', 'erslog', 3]);

  const first = (await call(two.api, 'POST', '/api/import?settings=1', zip, { 'content-type': 'application/zip' })).data.summary;
  assert.equal(first.entriesAdded, 1);
  assert.equal(first.mediaAdded, 1);
  assert.equal(two.store.entry(entry.id).media.length, 1);
  assert.equal(two.store.settings().dailyGoal, 1000);
  assert.equal(two.store.settings().modelToken, '');
  assert.equal((await call(two.api, 'POST', '/api/import', zip)).data.summary.entriesKept, 1);

  await new Promise(resolve => setTimeout(resolve, 5));
  await call(two.api, 'PATCH', `/api/entries/${entry.id}`, { body: 'v2 from the other device #sea' });
  const back = (await call(two.api, 'GET', '/api/export?media=0')).data;
  assert.equal(Object.keys(unzipSync(back)).some(name => name.startsWith('media/')), false);
  const merged = (await call(one.api, 'POST', '/api/import', back)).data.summary;
  assert.equal(merged.entriesUpdated, 1);
  assert.equal(one.store.entry(entry.id).body, 'v2 from the other device #sea');
  assert.equal(one.store.entry(entry.id).media.length, 1, 'local photo kept');
});

test('backup v3 carries place, weather, AI notes and summaries; the newer copy wins', async () => {
  const one = setup(), two = setup();
  const entry = await newEntry(one.api, { day: '2026-11-24', body: 'Rain #walk', place: 'Porto', latitude: 41.15, longitude: -8.61, weather: 'rainy', temperature: 12 });
  const journalId = one.store.selectedJournalId();
  one.store.putNote({ entryId: entry.id, summary: 'A wet walk.', tags: ['walk'], media: [], source: 'aaaa0000', model: 'm', createdAt: '2026-11-24T20:00:00.000Z' });
  one.store.putSummary({ id: `week:${journalId}:2026-11-23`, journalId, period: 'week', start: '2026-11-23', end: '2026-11-29', text: 'Wet week.', entryCount: 1, source: 'bbbb0000', model: 'm', hidden: true, createdAt: '2026-11-30T08:00:00.000Z' });
  await call(one.api, 'PATCH', '/api/settings', { askBudget: 16000, autoSummaries: false });
  const zip = (await call(one.api, 'GET', '/api/export')).data;
  const payload = JSON.parse(strFromU8(unzipSync(zip)['erslog.json']));
  assert.deepEqual([payload.notes.length, payload.summaries.length, payload.settings.askBudget], [1, 1, 16000]);
  const summary = (await call(two.api, 'POST', '/api/import?settings=1', zip, { 'content-type': 'application/zip' })).data.summary;
  assert.deepEqual([summary.notesAdded, summary.summariesAdded], [1, 1]);
  const copy = two.store.entry(entry.id);
  assert.deepEqual([copy.place, copy.latitude, copy.weather, copy.temperature], ['Porto', 41.15, 'rainy', 12]);
  assert.equal(two.store.note(entry.id).summary, 'A wet walk.');
  assert.equal(two.store.summary(`week:${journalId}:2026-11-23`).hidden, true);
  assert.deepEqual([two.store.settings().askBudget, two.store.settings().autoSummaries], [16000, false]);
  const again = (await call(two.api, 'POST', '/api/import', zip, { 'content-type': 'application/zip' })).data.summary;
  assert.deepEqual([again.notesAdded, again.summariesAdded], [0, 0]);
  // A forged summary id is rejected before anything is written.
  const files = unzipSync(zip);
  const forged = JSON.parse(strFromU8(files['erslog.json']));
  forged.summaries[0].start = '2026-11-24';
  files['erslog.json'] = strToU8(JSON.stringify(forged));
  assert.equal((await call(setup().api, 'POST', '/api/import', zipSync(files), { 'content-type': 'application/zip' })).status, 400);
});

test('backup import: pre-rename version 1 files fold titles and tags into the text; forged files are rejected before writing', async () => {
  const { api, store } = setup();
  const manifest = version => strToU8(JSON.stringify({ application: 'TenRollsOfParchment', format: 'parchment', version }));
  const journal = { id: journalIdOf('Old'), originalTitle: 'Old', title: 'Old', createdAt: '2026-01-01T00:00:00.000Z', updatedAt: '2026-01-01T00:00:00.000Z' };
  const v1 = zipSync({ 'manifest.json': manifest(1), 'parchment.json': strToU8(JSON.stringify({ journals: [journal], entries: [{ id: '11111111-1111-4111-8111-111111111111', journalId: journal.id, day: '2026-01-02',
    title: 'New year', body: 'Fresh start.', mood: null, tags: ['hope'], starred: false, archived: false, prompt: null, createdAt: '2026-01-02T00:00:00.000Z', updatedAt: '2026-01-02T00:00:00.000Z' }] })) });
  assert.equal((await call(api, 'POST', '/api/import', v1)).status, 200);
  const old = store.entry('11111111-1111-4111-8111-111111111111');
  assert.equal(old.body, 'New year\n\nFresh start.\n\n#hope');
  assert.deepEqual(old.tags, ['hope']);

  const extra = zipSync({ 'manifest.json': manifest(2), 'parchment.json': strToU8('{}'), '../evil.txt': strToU8('x') });
  assert.equal((await call(api, 'POST', '/api/import', extra)).status, 400);
  const forged = zipSync({ 'manifest.json': manifest(2), 'parchment.json': strToU8(JSON.stringify({ journals: [{ ...journal, id: 'f'.repeat(64) }], entries: [] })) });
  assert.match((await call(api, 'POST', '/api/import', forged)).data.error, /does not match/);
  const mediaId = '22222222-2222-4222-8222-222222222222';
  const fakePhoto = zipSync({ 'manifest.json': manifest(2), [`media/${mediaId}.jpg`]: strToU8('not a jpeg'), 'parchment.json': strToU8(JSON.stringify({ journals: [journal], entries: [{ id: '33333333-3333-4333-8333-333333333333', journalId: journal.id, day: '2026-01-03',
    body: 'Hi', mood: null, starred: false, archived: false, prompt: null, media: [{ id: mediaId, type: 'photo', ext: 'jpg', createdAt: '2026-01-03T00:00:00.000Z' }], createdAt: '2026-01-03T00:00:00.000Z', updatedAt: '2026-01-03T00:00:00.000Z' }] })) });
  assert.equal((await call(api, 'POST', '/api/import', fakePhoto)).status, 400);
  assert.equal(store.entry('33333333-3333-4333-8333-333333333333'), null);
});

test('a schema 1 database migrates: titles and tags fold into the text, the title column goes, a copy is kept', () => {
  const dir = mkdtempSync(join(tmpdir(), 'parchment-v1-')), path = join(dir, 'parchment.sqlite');
  const db = new DatabaseSync(path);
  db.exec(`CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
    CREATE TABLE journals (id TEXT PRIMARY KEY, original_title TEXT NOT NULL, title TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
    CREATE TABLE entries (id TEXT PRIMARY KEY, journal_id TEXT NOT NULL REFERENCES journals(id), day TEXT NOT NULL, title TEXT NOT NULL DEFAULT '', body TEXT NOT NULL DEFAULT '',
      mood INTEGER, tags TEXT NOT NULL DEFAULT '[]', starred INTEGER NOT NULL DEFAULT 0, archived INTEGER NOT NULL DEFAULT 0, prompt TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL);`);
  db.prepare("INSERT INTO meta VALUES ('schemaVersion', '1')").run();
  db.prepare('INSERT INTO journals VALUES (?, ?, ?, ?, ?)').run(journalIdOf('My Journal'), 'My Journal', 'My Journal', '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z');
  db.prepare("INSERT INTO entries VALUES ('44444444-4444-4444-8444-444444444444', ?, '2026-02-01', 'Snow', 'It snowed.', NULL, '[\"winter\"]', 0, 0, NULL, '2026-02-01T00:00:00.000Z', '2026-02-01T00:00:00.000Z')").run(journalIdOf('My Journal'));
  db.close();
  const store = new Store(path);
  const entry = store.entry('44444444-4444-4444-8444-444444444444');
  assert.equal(entry.body, 'Snow\n\nIt snowed.\n\n#winter');
  assert.deepEqual(entry.tags, ['winter']);
  assert.equal(store.meta('schemaVersion'), 3);
  assert.ok(existsSync(`${path}.before-v2.sqlite`));
  assert.ok(!store.db.prepare('PRAGMA table_info(entries)').all().some(column => column.name === 'title'));
});
