'use client';

import { useEffect, useState } from 'react';

export const APP_NAME = 'ERs Log';

// A rolled parchment with a quill writing its last line. 24-unit paths, lines and curves only, so ios/ERsLog/UI/Brand.swift
// draws exactly the same glyph. currentColor lets the tile follow the theme and accent.
export const BRAND_PATHS = {
  rolls: ['M5.3 3H15.5C16.5 3 17.3 3.8 17.3 4.8C17.3 5.8 16.5 6.6 15.5 6.6H5.3C4.3 6.6 3.5 5.8 3.5 4.8C3.5 3.8 4.3 3 5.3 3Z',
    'M5.3 17.6H14.5C15.5 17.6 16.3 18.4 16.3 19.4C16.3 20.4 15.5 21.2 14.5 21.2H5.3C4.3 21.2 3.5 20.4 3.5 19.4C3.5 18.4 4.3 17.6 5.3 17.6Z'],
  sheet: ['M5.3 6.6V17.6', 'M15.5 6.6V11.4', 'M8 9.6H13', 'M8 12.4H11.8'],
  vane: 'M21.6 7C18.4 7.3 15.9 9.8 15.4 13.2C18.5 12.8 21 10.4 21.6 7Z',
  shaft: 'M19.3 9.6L13.6 16.4',
  ink: 'M8 15.2H11.4',
};

export function BrandIcon({ className = '' }) {
  return <svg className={`brand-icon ${className}`.trim()} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" focusable="false">
    <g className="pr-scroll">{[...BRAND_PATHS.rolls, ...BRAND_PATHS.sheet].map(d => <path key={d} d={d} />)}</g>
    <g className="pr-quill"><path d={BRAND_PATHS.vane} fill="currentColor" strokeWidth="1.1" /><path d={BRAND_PATHS.shaft} /></g>
    <path className="pr-ink" d={BRAND_PATHS.ink} pathLength="1" />
  </svg>;
}

// Opening animation: the scroll unrolls, the quill writes a line, the name rises, then the overlay fades.
// It never blocks input (pointer-events: none) and is skipped under prefers-reduced-motion.
export function Splash() {
  const [phase, setPhase] = useState('in');
  useEffect(() => {
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) { setPhase('done'); return undefined; }
    const out = setTimeout(() => setPhase('out'), 1500), done = setTimeout(() => setPhase('done'), 1950);
    return () => { clearTimeout(out); clearTimeout(done); };
  }, []);
  if (phase === 'done') return null;
  return <div className={`splash ${phase}`} aria-hidden="true"><div className="splash-inner"><span className="brand-symbol splash-mark"><BrandIcon className="animated" /></span><span className="splash-name">{APP_NAME}</span></div></div>;
}
