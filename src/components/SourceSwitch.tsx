import { cleanup, effect, reduceMotion, Scroll, signal, Text, View } from "nsh";
import { Dialog } from "nsh/base";
import { hpp, pluginError } from "../bridge";
import type { MediaItem,Page } from "../protocol";
import type { Drama } from "../data/model";
import { RequestGroup } from "../state/requests";
import { activeDrama, activeEpisode, card, playDramaFrom, sources, sourceSwitch, type Entry } from "../state/store";
import { palette } from "../theme/tokens";
import { CinemaButton } from "../ui/Controls";
import { MotionSurface } from "../ui/Motion";

export function SourceSwitch() {
  const results=signal<Drama[]>([]), busy=signal(false), error=signal("");
  const linked=signal<string[]>([]);
  effect(()=>{
    if(!sourceSwitch())return;
    const d=activeDrama(), list=sources().filter(p=>p.id!==d.pluginId);
    const group=new RequestGroup(), found=new Map<string,Drama>();
    cleanup(()=>group.cancel());
    results.set([]);busy.set(true);error.set("");linked.set([]);
    async function find() {
      const known=await hpp<Entry[]>("library.sources.get",{pluginId:d.pluginId,mediaId:d.mediaId});
      for(const other of known) {
        const p=list.find(x=>x.id===other.pluginId);
        if(p) {const m=card(p,other.item);found.set(m.id,m);}
      }
      if(group.cancelled)return;
      linked.set([...found.keys()]);results.set([...found.values()]);
      for(const p of list.filter(p=>p.raw.methods.includes("search.search"))) {
        if(group.cancelled)return;
        try {
          const page=await group.call<Page<MediaItem>>(p.id,"search.search",{query:d.title,limit:10});
          if(group.cancelled)return;
          for(const item of page.items) { const row=card(p,item);found.set(row.id,row); }
          results.set([...found.values()]);
        } catch(e) { if(!group.cancelled)error.set(p.name+" · "+pluginError(e)); }
      }
    }
    void find().catch(e=>{if(!group.cancelled)error.set(pluginError(e));}).finally(()=>{if(!group.cancelled)busy.set(false);});
  });
  async function select(row:Drama) {
    const d=activeDrama();
    try {
      const pick=(x:Drama)=>({pluginId:x.pluginId,item:x.item});
      await hpp("library.sources.link",{from:pick(d),to:pick(row)});
      sourceSwitch.set(false);
      await playDramaFrom(row.id, {episode:activeEpisode()});
    } catch(e) {error.set(pluginError(e));}
  }
  return <Dialog open={sourceSwitch()} animation={reduceMotion()?"none":"fade"} onOpenChange={e=>sourceSwitch.set(e.open)}
    backdropStyle={{backgroundColor:"rgba(6,8,12,0.65)"}} style={{flex:1,alignItems:"center",justifyContent:"center"}}>
    <MotionSurface kind="modal" style={{width:560,maxHeight:510,borderRadius:22,padding:20,gap:12,backgroundColor:palette().bgSurface}}>
      <Text style={{fontSize:18,fontWeight:"600",color:palette().inkStrong}}>切换片源 · {activeDrama().title}</Text>
      <Text style={{fontSize:12,color:palette().inkSecondary}}>请选择同一作品，确认后将记住关联并尝试切至相同集序。</Text>
      <Scroll style={{maxHeight:310}} contentStyle={{gap:8}}>
        <Each of={results()} key={x=>x.id}>{row=><CinemaButton label={(linked().includes(row().id)?"已关联 · ":"")+row().pluginName+" · "+row().title+(row().year?" · "+row().year:"")} onPress={()=>void select(row())}/>}</Each>
        <Text style={{fontSize:12,color:palette().inkMuted}}>{busy()?"正在搜索…":results().length?"":"未找到其他片源"}</Text>
        <Text style={{fontSize:12,color:palette().danger}}>{error()}</Text>
      </Scroll>
      <CinemaButton label="返回播放" onPress={()=>sourceSwitch.set(false)}/>
    </MotionSurface>
  </Dialog>;
}
