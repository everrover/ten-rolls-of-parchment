'use client';

import { useMemo, useState } from 'react';
import { Icon } from './ui.js';
import { formatDay, formatMonth, heatmapWeeks, lastDays, monthWeeks, addMonths, weekdayShort, writingLevel } from '../lib/domain.js';

/** Stats tab: the numbers, then the streak card (last 7 days, expandable to month and year). */
export function StatsView({ app }) {
  const { stats } = app, goal = app.settings?.dailyGoal || 0;
  const met = goal ? stats.todayWords >= goal : stats.todayWords > 0;
  const openDay = day => app.showDay(day);
  return <div className="page narrow-wide">
    <header className="page-head"><div><h1>Stats</h1><p className="muted">{app.journal?.title}</p></div></header>
    <section className="summary" aria-label="Writing summary">
      <div className="stat"><span className="eyebrow">Entries</span><strong>{stats.entries.toLocaleString()}</strong></div>
      <div className="stat"><span className="eyebrow">Words</span><strong>{stats.words.toLocaleString()}</strong></div>
      <div className="stat"><span className="eyebrow">Streak</span><strong><Icon name="flame" /> {stats.streak}</strong><small>best {stats.longest}</small></div>
      <div className="stat"><span className="eyebrow">Today</span><strong aria-label={met ? 'Goal met' : 'Goal not met yet'}>{met ? '✅' : '❌'}</strong><small>{stats.todayWords.toLocaleString()}{goal ? ` / ${goal.toLocaleString()}` : ''} words</small></div>
    </section>
    <StreakCard app={app} onDay={openDay} />
  </div>;
}

const level = (app, day) => writingLevel(app.stats.days[day] || 0, app.settings?.dailyGoal || 0);
const title = (app, day) => `${formatDay(day)} · ${(app.stats.days[day] || 0).toLocaleString()} words`;

function StreakCard({ app, onDay }) {
  const [expanded, setExpanded] = useState(false);
  const [view, setView] = useState('week');
  const [month, setMonth] = useState(app.today);
  const shown = expanded ? view : 'week';
  return <section className="panel streak-card" aria-labelledby="streak-title">
    <div className="streak-head">
      <h2 id="streak-title"><Icon name="flame" /> {app.stats.streak} day{app.stats.streak === 1 ? '' : 's'} in a row <span className="muted">· best {app.stats.longest}</span></h2>
      <button className="button small" aria-expanded={expanded} onClick={() => setExpanded(value => !value)}>{expanded ? 'Collapse' : 'Expand'} <Icon name={expanded ? 'up' : 'down'} /></button>
    </div>
    {expanded && <div className="segmented" role="tablist" aria-label="Range">
      {[['week', 'Week'], ['month', 'Month'], ['year', 'Year']].map(([id, label]) => <button key={id} role="tab" aria-selected={view === id} className={view === id ? 'on' : ''} onClick={() => setView(id)}>{label}</button>)}
    </div>}
    {shown === 'week' && <WeekStrip app={app} onDay={onDay} />}
    {shown === 'month' && <MonthGrid app={app} month={month} setMonth={setMonth} onDay={onDay} />}
    {shown === 'year' && <YearMap app={app} onDay={onDay} />}
    <div className="legend-row"><span className="legend" aria-hidden="true">less <i className="lvl-none" /><i className="lvl-some" /><i className="lvl-partial" /><i className="lvl-all" /> more</span>
      <small>Stronger colour means closer to your daily goal. Select a day to see its entries.</small></div>
  </section>;
}

function WeekStrip({ app, onDay }) {
  const days = useMemo(() => lastDays(app.today, 7), [app.today]);
  return <div className="week-strip" role="list" aria-label="Last seven days">
    {days.map(day => <button key={day} role="listitem" className={`week-day ${day === app.today ? 'today' : ''}`} onClick={() => onDay(day)} title={title(app, day)} aria-label={title(app, day)}>
      <span className="eyebrow">{weekdayShort(day)}</span>
      <i className={`week-cell lvl-${level(app, day)}`} />
      <span className="week-words">{(app.stats.days[day] || 0).toLocaleString()}</span>
    </button>)}
  </div>;
}

function MonthGrid({ app, month, setMonth, onDay }) {
  const weeks = useMemo(() => monthWeeks(month), [month]);
  const isCurrent = month.slice(0, 7) >= app.today.slice(0, 7);
  return <div className="month-view">
    <div className="month-nav">
      <button className="icon-button" onClick={() => setMonth(addMonths(month, -1))} aria-label="Previous month"><Icon name="left" /></button>
      <strong>{formatMonth(month.slice(0, 7))}</strong>
      <button className="icon-button" onClick={() => setMonth(addMonths(month, 1))} disabled={isCurrent} aria-label="Next month"><Icon name="right" /></button>
    </div>
    <div className="month-grid" role="grid" aria-label={formatMonth(month.slice(0, 7))}>
      {['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'].map(name => <span key={name} className="eyebrow month-head" role="columnheader">{name}</span>)}
      {weeks.flat().map((day, index) => day
        ? <button key={day} role="gridcell" className={`month-cell lvl-${level(app, day)} ${day === app.today ? 'today' : ''}`} disabled={day > app.today} onClick={() => onDay(day)} title={title(app, day)} aria-label={title(app, day)}>{Number(day.slice(8))}</button>
        : <span key={`blank-${index}`} className="month-cell blank" />)}
    </div>
  </div>;
}

function YearMap({ app, onDay }) {
  const weeks = useMemo(() => heatmapWeeks(app.today), [app.today]);
  return <div className="heatmap" role="grid" aria-label="Writing over the past year" tabIndex={0} ref={node => { if (node && !node.dataset.scrolled) { node.scrollLeft = node.scrollWidth; node.dataset.scrolled = '1'; } }}>
    {weeks.map((week, column) => <div key={column} className="heat-col" role="row">
      {week.map((day, row) => day
        ? <button key={row} role="gridcell" className={`heat lvl-${level(app, day)} ${day === app.today ? 'today' : ''}`} title={title(app, day)} aria-label={title(app, day)} onClick={() => onDay(day)} tabIndex={-1} />
        : <span key={row} className="heat blank" />)}
    </div>)}
  </div>;
}
