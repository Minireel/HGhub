import assert from "node:assert/strict";
import {
  adjacentEpisodes,
  DEFAULT_PREFETCH_TTL_MS,
  EXPIRY_SAFETY_MARGIN_MS,
  MAX_PREPARE_ATTEMPTS,
  MIN_REFRESH_INTERVAL_MS,
  NextEpisode,
  PRELOAD_CACHE_TTL_MS,
  PREPARE_RETRY_DELAY_MS,
  RATE_LIMIT_FALLBACK_DELAY_MS,
} from "../src/plugins/nextEpisode.ts";
import type { PreparedMedia } from "../src/plugins/client.ts";

function makeMedia(sessionId: string, expiresAt?: number): PreparedMedia {
  return {
    version: 1,
    sessionId,
    url: `https://example.test/${sessionId}.m3u8`,
    format: "hls",
    providerId: "src-1",
    playback: expiresAt === undefined ? {} : { expiresAt },
    choices: {
      source: { pluginId: "src-1", servers: [], streamIndex: 0, streams: [] },
    },
  };
}

async function flushMicrotasks(turns = 6) {
  for (let i = 0; i < turns; i++) await Promise.resolve();
}

// 1. adjacentEpisodes distinguishes "not found" from "last episode on current page" (with or without next-page cursor).
{
  const list = Array.from({ length: 10 }, (_, idx) => ({ id: `E${idx + 1}` }));
  assert.deepEqual(adjacentEpisodes(list, "E1", { hasNextPage: true }), {
    found: true, index: 0, isLastLoaded: false, previous: undefined, next: list[1], canLoadNextPage: false,
  });
  assert.deepEqual(adjacentEpisodes(list, "E5", { hasNextPage: true }), {
    found: true, index: 4, isLastLoaded: false, previous: list[3], next: list[5], canLoadNextPage: false,
  });
  assert.deepEqual(adjacentEpisodes(list, "E10", { hasNextPage: true }), {
    found: true, index: 9, isLastLoaded: true, previous: list[8], next: undefined, canLoadNextPage: true,
  });
  assert.deepEqual(adjacentEpisodes(list, "E10", { hasNextPage: false }), {
    found: true, index: 9, isLastLoaded: true, previous: list[8], next: undefined, canLoadNextPage: false,
  });
  // Unlisted episode (e.g. E25 while only E1-E10 are loaded with a next-page cursor) must NOT jump to page 2 (E11) or E1.
  assert.deepEqual(adjacentEpisodes(list, "E25", { hasNextPage: true }), {
    found: false, index: -1, isLastLoaded: false, previous: undefined, next: undefined, canLoadNextPage: false,
  });
  assert.deepEqual(adjacentEpisodes([], "E1", { hasNextPage: true }), {
    found: false, index: -1, isLastLoaded: false, previous: undefined, next: undefined, canLoadNextPage: false,
  });
  assert.deepEqual(adjacentEpisodes(list, undefined, { hasNextPage: true }), {
    found: false, index: -1, isLastLoaded: false, previous: undefined, next: undefined, canLoadNextPage: false,
  });
  assert.deepEqual(adjacentEpisodes(undefined, "E1", { hasNextPage: true }), {
    found: false, index: -1, isLastLoaded: false, previous: undefined, next: undefined, canLoadNextPage: false,
  });
}

// 2. Default TTL covers typical multi-minute episodes (e.g. 5 min) and still honors earlier plugin expiresAt.
{
  let now = 10_000;
  const released: string[] = [];
  let seq = 0;
  const next = new NextEpisode({
    prepare: async () => makeMedia(`s-${++seq}`),
    cancel() {},
    release: id => { released.push(id); },
    warm: async () => true,
    stopWarm() {},
    activate: async () => {},
  }, () => now);

  next.offer("ep-2", {});
  await flushMicrotasks();
  now += 5 * 60_000;
  const hit = await next.take("ep-2");
  assert.equal(hit?.sessionId, "s-1");
  assert.deepEqual(released, []);

  // Plugin-declared shorter expiresAt is still respected.
  const pluginReleased: string[] = [];
  const pluginNext = new NextEpisode({
    prepare: async () => makeMedia("short-ttl", now + 45_000),
    cancel() {},
    release: id => { pluginReleased.push(id); },
    warm: async () => true,
    stopWarm() {},
    activate: async () => {},
  }, () => now);
  pluginNext.offer("ep-3", {});
  await flushMicrotasks();
  now += 45_000 - EXPIRY_SAFETY_MARGIN_MS;
  assert.equal(await pluginNext.take("ep-3"), undefined);
  assert.deepEqual(pluginReleased, ["short-ttl"]);
}

