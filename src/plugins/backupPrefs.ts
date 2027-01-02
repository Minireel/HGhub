export const TAURI_PREF_KEYS = [
  "hpp.preferences",
  "hpp.theme",
  "hpp.startMuted",
  "hpp.volume",
  "hpp.startPage",
  "hpp.cardColumns",
  "hpp.tabIcons",
  "hpp.searchHistory",
  "hpp.playback.servers",
  "hpp.sourceTags",
] as const;

const isRecord = (v: unknown): v is Record<string, unknown> => !!v && typeof v === "object" && !Array.isArray(v);
const strings = (v: unknown): string[] | undefined => Array.isArray(v) && v.every(x => typeof x === "string") ? v : undefined;

export function collectLocalPrefs(): Record<string, string> {
  const out: Record<string, string> = {};
  for (const key of TAURI_PREF_KEYS) {
    const value = localStorage.getItem(key);
    if (value !== null) out[key] = value;
  }
  return out;
}

export function restoreLocalPrefs(entries: Record<string, string>) {
  for (const [key, value] of Object.entries(entries)) localStorage.setItem(key, value);
}

export function flutterPrefsFromTauri(local: Record<string, string>): Record<string, unknown> {
  const parse = (key: string): unknown => { try { return JSON.parse(local[key] || "null"); } catch { return null; } };
  const p = isRecord(parse("hpp.preferences")) ? parse("hpp.preferences") as Record<string, unknown> : {};
  const homeMode = p.homeMode === "single" ? "单选" : p.homeMode === "multiple" ? "多选" : "全选";
  const theme = local["hpp.theme"] ? JSON.parse(local["hpp.theme"]) : "system";
  const start = JSON.parse(local["hpp.startPage"] || '"home"');
  const columns = JSON.parse(local["hpp.cardColumns"] || "0");
  return {
    home: { mode: homeMode, ids: strings(p.homeIds) ?? [] },
    searchIds: strings(p.searchIds),
    mobileOrder: strings(p.order),
    searchHistory: (strings(parse("hpp.searchHistory")) ?? []).slice(0, 20),
    theme: theme === "light" || theme === "dark" || theme === "system" ? theme : "system",
    start: start === "search" ? 2 : start === "category" ? 1 : start === "profile" ? 4 : 0,
    columns: typeof columns === "number" && columns >= 0 ? columns : 0,
    complete: p.mature === true,
    icons: JSON.parse(local["hpp.tabIcons"] || "false") === true,
    autoplay: p.homeAutoPlay !== false,
    autoNext: p.autoNext === true,
    fallback: p.playbackFallback !== false,
    mute: JSON.parse(local["hpp.startMuted"] || "false") === true,
  };
}

export function tauriPrefsFromFlutter(prefsJson: unknown, sourcesJson: unknown): Record<string, string> {
  const p = isRecord(prefsJson) ? prefsJson : {};
  const s = isRecord(sourcesJson) ? sourcesJson : {};
  const existing = collectLocalPrefs();
  const out: Record<string, string> = {};
  const home = isRecord(p.home) ? p.home : {};
  const prevPrefs = (() => { try { const v = JSON.parse(existing["hpp.preferences"] || "{}"); return isRecord(v) ? v : {}; } catch { return {}; } })();
  const modeMap: Record<string, string> = { "单选": "single", "多选": "multiple", "全选": "all", single: "single", multiple: "multiple", all: "all" };
  const startMap: Record<number, string> = { 0: "home", 2: "search", 1: "category", 4: "profile" };

  const nextHostPrefs: Record<string, unknown> = { ...prevPrefs };
  if (typeof home.mode === "string" && modeMap[home.mode]) nextHostPrefs.homeMode = modeMap[home.mode];
  const homeIds = strings(home.ids);
  if (homeIds) nextHostPrefs.homeIds = homeIds;
  const searchIds = strings(p.searchIds);
  if (searchIds) { nextHostPrefs.searchIds = searchIds; nextHostPrefs.searchMode = searchIds.length === 1 ? "single" : "multiple"; }
  const mobileOrder = strings(p.mobileOrder);
  const order = strings(s.order);
  const effectiveOrder = order ?? mobileOrder;
  if (effectiveOrder) nextHostPrefs.order = effectiveOrder;
  if (typeof p.complete === "boolean") nextHostPrefs.mature = p.complete;
  if (typeof p.autoplay === "boolean") nextHostPrefs.homeAutoPlay = p.autoplay;
  if (typeof p.autoNext === "boolean") nextHostPrefs.autoNext = p.autoNext;
  if (typeof p.fallback === "boolean") nextHostPrefs.playbackFallback = p.fallback;
  out["hpp.preferences"] = JSON.stringify(nextHostPrefs);

  if (p.theme === "light" || p.theme === "dark" || p.theme === "system") out["hpp.theme"] = JSON.stringify(p.theme);
  if (typeof p.mute === "boolean") out["hpp.startMuted"] = JSON.stringify(p.mute);
  if (typeof p.start === "number" && startMap[p.start]) out["hpp.startPage"] = JSON.stringify(startMap[p.start]);
  if (typeof p.columns === "number" && [0, 4, 5, 6, 7, 8].includes(p.columns)) out["hpp.cardColumns"] = JSON.stringify(p.columns);
  if (typeof p.icons === "boolean") out["hpp.tabIcons"] = JSON.stringify(p.icons);
  const history = strings(p.searchHistory);
  if (history) out["hpp.searchHistory"] = JSON.stringify(history.slice(0, 20));

  return out;
}

export function applyImportedPreferences(
  sourcePlatform: string,
  flutterPrefs: unknown,
  flutterSources: unknown,
  tauriLocal: unknown,
): Record<string, string> {
  if (sourcePlatform === "tauri" && isRecord(tauriLocal)) {
    const safe: Record<string, string> = {};
    for (const key of TAURI_PREF_KEYS) if (typeof tauriLocal[key] === "string") safe[key] = tauriLocal[key];
    return safe;
  }
  return tauriPrefsFromFlutter(flutterPrefs, flutterSources);
}

export function flutterSourcesFromTauri(): Record<string, unknown> {
  return { order: flutterPrefsFromTauri(collectLocalPrefs()).mobileOrder };
}
