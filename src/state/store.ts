import { batch, cleanup, computed, effect, signal, untracked } from "nsh";
import { hpp, invoke, pluginError, type InstalledPlugin } from "../bridge";
import { applyThemePref, themePref } from "../theme/tokens";
import { animateDrawerLayout } from "../ui/Motion";
import {
  commentOf, dramaOf, keyOf, pluginOf, shortTime, type Drama, type DramaComment, type PluginItem,
} from "../data/model";
import type { ArticleDetail, Category, Comment, Episode, MediaDetail, MediaItem, Page, Playlist, Section } from "../protocol";
import { call, request, RequestGroup } from "./requests";

export type MainTab = "recommend" | "category" | "plugins" | "settings" | "mine" | "search";
export type DrawerTab = "episodes" | "comments" | "recommend" | "related";
export const activeTab = signal<MainTab>("recommend");
export const pageMotionDirection = signal<-1|0|1>(0);
export type SettingsSection = "appearance"|"playback"|"plugins"|"network"|"shortcuts"|"about"|"local";
export const settingsAnchor = signal<SettingsSection>("appearance");
export const inputFocused = signal(false);
export const onInputFocus = () => inputFocused.set(true);
export const onInputBlur = () => inputFocused.set(false);
let feedPlayback = false;
export const isHomeFeedPlayback = () => feedPlayback;
export const searchQuery = signal("");
export const searchInputText = signal("");
export const searchFocusTrigger = signal(0);
export type SearchScope = {mode:"all"|"single"|"multiple"; ids:string[]};
export const searchScope = signal<SearchScope>({mode:"all",ids:[]});
export const searchBackTab = signal<Exclude<MainTab,"search">>("recommend");
export const searchFilters = signal<Record<string,string[]>>({});
type SearchState = {
  draft: string;
  query: string;
  filters: Record<string,string[]>;
  scope: SearchScope;
  from: Exclude<MainTab,"search">;
};
type PageEntry = { tab: MainTab; search?: SearchState };
const pageHistory = signal<{ entries: PageEntry[]; index: number }>({
  entries: [{tab:"recommend"}],
  index: 0,
});
export const canGoBack = computed(() => pageHistory().index > 0);
export const canGoForward = computed(() => pageHistory().index + 1 < pageHistory().entries.length);
let tabTouched = false;

export const selectedSource = signal("");
export const inspectedPlugin = signal("");
export const toastMessage = signal<string | null>(null);
let toastTimer: ReturnType<typeof setTimeout> | undefined;
export function showToast(msg:string, ms=3000) {
  toastMessage.set(msg);
  if (toastTimer) clearTimeout(toastTimer);
  toastTimer = setTimeout(() => toastMessage.set(null), ms);
}
export function reportError(e:unknown) { showToast(pluginError(e), 5000); }
export const booted = signal(false);
export const bootError = signal("");
export const homeLoading = signal(false);
export const homeError = signal("");
export const opening = signal(false);
export const cleanMode = signal(false);
export const playerFullscreen = signal(false);
export const drawerOpen = signal(true);
export function setDrawerOpen(open:boolean) {
  if (open===drawerOpen()) return;
  if (!playerFullscreen() && !miniPlayerMode()) animateDrawerLayout();
  drawerOpen.set(open);
}

export const drawerTab = signal<DrawerTab>("episodes");
export const detailDramaId = signal<string | null>(null);
export const danmakuEnabled = signal(false);
export const miniPlayerMode = signal(false);
export const volume = signal(80);
export const muted = signal(false);
export const isPlaying = signal(false);
export const currentTimeSec = signal(0);
export const quality = signal<"4K HDR" | "1080P" | "720P">("1080P");
export const playbackSpeed = signal<"0.75x" | "1.0x" | "1.25x" | "1.5x" | "2.0x">("1.0x");

