import { cleanup, computed, effect, signal, Text, untracked, View } from "nsh";
import { hpp, pluginError, type Author, type FilterOption, type MediaItem, type Page } from "../bridge";
import type { Drama } from "../data/model";
import { card, following, inspectedPlugin, openTab, playDramaFrom, refreshLibrary, reportError, showToast, sources } from "../state/store";
import { call, RequestGroup } from "../state/requests";
import { palette } from "../theme/tokens";
import { Chip, CinemaButton } from "../ui/Controls";
import { PosterCard } from "../ui/PosterCard";
import { unique } from "../state/browse";

export function CloudShelf() {
  const eligible=computed(()=>sources().filter(p=>p.raw.methods.includes("library.listMedia")));
  const selected=signal(""), source=computed(()=>eligible().find(p=>p.id===selected())||eligible()[0]);
  const kind=signal("favorites"),folders=signal<FilterOption[]>([]), folder=signal("");
  const creators=signal<Author[]>([]),items=signal<Drama[]>([]),busy=signal(false),error=signal(""),next=signal("");
  let more=()=>{};
  effect(()=>{
    const p=source(), target=kind(), folderId=folder(), group=new RequestGroup();
    cleanup(()=>group.cancel());
    items.set([]);creators.set([]);error.set("");next.set("");busy.set(false);
    if(!p)return;
    if(target==="favorites"&&p.raw.methods.includes("library.listFolders"))void group.call<FilterOption[]>(p.id,"library.listFolders").then(v=>{if(!group.cancelled)folders.set(v);}).catch(()=>{});
    const plugin=p;
    async function load(cursor?:string){
      if(group.cancelled||busy()) return;
      busy.set(true);
      try {
        if(target==="following"){
          const r=await group.call<Page<Author>>(plugin.id,"library.listFollowing",{limit:30,cursor});
          if(!group.cancelled){creators.update(old=>old.concat(r.items));next.set(r.next||"");}
        } else {
          const r=await group.call<Page<MediaItem>>(plugin.id,"library.listMedia",{kind:target,limit:30,cursor,...(folderId&&target==="favorites"?{folderId}:{})});
          if(!group.cancelled){items.update(old=>unique([...old,...r.items.map(x=>card(plugin,x))]));next.set(r.next||"");}
        }
      }catch(e){if(!group.cancelled)error.set(pluginError(e));}finally{if(!group.cancelled)busy.set(false);}
    }
    more=()=>void load(next());
    untracked(()=>{void load();});
  });
  async function importFavorites() {
    try{
      for(const d of items())await hpp("library.put",{pluginId:d.pluginId,item:d.item,favorite:true});
      await refreshLibrary();showToast("已加入本地收藏");
    }catch(e){reportError(e);}
  }
  return <View style={{gap:14}}>
    <View style={{flexDirection:"row",flexWrap:"wrap",gap:8}}>
      <Each of={eligible()} key={p=>p.id}>{p=><Chip label={p().name} active={source()?.id===p().id} onPress={()=>{folders.set([]);folder.set("");kind.set("favorites");selected.set(p().id);}}/>}</Each>
      <If when={!!source()}><CinemaButton label="管理登录" size="sm" onPress={()=>{inspectedPlugin.set(source().id);openTab("plugins");}}/></If>
    </View>
    <If when={!!source()} else={<Text style={{fontSize:13,color:palette().inkSecondary}}>暂无支持云片库的片源</Text>}>
      <View style={{flexDirection:"row",gap:8}}>
        <Chip label="云端收藏" active={kind()==="favorites"} onPress={()=>kind.set("favorites")}/>
        <Chip label="云端喜欢" active={kind()==="likes"} onPress={()=>kind.set("likes")}/>
        <Chip label="云端历史" active={kind()==="history"} onPress={()=>kind.set("history")}/>
        <If when={source()?.raw.methods.includes("library.listFollowing")}><Chip label="关注" active={kind()==="following"} onPress={()=>kind.set("following")}/></If>
        <If when={items().length>0}><CinemaButton label="将已加载作品加入本地收藏" size="sm" onPress={()=>void importFavorites()}/></If>
      </View>
      <If when={kind()==="favorites" && folders().length>0}><View style={{flexDirection:"row",flexWrap:"wrap",gap:7}}>
        <Chip label="全部" active={!folder()} onPress={()=>folder.set("")}/>
        <Each of={folders()} key={x=>x.id}>{x=><Chip label={x().label} active={folder()===x().id} onPress={()=>folder.set(x().id)}/>}</Each>
      </View></If>
      <If when={busy()||!!error()||(!items().length&&!creators().length)}>
        <Text style={{fontSize:13,color:palette().inkSecondary}}>{error() || (busy()?"正在读取云片库…":"暂无内容")}</Text>
      </If>
      <Each of={creators()} key={a=>a.id}>{a=><View style={{flexDirection:"row",alignItems:"center",gap:10}}>
        <Text style={{fontSize:14,color:palette().inkPrimary}}>{a().name}</Text>
        <If when={source()?.raw.methods.includes("interact.follow")}><Chip label="取消关注" onPress={()=>{
          const id=a().id;
          const pluginId=source().id;
          void call(pluginId,"interact.follow",{authorId:id,on:false}).then(()=>{
            following.update(keys=>keys.filter(key=>key!==JSON.stringify([pluginId,id])));
            if(source()?.id===pluginId)creators.update(rows=>rows.filter(x=>x.id!==id));
          }).catch(reportError);
        }}/></If>
      </View>}</Each>
      <Each of={Array.from({length:Math.ceil(items().length/5)},(_,i)=>items().slice(i*5,i*5+5))} key="index">{row=>
        <View style={{flexDirection:"row",gap:14}}>
          <Each of={row()} key={d=>d.id}>{d=><PosterCard drama={d()} onPlay={()=>void playDramaFrom(d().id)}/>}</Each>
          <Each of={Array.from({length:5-row().length})} key="index">{()=><View style={{flex:1}}/>}</Each>
        </View>
      }</Each>
      <If when={!!next()}><CinemaButton label="加载更多" disabled={busy()} onPress={()=>more()}/></If>
    </If>
  </View>;
}
