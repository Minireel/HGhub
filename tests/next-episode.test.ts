import assert from "node:assert/strict";
import {
  adjacentEpisodes,
  DEFAULT_PREFETCH_TTL_MS,
  EXPIRY_SAFETY_MARGIN_MS,
  MAX_PREPARE_ATTEMPTS,
  MIN_REFRESH_INTERVAL_MS,
  NextEpisode,
  PREPARE_RETRY_DELAY_MS,
  WARM_REFRESH_AGE_MS,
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

// 1. adjacentEpisodes must not map missing episodes (-1 + 1 = 0) to episode 0.
{
  const list = [{ id: "ep-1" }, { id: "ep-2" }, { id: "ep-3" }];
  assert.deepEqual(adjacentEpisodes(list, "ep-1"), { previous: undefined, next: list[1] });
  assert.deepEqual(adjacentEpisodes(list, "ep-2"), { previous: list[0], next: list[2] });
  assert.deepEqual(adjacentEpisodes(list, "ep-3"), { previous: list[1], next: undefined });
  assert.deepEqual(adjacentEpisodes(list, "ep-missing"), {});
  assert.deepEqual(adjacentEpisodes(list, undefined), {});
  assert.deepEqual(adjacentEpisodes(undefined, "ep-1"), {});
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
  // 5 minutes later (far past old 90s cap, well within 10 min default TTL): still hits cache.
  now += 5 * 60_000;
  const hit = await next.take("ep-2");
  assert.equal(hit?.sessionId, "s-1");
  assert.deepEqual(released, []);

  // Plugin-declared shorter expiresAt is still respected.
  const pluginNext = new NextEpisode({
    prepare: async () => makeMedia("short-ttl", now + 45_000),
    cancel() {},
    release: id => { released.push(id); },
    warm: async () => true,
    stopWarm() {},
    activate: async () => {},
  }, () => now);
  pluginNext.offer("ep-3", {});
  await flushMicrotasks();
  now += 45_000 - EXPIRY_SAFETY_MARGIN_MS;
  assert.equal(await pluginNext.take("ep-3"), undefined);
  assert.deepEqual(released, ["short-ttl"]);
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

  // Advance past default TTL without nearEnd: expired session is released and re-prepared.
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
  now += 8_000; // <= 5s left: expired, but still inside MIN_REFRESH_INTERVAL_MS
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

  // Attempt 1 fails -> blocked before backoff, retries at PREPARE_RETRY_DELAY_MS -> succeeds on attempt 2.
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

  // Persistent failure stops at MAX_PREPARE_ATTEMPTS during normal playback, then gets one last chance at nearEnd.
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

// 5. Cancellation during activation releases the session at most once.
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

// 6. Auth/locked speculative failures stop immediately without retrying until cleared (e.g. after login).
{
  let now = 200_000;
  let calls = 0;
  let authRequired = true;
  const next = new NextEpisode({
    prepare: async () => {
      calls++;
      if (authRequired) throw { code: "AUTH_REQUIRED", message: "login required" };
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

  // Simulates onPluginAuthSuccess -> clear(), then next offer succeeds.
  authRequired = false;
  next.clear();
  next.offer("ep-vip", {}, false);
  await flushMicrotasks();
  assert.equal(calls, 2);
  assert.equal((await next.take("ep-vip"))?.sessionId, "vip-ok");
}

// 7. Re-warms a still-valid session once at nearEnd when the initial preload bytes have aged past WARM_REFRESH_AGE_MS.
{
  let now = 300_000;
  let prepareCalls = 0;
  let warmCalls = 0;
  const next = new NextEpisode({
    prepare: async () => { prepareCalls++; return makeMedia("long-ep"); },
    cancel() {},
    release() {},
    warm: async () => { warmCalls++; return true; },
    stopWarm() {},
    activate: async () => {},
  }, () => now);

  next.offer("ep-long", {}, false);
  await flushMicrotasks();
  assert.equal(prepareCalls, 1);
  assert.equal(warmCalls, 1);

  // Mid-episode after 3 minutes: session stays valid, no extra prepare or warm yet.
  now += WARM_REFRESH_AGE_MS * 2;
  next.offer("ep-long", {}, false);
  await flushMicrotasks();
  assert.equal(prepareCalls, 1);
  assert.equal(warmCalls, 1);

  // Near the end of the episode: re-warms bytes once without re-preparing.
  next.offer("ep-long", {}, true);
  await flushMicrotasks();
  assert.equal(prepareCalls, 1);
  assert.equal(warmCalls, 2);

  // Subsequent ticks at nearEnd do not repeat the warmup.
  now += 15_000;
  next.offer("ep-long", {}, true);
  await flushMicrotasks();
  assert.equal(warmCalls, 2);
  assert.equal((await next.take("ep-long"))?.sessionId, "long-ep");
}
