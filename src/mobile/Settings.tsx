import {Scroll, signal, Text, View, type JSX} from "nsh";
import {AlertDialog} from "nsh/base";
import {hpp, invoke, pluginError} from "../bridge";
import {
  booted, canGoBack, clearHistory, clearIndex, favorites, history, moveHistory, openTab,
  plugins, recentSearches, remember, reportError, saveProxy, settings, settingsAnchor, showToast,
  updateSettings, type AppSettingsState, type SettingsSection,
} from "../state/store";
import {applyThemePref, themePref} from "../theme/tokens";
import {CinemaSwitch} from "../ui/Controls";
import {HGhubMark} from "../ui/Icon";
import {MotionSurface} from "../ui/Motion";
import {MobileHomeScope} from "./HomeScope";
import {palette} from "./palette";
import {ShelfTab} from "./ShelfTab";
import {
  caption, endKeyboard, ErrorLine, MobileField, MobileSheet, mutedLine, panel,
  Rail, row, sectionTitle, Segments, Touch,
} from "./ui";

const sections = [
  {id:"appearance",label:"外观"}, {id:"playback",label:"播放"}, {id:"plugins",label:"插件"},
  {id:"network",label:"网络"}, {id:"local",label:"本地数据"}, {id:"about",label:"关于"},
] as const;
type Field = keyof {[K in keyof AppSettingsState as AppSettingsState[K] extends boolean ? K : never]:true};

function Setting(props:{title:string; hint?:string; children:JSX.Element}){
  return <View style={{...row(10),minHeight:44}}>
    <View style={{flex:1,gap:2}}><Text style={{fontSize:13.5,color:palette().inkStrong}}>{props.title}</Text>
      <If when={props.hint}><Text style={caption()}>{props.hint}</Text></If>
    </View>
    {props.children}
  </View>;
}

function Toggle(props:{field:Field; title:string; hint?:string}){
  const busy=signal(false);
  async function change(on:boolean){
    if (busy()||!booted()) return;
    busy.set(true);
    try {
      if(props.field==="strictSecurity"&&!on){
        const {action}=await AlertDialog.show({title:"关闭严格安全模式？",
          description:"插件与媒体请求将不再受严格网络策略限制。仅在使用可信插件、确实需要访问局域网时关闭。",
          actions:[{id:"cancel",label:"取消",role:"cancel"},{id:"confirm",label:"关闭严格安全模式",role:"destructive"}]});
        if(action!=="confirm")return;
      }
      await updateSettings({[props.field]:on});
    } finally {busy.set(false);}
  }
  return <Setting title={props.title} hint={props.hint}>
    <CinemaSwitch accessibilityLabel={props.title} checked={settings()[props.field]} disabled={!booted()||busy()} onChange={v=>void change(v)}/>
  </Setting>;
}

type Choice<T extends string|number>={id:T;label:string};
function Options<T extends string|number>(p:{title:string;hint?:string;value:T;items:readonly Choice<T>[];change:(v:T)=>void}){
  return <View style={{gap:5}}>
    <Text style={sectionTitle()}>{p.title}</Text>
    <If when={p.hint}><Text style={caption()}>{p.hint}</Text></If>
    <Segments items={p.items.map(i=>({id:String(i.id),label:i.label}))} selected={String(p.value)} change={key=>{
      const option=p.items.find(i=>String(i.id)===key);
      if(booted()&&option)p.change(option.id);
    }}/>
  </View>;
}

