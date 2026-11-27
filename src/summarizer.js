// Runs due summary work against your model server: AI notes for recent entries (each photo, and a video when it fits,
// is described on its own first), then summaries of finished days, then of finished weeks (posted to the feed).
// Only one run at a time; each run does at most `limit` model jobs so the server is never flooded.
import { resolveModel, complete } from './models.js';
import { pendingWork, noteSource, periodSource, notePrompt, mediaPrompt, parseNoteReply, periodPrompt, cleanSummary } from './summaries.js';
import { summaryId } from './store.js';
import { localDay, weekStart } from '../lib/domain.js';

export const PHOTO_LIMIT = 4 * 1024 * 1024;
/** A video is sent only when its base64 (≈4 characters a token) fits in half the model's context. */
export const videoFits = (bytes, maxContext) => Number.isFinite(maxContext) && maxContext > 0 && Math.ceil(bytes / 3) <= maxContext / 2;

/** Describes the media one by one, then writes the note (summary + tags) for one entry. */
export async function makeNote(store, settings, model, entry, fetcher = fetch) {
  const media = [];
  for (const [index, item] of entry.media.entries()) {
    const fits = model.vision && (item.type === 'photo' ? item.bytes <= PHOTO_LIMIT : videoFits(item.bytes, model.maxContext));
    if (!fits) {
      const why = !model.vision ? 'the model does not accept photos or video' : item.type === 'video' ? 'too large for the model’s context' : 'the photo is too large';
      media.push({ id: item.id, text: `Not described: ${why}.`, described: false });
      continue;
    }
    const { reply } = await complete(settings, { system: settings.mediaSystem, prompt: mediaPrompt(entry, item, index), media: [{ type: item.mime, data: store.readMedia(item).toString('base64') }], model }, fetcher);
    media.push({ id: item.id, text: [...cleanSummary(reply)].slice(0, 600).join(''), described: true });
  }
  const { reply } = await complete(settings, { system: settings.noteSystem, prompt: notePrompt(entry, media.filter(item => item.described)), model }, fetcher);
  const parsed = parseNoteReply(reply);
  return store.putNote({ entryId: entry.id, summary: parsed.summary || cleanSummary(reply).slice(0, 600), tags: parsed.tags, media, source: noteSource(entry), model: model.id, createdAt: new Date().toISOString() });
}

async function makeSummary(store, settings, model, journalId, job, entries, notes, summaries, fetcher) {
  const items = entries.filter(entry => job.kind === 'day' ? entry.day === job.start : weekStart(entry.day) === job.start);
  const days = job.kind === 'week' ? [...summaries.values()].filter(summary => summary.period === 'day' && summary.start >= job.start && summary.start <= job.end) : [];
  const { reply } = await complete(settings, { system: job.kind === 'day' ? settings.daySystem : settings.weekSystem, prompt: periodPrompt(job.kind, job.start, job.end, items, notes, days), model }, fetcher);
  const id = summaryId(job.kind, journalId, job.start);
  return store.putSummary({ id, journalId, period: job.kind, start: job.start, end: job.end, text: cleanSummary(reply), entryCount: items.length,
    source: periodSource(items), model: model.id, hidden: store.summary(id)?.hidden ?? false, createdAt: new Date().toISOString() });
}

let running = null;
/** `manual` runs even when automatic summaries are off (Settings › Summaries › Summarize now). */
export function runSummaries(store, fetcher = fetch, options = {}) {
  running ||= work(store, fetcher, options).finally(() => { running = null; });
  return running;
}

async function work(store, fetcher, { today = localDay(), limit = 6, manual = false }) {
  const settings = store.settings();
  if (!settings.modelUrl) return { done: 0, pending: 0, reason: 'Connect a model in Settings to make summaries.' };
  if (!settings.autoSummaries && !manual) return { done: 0, pending: 0, reason: 'Automatic summaries are off.' };
  const model = await resolveModel(settings, fetcher);
  let done = 0, pending = 0;
  for (const journal of store.journals()) {
    const entries = store.entries(journal.id).filter(entry => !entry.archived);
    const notes = store.notes(journal.id);
    const summaries = new Map(store.summaries(journal.id).map(summary => [`${summary.period}:${summary.start}`, summary]));
    for (const job of pendingWork(entries, notes, summaries, today)) {
      if (job.kind === 'drop') { store.deleteSummary(job.id); summaries.delete(job.key); continue; }
      if (done >= limit) { pending += 1; continue; }
      if (job.kind === 'note') notes.set(job.entryId, await makeNote(store, settings, model, store.entry(job.entryId), fetcher));
      else { const made = await makeSummary(store, settings, model, journal.id, job, entries, notes, summaries, fetcher); summaries.set(`${made.period}:${made.start}`, made); }
      done += 1;
    }
  }
  return { done, pending };
}

/** Weekly summaries shown in a journal's feed (newest first). */
export const feedSummaries = (store, journalId) => store.summaries(journalId).filter(summary => summary.period === 'week' && !summary.hidden);
