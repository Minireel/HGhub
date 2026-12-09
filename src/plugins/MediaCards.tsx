import { IPlayF } from "../icons";
import { useEffect, useRef, useState } from "react";
import type { ImageRef, MediaItem } from "./protocol";
import { onPluginAuthFailure, onPluginAuthSuccess, pluginCommand, releaseMedia } from "./client";

const preparedImageCache = new Map<string, string>();
const retriedUrls = new Set<string>();
const cacheListeners = new Set<() => void>();
const PREPARED_IMAGE_CACHE_LIMIT = 2048;

function notifyCacheInvalidated() {
  for (const listener of cacheListeners) listener();
}

function clearPreparedImageCache() {
  preparedImageCache.clear();
  retriedUrls.clear();
  notifyCacheInvalidated();
}

if (typeof window !== "undefined") {
  window.addEventListener("hpp.changed", clearPreparedImageCache);
  onPluginAuthSuccess(clearPreparedImageCache);
  onPluginAuthFailure(clearPreparedImageCache);
  // Capture-phase IMG error handler auto-heals any /hpp/img/ URL invalidated by backend
  // registry eviction or plugin revision rotation across all callers of useAssetUrls.
  window.addEventListener("error", (event) => {
    const target = event.target as HTMLImageElement | null;
    if (!target || target.tagName !== "IMG") return;
    const failedUrl = target.currentSrc || target.src;
    if (!failedUrl || !failedUrl.includes("/hpp/img/")) return;
    let evicted = false;
    for (const [k, v] of preparedImageCache.entries()) {
      if (v === failedUrl) {
        const retryKey = `${k}\0${failedUrl}`;
        if (!retriedUrls.has(retryKey)) {
          retriedUrls.add(retryKey);
          if (retriedUrls.size > PREPARED_IMAGE_CACHE_LIMIT) retriedUrls.clear();
          preparedImageCache.delete(k);
          evicted = true;
        }
      }
    }
    if (evicted) notifyCacheInvalidated();
  }, true);
}

function assetCacheKey(pluginId: string, asset: ImageRef): string {
  return `${pluginId}\0${JSON.stringify(asset)}`;
}

/** Evict a failed `/hpp/img/` URL once and trigger re-preparation if backend registration was rotated/evicted. */
export function recoverBrokenAssetUrl(pluginId: string, asset: ImageRef | undefined, failedUrl: string | undefined) {
  if (!pluginId || !asset || !failedUrl || !failedUrl.includes("/hpp/img/")) return;
  const k = assetCacheKey(pluginId, asset);
  const retryKey = `${k}\0${failedUrl}`;
  if (retriedUrls.has(retryKey)) return;
  retriedUrls.add(retryKey);
  if (retriedUrls.size > PREPARED_IMAGE_CACHE_LIMIT) retriedUrls.clear();
  if (preparedImageCache.get(k) === failedUrl) {
    preparedImageCache.delete(k);
  }
  notifyCacheInvalidated();
}