export function MobileSettings(){
  const back=()=>{endKeyboard();canGoBack()?moveHistory(-1):openTab("mine");};
  function change(id:SettingsSection){endKeyboard();settingsAnchor.set(id);}
  const section=()=>settingsAnchor()==="shortcuts"?"appearance":settingsAnchor();
  return <View style={{flex:1,backgroundColor:palette().bgVoid}}>
    <View style={{...row(5),paddingHorizontal:10,paddingTop:6}}>
      <Touch label="返回" icon="arrow-left" iconOnly onPress={back} style={{backgroundColor:"transparent"}}/>
      <Text style={{fontSize:17,fontWeight:"600",color:palette().inkStrong}}>设置</Text>
    </View>
    <Rail inset><Each of={sections} key={s=>s.id}>{s=><ShelfTab kind="chip" active={section()===s().id} label={s().label} onPress={()=>change(s().id)}/>}</Each></Rail>
    <Scroll style={{flex:1}} contentStyle={{paddingHorizontal:14,paddingTop:4,paddingBottom:24}}>
      <MotionSurface kind="drawerTab" identity={section()}>
        <If when={section()==="appearance"}><View style={panel()}>
          <Text style={sectionTitle()}>界面主题</Text>
          <Text style={caption()}>首页与播放页保持暗色，其余页面跟随所选主题。</Text>
          <Segments items={[{id:"dark",label:"静谧暗色"},{id:"light",label:"柔光纸白"},{id:"system",label:"跟随系统"}]}
            selected={themePref()} change={id=>{if(id==="dark"||id==="light"||id==="system")applyThemePref(id);}}/>
          <View style={mutedLine()}/>
          <Options title="启动后默认打开" hint="下次启动生效" value={settings().startPage}
            items={[{id:"recommend",label:"首页"},{id:"category",label:"分类"},{id:"plugins",label:"插件"},{id:"mine",label:"我的"}]}
            change={startPage=>void updateSettings({startPage})}/>
          <View style={mutedLine()}/>
          <Options title="分类海报列数" value={settings().cardColumns}
            items={[{id:0,label:"自动"},{id:2,label:"双列"},{id:3,label:"三列"}]}
            change={cardColumns=>void updateSettings({cardColumns})}/>
          <Toggle field="mobileTabIcons" title="底部导航显示图标" hint="关闭时只显示文字。"/>
        </View></If>
        <If when={section()==="playback"}><View style={panel()}>
          <Options title="首选画质" hint="优先尝试所选档位，具体取决于片源。" value={settings().defaultQuality}
            items={(["4K HDR","1080P","720P"] as const).map(id=>({id,label:id}))} change={defaultQuality=>void updateSettings({defaultQuality})}/>
          <Options title="默认播放倍速" hint="可在播放器中随时调整。" value={settings().defaultSpeed}
            items={(["0.75x","1.0x","1.25x","1.5x","2.0x"] as const).map(id=>({id,label:id}))} change={defaultSpeed=>void updateSettings({defaultSpeed})}/>
          <Toggle field="homeAutoPlay" title="首页自动播放"/>
          <Toggle field="autoNext" title="自动连播下一集"/>
          <Toggle field="muteOnStartup" title="启动时静音" hint="下次启动生效。"/>
          <Toggle field="playbackFallback" title="播放失败自动切换备用流" hint="尝试当前片源提供的其他可用流。"/>
        </View></If>
        <If when={section()==="plugins"}><View style={panel()}>
          <MobileHomeScope inline/>
          <View style={mutedLine()}/>
          <Toggle field="checkUpdatesOnStartup" title="启动时检查插件更新"/>
          <Toggle field="autoInstallUpdates" title="自动安装插件更新" hint="等待播放空闲后更新。"/>
          <View style={mutedLine()}/>
          <Options title="内容分级范围" hint="标准会排除标记为成人内容的片源。" value={settings().contentScope}
            items={[{id:"standard",label:"标准"},{id:"complete",label:"完整"}]} change={contentScope=>void updateSettings({contentScope})}/>
        </View></If>
        <If when={section()==="network"}><MobileNetwork/></If>
        <If when={section()==="local"}><MobileLocalData/></If>
        <If when={section()==="about"}><View style={panel()}>
          <View style={row(8)}><HGhubMark size={24}/><Text style={sectionTitle()}>HGhub · NSH 安卓预览版</Text></View>
          <Text style={caption()}>由用户自行导入内容源与解析器的原生播放器。</Text>
          <Touch label="查看发布记录" icon="info" onPress={()=>void invoke("open_url",{url:"https://github.com/Minireel/HGhub/releases"}).catch(reportError)}/>
        </View></If>
      </MotionSurface>
    </Scroll>
  </View>;
}

