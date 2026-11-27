// "Ask AI" from the search bar: answers a question about your own entries with your local model.
// Pure helpers, mirrored by ios/ERsLog/Services/Ask.swift. Nothing is sent until you press Ask.
import { normalize, caption, formatDay, moodOf, compareEntries } from '../lib/domain.js';

const STOP = new Set(['the', 'and', 'for', 'are', 'was', 'were', 'what', 'when', 'where', 'which', 'who', 'why', 'how', 'did', 'does', 'have', 'has',
  'had', 'with', 'about', 'from', 'that', 'this', 'there', 'they', 'them', 'you', 'your', 'can', 'could', 'would', 'should', 'into', 'than', 'then',
  'been', 'being', 'any', 'all', 'most', 'more', 'much', 'many', 'some', 'tell', 'show', 'give', 'find', 'list', 'write', 'wrote', 'journal', 'entries', 'entry']);
export const ASK_BUDGET = 8000;      // characters of journal text for a server model
export const ASK_ENTRY_LIMIT = 1200; // characters per entry

/** Meaningful words of a question (3+ letters, no stop words) plus any #tags. */
export function askTerms(question) {
  return [...new Set(normalize(question).split(/[^\p{L}\p{N}#_-]+/u).filter(word => word.length >= 3 && !STOP.has(word.replace(/^#/, ''))))];
}

/** Entries that best match the question (most matching terms, then newest); with no matches, the newest entries. */
export function selectAskEntries(entries, question, budget = ASK_BUDGET) {
  const live = entries.filter(entry => !entry.archived && entry.body.trim());
  const terms = askTerms(question);
  const scored = live.map(entry => {
    const text = normalize(`${entry.body} ${entry.tags.map(tag => `#${tag}`).join(' ')}`);
    return { entry, score: terms.reduce((sum, term) => sum + (text.includes(term) ? 1 : 0), 0) };
  });
  const matching = scored.filter(item => item.score > 0);
  const ranked = (matching.length ? matching : scored).sort((a, b) => b.score - a.score || compareEntries(a.entry, b.entry));
  const chosen = [];
  let used = 0;
  for (const { entry } of ranked) {
    const text = excerptFor(entry);
    if (used + text.length > budget && chosen.length) break;
    chosen.push(entry); used += text.length;
  }
  return chosen.sort(compareEntries);
}

function excerptFor(entry) {
  const text = caption(entry.body, ASK_ENTRY_LIMIT);
  return text.more ? `${text.text}…` : text.text;
}

export function askPrompt(selected, question) {
  const blocks = selected.map(entry => {
    const mood = moodOf(entry.mood);
    return `[${formatDay(entry.day)}${mood ? ` · mood: ${mood.label.toLowerCase()}` : ''}]\n${excerptFor(entry)}`;
  });
  return `Journal entries (newest first):\n\n${blocks.join('\n\n---\n\n') || '(no entries yet)'}\n\nQuestion: ${question.trim()}`;
}
