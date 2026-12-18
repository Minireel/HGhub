import { cleanup, effect, Image, signal } from "nsh";
import { hpp } from "../bridge";
import type { ImageRef } from "../protocol";

// A single HPP asset batch owns up to 200 images. A screen of posters must not
// consume one session per card: the core limits all media + images to 64.
interface Ticket { image:ImageRef; set:(url:string)=>void; gone:boolean; release?:()=>void }
const pending = new Map<string,Ticket[]>();
let scheduled=false;
function flush() {
  scheduled=false;
  for (const [id, rows] of pending) {
    const live = rows.filter(t=>!t.gone);
    for(let i=0;i<live.length;i+=160) {
      const batch = live.slice(i,i+160);
      void hpp<{sessionId:string;urls:string[]}>("assets.prepare",{id,assets:batch.map(t=>t.image)}).then(result=>{
        let owners=batch.length;
        const release=()=>{if(--owners===0) void hpp("media.release",{sessionId:result.sessionId}).catch(()=>{});};
        batch.forEach((t,i)=>{
          if(t.gone) release(); else { t.release=release; t.set(result.urls[i]); }
        });
      }).catch(()=>{}); // Artwork already provides a non-network fallback.
    }
  }
  pending.clear();
}
export function HppImage(props:{id:string; asset?:ImageRef; contain?:boolean}) {
  const src=signal("");
  effect(()=>{
    const id=props.id, image=props.asset;
    src.set(""); if(!id || !image) return;
    const ticket:Ticket={image,gone:false,set:url=>src.set(url)};
    if(!pending.has(id)) pending.set(id,[]);
    pending.get(id)!.push(ticket);
    if(!scheduled) {scheduled=true;setTimeout(flush,8);}
    cleanup(()=>{ticket.gone=true;ticket.release?.();});
  });
  return <If when={src()}>{url=><Image src={url()} style={{position:"absolute",left:0,right:0,top:0,bottom:0,objectFit:props.contain?"contain":"cover"}}/>}</If>;
}
