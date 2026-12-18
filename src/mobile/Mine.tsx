import { cleanup, computed, effect, Scroll, signal, Text, View } from "nsh";
import { AlertDialog, Button } from "nsh/base";
import { hpp, pluginError, type Author, type FilterOption, type MediaItem, type Page } from "../bridge";
import { keyOf, type Drama } from "../data/model";
import { call, RequestGroup } from "../state/requests";
import { card, clearHistory, favorites, history, inspectedPlugin, library, lookup, openTab, playDramaFrom, refreshLibrary, reportError, settings, showToast, sources, updates, toggleFavorite, toggleTracking, tracking } from "../state/store";
import { toggleQuickTheme } from "../theme/tokens";
import {palette} from "./palette";
import { HGhubMark, Icon, type IconName } from "../ui/Icon";
import {CinemaArtwork} from "../ui/CinemaArtwork";
import {MotionSurface,motionMs} from "../ui/Motion";
import {ShelfTab} from "./ShelfTab";
import {openMobileSubscriptions} from "./Plugins";
import {caption, Empty, ErrorLine, mobileGutter, panel, PosterGrid, Rail, row, sectionTitle, Touch, wrap, type CardItem} from "./ui";

type Shelf = "history"|"favorite"|"tracking"|"cloud";
const shelves:{id:Shelf;name:string}[]=[{id:"history",name:"观看历史"},{id:"favorite",name:"我的收藏"},{id:"tracking",name:"追更"},{id:"cloud",name:"云片库"}];
const lastShelf=signal<Shelf>("history");
export function MobileMine(){
  const editing=signal(false), checked=signal<string[]>([]), busy=signal(false);
  const historyFilter=signal("全部"), format=signal("");
  const historyRows=computed(()=> {
    const records=new Map(library().map(e=>[keyOf(e.pluginId,e.mediaId),e]));
    return history().flatMap(v=>{
      const drama=lookup(v.dramaId), record=records.get(v.dramaId);
      if(!drama)return [];
      // latestLabel can describe a newly released episode, not the one actually watched.
      const ep=drama.playlists.find(p=>p.id===record?.lastProgress?.playlistId)?.episodes.find(e=>e.id===v.episode);
      const pos=Math.max(0,Math.floor(v.position));
      const progressLabel=ep?.label||ep?.title||[Math.floor(pos/60),String(pos%60).padStart(2,"0")].join(":");
      return [{drama,progress:record?.lastProgress?.durationSec?v.progress:undefined,progressLabel,note:v.updatedAt,completed:!!record?.lastProgress?.completed}];
    });
  });
  const latest=computed(()=>historyRows()[0]);
  const rawShelf=computed<CardItem[]>(()=>lastShelf()==="history"?historyRows():
    (lastShelf()==="tracking"?tracking():favorites()).flatMap(id=>{const drama=lookup(id);return drama?[{drama}]:[];}));
  const formats=computed(()=>[...new Set(rawShelf().map(x=>x.drama.format))]);
  const local=computed<CardItem[]>(()=>lastShelf()==="history"?historyRows().filter(v=>historyFilter()==="全部"||v.completed===(historyFilter()==="本集已看完")):
    rawShelf().filter(v=>lastShelf()!=="favorite"||!format()||v.drama.format===format()));
  function switchShelf(id:Shelf){if(!busy()){end();lastShelf.set(id);historyFilter.set("全部");format.set("");}}
  function end(){
    editing.set(false);checked.set([]);
  }
  function choose(id:string){checked.update(ids=>ids.includes(id)?ids.filter(x=>x!==id):[...ids,id]);}
  async function erase(all=false){
    if(busy())return;
    const ids=checked().slice(), which=lastShelf();
    if(!all&&!ids.length)return;
    const {action}=await AlertDialog.show({title:all?"清空观看历史？":`移除 ${ids.length} 项？`,
      description:which==="history"?"只移除观看进度，收藏和追更不会被清除。":"只从当前清单移除，不删除播放记录。",
      actions:[{id:"cancel",label:"取消",role:"cancel"},{id:"confirm",label:"确认移除",role:"destructive"}]});
    if(action!=="confirm")return;
    busy.set(true);
    try{
      if(which==="history")await clearHistory(all?undefined:ids);
      else for(const id of ids){
        if(which==="favorite"&&favorites().includes(id))await toggleFavorite(id);
        if(which==="tracking"&&tracking().includes(id))await toggleTracking(id);
      }
      end();
    }finally{busy.set(false);}
  }
  async function checkTracking(){
    if(busy())return;busy.set(true);
    try{
      let updated=0;
      for(const p of sources().filter(x=>x.raw.methods.includes("updates.check"))){
        const list=library().filter(x=>x.pluginId===p.id&&x.tracking);
        for(let i=0;i<list.length;i+=30){
          const chunk=list.slice(i,i+30);
          const updates=await call<{mediaId:string;episodeCount?:number;latestLabel?:string;updatedAt?:number}[]>(p.id,"updates.check",{
            items:chunk.map(x=>({mediaId:x.mediaId,episodeCount:x.item.episodeCount,updatedAt:x.item.updatedAt})),
          });
          for(const u of updates){
            const item=chunk.find(x=>x.mediaId===u.mediaId)?.item;if(!item)continue;
            await hpp("library.put",{pluginId:p.id,item:{...item,episodeCount:u.episodeCount??item.episodeCount,updatedAt:u.updatedAt??item.updatedAt},latestLabel:u.latestLabel});updated++;
          }
        }
      }
      await refreshLibrary();showToast(updated?`已更新 ${updated} 部追更作品`:"暂未发现追更更新");
    }catch(e){reportError(e);}finally{busy.set(false);}
  }
  return <View style={{flex:1,backgroundColor:palette().bgVoid}}>
    <View style={{...row(7),paddingHorizontal:mobileGutter(),paddingTop:8,paddingBottom:4}}>
      <View style={{...row(7),flex:1}}><HGhubMark size={23}/><Text style={{fontSize:17,fontWeight:"700",letterSpacing:0.5,color:palette().accentGold}}>HGhub</Text></View>
      <Touch label="切换明暗主题" iconOnly icon={palette().isDark?"sun":"moon"} style={{backgroundColor:palette().bgSurface,borderWidth:0}} onPress={()=>toggleQuickTheme()}/>
      <Touch label="打开设置" icon="settings" iconOnly style={{backgroundColor:palette().bgSurface,borderWidth:0}} onPress={()=>openTab("settings")}/>
    </View>
    <Scroll style={{flex:1}} contentStyle={{paddingHorizontal:mobileGutter(),paddingTop:6,paddingBottom:24,gap:12}}>
      <View style={{...row(8),alignItems:"flex-end"}}>
        <View style={{flex:1,gap:2}}><Text style={{fontSize:20,fontWeight:"700",color:palette().inkStrong}}>本地片库</Text>
          <Text style={{...caption(),numberOfLines:2}}>保存在本机 · {sources().length} 个片源已启用</Text></View>
        <Count label="观看记录" value={history().length}/><View style={{width:1,height:20,alignSelf:"center",backgroundColor:palette().bgTrack}}/><Count label="收藏剧集" value={favorites().length}/>
      </View>
      <View style={row(7)}>
        <Shortcut icon="plugin" label="插件源" detail={sources().length+" 个启用"} onPress={()=>openTab("plugins")}/>
        <Shortcut icon="refresh" label="插件订阅" detail={updates().subscriptions.length+" 个订阅"} onPress={openMobileSubscriptions}/>
        <Shortcut icon="layers" label="追更清单" detail={tracking().length+" 部作品"} onPress={()=>switchShelf("tracking")}/>
        <Shortcut icon="settings" label="偏好设置" detail={settings().defaultQuality} onPress={()=>openTab("settings")}/>
      </View>
      <If when={latest()}>{rec=><View style={{...row(10),padding:10,borderRadius:16,backgroundColor:palette().bgSurface}}>
        <View style={{width:36,height:48,overflow:"hidden",borderRadius:8}}><CinemaArtwork drama={rec().drama} variant="thumb"/></View>
        <View style={{flex:1,minWidth:0,gap:4}}>
          <Text style={{...caption(),fontSize:10,numberOfLines:1}}>上次看到 · {rec().note}</Text>
          <Text style={{color:palette().inkStrong,fontSize:13,fontWeight:"700",numberOfLines:1}}>{[rec().drama.title,rec().progressLabel].filter(Boolean).join(" · ")}</Text>
        </View>
        <Button accessibilityLabel="续播" onPress={()=>void playDramaFrom(rec().drama.id)} style={{minHeight:44,justifyContent:"center"}} activeStyle={{opacity:0.8}}>
          <View style={{...row(4),paddingVertical:7,paddingHorizontal:12,borderRadius:18,backgroundColor:palette().btnPrimaryBg}}>
            <Icon name="play" size={11} color={palette().btnPrimaryInk}/><Text style={{fontSize:12,fontWeight:"600",color:palette().btnPrimaryInk}}>续播</Text>
          </View>
        </Button>
      </View>}</If>
      <View style={{gap:2}}>
        <View style={row(4)}><View style={{flex:1}}><Rail>
          <Each of={shelves.filter(x=>x.id==="history"||x.id==="favorite"||x.id===lastShelf()||(x.id==="cloud"&&sources().some(p=>p.raw.methods.some(m=>m==="library.listMedia"||m==="library.listFollowing"))))} key={x=>x.id}>{x=><ShelfTab kind="section" label={x().name} active={lastShelf()===x().id} onPress={()=>switchShelf(x().id)}/>}</Each>
        </Rail></View>
          <If when={lastShelf()!=="cloud"&&(!!rawShelf().length||editing())}><Touch label={editing()?"取消":"管理"} compact disabled={busy()} onPress={()=>editing()?end():editing.set(true)}/></If>
        </View>
        <If when={lastShelf()==="history"&&!!rawShelf().length}><Rail>
          <Each of={["全部","本集未看完","本集已看完"]} key={x=>x}>{x=><ShelfTab kind="chip" label={x()} active={historyFilter()===x()} onPress={()=>{if(!busy()){end();historyFilter.set(x());}}}/>}</Each>
        </Rail></If>
        <If when={lastShelf()==="favorite"&&formats().length>1}><Rail>
          <ShelfTab kind="chip" label="全部" active={!format()} onPress={()=>{if(!busy()){end();format.set("");}}}/>
          <Each of={formats()} key={x=>x}>{x=><ShelfTab kind="chip" label={x()} active={format()===x()} onPress={()=>{if(!busy()){end();format.set(x());}}}/>}</Each>
        </Rail></If>
      </View>
      <If when={lastShelf()==="cloud"} else={<>
        <If when={!!local().length}>
          <If when={lastShelf()==="tracking"&&!editing()&&sources().some(p=>p.raw.methods.includes("updates.check"))}><Touch label="检查追更" compact icon="refresh" disabled={busy()} onPress={()=>void checkTracking()}/></If>
          <If when={editing()}>
            <View style={wrap(7)}>
              <Touch label={checked().length===local().length?"取消全选":"全选"} compact disabled={busy()} onPress={()=>checked.set(checked().length===local().length?[]:local().map(x=>x.drama.id))}/>
              <Touch label="移除所选" danger compact disabled={!checked().length||busy()} onPress={()=>void erase()}/>
              <If when={lastShelf()==="history"}><Touch label="清空记录" compact disabled={busy()} onPress={()=>void erase(true)}/></If>
            </View>
          </If>
          <MotionSurface kind="drawerTab" identity={[lastShelf(),historyFilter(),format()].join("/")}>
          <PosterGrid items={local()} dense selection={editing()?checked():undefined} onSelect={choose} onOpen={d=>void playDramaFrom(d.id)}/>
          </MotionSurface>
        </If>
        <If when={!local().length}><Empty icon={lastShelf()==="favorite"?"star":"clock"} title={rawShelf().length?"没有符合筛选的作品":lastShelf()==="history"?"还没留下观看记录":lastShelf()==="favorite"?"收藏还是空的":"暂无追更作品"}
          text={rawShelf().length?"选择全部即可查看其他记录。":"从推荐或分类找一部片，喜欢就加入自己的片库。"} action={rawShelf().length?"显示全部":"去逛片库"} onPress={()=>rawShelf().length?switchShelf(lastShelf()):openTab("category")}/></If>
      </>}>
        <MobileCloudShelf/>
      </If>
    </Scroll>
  </View>;
}

