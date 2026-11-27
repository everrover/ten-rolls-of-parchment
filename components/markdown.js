'use client';

import { useMemo } from 'react';
import { marked } from 'marked';
import DOMPurify from 'dompurify';
import { HASHTAG } from '../lib/domain.js';

let hooked = false;
function sanitize(html) {
  if (!hooked) {
    // Links open in a new tab without leaking the journal page; only http(s) and mailto survive.
    DOMPurify.addHook('afterSanitizeAttributes', node => {
      if (node.tagName === 'A') {
        const href = node.getAttribute('href') || '';
        if (!/^(https?:|mailto:)/i.test(href)) node.removeAttribute('href');
        node.setAttribute('target', '_blank'); node.setAttribute('rel', 'noopener noreferrer');
      }
    });
    hooked = true;
  }
  const fragment = DOMPurify.sanitize(html, { FORBID_TAGS: ['style', 'img', 'iframe', 'form', 'input'], FORBID_ATTR: ['style'], RETURN_DOM_FRAGMENT: true });
  highlightTags(fragment);
  const box = document.createElement('div');
  box.append(fragment);
  return box.innerHTML;
}

/** Wraps inline #hashtags (outside code and links) so they read as tags, like in the editor. */
function highlightTags(root) {
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
  const nodes = [];
  while (walker.nextNode()) if (!walker.currentNode.parentElement?.closest('code, pre, a')) nodes.push(walker.currentNode);
  for (const node of nodes) {
    const text = node.nodeValue, matches = [...text.matchAll(HASHTAG)];
    if (!matches.length) continue;
    const pieces = document.createDocumentFragment();
    let last = 0;
    for (const match of matches) {
      pieces.append(text.slice(last, match.index));
      const mark = document.createElement('span'); mark.className = 'hashtag'; mark.textContent = match[0];
      pieces.append(mark);
      last = match.index + match[0].length;
    }
    pieces.append(text.slice(last));
    node.replaceWith(pieces);
  }
}

export function Markdown({ text, className = '' }) {
  const html = useMemo(() => sanitize(marked.parse(text || '', { gfm: true, breaks: true })), [text]);
  return <div className={`markdown ${className}`.trim()} dangerouslySetInnerHTML={{ __html: html }} />;
}
