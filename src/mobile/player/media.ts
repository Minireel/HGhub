import { batch, cleanup, computed, effect, host, nativeComponent, signal, untracked, type NativeComponentRef } from "nsh";
import { hpp, invoke, onPluginAuthSuccess, pluginError, releaseMedia, requestId, type PreparedMedia } from "../../bridge";
import { activeDrama, activeEpisode, activePlaylist, currentEpisode, currentTimeSec,
  isPlaying, library, loadMoreEpisodes, remember, saveProgress, selectEpisode, settings, showToast } from "../../state/store";
import { captionAt, chooseFallback, defaultSelection, parseVtt, resolvedSelection, type Cue, type Selection } from "../../player/media";
import { NextEpisode } from "../../player/nextEpisode";
import type { Drama } from "../../data/model";
import type { Episode } from "../../protocol";

type Identity={sessionId:string;version:number};
type NativeSource=Identity & {url:string;format:"hls"|"progressive"};
type Loaded=Identity & {duration:number;width:number;height:number};
type Progress=Identity & {currentTime:number;duration:number;bufferedSec?:number;playing?:boolean;width?:number;height?:number};
type Failure=Identity & {message?:string;code?:string};
export const NativeMedia=nativeComponent<{
  source:NativeSource|null; paused:boolean; muted:boolean; volume:number; rate:number;
  fit:"contain"|"cover"; viewport:{scale:number;x:number;y:number};
},{
  load:Loaded; progress:Progress; buffer:Identity&{isBuffering:boolean};
  error:Failure; end:Identity; firstFrame:Identity; size:Identity&{width:number;height:number};
}>("hghub.media",{
  props:["source","paused","muted","volume","rate","fit","viewport"],
  events:["load","progress","buffer","error","end","firstFrame","size"],
});
export type NativeMediaRef = NativeComponentRef;
type Target={drama:Drama;playlist:string;episode?:Episode};
type Reason="initial"|"switch"|"refresh"|"fallback";
const heights={"4K HDR":2160,"1080P":1080,"720P":720};
const stamp=(m:PreparedMedia):Identity=>({sessionId:m.sessionId,version:m.version});
const key=(t:Target)=>JSON.stringify([t.drama.id,t.playlist,t.episode?.id]);
const noop=()=>{};
const blocked=new Set(["AUTH_REQUIRED","AUTH_EXPIRED","CONTENT_LOCKED","CANCELLED","NOT_FOUND","RATE_LIMITED"]);

