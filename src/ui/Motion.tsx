import {
  cleanup, createMotion, effect, LayoutAnimation, reduceMotion, signal, View,
  type JSX, type MotionSpec, type ViewStyle,
} from "nsh";

// Original native treatments inspired by Motion Prompt #049, #050, #055–057,
// #060–061, #070 and #072. No demo code, web runtime, or JS frame loop.
export const motionTime = {
  page: 175, drawer: 190, overlay: 155, exit: 125, selection: 170, press: 120,
} as const;

const ease = [0.22, 0.68, 0.31, 1] as const;
export const settle = "cubic-bezier(0.22, 0.68, 0.31, 1)" as const;
export const motionMs = (ms: number) => reduceMotion() ? 0 : ms;

export function animateDrawerLayout() {
  if (!reduceMotion()) LayoutAnimation.configureNext({
    duration:motionTime.drawer,
    update:{type:"bezier",bezier:[...ease]},
  });
}

type MotionKind = "page" | "drawerTab" | "modal" | "toast" | "state" | "control";
const specs: Record<MotionKind, MotionSpec> = {
  page: {keyframes:{opacity:[0.48,1],translateY:[5,0]},duration:motionTime.page,easing:[...ease]},
  drawerTab: {keyframes:{opacity:[0.61,1],translateY:[4,0]},duration:motionTime.overlay,easing:[...ease]},
  modal: {keyframes:{translateY:[7,0],scale:[0.985,1]},duration:motionTime.drawer,easing:[...ease]},
  toast: {keyframes:{opacity:[0.1,1],translateY:[-5,0]},duration:motionTime.overlay,easing:[...ease]},
  state: {keyframes:{opacity:[0.25,1]},duration:motionTime.overlay,easing:[...ease]},
  control: {keyframes:{opacity:[0.45,1],translateY:[3,0]},duration:motionTime.press,easing:[...ease]},
};

export function motionSpec(kind:MotionKind, direction?:-1|0|1):MotionSpec {
  const base=specs[kind];
  return kind==="page" && direction
    ? {...base,keyframes:{opacity:[0.48,1],translateX:[direction*10,0]}}
    : base;
}

/** Enter on mount (or a semantic key change), not when data inside updates. */
export function MotionSurface(props: {
  kind: MotionKind; style?: ViewStyle; children?: JSX.Element; testID?: string;
  direction?: -1|0|1; identity?: string|number;
}) {
  const plan = () => motionSpec(props.kind,props.direction);
  const motion = createMotion({enter:plan()});
  let previous = props.identity;
  effect(() => {
    const identity = props.identity;
    if (identity === previous) return;
    previous = identity;
    motion.reset();
    void motion.play(plan());
  });
  effect(() => {
    if (reduceMotion()) motion.reset();
  });
  cleanup(() => motion.stop());
  return <View testID={props.testID} style={{...props.style,...motion.style}}>{props.children}</View>;
}

/** Keep non-interactive visual content for an exit, never later than its native transition. */
export function useExitPresence(open:() => boolean, ms:number, instant:() => boolean = () => false) {
  const present=signal(open());
  effect(() => {
    if (open()) { present.set(true); return; }
    if (reduceMotion() || instant()) { present.set(false); return; }
    const timer=setTimeout(()=>present.set(false),ms+28);
    cleanup(()=>clearTimeout(timer));
  });
  return present;
}

export function MotionSpinner(props:{color:string; size?:number}) {
  const size=props.size??15;
  return <View accessibilityLabel="正在加载" style={{
    width:size,height:size,borderRadius:size/2,borderWidth:1.5,
    borderColor:"rgba(160,172,191,0.23)",borderTopColor:props.color,
    animationName:reduceMotion()?"none":"spin",animationDuration:890,
    animationTimingFunction:"linear",animationIterationCount:"infinite",animationFrameRate:30,
  }}/>;
}
