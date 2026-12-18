import { createMotion, mount, signal, Text, View } from "nsh";
import { Button } from "nsh/base";
import { motionSpec } from "../src/ui/Motion";

mount(()=>{
  const value=createMotion();
  const frame=signal("");
  const sample=()=>void Promise.all([value.opacity.getValue(),value.translateX.getValue()])
    .then(([a,x])=>frame.set(a.toFixed(3)+","+x.toFixed(3)));
  return <View style={{flex:1,gap:12}}>
    <Button onPress={()=>{value.reset();void value.play(motionSpec("page",1));}}><Text>前进</Text></Button>
    <Button onPress={()=>{value.reset();void value.play(motionSpec("page",-1));}}><Text>后退</Text></Button>
    <Button onPress={sample}><Text>取帧</Text></Button>
    <View style={value.style}><Text>页面</Text></View>
    <Text testID="frame">{frame()}</Text>
  </View>;
});