export interface AppSettingsState {
  cardColumns: number;
  mobileTabIcons: boolean;
  startPage: "recommend" | "category" | "plugins" | "mine";
  closeBehavior: "tray" | "exit";
  restoreBounds: boolean;
  homeAutoPlay: boolean;
  defaultQuality: ReturnType<typeof quality>;
  defaultSpeed: ReturnType<typeof playbackSpeed>;
  muteOnStartup: boolean;
  autoNext: boolean;
  playbackFallback: boolean;
  checkUpdatesOnStartup: boolean;
  autoInstallUpdates: boolean;
  contentScope: "standard" | "complete";
  proxyMode: "system" | "direct" | "custom";
  proxyUrl: string;
  strictSecurity: boolean;
}
const defaults:AppSettingsState = {
  cardColumns:0, mobileTabIcons:false, startPage:"recommend", closeBehavior:"exit", restoreBounds:true, homeAutoPlay:true,
  defaultQuality:"1080P", defaultSpeed:"1.0x", muteOnStartup:false, autoNext:true, playbackFallback:true,
  checkUpdatesOnStartup:false, autoInstallUpdates:false, contentScope:"standard",
  proxyMode:"system", proxyUrl:"", strictSecurity:true,
};
export const settings = signal<AppSettingsState>(defaults);
export const recentSearches = signal<string[]>([]);
const order = signal<string[]>([]);
const sourceTags = signal<Record<string,string[]>>({});
const legacyHomeExcluded = signal<string[]>([]);
export type HomeScope = {mode:"all"|"single"|"multiple"; ids:string[]};
const savedHomeScope = signal<HomeScope|null>(null);
export const excludedSearch = signal<string[]>([]);
export const installed = signal<InstalledPlugin[]>([]);
interface Notice { id:string; status:string; version:string; name:string; error?: {message:string} }
interface Subscription { id:string; name:string; location:string; description:string }
interface Updates { policy:{checkOnStartup:boolean;autoInstall:boolean}; subscriptions:Subscription[]; items:Notice[]; changed?:boolean }
export const updates = signal<Updates>({ policy:{checkOnStartup:false,autoInstall:false}, subscriptions:[], items:[] });
export const plugins = computed<PluginItem[]>(() => {
  const rank = (id:string) => order().includes(id) ? order().indexOf(id) : Infinity;
  return installed().map(raw => {
    const p = pluginOf(raw, sourceTags()[raw.meta.id] || []);
    const change = updates().items.find(n=>n.id === p.id && ["available","deferred"].includes(n.status));
    if (change) { p.latestVersion = change.version; p.changelog = change.status === "deferred" ? "正在播放，等待空闲后安装" : "发现新版本"; }
    return p;
  }).sort((a,b) => rank(a.id) - rank(b.id));
});
export function enabled(p:PluginItem) {
  return p.enabled && ["unloaded","ready"].includes(p.status) && (!p.raw.meta.mature || settings().contentScope === "complete");
}
export const sources = computed(() => plugins().filter(p=>p.kind === "source" && enabled(p)));
export const pendingUpdateCount = computed(() => plugins().filter(p=>!!p.latestVersion).length);
export function remember(key:string, value:unknown) {
  return invoke("prefs_set", {key,value}).catch(reportError);
}
export function tagPlugin(id:string, value:string) {
  const tags = Array.from(new Set(value.split(/[,，、\n]+/).map(x=>x.trim()).filter(Boolean))).slice(0,12);
  sourceTags.update(old=>({...old, [id]:tags}));
  void remember("tags", sourceTags());
}
export function excludeFromSearch(id:string, hidden:boolean) {
  excludedSearch.update(ids=>hidden ? [...ids.filter(x=>x!==id), id] : ids.filter(x=>x!==id));
  void remember("searchExcluded", excludedSearch());
}
export const homeSources = computed(()=>sources().filter(p =>
  p.raw.methods.includes("media.resolvePlayback") &&
  p.raw.methods.some(method=>method==="home.getSections" || method==="feed.list" || method==="catalog.list")));
export const homeScope = computed<HomeScope>(():HomeScope=>savedHomeScope() ??
  (legacyHomeExcluded().length
    ? {mode:"multiple",ids:homeSources().filter(p=>!legacyHomeExcluded().includes(p.id)).map(p=>p.id)}
    : {mode:"all",ids:[]}));
