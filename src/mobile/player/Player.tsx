import { batch, cleanup, computed, effect, host, Image, reduceMotion, safeAreaInsets, Scroll, signal,
  Text, untracked, View, type GestureResponderEvent, type ViewStyle } from "nsh";
import { Button, Input, Slider } from "nsh/base";
import { Haptics } from "nsh/mobile";
import { invoke, pluginError } from "../../bridge";
import { activeDrama, activeEpisode, activePlaylist, addComment, commentError, commentLoading, commentsMore,
  currentEpisode, currentTimeSec, history, playDramaFrom, customComments, drawerTab, favorites, isPlaying, loadComments, loadMoreEpisodes,
  loadReplies, muted, opening, recommendations, selectEpisode, settings, showToast, switchPlaylist,
  toastMessage, toggleCommentLike, toggleFavorite, volume } from "../../state/store";
import { MotionSurface, motionMs } from "../../ui/Motion";
import warmStage from "./assets/stage.svg";
import { CinemaArtwork } from "../../ui/CinemaArtwork";
import { Icon as CoreIcon, type IconName } from "../../ui/Icon";
import { MobileHomeScope } from "../HomeScope";
import bookmarkIcon from "./assets/bookmark.svg";
import bookmarkSolidIcon from "./assets/bookmark-solid.svg";
import lockIcon from "./assets/lock.svg";
import listIcon from "./assets/list.svg";
import moreIcon from "./assets/more.svg";
import compressIcon from "./assets/compress.svg";
import { streamName } from "../../player/media";
import { IDLE_ZOOM, PlayerGestures, type Point, type Swipe, type Zoom } from "./gestures";
import { NativeMedia, useMobileMedia } from "./media";

const ownIcons={bookmark:bookmarkIcon,"bookmark-solid":bookmarkSolidIcon,lock:lockIcon,list:listIcon,ellipsis:moreIcon,minimize:compressIcon};
type PlayerIconName=IconName|keyof typeof ownIcons;
function Icon(p:{name:PlayerIconName;size:number;color:string}) {
  return <If when={ownIcons[p.name as keyof typeof ownIcons]} else={<CoreIcon name={p.name as IconName} color={p.color} size={p.size}/>}>
    {a=><Image src={a()} style={{width:p.size,height:p.size,tintColor:p.color}}/>}
  </If>;
}

type Panel="detail"|"episodes"|"comments"|"playback"|"more";
type Player=ReturnType<typeof useMobileMedia>;
const white="#f7f7fa", secondary="rgba(255,255,255,.71)", gold="#e9c991", ink="#141923";
const shade="rgba(21,23,32,.90)";
const layer={position:"absolute",left:0,right:0,top:0,bottom:0} satisfies ViewStyle;
const row={flexDirection:"row",alignItems:"center"} satisfies ViewStyle;
const speedOptions=[.5,.75,1,1.25,1.5,2];
export const mobileImmersive=signal(false);
export const mobilePlayerPip=signal(false);
export const mobileWatching=signal(false);
let back:(()=>boolean)|undefined;
export const handleMobilePlayerBack=()=>back?.()??false;
export type MobilePlayerProps={
  active?:boolean; preview?:boolean; insetsHandled?:boolean;
  onBack:()=>void;
  onSearch:()=>void;
  onFullscreenChange?:(immersive:boolean)=>void;
  onOpenDetail?:(id:string)=>void;
};
export function formatClock(value:number) {
  const s=Math.max(0,Math.floor(Number.isFinite(value)?value:0)), h=Math.floor(s/3600);
  return (h ? h + ":" : "")+String(Math.floor(s/60)%60).padStart(2,"0")+":"+String(s%60).padStart(2,"0");
}
function touchPoint(e:{identifier:number;pageX:number;pageY:number}):Point {
  return {id:e.identifier,x:e.pageX,y:e.pageY};
}
function touches(e:GestureResponderEvent, ending=false) {
  return e.touches.filter(t=>!ending || !e.changedTouches.some(c=>c.identifier===t.identifier)).map(touchPoint);
}

function PlayerButton(p:{icon:PlayerIconName;label:string;text?:string;press:()=>void;size?:number;fill?:boolean;chosen?:boolean;disabled?:boolean}) {
  return <Button hitSlop={Math.max(0,(44-(p.size??44))/2)} accessibilityLabel={p.label} disabled={p.disabled} accessibilityState={{selected:p.chosen,disabled:p.disabled}}
    onPress={p.press} style={{width:p.text?undefined:(p.size??44),height:p.size??44,minWidth:36,flexShrink:0,
      paddingHorizontal:p.text?10:0,borderRadius:999,opacity:p.disabled ? .35 : 1,backgroundColor:p.chosen?gold:p.fill?shade:"transparent",
      transitionProperty:"transform, opacity",transitionDuration:motionMs(120),
      ...row,justifyContent:"center",gap:6}}
    activeStyle={{opacity:.77,scale:.96}}>
    <Icon name={p.icon} size={(p.size||44)>=62?27:p.text?14:20} color={p.chosen?ink:white}/>
    <If when={p.text}>{s=><Text style={{color:p.chosen?ink:white,fontSize:12,fontWeight:"600"}}>{s()}</Text>}</If>
  </Button>;
}
function Action(p:{icon:PlayerIconName;text:string;label?:string;chosen?:boolean;press:()=>void}) {
  return <Button onPress={p.press} accessibilityLabel={p.label||p.text} accessibilityState={{selected:p.chosen}}
    style={{alignItems:"center",gap:3,width:44,transitionProperty:"transform",transitionDuration:motionMs(120)}} activeStyle={{opacity:.75,scale:.96}}>
    <View style={{width:40,height:40,borderRadius:20,alignItems:"center",justifyContent:"center",backgroundColor:p.chosen?"#1f2634":shade}}>
      <Icon name={p.icon} size={19} color={p.chosen?"#9cb2cf":white}/>
    </View>
    <Text style={{fontSize:10.5,color:"#c4c8d1"}}>{p.text}</Text>
  </Button>;
}
function Chip(p:{label:string;chosen?:boolean;disabled?:boolean;press:()=>void}) {
  return <Button onPress={p.press} disabled={p.disabled} accessibilityState={{selected:p.chosen}}
    hitSlop={{top:3,bottom:3}} accessibilityLabel={p.label} style={{paddingHorizontal:12,minHeight:38,maxWidth:290,justifyContent:"center",
        alignItems:"center",borderRadius:11,backgroundColor:p.chosen?gold:"#272b36",opacity:p.disabled ? .52 : 1}}
    activeStyle={{opacity:.79}}>
    <Text style={{numberOfLines:1,fontSize:12,fontWeight:p.chosen?"600":"500",color:p.chosen?ink:white}}>{p.label}</Text>
  </Button>;
}

/** This drag owns its own transparent hit target (separate from screen gestures).
 * An OS cancel never seeks, for portrait, landscape or while scrubbing a sheet. */
