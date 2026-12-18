import { cleanup, computed, effect, Scroll, signal, Text, View, type InputRef } from "nsh";
import { Input } from "nsh/base";
import { federatedSearch } from "../state/browse";
import { RequestGroup } from "../state/requests";
import { FilterStrip } from "../ui/FilterStrip";
import {
  bootError, booted, leaveSearch, openTab, onInputFocus, onInputBlur,
  searchBackTab, searchFocusTrigger, searchScope, setSearchScope, type SearchScope,
  playDramaFrom,
  recentSearches,
  remember,
  searchInputText,
  searchQuery,
  submitSearch,
} from "../state/store";
import { palette } from "../theme/tokens";
import { Chip, CinemaButton } from "../ui/Controls";
import { Icon } from "../ui/Icon";
import { PosterCard } from "../ui/PosterCard";
import { MotionSpinner, MotionSurface } from "../ui/Motion";

function chunkRows<T>(items: T[], cols: number): T[][] {
  const rows: T[][] = [];
  for (let i = 0; i < items.length; i += cols) {
    rows.push(items.slice(i, i + cols));
  }
  return rows;
}

export function SearchPage() {
  const search=federatedSearch(searchScope);
  const enabledSources=search.enabled, results=search.rows;
  const canSearch=(value:string)=>!!value.trim() && search.targetsFor(value.trim()).length>0;
  const draftAllowed=()=>canSearch(searchInputText());
  const labelFor=()=>/^https?:\/\//i.test(searchQuery())?"链接匹配结果":`「${searchQuery()}」的搜索结果`;
  const backLabel=()=>({"recommend":"返回推荐","category":"返回分类","plugins":"返回插件","settings":"返回设置","mine":"返回我的"}[searchBackTab()]);
  let input:InputRef|null=null;
  effect(()=>{
    if(!searchFocusTrigger()) return;
    // The view is committed before focusing. A timer also handles mounting
    // under the non-client title bar after a click/shortcut.
    const timer=setTimeout(()=>input?.focus(),0);
    cleanup(()=>clearTimeout(timer));
  });
  cleanup(onInputBlur);
  function submit(query:string){
    if(!canSearch(query))return;
    input?.blur();
    if(query.trim()===searchQuery())search.retry();
    else submitSearch(query);
  }
  function clear(){
    searchQuery.set("");searchInputText.set("");input?.focus();
  }
  function mode(next:SearchScope["mode"]){
    const eligible=enabledSources();
    const {ids}=searchScope();
    let keep=ids.filter(id=>eligible.some(p=>p.id===id));
    if(!keep.length && eligible.length) keep=[eligible[0].id];
    setSearchScope({mode:next,ids:next==="single"?keep.slice(0,1):keep});
  }
  function select(id:string){
    const {mode,ids}=searchScope();
    const next=mode==="single"?[id]:ids.includes(id)?ids.filter(v=>v!==id):[...ids,id];
    setSearchScope({mode,ids:next});
  }
  const completions = signal<string[]>([]);
  const hot = computed(() => completions().length ? completions() :
    Array.from(new Set([...search.suggestions(), ...recentSearches()])).slice(0, 12));

  // Don't send partially typed input to every plugin. Like the original
  // desktop client, only the explicitly selected source may suggest titles.
  effect(() => {
    const source = searchScope().mode==="single"?search.chosen()[0]:undefined;
    const query = searchInputText().trim();
    completions.set([]);
    if (!query || query === searchQuery() || !source?.raw.methods.includes("search.suggest")) return;
    if (query.length > 80 || /[\\/@:=?#\r\n]/.test(query)) return;
    const group = new RequestGroup();
    const timer = setTimeout(() => {
      void group.call<string[]>(source.id, "search.suggest", { query }).then(items => {
        if (!group.cancelled) completions.set(Array.from(new Set(items)).slice(0, 8));
      }).catch(() => {}); // Keep the usual hot searches if suggestions are unavailable.
    }, 300);
    cleanup(() => { clearTimeout(timer); group.cancel(); });
  });
  return (
    <Scroll
      style={{ flex: 1, backgroundColor: palette().bgVoid }}
      contentStyle={{ paddingHorizontal: 24, paddingTop: 10, paddingBottom: 24, gap: 16 }}
    >
      {/* Header + Plugin Search Scope */}
      <View
        style={{
          padding: 18,
          borderRadius: 24,
          borderCurve: "continuous",
          backgroundColor: palette().bgSurface,
          boxShadow: palette().shadowCard,
          gap: 12,
        }}
      >
        <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
          <View style={{ flexDirection: "row", alignItems: "center", gap: 10 }}>
            <Icon name="search" size={18} color={palette().inkSecondary} />
            <Text style={{ fontSize: 18, fontWeight: "700", color: palette().inkStrong }}>
              {searchQuery() ? labelFor() : "搜索影视"}
            </Text>
            <Text style={{ fontSize: 12, color: palette().inkMuted }}>
              {searchQuery() ? "共 "+results().length+" 部匹配" : search.chosen().length+" 个参与搜索的片源"}
            </Text>
          </View>
          <CinemaButton label={backLabel()} icon="arrow-left" size="sm" onPress={leaveSearch}/>
        </View>

        <View style={{flexDirection:"row",alignItems:"center",gap:8}}>
          <View style={{flex:1,height:42,borderRadius:15,flexDirection:"row",alignItems:"center",gap:8,paddingHorizontal:12,backgroundColor:palette().bgSubtle}}>
            <Icon name="search" size={16} color={palette().inkSecondary}/>
            <Input ref={node=>input=node} value={searchInputText()} accessibilityLabel="搜索关键词" placeholder="搜索片名、作者、题材，或粘贴影片链接…"
              onFocus={onInputFocus} onBlur={onInputBlur} onChange={e=>searchInputText.set(e.value)}
              onSubmit={e=>submit(e.text)} style={{flex:1,height:36,fontSize:13,color:palette().inkStrong,placeholderColor:palette().inkMuted,backgroundColor:"transparent"}}/>
            <If when={searchInputText().length>0}><CinemaButton accessibilityLabel="清空搜索词" icon="x" variant="ghost" size="sm" onPress={clear}/></If>
          </View>
          <CinemaButton label="搜索片源" variant="primary" icon="search" disabled={!draftAllowed()} onPress={()=>submit(searchInputText())}/>
        </View>

        {/* Access to scope and plugin-provided filters is always available before submit. */}
        <View style={{ flexDirection: "row", alignItems: "center", gap: 8, flexWrap: "wrap" }}>
          <Text style={{ fontSize: 12, color: palette().inkMuted }}>搜索范围</Text>
          <Chip label="综合" active={searchScope().mode==="all"} onPress={()=>mode("all")}/>
          <Chip label="单个来源" active={searchScope().mode==="single"} onPress={()=>mode("single")}/>
          <Chip label="多个来源" active={searchScope().mode==="multiple"} onPress={()=>mode("multiple")}/>
        </View>
        <If when={enabledSources().length>0}>
          <View style={{ flexDirection:"row",gap:7,alignItems:"center",flexWrap:"wrap" }}>
            <Text style={{fontSize:12,color:palette().inkMuted}}>{searchScope().mode==="all"?"参与综合搜索":"选择片源"}</Text>
            <If when={searchScope().mode==="all"} else={
              <Each of={enabledSources()} key={p=>p.id}>{p=><Chip
                label={p().name+(!p().raw.methods.includes("search.search")?" · 仅链接":"")}
                active={searchScope().ids.includes(p().id)} onPress={()=>select(p().id)}
              />}</Each>
            }>
              <Each of={search.chosen()} key={p=>p.id}>{p=><Chip label={p().name+(!p().raw.methods.includes("search.search")?" · 仅链接":"")}/>}</Each>
              <If when={!search.chosen().length}><Text style={{fontSize:12,color:palette().inkSecondary}}>没有启用综合搜索的片源，可改选单个或多个来源。</Text></If>
            </If>
          </View>
        </If>
        <If when={!!searchInputText().trim() && search.chosen().length>0 && !draftAllowed()}>
          <Text style={{fontSize:12,color:palette().inkSecondary}}>{/^https?:\/\//i.test(searchInputText().trim())?"所选片源不支持识别影片链接。":"所选片源仅支持影片链接，不支持关键词搜索。"}</Text>
        </If>

        <If when={hot().length > 0 && search.chosen().length>0}>
        <View style={{ flexDirection: "row", alignItems: "center", gap: 8, flexWrap: "wrap" }}>
          <Text style={{ fontSize: 12, color: palette().inkMuted }}>{completions().length ? "搜索建议" : "相关搜索"}</Text>
          <Each of={hot()} key={(kw) => kw}>
            {(kw) => (
              <Chip
                label={kw()}
                active={searchQuery() === kw()}
                onPress={() => submit(kw())}
              />
            )}
          </Each>
          <If when={!completions().length && recentSearches().length > 0}>
            <Chip label="清空搜索记录" onPress={() => {
              recentSearches.set([]);
              void remember("recent", []);
            }}/>
          </If>
        </View>
        </If>
        <FilterStrip filters={search.filters()} values={search.values}/>
        <If when={search.errors().length>0}>
          <Text style={{fontSize:12,color:palette().danger}}>{search.errors().join("；")}</Text>
          <CinemaButton label="重新搜索" size="sm" onPress={search.retry}/>
        </If>
      </View>

      {/* Results Grid */}
      <If
        when={results().length > 0}
        else={
          <MotionSurface kind="state"
            style={{
              paddingVertical: 56,
              borderRadius: 24,
              backgroundColor: palette().bgSurface,
              borderWidth: 1,
              borderColor: palette().borderSubtle,
              alignItems: "center",
              gap: 10,
            }}
          >
            <If when={search.loading()} else={<Icon name="search" size={28} color={palette().inkMuted} />}><MotionSpinner color={palette().accentMist} size={28}/></If>
            <Text style={{ fontSize: 15, fontWeight: "600", color: palette().inkStrong }}>
              {search.loading()?"正在搜索…":searchQuery()?"未在所选片源中找到匹配内容":
                !booted()&&!bootError()?"正在加载片源…":!enabledSources().length?"暂无可搜索的片源":
                !search.chosen().length?"先选一个片源":"选好范围，再开始搜索"}
            </Text>
            <Text style={{ fontSize: 12, color: palette().inkSecondary }}>
              {searchQuery()?"可以切换搜索范围或试试其他关键词":
                !enabledSources().length?(bootError()||"请导入、启用支持搜索的 HPP 插件。"):
                "支持 Enter 提交，选中单个片源时可使用它提供的筛选条件。"}
            </Text>
            <If when={!enabledSources().length&&(booted()||!!bootError())}>
              <CinemaButton label="管理搜索片源" icon="plugin" size="sm" onPress={()=>openTab("plugins")}/>
            </If>
          </MotionSurface>
        }
      >
        <MotionSurface kind="state" style={{ gap: 14 }}>
          <Each of={chunkRows(results(), 5)} key="index">
            {(row) => (
              <View style={{ flexDirection: "row", gap: 14 }}>
                <Each of={row()} key={(d) => d.id}>
                  {(drama) => (
                    <PosterCard
                      drama={drama()}
                      showSource
                      onPlay={() =>
                        playDramaFrom(drama().id)
                      }
                    />
                  )}
                </Each>
                <If when={row().length < 5}>
                  <Each of={Array.from({ length: 5 - row().length })} key="index">
                    {() => <View style={{ flex: 1 }} />}
                  </Each>
                </If>
              </View>
            )}
          </Each>
        </MotionSurface>
      </If>
      <If when={search.hasNext()}><CinemaButton label={search.loading()?"搜索中…":"加载更多"} disabled={search.loading()} onPress={search.more}/></If>
    </Scroll>
  );
}
