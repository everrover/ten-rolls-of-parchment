'use client';

import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Icon } from './ui.js';
import { Markdown } from './markdown.js';
import { Carousel } from './carousel.js';
import { NotesDialog } from './notes.js';
import { WEATHER, TEMPERATURE_RANGE, PLACE_LIMIT, MOODS, entryWords, readingMinutes, formatDay, entryMarkdown, entryFileName, validDay, extractTags, charCount, fitsShort, SHORT_LIMIT, MAX_PHOTOS, HASHTAG } from '../lib/domain.js';

const SAVE_DELAY = 800;
const ACCEPT = 'image/jpeg,image/png,image/webp,image/gif,video/mp4,video/quicktime';
const FIELDS = ['body', 'day', 'mood', 'prompt', 'starred', 'place', 'latitude', 'longitude', 'weather', 'temperature'];
const fieldsOf = entry => ({ body: entry?.body || '', day: entry?.day, mood: entry?.mood ?? null, prompt: entry?.prompt ?? null, starred: !!entry?.starred,
  place: entry?.place ?? null, latitude: entry?.latitude ?? null, longitude: entry?.longitude ?? null, weather: entry?.weather ?? null, temperature: entry?.temperature ?? null });
const same = (a, b) => FIELDS.every(key => a[key] === b[key]);
const hasContent = fields => !!(fields.body.trim() || fields.mood);

/** The text with its #hashtags wrapped, drawn behind the transparent textarea so tags are highlighted inline. */
function Highlighted({ text }) {
  const parts = [];
  let last = 0;
  for (const match of text.matchAll(HASHTAG)) {
    if (match.index > last) parts.push(text.slice(last, match.index));
    parts.push(<mark key={match.index} className="hashtag">{match[0]}</mark>);
    last = match.index + match[0].length;
  }
  parts.push(text.slice(last));
  return <>{parts}{'\n'}</>;
}

/**
 * The writing surface. It owns its fields and autosaves: a draft is created on the first meaningful edit (or when media is
 * attached), later edits are patched. Saves are serialized, and pending edits are flushed when the editor unmounts.
 * Under 320 characters an entry is short (shareable, can carry media); from 320 it is long and private.
 */