function ScrubBar(p:{edge?:boolean;duration:number;time:number;buffered:number;disabled?:boolean;preview:(n:number|null)=>void;seek:(n:number)=>void}) {
  const width=signal(1);
  let held:{id:number;x:number;origin:number;span:number}|null=null;
  const fraction=(t:number)=>p.duration>0?Math.max(0,Math.min(1,t/p.duration)):0;
  const target=(e:GestureResponderEvent)=>held?Math.min(Math.max(0,(e.pageX-held.origin)/held.span),1)*p.duration:0;
  function cancel(){held=null;p.preview(null);}
  effect(()=>{if(p.disabled)cancel();});
  cleanup(cancel);
  return <View testID="mobile-seek" role="adjustable" accessibilityLabel="播放进度"
    accessibilityValue={{min:0,max:p.duration,now:p.time,text:formatClock(p.time)}}
    accessibilityState={{disabled:p.disabled}}
    accessibilityActions={[{name:"increment",label:"快进 10 秒"},{name:"decrement",label:"快退 10 秒"}]}
    onAccessibilityAction={e=>{if(!p.disabled)p.seek(p.time+(e.actionName==="increment"?10:-10));}}
    onLayout={e=>width.set(e.bounds.size.width)}
    onTouchStart={e=>{
      if(p.disabled)return;
      if(e.touches.length>1){cancel();return;}
      held={id:e.identifier,x:e.pageX,origin:e.pageX-e.locationX,span:width()};
      p.preview(target(e));e.stopPropagation();
    }}
    onTouchMove={e=>{if(held?.id===e.identifier){p.preview(target(e));e.stopPropagation();}}}
    onTouchEnd={e=>{
      if(held?.id!==e.identifier)return;
      const sec=target(e);cancel();if(!p.disabled)p.seek(sec);e.stopPropagation();
    }}
    onTouchCancel={cancel} style={{flex:1,minHeight:p.edge?12:30,justifyContent:p.edge?"flex-end":"center",paddingHorizontal:0}}>
    <View style={{height:3,borderRadius:3,backgroundColor:"rgba(255,255,255,.28)",pointerEvents:"none"}}>
      <View style={{height:3,width:width()*fraction(p.buffered),borderRadius:3,backgroundColor:"rgba(255,255,255,.38)"}}/>
      <View style={{position:"absolute",left:0,top:0,height:3,width:width()*fraction(p.time),borderRadius:3,backgroundColor:white}}/>
      <If when={!p.edge}><View style={{position:"absolute",left:width()*fraction(p.time),top:-2,height:7,width:7,borderRadius:4,backgroundColor:white,
        transform:[{translateX:-3.5}]}}/></If>
    </View>
  </View>;
}

