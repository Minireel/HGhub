import { Keyboard, safeAreaInsets, Scroll, Text, View, windowSize, type InputRef, type JSX, type ViewStyle } from "nsh";
import { Button, Input, Sheet } from "nsh/base";
import type { Drama } from "../data/model";
import { favorites, onInputFocus, onInputBlur } from "../state/store";
import { palette } from "./palette";
import { Icon, type IconName } from "../ui/Icon";
import { CinemaArtwork } from "../ui/CinemaArtwork";
import { motionMs } from "../ui/Motion";

export const mobileGutter=()=>14;
export const caption=()=>({fontSize:12,color:palette().inkSecondary,lineHeight:17});
export const sectionTitle=()=>({fontSize:15,fontWeight:"700" as const,color:palette().inkStrong});
export const row=(gap=8)=>({flexDirection:"row" as const,alignItems:"center" as const,gap});
export const wrap=(gap=8)=>({...row(gap),flexWrap:"wrap" as const});
export const panel=():ViewStyle=>({backgroundColor:palette().bgSurface,borderRadius:16,padding:14,gap:10});
export const mutedLine=()=>({height:1,backgroundColor:palette().borderSubtle});
export const endKeyboard=()=>{Keyboard.dismiss();onInputBlur();};

export function Touch(props:{label:string;name?:string;icon?:IconName;iconOnly?:boolean;compact?:boolean;active?:boolean;primary?:boolean;danger?:boolean;disabled?:boolean;style?:ViewStyle;onPress:()=>void}){
  const ink=()=>props.primary||props.active?palette().btnPrimaryInk:props.danger?palette().danger:palette().inkPrimary;
  return <Button accessibilityLabel={props.name||props.label} accessibilityState={{selected:props.active}} disabled={props.disabled}
    hitSlop={props.compact?{top:7,bottom:7}:undefined} onPress={props.onPress}
    style={{...row(6),minHeight:props.compact?30:44,minWidth:44,maxWidth:"100%",paddingHorizontal:props.iconOnly?0:props.compact?12:14,
      justifyContent:"center",borderRadius:22,
      backgroundColor:props.primary||props.active?palette().btnPrimaryBg:props.danger?palette().dangerSoft:props.compact?palette().bgChip:palette().bgSubtle,
      opacity:props.disabled?0.47:1,transitionProperty:"background-color, opacity, transform",transitionDuration:motionMs(120),...props.style}}
    activeStyle={{scale:0.96,opacity:0.85}}>
    <If when={props.icon}>{icon=><Icon name={icon()} size={props.iconOnly?18:14} color={ink()}/>}</If>
    <If when={!props.iconOnly}><Text style={{flexShrink:1,fontSize:props.compact?11.5:13,fontWeight:"600",color:ink(),numberOfLines:1}}>{props.label}</Text></If>
  </Button>;
}

/** Inset matte segmented control, shared by plugin views and theme preferences. */
export function Segments(props:{items:{id:string;label:string}[];selected:string;change:(id:string)=>void}){
  return <View style={{...row(3),backgroundColor:palette().bgSubtle,borderRadius:13,padding:4}}>
    <Each of={props.items} key={item=>item.id}>{item=><Button accessibilityLabel={item().label}
      hitSlop={{top:6,bottom:6}} accessibilityState={{selected:props.selected===item().id}} onPress={()=>props.change(item().id)}
      style={{flex:1,minHeight:32,minWidth:0,alignItems:"center",justifyContent:"center",borderRadius:10,
        backgroundColor:props.selected===item().id?palette().pillActiveBg:"transparent",
        transitionProperty:"background-color, transform",transitionDuration:motionMs(170)}} activeStyle={{scale:0.97}}>
      <Text style={{fontSize:12,numberOfLines:1,fontWeight:"600",color:props.selected===item().id?palette().pillActiveInk:palette().inkSecondary}}>{item().label}</Text>
    </Button>}</Each>
  </View>;
}

export function Rail(props:{children:JSX.Element; inset?:boolean}){
  return <Scroll horizontal style={{flexGrow:0,flexShrink:0}} contentStyle={{...row(7),paddingHorizontal:props.inset?mobileGutter():2,paddingBottom:3}}>
    {props.children}
  </Scroll>;
}

