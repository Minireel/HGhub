import { batch, reduceMotion, Scroll, Text, View, type JSX } from "nsh";
import { Button, Popover, Slider } from "nsh/base";
import type { PlaybackChoices } from "../bridge";
import { muted, playbackSpeed, settings, updateSettings, volume } from "../state/store";
import { CinemaSwitch } from "../ui/Controls";
import { Icon } from "../ui/Icon";
import { motionMs, motionTime, settle } from "../ui/Motion";
import { streamName, defaultSelection } from "./media";
import type { PlaybackPanel, usePlayback } from "./transport";

type Player = ReturnType<typeof usePlayback>;
const speeds = ["0.75x", "1.0x", "1.25x", "1.5x", "2.0x"] as const;
const copy = {
  lines: { title: "播放线路", width: 306 },
  speed: { title: "播放倍速", width: 130 },
  volume: { title: "音量", width: 76 },
  options: { title: "播放设置", width: 286 },
} satisfies Record<PlaybackPanel, {title:string; width:number}>;

function Choice(p: { title:string; chosen?:boolean; wide?:boolean; press:()=>void }) {
  return (
    <Button onPress={p.press} accessibilityLabel={p.title} accessibilityState={{selected:p.chosen}}
      style={{height:30,paddingHorizontal:10,flexDirection:"row",gap:8,
        borderRadius:9,maxWidth:275,alignItems:"center",justifyContent:p.wide?"space-between":"center",
        backgroundColor:p.chosen?"#e0c695":"#252934",transitionProperty:"background-color, transform",
        transitionDuration:motionMs(motionTime.press),transitionTimingFunction:settle}}
      hoverStyle={{backgroundColor:p.chosen?"#ecd6af":"#383f50"}}
      focusVisibleStyle={{borderWidth:1,borderColor:"#e8ca9f"}}
      activeStyle={{scale:reduceMotion()?1:0.96}}>
      <Text style={{fontSize:12,fontWeight:p.chosen?"600":"500",numberOfLines:1,color:p.chosen?"#161921":"#e6e8ef"}}>{p.title}</Text>
      <If when={p.wide && p.chosen}><Icon name="check" size={12} color="#2b241c"/></If>
    </Button>
  );
}

function Routes(p:{player:Player; group:PlaybackChoices; resolver?:boolean}) {
  return (
    <View style={{gap:8}}>
      <Text style={{fontSize:12,color:"#b9c2d4",numberOfLines:1}}>
        {p.resolver?"解析器":"片源"} · {p.group.name||p.group.pluginId}
      </Text>
      <If when={p.group.servers.length}>
        <View style={{flexDirection:"row",flexWrap:"wrap",gap:6}}>
          <Each of={p.group.servers} key={s=>s.id}>
            {(s)=><Choice title={s().label||s().id} chosen={s().id===p.group.serverId}
              press={()=>p.resolver?p.player.selectResolverServer(p.group.pluginId,s().id):
                p.player.select({serverId:s().id,streamIndex:0,resolverStreamIndex:0})}/>}
          </Each>
        </View>
      </If>
      <View style={{flexDirection:"row",flexWrap:"wrap",gap:6}}>
        <Each of={p.group.streams} key={s=>s.index}>
          {(s)=><Choice title={streamName(s())} chosen={s().index===p.group.streamIndex}
            press={()=>p.player.select(p.resolver?{resolverStreamIndex:s().index}:{streamIndex:s().index,resolverStreamIndex:0})}/>}
        </Each>
      </View>
    </View>
  );
}

function LineChoices(props:{player:Player}) {
  const p = props.player;
  return (
    <Scroll style={{maxHeight:312,flexShrink:1}} contentStyle={{gap:13,paddingBottom:4}}>
      <If when={p.choices()} else={
        <Text style={{fontSize:12,color:"#b9c2d4",lineHeight:18}}>
          开始播放后显示片源提供的线路。
        </Text>
      }>
        {(all)=><>
          <Routes player={p} group={all().source}/>
          <If when={all().resolverRoute}>
            {(route)=>(
              <If when={!route().forced && route().resolvers.length}>
                <View style={{gap:8}}>
                  <Text style={{color:"#b9c2d4",fontSize:12}}>选择解析器 · {route().host}</Text>
                  <View style={{flexDirection:"row",gap:6,flexWrap:"wrap"}}>
                    <Each of={route().resolvers} key={r=>r.id}>
                      {(r)=><Choice title={r().name} chosen={r().id===route().selectedId}
                        press={()=>p.select({resolverId:r().id,resolverHost:route().host,resolverStreamIndex:0})}/>}
                    </Each>
                  </View>
                </View>
              </If>
            )}
          </If>
          <If when={all().resolver}>{(group)=><Routes player={p} group={group()} resolver/>}</If>
        </>}
      </If>
    </Scroll>
  );
}