// 3. Expired same-key entry refreshes mid-episode without waiting for nearEnd, while respecting cooldown.
{
  let now = 100_000;
  let prepareCalls = 0;
  const released: string[] = [];
  const next = new NextEpisode({
    prepare: async () => makeMedia(`mid-${++prepareCalls}`),
    cancel() {},
    release: id => { released.push(id); },
    warm: async () => true,
    stopWarm() {},
    activate: async () => {},
  }, () => now);

  next.offer("ep-2", {}, false);
  await flushMicrotasks();
  assert.equal(prepareCalls, 1);

  now += DEFAULT_PREFETCH_TTL_MS;
  next.offer("ep-2", {}, false);
  await flushMicrotasks();
  assert.equal(prepareCalls, 2);
  assert.deepEqual(released, ["mid-1"]);
  assert.equal((await next.take("ep-2"))?.sessionId, "mid-2");

  // Ultra-short plugin TTL releases dead session right away and rate-limits refreshes to MIN_REFRESH_INTERVAL_MS.
  let shortCalls = 0;
  const shortReleased: string[] = [];
  const shortPlugin = new NextEpisode({
    prepare: async () => makeMedia(`short-${++shortCalls}`, now + 12_000),
    cancel() {},
    release: id => { shortReleased.push(id); },
    warm: async () => true,
    stopWarm() {},
    activate: async () => {},
  }, () => now);

  shortPlugin.offer("ep-short", {}, false);
  await flushMicrotasks();
  assert.equal(shortCalls, 1);
  now += 8_000;
  shortPlugin.offer("ep-short", {}, false);
  shortPlugin.offer("ep-short", {}, false);
  await flushMicrotasks();
  assert.equal(shortCalls, 1, "expired short-TTL entry must not spin-refresh every tick");
  assert.deepEqual(shortReleased, ["short-1"], "expired session is released once immediately");

  now += MIN_REFRESH_INTERVAL_MS;
  shortPlugin.offer("ep-short", {}, false);
  await flushMicrotasks();
  assert.equal(shortCalls, 2);
  assert.equal((await shortPlugin.take("ep-short"))?.sessionId, "short-2");
}

// 4. Failed prepare retries after backoff, recovers cleanly, and bounds permanent failures (+1 nearEnd retry).
{
  let now = 50_000;
  let calls = 0;
  let shouldFail = true;
  const next = new NextEpisode({
    prepare: async () => {
      calls++;
      if (shouldFail) throw new Error("proxy timeout");
      return makeMedia(`ok-${calls}`);
    },
    cancel() {},
    release() {},
    warm: async () => true,
    stopWarm() {},
    activate: async () => {},
  }, () => now);

  next.offer("ep-retry", {}, false);
  await flushMicrotasks();
  assert.equal(calls, 1);

  now += PREPARE_RETRY_DELAY_MS - 1;
  next.offer("ep-retry", {}, false);
  await flushMicrotasks();
  assert.equal(calls, 1);

  shouldFail = false;
  now += 1;
  next.offer("ep-retry", {}, false);
  await flushMicrotasks();
  assert.equal(calls, 2);
  assert.equal((await next.take("ep-retry"))?.sessionId, "ok-2");

  // Persistent retryable failure stops at MAX_PREPARE_ATTEMPTS during normal playback, then gets one final nearEnd attempt.
  shouldFail = true;
  calls = 0;
  for (let i = 0; i < MAX_PREPARE_ATTEMPTS + 3; i++) {
    next.offer("ep-down", {}, false);
    await flushMicrotasks();
    now += PREPARE_RETRY_DELAY_MS + 1000;
  }
  assert.equal(calls, MAX_PREPARE_ATTEMPTS, "regular failure retries are bounded");

  next.offer("ep-down", {}, true);
  await flushMicrotasks();
  assert.equal(calls, MAX_PREPARE_ATTEMPTS + 1, "nearEnd gets one final recovery attempt");

  now += PREPARE_RETRY_DELAY_MS + 1000;
  next.offer("ep-down", {}, true);
  await flushMicrotasks();
  assert.equal(calls, MAX_PREPARE_ATTEMPTS + 1, "nearEnd final retry is not repeated");

  // Already-expired plugin response is released immediately and counted toward the same bounded retry budget.
  let staleCalls = 0;
  const staleReleased: string[] = [];
  const stalePlugin = new NextEpisode({
    prepare: async () => makeMedia(`stale-${++staleCalls}`, now - 1000),
    cancel() {},
    release: id => { staleReleased.push(id); },
    warm: async () => true,
    stopWarm() {},
    activate: async () => {},
  }, () => now);
  for (let i = 0; i < MAX_PREPARE_ATTEMPTS + 2; i++) {
    stalePlugin.offer("ep-stale", {}, false);
    await flushMicrotasks();
    now += PREPARE_RETRY_DELAY_MS + 1000;
  }
  assert.equal(staleCalls, MAX_PREPARE_ATTEMPTS);
  assert.deepEqual(staleReleased, ["stale-1", "stale-2", "stale-3"]);
}

