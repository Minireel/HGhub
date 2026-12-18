import {
  Image, cleanup, effect, host, keyboardFrame, mount, safeAreaInsets, signal, Text, View,
} from "nsh";
import { Button } from "nsh/base";
import { invoke, pluginError } from "../src/bridge";
import { MobileCategory } from "../src/mobile/Category";
import { MobileMine } from "../src/mobile/Mine";
import { MobilePlugins } from "../src/mobile/Plugins";
import { MobileSearch } from "../src/mobile/Search";
import { MobileSettings } from "../src/mobile/Settings";
import { endKeyboard, row } from "../src/mobile/ui";
import { MobilePlayer, handleMobilePlayerBack, mobileImmersive, mobilePlayerPip, mobileWatching } from "../src/mobile/player/Player";
import {
  activeDrama, activeDramaId, activeTab, bindHost, booted, bootError,
  canGoBack, homeError, homeLoading, initialize, isHomeFeedPlayback, isPlaying,
  leaveSearch, moveHistory, openSearch, openTab, toastMessage,
  settings, settingsAnchor, pageMotionDirection, pendingUpdateCount, type MainTab,
} from "../src/state/store";
import { palette } from "../src/mobile/palette";
import posterStage from "../src/mobile/player/assets/stage.svg";
import { HGhubMark, Icon, type IconName } from "../src/ui/Icon";
import { MotionSpinner, MotionSurface, motionMs } from "../src/ui/Motion";

const tabs:{id:MainTab;label:string;icon:IconName}[] = [
  {id:"recommend",label:"首页",icon:"play"}, {id:"category",label:"分类",icon:"grid"}, {id:"plugins",label:"插件",icon:"plugin"}, {id:"mine",label:"我的",icon:"user"},
];

function FeaturedEmpty() {
  const pending=()=>!bootError()&&(homeLoading()||!booted());
  return <View style={{flex:1,backgroundColor:"#090a0d"}}>
    <Image src={posterStage} style={{position:"absolute",left:0,right:0,top:0,bottom:0,width:"100%",height:"100%",objectFit:"cover"}}/>
    <View style={{...row(),justifyContent:"space-between",paddingHorizontal:14,paddingTop:6}}>
      <Text style={{fontSize:16,fontWeight:"700",color:"#f6f7fa"}}>推荐</Text>
      <Button accessibilityLabel="打开搜索" onPress={openSearch} style={{width:44,height:44,alignItems:"center",justifyContent:"center"}}>
        <Icon name="search" size={18} color="#f6f7fa"/>
      </Button>
    </View>
    <View style={{flex:1}}/>
    <MotionSurface kind="state" identity={pending()?"loading":"empty"} style={{paddingHorizontal:18,paddingBottom:19,gap:8}}>
      <View style={row(7)}><HGhubMark size={18}/><Text style={{fontSize:13,color:"#dfc080",fontWeight:"600"}}>HGhub</Text></View>
      <Text style={{fontSize:20,fontWeight:"700",color:"#f6f7fa"}}>
        {bootError()?"片源服务未启动":pending()?"正在整理片库":"还没有推荐内容"}
      </Text>
      <Text style={{fontSize:13,lineHeight:19,color:"#c5c5c8"}}>{bootError()||homeError()||(pending()?"正在读取已启用的片源…":"导入一个片源，或调整推荐范围。")}</Text>
      <If when={!pending()} else={<MotionSpinner color="#dfc080"/>}>
        <View style={row()}>
          <Each of={bootError()?["重试启动"]:["管理插件","推荐设置"]} key={v=>v}>{label=><Button accessibilityLabel={label()} onPress={()=>{
              if(label()==="重试启动"){void initialize();return;}
              if(label()==="管理插件"){openTab("plugins");return;}
              settingsAnchor.set("plugins");openTab("settings");
            }}
            style={{height:44,...row(6),paddingHorizontal:14,borderRadius:22,backgroundColor:"#1a1d27"}} activeStyle={{opacity:.8}}>
            <Icon name={label()==="重试启动"?"refresh":label()==="管理插件"?"plugin":"sliders"} size={14} color="#dfc080"/>
            <Text style={{fontSize:13,fontWeight:"600",color:"#eceef2"}}>{label()}</Text>
          </Button>}</Each>
        </View>
      </If>
    </MotionSurface>
  </View>;
}

