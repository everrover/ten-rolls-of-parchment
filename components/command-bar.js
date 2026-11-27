'use client';

import { useRef, useState } from 'react';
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
  const [panel, setPanel] = useState(null); // { kind: 'prompt' } | { kind: 'answer', … } | { kind: 'asking' } | { kind: 'error', message }
  const [focused, setFocused] = useState(false);
  const input = useRef(null);
  const command = parseCommand(value);
  const hasModel = !!app.settings?.modelUrl;

  const showPrompt = () => { setPanel({ kind: 'prompt' }); if (command.kind !== 'search') onChange(''); };
  const ask = async question => {
    const text = question.trim();
    if (!text) { app.notify('Type a question after /ask, for example: /ask what made me happy this month?'); return; }
    setPanel({ kind: 'asking', question: text });
    try {
      const result = await app.ask(text);
      setPanel({ kind: 'answer', question: text, ...result });
    } catch (error) { setPanel({ kind: 'error', question: text, message: error.message }); }
  };
  const submit = event => {
    event.preventDefault();
    if (command.kind === 'prompt') showPrompt();
    else if (command.kind === 'ask') ask(command.question);
  };
  const pick = text => { onChange(text); requestAnimationFrame(() => input.current?.focus()); };
  const prompt = dailyPrompt(app.today, shift);
  const entryFor = id => app.entries.find(entry => entry.id === id);

  return <div className="command">
    <form className="command-bar" onSubmit={submit} role="search">
      <Icon name={command.kind === 'ask' ? 'sparkle' : 'search'} />
      <input ref={input} type="search" value={value} onChange={event => onChange(event.target.value)} onFocus={() => setFocused(true)} onBlur={() => setTimeout(() => setFocused(false), 150)}
        placeholder="Search words or #tags · /prompt · /ask a question" aria-label="Search, or type /prompt or /ask" aria-describedby="command-help" autoComplete="off" />
      <button type="button" className="button small" onClick={showPrompt} title="A writing prompt"><Icon name="pen" /> Prompt</button>
      <button type="button" className="button small primary" onClick={() => ask(command.kind === 'ask' ? command.question : command.kind === 'search' ? command.query : '')}
        disabled={!hasModel || (command.kind === 'search' && !command.query) || panel?.kind === 'asking'} title={hasModel ? 'Ask your local model about your journal' : 'Connect a model in Settings first'}>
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
    {panel?.kind === 'asking' && <section className="command-panel" aria-live="polite"><p className="muted">Asking your model about “{panel.question}”…</p></section>}
    {panel?.kind === 'error' && <section className="command-panel" role="alert">
      <div className="panel-head"><span className="eyebrow">Ask AI</span><button className="icon-button" aria-label="Close" onClick={() => setPanel(null)}><Icon name="close" /></button></div>
      <p className="notice error">{panel.message}</p>
      {!hasModel && <button className="link-button" onClick={() => app.go('settings')}>Open Settings</button>}
    </section>}
    {panel?.kind === 'answer' && <section className="command-panel answer-panel" aria-label="AI answer">
      <div className="panel-head"><span className="eyebrow">Ask AI · {panel.modelUsed}</span><button className="icon-button" aria-label="Close" onClick={() => setPanel(null)}><Icon name="close" /></button></div>
      <p className="answer-question">{panel.question}</p>
      <Markdown text={panel.answer} className="answer" />
      {panel.entries.length > 0 && <div className="answer-sources"><span className="eyebrow">From</span>
        {panel.entries.slice(0, 12).map(item => entryFor(item.id) && <button key={item.id} className="chip" onClick={() => app.openEntry(item.id)}>{formatDay(item.day, { weekday: false })}</button>)}
      </div>}
      <small>Answered by your own model from {panel.entries.length} matching entr{panel.entries.length === 1 ? 'y' : 'ies'}. Check important details in the entries themselves.</small>
    </section>}
  </div>;
}