export function Editor({ app, editingKey, entryId, initialDay, initialPrompt }) {
  const entry = app.entries.find(item => item.id === entryId) || null;
  const [fields, setFields] = useState(() => entry ? fieldsOf(entry) : { ...fieldsOf(null), day: initialDay, prompt: initialPrompt ?? null });
  const [status, setStatus] = useState(entry ? 'saved' : 'empty');
  const [mode, setMode] = useState('write');
  const [uploading, setUploading] = useState(false);
  const [limitHint, setLimitHint] = useState(false);
  const [notesOpen, setNotesOpen] = useState(false);
  const [locating, setLocating] = useState(false);
  const saved = useRef(entry ? fieldsOf(entry) : null);
  const idRef = useRef(entryId);
  const latest = useRef(fields);
  const busy = useRef(null);
  const timer = useRef(null);
  const textarea = useRef(null);
  const fileInput = useRef(null);
  latest.current = fields;
  const stored = app.entries.find(item => item.id === idRef.current) || null;
  const media = stored?.media || [];

  const flush = useCallback(async ({ force = false } = {}) => {
    clearTimeout(timer.current);
    if (busy.current) { try { await busy.current; } catch { /* reported by the save that failed */ } return flush({ force }); }
    const current = latest.current;
    if (saved.current && same(saved.current, current)) { setStatus('saved'); return idRef.current; }
    if (!idRef.current && !hasContent(current) && !force) { setStatus('empty'); return null; }
    const payload = Object.fromEntries(FIELDS.map(key => [key, current[key]]));
    setStatus('saving');
    busy.current = (async () => {
      if (!idRef.current) idRef.current = (await app.createEntry(payload, editingKey)).id;
      else await app.saveEntry(idRef.current, payload);
      saved.current = current;
    })();
    try { await busy.current; } catch (error) { busy.current = null; setStatus('error'); app.fail(error); return idRef.current; }
    busy.current = null;
    if (!same(latest.current, current)) return flush(); else setStatus('saved');
    return idRef.current;
  }, [app, editingKey]);

  const update = patch => {
    setFields(current => ({ ...current, ...patch }));
    setStatus('dirty');
    clearTimeout(timer.current);
    timer.current = setTimeout(() => flush(), SAVE_DELAY);
  };
  const setBody = body => {
    // Media belongs to short entries, so with media attached the text can't reach the long-entry length.
    if (media.length && !fitsShort(body) && charCount(body) > charCount(fields.body)) { setLimitHint(true); return; }
    setLimitHint(false);
    update({ body });
  };

  useEffect(() => () => { if (timer.current) { clearTimeout(timer.current); flush(); } }, [flush]);

  // Geo-tag: the browser's location (coordinates only; type the place name). New entries get it when Settings › Writing says so.
  const locate = useCallback(({ quiet = false } = {}) => {
    if (!navigator.geolocation) { if (!quiet) app.notify('This browser can’t share its location.', true); return; }
    setLocating(true);
    navigator.geolocation.getCurrentPosition(position => {
      setLocating(false);
      update({ latitude: Math.round(position.coords.latitude * 1e5) / 1e5, longitude: Math.round(position.coords.longitude * 1e5) / 1e5 });
    }, error => { setLocating(false); if (!quiet) app.notify(error.code === 1 ? 'Location access was blocked. Allow it for 127.0.0.1 in the browser’s site settings.' : 'Could not get your location.', true); },
    { enableHighAccuracy: false, timeout: 15000, maximumAge: 10 * 60 * 1000 });
  }, [app]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => { if (!entry && app.geotag) locate({ quiet: true }); }, []); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    const warn = event => { if (status === 'dirty' || status === 'saving') { event.preventDefault(); flush(); } };
    addEventListener('beforeunload', warn);
    return () => removeEventListener('beforeunload', warn);
  }, [status, flush]);
  useEffect(() => {
    const key = event => { if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 's') { event.preventDefault(); flush(); } };
    addEventListener('keydown', key);
    return () => removeEventListener('keydown', key);
  }, [flush]);

  const chars = charCount(fields.body), short = chars < SHORT_LIMIT;
  const isToday = fields.day === app.today;
  const tags = useMemo(() => extractTags(fields.body), [fields.body]);
  const words = entryWords(fields);
  const live = app.live;
  const index = idRef.current ? live.findIndex(item => item.id === idRef.current) : -1;
  const newer = index > 0 ? live[index - 1] : null, older = index >= 0 ? live[index + 1] : live.find(item => item.day <= fields.day) || null;
  const photos = media.filter(item => item.type === 'photo').length, hasVideo = media.some(item => item.type === 'video');
  const canAttach = short && !hasVideo && photos < MAX_PHOTOS;

  const download = () => {
    const blob = new Blob([entryMarkdown(fields, app.journal?.title)], { type: 'text/markdown' });
    const link = document.createElement('a');
    link.href = URL.createObjectURL(blob); link.download = entryFileName(fields);
    link.click(); setTimeout(() => URL.revokeObjectURL(link.href), 1000);
  };
  const attach = async event => {
    const files = [...(event.target.files || [])];
    event.target.value = '';
    if (!files.length) return;
    const videos = files.filter(file => file.type.startsWith('video/'));
    if (videos.length && (files.length > 1 || media.length)) { app.notify('Add one video on its own, or up to three photos.', true); return; }
    if (!videos.length && photos + files.length > MAX_PHOTOS) { app.notify(`An entry can have at most ${MAX_PHOTOS} photos.`, true); return; }
    if (videos.length) {
      // Quick check in the browser; the server reads the real length from the file.
      const seconds = await videoLength(videos[0]);
      if (seconds > 120.5) { app.notify('Videos can be at most two minutes long.', true); return; }
    }
    setUploading(true);
    try {
      const id = await flush({ force: true });
      for (const file of files) await app.uploadMedia(id, file);
    } catch (error) { app.fail(error); } finally { setUploading(false); }
  };

  const statusText = { empty: 'Start typing — it saves itself', dirty: 'Editing…', saving: 'Saving…', saved: 'Saved', error: 'Not saved — retrying on next edit' }[status];

  return <div className="write-layout single">
    <article className={`sheet ${media.length ? 'has-media' : ''}`} aria-label="Journal entry">
      {media.length > 0 && <div className="sheet-media"><Carousel media={media} onRemove={item => app.removeMedia(item.id).catch(app.fail)} /></div>}
      <div className="sheet-top">
        <div className="sheet-date">
          <span className="eyebrow">{isToday ? 'Today' : 'Entry'}</span>
          <label className="date-field"><span className="sr-only">Date</span>
            <input type="date" value={fields.day || ''} max="9999-12-31" onChange={event => validDay(event.target.value) && update({ day: event.target.value })} />
          </label>
          <span className="date-long">{formatDay(fields.day)}</span>
        </div>
        <div className="sheet-tools">
          <button className={`icon-button star ${fields.starred ? 'on' : ''}`} aria-pressed={fields.starred} aria-label={fields.starred ? 'Unstar entry' : 'Star entry'} title="Star" onClick={() => update({ starred: !fields.starred })}><Icon name="star" filled={fields.starred} /></button>
          <button className="icon-button" onClick={async () => { await flush(); if (idRef.current) setNotesOpen(true); }} disabled={!idRef.current} aria-label="View AI notes" title="AI notes"><Icon name="sparkle" /></button>
          <button className="icon-button" onClick={download} disabled={!hasContent(fields)} aria-label="Download as Markdown" title="Download as Markdown"><Icon name="download" /></button>
          <button className="icon-button" onClick={async () => { await flush(); if (idRef.current) app.archiveEntry({ id: idRef.current }); }} disabled={!idRef.current} aria-label="Archive entry" title="Archive"><Icon name="archive" /></button>
        </div>
      </div>

      {fields.prompt && <blockquote className="entry-prompt"><span>{fields.prompt}</span><button className="icon-button" aria-label="Remove prompt" title="Remove prompt" onClick={() => update({ prompt: null })}><Icon name="close" /></button></blockquote>}

      <div className="mood-row" role="radiogroup" aria-label="Mood">
        {MOODS.map(mood => <button key={mood.value} role="radio" aria-checked={fields.mood === mood.value} className={`mood ${fields.mood === mood.value ? 'on' : ''}`} title={mood.label}
          onClick={() => update({ mood: fields.mood === mood.value ? null : mood.value })}><span aria-hidden="true">{mood.glyph}</span><span className="mood-label">{mood.label}</span></button>)}
      </div>

      <section className="where-block" aria-label="Place and weather">
        <div className="where-row">
          <label className="place-field"><Icon name="pin" /><span className="sr-only">Place</span>
            <input value={fields.place || ''} maxLength={PLACE_LIMIT} onChange={event => update({ place: event.target.value || null })} placeholder="Place" /></label>
          <button className="button small" onClick={() => locate()} disabled={locating} title="Add this browser’s location"><Icon name="locate" /> {locating ? 'Locating…' : fields.latitude !== null ? 'Update' : 'Locate'}</button>
          {fields.latitude !== null && <small className="coords">{fields.latitude.toFixed(3)}, {fields.longitude.toFixed(3)} <button className="link-button" onClick={() => update({ latitude: null, longitude: null })}>clear</button></small>}
        </div>
        <div className="weather-row" role="radiogroup" aria-label="Weather">
          {WEATHER.map(item => <button key={item.id} role="radio" aria-checked={fields.weather === item.id} className={`weather ${fields.weather === item.id ? 'on' : ''}`} title={item.label}
            onClick={() => update({ weather: fields.weather === item.id ? null : item.id })}><span aria-hidden="true">{item.glyph}</span><span className="sr-only">{item.label}</span></button>)}
          <label className="temp-field"><span className="sr-only">Temperature in °C</span>
            <input type="number" inputMode="numeric" min={TEMPERATURE_RANGE[0]} max={TEMPERATURE_RANGE[1]} step="1" value={fields.temperature ?? ''} placeholder="—"
              onChange={event => { const value = event.target.value === '' ? null : Number(event.target.value); if (value === null || (Number.isInteger(value) && value >= TEMPERATURE_RANGE[0] && value <= TEMPERATURE_RANGE[1])) update({ temperature: value }); }} />°C</label>
        </div>
      </section>

      <div className="tabs" role="tablist" aria-label="Editor mode">
        <button role="tab" aria-selected={mode === 'write'} className={mode === 'write' ? 'on' : ''} onClick={() => setMode('write')}>Write</button>
        <button role="tab" aria-selected={mode === 'preview'} className={mode === 'preview' ? 'on' : ''} onClick={() => setMode('preview')}>Preview</button>
        <span className={`kind-badge ${short ? 'short' : 'long'}`} title={short ? 'Short entries can have photos or a video and can be shared from the feed' : 'Long entries are private: no media, no sharing'}>
          {short ? `Short · ${chars}/${SHORT_LIMIT}` : 'Long · private'}
        </span>
      </div>
      {mode === 'write'
        ? <div className="write-area">
          <div className="write-backdrop" aria-hidden="true"><Highlighted text={fields.body} /></div>
          <textarea ref={textarea} className="body-input" value={fields.body} onChange={event => setBody(event.target.value)} onBlur={() => flush()}
            placeholder={isToday ? 'How was today? Add #tags anywhere in the text.' : 'Write… add #tags anywhere.'} aria-label="Entry text (Markdown, #tags inline)" spellCheck />
        </div>
        : <div className="preview">{fields.body.trim() ? <Markdown text={fields.body} /> : <p className="muted">Nothing to preview yet.</p>}</div>}
      {limitHint && <p className="notice info">With photos or a video attached, the entry stays under {SHORT_LIMIT} characters. Remove them to keep writing a long entry.</p>}

      {short && <section className="media-block" aria-label="Photos and video">
        <div className="row">
          <button className="button small" onClick={() => fileInput.current?.click()} disabled={!canAttach || uploading}><Icon name="image" /> {uploading ? 'Uploading…' : media.length ? 'Add photo' : 'Add photos or a video'}</button>
          <small>Up to {MAX_PHOTOS} photos, or one video of up to 2 minutes.</small>
          <input ref={fileInput} type="file" accept={ACCEPT} multiple hidden onChange={attach} />
        </div>
      </section>}

      <footer className="sheet-foot">
        <span>{words.toLocaleString()} words · {readingMinutes(words)} min read{tags.length ? ' · ' : ''}{tags.map(tag => <span key={tag} className="tag">#{tag} </span>)}</span>
        <span className={`save-status save-${status}`} aria-live="polite">{statusText}</span>
      </footer>
    </article>

    {notesOpen && idRef.current && <NotesDialog app={app} entryId={idRef.current} onClose={() => setNotesOpen(false)} />}
    {idRef.current && <nav className="entry-nav" aria-label="Entry navigation">
      <button className="button small" disabled={!newer} onClick={() => newer && app.openEntry(newer.id)}><Icon name="left" /> Newer</button>
      <button className="button small" onClick={() => app.go('entries')}>Back to feed</button>
      <button className="button small" disabled={!older || older.id === idRef.current} onClick={() => older && app.openEntry(older.id)}>Older <Icon name="right" /></button>
    </nav>}
  </div>;
}

export const firstLine = body => (body || '').split('\n').map(line => line.replace(/^[#>*\-\s]+/, '').trim()).find(Boolean)?.slice(0, 60) || 'Untitled entry';

function videoLength(file) {
  return new Promise(resolve => {
    const video = document.createElement('video'), url = URL.createObjectURL(file);
    video.preload = 'metadata';
    video.onloadedmetadata = () => { URL.revokeObjectURL(url); resolve(video.duration || 0); };
    video.onerror = () => { URL.revokeObjectURL(url); resolve(0); }; // the server still checks
    video.src = url;
  });
}