export const selectedHomeSources = computed(()=>{
  const available=homeSources(), {mode,ids}=homeScope();
  if(mode==="all")return available;
  const chosen=ids.flatMap(id=>available.find(p=>p.id===id) || []);
  return mode==="single"?chosen.slice(0,1):chosen;
});
export async function saveHomeSources(selection:HomeScope) {
  const {mode}=selection;
  const ids=[...new Set(selection.ids)];
  const next={mode,ids:mode==="single"?ids.slice(0,1):ids};
  await invoke("prefs_set",{key:"homeScope",value:next});
  savedHomeScope.set(next);
  void loadHome();
}
export function movePluginPriority(id:string, direction:-1|1) {
  const all = plugins();
  const p = all.find(x=>x.id===id); if (!p) return;
  const group = all.filter(x=>x.kind===p.kind);
  const neighbor = group[group.indexOf(p)+direction]; if (!neighbor) return;
  const ids = all.map(x=>x.id);
  const a = ids.indexOf(id), b = ids.indexOf(neighbor.id);
  [ids[a],ids[b]] = [ids[b],ids[a]];
  order.set(ids); void remember("order", ids);
}
let settingWrite = Promise.resolve();
export function updateSettings(patch:Partial<AppSettingsState>) {
  const old = settings(), next = {...old, ...patch};
  settings.set(next);
  settingWrite = settingWrite.then(async () => {
    try {
      if (patch.strictSecurity !== undefined) {
        const strict = await invoke<boolean>("security_set",{strict:next.strictSecurity});
        if (strict !== next.strictSecurity) throw new Error("安全策略未生效");
      }
      if (patch.checkUpdatesOnStartup !== undefined || patch.autoInstallUpdates !== undefined) {
        await hpp("updates.policy.set",{checkOnStartup:next.checkUpdatesOnStartup,autoInstall:next.autoInstallUpdates});
        await reloadUpdates();
      }
      // The host has the sole copy of security, proxy and update settings.
      const {proxyUrl,proxyMode,strictSecurity,autoInstallUpdates,checkUpdatesOnStartup,...prefs} = next;
      await invoke("prefs_set",{key:"desktop",value:prefs});
      if (patch.contentScope !== undefined) await refresh();
    } catch(e) {
      settings.update(current=>{
        const rollback:any = {...current};
        for (const k of Object.keys(patch) as (keyof AppSettingsState)[]) if (current[k]===next[k]) rollback[k]=old[k];
        return rollback;
      });
      reportError(e);
    }
  });
}
export async function saveProxy(mode:AppSettingsState["proxyMode"], url:string) {
  const saved = await hpp<{mode:string;url:string}>("proxy.set",{mode:mode==="direct"?"off":mode,url:mode==="custom"?url.trim():""});
  settings.update(s=>({...s, proxyMode:mode, proxyUrl:saved.url||""}));
  showToast("代理设置已保存");
}

const registry = new Map<string,Drama>();
const placeholder = dramaOf({meta:{id:"",name:""},methods:[]},{id:"",title:""});
placeholder.id = "";
export const activeDrama = signal<Drama>(placeholder);
export const activeDramaId = computed(()=>activeDrama().id);
export const activeEpisode = signal(1);
const playlistId = signal("");
const emptyList:Playlist = {id:"",episodes:[]};
export const activePlaylist = computed(()=>activeDrama().playlists.find(p=>p.id===playlistId()) ?? activeDrama().playlists[0] ?? emptyList);
export const currentEpisode = computed(()=>activePlaylist().episodes[activeEpisode()-1]);
export const recommendations = signal<Drama[]>([]);
export function rememberDrama(d:Drama):Drama {
  // Detail from an open playback session must not be replaced by a sparse card.
  if (!registry.get(d.id)?.detail || d.detail) registry.set(d.id,d);
  return d;
}
export const lookup = (id:string) => activeDrama().id===id ? activeDrama() : registry.get(id);
export function card(p:PluginItem, item:MediaItem, kind:Drama["kind"]="media") {
  return rememberDrama(dramaOf(p.raw,item,kind));
}
export function clearIndex() {
  const count = registry.size;
  // Preserve the indexes for mounted cards, library and history.
  const keep = new Set([...recommendations().map(x=>x.id),...library().map(x=>keyOf(x.pluginId,x.mediaId)),activeDramaId()]);
  for (const id of registry.keys()) if (!keep.has(id)) registry.delete(id);
  return count-registry.size;
}
export const sourceSwitch = signal(false);
export function openSourceSwitch() { sourceSwitch.set(true); }
function capturePage():PageEntry {
  const tab = activeTab();
  if (tab !== "search") return {tab};
  const draft = searchInputText();
  const query = searchQuery();
  return {tab, search: {
    // A direct URL is an action (and may contain credentials), not a page to replay.
    draft: /^https?:\/\//i.test(draft) ? "" : draft,
    query: /^https?:\/\//i.test(query) ? "" : query,
    filters: searchFilters(), scope: searchScope(), from: searchBackTab(),
  }};
}
const sameScope = (a:SearchScope, b:SearchScope) =>
  a.mode === b.mode && a.ids.join("\0") === b.ids.join("\0");

function activatePage(entry:PageEntry, playbackReady=false) {
  tabTouched = true;
  if (!playbackReady) { ++playTicket; opening.set(false); }
  if (entry.tab !== "recommend") {
    isPlaying.set(false);
    playerFullscreen.set(false);
    miniPlayerMode.set(false);
  }
  detailDramaId.set(null);
  sourceSwitch.set(false);
  inputFocused.set(false);
  if (entry.tab === "search") {
    const previous = activeTab();
    const remembered = entry.search;
    const same = remembered && sameScope(remembered.scope,searchScope());
    if (remembered) searchBackTab.set(remembered.from);
    else if (previous !== "search") searchBackTab.set(previous);
    searchInputText.set(remembered?.draft || "");
    // Resuming a route must not silently send its old query to a
    // different search scope chosen later.
    searchQuery.set(same ? remembered.query : "");
    searchFilters.set(same ? remembered.filters : {});
  }
  activeTab.set(entry.tab);
}

