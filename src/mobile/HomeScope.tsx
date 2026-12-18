import {computed, signal, Text, View, type JSX} from "nsh";
import {pluginError} from "../bridge";
import {homeScope, homeSources, openTab, saveHomeSources, selectedHomeSources, showToast, type HomeScope} from "../state/store";
import {caption, ErrorLine, MobileSheet, panel, row, sectionTitle, Touch, wrap} from "./ui";

export function MobileHomeScope(props:{inline?:boolean;trigger?:(open:()=>void)=>JSX.Element}){
  const open=signal(false),draft=signal<HomeScope>(homeScope()),busy=signal(false),error=signal("");
  const tags=computed(()=>Array.from(new Set(homeSources().flatMap(p=>p.tags))));
  const subtitle=()=>homeScope().mode==="all"?"全部可播放片源 · "+homeSources().length+" 个":homeScope().mode==="single"?(selectedHomeSources()[0]?.name||"未选片源"):"已选 "+selectedHomeSources().length+" 个片源";
  async function save(){
    if(busy())return;
    busy.set(true);error.set("");
    try{await saveHomeSources(draft());open.set(false);showToast("已保存推荐片源");}catch(e){error.set(pluginError(e));}finally{busy.set(false);}
  }
  function show(){
    draft.set({mode:homeScope().mode,ids:homeScope().ids.slice()});error.set("");open.set(true);
  }
  return <>
    <If when={props.trigger} else={<View style={props.inline?row(7):panel()}>
    <View style={{flex:1,gap:3}}>
      <Text style={sectionTitle()}>推荐片源</Text>
      <Text style={caption()}>{subtitle()}</Text>
    </View>
    <Touch label="选择片源" icon="plugin" compact onPress={show}/>
    </View>}>{trigger=>trigger()(show)}</If>
    <MobileSheet open={open()} title="推荐片源" description="仅影响首页推荐，不会启用、停用插件或改变搜索范围。" close={()=>open.set(false)} locked={busy()} footer={
      <View style={wrap(6)}>
        <Touch label="清空" compact disabled={busy()} onPress={()=>draft.set({mode:"multiple",ids:[]})}/>
        <Touch label="保存选择" primary disabled={busy()} onPress={()=>void save()}/>
      </View>
    }>
      <View style={wrap(6)}><Each of={["all","single","multiple"] as const} key={x=>x}>{x=><Touch
        label={({all:"全选",single:"单选",multiple:"多选"})[x()]} active={draft().mode===x()} disabled={busy()} onPress={()=>draft.update(v=>({mode:x(),ids:x()==="single"?v.ids.slice(0,1):v.ids}))}/>}</Each></View>
      <If when={tags().length}><View style={wrap(6)}>
        <Each of={tags()} key={t=>t}>{t=><Touch label={"# "+t()} compact disabled={busy()} onPress={()=>draft.set({mode:"multiple",ids:homeSources().filter(p=>p.tags.includes(t())).map(p=>p.id)})}/>}</Each>
      </View></If>
      <Each of={homeSources()} key={p=>p.id}>{p=><Touch label={p().name} active={draft().mode==="all"||draft().ids.includes(p().id)}
        disabled={draft().mode==="all"||busy()} onPress={()=>draft.update(s=>({...s,ids:s.mode==="single"?[p().id]:s.ids.includes(p().id)?s.ids.filter(id=>id!==p().id):[...s.ids,p().id]}))}/>}</Each>
      <If when={!homeSources().length}><Text style={caption()}>暂无已启用且可播放的片源。</Text>
        <Touch label="管理插件" disabled={busy()} onPress={()=>{open.set(false);openTab("plugins");}}/></If>
      <ErrorLine message={error()}/>
    </MobileSheet>
  </>;
}
