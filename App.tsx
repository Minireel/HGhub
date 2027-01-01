import { platform } from "process";
import { setupDesktop, closeDesktop } from "./src/platform/window";
import { handlePlayerKey } from "./src/player/transport";
import { CinemaButton, HGhubLogo } from "./src/ui/Controls";
import { SourceSwitch } from "./src/components/SourceSwitch";
import { cleanup, effect, keymap, mount, Text, View, type KeyEvent } from "nsh";
import { Scrollbar } from "nsh/base";
import { Application, Window } from "nsh/desktop";
import { DetailModal } from "./src/components/DetailModal";
import { TitleBar } from "./src/components/TitleBar";
import { CategoryPage } from "./src/pages/CategoryPage";
import { MinePage } from "./src/pages/MinePage";
import { PluginsPage } from "./src/pages/PluginsPage";
import { RecommendPage } from "./src/pages/RecommendPage";
import { SearchPage } from "./src/pages/SearchPage";
import { SettingsPage } from "./src/pages/SettingsPage";
import {
  activeTab, pageMotionDirection, settings, inputFocused, playerFullscreen, miniPlayerMode, bindHost, booted, bootError, activeDramaId, homeError, homeLoading, opening, loadHome, sources, sourceSwitch,
  cleanMode,
  detailDramaId,
  drawerOpen, setDrawerOpen,
  isPlaying,
  muted,
  openTab,
  openSearch, leaveSearch, moveHistory, settingsAnchor,
  showToast,
  switchDramaByOffset,
  toastMessage,
} from "./src/state/store";
import { palette } from "./src/theme/tokens";
import { MotionSurface, MotionSpinner } from "./src/ui/Motion";

function HGhubShell() {
  bindHost();
  // Keep custom minimal scrollbars synced with active dark / warm-light theme
  effect(() => {
    const thumb = palette().scrollThumb;
    Scrollbar.setTheme({
      vertical: {
        style: { width: 8, padding: 2 },
        thumbStyle: { borderRadius: 4, backgroundColor: thumb },
      },
      horizontal: {
        style: { height: 8, padding: 2 },
        thumbStyle: { borderRadius: 4, backgroundColor: thumb },
      },
    });
  });

  effect(()=>{
    if (playerFullscreen() || miniPlayerMode() || detailDramaId() || sourceSwitch()) return;
    cleanup(keymap.bind("mod+k",openSearch,{when:"always"}));
    cleanup(keymap.bind("/",openSearch,{when:"notEditing"}));
    cleanup(keymap.bind("alt+left",()=>moveHistory(-1),{when:"notEditing"}));
    cleanup(keymap.bind("alt+right",()=>moveHistory(1),{when:"notEditing"}));
  });
  effect(()=>{
    if (activeTab()!=="search" || detailDramaId()) return;
    cleanup(keymap.bind("escape",leaveSearch,{when:"always"}));
  });

  const handleKeyDown = (e: KeyEvent) => {
    if (e.isComposing || e.repeat) return;
    const key = e.key.toLowerCase();

    if (inputFocused() || e.modifiers.control || e.modifiers.alt || e.modifiers.platform) return;
    if (sourceSwitch()) { if(e.key==="Escape")sourceSwitch.set(false);return; }
    if (activeTab()==="recommend" && activeDramaId() && !detailDramaId() && handlePlayerKey(e.key)) return;

    if (e.key === "Escape") {
      if (detailDramaId()) {
        detailDramaId.set(null);
      } else if (cleanMode()) {
        cleanMode.set(false);
      }
      return;
    }

    if (detailDramaId() || activeTab()==="plugins") return;
    // Quick tab switching 1-4
    if (key === "1") {
      openTab("recommend");
      return;
    }
    if (key === "2") {
      openTab("category");
      return;
    }
    if (key === "3") {
      openTab("plugins");
      return;
    }
    if (key === "4") {
      openTab("settings");
      return;
    }

    // Player shortcuts while on Recommend page
    if (activeTab() === "recommend") {
      if (e.key === " ") {
        isPlaying.update((v) => !v);
      } else if (e.key === "ArrowUp") {
        switchDramaByOffset(-1);
      } else if (e.key === "ArrowDown") {
        switchDramaByOffset(1);
      } else if (key === "c") {
        cleanMode.update((v) => !v);
      } else if (key === "b") {
        setDrawerOpen(!drawerOpen());
      } else if (key === "m") {
        muted.update((v) => !v);
        showToast(muted() ? "已静音" : "已恢复声音");
      }
    }
  };

  const pageStyle = {flex:1,overflow:"hidden"} as const;
  return (
    <View
      focusable
      onKeyDown={handleKeyDown}
      style={{
        flex: 1,
        backgroundColor: palette().bgVoid,
      }}
    >
      {/* Integrated Title Bar + Navigation */}
      <If when={!playerFullscreen() && !miniPlayerMode()}><TitleBar /></If>

      {/* Main Content Area */}
      <View style={{ flex: 1 }}>
        <If when={activeTab() === "recommend"}>
          <If when={!!activeDramaId()} else={<MotionSurface kind="page" direction={pageMotionDirection()} style={pageStyle}><Welcome /></MotionSurface>}><RecommendPage /></If>
        </If>
        <If when={activeTab() === "category"}>
          <MotionSurface kind="page" direction={pageMotionDirection()} style={pageStyle} testID="page-motion-category"><CategoryPage /></MotionSurface>
        </If>
        <If when={activeTab() === "plugins"}>
          <MotionSurface kind="page" direction={pageMotionDirection()} style={pageStyle} testID="page-motion-plugins"><PluginsPage /></MotionSurface>
        </If>
        <If when={activeTab() === "settings"}>
          <MotionSurface kind="page" direction={pageMotionDirection()} style={pageStyle} testID="page-motion-settings"><SettingsPage /></MotionSurface>
        </If>
        <If when={activeTab() === "mine"}>
          <MotionSurface kind="page" direction={pageMotionDirection()} style={pageStyle} testID="page-motion-mine"><MinePage /></MotionSurface>
        </If>
        <If when={activeTab() === "search"}>
          <MotionSurface kind="page" direction={pageMotionDirection()} style={pageStyle} testID="page-motion-search"><SearchPage /></MotionSurface>
        </If>

        {/* Global Floating Glass Toast for Non-Recommend Pages */}
        <If when={(activeTab() !== "recommend" || !activeDramaId()) && toastMessage()}>
          {(msg) => (
            <View
              style={{
                pointerEvents: "none",
                position: "absolute",
                top: 12,
                left: 0,
                right: 0,
                alignItems: "center",
              }}
            >
              <MotionSurface kind="toast" identity={toastMessage() || ""}
                style={{
                  paddingHorizontal: 18,
                  paddingVertical: 8,
                  borderRadius: 999,
                  backgroundColor: palette().bgGlassStrong,
                  boxShadow: palette().shadowCinema,
                }}
              >
                <Text style={{ fontSize: 13, fontWeight: "500", color: palette().inkStrong }}>
                  {msg()}
                </Text>
              </MotionSurface>
            </View>
          )}
        </If>
      </View>

      {/* Cinema Drama Detail Dialog */}
      <DetailModal />
      <SourceSwitch />
    </View>
  );
}