function pushPage(tab:MainTab, playbackReady=false) {
  if (tab === activeTab()) return;
  batch(()=>{
    const { entries, index } = pageHistory();
    const next = [...entries.slice(0,index), capturePage(), {tab}].slice(-50);
    pageHistory.set({entries:next,index:next.length-1});
    pageMotionDirection.set(0);
    activatePage({tab},playbackReady);
  });
}
function loadPageIfNeeded() {
  if (activeTab()==="recommend" && !activeDramaId() && booted() && !homeLoading() && !opening()) void loadHome();
}
export function openTab(tab:MainTab) {
  pushPage(tab);
  loadPageIfNeeded();
}
export function moveHistory(step:-1|1) {
  const {entries,index} = pageHistory();
  const next = index + step;
  const target = entries[next];
  if (!target) return;
  batch(()=>{
    const saved = entries.slice();
    saved[index] = capturePage();
    pageHistory.set({entries:saved,index:next});
    pageMotionDirection.set(step);
    activatePage(target);
  });
  loadPageIfNeeded();
}
export function openSearch() {
  batch(()=>{
    pushPage("search");
    searchFocusTrigger.update(n=>n+1);
  });
}

export function leaveSearch() {
  if (activeTab()==="search") moveHistory(-1);
}

export function setSearchScope(next:SearchScope) {
  const old=searchScope();
  if(sameScope(old,next)) return;
  batch(()=>{
    // A changed audience should never automatically receive the old query.
    searchQuery.set("");
    searchFilters.set({});
    searchScope.set(next);
  });
  void remember("searchScope", next);
}
export function submitSearch(q:string) {
  const value = q.trim();
  if(!value) return;
  if(activeTab()!=="search")openSearch();
  batch(()=>{searchQuery.set(value);searchInputText.set(value);});
  // A pasted playback URL may contain temporary credentials. Unlike a
  // title it must not become a persistent suggestion or a visible chip.
  if(!/^https?:\/\//i.test(value)) {
    recentSearches.update(list=>[value,...list.filter(x=>x!==value)].slice(0,12));
    void remember("recent",recentSearches());
  }
}

interface Progress { playlistId?:string; episodeId:string; positionSec:number; durationSec?:number; at:number; completed?:boolean }
export interface Entry {pluginId:string; mediaId:string; item:MediaItem; favorite:boolean;tracking:boolean; lastProgress?:Progress; updatedAt:number;latestLabel?:string;episodeProgress?:Progress[]}
export const library = signal<Entry[]>([]);
export const favorites = computed(()=>library().filter(x=>x.favorite).map(x=>keyOf(x.pluginId,x.mediaId)));
export const tracking = computed(()=>library().filter(x=>x.tracking).map(x=>keyOf(x.pluginId,x.mediaId)));
export const liked = signal<string[]>([]);
export const history = computed(()=>library().filter(e=>e.lastProgress).sort((a,b)=>b.lastProgress!.at-a.lastProgress!.at).map(e=>{
  const p = e.lastProgress!;
  return { dramaId:keyOf(e.pluginId,e.mediaId), episode:p.episodeId, progress:p.durationSec ? Math.min(1,p.positionSec/p.durationSec) : 0,
    position:p.positionSec, updatedAt:shortTime(p.at), label:e.latestLabel };
}));
let libraryEpoch = 0;
export async function refreshLibrary() {
  const ticket = ++libraryEpoch;
  const rows = await hpp<Entry[]>("library.list");
  if (ticket!==libraryEpoch) return;
  for (const e of rows) {
    const raw = installed().find(p=>p.meta.id===e.pluginId) ?? {meta:{id:e.pluginId,name:e.pluginId},methods:[]};
    rememberDrama(dramaOf(raw,e.item));
  }
  library.set(rows.sort((a,b)=>b.updatedAt-a.updatedAt));
}
let writes = Promise.resolve();
function changeLibrary(work:()=>Promise<void>) {
  writes = writes.then(work).catch(reportError);
  return writes;
}
export function clearHistory(id?:string|string[]) {
  return changeLibrary(async()=>{
    if (id) {
      const selected=new Set(Array.isArray(id)?id:[id]);
      const items=library().filter(row=>row.lastProgress&&selected.has(keyOf(row.pluginId,row.mediaId)))
        .map(({pluginId,mediaId})=>({pluginId,mediaId}));
      if (!items.length) return;
      try {
        for(let offset=0;offset<items.length;offset+=500) {
          await hpp("library.history.remove",{items:items.slice(offset,offset+500)});
        }
      } catch(e) {await refreshLibrary();throw e;}
    } else await hpp("library.history.clear");
    await refreshLibrary(); showToast(id?"已移除观看记录":"已清空观看记录，收藏保留");
  });
}
export function toggleFavorite(id:string) { return mark(id,"favorite"); }
export function toggleTracking(id:string) { return mark(id,"tracking"); }
function mark(id:string, field:"favorite"|"tracking") {
  return changeLibrary(async()=>{
    const d = lookup(id);
    if (!d || d.kind!=="media") { showToast("仅支持收藏或追更影视作品");return; }
    const on = !(field==="favorite"?favorites():tracking()).includes(id);
    await hpp("library.put",{pluginId:d.pluginId,item:d.item,[field]:on});
    await refreshLibrary();
    showToast((on?"已加入":"已移出")+(field==="favorite"?"本地收藏":"追更清单"));
  });
}
export function saveProgress(d:Drama, list:string, ep:string, pos:number, duration:number, event:"start"|"heartbeat"|"pause"|"end") {
  if (d.kind!=="media" || !ep || !Number.isFinite(pos) || pos<0) return Promise.resolve();
  const params = { mediaId:d.mediaId, episodeId:ep, positionSec:pos, ...(Number.isFinite(duration) && duration>0 ? {durationSec:duration} : {}) };
  if (d.methods.includes("progress.report")) void call(d.pluginId,"progress.report",{...params,event}).catch(()=>{});
  return changeLibrary(async()=>{
    const episode = d.playlists.find(x=>x.id===list)?.episodes.find(x=>x.id===ep);
    const label = episode?.label || episode?.title || (episode ? "第 "+episode.index+" 集" : "");
    if (event==="start" || !library().some(x=>keyOf(x.pluginId,x.mediaId)===d.id)) {
      await hpp("library.put",{pluginId:d.pluginId,item:d.item,...(label?{latestLabel:label}:{})});
    }
    await hpp("library.progress.set",{pluginId:d.pluginId,...params,...(list?{playlistId:list}:{}),completed:event==="end"});
    if (event!=="heartbeat") await refreshLibrary();
  });
}

