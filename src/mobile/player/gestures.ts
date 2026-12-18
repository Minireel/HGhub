/**
 * Native port of src/components/Feed.tsx + useVerticalSwipe.ts. Only the
 * transparent video hit target feeds this state machine, never player controls
 * or a sheet. Exactly one action owns a touch sequence.
 */
export type Point={id:number; x:number;y:number};
export type Zoom={scale:number;x:number;y:number;active:boolean};
export type Swipe={offset:number;height:number;settling:boolean};
type Timer=ReturnType<typeof setTimeout>;
type Touch={p:Point;t:number;width:number;height:number;base:number;mode:"idle"|"hold"|"scrub"|"pan"|"move";zoom:Zoom};
type Pinch={ids:[number,number];dist:number;x:number;y:number;zoom:Zoom};
export const IDLE_ZOOM:Zoom = {scale:1,x:0,y:0,active:false};
const clamp = (v:number, min:number,max:number)=>Math.max(min,Math.min(max,v));
const dist=(a:Point,b:Point)=>Math.hypot(a.x-b.x,a.y-b.y);
export function canSwipeCommit(distance:number,elapsed:number,height:number) {
  return Math.abs(distance)>=Math.max(60,height*.16) ||
    (Math.abs(distance)>=32 && Math.abs(distance)/Math.max(1,elapsed)>.55);
}
export function gesturePosition(base:number,dx:number,width:number,duration:number) {
  return duration>0?clamp(base+dx/Math.max(1,width)*Math.min(duration,20),0,Math.max(0,duration-.2)):null;
}
function dragMode(zoom:Zoom, dx:number, dy:number) {
  const x=Math.abs(dx), y=Math.abs(dy);
  if (x>16 && x>y*1.2) return zoom.scale>1.05?"move":"scrub";
  if (y>16) return zoom.scale>1.05?"move":"pan";
  return "idle";
}
export type GestureHost={
  allowed:()=>boolean;
  metrics:()=>{width:number;height:number;time:number;duration:number};
  zoom:()=>Zoom;
  reduced:()=>boolean;
  adjacent:(delta:-1|1)=>boolean;
  onBegin?:()=>void;
  onFinish?:()=>void;
  onHold:(hold:boolean,armed:boolean)=>void;
  onSpeedLock:()=>void;
  onPreview:(target:number|null)=>void;
  onSeek:(target:number)=>void;
  onZoom:(zoom:Zoom)=>void;
  onSwipe:(swipe:Swipe)=>void;
  onAdvance:(direction:-1|1)=>void;
  onSingle:()=>void;
  onDouble:()=>void;
};
export class PlayerGestures {
  private single:Touch|undefined;
  private pinch:Pinch|undefined;
  private holdTimer:Timer|undefined;
  private tapTimer:Timer|undefined;
  private moveTimer:Timer|undefined;
  private tapAt=-Infinity;
  private armed=false;
  private settling=false;
  private suppress=false;
  constructor(private host:GestureHost,private now=Date.now) {}
  private clearTap() {clearTimeout(this.tapTimer);this.tapTimer=undefined;this.tapAt=-Infinity;}
  private clearHold() {clearTimeout(this.holdTimer);this.holdTimer=undefined;this.armed=false;this.host.onHold(false,false);}
  private clearSwipe() {clearTimeout(this.moveTimer);this.moveTimer=undefined;this.settling=false;
    this.host.onSwipe({offset:0,height:1,settling:false});}
  private clearPreview() {this.host.onPreview(null);}
  private finishZoom(reset=false) {
    const z=this.host.zoom();
    this.host.onZoom(reset || z.scale<1.08?{...IDLE_ZOOM}:{...z,active:false});
  }
  cancel(resetZoom=false) {
    this.single=undefined;this.pinch=undefined;this.suppress=false;
    this.clearTap();this.clearHold();this.clearPreview();this.clearSwipe();
    this.finishZoom(resetZoom);
    this.host.onFinish?.();
  }
  start(points:Point[], action:Point) {
    if (!this.host.allowed() || this.settling) return;
    if (points.length>=2) {
      if (this.pinch) return;
      this.single=undefined;this.suppress=true;
      this.clearTap();this.clearHold();this.clearPreview();this.clearSwipe();
      const [a,b]=points;
      this.pinch={ids:[a.id,b.id],dist:Math.max(12,dist(a,b)),x:(a.x+b.x)/2,y:(a.y+b.y)/2,zoom:this.host.zoom()};
      this.host.onBegin?.();
      return;
    }
    if (this.suppress || this.single || this.pinch) return;
    const m=this.host.metrics();
    this.host.onBegin?.();
    this.single={p:action,t:this.now(),width:Math.max(1,m.width),height:Math.max(1,m.height),base:m.time,mode:"idle",zoom:this.host.zoom()};
    this.holdTimer=setTimeout(()=>{
      if (!this.single || this.single.mode!=="idle" || this.pinch || !this.host.allowed()) return;
      this.clearTap();this.single.mode="hold";this.host.onHold(true,false);
    },380);
  }
  move(points:Point[], action:Point) {
    if (!this.host.allowed()) {this.cancel();return;}
    if (points.length>1 && !this.pinch) this.start(points,action);
    if (this.pinch) {
      const p=this.pinch;
      const a=points.find(x=>x.id===p.ids[0]), b=points.find(x=>x.id===p.ids[1]);
      if (!a || !b) return;
      const scale=clamp(p.zoom.scale*Math.max(12,dist(a,b))/p.dist,.85,3.5);
      this.panZoom(scale,p.zoom.x+(a.x+b.x)/2-p.x,p.zoom.y+(a.y+b.y)/2-p.y);
      return;
    }
    const g=this.single;
    if (!g || action.id!==g.p.id) return;
    const dx=action.x-g.p.x,dy=action.y-g.p.y;
    if (g.mode==="hold") {
      const armed=dy < -64;
      if (this.armed!==armed) {this.armed=armed;this.host.onHold(true,armed);}
      return;
    }
    if (g.mode==="idle") {
      g.mode=dragMode(g.zoom,dx,dy);
      if(g.mode==="idle")return;
      this.clearTap();clearTimeout(this.holdTimer);
    }
    if (g.mode==="move") {this.panZoom(g.zoom.scale,g.zoom.x+dx,g.zoom.y+dy);return;}
    if (g.mode==="scrub") {
      this.host.onPreview(gesturePosition(g.base,dx,g.width,this.host.metrics().duration));
    } else if (g.mode==="pan") {
      const dir=dy<0?1:-1;
      const offset=clamp(dy*(this.host.adjacent(dir)?1:.2),-g.height,g.height);
      if (!this.host.reduced()) this.host.onSwipe({offset,height:g.height,settling:false});
    }
  }
  private panZoom(scale:number,x:number,y:number) {
    const m=this.host.metrics();
    const maxX=Math.max(0,(scale-1)*m.width*.55),maxY=Math.max(0,(scale-1)*m.height*.55);
    this.host.onZoom({scale,x:clamp(x,-maxX,maxX),y:clamp(y,-maxY,maxY),active:true});
  }
  end(points:Point[], action:Point, cancelled=false) {
    if (cancelled || !this.host.allowed()) {this.cancel();return;}
    if (this.pinch || this.suppress) {
      if (this.pinch && points.length<2) {this.pinch=undefined;this.finishZoom();}
      if (points.length===0) {this.suppress=false;this.host.onFinish?.();}
      return;
    }
    const g=this.single;
    if (!g || action.id!==g.p.id) return;
    this.single=undefined;
    clearTimeout(this.holdTimer);
    this.host.onFinish?.();
    const dx=action.x-g.p.x,dy=action.y-g.p.y;
    // A quick flick can reach lift-off before a coalesced move reaches JS.
    const mode=g.mode==="idle"?dragMode(g.zoom,dx,dy):g.mode;
    if(mode!=="idle") this.clearTap();
    if (mode==="hold") {
      const locked=this.armed;this.clearHold();if(locked) this.host.onSpeedLock();
    } else if (mode==="scrub") {
      const target=gesturePosition(g.base,dx,g.width,this.host.metrics().duration);
      this.clearPreview();if (target!==null) this.host.onSeek(target);
    } else if (mode==="move") this.finishZoom();
    else if (mode==="pan") this.settle(dy,Math.max(1,this.now()-g.t),g.height);
    else if (this.now()-g.t<260 && dist(g.p,action)<16) {
      const now=this.now();
      if (now-this.tapAt<280) {this.clearTap();this.host.onDouble();return;}
      this.tapAt=now;
      clearTimeout(this.tapTimer);
      this.tapTimer=setTimeout(()=>{
        this.clearTap();if(this.host.allowed())this.host.onSingle();
      },280);
    }
  }
  private settle(d:number,ms:number,h:number) {
    const dir=d<0?1:-1;
    const commit=this.host.adjacent(dir) && canSwipeCommit(d,ms,h);
    if (this.host.reduced()) {this.clearSwipe();if(commit)this.host.onAdvance(dir);return;}
    this.settling=true;
    this.host.onSwipe({offset:commit?(d<0?-h:h):0,height:h,settling:true});
    this.moveTimer=setTimeout(()=>{
      if (commit && this.host.allowed() && this.host.adjacent(dir)) this.host.onAdvance(dir);
      this.clearSwipe();
    },220);
  }
}
