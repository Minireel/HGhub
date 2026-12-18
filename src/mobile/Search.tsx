import { cleanup, computed, effect, Scroll, signal, Text, View } from "nsh";
import { Button } from "nsh/base";
import { CinemaArtwork } from "../ui/CinemaArtwork";
import { Icon } from "../ui/Icon";
import { MotionSurface } from "../ui/Motion";
import { federatedSearch, toggleFilter, type ValueMap } from "../state/browse";
import { RequestGroup } from "../state/requests";
import { bootError, booted, excludedSearch, favorites, history, leaveSearch, openTab, recommendations, playDramaFrom, recentSearches, remember, searchInputText, searchQuery, searchScope, setSearchScope, submitSearch, type SearchScope } from "../state/store";
import { palette } from "./palette";
import type { Filter } from "../protocol";
import { caption, Empty, endKeyboard, ErrorLine, MobileField, mobileGutter, Rail, MobileSheet, panel, PosterGrid, row, sectionTitle, Touch, wrap } from "./ui";

export function Filters(props:{filters:Filter[];values:()=>ValueMap;change:(v:ValueMap)=>void;clear?:boolean}){
  return <View style={{gap:11}}>
    <Each of={props.filters} key={f=>f.id}>{f=><View style={{gap:6}}>
      <Text style={sectionTitle()}>{f().label}</Text>
      <View style={wrap(6)}>
        <Touch label="不限" compact active={!(props.values()[f().id]?.length)} onPress={()=>props.change(toggleFilter(props.values(),f(),""))}/>
        <Each of={f().options} key={o=>o.id}>{o=><Touch label={o().label} compact active={props.values()[f().id]?.includes(o().id)}
          onPress={()=>props.change(toggleFilter(props.values(),f(),o().id))}/>}</Each>
      </View>
    </View>}</Each>
    <If when={props.clear&&Object.keys(props.values()).length>0}><Touch label="清除筛选" icon="x" onPress={()=>props.change({})}/></If>
  </View>;
}

