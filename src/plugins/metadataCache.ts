import { pluginCommand, type InstalledPlugin } from './client';

// Only provider metadata is cached. Playback URLs and sessions are always resolved live.
const TTL = 5 * 60_000, STALE_TTL = 24 * 60 * 60_000, LIMIT = 128;
const PERSIST_MAX_BYTES = 16 * 1024 * 1024;
const DB_NAME = 'hghub-metadata-swr-v1', STORE_NAME = 'entries';
const methods = new Set([
  'media.getDetail',
  'media.listEpisodes',
  'catalog.getCategories',
  'catalog.getFilters',
  'catalog.list',
  'home.getSections',
  'home.listSection',
  'feed.list',
]);

type Entry = { expires: number; value?: unknown; pending?: Promise<unknown>; requestId?: string };
type PersistedRecord = { k: string; v: unknown; bytes: number; at: number };

const entries = new Map<string, Entry>();
let dbPromise: Promise<IDBDatabase | null> | null = null;
let lastPruneAt = 0;
let cacheGeneration = 0;

function key(plugin: InstalledPlugin, method: string, args: Record<string, unknown>) {
  return JSON.stringify([plugin.meta.id, plugin.revision, plugin.endpoint?.url, method, args]);
}

function stableKey(plugin: InstalledPlugin, method: string, args: Record<string, unknown>) {
  return JSON.stringify([plugin.meta.id, plugin.meta.version, plugin.endpoint?.url || '', method, args]);
}

function openDb(): Promise<IDBDatabase | null> {
  if (typeof indexedDB === 'undefined') return Promise.resolve(null);
  if (!dbPromise) {
    dbPromise = new Promise(resolve => {
      try {
        const req = indexedDB.open(DB_NAME, 1);
        req.onupgradeneeded = () => {
          const db = req.result;
          if (!db.objectStoreNames.contains(STORE_NAME)) {
            db.createObjectStore(STORE_NAME, { keyPath: 'k' });
          }
        };
        req.onsuccess = () => resolve(req.result);
        req.onerror = () => resolve(null);
      } catch {
        resolve(null);
      }
    });
  }
  return dbPromise;
}

async function idbGet<T>(k: string): Promise<T | undefined> {
  const db = await openDb();
  if (!db) return undefined;
  return new Promise(resolve => {
    try {
      const tx = db.transaction(STORE_NAME, 'readonly');
      const req = tx.objectStore(STORE_NAME).get(k);
      req.onsuccess = () => {
        const rec = req.result as PersistedRecord | undefined;
        if (!rec || Date.now() - rec.at > STALE_TTL) resolve(undefined);
        else resolve(rec.v as T);
      };
      req.onerror = () => resolve(undefined);
    } catch {
      resolve(undefined);
    }
  });
}

function idbPut(k: string, value: unknown, expectedGeneration = cacheGeneration) {
  let bytes = 0;
  try {
    bytes = JSON.stringify(value).length * 2;
  } catch {
    return;
  }
  if (bytes <= 0 || bytes > 2 * 1024 * 1024) return;
  void openDb().then(db => {
    if (!db || expectedGeneration !== cacheGeneration) return;
    try {
      const tx = db.transaction(STORE_NAME, 'readwrite');
      tx.objectStore(STORE_NAME).put({ k, v: value, bytes, at: Date.now() } satisfies PersistedRecord);
    } catch { /* ignore quota or private mode failures */ }
    if (Date.now() - lastPruneAt > 60_000) {
      lastPruneAt = Date.now();
      void pruneIdb(db);
    }
  });
}

async function pruneIdb(db: IDBDatabase) {
  try {
    const now = Date.now();
    const live: Array<{ k: string; bytes: number; at: number }> = [];
    const toDelete: string[] = [];
    // Stream records one-by-one via cursor instead of loading up to 16 MiB into RAM at once.
    await new Promise<void>(resolve => {
      const tx = db.transaction(STORE_NAME, 'readonly');
      const req = tx.objectStore(STORE_NAME).openCursor();
      req.onsuccess = () => {
        const cursor = req.result;
        if (!cursor) { resolve(); return; }
        const rec = cursor.value as PersistedRecord | undefined;
        const k = String(cursor.key);
        const at = rec?.at || 0;
        const bytes = rec?.bytes || 0;
        if (!rec || now - at > STALE_TTL) toDelete.push(k);
        else live.push({ k, bytes, at });
        cursor.continue();
      };
      req.onerror = () => resolve();
    });
    let total = live.reduce((sum, r) => sum + r.bytes, 0);
    if (total > PERSIST_MAX_BYTES) {
      live.sort((a, b) => a.at - b.at);
      const target = Math.floor(PERSIST_MAX_BYTES * 0.8);
      for (const rec of live) {
        if (total <= target) break;
        toDelete.push(rec.k);
        total -= rec.bytes;
      }
    }
    if (toDelete.length) {
      const tx = db.transaction(STORE_NAME, 'readwrite');
      const store = tx.objectStore(STORE_NAME);
      for (const k of toDelete) store.delete(k);
    }
  } catch { /* ignore */ }
}

