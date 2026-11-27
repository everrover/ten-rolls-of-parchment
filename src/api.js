// The whole HTTP API as one Web Request -> Response function, so tests can call it without starting a server.
import { Store, validEntryId, SUMMARY_ID } from './store.js';
import { validateSettings, publicSettings } from './defaults.js';
import { listModelCatalog, testModel, modelBaseUrl, complete, resolveModel } from './models.js';
import { inspectUpload, VIDEO_LIMIT } from './media.js';
import { sharePrompt, cleanDraft, overLimit } from './share.js';
import { createReadStream, statSync } from 'node:fs';
import { Readable } from 'node:stream';
import { parseAskFilters, followUpFilters, askContext, askPrompt, askBudget, scopeLabel, cleanHistory, QUESTION_LIMIT } from './ask.js';
import { runSummaries, makeNote, feedSummaries } from './summarizer.js';
import { noteSource } from './summaries.js';
import { localDay, validDay } from '../lib/domain.js';
import { exportZip, readBackupZip, importBackup, ZIP_LIMIT } from './migration.js';

const LOCAL_HOST = /^(localhost|127\.0\.0\.1|\[::1\])(?::\d+)?$/;
const httpError = (status, message) => Object.assign(new Error(message), { status });
const json = (data, status = 200) => new Response(JSON.stringify(data), { status, headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' } });

async function body(request) {
  const raw = await request.text();
  if (raw.length > 600000) throw httpError(413, 'Request is too large.');
  try {
    const data = JSON.parse(raw || '{}');
    if (!data || typeof data !== 'object' || Array.isArray(data)) throw new Error();
    return data;
  } catch { throw httpError(400, 'Send a JSON object.'); }
}

/** Rejects non-local hosts and cross-site writes (CSRF): writes must come from this app's own origin. */
function guard(request, url) {
  const host = request.headers.get('host') || url.host;
  if (!LOCAL_HOST.test(host)) throw httpError(403, 'This app accepts localhost connections only.');
  if (['GET', 'HEAD'].includes(request.method)) return;
  const origin = request.headers.get('origin');
  if (origin && origin !== `${url.protocol}//${host}`) throw httpError(403, 'Cross-site requests are not allowed.');
  const site = request.headers.get('sec-fetch-site');
  if (site && !['same-origin', 'none'].includes(site)) throw httpError(403, 'Cross-site requests are not allowed.');
}

export function createApi({ store = new Store(), fetcher = fetch } = {}) {
  const routes = [
    ['GET', /^\/health$/, () => json({ status: 'ok' })],

    ['GET', /^\/api\/state$/, () => {
      const selectedJournalId = store.selectedJournalId();
      return json({ journals: store.journals(), selectedJournalId, entries: store.entries(selectedJournalId), summaries: feedSummaries(store, selectedJournalId), settings: publicSettings(store.settings()) });
    }],

    // Journals
    ['POST', /^\/api\/journals$/, async request => {
      const journal = store.createJournal((await body(request)).title);
      store.selectJournal(journal.id);
      return json({ journal }, 201);
    }],
    ['PATCH', /^\/api\/journals\/([0-9a-f]{64})$/, async (request, [id]) => json({ journal: store.renameJournal(id, (await body(request)).title) })],
    ['POST', /^\/api\/journals\/([0-9a-f]{64})\/select$/, (request, [id]) => {
      store.selectJournal(id);
      return json({ selectedJournalId: id, entries: store.entries(id), summaries: feedSummaries(store, id) });
    }],

    // Entries
    ['POST', /^\/api\/entries$/, async request => {
      const data = await body(request);
      return json({ entry: store.createEntry(data.journalId, data) }, 201);
    }],
    ['PATCH', /^\/api\/entries\/([0-9a-f-]{36})$/, async (request, [id]) => {
      if (!validEntryId(id)) throw httpError(404, 'Entry not found.');
      return json({ entry: store.updateEntry(id, await body(request)) });
    }],
    ['DELETE', /^\/api\/entries\/([0-9a-f-]{36})$/, (request, [id]) => {
      if (!validEntryId(id)) throw httpError(404, 'Entry not found.');
      store.deleteEntry(id);
      return new Response(null, { status: 204 });
    }],
    // Media (short entries only)
    ['POST', /^\/api\/entries\/([0-9a-f-]{36})\/media$/, async (request, [id]) => {
      if (!validEntryId(id)) throw httpError(404, 'Entry not found.');
      if (Number(request.headers.get('content-length') || 0) > VIDEO_LIMIT) throw httpError(413, 'The video can be at most 300 MB.');
      const bytes = new Uint8Array(await request.arrayBuffer());
      return json({ entry: store.addMedia(id, inspectUpload(bytes), bytes) }, 201);
    }],
    ['DELETE', /^\/api\/media\/([0-9a-f-]{36})$/, (request, [id]) => {
      if (!validEntryId(id)) throw httpError(404, 'Photo or video not found.');
      return json({ entry: store.removeMedia(id) });
    }],
    ['GET', /^\/api\/media\/([0-9a-f-]{36})$/, (request, [id], url) => {
      const item = validEntryId(id) && store.mediaItem(id);
      if (!item) throw httpError(404, 'Photo or video not found.');
      const path = store.mediaPath(item), size = statSync(path).size;
      const headers = { 'Content-Type': item.mime, 'Accept-Ranges': 'bytes', 'Cache-Control': 'private, max-age=31536000, immutable', 'X-Content-Type-Options': 'nosniff' };
      if (url.searchParams.get('download') === '1') headers['Content-Disposition'] = `attachment; filename="erslog-${item.id.slice(0, 8)}.${item.ext}"`;
      // Byte ranges: Safari needs them to play video.
      const range = /^bytes=(\d*)-(\d*)$/.exec(request.headers.get('range') || '');
      if (range && (range[1] || range[2])) {
        let start = range[1] ? Number(range[1]) : size - Number(range[2]), end = range[1] && range[2] ? Number(range[2]) : size - 1;
        start = Math.max(0, start); end = Math.min(end, size - 1);
        if (start > end) return new Response(null, { status: 416, headers: { 'Content-Range': `bytes */${size}` } });
        return new Response(Readable.toWeb(createReadStream(path, { start, end })), { status: 206, headers: { ...headers, 'Content-Range': `bytes ${start}-${end}/${size}`, 'Content-Length': String(end - start + 1) } });
      }
      return new Response(Readable.toWeb(createReadStream(path)), { headers: { ...headers, 'Content-Length': String(size) } });
    }],

    // Sharing: an AI draft of a post for a short entry. Only that entry's text, mood, tags and media count are sent.
    ['POST', /^\/api\/share\/draft$/, async request => {
      const { entryId, platform } = await body(request);
      const entry = validEntryId(entryId) && store.entry(entryId);
      if (!entry) throw httpError(404, 'Entry not found.');
      if (entry.kind !== 'short') throw httpError(409, 'Long entries are private and can’t be shared.');
      if (!entry.body.trim()) throw httpError(400, 'Write something first.');
      const settings = store.settings();
      if (!settings.modelUrl) throw httpError(400, 'Connect your local model in Settings › Local AI connection to draft posts.');
      const { system, prompt } = sharePrompt(entry, platform, settings);
      try {
        const { reply, modelUsed } = await complete(settings, { system, prompt }, fetcher);
        const text = cleanDraft(reply);
        return json({ text, modelUsed, overLimit: overLimit(platform, text) });
      } catch (error) { throw httpError(error.status || 502, error.message); }
    }],

    ['GET', /^\/api\/archive$/, () => json({ entries: store.archived(), journals: store.journals() })],

    // Settings and the local AI connection
    ['PATCH', /^\/api\/settings$/, async request => {
      const values = validateSettings(await body(request));
      if (values.modelToken === '') delete values.modelToken; // a blank masked field keeps the saved token
      return json({ settings: publicSettings(store.saveSettings(values)) });
    }],
    ['POST', /^\/api\/model\/connect$/, async request => {
      const data = await body(request);
      const values = validateSettings({ modelUrl: data.modelUrl ?? '', ...(data.modelToken ? { modelToken: data.modelToken } : {}) });
      if (values.modelUrl) modelBaseUrl(values.modelUrl);
      const settings = store.saveSettings(values);
      if (!settings.modelUrl) return json({ settings: publicSettings(settings), connected: false, message: 'Model connection cleared.' });
      try {
        const catalog = await listModelCatalog(settings, fetcher);
        return json({ settings: publicSettings(settings), connected: true, ...catalog });
      } catch (error) { return json({ settings: publicSettings(settings), connected: false, message: error.message }); }
    }],
    ['GET', /^\/api\/models$/, async () => {
      const settings = store.settings();
      if (!settings.modelUrl) return json({ connected: false, models: [], unavailable: [], message: 'No model server is configured.' });
      try { return json({ connected: true, ...(await listModelCatalog(settings, fetcher)) }); }
      catch (error) { return json({ connected: false, models: [], unavailable: [], message: error.message }); }
    }],
    ['POST', /^\/api\/models\/test$/, async request => {
      try { return json(await testModel(store.settings(), (await body(request)).modelId, fetcher)); }
      catch (error) { throw httpError(error.status || 502, error.message); }
    }],

    // Ask AI (Search tab chat): a question about this journal, answered by your model from a context that fits its window.
    ['POST', /^\/api\/ask$/, async request => {
      const data = await body(request);
      if (typeof data.question !== 'string' || !data.question.trim() || data.question.length > QUESTION_LIMIT) throw httpError(400, 'Ask a question of at most 1,000 characters.');
      const history = cleanHistory(data.history);
      const today = validDay(data.today) ? data.today : localDay();
      const settings = store.settings();
      if (!settings.modelUrl) throw httpError(400, 'Connect your local model in Settings › Local AI connection to ask questions.');
      const journalId = store.selectedJournalId();
      try {
        const model = await resolveModel(settings, fetcher);
        const budget = askBudget(settings.askBudget, model.maxContext);
        const { question, filters: own } = parseAskFilters(data.question, today);
        // Earlier questions narrow the scope first, so a follow-up inherits what the conversation was about.
        const filters = history.reduce((scope, turn) => followUpFilters(parseAskFilters(turn.question, today).filters, scope), null);
        const effective = followUpFilters(own, filters);
        const context = askContext({ entries: store.entries(journalId), notes: store.notes(journalId), summaries: store.summaries(journalId), filters: effective, today, budget });
        const scope = scopeLabel(effective);
        const { reply, modelUsed } = await complete(settings, { system: settings.askSystem, prompt: askPrompt(context, { question: question || data.question, scope, history, budget }), model }, fetcher);
        return json({ answer: reply, modelUsed, scope, coverage: context.coverage, entries: context.sources.map(entry => ({ id: entry.id, day: entry.day })) });
      } catch (error) { throw httpError(error.status || 502, error.message); }
    }],

    // AI notes for one entry (summary, tags, one description per photo/video), and making them on request.
    ['GET', /^\/api\/entries\/([0-9a-f-]{36})\/notes$/, (request, [id]) => {
      const entry = validEntryId(id) && store.entry(id);
      if (!entry) throw httpError(404, 'Entry not found.');
      const note = store.note(id);
      return json({ note: note && { ...note, stale: note.source !== noteSource(entry) } });
    }],
    ['POST', /^\/api\/entries\/([0-9a-f-]{36})\/notes$/, async (request, [id]) => {
      const entry = validEntryId(id) && store.entry(id);
      if (!entry) throw httpError(404, 'Entry not found.');
      if (!entry.body.trim() && !entry.media.length) throw httpError(400, 'Write something first.');
      const settings = store.settings();
      if (!settings.modelUrl) throw httpError(400, 'Connect your local model in Settings › Local AI connection to make AI notes.');
      try { return json({ note: { ...(await makeNote(store, settings, await resolveModel(settings, fetcher), entry, fetcher)), stale: false } }); }
      catch (error) { throw httpError(error.status || 502, error.message); }
    }],

    // Summaries: the app calls this now and then; it makes what is due (notes, daily, weekly) while automatic summaries are on.
    ['POST', /^\/api\/summaries\/run$/, async request => {
      const data = await body(request);
      try {
        const result = await runSummaries(store, fetcher, { today: validDay(data.today) ? data.today : localDay(), manual: data.manual === true, limit: data.manual === true ? 20 : 6 });
        return json({ ...result, summaries: feedSummaries(store, store.selectedJournalId()) });
      } catch (error) { throw httpError(error.status || 502, error.message); }
    }],
    ['POST', /^\/api\/summaries\/hide$/, async request => {
      const { id } = await body(request);
      if (typeof id !== 'string' || !SUMMARY_ID.test(id)) throw httpError(404, 'Summary not found.');
      store.hideSummary(id);
      return json({ summaries: feedSummaries(store, store.selectedJournalId()) });
    }],

    // Backups
    ['GET', /^\/api\/export$/, (request, _, url) => {
      const zip = exportZip(store, { includeCredentials: url.searchParams.get('credentials') === '1', includeMedia: url.searchParams.get('media') !== '0' });
      const name = `erslog-${new Date().toISOString().slice(0, 10)}.zip`;
      return new Response(zip, { headers: { 'Content-Type': 'application/zip', 'Content-Disposition': `attachment; filename="${name}"`, 'Cache-Control': 'no-store' } });
    }],
    ['POST', /^\/api\/import$/, async (request, _, url) => {
      const length = Number(request.headers.get('content-length') || 0);
      if (length > ZIP_LIMIT) throw httpError(413, 'Backup ZIP is too large (limit 1 GB).');
      const bytes = new Uint8Array(await request.arrayBuffer());
      const backup = readBackupZip(bytes);
      const summary = importBackup(store, backup, { applySettings: url.searchParams.get('settings') === '1', importCredentials: url.searchParams.get('credentials') === '1' });
      return json({ summary });
    }],
  ];

  return async function handle(request) {
    const url = new URL(request.url);
    try {
      guard(request, url);
      for (const [method, pattern, handler] of routes) {
        const match = url.pathname.match(pattern);
        if (match && (request.method === method || (method === 'GET' && request.method === 'HEAD'))) return await handler(request, match.slice(1), url);
      }
      throw httpError(404, 'Not found.');
    } catch (error) {
      const status = Number.isInteger(error.status) ? error.status : 500;
      if (status === 500) console.error(error);
      return json({ error: status === 500 ? 'Something went wrong on the local server.' : error.message }, status);
    }
  };
}
