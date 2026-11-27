'use client';

import { useEffect, useRef, useState } from 'react';
import { Icon } from './ui.js';
import { Markdown } from './markdown.js';
import { dailyPrompt, formatDay } from '../lib/domain.js';

/** What the search text means: plain search, a writing prompt (/prompt), or a question for the AI (/ask … or ?…). */
export function parseCommand(text) {
  const value = text.trim();
  if (/^\/prompt\b/i.test(value)) return { kind: 'prompt' };
  const ask = /^(?:\/ask\b|\?)\s*(.*)$/is.exec(value);
  if (ask) return { kind: 'ask', question: ask[1].trim() };
  if (value.startsWith('/')) return { kind: 'menu' };
  return { kind: 'search', query: value };
}

/**
 * The Entries search bar, which is also where prompting and AI happen:
 * type to filter the feed, "/prompt" (or the Prompt button) for a writing prompt, "/ask …" or "?…" (or Ask AI) to ask
 * your local model about your journal. Entry views stay free of prompts and AI.
 */
export function CommandBar({ app, value, onChange }) {
  const [shift, setShift] = useState(0);
  const [panel, setPanel] = useState(null); // { kind: 'prompt' } | null; Ask AI answers live in the chat below
  const [focused, setFocused] = useState(false);
  const input = useRef(null);
  const command = parseCommand(value);
  const hasModel = !!app.settings?.modelUrl;

  const showPrompt = () => { setPanel({ kind: 'prompt' }); if (command.kind !== 'search') onChange(''); };
  const ask = question => {
    const text = question.trim();
    if (!text) { app.notify('Type a question after /ask, for example: /ask what made me happy this month?'); return; }
    setPanel(null);
    onChange('');
    app.ask(text);
  };
  const pending = app.chat.some(turn => turn.pending);
  const submit = event => {
    event.preventDefault();
    if (command.kind === 'prompt') showPrompt();
    else if (command.kind === 'ask') ask(command.question);
  };
  const pick = text => { onChange(text); requestAnimationFrame(() => input.current?.focus()); };
  const prompt = dailyPrompt(app.today, shift);

  return <div className="command">
    <form className="command-bar" onSubmit={submit} role="search">
      <Icon name={command.kind === 'ask' ? 'sparkle' : 'search'} />
      <input ref={input} type="search" value={value} onChange={event => onChange(event.target.value)} onFocus={() => setFocused(true)} onBlur={() => setTimeout(() => setFocused(false), 150)}
        placeholder="Search words or #tags · /prompt · /ask a question" aria-label="Search, or type /prompt or /ask" aria-describedby="command-help" autoComplete="off" />
      <button type="button" className="button small" onClick={showPrompt} title="A writing prompt"><Icon name="pen" /> Prompt</button>
      <button type="button" className="button small primary" onClick={() => ask(command.kind === 'ask' ? command.question : command.kind === 'search' ? command.query : '')}
        disabled={!hasModel || (command.kind === 'search' && !command.query) || pending} title={hasModel ? 'Ask your local model about your journal' : 'Connect a model in Settings first'}>
        <Icon name="sparkle" /> Ask AI</button>
    </form>
    <small id="command-help" className="sr-only">Type to search. Type /prompt for a writing prompt. Type /ask followed by a question, or start with a question mark, to ask your local AI about your entries.</small>
    {focused && command.kind === 'menu' && <div className="command-menu" role="listbox" aria-label="Commands">
      <button role="option" aria-selected="false" onMouseDown={event => event.preventDefault()} onClick={() => { pick(''); showPrompt(); }}><code>/prompt</code> a writing prompt for today</button>
      <button role="option" aria-selected="false" onMouseDown={event => event.preventDefault()} onClick={() => pick('/ask ')}><code>/ask</code> ask your journal a question (local AI)</button>
    </div>}

    {panel?.kind === 'prompt' && <section className="command-panel prompt-panel" aria-label="Writing prompt">
      <div className="panel-head"><span className="eyebrow">Prompt</span><button className="icon-button" aria-label="Close" onClick={() => setPanel(null)}><Icon name="close" /></button></div>
      <p className="prompt-text">{prompt}</p>
      <div className="row">
        <button className="button small primary" onClick={() => { setPanel(null); app.newEntry(app.today, prompt); }}><Icon name="pen" /> Write about this</button>
        <button className="button small" onClick={() => setShift(value => value + 1)}>Another prompt</button>
      </div>
    </section>}
    {app.chat.length > 0 && <Chat app={app} onAsk={ask} hasModel={hasModel} />}
  </div>;
}

