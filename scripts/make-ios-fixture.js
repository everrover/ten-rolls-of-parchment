// Writes ios/ERsLogTests/Fixtures/web-export.zip: a version 3 ERs Log backup exported by the web app (with a photo and
// a video, place and weather, an AI note and a weekly summary), imported by the iOS tests.
import { writeFileSync } from 'node:fs';
import { Store, summaryId } from '../src/store.js';
import { exportZip } from '../src/migration.js';
import { inspectUpload } from '../src/media.js';
import { mp4, jpeg } from '../test/fixtures.js';

const store = new Store(':memory:');
const journalId = store.selectedJournalId();
const first = store.createEntry(journalId, { day: '2026-11-26', body: 'Written in the **browser**. #Web #calm', mood: 4, prompt: 'What surprised you today?',
  place: 'Lisbon', latitude: 38.72226, longitude: -9.13934, weather: 'rainy', temperature: 14 });
store.updateEntry(first.id, { starred: true });
store.addMedia(first.id, inspectUpload(jpeg()), jpeg());
const travel = store.createJournal('Travel');
const clip = store.createEntry(travel.id, { day: '2025-07-02', body: 'Lisbon trams. #travel' });
store.addMedia(clip.id, inspectUpload(mp4(42)), mp4(42));
store.createEntry(travel.id, { day: '2025-07-03', body: 'A long day. '.repeat(40) });
const archived = store.createEntry(travel.id, { day: '2025-07-04', body: 'Archived note' });
store.updateEntry(archived.id, { archived: true });
const photo = store.entry(first.id).media[0];
store.putNote({ entryId: first.id, summary: 'You wrote in the browser on a calm, rainy day.', tags: ['web', 'calm'], media: [{ id: photo.id, text: 'A grey window.', described: true }],
  source: 'abcd1234', model: 'web-model', createdAt: '2026-11-26T20:00:00.000Z' });
store.putSummary({ id: summaryId('week', journalId, '2026-11-23'), journalId, period: 'week', start: '2026-11-23', end: '2026-11-29', text: 'A calm week.\n\nHighlights:\n1. Thu: the browser.',
  entryCount: 1, source: 'beef0001', model: 'web-model', hidden: false, createdAt: '2026-11-30T08:00:00.000Z' });
store.saveSettings({ autoSummaries: false, askBudget: 4000, weekSystem: 'Web weekly prompt', dailyGoal: 640, modelUrl: 'http://192.168.1.20:8000', modelToken: 'web-secret', shareTwitterPrompt: 'Web prompt: {{text}}' });
writeFileSync(new URL('../ios/ERsLogTests/Fixtures/web-export.zip', import.meta.url), exportZip(store, { includeCredentials: true }));
console.log('ok');
