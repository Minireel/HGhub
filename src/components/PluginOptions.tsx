import { cleanup, computed, effect, signal, Text, untracked, View } from "nsh";
import { Input } from "nsh/base";
import { hpp, invoke, pluginError, type Endpoint, type Form, type UserProfile } from "../bridge";
import type { PluginItem } from "../data/model";
import { excludedSearch, excludeFromSearch, onInputFocus, onInputBlur, refresh, showToast, tagPlugin } from "../state/store";
import { call } from "../state/requests";
import { palette } from "../theme/tokens";
import { Chip, CinemaButton, CinemaSwitch } from "../ui/Controls";
import { HppImage } from "../ui/HppImage";

type Action = { id:string; label:string; form?:Form; description?:string };
type Target = Action & {kind:"auth"|"ui"};
type Probe = {id:string;ok:boolean;latencyMs:number;error?:string;status?:number};
const init = (form?:Form, prior:Record<string,string>={}) => Object.fromEntries((form?.fields??[]).map(f=>[f.key,f.value ?? prior[f.key] ?? ""]));

export function PluginOptions(props:{plugin:PluginItem}) {
  const id=()=>props.plugin.id;
  const busy=signal(false), error=signal(""), tags=signal(""), logs=signal("");
  const settings=signal<Record<string,unknown>>({}), endpoints=signal<Endpoint[]>([]), probes=signal<Probe[]>([]);
  const auth=signal<Action[]>([]), ui=signal<Action[]>([]), profile=signal<UserProfile|null>(null);
  const register=signal(""),target=signal<Target|null>(null), values=signal<Record<string,string>>({});
  const ready=computed(()=>props.plugin.enabled&&["ready","unloaded"].includes(props.plugin.status));
  let epoch=0;
  function run(work:(key:string,n:number)=>Promise<void>) {
    if(busy())return;
    const n=epoch;
    busy.set(true);error.set("");
    void work(id(),n).catch(e=>{if(n===epoch)error.set(pluginError(e));}).finally(()=>{if(n===epoch)busy.set(false);});
  }
  const reload=signal(0);
  effect(()=>{
    const key=id(), active=ready(), revision=props.plugin.raw.revision;
    reload();
    untracked(()=>{
      const n=++epoch;
      tags.set(props.plugin.tags.join("，"));logs.set("");settings.set({});endpoints.set([]);probes.set([]);
      auth.set([]);ui.set([]);profile.set(null);register.set("");target.set(null);values.set({});error.set("");busy.set(false);
      const methods=props.plugin.raw.methods;
      const set=<T,>(p:Promise<T>, fn:(t:T)=>void)=>void p.then(value=>{if(n===epoch)fn(value);}).catch(e=>{if(n===epoch)error.set(pluginError(e));});
      if(props.plugin.raw.meta.settings?.length)set(hpp<Record<string,unknown>>("settings.get",{id:key}),v=>settings.set(v));
      if(!active)return;
      if(methods.includes("endpoints.list"))set(hpp<Endpoint[]>("endpoint.list",{id:key,refresh:false}),v=>endpoints.set(v));
      if(methods.includes("auth.getMethods"))set(hpp<{methods:Action[];registerUrl?:string}>("form.actions",{id:key,target:"auth"}),v=>{auth.set(v.methods);register.set(v.registerUrl||"");});
      if(methods.includes("auth.getProfile"))set(call<UserProfile|null>(key,"auth.getProfile"),v=>profile.set(v));
      if(methods.includes("ui.getActions"))set(hpp<Action[]>("form.actions",{id:key,target:"ui"}),v=>ui.set(v));
    });
  });
  cleanup(()=>{++epoch;onInputBlur();});
  const submit=(t:Target)=>run(async(key,n)=>{
    const invalid=t.form?.fields.find(f=>f.required && !values()[f.key]?.trim());
    if(invalid)throw new Error("请填写 "+(invalid.label||invalid.key));
    const result=await hpp<{status:string;form?:Form;message?:string}>("form.submit",{id:key,target:{kind:t.kind,id:t.id},values:values()});
    if(n!==epoch)return;
    if(result.status==="next" && result.form) { target.set({...t,form:result.form});values.set({...values(),...init(result.form,values())}); }
    else { target.set(null);values.set({});showToast(result.message||"操作成功");reload.update(v=>v+1);await refresh(); }
  });
  const select=(t:Target)=>{target.set(t);values.set(init(t.form));if(!t.form)submit(t);};
  const row=()=>({flexDirection:"row" as const,flexWrap:"wrap" as const,alignItems:"center" as const,gap:7});
  const input=()=>({height:34,paddingHorizontal:10,borderRadius:10,fontSize:12,color:palette().inkPrimary,backgroundColor:palette().bgSubtle,placeholderColor:palette().inkMuted});
  return <View style={{gap:12}}>
    <If when={!!props.plugin.raw.error || !!error()}><Text style={{fontSize:12,color:palette().danger}}>{error()||props.plugin.raw.error?.message}</Text></If>
    <View style={row()}>
      <If when={!!profile()}><Text style={{fontSize:13,color:palette().inkStrong}}>{profile()?.name}</Text>
        <CinemaButton label="退出登录" size="sm" onPress={()=>run(async key=>{await call(key,"auth.logout");reload.update(x=>x+1);await refresh();})}/></If>
      <If when={!profile()}><Each of={auth()} key={x=>x.id}>{a=><CinemaButton size="sm" icon="user" label={a().label} onPress={()=>select({...a(),kind:"auth"})}/>}</Each></If>
      <If when={!!register()}><CinemaButton size="sm" label="注册" onPress={()=>run(()=>invoke("open_url",{url:register()}))}/></If>
      <Each of={ui()} key={x=>x.id}>{a=><CinemaButton size="sm" label={a().label} onPress={()=>select({...a(),kind:"ui"})}/>}</Each>
    </View>
    <If when={target()}>{t=><View style={{gap:8}}>
      <Text style={{fontSize:13,color:palette().inkStrong}}>{t().form?.title||t().label}</Text>
      <Text style={{fontSize:12,color:palette().inkSecondary}}>{t().form?.description||t().description||""}</Text>
      <Each of={t().form?.fields.filter(x=>x.type!=="hidden")||[]} key={x=>x.key}>{f=><View style={{gap:6}}>
        <Text style={{fontSize:12,color:palette().inkPrimary}}>{f().label||f().key}</Text>
        <If when={!!f().image}><View style={{height:72}}><HppImage id={id()} asset={f().image} contain/></View></If>
        <If when={f().type==="select"} else={<Input masked={f().type==="password"} value={values()[f().key]||""} placeholder={f().placeholder}
          onChange={e=>values.update(v=>({...v,[f().key]:e.value}))} onFocus={onInputFocus} onBlur={onInputBlur} style={input()}/>}>
          <View style={row()}><Each of={f().options||[]} key={v=>v.value}>{v=><Chip label={v().label} active={values()[f().key]===v().value} onPress={()=>values.update(old=>({...old,[f().key]:v().value}))}/>}</Each></View>
        </If>
      </View>}</Each>
      <View style={row()}><CinemaButton label={t().form?.submitLabel||"提交"} disabled={busy()} variant="primary" onPress={()=>submit(t())}/>
        <CinemaButton label="关闭" disabled={busy()} onPress={()=>{target.set(null);values.set({});}}/></View>
    </View>}</If>
    <If when={ready() && props.plugin.raw.methods.includes("endpoints.list")}>
      <View style={row()}><CinemaButton label="刷新线路" size="sm" onPress={()=>run(async(key,n)=>{
        const v=await hpp<Endpoint[]>("endpoint.list",{id:key,refresh:true}); if(n===epoch)endpoints.set(v);await refresh();
      })}/><CinemaButton label="探测延迟" size="sm" onPress={()=>run(async(key,n)=>{
        const results=await hpp<Probe[]>("endpoint.probe",{id:key});if(n===epoch)probes.set(results);
      })}/></View>
      <View style={row()}><Each of={endpoints()} key={e=>e.id}>{e=>{
        const probe=()=>probes().find(x=>x.id===e().id);
        return <Chip label={(e().label || e().id)+(probe()?probe()!.ok?" · "+probe()!.latencyMs+"ms":" · 不可达":"")} active={props.plugin.raw.endpoint?.id===e().id}
          onPress={()=>run(async key=>{await hpp("endpoint.set",{id:key,endpointId:e().id});await refresh();})}/>;
      }}</Each></View>
    </If>
    <Each of={props.plugin.raw.meta.settings||[]} key={f=>f.key}>{f=>{
      const value=()=>settings()[f().key]??f().default??"";
      const change=(x:unknown)=>settings.update(v=>({...v,[f().key]:x}));
      return <View style={{gap:6}}>
        <View style={{...row(),justifyContent:"space-between"}}>
          <Text style={{fontSize:12,color:palette().inkStrong}}>{f().label}</Text>
          <Chip label="保存" onPress={()=>run(async key=>{
            const v=f().type==="number"?Number(value()):value();
            if(typeof v==="number"&&!Number.isFinite(v))throw new Error("请输入有效数字");
            await hpp("settings.set",{id:key,key:f().key,value:v});await refresh();showToast("已保存");
          })}/>
        </View>
        <If when={!!f().description}><Text style={{fontSize:11,color:palette().inkMuted}}>{f().description}</Text></If>
        <If when={f().type==="switch"}><CinemaSwitch checked={value()===true} onChange={change}/></If>
        <If when={f().type==="select"}><View style={row()}><Each of={f().options||[]} key={x=>x.value}>{x=><Chip label={x().label} active={value()===x().value} onPress={()=>change(x().value)}/>}</Each></View></If>
        <If when={!["switch","select"].includes(f().type)}><Input value={String(value())} placeholder={f().placeholder} masked={f().type==="password"}
          onChange={e=>change(e.value)} onFocus={onInputFocus} onBlur={onInputBlur} style={input()}/></If>
      </View>;
    }}</Each>
    <If when={props.plugin.kind==="source"}>
      <View style={row()}>
        <Chip label="参与聚合搜索" active={!excludedSearch().includes(id())} onPress={()=>excludeFromSearch(id(),!excludedSearch().includes(id()))}/>
      </View>
      <Input placeholder="片源标签，以逗号分隔" value={tags()} onChange={e=>tags.set(e.value)} onFocus={onInputFocus} onBlur={onInputBlur} style={input()}/>
      <Chip label="保存标签" onPress={()=>{tagPlugin(id(),tags());showToast("已保存标签");}}/>
    </If>
    <View style={row()}>
      <CinemaButton size="sm" label="运行日志" onPress={()=>run(async(key,n)=>{
        const v=await hpp<unknown[]>("logs",{id:key});if(n===epoch)logs.set(v.map(x=>JSON.stringify(x)).join("\n")||"暂无运行日志");
      })}/>
      <If when={props.plugin.raw.canRestore}><CinemaButton size="sm" label="回退版本" onPress={()=>run(async key=>{await hpp("restore",{id:key});await refresh();})}/></If>
      <If when={props.plugin.raw.meta.homepage}><CinemaButton size="sm" label="主页" onPress={()=>run(()=>invoke("open_url",{url:props.plugin.raw.meta.homepage}))}/></If>
    </View>
    <If when={logs()}><Text style={{fontSize:11,color:palette().inkMuted}}>{logs().slice(-6000)}</Text></If>
  </View>;
}