export async function fetchDetail(d:Drama):Promise<Drama> {
  const p = sources().find(x=>x.id===d.pluginId);
  if (!p) throw new Error("此片源不可用，请在插件页检查启用状态与内容分级");
  if (d.kind==="live") return d;
  if (d.kind==="article") {
    const a = await call<ArticleDetail>(p.id,"articles.getDetail",{id:d.mediaId});
    const text = a.contentText || a.contentHtml?.replace(/<[^>]*>/g," ").trim() || a.summary || "";
    syncReaction(d.id,a.interaction);
    return rememberDrama(dramaOf(p.raw,{...d.item,author:a.author||d.item.author,description:text},d.kind,undefined,a));
  }
  const detail = await call<MediaDetail>(p.id,"media.getDetail",{id:d.mediaId});
  // Keep media-only fields out of library writes (e.g. signed trailer URLs,
  // nested related feeds and potentially thousands of individual episodes).
  const {playlists,seasons,people,trailers,interaction,related,...item}=detail;
  const full = dramaOf(p.raw,{...d.item,...item},d.kind,detail);
  syncReaction(full.id,interaction);
  full.related.forEach(rememberDrama);
  return rememberDrama(full);
}
let playTicket = 0;
export async function playDramaFrom(id:string, options: {
  episode?: number;
  autoplay?: boolean;
  forceEpisodeId?: string;
  feed?: boolean;
} = {}) {
  const {episode:ep, autoplay=true, forceEpisodeId, feed=false} = options;
  const seed = lookup(id);
  if (!seed) {showToast("条目已过期，请刷新片库");return;}
  const ticket = ++playTicket;
  opening.set(true); homeError.set("");
  try {
    const d = await fetchDetail(seed);
    if (ticket!==playTicket) return;
    if (d.kind==="article" && !d.hasStreams) { detailDramaId.set(d.id);return; }
    const previous = library().find(x=>keyOf(x.pluginId,x.mediaId)===d.id)?.lastProgress;
    const target = forceEpisodeId || (!ep && previous?.episodeId) || d.item.entryEpisodeId;
    let list = d.playlists.find(x=>x.id===previous?.playlistId && !forceEpisodeId)
      || d.playlists.find(x=>x.episodes.some(e=>e.id===target)) || d.playlists[0];
    if (d.kind==="media") {
      if (!list) throw new Error("片源未提供可播放的剧集");
      const seen = new Set<string>();
      while (list.next && !seen.has(list.next) && seen.size<40 && (!list.episodes.length || (target && !list.episodes.some(e=>e.id===target)) || (ep && ep>list.episodes.length))) {
        seen.add(list.next);
        list = await extend(d,list);
        if (ticket!==playTicket) return;
        if (!d.methods.includes("media.listEpisodes")) break;
      }
      if (!list.episodes.length) throw new Error("剧集列表为空");
    }
    const requested = ep ?? (Math.max(0,list?.episodes.findIndex(e=>e.id===target) ?? 0)+1);
    const number = list?.episodes[requested-1] ? requested : 1;
    const chosen = list?.episodes[number-1];
    const resume = chosen && chosen.id===previous?.episodeId && (!previous.playlistId || previous.playlistId===list.id) && !previous.completed ? previous.positionSec : 0;
    batch(()=>{
      playlistId.set(list?.id || ""); activeEpisode.set(number);
      activeDrama.set(list ? {...d,totalEpisodes:list.episodes.length} : d);
      currentTimeSec.set(resume); isPlaying.set(autoplay && !chosen?.locked);
      cleanMode.set(false); drawerTab.set("episodes"); sourceSwitch.set(false); detailDramaId.set(null);
      feedPlayback = feed;
      pushPage("recommend",true);
    });
    if (chosen?.locked) showToast(chosen.lockReason || "当前剧集不可播放");
  } catch(e) {
    if (ticket===playTicket) { homeError.set(pluginError(e));reportError(e); }
  } finally { if (ticket===playTicket) opening.set(false); }
}
async function extend(d:Drama, list:Playlist):Promise<Playlist> {
  if (!list.next || !d.methods.includes("media.listEpisodes")) return list;
  const page = await call<Page<Episode>>(d.pluginId,"media.listEpisodes",{mediaId:d.mediaId, playlistId:list.id, cursor:list.next,limit:100});
  const known = new Set(list.episodes.map(x=>x.id));
  const next = {...list,next:page.next===list.next?null:page.next,episodes:list.episodes.concat(page.items.filter(x=>!known.has(x.id)))};
  d.playlists = d.playlists.map(x=>x.id===list.id?next:x);
  return next;
}
let pageBusy = false;
export async function loadMoreEpisodes() {
  if (pageBusy || !activePlaylist().next) return;
  const d = activeDrama(), before = activePlaylist();
  pageBusy=true;
  try {
    const copy = {...d};
    const list = await extend(copy,before);
    if (activeDrama()===d && activePlaylist()===before) activeDrama.set({...copy,totalEpisodes:list.episodes.length});
  } catch(e) {reportError(e);} finally {pageBusy=false;}
}
export function switchPlaylist(id:string) {
  const d=activeDrama(), list=d.playlists.find(x=>x.id===id);
  if (!list || id===playlistId()) return;
  const i = list.episodes.findIndex(x=>x.index===currentEpisode()?.index);
  batch(()=>{
    playlistId.set(id); activeDrama.set({...d,totalEpisodes:list.episodes.length});
    activeEpisode.set(1); currentTimeSec.set(0); isPlaying.set(false);
    selectEpisode(i<0?1:i+1);
  });
  if (!list.episodes.length && list.next) void loadMoreEpisodes().then(()=>{ if (activePlaylist().id===id) selectEpisode(1); });
}
export function selectEpisode(n:number) {
  const episode = activePlaylist().episodes[n-1];
  if (!episode) return;
  if (episode.locked) { showToast(episode.lockReason || "本集暂不可播放");return; }
  batch(()=>{ currentTimeSec.set(0); activeEpisode.set(n); isPlaying.set(true); });
}
export function switchDramaByOffset(delta:number) {
  const list = recommendations();
  if (!list.length) {void loadHome();return;}
  const i = list.findIndex(x=>x.id===activeDramaId());
  void playDramaFrom(list[i<0?0:(i+delta+list.length)%list.length].id,{feed:true});
}

