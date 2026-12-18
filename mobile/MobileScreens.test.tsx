import { expect, open, test } from "nsh/test";

/** An isolated host fixture, the same envelope as Kotlin -> Rust. */
function fixture(theme:"dark"|"light"="dark", includeRatedSource=false){
  const basic=(id:string,label:string,methods:string[],enabled=true)=>({meta:{id,name:label,version:"1.1.0",protocol:1},enabled,status:enabled?"ready":"disabled",revision:"1",methods});
  const a=basic("alpha","行舟片库",["catalog.getCategories","catalog.list","catalog.getFilters","search.search","search.getFilters","media.getDetail","media.resolvePlayback"]);
  const b=basic("beta","金枝片库",["search.search"]);
  const c=basic("gamma","待启用片源",["search.search"],false);
  const rated=basic("delta","扩展分级片源",["catalog.getCategories","catalog.list"]);
  const plugins=includeRatedSource?[a,b,c,{...rated,meta:{...rated.meta,mature:true}}]:[a,b,c];
  const movie={id:"cloud-stone",title:"云上石阶",type:"movie",tags:["悬疑"]};
  let library=[{pluginId:"alpha",mediaId:movie.id,item:movie,favorite:true,tracking:false,updatedAt:1800000000000,
    lastProgress:{episodeId:"s1",positionSec:42,durationSec:90,at:1800000000000}}];
  const prefs:Record<string,unknown>={theme,tags:{alpha:["片单"]}};
  const log:{action:string;params:any}[]=[];
  let strict=true;
  let proxy={mode:"system",url:""};
  let policy={autoInstall:false,checkOnStartup:false};
  const routes:Record<string,string>={"film.example":"trusted-parser"};
  function handler(value:any){
    try{
      const {command,args}=value;
      const success=(data:unknown)=>({ok:true,data});
      if(command==="media_capabilities")return success({formats:["progressive"],codecs:["h264"]});
      if(command==="prefs_get")return success(prefs);
      if(command==="prefs_set"){prefs[args.key]=args.value;return success(null);}
      if(command==="app_boot")return success({strict_security:strict});
      if(command==="security_set"){log.push({action:command,params:args});strict=args.strict;return success(strict);}
      if(command==="open_url"){log.push({action:command,params:args});return success(null);}
      if(command==="pick_plugin_files")return success(["content://hghub-saf/demo.js"]);
      if(command!=="hpp_manage")return success(null);
      const {action,params}=args;log.push({action,params});
      if(action==="host.media.configure"||action==="cancel"||action==="distribution.discard")return success(null);
      if(action==="list")return success(plugins);
      if(action==="proxy.get")return success(proxy);
      if(action==="proxy.test"){return success({ok:true,ms:38});}
      if(action==="proxy.set"){
        if(params.url==="http://invalid.example")return {ok:false,error:{code:"INVALID_PARAMS",message:"代理地址无效"}};
        proxy=params;return success(proxy);
      }
      if(action==="updates.policy.set"){policy=params;return success(policy);}
      if(action==="updates.state")return success({policy,subscriptions:[],items:[]});
      if(action==="resolver.preferences.get")return success(routes);
      if(action==="resolver.preferences.set"){delete routes[params.host];return success(null);}
      if(action==="library.list")return success(library);
      if(action==="library.history.remove"||action==="library.history.clear"){library=library.map(row=>({...row,lastProgress:undefined!}));return success(null);}
      if(action==="enable"){
        const p=plugins.find(p=>p.meta.id===params.id)!;p.enabled=params.enabled;p.status=p.enabled?"ready":"disabled";return success(p);
      }
      if(action==="remove"){const i=plugins.findIndex(x=>x.meta.id===params.id);plugins.splice(i,1);return success(null);}
      if(action==="distribution.preview"){
        if(params.locations[0]!=="content://hghub-saf/demo.js")throw new Error("Not the SAF-authorized URI");
        return success({token:"approved-test-preview",name:"测试插件列表",items:[{key:"extra",id:"extra",name:"新片源",source:"content://hghub-saf/demo.js",version:"1.1.0"}]});
      }
      if(action==="distribution.apply"){
        const plugin=basic("extra","新片源",["search.search"]);
        plugins.push(plugin);
        return success({items:[{id:plugin.meta.id,plugin}]});
      }
      if(action==="call"){
        const {id,method}=params;
        if(method==="catalog.getCategories")return success([{id:"movie",label:"电影",sorts:[{id:"new",label:"最新"}]}]);
        if(method==="catalog.getFilters")return success({filters:[{id:"genre",label:"类型",options:[{id:"mystery",label:"悬疑"}]}]});
        if(method==="search.getFilters")return success([{id:"genre",label:"类型",options:[{id:"mystery",label:"悬疑"}]}]);
        if(method==="catalog.list"&&params.args.limit===20)return success({items:[]});
        if(method==="catalog.list")return success({items:[movie,{...movie,id:"m2",title:"第二部作品"},{...movie,id:"m3",title:"第三部作品"}]});
        if(method==="search.search")return success({items:[id==="alpha"?movie:{...movie,id:"beta-card",title:"金枝影像"}]});
      }
      return success(null);
    }catch(e){return {ok:false,error:{code:"TEST_FIXTURE",message:String(e)}};}
  }
  return {log,prefs,host:{params:{platform:"android",nativeMedia:true},handlers:{"hpp.invoke":handler}}};
}