function Welcome() {
  const busy = () => (!booted() && !bootError()) || homeLoading() || opening();
  return <View style={{flex:1,alignItems:"center",justifyContent:"center",gap:16}}>
    <HGhubLogo size={54}/>
    <If when={busy()}><MotionSpinner color={palette().accentGold}/></If>
    <Text style={{fontSize:17,fontWeight:"600",color:palette().inkStrong}}>
      {busy()?"正在准备片库…":bootError()?"未能启动播放服务":sources().length?"暂时没有可播放的推荐":"从一个片源开始"}
    </Text>
    <Text style={{fontSize:13,maxWidth:650,color:palette().inkSecondary}}>
      {bootError() || homeError() || (busy() ? "正在加载本地设置与插件" : "HGhub 不内置影视内容。请导入可信的 HPP 插件，或启用已安装的片源。")}
    </Text>
    <View style={{flexDirection:"row",gap:10}}>
      <If when={booted()}><CinemaButton label="插件管理" icon="plugin" variant="primary" onPress={()=>openTab("plugins")}/></If>
      <If when={sources().length>0}>
        <CinemaButton label="浏览分类" icon="grid" onPress={()=>openTab("category")}/>
        <CinemaButton label="设置推荐片源" icon="settings" onPress={()=>{settingsAnchor.set("plugins");openTab("settings");}}/>
      </If>
      <If when={!!bootError()}><CinemaButton label="重新启动" icon="refresh" onPress={() => Application.restart()}/></If>
      <If when={!bootError() && !!homeError()}><CinemaButton label="重试" icon="refresh" onPress={() => void loadHome()}/></If>
    </View>
  </View>;
}
mount(() => {
  setupDesktop();
  return (
    <Window
      id="main"
      title="HGhub"
      closeOnPress={false}
      onClosePress={closeDesktop}
      titleBar={{
        style: "hidden",
        height: 58,
        controls: platform === "macos" ? "system" : "app",
      }}
      defaultSize={{ width: 1380, height: 860 }}
      minSize={{ width: 1060, height: 680 }}
      defaultPosition="center"
    >
      <HGhubShell />
    </Window>
  );
});
