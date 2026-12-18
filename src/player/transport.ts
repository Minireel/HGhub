import { batch, cleanup, computed, effect, signal, untracked, type VideoRef } from "nsh";
import { Application, currentWindow, type WindowPlacement } from "nsh/desktop";
import {
  hpp, invoke, pluginError, releaseMedia, requestId,
  onHppChange, onPluginAuthSuccess, type PreparedMedia,
} from "../bridge";
import {
  activeDrama, activeEpisode, activePlaylist, cleanMode, currentEpisode,
  currentTimeSec, detailDramaId, isPlaying, library, loadMoreEpisodes,
  miniPlayerMode, muted, playbackSpeed, playerFullscreen, remember, saveProgress,
  selectEpisode, settings, showToast, sourceSwitch, volume,
} from "../state/store";
import type { Drama } from "../data/model";
import type { Episode } from "../protocol";
import {
  captionAt, chooseFallback, defaultSelection, parseVtt, resolvedSelection, streamName,
  type Cue, type Selection,
} from "./media";
import { NextEpisode } from "./nextEpisode";

let keyHandler: ((key: string) => boolean) | undefined;
export function handlePlayerKey(key: string) { return keyHandler?.(key) ?? false; }

type Target = { drama: Drama; playlist: string; episode?: Episode };
export type PlaybackPanel = "lines" | "speed" | "volume" | "options";
type Reason = "switch"|"refresh"|"initial"|"fallback";
const HEIGHT = { "4K HDR": 2160, "1080P": 1080, "720P": 720 };
const quiet = () => {}; // Lifecycle cleanup can race the host closing an old session.
const stamp = (m: PreparedMedia) => ({ sessionId:m.sessionId, version:m.version });
const keyOf = (t: Target) => JSON.stringify([t.drama.id, t.playlist, t.episode?.id]);
const failureBlocked = new Set(["AUTH_REQUIRED","AUTH_EXPIRED","CONTENT_LOCKED","CANCELLED","NOT_FOUND","RATE_LIMITED"]);