export function useMobileMedia(active:()=>boolean) {
  const media=signal<PreparedMedia|null>(null);
  const source=computed<NativeSource|null>(()=>{const m=media();return m&&{...stamp(m),url:m.url,format:m.format};});
  const size=signal({width:0,height:0});
  const duration=signal(0);
  const buffered=signal(0);
  const preparing=signal(false), buffering=signal(false), ready=signal(false), rendered=signal(false);
  const error=signal(""), foreground=signal(true);
  const choices=signal<PreparedMedia["choices"]|null>(null);
  const subtitle=signal(-1), cues=signal<Cue[]>([]);
  const caption=computed(()=>captionAt(cues(),currentTimeSec()));
  const paused=computed(()=>!isPlaying() || !active() || !foreground() || !!error() || preparing());
  const seekable=computed(()=>active() && foreground() && activeDrama().kind!=="live" && !!media() && ready() && duration()>0 && !preparing() && !error());
  const episodeIndex=()=>activeEpisode()-1;
  const canAdvance=(delta:-1|1)=>{
    const list=activePlaylist(), i=episodeIndex()+delta;
    return activeDrama().kind==="media" && (i>=0 && i<list.episodes.length || delta===1 && !!list.next);
  };
  let video:NativeComponentRef|undefined, target:Target|undefined;
  let select=defaultSelection(), attempts=new Set<string>(), refreshed=false;
  let alive=true, ticket=0, pending="", position=0, clockAt=0, lastSave=0, lastOrigin=0;
  let playing=false, ended=false, openPreferred=true;
  let desiredSubtitle:number|undefined, captionHandle:AbortController|undefined;
  let remembered:Record<string,string>={};
  let warmKey="";
  const getPreference=invoke<{playbackServers?:Record<string,string>}>("prefs_get")
    .then(p=>{remembered=p.playbackServers??{};},noop);
  const stopLifecycle=host.on<{active:boolean;pip?:boolean}>("android.lifecycle", e=>foreground.set(!!e?.active || !!e?.pip));
  const advance=async (delta:-1|1)=>{
    if (!active() || !canAdvance(delta) || !target) return;
    const before=key(target), i=episodeIndex()+delta;
    if (!activePlaylist().episodes[i] && delta===1) await loadMoreEpisodes();
    if (!active() || !target || key(target)!==before) return;
    const next=activePlaylist().episodes[i];
    if (next?.locked) showToast(next.lockReason || "该集未开放");
    else if (next) selectEpisode(i+1);
  };
  function attach(node:NativeComponentRef) {video=node;}
  function report(event:"start"|"heartbeat"|"pause"|"end") {
    if (!target?.episode) return;
    lastSave=Date.now();
    void saveProgress(target.drama,target.playlist,target.episode.id,position,duration(),event);
  }
  function activity(m:PreparedMedia,on:boolean) {
    void hpp("media.activity",{...stamp(m),playing:on}).catch(noop);
  }
  function stop() {
    const m=media();
    if (playing) {report("pause");if(m)activity(m,false);}
    playing=false;
  }
  function cancelPending() {
    ++ticket;if(pending)void hpp("cancel",{requestId:pending}).catch(noop);pending="";
  }
  function resetCaption() {captionHandle?.abort();captionHandle=undefined;cues.set([]);subtitle.set(-1);}
  async function setSubtitle(i:number) {
    resetCaption(); desiredSubtitle=i;
    const track=media()?.playback.subtitles?.[i];
    if (!track) return;
    subtitle.set(i);
    const token=captionHandle=new AbortController();
    try {
      const response=await fetch(track.url,{signal:token.signal});
      if (!response.ok) throw new Error("字幕暂不可用");
      const data=await response.text();
      if(alive && !token.signal.aborted && captionHandle===token)cues.set(parseVtt(data));
    } catch {
      if (alive && !token.signal.aborted && captionHandle===token) {subtitle.set(-1);showToast("字幕暂不可用");}
    }
  }
  function clearMedia() {
    stop(); const m=media(); if(m)releaseMedia(m.sessionId);
    batch(()=>{media.set(null);ready.set(false);rendered.set(false);resetCaption();});
  }
  function argsFor(t:Target, reason:"play"|"preload") {
    const {serverId,...rest}=select;
    const d=t.drama;
    const item=d.kind==="live"?{channelId:d.mediaId}:d.kind==="article"?{articleId:d.mediaId}:
      {mediaId:d.mediaId,episodeId:t.episode?.id,playlistId:t.playlist || undefined};
    return {id:d.pluginId,...rest,args:{...item,serverId,reason,maxHeight:heights[settings().defaultQuality]}};
  }
  const warm=new NextEpisode({
    prepare:(params,id)=>hpp<PreparedMedia>("media.prepare",{...params,requestId:id},{notifyAuth:false}),
    release:releaseMedia,
    cancel:(id)=>{void hpp("cancel",{requestId:id}).catch(noop);},
    stopWarm:(sessionId)=>{void hpp("media.preload.cancel",{sessionId}).catch(noop);},
    activate:(sessionId)=>hpp("media.activity",{sessionId,playing:true}),
    warm:async(m,params,signal)=>{
      if(signal.aborted || paused())return false;
      const args=params.args as {mediaId:string;episodeId:string;playlistId:string};
      const saved=await hpp("library.progress.get",{pluginId:params.id,...args});
      if(signal.aborted || paused())return false;
      return (await hpp("media.preload",{sessionId:m.sessionId,positionSec:saved?.positionSec||0})).bytes>0;
    },
  });
  const nextKey=(t:Target)=>JSON.stringify([key(t),select]);
  function clearWarm(){warmKey="";warm.clear();}
  function maybeWarm() {
    if (!settings().autoNext || !target || target.drama.kind!=="media" || position<2 ||
      !duration() || duration()-position>50 || paused() || buffering()) return;
    const ep=activePlaylist().episodes[activeEpisode()];
    if(!ep || ep.locked)return;
    const next={...target,episode:ep}, k=nextKey(next);
    if(k===warmKey && duration()-position>10) return;
    warmKey=k;warm.offer(k,argsFor(next,"preload"),duration()-position<10);
  }
  function prior(t:Target) {
    const row=library().find(e=>e.pluginId===t.drama.pluginId&&e.mediaId===t.drama.mediaId);
    return row?.episodeProgress?.find(p=>p.episodeId===t.episode?.id && (p.playlistId||"")===t.playlist)
      ?? (row?.lastProgress?.episodeId===t.episode?.id && (!row?.lastProgress?.playlistId || row.lastProgress.playlistId===t.playlist)
        ? row?.lastProgress : undefined);
  }
  async function prepare(reason:Reason) {
    const t=target;
    if(!alive || !t || !t.drama.id || !active())return;
    if(t.episode?.locked || t.drama.kind==="media" && !t.episode) {
      error.set(t.episode?.lockReason || "当前分集不可播放");isPlaying.set(false);return;
    }
    cancelPending(); const n=ticket;
    const prev=media(), refresh=reason==="refresh" && prev;
    stop(); if(reason!=="initial") clearWarm();
    batch(()=>{preparing.set(true);ready.set(false);rendered.set(false);buffering.set(false);error.set("");ended=false;resetCaption();});
    try {
      await getPreference;
      if(n!==ticket)return;
      if(openPreferred) {
        select={...defaultSelection(),serverId:remembered["source:"+t.drama.pluginId],
          resolverServers:Object.fromEntries(Object.entries(remembered).filter(([k])=>k.startsWith("resolver:")).map(([k,v])=>[k.slice(9),v]))};
        openPreferred=false;
      }
      const cache=reason==="initial"?await warm.take(nextKey(t)):undefined;
      if(n!==ticket){if(cache)releaseMedia(cache.sessionId);return;}
      const result=cache??await hpp<PreparedMedia>(refresh?"media.refresh":t.drama.kind+".prepare",
        {...(refresh?stamp(refresh):argsFor(t,"play")),requestId:(pending=requestId())});
      if(n!==ticket){if(result.sessionId!==prev?.sessionId)releaseMedia(result.sessionId);return;}
      if(prev&&prev.sessionId!==result.sessionId)releaseMedia(prev.sessionId);
      select=resolvedSelection(result,select);
      const before=JSON.stringify(remembered);
      for(const [prefix,c] of [["source",result.choices.source],["resolver",result.choices.resolver]] as const) {
        if(!c)continue;
        if(c.serverId)remembered[prefix+":"+c.pluginId]=c.serverId;else delete remembered[prefix+":"+c.pluginId];
      }
      if(before!==JSON.stringify(remembered))void remember("playbackServers",{...remembered});
      if(refresh&&refresh.playback.expiresAt&&refresh.playback.expiresAt<Date.now()+5000&&
        result.playback.expiresAt&&result.playback.expiresAt>Date.now()+30000)refreshed=false;
      if(t.drama.kind==="live")position=0;
      else if(reason==="initial" && position<=0) position=Math.max(0,result.playback.resumeSec||0);
      lastOrigin=position;clockAt=Date.now();
      const tracks=result.playback.subtitles??[];
      const track=desiredSubtitle!==undefined ? desiredSubtitle : tracks.findIndex(x=>x.default);
      batch(()=>{
        pending="";preparing.set(false);media.set(result);choices.set(result.choices);
        currentTimeSec.set(position);
        duration.set(result.playback.durationSec||t.episode?.durationSec||prior(t)?.durationSec||0);
      });
      void setSubtitle(track);
    } catch(e) {
      if(n!==ticket)return;
      const fault=e as {code?:string;playbackChoices?:PreparedMedia["choices"]};
      if(fault?.playbackChoices)choices.set(fault.playbackChoices);
      if (fault?.playbackChoices?.external || blocked.has(fault?.code||"")) clearMedia();
      error.set(pluginError(e));isPlaying.set(false);
    } finally {
      if(n===ticket){pending="";preparing.set(false);}
    }
  }
  function accept(e:Identity) {
    const m=media();return alive && !preparing() && m && e.sessionId===m.sessionId && e.version===m.version;
  }
  function updateSize(e:{width?:number;height?:number}) {
    if(e.width && e.height && (size().width!==e.width||size().height!==e.height))size.set({width:e.width,height:e.height});
  }
  function onLoad(e:Loaded) {
    if(!accept(e) || ready())return;
    updateSize(e);
    if(Number.isFinite(e.duration)&&e.duration>0)duration.set(e.duration);
    ready.set(true);clockAt=Date.now();
    if(position>0 && seekable())seek(position);
  }
  function onProgress(e:Progress) {
    if(!accept(e) || ended || !Number.isFinite(e.currentTime) || error())return;
    updateSize(e);
    if(Number.isFinite(e.duration)&&e.duration>0)duration.set(e.duration);
    if(Number.isFinite(e.bufferedSec)) buffered.set(Math.max(0,e.bufferedSec!));
    if(paused() || !ready() || e.playing===false)return;
    if(Math.abs(lastOrigin-e.currentTime)>.005){clockAt=Date.now();lastOrigin=e.currentTime;}
    position=Math.max(0,e.currentTime);currentTimeSec.set(position);
    if(!playing){playing=true;activity(media()!,true);report(lastSave?"heartbeat":"start");}
    else if(Date.now()-lastSave>10000)report("heartbeat");
    maybeWarm();
  }
  function onEnd(e:Identity) {
    if(!accept(e)||ended)return;
    ended=true;position=duration()||position;currentTimeSec.set(position);report("end");
    playing=false;activity(media()!,false);isPlaying.set(false);
    if(settings().autoNext)void advance(1);
  }
  function seek(time:number) {
    if(!seekable()||!Number.isFinite(time))return;
    position=Math.max(0,Math.min(time,duration()-.15));ended=false;clockAt=Date.now();
    video?.command("seek",position);currentTimeSec.set(position);
  }
  function toggle() {
    if(error() || preparing() || !active() || target?.episode?.locked)return;
    if(ended)seek(0);
    isPlaying.update(x=>!x);
  }
  function retry() {
    if(preparing() || target?.episode?.locked)return;
    attempts.clear();refreshed=false;void prepare(media()?"refresh":"initial");isPlaying.set(true);
  }
  function selectRoute(update:Partial<Selection>) {
    if(preparing() || target?.episode?.locked)return;
    select={...select,...update};attempts.clear();refreshed=false;void prepare("switch");isPlaying.set(true);
  }
  function broken(message?:string) {
    if(!alive || !active() || !media() || preparing() || error())return;
    if(!refreshed){refreshed=true;void prepare("refresh");return;}
    const c=choices(), alternative=settings().playbackFallback&&c&&chooseFallback(c,select,attempts);
    if(alternative){select=alternative;void prepare("fallback");return;}
    stop();buffering.set(false);error.set(message||"请检查网络或切换播放线路");isPlaying.set(false);
  }
  const watchdog=setInterval(()=>{
    const m=media();
    if(!m||paused()||ended)return;
    const now=Date.now();
    if(m.playback.expiresAt && m.playback.expiresAt<now+5000 && !refreshed) {
      refreshed=true;void prepare("refresh");
    } else if(now-clockAt>24000)broken("等待播放超时，请检查网络或切换线路");
  },1000);
  const targetKey=computed(()=>key({drama:activeDrama(),playlist:activePlaylist().id,episode:currentEpisode()}));
  effect(()=>{
    targetKey();
    untracked(()=>{
      const old=target, t={drama:activeDrama(),playlist:activePlaylist().id,episode:currentEpisode()};
      if(old && key(old)===key(t))return;
      cancelPending();clearMedia();
      if(old?.drama.id!==t.drama.id||old.playlist!==t.playlist){clearWarm();openPreferred=true;}
      target=t;const saved=prior(t);
      position=currentTimeSec()||(saved&&!saved.completed?saved.positionSec:0);
      lastOrigin=position;lastSave=0;attempts.clear();ended=false;refreshed=false;desiredSubtitle=undefined;warmKey="";
      batch(()=>{
        currentTimeSec.set(position);duration.set(t.episode?.durationSec||saved?.durationSec||0);
        size.set({width:0,height:0});buffered.set(0);choices.set(null);preparing.set(false);buffering.set(false);
        error.set(t.episode?.locked?t.episode.lockReason||"该集未开放":"");
      });
      if(t.drama.id && isPlaying() && active() && !t.episode?.locked)void prepare("initial");
    });
  });
  effect(()=>{
    const play=isPlaying()&&active()&&foreground();
    untracked(()=>{if(play){clockAt=Date.now();if(!media()&&!preparing()&&!error())void prepare("initial");}
      else {stop();clearWarm();}});
  });
  const stopAuth=onPluginAuthSuccess(id=>{if(error()&&target?.drama.pluginId===id)retry();});
  cleanup(()=>{alive=false;stopLifecycle();stopAuth();clearInterval(watchdog);cancelPending();clearWarm();clearMedia();});
  return {media,source,size,duration,buffered,preparing,buffering,ready,rendered,error,foreground,choices,subtitle,caption,paused,seekable,
    canAdvance,advance,attach,onLoad,onProgress,onEnd,updateSize,accept,toggle,retry,seek,broken,setSubtitle,selectRoute,
    selectResolverServer:(id:string,idOnServer:string)=>selectRoute({resolverServers:{...select.resolverServers,[id]:idOnServer},resolverStreamIndex:0}),
    external:()=>{
      const offer=choices()?.external;
      if(!offer||!active())return;
      if(offer.expiresAt&&offer.expiresAt<Date.now())showToast("地址已过期，请重新解析");
      else void invoke("open_external_media",{url:offer.url}).catch(e=>showToast(pluginError(e)));
    }};
}