export function MobileField(props:{label:string; placeholder:string; value:string; onChange:(v:string)=>void; submit?:()=>void; masked?:boolean; multiline?:boolean; icon?:IconName; nativeRef?:(r:InputRef|null)=>void}){
  return <View style={{...row(8),minHeight:44,borderRadius:props.multiline?14:24,paddingLeft:14,paddingRight:6,
    backgroundColor:palette().bgSurface}}>
    <If when={props.icon}>{icon=><Icon name={icon()} size={15} color={palette().inkMuted}/>}</If>
    <Input ref={props.nativeRef} accessibilityLabel={props.label}
      style={{flex:1,minHeight:props.multiline?104:44,paddingHorizontal:2,fontSize:14,color:palette().inkStrong,backgroundColor:"transparent",placeholderColor:palette().inkMuted}}
      value={props.value} placeholder={props.placeholder} multiline={props.multiline} masked={props.masked}
      onFocus={onInputFocus} onBlur={onInputBlur} onChange={e=>props.onChange(e.value)}
      onSubmit={()=>props.submit?.()}/>
    <If when={!!props.value&&!props.masked&&!props.multiline}>
      <Button accessibilityLabel={"清空"+props.label} onPress={()=>props.onChange("")} style={{width:44,height:44,alignItems:"center",justifyContent:"center"}}>
        <Icon name="x" size={15} color={palette().inkSecondary}/>
      </Button>
    </If>
  </View>;
}

export function MobileSheet(props:{open:boolean;title:string;description?:string;close:()=>void;children:JSX.Element;footer?:JSX.Element;locked?:boolean}){
  const insets=safeAreaInsets();
  return <Sheet open={props.open} side="bottom" closeOnSwipe={!props.locked}
    closeOnEscape={!props.locked} closeOnBackdropPress={!props.locked}
    onOpenChange={e=>{ if(!e.open&&!props.locked){endKeyboard();props.close();} }}
    backdropStyle={{backgroundColor:"rgba(5,7,11,0.66)"}}
    popupStyle={{padding:mobileGutter(),paddingBottom:Math.max(18,insets().bottom+12),gap:11,
      maxHeight:Math.max(250,windowSize().height*0.88),backgroundColor:palette().bgSurface,borderTopLeftRadius:26,borderTopRightRadius:26}}>
      <View style={{height:3,width:32,borderRadius:2,alignSelf:"center",backgroundColor:palette().borderStrong}}/>
      <View style={{...row(8),justifyContent:"space-between"}}>
        <View style={{flex:1,gap:3}}>
          <Text style={{fontSize:19,fontWeight:"700",color:palette().inkStrong}}>{props.title}</Text>
          <If when={props.description}><Text style={caption()}>{props.description}</Text></If>
        </View>
        <Touch label="关闭" icon="x" iconOnly disabled={props.locked} onPress={()=>{endKeyboard();props.close();}}/>
      </View>
      <Scroll style={{flexGrow:0,flexShrink:1}} contentStyle={{gap:11,paddingBottom:4}}>{props.children}</Scroll>
      {props.footer}
  </Sheet>;
}

export function Empty(props:{icon?:IconName; title:string; text:string; action?:string; onPress?:()=>void; compact?:boolean}){
  return <View style={{...panel(),alignItems:"center",paddingVertical:props.compact?19:30,gap:9}}>
    <View style={{width:42,height:42,borderRadius:14,backgroundColor:palette().accentGoldSoft,alignItems:"center",justifyContent:"center"}}>
      <Icon name={props.icon||"layers"} size={19} color={palette().accentGold}/>
    </View>
    <Text style={sectionTitle()}>{props.title}</Text>
    <Text style={{...caption(),textAlign:"center",maxWidth:300}}>{props.text}</Text>
    <If when={props.action}><Touch label={props.action||""} onPress={()=>props.onPress?.()}/></If>
  </View>;
}

export function ErrorLine(props:{message:string}){
  return <If when={!!props.message}>
    <Text accessibilityLiveRegion="polite" style={{fontSize:12,lineHeight:18,color:palette().danger,backgroundColor:palette().dangerSoft,borderRadius:12,padding:10}}>{props.message}</Text>
  </If>;
}