export const customComments = signal<Record<string,DramaComment[]>>({});
export const commentsMore = signal(false);
export const commentLoading = signal(false);
export const commentError = signal("");
let commentCursor:string|undefined;
let commentTicket=0;
function commentTarget(d:Drama) {
  return d.kind==="article" ? {kind:"article", articleId:d.mediaId} : {kind:"media",mediaId:d.mediaId,episodeId:currentEpisode()?.id};
}
export async function loadComments(more=false) {
  const d=activeDrama(), ticket=++commentTicket;
  commentError.set("");
  if (!more) {commentsMore.set(false);commentCursor=undefined;customComments.set({});}
  if (!d.methods.includes("comments.list")) {commentLoading.set(false);return;}
  commentLoading.set(true);
  try {
    const result=await call<Page<Comment>>(d.pluginId,"comments.list",{target:commentTarget(d),cursor:commentCursor,limit:25});
    if (ticket!==commentTicket || d.id!==activeDramaId()) return;
    const rows = (customComments()[d.id]||[]).concat(result.items.flatMap(c=>[commentOf(c),...(c.replies||[]).map(x=>commentOf(x,c.id))]));
    const unique = new Map(rows.map(c=>[c.id,c]));
    customComments.set({[d.id]:Array.from(unique.values())});
    commentCursor = result.next===commentCursor ? undefined : result.next || undefined;
    commentsMore.set(!!commentCursor);
  } catch(e) {if (ticket===commentTicket) commentError.set(pluginError(e));}
  finally {if (ticket===commentTicket) commentLoading.set(false);}
}
export async function loadReplies(commentId:string) {
  const d=activeDrama(), ticket=commentTicket;
  try {
    const result = await call<Page<Comment>>(d.pluginId,"comments.list",{target:{kind:"replies",commentId},limit:50});
    if (ticket!==commentTicket) return;
    const rows = (customComments()[d.id] || []).filter(c=>c.parentId!==commentId);
    const i=rows.findIndex(c=>c.id===commentId); if(i<0)return;
    rows.splice(i+1,0,...result.items.map(c=>commentOf(c,commentId))); customComments.set({[d.id]:rows});
  } catch(e) {reportError(e);}
}
export async function toggleCommentLike(id:string) {
  const d=activeDrama(), target=customComments()[d.id]?.find(x=>x.id===id);
  if (!target) return;
  try {
    await call(d.pluginId,"comments.like",{commentId:id,on:!target.liked});
    if (activeDramaId()===d.id) customComments.set({[d.id]:customComments()[d.id]?.map(x=>x.id===id ? {...x,liked:!x.liked,likes:Math.max(0,x.likes+(x.liked?-1:1))}:x)||[]});
  } catch(e) {reportError(e);}
}
export async function addComment(id:string, value:string) {
  const d=activeDrama(), text=value.trim();
  if (!text || d.id!==id || !d.methods.includes("comments.send")) return false;
  try {
    await call(d.pluginId,"comments.send",{target:commentTarget(d),text});
    showToast("剧评已发布"); if (activeDramaId()===id) void loadComments(); return true;
  } catch(e) {reportError(e);return false;}
}
export const remoteFavorites=signal<string[]>([]);
export const following=signal<string[]>([]);
export const followingKey=(d:Drama)=>JSON.stringify([d.pluginId,d.item.author?.id]);
function syncReaction(id:string,interaction?:{liked?:boolean;favorited?:boolean}) {
  if (interaction?.liked!==undefined) liked.update(ids=>[...ids.filter(v=>v!==id),...(interaction.liked?[id]:[])]);
  if (interaction?.favorited!==undefined) remoteFavorites.update(ids=>[...ids.filter(v=>v!==id),...(interaction.favorited?[id]:[])]);
}
const pendingReaction=new Set<string>();
export async function remoteReaction(d:Drama,kind:"like"|"favorite"|"follow") {
  const list=kind==="like"?liked:kind==="favorite"?remoteFavorites:following;
  const id=kind==="follow"?followingKey(d):d.id, key=kind+id;
  if(pendingReaction.has(key))return;
  pendingReaction.add(key);
  const on=!list().includes(id);
  const target=d.kind==="article"?{kind:"article",articleId:d.mediaId}:{kind:"media",mediaId:d.mediaId};
  try {
    await call(d.pluginId,"interact."+kind, kind==="follow"?{authorId:d.item.author?.id,on}:{target,on});
    list.update(ids=>[...ids.filter(v=>v!==id),...(on?[id]:[])]);
  } finally {pendingReaction.delete(key);}
}
export async function toggleLike(id:string) {
  const d=lookup(id);if(d)await remoteReaction(d,"like").catch(reportError);
}

