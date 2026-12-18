import { host, mount, signal, Text, View } from "nsh";
import { Window } from "nsh/desktop";
import { MobilePlayer, handleMobilePlayerBack } from "../src/mobile/player/Player";
import { activeDrama, activeEpisode, installed, isPlaying, recommendations, settings, rememberDrama } from "../src/state/store";
import { dramaOf } from "../src/data/model";

const detail={id:"fixture",title:"安卓播放样片",description:"这是真实播放交互用的合成样片。",type:"movie" as const,
  playlists:[{id:"main",label:"原画",episodes:[
    {id:"first",label:"样片一",index:1,durationSec:80},
    {id:"second",label:"样片二",index:2,durationSec:80},
    {id:"locked",label:"锁定的样片",index:3,durationSec:80,locked:true,lockReason:"这一集未开放"},
  ]}]};
if(host.params?.defaultSpeed==="1.25x")settings.update(s=>({...s,defaultSpeed:"1.25x"}));
const plugin={meta:{id:"fixture.android",name:"本机样片",version:"1.0.0",protocol:1 as const},
  methods:["media.getDetail","media.resolvePlayback","comments.list"],enabled:true,status:"ready" as const,
  endpoint:null,revision:"fixture"};
const item=dramaOf(plugin,detail,"media",detail);
rememberDrama(item);installed.set([plugin]);
recommendations.set(host.params?.twoRecommendations
  ? [item,rememberDrama(dramaOf(plugin,{id:"other",title:"下一部样片",type:"movie"}))]
  : [item]);
activeDrama.set(item);activeEpisode.set(1);isPlaying.set(true);

function Fixture(){
  const active=signal(true), exits=signal(0);
  host.on("android.back",()=>{if(!handleMobilePlayerBack())exits.update(x=>x+1);});
  host.on<{active:boolean}>("fixture.tab",e=>active.set(e.active));
  return <View style={{flex:1}}>
    <Text style={{height:0}}>{exits()?"离开播放器":""}</Text>
    <MobilePlayer active={active()} preview={host.params.preview===true} onBack={()=>exits.update(x=>x+1)} onSearch={()=>{}}/>
  </View>;
}
mount(()=><Window id="main" title="Android player test"><Fixture/></Window>);
