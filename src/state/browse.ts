import { batch, cleanup, computed, effect, signal, untracked } from "nsh";
import { pluginError, type ArticleItem, type Category, type Channel, type Filter, type FilterOption, type MediaItem, type Page, type Section } from "../bridge";
import { card, excludedSearch, playDramaFrom, searchFilters, searchQuery, sources, type SearchScope } from "./store";
import type { Drama, PluginItem } from "../data/model";
import { RequestGroup } from "./requests";

export const unique = (list:Drama[])=>Array.from(new Map(list.map(d=>[d.id,d])).values());
export type ValueMap = Record<string,string[]>;
export function toggleFilter(before:ValueMap, filter:Filter, id:string):ValueMap {
  const values={...before}, old=before[filter.id] || [];
  if(!id || (old.includes(id)&&old.length===1)) delete values[filter.id];
  else if (!filter.multiple)values[filter.id]=[id];
  else values[filter.id]=old.includes(id)?old.filter(x=>x!==id):[...old,id];
  return values;
}
const flatten=(cats:Category[]):Category[]=>cats.flatMap(c=>[c,...flatten(c.children||[])]);
export function catalog(current:()=>PluginItem|undefined, viewing:()=>boolean) {
  const section=signal(""), category=signal(""), selection=signal("");
  const categories=signal<Category[]>([]), labels=signal<FilterOption[]>([]);
  const filters=signal<Filter[]>([]), sorts=signal<FilterOption[]>([]);
  const values=signal<ValueMap>({}), sort=signal("");
  const loading=signal(false), metaLoading=signal(false), error=signal(""), metaError=signal("");
  const rows=signal<Drama[]>([]), next=signal(""), retry=signal(0);
  const entry=computed(()=>current()?.entries.includes(selection())?selection():current()?.entries[0]||"");
  const source=computed(()=>viewing()?current():undefined);
  let more=()=>{};
  effect(()=>{
    const plugin=source(), mode=entry();
    retry();
    const group=new RequestGroup();cleanup(()=>group.cancel());
    batch(()=>{ category.set(""); section.set(""); labels.set([]);categories.set([]); metaError.set(""); metaLoading.set(false); });
    if(!plugin)return;
    const p=plugin;
    async function init() {
      metaLoading.set(true);
      try {
        if(mode==="分类目录") {
          const tree=await group.call<Category[]>(p.id,"catalog.getCategories");
          if(group.cancelled)return;
          const all=flatten(tree);categories.set(all);
          category.set(all.find(x=>!x.children?.length)?.id||all[0]?.id||"");
        } else if(mode==="直播频道" && p.raw.methods.includes("live.getGroups")) {
          const groups=await group.call<FilterOption[]>(p.id,"live.getGroups");
          if(!group.cancelled)labels.set(groups);
        }
      } catch(e){if(!group.cancelled)metaError.set(pluginError(e));}
      finally {if(!group.cancelled)metaLoading.set(false);}
    }
    void init();
  });
  effect(()=>{
    const p=source(), cat=category(), meta=categories().find(x=>x.id===cat);
    const group=new RequestGroup();cleanup(()=>group.cancel());
    batch(()=>{filters.set(meta?.filters||[]);sorts.set(meta?.sorts||[]);values.set({});sort.set("");});
    if(!p || !cat || !p.raw.methods.includes("catalog.getFilters"))return;
    void group.call<{filters?:Filter[];sorts?:FilterOption[]}>(p.id,"catalog.getFilters",{categoryId:cat})
      .then(r=>{if(!group.cancelled){filters.set(r.filters||meta?.filters||[]);sorts.set(r.sorts||meta?.sorts||[]);}})
      .catch(e=>{if(!group.cancelled)metaError.set(pluginError(e));});
  });
  effect(()=>{
    const p=source(), mode=entry(), cat=category(), sub=section(), query=values(), order=sort();
    retry();
    const group=new RequestGroup();cleanup(()=>group.cancel());
    batch(()=>{rows.set([]);next.set("");loading.set(false);error.set("");});
    if(!p || !mode || (mode==="分类目录"&&!cat))return;
    const plugin=p;
    async function load(cursor?:string) {
      if(group.cancelled || loading())return;
      loading.set(true);error.set("");
      const args={limit:30,...(cursor?{cursor}:{})};
      const read=<T>(method:string,extra:Record<string,unknown>={})=>group.call<Page<T>>(plugin.id,method,{...args,...extra});
      try {
        let items:Drama[]=[];let tail:string|null|undefined;
        if(mode==="直播频道") {
          const r=await read<Channel>("live.listChannels",sub?{groupId:sub}:{});
          tail=r.next;items=r.items.map(x=>card(plugin,{id:x.id,type:"live",title:x.name,cover:x.logo,description:x.now},"live"));
        } else if(mode==="专栏文章"){
          const r=await read<ArticleItem>("articles.list");
          tail=r.next;items=r.items.map(x=>card(plugin,{id:x.id,title:x.title,cover:x.cover,description:x.summary,author:x.author,tags:x.tags,stats:x.stats},"article"));
        } else if(mode==="推荐分区"&&!sub) {
          const r=await read<Section>("home.getSections");
          tail=r.next;items=r.items.flatMap(s=>s.items).map(x=>card(plugin,x));
          if(!group.cancelled)labels.update(old=>[...(cursor?old:[]),...r.items.filter(s=>s.more&&plugin.raw.methods.includes("home.listSection")).map(s=>({id:s.id,label:s.title||s.id}))]);
        } else {
          const r=mode==="分类目录"?await read<MediaItem>("catalog.list",{categoryId:cat,filters:query,sort:order||undefined})
              :mode==="推荐分区"?await read<MediaItem>("home.listSection",{sectionId:sub}):await read<MediaItem>("feed.list");
          tail=r.next;items=r.items.map(x=>card(plugin,x));
        }
        if(!group.cancelled)batch(()=>{rows.update(old=>unique([...(cursor?old:[]),...items]));next.set(tail&&tail!==cursor?tail:"");});
      }catch(e){if(!group.cancelled)error.set(pluginError(e));}
      finally {if(!group.cancelled)loading.set(false);}
    }
    more=()=>{if(next())void load(next());};
    untracked(()=>{void load();});
  });
  return {entry,selection,rows,categories,category,labels,section,filters,sorts,values,sort,
    busy:()=>loading()||metaLoading(),error:()=>error()||metaError(),next,more:()=>more(),retry:()=>retry.update(x=>x+1)};
}

