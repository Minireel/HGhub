import type { PreparedMedia } from './client';

export const DEFAULT_PREFETCH_TTL_MS = 10 * 60_000;
export const EXPIRY_SAFETY_MARGIN_MS = 5_000;
export const PREPARE_RETRY_DELAY_MS = 10_000;
export const RATE_LIMIT_FALLBACK_DELAY_MS = 60_000;
export const MAX_PREPARE_ATTEMPTS = 3;
export const MIN_REFRESH_INTERVAL_MS = 30_000;
export const PRELOAD_CACHE_TTL_MS = 120_000;
export const WARM_RETRY_DELAY_MS = 10_000;
export const MAX_WARM_FAILURES = 3;
export const MAX_WARM_SUCCESSES = 12;

/** Error codes from protocol 02 §8.2 that background speculative prefetch must not auto-retry. */
const NON_AUTO_RETRYABLE_PREPARE_CODES = new Set([
  'AUTH_REQUIRED',
  'AUTH_INVALID',
  'AUTH_EXPIRED',
  'NOT_FOUND',
  'CONTENT_LOCKED',
  'UPSTREAM_CHANGED',
  'INTERACTION_REQUIRED',
  'INVALID_ARGUMENT',
  'STORAGE_FULL',
  'UNSUPPORTED',
]);

export interface AdjacentEpisodes<T> {
  found: boolean;
  index: number;
  isLastLoaded: boolean;
  previous?: T;
  next?: T;
  canLoadNextPage: boolean;
}

/**
 * Adjacent episodes around currentId, distinguishing "not in loaded list" from
 * "at the end of the currently loaded page". Callers for prefetch, next-episode
 * controls, and auto-advance share `canLoadNextPage` so an unlisted episode
 * never pages forward into an unrelated slice.
 */
export function adjacentEpisodes<T extends { id: string }>(
  episodes: readonly T[] | undefined,
  currentId: string | undefined,
  options?: { hasNextPage?: boolean },
): AdjacentEpisodes<T> {
  if (!episodes || currentId === undefined) {
    return { found: false, index: -1, isLastLoaded: false, previous: undefined, next: undefined, canLoadNextPage: false };
  }
  const index = episodes.findIndex(episode => episode.id === currentId);
  if (index < 0) {
    return { found: false, index: -1, isLastLoaded: false, previous: undefined, next: undefined, canLoadNextPage: false };
  }
  const isLastLoaded = index === episodes.length - 1;
  return {
    found: true,
    index,
    isLastLoaded,
    previous: episodes[index - 1],
    next: episodes[index + 1],
    canLoadNextPage: isLastLoaded && Boolean(options?.hasNextPage),
  };
}

type FailurePolicy = { terminal: boolean; delayMs: number };

function classifyPrepareFailure(error: unknown): FailurePolicy {
  const failure = error && typeof error === 'object'
    ? (error as { code?: unknown; retryable?: unknown; retryAfterSec?: unknown })
    : undefined;
  if (failure?.retryable === false) {
    return { terminal: true, delayMs: Infinity };
  }
  const code = typeof failure?.code === 'string' ? failure.code : undefined;
  if (code !== undefined && NON_AUTO_RETRYABLE_PREPARE_CODES.has(code)) {
    return { terminal: true, delayMs: Infinity };
  }
  const rawRetryAfterSec = failure?.retryAfterSec;
  const retryAfterMs = typeof rawRetryAfterSec === 'number' && Number.isFinite(rawRetryAfterSec) && rawRetryAfterSec >= 0
    ? Math.ceil(rawRetryAfterSec * 1000)
    : undefined;
  if (code === 'RATE_LIMITED') {
    return {
      terminal: false,
      delayMs: retryAfterMs !== undefined ? Math.max(PREPARE_RETRY_DELAY_MS, retryAfterMs) : RATE_LIMIT_FALLBACK_DELAY_MS,
    };
  }
  return {
    terminal: false,
    delayMs: retryAfterMs !== undefined ? Math.max(PREPARE_RETRY_DELAY_MS, retryAfterMs) : PREPARE_RETRY_DELAY_MS,
  };
}

