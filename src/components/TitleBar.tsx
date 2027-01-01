import { platform } from "process";
import { Text, View } from "nsh";
import { Button } from "nsh/base";
import { currentWindow } from "nsh/desktop";
import {
  activeTab,
  canGoBack, canGoForward, moveHistory,
  openSearch,
  openTab,
  showToast,
  type MainTab,
} from "../state/store";
import { effectiveTheme, palette, toggleQuickTheme } from "../theme/tokens";
import { HGhubLogo, Kbd, PillTab } from "../ui/Controls";
import { Icon } from "../ui/Icon";
import { motionMs, motionTime, settle } from "../ui/Motion";

const SEGMENT = 56;
const SEGMENT_GAP = 3;
const NAV_ITEMS: { id: MainTab; label: string }[] = [
  { id: "recommend", label: "推荐" },
  { id: "category", label: "分类" },
  { id: "plugins", label: "插件" },
  { id: "settings", label: "设置" },
];

function HistoryArrow(props:{step:-1|1}) {
  const enabled = props.step < 0 ? canGoBack : canGoForward;
  return <Button accessibilityLabel={props.step < 0 ? "上一页" : "下一页"}
    disabled={!enabled()} onPress={()=>moveHistory(props.step)}
    style={{width:29,height:33,borderRadius:9,alignItems:"center",justifyContent:"center",
      opacity:enabled()?1:0.35}}
    hoverStyle={{backgroundColor:enabled()?palette().bgSubtleHover:"transparent"}}>
    <Icon name={props.step<0?"chevron-left":"chevron-right"} size={16} color={palette().inkPrimary}/>
  </Button>;
}

