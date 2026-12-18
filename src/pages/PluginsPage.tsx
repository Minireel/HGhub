import { reduceMotion, computed, Scroll, signal, Text, View } from "nsh";
import { Button, Dialog, Input } from "nsh/base";
import type { PluginItem, PluginKind } from "../data/model";
import { hpp, pluginError, type InstalledPlugin } from "../bridge";
import { refresh, showToast, movePluginPriority, openTab, pendingUpdateCount, plugins, inspectedPlugin, selectedSource, updates, onInputBlur, onInputFocus } from "../state/store";
import { usePluginImport, mutate, statusLabel, togglePluginEnabled, updateSinglePlugin, updateAllPlugins } from "../components/PluginImport";
import { PluginOptions } from "../components/PluginOptions";
import { palette } from "../theme/tokens";
import { Chip, CinemaButton, CinemaSwitch, PillTab } from "../ui/Controls";
import { Icon } from "../ui/Icon";
import { MotionSurface } from "../ui/Motion";
import { motionMs } from "../ui/Motion";

type PluginsSubTab = "installed" | "subscriptions" | "updates";
type BatchAction = "enable"|"disable"|"remove";
const verb=(kind:BatchAction)=>({enable:"启用",disable:"停用",remove:"卸载"})[kind];
const batchWorking=signal<{done:number; total:number}|null>(null);
const eligible=(p:PluginItem,kind:BatchAction)=>
  kind==="remove" || (kind==="disable" ? p.enabled : !p.enabled && p.status!=="incompatible");
interface BatchReport {summary:string; failures:{id:string; name:string; detail:string}[]; reloadError:string}

