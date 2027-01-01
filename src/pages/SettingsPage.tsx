import { platform } from "process";
import { host, Scroll, signal, Text, View } from "nsh";
import { Button, Input } from "nsh/base";
import { homeScopeLabel, useHomeSourcePicker } from "../components/HomeSources";
import {
  favorites, onInputFocus, onInputBlur, clearIndex, saveProxy, reportError, sources,
  history,
  playbackSpeed,
  plugins,
  quality,
  settings, settingsAnchor, type SettingsSection,
  showToast,
  updateSettings,
} from "../state/store";
import { applyThemePref, palette, themePref, type ThemePref } from "../theme/tokens";
import { Chip, CinemaButton, CinemaSwitch, HGhubLogo, Kbd } from "../ui/Controls";
import { hpp, invoke, pluginError } from "../bridge";
import { Icon, type IconName } from "../ui/Icon";
import { motionMs } from "../ui/Motion";

const SECTIONS: { id: SettingsSection; label: string; icon: IconName }[] = [
  { id: "appearance", label: "外观与窗口", icon: "sun" },
  { id: "playback", label: "播放体验", icon: "play" },
  { id: "plugins", label: "插件与内容", icon: "plugin" },
  { id: "network", label: "网络与安全", icon: "shield" },
  { id: "shortcuts", label: "桌面快捷键", icon: "keyboard" },
  { id: "about", label: "关于 HGhub", icon: "info" },
];

