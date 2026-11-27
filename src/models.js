export function modelBaseUrl(value) {
  let url;
  try { url = new URL(value); } catch { throw new Error('Enter a valid model API base URL in Settings.'); }
  if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password || url.search || url.hash) throw new Error('Model URL must use HTTP or HTTPS without credentials, query, or fragment.');
  return url.href.replace(/\/$/, '');
}
async function call(settings, path, options, fetcher) {
  const base = modelBaseUrl(settings.modelUrl);
  if (!settings.modelToken) throw new Error('Add the model API token in Settings.');
  let response;
  try {
    response = await fetcher(`${base}${path}`, { ...options, redirect: 'error',
      // Standard Bearer auth (e.g. FastAPI servers) plus the legacy x-model-token header for older servers.
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${settings.modelToken}`, 'x-model-token': settings.modelToken }, signal: AbortSignal.timeout(120000) });
  } catch { throw new Error('Model API could not connect or timed out. Check the URL and local model server.'); }
  if (!response.ok) {
    // FastAPI-style servers explain failures in `detail` (e.g. "model 'x' is not downloaded"); show that when present.
    let detail = '';
    try { const body = await response.json(); if (typeof body?.detail === 'string') detail = body.detail.slice(0, 300); } catch { /* not JSON */ }
    if (response.status === 401 || response.status === 403) throw new Error(`Model server rejected the token (HTTP ${response.status})${detail ? `: ${detail}` : ''}. Check the token in Settings.`);
    throw new Error(detail ? `Model server: ${detail} (HTTP ${response.status}).` : `Model API returned HTTP ${response.status}. Check the URL, token, and model availability.`);
  }
  try { return await response.json(); } catch { throw new Error('Model API returned invalid JSON.'); }
}
// Reasoning models (e.g. DeepSeek-R1) wrap private chain-of-thought in <think> blocks; keep only the answer.
export const stripReasoning = text => text.replace(/<think>[\s\S]*?(<\/think>|$)/gi, '').trim();

const indexOf = model => Number.isFinite(model.index) ? model.index : Infinity;
const text = value => typeof value === 'string' ? value.slice(0, 1000) : typeof value === 'number' ? String(value) : undefined;
// Only display metadata is passed on; server paths, sources and options stay on the server side.
const describeModel = model => ({ id: model.id, name: text(model.name), index: Number.isFinite(model.index) ? model.index : undefined, purpose: text(model.purpose),
  label: text(model.label), quant: text(model.quant), size: text(model.size), notes: text(model.notes), maxContext: Number.isFinite(model.max_context) ? model.max_context : undefined,
  default: model.default === true, ready: model.downloaded !== false && model.available !== false,
  // Models that accept images (and possibly video) say so with `vision: true` (or `multimodal: true`).
  vision: model.vision === true || model.multimodal === true });

// Ready models (server default first, then by index) and models listed but not installed (by index).
export async function listModelCatalog(settings, fetcher = fetch) {
  const data = await call(settings, '/api/models', { method: 'GET' }, fetcher);
  const values = Array.isArray(data) ? data : data?.models;
  if (!Array.isArray(values)) throw new Error('Model API must return an array of models (or {models: [...]}).');
  const all = values.filter(model => model && typeof model.id === 'string').map(describeModel);
  return {
    models: all.filter(model => model.ready).sort((a, b) => (b.default === true) - (a.default === true) || indexOf(a) - indexOf(b)),
    unavailable: all.filter(model => !model.ready).sort((a, b) => indexOf(a) - indexOf(b)),
  };
}
// Automatic choice: the server's `default: true` model first, then the lowest index. Unavailable or undownloaded models are skipped.
export async function listModels(settings, fetcher = fetch) { return (await listModelCatalog(settings, fetcher)).models; }

// One tiny request so the user can compare speed and tone before choosing a model.
export async function testModel(settings, modelId, fetcher = fetch) {
  if (typeof modelId !== 'string' || !modelId || modelId.length > 200) throw new Error('Choose a model to test.');
  const started = Date.now();
  const data = await call(settings, '/api/complete', { method: 'POST', body: JSON.stringify({ model: modelId,
    system_prompt: 'You are a warm, concise journalling companion. Reply with one short sentence.',
    prompt: 'Suggest one gentle question to start a journal entry tonight.' }) }, fetcher);
  if (typeof data?.reply !== 'string') throw new Error('Model API returned no text in its reply field.');
  return { modelId, reply: stripReasoning(data.reply).slice(0, 600) || '(only hidden reasoning was returned)', ms: Date.now() - started };
}
/** The model that requests go to: the chosen one, else the server default. */
export async function resolveModel(settings, fetcher = fetch, modelId) {
  const models = await listModels(settings, fetcher);
  if (!models.length) throw new Error('No available models were returned by the model API.');
  const requested = modelId || settings.modelId;
  const model = requested ? models.find(item => item.id === requested) : models[0];
  if (!model) throw new Error('The selected model is unavailable. Refresh models in Settings and choose another.');
  return model;
}

/**
 * One completion: { system, prompt, media?, model? } -> { reply, modelUsed }. `media` ([{ type: mime, data: base64 }])
 * is sent only to models that list `vision: true`. Pass `model` (from resolveModel) to skip listing models again.
 */
export async function complete(settings, { system = '', prompt, modelId, media, model } = {}, fetcher = fetch) {
  if (typeof prompt !== 'string' || !prompt.trim()) throw new Error('Nothing to send to the model.');
  model ||= await resolveModel(settings, fetcher, modelId);
  const request = { model: model.id, system_prompt: system, prompt, ...(media?.length && model.vision ? { media } : {}) };
  const data = await call(settings, '/api/complete', { method: 'POST', body: JSON.stringify(request) }, fetcher);
  if (typeof data?.reply !== 'string' || !data.reply.trim()) throw new Error('Model API returned no text in its reply field.');
  if (data.reply.length > 150000) throw new Error('Model reply is too large.');
  const reply = stripReasoning(data.reply);
  if (!reply) throw new Error('Model reply contained only hidden reasoning. Try another model in Settings.');
  return { reply, modelUsed: model.id };
}
