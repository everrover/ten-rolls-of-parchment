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
/**
 * Summaries: AI notes for each entry (caption, tags and one description per photo or video), a summary for each finished
 * day, and a weekly summary posted to the feed. Mirrored by SummaryPrompts in Models.swift.
 */
export const DEFAULT_SUMMARY_PROMPTS = {
  noteSystem: 'You write private notes about one entry from a person\'s journal so it can be found and recalled later. Use only what the entry and the media descriptions say; never invent people, places or feelings. Reply in exactly this format:\nSummary: one or two plain sentences about what happened and how it felt.\nTags: 3 to 6 short lowercase topic words, separated by commas.',
  mediaSystem: 'You describe one photo or video from a person\'s private journal so it can be recalled later. In one or two plain sentences say what it shows: the setting, objects, activity, light and mood. Do not guess names or identities of people. Reply with the description only.',
  daySystem: 'You summarize one day of a person\'s private journal. Write two to four plain sentences in the second person ("You…") covering what happened, the mood, and any places or weather mentioned. Use only the material given; never invent events.',
  weekSystem: 'You write a short weekly summary of a person\'s private journal, shown to them in their own timeline. Write in the second person ("You…"), warm and plain, at most 90 words. Then add a line "Highlights:" followed by exactly three numbered items: the three most interesting moments of the week, each starting with its day. Use only the material given; never invent events.',
};
export const AI_PROMPT_KEYS = [...Object.keys(DEFAULT_ASK_PROMPTS), ...Object.keys(DEFAULT_SHARE_PROMPTS), ...Object.keys(DEFAULT_SUMMARY_PROMPTS)];
/** Characters of journal context for Ask AI; 0 = automatic (from the model's context size, else 8000). */
export const ASK_BUDGETS = [0, 2500, 4000, 8000, 16000, 32000];
/** The daily word goal is one of these. */
export const GOAL_OPTIONS = [250, 320, 640, 1000];
export const DEFAULT_SETTINGS = {
  // Local AI connection: used by Ask AI (search bar) and by share drafts, only when you ask.
  modelUrl: '',
  modelToken: '',
  modelId: '',
  // Writing
  dailyGoal: 250,
  // Summaries: run in the background while this is on and a model is available.
  autoSummaries: true,
  askBudget: 0,
  ...DEFAULT_ASK_PROMPTS,
  ...DEFAULT_SHARE_PROMPTS,
  ...DEFAULT_SUMMARY_PROMPTS,
};
export const SECRET_FIELDS = ['modelToken'];
export const PORTABLE_FIELDS = ['modelUrl', 'modelId', 'dailyGoal', 'autoSummaries', 'askBudget', ...AI_PROMPT_KEYS];
/** Settings as stored, with retired keys dropped and a goal outside the options reset to the default. */
export function normalizeSettings(stored = {}) {
  const settings = { ...DEFAULT_SETTINGS };
  for (const key of Object.keys(DEFAULT_SETTINGS)) if (stored[key] !== undefined) settings[key] = stored[key];
  if (!GOAL_OPTIONS.includes(settings.dailyGoal)) settings.dailyGoal = DEFAULT_SETTINGS.dailyGoal;
  if (typeof settings.autoSummaries !== 'boolean') settings.autoSummaries = DEFAULT_SETTINGS.autoSummaries;
  if (!ASK_BUDGETS.includes(settings.askBudget)) settings.askBudget = DEFAULT_SETTINGS.askBudget;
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
  if (input.autoSummaries !== undefined) {
    if (typeof input.autoSummaries !== 'boolean') fail('autoSummaries must be true or false.');
    out.autoSummaries = input.autoSummaries;
  }
  if (input.askBudget !== undefined) {
    if (!ASK_BUDGETS.includes(input.askBudget)) fail(`Ask AI context must be one of ${ASK_BUDGETS.join(', ')} characters.`);
    out.askBudget = input.askBudget;
  }
  return out;
}
/** Settings as sent to the browser: secrets are masked. */
export const publicSettings = settings => ({ ...settings, modelToken: '', hasModelToken: !!settings.modelToken });
