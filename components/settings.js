'use client';

import { useEffect, useRef, useState } from 'react';
import { ACCENTS } from '../lib/accents.js';
import { APP_NAME } from './brand.js';
import { DEFAULT_SHARE_PROMPTS, DEFAULT_ASK_PROMPTS, GOAL_OPTIONS } from '../src/defaults.js';
import { VERSION } from '../lib/version.js';

const SECTIONS = [['display', 'Display'], ['writing', 'Writing'], ['connection', 'Local AI connection'], ['model', 'Model'], ['prompts', 'AI prompts'], ['data', 'Local data'], ['about', 'About']];

/** Accordion: one section open at a time; each section saves on its own. */
export function SettingsView({ app }) {
  const [open, setOpen] = useState('display');
  return <div className="page narrow">
    <header className="page-head"><div><h1>Settings</h1><p className="muted">{APP_NAME} keeps everything on this computer.</p></div></header>
    <div className="accordion">
      {SECTIONS.map(([id, label], index) => <section key={id} className={`acc ${open === id ? 'open' : ''}`}>
        <h2><button aria-expanded={open === id} aria-controls={`acc-${id}`} onClick={() => setOpen(open === id ? '' : id)}>
          <span className="acc-num">{String(index).padStart(2, '0')}</span>{label}<span className="acc-chevron" aria-hidden="true">{open === id ? '−' : '+'}</span></button></h2>
        <div id={`acc-${id}`} className="acc-body" hidden={open !== id}>
          {id === 'display' && <Display app={app} />}
          {id === 'writing' && <Writing app={app} />}
          {id === 'connection' && <Connection app={app} />}
          {id === 'model' && <Models app={app} active={open === 'model'} />}
          {id === 'prompts' && <Prompts app={app} />}
          {id === 'data' && <LocalData app={app} />}
          {id === 'about' && <About />}
        </div>
      </section>)}
    </div>
  </div>;
}

function Display({ app }) {
  return <>
    <div className="field"><span className="label">Mode</span>
      <div className="segmented" role="group" aria-label="Colour mode">
        {['dark', 'light'].map(mode => <button key={mode} aria-pressed={app.theme === mode} className={app.theme === mode ? 'on' : ''} onClick={() => app.setTheme(mode)}>{mode === 'dark' ? 'Dark' : 'Light'}</button>)}
      </div></div>
    <div className="field"><span className="label">Accent colour</span>
      <div className="swatches" role="radiogroup" aria-label="Accent colour">
        {ACCENTS.map(accent => <button key={accent.id} role="radio" aria-checked={app.accent === accent.id} className={`swatch swatch-${accent.id} ${app.accent === accent.id ? 'on' : ''}`} onClick={() => app.setAccent(accent.id)}><i aria-hidden="true" />{accent.label}</button>)}
      </div>
      <small>Mode and accent apply instantly and are remembered by this browser.</small></div>
  </>;
}

function Writing({ app }) {
  const save = async dailyGoal => { try { await app.updateSettings({ dailyGoal }); app.notify(`Daily goal: ${dailyGoal} words.`); } catch (error) { app.fail(error); } };
  return <div className="field"><span className="label">Daily word goal</span>
    <div className="segmented" role="radiogroup" aria-label="Daily word goal">
      {GOAL_OPTIONS.map(goal => <button key={goal} role="radio" aria-checked={app.settings.dailyGoal === goal} className={app.settings.dailyGoal === goal ? 'on' : ''} onClick={() => save(goal)}>{goal} words</button>)}
    </div>
    <small>Counts every entry you write on a day. Progress and streaks are on the Stats tab.</small></div>;
}

function Connection({ app }) {
  const [url, setUrl] = useState(app.settings.modelUrl);
  const [token, setToken] = useState('');
  const [status, setStatus] = useState(null);
  const [busy, setBusy] = useState(false);
  const connect = async () => {
    setBusy(true); setStatus(null);
    try {
      const result = await app.connectModel({ modelUrl: url, modelToken: token });
      setToken('');
      setStatus(result.connected ? { ok: true, text: `Connected · ${result.models.length} of ${result.models.length + result.unavailable.length} models ready` } : { ok: false, text: result.message });
    } catch (error) { setStatus({ ok: false, text: error.message }); } finally { setBusy(false); }
  };
  return <>
    <p className="notice info">Used only when you ask: “Ask AI” in the Entries search bar (sends your question and the best-matching entries) and “Draft with AI” when sharing a short entry.</p>
    <div className="field"><label htmlFor="model-url">Base URL</label><input id="model-url" value={url} onChange={event => setUrl(event.target.value)} placeholder="http://127.0.0.1:8000" /></div>
    <div className="field"><label htmlFor="model-token">Token</label><input id="model-token" type="password" value={token} onChange={event => setToken(event.target.value)} placeholder={app.settings.hasModelToken ? '•••••• saved — leave blank to keep' : 'Bearer token'} autoComplete="off" /></div>
    <div className="row"><button className="button primary" onClick={connect} disabled={busy}>{busy ? 'Connecting…' : 'Save & connect'}</button>
      {status && <span className={`status ${status.ok ? 'ok' : 'bad'}`} role="status">{status.text}</span>}</div>
    <small>The token is sent by the local Node server as <code>Authorization: Bearer</code> (plus <code>x-model-token</code>) to <code>GET /api/models</code> and <code>POST /api/complete</code>. It never reaches page JavaScript.</small>
  </>;
}