// 5. Protocol 02 §8.2 error policy: RATE_LIMITED retryAfterSec, explicit retryable:false, and INTERACTION_REQUIRED
//    must all be respected across per-second ticks including nearEnd.
{
  // 5a. RATE_LIMITED with retryAfterSec: 120 must not retry at 10s, 20s, or nearEnd 30s; retries only at >= 120s.
  let now = 0;
  const callTimes: number[] = [];
  let rateLimited = true;
  const limited = new NextEpisode({
    prepare: async () => {
      callTimes.push(now);
      if (rateLimited) throw { code: "RATE_LIMITED", message: "slow down", retryAfterSec: 120 };
      return makeMedia("after-limit");
    },
    cancel() {},
    release() {},
    warm: async () => true,
    stopWarm() {},
    activate: async () => {},
  }, () => now);

  for (let sec = 0; sec < 120; sec++) {
    now = sec * 1_000;
    limited.offer("ep-rl", {}, sec >= 30);
    await flushMicrotasks();
  }
  assert.deepEqual(callTimes, [0], "RATE_LIMITED must not retry before retryAfterSec even during nearEnd");

  rateLimited = false;
  now = 120 * 1_000;
  limited.offer("ep-rl", {}, true);
  await flushMicrotasks();
  assert.deepEqual(callTimes, [0, 120_000]);
  assert.equal((await limited.take("ep-rl"))?.sessionId, "after-limit");

  // 5b. RATE_LIMITED without retryAfterSec falls back to RATE_LIMIT_FALLBACK_DELAY_MS (including during nearEnd).
  now = 0;
  const fallbackTimes: number[] = [];
  const limitedNoHint = new NextEpisode({
    prepare: async () => {
      fallbackTimes.push(now);
      throw { code: "RATE_LIMITED", message: "busy" };
    },
    cancel() {},
    release() {},
    warm: async () => true,
    stopWarm() {},
    activate: async () => {},
  }, () => now);

  for (let sec = 0; sec < RATE_LIMIT_FALLBACK_DELAY_MS / 1_000; sec++) {
    now = sec * 1_000;
    limitedNoHint.offer("ep-rl-default", {}, sec >= 30);
    await flushMicrotasks();
  }
  assert.deepEqual(fallbackTimes, [0]);
  now = RATE_LIMIT_FALLBACK_DELAY_MS;
  limitedNoHint.offer("ep-rl-default", {}, true);
  await flushMicrotasks();
  assert.deepEqual(fallbackTimes, [0, RATE_LIMIT_FALLBACK_DELAY_MS]);

  // 5c. Explicit { code: 'NETWORK', retryable: false } must never retry, including at nearEnd.
  now = 0;
  const noRetryTimes: number[] = [];
  const nonRetryableNet = new NextEpisode({
    prepare: async () => {
      noRetryTimes.push(now);
      throw { code: "NETWORK", message: "blocked", retryable: false };
    },
    cancel() {},
    release() {},
    warm: async () => true,
    stopWarm() {},
    activate: async () => {},
  }, () => now);

  for (let sec = 0; sec <= 150; sec++) {
    now = sec * 1_000;
    nonRetryableNet.offer("ep-no-retry", {}, sec >= 30);
    await flushMicrotasks();
  }
  assert.deepEqual(noRetryTimes, [0], "explicit retryable:false must stop immediately including at nearEnd");

  // 5d. All remaining protocol 02 §8.2 non-auto-retryable / user-action codes must never auto-retry, including at nearEnd.
  for (const err of [
    { code: "INTERACTION_REQUIRED", message: "captcha required" },
    { code: "INTERACTION_REQUIRED", message: "captcha required", retryable: true },
    { code: "AUTH_EXPIRED", message: "session expired", retryable: true },
    { code: "CONTENT_LOCKED", message: "vip only" },
    { code: "NOT_FOUND", message: "gone" },
    { code: "UPSTREAM_CHANGED", message: "plugin outdated" },
    { code: "AUTH_INVALID", message: "bad credentials" },
    { code: "INVALID_ARGUMENT", message: "bad params" },
    { code: "UNSUPPORTED", message: "unsupported stream" },
    { code: "STORAGE_FULL", message: "quota exceeded", retryable: true },
  ]) {
    now = 0;
    const times: number[] = [];
    const instance = new NextEpisode({
      prepare: async () => {
        times.push(now);
        throw err;
      },
      cancel() {},
      release() {},
      warm: async () => true,
      stopWarm() {},
      activate: async () => {},
    }, () => now);

    for (let sec = 0; sec <= 150; sec++) {
      now = sec * 1_000;
      instance.offer(`ep-${err.code}`, {}, sec >= 30);
      await flushMicrotasks();
    }
    assert.deepEqual(times, [0], `${err.code} must not auto-retry during regular playback or nearEnd`);
  }
}

