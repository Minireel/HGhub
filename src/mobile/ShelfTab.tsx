import {Text,View} from "nsh";
import {Button} from "nsh/base";
import {palette} from "./palette";
import {motionMs} from "../ui/Motion";

// Touch area stays 44 dp; the visible pill is deliberately smaller.
export function ShelfTab(p:{label:string;active:boolean;onPress:()=>void;kind?:"section"|"chip"|"text"}){
  const pill=()=>p.kind==="chip", section=()=>p.kind==="section";
  return <Button accessibilityLabel={p.label} accessibilityState={{selected:p.active}} onPress={p.onPress}
    style={{minHeight:44,minWidth:44,justifyContent:"center",alignItems:"center",transitionProperty:"transform",transitionDuration:motionMs(120)}} activeStyle={{scale:0.97}}>
    <View style={{borderRadius:18,paddingHorizontal:pill()?11:2,paddingVertical:pill()?5:4,
      backgroundColor:pill()?(p.active?palette().btnPrimaryBg:palette().bgSubtle):"transparent"}}>
      <Text style={{fontSize:pill()?12:section()?14:13,fontWeight:p.active?"700":"500",
        numberOfLines:1,color:pill()&&p.active?palette().btnPrimaryInk:p.active?palette().inkStrong:palette().inkSecondary}}>{p.label}</Text>
      <If when={section()&&p.active}><View style={{position:"absolute",bottom:0,left:2,right:2,height:2,borderRadius:2,backgroundColor:palette().inkStrong}}/></If>
    </View>
  </Button>;
}