export function MobilePlayer(props:MobilePlayerProps) {
  const active=()=>props.active!==false;
  const localFull=signal(false);
  const preview=()=>props.preview!==false && !localFull();
  const viewport=signal({width:1,height:1});
  const landscape=()=>viewport().width>viewport().height;
  const safe=safeAreaInsets();
  const insets=()=>props.insetsHandled?{top:0,bottom:0,left:0,right:0}:safe();
  const immersive=mobileImmersive, pip=mobilePlayerPip;
  const show=signal(true), idle=signal(false), locked=signal(false), panel=signal<Panel|null>(null);
  const holding=signal(false), armed=signal(false), speedLocked=signal(false);
  let preferredRate=settings().defaultSpeed;
  const nominalRate=signal(parseFloat(preferredRate));
  effect(()=>{
    const next=settings().defaultSpeed;
    if(next!==preferredRate){preferredRate=next;nominalRate.set(parseFloat(next));}
  });
  const rate=()=>speedLocked()||holding()?2:nominalRate();
  const zoom=signal<Zoom>({...IDLE_ZOOM});
  const swipe=signal<Swipe>({offset:0,height:1,settling:false});
  const fitCover=signal(false);
  const gesturePreview=signal<number|null>(null), barPreview=signal<number|null>(null);
  const time=()=>barPreview()??gesturePreview()??currentTimeSec();
  const p=useMobileMedia(active);
  const drama=activeDrama;
  const seen=()=>favorites().includes(drama().id);
  const canFit=()=>!preview() && p.size().width>0 && p.size().height>0;
  const videoLandscape=()=>p.size().width>p.size().height;
  const canComment=()=>drama().methods.includes("comments.list");
  const canEpisode=()=>drama().kind==="media";
  const fit=()=>!preview() ? (fitCover()?"cover":"contain") : !landscape()&&p.size().height>p.size().width?"cover":"contain";
  const hidden=()=>!show()||idle()||locked()||pip();
  const controls=()=>!hidden()&&active();
  let rotateRequested=false, lastLandscape=landscape(), rotateExitUntil=0, quitTimer:ReturnType<typeof setTimeout>|undefined;
  let idleTimer:ReturnType<typeof setTimeout>|undefined;
  const wake=()=>{
    idle.set(false);clearTimeout(idleTimer);
    if(immersive() && landscape() && isPlaying() && !locked() && !panel()) idleTimer=setTimeout(()=>idle.set(true),2800);
  };
  const allowed=()=>active() && p.foreground() && !locked() && !panel() && !pip();
  const feed=recommendations;
  const feedIndex=()=>feed().findIndex(d=>d.id===drama().id);
  const hasOtherRecommendations=()=>!opening()&&feed().length>1;
  const nav=(dir:-1|1)=>{
    if(!preview()){void p.advance(dir);return;}
    if(!hasOtherRecommendations())return;
    const list=feed(), i=feedIndex();
    const item=list[i<0?0:(i+dir+list.length)%list.length];
    if(item.id!==drama().id)void playDramaFrom(item.id,{autoplay:settings().homeAutoPlay,feed:true});
  };
  const adjacent=(d:-1|1)=>preview()?hasOtherRecommendations():p.canAdvance(d);
  const gesture=new PlayerGestures({
    allowed,
    metrics:()=>({...viewport(),time:currentTimeSec(),duration:p.seekable()?p.duration():0}),
    zoom, reduced:reduceMotion, adjacent,
    onBegin:()=>clearTimeout(idleTimer), onFinish:wake,
    onHold:(held,a)=>{
      if(held&&!holding()) {try {Haptics.impact("light");} catch { /* Optional system feedback. */ }}
      batch(()=>{holding.set(held);armed.set(a);});
    },
    onSpeedLock:()=>{speedLocked.set(true);showToast("已锁定 2.0x 倍速 · 点顶部标签解除",2200);},
    onPreview:gesturePreview.set,
    onSeek:p.seek,onZoom:zoom.set,onSwipe:swipe.set,onAdvance:nav,
    onSingle:()=>{if(idle()) wake();else show.update(x=>!x);},
    onDouble:()=>{p.toggle();wake();},
  });
  function toggleFit() {
    if(zoom().scale>1.05){zoom.set({...IDLE_ZOOM});fitCover.set(false);}
    else fitCover.update(x=>!x);
  }
  const fitLabel=()=>zoom().scale>1.05?"还原缩放 ("+zoom().scale.toFixed(1)+"x)":fit()==="contain"?"放大铺满":"完整适应";
  function setImmersive(v:boolean) {
    if(v===immersive())return;
    batch(()=>{immersive.set(v);show.set(true);panel.set(null);});
    props.onFullscreenChange?.(v);
    if(!v && (rotateRequested || landscape())) {
      // Leave fullscreen first, then release the temporary portrait request.
      rotateRequested=false;rotateExitUntil=Date.now()+1700;clearTimeout(quitTimer);
      void invoke("orientation",{mode:"portrait"}).catch(()=>{});
      quitTimer=setTimeout(()=>{quitTimer=undefined;if(!immersive())void invoke("orientation",{mode:"system"}).catch(()=>{});},600);
    }
    gesture.cancel();wake();
  }
  function lockControls(){gesture.cancel();panel.set(null);locked.set(true);}
  function unlock(){locked.set(false);show.set(true);wake();}
  function openPanel(n:Panel) {
    gesture.cancel();panel.set(n);wake();
    if(n==="comments"){drawerTab.set("comments");if(!customComments()[drama().id])void loadComments();}
  }
  function openDetail(){
    if(!immersive() && props.onOpenDetail)props.onOpenDetail(drama().id);
    else openPanel("detail");
  }
  function enterWatch(){
    if(!preview())return;
    localFull.set(true);panel.set(null);show.set(true);gesture.cancel();
  }
  function navigateBack() {if(!handleMobilePlayerBack())props.onBack();}
  back=()=>{
    if(!active())return false;
    if(panel()){panel.set(null);wake();return true;}
    if(locked()){unlock();return true;}
    if(immersive()){setImmersive(false);return true;}
    if(!show()||idle()){show.set(true);wake();return true;}
    if(localFull() && props.preview!==false){localFull.set(false);return true;}
    return false;
  };
  async function enterPip() {
    if(!p.media()){showToast("开始播放后可开启画中画");return;}
    panel.set(null);gesture.cancel();pip.set(true);
    try {await invoke("pip",{width:p.size().width||16,height:p.size().height||9});}
    catch(e) {pip.set(false);showToast(pluginError(e));}
  }
  const stopPip=host.on<{active:boolean}>("android.pip",e=>{pip.set(!!e?.active);if(!e?.active)wake();});
  effect(()=>{
    const isLandscape=landscape(), usable=viewport().width>1&&viewport().height>1, visible=active(), isPreview=preview();
    if(!usable)return;
    untracked(()=>{
      if(lastLandscape===isLandscape)return;
      lastLandscape=isLandscape;
      gesture.cancel(true);
      if(visible && !isPreview) {
        if(isLandscape && !quitTimer && Date.now()>=rotateExitUntil)setImmersive(true);
        else if(!isLandscape && immersive() && !rotateRequested)setImmersive(false);
      }
    });
  });
  effect(()=>{
    if (!active() || !immersive() || preview() || !videoLandscape() || landscape() || rotateRequested)return;
    rotateRequested=true;
    void invoke("orientation",{mode:"landscape"}).catch(e=>showToast(pluginError(e)));
  });
  effect(()=>mobileWatching.set(active()&&!preview()));
  effect(()=>{
    if(active())return;
    untracked(()=>{
      const wasImmersive=immersive();
      batch(()=>{localFull.set(false);immersive.set(false);locked.set(false);idle.set(false);show.set(true);panel.set(null);});
      clearTimeout(quitTimer);quitTimer=undefined;
      if(wasImmersive||rotateRequested)void invoke("orientation",{mode:"system"}).catch(()=>{});
      rotateRequested=false;
    });
  });
  effect(()=>{
    active();immersive();landscape();isPlaying();locked();panel();
    untracked(wake);
  });
  effect(()=>{if(!allowed())untracked(()=>{gesture.cancel();barPreview.set(null);});});
  effect(()=>{
    const s=p.source(); // Media refresh/episode/source resets transforms, never orientation changes.
    untracked(()=>{gesture.cancel(true);fitCover.set(false);if(!s){barPreview.set(null);}});
  });
  effect(()=>{if(p.error())untracked(()=>{show.set(true);idle.set(false);gesture.cancel();});});
  cleanup(()=>{
    back=undefined;stopPip();clearTimeout(idleTimer);clearTimeout(quitTimer);
    gesture.cancel(true);
    const wasWide=immersive();
    batch(()=>{immersive.set(false);pip.set(false);mobileWatching.set(false);});
    if(wasWide||rotateRequested)void invoke("orientation",{mode:"system"}).catch(()=>{});
  });
  const qualityLabel=()=>{const c=p.choices()?.resolver??p.choices()?.source; const chosen=c?.streams.find(x=>x.index===c.streamIndex);return chosen?streamName(chosen):"";};
  const label=()=>currentEpisode()?.label||currentEpisode()?.title||(canEpisode()?"第 "+activeEpisode()+" 集":drama().pluginName);
  const neighbor=(dir:-1|1)=>{
    if(!preview()) {
      const e=activePlaylist().episodes[activeEpisode()-1+dir];return e?.label||e?.title||(dir<0?"上一集":"下一集");
    }
    const all=feed(), i=feedIndex();
    return all[(Math.max(0,i)+dir+all.length)%all.length]?.title||(dir<0?"上一条":"加载下一条…");
  };
  function watch(){enterWatch();if(!isPlaying()&&!p.error())p.toggle();}
  function cycleRate(){
    if(speedLocked()){speedLocked.set(false);return;}
    const sequence=[1,1.25,1.5,2];nominalRate.set(sequence[(sequence.indexOf(nominalRate())+1)%sequence.length]);
  }
  const continueLabel=()=>{
    if(!canEpisode())return "进入播放";
    const resume=history().some(h=>h.dramaId===drama().id && h.position>0);
    const total=drama().item.totalEpisodes||(!activePlaylist().next && activePlaylist().episodes.length);
    return (resume?"继续观看 · "+label():"观看完整剧集")+(total?" · 共 "+total+" 集":"");
  };
  const compact=()=>viewport().height<530;
  return <View testID="mobile-player" style={{flex:1,backgroundColor:"#000",overflow:"hidden"}}
    onLayout={e=>{const next=e.bounds.size; if(next.width!==viewport().width||next.height!==viewport().height)viewport.set(next);}}>
    {/* Keep the Media3 surface and its ancestors still. A swipe moves only the indicator. */}
    <View testID="mobile-video-stage" style={{...layer,pointerEvents:"none",backgroundColor:"#000"}}>
      <NativeMedia testID="native-android-media" ref={p.attach} source={p.source()} paused={p.paused()}
        muted={muted()} volume={volume()/100} rate={rate()} fit={fit()}
        viewport={{scale:zoom().scale,x:zoom().x,y:zoom().y}}
        style={{...layer,pointerEvents:"none"}}
        onLoad={p.onLoad} onProgress={p.onProgress} onEnd={p.onEnd}
        onSize={e=>{if(p.accept(e))p.updateSize(e);}}
        onFirstFrame={e=>{if(p.accept(e))p.rendered.set(true);}}
        onBuffer={e=>{if(p.accept(e))p.buffering.set(e.isBuffering);}}
        onError={e=>{if(p.accept(e))p.broken(e.message);}}/>
      <If when={!pip() && !p.rendered() && !!drama().id}>
        <View testID="mobile-video-artwork" style={{...layer,pointerEvents:"none"}}>
          <If when={preview() && !drama().cover && !drama().item.backdrop} else={<CinemaArtwork drama={drama()} variant="stage" borderRadius={0}/>}>
            <Image src={warmStage} style={{...layer,width:"100%",height:"100%",objectFit:"cover"}}/>
          </If>
        </View>
      </If>

    </View>
    <If when={swipe().offset!==0 && !pip() && !reduceMotion()}>
      <View testID="mobile-swipe-hint" style={{...layer,pointerEvents:"none",justifyContent:"center",alignItems:"center"}}>
        <Text style={{numberOfLines:1,maxWidth:"82%",fontSize:15,fontWeight:"600",color:white,padding:12,borderRadius:16,
          backgroundColor:"rgba(0,0,0,.74)",transform:[{translateY:Math.max(-24,Math.min(24,swipe().offset*.12))}],
          transitionProperty:"transform",transitionDuration:swipe().settling?220:0,transitionTimingFunction:"cubic-bezier(.2,.7,.2,1)"}}>
          {neighbor(swipe().offset<0?1:-1)}
        </Text>
      </View>
    </If>
    <View style={{...layer,pointerEvents:"box-none"}}>
      <If when={!pip()}>
        <View testID="video-gestures" style={{...layer}} onTouchStart={e=>gesture.start(touches(e),touchPoint(e))}
          onTouchMove={e=>gesture.move(touches(e),touchPoint(e))}
          onTouchEnd={e=>gesture.end(touches(e,true),touchPoint(e))}
          onTouchCancel={e=>gesture.end([],touchPoint(e),true)}/>
      </If>

      <If when={!pip() && !!p.caption()}>
        <View style={{position:"absolute",left:22+insets().left,right:22+insets().right,
          bottom:insets().bottom+(controls()?(preview()?210:124):24),alignItems:"center",pointerEvents:"none"}}>
          <Text style={{fontSize:landscape()?17:15,backgroundColor:"rgba(0,0,0,.70)",color:white,
            borderRadius:8,paddingHorizontal:12,paddingVertical:5,textAlign:"center"}}>{p.caption()}</Text>
        </View>
      </If>
      <If when={gesturePreview()!==null}>
        <View style={{...layer,pointerEvents:"none",alignItems:"center",justifyContent:"center",gap:4}}>
          <Text style={{fontSize:34,fontWeight:"700",color:white,textShadow:"0 2px 12px #000"}}>{formatClock(time())}</Text>
          <Text style={{fontSize:12,color:secondary,textShadow:"0 2px 8px #000"}}>/ {formatClock(p.duration())}</Text>
        </View>
      </If>
      <If when={!pip() && !locked() && !!p.error()}>
        <View style={{...layer,pointerEvents:"box-none",alignItems:"center",justifyContent:"center"}}>
          <View role="alert" style={{alignItems:"center",gap:10,padding:18,margin:20,borderRadius:13,maxWidth:320,backgroundColor:"rgba(0,0,0,.78)"}}>
            <Text style={{fontSize:13,fontWeight:"600",color:white}}>视频暂时无法加载</Text>
            <Text style={{numberOfLines:3,fontSize:11,color:secondary,textAlign:"center"}}>{p.error()}</Text>
            <If when={!currentEpisode()?.locked}><Chip label="重新加载" press={p.retry}/></If>
            <If when={p.choices()}>
              <Chip label="画质与线路" press={()=>openPanel("playback")}/>
            </If>
            <If when={p.choices()?.external}><Chip label="确认用外部应用播放" press={p.external}/></If>
          </View>
        </View>
      </If>
      <If when={!pip() && !locked() && !p.error() && (p.preparing() || p.buffering()&&!p.paused())}>
        <View style={{...layer,pointerEvents:"none",alignItems:"center",justifyContent:"center"}}>
          <Text style={{paddingHorizontal:14,paddingVertical:8,borderRadius:18,backgroundColor:shade,color:secondary,fontSize:12}}>
            {p.preparing()?"正在准备播放…":"正在缓冲…"}
          </Text>
        </View>
      </If>
      <If when={!pip() && !locked() && !p.error() && !p.preparing() && !p.buffering() && p.paused()}>
        <View style={{...layer,pointerEvents:"box-none",alignItems:"center",justifyContent:"center"}}>
          <PlayerButton icon="play" label="播放" size={66} fill press={p.toggle}/>
        </View>
      </If>

      <If when={controls() && preview() && !immersive()}>
        <View style={{position:"absolute",top:0,left:0,right:0,paddingTop:insets().top+4,paddingLeft:insets().left+14,
          paddingRight:insets().right+8,paddingBottom:8,...row,gap:4,
          pointerEvents:"box-none",backgroundImage:"linear-gradient(180deg, rgba(0,0,0,.54), transparent)"}}>
          <View style={{flex:1,height:44,justifyContent:"center"}}>
            <Text style={{fontSize:14.5,color:white,fontWeight:"700"}}>推荐</Text>
          </View>
          <PlayerButton size={36} fill icon="search" label="搜索" press={props.onSearch}/>
          <MobileHomeScope trigger={open=><PlayerButton size={36} fill icon="sliders" label="筛选片源" press={open}/>}/>
        </View>
        <View style={{position:"absolute",left:0,right:0,bottom:0,height:"47%",pointerEvents:"none",
          backgroundImage:"linear-gradient(0deg, rgba(9,10,13,.96) 0%, rgba(9,10,13,.60) 38%, transparent 100%)"}}/>
        <View style={{position:"absolute",right:insets().right+10,bottom:insets().bottom+62,gap:compact()?2:12,
          flexDirection:compact()?"row":"column",alignItems:"center"}}>
          <If when={!compact()&&feed().length>1&&feedIndex()>=0}>
            <View style={{alignItems:"center",borderRadius:20,backgroundColor:shade}}>
              <PlayerButton size={30} icon="chevron-up" label="上一部" disabled={opening()} press={()=>nav(-1)}/>
              <Text style={{fontSize:9.5,color:"#949aa6"}}>{feedIndex()+1}/{feed().length}</Text>
              <PlayerButton size={30} icon="chevron-down" label="下一部" disabled={opening()} press={()=>nav(1)}/>
            </View>
          </If>
          <Action icon={muted()?"volume-mute":"volume"} text={muted()?"静音":"声音"}
            label={muted()?"取消静音":"静音"} press={()=>muted.update(x=>!x)}/>
          <If when={canEpisode()}>
            <Action icon={seen()?"bookmark-solid":"bookmark"} label={seen()?"取消收藏":"收藏"}
              text={seen()?"已收藏":drama().collectCount||"收藏"} chosen={seen()} press={()=>toggleFavorite(drama().id)}/>
          </If>
          <If when={canComment()}><Action icon="comment" label="剧评" text={drama().item.stats?.comments?.toString()||"剧评"} press={()=>openPanel("comments")}/></If>
          <Action icon="info" text="详情" label="作品详情" press={openDetail}/>
        </View>
        <MotionSurface kind="control" identity={drama().id} style={{position:"absolute",left:insets().left+14,right:insets().right+(compact()?198:64),bottom:insets().bottom+66,gap:5}}>
          <View style={{...row,gap:5,flexWrap:"wrap"}}>
            <Text style={{numberOfLines:1,maxWidth:120,paddingHorizontal:6,paddingVertical:2,backgroundColor:"#1e2330",borderRadius:5,fontSize:10.5,color:"#9cb2cf"}}>{drama().pluginName}</Text>
            <If when={drama().item.type}><Text style={{paddingHorizontal:6,paddingVertical:2,backgroundColor:"#191c25",borderRadius:5,fontSize:10.5,color:"#c5cad4"}}>{drama().format}</Text></If>
            <If when={drama().rating>0}><Text style={{fontSize:11,fontWeight:"600",color:white}}>{drama().rating.toFixed(1)}分</Text></If>
            <If when={drama().genres.length>0&&!compact()}><Text style={{numberOfLines:1,fontSize:10.5,color:"#b2b7c1"}}>{drama().genres.slice(0,2).join(" / ")}</Text></If>
          </View>
          <Button onPress={openDetail} accessibilityLabel="打开作品详情"><Text style={{numberOfLines:1,fontSize:17,lineHeight:23,fontWeight:"700",color:white}}>{drama().title}</Text></Button>
          <If when={drama().synopsis&&!compact()}><Button onPress={openDetail} accessibilityLabel="展开作品简介">
            <Text style={{numberOfLines:2,fontSize:12,lineHeight:17.5,color:"#c4c8d1"}}>{drama().synopsis}</Text>
          </Button></If>
        </MotionSurface>
        <View style={{position:"absolute",left:0,right:0,bottom:insets().bottom}}>
          <Button accessibilityLabel="观看完整作品" onPress={watch} style={{...row,gap:8,minHeight:40,paddingHorizontal:13,
            marginLeft:insets().left+14,marginRight:insets().right+14,borderRadius:12,backgroundColor:"#181b25"}} activeStyle={{scale:.985}}>
            <View style={{width:20,height:20,borderRadius:6,backgroundColor:"#282d3d",alignItems:"center",justifyContent:"center"}}>
              <Icon name={p.paused()?"play":"pause"} size={11} color={white}/>
            </View>
            <Text style={{numberOfLines:1,flex:1,fontSize:12.5,fontWeight:"600",color:white}}>{continueLabel()}</Text>
            <Icon name="chevron-right" size={16} color="#949aa6"/>
          </Button>
          <If when={drama().kind!=="live"} else={<View style={{height:12}}/>}>
            <View style={{height:12}}><ScrubBar edge duration={p.duration()} time={time()} buffered={p.buffered()} disabled={!p.seekable()}
              preview={barPreview.set} seek={p.seek}/></View>
          </If>
        </View>
      </If>

      <If when={controls() && !preview() && !immersive()}>
        <View style={{position:"absolute",top:0,left:0,right:0,...row,gap:4,paddingTop:insets().top+12,
          paddingLeft:insets().left+10,paddingRight:insets().right+10,paddingBottom:24,
          pointerEvents:"box-none",backgroundImage:"linear-gradient(180deg, rgba(0,0,0,.72), transparent)"}}>
          <PlayerButton icon="arrow-left" label="返回" size={36} fill press={navigateBack}/>
          <View style={{flex:1,minWidth:0,gap:2,paddingHorizontal:3}}>
            <View style={{...row,gap:5}}>
              <Text style={{numberOfLines:1,flexShrink:1,fontSize:14.5,fontWeight:"700",color:white}}>{drama().title}</Text>
              <If when={canEpisode()}><Text style={{numberOfLines:1,maxWidth:82,fontSize:10,color:white,backgroundColor:shade,paddingHorizontal:5,borderRadius:4}}>{label()}</Text></If>
            </View>
            <Text style={{numberOfLines:1,fontSize:10.5,color:secondary}}>{[drama().pluginName,qualityLabel()].filter(Boolean).join(" · ")}</Text>
          </View>
          <If when={canEpisode()}><PlayerButton icon={seen()?"bookmark-solid":"bookmark"} label={seen()?"取消收藏":"收藏"} size={36} fill press={()=>toggleFavorite(drama().id)}/></If>
          <If when={canComment()}><PlayerButton icon="comment" label="剧评" size={36} fill press={()=>openPanel("comments")}/></If>
          <PlayerButton icon="ellipsis" label="更多" size={36} fill press={()=>openPanel("more")}/>
        </View>
        <If when={canFit()||zoom().scale>1.05}>
          <View style={{position:"absolute",left:insets().left,right:insets().right,top:"64%",...row,gap:7,
            justifyContent:"center",pointerEvents:"box-none"}}>
            <PlayerButton icon="expand" text={fitLabel()} label={fitLabel()} size={34} fill press={toggleFit}/>
            <If when={videoLandscape()&&!landscape()}>
              <PlayerButton icon="expand" text="横屏全屏" label="横屏全屏" size={34} fill press={()=>setImmersive(true)}/>
            </If>
          </View>
        </If>
        <View style={{position:"absolute",left:0,right:0,bottom:0,paddingLeft:insets().left+18,paddingRight:insets().right+18,
          paddingTop:16,paddingBottom:insets().bottom+12,gap:0,
          pointerEvents:"box-none",backgroundImage:"linear-gradient(0deg, rgba(0,0,0,.70), transparent)"}}>
          <If when={drama().kind!=="live"}>
            <View style={{...row,justifyContent:"space-between"}}>
              <Text style={{color:white,fontSize:11.5}}>{formatClock(time())}</Text>
              <Text style={{color:secondary,fontSize:11.5}}>{formatClock(p.duration())}</Text>
            </View>
          </If>
          <If when={drama().kind!=="live"} else={<Text style={{color:gold,fontSize:12}}>直播</Text>}>
            <View style={{height:28}}><ScrubBar duration={p.duration()} time={time()} buffered={p.buffered()} disabled={!p.seekable()} preview={barPreview.set} seek={p.seek}/></View>
          </If>
          <View style={{...row,justifyContent:"space-between",gap:4}}>
            <View style={{...row,gap:2}}>
              <If when={canEpisode()}><PlayerButton icon="prev" label="上一集" size={36} fill disabled={!p.canAdvance(-1)} press={()=>void p.advance(-1)}/></If>
              <PlayerButton icon={p.paused()?"play":"pause"} label={p.paused()?"开始播放":"暂停播放"} size={40} fill press={p.toggle}/>
              <If when={canEpisode()}><PlayerButton icon="next" label="下一集" size={36} fill disabled={!p.canAdvance(1)} press={()=>void p.advance(1)}/></If>
            </View>
            <View style={{...row,gap:2}}>
              <PlayerButton icon="zap" text={rate()+"x"} label="切换播放速度" fill size={32} press={cycleRate}/>
              <If when={canEpisode()}><PlayerButton icon="list" label="选集" size={34} fill press={()=>openPanel("episodes")}/></If>
              <PlayerButton icon="lock" label="锁定播放控制" size={34} fill press={lockControls}/>
              <PlayerButton icon="expand" label="全屏" size={34} fill press={()=>setImmersive(true)}/>
            </View>
          </View>
        </View>
      </If>

      <If when={controls() && immersive()}>
        <View style={{position:"absolute",top:insets().top+(landscape()?10:8),left:insets().left+12,right:insets().right+12,
          ...row,justifyContent:"space-between",pointerEvents:"box-none"}}>
          <View style={{...row,gap:4}}>
            <If when={canFit()||zoom().scale>1.05}>
              <PlayerButton icon="expand" text={fitLabel()} label={fitLabel()} fill press={toggleFit}/>
            </If>
          </View>
          <View style={{...row,gap:6}}>
            <PlayerButton icon="lock" label="锁定播放控制" fill press={lockControls}/>
            <If when={canEpisode()}><PlayerButton icon="list" label="选集" fill press={()=>openPanel("episodes")}/></If>
            <PlayerButton icon="ellipsis" label="更多" fill press={()=>openPanel("more")}/>
            <PlayerButton icon="minimize" label="退出全屏" fill press={()=>setImmersive(false)}/>
          </View>
        </View>
        <View style={{position:"absolute",bottom:insets().bottom+10,left:insets().left+16,right:insets().right+16,gap:4}}>
          <If when={!landscape()&&drama().kind!=="live"}>
            <View style={{height:26}}>
              <ScrubBar duration={p.duration()} time={time()} buffered={p.buffered()} disabled={!p.seekable()}
                preview={barPreview.set} seek={p.seek}/>
            </View>
          </If>
          <View style={{...row,gap:10}}>
            <PlayerButton icon={p.paused()?"play":"pause"} label={p.paused()?"全屏播放":"全屏暂停"} size={36} fill press={p.toggle}/>
            <Text style={{fontSize:12,color:secondary}}>{drama().kind==="live"?"直播":formatClock(time())}</Text>
            <If when={landscape()&&drama().kind!=="live"} else={<View style={{flex:1}}/>}>
              <ScrubBar duration={p.duration()} time={time()} buffered={p.buffered()} disabled={!p.seekable()}
                preview={barPreview.set} seek={p.seek}/>
            </If>
            <PlayerButton icon="sparkles" label="切换播放速度" text={rate()+"x"} size={36} fill
              chosen={rate()!==1} press={cycleRate}/>
            <If when={drama().kind!=="live"}><Text style={{fontSize:12,color:secondary}}>{formatClock(p.duration())}</Text></If>
          </View>
        </View>
      </If>

      <If when={!pip()&&!locked()&&(holding()||controls()&&(speedLocked()||nominalRate()!==1))}>
        <View style={{position:"absolute",top:insets().top+(landscape()?58:66),left:0,right:0,
          alignItems:"center",pointerEvents:"box-none"}}>
          <PlayerButton icon="sparkles" size={34} fill chosen={speedLocked()}
            label={speedLocked()?"解除倍速锁定":"倍速状态"} press={()=>{
              if(speedLocked()){speedLocked.set(false);showToast("已解除倍速锁定",2000);}
              else if(!holding())nominalRate.set(1);
            }} text={rate()+"x "+(speedLocked()?"已锁定 · 点按解除":holding()?"倍速中 · 松开恢复":"倍速")}/>
        </View>
      </If>
      <If when={holding()&&!pip()}>
        <View style={{position:"absolute",top:"38%",left:0,right:0,alignItems:"center",pointerEvents:"none"}}>
          <Text style={{color:armed()?ink:white,fontWeight:"700",fontSize:12,
            paddingHorizontal:14,paddingVertical:10,borderRadius:12,backgroundColor:armed()?gold:shade}}>
            {armed()?"松开锁定 2.0x":"上滑到此锁定倍速"}
          </Text>
        </View>
      </If>

      <If when={locked()&&!pip()}>
        <View style={{position:"absolute",right:insets().right+12,top:"50%",transform:[{translateY:-22}]}}>
          <PlayerButton icon="lock" label="解锁播放控制" fill press={unlock}/>
        </View>
      </If>
      <If when={!!toastMessage()&&!pip()}>
        <View style={{position:"absolute",left:16,right:16,top:"27%",alignItems:"center",pointerEvents:"none"}}>
          <Text role="status" style={{numberOfLines:2,fontSize:12,color:white,backgroundColor:"#222631",
            maxWidth:"94%",paddingHorizontal:14,paddingVertical:8,borderRadius:14,textAlign:"center"}}>{toastMessage()}</Text>
        </View>
      </If>
    </View>
    <If when={panel()}>
      {(sheet)=><PlayerSheet player={p} panel={sheet()} landscape={landscape()} height={viewport().height} preview={preview()}
        top={insets().top} bottom={insets().bottom} left={insets().left} right={insets().right}
        canComment={canComment()} favorite={seen()} muted={muted()} rate={nominalRate()}
        onPanel={openPanel} onClose={()=>{panel.set(null);wake();}} onLock={lockControls} onPip={enterPip}
        onBack={navigateBack} onWatch={enterWatch} setRate={n=>{speedLocked.set(false);nominalRate.set(n);}}/>}
    </If>
  </View>;
}

