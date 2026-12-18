import { cleanup, computed, Scroll, signal, Text, View } from "nsh";
import { AlertDialog, Button } from "nsh/base";
import { hpp, pluginError, type InstalledPlugin } from "../bridge";
import type { PluginItem, PluginKind } from "../data/model";
import { inspectedPlugin, movePluginPriority, openTab, plugins, refresh, reportError, selectedSource, showToast, updates } from "../state/store";
import { statusLabel } from "../components/PluginImport";
import { palette } from "./palette";
import { CinemaSwitch } from "../ui/Controls";
import { MotionSurface } from "../ui/Motion";
import { Icon } from "../ui/Icon";
import { MobilePluginDetails } from "./PluginDetails";
import { useMobileImport } from "./PluginImport";
import { caption, Empty, ErrorLine, mobileGutter, MobileField, Segments, MobileSheet, panel, Rail, row, sectionTitle, Touch, wrap } from "./ui";

type Tab="installed"|"subscriptions"|"updates";
type Batch="enable"|"disable"|"remove";
const name=(op:Batch)=>({enable:"启用",disable:"停用",remove:"卸载"})[op];
const can=(p:PluginItem,op:Batch)=>op==="remove"||(op==="disable"?p.enabled:!p.enabled&&p.status!=="incompatible");
const work=signal(false);
const view=signal<Tab>("installed");
export function openMobileSubscriptions(){ view.set("subscriptions"); openTab("plugins"); }
export function MobilePlugins(){
  cleanup(()=>view.set("installed"));
  const filter=signal(""), type=signal<PluginKind|"all">("all");
  const editing=signal(false), checked=signal<string[]>([]), info=signal("");
  const warnings=signal<string[]>([]);
  const details=signal(inspectedPlugin());
  const current=computed(()=>plugins().find(p=>p.id===details()));
  const visible=computed(()=>plugins().filter(p=>(type()==="all"||type()===p.kind)&&
    [p.name,p.id,p.author,...p.tags].some(v=>v.toLowerCase().includes(filter().trim().toLowerCase()))));
  const list=computed(()=>plugins().filter(p=>checked().includes(p.id)));
  const queue=computed(()=>plugins().filter(p=>p.latestVersion));
  const allVisible=()=>visible().length>0&&visible().every(p=>checked().includes(p.id));
  const toggle=(id:string)=>{if(!work())checked.update(ids=>ids.includes(id)?ids.filter(v=>v!==id):[...ids,id]);};
  const importFlow=useMobileImport();
  const ImportSheet=importFlow.ImportSheet;
  function close(){
    details.set("");inspectedPlugin.set("");
  }
  function end(){
    if(!work()){editing.set(false);checked.set([]);}
  }
  function sub(next:Tab){
    if(!work()){end();view.set(next);}
  }
  async function action(op:Batch, targets:PluginItem[]){
    if(work())return;
    const wanted=targets.filter(p=>can(p,op));
    if(!wanted.length)return;
    if(op==="remove"){
      const {action}=await AlertDialog.show({
        title:`卸载 ${wanted.length} 个插件？`,
        description:wanted.slice(0,6).map(p=>p.name).join("、")+(wanted.length>6?" 等。":"。")+"会移除插件文件和其本地配置，保留本机观看记录。",
        actions:[{id:"cancel",label:"取消",role:"cancel"},{id:"remove",label:"确认卸载",role:"destructive"}]});
      if(action!=="remove"||work())return;
    }
    const now=new Map(plugins().map(p=>[p.id,p]));
    const jobs=wanted.filter(p=>now.has(p.id)&&now.get(p.id)?.raw.revision===p.raw.revision&&can(now.get(p.id)!,op));
    if(op==="remove"&&jobs.length!==wanted.length){showToast("插件列表已变化，请重新确认");return;}
    if(!jobs.length)return;
    let done=0;const failures:string[]=[];const successes=new Set<string>();
    info.set("正在"+name(op)+"…");warnings.set([]);work.set(true);
    try{
      for(const p of jobs){
        try{
          if(op==="remove")await hpp("remove",{id:p.id});
          else{
            const v=await hpp<InstalledPlugin>("enable",{id:p.id,enabled:op==="enable"});
            if(v.enabled!==(op==="enable")||(op==="enable"&&(v.status==="failed"||v.status==="incompatible")))throw new Error(v.error?.message||"状态未生效");
          }
          successes.add(p.id);
        }catch(e){failures.push(p.name+"："+pluginError(e));}
        info.set(name(op)+"中 · "+ ++done+"/"+jobs.length);
      }
      try{await refresh();}catch(e){failures.push("刷新列表失败："+pluginError(e));}
      checked.update(ids=>ids.filter(id=>!successes.has(id)&&plugins().some(p=>p.id===id)));
      if(op==="remove"&&successes.has(details()))close();
      const summary=`${name(op)} · ${successes.size} 个成功${jobs.length>successes.size?"，"+(jobs.length-successes.size)+" 个失败":""}`;
      warnings.set(failures);info.set(summary);showToast(summary);
    }finally{work.set(false);}
  }
  async function update(ids:string[]){
    if(work()||!ids.length)return;work.set(true);warnings.set([]);
    try{await hpp("updates.install",{ids});await refresh();}
    catch(e){warnings.set([pluginError(e)]);}
    finally{work.set(false);}
  }
  return <View style={{flex:1,backgroundColor:palette().bgVoid}}>
    <View style={{paddingHorizontal:14,paddingTop:12,paddingBottom:8,gap:12}}>
      <View style={{...row(8),justifyContent:"space-between"}}>
        <View style={{flex:1,minWidth:0,gap:2}}>
          <Text style={{fontSize:20,fontWeight:"600",color:palette().inkStrong}}>插件</Text>
          <Text style={{fontSize:11.5,color:palette().inkMuted}}>已启用 {plugins().filter(p=>p.enabled).length}/{plugins().length} · {updates().subscriptions.length} 个订阅索引</Text>
        </View>
        <Touch label="导入 / 订阅" name="添加插件" icon="plus" primary compact style={{minHeight:36}} disabled={work()} onPress={importFlow.launch}/>
      </View>
      <Segments items={[{id:"installed",label:"已安装 ("+plugins().length+")"},{id:"subscriptions",label:"订阅源 ("+updates().subscriptions.length+")"},
        {id:"updates",label:"更新"+(queue().length?" ("+queue().length+")":"")}]}
        selected={view()} change={id=>sub(id as Tab)}/>
    </View>
    <Scroll style={{flex:1}} contentStyle={{paddingHorizontal:mobileGutter(),paddingTop:3,paddingBottom:24,gap:8}}>
      <MotionSurface kind="drawerTab" identity={view()} style={{gap:8}}>
      <If when={view()==="installed"}>
        <If when={plugins().length>3||!!filter()}><MobileField label="筛选插件" icon="search" placeholder="筛选插件名或标签" value={filter()} onChange={v=>filter.set(v)}/></If>
        <Rail>
          <Touch label="全部" active={type()==="all"} compact onPress={()=>type.set("all")}/>
          <Touch label="内容片源" active={type()==="source"} compact onPress={()=>type.set("source")}/>
          <Touch label="播放解析" active={type()==="resolver"} compact onPress={()=>type.set("resolver")}/>
          <Touch label={editing()?"退出多选":"批量管理"} icon={editing()?"x":"check"} compact disabled={work()||!plugins().length}
            onPress={()=>editing()?end():editing.set(true)}/>
        </Rail>
        <If when={editing()}>
          <View style={panel()}>
            <View style={{...row(7),justifyContent:"space-between"}}>
              <Text style={caption()}>已选 {list().length} 个{list().some(p=>!visible().some(v=>v.id===p.id))?" · 含隐藏项":""}</Text>
              <Touch label={allVisible()?"取消全选当前":"全选当前"} compact disabled={!visible().length||work()} onPress={()=>{
                const ids=visible().map(p=>p.id);checked.update(v=>allVisible()?v.filter(x=>!ids.includes(x)):[...new Set([...v,...ids])]);
              }}/>
            </View>
            <View style={wrap(5)}>
              <Touch label="批量启用" compact disabled={work()||!list().some(p=>can(p,"enable"))} onPress={()=>void action("enable",list())}/>
              <Touch label="批量停用" compact disabled={work()||!list().some(p=>can(p,"disable"))} onPress={()=>void action("disable",list())}/>
              <Touch label="批量卸载" compact danger disabled={work()||!list().length} onPress={()=>void action("remove",list())}/>
            </View>
          </View>
        </If>
        <If when={info()}><Text accessibilityLiveRegion="polite" style={caption()}>{info()}</Text></If>
        <ErrorLine message={warnings().join("；")}/>
        <Each of={visible()} key={p=>p.id}>{p=><View style={{...row(4),minHeight:70,borderRadius:16,paddingHorizontal:12,
          backgroundColor:checked().includes(p().id)?palette().accentMistSoft:palette().bgSurface}}>
          <Button accessibilityLabel={(editing()?(checked().includes(p().id)?"取消选择 ":"选择 "):"管理 ")+p().name}
            accessibilityState={{selected:editing()?checked().includes(p().id):undefined}} disabled={work()}
            onPress={()=>{if(editing())toggle(p().id);else{details.set(p().id);inspectedPlugin.set(p().id);}}}
            style={{...row(10),flex:1,minWidth:0,paddingVertical:9}} activeStyle={{opacity:0.78}}>
            <View style={{width:44,height:44,borderRadius:12,alignItems:"center",justifyContent:"center",backgroundColor:palette().bgElevated}}>
              <Text style={{fontSize:15,fontWeight:"600",color:p().enabled?palette().inkStrong:palette().inkMuted}}>{p().shortGlyph}</Text>
            </View>
            <View style={{flex:1,minWidth:0,gap:3}}>
              <View style={row(5)}><Text style={{flexShrink:1,fontSize:14,fontWeight:"600",color:palette().inkStrong,numberOfLines:1}}>{p().name}</Text>
                <Text style={{fontSize:10.5,color:palette().inkMuted}}>v{p().version}</Text></View>
              <Text style={{fontSize:11.5,color:palette().inkMuted,numberOfLines:1}}>{[p().kind==="source"?"内容源":"解析器",statusLabel(p().raw),...p().tags.slice(0,2)].join(" · ")}</Text>
            </View>
            <Icon name={editing()?(checked().includes(p().id)?"check":"layers"):"chevron-right"} size={15} color={palette().inkMuted}/>
          </Button>
          <If when={!editing()}><CinemaSwitch accessibilityLabel={"启用或停用 "+p().name} checked={p().enabled} disabled={work()||(!p().enabled&&!can(p(),"enable"))}
            onChange={next=>void action(next?"enable":"disable",[p()])}/></If>
        </View>}</Each>
        <If when={!visible().length}>
          <Empty icon="plugin" title={plugins().length?"没有符合条件的插件":"还没安装插件"} text={plugins().length?"换一个筛选条件试试。":"导入你选择的片源、解析器或订阅。"} action={!plugins().length?"添加第一个插件":undefined} onPress={importFlow.launch}/>
        </If>
      </If>
      <If when={view()==="subscriptions"}>
        <If when={!updates().subscriptions.length}><Empty icon="rss" title="还没有订阅" text="读取远程清单后，选择保存订阅即可追踪发布。" compact action="添加订阅" onPress={importFlow.launch}/></If>
        <Each of={updates().subscriptions} key={s=>s.id}>{s=><View style={panel()}>
          <Text style={sectionTitle()}>{s().name}</Text>
          <Text style={caption()}>{s().description}</Text>
          <View style={wrap(6)}>
            <Touch label="浏览更新" icon="refresh" compact onPress={()=>importFlow.subscription(s().id)}/>
            <Touch label="取消订阅" danger compact onPress={async()=>{
              const entry=s();
              const {action}=await AlertDialog.show({title:"停止订阅 "+entry.name+"？",description:"已安装的插件不受影响。",
                actions:[{id:"no",label:"返回",role:"cancel"},{id:"yes",label:"取消订阅",role:"destructive"}]});
              if(action==="yes")void hpp("subscriptions.remove",{id:entry.id}).then(refresh).catch(reportError);
            }}/>
          </View>
        </View>}</Each>
      </If>
      <If when={view()==="updates"}>
        <View style={wrap(7)}>
          <Touch label="检查更新" icon="refresh" compact disabled={work()||!plugins().length} onPress={importFlow.check}/>
          <If when={queue().length}><Touch label="全部更新" compact primary disabled={work()} onPress={()=>void update(queue().map(p=>p.id))}/></If>
        </View>
        <ErrorLine message={warnings().join("；")}/>
        <If when={!queue().length}><Empty icon="check" title="没有待安装的更新" text="可手动检查已安装插件的版本。" compact/></If>
        <Each of={queue()} key={p=>p.id}>{p=><View style={panel()}>
          <Text style={sectionTitle()}>{p().name} · v{p().version} → v{p().latestVersion}</Text>
          <View style={wrap(7)}>
            <Touch label="立即更新" primary compact disabled={work()} onPress={()=>void update([p().id])}/>
            <Touch label="忽略" compact disabled={work()} onPress={()=>void hpp("updates.dismiss",{id:p().id}).then(refresh).catch(reportError)}/>
          </View>
        </View>}</Each>
      </If>
      </MotionSurface>
    </Scroll>
    <MobileSheet open={!!current()} title={current()?.name||"插件详情"} description={current()?"v"+current()!.version+" · "+statusLabel(current()!.raw):""} close={close} locked={work()}>
      <If when={current()}>{p=><View style={{gap:11}}>
        <If when={p().description}><Text style={caption()}>{p().description}</Text></If>
        <View style={wrap(6)}>
          <Touch label={p().enabled?"停用插件":"启用插件"} compact disabled={work()} onPress={()=>void action(p().enabled?"disable":"enable",[p()])}/>
          <If when={p().enabled}><Touch label="重新加载" compact disabled={work()} onPress={()=>void hpp("retry",{id:p().id}).then(refresh).catch(reportError)}/></If>
          <If when={p().enabled&&p().kind==="source"}><Touch label="浏览该片库" compact onPress={()=>{selectedSource.set(p().id);close();openTab("category");}}/></If>
        </View>
        <ErrorLine message={warnings().join("；")}/>
        <MobilePluginDetails plugin={p()}/>
        <View style={wrap(6)}>
          <Touch label="提高优先级" compact icon="chevron-up" onPress={()=>movePluginPriority(p().id,-1)}/>
          <Touch label="降低优先级" compact icon="chevron-down" onPress={()=>movePluginPriority(p().id,1)}/>
          <Touch label="卸载插件" compact icon="trash" danger disabled={work()} onPress={()=>void action("remove",[p()])}/>
        </View>
      </View>}</If>
    </MobileSheet>
    <ImportSheet/>
  </View>;
}