export function SettingsPage() {
  const activeSection = settingsAnchor;
  const {open:openHomeSources,Picker:HomeSourcePicker}=useHomeSourcePicker();
  const mode = signal(settings().proxyMode), address=signal(settings().proxyUrl);
  const testUrl=signal(sources().find(x=>x.raw.endpoint)?.raw.endpoint?.url || "");
  const result=signal(""), probing=signal(false);
  const routes=signal<Record<string,string>>({});
  async function refreshRoutes() {routes.set(await hpp<Record<string,string>>("resolver.preferences.get"));}
  async function forget(host?:string) {
    try{
      if(host)await hpp("resolver.preferences.set",{host,pluginId:null});else await hpp("resolver.preferences.clear");
      await refreshRoutes();showToast("已清除解析器偏好");
    }catch(e){reportError(e);}
  }
  async function probe(){
    if(probing())return;
    try {
      probing.set(true);
      const r=await hpp<{ok:boolean;ms:number;error?:string}>("proxy.test",{mode:mode()==="direct"?"off":mode(),url:mode()==="custom"?address():"",target:testUrl()});
      result.set((r.ok?"连接正常":r.error||"连接失败")+" · "+r.ms+" ms");
    }catch(e){result.set(pluginError(e));}finally{probing.set(false);}
  }
  void refreshRoutes().catch(reportError);

  const isMac = () => (host.params?.platform ?? platform) === "macos";
  return (
    <View
      style={{
        flex: 1,
        flexDirection: "row",
        gap: 18,
        paddingHorizontal: 22,
        paddingTop: 8,
        paddingBottom: 18,
        backgroundColor: palette().bgVoid,
      }}
    >
      {/* Left Desktop Settings Anchor Sidebar */}
      <View
        style={{
          width: 224,
          borderRadius: 22,
          borderCurve: "continuous",
          backgroundColor: palette().bgSurface,
          boxShadow: palette().shadowCard,
          padding: 12,
          gap: 6,
        }}
      >
        <View style={{ paddingHorizontal: 10, paddingVertical: 8, gap: 2 }}>
          <Text style={{ fontSize: 18, fontWeight: "700", color: palette().inkStrong }}>设置</Text>
          <Text style={{ fontSize: 11, color: palette().inkMuted }}>
            {isMac() ? "HGhub macOS 桌面端" : "HGhub Windows 桌面端"}
          </Text>
        </View>

        <Each of={SECTIONS} key={(s) => s.id}>
          {(sec) => {
            const active = () => activeSection() === sec().id;
            return (
              <Button
                onPress={() => activeSection.set(sec().id)}
                style={{
                  flexDirection: "row",
                  alignItems: "center",
                  gap: 10,
                  height: 38,
                  paddingHorizontal: 12,
                  borderRadius: 13,
                  borderCurve: "continuous",
                  backgroundColor: active() ? palette().pillActiveBg : "transparent",
                  transitionProperty: "background-color",
                  transitionDuration: motionMs(140),
                }}
                hoverStyle={{
                  backgroundColor: active() ? palette().pillActiveBg : palette().bgSubtle,
                }}
              >
                <Icon
                  name={sec().icon}
                  size={15}
                  color={active() ? palette().pillActiveInk : palette().inkSecondary}
                />
                <Text
                  style={{
                    fontSize: 13,
                    fontWeight: active() ? "600" : "500",
                    color: active() ? palette().pillActiveInk : palette().inkSecondary,
                  }}
                >
                  {sec().label}
                </Text>
              </Button>
            );
          }}
        </Each>

        <View style={{ flex: 1 }} />

        {/* Subtle Local Data Summary */}
        <View
          style={{
            padding: 12,
            borderRadius: 14,
            backgroundColor: palette().bgSubtle,
            gap: 4,
          }}
        >
          <Text style={{ fontSize: 11, fontWeight: "600", color: palette().inkPrimary }}>
            本地数据概览
          </Text>
          <Text style={{ fontSize: 11, color: palette().inkMuted }}>
            {favorites().length} 部收藏 · {history().length} 条记录 · {plugins().length} 个插件
          </Text>
        </View>
      </View>

      {/* Right Settings Content Pane */}
      <Scroll style={{ flex: 1 }} contentStyle={{ maxWidth: 820, gap: 16, paddingBottom: 24 }}>
        {/* 1. APPEARANCE & WINDOW */}
        <If when={activeSection() === "appearance"}>
          <SettingsGroup title="视觉主题" subtitle="静谧影院暗色与无眩光暖纸浅色">
            <SettingsRow
              icon="sun"
              title="外观主题"
              description="即时切换界面主题，播放舞台始终维持深邃影院黑框"
            >
              <View style={{ flexDirection: "row", gap: 6 }}>
                {(
                  [
                    { id: "dark", label: "深色" },
                    { id: "light", label: "柔光浅色" },
                    { id: "system", label: "跟随系统" },
                  ] as { id: ThemePref; label: string }[]
                ).map((item) => (
                  <Chip
                    label={item.label}
                    active={themePref() === item.id}
                    onPress={() => {
                      applyThemePref(item.id);
                      showToast(`外观已设为「${item.label}」`);
                    }}
                  />
                ))}
              </View>
            </SettingsRow>

            <SettingsRow
              icon="grid"
              title="分类海报列数"
              description="自定义大屏窗口下每行展示的海报卡片密度"
            >
              <View style={{ flexDirection: "row", gap: 6 }}>
                {[
                  { val: 0, label: "自动" },
                  { val: 4, label: "4 列" },
                  { val: 5, label: "5 列" },
                  { val: 6, label: "6 列" },
                ].map((opt) => (
                  <Chip
                    label={opt.label}
                    active={settings().cardColumns === opt.val}
                    onPress={() => updateSettings({ cardColumns: opt.val })}
                  />
                ))}
              </View>
            </SettingsRow>
          </SettingsGroup>

          <SettingsGroup
            title={isMac() ? "macOS 桌面窗口行为" : "Windows 桌面窗口行为"}
            subtitle="专为桌面使用习惯定制"
          >
            <SettingsRow
              icon="layers"
              title="启动后默认打开"
              description="选择每次启动 HGhub 时直接进入的页面"
            >
              <View style={{ flexDirection: "row", gap: 6 }}>
                {(
                  [
                    { id: "recommend", label: "推荐" },
                    { id: "category", label: "分类" },
                    { id: "plugins", label: "插件" },
                    { id: "mine", label: "我的" },
                  ] as const
                ).map((opt) => (
                  <Chip
                    label={opt.label}
                    active={settings().startPage === opt.id}
                    onPress={() => updateSettings({ startPage: opt.id })}
                  />
                ))}
              </View>
            </SettingsRow>

            <SettingsRow
              icon="win-close"
              title="点击关闭按钮时"
              description={
                isMac()
                  ? "选择隐藏至菜单栏保活，或直接退出应用"
                  : "选择最小化至系统托盘保活，或直接退出客户端进程"
              }
            >
              <View style={{ flexDirection: "row", gap: 6 }}>
                <Chip
                  label={isMac() ? "隐藏到菜单栏" : "最小化到托盘"}
                  active={settings().closeBehavior === "tray"}
                  onPress={() => updateSettings({ closeBehavior: "tray" })}
                />
                <Chip
                  label="直接退出"
                  active={settings().closeBehavior === "exit"}
                  onPress={() => updateSettings({ closeBehavior: "exit" })}
                />
              </View>
            </SettingsRow>

            <SettingsRow
              icon="expand"
              title="记住上次窗口位置与尺寸"
              description="下次启动自动恢复到退出前的屏幕与窗口布局"
            >
              <CinemaSwitch
                checked={settings().restoreBounds}
                onChange={(v) => updateSettings({ restoreBounds: v })}
              />
            </SettingsRow>
          </SettingsGroup>
        </If>

        {/* 2. PLAYBACK */}
        <If when={activeSection() === "playback"}>
          <SettingsGroup title="播放与解码" subtitle="原生桌面级视频流畅度与连播偏好">
            <SettingsRow
              icon="play"
              title="首页自动播放"
              description="进入推荐页后立即播放当前片源"
            >
              <CinemaSwitch
                checked={settings().homeAutoPlay}
                onChange={(v) => updateSettings({ homeAutoPlay: v })}
              />
            </SettingsRow>

            <SettingsRow
              icon="sparkles"
              title="首选画质档位"
              description="解析器返回多条流时优先匹配的清晰度"
            >
              <View style={{ flexDirection: "row", gap: 6 }}>
                {(["4K HDR", "1080P", "720P"] as const).map((q) => (
                  <Chip
                    label={q}
                    active={settings().defaultQuality === q}
                    onPress={() => {
                      updateSettings({ defaultQuality: q });
                      quality.set(q);
                      showToast(`默认清晰度已设为 ${q}`);
                    }}
                  />
                ))}
              </View>
            </SettingsRow>

            <SettingsRow
              icon="clock"
              title="默认播放倍速"
              description="新建播放会话时的默认速度"
            >
              <View style={{ flexDirection: "row", gap: 6 }}>
                {(["0.75x", "1.0x", "1.25x", "1.5x", "2.0x"] as const).map((spd) => (
                  <Chip
                    label={spd}
                    active={settings().defaultSpeed === spd}
                    onPress={() => {
                      updateSettings({ defaultSpeed: spd });
                      playbackSpeed.set(spd);
                    }}
                  />
                ))}
              </View>
            </SettingsRow>

            <SettingsRow
              icon="next"
              title="自动连播下一集"
              description="当前集播完后无缝进入下一集或下一部推荐剧"
            >
              <CinemaSwitch
                checked={settings().autoNext}
                onChange={(v) => updateSettings({ autoNext: v })}
              />
            </SettingsRow>

            <SettingsRow
              icon="volume-mute"
              title="启动时默认静音"
              description="防止在办公或深夜场景打开应用突然出声"
            >
              <CinemaSwitch
                checked={settings().muteOnStartup}
                onChange={(v) => updateSettings({ muteOnStartup: v })}
              />
            </SettingsRow>

            <SettingsRow
              icon="refresh"
              title="播放失败自动切换备用流"
              description="当前线路超时或失效时按解析器优先级自动回退"
            >
              <CinemaSwitch
                checked={settings().playbackFallback}
                onChange={(v) => updateSettings({ playbackFallback: v })}
              />
            </SettingsRow>

            <SettingsRow icon="sliders" title="视频解码" description="由系统原生播放器根据设备和媒体格式选择可用解码器">
              <Chip label="自动" active/>
            </SettingsRow>
          </SettingsGroup>
        </If>

        {/* 3. PLUGINS & CONTENT */}
        <If when={activeSection() === "plugins"}>
          <SettingsGroup title="推荐片源" subtitle="决定推荐页从哪些已启用的插件选片">
            <SettingsRow title="首页播放片源" icon="grid" description={homeScopeLabel()}>
              <CinemaButton label="选择片源" icon="chevron-right" size="sm" onPress={openHomeSources}/>
            </SettingsRow>
          </SettingsGroup>
          <SettingsGroup title="解析器偏好" subtitle="记住播放时为指定站点选择的解析器">
            <Each of={Object.entries(routes())} key={x=>x[0]}>{row=>
              <SettingsRow title={row()[0]} icon="globe" description={row()[1]}><CinemaButton label="忘记" size="sm" onPress={()=>void forget(row()[0])}/></SettingsRow>
            }</Each>
            <CinemaButton label={Object.keys(routes()).length?"清空解析器偏好":"暂无已记住的站点"} disabled={!Object.keys(routes()).length} size="sm" onPress={()=>void forget()}/>
          </SettingsGroup>
          <SettingsGroup title="插件同步与内容范围" subtitle="订阅源自动更新策略">
            <SettingsRow
              icon="refresh"
              title="启动时自动检查插件更新"
              description="同一订阅地址自动检查至少间隔 24 小时"
            >
              <CinemaSwitch
                checked={settings().checkUpdatesOnStartup}
                onChange={(v) => updateSettings({ checkUpdatesOnStartup: v })}
              />
            </SettingsRow>

            <SettingsRow
              icon="download"
              title="静默自动安装插件更新"
              description="启动检查发现可用版本时自动安装，请仅订阅信任的来源"
            >
              <CinemaSwitch
                checked={settings().autoInstallUpdates}
                onChange={(v) => updateSettings({ autoInstallUpdates: v })}
              />
            </SettingsRow>

            <SettingsRow
              icon="shield"
              title="内容分级范围"
              description="控制是否展示标记为完整/进阶分级的第三方插件内容"
            >
              <View style={{ flexDirection: "row", gap: 6 }}>
                <Chip
                  label="标准"
                  active={settings().contentScope === "standard"}
                  onPress={() => updateSettings({ contentScope: "standard" })}
                />
                <Chip
                  label="完整"
                  active={settings().contentScope === "complete"}
                  onPress={() => updateSettings({ contentScope: "complete" })}
                />
              </View>
            </SettingsRow>
          </SettingsGroup>
        </If>

        {/* 4. NETWORK & SECURITY */}
        <If when={activeSection() === "network"}>
          <SettingsGroup title="网络代理与沙箱安全" subtitle="控制插件网络请求路径与安全边界">
            <SettingsRow
              icon="globe"
              title="网络代理模式"
              description="用于插件接口拉取、订阅同步与媒体流请求"
            >
              <View style={{ flexDirection: "row", gap: 6 }}>
                {(
                  [
                    { id: "system", label: "跟随系统" },
                    { id: "direct", label: "直连" },
                    { id: "custom", label: "自定义代理" },
                  ] as const
                ).map((m) => (
                  <Chip
                    label={m.label}
                    active={mode() === m.id}
                    onPress={() => {mode.set(m.id);result.set("");}}
                  />
                ))}
              </View>
            </SettingsRow>

            <If when={mode() === "custom"}>
              <SettingsRow
                icon="sliders"
                title="代理服务器地址"
                description="支持 http:// 与 socks5:// 协议"
              >
                <Input
                  masked onFocus={onInputFocus} onBlur={onInputBlur}
                  value={address()}
                  onChange={(e) => {address.set(e.value);result.set("");}}
                  style={{
                    width: 220,
                    height: 34,
                    paddingHorizontal: 11,
                    borderRadius: 10,
                    fontSize: 12,
                    backgroundColor: palette().bgSubtle,
                    borderWidth: 1,
                    borderColor: palette().borderSubtle,
                    color: palette().inkPrimary,
                  }}
                />
              </SettingsRow>
            </If>

            <SettingsRow title="测试地址" icon="globe" description={result()||"只检测本次填写的地址，不会改变已保存设置"}>
              <Input value={testUrl()} onChange={e=>testUrl.set(e.value)} onFocus={onInputFocus} onBlur={onInputBlur} placeholder="https://…"
                style={{width:180,height:34,paddingHorizontal:10,borderRadius:10,fontSize:12,color:palette().inkStrong,backgroundColor:palette().bgSubtle}}/>
              <CinemaButton label={probing()?"检测中":"检测"} size="sm" disabled={probing()||!testUrl().trim()} onPress={()=>void probe()}/>
              <CinemaButton label="保存代理" variant="primary" size="sm" onPress={()=>void saveProxy(mode(),address()).catch(reportError)}/>
            </SettingsRow>
            <SettingsRow
              icon="shield"
              title="严格安全模式"
              description="默认阻止第三方插件探测局域网设备；使用 NAS / Emby 源时可按需放行"
            >
              <CinemaSwitch
                checked={settings().strictSecurity}
                onChange={(v) => updateSettings({ strictSecurity: v })}
              />
            </SettingsRow>
          </SettingsGroup>
        </If>

        {/* 5. DESKTOP SHORTCUTS */}
        <If when={activeSection() === "shortcuts"}>
          <SettingsGroup title="键盘快捷键" subtitle="全局桌面高效操控">
            <View style={{ padding: 14, gap: 10 }}>
              {[
                { key: "Space", desc: "播放 / 暂停当前剧集" },
                { key: "↑ / ↓", desc: "推荐页切换上一部 / 下一部短剧" },
                { key: isMac() ? "⌘ + K" : "Ctrl + K", desc: "聚焦顶部全局搜索框" },
                { key: "← / →", desc: "后退 / 前进 10 秒" },
                { key: "F / Esc", desc: "进入 / 退出全屏" },
                { key: "C", desc: "开启 / 退出沉浸清屏模式" },
                { key: "B", desc: "展开 / 收起右侧选集抽屉" },
                { key: "M", desc: "一键静音 / 恢复声音" },
                { key: "1 / 2 / 3 / 4", desc: "快速切换 推荐 / 分类 / 插件 / 设置" },
              ].map((row) => (
                <View
                  style={{
                    flexDirection: "row",
                    alignItems: "center",
                    justifyContent: "space-between",
                    paddingHorizontal: 12,
                    paddingVertical: 9,
                    borderRadius: 12,
                    backgroundColor: palette().bgSubtle,
                  }}
                >
                  <Text style={{ fontSize: 13, color: palette().inkPrimary }}>{row.desc}</Text>
                  <Kbd label={row.key} />
                </View>
              ))}
            </View>
          </SettingsGroup>
        </If>

        {/* 6. ABOUT */}
        <If when={activeSection() === "about"}>
          <View
            style={{
              padding: 22,
              borderRadius: 24,
              borderCurve: "continuous",
              backgroundColor: palette().bgSurface,
              borderWidth: 1,
              borderColor: palette().borderSubtle,
              boxShadow: palette().shadowCard,
              gap: 16,
            }}
          >
            <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
              <View style={{ gap: 6 }}>
                <HGhubLogo size={34} />
                <Text style={{ fontSize: 12, color: palette().inkSecondary }}>
                  NSH 原生桌面端 · HPP 插件运行时
                </Text>
              </View>
              <Chip label="v0.1.0 Preview" />
            </View>

            <View
              style={{
                flexDirection: "row",
                alignItems: "center",
                justifyContent: "space-between",
                padding: 14,
                borderRadius: 16,
                backgroundColor: palette().bgSubtle,
              }}
            >
              <View style={{ gap: 2 }}>
                <Text style={{ fontSize: 13, fontWeight: "600", color: palette().inkPrimary }}>
                  临时片库索引
                </Text>
                <Text style={{ fontSize: 11, color: palette().inkMuted }}>
                  保留观看记录、收藏、插件与正在播放的内容
                </Text>
              </View>
              <CinemaButton
                label="清理索引"
                icon="trash"
                size="sm"
                onPress={() => {
                  showToast("已清理 "+clearIndex()+" 个临时索引");
                }}
              />
            </View>

            <View
              style={{
                flexDirection: "row",
                alignItems: "center",
                justifyContent: "space-between",
                padding: 14,
                borderRadius: 16,
                backgroundColor: palette().bgSubtle,
              }}
            >
              <View style={{ gap: 2 }}>
                <Text style={{ fontSize: 13, fontWeight: "600", color: palette().inkPrimary }}>
                  客户端版本
                </Text>
                <Text style={{ fontSize: 11, color: palette().inkMuted }}>
                  当前为 NSH 测试版，正式版发布记录仅供参考
                </Text>
              </View>
              <CinemaButton
                label="查看发布记录"
                icon="refresh"
                variant="primary"
                size="sm"
                onPress={()=>void invoke("open_url",{url:"https://github.com/Minireel/HGhub/releases"}).catch(reportError)}
              />
            </View>
          </View>
        </If>
      </Scroll>
      <HomeSourcePicker />
    </View>
  );
}

