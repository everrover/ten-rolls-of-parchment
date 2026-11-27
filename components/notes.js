'use client';

import { useEffect, useState } from 'react';
import { Modal } from './ui.js';

/**
 * AI notes for one entry: a short summary, topic tags, and a description of each photo or video, made by your model.
 * Ask AI and the daily/weekly summaries use them. Opened from the editor next to Download and Archive.
 */
export function NotesDialog({ app, entryId, onClose }) {
  const [state, setState] = useState({ loading: true });
  const hasModel = !!app.settings?.modelUrl;
  const { loadNotes } = app;
  useEffect(() => {
    let live = true;
    loadNotes(entryId).then(result => live && setState({ note: result.note })).catch(error => live && setState({ error: error.message }));
    return () => { live = false; };
  }, [loadNotes, entryId]);
  const make = async () => {
    setState(current => ({ ...current, busy: true, error: null }));
    try { setState({ note: (await app.makeNotes(entryId)).note }); }
    catch (error) { setState(current => ({ ...current, busy: false, error: error.message })); }
  };
  const { note, loading, busy, error } = state;
  return <Modal title="AI notes" onClose={onClose} actions={<>
    <button className="button" onClick={onClose}>Close</button>
    <button className="button primary" onClick={make} disabled={busy || loading || !hasModel} title={hasModel ? '' : 'Connect a model in Settings first'}>{busy ? 'Making notes…' : note ? 'Remake notes' : 'Make notes'}</button>
  </>}>
    {loading && <p className="muted">Loading…</p>}
    {note && <div className="notes-view">
      {note.stale && <p className="notice info">The entry has changed since these notes were made.</p>}
      <h3>Summary</h3>
      <p>{note.summary || '—'}</p>
      {note.tags.length > 0 && <><h3>Tags</h3><div className="chips">{note.tags.map(tag => <span key={tag} className="chip static">#{tag}</span>)}</div></>}
      {note.media.length > 0 && <><h3>Photos and video</h3>
        <ol className="notes-media">{note.media.map(item => <li key={item.id} className={item.described ? '' : 'muted'}>{item.text}</li>)}</ol></>}
      <small className="muted">Made by {note.model || 'your model'} on {new Date(note.createdAt).toLocaleString('en-GB', { dateStyle: 'medium', timeStyle: 'short' })}. Ask AI and the daily and weekly summaries use these notes.</small>
    </div>}
    {!loading && !note && <p className="muted">No AI notes yet. {app.settings?.autoSummaries && hasModel ? 'They are made automatically for entries from the last 14 days; you can make them now.' : hasModel ? 'Make them now, or turn on automatic summaries in Settings.' : 'Connect a model in Settings › Local AI connection to make them.'}</p>}
    {error && <p className="notice error" role="alert">{error}</p>}
  </Modal>;
}