function Models({ app, active }) {
  const [catalog, setCatalog] = useState(null);
  const [tests, setTests] = useState({});
  const loaded = useRef(false);
  useEffect(() => { if (active && !loaded.current) { loaded.current = true; app.listModels().then(setCatalog).catch(error => setCatalog({ connected: false, models: [], unavailable: [], message: error.message })); } }, [active, app]);
  const choose = async modelId => { try { await app.updateSettings({ modelId }); app.notify(modelId ? `Using ${modelId}.` : 'Following the server default.'); } catch (error) { app.fail(error); } };
  const test = async modelId => {
    setTests(current => ({ ...current, [modelId]: { busy: true } }));
    try { const result = await app.testModel(modelId); setTests(current => ({ ...current, [modelId]: { text: `${(result.ms / 1000).toFixed(1)} s · ${result.reply}` } })); }
    catch (error) { setTests(current => ({ ...current, [modelId]: { error: error.message } })); }
  };
  if (!catalog) return <p className="muted">Loading models…</p>;
  if (!catalog.connected) return <p className="muted">{catalog.message || 'Connect a model server first.'}</p>;
  const chosen = app.settings.modelId;
  return <>
    {chosen && !catalog.models.some(model => model.id === chosen) && <p className="notice error">The saved model “{chosen}” is no longer available on the server.</p>}
    <label className="check"><input type="radio" name="model" checked={!chosen} onChange={() => choose('')} /> Automatic (server default)</label>
    <div className="model-list">{catalog.models.map(model => <div key={model.id} className={`model-card ${chosen === model.id ? 'on' : ''}`}>
      <div className="model-head"><strong>{model.name || model.id}</strong>{model.default && <span className="badge">SERVER DEFAULT</span>}</div>
      <small>{[model.purpose, model.size, model.maxContext && `${Math.round(model.maxContext / 1024)}K context`, model.quant].filter(Boolean).join(' · ')}</small>
      {model.notes && <small>{model.notes}</small>}
      <div className="row"><button className="button small" onClick={() => test(model.id)} disabled={tests[model.id]?.busy}>{tests[model.id]?.busy ? 'Testing…' : 'Test'}</button>
        <button className="button small primary" onClick={() => choose(model.id)} disabled={chosen === model.id}>{chosen === model.id ? 'In use' : 'Use this model'}</button></div>
      {tests[model.id]?.text && <p className="model-reply">{tests[model.id].text}</p>}
      {tests[model.id]?.error && <p className="notice error">{tests[model.id].error}</p>}
    </div>)}</div>
    {catalog.unavailable.length > 0 && <details><summary>Not installed on the server ({catalog.unavailable.length})</summary><ul>{catalog.unavailable.map(model => <li key={model.id}>{model.name || model.id}</li>)}</ul></details>}
  </>;
}

const PROMPT_FIELDS = [
  ['ask', 'Ask AI', 'askSystem', null, 'Used by “Ask AI” in the Entries search bar. The best-matching entries and your question are added after it.'],
  ['instagram', 'Instagram', 'shareInstagramSystem', 'shareInstagramPrompt', 'Used by Share → Draft with AI on a short entry.'],
  ['twitter', 'X (Twitter)', 'shareTwitterSystem', 'shareTwitterPrompt', 'Used by Share → Draft with AI on a short entry.'],
];
const PROMPT_DEFAULTS = { ...DEFAULT_ASK_PROMPTS, ...DEFAULT_SHARE_PROMPTS };