// 6. Cancellation during activation releases the session at most once.
{
  let resolveActivation!: () => void;
  const activation = new Promise<void>(r => { resolveActivation = r; });
  const released: string[] = [];
  const next = new NextEpisode({
    prepare: async () => makeMedia("act-1"),
    cancel() {},
    release: id => { released.push(id); },
    warm: async () => true,
    stopWarm() {},
    activate: () => activation,
  });

  next.offer("ep-act", {});
  await flushMicrotasks();
  const pendingTake = next.take("ep-act");
  await flushMicrotasks();
  next.clear();
  resolveActivation();
  assert.equal(await pendingTake, undefined);
  assert.deepEqual(released, ["act-1"]);
}

// 7. Auth/locked speculative failures stop immediately without retrying until cleared (e.g. after login).
{
  let now = 200_000;
  let calls = 0;
  let authRequired = true;
  const next = new NextEpisode({
    prepare: async () => {
      calls++;
      if (authRequired) throw { code: "AUTH_REQUIRED", message: "login required", retryable: true };
      return makeMedia("vip-ok");
    },
    cancel() {},
    release() {},
    warm: async () => true,
    stopWarm() {},
    activate: async () => {},
  }, () => now);

  next.offer("ep-vip", {}, false);
  await flushMicrotasks();
  assert.equal(calls, 1);

  for (let i = 0; i < 4; i++) {
    now += PREPARE_RETRY_DELAY_MS + 1000;
    next.offer("ep-vip", {}, i >= 2);
    await flushMicrotasks();
  }
  assert.equal(calls, 1, "auth failure must not retry before auth succeeds");

  authRequired = false;
  next.clear();
  next.offer("ep-vip", {}, false);
  await flushMicrotasks();
  assert.equal(calls, 2);
  assert.equal((await next.take("ep-vip"))?.sessionId, "vip-ok");
}