export function PluginsPage() {
  const subTab = signal<PluginsSubTab>("installed");
  const filterText = signal<string>("");
  const kindFilter = signal<"all" | PluginKind>("all");
  const selectedId = inspectedPlugin;
  const importFlow = usePluginImport();
  const ImportModal = importFlow.Modal;
  const subscriptions = () => updates().subscriptions;
  const pendingRemove = signal("");
  const batchMode=signal(false), selection=signal<string[]>([]);
  const deleting=signal<PluginItem[]>([]);
  const lastBatch=signal<BatchReport|null>(null);
  const selected=computed(()=>{
    const ids=new Set(selection());
    return plugins().filter(p=>ids.has(p.id));
  });
  const enabledTargets=computed(()=>selected().filter(p=>eligible(p,"enable")));
  const disabledTargets=computed(()=>selected().filter(p=>eligible(p,"disable")));
  const isWorking=()=>batchWorking()!==null;
  function setMode(value:boolean){
    if(isWorking())return;
    deleting.set([]);pendingRemove.set("");selection.set([]);lastBatch.set(null);batchMode.set(value);
  }
  function switchSubTab(tab:PluginsSubTab){
    if(isWorking())return;
    if(tab==="installed"&&subTab()==="installed")return;
    setMode(false);subTab.set(tab);
  }
  function check(id:string) {
    if(!isWorking())selection.update(old=>old.includes(id)?old.filter(x=>x!==id):[...old,id]);
  }

  async function runBatch(kind:BatchAction, targets:PluginItem[]) {
    if(isWorking()||!batchMode())return;
    const selectedCount=targets.length;
    // A confirmation applies to the exact installed revisions displayed in
    // the dialog, never a replacement that arrived via a subscription update.
    const installed = new Map(plugins().map(p=>[p.id,p]));
    const jobs=targets.filter(p=>installed.get(p.id)?.raw.revision===p.raw.revision && eligible(installed.get(p.id)!,kind));
    if (kind==="remove" && jobs.length !== targets.length) {
      deleting.set([]);
      lastBatch.set({summary:"插件列表已变化，请重新选择并确认卸载。",failures:[],reloadError:""});
      return;
    }
    if (!jobs.length) return;
    deleting.set([]);lastBatch.set(null);batchWorking.set({done:0,total:jobs.length});
    const failures:BatchReport["failures"]=[];
    let done=0,reloadError="";
    for (const p of jobs) {
      try {
        if(kind==="remove")await hpp("remove",{id:p.id});
        else {
          const result=await hpp<InstalledPlugin>("enable",{id:p.id,enabled:kind==="enable"});
          if(kind==="enable" && (!result.enabled || result.status==="failed" || result.status==="incompatible")) {
            throw new Error(result.error?.message || statusLabel(result));
          }
          if(kind==="disable" && result.enabled) throw new Error("停用未生效");
        }
      }catch(e){failures.push({id:p.id,name:p.name,detail:pluginError(e)});}
      finally{batchWorking.set({done:++done,total:jobs.length});}
    }
    try{await refresh();}
    catch(e){reloadError="插件列表刷新失败："+pluginError(e)+"。可重新打开应用核对。";}
    const succeeded=jobs.length-failures.length, skipped=selectedCount-jobs.length;
    const summary=`批量${verb(kind)}：${succeeded} 个成功${failures.length?"，"+failures.length+" 个失败":""}${skipped?"，"+skipped+" 个无需操作或已变化":""}`;
    const changed=new Set(jobs.map(p=>p.id)), failed=new Set(failures.map(p=>p.id));
    const remaining=new Set(plugins().map(p=>p.id));
    selection.update(ids=>ids.filter(id=>remaining.has(id)&&(!changed.has(id)||failed.has(id))));
    lastBatch.set({summary,failures,reloadError});batchWorking.set(null);showToast(summary);
  }

  const confirmRemove = (kind:"plugin"|"subscription", id:string) => {
    if (isWorking())return;
    if (pendingRemove() !== kind+":"+id) { pendingRemove.set(kind+":"+id); return; }
    pendingRemove.set("");
    void mutate(kind==="plugin"?"remove":"subscriptions.remove",{id},kind==="plugin"?"插件已移除":"已取消订阅");
  };

  const filteredPlugins = computed(() => {
    const q = filterText().trim().toLowerCase();
    const kind = kindFilter();
    return plugins().filter((p) => {
      if (kind !== "all" && p.kind !== kind) return false;
      if (!q) return true;
      return (
        p.name.toLowerCase().includes(q) ||
        p.id.toLowerCase().includes(q) ||
        p.author.toLowerCase().includes(q) ||
        p.tags.some((t) => t.toLowerCase().includes(q))
      );
    });
  });

  const allVisibleSelected=()=>filteredPlugins().length>0&&filteredPlugins().every(p=>selection().includes(p.id));
  function toggleVisible() {
    if(isWorking())return;
    const ids=filteredPlugins().map(p=>p.id);
    selection.update(old=>allVisibleSelected()?old.filter(id=>!ids.includes(id)):[...new Set([...old,...ids])]);
  }

  const sourceList = computed(() => filteredPlugins().filter((p) => p.kind === "source"));
  const resolverList = computed(() => filteredPlugins().filter((p) => p.kind === "resolver"));

  const updatablePlugins = computed(() =>
    plugins().filter((p) => !!p.latestVersion && p.latestVersion !== p.version),
  );

  const selectedPlugin = computed<PluginItem | undefined>(() => {
    const list = plugins();
    return list.find((p) => p.id === selectedId()) ?? list[0];
  });

  const enabledSourceCount = computed(
    () => plugins().filter((p) => p.kind === "source" && p.enabled).length,
  );
  const enabledResolverCount = computed(
    () => plugins().filter((p) => p.kind === "resolver" && p.enabled).length,
  );

  return (
    <View
      style={{
        flex: 1,
        backgroundColor: palette().bgVoid,
        paddingHorizontal: 22,
        paddingTop: 8,
        paddingBottom: 16,
        gap: 14,
      }}
    >
      {/* Top Command & Sub-Tab Strip */}
      <View
        style={{
          flexDirection: "row",
          alignItems: "center",
          justifyContent: "space-between",
          gap: 12,
        }}
      >
        <View style={{ flexDirection: "row", alignItems: "center", gap: 14 }}>
          <View
            style={{
              flexDirection: "row",
              alignItems: "center",
              gap: 3,
              padding: 4,
              borderRadius: 999,
              backgroundColor: palette().bgSurface,
            }}
          >
            <PillTab
              label="已安装"
              icon="plugin"
              count={plugins().length}
              active={subTab() === "installed"}
              onPress={() => switchSubTab("installed")}
            />
            <PillTab
              label="订阅源"
              icon="rss"
              count={subscriptions().length}
              active={subTab() === "subscriptions"}
              onPress={() => switchSubTab("subscriptions")}
            />
            <PillTab
              label="更新队列"
              icon="download"
              count={pendingUpdateCount()}
              active={subTab() === "updates"}
              onPress={() => switchSubTab("updates")}
            />
          </View>

          <Text style={{ fontSize: 12, color: palette().inkMuted }}>
            {enabledSourceCount()} 片源 · {enabledResolverCount()} 解析器
          </Text>
        </View>

        <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
          <If when={subTab() === "installed"}>
            <View
              style={{
                width: 210,
                height: 32,
                paddingHorizontal: 11,
                borderRadius: 999,
                flexDirection: "row",
                alignItems: "center",
                gap: 7,
                backgroundColor: palette().bgSurface,
              }}
            >
              <Icon name="search" size={13} color={palette().inkMuted} />
              <Input onFocus={onInputFocus} onBlur={onInputBlur}
                value={filterText()}
                placeholder="筛选插件名、标签..."
                onChange={(e) => filterText.set(e.value)}
                style={{
                  flex: 1,
                  height: 28,
                  fontSize: 12,
                  color: palette().inkPrimary,
                  placeholderColor: palette().inkMuted,
                  backgroundColor: "transparent",
                }}
              />
            </View>
          </If>

          <CinemaButton
            label={pendingUpdateCount() > 0 ? `一键更新 (${pendingUpdateCount()})` : "检查更新"}
            icon="refresh"
            variant={pendingUpdateCount() > 0 ? "mist" : "subtle"}
            size="sm"
            disabled={isWorking()}
            onPress={() => {
              if (pendingUpdateCount() > 0) {
                updateAllPlugins();
              } else {
                importFlow.check();
              }
            }}
          />

          <CinemaButton
            label="导入 / 订阅"
            icon="plus"
            variant="primary"
            size="sm"
            disabled={isWorking()}
            onPress={importFlow.open}
          />
        </View>
      </View>

      {/* MAIN MASTER-DETAIL WORKSPACE */}
      <View style={{ flex: 1, flexDirection: "row", gap: 16 }}>
        {/* LEFT PANE */}
        <View style={{ flex: 1, gap: 12 }}>
          {/* SUB-TAB 1: INSTALLED PLUGINS */}
          <If when={subTab() === "installed"}>
            <View style={{ flex: 1, gap: 10 }}>
              <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
                <View style={{ flexDirection: "row", alignItems: "center", gap: 6 }}>
                  <Chip
                    label={`全部 (${plugins().length})`}
                    active={kindFilter() === "all"}
                    onPress={() => kindFilter.set("all")}
                  />
                  <Chip
                    label={`内容片源 (${plugins().filter((p) => p.kind === "source").length})`}
                    active={kindFilter() === "source"}
                    onPress={() => kindFilter.set("source")}
                  />
                  <Chip
                    label={`视频解析器 (${plugins().filter((p) => p.kind === "resolver").length})`}
                    active={kindFilter() === "resolver"}
                    onPress={() => kindFilter.set("resolver")}
                  />
                </View>
                <CinemaButton label={batchMode()?"退出批量管理":"批量管理"} size="sm" disabled={!plugins().length&&!batchMode() || isWorking()} onPress={()=>setMode(!batchMode())}/>
              </View>

              <If when={batchMode()}><View style={{flexDirection:"row",alignItems:"center",gap:8}}>
                <CinemaButton label={allVisibleSelected()?"取消全选当前":"全选当前"} size="sm" disabled={!filteredPlugins().length||isWorking()} onPress={toggleVisible}/>
                <CinemaButton label="清除选择" size="sm" disabled={!selected().length||isWorking()} onPress={()=>selection.set([])}/>
                <Text style={{fontSize:12,color:palette().inkMuted}}>已选 {selected().length} 个{selected().some(p=>!filteredPlugins().some(v=>v.id===p.id))?" · 含筛选隐藏项":""}</Text>
              </View></If>
              <Scroll style={{ flex: 1 }} contentStyle={{ gap: 14, paddingBottom: 18 }}>
                <If when={!filteredPlugins().length}>
                  <View style={{alignItems:"center",paddingVertical:70,gap:14,backgroundColor:palette().bgSurface,borderRadius:22}}>
                    <Icon name="plugin" size={30} color={palette().accentGold}/>
                    <Text style={{fontSize:15,color:palette().inkPrimary}}>{plugins().length?"没有匹配的插件":"尚未安装插件"}</Text>
                    <CinemaButton label="添加片源或解析器" icon="plus" size="sm" onPress={importFlow.open}/>
                  </View>
                </If>
                <If when={sourceList().length > 0}>
                  <View style={{ gap: 8 }}>
                    <Text
                      style={{
                        fontSize: 11,
                        fontWeight: "600",
                        letterSpacing: 0.5,
                        color: palette().inkMuted,
                        paddingLeft: 4,
                      }}
                    >
                      内容片源 · 按优先级排序
                    </Text>
                    <Each of={sourceList()} key={(p) => p.id}>
                      {(p, idx) => (
                        <PluginRowCard
                          plugin={p()}
                          rank={idx() + 1}
                          selected={batchMode()?selection().includes(p().id):selectedPlugin()?.id===p().id}
                          batching={batchMode()}
                          busy={isWorking()}
                          onSelect={() => batchMode()?check(p().id):selectedId.set(p().id)}
                        />
                      )}
                    </Each>
                  </View>
                </If>

                <If when={resolverList().length > 0}>
                  <View style={{ gap: 8 }}>
                    <Text
                      style={{
                        fontSize: 11,
                        fontWeight: "600",
                        letterSpacing: 0.5,
                        color: palette().inkMuted,
                        paddingLeft: 4,
                      }}
                    >
                      视频解析器 · 播放流回退顺序
                    </Text>
                    <Each of={resolverList()} key={(p) => p.id}>
                      {(p, idx) => (
                        <PluginRowCard
                          plugin={p()}
                          rank={idx() + 1}
                          selected={batchMode()?selection().includes(p().id):selectedPlugin()?.id===p().id}
                          batching={batchMode()}
                          busy={isWorking()}
                          onSelect={() => batchMode()?check(p().id):selectedId.set(p().id)}
                        />
                      )}
                    </Each>
                  </View>
                </If>
              </Scroll>
            </View>
          </If>

          {/* SUB-TAB 2: SUBSCRIPTIONS */}
          <If when={subTab() === "subscriptions"}>
            <Scroll style={{ flex: 1 }} contentStyle={{ gap: 12, paddingBottom: 18 }}>
              <If when={!subscriptions().length}><Text style={{padding:16,color:palette().inkSecondary}}>从远程 JSON 列表预览中保存订阅，后续可在这里检查新增或更新。</Text></If>
              <Each of={subscriptions()} key={s=>s.id}>{s=>
                <View style={{padding:16,gap:9,backgroundColor:palette().bgSurface,borderRadius:20,boxShadow:palette().shadowCard}}>
                  <View style={{flexDirection:"row",alignItems:"center",gap:8}}>
                    <Icon name="rss" size={15} color={palette().accentMist}/>
                    <Text style={{flex:1,fontWeight:"600",fontSize:15,color:palette().inkStrong}}>{s().name}</Text>
                    <CinemaButton label="刷新与浏览" icon="refresh" size="sm" onPress={()=>importFlow.subscription(s().id)}/>
                    <CinemaButton label={pendingRemove()==="subscription:"+s().id?"确认取消":"取消订阅"} size="sm" onPress={()=>confirmRemove("subscription",s().id)}/>
                  </View>
                  <Text style={{fontSize:12,color:palette().inkSecondary}}>{s().description}</Text>
                  <Text style={{fontSize:11,color:palette().inkMuted}}>{s().location}</Text>
                </View>
              }</Each>
            </Scroll>
          </If>

          {/* SUB-TAB 3: UPDATES QUEUE */}
          <If when={subTab() === "updates"}>
            <Scroll style={{ flex: 1 }} contentStyle={{ gap: 12, paddingBottom: 18 }}>
              <If
                when={updatablePlugins().length > 0}
                else={
                  <View
                    style={{
                      paddingVertical: 64,
                      borderRadius: 22,
                      backgroundColor: palette().bgSurface,
                      alignItems: "center",
                      gap: 10,
                    }}
                  >
                    <View
                      style={{
                        width: 44,
                        height: 44,
                        borderRadius: 22,
                        alignItems: "center",
                        justifyContent: "center",
                        backgroundColor: palette().bgElevated,
                      }}
                    >
                      <Icon name="check" size={20} color={palette().inkPrimary} />
                    </View>
                    <Text style={{ fontSize: 15, fontWeight: "600", color: palette().inkStrong }}>
                      没有待安装的更新
                    </Text>
                    <Text style={{ fontSize: 12, color: palette().inkSecondary }}>
                      开启「设置 → 启动时自动检查更新」即可保持订阅源自动同步
                    </Text>
                  </View>
                }
              >
                <Each of={updatablePlugins()} key={(p) => p.id}>
                  {(p) => (
                    <View
                      style={{
                        padding: 16,
                        borderRadius: 20,
                        borderCurve: "continuous",
                        backgroundColor: palette().bgSurface,
                        boxShadow: palette().shadowCard,
                        flexDirection: "row",
                        alignItems: "center",
                        justifyContent: "space-between",
                        gap: 14,
                      }}
                    >
                      <View style={{ flex: 1, gap: 6 }}>
                        <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
                          <Text style={{ fontSize: 15, fontWeight: "700", color: palette().inkStrong }}>
                            {p().name}
                          </Text>
                          <Chip label={`v${p().version} → v${p().latestVersion}`} tone="mist" />
                        </View>
                        <Text style={{ fontSize: 12, lineHeight: 18, color: palette().inkSecondary }}>
                          {p().changelog ?? "常规性能优化与线路稳定性修复。"}
                        </Text>
                        <Text style={{ fontSize: 11, color: palette().inkMuted }}>
                          来源订阅：{p().subscriptionName ?? "手动导入"}
                        </Text>
                      </View>

                      <CinemaButton label="忽略" size="sm" onPress={()=>void mutate("updates.dismiss",{id:p().id})}/>
                      <CinemaButton
                        label="立即更新"
                        icon="download"
                        variant="primary"
                        size="sm"
                        onPress={() => updateSinglePlugin(p().id)}
                      />
                    </View>
                  )}
                </Each>
              </If>
            </Scroll>
          </If>
        </View>

        {/* RIGHT INSPECTOR PANEL (Pure Solid Matte Desktop Detail Pane) */}
        <View
          style={{
            width: 352,
            borderRadius: 24,
            borderCurve: "continuous",
            backgroundColor: palette().bgSurface,
            boxShadow: palette().shadowCard,
            overflow: "hidden",
          }}
        >
          <If when={batchMode()}>
            <Scroll style={{flex:1}} contentStyle={{padding:18,gap:12}}>
              <Text style={{fontSize:16,fontWeight:"700",color:palette().inkStrong}}>批量插件操作</Text>
              <Text style={{fontSize:12,lineHeight:18,color:palette().inkSecondary}}>启用或停用仅作用于状态需变更的插件。已启用但加载失败的插件可在详情中重新加载。</Text>
              <View style={{gap:8}}>
                <CinemaButton label={`批量启用 (${enabledTargets().length})`} icon="check" size="sm"
                  disabled={!enabledTargets().length||isWorking()} onPress={()=>void runBatch("enable",selected())}/>
                <CinemaButton label={`批量停用 (${disabledTargets().length})`} size="sm"
                  disabled={!disabledTargets().length||isWorking()} onPress={()=>void runBatch("disable",selected())}/>
                <CinemaButton label={`批量卸载 (${selected().length})`} icon="trash" variant="danger" size="sm"
                  disabled={!selected().length||isWorking()} onPress={()=>deleting.set(selected().slice())}/>
              </View>
              <If when={batchWorking()}>{p=><Text style={{fontSize:12,color:palette().inkSecondary}}>处理中 · {p().done}/{p().total}</Text>}</If>
              <If when={lastBatch()}>{r=><View style={{gap:6}} accessibilityLiveRegion="polite">
                <Text style={{fontSize:13,fontWeight:"600",color:palette().inkStrong}}>{r().summary}</Text>
                <If when={!!r().reloadError}><Text style={{fontSize:12,color:palette().danger}}>{r().reloadError}</Text></If>
                <Each of={r().failures} key={v=>v.id}>{v=><Text style={{fontSize:12,lineHeight:18,color:palette().danger}}>{v().name}：{v().detail}</Text>}</Each>
              </View>}</If>
            </Scroll>
          </If>
          <If when={!batchMode()&&!selectedPlugin()}>
            <View style={{padding:22,gap:12}}><Text style={{fontSize:15,fontWeight:"600",color:palette().inkStrong}}>HPP 插件</Text>
            <Text style={{fontSize:13,lineHeight:22,color:palette().inkSecondary}}>支持导入远程订阅、单个 JavaScript 文件和本地清单。安装后即可管理片源登录、解析器和站点线路。</Text></View>
          </If>
          <If when={batchMode()?undefined:selectedPlugin()}>
            {(plug) => (
              <Scroll style={{ flex: 1 }} contentStyle={{ padding: 18, gap: 16 }}>
                {/* Identity Header */}
                <View style={{ flexDirection: "row", alignItems: "center", gap: 12 }}>
                  <View
                    style={{
                      width: 46,
                      height: 46,
                      borderRadius: 14,
                      borderCurve: "continuous",
                      alignItems: "center",
                      justifyContent: "center",
                      backgroundColor: palette().bgElevated,
                    }}
                  >
                    <Text style={{ fontSize: 19, fontWeight: "700", color: palette().inkStrong }}>
                      {plug().shortGlyph}
                    </Text>
                  </View>
                  <View style={{ flex: 1, gap: 3 }}>
                    <Text style={{ fontSize: 16, fontWeight: "700", color: palette().inkStrong }}>
                      {plug().name}
                    </Text>
                    <Text style={{ fontSize: 11, color: palette().inkMuted }}>
                      v{plug().version} · {plug().author}
                    </Text>
                  </View>
                  <CinemaSwitch
                    disabled={isWorking()}
                    checked={plug().enabled}
                    accessibilityLabel={`启用或停用 ${plug().name}`}
                    onChange={() => togglePluginEnabled(plug().id)}
                  />
                </View>

                <Text style={{ fontSize: 12, lineHeight: 19, color: palette().inkSecondary }}>
                  {plug().description}
                </Text>

                {/* Monochrome Metrics Strip */}
                <View style={{ flexDirection: "row", gap: 8 }}>
                  <MetricTile label="运行状态" value={statusLabel(plug().raw)} />
                  <MetricTile label="接口数量" value={String(plug().raw.methods.length)} />
                  <MetricTile
                    label="订阅托管"
                    value={plug().subscriptionName ? "远程索引" : "手动导入"}
                  />
                </View>

                {/* Pending Update Banner (Calm Matte Elevated, Zero Yellow!) */}
                <If when={plug().latestVersion}>
                  {(ver) => (
                    <View
                      style={{
                        padding: 13,
                        borderRadius: 15,
                        backgroundColor: palette().bgElevated,
                        gap: 8,
                      }}
                    >
                      <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
                        <Text style={{ fontSize: 12, fontWeight: "600", color: palette().inkStrong }}>
                          可用更新 v{ver()}
                        </Text>
                        <CinemaButton
                          label="升级"
                          variant="primary"
                          size="sm"
                          onPress={() => updateSinglePlugin(plug().id)}
                        />
                      </View>
                      <Text style={{ fontSize: 11, lineHeight: 16, color: palette().inkSecondary }}>
                        {plug().changelog}
                      </Text>
                    </View>
                  )}
                </If>

                {/* Capabilities */}
                <View style={{ gap: 8 }}>
                  <Text style={{ fontSize: 11, fontWeight: "600", color: palette().inkMuted }}>
                    支持能力
                  </Text>
                  <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 6 }}>
                    <Each of={plug().capabilities} key={(c) => c}>
                      {(cap) => <Chip label={cap()} />}
                    </Each>
                  </View>
                </View>

                <View style={{flexDirection:"row",gap:8}}>
                  <If when={plug().enabled}><CinemaButton label="重新加载" size="sm" icon="refresh" onPress={()=>void mutate("retry",{id:plug().id},"已重新加载")}/></If>
                  <If when={plug().kind==="source" && plug().enabled}><CinemaButton label="浏览片库" size="sm" icon="grid" onPress={()=>{selectedSource.set(plug().id);openTab("category");}}/></If>
                </View>
                <PluginOptions plugin={plug()}/>

                {/* Danger Footer: Uninstall */}
                <View
                  style={{
                    paddingTop: 12,
                    borderTopWidth: 1,
                    borderColor: palette().borderSubtle,
                    flexDirection: "row",
                    justifyContent: "space-between",
                    alignItems: "center",
                  }}
                >
                  <Text style={{ fontSize: 11, color: palette().inkMuted }}>
                    {plug().id}
                  </Text>
                  <CinemaButton
                    label={pendingRemove()==="plugin:"+plug().id?"确认卸载":"卸载插件"}
                    icon="trash"
                    variant="danger"
                    size="sm"
                    onPress={() => confirmRemove("plugin",plug().id)}
                  />
                </View>
              </Scroll>
            )}
          </If>
        </View>
      </View>

      <ImportModal />
      <Dialog open={deleting().length>0} onOpenChange={e=>{if(!e.open)deleting.set([]);}} animation={reduceMotion()?"none":"fade"}
        accessibilityLabel="确认批量卸载插件" backdropStyle={{backgroundColor:"rgba(6,8,12,0.68)"}}
        style={{flex:1,alignItems:"center",justifyContent:"center"}}>
        <MotionSurface kind="modal" style={{width:460,maxWidth:"90%",padding:20,gap:12,borderRadius:24,backgroundColor:palette().bgSurface,boxShadow:palette().shadowCinema}}>
          <Text style={{fontSize:17,fontWeight:"700",color:palette().inkStrong}}>卸载 {deleting().length} 个插件？</Text>
          <Text style={{fontSize:12,lineHeight:18,color:palette().inkSecondary}}>将移除插件文件及其本地插件配置。订阅和本地片库记录不会一并删除。</Text>
          <Scroll style={{maxHeight:206}} contentStyle={{gap:6}}>
            <Each of={deleting()} key={v=>v.id}>{v=><Text style={{fontSize:12,color:palette().inkPrimary}}>{v().name} · {v().id}</Text>}</Each>
          </Scroll>
          <View style={{flexDirection:"row",justifyContent:"flex-end",gap:8}}>
            <CinemaButton label="取消" size="sm" onPress={()=>deleting.set([])}/>
            <CinemaButton label="确认批量卸载" size="sm" icon="trash" variant="danger" onPress={()=>void runBatch("remove",deleting())}/>
          </View>
        </MotionSurface>
      </Dialog>
    </View>
  );
}