/** The prompts behind every AI interaction, one tab per use. */
function Prompts({ app }) {
  const [tab, setTab] = useState('ask');
  const [values, setValues] = useState(() => Object.fromEntries(Object.keys(PROMPT_DEFAULTS).map(key => [key, app.settings[key]])));
  const [, label, systemKey, promptKey, note] = PROMPT_FIELDS.find(([id]) => id === tab);
  const keys = [systemKey, promptKey].filter(Boolean);
  const save = async () => { try { await app.updateSettings(Object.fromEntries(keys.map(key => [key, values[key]]))); app.notify(`${label} prompts saved.`); } catch (error) { app.fail(error); } };
  const restore = () => setValues(current => ({ ...current, ...Object.fromEntries(keys.map(key => [key, PROMPT_DEFAULTS[key]])) }));
  const dirty = keys.some(key => values[key] !== app.settings[key]);
  return <>
    <p className="muted">AI runs only when you ask: in the search bar (Ask AI) or when drafting a post to share. Nothing is sent from entry views.</p>
    <div className="segmented" role="tablist" aria-label="Prompt">
      {PROMPT_FIELDS.map(([id, name]) => <button key={id} role="tab" aria-selected={tab === id} className={tab === id ? 'on' : ''} onClick={() => setTab(id)}>{name}</button>)}
    </div>
    <small>{note}</small>
    <div className="field"><label htmlFor="prompt-system">{label}: system prompt</label>
      <textarea id="prompt-system" className="prompt-input" value={values[systemKey]} onChange={event => setValues(current => ({ ...current, [systemKey]: event.target.value }))} /></div>
    {promptKey && <div className="field"><label htmlFor="prompt-user">{label}: prompt</label>
      <textarea id="prompt-user" className="prompt-input tall" value={values[promptKey]} onChange={event => setValues(current => ({ ...current, [promptKey]: event.target.value }))} />
      <small>Placeholders: <code>{'{{text}}'}</code> the entry, <code>{'{{mood}}'}</code>, <code>{'{{tags}}'}</code> its #tags, <code>{'{{date}}'}</code>, <code>{'{{media}}'}</code> (e.g. “2 photos”). The entry is added even without <code>{'{{text}}'}</code>.</small></div>}
    <div className="row"><button className="button primary" onClick={save} disabled={!dirty}>Save {label} prompts</button><button className="button" onClick={restore}>Restore defaults</button></div>
  </>;
}

function About() {
  return <>
    <p><strong>{APP_NAME}</strong> · version {VERSION}</p>
    <p className="muted">A private, local journal. Entries, photos and videos stay on this computer; the app only talks to the internet when you connect your own model server.</p>
    <small>Data: <code>data/erslog.sqlite</code> and <code>data/media/</code> (or under <code>$DATA_DIR</code>). Back up with Local data → Export.</small>
  </>;
}

function LocalData({ app }) {
  const [credentials, setCredentials] = useState(false);
  const [withMedia, setWithMedia] = useState(true);
  const [applySettings, setApplySettings] = useState(true);
  const [importCredentials, setImportCredentials] = useState(false);
  const [summary, setSummary] = useState(null);
  const [busy, setBusy] = useState(false);
  const file = useRef(null);
  const upload = async () => {
    const chosen = file.current?.files?.[0];
    if (!chosen) return;
    setBusy(true); setSummary(null);
    try { setSummary(await app.importBackup(chosen, { applySettings, importCredentials })); app.notify('Backup imported.'); }
    catch (error) { app.fail(error); } finally { setBusy(false); file.current.value = ''; }
  };
  return <>
    <div className="field"><span className="label">Export a backup</span>
      <p className="muted">A ZIP with every journal, entry (archived too) and your writing settings. The iPhone/iPad app imports the same file.</p>
      <label className="check"><input type="checkbox" checked={credentials} onChange={event => setCredentials(event.target.checked)} /> Include the model token (stored unencrypted in the ZIP)</label>
      <label className="check"><input type="checkbox" checked={withMedia} onChange={event => setWithMedia(event.target.checked)} /> Include photos and videos</label>
      <a className="button" href={`/api/export?${new URLSearchParams({ ...(credentials ? { credentials: '1' } : {}), ...(withMedia ? {} : { media: '0' }) })}`} download>Export backup ZIP</a></div>
    <div className="field"><span className="label">Import a backup</span>
      <p className="muted">Merges by entry: new entries are added, and where both sides have an entry the more recently edited copy wins. A backup without media keeps the photos and videos already here. Older (version 1) backups work too: their titles and tags are folded into the text.</p>
      <label className="check"><input type="checkbox" checked={applySettings} onChange={event => setApplySettings(event.target.checked)} /> Apply the backup’s writing and model settings</label>
      <label className="check"><input type="checkbox" checked={importCredentials} disabled={!applySettings} onChange={event => setImportCredentials(event.target.checked)} /> Also import a model token if the backup has one</label>
      <div className="row"><input ref={file} type="file" accept=".zip,application/zip" aria-label="Backup ZIP" /><button className="button primary" onClick={upload} disabled={busy}>{busy ? 'Importing…' : 'Import'}</button></div>
      {summary && <p className="notice info">Added {summary.journalsAdded} journal(s), {summary.entriesAdded} entr{summary.entriesAdded === 1 ? 'y' : 'ies'} and {summary.mediaAdded} photo(s)/video(s); updated {summary.entriesUpdated}; kept {summary.entriesKept} local cop{summary.entriesKept === 1 ? 'y' : 'ies'}.{summary.settingsApplied ? ' Settings applied.' : ''}</p>}</div>

  </>;
}
