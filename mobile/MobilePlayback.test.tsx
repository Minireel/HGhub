import { expect, open, test } from "nsh/test";
import { canSwipeCommit, gesturePosition, IDLE_ZOOM, PlayerGestures, type Zoom } from "../src/mobile/player/gestures";

test("Android gesture arbitration: single tap, double tap, cancel/commit scrub, one adjacent item, and no action when locked", async()=>{
  let now=0, zoom:Zoom={...IDLE_ZOOM}, allowed=true;
  const log:string[]=[];
  const player=new PlayerGestures({
    allowed:()=>allowed,metrics:()=>({width:400,height:800,time:30,duration:180}),
    zoom:()=>zoom,reduced:()=>true,adjacent:d=>d===1,
    onSingle:()=>log.push("single"),onDouble:()=>log.push("double"),
    onHold:(h,a)=>{if(h)log.push(a?"armed":"hold");},onSpeedLock:()=>log.push("locked"),
    onPreview:n=>{if(n!==null)log.push("preview:"+n);},
    onSeek:n=>log.push("seek:"+n),onZoom:z=>zoom=z,
    onSwipe:()=>{},onAdvance:d=>log.push("advance:"+d),
  },()=>now);
  const at=(x:number,y:number,id=1)=>({x,y,id});
  const start=at(180,420);
  const tap=()=>{player.start([start],start);now+=16;player.end([],start);};
  tap();now+=90;tap();
  expect(log).toEqual(["double"]);
  const moved=at(280,428);
  player.start([start],start);player.move([moved],moved);player.end([],moved,true);
  expect(log).toEqual(["double","preview:35"]);
  player.start([start],start);player.move([moved],moved);player.end([],moved);
  expect(log).toEqual(["double","preview:35","preview:35","seek:35"]);
  const vertical=at(192,240);
  player.start([start],start);now+=110;player.move([vertical],vertical);player.end([],vertical);
  expect(log.slice(-1)).toEqual(["advance:1"]);
  player.start([start],start);now+=100;player.end([],vertical); // No coalesced move dispatched.
  expect(log.filter(l=>l.startsWith("advance")).length).toBe(2);
  // Pinch takes precedence over an already tracking finger and cannot promote
  // the remaining finger to another gesture if the other one lifts first.
  const other=at(260,420,2), far=at(380,420,2);
  player.start([start],start);player.start([start,other],other);player.move([start,far],far);
  player.end([start],far);player.move([vertical],vertical);player.end([],vertical);
  expect(zoom.scale).toBe(2.5);expect(log.filter(l=>l.startsWith("advance")).length).toBe(2);
  allowed=false;player.start([start],start);player.end([],start);
  expect(log.slice(-1)).toEqual(["advance:1"]);
  player.cancel(true);
  expect(zoom.scale).toBe(1);
  expect(canSwipeCommit(30,20,780)).toBe(false);
  expect(canSwipeCommit(35,38,780)).toBe(true);
  expect(gesturePosition(178,400,400,180)).toBe(179.8);
  allowed=true;
  player.start([start],start);
  await new Promise<void>(resolve=>setTimeout(resolve,410));
  player.move([vertical],vertical);player.end([],vertical);
  expect(log.slice(-3)).toEqual(["hold","armed","locked"]);
  player.start([start],start);
  await new Promise<void>(resolve=>setTimeout(resolve,410));
  player.move([vertical],vertical);player.end([],vertical,true);
  expect(log.filter(x=>x==="locked").length).toBe(1);
  player.cancel();
});