test("320 dp classification and pre-submit search sheets respect safe area, IME and Back",async()=>{
  const f=fixture();
  const app=await open("./App.tsx",{platform:"android",width:320,height:680,safeArea:{top:31,bottom:26,left:0,right:0},host:f.host,reducedMotion:true});
  await app.press("分类");
  await app.waitFor("label:打开搜索");
  const search=app.layout("label:打开搜索")!;
  expect(search.y>=31&&search.width>=44&&search.height>=44&&search.x+search.width<=320).toBe(true);
  await app.waitFor("电影");
  await app.waitFor("label:打开 第二部作品");
  const cols2=app.layout("label:打开 第二部作品")!;
  const third=app.layout("label:打开 第三部作品")!;
  expect(third.y>cols2.y&&cols2.x>third.x).toBe(true);
  await app.press("label:切换三列");
  const cols3=app.layout("label:打开 第三部作品")!;
  expect(cols3.width<cols2.width&&cols3.y===app.layout("label:打开 第二部作品")!.y).toBe(true);
  await app.press("label:筛选");
  await app.waitFor("分类筛选");
  await app.press("label:悬疑");
  await app.back();
  expect(app.shows("label:打开搜索")).toBe(true);
  await app.press("label:打开搜索");
  await app.waitFor("label:搜索关键词");
  expect(app.shows("label:提交搜索")).toBe(true);
  await app.press("label:搜索范围 · 综合 · 2 源");
  await app.press("label:单选");
  await app.press("label:行舟片库 >> nth=0");
  await app.press("label:悬疑");
  await app.press("label:完成");
  const before=f.log.filter(x=>x.action==="call"&&x.params.method==="search.search").length;
  expect(before).toBe(0);
  await app.setKeyboardHeight(215);
  await app.type("label:搜索关键词","云上");
  expect(app.shows("label:我的")).toBe(false);
  await app.host.send("android.back");
  expect(app.shows("label:搜索关键词")).toBe(true);
  await app.setKeyboardHeight(0);
  expect(app.value("label:搜索关键词")).toBe("云上");
  await app.submit("label:搜索关键词");
  await app.waitFor("云上石阶");
  expect(app.texts()).not.toContain("金枝影像");
  const call=f.log.find(x=>x.action==="call"&&x.params.method==="search.search");
  expect(call?.params).toMatchObject({id:"alpha",args:{query:"云上",filters:{genre:["mystery"]}}});
  await app.host.send("android.back");
  expect(app.shows("label:打开搜索")).toBe(true);
});

