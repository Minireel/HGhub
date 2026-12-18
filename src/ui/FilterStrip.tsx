import { Text, View, type Signal } from "nsh";
import type { Filter } from "../protocol";
import { toggleFilter, type ValueMap } from "../state/browse";
import { palette } from "../theme/tokens";
import { Chip } from "./Controls";

export function FilterStrip(props:{filters:Filter[]; values:Signal<ValueMap>}) {
  return <Each of={props.filters} key={f=>f.id}>{f=>
    <View style={{flexDirection:"row",flexWrap:"wrap",gap:7,alignItems:"center"}}>
      <Text style={{fontSize:12,color:palette().inkMuted}}>{f().label}</Text>
      <Chip label="全部" active={!props.values()[f().id]?.length} onPress={()=>props.values.update(v=>toggleFilter(v,f(),""))}/>
      <Each of={f().options} key={v=>v.id}>{v=>
        <Chip label={v().label} active={props.values()[f().id]?.includes(v().id)} onPress={()=>props.values.update(old=>toggleFilter(old,f(),v().id))}/>
      }</Each>
    </View>
  }</Each>;
}