export function usePlayback() {
  const win = currentWindow();
  const media = signal<PreparedMedia | null>(null);
  const choices = signal<PreparedMedia["choices"] | null>(null);
  const duration = signal(0);
  const busy = signal(false);
  const buffering = signal(false);
  const failed = signal("");
  const progressPreview = signal<number|null>(null);
  const bufferedTime = computed(() => progressPreview() ?? currentTimeSec());
  const subtitle = signal(-1);
  const cues = signal<Cue[]>([]);
  const caption = computed(() => captionAt(cues(), currentTimeSec()));
  const mpv = signal(false);
  const idle = signal(false);
  const panel = signal<PlaybackPanel | null>(null);
  function openPanel(next: PlaybackPanel | null) {
    panel.set(next);
    wake();
  }
  const canSeek = computed(() => !!media() && !busy() && duration()>0 && activeDrama().kind!=="live" && !mpv());
  const canNext = computed(() => !!activePlaylist().episodes[activeEpisode()] || !!activePlaylist().next);
  const label = computed(() => {
    const streams = choices()?.resolver ?? choices()?.source;
    const selected = streams?.streams.find(x=>x.index===streams.streamIndex);
    return selected ? streamName(selected) : "播放流";
  });
  const suspended = computed(() => !!detailDramaId() || sourceSwitch() || win.state()?.visible === false);
  const paused = computed(() => !isPlaying() || busy() || !!failed() || suspended() || mpv());
  const controls = computed(() => !cleanMode() && (!idle() || paused() || panel() || progressPreview()!==null));
  let timer: ReturnType<typeof setTimeout> | undefined;
  function wake() {
    idle.set(false);
    if (timer) clearTimeout(timer);
    timer = setTimeout(()=>idle.set(true), 2850);
  }

  let normal: WindowPlacement | undefined;
  function leaveMode() {
    panel.set(null);
    const wasMini = miniPlayerMode();
    if (wasMini || normal) win.set({level:"normal", minSize:{width:1060,height:680}, aspectRatio:null});
    if (normal) win.setPlacement(normal);
    normal = undefined;
    batch(()=>{ playerFullscreen.set(false); miniPlayerMode.set(false); });
    wake();
  }
  function enterMode(kind:"mini"|"full") {
    if ((kind==="full" && playerFullscreen()) || (kind==="mini" && miniPlayerMode())) { leaveMode(); return; }
    const state = win.state();
    if (!state) return;
    panel.set(null);
    if (!normal) normal = state.placement;
    if (kind==="mini") {
      win.setMode("normal");
      win.set({level:"floating", minSize:{width:360,height:202}, aspectRatio:16/9});
      const screen = state.display?.visibleBounds;
      win.setBounds({size:{width:512,height:288}, ...(screen ? {
        origin:{x:screen.origin.x+Math.max(0,screen.size.width-540),y:screen.origin.y+Math.max(0,screen.size.height-316)}
      } : {})});
    } else {
      win.set({level:"normal", minSize:{width:1060,height:680}, aspectRatio:null});
      win.setMode("fullScreen");
    }
    batch(()=>{ playerFullscreen.set(kind==="full"); miniPlayerMode.set(kind==="mini"); cleanMode.set(false); });
    wake();
  }
  const stopMode = win.on("modeChange", ({mode})=>{
    if (mode!=="fullScreen" && playerFullscreen() && win.state()?.mode!=="fullScreen") leaveMode();
  });
  const wide = computed(()=>playerFullscreen() || miniPlayerMode());

  let video: VideoRef | undefined;
  let target: Target | undefined;
  let selection = defaultSelection();
  let revision = 0, pending = "", position = 0, lastSave = 0, lastTick = 0, loaded = false;
  let playing = false, ended = false, first = true, refreshed = false, warmKey = "", pollBusy = false;
  let alive = true, trackTicket=0, restoreTrack: number|undefined;
  let selectionPrefs: Record<string, string> = {};
  let subtitleLoad: AbortController|undefined;
  const attempts = new Set<string>();
  const startKey = computed(()=>keyOf({drama:activeDrama(),playlist:activePlaylist().id,episode:currentEpisode()}));
  const offerKey = (t:Target) => JSON.stringify([keyOf(t),selection]);
  const prefsReady = invoke<{playbackServers?:Record<string,string>}>("prefs_get")
    .then(p => {selectionPrefs = p.playbackServers ?? {};}, quiet);
  function savedSelection(d: Drama) {
    const s=defaultSelection();
    s.serverId=selectionPrefs["source:"+d.pluginId];
    s.resolverServers=Object.fromEntries(Object.entries(selectionPrefs)
      .filter(([k])=>k.startsWith("resolver:")).map(([k,v])=>[k.slice(9),v]));
    return s;
  }
  function saveSelection(m: PreparedMedia) {
    selection = resolvedSelection(m,selection);
    const before=JSON.stringify(selectionPrefs);
    for (const [kind,c] of [["source",m.choices.source],["resolver",m.choices.resolver]] as const) {
      if (!c) continue;
      const k=kind+":"+c.pluginId;
      if (c.serverId) selectionPrefs[k]=c.serverId;
      else delete selectionPrefs[k];
    }
    if (JSON.stringify(selectionPrefs)!==before) void remember("playbackServers",{...selectionPrefs});
  }
  const prefetch = new NextEpisode({
    prepare:(params,id)=>hpp<PreparedMedia>("media.prepare",{...params,requestId:id},{notifyAuth:false}),
    release:releaseMedia,
    cancel:(id)=>{void hpp("cancel",{requestId:id}).catch(quiet);},
    stopWarm:sessionId=>{void hpp("media.preload.cancel",{sessionId}).catch(quiet);},
    activate:sessionId=>hpp("media.activity",{sessionId,playing:true}),
    warm: async (m,params,signal)=>{
      if (signal.aborted || paused() || !alive) return false;
      const args=params.args as {mediaId:string;episodeId:string;playlistId:string};
      const saved=await hpp("library.progress.get",{pluginId:params.id,mediaId:args.mediaId,
        episodeId:args.episodeId,playlistId:args.playlistId});
      if (signal.aborted || paused() || !alive) return false;
      const r=await hpp("media.preload",{sessionId:m.sessionId,positionSec:saved?.positionSec||0});
      return r.bytes>0;
    },
  });
  function clearWarm() { warmKey=""; prefetch.clear(); }
  function argsFor(t:Target, reason:"play"|"preload") {
    const {serverId,...rest}=selection;
    const {drama:d}=t;
    const item = d.kind==="live" ? {channelId:d.mediaId} : d.kind==="article" ? {articleId:d.mediaId}
      : {mediaId:d.mediaId,episodeId:t.episode?.id,playlistId:t.playlist || undefined};
    return {id:d.pluginId,...rest,args:{...item,serverId,reason,maxHeight:HEIGHT[settings().defaultQuality]}};
  }
  function offerNext() {
    if (!settings().autoNext || !target || target.drama.kind!=="media" || position<2 || !duration() ||
        duration()-position>50 || paused() || buffering()) return;
    const next=activePlaylist().episodes[activeEpisode()];
    if (!next || next.locked) return;
    const t={...target, episode:next};
    const key=offerKey(t);
    if (warmKey===key && duration()-position>10) return;
    warmKey=key;
    prefetch.offer(key,argsFor(t,"preload"),duration()-position<10);
  }
  let lastWrite = Promise.resolve();
  function save(event:"start"|"pause"|"heartbeat"|"end") {
    if (!target?.episode || (!playing && event==="pause") || (ended && event!=="end")) return;
    lastSave=Date.now();
    lastWrite = saveProgress(target.drama,target.playlist,target.episode.id,position,duration(),event);
  }
  function activity(m:PreparedMedia, on:boolean) {
    void hpp("media.activity",{...stamp(m),playing:on}).catch(quiet);
  }
  function stop() {
    if (playing) save("pause");
    playing=false;
    const m=media();
    if (m) activity(m,false);
  }
  function cancel() {
    ++revision;
    if (pending) void hpp("cancel",{requestId:pending}).catch(quiet);
    pending="";
  }
  function closeMpv(m:PreparedMedia) {
    if (!mpv()) return;
    mpv.set(false);
    void invoke("player",{action:"close",...stamp(m)}).catch(quiet);
    activity(m,false);
  }
  function release() {
    stop();
    const m=media();
    if (m) {
      closeMpv(m);
      releaseMedia(m.sessionId);
    }
    video=undefined; loaded=false;
    media.set(null);
    resetSubtitles();
  }
  function resetSubtitles() {
    ++trackTicket;
    subtitleLoad?.abort();
    subtitleLoad=undefined;
    cues.set([]); subtitle.set(-1);
  }
  async function setSubtitle(index:number) {
    resetSubtitles();
    restoreTrack=index;
    const track=media()?.playback.subtitles?.[index];
    if (!track) return;
    const token=trackTicket;
    subtitle.set(index);
    const abort=subtitleLoad=new AbortController();
    try {
      const response=await fetch(track.url,{signal:abort.signal});
      if (!response.ok) throw new Error("字幕加载失败："+response.status);
      const body=await response.text();
      if (alive && token===trackTicket) cues.set(parseVtt(body));
    } catch (e) {
      if (!alive || token!==trackTicket) return;
      subtitle.set(-1); showToast(pluginError(e));
    }
  }
  function previousProgress(t:Target) {
    const entry=library().find(x=>x.pluginId===t.drama.pluginId && x.mediaId===t.drama.mediaId);
    return entry?.episodeProgress?.find(x=>x.episodeId===t.episode?.id && (x.playlistId || "")===t.playlist)
      ?? (entry?.lastProgress?.episodeId===t.episode?.id && (!entry?.lastProgress?.playlistId || entry.lastProgress.playlistId===t.playlist)
        ? entry?.lastProgress : undefined);
  }
  async function prepare(reason: Reason) {
    const t=target;
    if (!t || !alive) return;
    if (t.episode?.locked || (t.drama.kind==="media" && !t.episode)) {
      failed.set(t.episode?.lockReason || "当前分集不可播放");
      isPlaying.set(false);
      return;
    }
    cancel();
    const n=revision;
    const previous=media();
    const refresh=reason==="refresh" && previous;
    if (reason!=="initial") clearWarm();
    if (previous) { stop(); closeMpv(previous); }
    busy.set(true); failed.set(""); buffering.set(false); progressPreview.set(null); ended=false;
    try {
      await prefsReady;
      if (revision!==n) return;
      if (reason==="initial" && first) { selection=savedSelection(t.drama); first=false; }
      const cache=reason==="initial" ? await prefetch.take(offerKey(t)) : undefined;
      if (revision!==n) { if (cache) releaseMedia(cache.sessionId);return; }
      const action=t.drama.kind+".prepare";
      const result=cache ?? await hpp<PreparedMedia>(refresh?"media.refresh":action,
        {...(refresh?stamp(previous):argsFor(t,"play")),requestId:(pending=requestId())});
      if (revision!==n) {
        if (result.sessionId!==previous?.sessionId) releaseMedia(result.sessionId);
        return;
      }
      if (previous && previous.sessionId!==result.sessionId) releaseMedia(previous.sessionId);
      saveSelection(result);
      choices.set(result.choices);
      lastTick=Date.now(); loaded=false;
      if (t.drama.kind==="live") position=0;
      else if (reason==="initial" && !position) position=Math.max(0, result.playback.resumeSec || 0);
      currentTimeSec.set(position);
      duration.set(result.playback.durationSec || t.episode?.durationSec || previousProgress(t)?.durationSec || 0);
      media.set(result);
      // A renewed long-lived URL can expire again later (especially live).
      // Do not reset the bounded decoder-error retry on each failed refresh.
      if (refresh && previous.playback.expiresAt && previous.playback.expiresAt <= Date.now()+5000 &&
        result.playback.expiresAt && result.playback.expiresAt > Date.now()+30000) refreshed=false;
      const tracks=result.playback.subtitles ?? [];
      const selected=restoreTrack===-1 ? -1 : restoreTrack!==undefined && tracks[restoreTrack] ?
        restoreTrack : tracks.findIndex(x=>x.default);
      void setSubtitle(selected);
    } catch (e) {
      if (revision!==n) return;
      const err=e as {playbackChoices?: PreparedMedia["choices"]; code?:string};
      if (err.playbackChoices) choices.set(err.playbackChoices);
      if (err.playbackChoices?.external || failureBlocked.has(err.code || "")) release();
      failed.set(pluginError(e));
      isPlaying.set(false);
    } finally {
      if (revision===n) { pending=""; busy.set(false); wake(); }
    }
  }
  function open(t:Target) {
    const previous=target;
    cancel(); release();
    if (previous?.drama.id!==t.drama.id || previous.playlist!==t.playlist) {
      clearWarm(); first=true;
    }
    const saved=previousProgress(t);
    target=t; position=currentTimeSec() || (saved && !saved.completed ? saved.positionSec : 0);
    duration.set(t.episode?.durationSec || saved?.durationSec || t.drama.episodeDurationSec || 0);
    selection=first ? defaultSelection():selection;
    choices.set(null);
    restoreTrack=undefined; refreshed=false; ended=false; attempts.clear(); warmKey="";
    lastSave=0;
    panel.set(null); progressPreview.set(null); failed.set(""); busy.set(false);
    if (isPlaying()) void prepare("initial");
    else if (t.episode?.locked) failed.set(t.episode.lockReason || "当前分集不可播放");
    wake();
  }
  function cannotPlay() {
    if (busy()) return true;
    if (!target || target.episode?.locked || (target.drama.kind==="media" && !target.episode)) {
      isPlaying.set(false);
      return true;
    }
    return false;
  }
  function select(update:Partial<Selection>) {
    if (cannotPlay()) return;
    selection={...selection,...update};
    refreshed=false; attempts.clear(); panel.set(null);
    void prepare("switch"); isPlaying.set(true);
  }
  function retry() {
    if (cannotPlay()) return;
    refreshed=false; attempts.clear();
    void prepare(media()?"refresh":"initial"); isPlaying.set(true);
  }
  function broken(message:string) {
    if (!alive || busy() || failed() || mpv() || !media()) return;
    if (!refreshed) { refreshed=true; void prepare("refresh"); return; }
    const c=choices();
    const alternate=settings().playbackFallback && c && chooseFallback(c,selection,attempts);
    if (alternate) { selection=alternate; void prepare("fallback"); return; }
    stop();
    failed.set(message || "系统解码失败，请尝试兼容播放或切换线路");
    buffering.set(false); isPlaying.set(false); cleanMode.set(false); wake();
  }
  function attach(node:VideoRef) { video=node; }
  function seek(sec:number) {
    progressPreview.set(null);
    if (!video || !loaded || !canSeek() || !Number.isFinite(sec)) return;
    position=Math.min(Math.max(0,sec),Math.max(0,duration()-.1));
    ended=false; lastTick=Date.now();
    video.seek(position);
    currentTimeSec.set(position);
    wake();
  }
  function onLoad(seconds:number) {
    if (!alive || busy() || !media()) return;
    loaded=true; lastTick=Date.now(); buffering.set(false);
    if (Number.isFinite(seconds) && seconds>0) duration.set(seconds);
    if (position>0 && canSeek()) seek(position);
  }
  function onProgress(current:number, seconds:number) {
    if (!alive || busy() || !media() || !loaded || failed() || mpv() || ended || !Number.isFinite(current)) return;
    if (Number.isFinite(seconds) && seconds>0) duration.set(seconds);
    if (paused()) return;
    if (Math.abs(position-current)>.005) { lastTick=Date.now(); buffering.set(false); }
    position=Math.max(0,current);
    currentTimeSec.set(position);
    if (!playing) {
      playing=true; activity(media()!,true);
      save(lastSave?"heartbeat":"start");
    } else if (Date.now()-lastSave>12000) save("heartbeat");
    offerNext();
  }
  async function advance(auto=false) {
    const key=startKey(), ep=activeEpisode();
    if (!activePlaylist().episodes[ep] && activePlaylist().next) await loadMoreEpisodes();
    if (!alive || key!==startKey()) return;
    const next=activePlaylist().episodes[ep];
    if (!next || next.locked) {
      if (!auto || next?.locked) showToast(next?.lockReason || (next?.locked?"下一集暂不可播":"已经是最后一集"));
      return;
    }
    selectEpisode(ep+1);
  }
  function onEnd() {
    if (!alive || busy() || !media() || ended || mpv()) return;
    ended=true; position=duration()||position; currentTimeSec.set(position);
    save("end"); playing=false; activity(media()!,false); isPlaying.set(false);
    if (settings().autoNext) void advance(true);
  }
  async function compatibility() {
    const m=media();
    if (!m || busy() || mpv()) return;
    stop(); isPlaying.set(false); panel.set(null); mpv.set(true);
    try {
      await invoke("player",{action:"open",...stamp(m),position:target?.drama.kind==="live"?0:position,
        speed:parseFloat(playbackSpeed()),volume:volume(),muted:muted(),subtitle:subtitle()});
      if (!alive || media()!==m || !mpv()) {
        void invoke("player",{action:"close",...stamp(m)}).catch(quiet);
        return;
      }
      activity(m,true);
    } catch(e) {
      if (media()!==m) return;
      mpv.set(false); failed.set(pluginError(e));
    }
  }
  const clock=setInterval(()=>{
    const m=media();
    if (!m || busy()) return;
    if (mpv()) {
      if (!pollBusy) {
        pollBusy=true;
        void invoke<{running:boolean;error?:boolean}>("player",{action:"poll",...stamp(m)})
          .then(r=>{
            if (!alive || media()!==m || !mpv() || r.running) return;
            activity(m,false); mpv.set(false);
            if (r.error) failed.set("兼容播放器未能播放，请切换播放流或重试");
          }, e=>{ if (media()===m) { closeMpv(m); failed.set(pluginError(e)); } })
          .finally(()=>{pollBusy=false;});
      }
      return;
    }
    if (paused()) return;
    const now=Date.now();
    if (m.playback.expiresAt && m.playback.expiresAt<now+5000 && !refreshed) {
      refreshed=true;void prepare("refresh");return;
    }
    if (now-lastTick>22000) broken("播放等待超时，请检查网络、切换线路或使用兼容播放");
  },1000);
  let previousKey="";
  effect(()=>{
    const k=startKey();
    if (previousKey===k) return;
    previousKey=k;
    untracked(()=>open({drama:activeDrama(),playlist:activePlaylist().id,episode:currentEpisode()}));
  });
  effect(()=>{
    const wants=isPlaying();
    untracked(()=>{
      if (!wants) return;
      if (mpv() && media()) closeMpv(media()!);
      if (failed() && !busy()) retry();
      else if (!media() && !busy()) void prepare("initial");
      else if (ended) { ended=false;seek(0); }
    });
  });
  effect(()=>{
    const pause=paused();
    untracked(()=>{
      if (pause) { if (playing) stop(); if (!ended && !busy()) clearWarm(); }
      else { lastTick=Date.now();wake(); }
    });
  });
  effect(()=>{if (!settings().autoNext || suspended()) untracked(clearWarm);});
  effect(()=>{if (cleanMode() || suspended()) panel.set(null);});
  const stopChange=onHppChange(type=>{if (type==="hpp.changed") clearWarm();});
  const stopAuth=onPluginAuthSuccess(()=>{ clearWarm();if (failed()) retry(); });
  keyHandler=(key:string)=>{
    // A popup owns directional keys: do not seek or switch recommendations
    // behind a focused option / vertical volume control.
    if (panel() && ["arrowleft","arrowright","arrowup","arrowdown"].includes(key.toLowerCase())) return true;
    switch(key.toLowerCase()) {
      case "escape":
        if (panel()) panel.set(null);
        else if (wide()) leaveMode();
        else return false;
        break;
      case "f": enterMode("full");break;
      case "arrowleft": seek(position-10);break;
      case "arrowright": seek(position+10);break;
      default:return false;
    }
    return true;
  };
  // Give the local history write a chance to finish before stdio is torn
  // down. NSH bounds all quit promises to 200 ms; page cleanup owns release.
  const stopQuit=Application.on("quit",()=>{
    if (playing) { save("pause"); playing=false; }
    return lastWrite;
  });
  cleanup(()=>{
    stopQuit();
    alive=false; keyHandler=undefined;
    if (normal) leaveMode();
    stopMode(); stopAuth(); stopChange(); cancel(); clearWarm(); release();
    clearInterval(clock); if (timer) clearTimeout(timer);
  });
  return {media,choices,duration,busy,buffering,failed,progressPreview,bufferedTime,subtitle,caption,
    mpv,paused,controls,panel,openPanel,canSeek,canNext,label,wide,wake,leaveMode,enterMode,
    setSubtitle,select,retry,attach,seek,onLoad,onProgress,advance,onEnd,broken,compatibility,
    selectResolverServer:(id:string,server:string)=>select({resolverServers:{...selection.resolverServers,[id]:server},resolverStreamIndex:0}),
    leaveCompatibility:()=>{const m=media(); if(m) closeMpv(m);},
    confirmExternal:()=>{
      const item=choices()?.external;
      if (!item) return;
      if (item.expiresAt && item.expiresAt<Date.now()) { showToast("地址已过期，请重新解析");return; }
      void invoke("open_external_media",{url:item.url}).catch(e=>showToast(pluginError(e)));
    },
  };
}
