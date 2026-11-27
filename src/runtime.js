import { createApi } from './api.js';
import { Store } from './store.js';

// One API (and one SQLite connection) per server process. ERSLOG_MEMORY=1 uses a throwaway in-memory database.
const key = Symbol.for('ers-log.runtime');
export function getApi() {
  if (!globalThis[key]) globalThis[key] = createApi({ store: new Store(process.env.ERSLOG_MEMORY === '1' ? ':memory:' : undefined) });
  return globalThis[key];
}
export const handleRoute = request => getApi()(request);