type SheetProps={
  player:Player;panel:Panel;landscape:boolean;height:number;preview:boolean;
  top:number;bottom:number;left:number;right:number;canComment:boolean;favorite:boolean;muted:boolean;rate:number;
  onPanel:(p:Panel)=>void;onClose:()=>void;onLock:()=>void;onPip:()=>void;
  onBack:()=>void;onWatch:()=>void;setRate:(n:number)=>void;
};
const headings={detail:"作品详情",episodes:"选集",comments:"评论",playback:"画质与线路",more:"更多播放选项"};
function PlayerSheet(p:SheetProps) {
  const controls=p.player, range=signal(Math.floor((activeEpisode()-1)/30)), summary=signal(false);
  const draft=signal(""), sending=signal(false), help=signal(false);
  const d=activeDrama;
  const entries=()=>activePlaylist().episodes;
  const rows=computed(()=>{
    const cols=p.landscape?8:5, first=Math.max(0,Math.min(range()*30,entries().length||1));
    const out:number[][]=[];
    for(let i=first;i<Math.min(first+30,entries().length);i+=cols)out.push(Array.from({length:Math.min(cols,first+30-i,entries().length-i)},(_,n)=>i+n));
    return out;
  });
  effect(()=>range.set(Math.floor((activeEpisode()-1)/30)));
  async function send() {
    const msg=draft().trim(), id=d().id;
    if(!msg || sending())return;
    sending.set(true);
    try {if(await addComment(id,msg) && d().id===id && draft().trim()===msg)draft.set("");}
    finally{sending.set(false);}
  }
  return <View testID="mobile-player-sheet" role="dialog" accessibilityLabel={headings[p.panel]} style={{...layer,justifyContent:"flex-end"}}>
    <Button accessibilityLabel="收起播放面板" onPress={p.onClose} style={{...layer,backgroundColor:"rgba(0,0,0,.52)"}} />
    <MotionSurface kind="modal" style={{height:Math.max(160,Math.min(p.height*.76,p.height-p.top-12)),borderTopLeftRadius:24,borderTopRightRadius:24,
      backgroundColor:"#1b1e28",paddingBottom:p.bottom,paddingLeft:p.left,paddingRight:p.right,overflow:"hidden"}}>
      <View style={{height:4,width:34,borderRadius:3,backgroundColor:"#484b52",marginTop:9,alignSelf:"center"}}/>
      <View style={{...row,paddingTop:5,paddingHorizontal:18,paddingBottom:4,gap:8}}>
        <Text style={{flex:1,fontSize:17,fontWeight:"700",color:white}}>{headings[p.panel]}</Text>
        <PlayerButton label="关闭播放面板" icon="x" size={40} press={p.onClose}/>
      </View>
      <Scroll style={{flex:1,minHeight:0}} contentStyle={{paddingHorizontal:18,paddingBottom:20,gap:14}}>
        <If when={p.panel==="detail"}>
          <View style={{flexDirection:"row",gap:14}}>
            <View style={{width:96,height:136,borderRadius:13,overflow:"hidden"}}>
              <CinemaArtwork drama={d()} variant="thumb" borderRadius={13}/>
            </View>
            <View style={{flex:1,minWidth:0,gap:6,justifyContent:"center"}}>
              <Text style={{numberOfLines:3,fontSize:22,lineHeight:28,fontWeight:"700",color:white}}>{d().title}</Text>
              <Text style={{numberOfLines:2,fontSize:12,color:secondary}}>{[d().pluginName,d().year||"",d().region,d().format].filter(Boolean).join(" · ")}</Text>
              <If when={d().rating>0}><Text style={{fontSize:16,color:gold,fontWeight:"600"}}>{d().rating.toFixed(1)} 分</Text></If>
            </View>
          </View>
          <Text style={{numberOfLines:summary()?undefined:4,fontSize:14,color:secondary,lineHeight:23}}>{d().synopsis}</Text>
          <If when={d().synopsis.length>65}>
            <Chip label={summary()?"收起简介":"展开简介"} press={()=>summary.update(v=>!v)}/>
          </If>
          <View style={{...row,gap:8,flexWrap:"wrap"}}>
            <Chip label={p.preview?"播放正片":"继续播放"} chosen press={()=>{p.onWatch();p.onClose();if(!isPlaying())controls.toggle();}}/>
            <If when={d().kind==="media"}>
              <Chip label="选集" press={()=>p.onPanel("episodes")}/>
              <Chip label={p.favorite?"取消收藏":"本地收藏"} press={()=>toggleFavorite(d().id)}/>
            </If>
            <If when={p.canComment}><Chip label="评论" press={()=>p.onPanel("comments")}/></If>
          </View>
        </If>
        <If when={p.panel==="episodes"}>
          <If when={d().playlists.length>1}>
            <Scroll horizontal scrollbar={false} style={{height:40,flexShrink:0}} contentStyle={{...row,gap:7}}>
              <Each of={d().playlists} key={x=>x.id}>
                {x=><Chip label={x().label||x().id} chosen={activePlaylist().id===x().id} press={()=>switchPlaylist(x().id)}/>}
              </Each>
            </Scroll>
          </If>
          <If when={entries().length>30}>
            <Scroll horizontal scrollbar={false} style={{height:40,flexShrink:0}} contentStyle={{...row,gap:8}}>
              <Each of={Array.from({length:Math.ceil(entries().length/30)},(_,i)=>i)} key={x=>x}>
                {x=><Chip label={(x()*30+1)+"-"+Math.min(entries().length,x()*30+30)} chosen={range()===x()} press={()=>range.set(x())}/>}
              </Each>
            </Scroll>
          </If>
          <View style={{gap:8}}>
            <Each of={rows()} key="index">
              {group=><View style={{...row,gap:8}}>
                <Each of={group()} key={x=>x}>
                  {n=><Button testID={"mobile-ep-"+n()} accessibilityLabel={entries()[n()]?.label||entries()[n()]?.title||"第 "+(n()+1)+" 集"}
                    accessibilityState={{selected:activeEpisode()===n()+1,disabled:!!entries()[n()]?.locked}}
                    onPress={()=>{
                      const e=entries()[n()];
                      if(!e)return;
                      if(e.locked){showToast(e.lockReason||"该集未开放");return;}
                      selectEpisode(n()+1);p.onWatch();p.onClose();
                    }} style={{width:p.landscape?"11.4%":"18.2%",minHeight:46,borderRadius:10,padding:2,
                      alignItems:"center",justifyContent:"center",backgroundColor:activeEpisode()===n()+1?gold:"#292d38"}}>
                    <Text style={{numberOfLines:2,color:activeEpisode()===n()+1?ink:entries()[n()]?.locked?"#92959e":white,fontSize:12,textAlign:"center"}}>
                      {entries()[n()]?.locked?"锁定":entries()[n()]?.label||entries()[n()]?.index||n()+1}
                    </Text>
                  </Button>}
                </Each>
              </View>}
            </Each>
          </View>
          <If when={!!activePlaylist().next}><Chip label="加载更多剧集" press={()=>void loadMoreEpisodes()}/></If>
        </If>
        <If when={p.panel==="comments"}>
          <If when={commentLoading()}><Text style={{fontSize:13,color:secondary}}>正在加载评论…</Text></If>
          <If when={commentError()}><Text style={{fontSize:13,color:secondary}}>{commentError()}</Text></If>
          <Each of={customComments()[d().id]??[]} key={x=>x.id}>
            {c=><View style={{gap:8,borderRadius:12,padding:12,marginLeft:c().parentId?16:0,backgroundColor:"#262a35"}}>
              <View style={{...row,justifyContent:"space-between",gap:9}}>
                <Text style={{numberOfLines:1,color:white,fontWeight:"600",fontSize:12}}>{c().author}</Text>
                <Text style={{color:secondary,fontSize:11}}>{c().time}</Text>
              </View>
              <Text style={{fontSize:13,color:secondary,lineHeight:21}}>{c().content}</Text>
              <View style={{...row,gap:8}}>
                <If when={d().methods.includes("comments.like")}>
                  <Chip label={(c().liked?"已赞 ":"赞 ")+c().likes} chosen={c().liked} press={()=>void toggleCommentLike(c().id)}/>
                </If>
                <If when={!!c().replyCount}><Chip label={"回复 "+c().replyCount} press={()=>void loadReplies(c().id)}/></If>
              </View>
            </View>}
          </Each>
          <If when={commentsMore()&&!commentLoading()}><Chip label="更多评论" press={()=>void loadComments(true)}/></If>
        </If>
        <If when={p.panel==="more"}>
          <View style={{...row,gap:8,flexWrap:"wrap"}}>
            <Chip label="作品详情" press={()=>p.onPanel("detail")}/>
            <If when={d().kind==="media"}><Chip label={p.favorite?"取消收藏":"本地收藏"} chosen={p.favorite} press={()=>toggleFavorite(d().id)}/></If>
            <Chip label="画质与线路" press={()=>p.onPanel("playback")}/>
            <If when={p.canComment}><Chip label="评论" press={()=>p.onPanel("comments")}/></If>
          </View>
          <Text style={{fontSize:13,fontWeight:"600",color:white}}>播放速度</Text>
          <View style={{...row,gap:8,flexWrap:"wrap"}}>
            <Each of={speedOptions} key={x=>x}>
              {n=><Chip label={n()===1?"正常":n()+"×"} chosen={p.rate===n()} press={()=>p.setRate(n())}/>}
            </Each>
          </View>
          <View style={{...row,gap:14}}>
            <Text style={{fontSize:13,color:white}}>音量</Text>
            <Slider style={{flex:1}} min={0} max={100} step={1} value={p.muted?0:volume()}
              accessibilityLabel="音量" onChange={e=>{if(typeof e.value==="number"){volume.set(e.value);muted.set(e.value===0);}}}
              trackStyle={{height:22,justifyContent:"center"}} indicatorStyle={{height:4,borderRadius:2,backgroundColor:"#515662"}}
              rangeStyle={{height:4,borderRadius:2,backgroundColor:gold}} thumbStyle={{width:14,height:14,borderRadius:7,backgroundColor:white}}/>
          </View>
          <View style={{...row,gap:8,flexWrap:"wrap"}}>
            <Chip label="画中画" press={p.onPip}/>
            <Chip label="锁定播放控制" press={p.onLock}/>
            <Chip label={help()?"收起操作说明":"操作说明"} press={()=>help.update(x=>!x)}/>
            <Chip label="退出播放" press={()=>{p.onClose();p.onBack();}}/>
          </View>
          <If when={help()}>
            <Text style={{fontSize:12,color:secondary,lineHeight:20}}>单击显示或隐藏控制 · 双击播放或暂停 · 横滑调整进度 · 长按临时倍速 · 上滑锁定倍速 · 双指缩放画面</Text>
          </If>
        </If>
        <If when={p.panel==="playback"}>
          <If when={controls.choices()} else={<Text style={{fontSize:13,color:secondary}}>开始播放后显示片源提供的线路。</Text>}>
            {c=><>
              <Text style={{fontSize:13,color:secondary}}>片源 · {c().source.name||c().source.pluginId}</Text>
              <View style={{...row,gap:8,flexWrap:"wrap"}}>
                <Each of={c().source.servers} key={s=>s.id}>
                  {s=><Chip label={s().label||s().id} chosen={c().source.serverId===s().id}
                    press={()=>controls.selectRoute({serverId:s().id,streamIndex:0,resolverStreamIndex:0})}/>}
                </Each>
                <Each of={c().source.streams} key={s=>s.index}>
                  {s=><Chip label={streamName(s())} chosen={c().source.streamIndex===s().index}
                    press={()=>controls.selectRoute({streamIndex:s().index,resolverStreamIndex:0})}/>}
                </Each>
              </View>
              <If when={c().resolverRoute}>
                {r=><If when={!r().forced && r().resolvers.length>0}>
                  <Text style={{fontSize:13,color:secondary}}>解析器 · {r().host}</Text>
                  <View style={{...row,gap:8,flexWrap:"wrap"}}>
                    <Each of={r().resolvers} key={x=>x.id}>
                      {x=><Chip label={x().name} chosen={x().id===r().selectedId}
                        press={()=>controls.selectRoute({resolverId:x().id,resolverHost:r().host,resolverStreamIndex:0})}/>}
                    </Each>
                  </View>
                </If>}
              </If>
              <If when={c().resolver}>
                {r=><View style={{...row,gap:8,flexWrap:"wrap"}}>
                  <Each of={r().servers} key={s=>s.id}>
                    {s=><Chip label={s().label||s().id} chosen={r().serverId===s().id}
                      press={()=>controls.selectResolverServer(r().pluginId,s().id)}/>}
                  </Each>
                  <Each of={r().streams} key={s=>s.index}>
                    {s=><Chip label={streamName(s())} chosen={r().streamIndex===s().index}
                      press={()=>controls.selectRoute({resolverStreamIndex:s().index})}/>}
                  </Each>
                </View>}
              </If>
            </>}
          </If>
          <If when={(controls.media()?.playback.subtitles?.length||0)>0}>
            <Text style={{fontSize:13,color:secondary}}>字幕</Text>
            <View style={{...row,gap:8,flexWrap:"wrap"}}>
              <Chip label="关闭字幕" chosen={controls.subtitle()<0} press={()=>void controls.setSubtitle(-1)}/>
              <Each of={controls.media()?.playback.subtitles??[]} key="index">
                {(t,i)=><Chip label={t().label||t().language||"字幕 "+(i()+1)} chosen={controls.subtitle()===i()}
                  press={()=>void controls.setSubtitle(i())}/>}
              </Each>
            </View>
          </If>
        </If>
      </Scroll>
      <If when={p.panel==="comments"&&d().methods.includes("comments.send")}>
        <View style={{...row,gap:8,padding:12,borderTopWidth:1,borderColor:"#373a46"}}>
          <Input accessibilityLabel="评论内容" placeholder="聊聊这部作品…" value={draft()}
            onChange={e=>draft.set(e.value)} onSubmit={send}
            style={{flex:1,minHeight:40,color:white,backgroundColor:"#272b36",paddingHorizontal:12,borderRadius:13,fontSize:13}}/>
          <Chip label="发送" chosen disabled={sending()||!draft().trim()} press={send}/>
        </View>
      </If>
    </MotionSurface>
  </View>;
}