type HostCall={command:string;args?:{action?:string;params?:any}};
const mediaID={sessionId:"android-fixture-media",version:1};
function fixtureHost(preview=false,twoRecommendations=false) {
  const calls:HostCall[]=[];
  const host={params:{platform:"android",nativeMedia:true,preview,twoRecommendations,defaultSpeed:"1.25x"},handlers:{
    "hpp.invoke":(raw:unknown)=>{
      const call=raw as HostCall;calls.push(call);
      const {command,args}=call;
      if(command==="media_capabilities")return {ok:true,data:{formats:["progressive","hls"],codecs:["h264"]}};
      if(command==="prefs_get")return {ok:true,data:{}};
      if(command==="hpp_manage"&&args?.action==="call"&&args.params.method==="media.getDetail"){
        return {ok:true,data:{id:"other",title:"下一部样片",type:"movie",playlists:[
          {id:"main",label:"原画",episodes:[{id:"other-first",label:"另一部第一集",index:1,durationSec:80}]}]}};
      }
      if(command==="hpp_manage"&&args?.action==="media.prepare"){
        const id=args.params.args.episodeId;
        return {ok:true,data:{...mediaID,sessionId:id==="first"?mediaID.sessionId:id,url:"http://127.0.0.1:5555/test",format:"progressive",
          providerId:"fixture.android",playback:{durationSec:80,resumeSec:7},
          choices:{source:{pluginId:"fixture.android",servers:[],streamIndex:0,streams:[{index:0,label:"原画"}]}}}};
      }
      if(command==="hpp_manage"&&args?.action==="library.list")return {ok:true,data:[]};
      return {ok:true,data:null};
    },
  }};
  return {host,calls};
}
async function fixture(preview=false,twoRecommendations=false) {
  const {host,calls}=fixtureHost(preview,twoRecommendations);
  const app=await open("./MobilePlayer.fixture.tsx",{platform:"android",width:400,height:810,colorScheme:"dark",safeArea:{top:26,bottom:28,left:8,right:8},host});
  await app.waitUntil(()=>calls.some(x=>x.args?.action==="media.prepare"));
  return {app,calls};
}

test("Android mobile immersive controls respect back priority, insets and stable native source",async()=>{
  const {app,calls}=await fixture();
  expect((app.nativeProps("id:native-android-media")?.props as Record<string,unknown>).rate).toBe(1.25);
  await app.nativeEvent("id:native-android-media","load",{...mediaID,duration:80,width:1280,height:720});
  await app.nativeEvent("id:native-android-media","progress",{...mediaID,duration:80,currentTime:21,bufferedSec:43});
  expect(app.texts()).toContain("00:21");
  expect(app.layout("label:返回")!.y).toBeGreaterThan(26);
  const seek=app.layout("id:mobile-seek")!;
  expect(seek.y+seek.height).toBeLessThan(810-28);
  await app.nativeEvent("id:native-android-media","progress",{...mediaID,version:88,duration:80,currentTime:73});
  expect(app.texts()).not.toContain("01:13");
  await app.press("label:全屏");
  expect(app.shows("label:退出全屏")).toBe(true);
  expect(calls.some(x=>x.command==="orientation"&&(x.args as any).mode==="landscape")).toBe(true);
  await app.setViewport(800,398);
  await app.press("label:选集");
  await app.waitFor("id:mobile-player-sheet");
  await app.press("label:锁定的样片");
  expect(app.texts()).toContain("这一集未开放");
  await app.host.send("android.back");
  expect(app.shows("id:mobile-player-sheet")).toBe(false);
  expect(app.shows("label:退出全屏")).toBe(true);
  expect((app.nativeProps("id:native-android-media")?.props as Record<string,unknown>)?.source).toMatchObject(mediaID);
  await app.press("label:锁定播放控制");
  expect(app.shows("label:解锁播放控制")).toBe(true);
  expect((app.nativeProps("id:native-android-media")?.props as Record<string,unknown>)?.paused).toBe(false);
  await app.host.send("android.back");
  expect(app.shows("label:解锁播放控制")).toBe(false);
  await app.host.send("android.back");
  expect(app.shows("label:退出全屏")).toBe(false);
  expect(calls.filter(x=>x.args?.action==="media.prepare").length).toBe(1);
  await app.host.send("android.lifecycle",{active:false});
  expect((app.nativeProps("id:native-android-media")?.props as Record<string,unknown>)?.paused).toBe(true);
  await app.host.send("android.lifecycle",{active:true});
  expect((app.nativeProps("id:native-android-media")?.props as Record<string,unknown>)?.paused).toBe(false);
});