let homeGroup:RequestGroup|undefined;
export async function discover(p:PluginItem, group:RequestGroup) {
  const methods = p.raw.methods;
  const get = <T>(method:string,args:Record<string,unknown>={})=>group.call<T>(p.id,method,args);
  let last:unknown;
  for (const method of ["feed.list","home.getSections","catalog.list"]) {
    if (!methods.includes(method) || group.cancelled) continue;
    try {
      let items:MediaItem[];
      if (method==="home.getSections") {
        const result = await get<Page<Section>>(method,{limit:12});
        items = result.items.flatMap(s=>s.items);
      } else if (method==="catalog.list") {
        const categories = await get<Category[]>("catalog.getCategories");
        const selected = categories[0]?.children?.[0] || categories[0];
        if (!selected) continue;
        items=(await get<Page<MediaItem>>(method,{categoryId:selected.id,limit:20})).items;
      } else items=(await get<Page<MediaItem>>(method,{limit:20})).items;
      if (items.length) return items.map(x=>card(p,x));
    } catch(e) {last=e;}
  }
  if (last) throw last;
  return [];
}
export async function loadHome() {
  homeGroup?.cancel();
  const group = homeGroup = new RequestGroup();
  const enabledList = selectedHomeSources();
  const keep = (feedPlayback?enabledList:sources()).some(x=>x.id===activeDrama().pluginId);
  if (!keep) {++playTicket;opening.set(false);activeDrama.set(placeholder);isPlaying.set(false);}
  homeLoading.set(true);homeError.set("");recommendations.set([]);
  const errors:string[]=[];
  let pos=0;
  async function worker() {
    while (!group.cancelled && pos<enabledList.length) {
      const p=enabledList[pos++];
      try {
        const rows=await discover(p,group);
        if(group.cancelled||!rows.length) continue;
        const unique = new Map([...recommendations(),...rows].map(d=>[d.id,d]));
        recommendations.set(Array.from(unique.values()));
        if(activeTab()==="recommend" && !activeDramaId() && !opening()) {
          await playDramaFrom(rows[0].id,{autoplay:settings().homeAutoPlay,feed:true});
        }
      } catch(e) {errors.push(p.name+" · "+pluginError(e));}
    }
  }
  await Promise.all([worker(),worker(),worker()]);
  if(group.cancelled)return;
  homeLoading.set(false);
  if(!recommendations().length) homeError.set(errors[0] || (enabledList.length?"当前片源没有可用推荐，请从分类或搜索开始":""));
}

