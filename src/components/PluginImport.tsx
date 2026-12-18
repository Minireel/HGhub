import { reduceMotion, cleanup, computed, Scroll, signal, Text, View } from "nsh";
import { Dialog, Input } from "nsh/base";
import { hpp, invoke, pluginError, type InstalledPlugin, type PluginFailure } from "../bridge";
import { requestId } from "../state/requests";
import { inspectedPlugin, onInputBlur, onInputFocus, plugins, refresh, reloadUpdates, reportError, showToast, updates } from "../state/store";
import { palette } from "../theme/tokens";
import { Chip, CinemaButton, CinemaSwitch, PillTab } from "../ui/Controls";
import { Icon } from "../ui/Icon";
import { MotionSurface } from "../ui/Motion";

interface ImportItem {key:string; id:string; name:string; version:string; source:string; installedVersion?:string; error?:PluginFailure}
interface Preview {token:string; name:string; description:string; items:ImportItem[]; updatesOnly:boolean; subscriptions?:{name:string;location:string}[]}
interface Outcome {id:string;plugin?:InstalledPlugin;error?:PluginFailure}
interface Check {preview:Preview;statuses:{id:string;status:string;error?:PluginFailure}[]}
export const statusLabel = (p:InstalledPlugin) => ({ready:"运行中",unloaded:"待加载",disabled:"已停用",failed:"加载失败",incompatible:"不兼容"})[p.status] || p.status;
export async function mutate(action:string, params:Record<string,unknown>, notice="") {
  try { await hpp(action,params); await refresh(); if(notice)showToast(notice); } catch(e){reportError(e);}
}
export const togglePluginEnabled = (id:string) => mutate("enable",{id,enabled:!plugins().find(p=>p.id===id)?.enabled});
export const updateSinglePlugin = (id:string) => mutate("updates.install",{ids:[id]});
export const updateAllPlugins = () => mutate("updates.install",{ids:plugins().filter(p=>p.latestVersion).map(p=>p.id)});

