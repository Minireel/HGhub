import {computed, Scroll, signal, Text, View} from "nsh";
import {Button} from "nsh/base";
import {Icon} from "../ui/Icon";
import {ShelfTab} from "./ShelfTab";
import {pluginError} from "../bridge";
import type {Drama} from "../data/model";
import {catalog} from "../state/browse";
import {activeTab, bootError, booted, fetchDetail, inspectedPlugin, openSearch, openTab, playDramaFrom, selectedSource, settings, sources, updateSettings} from "../state/store";
import {palette} from "./palette";
import {Filters} from "./Search";
import {caption, Empty, ErrorLine, mobileGutter, MobileSheet, PosterGrid, Rail, row, sectionTitle, Touch, wrap} from "./ui";

export function MobileCategory(){
  const dense=()=>settings().cardColumns===3;
  const columns=()=>settings().cardColumns===2?2:settings().cardColumns===3?3:undefined;
  const picker=signal(false), filters=signal(false), tag=signal("");
  const reading=signal<Drama|null>(null), readError=signal("");
  const available=computed(()=>sources().filter(p=>p.entries.length>0));
  const tags=computed(()=>[...new Set(available().flatMap(p=>p.tags))]);
  const visible=computed(()=>available().filter(p=>!tag()||p.tags.includes(tag())));
  const current=computed(()=>available().find(p=>p.id===selectedSource())||available()[0]);
  const browse=catalog(current,()=>activeTab()==="category");
  const filterCount=()=>Object.values(browse.values()).filter(v=>v.length).length;
  function enter(d:Drama){
    if(d.kind!=="article"){void playDramaFrom(d.id);return;}
    reading.set(d);readError.set("");
    void fetchDetail(d).then(value=>{if(reading()?.id===value.id)reading.set(value);})
      .catch(e=>{if(reading()?.id===d.id)readError.set(pluginError(e));});
  }
  return <View style={{flex:1,backgroundColor:palette().bgVoid}}>
    <View style={{...row(8),paddingHorizontal:mobileGutter(),paddingTop:8,paddingBottom:4}}>
      <Button accessibilityLabel="打开搜索" onPress={openSearch} style={{...row(8),flex:1,minHeight:44,borderRadius:24,paddingHorizontal:14,backgroundColor:palette().bgSurface}} activeStyle={{opacity:0.8}}>
        <Icon name="search" size={16} color={palette().inkMuted}/><Text style={{fontSize:13,color:palette().inkMuted,flex:1,numberOfLines:1}}>搜索剧名、演员、题材或片源…</Text>
      </Button>
      <Touch label="按插件" icon="plugin" compact style={{borderRadius:22,borderWidth:0,backgroundColor:palette().bgSurface}} onPress={()=>available().length?picker.set(true):openTab("plugins")}/>
    </View>
    <Scroll style={{flex:1}} contentStyle={{paddingHorizontal:mobileGutter(),paddingBottom:24}}>
      <If when={!!current()}>
        <Rail><Each of={available()} key={v=>v.id}>{p=><ShelfTab label={p().name} active={current()?.id===p().id} onPress={()=>selectedSource.set(p().id)}/>}</Each></Rail>
        <If when={(current()?.entries.length||0)>1||browse.categories().length>0||browse.labels().length>0}>
          <Rail>
            <If when={(current()?.entries.length||0)>1}>
              <Each of={current()?.entries||[]} key={x=>x}>{x=><ShelfTab kind="chip" label={x()} active={browse.entry()===x()} onPress={()=>browse.selection.set(x())}/>}</Each>
            </If>
            <Each of={browse.categories()} key={x=>x.id}>{x=><ShelfTab kind="chip" label={x().label} active={browse.category()===x().id} onPress={()=>browse.category.set(x().id)}/>}</Each>
            <If when={browse.labels().length>0}>
              <ShelfTab kind="chip" label="全部分区" active={!browse.section()} onPress={()=>browse.section.set("")}/>
              <Each of={browse.labels()} key={x=>x.id}>{x=><ShelfTab kind="chip" label={x().label} active={browse.section()===x().id} onPress={()=>browse.section.set(x().id)}/>}</Each>
            </If>
          </Rail>
        </If>
        <View style={{...row(6),justifyContent:"space-between",marginBottom:4}}>
          <View style={{flex:1}}><Rail>
            <If when={browse.sorts().length>0}>
              <ShelfTab label="默认" active={!browse.sort()} onPress={()=>browse.sort.set("")}/>
              <Each of={browse.sorts()} key={o=>o.id}>{o=><ShelfTab label={o().label} active={browse.sort()===o().id} onPress={()=>browse.sort.set(o().id)}/>}</Each>
            </If>
            <If when={browse.filters().length>0}><Touch label={"筛选"+(filterCount()?" · "+filterCount():"")} icon="sliders" compact onPress={()=>filters.set(true)}/></If>
          </Rail></View>
          <Touch label={dense()?"切换双列":"切换三列"} icon="grid" iconOnly compact onPress={()=>void updateSettings({cardColumns:dense()?2:3})}/>
        </View>
        <View style={{...row(10),paddingHorizontal:12,paddingVertical:6,marginBottom:12,borderRadius:14,backgroundColor:palette().bgSurface}}>
          <View style={{width:32,height:32,borderRadius:9,backgroundColor:palette().bgSubtle,alignItems:"center",justifyContent:"center"}}>
            <Text style={sectionTitle()}>{current()?.shortGlyph}</Text>
          </View>
          <View style={{flex:1,minWidth:0,gap:2}}>
            <View style={row(4)}><Text style={{fontSize:13,fontWeight:"700",flexShrink:1,numberOfLines:1,color:palette().inkStrong}}>{current()?.name}</Text>
              <Text style={{fontSize:11,color:palette().inkMuted}}>v{current()?.version}</Text></View>
            <Text style={{...caption(),fontSize:11,numberOfLines:1}}>{[browse.entry(),...(current()?.tags||[]),browse.rows().length?"已载入 "+browse.rows().length+" 项":""].filter(Boolean).join(" · ")}</Text>
          </View>
          <Touch label="管理" compact onPress={()=>{inspectedPlugin.set(current()?.id||"");openTab("plugins");}}/>
        </View>
      </If>
      <If when={browse.rows().length>0}>
        <PosterGrid items={browse.rows().map(drama=>({drama}))} dense={dense()} columns={columns()} onOpen={enter}/>
      </If>
      <If when={browse.busy()}><Text style={caption()}>正在读取片库…</Text></If>
      <ErrorLine message={browse.error()||bootError()}/>
      <If when={browse.error()}><Touch label="重试读取" icon="refresh" onPress={browse.retry}/></If>
      <If when={!!browse.next()}><Touch label="加载更多内容" disabled={browse.busy()} onPress={browse.more}/></If>
      <If when={!browse.rows().length&&!browse.error()&&!browse.busy()}>
        <Empty icon="grid" title={!booted()&&!bootError()?"正在加载片源…":current()?"这里暂时没有内容":"片库等待第一个片源"}
          text={current()?"试试别的分类，或清除筛选。":"导入一个插件后，即可浏览它提供的片库。"}
          action={booted()&&!current()?"管理插件":undefined} onPress={()=>openTab("plugins")}/>
      </If>
    </Scroll>
    <MobileSheet open={picker()} title="浏览片源" close={()=>picker.set(false)} description="切换只影响当前分类，不改变搜索范围。">
      <View style={wrap(6)}>
        <Touch label="全部" compact active={!tag()} onPress={()=>tag.set("")}/>
        <Each of={tags()} key={v=>v}>{v=><Touch label={"# "+v()} compact active={tag()===v()} onPress={()=>tag.set(v())}/>}</Each>
      </View>
      <Each of={visible()} key={p=>p.id}>{p=><Touch label={p().name} icon={current()?.id===p().id?"check":"plugin"} active={current()?.id===p().id} onPress={()=>{selectedSource.set(p().id);picker.set(false);}}/>}</Each>
      <Touch label="管理插件" icon="plugin" onPress={()=>{picker.set(false);openTab("plugins");}}/>
    </MobileSheet>
    <MobileSheet open={filters()} title="分类筛选" close={()=>filters.set(false)} footer={
      <Touch label="完成" primary onPress={()=>filters.set(false)}/>
    }>
      <Filters filters={browse.filters()} values={browse.values} change={v=>browse.values.set(v)} clear/>
      <If when={browse.sorts().length>0}>
        <Text style={sectionTitle()}>排序</Text>
        <View style={wrap(6)}>
          <Touch label="默认" compact active={!browse.sort()} onPress={()=>browse.sort.set("")}/>
          <Each of={browse.sorts()} key={o=>o.id}>{o=><Touch label={o().label} compact active={browse.sort()===o().id} onPress={()=>browse.sort.set(o().id)}/>}</Each>
        </View>
      </If>
    </MobileSheet>
    <MobileSheet open={!!reading()} title={reading()?.title||"文章"} description={reading()?.pluginName} close={()=>reading.set(null)}>
      <ErrorLine message={readError()}/>
      <Text style={{fontSize:15,lineHeight:24,color:palette().inkPrimary}}>{reading()?.synopsis || "正在读取文章…"}</Text>
      <If when={reading()?.hasStreams}><Touch label="播放文章视频" icon="play" onPress={()=>{const d=reading();if(d){reading.set(null);void playDramaFrom(d.id);}}}/></If>
    </MobileSheet>
  </View>;
}
