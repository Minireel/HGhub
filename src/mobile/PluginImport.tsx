import { cleanup, computed, signal, Text, View } from "nsh";
import { hpp, invoke, pluginError, type InstalledPlugin, type PluginFailure } from "../bridge";
import { requestId } from "../state/requests";
import { inspectedPlugin, plugins, refresh, reloadUpdates, showToast, updates } from "../state/store";
import { ErrorLine, caption, endKeyboard, MobileField, MobileSheet, panel, sectionTitle, Touch, wrap } from "./ui";

interface PreviewItem{key:string;id:string;name:string;source:string;version:string;installedVersion?:string;error?:PluginFailure}
interface Preview{token:string; name:string; description:string; items:PreviewItem[]; subscriptions?:{name:string;location:string}[]}
type Mode="url"|"files"|"directory"|"code";

export function useMobileImport(){
  const open=signal(false), mode=signal<Mode>("url"), source=signal(""), code=signal("");
  const busy=signal(false), error=signal(""), note=signal("");
  const preview=signal<Preview|null>(null), picked=signal<string[]>([]), waitInstall=signal(false), downgrade=signal(false);
  let token="",disposed=false;
  const valid=computed(()=>preview()?.items.filter(x=>!x.error)||[]);
  function discard(){const p=preview();preview.set(null);picked.set([]);if(p)void hpp("distribution.discard",{token:p.token}).catch(()=>{});}
  function close(){
    if(token)void hpp("cancel",{requestId:token}).catch(()=>{});
    token="";discard();endKeyboard();open.set(false);busy.set(false);error.set("");note.set("");code.set("");source.set("");waitInstall.set(false);downgrade.set(false);
  }
  cleanup(()=>{disposed=true;close();});
  function launch(){
    if(!open()){mode.set("url");open.set(true);}
  }
  function choose(p:Preview,changes=false){
    if(disposed){void hpp("distribution.discard",{token:p.token}).catch(()=>{});return;}
    discard();preview.set(p);
    picked.set(p.items.filter(x=>!x.error&&(!x.installedVersion||changes&&x.installedVersion!==x.version)).map(x=>x.key));
  }
  function run(fn:(id:string)=>Promise<void>){
    if(busy())return;
    const id=requestId();token=id;busy.set(true);error.set("");
    void fn(id).catch(e=>{if(token===id)error.set(pluginError(e));}).finally(()=>{if(token===id){token="";busy.set(false);}});
  }
  function scan(){
    endKeyboard();
    run(async id=>{
      if(mode()==="code"){
        if(!code().trim())throw new Error("请先粘贴插件源码");
        const result=await hpp<InstalledPlugin>("import",{code:code(),allowDowngrade:downgrade(),installOnly:waitInstall()});
        await refresh();code.set("");
        if(result.error){error.set(result.error.message);return;}
        inspectedPlugin.set(result.meta.id);close();showToast("已导入 "+result.meta.name);return;
      }
      let locations:string[]=[];
      if(mode()==="files")locations=await invoke<string[]>("pick_plugin_files");
      else if(mode()==="directory"){
        const dir=await invoke<{files:{name:string;location:string}[]}>("pick_plugin_directory");
        locations=(dir?.files||[]).filter(x=>/\.(?:js|mjs|json)$/i.test(x.name)).map(x=>x.location).slice(0,80);
      }else locations=source().split(/\r?\n/).map(s=>s.trim()).filter(Boolean);
      if(token!==id)return;
      if(!locations.length){if(mode()==="url")throw new Error("请填写完整的插件或订阅地址");return;}
      const result=await hpp<Preview>("distribution.preview",{locations,requestId:id});
      if(token===id)choose(result);else void hpp("distribution.discard",{token:result.token}).catch(()=>{});
    });
  }
  function check(){
    if(!plugins().length){showToast("请先导入插件");return;}
    launch();
    run(async id=>{
      const res=await hpp<{preview:Preview;statuses:{id:string;status:string;error?:PluginFailure}[]}>("updates.check",{ids:plugins().map(p=>p.id),requestId:id});
      if(token!==id)return;choose(res.preview,true);
      const failed=res.statuses.filter(p=>p.status==="failed"||p.status==="noSource");
      note.set(failed.length?failed.map(p=>p.id+" · "+(p.error?.message||"未配置更新来源")).join("；"):"已检查 "+res.statuses.length+" 个插件");
      await reloadUpdates();
    });
  }
  function subscription(s:string){
    launch();
    run(async id=>{
      const res=await hpp<Preview>("subscriptions.refresh",{id:s,requestId:id});
      if(token===id)choose(res,true);else void hpp("distribution.discard",{token:res.token}).catch(()=>{});
    });
  }
  function apply(){
    const p=preview();if(!p||!picked().length)return;
    run(async id=>{
      const result=await hpp<{items:{id:string; plugin?:InstalledPlugin;error?:PluginFailure}[]}>("distribution.apply",{
        token:p.token,selected:picked(),installOnly:waitInstall(),allowDowngrade:downgrade(),requestId:id});
      if(token!==id)return;
      preview.set(null);picked.set([]);
      const failed=result.items.filter(x=>x.error||x.plugin?.error);
      await refresh();
      if(failed.length)error.set(failed.map(x=>x.id+"： "+(x.error?.message||x.plugin?.error?.message)).join("；"));
      else{close();showToast("已安装 "+result.items.length+" 个插件");}
    });
  }
  function ImportSheet(){
    return <MobileSheet open={open()} title={preview()?"导入预览":"添加插件"} description="插件可执行 JavaScript 并联网，只加载你信任的来源。" close={close}
      footer={<View style={wrap(7)}>
        <Touch label="取消" onPress={close}/>
        <Touch label={busy()?"处理中…":preview()?"安装所选 ("+picked().length+")":mode()==="files"?"选择文件":mode()==="directory"?"选择目录":mode()==="code"?"确认加载源码":"读取列表"} primary
          disabled={busy()||!!preview()&&!picked().length} onPress={preview()?apply:scan}/>
      </View>}>
      <If when={!preview()}>
        <View style={wrap(6)}>
          <Touch label="网址" compact active={mode()==="url"} disabled={busy()} onPress={()=>mode.set("url")}/>
          <Touch label="本地文件" compact active={mode()==="files"} disabled={busy()} onPress={()=>mode.set("files")}/>
          <Touch label="目录清单" compact active={mode()==="directory"} disabled={busy()} onPress={()=>mode.set("directory")}/>
          <Touch label="粘贴源码" compact active={mode()==="code"} disabled={busy()} onPress={()=>mode.set("code")}/>
        </View>
        <If when={mode()==="url"}><MobileField label="插件或订阅网址" placeholder="每行一个 HTTPS 地址…" value={source()} onChange={v=>source.set(v)} multiline/></If>
        <If when={mode()==="code"}><MobileField label="JavaScript 源码" placeholder="粘贴完整 JS 插件" value={code()} onChange={v=>code.set(v)} multiline/></If>
        <If when={mode()==="files"||mode()==="directory"}><Text style={caption()}>Android 只授权你明确选择的文件或目录，无需授予全部存储权限。</Text></If>
      </If>
      <If when={preview()}>{p=><View style={{gap:8}}>
        <Text style={sectionTitle()}>{p().name||"插件列表"} · {p().items.length} 项</Text>
        <If when={p().description}><Text style={caption()}>{p().description}</Text></If>
        <Touch label={picked().length===valid().length?"取消全选":"全选可安装"} disabled={busy()||!valid().length}
          onPress={()=>picked.set(picked().length===valid().length?[]:valid().map(x=>x.key))}/>
        <Each of={p().subscriptions||[]} key={s=>s.location}>{s=><Touch label={updates().subscriptions.some(v=>v.location===s().location)?"已订阅 · "+s().name:"保存订阅 · "+s().name}
          disabled={busy()||updates().subscriptions.some(v=>v.location===s().location)} onPress={()=>run(async()=>{await hpp("subscriptions.save",{token:p().token,location:s().location});await reloadUpdates();})}/>}</Each>
        <Each of={p().items} key={x=>x.key}>{x=><View style={panel()}>
          <Touch label={(x().name||x().id||"插件")+" · "+(x().version||"未知版本")} active={picked().includes(x().key)}
            icon={picked().includes(x().key)?"check":"plugin"} disabled={busy()||!!x().error}
            onPress={()=>picked.update(old=>old.includes(x().key)?old.filter(v=>v!==x().key):[...old,x().key])}/>
          <ErrorLine message={x().error?.message||""}/>
        </View>}</Each>
      </View>}</If>
      <View style={wrap(6)}>
        <Touch label="仅安装不启用" active={waitInstall()} compact disabled={busy()} onPress={()=>waitInstall.update(x=>!x)}/>
        <Touch label="允许降级" active={downgrade()} compact disabled={busy()} onPress={()=>downgrade.update(x=>!x)}/>
      </View>
      <If when={note()}><Text style={caption()}>{note()}</Text></If>
      <ErrorLine message={error()}/>
    </MobileSheet>;
  }
  return {launch,check,subscription,ImportSheet};
}
