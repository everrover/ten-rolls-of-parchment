'use client';

import { useEffect, useMemo, useState } from 'react';
import { Icon } from './ui.js';
import { Carousel } from './carousel.js';
import { ShareDialog } from './share.js';
import { Markdown } from './markdown.js';
import { caption, formatDay, formatMonth, monthKey, moodOf, onThisDay, placeLine, HASHTAG } from '../lib/domain.js';
import { weekLabel } from '../src/summaries.js';

const PAGE = 20;
const FILTERS = [['all', 'All'], ['starred', 'Starred'], ['onthisday', 'On this day']];

/**
 * The feed (first tab): one column of posts, newest first, grouped by month. While the post at the top of the screen
 * is from today, the tab shows "Today" with a sun. Writing — today's entry included — happens in the editor.
 */
export function EntriesView({ app }) {
  const [filter, setFilter] = useState('all');
  const [shown, setShown] = useState(PAGE);
  const day = app.dayFilter;
  const filtered = useMemo(() => app.live.filter(entry =>
    (filter !== 'starred' || entry.starred) && (filter !== 'onthisday' || onThisDay(entry.day, app.today)) && (!day || entry.day === day)
  ), [app.live, filter, day, app.today]);
  const { setFeedOnToday, today } = app;
  useEffect(() => {
    const update = () => {
      const top = [...document.querySelectorAll('.post[data-day]')].find(post => post.getBoundingClientRect().bottom > 90);
      setFeedOnToday(top?.dataset.day === today);
    };
    update();
    addEventListener('scroll', update, { passive: true });
    addEventListener('resize', update);
    return () => { removeEventListener('scroll', update); removeEventListener('resize', update); setFeedOnToday(false); };
  }, [setFeedOnToday, today, filtered, shown]);
  // Weekly summaries are posted into the feed at the end of their week (only in "All", not for a single day).
  const items = useMemo(() => {
    const posts = filtered.map(entry => ({ key: entry.id, day: entry.day, entry }));
    if (filter !== 'all' || day) return posts;
    const weeks = app.summaries.map(summary => ({ key: summary.id, day: summary.end, summary }));
    return [...posts, ...weeks].sort((a, b) => b.day.localeCompare(a.day) || (b.summary ? 1 : 0) - (a.summary ? 1 : 0));
  }, [filtered, filter, day, app.summaries]);
  const groups = useMemo(() => {
    const list = [];
    for (const item of items.slice(0, shown)) {
      const key = monthKey(item.day);
      if (list.at(-1)?.key !== key) list.push({ key, items: [] });
      list.at(-1).items.push(item);
    }
    return list;
  }, [items, shown]);

  return <div className="page feed-page">
    <header className="page-head">
      <div><h1>{app.feedOnToday ? 'Today' : 'Entries'}</h1><p className="muted">{app.journal?.title}</p></div>
      <div className="row">
        <button className="button" onClick={() => app.openCapture()}><Icon name="camera" /> Photo post</button>
        <button className="button primary" onClick={() => app.newEntry()}><Icon name="plus" /> New entry</button>
      </div>
    </header>
    <div className="toolbar">
      <div className="segmented" role="group" aria-label="Filter entries">
        {FILTERS.map(([id, label]) => <button key={id} aria-pressed={filter === id} className={filter === id ? 'on' : ''} onClick={() => { setFilter(id); setShown(PAGE); }}>{label}</button>)}
      </div>
    </div>
    {day && <p className="filter-note">Showing {formatDay(day)} <button className="link-button" onClick={() => app.setDayFilter(null)}>Show all days</button></p>}

    {!filtered.length && <div className="empty">
      {app.live.length ? <p>No entries match.</p> : <><p>No entries yet. The first page is the hardest.</p><button className="button primary" onClick={() => app.newEntry()}><Icon name="pen" /> Write today’s entry</button></>}
      {filter === 'onthisday' && app.live.length > 0 && <p className="muted">Entries written on {formatDay(app.today, { weekday: false, year: false })} in earlier years appear here.</p>}
    </div>}
    {groups.map(group => <section key={group.key} className="month">
      <h2 className="month-title">{formatMonth(group.key)}</h2>
      <div className="feed">{group.items.map(item => item.entry ? <Post key={item.key} entry={item.entry} app={app} /> : <WeekPost key={item.key} summary={item.summary} app={app} />)}</div>
    </section>)}
    {items.length > shown && <div className="more"><button className="button" onClick={() => setShown(count => count + PAGE)}>Show more ({items.length - shown} left)</button></div>}
  </div>;
}

/** A weekly summary made by your model, posted to the feed when the week is over. */
export function WeekPost({ summary, app }) {
  return <article className="post week-post" aria-label={`Weekly summary, ${weekLabel(summary.start, summary.end)}`}>
    <header className="post-head">
      <span className="week-badge"><Icon name="sparkle" /> Week in review</span>
      <span className="week-range">{weekLabel(summary.start, summary.end)}</span>
      <span className="spacer" />
      <button className="icon-button" aria-label="Remove from feed" title="Remove from feed" onClick={() => app.hideSummary(summary.id)}><Icon name="close" /></button>
    </header>
    <div className="post-body">
      <Markdown text={summary.text} className="week-text" />
      <small className="muted">Summarized by {summary.model || 'your model'} from {summary.entryCount} entr{summary.entryCount === 1 ? 'y' : 'ies'}.</small>
    </div>
  </article>;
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
  const where = placeLine(entry);
  return <article className="post" data-day={entry.day} aria-label={`Entry from ${formatDay(entry.day)}`}>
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
    {where && <p className="place-line"><Icon name="pin" /> {where}</p>}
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