function MobileNetwork(){
  const mode=signal(settings().proxyMode), address=signal(settings().proxyUrl), url=signal("");
  const busy=signal(false), result=signal(""), failure=signal("");
  async function act(test:boolean){
    if (busy()) return;
    busy.set(true);endKeyboard();result.set("");failure.set("");
    try {
      if (test) {
        const r=await hpp<{ok:boolean;ms:number;error?:string}>("proxy.test",{
          mode:mode()==="direct"?"off":mode(),url:mode()==="custom"?address().trim():"",target:url().trim(),
        });
        if (r.ok) result.set("连接正常 · "+r.ms+" ms");
        else failure.set(r.error||"连接失败");
      } else await saveProxy(mode(),address());
    } catch (e) {failure.set(pluginError(e));} finally {busy.set(false);}
  }
  return <View style={panel()}>
    <Options title="网络代理" hint="用于插件请求。连接测试不会保存更改。" value={mode()}
      items={[{id:"system",label:"跟随系统"},{id:"direct",label:"直连"},{id:"custom",label:"手动配置"}]}
      change={m=>{if(!busy()){mode.set(m);result.set("");failure.set("");}}}/>
    <If when={mode()==="custom"}><MobileField label="代理服务器地址" placeholder="http://主机:端口" value={address()} onChange={address.set}/></If>
    <Touch label="保存代理" primary onPress={()=>void act(false)} disabled={busy()||mode()==="custom"&&!address().trim()}/>
    <View style={mutedLine()}/>
    <MobileField label="代理测试地址" placeholder="输入 HTTP(S) 测试地址" value={url()} onChange={url.set}/>
    <Touch label="测试连接" icon="globe" onPress={()=>void act(true)} disabled={busy()||!url().trim()||mode()==="custom"&&!address().trim()}/>
    <If when={!!result()}><Text style={{...caption(),color:palette().success}}>{result()}</Text></If>
    <ErrorLine message={failure()}/>
    <View style={mutedLine()}/>
    <Toggle field="strictSecurity" title="严格安全模式" hint="限制插件和媒体可访问的网络目标。"/>
  </View>;
}

function MobileLocalData(){
  const resolver=signal(false), routes=signal<Record<string,string>>({}), busy=signal(false), error=signal("");
  async function load(){
    busy.set(true);error.set("");
    try {routes.set(await hpp<Record<string,string>>("resolver.preferences.get"));}
    catch(e){error.set(pluginError(e));}finally{busy.set(false);}
  }
  async function forget(host?:string){
    if(busy())return;
    busy.set(true);error.set("");
    try{
      if(host)await hpp("resolver.preferences.set",{host,pluginId:null});
      else await hpp("resolver.preferences.clear");
      await load();
    }catch(e){error.set(pluginError(e));}finally{busy.set(false);}
  }
  async function clear(which:"history"|"search"){
    const {action}=await AlertDialog.show({
      title:which==="history"?"清空观看记录？":"清空搜索历史？",
      description:which==="history"?"仅删除本机观看记录，保留收藏和追更。":"清除这台设备上保存的搜索词。",
      actions:[{id:"cancel",label:"取消",role:"cancel"},{id:"clear",label:"确认清空",role:"destructive"}],
    });
    if(action!=="clear")return;
    if(which==="history")await clearHistory();
    else {recentSearches.set([]);await remember("recent",[]);}
  }
  return <View style={panel()}>
    <Text style={sectionTitle()}>本机片库</Text>
    <Text style={caption()}>{favorites().length} 部收藏 · {history().length} 条观看记录</Text>
    <Touch label="清空观看记录" disabled={!history().length} onPress={()=>void clear("history")}/>
    <Touch label="清空搜索历史" disabled={!recentSearches().length} onPress={()=>void clear("search")}/>
    <View style={mutedLine()}/>
    <Touch label="解析器站点偏好" icon="globe" onPress={()=>{resolver.set(true);void load();}}/>
    <Touch label="清理临时索引" icon="trash" onPress={()=>showToast("已清理 "+clearIndex()+" 个临时索引")}/>
    <Text style={caption()}>临时索引清理不会删除观看记录、收藏或插件。</Text>
    <MobileSheet open={resolver()} title="解析器站点偏好" close={()=>resolver.set(false)} locked={busy()}>
      <If when={!busy()&&!error()&&!Object.keys(routes()).length}><Text style={caption()}>暂无记住的站点。</Text></If>
      <Each of={Object.entries(routes())} key={r=>r[0]}>{r=><Setting title={r()[0]} hint={plugins().find(x=>x.id===r()[1])?.name||r()[1]}>
        <Touch label="忘记" name={"忘记 "+r()[0]+" 的解析器"} disabled={busy()} onPress={()=>void forget(r()[0])}/>
      </Setting>}</Each>
      <If when={Object.keys(routes()).length>0}><Touch label="清空解析器偏好" danger disabled={busy()} onPress={()=>void forget()}/></If>
      <ErrorLine message={error()}/>
    </MobileSheet>
  </View>;
}
