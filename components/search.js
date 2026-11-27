'use client';

import { useMemo, useState } from 'react';
import { CommandBar, parseCommand } from './command-bar.js';
import { Post } from './entries.js';
import { matchesSearch } from '../lib/domain.js';

const PAGE = 20;

/**
 * Search tab: the search bar (plain text and #tags filter; /prompt for a writing prompt; /ask … or ?… for Ask AI),
 * the journal's tags, and the matching posts. Commands never filter the results.
 */
export function SearchView({ app }) {
  const [query, setQuery] = useState('');
  const [shown, setShown] = useState(PAGE);
  const command = parseCommand(query), text = command.kind === 'search' ? command.query : '';
  const results = useMemo(() => text ? app.live.filter(entry => matchesSearch(entry, text)) : [], [app.live, text]);
  const tags = useMemo(() => {
    const counts = new Map();
    for (const entry of app.live) for (const tag of entry.tags) counts.set(tag, (counts.get(tag) || 0) + 1);
    return [...counts].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).slice(0, 24);
  }, [app.live]);
  const toggleTag = tag => {
    const token = `#${tag}`, parts = (command.kind === 'search' ? query : '').split(/\s+/).filter(Boolean);
    setQuery((parts.includes(token) ? parts.filter(part => part !== token) : [...parts, token]).join(' '));
    setShown(PAGE);
  };

  return <div className="page feed-page">
    <header className="page-head"><div><h1>Search</h1><p className="muted">{app.journal?.title}</p></div></header>
    <CommandBar app={app} value={query} onChange={value => { setQuery(value); setShown(PAGE); }} />
    {tags.length > 0 && <div className="chips tag-cloud" aria-label="Tags">{tags.map(([tag, count]) => <button key={tag} className={`chip ${text.split(/\s+/).includes(`#${tag}`) ? 'on' : ''}`} aria-pressed={text.split(/\s+/).includes(`#${tag}`)} onClick={() => toggleTag(tag)}>#{tag} <span className="muted">{count}</span></button>)}</div>}
    {!text && <div className="search-hints">
      <p className="muted">Type words or <code>#tags</code> to find entries. <code>/prompt</code> gives a writing prompt; <code>/ask</code> followed by a question (or start with <code>?</code>) asks your local AI about your journal.</p>
    </div>}
    {text && <p className="filter-note" aria-live="polite">{results.length ? `${results.length} entr${results.length === 1 ? 'y' : 'ies'} found` : 'No entries match.'}</p>}
    <div className="feed">{results.slice(0, shown).map(entry => <Post key={entry.id} entry={entry} app={app} />)}</div>
    {results.length > shown && <div className="more"><button className="button" onClick={() => setShown(count => count + PAGE)}>Show more ({results.length - shown} left)</button></div>}
  </div>;
}
