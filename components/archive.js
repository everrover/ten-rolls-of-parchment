'use client';

import { useCallback, useEffect, useState } from 'react';
import { Icon, Modal } from './ui.js';
import { Post } from './entries.js';
import { formatDay } from '../lib/domain.js';

/** Archived entries: this journal or all journals. Only archived entries can be deleted permanently. */
export function ArchiveView({ app }) {
  const [scope, setScope] = useState('journal');
  const [data, setData] = useState(null);
  const [confirm, setConfirm] = useState(null);
  const refresh = useCallback(() => app.loadArchive().then(setData).catch(app.fail), [app]);
  useEffect(() => { refresh(); }, [refresh, app.entries]);
  const titles = Object.fromEntries((data?.journals || []).map(journal => [journal.id, journal.title]));
  const list = (data?.entries || []).filter(entry => scope === 'all' || entry.journalId === app.journalId);

  return <div className="page feed-page">
    <header className="page-head">
      <div><h1>Archive</h1><p className="muted">Archived entries leave your list and stats. Restore them any time.</p></div>
      <div className="segmented" role="group" aria-label="Archive scope">
        <button aria-pressed={scope === 'journal'} className={scope === 'journal' ? 'on' : ''} onClick={() => setScope('journal')}>This journal</button>
        <button aria-pressed={scope === 'all'} className={scope === 'all' ? 'on' : ''} onClick={() => setScope('all')}>All journals</button>
      </div>
    </header>
    {data && !list.length && <div className="empty"><p>Nothing archived{scope === 'journal' ? ' in this journal' : ''}.</p></div>}
    <div className="feed">{list.map(entry => <Post key={entry.id} entry={entry} app={app} journalTitle={scope === 'all' ? titles[entry.journalId] : ''} actions={<>
      <button className="button small" onClick={() => app.restoreEntry(entry).then(refresh).catch(app.fail)}><Icon name="restore" /> Restore</button>
      <button className="button small danger" onClick={() => setConfirm(entry)}><Icon name="trash" /> Delete</button>
    </>} />)}</div>
    {confirm && <Modal title="Delete permanently?" onClose={() => setConfirm(null)} actions={<>
      <button className="button" onClick={() => setConfirm(null)}>Cancel</button>
      <button className="button danger" onClick={() => { const entry = confirm; setConfirm(null); app.deleteEntry(entry).then(refresh).catch(app.fail); }}>Delete forever</button>
    </>}>
      <p>The entry from {formatDay(confirm.day)}{confirm.media?.length ? ', with its photos or video,' : ''} will be removed from this device. This cannot be undone, unless you have it in a backup ZIP.</p>
    </Modal>}
  </div>;
}