export interface CardItem {drama:Drama; progress?:number; progressLabel?:string; note?:string}
export function PosterGrid(props:{items:CardItem[]; dense?:boolean; columns?:2|3; selection?:string[]; onSelect?:(id:string)=>void; onOpen:(drama:Drama)=>void}){
  const columns=()=>props.columns ?? (windowSize().width>=780?6:windowSize().width>=540?4:props.dense?3:2);
  const rows=()=>Array.from({length:Math.ceil(props.items.length/columns())},(_,i)=>props.items.slice(i*columns(),(i+1)*columns()));
  return <View style={{gap:14}}>
    <Each of={rows()} key="index">{items=><View style={{flexDirection:"row",gap:props.dense?8:10,alignItems:"flex-start"}}>
      <Each of={items()} key={v=>v.drama.id}>{entry=><Poster
        item={entry()} dense={!!props.dense}
        editing={props.selection!==undefined}
        selected={props.selection?.includes(entry().drama.id)}
        press={()=>props.selection!==undefined?props.onSelect?.(entry().drama.id):props.onOpen(entry().drama)}
      />}</Each>
      <Each of={Array.from({length:columns()-items().length})} key="index">{()=><View style={{flex:1}}/>}</Each>
    </View>}</Each>
  </View>;
}

function Poster(props:{item:CardItem;dense:boolean;editing:boolean;selected?:boolean;press:()=>void}){
  const d=()=>props.item.drama;
  const count=()=>d().item.episodeCount??d().item.totalEpisodes;
  const line=()=>props.item.progressLabel||d().item.badge||(count()?((d().item.status==="finished"?"全":d().item.status==="ongoing"?"更新至":"")+count()+"集"):"");
  const badge={fontSize:10,fontWeight:"600" as const,color:"#ffffff",numberOfLines:1};
  const chip={borderRadius:6,backgroundColor:"rgba(0,0,0,0.62)",paddingHorizontal:5,paddingVertical:2};
  return <Button accessibilityLabel={(props.editing?(props.selected?"取消选择 ":"选择 "):"打开 ")+d().title}
    accessibilityState={{selected:props.selected}} onPress={props.press}
    style={{flex:1,minWidth:0,gap:4,transitionProperty:"transform",transitionDuration:motionMs(115)}} activeStyle={{scale:0.98}}>
    <View style={{aspectRatio:3/4.05,borderRadius:props.dense?11:14,overflow:"hidden",backgroundColor:palette().bgElevated,justifyContent:"flex-end",padding:props.dense?5:8}}>
      <CinemaArtwork drama={d()} variant="poster"/>
      <If when={!props.dense&&d().item.score!=null}>
        <View style={{...chip,position:"absolute",top:8,left:8}}><Text style={badge}>{d().item.score?.toFixed(1)}</Text></View>
      </If>
      <If when={props.editing||(!props.dense&&favorites().includes(d().id))}>
        <View style={{position:"absolute",top:7,right:7,width:21,height:21,borderRadius:6,alignItems:"center",justifyContent:"center",
          borderWidth:props.editing?1:0,borderColor:palette().accentGold,backgroundColor:props.selected?palette().accentGold:"rgba(0,0,0,0.65)"}}>
          <If when={!props.editing||props.selected}><Icon name={props.editing?"check":"star-filled"} size={12} color={props.selected?"#17191d":"#dfc080"}/></If>
        </View>
      </If>
      <View style={{...row(4),justifyContent:"space-between"}}>
        <If when={!!line()}><View style={{...chip,flexShrink:1}}><Text style={badge}>{line()}</Text></View></If>
        <If when={!props.dense}><View style={{...chip,marginLeft:"auto"}}><Text style={badge}>{d().kind==="article"?"阅读":"播放"}</Text></View></If>
      </View>
      <If when={props.item.progress!==undefined}>
        <View style={{height:2,marginTop:4,borderRadius:1,overflow:"hidden",backgroundColor:"rgba(255,255,255,0.28)"}}>
          <View style={{width:Math.min(100,Math.max(0,Math.round((props.item.progress||0)*100)))+"%" as `${number}%`,height:2,backgroundColor:"#f5f3ed"}}/>
        </View>
      </If>
    </View>
    <Text style={{fontSize:props.dense?12:13,fontWeight:"600",color:palette().inkStrong,numberOfLines:1}}>{d().title}</Text>
    <Text style={{fontSize:11,color:palette().inkMuted,numberOfLines:1}}>{props.item.note||[...d().tags.slice(0,2),d().heat].filter(Boolean).join(" · ")||d().pluginName}</Text>
  </Button>;
}