function SettingsGroup(props: { title: string; subtitle: string; children?: any }) {
  return (
    <View style={{ gap: 10 }}>
      <View style={{ paddingHorizontal: 4, gap: 2 }}>
        <Text style={{ fontSize: 15, fontWeight: "700", color: palette().inkStrong }}>
          {props.title}
        </Text>
        <Text style={{ fontSize: 12, color: palette().inkMuted }}>{props.subtitle}</Text>
      </View>
      <View
        style={{
          borderRadius: 22,
          borderCurve: "continuous",
          backgroundColor: palette().bgSurface,
          boxShadow: palette().shadowCard,
          overflow: "hidden",
        }}
      >
        {props.children}
      </View>
    </View>
  );
}

function SettingsRow(props: {
  icon: IconName;
  title: string;
  description?: string;
  children?: any;
}) {
  return (
    <View
      style={{
        flexDirection: "row",
        alignItems: "center",
        justifyContent: "space-between",
        gap: 16,
        paddingHorizontal: 18,
        paddingVertical: 15,
        borderBottomWidth: 1,
        borderColor: palette().borderSubtle,
      }}
    >
      <View style={{ flexDirection: "row", alignItems: "center", gap: 12, flex: 1 }}>
        <View
          style={{
            width: 34,
            height: 34,
            borderRadius: 11,
            alignItems: "center",
            justifyContent: "center",
            backgroundColor: palette().bgSubtle,
          }}
        >
          <Icon name={props.icon} size={15} color={palette().accentMist} />
        </View>
        <View style={{ flex: 1, gap: 2 }}>
          <Text style={{ fontSize: 13, fontWeight: "600", color: palette().inkStrong }}>
            {props.title}
          </Text>
          <If when={props.description}>
            {(desc) => (
              <Text style={{ fontSize: 11, color: palette().inkSecondary }}>{desc()}</Text>
            )}
          </If>
        </View>
      </View>
      <View>{props.children}</View>
    </View>
  );
}
