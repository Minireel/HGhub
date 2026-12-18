import { computed, reduceMotion, Scroll, signal, Text, View } from "nsh";
import { Dialog } from "nsh/base";
import { homeScope, homeSources, openTab, saveHomeSources, selectedHomeSources, showToast, type HomeScope } from "../state/store";
import { pluginError } from "../bridge";
import { palette } from "../theme/tokens";
import { Chip, CinemaButton } from "../ui/Controls";
import { MotionSurface } from "../ui/Motion";

export const homeScopeLabel=()=>homeScope().mode==="all"?"全部片源 · "+homeSources().length+" 个":
  homeScope().mode==="single"?selectedHomeSources()[0]?.name||"尚未选择片源":"已选 "+selectedHomeSources().length+" 个片源";

export function useHomeSourcePicker() {
  const opened=signal(false), draft=signal<HomeScope>({mode:"all",ids:[]});
  const saving=signal(false), error=signal("");
  const tags=computed(()=>Array.from(new Set(homeSources().flatMap(p=>p.tags))));
  function open(){
    const s=homeScope();
    draft.set({mode:s.mode,ids:s.ids.slice()});error.set("");opened.set(true);
  }
  function close(){if(!saving())opened.set(false);}
  function mode(m:HomeScope["mode"]){
    draft.update(s=>({mode:m,ids:m==="single"?s.ids.filter(id=>homeSources().some(p=>p.id===id)).slice(0,1):s.ids}));
  }
  function toggle(id:string){
    draft.update(s=>({...s,ids:s.mode==="single"?[id]:s.ids.includes(id)?s.ids.filter(v=>v!==id):[...s.ids,id]}));
  }
  async function apply(){
    if(saving())return;
    saving.set(true);error.set("");
    try {
      await saveHomeSources(draft());
      opened.set(false);showToast("已保存推荐片源");
    }catch(e){error.set(pluginError(e));}
    finally{saving.set(false);}
  }
  function Picker(){
    return <Dialog open={opened()} onOpenChange={e=>{if(!e.open)close();}} animation={reduceMotion()?"none":"fade"} accessibilityLabel="选择首页片源"
      backdropStyle={{backgroundColor:"rgba(6,8,12,0.68)"}} style={{flex:1,alignItems:"center",justifyContent:"center"}}>
      <MotionSurface kind="modal" style={{width:500,maxWidth:"90%",gap:14,padding:20,borderRadius:24,backgroundColor:palette().bgSurface,boxShadow:palette().shadowCinema}}>
        <View style={{gap:5}}>
          <Text style={{fontSize:18,fontWeight:"700",color:palette().inkStrong}}>选择首页片源</Text>
          <Text style={{fontSize:12,color:palette().inkSecondary}}>仅影响推荐页的候选内容，不改变插件启用状态或搜索范围。</Text>
        </View>
        <View style={{flexDirection:"row",gap:8}}>
          <Chip label="单选" active={draft().mode==="single"} onPress={()=>mode("single")}/>
          <Chip label="多选" active={draft().mode==="multiple"} onPress={()=>mode("multiple")}/>
          <Chip label="全选" active={draft().mode==="all"} onPress={()=>mode("all")}/>
        </View>
        <If when={tags().length>0}><View style={{flexDirection:"row",gap:6,alignItems:"center",flexWrap:"wrap"}}>
          <Text style={{fontSize:12,color:palette().inkMuted}}>按标签快速选源</Text>
          <Each of={tags()} key={t=>t}>{t=><Chip label={"# "+t()} onPress={()=>
            draft.set({mode:"multiple",ids:homeSources().filter(p=>p.tags.includes(t())).map(p=>p.id)})}/>}</Each>
        </View></If>
        <If when={homeSources().length>0} else={<Text style={{fontSize:12,color:palette().inkSecondary,paddingVertical:14}}>暂无能提供推荐和播放的已启用片源。</Text>}>
          <Scroll style={{maxHeight:270}} contentStyle={{gap:6}}>
            <Each of={homeSources()} key={p=>p.id}>{p=><CinemaButton
              label={p().name}
              accessibilityLabel={"推荐片源： "+p().name}
              icon={draft().mode==="all"||draft().ids.includes(p().id)?"check":"plugin"}
              disabled={draft().mode==="all"||saving()}
              variant={draft().mode==="all"||draft().ids.includes(p().id)?"mist":"subtle"}
              onPress={()=>toggle(p().id)}
            />}</Each>
          </Scroll>
        </If>
        <If when={!!error()}><Text style={{fontSize:12,color:palette().danger}}>{error()}</Text></If>
        <View style={{flexDirection:"row",alignItems:"center",justifyContent:"space-between",gap:8}}>
          <CinemaButton label="管理插件" size="sm" disabled={saving()} onPress={()=>{close();openTab("plugins");}}/>
          <View style={{flexDirection:"row",gap:8}}>
            <CinemaButton label="清空选择" size="sm" disabled={saving()} onPress={()=>draft.set({mode:"multiple",ids:[]})}/>
            <CinemaButton label="取消" size="sm" disabled={saving()} onPress={close}/>
            <CinemaButton label={saving()?"正在保存…":"保存选择"} size="sm" variant="primary" disabled={saving()} onPress={()=>void apply()}/>
          </View>
        </View>
      </MotionSurface>
    </Dialog>;
  }
  return { open, Picker };
}

export function HomeSources(){
  const {open,Picker}=useHomeSourcePicker();
  return <View style={{flexDirection:"row",alignItems:"center",gap:8}}>
    <Text style={{flex:1,color:palette().inkSecondary,fontSize:12}}>推荐片源 · {homeScopeLabel()}</Text>
    <Chip label="选择片源" onPress={open}/>
    <Picker/>
  </View>;
}
