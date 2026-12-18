import { mount, View } from "nsh";
import { Window } from "nsh/desktop";
import { RecommendPage } from "../src/pages/RecommendPage";
import { activeDrama, activeEpisode, recommendations, rememberDrama } from "../src/state/store";
import { handlePlayerKey } from "../src/player/transport";
import { dramaOf } from "../src/data/model";

// Deliberately paused, no network fixture: test only the actual desktop controls.
const metadata={id:"movie-1",title:"测试样片",playlists:[{id:"sub",label:"原声",episodes:[
  {id:"episode-9",index:9,label:"序幕",durationSec:180},
  {id:"episode-55",index:55,label:"终章",locked:true,lockReason:"该集未开放"},
]}]};
const item=dramaOf({meta:{id:"example.controls",name:"样片"},methods:["media.getDetail","media.resolvePlayback"]},
  metadata,"media",metadata);
const second=dramaOf({meta:{id:"example.controls",name:"样片"},methods:[]},
  {id:"movie-2",title:"另一部样片"},"media");
rememberDrama(item);
rememberDrama(second);
recommendations.set([item,second]);
activeDrama.set(item);activeEpisode.set(1);
mount(()=><Window id="main" title="Playback controls">
  <View style={{flex:1}} focusable onKeyDown={e=>{handlePlayerKey(e.key);}}>
    <RecommendPage/>
  </View>
</Window>);