type ImportMode = "subscription"|"code"|"local";
export function usePluginImport() {
  const open = signal(false), mode = signal<ImportMode>("subscription");
  const source = signal(""), code = signal(""), error = signal(""), note = signal("");
  const preview = signal<Preview|null>(null), selected = signal<string[]>([]);
  const allowDowngrade=signal(false), installOnly=signal(false), busy=signal(false);
  let ticket="", disposed=false;
  function discard() {
    const current=preview();preview.set(null);selected.set([]);
    if(current) void hpp("distribution.discard",{token:current.token}).catch(()=>{});
  }
  function close() {
    if(ticket) void hpp("cancel",{requestId:ticket}).catch(()=>{});
    ticket="";discard();open.set(false);error.set("");note.set("");busy.set(false);
    allowDowngrade.set(false);installOnly.set(false);onInputBlur();
  }
  cleanup(()=>{disposed=true;close();});
  function choose(data:Preview) {
    if(disposed) {void hpp("distribution.discard",{token:data.token}).catch(()=>{});return;}
    discard();preview.set(data);
    selected.set(data.items.filter(i=>!i.error && !i.installedVersion).map(i=>i.key));
    if(data.updatesOnly) selected.set(data.items.filter(i=>!i.error && i.version!==i.installedVersion).map(i=>i.key));
  }
  function run(work:(id:string)=>Promise<void>) {
    if(busy())return;
    open.set(true);busy.set(true);error.set("");note.set("");
    const id=ticket=requestId();
    void work(id).catch(e=>{if(ticket===id)error.set(pluginError(e));}).finally(()=>{if(ticket===id){ticket="";busy.set(false);}});
  }
  function read() {
    run(async id=>{
      if(mode()==="code") {
        if(!code().trim())throw new Error("请粘贴 JavaScript 插件源码");
        const result=await hpp<InstalledPlugin>("import",{code:code(),allowDowngrade:allowDowngrade(),installOnly:installOnly()});
        if(ticket!==id)return;
        inspectedPlugin.set(result.meta.id);code.set("");close();await refresh();
        showToast(result.error?.message || ("已安装「"+result.meta.name+"」"));return;
      }
      const locations=mode()==="local"?await invoke<string[]>("pick_plugin_files"):source().trim().split(/\r?\n/).map(v=>v.trim()).filter(Boolean);
      if(ticket!==id || (mode()==="local"&&!locations.length))return;
      if(!locations.length)throw new Error("请输入 URL 或选择本地文件");
      const data=await hpp<Preview>("distribution.preview",{locations,requestId:id});
      if(ticket===id)choose(data);else void hpp("distribution.discard",{token:data.token}).catch(()=>{});
    });
  }
  function check() {
    if(!plugins().length) {showToast("请先导入插件");return;}
    run(async id=>{
      const result=await hpp<Check>("updates.check",{ids:plugins().map(p=>p.id),requestId:id});
      if(ticket!==id)return;
      choose(result.preview);
      const problems=result.statuses.filter(x=>x.status==="failed"||x.status==="noSource");
      note.set("检查 "+result.statuses.length+" 个插件，"+result.preview.items.length+" 项可选。"+problems.map(x=>x.id+" · "+(x.error?.message||"无更新地址")).join("；"));
      await reloadUpdates();
    });
  }
  function subscription(id:string) {
    run(async rid=>{
      const data=await hpp<Preview>("subscriptions.refresh",{id,requestId:rid});
      if(ticket===rid)choose(data);
    });
  }
  function install() {
    const p=preview(); if(!p||!selected().length)return;
    run(async rid=>{
      const result=await hpp<{items:Outcome[]}>("distribution.apply",{token:p.token,selected:selected(),installOnly:installOnly(),allowDowngrade:allowDowngrade(),requestId:rid});
      if(ticket!==rid)return;
      preview.set(null);
      const success=result.items.find(x=>x.plugin);
      if(success?.plugin)inspectedPlugin.set(success.plugin.meta.id);
      const failures=result.items.filter(x=>x.error||x.plugin?.error);
      await refresh();
      if(failures.length) error.set(failures.map(x=>x.id+" · "+(x.error?.message||x.plugin?.error?.message)).join("；"));
      else {source.set("");close();showToast("已安装 "+result.items.length+" 个插件");}
    });
  }
  const valid=computed(()=>preview()?.items.filter(x=>!x.error).map(x=>x.key) || []);
  function Modal() {
    return <Dialog open={open()} animation={reduceMotion()?"none":"fade"} onOpenChange={e=>{if(!e.open)close();}} accessibilityLabel="导入或订阅插件"
      backdropStyle={{backgroundColor:"rgba(6,8,12,0.72)"}} style={{flex:1,alignItems:"center",justifyContent:"center",pointerEvents:"box-none"}}>
      <MotionSurface kind="modal" style={{width:540,borderRadius:24,borderCurve:"continuous",backgroundColor:palette().bgSurface,boxShadow:palette().shadowCinema,padding:22,gap:16}}>
        <Text style={{fontSize:17,fontWeight:"700",color:palette().inkStrong}}>导入插件与订阅源</Text>
        <Text style={{fontSize:12,color:palette().inkSecondary}}>插件会运行 JavaScript 并发起网络请求。只安装你信任的来源。</Text>
        <If when={!preview()}>
          <View style={{flexDirection:"row",padding:4,gap:4,borderRadius:999,backgroundColor:palette().bgSubtle}}>
            <PillTab label="网址 / 订阅" icon="rss" active={mode()==="subscription"} onPress={()=>mode.set("subscription")}/>
            <PillTab label="粘贴源码" icon="plugin" active={mode()==="code"} onPress={()=>mode.set("code")}/>
            <PillTab label="本地文件" icon="folder" active={mode()==="local"} onPress={()=>mode.set("local")}/>
          </View>
          <If when={mode()==="subscription"}><Input accessibilityLabel="插件或订阅地址" multiline value={source()} placeholder="HTTPS 插件地址或 manifest.json 所在路径，每行一个"
            onFocus={onInputFocus} onBlur={onInputBlur} onChange={e=>source.set(e.value)}
            style={{height:82,padding:12,borderRadius:12,fontSize:13,color:palette().inkStrong,backgroundColor:palette().bgSubtle,placeholderColor:palette().inkMuted}}/></If>
          <If when={mode()==="code"}><Input accessibilityLabel="插件源码" multiline value={code()} placeholder="export const meta = …"
            onFocus={onInputFocus} onBlur={onInputBlur} onChange={e=>code.set(e.value)}
            style={{height:126,padding:12,borderRadius:12,fontSize:12,color:palette().inkStrong,backgroundColor:palette().bgSubtle,placeholderColor:palette().inkMuted}}/></If>
          <If when={mode()==="local"}>
            <View style={{height:92,borderRadius:16,backgroundColor:palette().bgSubtle,alignItems:"center",justifyContent:"center",gap:8}}>
              <Icon name="folder" size={25} color={palette().inkSecondary}/>
              <Text style={{fontSize:13,color:palette().inkPrimary}}>选择 JavaScript 插件或 JSON 列表，确认后再安装</Text>
            </View>
          </If>
        </If>
        <If when={preview()}>{p=><Scroll style={{maxHeight:235}} contentStyle={{gap:10}}>
          <View style={{flexDirection:"row",alignItems:"center",justifyContent:"space-between"}}>
            <Text style={{fontSize:14,fontWeight:"600",color:palette().inkStrong}}>{p().name||"导入预览"} · {p().items.length} 项</Text>
            <Chip label={selected().length===valid().length?"取消全选":"全选"} onPress={()=>selected.set(selected().length===valid().length?[]:valid())}/>
          </View>
          <Each of={p().subscriptions||[]} key={s=>s.location}>{s=>
            <CinemaButton label={updates().subscriptions.some(x=>x.location===s().location)?"已订阅 · "+s().name:"保存订阅 · "+s().name} size="sm"
              disabled={busy()||updates().subscriptions.some(x=>x.location===s().location)}
              onPress={()=>run(async()=>{await hpp("subscriptions.save",{token:p().token,location:s().location});await reloadUpdates();note.set("已保存订阅");})}/>
          }</Each>
          <Each of={p().items} key={x=>x.key}>{x=>
            <View style={{flexDirection:"row",alignItems:"center",gap:10,padding:10,borderRadius:12,backgroundColor:palette().bgSubtle}}>
              <View style={{flex:1,gap:4}}>
                <Text style={{fontSize:13,color:palette().inkStrong}}>{x().name || x().id || "文件"} {x().installedVersion?"v"+x().installedVersion+" → ":""}{x().version?"v"+x().version:""}</Text>
                <Text style={{fontSize:11,color:x().error?palette().danger:palette().inkMuted,numberOfLines:2}}>{x().error?.message||x().source}</Text>
              </View>
              <CinemaSwitch accessibilityLabel={"选择 "+x().name} disabled={busy()||!!x().error} checked={selected().includes(x().key)}
                onChange={on=>selected.update(keys=>on?[...keys,x().key]:keys.filter(k=>k!==x().key))}/>
            </View>
          }</Each>
        </Scroll>}</If>
        <View style={{flexDirection:"row",alignItems:"center",gap:8}}>
          <Chip label="仅安装不启用" active={installOnly()} onPress={()=>installOnly.update(x=>!x)}/>
          <Chip label="允许降级" active={allowDowngrade()} onPress={()=>allowDowngrade.update(x=>!x)}/>
        </View>
        <If when={!!error()||!!note()}><Text style={{fontSize:12,numberOfLines:4,color:error()?palette().danger:palette().inkSecondary}}>{error()||note()}</Text></If>
        <View style={{flexDirection:"row",gap:10,justifyContent:"flex-end"}}>
          <CinemaButton label="取消" size="sm" onPress={close}/>
          <CinemaButton label={busy()?"正在处理…":preview()?"安装所选 ("+selected().length+")":mode()==="code"?"安装源码":mode()==="local"?"选择文件":"读取列表或插件"}
            disabled={busy()|| (!!preview() && !selected().length)} variant="primary" size="sm" onPress={()=>preview()?install():read()}/>
        </View>
      </MotionSurface>
    </Dialog>;
  }
  return {Modal,open:()=>open.set(true),check,subscription};
}