export function MobileSearch(){
  const search=federatedSearch(searchScope), sheet=signal(false);
  const draft=()=>searchInputText().trim();
  const submitted=()=>searchQuery().length>0;
  const ready=()=>!!draft()&&search.targetsFor(draft()).length>0;
  const completions=signal<string[]>([]);
  effect(()=>{
    const from=searchScope().mode==="single"?search.chosen()[0]:undefined;
    const q=draft();
    completions.set([]);
    if(!from?.raw.methods.includes("search.suggest")||!q||q===searchQuery()||q.length>80||/[\\/@:=?#\r\n]/.test(q))return;
    const group=new RequestGroup();
    const timer=setTimeout(()=>void group.call<string[]>(from.id,"search.suggest",{query:q})
      .then(items=>{if(!group.cancelled)completions.set([...new Set(items)].slice(0,8));}).catch(()=>{}),300);
    cleanup(()=>{clearTimeout(timer);group.cancel();});
  });
  const chosenCount=()=>search.chosen().length;
  function setMode(mode:SearchScope["mode"]){
    const available=search.enabled();
    let ids=searchScope().ids.filter(id=>available.some(p=>p.id===id));
    if(!ids.length&&available.length)ids=[available[0].id];
    setSearchScope({mode,ids:mode==="single"?ids.slice(0,1):ids});
  }
  function select(id:string){
    const {mode,ids}=searchScope();
    setSearchScope({mode,ids:mode==="single"?[id]:ids.includes(id)?ids.filter(v=>v!==id):[...ids,id]});
  }
  function submit(q=draft()){
    const value=q.trim();
    if(!value||!search.targetsFor(value).length)return;
    endKeyboard();
    if(value===searchQuery()) search.retry(); else submitSearch(value);
  }
  const scopeLabel=()=>searchScope().mode==="all"?"综合 · "+chosenCount()+" 源":searchScope().mode==="single"?(search.chosen()[0]?.name||"单一片源"):"已选 "+chosenCount()+" 源";
  const related=computed(()=>completions().length?completions():search.suggestions().slice(0,8));
  return <View style={{flex:1,backgroundColor:palette().bgVoid}}>
    <View style={{paddingHorizontal:12,paddingTop:8,gap:6,paddingBottom:7}}>
      <View style={row(4)}>
        <Touch label="返回" icon="arrow-left" iconOnly style={{backgroundColor:"transparent"}} onPress={leaveSearch}/>
        <View style={{flex:1,minWidth:0}}><MobileField label="搜索关键词" icon="search" value={searchInputText()} placeholder="搜剧名、作者或影片链接…"
          onChange={value=>{searchInputText.set(value);if(!value.trim())searchQuery.set("");}} submit={submit}/></View>
        <Button accessibilityLabel="提交搜索" disabled={!ready()} onPress={()=>submit()} style={{minWidth:44,height:44,justifyContent:"center",alignItems:"center",opacity:ready()?1:.6}}>
          <Text style={{fontSize:13.5,fontWeight:"600",color:palette().inkStrong}}>搜索</Text>
        </Button>
      </View>
      <Rail>
        <Touch label={"综合片源 ("+search.enabled().filter(p=>!excludedSearch().includes(p.id)).length+")"} compact active={searchScope().mode==="all"} onPress={()=>setMode("all")}/>
        <Touch label={searchScope().mode==="multiple"?"已选 "+chosenCount()+" 源":"范围"} name={"搜索范围 · "+scopeLabel()} icon="sliders" compact
          active={searchScope().mode==="multiple"} onPress={()=>{endKeyboard();sheet.set(true);}}/>
        <Each of={search.enabled()} key={p=>p.id}>{p=><Touch label={p().name} name={"只搜索 "+p().name} compact active={searchScope().mode==="single"&&searchScope().ids[0]===p().id}
          onPress={()=>setSearchScope({mode:"single",ids:[p().id]})}/>}</Each>
      </Rail>
    </View>

    <Scroll style={{flex:1}} contentStyle={{paddingHorizontal:mobileGutter(),paddingTop:5,paddingBottom:24,gap:13}}>
      <If when={related().length>0&&!submitted()}>
        <View style={panel()}>
          <Text style={sectionTitle()}>{completions().length?"片源建议":"热门搜索"}</Text>
          <View style={wrap(6)}><Each of={related()} key={q=>q}>{q=><Touch label={q()} compact onPress={()=>submit(q())}/>}</Each></View>
        </View>
      </If>
      <If when={recentSearches().length>0&&!submitted()}>
        <View style={panel()}>
          <View style={{...row(),justifyContent:"space-between"}}>
            <Text style={sectionTitle()}>最近搜索</Text>
            <Touch label="清空搜索记录" icon="trash" iconOnly onPress={()=>{recentSearches.set([]);void remember("recent",[]);}}/>
          </View>
          <View style={wrap(6)}><Each of={recentSearches()} key={q=>q}>{q=><Touch label={q()} compact onPress={()=>submit(q())}/>}</Each></View>
        </View>
      </If>
      <If when={!draft()&&recommendations().length>0}>
        <Text style={sectionTitle()}>片库精选</Text>
        <PosterGrid dense items={recommendations().slice(0,6).map(drama=>({drama}))} onOpen={d=>void playDramaFrom(d.id)}/>
      </If>
      <If when={search.loading()}><Text style={caption()}>正在搜索所选片源…</Text></If>
      <If when={submitted()}><Text style={sectionTitle()}>搜索结果 · {search.rows().length} 部</Text></If>
      <ErrorLine message={search.errors().join("；")}/>
      <If when={search.errors().length>0}><Touch label="重试搜索" icon="refresh" onPress={search.retry}/></If>
      <If when={search.rows().length>0}>
        <MotionSurface kind="state" identity={searchQuery()} style={{gap:10}}>
          <Each of={search.rows()} key={drama=>drama.id}>{d=><Button accessibilityLabel={"打开 "+d().title} onPress={()=>void playDramaFrom(d().id)}
            style={{...row(12),backgroundColor:palette().bgSurface,borderRadius:16,padding:10}} activeStyle={{opacity:.85}}>
            <View style={{width:78,height:108,borderRadius:10,overflow:"hidden",backgroundColor:palette().bgSubtle}}>
              <CinemaArtwork drama={d()} variant="thumb"/>
            </View>
            <View style={{flex:1,minWidth:0,gap:5}}>
              <View style={row(5)}><Text style={{flex:1,numberOfLines:1,fontSize:14,fontWeight:"600",color:palette().inkStrong}}>{d().title}</Text>
                <If when={favorites().includes(d().id)}><Icon name="star-filled" size={13} color={palette().accentMist}/></If></View>
              <View style={wrap(5)}><Text style={{fontSize:11,paddingHorizontal:5,paddingVertical:2,borderRadius:4,color:palette().accentMist,backgroundColor:palette().accentMistSoft}}>{d().pluginName}</Text>
                <Text style={caption()}>{d().format}</Text>
                <If when={d().item.score!==undefined}><Text style={caption()}>{d().item.score} 分</Text></If></View>
              <If when={d().synopsis}><Text style={{fontSize:11.5,numberOfLines:2,color:palette().inkMuted}}>{d().synopsis}</Text></If>
              <View style={{...row(5),justifyContent:"space-between"}}>
                <Text style={{flex:1,minWidth:0,numberOfLines:1,fontSize:11,color:palette().inkMuted}}>{d().genres.slice(0,2).join(" · ")}</Text>
                <Text style={{fontSize:11,paddingVertical:4,paddingHorizontal:9,borderRadius:12,color:palette().btnPrimaryInk,backgroundColor:palette().btnPrimaryBg}}>
                  {history().some(h=>h.dramaId===d().id)?"续播":"打开"}</Text>
              </View>
            </View>
          </Button>}</Each>
        </MotionSurface>
      </If>
      <If when={search.hasNext()}><Touch label="加载更多结果" disabled={search.loading()} onPress={search.more}/></If>
      <If when={!search.loading()&&!search.rows().length&&!search.errors().length&&(submitted()||!search.enabled().length||!chosenCount()||!!draft())}>
        <Empty icon="search" title={!booted()&&!bootError()?"正在加载片源…":!search.enabled().length?"没有可搜索的片源":submitted()?"没有匹配的作品":"从一个片名开始"}
          text={bootError()||(!search.enabled().length?"导入可搜索的插件后，就能在这找到内容。":
            submitted()?"试试更短的关键词，或更换搜索范围。":
            !chosenCount()?"先在搜索范围里选中片源。":draft()&&!ready()?"所选片源不支持这类关键词或链接。":"可先选搜索范围，再输入片名、作者或影片链接。")}
          action={!search.enabled().length&&booted()?"管理插件":undefined} onPress={()=>openTab("plugins")} />
      </If>
    </Scroll>

    <MobileSheet open={sheet()} title="搜索范围" description={chosenCount()+" 个来源参与搜索"} close={()=>sheet.set(false)}
      footer={<Touch label="完成" primary onPress={()=>sheet.set(false)}/>}>
      <View style={wrap(6)}>
        <Touch label="综合" active={searchScope().mode==="all"} onPress={()=>setMode("all")}/>
        <Touch label="单选" active={searchScope().mode==="single"} onPress={()=>setMode("single")}/>
        <Touch label="多选" active={searchScope().mode==="multiple"} onPress={()=>setMode("multiple")}/>
      </View>
      <Each of={search.enabled()} key={p=>p.id}>{p=><Touch label={p().name+(p().raw.methods.includes("search.search")?"":" · 仅链接")}
        icon={search.chosen().some(x=>x.id===p().id)?"check":"plugin"}
        active={search.chosen().some(x=>x.id===p().id)} disabled={searchScope().mode==="all"} onPress={()=>select(p().id)}/>}</Each>
      <If when={!search.enabled().length}><Empty title="没有已启用的搜索片源" text="先前往插件中心查看已安装的数据源。" compact
        action="管理插件" onPress={()=>{sheet.set(false);openTab("plugins");}}/></If>
      <Filters filters={search.filters()} values={search.values} change={v=>search.values.set(v)} clear/>
    </MobileSheet>
  </View>;
}
