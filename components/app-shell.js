'use client';

import { useState } from 'react';
import { useApp } from './use-app.js';
import { APP_NAME, BrandIcon, Splash } from './brand.js';
import { Icon, Modal, Toast } from './ui.js';
import { Editor } from './editor.js';
import { EntriesView } from './entries.js';
import { SearchView } from './search.js';
import { ArchiveView } from './archive.js';
import { SettingsView } from './settings.js';
import { StatsView } from './stats.js';
import { CaptureDialog } from './capture.js';

const NAV = [['entries', 'Entries', 'entries'], ['search', 'Search', 'search'], ['stats', 'Stats', 'chart'], ['archive', 'Archive', 'archive'], ['settings', 'Settings', 'settings']];
/** The first tab is the feed. While the feed is showing today's posts it reads "Today" with a sun; otherwise "Entries". */
const navItem = (app, [id, label, icon]) => id === 'entries' && app.view === 'entries' && app.feedOnToday ? [id, 'Today', 'today'] : [id, label, icon];

export default function AppShell() {
  const app = useApp();
  const [dialog, setDialog] = useState(null); // 'new' | 'rename'
  if (!app.ready) return <><Splash /><main className="boot">{app.loadError ? <div className="notice error" role="alert"><p>{app.loadError}</p><button className="button" onClick={app.reload}>Try again</button></div> : <p className="muted">Opening your journal…</p>}</main></>;

  const current = app.view === 'write' ? 'entries' : app.view;
  const picker = <div className="journal-picker">
    <label htmlFor="journal" className="eyebrow">Journal</label>
    <div className="row">
      <select id="journal" value={app.journalId} onChange={event => app.selectJournal(event.target.value)}>{app.journals.map(journal => <option key={journal.id} value={journal.id}>{journal.title}</option>)}</select>
      <button className="icon-button" onClick={() => setDialog('new')} aria-label="New journal" title="New journal"><Icon name="plus" /></button>
      <button className="icon-button" onClick={() => setDialog('rename')} aria-label="Rename journal" title="Rename journal"><Icon name="pen" /></button>
    </div>
  </div>;

  return <>
    <Splash />
    <a className="skip-link" href="#main">Skip to content</a>
    <aside className="sidebar">
      <a className="brand" href="#entries" onClick={event => { event.preventDefault(); app.go('entries'); }}><span className="brand-symbol"><BrandIcon /></span><span className="brand-name">{APP_NAME}</span></a>
      {picker}
      <button className="button primary capture-button" onClick={app.openCapture}><Icon name="camera" /> New photo post</button>
      <nav aria-label="Main">{NAV.map(item => navItem(app, item)).map(([id, label, icon]) => <button key={id} className={`nav-item ${current === id ? 'active' : ''}`} aria-current={current === id ? 'page' : undefined} onClick={() => app.go(id)}><Icon name={icon} />{label}</button>)}</nav>
      <p className="sidebar-foot">Private · stored on this computer</p>
    </aside>
    <header className="topbar">
      <span className="brand small"><span className="brand-symbol"><BrandIcon /></span></span>
      {picker}
      <button className="icon-button camera-top" onClick={app.openCapture} aria-label="New photo post" title="New photo post"><Icon name="camera" /></button>
    </header>
    <main id="main" className="main" tabIndex={-1}>
      {app.view === 'write' && app.editing && <Editor key={`${app.journalId}:${app.editing.key}`} app={app} editingKey={app.editing.key} entryId={app.editing.id} initialDay={app.editing.day || app.today} initialPrompt={app.editing.prompt} />}
      {app.view === 'entries' && <EntriesView app={app} />}
      {app.view === 'search' && <SearchView app={app} />}
      {app.view === 'stats' && <StatsView app={app} />}
      {app.view === 'archive' && <ArchiveView app={app} />}
      {app.view === 'settings' && app.settings && <SettingsView app={app} />}
    </main>
    <nav className="bottombar" aria-label="Main">{NAV.map(item => navItem(app, item)).map(([id, label, icon]) => <button key={id} className={current === id ? 'active' : ''} aria-current={current === id ? 'page' : undefined} onClick={() => app.go(id)}><Icon name={icon} /><span>{label}</span></button>)}</nav>
    <Toast toast={app.toast} onClose={() => app.setToast(null)} />
    {dialog && <JournalDialog app={app} mode={dialog} onClose={() => setDialog(null)} />}
    {app.capturing && <CaptureDialog app={app} onClose={() => app.setCapturing(false)} />}
  </>;
}

function JournalDialog({ app, mode, onClose }) {
  const [title, setTitle] = useState(mode === 'rename' ? app.journal?.title || '' : '');
  const [error, setError] = useState('');
  const submit = async event => {
    event.preventDefault();
    try { if (mode === 'new') await app.createJournal(title); else await app.renameJournal(app.journalId, title); onClose(); }
    catch (failure) { setError(failure.message); }
  };
  return <Modal title={mode === 'new' ? 'New journal' : 'Rename journal'} onClose={onClose} actions={<>
    <button className="button" onClick={onClose}>Cancel</button>
    <button className="button primary" form="journal-form" disabled={!title.trim()}>{mode === 'new' ? 'Create' : 'Rename'}</button>
  </>}>
    <form id="journal-form" onSubmit={submit}>
      <label htmlFor="journal-title">Name</label>
      <input id="journal-title" value={title} onChange={event => setTitle(event.target.value)} maxLength={80} placeholder="Dreams, Travel, Work log…" />
      {mode === 'rename' && <small>Renaming keeps every entry; the journal keeps its original identity for backups.</small>}
      {error && <p className="notice error">{error}</p>}
    </form>
  </Modal>;
}