// 8. Re-warming follows actual 120s host byte-cache expiry and handles non-renewing cache hits.
{
  // 8a. Normal 150s episode: initial warm at t=0 populates 120s non-sliding cache.
  //     Entering nearEnd at t=90 must NOT trigger a premature warm at t=91 (which would hit without renewing);
  //     instead, refresh runs once the 120s cache actually expires so bytes are still fresh at t=150.
  let now = 0;
  let cachedAt: number | undefined;
  let warmCalls = 0;
  let upstreamFetches = 0;
  const next = new NextEpisode({
    prepare: async () => makeMedia("long-ep"),
    cancel() {},
    release() {},
    warm: async () => {
      warmCalls++;
      if (cachedAt !== undefined && now - cachedAt < PRELOAD_CACHE_TTL_MS) {
        // Mirrors media/preload.rs:314-319: returns cached bytes without renewing `cachedAt`.
        return { warmed: true, ttlMs: PRELOAD_CACHE_TTL_MS - (now - cachedAt) };
      }
      cachedAt = now;
      upstreamFetches++;
      return { warmed: true, ttlMs: PRELOAD_CACHE_TTL_MS };
    },
    stopWarm() {},
    activate: async () => {},
  }, () => now);

  for (let sec = 0; sec <= 150; sec++) {
    now = sec * 1_000;
    next.offer("ep-long", {}, sec >= 90);
    await flushMicrotasks();
    if (sec === 91) {
      assert.equal(warmCalls, 1, "must not re-warm at t=91 while 120s cache is still live");
    }
  }
  assert.equal(warmCalls, 2, "re-warms once at t=120 after 120s byte cache expires");
  assert.equal(upstreamFetches, 2, "t=120 refresh fetches fresh bytes instead of hitting stale cache");
  assert.equal(cachedAt, 120_000);
  assert.ok(now - cachedAt! < PRELOAD_CACHE_TTL_MS, "cached bytes remain valid at t=150 episode switch");
  assert.equal((await next.take("ep-long"))?.sessionId, "long-ep");

  // 8b. Non-renewing cache hit with explicit remaining ttlMs:
  //     t=0 partial warm populates cache then fails; t=91 retry hits unrenewed t=0 cache (ttlMs=29s).
  //     NextEpisode must NOT extend expiry to 91+120=211s; it refreshes at t=120 so t=150 stays warm.
  now = 0;
  let partialCachedAt: number | undefined;
  let partialWarmCalls = 0;
  let partialFetches = 0;
  const partialWithTtl = new NextEpisode({
    prepare: async () => makeMedia("partial-ttl"),
    cancel() {},
    release() {},
    warm: async () => {
      partialWarmCalls++;
      if (partialWarmCalls === 1) {
        partialCachedAt = now; // Partially cached at t=0, then interrupted.
        partialFetches++;
        return false;
      }
      if (partialCachedAt !== undefined && now - partialCachedAt < PRELOAD_CACHE_TTL_MS) {
        return { warmed: true, ttlMs: PRELOAD_CACHE_TTL_MS - (now - partialCachedAt) };
      }
      partialCachedAt = now;
      partialFetches++;
      return { warmed: true, ttlMs: PRELOAD_CACHE_TTL_MS };
    },
    stopWarm() {},
    activate: async () => {},
  }, () => now);

  partialWithTtl.offer("ep-partial-ttl", {}, false);
  await flushMicrotasks();
  assert.equal(partialWarmCalls, 1);

  // Retry succeeds at t=91 hitting the non-renewed t=0 cache (only 29s left).
  now = 91_000;
  partialWithTtl.offer("ep-partial-ttl", {}, true);
  await flushMicrotasks();
  assert.equal(partialWarmCalls, 2);
  assert.equal(partialFetches, 1, "t=91 hit existing cache without renewing it");

  // Still valid through t=119; must refresh once at t=120 when unrenewed cache expires.
  for (let sec = 92; sec <= 150; sec++) {
    now = sec * 1_000;
    partialWithTtl.offer("ep-partial-ttl", {}, true);
    await flushMicrotasks();
    if (sec === 119) assert.equal(partialWarmCalls, 2);
  }
  assert.equal(partialWarmCalls, 3);
  assert.equal(partialFetches, 2);
  assert.equal(partialCachedAt, 120_000);
  assert.ok(now - partialCachedAt! < PRELOAD_CACHE_TTL_MS, "bytes refreshed at t=120 stay valid at t=150");

  // 8c. Non-renewing cache hit even with legacy boolean warm() transport (no ttlMs reported):
  //     t=0 interrupted warm sets cache origin; t=91 boolean-true retry inherits t=120 expiry instead of 211s.
  now = 0;
  let boolCachedAt: number | undefined;
  let boolWarmCalls = 0;
  let boolFetches = 0;
  const partialBool = new NextEpisode({
    prepare: async () => makeMedia("partial-bool"),
    cancel() {},
    release() {},
    warm: async () => {
      boolWarmCalls++;
      if (boolWarmCalls === 1) {
        boolCachedAt = now;
        boolFetches++;
        return false;
      }
      if (boolCachedAt !== undefined && now - boolCachedAt < PRELOAD_CACHE_TTL_MS) {
        return true; // Cache hit without renewal, plain boolean contract.
      }
      boolCachedAt = now;
      boolFetches++;
      return true;
    },
    stopWarm() {},
    activate: async () => {},
  }, () => now);

  partialBool.offer("ep-partial-bool", {}, false);
  await flushMicrotasks();
  now = 91_000;
  partialBool.offer("ep-partial-bool", {}, true);
  await flushMicrotasks();
  assert.equal(boolWarmCalls, 2);
  assert.equal(boolFetches, 1);

  for (let sec = 92; sec <= 150; sec++) {
    now = sec * 1_000;
    partialBool.offer("ep-partial-bool", {}, true);
    await flushMicrotasks();
    if (sec === 119) assert.equal(boolWarmCalls, 2);
  }
  assert.equal(boolWarmCalls, 3);
  assert.equal(boolFetches, 2);
  assert.equal(boolCachedAt, 120_000);
  assert.ok(now - boolCachedAt! < PRELOAD_CACHE_TTL_MS, "boolean transport also refreshes expired cache before t=150");

  // 8d. Legacy boolean transport where t=0 returned false without caching (e.g. foreground busy),
  //     t=15 cached bytes (expiring at t=135), t=120 hit t=15 cache without renewal -> must still refresh at t=135 so t=175 is warm.
  now = 0;
  let busyCachedAt: number | undefined;
  let busyWarmCalls = 0;
  let busyFetches = 0;
  const busyBool = new NextEpisode({
    prepare: async () => makeMedia("busy-bool"),
    cancel() {},
    release() {},
    warm: async () => {
      busyWarmCalls++;
      if (busyWarmCalls === 1) return false; // Foreground busy: bytes=0, nothing cached.
      if (busyCachedAt !== undefined && now - busyCachedAt < PRELOAD_CACHE_TTL_MS) {
        return true; // Hit unrenewed t=15 cache.
      }
      busyCachedAt = now;
      busyFetches++;
      return true;
    },
    stopWarm() {},
    activate: async () => {},
  }, () => now);

  busyBool.offer("ep-busy", {}, false);
  await flushMicrotasks();
  now = 15_000;
  busyBool.offer("ep-busy", {}, false);
  await flushMicrotasks();
  assert.equal(busyCachedAt, 15_000);
  assert.equal(busyFetches, 1);

  for (let sec = 115; sec <= 175; sec++) {
    now = sec * 1_000;
    busyBool.offer("ep-busy", {}, true);
    await flushMicrotasks();
  }
  assert.equal(busyFetches, 2, "must refresh again at t=135 when t=15 cache expires instead of treating t=120 hit as +120s");
  assert.equal(busyCachedAt, 135_000);
  assert.ok(now - busyCachedAt! < PRELOAD_CACHE_TTL_MS, "bytes refreshed at t=135 stay valid at t=175");

  // 8e. Multi-stage partial failures in fallback boolean mode preserve every intermediate cache origin
  //     (r0 at t=0, r1 at t=11, r2 at t=22 -> refreshes at t=120, t=131, t=142 without leaving r1 stale).
  now = 0;
  const stageTimes: number[] = [];
  let stageCalls = 0;
  const staggered = new NextEpisode({
    prepare: async () => makeMedia("staggered"),
    cancel() {},
    release() {},
    warm: async () => {
      stageCalls++;
      stageTimes.push(now);
      return stageCalls >= 3;
    },
    stopWarm() {},
    activate: async () => {},
  }, () => now);

  staggered.offer("ep-stagger", {}, false); // t=0 fail (r0 cached)
  await flushMicrotasks();
  now = 11_000;
  staggered.offer("ep-stagger", {}, false); // t=11 fail (r1 cached)
  await flushMicrotasks();
  now = 22_000;
  staggered.offer("ep-stagger", {}, false); // t=22 success (r2 cached)
  await flushMicrotasks();

  for (let sec = 115; sec <= 150; sec++) {
    now = sec * 1_000;
    staggered.offer("ep-stagger", {}, true);
    await flushMicrotasks();
  }
  assert.deepEqual(stageTimes, [0, 11_000, 22_000, 120_000, 131_000, 142_000]);
}