const HINTS = ['last 3 months', 'this year', 'in 2025', 'mood:great', 'weather:rainy', 'place:Lisbon', '#tag'];

/** The Ask AI conversation: each answer shows its scope and the entries it used; follow-ups keep the context. */
function Chat({ app, onAsk, hasModel }) {
  const [draft, setDraft] = useState('');
  const end = useRef(null);
  const pending = app.chat.some(turn => turn.pending);
  const entryFor = id => app.entries.find(entry => entry.id === id);
  useEffect(() => { end.current?.scrollIntoView({ block: 'nearest', behavior: 'smooth' }); }, [app.chat.length, pending]);
  const send = event => { event.preventDefault(); if (draft.trim() && !pending) { onAsk(draft); setDraft(''); } };
  return <section className="command-panel chat" aria-label="Ask AI conversation">
    <div className="panel-head"><span className="eyebrow"><Icon name="chat" /> Ask AI</span>
      <button className="button small" onClick={app.newChat} disabled={pending}>New chat</button></div>
    <ol className="chat-turns">
      {app.chat.map(turn => <li key={turn.id} className="chat-turn">
        <p className="chat-q">{turn.question}</p>
        {turn.pending && <p className="chat-a muted" aria-live="polite">Thinking…</p>}
        {turn.error && <div role="alert"><p className="notice error">{turn.error}</p>{!hasModel && <button className="link-button" onClick={() => app.go('settings')}>Open Settings</button>}</div>}
        {turn.answer && <div className="chat-a">
          <Markdown text={turn.answer} className="answer" />
          <p className="chat-meta"><span className="chip static">{turn.scope}</span> {coverageText(turn.coverage)} · {turn.modelUsed}</p>
          {turn.entries.length > 0 && <div className="answer-sources">
            {turn.entries.slice(0, 12).map(item => entryFor(item.id) && <button key={item.id} className="chip" onClick={() => app.openEntry(item.id)}>{formatDay(item.day, { weekday: false })}</button>)}
            {turn.entries.length > 12 && <span className="muted">+{turn.entries.length - 12} more</span>}
          </div>}
        </div>}
      </li>)}
    </ol>
    <div ref={end} />
    <form className="chat-form" onSubmit={send}>
      <input value={draft} onChange={event => setDraft(event.target.value)} placeholder="Ask a follow-up…" aria-label="Follow-up question" maxLength={1000} disabled={!hasModel} />
      <button className="button small primary" disabled={!draft.trim() || pending || !hasModel}><Icon name="sparkle" /> Ask</button>
    </form>
    <small className="muted">By default the last 7 days (up to 24 entries). Narrow or widen it in the question: {HINTS.map(hint => <code key={hint}>{hint}</code>).reduce((all, item) => [...all, ' ', item], [])}. Your model answers from your entries, their AI notes and summaries; check important details in the entries.</small>
  </section>;
}

function coverageText(coverage) {
  if (!coverage) return '';
  if (!coverage.entries) return 'No entries in scope';
  const parts = [`${coverage.full} in full`, coverage.notes && `${coverage.notes} via AI notes`, coverage.days && `${coverage.days} daily summar${coverage.days === 1 ? 'y' : 'ies'}`,
    coverage.weeks && `${coverage.weeks} weekly summar${coverage.weeks === 1 ? 'y' : 'ies'}`, coverage.omitted && `${coverage.omitted} left out to fit`].filter(Boolean);
  return `${coverage.entries} entr${coverage.entries === 1 ? 'y' : 'ies'}: ${parts.join(', ')}`;
}