export type WarmResult = boolean | { warmed: boolean; ttlMs?: number };

type Entry = {
  key: string; requestId: string; result?: PreparedMedia; expires: number;
  status: 'pending' | 'ready' | 'failed' | 'expired';
  settledAt: number; retryAfter: number; refreshAfter: number;
  cancelled: boolean; claimed: boolean; released: boolean;
  promise: Promise<PreparedMedia | undefined>;
  params: Record<string, unknown>; warmAbort?: AbortController; warming?: Promise<void>;
  warmFailures: number; warmSuccesses: number; warmAfter: number;
  warmed: boolean; warmExpiresAt?: number; warmOrigins: number[];
};
export interface PreparationTransport {
  prepare: (params: Record<string, unknown>, requestId: string) => Promise<PreparedMedia>;
  cancel: (requestId: string) => void;
  release: (sessionId: string) => void;
  warm: (media: PreparedMedia, params: Record<string, unknown>, signal: AbortSignal) => Promise<WarmResult>;
  stopWarm: (sessionId: string) => void;
  activate: (sessionId: string) => Promise<unknown>;
}

/** One speculative episode, with ownership transferred (never copied) on selection. */
export class NextEpisode {
  private next?: Entry;
  private owned = new Set<Entry>();
  private keyFailures?: { key: string; attempts: number; nearEndRetried: boolean; terminal: boolean };
  private transport: PreparationTransport;
  private now: () => number;
  constructor(transport: PreparationTransport, now = Date.now) {
    this.transport = transport;
    this.now = now;
  }
  offer(key: string, params: Record<string, unknown>, nearEnd = false) {
    const now = this.now();
    const current = this.next;
    if (current?.key === key) {
      if (current.status === 'pending') return;
      if (current.status === 'ready') {
        if (current.expires > now + EXPIRY_SAFETY_MARGIN_MS) {
          this.warm(current, nearEnd);
          return;
        }
        this.disposeExpired(current);
        if (now < current.refreshAfter && (!nearEnd || now < current.settledAt + PREPARE_RETRY_DELAY_MS)) {
          return;
        }
      } else if (current.status === 'expired') {
        if (now < current.refreshAfter && (!nearEnd || now < current.settledAt + PREPARE_RETRY_DELAY_MS)) {
          return;
        }
      } else if (current.status === 'failed') {
        const failures = this.keyFailures?.key === key ? this.keyFailures : undefined;
        if (failures?.terminal || now < current.retryAfter) {
          return;
        }
        const attempts = failures?.attempts ?? 0;
        const canRetryRegular = attempts < MAX_PREPARE_ATTEMPTS;
        const canRetryNearEnd = nearEnd && !failures?.nearEndRetried;
        if (!canRetryRegular && !canRetryNearEnd) {
          return;
        }
        if (!canRetryRegular && failures) failures.nearEndRetried = true;
      }
      this.clearEntries();
    } else {
      this.clear();
    }
    this.start(key, params, now);
  }
  private start(key: string, params: Record<string, unknown>, startedAt: number) {
    const entry: Entry = {
      key, requestId: crypto.randomUUID(), expires: startedAt + DEFAULT_PREFETCH_TTL_MS,
      status: 'pending', settledAt: 0, retryAfter: 0, refreshAfter: 0,
      cancelled: false, claimed: false, released: false, params,
      warmFailures: 0, warmSuccesses: 0, warmAfter: -Infinity,
      warmed: false, warmExpiresAt: undefined, warmOrigins: [],
      promise: Promise.resolve(undefined),
    };
    this.next = entry; this.owned.add(entry);
    entry.promise = this.transport.prepare(params, entry.requestId).then(media => {
      if (entry.cancelled) {
        this.releaseSession(entry, media.sessionId);
        return undefined;
      }
      const settleNow = this.now();
      const rawExpires = media.playback?.expiresAt;
      const pluginExpires = typeof rawExpires === 'number' && Number.isFinite(rawExpires) ? rawExpires : Infinity;
      const expires = Math.min(settleNow + DEFAULT_PREFETCH_TTL_MS, pluginExpires);
      entry.settledAt = settleNow;
      entry.expires = expires;
      if (expires <= settleNow + EXPIRY_SAFETY_MARGIN_MS) {
        this.owned.delete(entry);
        this.releaseSession(entry, media.sessionId);
        this.recordFailure(entry, settleNow, { terminal: false, delayMs: PREPARE_RETRY_DELAY_MS });
        return undefined;
      }
      entry.result = media;
      entry.status = 'ready';
      entry.refreshAfter = settleNow + MIN_REFRESH_INTERVAL_MS;
      if (this.keyFailures?.key === key) this.keyFailures = undefined;
      this.warm(entry, false);
      return media;
    }, (error: unknown) => {
      if (entry.cancelled) return undefined;
      this.owned.delete(entry);
      this.recordFailure(entry, this.now(), classifyPrepareFailure(error));
      return undefined; // Speculative failures never open auth/selection UI.
    });
  }
  private recordFailure(entry: Entry, settleNow: number, policy: FailurePolicy) {
    entry.status = 'failed';
    entry.settledAt = settleNow;
    entry.retryAfter = policy.terminal ? Infinity : settleNow + policy.delayMs;
    if (entry.claimed) return;
    if (policy.terminal) {
      this.keyFailures = { key: entry.key, attempts: MAX_PREPARE_ATTEMPTS, nearEndRetried: true, terminal: true };
      return;
    }
    if (this.keyFailures?.key === entry.key) this.keyFailures.attempts++;
    else this.keyFailures = { key: entry.key, attempts: 1, nearEndRetried: false, terminal: false };
  }
  private releaseSession(entry: Entry, sessionId: string) {
    if (entry.released) return;
    entry.released = true;
    this.transport.release(sessionId);
  }
  private disposeExpired(entry: Entry) {
    entry.status = 'expired';
    entry.cancelled = true;
    entry.warmAbort?.abort();
    if (entry.result && !entry.released) {
      this.transport.stopWarm(entry.result.sessionId);
      this.releaseSession(entry, entry.result.sessionId);
    }
    this.owned.delete(entry);
  }
  private warm(entry: Entry, nearEnd: boolean) {
    const now = this.now();
    const needsRefresh = entry.warmed && nearEnd && entry.warmExpiresAt !== undefined && now >= entry.warmExpiresAt;
    if (!entry.result || entry.cancelled || entry.claimed || entry.warming ||
      (entry.warmed && !needsRefresh) ||
      entry.warmFailures >= MAX_WARM_FAILURES || entry.warmSuccesses >= MAX_WARM_SUCCESSES ||
      entry.warmAfter > now || entry.expires <= now + EXPIRY_SAFETY_MARGIN_MS) return;
    const startedAt = now;
    const abort = new AbortController(); entry.warmAbort = abort;
    let outcomeKind: 'ok' | 'expired' | 'failed' = 'failed';
    entry.warming = this.transport.warm(entry.result, entry.params, abort.signal).then(outcome => {
      if (abort.signal.aborted) return;
      const settleNow = this.now();
      const ok = typeof outcome === 'boolean' ? outcome : outcome.warmed;
      const rawTtl = typeof outcome === 'boolean' ? undefined : outcome.ttlMs;
      if (!ok) return;
      if (typeof rawTtl === 'number' && Number.isFinite(rawTtl)) {
        if (rawTtl <= 0) {
          outcomeKind = 'expired';
          entry.warmExpiresAt = settleNow;
          entry.warmOrigins = [];
          entry.warmFailures++;
          entry.warmAfter = settleNow + 1_000;
          return;
        }
        const ttlMs = Math.min(PRELOAD_CACHE_TTL_MS, rawTtl);
        outcomeKind = 'ok';
        entry.warmed = true;
        entry.warmFailures = 0;
        entry.warmSuccesses++;
        entry.warmExpiresAt = settleNow + ttlMs;
        entry.warmOrigins = [entry.warmExpiresAt - PRELOAD_CACHE_TTL_MS];
        entry.warmAfter = settleNow + 1_000;
        return;
      }
      outcomeKind = 'ok';
      entry.warmed = true;
      entry.warmFailures = 0;
      entry.warmSuccesses++;
      // Fallback when transport omits ttlMs: track both start and finish timestamps because
      // multi-resource preloads can span up to 15s and hits do not slide host cache expiry.
      const origins = entry.warmOrigins.filter(t => t + PRELOAD_CACHE_TTL_MS > settleNow);
      if (startedAt + PRELOAD_CACHE_TTL_MS > settleNow) origins.push(startedAt);
      if (settleNow > startedAt || origins.length === 0) origins.push(settleNow);
      entry.warmOrigins = origins;
      entry.warmExpiresAt = Math.min(...origins) + PRELOAD_CACHE_TTL_MS;
      entry.warmAfter = settleNow + 1_000;
    }, () => {}).finally(() => {
      entry.warming = undefined;
      if (outcomeKind === 'failed') {
        const settleNow = this.now();
        entry.warmFailures++;
        entry.warmAfter = settleNow + WARM_RETRY_DELAY_MS;
        // A partial/interrupted warmup may have populated host cache entries near startedAt.
        entry.warmOrigins = entry.warmOrigins.filter(t => t + PRELOAD_CACHE_TTL_MS > settleNow);
        if (startedAt + PRELOAD_CACHE_TTL_MS > settleNow) entry.warmOrigins.push(startedAt);
      }
    });
  }
  async take(key: string): Promise<PreparedMedia | undefined> {
    const entry = this.next;
    if (!entry || entry.key !== key) { this.clear(); return undefined; }
    this.next = undefined; entry.claimed = true;
    if (this.keyFailures?.key === key) this.keyFailures = undefined;
    if (entry.cancelled) { this.owned.delete(entry); return undefined; }
    const result = await entry.promise;
    if (!result || entry.cancelled) {
      this.owned.delete(entry);
      if (result) this.releaseSession(entry, result.sessionId);
      return undefined;
    }
    entry.warmAbort?.abort(); this.transport.stopWarm(result.sessionId);
    if (entry.expires <= this.now() + EXPIRY_SAFETY_MARGIN_MS) {
      this.owned.delete(entry);
      this.releaseSession(entry, result.sessionId);
      return undefined;
    }
    try { await this.transport.activate(result.sessionId); }
    catch {
      this.owned.delete(entry);
      this.releaseSession(entry, result.sessionId);
      return undefined;
    }
    this.owned.delete(entry);
    if (entry.cancelled) { this.releaseSession(entry, result.sessionId); return undefined; }
    return result;
  }
  stopWarm() {
    this.next?.warmAbort?.abort();
    if (this.next?.result && !this.next.released) this.transport.stopWarm(this.next.result.sessionId);
  }
  private clearEntries() {
    this.next = undefined;
    for (const entry of this.owned) {
      entry.cancelled = true;
      entry.warmAbort?.abort();
      this.transport.cancel(entry.requestId);
      if (entry.result && !entry.released) {
        this.transport.stopWarm(entry.result.sessionId);
        this.releaseSession(entry, entry.result.sessionId);
      }
    }
    this.owned.clear();
  }
  clear() {
    this.keyFailures = undefined;
    this.clearEntries();
  }
}
