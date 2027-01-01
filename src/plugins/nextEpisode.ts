import type { PreparedMedia } from './client';

export const DEFAULT_PREFETCH_TTL_MS = 10 * 60_000;
export const EXPIRY_SAFETY_MARGIN_MS = 5_000;
export const PREPARE_RETRY_DELAY_MS = 10_000;
export const MAX_PREPARE_ATTEMPTS = 3;
export const MIN_REFRESH_INTERVAL_MS = 30_000;
export const WARM_REFRESH_AGE_MS = 90_000;

const NON_RETRYABLE_PREPARE_CODES = new Set(['AUTH_REQUIRED', 'AUTH_EXPIRED', 'CONTENT_LOCKED']);

/** Adjacent episodes around currentId; returns empty when currentId is absent or not in episodes. */
export function adjacentEpisodes<T extends { id: string }>(
  episodes: readonly T[] | undefined,
  currentId: string | undefined,
): { previous?: T; next?: T } {
  if (!episodes || currentId === undefined) return {};
  const index = episodes.findIndex(episode => episode.id === currentId);
  if (index < 0) return {};
  return { previous: episodes[index - 1], next: episodes[index + 1] };
}

type Entry = {
  key: string; requestId: string; result?: PreparedMedia; expires: number;
  status: 'pending' | 'ready' | 'failed' | 'expired';
  settledAt: number; retryAfter: number; refreshAfter: number;
  cancelled: boolean; claimed: boolean; released: boolean;
  promise: Promise<PreparedMedia | undefined>;
  params: Record<string, unknown>; warmAbort?: AbortController; warming?: Promise<void>;
  warmAttempts: number; warmAfter: number; warmed: boolean; warmedAt: number;
};
export interface PreparationTransport {
  prepare: (params: Record<string, unknown>, requestId: string) => Promise<PreparedMedia>;
  cancel: (requestId: string) => void;
  release: (sessionId: string) => void;
  warm: (media: PreparedMedia, params: Record<string, unknown>, signal: AbortSignal) => Promise<boolean>;
  stopWarm: (sessionId: string) => void;
  activate: (sessionId: string) => Promise<unknown>;
}

/** One speculative episode, with ownership transferred (never copied) on selection. */
export class NextEpisode {
  private next?: Entry;
  private owned = new Set<Entry>();
  private keyFailures?: { key: string; attempts: number; nearEndRetried: boolean };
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
          if (nearEnd && current.warmed && !current.warming && now - current.warmedAt >= WARM_REFRESH_AGE_MS) {
            current.warmed = false;
          }
          this.warm(current);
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
        const attempts = failures?.attempts ?? 0;
        const canRetryRegular = attempts < MAX_PREPARE_ATTEMPTS;
        const canRetryNearEnd = nearEnd && !failures?.nearEndRetried;
        if (now < current.retryAfter || (!canRetryRegular && !canRetryNearEnd)) {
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
      warmAttempts: 0, warmAfter: 0, warmed: false, warmedAt: 0, promise: Promise.resolve(undefined),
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
        this.recordFailure(entry, settleNow, false);
        return undefined;
      }
      entry.result = media;
      entry.status = 'ready';
      entry.refreshAfter = settleNow + MIN_REFRESH_INTERVAL_MS;
      if (this.keyFailures?.key === key) this.keyFailures = undefined;
      this.warm(entry);
      return media;
    }, (error: unknown) => {
      if (entry.cancelled) return undefined;
      this.owned.delete(entry);
      const code = (error as { code?: string } | null)?.code;
      this.recordFailure(entry, this.now(), typeof code === 'string' && NON_RETRYABLE_PREPARE_CODES.has(code));
      return undefined; // Speculative failures never open auth/selection UI.
    });
  }
  private recordFailure(entry: Entry, settleNow: number, terminal: boolean) {
    entry.status = 'failed';
    entry.settledAt = settleNow;
    entry.retryAfter = settleNow + PREPARE_RETRY_DELAY_MS;
    if (entry.claimed) return;
    if (terminal) {
      this.keyFailures = { key: entry.key, attempts: MAX_PREPARE_ATTEMPTS, nearEndRetried: true };
      return;
    }
    if (this.keyFailures?.key === entry.key) this.keyFailures.attempts++;
    else this.keyFailures = { key: entry.key, attempts: 1, nearEndRetried: false };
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
  private warm(entry: Entry) {
    if (!entry.result || entry.cancelled || entry.claimed || entry.warmed || entry.warming ||
      entry.warmAttempts >= 3 || entry.warmAfter > this.now() || entry.expires <= this.now() + EXPIRY_SAFETY_MARGIN_MS) return;
    const abort = new AbortController(); entry.warmAbort = abort; entry.warmAttempts++;
    entry.warming = this.transport.warm(entry.result, entry.params, abort.signal).then(ok => {
      if (!abort.signal.aborted && ok) { entry.warmed = true; entry.warmedAt = this.now(); }
    }, () => {}).finally(() => { entry.warming = undefined; entry.warmAfter = this.now() + 10_000; });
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
