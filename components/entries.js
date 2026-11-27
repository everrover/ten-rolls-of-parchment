'use client';

import { useMemo, useState } from 'react';
import { Icon } from './ui.js';
import { Carousel } from './carousel.js';
import { CommandBar, parseCommand } from './command-bar.js';
import { ShareDialog } from './share.js';
import { caption, formatDay, formatMonth, monthKey, moodOf, matchesSearch, onThisDay, HASHTAG } from '../lib/domain.js';

const PAGE = 20;
const FILTERS = [['all', 'All'], ['starred', 'Starred'], ['onthisday', 'On this day']];

/** The feed: one column of posts, newest first, grouped by month. */
export function EntriesView({ app }) {
  const [filter, setFilter] = useState('all');
  const [query, setQuery] = useState('');
  const [shown, setShown] = useState(PAGE);
  const day = app.dayFilter;
  // Commands (/prompt, /ask …, ?…) don't filter the feed; only plain text does.
  const command = parseCommand(query), search = command.kind === 'search' ? command.query : '';
  const filtered = useMemo(() => app.live.filter(entry =>
    (filter !== 'starred' || entry.starred) && (filter !== 'onthisday' || onThisDay(entry.day, app.today)) && (!day || entry.day === day) && matchesSearch(entry, search)
  ), [app.live, filter, search, day, app.today]);
  const tags = useMemo(() => {
    const counts = new Map();
    for (const entry of app.live) for (const tag of entry.tags) counts.set(tag, (counts.get(tag) || 0) + 1);
    return [...counts].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).slice(0, 14);
  }, [app.live]);
  const groups = useMemo(() => {
    const list = [];
    for (const entry of filtered.slice(0, shown)) {
      const key = monthKey(entry.day);
      if (list.at(-1)?.key !== key) list.push({ key, entries: [] });
      list.at(-1).entries.push(entry);
    }
    return list;
  }, [filtered, shown]);
  const toggleTag = tag => setQuery(current => {
    const token = `#${tag}`, parts = current.split(/\s+/).filter(Boolean);
    return (parts.includes(token) ? parts.filter(part => part !== token) : [...parts, token]).join(' ');
  });

  return <div className="page feed-page">
    <header className="page-head">
      <div><h1>Entries</h1><p className="muted">{app.journal?.title}</p></div>
      <div className="row">
        <button className="button" onClick={() => app.openCapture()}><Icon name="camera" /> Photo post</button>
        <button className="button primary" onClick={() => app.newEntry()}><Icon name="plus" /> New entry</button>
      </div>
    </header>
    <CommandBar app={app} value={query} onChange={value => { setQuery(value); setShown(PAGE); }} />
    <div className="toolbar">
      <div className="segmented" role="group" aria-label="Filter entries">
        {FILTERS.map(([id, label]) => <button key={id} aria-pressed={filter === id} className={filter === id ? 'on' : ''} onClick={() => { setFilter(id); setShown(PAGE); }}>{label}</button>)}
      </div>
    </div>
    {tags.length > 0 && <div className="chips tag-cloud" aria-label="Tags">{tags.map(([tag, count]) => <button key={tag} className={`chip ${query.split(/\s+/).includes(`#${tag}`) ? 'on' : ''}`} onClick={() => toggleTag(tag)}>#{tag} <span className="muted">{count}</span></button>)}</div>}
    {day && <p className="filter-note">Showing {formatDay(day)} <button className="link-button" onClick={() => app.setDayFilter(null)}>Show all days</button></p>}

    {!filtered.length && <div className="empty">
      {app.live.length ? <p>No entries match.</p> : <><p>No entries yet. The first page is the hardest.</p><button className="button primary" onClick={() => app.go('today')}><Icon name="pen" /> Write today’s entry</button></>}
      {filter === 'onthisday' && app.live.length > 0 && <p className="muted">Entries written on {formatDay(app.today, { weekday: false, year: false })} in earlier years appear here.</p>}
    </div>}
    {groups.map(group => <section key={group.key} className="month">
      <h2 className="month-title">{formatMonth(group.key)}</h2>
      <div className="feed">{group.entries.map(entry => <Post key={entry.id} entry={entry} app={app} />)}</div>
    </section>)}
    {filtered.length > shown && <div className="more"><button className="button" onClick={() => setShown(count => count + PAGE)}>Show more ({filtered.length - shown} left)</button></div>}
  </div>;
}

/** Caption text with inline #tags styled. */
export function TaggedText({ text }) {
  const parts = [];
  let last = 0;
  for (const match of text.matchAll(HASHTAG)) {
    if (match.index > last) parts.push(text.slice(last, match.index));
    parts.push(<span key={match.index} className="hashtag">{match[0]}</span>);
    last = match.index + match[0].length;
  }
  parts.push(text.slice(last));
  return <>{parts}</>;
}

/** One post: header, media carousel (if any), then the caption (about 320 characters, "more" shows the rest). */
export function Post({ entry, app, actions, journalTitle }) {
  const [open, setOpen] = useState(false);
  const [sharing, setSharing] = useState(false);
  const mood = moodOf(entry.mood);
  const canShare = !entry.archived && entry.kind === 'short' && !!entry.body.trim();
  const short = useMemo(() => caption(entry.body), [entry.body]);
  const full = useMemo(() => open ? caption(entry.body, Infinity).text : short.text, [open, entry.body, short.text]);
  const view = () => !entry.archived && app.openEntry(entry.id);
  return <article className="post" aria-label={`Entry from ${formatDay(entry.day)}`}>
    <header className="post-head">
      <button className="post-date" onClick={view} disabled={entry.archived}>
        <strong>{new Date(`${entry.day}T12:00:00Z`).getUTCDate()}</strong>
        <span>{formatDay(entry.day, { year: false })}</span>
      </button>
      {mood && <span className="post-mood" title={mood.label} aria-label={`Mood: ${mood.label}`}>{mood.glyph}</span>}
      {journalTitle && <span className="journal-tag">{journalTitle}</span>}
      <span className="spacer" />
      {actions || <>
        {canShare && <button className="icon-button" aria-label="Share on Instagram or X" title="Share" onClick={() => setSharing(true)}><Icon name="share" /></button>}
        <button className={`icon-button star ${entry.starred ? 'on' : ''}`} aria-pressed={entry.starred} aria-label={entry.starred ? 'Unstar' : 'Star'} onClick={() => app.toggleStar(entry)}><Icon name="star" filled={entry.starred} /></button>
        <button className="icon-button" aria-label="Open entry" title="Open" onClick={view}><Icon name="pen" /></button>
      </>}
    </header>
    {entry.media.length > 0 && <Carousel media={entry.media} />}
    <div className="post-body">
      {entry.prompt && <p className="post-prompt">{entry.prompt}</p>}
      {full
        ? <p className="post-caption"><span onClick={view} className="caption-text"><TaggedText text={full} /></span>
          {short.more && !open && <>… <button className="link-button caption-more" onClick={() => setOpen(true)}>more</button></>}
          {open && <> <button className="link-button caption-more" onClick={() => setOpen(false)}>less</button></>}</p>
        : <p className="post-caption muted">No caption.</p>}
    </div>
    {sharing && <ShareDialog app={app} entry={entry} onClose={() => setSharing(false)} />}
  </article>;
}