test("preview shows real format and actions; details and direct watch retain the native handle and cancelled seek", async()=>{
  const {app,calls}=await fixture(true);
  await app.nativeEvent("id:native-android-media","load",{...mediaID,duration:80,width:720,height:1280});
  await app.nativeEvent("id:native-android-media","progress",{...mediaID,duration:80,currentTime:24,bufferedSec:43});
  expect(app.texts()).toContain("推荐");
  expect(app.texts()).toContain("电影"); // Item metadata, never a navigation tab.
  expect(app.shows("label:电影")).toBe(false);
  expect(app.shows("label:全屏观看")).toBe(false);
  expect(app.shows("label:观看完整作品")).toBe(true);
  expect(app.shows("label:剧评")).toBe(true);
  expect(app.shows("label:下一部")).toBe(false);
  await app.press("label:筛选片源");
  expect(app.shows("label:保存选择")).toBe(true);
  await app.press("label:关闭");
  await app.setViewport(320,600);
  const details=app.layout("label:作品详情")!, meta=app.layout("label:打开作品详情")!, cta=app.layout("label:观看完整作品")!;
  expect(meta.x+meta.width).toBeLessThan(details.x);
  expect(details.y+details.height).toBeLessThan(cta.y);
  await app.setViewport(400,810);
  await app.press("label:作品详情");
  await app.waitFor("id:mobile-player-sheet");
  await app.host.send("android.back");
  await app.press("label:观看完整作品");
  expect(app.texts()).toContain("00:24");
  expect(app.shows("label:全屏")).toBe(true);
  expect(app.texts()).not.toContain("推荐");
  await app.touch([{id:9,actions:[
    {type:"down",target:"id:mobile-seek",position:{x:60,y:12}},
    {type:"move",position:{x:165,y:12}},
    {type:"cancel"},
  ]}]);
  expect(app.texts()).toContain("00:24");
  await app.touch([{id:9,actions:[
    {type:"down",target:"id:mobile-seek",position:{x:60,y:12}},
    {type:"move",position:{x:165,y:12}},
    {type:"up"},
  ]}]);
  expect(app.texts()).not.toContain("00:24");
  expect(calls.filter(x=>x.args?.action==="media.prepare").length).toBe(1);
  await app.host.send("android.back");
  expect(app.texts()).toContain("推荐");
});

test("vertical swipes change recommendations in preview and episodes in the full player", async()=>{
  const swipeUp=[{id:7,actions:[
    {type:"down" as const,target:"id:video-gestures",position:{x:185,y:548}},
    {type:"move" as const,position:{x:186,y:440}},
    {type:"move" as const,position:{x:186,y:300}},
    {type:"up" as const},
  ]}];
  const full=await fixture();
  await full.app.nativeEvent("id:native-android-media","load",{...mediaID,duration:80,width:1280,height:720});
  await full.app.touch(swipeUp);
  await full.app.waitFor("样片二");
  await full.app.waitUntil(()=>full.calls.some(c=>c.args?.action==="media.prepare" && c.args.params.args.episodeId==="second"));
  const preview=await fixture(true,true);
  await preview.app.touch(swipeUp);
  await preview.app.waitFor("下一部样片");
  expect(preview.app.shows("label:观看完整作品")).toBe(true);
  await preview.app.waitUntil(()=>preview.calls.some(c=>c.args?.action==="media.prepare" && c.args.params.args.episodeId==="other-first"));
});

