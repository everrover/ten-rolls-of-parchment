// AI-drafted posts for sharing a short entry. Mirrored by ios/ERsLog/Services/Share.swift.
import { moodOf, formatDay, mediaSummary, charCount, plainText } from '../lib/domain.js';

export const PLATFORMS = {
  instagram: { label: 'Instagram', system: 'shareInstagramSystem', prompt: 'shareInstagramPrompt', limit: 2200 },
  twitter: { label: 'X (Twitter)', system: 'shareTwitterSystem', prompt: 'shareTwitterPrompt', limit: 280 },
};

/** Fills {{text}}, {{mood}}, {{tags}}, {{date}} and {{media}}. The note is always included, even if {{text}} was removed. */
export function sharePrompt(entry, platform, settings) {
  const config = PLATFORMS[platform];
  if (!config) throw Object.assign(new Error('Choose Instagram or X.'), { status: 400 });
  const values = {
    text: plainText(entry.body), // Markdown markers would otherwise end up in the post
    mood: moodOf(entry.mood)?.label.toLowerCase() || 'not given',
    tags: entry.tags.length ? entry.tags.map(tag => `#${tag}`).join(' ') : 'none',
    date: formatDay(entry.day, { weekday: true, year: false }),
    media: mediaSummary(entry.media),
  };
  const template = settings[config.prompt];
  let prompt = template.replace(/\{\{(text|mood|tags|date|media)\}\}/g, (_, key) => values[key]);
  if (!template.includes('{{text}}')) prompt += `\n\nNote:\n${values.text}`;
  return { system: settings[config.system], prompt };
}

/** Removes wrapping quotes/labels models like to add. */
export function cleanDraft(text) {
  let draft = String(text).trim().replace(/^(caption|post|tweet)\s*:\s*/i, '');
  if (/^["“'].*["”']$/s.test(draft)) draft = draft.slice(1, -1).trim();
  return draft;
}
export const overLimit = (platform, text) => charCount(text) > PLATFORMS[platform].limit;