function PlaybackOptions(props:{player:Player}) {
  const p=props.player;
  return (
    <Scroll style={{maxHeight:310,flexShrink:1}} contentStyle={{gap:14,paddingBottom:4}}>
      <If when={p.media()?.playback.subtitles?.length}>
        <View style={{gap:8}}>
          <Text style={{color:"#b9c2d4",fontSize:12}}>字幕</Text>
          <View style={{flexDirection:"row",gap:6,flexWrap:"wrap"}}>
            <Choice title="关闭字幕" chosen={p.subtitle()<0} press={()=>p.setSubtitle(-1)}/>
            <Each of={p.media()?.playback.subtitles ?? []} key="index">
              {(s,i)=><Choice title={s().label||s().language||"字幕 "+(i()+1)} chosen={i()===p.subtitle()} press={()=>p.setSubtitle(i())}/>}
            </Each>
          </View>
        </View>
      </If>
      <View style={{flexDirection:"row",alignItems:"center",justifyContent:"space-between",gap:12}}>
        <Text style={{fontSize:12,color:"#bdc3d0"}}>失败时尝试备用播放流</Text>
        <CinemaSwitch checked={settings().playbackFallback} onChange={v=>updateSettings({playbackFallback:v})}
          accessibilityLabel="失败时尝试备用播放流"/>
      </View>
      <View style={{flexDirection:"row",alignItems:"center",gap:6,flexWrap:"wrap"}}>
        <Choice title="刷新播放" press={()=>{p.openPanel(null);p.retry();}}/>
        <Choice title="恢复默认线路" press={()=>p.select({...defaultSelection(),serverId:undefined,resolverId:undefined,resolverHost:undefined})}/>
        <If when={p.media() && !p.mpv()}><Choice title="兼容窗口" press={p.compatibility}/></If>
      </View>
    </Scroll>
  );
}

// Preserve the pre-mute volume so unmuting never comes back at a loud default.
let lastAudibleVolume = 80;
function VolumeChoices() {
  function setVolume(value: number) {
    if (volume()>0) lastAudibleVolume=volume();
    batch(()=>{volume.set(value);muted.set(value===0);});
  }
  function toggleMute() {
    if (muted() || volume()===0) setVolume(volume()||lastAudibleVolume);
    else muted.set(true);
  }
  return (
    <View style={{alignItems:"center",gap:8,paddingTop:1}}>
      <Text style={{fontSize:12,fontWeight:"600",color:"#eacb92"}}>{muted()?"已静音":volume()+"%"}</Text>
      <Slider axis="vertical" min={0} max={100} step={1} value={muted()?0:volume()} accessibilityLabel="播放音量"
        testID="vertical-volume" onChange={e=>{if(typeof e.value==="number") setVolume(e.value);}}
        trackStyle={{height:112,width:30,alignItems:"center",paddingVertical:5}}
        indicatorStyle={{height:"100%",width:4,backgroundColor:"#454955",borderRadius:2}}
        rangeStyle={{width:4,backgroundColor:"#dfc080",borderRadius:2}}
        thumbStyle={{width:12,height:12,borderRadius:6,backgroundColor:"#f6f4ed"}}/>
      <Button onPress={toggleMute} accessibilityLabel={muted()?"取消静音":"静音"}
        style={{width:34,height:30,borderRadius:8,alignItems:"center",justifyContent:"center"}}
        hoverStyle={{backgroundColor:"#2c3140"}} focusVisibleStyle={{borderWidth:1,borderColor:"#e8ca9f"}}>
        <Icon name={muted()?"volume-mute":"volume"} size={16} color="#eceef2"/>
      </Button>
    </View>
  );
}

export function PlayerPopover(props:{player:Player; kind:PlaybackPanel; trigger:JSX.Element}) {
  const current=copy[props.kind];
  return (
    <Popover open={props.player.panel()===props.kind}
      onOpenChange={({open})=>{
        if(open) props.player.openPanel(props.kind);
        else if(props.player.panel()===props.kind) props.player.openPanel(null);
      }}
      placement="top" align={props.kind==="volume"?"center":"end"} offset={10} margin={12}
      trigger={props.trigger}
      popupStyle={{width:current.width,padding:props.kind==="volume"?9:12,gap:10,
        borderRadius:14,borderCurve:"continuous",backgroundColor:"#1a1d27",
        borderWidth:1,borderColor:"rgba(255,255,255,0.13)",boxShadow:"0 12px 36px rgba(0,0,0,0.48)",
        opacity:1,transform:[{translateY:0},{scale:1}],
        transitionProperty:"opacity, transform",transitionDuration:motionMs(motionTime.overlay),transitionTimingFunction:settle}}
      popupStartingStyle={reduceMotion()?undefined:{opacity:0,transform:[{translateY:5},{scale:0.985}]}}
      popupEndingStyle={reduceMotion()?undefined:{opacity:0,transform:[{translateY:3},{scale:0.99}],
        transitionDuration:motionTime.exit}}>
      <If when={props.player.panel()===null || props.player.panel()===props.kind}>
      <Text style={{fontSize:11,fontWeight:"600",color:"#b9c2d4",textAlign:props.kind==="volume"?"center":"left"}}>{current.title}</Text>
      <If when={props.kind==="lines"}><LineChoices player={props.player}/></If>
      <If when={props.kind==="speed"}>
        <View style={{gap:5}}>
          <Each of={speeds} key={s=>s}>
            {(s)=><Choice title={s()} wide chosen={playbackSpeed()===s()} press={()=>{
              playbackSpeed.set(s()); props.player.openPanel(null);
            }}/>}
          </Each>
        </View>
      </If>
      <If when={props.kind==="volume"}><VolumeChoices/></If>
      <If when={props.kind==="options"}><PlaybackOptions player={props.player}/></If>
      </If>
    </Popover>
  );
}
