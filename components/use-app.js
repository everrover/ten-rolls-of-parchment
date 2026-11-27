'use client';

import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { api } from './client-api.js';
import { compareEntries, localDay, journalStats } from '../lib/domain.js';
import { normalizeAccent } from '../lib/accents.js';

const VIEWS = ['write', 'entries', 'search', 'stats', 'archive', 'settings'];
const upsert = (list, entry) => [...list.filter(item => item.id !== entry.id), entry].sort(compareEntries);
const storage = {
  get(key) { try { return localStorage.getItem(key); } catch { return null; } },
  set(key, value) { try { localStorage.setItem(key, value); } catch { /* storage disabled */ } },
};

/** All app state and actions. Components stay presentational. */
export function useApp() {
  const [ready, setReady] = useState(false);
  const [loadError, setLoadError] = useState('');
  const [journals, setJournals] = useState([]);
  const [journalId, setJournalId] = useState('');
  const [entries, setEntries] = useState([]);
  const [settings, setSettings] = useState(null);
  const [summaries, setSummaries] = useState([]); // weekly summaries posted to the feed
  const [chat, setChat] = useState([]); // Ask AI turns: { id, question, answer?, error?, pending?, scope, coverage, entries, modelUsed }
  const [geotag, setGeotagState] = useState(false); // add the current location to new entries (per browser)
  const [view, setView] = useState('entries');
  const [feedOnToday, setFeedOnToday] = useState(false); // the feed is showing today's posts → sun icon
  const [editing, setEditing] = useState(null); // { key, id|null, day, prompt }
  const [toast, setToast] = useState(null);
  const [dayFilter, setDayFilter] = useState(null); // Entries filtered to one day (from Stats)
  const [capturing, setCapturing] = useState(false);
  const openCapture = useCallback(() => setCapturing(true), []);
  const [today, setToday] = useState(() => localDay());
  const [theme, setThemeState] = useState('dark');
  const [accent, setAccentState] = useState('auto');
  const seq = useRef(0);

  const notify = useCallback((message, error = false) => setToast({ message, error, at: Date.now() }), []);
  const fail = useCallback(error => notify(error.message || String(error), true), [notify]);

  // Midnight rollover: "today" follows the local calendar.
  useEffect(() => { const timer = setInterval(() => setToday(localDay()), 30000); return () => clearInterval(timer); }, []);

  // Theme and accent are per device, applied before paint by public/theme-init.js.
  useEffect(() => {
    setThemeState(document.documentElement.dataset.theme === 'light' ? 'light' : 'dark');
    setAccentState(normalizeAccent(document.documentElement.dataset.accent || 'auto'));
    const sync = event => {
      if (event.key === 'erslog-theme') applyTheme(event.newValue === 'light' ? 'light' : 'dark', false);
      if (event.key === 'erslog-accent') applyAccent(normalizeAccent(event.newValue), false);
    };
    addEventListener('storage', sync);
    return () => removeEventListener('storage', sync);
  }, []); // eslint-disable-line react-hooks/exhaustive-deps
  function applyTheme(value, persist = true) {
    document.documentElement.dataset.theme = value;
    document.querySelector('meta[name="theme-color"]')?.setAttribute('content', value === 'dark' ? '#101317' : '#f3f3ed');
    if (persist) storage.set('erslog-theme', value);
    setThemeState(value);
  }
  function applyAccent(value, persist = true) {
    if (value === 'auto') delete document.documentElement.dataset.accent; else document.documentElement.dataset.accent = value;
    if (persist) storage.set('erslog-accent', value);
    setAccentState(value);
  }

  const load = useCallback(async () => {
    try {
      const state = await api.get('/api/state');
      setJournals(state.journals); setJournalId(state.selectedJournalId); setEntries(state.entries); setSettings(state.settings); setSummaries(state.summaries || []);
      setReady(true); setLoadError('');
    } catch (error) { setLoadError(error.message); }
  }, []);
  useEffect(() => { load(); }, [load]);
  useEffect(() => { setGeotagState(storage.get('erslog-geotag') === 'on'); }, []);
  const setGeotag = useCallback(value => { storage.set('erslog-geotag', value ? 'on' : 'off'); setGeotagState(value); }, []);

  // Summaries: ask the server to make what is due (AI notes, daily and weekly summaries) on start, every 15 minutes and
  // when the day changes. It does nothing unless a model is connected and automatic summaries are on.
  const runSummaries = useCallback(async (manual = false) => {
    const result = await api.post('/api/summaries/run', { today: localDay(), manual });
    setSummaries(result.summaries || []);
    return result;
  }, []);
  const autoRun = settings?.autoSummaries && !!settings?.modelUrl;
  useEffect(() => {
    if (!ready || !autoRun) return undefined;
    const tick = () => runSummaries().catch(() => { /* the model server may be off; try again later */ });
    tick();
    const timer = setInterval(tick, 15 * 60 * 1000);
    return () => clearInterval(timer);
  }, [ready, autoRun, today, runSummaries]);
  const journal = journals.find(item => item.id === journalId) || null;
  const live = useMemo(() => entries.filter(entry => !entry.archived), [entries]);
  const stats = useMemo(() => journalStats(entries, today, settings?.dailyGoal ?? 0), [entries, today, settings?.dailyGoal]);

  // ---- Navigation (mirrored in the URL hash: #entries, #search, #stats, #archive, #settings, #entry/<id>) ----
  const openEntry = useCallback(id => { setEditing({ key: `entry:${id}`, id, day: null }); setView('write'); }, []);
  const newEntry = useCallback((day = today, prompt = null) => { setEditing({ key: `new:${day}:${++seq.current}`, id: null, day, prompt }); setView('write'); }, [today]);
  // Older links: #today opens the feed (writing today's entry is the normal new-entry flow).
  const go = useCallback(next => setView(next === 'today' ? 'entries' : next), []);

  const entriesRef = useRef(entries);
  entriesRef.current = entries;
  const followHash = useCallback(() => {
    const [name, id] = location.hash.slice(1).split('/');
    if (name === 'entry' && id && entriesRef.current.some(entry => entry.id === id)) openEntry(id);
    else if ((VIEWS.includes(name) && name !== 'write') || name === 'today') go(name);
    else go('entries');
  }, [openEntry, go]);
  useEffect(() => { if (ready) followHash(); }, [ready]); // eslint-disable-line react-hooks/exhaustive-deps
  // Typed or pasted deep links (#entry/<id>, #entries, …) while the app is open.
  useEffect(() => {
    const onHash = () => { if (location.hash !== lastHash.current) followHash(); };
    addEventListener('hashchange', onHash);
    return () => removeEventListener('hashchange', onHash);
  }, [followHash]);
  const lastHash = useRef('');
  useEffect(() => {
    if (!ready) return;
    const hash = view === 'write' && editing?.id ? `#entry/${editing.id}` : `#${view === 'write' ? 'entries' : view}`;
    lastHash.current = hash;
    if (location.hash !== hash) history.replaceState(null, '', hash);
  }, [ready, view, editing?.id]);

  // ---- Journals ----
  const selectJournal = useCallback(async id => {
    try {
      const result = await api.post(`/api/journals/${id}/select`);
      setJournalId(id); setEntries(result.entries); setSummaries(result.summaries || []); setChat([]);
      setEditing(null);
      setView(current => current === 'write' ? 'entries' : current);
    } catch (error) { fail(error); }
  }, [fail, today]);
  const createJournal = useCallback(async title => {
    const { journal: made } = await api.post('/api/journals', { title });
    setJournals(list => [...list, made]);
    setJournalId(made.id); setEntries([]); setSummaries([]); setChat([]);
    setEditing(null); setView('entries');
    notify(`Created “${made.title}”.`);
  }, [notify, today]);
  const renameJournal = useCallback(async (id, title) => {
    const { journal: renamed } = await api.patch(`/api/journals/${id}`, { title });
    setJournals(list => list.map(item => item.id === id ? renamed : item));
    notify('Journal renamed.');
  }, [notify]);

  // ---- Entries ----
  const createEntry = useCallback(async (fields, key) => {
    const { entry } = await api.post('/api/entries', { journalId, ...fields });
    setEntries(list => upsert(list, entry));
    // Only the draft that asked for it adopts the new id (the user may have moved on while it saved).
    setEditing(current => current?.key === key ? { ...current, id: entry.id } : current);
    return entry;
  }, [journalId]);
  const saveEntry = useCallback(async (id, patch) => {
    const { entry } = await api.patch(`/api/entries/${id}`, patch);
    setEntries(list => list.some(item => item.id === id) || entry.journalId === journalId ? upsert(list, entry) : list);
    return entry;
  }, [journalId]);
  const toggleStar = useCallback(entry => saveEntry(entry.id, { starred: !entry.starred }).catch(fail), [saveEntry, fail]);
  const archiveEntry = useCallback(async entry => {
    try { await saveEntry(entry.id, { archived: true }); notify('Entry archived. Restore it from Archive.'); setView(current => (current === 'write' || current === 'today') ? 'entries' : current); }
    catch (error) { fail(error); }
  }, [saveEntry, notify, fail]);
  const restoreEntry = useCallback(async entry => {
    const { entry: restored } = await api.patch(`/api/entries/${entry.id}`, { archived: false });
    if (restored.journalId === journalId) setEntries(list => upsert(list, restored));
    notify('Entry restored.');
    return restored;
  }, [journalId, notify]);
  const deleteEntry = useCallback(async entry => {
    await api.del(`/api/entries/${entry.id}`);
    setEntries(list => list.filter(item => item.id !== entry.id));
    notify('Entry deleted permanently.');
  }, [notify]);
  const loadArchive = useCallback(() => api.get('/api/archive'), []);
  const uploadMedia = useCallback(async (entryId, file) => {
    const { entry } = await api.upload(`/api/entries/${entryId}/media`, file);
    setEntries(list => upsert(list, entry));
    return entry;
  }, []);
  const removeMedia = useCallback(async id => {
    const { entry } = await api.del(`/api/media/${id}`);
    setEntries(list => upsert(list, entry));
    return entry;
  }, []);
  /** A media-first post: today's entry is created with the captured photos or video, then opened for the caption. */
  const createMediaPost = useCallback(async blobs => {
    const { entry } = await api.post('/api/entries', { journalId, day: today, body: '' });
    let latest = entry;
    for (const blob of blobs) latest = (await api.upload(`/api/entries/${entry.id}/media`, blob)).entry;
    setEntries(list => upsert(list, latest));
    setEditing({ key: `entry:${entry.id}`, id: entry.id, day: entry.day }); setView('write');
    notify('Post created. Add a caption.');
    return latest;
  }, [journalId, today, notify]);
  const showDay = useCallback(day => { setDayFilter(day); setView('entries'); }, []);
  const draftShare = useCallback((entryId, platform) => api.post('/api/share/draft', { entryId, platform }), []);

  // ---- Settings ----
  const updateSettings = useCallback(async values => {
    const result = await api.patch('/api/settings', values);
    setSettings(result.settings);
    return result.settings;
  }, []);
  const connectModel = useCallback(async values => {
    const result = await api.post('/api/model/connect', values);
    setSettings(result.settings);
    return result;
  }, []);
  const listModels = useCallback(() => api.get('/api/models'), []);
  const testModel = useCallback(modelId => api.post('/api/models/test', { modelId }), []);
  // ---- Ask AI chat (Search tab). Earlier turns go along so follow-up questions make sense; the server trims them to fit. ----
  const chatRef = useRef(chat);
  chatRef.current = chat;
  const ask = useCallback(async question => {
    const id = ++seq.current;
    const history = chatRef.current.filter(turn => turn.answer).slice(-6).map(turn => ({ question: turn.question, answer: turn.answer }));
    setChat(list => [...list, { id, question, pending: true }]);
    try {
      const result = await api.post('/api/ask', { question, history, today: localDay() });
      setChat(list => list.map(turn => turn.id === id ? { id, question, ...result } : turn));
    } catch (error) { setChat(list => list.map(turn => turn.id === id ? { id, question, error: error.message } : turn)); }
  }, []);
  const newChat = useCallback(() => setChat([]), []);
  const loadNotes = useCallback(id => api.get(`/api/entries/${id}/notes`), []);
  const makeNotes = useCallback(id => api.post(`/api/entries/${id}/notes`), []);
  const hideSummary = useCallback(async id => {
    try { setSummaries((await api.post('/api/summaries/hide', { id })).summaries); notify('Weekly summary removed from the feed. Ask AI still uses it.'); } catch (error) { fail(error); }
  }, [notify, fail]);
  const importBackup = useCallback(async (file, { applySettings, importCredentials }) => {
    const query = new URLSearchParams({ ...(applySettings ? { settings: '1' } : {}), ...(applySettings && importCredentials ? { credentials: '1' } : {}) });
    const result = await api.upload(`/api/import?${query}`, file);
    await load();
    return result.summary;
  }, [load]);

  return {
    ready, loadError, reload: load, journals, journal, journalId, entries, live, settings, stats, today, view, editing, toast,
    feedOnToday, setFeedOnToday,
    setToast, notify, fail, go, openEntry, newEntry, selectJournal, createJournal, renameJournal,
    dayFilter, setDayFilter, showDay, createMediaPost, capturing, setCapturing, openCapture,
    createEntry, saveEntry, toggleStar, archiveEntry, restoreEntry, deleteEntry, loadArchive, uploadMedia, removeMedia, draftShare,
    updateSettings, connectModel, listModels, testModel, ask, chat, newChat, importBackup,
    summaries, runSummaries, hideSummary, loadNotes, makeNotes, geotag, setGeotag,
    theme, setTheme: applyTheme, accent, setAccent: applyAccent,
  };
}