test("warm-light personal library and plugin management: local history, SAF preview, batch enable and safe delete",async()=>{
  const f=fixture("light");
  const app=await open("./App.tsx",{platform:"android",colorScheme:"light",width:390,height:790,safeArea:{top:26,bottom:28,left:0,right:0},host:f.host,reducedMotion:true});
  await app.press("分类");
  await app.press("我的");
  await app.waitFor("本地片库");
  expect(app.spanStyle("text:本地片库").color.startsWith("#151820")).toBe(true);
  await app.waitFor("云上石阶");
  await app.waitFor("label:续播");
  await app.press("label:本集已看完");
  await app.waitFor("没有符合筛选的作品");
  await app.press("label:显示全部");
  await app.press("label:插件订阅");
  await app.waitFor("还没有订阅");
  await app.press("我的");
  await app.press("label:管理");
  await app.press("label:选择 云上石阶");
  app.onDialog(d=>d.buttons.find(b=>b==="确认移除")||null);
  await app.press("label:移除所选");
  await app.waitFor("还没留下观看记录");
  await app.press("label:我的收藏");
  await app.waitFor("云上石阶");
  await app.press("label:插件源");
  await app.waitFor("待启用片源");
  await app.press("label:添加插件");
  await app.press("label:本地文件");
  await app.press("label:选择文件");
  await app.waitFor("导入预览");
  expect(f.log.some(row=>row.action==="distribution.apply")).toBe(false);
  await app.press("label:安装所选 (1)");
  await app.waitFor("新片源");
  await app.press("label:批量管理");
  await app.press("label:选择 待启用片源");
  await app.press("label:批量启用");
  await app.waitFor("启用 · 1 个成功");
  await app.press("label:选择 新片源");
  app.onDialog(()=> "取消");
  await app.press("label:批量卸载");
  expect(f.log.some(row=>row.action==="remove")).toBe(false);
  app.onDialog(()=> "确认卸载");
  await app.press("label:批量卸载");
  await app.waitFor("卸载 · 1 个成功");
  expect(f.log.some(row=>row.action==="remove"&&row.params.id==="extra")).toBe(true);
});

test("four primary destinations, pushed settings and real preferences retain a local library",async()=>{
  const f=fixture("light");
  const app=await open("./App.tsx",{platform:"android",width:390,height:800,safeArea:{top:24,bottom:24,left:0,right:0},host:f.host,reducedMotion:true});
  await app.press("我的");await app.waitFor("本地片库");
  expect(app.shows("id:android-tabs")).toBe(true);
  await app.press("label:打开设置");
  expect(app.shows("id:android-tabs")).toBe(false);
  await app.press("label:播放");
  await app.press("label:720P");
  expect((f.prefs.desktop as {defaultQuality:string}).defaultQuality).toBe("720P");
  await app.press("label:1.5x");
  expect((f.prefs.desktop as {defaultSpeed:string}).defaultSpeed).toBe("1.5x");
  await app.press("label:外观");
  await app.press("label:静谧暗色");
  expect(f.prefs.theme).toBe("dark");
  await app.press("label:本地数据");
  app.onDialog(()=>"取消");
  await app.press("label:清空观看记录");
  expect(f.log.some(e=>e.action==="library.history.clear")).toBe(false);
  await app.host.send("android.back");await app.waitFor("本地片库");
  expect(app.spanStyle("text:本地片库").color.startsWith("#f6f7fa")).toBe(true);
  expect(app.shows("label:续播")).toBe(true);
  await app.press("label:插件");await app.waitFor("label:启用或停用 待启用片源");
  await app.press("label:启用或停用 待启用片源");
  expect(f.log.some(e=>e.action==="enable"&&e.params.id==="gamma"&&e.params.enabled===true)).toBe(true);
});