export function TitleBar() {
  const win = currentWindow();
  const isMac = platform === "macos";
  const isMaximized = () => win.state()?.mode === "maximized";
  const navIndex=()=>NAV_ITEMS.findIndex(item=>item.id===activeTab());
  const leftInset = () => {
    if (!isMac) return 18;
    const areaLeft = win.titleBar().left;
    return areaLeft > 0 ? areaLeft + 12 : 18;
  };
  return (
    <View
      desktop={{ windowDrag: true }}
      style={{
        height: 58,
        paddingLeft: leftInset(),
        paddingRight: isMac ? 16 : 0,
        flexDirection: "row",
        alignItems: "center",
        backgroundColor: palette().bgTitleBar,
      }}
    >
      {/* Left: Brand Logo + Matte Segmented Pill Navigation */}
      <View style={{ flexDirection: "row", alignItems: "center", gap: 12 }}>
        <View style={{paddingHorizontal:6,paddingVertical:4}}>
          <HGhubLogo size={24} />
        </View>
        <View style={{flexDirection:"row",alignItems:"center",gap:3}}>
          <HistoryArrow step={-1}/>
          <HistoryArrow step={1}/>
        </View>

        <View
          style={{
            flexDirection: "row",
            alignItems: "center",
            gap: SEGMENT_GAP,
            padding: 4,
            borderRadius: 999,
            backgroundColor: palette().bgSubtle,
          }}
        >
          <View testID="navigation-highlight" style={{
            position:"absolute",pointerEvents:"none",left:4,top:4,width:SEGMENT,height:32,
            borderRadius:999,backgroundColor:palette().pillActiveBg,
            opacity:navIndex()<0?0:1,
            transform:[{translateX:Math.max(0,navIndex())*(SEGMENT+SEGMENT_GAP)}],
            transitionProperty:"opacity, transform",transitionDuration:motionMs(motionTime.selection),
            transitionTimingFunction:settle,
          }}/>
          <Each of={NAV_ITEMS} key={(item) => item.id}>
            {(item) => (
              <PillTab
                label={item().label}
                segmentWidth={SEGMENT}
                active={activeTab() === item().id}
                onPress={() => openTab(item().id)}
              />
            )}
          </Each>
        </View>
      </View>

      {/* Center: Draggable TitleBar Empty Region */}
      <View style={{ flex: 1, height: 58 }} desktop={{ windowDrag: true }} />

      {/* Right: Search + Theme Toggle + 我的 + Platform Caption Controls */}
      <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
        {/* Search keeps the title-bar pill but opens a dedicated page before any query. */}
        <Button
          accessibilityLabel="打开搜索页面"
          onPress={openSearch}
          style={{
            width: 214,
            height: 34,
            paddingLeft: 12,
            paddingRight: 8,
            borderRadius: 999,
            flexDirection: "row",
            alignItems: "center",
            gap: 8,
            backgroundColor: activeTab() === "search" ? palette().accentMistSoft : palette().bgSubtle,
          }}
          hoverStyle={{ backgroundColor: palette().bgSubtleHover }}
        >
          <Icon name="search" size={14} color={palette().inkSecondary} />
          <Text style={{ flex: 1, fontSize: 12, color: palette().inkSecondary }}>搜索影片…</Text>
          <Kbd label="/" />
        </Button>

        {/* Soft-Light / Dark Theme Toggle Pill */}
        <Button
          accessibilityLabel={effectiveTheme() === "dark" ? "切换柔光浅色模式" : "切换静谧暗色模式"}
          onPress={() => {
            const next = toggleQuickTheme();
            showToast(next === "light" ? "已切换至柔光浅色模式" : "已切换至静谧暗色模式");
          }}
          style={{
            height: 34,
            paddingHorizontal: 12,
            borderRadius: 999,
            flexDirection: "row",
            alignItems: "center",
            gap: 6,
            backgroundColor: palette().bgSubtle,
            transitionProperty: "background-color, transform",
            transitionDuration: motionMs(motionTime.press),
            transitionTimingFunction: settle,
          }}
          hoverStyle={{ backgroundColor: palette().bgSubtleHover }}
          activeStyle={{ scale: 0.95 }}
        >
          <Icon
            name={effectiveTheme() === "dark" ? "sun" : "moon"}
            size={14}
            color={palette().accentMist}
          />
          <Text style={{ fontSize: 12, fontWeight: "500", color: palette().inkSecondary }}>
            {effectiveTheme() === "dark" ? "浅色" : "暗色"}
          </Text>
        </Button>

        {/* 「我的」Local Library Pill (High-contrast inverted pill matching MiniReel screenshots!) */}
        <Button
          accessibilityLabel="我的片库"
          onPress={() => openTab("mine")}
          style={{
            height: 34,
            paddingLeft: 7,
            paddingRight: 13,
            borderRadius: 999,
            flexDirection: "row",
            alignItems: "center",
            gap: 7,
            backgroundColor:
              activeTab() === "mine" ? palette().btnPrimaryBg : palette().bgSurface,
            transitionProperty: "background-color, transform",
            transitionDuration: motionMs(motionTime.press),
            transitionTimingFunction: settle,
          }}
          hoverStyle={{
            backgroundColor:
              activeTab() === "mine" ? palette().btnPrimaryBgHover : palette().bgSubtleHover,
          }}
          activeStyle={{ scale: 0.95 }}
        >
          <View
            style={{
              width: 22,
              height: 22,
              borderRadius: 11,
              alignItems: "center",
              justifyContent: "center",
              backgroundColor:
                activeTab() === "mine"
                  ? palette().isDark
                    ? "#dfe2e8"
                    : "#343947"
                  : palette().bgElevated,
            }}
          >
            <Text
              style={{
                fontSize: 10,
                fontWeight: "700",
                color:
                  activeTab() === "mine"
                    ? palette().btnPrimaryInk
                    : palette().inkPrimary,
              }}
            >
              H
            </Text>
          </View>
          <Text
            style={{
              fontSize: 12,
              fontWeight: "600",
              color:
                activeTab() === "mine"
                  ? palette().btnPrimaryInk
                  : palette().inkPrimary,
            }}
          >
            我的
          </Text>
        </Button>

        <If when={!isMac}>
          {/* Subtle Spacer before Windows System Caption Controls */}
          <View style={{ width: 6 }} />

          {/* Custom Windows 11 Caption Buttons (Native Win32 hit-testing + Snap Layouts!) */}
          <View style={{ flexDirection: "row", alignItems: "stretch", height: 58 }}>
            <View
              desktop={{ windowControl: "minimize" }}
              accessibilityLabel="最小化"
              style={{
                width: 46,
                height: 58,
                alignItems: "center",
                justifyContent: "center",
                transitionProperty: "background-color",
                transitionDuration: motionMs(120),
              }}
              hoverStyle={{ backgroundColor: palette().bgSubtleHover }}
              activeStyle={{ backgroundColor: palette().bgChip }}
            >
              <Icon name="win-min" size={14} color={palette().inkSecondary} />
            </View>

            <View
              desktop={{ windowControl: "maximize" }}
              accessibilityLabel={isMaximized() ? "还原窗口" : "最大化窗口"}
              style={{
                width: 46,
                height: 58,
                alignItems: "center",
                justifyContent: "center",
                transitionProperty: "background-color",
                transitionDuration: motionMs(120),
              }}
              hoverStyle={{ backgroundColor: palette().bgSubtleHover }}
              activeStyle={{ backgroundColor: palette().bgChip }}
            >
              <Icon
                name={isMaximized() ? "win-restore" : "win-max"}
                size={14}
                color={palette().inkSecondary}
              />
            </View>

            <View
              desktop={{ windowControl: "close" }}
              accessibilityLabel="关闭窗口"
              style={{
                width: 48,
                height: 58,
                alignItems: "center",
                justifyContent: "center",
                transitionProperty: "background-color",
                transitionDuration: motionMs(120),
              }}
              hoverStyle={{ backgroundColor: "#c42b1c" }}
              activeStyle={{ backgroundColor: "#a82417" }}
            >
              <Icon name="win-close" size={14} color={palette().inkPrimary} />
            </View>
          </View>
        </If>
      </View>
    </View>
  );
}