export function useAssetUrls(pluginId: string, assets: ImageRef[]) {
  const encoded=JSON.stringify(assets);
  const [epoch, setEpoch] = useState(0);
  useEffect(() => {
    const bump = () => setEpoch(e => e + 1);
    cacheListeners.add(bump);
    return () => { cacheListeners.delete(bump); };
  }, []);
  const [urls,setUrls]=useState<string[]>(()=>{
    if(!pluginId||!assets.length)return [];
    const hit=assets.map(a=>preparedImageCache.get(assetCacheKey(pluginId,a)));
    return hit.every((u): u is string => typeof u === "string")?hit:[];
  });
  const prevKeyRef = useRef(`${pluginId}\0${encoded}`);
  useEffect(()=>{
    let disposed=false;const sessions:string[]=[];
    const nextKey = `${pluginId}\0${encoded}`;
    const keyChanged = prevKeyRef.current !== nextKey;
    prevKeyRef.current = nextKey;
    if(!pluginId||!assets.length){setUrls([]);return;}
    const hit=assets.map(a=>preparedImageCache.get(assetCacheKey(pluginId,a)));
    if(hit.every((u): u is string => typeof u === "string")){setUrls(hit);return;}
    // Keep existing cover URLs visible across cache-invalidation epochs until replacements arrive.
    if (keyChanged) setUrls(hit.map(u=>u||""));
    void (async()=>{
      const result:string[]=[];
      for(let start=0;start<assets.length;start+=200){
        const slice=assets.slice(start,start+200);
        const r=await pluginCommand<{sessionId:string;urls:string[]}>("assets.prepare",{id:pluginId,assets:slice});
        if(disposed){releaseMedia(r.sessionId);return;}
        sessions.push(r.sessionId);
        r.urls.forEach((u,i)=>{
          if(u.includes("/hpp/img/")){
            const k=assetCacheKey(pluginId,slice[i]);
            preparedImageCache.delete(k);
            preparedImageCache.set(k,u);
            if(preparedImageCache.size>PREPARED_IMAGE_CACHE_LIMIT){
              const oldest=preparedImageCache.keys().next().value;
              if(oldest)preparedImageCache.delete(oldest);
            }
          }
        });
        result.push(...r.urls);
      }
      if(!disposed)setUrls(result);
    })().catch(()=>{for(const id of sessions)releaseMedia(id);});
    return ()=>{disposed=true;for(const id of sessions)releaseMedia(id);};
  },[pluginId,encoded,epoch]);return urls;
}
export default function MediaCards({ pluginId, items, open, landscape=false }: {pluginId:string;items:MediaItem[];open:(item:MediaItem)=>void;landscape?:boolean}) {
  const assets=items.flatMap(i=>(landscape?i.backdrop||i.cover:i.cover)?[landscape?i.backdrop||i.cover!:i.cover!]:[]);
  const urls=useAssetUrls(pluginId,assets);let n=0;
  return <div className={`hpp-cards ${landscape?"hpp-landscape":""}`}>{items.map((item,index)=>{
    const asset=landscape?item.backdrop||item.cover:item.cover;
    const cover=asset?urls[n++]:undefined;
    return <button className="hpp-media-card" key={`${item.id}-${index}`} onClick={()=>open(item)}><div className="hpp-poster">{cover?<img src={cover} alt="" loading="lazy" onError={()=>recoverBrokenAssetUrl(pluginId,asset,cover)}/>:<span>{[...item.title].slice(0,2).join("")}</span>}{item.badge&&<small>{item.badge}</small>}</div><strong>{item.title}</strong><p>{[item.year,item.type,item.episodeCount?`${item.episodeCount} 集`:null].filter(Boolean).join(" · ")}</p></button>;
  })}</div>;
}

export function RowCard({ v, onOpen, cover, onCoverError }: { v: MediaItem; onOpen: () => void; cover?: string; onCoverError?: () => void }) {
  return (
    <button onClick={onOpen} className="legacy-row-card w-[104px] shrink-0 text-left snap-start pressable group">
      <div className="relative w-full rounded-(--r-sm) overflow-hidden bg-s1 elev-1" style={{ paddingTop: "133%" }}>
        {cover ? <img src={cover} alt="" loading="lazy" onError={onCoverError} className="absolute inset-0 w-full h-full object-cover"/> : <span className="absolute inset-0 grid place-items-center text-mut">{[...v.title].slice(0,2).join("")}</span>}
        <div className="absolute inset-x-0 bottom-0 h-1/2 bg-gradient-to-t from-black/75 to-transparent" />
        <span className="absolute top-1.5 left-1.5 px-1.5 py-0.5 rounded-md text-[8.5px] font-bold brand-grad">
          {v.badge || (v.status === "finished" ? "完结" : v.episodeCount ? `${v.episodeCount}集` : v.type || "")}
        </span>
        <span className="absolute bottom-1.5 right-1.5 flex items-center gap-0.5 text-[9px] font-semibold text-white/90 tsh"><IPlayF size={9} />{v.stats?.plays ?? ""}</span>
      </div>
      <div className="mt-1.5 text-[11.5px] font-medium text-on clamp-1 leading-tight">{v.title}</div>
      <div className="text-[10px] text-mut clamp-1 mt-0.5">{v.tags?.slice(0, 2).join(" · ")}</div>
    </button>
  );
}


export function MediaRow({pluginId,items,open}:{pluginId:string;items:MediaItem[];open:(item:MediaItem)=>void}) {const urls=useAssetUrls(pluginId,items.flatMap(i=>i.cover?[i.cover]:[]));let index=0;return <>{items.map(item=>{const cover=item.cover?urls[index++]:undefined;return <RowCard key={item.id} v={item} cover={cover} onCoverError={()=>recoverBrokenAssetUrl(pluginId,item.cover,cover)} onOpen={()=>open(item)}/>;})}</>;}