export function federatedSearch(scope:()=>SearchScope) {
  const enabled=computed(()=>sources().filter(p=>p.raw.methods.includes("search.search")||p.raw.methods.includes("media.matchUrl")));
  const rows=signal<Drama[]>([]), suggestions=signal<string[]>([]), loading=signal(false), errors=signal<string[]>([]);
  const chosen=computed(()=>{
    const {mode,ids}=scope();
    return mode==="all"?enabled().filter(p=>!excludedSearch().includes(p.id)):
      enabled().filter(p=>(mode==="single"?ids.slice(0,1):ids).includes(p.id));
  });
  const filters=signal<Filter[]>([]), values=searchFilters, hasNext=signal(false), retry=signal(0);
  let more=()=>{};
  effect(()=>{
    const p=scope().mode==="single"?chosen()[0]:undefined;
    const group=new RequestGroup();cleanup(()=>group.cancel());
    filters.set([]);suggestions.set([]);
    if(p?.raw.methods.includes("search.getFilters"))void group.call<Filter[]>(p.id,"search.getFilters").then(v=>{if(!group.cancelled)filters.set(v);}).catch(()=>{});
    const target=p?.raw.methods.includes("search.trending")?p:chosen().find(x=>x.raw.methods.includes("search.trending"));
    if(target?.raw.methods.includes("search.trending"))void group.call<string[]>(target.id,"search.trending").then(v=>{if(!group.cancelled)suggestions.set(v.slice(0,10));}).catch(()=>{});
  });
  const targetsFor=(query:string)=>chosen().filter(p=>p.raw.methods.includes(/^https?:\/\//i.test(query)?"media.matchUrl":"search.search"));
  effect(()=>{
    const query=searchQuery().trim(), selected=scope().mode, opts=values(), direct=/^https?:\/\//i.test(query);
    const targets=targetsFor(query);
    retry();
    const group=new RequestGroup();cleanup(()=>group.cancel());
    const cursors=new Map<string,string>();
    rows.set([]);hasNext.set(false);errors.set([]);loading.set(false);
    if(!query)return;
    async function load(list:PluginItem[]) {
      if(group.cancelled||loading()) return;
      loading.set(true);errors.set([]);
      let position=0, matched=false;
      async function worker() {
        while(position<list.length&&!group.cancelled&&!matched) {
          const p=list[position++], cursor=cursors.get(p.id);
          try {
            if(direct) {
              const link=await group.call<{mediaId:string;episodeId?:string}|null>(p.id,"media.matchUrl",{url:query});
              if(link&&!matched&&!group.cancelled) {
                matched=true;
                const item=card(p,{id:link.mediaId,title:p.name});
                rows.set([item]);
                void playDramaFrom(item.id,{forceEpisodeId:link.episodeId}).then(()=>{
                  // The return button must not resolve and reopen the URL a second time.
                  if(!group.cancelled || searchQuery()===query)searchQuery.set("");
                });
              }
            } else {
              const result=await group.call<Page<MediaItem>>(p.id,"search.search",{query,cursor,limit:25,...(selected==="single"?{filters:opts}:{})});
              if(group.cancelled)return;
              if(result.next&&result.next!==cursor)cursors.set(p.id,result.next);else cursors.delete(p.id);
              rows.update(old=>unique([...old,...result.items.map(m=>card(p,m))]));
            }
          }catch(e){if(!group.cancelled)errors.update(list=>[...list,p.name+" · "+pluginError(e)]);}
        }
      }
      await Promise.all(Array.from({length:direct?1:3},worker));
      if(!group.cancelled){loading.set(false);hasNext.set(cursors.size>0);}
    }
    more=()=>void load(targets.filter(p=>cursors.has(p.id)));
    untracked(()=>{void load(targets);});
  });
  return {enabled,chosen,targetsFor,rows,loading,errors,hasNext,more:()=>more(),suggestions,filters,values,retry:()=>retry.update(n=>n+1)};
}