function Count(p:{label:string;value:number}){
  return <View style={{alignItems:"flex-end",gap:2}}><Text style={{fontSize:15,fontWeight:"700",color:palette().inkStrong}}>{p.value}</Text>
    <Text style={{fontSize:10,color:palette().inkMuted}}>{p.label}</Text></View>;
}
function Shortcut(p:{label:string;detail:string;icon:IconName;onPress:()=>void}){
  return <Button accessibilityLabel={p.label} onPress={p.onPress} style={{flex:1,minWidth:0,minHeight:78,borderRadius:15,backgroundColor:palette().bgSurface,
    alignItems:"center",justifyContent:"center",gap:3,transitionProperty:"transform",transitionDuration:motionMs(120)}} activeStyle={{scale:0.97}}>
    <Icon name={p.icon} size={18} color={palette().inkStrong}/>
    <Text style={{marginTop:2,fontSize:12,fontWeight:"600",color:palette().inkStrong,numberOfLines:1}}>{p.label}</Text>
    <Text style={{fontSize:10,color:palette().inkMuted,numberOfLines:1}}>{p.detail}</Text>
  </Button>;
}

function MobileCloudShelf(){
  const available=computed(()=>sources().filter(p=>p.raw.methods.includes("library.listMedia")||p.raw.methods.includes("library.listFollowing")));
  const sourceId=signal(""), source=computed(()=>available().find(p=>p.id===sourceId())||available()[0]);
  const kind=signal("favorites"),folder=signal("");
  const folders=signal<FilterOption[]>([]), creators=signal<Author[]>([]), rows=signal<Drama[]>([]);
  const error=signal(""),loading=signal(false),cursor=signal(""),reload=signal(0);
  let more=()=>{};
  effect(()=>{
    const p=source(),target=p&&!p.raw.methods.includes("library.listMedia")?"following":kind(),currentFolder=folder();reload();
    const group=new RequestGroup();
    cleanup(()=>group.cancel());
    rows.set([]);creators.set([]);error.set("");cursor.set("");loading.set(false);
    if(!p)return;
    if(target==="favorites"&&p.raw.methods.includes("library.listFolders")){
      void group.call<FilterOption[]>(p.id,"library.listFolders").then(x=>{if(!group.cancelled)folders.set(x);}).catch(()=>{});
    }
    async function load(next?:string){
      if(group.cancelled||loading())return;
      loading.set(true);error.set("");
      try{
        if(target==="following"){
          const result=await group.call<Page<Author>>(p!.id,"library.listFollowing",{limit:30,cursor:next});
          if(!group.cancelled){creators.update(old=>[...new Map([...old,...result.items].map(x=>[x.id,x])).values()]);cursor.set(result.next===next?"":result.next||"");}
        }else{
          const result=await group.call<Page<MediaItem>>(p!.id,"library.listMedia",{limit:30,kind:target,cursor:next,...(currentFolder&&target==="favorites"?{folderId:currentFolder}:{})});
          if(!group.cancelled){rows.update(old=>[...new Map([...old,...result.items.map(x=>card(p!,x))].map(x=>[x.id,x])).values()]);cursor.set(result.next===next?"":result.next||"");}
        }
      }catch(e){if(!group.cancelled)error.set(pluginError(e));}finally{if(!group.cancelled)loading.set(false);}
    }
    more=()=>{if(cursor())void load(cursor());};
    queueMicrotask(()=>void load());
  });
  const switchTo=(id:string)=>{
    sourceId.set(id);folder.set("");folders.set([]);
    kind.set(available().find(x=>x.id===id)?.raw.methods.includes("library.listMedia")?"favorites":"following");
  };
  const manage=()=>{inspectedPlugin.set(source()?.id||"");openTab("plugins");};
  return <View style={{gap:10}}>
    <If when={!!source()} else={<Empty title="暂无云片库" text="已登录且支持片库的插件会出现在这里。" compact action="管理插件" onPress={manage}/>}>
      <Rail><Each of={available()} key={x=>x.id}>{x=><Touch label={x().name} active={source()?.id===x().id} onPress={()=>switchTo(x().id)}/>}</Each></Rail>
      <View style={wrap(7)}>
        <If when={source()?.raw.methods.includes("library.listMedia")}>
          <Touch label="收藏" compact active={kind()==="favorites"} onPress={()=>kind.set("favorites")}/>
          <Touch label="喜欢" compact active={kind()==="likes"} onPress={()=>kind.set("likes")}/>
          <Touch label="历史" compact active={kind()==="history"} onPress={()=>kind.set("history")}/>
        </If>
        <If when={source()?.raw.methods.includes("library.listFollowing")}><Touch label="关注" compact active={(kind()==="following"||!source()?.raw.methods.includes("library.listMedia"))} onPress={()=>kind.set("following")}/></If>
        <Touch label="管理登录" compact icon="user" onPress={manage}/>
      </View>
      <If when={kind()==="favorites"&&!!folders().length}>
        <Rail><Touch label="全部分组" compact active={!folder()} onPress={()=>folder.set("")}/>
          <Each of={folders()} key={x=>x.id}>{x=><Touch label={x().label} compact active={folder()===x().id} onPress={()=>folder.set(x().id)}/>}</Each></Rail>
      </If>
      <If when={loading()}><Text style={caption()}>正在读取云片库…</Text></If>
      <ErrorLine message={error()}/>
      <If when={error()}><Touch label="重试云片库" onPress={()=>reload.update(n=>n+1)}/></If>
      <If when={!loading()&&!error()&&!rows().length&&!creators().length}><Empty title="没有作品" text="这个云端清单暂时为空。" compact/></If>
      <PosterGrid items={rows().map(drama=>({drama}))} dense onOpen={d=>void playDramaFrom(d.id)}/>
      <Each of={creators()} key={a=>a.id}>{a=><View style={{...panel(),...row(9)}}>
        <Text style={{...sectionTitle(),flex:1}}>{a().name}</Text>
        <If when={source()?.raw.methods.includes("interact.follow")}><Touch label="取消关注" compact onPress={()=>{
          const id=a().id, p=source()?.id;
          if(p)void call(p,"interact.follow",{authorId:id,on:false}).then(()=>{if(source()?.id===p)creators.update(list=>list.filter(x=>x.id!==id));}).catch(reportError);
        }}/></If>
      </View>}</Each>
      <If when={cursor()}><Touch label="加载更多" onPress={()=>more()} disabled={loading()}/></If>
    </If>
  </View>;
}
