import assert from "node:assert/strict";
import { applyImportedPreferences, flutterPrefsFromTauri, flutterSourcesFromTauri, TAURI_PREF_KEYS } from "../src/plugins/backupPrefs.ts";

const store: Record<string, string> = {
  "hpp.preferences": JSON.stringify({ homeMode: "single", homeIds: ["a.one"], searchMode: "multiple", searchIds: ["b.two"], order: ["b.two", "a.one"], mature: true, homeAutoPlay: false, autoNext: true, playbackFallback: false }),
  "hpp.theme": JSON.stringify("dark"),
  "hpp.startMuted": JSON.stringify(true),
  "hpp.startPage": JSON.stringify("category"),
  "hpp.cardColumns": JSON.stringify(6),
  "hpp.tabIcons": JSON.stringify(true),
  "hpp.searchHistory": JSON.stringify(["剧集", "电影"]),
  "hpp.plugins": JSON.stringify([{ meta: { id: "secret" } }]),
  "cookies.json": "should never be touched",
};

const globalAny = globalThis as unknown as { localStorage: { getItem(k: string): string | null; setItem(k: string, v: string): void; removeItem(k: string): void } };
globalAny.localStorage = {
  getItem: (k) => store[k] ?? null,
  setItem: (k, v) => { store[k] = v; },
  removeItem: (k) => { delete store[k]; },
};

const flutterPrefs = flutterPrefsFromTauri(store);
assert.deepEqual(flutterPrefs.home, { mode: "单选", ids: ["a.one"] });
assert.equal(flutterPrefs.theme, "dark");
assert.equal(flutterPrefs.start, 1);
assert.equal(flutterPrefs.columns, 6);
assert.equal(flutterPrefs.complete, true);
assert.equal(flutterPrefs.autoplay, false);
assert.equal(flutterPrefs.autoNext, true);
assert.equal(flutterPrefs.mute, true);
assert.deepEqual(flutterPrefs.mobileOrder, ["b.two", "a.one"]);
assert.deepEqual(flutterPrefs.searchHistory, ["剧集", "电影"]);
assert.deepEqual(flutterSourcesFromTauri(), { order: ["b.two", "a.one"] });

// Roundtrip back from Flutter format.
const back = applyImportedPreferences("flutter", flutterPrefs, { order: ["a.one"] }, null);
assert.equal(JSON.parse(back["hpp.theme"]), "dark");
assert.equal(JSON.parse(back["hpp.startPage"]), "category");
assert.equal(JSON.parse(back["hpp.cardColumns"]), 6);
assert.equal(JSON.parse(back["hpp.preferences"]).homeMode, "single");
assert.equal(JSON.parse(back["hpp.preferences"]).mature, true);
assert.deepEqual(JSON.parse(back["hpp.preferences"]).order, ["a.one"]);

// Tauri -> Tauri restores whitelisted localStorage only.
const tauriBackup = applyImportedPreferences("tauri", {}, null, { "hpp.theme": "\"light\"", "hpp.plugins": "evil", "unknown": "1" });
assert.deepEqual(Object.keys(tauriBackup).sort(), ["hpp.theme"]);
assert.ok(TAURI_PREF_KEYS.includes("hpp.preferences"));

// hpp.watchMetadata.v1 (cache) is not part of export whitelist.
assert.ok(!TAURI_PREF_KEYS.includes("hpp.watchMetadata.v1" as never));

console.log("ok backup-prefs.test.ts");
