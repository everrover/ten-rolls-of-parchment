'use client';

import { useCallback, useRef, useState } from 'react';
import { Icon } from './ui.js';

/**
 * Instagram-style media: one square frame, swipe left/right (scroll-snap, so touch and trackpads work natively),
 * arrow buttons and dots on desktop, ←/→ when focused. Videos play inline with controls.
 */
export function Carousel({ media, onRemove, label = 'Post media' }) {
  const track = useRef(null);
  const [index, setIndex] = useState(0);
  const count = media.length;
  const go = useCallback(next => {
    const box = track.current;
    if (!box) return;
    const target = Math.max(0, Math.min(count - 1, next));
    box.scrollTo({ left: target * box.clientWidth, behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' });
  }, [count]);
  const onScroll = () => {
    const box = track.current;
    if (box) setIndex(Math.round(box.scrollLeft / Math.max(1, box.clientWidth)));
  };
  const onKey = event => {
    if (event.target.tagName === 'VIDEO') return;
    if (event.key === 'ArrowRight') { event.preventDefault(); go(index + 1); }
    if (event.key === 'ArrowLeft') { event.preventDefault(); go(index - 1); }
  };
  if (!count) return null;
  return <div className="carousel" role="region" aria-roledescription="carousel" aria-label={label}>
    <div className="carousel-track" ref={track} onScroll={onScroll} onKeyDown={onKey} tabIndex={0} aria-live="polite">
      {media.map((item, position) => <figure key={item.id} className="carousel-slide" aria-roledescription="slide" aria-label={`${position + 1} of ${count}`}>
        {item.type === 'photo'
          ? <img src={`/api/media/${item.id}`} alt="" loading="lazy" draggable={false} />
          : <video src={`/api/media/${item.id}`} controls playsInline preload="metadata" />}
        {onRemove && <button className="icon-button media-remove" aria-label={item.type === 'photo' ? 'Remove photo' : 'Remove video'} onClick={() => onRemove(item)}><Icon name="close" /></button>}
      </figure>)}
    </div>
    {count > 1 && <>
      <button className="carousel-arrow prev" onClick={() => go(index - 1)} disabled={index === 0} aria-label="Previous"><Icon name="left" /></button>
      <button className="carousel-arrow next" onClick={() => go(index + 1)} disabled={index === count - 1} aria-label="Next"><Icon name="right" /></button>
      <div className="carousel-dots" aria-hidden="true">{media.map((item, position) => <i key={item.id} className={position === index ? 'on' : ''} />)}</div>
      <span className="carousel-count" aria-hidden="true">{index + 1}/{count}</span>
    </>}
  </div>;
}