test("swipe keeps the video stage fixed; only the next source's first frame dismisses artwork",async()=>{
  const {app,calls}=await fixture();
  const stage="id:mobile-video-stage", surface="id:native-android-media";
  const hint="id:mobile-swipe-hint", artwork="id:mobile-video-artwork";
  const props=()=>app.nativeProps(surface)!.props as Record<string,unknown>;
  const stageBounds=app.layout(stage), surfaceBounds=app.layout(surface);
  expect(app.shows(artwork)).toBe(true);
  await app.nativeEvent(surface,"load",{...mediaID,duration:80,width:1280,height:720});
  await app.nativeEvent(surface,"firstFrame",mediaID);
  expect(app.shows(artwork)).toBe(false);

  const drag=[
    {type:"down" as const,target:"id:video-gestures",position:{x:180,y:540}},
    {type:"move" as const,position:{x:180,y:300}},
  ];
  await app.touch([{id:11,actions:[...drag,{type:"cancel"}]}]);
  expect(app.shows(hint)).toBe(false);
  expect(props().source).toMatchObject(mediaID);
  await app.touch([{id:12,actions:[...drag,{type:"up"}]}]);
  expect(app.shows(hint)).toBe(true);
  expect(app.layout(stage)).toEqual(stageBounds);
  expect(app.layout(surface)).toEqual(surfaceBounds);
  const next={sessionId:"second",version:1};
  await app.waitUntil(()=> (props().source as typeof next)?.sessionId===next.sessionId);
  expect(calls.filter(c=>c.args?.action==="media.prepare").length).toBe(2);
  expect(app.shows(hint)).toBe(false);
  expect(app.shows(artwork)).toBe(true);
  await app.nativeEvent(surface,"firstFrame",mediaID);
  expect(app.shows(artwork)).toBe(true);
  await app.nativeEvent(surface,"load",{...next,duration:80,width:1280,height:720});
  await app.nativeEvent(surface,"progress",{...next,duration:80,currentTime:15});
  expect(app.shows(artwork)).toBe(true);
  await app.nativeEvent(surface,"firstFrame",next);
  expect(app.shows(artwork)).toBe(false);
  expect(app.layout(surface)).toEqual(surfaceBounds);
});

test("fit and native viewport follow both rotations without changing the session",async()=>{
  const {app,calls}=await fixture();
  const props=()=>app.nativeProps("id:native-android-media")!.props as Record<string,unknown>;
  const view=()=>app.layout("id:native-android-media")!;
  await app.nativeEvent("id:native-android-media","load",{...mediaID,duration:80,width:1280,height:720});
  expect(props().fit).toBe("contain");
  const portrait=view();
  await app.press("label:全屏");
  await app.setViewport(810,400);
  expect(view().width).toBeGreaterThan(portrait.width);
  expect(view().height).toBeLessThan(portrait.height);
  expect(props().fit).toBe("contain");
  await app.press("label:放大铺满");
  expect(props().fit).toBe("cover");
  await app.press("label:完整适应");
  await app.press("label:退出全屏");
  await app.setViewport(400,810);
  expect(view().width).toBe(portrait.width);
  expect(view().height).toBe(portrait.height);
  expect(props().fit).toBe("contain");
  expect(props().source).toMatchObject(mediaID);
  expect(calls.filter(c=>c.args?.action==="media.prepare").length).toBe(1);
});

test("player hit zone arbitrates single/double taps without reacting to a sheet's controls",async()=>{
  const {app}=await fixture();
  await app.nativeEvent("id:native-android-media","load",{...mediaID,duration:80,width:720,height:1280});
  await app.nativeEvent("id:native-android-media","firstFrame",mediaID);
  const touch=[{id:5,actions:[
    {type:"down" as const,target:"id:video-gestures",position:{x:120,y:312}},
    {type:"up" as const},
  ]}];
  await app.touch(touch);
  await app.wait(320);
  expect(app.shows("label:全屏")).toBe(false);
  await app.touch(touch);
  await app.touch(touch);
  expect((app.nativeProps("id:native-android-media")?.props as Record<string,unknown>).paused).toBe(true);
  await app.host.send("android.back");
  expect(app.shows("label:全屏")).toBe(true);
  await app.press("label:更多");
  await app.press("label:1.5×");
  expect((app.nativeProps("id:native-android-media")?.props as Record<string,unknown>).rate).toBe(1.5);
  expect((app.nativeProps("id:native-android-media")?.props as Record<string,unknown>).paused).toBe(true);
});
