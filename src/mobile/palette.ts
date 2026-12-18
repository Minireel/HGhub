import { computed } from "nsh";
import { palette as desktopPalette } from "../theme/tokens";

// Same brand, with the Android preview's matte surfaces and cinema stage.
export const palette = computed(() => {
  const p=desktopPalette();
  return {...p,bgStage:"#090a0d",
    bgElevated:p.isDark?"#222633":"#e3e0d7", bgTrack:p.isDark?"#2a2f3e":"#d5d1c7",
    bgSubtleHover:p.isDark?"#232736":"#ddd9cf",accentMistSoft:p.isDark?"#1f2634":"#dfe5ed",
    borderSubtle:p.isDark?"rgba(255,255,255,0.055)":"rgba(24,27,36,0.06)",
    dangerSoft:p.isDark?"#2a1c21":"#efe1e2",tabbar:p.isDark?"#11131a":"#f7f5f0"};
});
