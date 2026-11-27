// Thin fetch wrapper. Errors carry the server's own message.
async function request(method, path, data) {
  const options = { method, headers: {} };
  if (data instanceof Blob || data instanceof ArrayBuffer) { options.body = data; options.headers['Content-Type'] = data.type || 'application/octet-stream'; }
  else if (data !== undefined) { options.body = JSON.stringify(data); options.headers['Content-Type'] = 'application/json'; }
  let response;
  try { response = await fetch(path, options); } catch { throw new Error('The local server is not responding. Is the app still running?'); }
  if (response.status === 204) return null;
  let body = null;
  try { body = await response.json(); } catch { /* empty */ }
  if (!response.ok) throw new Error(body?.error || `Request failed (HTTP ${response.status}).`);
  return body;
}
export const api = {
  get: path => request('GET', path),
  post: (path, data) => request('POST', path, data ?? {}),
  patch: (path, data) => request('PATCH', path, data),
  del: path => request('DELETE', path),
  upload: (path, file) => request('POST', path, file),
};