test("Android settings change startup, catalog layout, plugin update policy and real host network/resolver preferences",async()=>{
  const f=fixture("light",true);
  const handset={platform:"android",width:390,height:810,host:f.host,reducedMotion:true} as const;
  const app=await open("./App.tsx",handset);
  await app.press("分类");await app.waitFor("label:打开 第二部作品");
  expect(app.shows("label:扩展分级片源")).toBe(false);
  await app.press("我的");await app.waitFor("本地片库");
  expect(app.shows("id:tab-icon-category")).toBe(false);
  await app.press("label:打开设置");
  await app.press("label:分类");
  await app.press("label:三列");
  await app.press("label:底部导航显示图标");
  expect(f.prefs.desktop).toMatchObject({startPage:"category",cardColumns:3,mobileTabIcons:true});
  await app.press("label:播放");
  await app.press("label:播放失败自动切换备用流");
  expect(f.prefs.desktop).toMatchObject({playbackFallback:false});
  await app.press("label:插件");
  await app.press("label:自动安装插件更新");
  expect(f.log.some(e=>e.action==="updates.policy.set"&&e.params.autoInstall)).toBe(true);
  await app.press("label:完整");
  expect(f.prefs.desktop).toMatchObject({contentScope:"complete"});
  await app.press("label:网络");
  await app.press("label:手动配置");
  await app.type("label:代理服务器地址","http://proxy.example:7890");
  await app.type("label:代理测试地址","https://film.example/");
  await app.press("label:测试连接");await app.waitFor("连接正常 · 38 ms");
  expect(f.log.find(e=>e.action==="proxy.test")?.params).toMatchObject({mode:"custom",url:"http://proxy.example:7890",target:"https://film.example/"});
  expect(f.log.some(e=>e.action==="proxy.set")).toBe(false);
  await app.press("label:清空代理服务器地址");
  await app.type("label:代理服务器地址","http://invalid.example");
  await app.press("label:保存代理");await app.waitFor("代理地址无效");
  expect(app.shows("text:代理设置已保存")).toBe(false);
  await app.press("label:清空代理服务器地址");
  await app.type("label:代理服务器地址","http://proxy.example:7890");
  await app.press("label:保存代理");await app.waitFor("代理设置已保存");
  expect(f.log.filter(e=>e.action==="proxy.set").at(-1)?.params).toMatchObject({mode:"custom",url:"http://proxy.example:7890"});
  app.onDialog(()=>"取消");
  await app.press("label:严格安全模式");
  expect(f.log.some(e=>e.action==="security_set")).toBe(false);
  app.onDialog(()=>"关闭严格安全模式");
  await app.press("label:严格安全模式");
  expect(f.log.find(e=>e.action==="security_set")?.params.strict).toBe(false);
  await app.press("label:本地数据");
  await app.press("label:解析器站点偏好");await app.waitFor("film.example");
  await app.press("label:忘记 film.example 的解析器");
  await app.waitFor("暂无记住的站点。");
  expect(f.log.find(e=>e.action==="resolver.preferences.set")?.params).toMatchObject({host:"film.example",pluginId:null});
  await app.press("label:关闭");
  expect(app.shows("text:暂无记住的站点。")).toBe(false);
  await app.press("label:关于");await app.press("label:查看发布记录");
  expect(f.log.some(e=>e.action==="open_url"&&e.params.url==="https://github.com/Minireel/HGhub/releases")).toBe(true);
  const reopened=await open("./App.tsx",handset);
  await reopened.waitFor("label:打开 第二部作品");
  expect(reopened.shows("id:tab-icon-category")).toBe(true);
  expect(reopened.shows("label:扩展分级片源")).toBe(true);
  expect(reopened.layout("label:打开 第二部作品")!.y).toBe(reopened.layout("label:打开 第三部作品")!.y);
  await reopened.press("label:我的");await reopened.press("label:打开设置");await reopened.press("label:网络");
  expect(reopened.value("label:代理服务器地址")).toBe("http://proxy.example:7890");
});
