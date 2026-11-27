// Writes ios/ERsLogTests/Fixtures/web-export.zip: a version 2 ERs Log backup exported by the web app (with a photo
// and a video), imported by the iOS tests.
import { writeFileSync } from 'node:fs';
import { Store } from '../src/store.js';
import { exportZip } from '../src/migration.js';
import { inspectUpload } from '../src/media.js';
import { mp4, jpeg } from '../test/fixtures.js';

const store = new Store(':memory:');
const journalId = store.selectedJournalId();
const first = store.createEntry(journalId, { day: '2026-11-26', body: 'Written in the **browser**. #Web #calm', mood: 4, prompt: 'What surprised you today?' });
store.updateEntry(first.id, { starred: true });
store.addMedia(first.id, inspectUpload(jpeg()), jpeg());
const travel = store.createJournal('Travel');
const clip = store.createEntry(travel.id, { day: '2025-07-02', body: 'Lisbon trams. #travel' });
store.addMedia(clip.id, inspectUpload(mp4(42)), mp4(42));
store.createEntry(travel.id, { day: '2025-07-03', body: 'A long day. '.repeat(40) });
const archived = store.createEntry(travel.id, { day: '2025-07-04', body: 'Archived note' });
store.updateEntry(archived.id, { archived: true });
store.saveSettings({ dailyGoal: 640, modelUrl: 'http://192.168.1.20:8000', modelToken: 'web-secret', shareTwitterPrompt: 'Web prompt: {{text}}' });
writeFileSync(new URL('../ios/ERsLogTests/Fixtures/web-export.zip', import.meta.url), exportZip(store, { includeCredentials: true }));
console.log('ok');
