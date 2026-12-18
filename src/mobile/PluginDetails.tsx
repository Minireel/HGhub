import { cleanup, effect, signal, Text, untracked, View } from "nsh";
import type { PluginItem } from "../data/model";
import { hpp, invoke, pluginError, type Endpoint, type Form, type UserProfile } from "../bridge";
import { call } from "../state/requests";
import { excludedSearch, excludeFromSearch, refresh, tagPlugin } from "../state/store";
import { HppImage } from "../ui/HppImage";
import { palette } from "../theme/tokens";
import {caption, endKeyboard, ErrorLine, MobileField, panel, row, sectionTitle, Touch, wrap} from "./ui";

type Actions={id:string;label:string;form?:Form;description?:string};
type Target=Actions&{kind:"auth"|"ui"};
const formValues=(form?:Form, old:Record<string,string>={})=>Object.fromEntries((form?.fields||[]).map(f=>[f.key,f.value??old[f.key]??""]));

/** HPP controls elected by each plugin, presented without a desktop inspector. */
export function MobilePluginDetails(props:{plugin:PluginItem}){
  const p=()=>props.plugin;
  const profile=signal<UserProfile|null>(null), auth=signal<Actions[]>([]), actions=signal<Actions[]>([]), register=signal("");
  const target=signal<Target|null>(null), values=signal<Record<string,string>>({});
  const endpoints=signal<Endpoint[]>([]), logs=signal(""), tag=signal("");
  const settingsData=signal<Record<string,unknown>>({});
  const busy=signal(false),error=signal(""),reload=signal(0);
  let epoch=0;
  cleanup(()=>{++epoch;endKeyboard();});
  effect(()=>{
    const id=p().id,version=p().raw.revision,enabled=p().enabled,status=p().status;reload();
    void version;
    untracked(()=>{
      const n=++epoch;
      const methods=p().raw.methods;
      profile.set(null);auth.set([]);actions.set([]);register.set("");target.set(null);values.set({});
      endpoints.set([]);settingsData.set({});logs.set("");tag.set(p().tags.join("，"));error.set("");busy.set(false);
      function assign<T>(promise:Promise<T>,set:(v:T)=>void){
        void promise.then(v=>{if(epoch===n)set(v);}).catch(e=>{if(epoch===n)error.set(pluginError(e));});
      }
      if(p().raw.meta.settings?.length)assign(hpp<Record<string,unknown>>("settings.get",{id}),v=>settingsData.set(v));
      if(!enabled||!["ready","unloaded"].includes(status))return;
      if(methods.includes("auth.getProfile"))assign(call<UserProfile|null>(id,"auth.getProfile"),v=>profile.set(v));
      if(methods.includes("auth.getMethods"))assign(hpp<{methods:Actions[];registerUrl?:string}>("form.actions",{id,target:"auth"}),v=>{auth.set(v.methods);register.set(v.registerUrl||"");});
      if(methods.includes("ui.getActions"))assign(hpp<Actions[]>("form.actions",{id,target:"ui"}),v=>actions.set(v));
      if(methods.includes("endpoints.list"))assign(hpp<Endpoint[]>("endpoint.list",{id,refresh:false}),v=>endpoints.set(v));
    });
  });
  function run(fn:(id:string,n:number)=>Promise<void>){
    if(busy())return;
    const id=p().id,n=epoch;
    busy.set(true);error.set("");
    void fn(id,n).catch(e=>{if(n===epoch)error.set(pluginError(e));}).finally(()=>{if(n===epoch)busy.set(false);});
  }
  function submit(t:Target){
    run(async(id,n)=>{
      const missing=t.form?.fields.find(f=>f.required&&!values()[f.key]?.trim());
      if(missing)throw new Error("请填写 "+(missing.label||missing.key));
      endKeyboard();
      const result=await hpp<{status:string;form?:Form;message?:string}>("form.submit",{id,target:{kind:t.kind,id:t.id},values:values()});
      if(n!==epoch)return;
      if(result.status==="next"&&result.form){target.set({...t,form:result.form});values.set(formValues(result.form,values()));return;}
      target.set(null);values.set({});await refresh();reload.update(x=>x+1);
    });
  }
  const choose=(t:Target)=>{target.set(t);values.set(formValues(t.form));if(!t.form)submit(t);};
  return <View style={{gap:11}}>
    <ErrorLine message={error()||p().raw.error?.message||""}/>
    <If when={p().raw.methods.includes("auth.getMethods")||p().raw.methods.includes("ui.getActions")}>
      <View style={panel()}>
        <Text style={sectionTitle()}>片源账号与操作</Text>
        <View style={wrap(6)}>
          <If when={profile()}>{user=><Text style={caption()}>已登录：{user().name}</Text>}</If>
          <If when={profile()}><Touch label="退出片源账号" compact disabled={busy()} onPress={()=>run(async id=>{await call(id,"auth.logout");reload.update(x=>x+1);})}/></If>
          <If when={!profile()}><Each of={auth()} key={a=>a.id}>{a=><Touch label={a().label} icon="user" compact disabled={busy()} onPress={()=>choose({...a(),kind:"auth"})}/>}</Each></If>
          <If when={register()}><Touch label="注册" compact disabled={busy()} onPress={()=>run(async()=>{await invoke("open_url",{url:register()});})}/></If>
          <Each of={actions()} key={a=>a.id}>{a=><Touch label={a().label} compact disabled={busy()} onPress={()=>choose({...a(),kind:"ui"})}/>}</Each>
        </View>
        <If when={target()}>{t=><View style={{gap:9}}>
          <Text style={sectionTitle()}>{t().form?.title||t().label}</Text>
          <If when={t().form?.description}><Text style={caption()}>{t().form?.description}</Text></If>
          <Each of={(t().form?.fields||[]).filter(f=>f.type!=="hidden")} key={f=>f.key}>{f=><View style={{gap:6}}>
            <Text style={caption()}>{f().label||f().key}</Text>
            <If when={f().image}><View style={{width:140,height:54,borderRadius:8,overflow:"hidden",backgroundColor:palette().bgSubtle}}><HppImage id={p().id} asset={f().image} contain/></View></If>
            <If when={f().type==="select"} else={<MobileField label={f().label||f().key} placeholder={f().placeholder||f().label||""} masked={f().type==="password"}
              value={values()[f().key]||""} onChange={v=>values.update(old=>({...old,[f().key]:v}))} submit={()=>submit(t())}/>}>
              <View style={wrap(6)}><Each of={f().options||[]} key={o=>o.value}>{o=><Touch label={o().label} compact active={values()[f().key]===o().value}
                onPress={()=>values.update(old=>({...old,[f().key]:o().value}))}/>}</Each></View>
            </If>
          </View>}</Each>
          <View style={wrap(6)}>
            <Touch label={busy()?"处理中…":t().form?.submitLabel||"提交"} primary disabled={busy()} onPress={()=>submit(t())}/>
            <Touch label="取消操作" disabled={busy()} onPress={()=>{target.set(null);values.set({});endKeyboard();}}/>
          </View>
        </View>}</If>
      </View>
    </If>
    <If when={p().raw.meta.settings?.length}>
      <View style={panel()}>
        <Text style={sectionTitle()}>插件独立设置</Text>
        <Each of={p().raw.meta.settings||[]} key={s=>s.key}>{s=>{
          const v=()=>settingsData()[s().key]??s().default??"";
          const write=(value:unknown)=>run(async id=>{
            const spec=s();
            if(spec.type==="number"){
              if(value!==""&&(!Number.isFinite(Number(value))||(spec.min!==undefined&&Number(value)<spec.min)||(spec.max!==undefined&&Number(value)>spec.max)))throw new Error("请输入范围内的数字");
              value=value===""?(spec.default??null):Number(value);
            }
            await hpp("settings.set",{id,key:spec.key,value});
            settingsData.update(old=>({...old,[spec.key]:value}));
            await refresh();endKeyboard();
          });
          return <View style={{gap:6}}>
            <Text style={caption()}>{s().label}</Text>
            <If when={s().description}><Text style={caption()}>{s().description}</Text></If>
            <If when={s().type==="switch"}><Touch label={v()===true?"已开启":"已关闭"} active={v()===true} onPress={()=>write(v()!==true)} disabled={busy()}/></If>
            <If when={s().type==="select"}><View style={wrap(6)}><Each of={s().options||[]} key={o=>o.value}>{o=><Touch label={o().label} compact active={v()===o().value} disabled={busy()} onPress={()=>write(o().value)}/>}</Each></View></If>
            <If when={["text","number","password"].includes(s().type)}><View style={row(7)}>
              <View style={{flex:1}}><MobileField label={s().label} placeholder={s().placeholder||s().label} masked={s().type==="password"} value={String(v())}
                onChange={value=>settingsData.update(old=>({...old,[s().key]:value}))} submit={()=>write(v())}/></View>
              <Touch label="保存" compact disabled={busy()} onPress={()=>write(v())}/>
            </View></If>
          </View>;
        }}</Each>
      </View>
    </If>
    <If when={p().raw.methods.includes("endpoints.list")}>
      <View style={panel()}>
        <View style={{...row(),justifyContent:"space-between"}}>
          <Text style={sectionTitle()}>站点线路</Text>
          <Touch label="刷新线路" compact disabled={busy()} onPress={()=>run(async(id,n)=>{const x=await hpp<Endpoint[]>("endpoint.list",{id,refresh:true});if(n===epoch)endpoints.set(x);})}/>
        </View>
        <Each of={endpoints()} key={x=>x.id}>{x=><Touch label={x().label||x().id} active={p().raw.endpoint?.id===x().id} disabled={busy()}
          onPress={()=>run(async id=>{await hpp("endpoint.set",{id,endpointId:x().id});await refresh();})}/>}</Each>
      </View>
    </If>
    <If when={p().kind==="source"}>
      <View style={panel()}>
        <Text style={sectionTitle()}>片源标签和搜索</Text>
        <View style={row(7)}>
          <View style={{flex:1}}><MobileField label="片源标签" placeholder="逗号分隔多个标签" value={tag()} onChange={v=>tag.set(v)}/></View>
          <Touch label="保存标签" disabled={busy()} compact onPress={()=>{tagPlugin(p().id,tag());endKeyboard();}}/>
        </View>
        <Touch label={excludedSearch().includes(p().id)?"已从综合搜索排除":"参与综合搜索"} active={!excludedSearch().includes(p().id)}
          onPress={()=>excludeFromSearch(p().id,!excludedSearch().includes(p().id))}/>
      </View>
    </If>
    <View style={wrap(6)}>
      <Touch label="运行日志" icon="info" compact onPress={()=>run(async(id,n)=>{const l=await hpp<unknown[]>("logs",{id});if(n===epoch)logs.set(l.map(x=>JSON.stringify(x)).join("\n")||"暂无运行日志");})}/>
      <If when={p().raw.canRestore}><Touch label="回退版本" compact disabled={busy()} onPress={()=>run(async id=>{await hpp("restore",{id});await refresh();})}/></If>
    </View>
    <If when={logs()}><Text style={{fontSize:11,color:palette().inkSecondary,lineHeight:17}}>{logs()}</Text></If>
  </View>;
}
