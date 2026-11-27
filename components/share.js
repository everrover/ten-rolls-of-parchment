'use client';

import { useState } from 'react';
import { Icon, Modal } from './ui.js';
import { charCount } from '../lib/domain.js';

export const PLATFORMS = {
  instagram: { label: 'Instagram', limit: 2200 },
  twitter: { label: 'X (Twitter)', limit: 280 },
};

/**
 * Share a short entry. The local model drafts a post with the platform's prompt from Settings › Sharing; the draft stays
 * editable. Nothing is posted automatically: X opens its composer, Instagram gets the caption copied and the media ready.
 */
export function ShareDialog({ app, entry, onClose }) {
  const [platform, setPlatform] = useState('instagram');
  const [drafts, setDrafts] = useState({ instagram: '', twitter: '' });
  const [state, setState] = useState({});
  const text = drafts[platform], limit = PLATFORMS[platform].limit, count = charCount(text);
  const hasModel = !!app.settings?.modelUrl;
  const setText = value => setDrafts(current => ({ ...current, [platform]: value }));

  const draft = async () => {
    setState(current => ({ ...current, [platform]: { busy: true } }));
    try {
      const result = await app.draftShare(entry.id, platform);
      setText(result.text);
      setState(current => ({ ...current, [platform]: { model: result.modelUsed } }));
    } catch (error) { setState(current => ({ ...current, [platform]: { error: error.message } })); }
  };
  const copy = async () => {
    try { await navigator.clipboard.writeText(text); app.notify('Caption copied.'); } catch { app.notify('Could not copy. Select the text and copy it yourself.', true); }
  };
  const files = async () => Promise.all(entry.media.map(async item => {
    const blob = await (await fetch(`/api/media/${item.id}`)).blob();
    return new File([blob], `erslog-${item.id.slice(0, 8)}.${item.ext}`, { type: item.mime });
  }));
  const systemShare = async () => {
    try {
      const list = await files();
      const data = { text, files: list };
      if (!navigator.canShare?.(data)) { app.notify('This browser can’t hand files to other apps. Download them instead.', true); return; }
      await copy();
      await navigator.share(data);
    } catch (error) { if (error?.name !== 'AbortError') app.notify(error.message || 'Sharing failed.', true); }
  };
  const openX = () => window.open(`https://twitter.com/intent/tweet?text=${encodeURIComponent(text)}`, '_blank', 'noopener,noreferrer');
  const openInstagram = async () => { await copy(); window.open('https://www.instagram.com/', '_blank', 'noopener,noreferrer'); };
  const current = state[platform] || {};

  return <Modal title="Share this entry" onClose={onClose} actions={<button className="button" onClick={onClose}>Done</button>}>
    <div className="segmented" role="tablist" aria-label="Platform">
      {Object.entries(PLATFORMS).map(([id, { label }]) => <button key={id} role="tab" aria-selected={platform === id} className={platform === id ? 'on' : ''} onClick={() => setPlatform(id)}>{label}</button>)}
    </div>
    <div className="row">
      <button className="button small primary" onClick={draft} disabled={!hasModel || current.busy}><Icon name="sparkle" /> {current.busy ? 'Drafting…' : text ? 'Draft again' : 'Draft with AI'}</button>
      <button className="button small" onClick={() => setText(entry.body.trim())}>Use my words</button>
      {!hasModel && <button className="link-button" onClick={() => { onClose(); app.go('settings'); }}>Connect a model to draft with AI</button>}
    </div>
    {current.error && <p className="notice error">{current.error}</p>}
    <label htmlFor="share-text">{platform === 'twitter' ? 'Post' : 'Caption'} {current.model && <span className="muted">· drafted by {current.model}</span>}</label>
    <textarea id="share-text" className="share-text" value={text} onChange={event => setText(event.target.value)} placeholder="Draft with AI, or use your own words." />
    <small className={count > limit ? 'over-limit' : ''}>{count} / {limit} characters{count > limit ? ` — ${PLATFORMS[platform].label} won’t accept this, shorten it.` : ''}</small>
    {entry.media.length > 0 && <div className="share-media">
      <span className="eyebrow">Media</span>
      <div className="row">{entry.media.map((item, index) => <a key={item.id} className="button small" href={`/api/media/${item.id}?download=1`} download><Icon name="download" /> {item.type === 'video' ? 'Video' : `Photo ${index + 1}`}</a>)}</div>
    </div>}
    {platform === 'twitter'
      ? <>
        <div className="row"><button className="button primary" onClick={openX} disabled={!text.trim() || count > limit}><Icon name="external" /> Post on X</button>
          {entry.media.length > 0 && <button className="button" onClick={systemShare} disabled={!text.trim()}><Icon name="share" /> Share with media…</button>}</div>
        <small>Opens X’s composer with the text. {entry.media.length ? 'X’s web composer can’t receive files: attach the downloaded media there, or use Share with media.' : ''}</small>
      </>
      : <>
        {!entry.media.length && <p className="notice info">Instagram posts need a photo or video. Add one to this entry first.</p>}
        <div className="row">
          <button className="button" onClick={copy} disabled={!text.trim()}><Icon name="copy" /> Copy caption</button>
          {entry.media.length > 0 && <button className="button primary" onClick={systemShare}><Icon name="share" /> Share to Instagram…</button>}
          <button className="button" onClick={openInstagram}><Icon name="external" /> Open Instagram</button>
        </div>
        <small>Instagram can’t be posted to from a web page. Share hands the media to your system share sheet (the caption is copied — paste it in Instagram); otherwise download the media and paste the caption on instagram.com.</small>
      </>}
  </Modal>;
}