function PluginRowCard(props: {
  plugin: PluginItem;
  rank: number;
  selected: boolean;
  batching: boolean;
  busy: boolean;
  onSelect: () => void;
}) {
  return (
    <Button
      onPress={props.onSelect}
      disabled={props.busy}
      accessibilityLabel={props.batching?(props.selected?"取消选择 ":"选择 ")+props.plugin.name:props.plugin.name}
      accessibilityState={{selected:props.selected}}
      style={{
        flexDirection: "row",
        alignItems: "center",
        gap: 12,
        paddingHorizontal: 14,
        paddingVertical: 12,
        borderRadius: 18,
        borderCurve: "continuous",
        backgroundColor: props.selected ? palette().bgSurfaceHover : palette().bgSurface,
        boxShadow: palette().shadowCard,
        opacity: props.plugin.enabled ? 1 : 0.52,
        transitionProperty: "background-color, transform",
        transitionDuration: motionMs(150),
      }}
      hoverStyle={{
        backgroundColor: palette().bgSurfaceHover,
      }}
    >
      {/* Rank + Monochrome Emblem */}
      <If when={props.batching} else={<Text style={{width:18,fontSize:11,fontWeight:"600",color:palette().inkMuted}}>{props.rank}</Text>}>
        <View style={{width:18,height:18,borderRadius:5,alignItems:"center",justifyContent:"center",backgroundColor:props.selected?palette().btnPrimaryBg:palette().bgSubtle,borderWidth:1,borderColor:palette().borderStrong}}>
          <If when={props.selected}><Icon name="check" size={12} color={palette().btnPrimaryInk}/></If>
        </View>
      </If>
      <View
        style={{
          width: 38,
          height: 38,
          borderRadius: 11,
          borderCurve: "continuous",
          alignItems: "center",
          justifyContent: "center",
          backgroundColor: props.selected ? palette().btnPrimaryBg : palette().bgElevated,
        }}
      >
        <Text
          style={{
            fontSize: 15,
            fontWeight: "700",
            color: props.selected ? palette().btnPrimaryInk : palette().inkStrong,
          }}
        >
          {props.plugin.shortGlyph}
        </Text>
      </View>

      {/* Center Metadata */}
      <View style={{ flex: 1, gap: 4 }}>
        <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
          <Text style={{ fontSize: 14, fontWeight: "600", color: palette().inkStrong }}>
            {props.plugin.name}
          </Text>
          <Text style={{ fontSize: 11, color: palette().inkMuted }}>v{props.plugin.version}</Text>
          <If when={!props.batching && props.plugin.latestVersion}>
            {(ver) => (
              <Button
                onPress={() => updateSinglePlugin(props.plugin.id)}
                style={{
                  paddingHorizontal: 8,
                  paddingVertical: 2,
                  borderRadius: 999,
                  backgroundColor: palette().accentMistSoft,
                }}
                hoverStyle={{ backgroundColor: palette().bgSubtleHover }}
              >
                <Text style={{ fontSize: 10, fontWeight: "600", color: palette().accentMist }}>
                  → v{ver()}
                </Text>
              </Button>
            )}
          </If>
        </View>

        <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
          <Text style={{ fontSize: 11, color: palette().inkMuted }}>
            {statusLabel(props.plugin.raw)}
          </Text>
          <Text style={{ fontSize: 11, color: palette().inkMuted }}>·</Text>
          <Text style={{ fontSize: 11, color: palette().inkSecondary }}>
            {props.plugin.tags.slice(0, 3).join(" / ")}
          </Text>
        </View>
      </View>

      {/* Right Inline Controls: Priority + Switch */}
      <If when={!props.batching}><View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
        <View style={{ flexDirection: "row", alignItems: "center", gap: 3 }}>
          <Button
            accessibilityLabel="提高优先级"
            onPress={() => movePluginPriority(props.plugin.id, -1)}
            style={{
              width: 26,
              height: 26,
              borderRadius: 8,
              alignItems: "center",
              justifyContent: "center",
              backgroundColor: palette().bgSubtle,
            }}
            hoverStyle={{ backgroundColor: palette().bgSubtleHover }}
          >
            <Icon name="chevron-up" size={12} color={palette().inkSecondary} />
          </Button>
          <Button
            accessibilityLabel="降低优先级"
            onPress={() => movePluginPriority(props.plugin.id, 1)}
            style={{
              width: 26,
              height: 26,
              borderRadius: 8,
              alignItems: "center",
              justifyContent: "center",
              backgroundColor: palette().bgSubtle,
            }}
            hoverStyle={{ backgroundColor: palette().bgSubtleHover }}
          >
            <Icon name="chevron-down" size={12} color={palette().inkSecondary} />
          </Button>
        </View>

        <CinemaSwitch
          checked={props.plugin.enabled}
          accessibilityLabel={`开关 ${props.plugin.name}`}
          onChange={() => togglePluginEnabled(props.plugin.id)}
        />
      </View></If>
    </Button>
  );
}

function MetricTile(props: { label: string; value: string }) {
  return (
    <View
      style={{
        flex: 1,
        paddingVertical: 10,
        paddingHorizontal: 10,
        borderRadius: 13,
        backgroundColor: palette().bgSubtle,
        gap: 3,
      }}
    >
      <Text style={{ fontSize: 10, color: palette().inkMuted }}>{props.label}</Text>
      <Text style={{ fontSize: 13, fontWeight: "700", color: palette().inkStrong }}>
        {props.value}
      </Text>
    </View>
  );
}
