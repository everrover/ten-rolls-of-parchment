// Settings stored in SQLite (`meta.settings`). Theme and accent are per device (localStorage), not here.
// AI prompts are mirrored in ios/ERsLog/Core/Models.swift (AskPrompts, SharePrompts); keep them identical.
export const SHARE_PLATFORMS = ['instagram', 'twitter'];
export const SHARE_PLACEHOLDERS = ['text', 'mood', 'tags', 'date', 'media'];
export const DEFAULT_SHARE_PROMPTS = {
  shareInstagramSystem: 'You turn short notes from a person\'s private journal into Instagram captions. Keep their voice: first person, honest, warm. Never invent events, people, places or feelings that are not in the note. Reply with the caption only, without quotation marks or explanations.',
  shareInstagramPrompt: 'Write an Instagram caption for this journal note.\n- 1 to 3 short lines, at most 2 emoji.\n- Then a blank line and 3 to 6 relevant hashtags. Prefer these if they fit: {{tags}}\n- The post shows {{media}}.\n\nNote from {{date}} (mood: {{mood}}):\n{{text}}',
  shareTwitterSystem: 'You turn short notes from a person\'s private journal into posts for X (Twitter). Keep their voice: first person and natural. Never invent details that are not in the note. Reply with the post text only, without quotation marks or explanations.',
  shareTwitterPrompt: 'Rewrite this journal note as one post for X.\n- Hard limit: 280 characters including hashtags.\n- At most 2 hashtags, only if they fit naturally. Candidates: {{tags}}\n- No emoji unless the note uses them.\n\nNote from {{date}} (mood: {{mood}}):\n{{text}}',
};
/** "Ask AI" in the search bar: answers questions about your own entries. Mirrored by AskPrompts in Models.swift. */
export const DEFAULT_ASK_PROMPTS = {
  askSystem: 'You are a thoughtful companion reading a person\'s private journal. Answer their question using only the journal entries provided. Mention the dates of the entries you rely on. If the entries do not answer the question, say so plainly. Be concise and kind; never invent events.',
};
export const AI_PROMPT_KEYS = [...Object.keys(DEFAULT_ASK_PROMPTS), ...Object.keys(DEFAULT_SHARE_PROMPTS)];
/** The daily word goal is one of these. */
export const GOAL_OPTIONS = [250, 320, 640, 1000];
export const DEFAULT_SETTINGS = {
  // Local AI connection: used by Ask AI (search bar) and by share drafts, only when you ask.
  modelUrl: '',
  modelToken: '',
  modelId: '',
  // Writing
  dailyGoal: 250,
  ...DEFAULT_ASK_PROMPTS,
  ...DEFAULT_SHARE_PROMPTS,
};
export const SECRET_FIELDS = ['modelToken'];
export const PORTABLE_FIELDS = ['modelUrl', 'modelId', 'dailyGoal', ...AI_PROMPT_KEYS];
/** Settings as stored, with retired keys dropped and a goal outside the options reset to the default. */
export function normalizeSettings(stored = {}) {
  const settings = { ...DEFAULT_SETTINGS };
  for (const key of Object.keys(DEFAULT_SETTINGS)) if (stored[key] !== undefined) settings[key] = stored[key];
  if (!GOAL_OPTIONS.includes(settings.dailyGoal)) settings.dailyGoal = DEFAULT_SETTINGS.dailyGoal;
  return settings;
}

export function validateSettings(input) {
  const out = {};
  const fail = message => { throw Object.assign(new Error(message), { status: 400 }); };
  for (const key of ['modelUrl', 'modelToken', 'modelId']) if (input[key] !== undefined) {
    if (typeof input[key] !== 'string' || input[key].length > (key === 'modelUrl' ? 2000 : 500)) fail(`${key} must be short text.`);
    out[key] = input[key].trim();
  }
  for (const key of AI_PROMPT_KEYS) if (input[key] !== undefined) {
    if (typeof input[key] !== 'string' || input[key].length > 4000) fail('AI prompts can be at most 4,000 characters.');
    if (!input[key].trim()) fail('AI prompts cannot be empty. Use Restore defaults instead.');
    out[key] = input[key];
  }
  if (input.dailyGoal !== undefined) {
    if (!GOAL_OPTIONS.includes(input.dailyGoal)) fail(`Daily goal must be one of ${GOAL_OPTIONS.join(', ')} words.`);
    out.dailyGoal = input.dailyGoal;
  }
  return out;
}
/** Settings as sent to the browser: secrets are masked. */
export const publicSettings = settings => ({ ...settings, modelToken: '', hasModelToken: !!settings.modelToken });