function MobileShell() {
  bindHost();
  const insets = safeAreaInsets();
  const keyboard = () => keyboardFrame().height > 0;
  const full = signal(false);
  let tabBefore:MainTab = activeTab();
  let seen = activeDrama();
  let openedFromTab = false;
  const playerOnScreen = () => activeTab()==="recommend" && !!activeDramaId();
  const hideChrome = () => playerOnScreen() && (full() || mobileWatching() || mobileImmersive() || mobilePlayerPip());
  const home=()=>activeTab()==="recommend";
  const pushed=()=>activeTab()==="search"||activeTab()==="settings";
  const android = () => host.params?.platform==="android";
  const changeTab = (tab:MainTab) => {
    endKeyboard();
    if(tab==="recommend"){full.set(false);openedFromTab=activeTab()!=="recommend";}
    if(tab==="search") openSearch();
    else openTab(tab);
  };
  effect(()=>{
    const tab=activeTab(), drama=activeDrama();
    if (tab==="recommend" && drama.id && (tab!==tabBefore || seen!==drama)) {
      if(openedFromTab) {openedFromTab=false;full.set(false);}
      else if(tab!==tabBefore) full.set(!isHomeFeedPlayback());
    }
    tabBefore=tab;seen=drama;
  });
  effect(()=>{
    if(!android())return;
    const dark=home()||palette().isDark;
    void invoke("system_bars",{immersive:mobileImmersive(),darkStatus:hideChrome()||dark,darkNavigation:hideChrome()||dark}).catch(()=>{});
  });
  function playerBack(){
    if(full()){full.set(false);isPlaying.set(false);return;}
    if(canGoBack())moveHistory(-1);
  }
  function back() {
    if(keyboard()){endKeyboard();return;}
    if(playerOnScreen() && handleMobilePlayerBack())return;
    if(hideChrome()){playerBack();return;}
    if(activeTab()==="search"){leaveSearch();return;}
    if(canGoBack()){moveHistory(-1);return;}
    if(activeTab()!=="recommend"){openTab("recommend");return;}
    if(android()) void invoke("quit").catch(e=>console.warn(pluginError(e)));
  }
  cleanup(host.on("android.back",back));

  return <View style={{flex:1,backgroundColor:home()?"#090a0d":palette().bgVoid,
    paddingTop:hideChrome()?0:insets().top,
    paddingLeft:hideChrome()?0:insets().left,paddingRight:hideChrome()?0:insets().right,
    paddingBottom:hideChrome()||keyboard()?0:insets().bottom}}>
    <View style={{flex:1,overflow:"hidden"}}>
      <If when={!!activeDramaId()}>
        <View style={{flex:1,display:playerOnScreen()?"flex":"none"}}>
          <MobilePlayer active={playerOnScreen()} preview={!full()} insetsHandled={!hideChrome()} onBack={playerBack} onSearch={()=>changeTab("search")}/>
        </View>
      </If>
      <If when={activeTab()==="recommend"&&!activeDramaId()}><FeaturedEmpty/></If>
      <If when={activeTab()==="category"}><MotionSurface kind="page" style={{flex:1}}><MobileCategory/></MotionSurface></If>
      <If when={activeTab()==="search"}><MotionSurface kind="page" direction={pageMotionDirection()||1} style={{flex:1}}><MobileSearch/></MotionSurface></If>
      <If when={activeTab()==="plugins"}><MotionSurface kind="page" style={{flex:1}}><MobilePlugins/></MotionSurface></If>
      <If when={activeTab()==="mine"}><MotionSurface kind="page" style={{flex:1}}><MobileMine/></MotionSurface></If>
      <If when={activeTab()==="settings"}><MotionSurface kind="page" direction={pageMotionDirection()||1} style={{flex:1}}><MobileSettings/></MotionSurface></If>
      <If when={!!toastMessage() && !playerOnScreen()}>
        <View style={{pointerEvents:"none",position:"absolute",left:14,right:14,bottom:12,alignItems:"center"}}>
          <MotionSurface kind="toast" identity={toastMessage()||""}
              style={{backgroundColor:"#1e222f",borderRadius:20,paddingHorizontal:15,paddingVertical:8}}>
            <Text style={{fontSize:12,color:"#f6f7fa"}}>{toastMessage()}</Text>
          </MotionSurface>
        </View>
      </If>
    </View>
    <If when={!hideChrome()&&!keyboard()&&!pushed()}>
      <View testID="android-tabs" style={{...row(0),paddingHorizontal:8,paddingTop:6,paddingBottom:4,
        backgroundColor:home()?"#0d0e12":palette().tabbar}}>
        <Each of={tabs} key={tab=>tab.id}>
          {tab=><Button accessibilityLabel={tab().label} accessibilityState={{selected:activeTab()===tab().id}}
            onPress={()=>changeTab(tab().id)} style={{flex:1,height:44,...row(3),justifyContent:"center",
              transitionProperty:"transform, opacity",transitionDuration:motionMs(120)}} activeStyle={{scale:0.96,opacity:0.8}}>
            <If when={settings().mobileTabIcons}><View testID={"tab-icon-"+tab().id}>
              <Icon name={tab().icon} size={15} color={activeTab()===tab().id?(home()?"#f6f7fa":palette().inkStrong):(home()?"#81828a":palette().inkMuted)}/>
            </View></If>
            <Text style={{fontSize:14.5,fontWeight:activeTab()===tab().id?"600":"400",
              color:activeTab()===tab().id?(home()?"#f6f7fa":palette().inkStrong):(home()?"#81828a":palette().inkMuted)}}>{tab().label}</Text>
            <If when={tab().id==="plugins"&&pendingUpdateCount()>0}><View style={{width:5,height:5,borderRadius:3,backgroundColor:palette().accentMist}}/></If>
          </Button>}
        </Each>
      </View>
    </If>
  </View>;
}

mount(MobileShell);