function idbClear() {
  void openDb().then(db => {
    if (!db) return;
    try {
      db.transaction(STORE_NAME, 'readwrite').objectStore(STORE_NAME).clear();
    } catch { /* ignore */ }
  });
}

function trim() {
  while (entries.size > LIMIT) {
    const id = entries.keys().next().value!, entry = entries.get(id)!;
    if (entry.requestId) void pluginCommand('cancel', { requestId: entry.requestId }).catch(() => {});
    entries.delete(id);
  }
}

export function getMetadataCacheGeneration(): number {
  return cacheGeneration;
}

export function clearMetadataCache() {
  cacheGeneration++;
  for (const entry of entries.values()) if (entry.requestId) void pluginCommand('cancel', { requestId: entry.requestId }).catch(() => {});
  entries.clear();
  idbClear();
}

export function peekMetadata<T>(plugin: InstalledPlugin, method: string, args: Record<string, unknown>): T | undefined {
  const id = key(plugin, method, args), entry = entries.get(id);
  if (!entry || entry.expires <= Date.now()) { entries.delete(id); return undefined; }
  entries.delete(id); entries.set(id, entry);
  return entry.value as T | undefined;
}

/** Update the in-memory hot cache only (never writes to IndexedDB or refreshes stale IDB TTL). */
export function storeMetadata(
  plugin: InstalledPlugin,
  method: string,
  args: Record<string, unknown>,
  value: unknown,
  expectedGen?: number,
) {
  if (expectedGen !== undefined && expectedGen !== cacheGeneration) return;
  const id = key(plugin, method, args);
  entries.delete(id); entries.set(id, { value, expires: Date.now() + TTL }); trim();
}

export async function readMetadata<T>(plugin: InstalledPlugin, method: string, args: Record<string, unknown>, refresh = false, notifyAuth = true): Promise<T> {
  if (!methods.has(method)) throw new Error('This method cannot be cached: ' + method);
  const id = key(plugin, method, args);
  if (!refresh) {
    const value = peekMetadata<T>(plugin, method, args);
    if (value !== undefined) return value;
    const pending = entries.get(id)?.pending;
    if (pending) return pending as Promise<T>;
  }
  const gen = cacheGeneration;
  const entry: Entry = { expires: Date.now() + TTL, requestId: crypto.randomUUID() };
  // A shared read survives route changes; its result may only update a live consumer
  // and must never write back to IndexedDB after clearMetadataCache() bumps cacheGeneration.
  entry.pending = pluginCommand<T>('call', { id: plugin.meta.id, method, args, requestId: entry.requestId }, { notifyAuth }).then(value => {
    if (gen !== cacheGeneration) {
      throw { code: 'CANCELLED', message: '缓存已清理' };
    }
    if (entries.get(id) === entry) {
      entry.value = value; entry.expires = Date.now() + TTL; delete entry.pending; delete entry.requestId;
      idbPut(stableKey(plugin, method, args), value, gen);
    }
    return value;
  }, error => { if (entries.get(id) === entry) entries.delete(id); throw error; });
  entries.set(id, entry); trim();
  return entry.pending as Promise<T>;
}

/**
 * Stale-While-Revalidate metadata read:
 * - Fresh in-memory hit -> immediate return.
 * - Persistent IndexedDB hit -> returns stale snapshot in ~5ms while silently revalidating
 *   in the background and invoking `onUpdate(fresh)` if the data changed.
 * - Miss or explicit `refresh` -> live network fetch, persisted back to IndexedDB.
 */
export async function readMetadataSWR<T>(
  plugin: InstalledPlugin,
  method: string,
  args: Record<string, unknown>,
  onUpdate?: (fresh: T) => void,
  refresh = false,
  notifyAuth = true,
): Promise<T> {
  if (!methods.has(method)) throw new Error('This method cannot be cached: ' + method);
  const gen = cacheGeneration;
  if (!refresh) {
    const mem = peekMetadata<T>(plugin, method, args);
    if (mem !== undefined) return mem;
    const stale = await idbGet<T>(stableKey(plugin, method, args));
    if (gen !== cacheGeneration) {
      return readMetadata<T>(plugin, method, args, true, notifyAuth);
    }
    if (stale !== undefined) {
      const staleJson = (() => { try { return JSON.stringify(stale); } catch { return ''; } })();
      const id = key(plugin, method, args);
      const pending = entries.get(id)?.pending as Promise<T> | undefined;
      const reval = pending ?? readMetadata<T>(plugin, method, args, true, false);
      void reval.then(fresh => {
        if (!onUpdate || gen !== cacheGeneration) return;
        const freshJson = (() => { try { return JSON.stringify(fresh); } catch { return ''; } })();
        if (!staleJson || freshJson !== staleJson) onUpdate(fresh);
      }).catch(() => {});
      return stale;
    }
  }
  return readMetadata<T>(plugin, method, args, refresh, notifyAuth);
}