export async function reloadUpdates() { updates.set(await hpp<Updates>("updates.state")); }
let refreshTicket=0;
export async function refresh() {
  const ticket=++refreshTicket;
  const rows=await hpp<InstalledPlugin[]>("list");
  if (ticket!==refreshTicket) return;
  installed.set(rows);
  await Promise.all([refreshLibrary(),reloadUpdates()]);
  if (ticket!==refreshTicket) return;
  void loadHome();
}
let starting = false;
export async function initialize() {
  if(starting)return;
  starting=true; bootError.set(""); booted.set(false);
  try {
    const [boot,prefs,proxy,state] = await Promise.all([
      invoke<{strict_security:boolean}>("app_boot"), invoke<Record<string,any>>("prefs_get"),
      hpp<{mode:"off"|"custom"|"system";url:string}>("proxy.get"), hpp<Updates>("updates.state"),
    ]);
    const desktop = {...defaults,...prefs.desktop,strictSecurity:boot.strict_security,
      proxyMode:proxy.mode==="off"?"direct":proxy.mode,proxyUrl:proxy.url||"",
      checkUpdatesOnStartup:state.policy.checkOnStartup,autoInstallUpdates:state.policy.autoInstall};
    batch(()=>{
      settings.set(desktop);
      if (["dark","light","system"].includes(prefs.theme)) applyThemePref(prefs.theme);
      if (!tabTouched && ["recommend","category","plugins","mine"].includes(desktop.startPage)) {
        activeTab.set(desktop.startPage);
        pageHistory.set({entries:[{tab:desktop.startPage}],index:0});
      }
      quality.set(desktop.defaultQuality); playbackSpeed.set(desktop.defaultSpeed); muted.set(desktop.muteOnStartup);
      const scope=prefs.searchScope;
      if (scope && ["all","single","multiple"].includes(scope.mode) && Array.isArray(scope.ids)) {
        searchScope.set({mode:scope.mode,ids:scope.ids.filter((id:unknown)=>typeof id==="string").slice(0,300)});
      }
      recentSearches.set(prefs.recent||[]); order.set(prefs.order||[]); sourceTags.set(prefs.tags||{});
      const home=prefs.homeScope;
      if(home && ["all","single","multiple"].includes(home.mode) && Array.isArray(home.ids)) {
        savedHomeScope.set({mode:home.mode,ids:[...new Set<string>(home.ids.filter((id:unknown)=>typeof id==="string"))].slice(0,300)});
      } else legacyHomeExcluded.set(Array.isArray(prefs.homeExcluded)?prefs.homeExcluded:[]);
      excludedSearch.set(prefs.searchExcluded||[]);updates.set(state);
    });
    await refresh(); booted.set(true);
  } catch(e) {bootError.set(pluginError(e));} finally {starting=false;}
}
export function bindHost() {
  void initialize();
  effect(()=>{ if (booted()) void remember("theme",themePref()); });
  effect(()=>{
    const should = activeTab()==="recommend" && drawerTab()==="comments" && !!activeDramaId();
    currentEpisode();
    if (should) untracked(()=>{void loadComments();});
  });
  let busy=false;
  const run = async(action:string) => {
    if (!booted() || busy) return;
    busy=true;
    try {
      const state = await request<Updates>(action);
      updates.set(state); if(state.changed) await refresh();
    } catch(e) {reportError(e);} finally {busy=false;}
  };
  const first=setTimeout(()=>{if(settings().checkUpdatesOnStartup) void run("updates.startup");},6000);
  const tick=setInterval(()=>{
    if(settings().autoInstallUpdates && updates().items.some(x=>["deferred","available"].includes(x.status))) void run("updates.tick");
  },10000);
  cleanup(()=>{ clearTimeout(first);clearInterval(tick);homeGroup?.cancel();if(toastTimer)clearTimeout(toastTimer); });
}
